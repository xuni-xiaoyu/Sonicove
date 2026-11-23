import Foundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 歌单链接导入
//
// 支持三类输入，导入逻辑参考 Moumusic 的 PlaylistImportSheet：
// 1. 平台歌单分享链接（网易云 / QQ音乐 / 酷狗），直接按歌单 ID 抓取原曲目；
// 2. 其他平台导出的歌单 JSON（网易云 playlist/tracks、QQ disslist 等常见结构）；
// 3. 纯文本列表，每行「歌名 - 歌手」，逐条到网易云搜索取最匹配的一首。
//
// 导入结果只写入本机「本地歌单」，不会修改任何平台账号里的歌单。

/// 一条待匹配的歌曲条目（没有平台 ID 时靠歌名 + 歌手去搜索）
struct PlaylistImportEntry: Hashable {
    var name: String
    var artist: String
}

/// 解析后的导入来源
enum PlaylistImportSource: Equatable {
    case netease(id: Int)
    case qq(id: Int)
    case kugou(id: Int)
    case entries([PlaylistImportEntry], title: String?)
}

/// 导入统计
struct PlaylistImportSummary {
    var playlistName: String
    var playlistID: UUID
    /// 输入里一共多少首
    var requestedCount: Int
    /// 真正写进本地歌单的数量
    var addedCount: Int
    /// 从平台直接拿到 / 搜索匹配成功的数量
    var matchedCount: Int
    /// 没匹配上的数量
    var unmatchedCount: Int
}

enum PlaylistImportError: LocalizedError {
    case emptyInput
    case unrecognized
    case emptyPlaylist
    case unsupportedPlatform(String)
    case fetchFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return sonicoveLocalized("请先粘贴歌单链接或歌曲列表", "Paste a playlist link or song list first")
        case .unrecognized:
            return sonicoveLocalized(
                "没能识别这份内容。如果是 v.music.163.com / 163cn.tv 短链，请在网易云里打开歌单后复制完整链接再粘贴；也可以直接粘贴「歌名 - 歌手」列表",
                "Could not recognize this content. If it is a v.music.163.com / 163cn.tv short link, open the playlist in the NetEase app and copy the full link; a \"name - artist\" list also works"
            )
        case .emptyPlaylist:
            return sonicoveLocalized("歌单里没有可导入的歌曲", "No importable songs in this playlist")
        case .unsupportedPlatform(let name):
            return sonicoveLocalized("暂时不支持 \(name) 的歌单链接，请改用歌单 JSON 或「歌名 - 歌手」文本", "\(name) playlist links are not supported yet. Use playlist JSON or a name-artist text list")
        case .fetchFailed(let message):
            return sonicoveLocalized("读取歌单失败：\(message)", "Failed to load playlist: \(message)")
        }
    }
}

@MainActor
final class PlaylistLinkImporter: ObservableObject {
    static let shared = PlaylistLinkImporter()

    private init() {}

    // MARK: 解析

    /// 把用户输入解析成导入来源；无法识别时返回 nil。
    func parse(_ rawText: String) -> PlaylistImportSource? {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        // 1. 平台链接（分享文案里通常夹着一堆说明文字，只要含域名就按链接处理）
        if let source = Self.platformSource(in: text) { return source }

        // 1.5 短链（v.music.163.com / 163cn.tv / c6.y.qq.com）无法在本地解析出 ID，
        // 需要用户打开短链后复制「完整链接」再粘贴。
        if Self.isShortLinkOnly(text) { return nil }

        // 2. JSON（以 { 或 [ 开头，或能整体解析成 JSON）
        if let parsed = Self.parseJSON(text) { return parsed }

        // 3. 纯文本「歌名 - 歌手」
        let entries = Self.parseLines(text)
        guard !entries.isEmpty else { return nil }
        return .entries(entries, title: nil)
    }

