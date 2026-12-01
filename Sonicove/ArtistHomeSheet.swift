import SwiftUI

// MARK: - 歌手主页（点击播放器顶部歌手名跳转：热门歌曲 + 专辑）

@MainActor
struct ArtistHomeSheet: View {

    /// 当前页面可下载的歌曲（与「播放全部」使用同一份列表）
    private var playlistSongsForDownload: [Song] { displayedHotSongs }

    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var player: PlayerManager
    @Environment(\.dismiss) private var dismiss
    let artistName: String
    var artistSource: SongSource = .netease
    var artistID: String?
    /// 从已有导航栈推入时不再创建嵌套 NavigationStack，也不应用 sheet 专用修饰器。
    var embeddedInNavigation = false

    init(artist: Artist, embeddedInNavigation: Bool = false) {
        self.artistName = artist.name
        self.artistSource = artist.source
        self.artistID = artist.id
        self.embeddedInNavigation = embeddedInNavigation
        _artist = State(initialValue: artist)
    }

    init(artistName: String, artistSource: SongSource = .netease, embeddedInNavigation: Bool = false) {
        self.artistName = artistName
        self.artistSource = artistSource
        self.artistID = nil
        self.embeddedInNavigation = embeddedInNavigation
        _artist = State(initialValue: nil)
    }

    @State private var artist: Artist?
    @State private var hotSongs: [Song] = []
    @State private var albums: [Album] = []
    @State private var albumsLoading = false
    @State private var albumsError: String?
    @State private var loading = true
    @State private var errorMessage: String?
    @State private var searchText = ""
    @State private var selectedAlbum: Album?
    @State private var loadTask: Task<Void, Never>?
    @State private var showDownload = false
    @ObservedObject private var artistFavorites = ArtistFavoritesStore.shared

    private var cacheKey: String {
        let identity = artistID?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? artistName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "\(artistSource.rawValue):\(identity)"
    }

    /// 专辑专用的缓存键（和专辑详情页共用同一份 ArtistAlbumCache）。
    private var albumCacheKey: ArtistAlbumCache.ArtistKey {
        ArtistAlbumCache.ArtistKey(name: artist?.name ?? artistName, id: artistID)
    }

    var body: some View {
        Group {
            if embeddedInNavigation {
                artistPage
            } else {
                SonicoveNavigationStack { artistPage }
                    .modifier(SonicoveSheetModifier(detents: [.large], dragIndicator: true))
            }
        }
        .onAppear {
            loadTask?.cancel()
            loadTask = Task { await load() }
        }
        .onDisappear {
            loadTask?.cancel()
        }
        .sheet(item: $selectedAlbum) { album in
            AlbumDetailView(album: album)
                .environmentObject(player)
                .environmentObject(theme)
        }
    }

    @ViewBuilder
    private var artistPage: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                // 歌手页沿用主页壁纸，不受“同步到全部页面”开关影响。
                GlassBackdrop(customColor: theme.customBackground, homeMode: true)

