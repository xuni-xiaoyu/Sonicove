import Foundation

/// 歌手专辑缓存：按「歌手名 / 歌手ID + 平台」缓存专辑列表。
///
/// - 内存表命中时同步返回，页面首帧直接渲染，重新进入不会闪空白；
/// - 磁盘 JSON 落在 Application Support/SonicoveArtistAlbums/albums.json；
/// - 默认 6 小时 TTL：过期内容仍可先展示，再静默刷新；支持手动失效；
/// - 拉取只复用既有 API（NetEaseAPI / QQMusicAPI / KugouMusicAPI /
///   AdditionalCatalogSearchAPI），不新增网络层。
final class ArtistAlbumCache {
    static let shared = ArtistAlbumCache()

    // MARK: - 缓存键

    /// 歌手标识：歌手名 + 可选的平台内歌手 ID（没有 ID 时按名字定位）。
    struct ArtistKey: Hashable {
        /// 原始歌手名（保留大小写，接口搜索需要原始写法）。
        let name: String
        /// 平台歌手 ID（网易云数字 ID / QQ mid / 酷狗 authorid），可为空。
        let id: String?

        init(name: String, id: String? = nil) {
            self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmed = id?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self.id = trimmed.isEmpty ? nil : trimmed.lowercased()
        }

        /// 落盘 / 内存表使用的稳定标识：归一化歌手名 + 歌手 ID。
        var storageToken: String {
            "\(ArtistAlbumCache.normalizedArtistName(name))|\(id ?? "")"
        }
    }

    /// 一条歌手专辑缓存。
    struct Entry: Codable {
        var albums: [Album]
        var savedAt: Date
        /// 接口解析出的平台歌手 ID，后续刷新可直接定位，省掉一次歌手搜索。
        var artistID: String?
    }

    /// 拉取失败原因（页面据此展示错误态）。
    enum LoadError: LocalizedError {
        case artistNotFound(String)

        var errorDescription: String? {
            switch self {
            case .artistNotFound(let name):
                return sonicoveLocalized("未找到歌手「\(name)」", "Artist \"\(name)\" was not found")
            }
        }
    }

    /// 专辑缓存 6 小时有效；过期内容仍可立即展示。
    let ttl: TimeInterval = 6 * 60 * 60
    /// 单个歌手最多保留的专辑条数（去重后裁剪）。
    let maxAlbums = 60
    /// 最多缓存的歌手数量，超出按保存时间淘汰最旧记录。
    let maxArtists = 200
    /// 最多缓存的专辑简介条数。
    let maxDescriptions = 400
    /// 单条专辑简介的最大长度，避免异常长文本拖慢布局。
    let maxDescriptionLength = 2_000

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private var descriptions: [String: String] = [:]
    private let storageURL: URL
    private let ioQueue = DispatchQueue(label: "sonicove.artistAlbumCache.io", qos: .utility)

    private struct Payload: Codable {
        var entries: [String: Entry]
        var descriptions: [String: String]
    }