    /// 提取歌单链接（用于把分享文案里粘贴的整段文字转成干净的 URL）
    static func firstLink(in text: String) -> String? {
        let patterns = [
            #"https?://[^\s，。;；、]+"#,
            #"music\.163\.com[^\s，。;；、]*"#,
            #"y\.qq\.com[^\s，。;；；、]*"#,
            #"kugou\.com[^\s，。;；、]*"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let range = Range(match.range, in: text) {
                return String(text[range])
            }
        }
        return nil
    }

    /// 只带短链、没有可解析 ID 的输入
    static func isShortLinkOnly(_ text: String) -> Bool {
        let lower = text.lowercased()
        let isShort = lower.contains("163cn.tv") || lower.contains("v.music.163.com")
        guard isShort else { return false }
        return firstInt(in: text, patterns: [#"id=(\d+)"#, #"playlist/(\d+)"#]) == nil
    }

    private static func platformSource(in text: String) -> PlaylistImportSource? {
        let lower = text.lowercased()
        if lower.contains("163.com") || lower.contains("music.163") || lower.contains("y.music.163")
            || lower.contains("163cn.tv") || lower.contains("music.163.cn") {
            if let id = firstInt(in: text, patterns: [#"playlist\?id=(\d+)"#, #"playlist/(\d+)"#, #"[?&]id=(\d+)"#]) {
                return .netease(id: id)
            }
            return nil
        }
        if lower.contains("y.qq.com") || lower.contains("qq.com/n/ryqq") || lower.contains("c6.y.qq.com") {
            if let id = firstInt(in: text, patterns: [#"disstid=(\d+)"#, #"playlist/(\d+)"#, #"[?&]id=(\d+)"#, #"taoge/(\d+)"#]) {
                return .qq(id: id)
            }
            return nil
        }
        if lower.contains("kugou.com") {
            if let id = firstInt(in: text, patterns: [#"special/single/(\d+)"#, #"specialid=(\d+)"#, #"listid=(\d+)"#, #"(\d+)"#]) {
                return .kugou(id: id)
            }
            return nil
        }
        // 「分享 XXX 的歌单」这类文案里常常只有 xx 位数字 ID
        if let id = firstInt(in: text, patterns: [#"playlist[/=](\d+)"#, #"disstid[=:](\d+)"#, #"id[=:](\d+)"#]) {
            return .netease(id: id)
        }

        // 纯数字：按歌单 ID 处理，优先网易云（Moumusic 的默认行为）
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, trimmed.allSatisfy({ $0.isNumber }), let id = Int(trimmed), id > 0 {
            return .netease(id: id)
        }
        return nil
    }

    private static func firstInt(in text: String, patterns: [String]) -> Int? {
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  match.numberOfRanges > 1,
                  let range = Range(match.range(at: 1), in: text),
                  let value = Int(text[range]) else { continue }
            return value
        }
        return nil
    }

    static func parseLines(_ text: String) -> [PlaylistImportEntry] {
        text.components(separatedBy: .newlines).compactMap { raw in
            var line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { return nil }
            // 去掉常见的序号前缀：1. 2、3)
            line = line.replacingOccurrences(of: #"^\d+[.、）\)]\s*"#, with: "", options: .regularExpression)
            guard !line.isEmpty else { return nil }
            let separators = [" - ", " – ", " — ", "\t", "／", " -", "- ", "/"]
            for separator in separators {
                if let range = line.range(of: separator) {
                    let name = String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                    let artist = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty {
                        return PlaylistImportEntry(name: name, artist: artist)
                    }
                }
            }
            return PlaylistImportEntry(name: line, artist: "")
        }
    }

    static func parseJSON(_ text: String) -> PlaylistImportSource? {
        guard let data = text.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) else { return nil }

        var title: String?
        var array: [Any] = []

        if let list = root as? [Any] {
            array = list
        } else if let dict = root as? [String: Any] {
            title = dict["name"] as? String ?? dict["title"] as? String ?? dict["playlistName"] as? String
            if let playlist = dict["playlist"] as? [String: Any] {
                title = title ?? playlist["name"] as? String
                array = playlist["tracks"] as? [Any] ?? []
            }
            if array.isEmpty, let data = dict["data"] as? [String: Any] {
                // QQ 音乐分享 JSON 常见结构：data.disslist
                title = title ?? data["dissname"] as? String
                array = data["songlist"] as? [Any] ?? data["disslist"] as? [Any] ?? []
            }
            if array.isEmpty {
                for key in ["songs", "tracks", "list", "musicList", "songlist", "data"] {
                    if let list = dict[key] as? [Any] { array = list; break }
                }
            }
        }

        let entries: [PlaylistImportEntry] = array.compactMap { item in
            guard let item = item as? [String: Any] else { return nil }
            let name = (item["name"] ?? item["title"] ?? item["songName"] ?? item["songname"] ?? item["songname_new"]) as? String ?? ""
            guard !name.isEmpty else { return nil }
            var artist = ""
            if let single = (item["artist"] ?? item["singer"] ?? item["singername"] ?? item["author"]) as? String {
                artist = single
            } else if let list = (item["artists"] ?? item["ar"] ?? item["singers"] ?? item["singer"]) as? [Any] {
                artist = list.compactMap { value -> String? in
                    if let dict = value as? [String: Any] { return dict["name"] as? String }
                    return value as? String
                }.joined(separator: " ")
            }
            return PlaylistImportEntry(name: name, artist: artist)
        }

        guard !entries.isEmpty else { return nil }
        return .entries(entries, title: title)
    }

    // MARK: 执行导入

    /// 完整导入流程：解析 → 抓取/匹配 → 写入本地歌单。
    /// - Parameters:
    ///   - preferredName: 用户在界面上填写的歌单名（留空时用解析出的名字或平台默认名）
    ///   - progress: 进度文案回调（已在主线程）
    func run(
        text: String,
        preferredName: String,
        progress: @escaping (String) -> Void
    ) async throws -> PlaylistImportSummary {
        guard let source = parse(text) else {
            throw text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? PlaylistImportError.emptyInput
                : PlaylistImportError.unrecognized
        }

        var playlistName = preferredName.trimmingCharacters(in: .whitespacesAndNewlines)
        var songs: [Song] = []
        var requested = 0
        var matched = 0
        var unmatched = 0

        switch source {
        case .netease(let id):
            progress(sonicoveLocalized("正在读取网易云歌单…", "Loading NetEase playlist…"))
            do {
                songs = try await NetEaseAPI.shared.playlistTracks(id: id)
                // 部分歌单（尤其含灰色/VIP 曲目）在 eapi 详情里只回传少量曲目，
                // 这里用公开歌单接口补全，避免“导入成功但只有几首”。
                if songs.isEmpty {
                    songs = try await Self.neteaseLegacyPlaylistTracks(id: id)
                }
            } catch {
                // 登录态失效或接口异常时再回退到免登录接口，而不是直接失败。
                if let fallback = try? await Self.neteaseLegacyPlaylistTracks(id: id), !fallback.isEmpty {
                    songs = fallback
                } else {
                    throw PlaylistImportError.fetchFailed(error.localizedDescription)
                }
            }
            if playlistName.isEmpty {
                playlistName = sonicoveLocalized("导入歌单 · 网易云 \(id)", "Imported Playlist · NetEase \(id)")
            }
            requested = songs.count
            matched = songs.count

        case .qq(let id):
            progress(sonicoveLocalized("正在读取 QQ 音乐歌单…", "Loading QQ Music playlist…"))
            do {
                songs = try await QQMusicAPI.shared.playlistSongs(listID: id)
            } catch {
                let message = error.localizedDescription
                throw PlaylistImportError.fetchFailed(
                    sonicoveLocalized(
                        "\(message)（QQ 歌单需要在「我的 → 账号」里先登录 QQ 音乐）",
                        "\(message) (sign in to QQ Music under Profile → Accounts first)"
                    )
                )
            }
            if playlistName.isEmpty {
                playlistName = sonicoveLocalized("导入歌单 · QQ音乐 \(id)", "Imported Playlist · QQ Music \(id)")
            }
            requested = songs.count
            matched = songs.count

        case .kugou:
            // 酷狗分享链接里的 listid 需要登录态与额外签名才能解析曲目，
            // 这里明确提示而不是静默失败，用户可改用 JSON / 文本列表。
            throw PlaylistImportError.unsupportedPlatform("酷狗音乐")

        case .entries(let entries, let title):
            requested = entries.count
            if playlistName.isEmpty {
                playlistName = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            }
            if playlistName.isEmpty {
                playlistName = sonicoveLocalized("导入的歌单", "Imported Playlist")
            }
            for (index, entry) in entries.enumerated() {
                progress(sonicoveLocalized(
                    "正在匹配 \(index + 1)/\(entries.count)：\(entry.name)",
                    "Matching \(index + 1)/\(entries.count): \(entry.name)"
                ))
                if let song = await match(entry) {
                    songs.append(song)
                    matched += 1
                } else {
                    unmatched += 1
                }
                // 少量间隔，避免搜索接口被限流
                try? await Task.sleep(nanoseconds: 160_000_000)
            }
        }

        // 同一首歌（同平台同 ID）只保留一次
        var seen = Set<String>()
        let uniqueSongs = songs.filter { song in
            seen.insert(song.identityKey).inserted
        }

        guard !uniqueSongs.isEmpty else {
            throw PlaylistImportError.emptyPlaylist
        }

        progress(sonicoveLocalized("正在写入本地歌单…", "Saving to local playlists…"))
        let playlist = LocalLibraryStore.shared.createPlaylist(name: playlistName)
        let added = LocalLibraryStore.shared.addSongs(uniqueSongs, to: playlist.id)

        return PlaylistImportSummary(
            playlistName: playlistName,
            playlistID: playlist.id,
            requestedCount: requested,
            addedCount: added,
            matchedCount: min(matched, uniqueSongs.count),
            unmatchedCount: unmatched
        )
    }

    /// 免登录的公开歌单接口：`/api/playlist/detail` 一次最多返回 1000 首，
    /// 与 App 内 eapi 详情互补，专门用来兜住导入时的空结果。
    static func neteaseLegacyPlaylistTracks(id: Int) async throws -> [Song] {
        guard let url = URL(string: "https://music.163.com/api/playlist/detail?id=\(id)&n=1000") else {
            throw PlaylistImportError.fetchFailed("歌单地址无效")
        }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        request.setValue("https://music.163.com", forHTTPHeaderField: "Referer")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw PlaylistImportError.fetchFailed("接口返回异常")
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PlaylistImportError.fetchFailed("返回内容无法解析")
        }
        let playlist = json["result"] as? [String: Any] ?? [:]
        let tracks = playlist["tracks"] as? [[String: Any]] ?? []
        return tracks.compactMap(Song.init(json:))
    }

    /// 无平台 ID 的条目：按「歌名 + 歌手」搜索，取最接近的一首。
    private func match(_ entry: PlaylistImportEntry) async -> Song? {
        let keyword = [entry.name, entry.artist]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard let candidates = try? await NetEaseAPI.shared.search(keyword: keyword, limit: 6),
              !candidates.isEmpty else { return nil }

        let wantedName = Self.normalized(entry.name)
        let wantedArtist = Self.normalized(entry.artist)

        if let exact = candidates.first(where: { Self.normalized($0.name) == wantedName }) {
            return exact
        }
        if let fuzzy = candidates.first(where: { Self.normalized($0.name).contains(wantedName) && wantedName.count > 1 }) {
            // 歌名能对上时，再优先挑歌手也对得上的版本，避免翻唱
            if !wantedArtist.isEmpty,
               let sameArtist = candidates.first(where: {
                   Self.normalized($0.name).contains(wantedName) && Self.normalized($0.artists).contains(wantedArtist)
               }) {
                return sameArtist
            }
            return fuzzy
        }
        return candidates.first
    }

    static func normalized(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "（", with: "(")
            .replacingOccurrences(of: "）", with: ")")
            .replacingOccurrences(of: "《", with: "")
            .replacingOccurrences(of: "》", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - 导入界面

struct PlaylistImportSheet: View {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.dismiss) private var dismiss

    @State private var input = ""
    @State private var playlistName = ""
    @State private var working = false
    @State private var progressText = ""
    @State private var errorText: String?
    @State private var showFileImporter = false
    @State private var resultText: String?

    var body: some View {
        SonicoveNavigationStack {
            ZStack {
                GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(sonicoveLocalized("粘贴歌单链接或歌曲列表", "Paste a playlist link or song list"))
                                    .font(SonicoveFont.appFont(17, .bold))
                                    .foregroundStyle(Color.sonicoveLabel)
                                Text(hintText)
                                    .font(SonicoveFont.appFont(12))
                                    .foregroundStyle(Color.sonicoveComment)
                                    .fixedSize(horizontal: false, vertical: true)

                                ZStack(alignment: .topLeading) {
                                    if input.isEmpty {
                                        Text(sonicoveLocalized("例如 https://music.163.com/#/playlist?id=123456", "e.g. https://music.163.com/#/playlist?id=123456"))
                                            .font(SonicoveFont.appFont(13))
                                            .foregroundStyle(Color.sonicoveComment)
                                            .padding(.top, 8)
                                            .padding(.leading, 5)
                                            .allowsHitTesting(false)
                                    }
                                    TextEditor(text: $input)
                                        .font(SonicoveFont.appFont(13))
                                        .frame(minHeight: 150)
                                        .sonicoveScrollContentBackgroundHidden()
                                        .autocapitalization(.none)
                                        .disableAutocorrection(true)
                                }
                                .padding(6)
                                .background {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(Color.sonicoveGlassFill.opacity(0.35))
                                }

                                TextField(sonicoveLocalized("歌单名称（可留空）", "Playlist name (optional)"), text: $playlistName)
                                    .font(SonicoveFont.appFont(14))
                                    .textFieldStyle(.plain)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .background {
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(Color.sonicoveGlassFill.opacity(0.35))
                                    }
                            }
                        }

                        if let errorText {
                            Text(errorText)
                                .font(SonicoveFont.appFont(13))
                                .foregroundStyle(Color.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if let resultText {
                            Text(resultText)
                                .font(SonicoveFont.appFont(13))
                                .foregroundStyle(Color.sonicoveLabel)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if working {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text(progressText)
                                    .font(SonicoveFont.appFont(12))
                                    .foregroundStyle(Color.sonicoveComment)
                                    .lineLimit(2)
                            }
                        }

                        HStack(spacing: 10) {
                            GlassButton(title: sonicoveLocalized("选择文件", "Choose File"), systemName: "doc") {
                                showFileImporter = true
                            }
                            GlassButton(
                                title: working
                                    ? sonicoveLocalized("正在导入…", "Importing…")
                                    : sonicoveLocalized("导入", "Import"),
                                systemName: "square.and.arrow.down",
                                prominent: true
                            ) {
                                Task { await runImport() }
                            }
                            .disabled(working)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity)
                }
                .sonicoveScrollIndicatorsHidden()
            }
            .navigationTitle(sonicoveLocalized("导入歌单", "Import Playlist"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(sonicoveLocalized("关闭", "Close")) { dismiss() }
                        .foregroundStyle(Color.sonicoveAmber)
                }
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.json, .plainText, .text],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) {
                    input = text
                    errorText = nil
                } else {
                    errorText = sonicoveLocalized("读取文件失败", "Failed to read the file")
                }
            case .failure(let error):
                errorText = error.localizedDescription
            }
        }
    }

    private var hintText: String {
        sonicoveLocalized(
            "支持网易云 / QQ音乐歌单分享链接，也支持歌单 JSON 和每行「歌名 - 歌手」的文本列表。导入后只写入本机的本地歌单，不会改动平台账号里的歌单。",
            "Supports NetEase and QQ Music playlist links, playlist JSON, or one song per line as \"name - artist\". Songs are saved to this device only."
        )
    }

    private func runImport() async {
        guard !working else { return }
        SonicoveHaptics.tap()
        working = true
        errorText = nil
        resultText = nil
        progressText = sonicoveLocalized("准备中…", "Preparing…")
        do {
            let summary = try await PlaylistLinkImporter.shared.run(
                text: input,
                preferredName: playlistName
            ) { text in
                progressText = text
            }
            working = false
            ToastCenter.shared.show(sonicoveLocalized(
                "已导入「\(summary.playlistName)」\(summary.addedCount) 首",
                "Imported \(summary.addedCount) songs into \"\(summary.playlistName)\""
            ))
            if summary.unmatchedCount > 0 {
                resultText = sonicoveLocalized(
                    "成功 \(summary.addedCount) 首，另有 \(summary.unmatchedCount) 首没匹配到原曲。",
                    "Added \(summary.addedCount); \(summary.unmatchedCount) songs could not be matched."
                )
            } else {
                dismiss()
            }
        } catch {
            working = false
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            errorText = message
        }
    }
}