                Group {
                    if loading {
                        artistLoadingState
                    } else if let errorMessage {
                        ErrorStateView(message: errorMessage) {
                            Task { await load() }
                        }
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                artistHeader
                                actionRow
                                searchField
                                hotSongsSection
                                albumsSection
                            }
                            .padding(.top, geo.safeAreaInsets.top + 56)
                            .padding(.bottom, 170)
                        }
                        .sonicoveScrollIndicatorsHidden()
                    }
                }

                // 返回圆钮（参考图：左上角独立圆钮）
                BackCircleButton()
                    .padding(.leading, 16)
                    .padding(.top, geo.safeAreaInsets.top + 4)
            }
            .ignoresSafeArea(edges: .top)
        }
        .navigationBarHidden(true)
        .navigationBarBackButtonHidden(true)
    }

    /// 头像 + 名字 + 首数/专辑数
    private var artistHeader: some View {
        HStack(alignment: .center, spacing: 16) {
            SonicoveAvatarView(remoteURL: artist?.coverURL, size: 108)
                .background(Color.sonicoveGlassFill, in: Circle())
                .clipShape(Circle())
                .shadow(color: .black.opacity(0.18), radius: 12, y: 6)

            VStack(alignment: .leading, spacing: 6) {
                Text(artist?.name ?? artistName)
                    .font(SonicoveFont.appFont(26, .bold))
                    .foregroundStyle(Color.sonicoveLabel)
                    .lineLimit(2)
                    .truncationMode(.tail)
                Text(sonicoveLocalized(
                    "\(hotSongs.count) 首歌曲 · \(albums.count) 张专辑",
                    "\(hotSongs.count) songs · \(albums.count) albums"
                ))
                .font(SonicoveFont.appFont(13))
                .foregroundStyle(Color.sonicoveComment)
                .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
    }

    /// 红色「播放热门」+ 心形收藏歌手
    private var actionRow: some View {
        HStack(spacing: 12) {
            Button {
                SonicoveHaptics.tap()
                guard !displayedHotSongs.isEmpty else { return }
                player.play(songs: displayedHotSongs, startAt: 0)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 16, weight: .bold))
                    Text(sonicoveLocalized("播放热门", "Play top songs"))
                        .font(SonicoveFont.appFont(17, .bold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(Capsule().fill(Color.sonicoveAmber))
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.97))
            .disabled(displayedHotSongs.isEmpty)

            Button {
                let nowFavorite = ArtistFavoritesStore.shared.toggle(
                    name: artist?.name ?? artistName,
                    source: artistSource,
                    id: artist?.id ?? artistID
                )
                ToastCenter.shared.show(nowFavorite
                    ? sonicoveLocalized("已收藏歌手", "Artist saved")
                    : sonicoveLocalized("已取消收藏", "Removed"))
            } label: {
                Image(systemName: isArtistFavorite ? "heart.fill" : "heart")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(isArtistFavorite ? Color.sonicoveAmber : Color.sonicoveLabel)
                    .frame(width: 52, height: 52)
                    .background { SonicoveGlass(shape: Circle(), forceLiquid: true) }
                    .contentShape(Circle())
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.94))
            .accessibilityLabel(isArtistFavorite ? "取消收藏歌手" : "收藏歌手")
        }
        .padding(.horizontal, 16)
    }

    private var isArtistFavorite: Bool {
        ArtistFavoritesStore.shared.isFavorite(
            name: artist?.name ?? artistName,
            source: artistSource,
            id: artist?.id ?? artistID
        )
    }

    /// 返回按钮下面的搜索框（图一要求保留「搜索歌手歌曲」）
    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.sonicoveComment)
            TextField(sonicoveLocalized("搜索歌手歌曲", "Search artist songs"), text: $searchText)
                .font(SonicoveFont.appFont(14))
                .autocorrectionDisabled()
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.sonicoveComment)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .background { Capsule().fill(Color.sonicoveLabel.opacity(0.06)) }
        .padding(.horizontal, 16)
    }

    private var artistLoadingState: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    SonicoveShimmerSkeleton(cornerRadius: 36)
                        .frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 9) {
                        SonicoveShimmerSkeleton(cornerRadius: 6)
                            .frame(width: 150, height: 18)
                        SonicoveShimmerSkeleton(cornerRadius: 5)
                            .frame(width: 180, height: 12)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)

                SonicoveShimmerSkeleton(cornerRadius: 7)
                    .frame(width: 86, height: 18)
                    .padding(.horizontal, 16)

                HStack(spacing: 10) {
                    SonicoveShimmerSkeleton(cornerRadius: 16)
                        .frame(height: 38)
                    SonicoveShimmerSkeleton(cornerRadius: 16)
                        .frame(height: 38)
                }
                .padding(.horizontal, 16)

                SonicoveSongRowsLoadingState(rowCount: 8, coverSize: 40, showsRank: true, horizontalPadding: 16)
            }
            .padding(.top, 6)
            .padding(.bottom, 170)
        }
        .sonicoveScrollIndicatorsHidden()
    }

    private var hotSongsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(sonicoveLocalized("热门单曲", "Top songs"))
                .font(SonicoveFont.appFont(20, .bold))
                .foregroundStyle(Color.sonicoveLabel)
                .padding(.horizontal, 16)

            HStack(spacing: 8) {
                Text(sonicoveLocalized("\(displayedHotSongs.count) 首歌曲", "\(displayedHotSongs.count) songs"))
                    .font(SonicoveFont.appFont(13, .medium))
                    .foregroundStyle(Color.sonicoveComment)
                Spacer(minLength: 8)
                Button {
                    SonicoveHaptics.tap()
                    showDownload = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text(sonicoveLocalized("批量下载", "Download all"))
                            .font(SonicoveFont.appFont(13, .semibold))
                    }
                    .foregroundStyle(Color.sonicoveAmber)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.sonicoveAmber.opacity(0.14)))
                }
                .buttonStyle(GlassPressButtonStyle(scale: 0.96))
                .disabled(displayedHotSongs.isEmpty)
            }
            .padding(.horizontal, 16)

            if hotSongs.isEmpty {
                Text(sonicoveLocalized("暂无歌曲", "No songs yet"))
                    .font(SonicoveFont.appFont(13))
                    .foregroundStyle(Color.sonicoveComment)
                    .padding(.horizontal, 16)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(displayedHotSongs.enumerated()), id: \.element.identityKey) { index, song in
                        Button {
                            SonicoveHaptics.tap()
                            player.play(songs: displayedHotSongs, startAt: index)
                        } label: {
                            HStack(spacing: 12) {
                                CoverImage(url: song.coverURL, song: song, size: 48, cornerRadius: 8)
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(song.name)
                                            .font(SonicoveFont.appFont(15, .semibold))
                                            .foregroundStyle(Color.sonicoveLabel)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                        if song.isVIP {
                                            Text("VIP")
                                                .font(SonicoveFont.appFont(9, .bold))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1.5)
                                                .background(Capsule().fill(Color(red: 0.93, green: 0.25, blue: 0.22)))
                                        }
                                    }
                                    Text(song.artists.isEmpty ? song.album : song.artists)
                                        .font(SonicoveFont.appFont(12))
                                        .foregroundStyle(Color.sonicoveComment)
                                        .lineLimit(1)
                                }
                                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                                Text(song.formattedDuration)
                                    .font(SonicoveFont.appFont(11))
                                    .foregroundStyle(Color.sonicoveComment)
                            }
                            .padding(.vertical, 7)
                            .padding(.horizontal, 16)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                player.playNext(song)
                            } label: {
                                Label("下一首播放", systemImage: "text.line.first.and.arrowtriangle.forward")
                            }
                            Button {
                                player.play(songs: displayedHotSongs, startAt: index)
                            } label: {
                                Label("立即播放", systemImage: "play.fill")
                            }
                        }
                    }
                }
                .sheet(isPresented: $showDownload) {
                    DownloadSheet(songs: displayedHotSongs, title: artist?.name ?? artistName)
                }
            }
        }
    }

    private var displayedHotSongs: [Song] {
        let kw = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !kw.isEmpty else { return hotSongs }
        return hotSongs.filter { song in
            song.name.lowercased().contains(kw)
                || song.artists.lowercased().contains(kw)
                || song.album.lowercased().contains(kw)
        }
    }

    private var albumsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            if albumsLoading && albums.isEmpty {
                albumSectionTitle("专辑")
                albumShelfLoadingState
            } else if let albumsError, albums.isEmpty {
                albumSectionTitle("专辑")
                albumShelfErrorState(albumsError)
            } else if albums.isEmpty {
                albumSectionTitle("专辑")
                Text("暂无该歌手的专辑")
                    .font(SonicoveFont.appFont(13))
                    .foregroundStyle(Color.sonicoveComment)
                    .padding(.horizontal, 16)
            } else {
                albumShelf(title: "专辑", albums: studioAlbums)
                albumShelf(title: "EP 与单曲", albums: epsAndSingles)
            }
        }
    }

    private func albumSectionTitle(_ text: String) -> some View {
        Text(text)
            .font(SonicoveFont.appFont(17, .bold))
            .foregroundStyle(Color.sonicoveLabel)
            .padding(.horizontal, 16)
    }

    /// 专辑区骨架：只在没有缓存可渲染时出现，命中缓存时不闪空白。
    private var albumShelfLoadingState: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(0..<3, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 6) {
                    SonicoveShimmerSkeleton(cornerRadius: 12)
                        .frame(height: 100)
                    SonicoveShimmerSkeleton(cornerRadius: 5)
                        .frame(width: 76, height: 11)
                }
            }
        }
        .padding(.horizontal, 16)
    }

    private func albumShelfErrorState(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.sonicoveComment)
            Text(message)
                .font(SonicoveFont.appFont(12))
                .foregroundStyle(Color.sonicoveComment)
                .lineLimit(2)
            Spacer(minLength: 0)
            Button {
                SonicoveHaptics.tap()
                Task {
                    let refreshed = await loadArtistAlbums()
                    if !refreshed.isEmpty { albums = refreshed }
                }
            } label: {
                Text("重试")
                    .font(SonicoveFont.appFont(12, .semibold))
                    .foregroundStyle(Color.sonicoveAmber)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
    }

    /// 网易云返回的专辑列表同时包含正式专辑、EP 和单曲。
    /// 其它平台没有稳定的类型字段时，沿用曲目数量做兼容分类。
    private var studioAlbums: [Album] {
        albums.filter { ($0.trackCount ?? 2) > 1 }
    }

    private var epsAndSingles: [Album] {
        albums.filter { ($0.trackCount ?? 2) <= 1 }
    }

    @ViewBuilder
    private func albumShelf(title: String, albums: [Album]) -> some View {
        if !albums.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(SonicoveFont.appFont(17, .bold))
                    .foregroundStyle(Color.sonicoveLabel)
                    .padding(.horizontal, 16)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 124), spacing: 10)], spacing: 12) {
                    ForEach(albums) { album in
                        Button {
                            openAlbum(album)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                CoverImage(url: album.coverURL, size: 112, cornerRadius: 12)
                                    .frame(maxWidth: .infinity)
                                Text(album.name)
                                    .font(SonicoveFont.appFont(12, .medium))
                                    .foregroundStyle(Color.sonicoveLabel)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                if let count = album.trackCount {
                                    Text(sonicoveSongCountText(count))
                                        .font(SonicoveFont.appFont(10))
                                        .foregroundStyle(Color.sonicoveComment)
                                }
                            }
                            .padding(7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background { SonicoveSurface(shape: RoundedRectangle(cornerRadius: 16, style: .continuous)) }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
            }
        }
    }

    private func openAlbum(_ album: Album) {
        SonicoveHaptics.tap()
        selectedAlbum = album
    }

    private func load() async {
        let cache = ArtistHomeCache.shared
        let cachedEntry = cache.cached(for: cacheKey)
        // 二级缓存：专辑列表同步命中时先渲染，重新进入不会闪空白。
        let cachedAlbums = ArtistAlbumCache.shared.cachedAlbums(for: albumCacheKey, platform: artistSource)
        if let cached = cachedEntry {
            artist = cached.artist ?? artist
            hotSongs = songsCreditedToCurrentArtist(cached.songs)
            albums = cached.albums.isEmpty ? cachedAlbums : cached.albums
            loading = false
            errorMessage = nil
            if cache.isFresh(cached), !SonicoveNetworkStatus.shared.isReachable {
                return
            }
        } else if cachedAlbums.isEmpty {
            loading = true
        } else {
            // 只有专辑缓存命中也先出页面，歌曲区随后补上。
            albums = cachedAlbums
            loading = false
        }
        errorMessage = nil
        albumsError = nil
        if artistSource == .qq {
            await loadQQArtist()
        } else if artistSource == .kugou {
            await loadKugouArtist()
        } else if artistSource == .kuwo || artistSource == .migu {
            await loadAdditionalCatalogArtist()
        } else {
            await loadNetEaseArtist()
        }
        // A transient catalog response must never replace a visible cached page with
        // empty sections. Keep the last successful section independently while the
        // other section refreshes in the background.
        if let cached = cachedEntry {
            if hotSongs.isEmpty, !cached.songs.isEmpty {
                hotSongs = songsCreditedToCurrentArtist(cached.songs)
            }
            if albums.isEmpty, !cached.albums.isEmpty {
                albums = cached.albums
            }
            if albums.isEmpty, !cachedAlbums.isEmpty {
                albums = cachedAlbums
            }
            if artist == nil {
                artist = cached.artist
            }
        } else if albums.isEmpty, !cachedAlbums.isEmpty {
            albums = cachedAlbums
        }
        if !hotSongs.isEmpty || !albums.isEmpty {
            cache.save(artist: artist, songs: hotSongs, albums: albums, for: cacheKey)
        }
        loading = false
        if !hotSongs.isEmpty || !albums.isEmpty { errorMessage = nil }
    }

    private func loadNetEaseArtist() async {
        do {
            let id: Int
            if let artistID, let parsed = Int(artistID.replacingOccurrences(of: "netease-", with: "")), parsed > 0 {
                id = parsed
            } else {
                let artists = try await NetEaseAPI.shared.searchArtists(keyword: artistName, limit: 5)
                guard let first = artists.first else {
                    errorMessage = "未找到歌手「\(artistName)」"
                    loading = false
                    return
                }
                artist = first
                id = Int(first.id.replacingOccurrences(of: "netease-", with: "")) ?? 0
            }
            async let songsTask = (try? NetEaseAPI.shared.artistHotSongs(artistID: id, limit: 300)) ?? []
            async let albumsTask = loadArtistAlbums(idHint: "netease-\(id)")
            let fetchedSongs = await songsTask
            if !fetchedSongs.isEmpty {
                hotSongs = fetchedSongs
            }
            // 接口异常时兜底：分页搜索补全歌手歌曲（避免再次退回 30 首）。
            if fetchedSongs.isEmpty {
                var fallback: [Song] = []
                for offset in stride(from: 0, to: 300, by: 30) {
                    let page = (try? await NetEaseAPI.shared.search(keyword: artistName, limit: 30, offset: offset)) ?? []
                    if page.isEmpty { break }
                    fallback.append(contentsOf: page)
                    if page.count < 30 { break }
                }
                if !fallback.isEmpty {
                    hotSongs = fallback
                }
            }
            persistLoadedContent()
            let fetchedAlbums = await albumsTask
            if !fetchedAlbums.isEmpty {
                self.albums = fetchedAlbums
            }
            loading = false
        } catch {
            errorMessage = error.localizedDescription
            loading = false
        }
    }

    /// QQ 歌手：优先用歌手 mid 拉热门歌曲，失败则按歌手名搜索 QQ 歌曲（保证不是网易云数据）
    private func loadQQArtist() async {
        async let albumsTask = loadArtistAlbums()
        var mid: String? = nil
        if let artistID, !artistID.hasPrefix("qq-") {
            mid = artistID
        } else if let first = (try? await QQMusicAPI.shared.searchArtists(keyword: artistName, limit: 5))?.first {
            artist = first
            mid = first.id
        }
        var songs = (try? await QQMusicAPI.shared.artistHotSongs(mid: mid, name: artistName, limit: 300)) ?? []
        if songs.isEmpty {
            var fallback: [Song] = []
            for offset in stride(from: 0, to: 300, by: 30) {
                let page = (try? await QQMusicAPI.shared.searchSongs(keyword: artistName, limit: 30, offset: offset)) ?? []
                if page.isEmpty { break }
                fallback.append(contentsOf: page)
                if page.count < 30 { break }
            }
            var seen = Set<String>()
            songs = fallback.filter { seen.insert($0.identityKey).inserted }
        }
        if !songs.isEmpty {
            hotSongs = songs
        }
        persistLoadedContent()
        let fetchedAlbums = await albumsTask
        if !fetchedAlbums.isEmpty {
            albums = fetchedAlbums
        }
        loading = false
    }

    /// 酷狗歌手主页优先走作者歌曲接口，再补 `singer/song` 和综合搜索结果，
    /// 避免部分歌手页只停在首批 19 首。
    private func loadKugouArtist() async {
        async let albumsTask = loadArtistAlbums()
        let resolvedArtist: Artist?
        if let artistID,
           !artistID.isEmpty,
           !artistID.hasPrefix("qq-") {
            let rawID = artistID.replacingOccurrences(of: "kugou-", with: "")
            resolvedArtist = artist ?? Artist(id: rawID, name: artistName, coverURL: nil, source: .kugou)
        } else {
            resolvedArtist = (try? await KugouMusicAPI.shared.searchArtists(keyword: artistName, limit: 10))?.first
        }
        if let resolvedArtist {
            artist = resolvedArtist
        }
        var songs: [Song] = []
        var primarySongs: [Song] = []
        if let resolvedArtist,
           !resolvedArtist.id.isEmpty,
           !resolvedArtist.id.hasPrefix("qq-") {
            var seen = Set<String>()
            let pageSize = 100
            let maxSongs = 1_000
            for page in 1...(maxSongs / pageSize) {
                let batch = (try? await KugouMusicAPI.shared.artistSongs(
                    authorID: resolvedArtist.id,
                    page: page,
                    limit: pageSize
                )) ?? []
                if batch.isEmpty { break }
                let before = songs.count
                for song in batch where seen.insert(song.identityKey).inserted {
                    songs.append(song)
                    primarySongs.append(song)
                    if songs.count >= maxSongs { break }
                }
                if songs.count >= maxSongs || songs.count == before {
                    break
                }
            }
        }

        // The author endpoint has historically returned only 19 rows for some
        // accounts/charts. Supplement a short result with paged song search.
        if songs.count < 100 {
            async let exact = KugouMusicAPI.shared.searchSongs(keyword: artistName, limit: 300)
            async let works = KugouMusicAPI.shared.searchSongs(keyword: "\(artistName) 歌曲", limit: 300)
            let candidates = [
                (try? await exact) ?? [],
                (try? await works) ?? [],
            ]
            var seen = Set(songs.map(\.identityKey))
            for song in candidates.flatMap({ $0 }) {
                guard seen.insert(song.identityKey).inserted else { continue }
                songs.append(song)
            }
        }

        if songs.isEmpty {
            async let exact = KugouMusicAPI.shared.searchSongs(keyword: artistName, limit: 300)
            async let hot = KugouMusicAPI.shared.searchSongs(keyword: "\(artistName) 热门", limit: 200)
            async let works = KugouMusicAPI.shared.searchSongs(keyword: "\(artistName) 歌曲", limit: 200)
            let batches = [
                (try? await exact) ?? [],
                (try? await hot) ?? [],
                (try? await works) ?? [],
            ]
            var seen = Set<String>()
            songs = batches.flatMap { $0 }.filter { song in
                seen.insert(song.identityKey).inserted
            }
        }

        if !songs.isEmpty {
            hotSongs = songs
        }
        if songs.isEmpty, !primarySongs.isEmpty {
            hotSongs = primarySongs
        }
        if !hotSongs.isEmpty {
            hotSongs = Array(hotSongs.prefix(1_000))
        }
        persistLoadedContent()
        let fetchedAlbums = await albumsTask
        if !fetchedAlbums.isEmpty {
            albums = fetchedAlbums
        }
        SonicoveLogger.shared.log("酷狗歌手主页完成：artist=\(artistName) songs=\(hotSongs.count)", level: .debug)
        loading = false
    }

    /// 补充目录没有独立的歌手详情接口时，使用同源歌曲搜索构建歌手页，
    /// 不回退到其它平台，避免来源和封面错位。
    private func loadAdditionalCatalogArtist() async {
        async let albumsTask = loadArtistAlbums()
        if artist?.coverURL == nil {
            let candidates: [Artist]
            switch artistSource {
            case .kuwo:
                candidates = (try? await AdditionalCatalogSearchAPI.searchKuwoArtists(keyword: artistName, limit: 20)) ?? []
            case .migu:
                candidates = (try? await AdditionalCatalogSearchAPI.searchMiguArtists(keyword: artistName, limit: 20)) ?? []
            default:
                candidates = []
            }
            let normalizedName = artistName.trimmingCharacters(in: .whitespacesAndNewlines)
            if let resolved = candidates.first(where: { $0.name == normalizedName }) ?? candidates.first {
                artist = resolved
            }
        }
        let songs: [Song]
        switch artistSource {
        case .kuwo:
            songs = (try? await AdditionalCatalogSearchAPI.searchKuwo(keyword: artistName, limit: 100)) ?? []
        case .migu:
            songs = (try? await AdditionalCatalogSearchAPI.searchMigu(keyword: artistName, limit: 100)) ?? []
        default:
            songs = []
        }
        let fetchedSongs = songsCreditedToCurrentArtist(songs)
        if !fetchedSongs.isEmpty {
            hotSongs = fetchedSongs
        }
        persistLoadedContent()
        let fetchedAlbums = await albumsTask
        if !fetchedAlbums.isEmpty {
            albums = fetchedAlbums
        }
        if artist == nil {
            artist = Artist(
                id: artistID ?? "\(artistSource.rawValue)-\(artistName)",
                name: artistName,
                coverURL: fetchedSongs.first?.coverURL,
                source: artistSource
            )
        }
        loading = false
        if hotSongs.isEmpty { errorMessage = "未找到歌手「\(artistName)」" }
    }

    /// 专辑列表统一走 ArtistAlbumCache（和专辑详情页共用同一份缓存）：
    /// 未过期的缓存不再重复请求，拉取失败时沿用旧缓存并把错误交给「专辑」区块展示。
    private func loadArtistAlbums(idHint: String? = nil) async -> [Album] {
        let key = ArtistAlbumCache.ArtistKey(
            name: artist?.name ?? artistName,
            id: idHint ?? artist?.id ?? artistID
        )
        let cached = ArtistAlbumCache.shared.cachedAlbums(for: key, platform: artistSource)
        albumsLoading = true
        defer { albumsLoading = false }
        guard ArtistAlbumCache.shared.needsRefresh(for: key, platform: artistSource) else {
            albumsError = nil
            return cached
        }
        do {
            let fetched = try await ArtistAlbumCache.shared.load(for: key, platform: artistSource)
            albumsError = nil
            return fetched
        } catch {
            albumsError = error.localizedDescription
            SonicoveLogger.shared.log(
                "歌手专辑加载失败 artist=\(artistName) error=\(error.localizedDescription)",
                level: .warn
            )
            return cached
        }
    }

    private func normalizedArtistName(_ value: String) -> String {
        value
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
            .replacingOccurrences(of: "（", with: "(")
            .replacingOccurrences(of: "）", with: ")")
            .replacingOccurrences(of: #"[(].*?[)]"#, with: "", options: .regularExpression)
            .filter { !$0.isWhitespace && !$0.isPunctuation }
    }

    private func songsCreditedToCurrentArtist(_ songs: [Song]) -> [Song] {
        let expected = Set([artistName, artist?.name]
            .compactMap { $0 }
            .flatMap(artistNameTokens))
        guard !expected.isEmpty else { return songs }
        let matched = songs.filter { song in
            !expected.isDisjoint(with: Set(artistNameTokens(song.artists)))
        }
        return matched.isEmpty ? songs : matched
    }

    private func artistNameTokens(_ value: String) -> [String] {
        let separators = CharacterSet(charactersIn: "/／,，、&＆+＋|｜;；")
        return value
            .components(separatedBy: separators)
            .map(normalizedArtistName)
            .filter { !$0.isEmpty }
    }

    /// 歌曲列表先到时立即落盘，不能因为专辑请求较慢或用户返回上一页而丢掉
    /// 已经成功加载的歌手页内容。
    private func persistLoadedContent() {
        guard !hotSongs.isEmpty || !albums.isEmpty else { return }
        hotSongs = songsCreditedToCurrentArtist(hotSongs)
        ArtistHomeCache.shared.save(artist: artist, songs: hotSongs, albums: albums, for: cacheKey)
    }
}
