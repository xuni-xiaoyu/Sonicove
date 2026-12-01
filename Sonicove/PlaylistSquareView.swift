import SwiftUI

/// 独立的歌单广场页，主页和这里共用各平台默认推荐接口。
struct PlaylistSquareView: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var player: PlayerManager
    @Environment(\.sonicoveUsesSharedRootBackdrop) private var usesSharedRootBackdrop
    @ObservedObject private var platformPrefs = PlatformPreferenceStore.shared

    @AppStorage("sonicove.playlistSquareSource") private var playlistSourceRaw = SearchProvider.netease.rawValue
    @AppStorage("sonicove.uiStyle") private var uiStyleRaw = SonicoveUIStyle.liquid.rawValue
    @State private var playlists: [Playlist] = []
    /// 当前平台的热门歌曲（图一底部的歌曲列表）
    @State private var hotSongs: [Song] = []
    @State private var hotSongsLoading = false
    @State private var showHotDownload = false
    @State private var selectedCategory = PlaylistSquareCategory.all.id
    @State private var categories: [PlaylistSquareCategory] = [.all]
    @State private var searchText = ""
    @State private var searchResults: [Playlist] = []
    @State private var isSearching = false
    @State private var isSearchLoading = false
    @State private var searchTask: Task<Void, Never>?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var expanded = false
    @State private var loadRequestID = UUID()
    /// 已经完成过首屏加载：返回本页时不再重新请求，避免页面跳动
    @State private var didCompleteInitialLoad = false
    @State private var isRefreshingAll = false
    /// 下拉刷新的轮次：每次刷新取下一批分类歌单，避免总是同样内容
    @State private var refreshRound = 0
    @State private var neteaseHasMore = false
    @State private var neteaseOffset = 0
    @State private var isLoadingMore = false
    @State private var showPlaylistPlatformMenu = false
    @State private var showProfile = false

    private let neteasePageSize = 30

    // 分类请求通过 /playlist/list 的 cat 参数区分内容。
    private let neteaseCategories = [
        "全部", "推荐歌单", "精品歌单", "官方", "华语", "流行", "摇滚", "民谣", "电子",
        "轻音乐", "说唱", "爵士", "古典", "影视原声", "ACG", "古风", "怀旧", "治愈",
        "放松", "伤感", "快乐", "学习", "工作", "运动", "驾车", "夜晚"
    ]

    private var isNativeClean: Bool {
        SonicoveUIStyle(rawValue: uiStyleRaw) == .nativeClean
    }

    private var providers: [SearchProvider] {
        platformPrefs.enabledSearchProviders
    }

    private var source: SearchProvider {
        guard let saved = SearchProvider(rawValue: playlistSourceRaw), providers.contains(saved) else {
            return providers.first ?? .netease
        }
        return saved
    }

    /// 直接显示全部歌单，不再需要「展开全部」
    private var visiblePlaylists: [Playlist] {
        playlists
    }

    /// Keep the original adaptive catalogue layout on iPad. The later two-column
    /// large-card treatment is retained for iPhone, where it was introduced.
    private var usesIPadCatalogueLayout: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    var body: some View {
        let _ = theme.accent
        SonicoveNavigationStack {
            ZStack {
                if !usesSharedRootBackdrop {
                    GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
                }

                VStack(spacing: 0) {
                    headerTitle
                        .padding(.horizontal, 20)
                        .padding(.top, 6)
                        .padding(.bottom, 10)
                        .background(alignment: .top) {
                            // 顶部柔化过渡：向下滚动时标题与内容不再直接压叠，
                            // 同时不引入额外的玻璃层（保持轻量）。
                            LinearGradient(
                                colors: [
                                    Color.sonicoveBackground.opacity(isNativeClean ? 0.94 : 0.62),
                                    Color.sonicoveBackground.opacity(0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .frame(height: 78)
                            .ignoresSafeArea(edges: .top)
                            .allowsHitTesting(false)
                        }

                    ScrollView {
                        SonicoveScrollOffsetReader()
                        LazyVStack(alignment: .leading, spacing: 18) {
                            Button {
                                Task { await refreshAll() }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "arrow.down")
                                        .font(.system(size: 11, weight: .bold))
                                    Text(sonicoveLocalized("下拉刷新 · 点这里也可以", "Pull down to refresh · or tap here"))
                                        .font(SonicoveFont.appFont(11))
                                }
                                .foregroundStyle(Color.sonicoveComment.opacity(0.8))
                                .frame(maxWidth: .infinity)
                                .padding(.top, 2)
                            }
                            .buttonStyle(.plain)

                            // 图二：只保留「推荐 / 最热 / 最新 / 华语…」分类胶囊
                            if categories.count > 1 {
                                categoryChips
                            }

                            if isSearching && isSearchLoading {
                                playlistLoadingGrid
                            } else if isSearching {
                                searchGrid
                            } else if isLoading && playlists.isEmpty {
                                playlistLoadingGrid
                            } else if let errorMessage, playlists.isEmpty {
                                ErrorStateView(message: errorMessage) {
                                    Task { await load(force: true) }
                                }
                                .frame(minHeight: 220)
                            } else if playlists.isEmpty {
                                EmptyStateView(icon: "music.note.list", text: emptyText)
                                    .frame(maxWidth: .infinity, minHeight: 220)
                            } else {
                                Text(sonicoveLocalized("官方推荐歌单", "Official playlists"))
                                    .font(SonicoveFont.appFont(22, .bold))
                                    .foregroundStyle(Color.sonicoveLabel)
                                playlistRail
                                if source == .netease {
                                    neteaseLoadMoreFooter
                                }
                            }

                            if !hotSongs.isEmpty {
                                hotSongsSection
                            }

                            Color.clear.frame(height: 100)
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 2)
                    }
                    .sonicoveScrollIndicatorsHidden()
                    .sonicovePullToRefresh {
                        await refreshAll()
                    }
                }
            }
            .task(id: source.rawValue) {
                // 返回本页时不重复请求：只有首次进入或切换平台才走完整加载
                guard !didCompleteInitialLoad else { return }
                await loadCategories()
                await load(force: false)
                await loadHotSongs()
                didCompleteInitialLoad = true
            }
            .onChange(of: selectedCategory) { _ in
                Task { await load(force: false) }
            }
            .onReceive(platformPrefs.changes) { _ in
                if !providers.contains(source) {
                    playlistSourceRaw = (providers.first ?? .netease).rawValue
                    playlists = []
                }
            }
            .onChange(of: searchText) { value in
                if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, isSearching {
                    clearSearch()
                }
            }
            .navigationBarHidden(true)
        }
        .overlay(alignment: .topLeading) {
            if showPlaylistPlatformMenu {
                ZStack(alignment: .topLeading) {
                    Color.black.opacity(0.001)
                        .ignoresSafeArea()
                        .onTapGesture {
                            withAnimation(.easeOut(duration: 0.16)) {
                                showPlaylistPlatformMenu = false
                            }
                        }
                    SonicovePlatformMenu(
                        providers: providers,
                        current: source,
                        onSelect: { provider in
                            withAnimation(.easeOut(duration: 0.16)) {
                                showPlaylistPlatformMenu = false
                            }
                            selectSource(provider)
                        },
                        onDismiss: {
                            withAnimation(.easeOut(duration: 0.16)) {
                                showPlaylistPlatformMenu = false
                            }
                        }
                    )
                    .padding(.leading, 16)
                    .padding(.top, 58)
                }
            }
        }
        .sheet(isPresented: $showProfile) {
            ProfileView(forceHomeBackdrop: true)
                .environmentObject(theme)
                .environmentObject(auth)
                .environmentObject(player)
                .modifier(SonicoveProfileSheetBackground())
        }
        // 保留系统搜索栏，但让顶部导航区域随滚动内容透明化，歌单封面可以自然透出。
        .sonicoveHomeNavigationBarTransparent()
    }

    private var playlistColumns: [GridItem] {
        if usesIPadCatalogueLayout {
            return [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 16)]
        }
        return [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]
    }

    private var headerTitle: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 图二：左上角平台圆钮（点开切换平台）
            Button {
                guard providers.count > 1 else { return }
                SonicoveHaptics.tap()
                showPlaylistPlatformMenu = true
            } label: {
                SonicovePlatformBadge(provider: source)
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.92))
            .accessibilityLabel("切换平台")

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(sonicoveLocalized("精选", "Curated"))
                    .font(SonicoveFont.appFont(34, .bold))
                    .foregroundStyle(Color.sonicoveLabel)
                Spacer(minLength: 8)
                Button {
                    Task { await refreshAll() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.sonicoveLabel)
                        .frame(width: 36, height: 36)
                        .background { SonicoveGlass(shape: Circle(), forceLiquid: true) }
                }
                .buttonStyle(GlassPressButtonStyle(scale: 0.94))
                .accessibilityLabel("刷新")
                .offset(y: -2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func selectSource(_ provider: SearchProvider) {
        SonicoveHaptics.tap()
        guard source != provider else { return }
        playlistSourceRaw = provider.rawValue
        selectedCategory = PlaylistSquareCategory.all.id
        playlists = []
        categories = [.all]
        expanded = false
        resetNeteasePaging()
        loadRequestID = UUID()
        didCompleteInitialLoad = false
        clearSearch()
    }

    private var categoryChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(categories) { category in
                    Button {
                        guard selectedCategory != category.id else { return }
                        SonicoveHaptics.tap()
                        selectedCategory = category.id
                        playlists = []
                        expanded = false
                        resetNeteasePaging()
                        loadRequestID = UUID()
                    } label: {
                        Text(LocalizedStringKey(category.name))
                            .font(SonicoveFont.appFont(12, .medium))
                            .foregroundStyle(selectedCategory == category.id ? Color.white : Color.sonicoveComment)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7)
                            .background {
                                ZStack {
                                    SonicoveGlass(shape: Capsule(), forceLiquid: true)
                                    if selectedCategory == category.id {
                                        Capsule().fill(Color.sonicoveAmber.opacity(0.78))
                                    }
                                }
                            }
                    }
                    .buttonStyle(GlassPressButtonStyle(scale: 0.95))
                }
            }
        }
    }

    /// 图一：官方推荐歌单用横向滑动的卡片
    private var playlistRail: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(visiblePlaylists) { playlist in
                    NavigationLink(destination: PlaylistView(playlist: playlist)) {
                        railPlaylistCard(playlist)
                    }
                    .buttonStyle(GlassPressButtonStyle(scale: 0.97))
                }
            }
            .padding(.vertical, 2)
        }
        .sonicoveCompatScrollClipDisabled()
        .padding(.trailing, -20)
    }

    private func railPlaylistCard(_ playlist: Playlist) -> some View {
        let width = min(UIScreen.main.bounds.width * 0.44, 180)
        return VStack(alignment: .leading, spacing: 8) {
            CoverImage(url: playlist.coverURL, size: width, cornerRadius: 12)
                .frame(width: width, height: width)
                .overlay(alignment: .topTrailing) {
                    if playlist.playCount > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 9, weight: .bold))
                            Text(formatPlaylistPlayCount(playlist.playCount))
                                .font(SonicoveFont.appFont(11, .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.black.opacity(0.42)))
                        .padding(7)
                    }
                }
            Text(playlist.name)
                .font(SonicoveFont.appFont(14, .semibold))
                .foregroundStyle(Color.sonicoveLabel)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: width, alignment: .leading)
            Text(playlist.creatorName.isEmpty ? sourceDisplayName(playlist.source) : playlist.creatorName)
                .font(SonicoveFont.appFont(12))
                .foregroundStyle(Color.sonicoveComment)
                .lineLimit(1)
                .frame(width: width, alignment: .leading)
        }
        .frame(width: width, alignment: .leading)
    }

    /// 图一底部：平台热门歌曲 + 批量下载
    private var hotSongsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(source.rawValue) 热门歌曲")
                .font(SonicoveFont.appFont(22, .bold))
                .foregroundStyle(Color.sonicoveLabel)
                .padding(.top, 6)
            HStack(spacing: 8) {
                Text("\(hotSongs.count) 首歌曲")
                    .font(SonicoveFont.appFont(13, .medium))
                    .foregroundStyle(Color.sonicoveComment)
                Spacer(minLength: 8)
                Button {
                    SonicoveHaptics.tap()
                    showHotDownload = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text("批量下载")
                            .font(SonicoveFont.appFont(13, .semibold))
                    }
                    .foregroundStyle(Color.sonicoveAmber)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.sonicoveAmber.opacity(0.14)))
                }
                .buttonStyle(GlassPressButtonStyle(scale: 0.96))
            }
            LazyVStack(spacing: 0) {
                ForEach(Array(hotSongs.enumerated()), id: \.element.identityKey) { index, song in
                    SongCell(song: song, glassRow: false) {
                        player.play(songs: hotSongs, startAt: index)
                    }
                }
            }
            .sheet(isPresented: $showHotDownload) {
                DownloadSheet(songs: hotSongs, title: "\(source.rawValue) 热门歌曲")
            }
        }
    }

    private var playlistGrid: some View {
        LazyVGrid(
            columns: playlistColumns,
            alignment: .center,
            spacing: usesIPadCatalogueLayout ? 18 : 20
        ) {
            ForEach(visiblePlaylists) { playlist in
                NavigationLink(destination: PlaylistView(playlist: playlist)) {
                    if usesIPadCatalogueLayout {
                        playlistCard(playlist, showsContainer: false)
                    } else {
                        largePlaylistCard(playlist)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .buttonStyle(GlassPressButtonStyle(scale: 0.97))
            }
        }
    }

    private var playlistSearchField: some View {
        SonicoveUnifiedSearchField(
            text: $searchText,
            placeholder: sonicoveLocalized("搜索歌单", "Search playlists"),
            isSearching: isSearchLoading,
            onClear: { clearSearch() },
            onSubmit: { _ in submitSearch() }
        )
    }

    private var playlistLoadingGrid: some View {
        LazyVGrid(
            columns: playlistColumns,
            alignment: .center,
            spacing: usesIPadCatalogueLayout ? 18 : 20
        ) {
            ForEach(0..<6, id: \.self) { index in
                VStack(alignment: usesIPadCatalogueLayout ? .leading : .center, spacing: usesIPadCatalogueLayout ? 7 : 8) {
                    SonicoveShimmerSkeleton(cornerRadius: isNativeClean ? 14 : 16)
                        .aspectRatio(1, contentMode: .fit)
                    SonicoveShimmerSkeleton(cornerRadius: 5)
                        .frame(height: 12)
                        .frame(maxWidth: index.isMultiple(of: 3) ? 112 : 138, alignment: usesIPadCatalogueLayout ? .leading : .center)
                    SonicoveShimmerSkeleton(cornerRadius: 5)
                        .frame(width: 86, height: 10)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minHeight: 220)
    }

    private func playlistCard(_ playlist: Playlist, showsContainer: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            CoverImage(url: playlist.coverURL, size: 150, cornerRadius: isNativeClean ? 14 : 16)
            Text(playlist.name)
                .font(SonicoveFont.appFont(13, .medium))
                .foregroundStyle(Color.sonicoveLabel)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            HStack(spacing: 5) {
                if playlist.playCount > 0 {
                    Label(formatPlaylistPlayCount(playlist.playCount), systemImage: "play.fill")
                }
                if playlist.trackCount > 0 {
                    if playlist.playCount > 0 { Text("·") }
                    Text(sonicoveSongCountText(playlist.trackCount))
                }
                if !playlist.creatorName.isEmpty {
                    if playlist.trackCount > 0 {
                        Text("·")
                    }
                    Text(playlist.creatorName)
                        .lineLimit(1)
                }
            }
            .font(SonicoveFont.appFont(10.5))
            .foregroundStyle(Color.sonicoveComment)
            .opacity(playlist.trackCount > 0 || !playlist.creatorName.isEmpty ? 1 : 0)
            .frame(height: 14, alignment: .leading)
        }
        .frame(width: 150, alignment: .leading)
        .padding(isNativeClean || source == .netease ? 0 : 8)
        .background {
            if showsContainer {
                if !isNativeClean {
                    SonicoveGlass(shape: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private func largePlaylistCard(_ playlist: Playlist) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            CoverImage(url: playlist.coverURL, size: 160, cornerRadius: 10)
                .aspectRatio(1, contentMode: .fit)
                .overlay(alignment: .topTrailing) {
                    if playlist.playCount > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 9, weight: .bold))
                            Text(formatPlaylistPlayCount(playlist.playCount))
                                .font(SonicoveFont.appFont(11, .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.black.opacity(0.42)))
                        .padding(7)
                    }
                }
            Text(playlist.name)
                .font(SonicoveFont.appFont(14, .semibold))
                .foregroundStyle(Color.sonicoveLabel)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(playlist.creatorName.isEmpty ? sourceDisplayName(playlist.source) : playlist.creatorName)
                .font(SonicoveFont.appFont(12))
                .foregroundStyle(Color.sonicoveComment)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func sourceDisplayName(_ source: SongSource) -> String {
        switch source {
        case .netease: return "网易云"
        case .qq: return "QQ音乐"
        case .kugou: return "酷狗"
        case .kuwo: return "酷我"
        case .migu: return "咪咕"
        case .qishui: return "汽水"
        }
    }

    private func formatPlaylistPlayCount(_ count: Int) -> String {
        if count >= 100_000_000 { return String(format: "%.1f亿", Double(count) / 100_000_000) }
        if count >= 10_000 { return String(format: "%.1f万", Double(count) / 10_000) }
        return "\(count)"
    }

    private var searchGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(sonicoveLocalized("歌单搜索结果", "Playlist search results"))
                .font(SonicoveFont.appFont(14, .semibold))
                .foregroundStyle(Color.sonicoveLabel)
            if searchResults.isEmpty {
                EmptyStateView(icon: "magnifyingglass", text: sonicoveLocalized("没有找到相关歌单", "No matching playlists found"))
            } else {
                LazyVGrid(
                    columns: playlistColumns,
                    alignment: .center,
                    spacing: usesIPadCatalogueLayout ? 18 : 20
                ) {
                    ForEach(searchResults) { playlist in
                        NavigationLink(destination: PlaylistView(playlist: playlist)) {
                            if usesIPadCatalogueLayout {
                                playlistCard(playlist)
                            } else {
                                largePlaylistCard(playlist)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                        .buttonStyle(GlassPressButtonStyle(scale: 0.97))
                    }
                }
            }
        }
    }

    private var expandButton: some View {
        Button {
            SonicoveHaptics.select()
            withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) {
                expanded.toggle()
            }
        } label: {
            HStack(spacing: 6) {
                Text(expanded
                     ? sonicoveLocalized("收起歌单", "Collapse playlists")
                     : sonicoveLocalized("展开全部（\(playlists.count)）", "Show all (\(playlists.count))"))
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
            }
            .font(SonicoveFont.appFont(13, .semibold))
            .foregroundStyle(Color.sonicoveAmber)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background {
                if isNativeClean {
                    Capsule().fill(Color.primary.opacity(0.045))
                } else {
                    SonicoveGlass(shape: Capsule())
                }
            }
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.97))
    }

    @ViewBuilder
    private var neteaseLoadMoreFooter: some View {
        if isLoadingMore {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .tint(Color.sonicoveAmber)
        } else if neteaseHasMore {
            Button {
                SonicoveHaptics.tap()
                Task { await loadMoreNetease() }
            } label: {
                Text(sonicoveLocalized("加载更多", "Load more"))
                    .font(SonicoveFont.appFont(13, .semibold))
                    .foregroundStyle(Color.sonicoveAmber)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// 任务取消类错误（下拉刷新、切页很常见）不算加载失败
    static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled { return true }
        return nsError.localizedDescription == "已取消" || nsError.localizedDescription.lowercased() == "cancelled"
    }

    private var emptyText: String {
        switch source {
        case .netease: return sonicoveLocalized("推荐歌单暂时没有内容", "No NetEase playlists available")
        case .qq: return sonicoveLocalized("QQ音乐热门歌单暂时没有内容", "No QQ Music playlists available")
        case .kugou: return sonicoveLocalized("酷狗歌单广场暂时没有内容", "No Kugou playlists available")
        case .kuwo, .migu, .qishui: return sonicoveLocalized("歌单暂时没有内容", "No playlists available")
        }
    }

    @MainActor
    private func load(force: Bool) async {
        let requestedID = loadRequestID
        let requestedSource = source
        let category = selectedCategoryInfo
        let loggedIn = source == .netease && auth.isLoggedIn
        let cache = PlaylistSquareCache.shared

        // 网易云精选内容必须以当前分类的实时响应为准，不能把旧分类缓存回填到新分类。
        if requestedSource != .netease,
           !force,
           let entry = cache.entry(provider: requestedSource, category: category, loggedIn: loggedIn),
           isCurrent(requestedID, source: requestedSource, categoryID: category.id) {
            playlists = entry.playlists
            if requestedSource == .netease {
                neteaseHasMore = entry.hasMore
                neteaseOffset = entry.nextOffset
            }
            expanded = false
            errorMessage = nil
            isLoading = false
            if cache.isFresh(entry), !SonicoveNetworkStatus.shared.isReachable { return }
        }

        isLoading = true
        errorMessage = nil
        expanded = false
        do {
            let loadedPlaylists: [Playlist]
            var hasMore = false
            var nextOffset = 0
            switch requestedSource {
            case .netease:
                let page = try await loadNeteaseCategory(
                    category.name,
                    offset: refreshOffset(force: force, category: category)
                )
                loadedPlaylists = page.playlists
                hasMore = page.hasMore
                nextOffset = page.nextOffset
            case .qq:
                if category.id == PlaylistSquareCategory.all.id {
                    // 刷新时换关键词，避免每次都返回同一批热歌歌单
                    let keyword = refreshKeyword(category: category, force: force)
                    if let keyword,
                       let searched = try? await QQMusicAPI.shared.searchPlaylists(keyword: keyword, limit: 30),
                       !searched.isEmpty {
                        loadedPlaylists = searched
                    } else {
                        loadedPlaylists = try await QQMusicAPI.shared.hotPlaylists(limit: 18)
                    }
                } else {
                    loadedPlaylists = try await QQMusicAPI.shared.playlists(categoryID: category.remoteID ?? 10000000, limit: 30)
                }
            case .kugou:
                if category.id == PlaylistSquareCategory.all.id {
                    let keyword = refreshKeyword(category: category, force: force)
                    if let keyword,
                       let searched = try? await AdditionalCatalogSearchAPI.searchKugouPlaylists(keyword: keyword, limit: 30),
                       !searched.isEmpty {
                        loadedPlaylists = searched
                    } else {
                        loadedPlaylists = try await KugouMusicAPI.shared.recommendPlaylists(limit: 12)
                    }
                } else {
                    loadedPlaylists = try await KugouMusicAPI.shared.playlists(categoryID: category.remoteID ?? 0, limit: 30)
                }
            case .kuwo:
                loadedPlaylists = try await AdditionalCatalogSearchAPI.searchKuwoPlaylists(
                    keyword: refreshKeyword(category: category, force: force) ?? (category.name == "全部" ? "热门" : category.name),
                    limit: 30
                )
            case .migu:
                loadedPlaylists = try await AdditionalCatalogSearchAPI.searchMiguPlaylists(
                    keyword: refreshKeyword(category: category, force: force) ?? (category.name == "全部" ? "热门" : category.name),
                    limit: 30
                )
            case .qishui:
                loadedPlaylists = (try? await QishuiService.searchPlaylists(
                    keyword: refreshKeyword(category: category, force: force) ?? (category.name == "全部" ? "热门" : category.name),
                    limit: 30
                )) ?? []
            }
            guard isCurrent(requestedID, source: requestedSource, categoryID: category.id) else { return }
            playlists = loadedPlaylists
            if requestedSource == .netease {
                neteaseHasMore = hasMore
                neteaseOffset = nextOffset
            }
            SonicoveLogger.shared.log(
                "歌单广场分类加载完成：平台=\(requestedSource.rawValue) 分类=\(category.name) 数量=\(loadedPlaylists.count) 首个ID=\(loadedPlaylists.first?.id ?? 0)",
                level: .info
            )
            if loadedPlaylists.isEmpty {
                SonicoveLogger.shared.log(
                    "歌单广场返回空内容：平台=\(requestedSource.rawValue) 分类=\(category.name)，保留空状态供用户重试",
                    level: .warn
                )
            }
            if requestedSource != .netease {
                cache.save(
                    loadedPlaylists,
                    provider: requestedSource,
                    category: category,
                    loggedIn: loggedIn,
                    hasMore: hasMore,
                    nextOffset: nextOffset
                )
            }
        } catch {
            guard isCurrent(requestedID, source: requestedSource, categoryID: category.id) else { return }
            if Self.isCancellation(error) {
                isLoading = false
                return
            }
            errorMessage = error.localizedDescription
            SonicoveLogger.shared.log(
                "歌单广场加载失败：平台=\(requestedSource.rawValue) 分类=\(category.name) error=\(error.localizedDescription)",
                level: .warn
            )
        }
        if isCurrent(requestedID, source: requestedSource, categoryID: category.id) {
            isLoading = false
        }
    }

    private func isCurrent(_ requestID: UUID, source requestedSource: SearchProvider, categoryID: String) -> Bool {
        requestID == loadRequestID && requestedSource == source && categoryID == selectedCategory
    }

    private var selectedCategoryInfo: PlaylistSquareCategory {
        categories.first(where: { $0.id == selectedCategory }) ?? .all
    }

    /// 刷新时轮换的搜索关键词（让各平台的「全部」分类每次都能换一批内容）
    private func refreshKeyword(category: PlaylistSquareCategory, force: Bool) -> String? {
        guard force, category.id == PlaylistSquareCategory.all.id else { return nil }
        let keywords = ["热门", "新歌", "华语", "抖音热歌", "粤语", "欧美", "民谣"]
        return keywords[refreshRound % keywords.count]
    }

    /// 下拉刷新时按轮次取下一批歌单；普通进入仍是第一页
    private func refreshOffset(force: Bool, category: PlaylistSquareCategory) -> Int {
        guard force, category.id == PlaylistSquareCategory.all.id else { return 0 }
        return max(0, refreshRound % 5) * 18
    }

    private func loadNeteaseCategory(_ category: String, offset: Int) async throws -> PlaylistSquarePage {
        switch category {
        case "推荐歌单":
            let page = try await FeaturedPlaylistAPI.recommended(limit: 100)
            SonicoveLogger.shared.log("精选页请求：推荐歌单 endpoint=/personalized/playlist 数量=\(page.playlists.count)", level: .debug)
            return page
        case "精品歌单":
            let page = try await FeaturedPlaylistAPI.highQuality(category: "全部", limit: neteasePageSize, before: offset)
            SonicoveLogger.shared.log("精选页请求：精品歌单 endpoint=/playlist/highquality/list cursor=\(offset) 数量=\(page.playlists.count)", level: .debug)
            return page
        default:
            let page = try await FeaturedPlaylistAPI.categoryPage(category: category, limit: neteasePageSize, offset: offset)
            SonicoveLogger.shared.log("精选页请求：分类=\(category) endpoint=/playlist/list offset=\(offset) 数量=\(page.playlists.count)", level: .debug)
            return page
        }
    }

    @MainActor
    private func loadMoreNetease() async {
        guard source == .netease, neteaseHasMore, !isLoading, !isLoadingMore, !isSearching else { return }
        let requestedID = loadRequestID
        let category = selectedCategoryInfo
        let offset = neteaseOffset
        isLoadingMore = true
        defer {
            if isCurrent(requestedID, source: .netease, categoryID: category.id) {
                isLoadingMore = false
            }
        }

        do {
            let page = try await loadNeteaseCategory(category.name, offset: offset)
            guard isCurrent(requestedID, source: .netease, categoryID: category.id) else { return }
            var existing = Set(playlists.map(\.id))
            let newItems = page.playlists.filter { existing.insert($0.id).inserted }
            playlists.append(contentsOf: newItems)
            neteaseOffset = page.nextOffset
            neteaseHasMore = page.hasMore && !newItems.isEmpty
        } catch {
            guard isCurrent(requestedID, source: .netease, categoryID: category.id) else { return }
            neteaseHasMore = false
            SonicoveLogger.shared.log("网易云歌单广场加载下一页失败：分类=\(category.name) offset=\(offset) error=\(error.localizedDescription)", level: .warn)
        }
    }

    @MainActor
    private func resetNeteasePaging() {
        neteaseOffset = 0
        neteaseHasMore = false
        isLoadingMore = false
    }

    /// 加载当前平台的热门歌曲（发现页底部歌曲列表）
    /// 从顶部下拉刷新：歌单与热门歌曲一起重拉，刷新期间保留旧内容不闪空白
    @MainActor
    private func refreshAll() async {
        guard !isRefreshingAll else { return }
        isRefreshingAll = true
        defer { isRefreshingAll = false }
        SonicoveHaptics.tap()
        // 下拉刷新：真正重新请求，成功后整体替换；失败保留旧内容
        resetNeteasePaging()
        expanded = false
        refreshRound += 1
        await load(force: true)
        await loadHotSongs(force: true)
        ToastCenter.shared.show(sonicoveLocalized("已刷新", "Refreshed"))
    }

    @MainActor
    private func loadHotSongs(force: Bool = false) async {
        guard !hotSongsLoading else { return }
        hotSongsLoading = true
        defer { hotSongsLoading = false }
        let requested = source
        var loaded: [Song] = []
        switch requested {
        case .netease:
            loaded = (try? await NetEaseAPI.shared.search(keyword: sonicoveLocalized("热门歌曲", "Hot Songs"), limit: 30)) ?? []
        case .qq:
            loaded = (try? await QQMusicAPI.shared.recommendSongs(limit: 30)) ?? []
        case .kugou:
            loaded = (try? await KugouMusicAPI.shared.searchSongs(keyword: sonicoveLocalized("热门歌曲", "Hot Songs"), limit: 30)) ?? []
        case .kuwo:
            loaded = (try? await AdditionalCatalogSearchAPI.searchKuwo(keyword: sonicoveLocalized("热门歌曲", "Hot Songs"), limit: 30)) ?? []
        case .migu:
            loaded = (try? await AdditionalCatalogSearchAPI.searchMigu(keyword: sonicoveLocalized("热门歌曲", "Hot Songs"), limit: 30)) ?? []
        case .qishui:
            loaded = (try? await QishuiService.searchSongs(keyword: sonicoveLocalized("热门歌曲", "Hot Songs"), limit: 30)) ?? []
        }
        guard requested == source else { return }
        // 网络失败或返回空时保留上一次的列表，避免刷新后 30 首消失
        if !loaded.isEmpty || force {
            hotSongs = loaded.isEmpty ? hotSongs : loaded
        }
        SonicoveLogger.shared.log("发现页热门歌曲：平台=\(requested.rawValue) 数量=\(loaded.count)", level: loaded.isEmpty ? .warn : .info)
    }

    @MainActor
    private func loadCategories() async {
        let requestedSource = source
        let loadedCategories: [PlaylistSquareCategory]
        do {
            switch requestedSource {
            case .netease:
                loadedCategories = neteaseCategories.map { name in
                    PlaylistSquareCategory(
                        id: name == "全部" ? PlaylistSquareCategory.all.id : "netease-\(name)",
                        name: name,
                        remoteID: nil
                    )
                }
            case .qq:
                loadedCategories = try await QQMusicAPI.shared.playlistCategories()
            case .kugou:
                loadedCategories = try await KugouMusicAPI.shared.playlistCategories()
            case .kuwo, .migu, .qishui:
                // 附加平台没有官方分类接口，用固定关键词提供常用分类
                let names = ["全部", "华语", "流行", "摇滚", "民谣", "电子", "古典", "英文"]
                loadedCategories = names.map { name in
                    PlaylistSquareCategory(
                        id: name == "全部" ? PlaylistSquareCategory.all.id : "\(requestedSource.rawValue)-\(name)",
                        name: name,
                        remoteID: nil
                    )
                }
            }
        } catch {
            loadedCategories = [.all]
        }
        guard requestedSource == source else {
            return
        }
        // 平台分类里本身可能带「全部」，与本地占位重复，这里按 id / 名称去重
        var seenIDs = Set<String>()
        var seenNames = Set<String>()
        var deduped: [PlaylistSquareCategory] = []
        for category in loadedCategories {
            let nameKey = category.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !seenIDs.contains(category.id), !seenNames.contains(nameKey) else { continue }
            seenIDs.insert(category.id)
            seenNames.insert(nameKey)
            deduped.append(category)
        }
        categories = deduped
        if !categories.contains(where: { $0.id == selectedCategory }) {
            selectedCategory = PlaylistSquareCategory.all.id
        }
    }

    @MainActor
    private func submitSearch() {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        searchTask?.cancel()
        guard !keyword.isEmpty else {
            clearSearch()
            return
        }

        isSearching = true
        isSearchLoading = true
        searchResults = []
        searchTask = Task {
            let requestedSource = source
            let results: [Playlist]
            switch source {
            case .netease:
                results = (try? await NetEaseAPI.shared.searchPlaylists(keyword: keyword, limit: 30)) ?? []
            case .qq:
                results = (try? await QQMusicAPI.shared.searchPlaylists(keyword: keyword, limit: 30)) ?? []
            case .kugou:
                // 酷狗歌单搜索接口不稳定，分类浏览保持可用。
                results = []
            case .kuwo:
                results = (try? await AdditionalCatalogSearchAPI.searchKuwoPlaylists(keyword: keyword, limit: 30)) ?? []
            case .migu:
                results = (try? await AdditionalCatalogSearchAPI.searchMiguPlaylists(keyword: keyword, limit: 30)) ?? []
            case .qishui:
                results = (try? await QishuiService.searchPlaylists(keyword: keyword, limit: 30)) ?? []
            }
            guard !Task.isCancelled, requestedSource == source else { return }
            searchResults = results
            isSearchLoading = false
        }
    }

    @MainActor
    private func clearSearch() {
        searchTask?.cancel()
        searchTask = nil
        searchText = ""
        searchResults = []
        isSearching = false
        isSearchLoading = false
    }
}