    private init() {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SonicoveArtistAlbums", isDirectory: true)
        storageURL = directory.appendingPathComponent("albums.json")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: storageURL),
           let payload = try? JSONDecoder().decode(Payload.self, from: data) {
            entries = payload.entries
            descriptions = payload.descriptions
        }
    }

    // MARK: - 读缓存

    /// 同步读取缓存条目（含过期内容），供页面首帧渲染。
    func cached(for artist: ArtistKey, platform: SongSource) -> Entry? {
        lock.lock()
        defer { lock.unlock() }
        return entries[storageKey(for: artist, platform: platform)]
    }

    /// 同步读取专辑列表，没有缓存时返回空数组。
    func cachedAlbums(for artist: ArtistKey, platform: SongSource) -> [Album] {
        cached(for: artist, platform: platform)?.albums ?? []
    }

    /// 缓存是否仍在有效期内。
    func isFresh(_ entry: Entry, now: Date = Date()) -> Bool {
        now.timeIntervalSince(entry.savedAt) < ttl
    }

    /// 是否需要发起一次刷新（无缓存或已过期）。
    func needsRefresh(for artist: ArtistKey, platform: SongSource) -> Bool {
        guard let entry = cached(for: artist, platform: platform), !entry.albums.isEmpty else { return true }
        return !isFresh(entry)
    }

    /// 页面入口：未过期命中直接复用（不再发请求）；否则拉取一次。
    /// 拉取失败但有旧缓存时沿用旧缓存，页面不会突然变空。
    /// - Parameter albumIDHint: 专辑详情页拿不到歌手 ID 时传当前专辑 ID，网易云接口可直接反查歌手。
    func albums(for artist: ArtistKey,
                platform: SongSource,
                albumIDHint: String? = nil,
                forceRefresh: Bool = false) async throws -> [Album] {
        if !forceRefresh,
           let entry = cached(for: artist, platform: platform),
           !entry.albums.isEmpty,
           isFresh(entry) || !SonicoveNetworkStatus.shared.isReachable {
            return entry.albums
        }
        do {
            return try await load(for: artist, platform: platform, albumIDHint: albumIDHint)
        } catch {
            if let entry = cached(for: artist, platform: platform), !entry.albums.isEmpty {
                SonicoveLogger.shared.log(
                    "歌手专辑刷新失败，沿用缓存 artist=\(artist.name) error=\(error.localizedDescription)",
                    level: .warn
                )
                return entry.albums
            }
            throw error
        }
    }

    // MARK: - 拉取（复用既有 API）

    /// 拉取歌手专辑并写入缓存；返回去重、按上限裁剪后的列表。
    func load(for artist: ArtistKey, platform: SongSource, albumIDHint: String? = nil) async throws -> [Album] {
        let fetched = try await fetchAlbums(for: artist, platform: platform, albumIDHint: albumIDHint)
        let cleaned = sanitized(fetched.albums)
        guard !cleaned.isEmpty else {
            // 接口异常时不用空结果覆盖旧缓存。
            return cachedAlbums(for: artist, platform: platform)
        }
        store(cleaned, for: artist, platform: platform, artistID: fetched.artistID)
        // 解析出的歌手 ID 再写一份别名键：歌手主页（带 ID）与专辑详情页（只有名字）
        // 可以共用同一份缓存，只有名 / 只有 ID 的两个入口都能同步命中。
        if let resolvedID = fetched.artistID {
            let aliasKey = ArtistKey(name: artist.name, id: resolvedID)
            if aliasKey != artist {
                store(cleaned, for: aliasKey, platform: platform, artistID: resolvedID)
            }
        }
        return cleaned
    }

    private func fetchAlbums(for artist: ArtistKey,
                             platform: SongSource,
                             albumIDHint: String?) async throws -> (albums: [Album], artistID: String?) {
        switch platform {
        case .netease:
            return try await fetchNetEaseAlbums(for: artist, albumIDHint: albumIDHint)
        case .qq:
            var albums = (try? await QQMusicAPI.shared.artistAlbums(
                mid: artist.id,
                name: artist.name,
                limit: maxAlbums
            )) ?? []
            if albums.isEmpty {
                albums = (try? await QQMusicAPI.shared.searchAlbums(keyword: artist.name, limit: maxAlbums)) ?? []
            }
            return (filterByArtist(albums, artist.name), artist.id)
        case .kugou:
            let albums = (try? await KugouMusicAPI.shared.searchAlbums(keyword: artist.name, limit: maxAlbums)) ?? []
            return (filterByArtist(albums, artist.name), artist.id)
        case .kuwo:
            let albums = (try? await AdditionalCatalogSearchAPI.searchKuwoAlbums(
                keyword: artist.name,
                limit: maxAlbums
            )) ?? []
            return (filterByArtist(albums, artist.name), artist.id)
        case .migu:
            let albums = (try? await AdditionalCatalogSearchAPI.searchMiguAlbums(
                keyword: artist.name,
                limit: maxAlbums
            )) ?? []
            return (filterByArtist(albums, artist.name), artist.id)
        case .qishui:
            let albums = (try? await QishuiService.searchAlbums(keyword: artist.name, limit: maxAlbums)) ?? []
            return (filterByArtist(albums, artist.name), artist.id)
        }
    }

    private func fetchNetEaseAlbums(for artist: ArtistKey,
                                    albumIDHint: String?) async throws -> (albums: [Album], artistID: String?) {
        var numericID = Self.netEaseNumericID(artist.id)
        var resolvedID = artist.id
        // 专辑详情页没有歌手 ID：用专辑详情接口反查歌手，不额外发搜索请求。
        if numericID == nil, let albumIDHint, let albumID = Self.netEaseNumericID(albumIDHint) {
            let albums = (try? await NetEaseAPI.shared.artistAlbumsForAlbum(
                albumID: albumID,
                limit: maxAlbums
            )) ?? []
            if !albums.isEmpty {
                return (albums, nil)
            }
        }
        if numericID == nil, !artist.name.isEmpty {
            if let first = (try? await NetEaseAPI.shared.searchArtists(keyword: artist.name, limit: 5))?.first {
                numericID = Self.netEaseNumericID(first.id)
                resolvedID = first.id
            }
        }
        guard let numericID else {
            throw LoadError.artistNotFound(artist.name)
        }
        let albums = (try? await NetEaseAPI.shared.artistAlbums(artistID: numericID, limit: maxAlbums)) ?? []
        return (albums, resolvedID ?? "netease-\(numericID)")
    }

    // MARK: - 写缓存

    /// 写入专辑列表：先清洗（去重 / 裁剪），空结果不写入。
    func store(_ albums: [Album], for artist: ArtistKey, platform: SongSource, artistID: String? = nil) {
        let cleaned = sanitized(albums)
        guard !cleaned.isEmpty else { return }
        lock.lock()
        entries[storageKey(for: artist, platform: platform)] = Entry(
            albums: cleaned,
            savedAt: Date(),
            artistID: artistID
        )
        trimEntriesLocked()
        let payload = payloadLocked()
        lock.unlock()
        persist(payload)
    }

    /// 手动失效单个歌手的专辑缓存。
    func invalidate(for artist: ArtistKey, platform: SongSource) {
        lock.lock()
        entries.removeValue(forKey: storageKey(for: artist, platform: platform))
        let payload = payloadLocked()
        lock.unlock()
        persist(payload)
    }

    /// 手动失效全部歌手专辑缓存（保留专辑简介）。
    func invalidateAll() {
        lock.lock()
        entries.removeAll()
        let payload = payloadLocked()
        lock.unlock()
        persist(payload)
    }

    // MARK: - 专辑简介

    /// 专辑简介缓存键：平台 + 专辑 ID。
    private func descriptionKey(for album: Album) -> String {
        "\(album.source.rawValue)|\(album.id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
    }

    /// 读取已缓存的专辑简介；没有或为空时返回 nil（详情页据此整块隐藏）。
    func description(for album: Album) -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard let text = descriptions[descriptionKey(for: album)] else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// 写入专辑简介：去空白、限长；空文本忽略。
    func storeDescription(_ text: String, for album: Album) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        lock.lock()
        descriptions[descriptionKey(for: album)] = String(trimmed.prefix(maxDescriptionLength))
        if descriptions.count > maxDescriptions {
            descriptions = Dictionary(uniqueKeysWithValues: descriptions.suffix(maxDescriptions).map { ($0.key, $0.value) })
        }
        let payload = payloadLocked()
        lock.unlock()
        persist(payload)
    }

    // MARK: - 清洗

    /// 去重（先按平台 ID，再按「专辑名 + 歌手」）并按上限裁剪。
    private func sanitized(_ albums: [Album]) -> [Album] {
        var seenIDs = Set<String>()
        var seenNames = Set<String>()
        var result: [Album] = []
        for album in albums {
            let albumID = album.id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let albumName = album.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !albumID.isEmpty, !albumName.isEmpty else { continue }
            guard seenIDs.insert(albumID).inserted else { continue }
            let nameToken = Self.normalizedArtistName(albumName) + "|" + Self.normalizedArtistName(album.artistName)
            if nameToken != "|", !seenNames.insert(nameToken).inserted { continue }
            result.append(album)
            if result.count >= maxAlbums { break }
        }
        return result
    }

    /// 只保留归属于该歌手的专辑；全部不匹配时（例如接口没回歌手名）保留原始结果。
    private func filterByArtist(_ albums: [Album], _ artistName: String) -> [Album] {
        let expected = Self.normalizedArtistName(artistName)
        guard !expected.isEmpty else { return albums }
        let matched = albums.filter { album in
            let actual = Self.normalizedArtistName(album.artistName)
            return !actual.isEmpty && (actual.contains(expected) || expected.contains(actual))
        }
        return matched.isEmpty ? albums : matched
    }

    /// 歌手名 / 专辑名归一化：忽略大小写、括号备注与标点。
    static func normalizedArtistName(_ value: String) -> String {
        value
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
            .replacingOccurrences(of: "（", with: "(")
            .replacingOccurrences(of: "）", with: ")")
            .replacingOccurrences(of: #"[（(].*?[）)]"#, with: "", options: .regularExpression)
            .filter { !$0.isWhitespace && !$0.isPunctuation }
    }

    /// 从「netease-123」或「123」里取网易云数字歌手 ID。
    static func netEaseNumericID(_ raw: String?) -> Int? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let digits = raw.replacingOccurrences(of: "netease-", with: "")
        guard let value = Int(digits), value > 0 else { return nil }
        return value
    }

    // MARK: - 磁盘与淘汰

    private func storageKey(for artist: ArtistKey, platform: SongSource) -> String {
        "\(platform.rawValue)|\(artist.storageToken)"
    }

    /// 超过数量上限时淘汰最旧记录。
    private func trimEntriesLocked() {
        guard entries.count > maxArtists else { return }
        let newest = entries.sorted { $0.value.savedAt > $1.value.savedAt }.prefix(maxArtists)
        entries = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
    }

    private func payloadLocked() -> Payload {
        Payload(entries: entries, descriptions: descriptions)
    }

    /// 异步写盘，失败只记录日志、不影响页面展示。
    private func persist(_ payload: Payload) {
        let url = storageURL
        ioQueue.async {
            guard let data = try? JSONEncoder().encode(payload) else { return }
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                SonicoveLogger.shared.log("歌手专辑缓存写入失败：\(error.localizedDescription)", level: .warn)
            }
        }
    }
}
