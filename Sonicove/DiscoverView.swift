import SwiftUI
import UIKit

private enum DiscoverRoute: Hashable {
    case topList(TopList)
    case playlist(Playlist)
    case album(Album)
    case artist(Artist)
    case qqTopList(QQTopInfo)
    case kugouTopList(KugouTopInfo)
    case dailySongs([Song])
}

struct DiscoverView: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var player: PlayerManager
    @Environment(\.sonicoveUsesSharedRootBackdrop) private var usesSharedRootBackdrop
    @ObservedObject private var platformPrefs = PlatformPreferenceStore.shared

    @State private var topLists: [TopList] = []
    @State private var dailySongs: [Song] = []
    @State private var newAlbums: [Album] = []
    @State private var topArtists: [Artist] = []
    @State private var personalized: [Playlist] = []

    @State private var loading = true
    @State private var errorMessage: String?
    @State private var navigationPath: [DiscoverRoute] = []
    @State private var legacyRoute: DiscoverRoute?
    @State private var recommendationActionLoading: String?
    @State private var showHomePlatformMenu = false
    /// 汽水音乐推荐页（独立于 SearchProvider 平台体系，走自己的账号与接口）
    @State private var showQishuiPage = false
    @State private var showProfile = false
    @State private var showSectionSort = false
    /// 主页「推荐歌曲」的批量下载面板
    @State private var showRecommendDownload = false
    /// 主页板块顺序（每日推荐 / 排行榜，可自定义）
    @State private var homeOrder = SectionOrderStore.load(SectionOrderStore.homeKey, defaults: SectionOrderStore.homeDefaults)

    /// 主页只保留每日推荐和排行榜；歌单广场位于独立底栏页面。
    private var availableSections: [String] { SectionOrderStore.homeDefaults }
    /// 首页数据源：记住上次选择，下次打开仍保持该平台（默认网易云）
    @AppStorage("sonicove.homeSource") private var homeSourceRaw = SearchProvider.netease.rawValue
    /// 每日推荐的旧版横向歌曲卡样式，默认使用新版推荐卡片。
    @AppStorage("sonicove.home.dailySongsListStyle") private var dailySongsListStyle = false
    @AppStorage("sonicove.homeGreetingText") private var homeGreetingText = ""
    @AppStorage("sonicove.homeGreetingSize") private var homeGreetingSize = 30.0
    @AppStorage("sonicove.homeGreetingHeight") private var homeGreetingHeight = 0.0
    @AppStorage("sonicove.homeGreetingColorHex") private var homeGreetingColorHex = ""
    @AppStorage("sonicove.homeGreetingLine1Size") private var homeGreetingLine1Size = 0.0
    @AppStorage("sonicove.homeGreetingLine2Size") private var homeGreetingLine2Size = 0.0
    @AppStorage("sonicove.homeGreetingLine3Size") private var homeGreetingLine3Size = 0.0
    @AppStorage("sonicove.homeGreetingLine1ColorHex") private var homeGreetingLine1ColorHex = ""
    @AppStorage("sonicove.homeGreetingLine2ColorHex") private var homeGreetingLine2ColorHex = ""
    @AppStorage("sonicove.homeGreetingLine3ColorHex") private var homeGreetingLine3ColorHex = ""
    @AppStorage("sonicove.homeGreetingLine1OffsetY") private var homeGreetingLine1OffsetY = 0.0
    @AppStorage("sonicove.homeGreetingLine2OffsetY") private var homeGreetingLine2OffsetY = 0.0
    @AppStorage("sonicove.homeGreetingLine3OffsetY") private var homeGreetingLine3OffsetY = 0.0
    @AppStorage("sonicove.homeGreetingLine1GradientStartHex") private var homeGreetingLine1GradientStartHex = ""
    @AppStorage("sonicove.homeGreetingLine2GradientStartHex") private var homeGreetingLine2GradientStartHex = ""
    @AppStorage("sonicove.homeGreetingLine3GradientStartHex") private var homeGreetingLine3GradientStartHex = ""
    @AppStorage("sonicove.homeGreetingLine1GradientEndHex") private var homeGreetingLine1GradientEndHex = ""
    @AppStorage("sonicove.homeGreetingLine2GradientEndHex") private var homeGreetingLine2GradientEndHex = ""
    @AppStorage("sonicove.homeGreetingLine3GradientEndHex") private var homeGreetingLine3GradientEndHex = ""
    @AppStorage("sonicove.homeGreetingGlowEnabled") private var homeGreetingGlowEnabled = false
    @AppStorage("sonicove.homeGreetingGlowIntensity") private var homeGreetingGlowIntensity = 0.45
    @AppStorage("sonicove.homeGreetingUnderline") private var homeGreetingUnderline = false
    @AppStorage("sonicove.homeGreetingGradient") private var homeGreetingGradient = false
    @AppStorage("sonicove.homeGreetingGradientStartHex") private var homeGreetingGradientStartHex = ""
    @AppStorage("sonicove.homeGreetingGradientEndHex") private var homeGreetingGradientEndHex = ""
    @AppStorage("sonicove.homeGreetingFont") private var homeGreetingFontName = ""
    @AppStorage("sonicove.homeHideUsername") private var homeHideUsername = false
    @AppStorage("sonicove.pauseHomeRendering") private var homeRenderingPaused = false
    @AppStorage("sonicove.homeHeaderHideSort") private var homeHeaderHideSort = false
    @AppStorage("sonicove.homeHeaderHideRefresh") private var homeHeaderHideRefresh = true
    @AppStorage("sonicove.homePlatformHintDismissed") private var homePlatformHintDismissed = false
    @AppStorage("sonicove.homeWallpaperBlur") private var homeWallpaperBlur = 0.0
    @AppStorage(PlatformPreferenceStore.hidePickerKey) private var hidePlatformPicker = false
    @AppStorage("sonicove.uiStyle") private var uiStyleRaw = SonicoveUIStyle.liquid.rawValue
    @AppStorage("sonicove.showSongVIPBadge") private var showSongVIPBadge = true
    private var homeProviders: [SearchProvider] { platformPrefs.enabledSearchProviders }
    /// 首页数据源：网易云 / QQ音乐（与搜索页同一控件样式）
    private var source: SearchProvider {
        guard let saved = SearchProvider(rawValue: homeSourceRaw), homeProviders.contains(saved) else {
            return homeProviders.first ?? .netease
        }
        return saved
    }
    private var isNativeClean: Bool { SonicoveUIStyle(rawValue: uiStyleRaw) == .nativeClean }

    @State private var qqTopLists: [QQTopInfo] = []
    @State private var kugouTopLists: [KugouTopInfo] = []
    /// 酷我 / 咪咕：用平台内「XX榜」歌单充当排行榜入口
    @State private var chartPlaylists: [Playlist] = []
    /// 排行榜展开状态：收起显示前 3，展开显示前 10
    @State private var ranksExpanded = false
    /// 歌单广场展开状态：收起显示前 6，展开显示全部
    @State private var playlistsExpanded = false
    /// 首页加载去重：SwiftUI 视图刷新时 .task 可能被重复触发，避免网络请求风暴。
    @State private var activeLoadKey: String?
    /// 当前请求令牌：登录切换触发强制刷新时，旧请求即使晚返回也不能覆盖新账号结果。
    @State private var activeLoadToken: UUID?
    @State private var lastLoadedKey = ""
    @State private var lastLoadedAt = Date.distantPast
    /// 登录后让对应平台绕过缓存重新拉取主页数据。
    @State private var forceHomeReload = false
    @State private var homeReloadToken = 0
    /// 首次启动免责声明：确认进入后若加载失败自动刷新
    @AppStorage("sonicove.disclaimerAccepted") private var disclaimerAccepted = false
    /// 网易云歌单广场当前分类（「全部」展示官方精品歌单）
    @State private var neteaseCat = "全部"
    /// 官方歌单分类列表
    @State private var playlistCats: [String] = []
    /// 网易云歌单广场搜索状态；搜索结果沿用现有歌单卡片和详情路由
    @State private var playlistSearchText = ""
    @State private var playlistSearchResults: [Playlist] = []
    @State private var playlistSearchActive = false
    @State private var playlistSearchLoading = false
    @State private var playlistSearchTask: Task<Void, Never>?

    init() {
        let savedRaw = UserDefaults.standard.string(forKey: "sonicove.homeSource")
            ?? SearchProvider.netease.rawValue
        let savedSource = SearchProvider(rawValue: savedRaw) ?? .netease
        let snapshot = DiscoverCache.shared.cached(for: savedSource)
        _topLists = State(initialValue: snapshot?.topLists ?? [])
        _dailySongs = State(initialValue: snapshot?.dailySongs ?? [])
        _newAlbums = State(initialValue: snapshot?.newAlbums ?? [])
        _topArtists = State(initialValue: snapshot?.topArtists ?? [])
        _personalized = State(initialValue: snapshot?.personalized ?? [])
        _qqTopLists = State(initialValue: snapshot?.qqTopLists ?? [])
        _kugouTopLists = State(initialValue: snapshot?.kugouTopLists ?? [])
        _loading = State(initialValue: snapshot == nil || snapshot?.isEmpty == true)
    }

    var body: some View {
        let _ = theme.accent
        SonicoveNavigationStackWithPath(path: $navigationPath) {
        ZStack {
            if !usesSharedRootBackdrop {
                // 主页背景：壁纸/背景色永远在发现页生效（homeMode），同步开启时其他页面也生效
                GlassBackdrop(customColor: theme.customBackground, homeMode: true, wallpaperBlur: CGFloat(homeWallpaperBlur))
            }
            // 实例级 UITabBar 清透风格（固定全透明，无需调节）
            TabBarAppearanceConfigurator()
            if #unavailable(iOS 16.0) {
                NavigationLink(
                    destination: discoverDestination(legacyRoute ?? .dailySongs([])),
                    isActive: Binding(
                        get: { legacyRoute != nil },
                        set: { if !$0 { legacyRoute = nil } }
                    )
                ) {
                    EmptyView()
                }
                .hidden()
            }
            ScrollView {
                SonicoveScrollOffsetReader()
                if !homeRenderingPaused {
                    ScrollViewReader { proxy in
                    VStack(alignment: .leading, spacing: isNativeClean ? 34 : 26) {
                        header
                        if let errorMessage {
                            ErrorStateView(message: errorMessage) {
                                Task { await load(force: true) }
                            }
                        } else if loading {
                            discoverLoadingState
                        } else {
                            // 板块按用户自定义顺序渲染（可拖拽排序）
                            ForEach(homeOrder.filter { availableSections.contains($0) }, id: \.self) { key in
                                switch key {
                                case "每日推荐":
                                    if !dailySongs.isEmpty {
                                        recommendSongsSection
                                            .sectionEntrance(delay: 0)
                                    }
                                case "新碟上架":
                                    if source != .qq, !newAlbums.isEmpty {
                                        newAlbumsSection
                                            .sectionEntrance(delay: 0.04)
                                    }
                                case "歌手":
                                    if source == .kugou || !topArtists.isEmpty {
                                        artistsSection
                                            .sectionEntrance(delay: 0.08)
                                    }
                                case "排行榜":
                                    if hasRankData { rankRailSection.sectionEntrance(delay: 0.12) }
                                default:
                                    EmptyView()
                                }
                            }
                        }
                    }
                    .padding(.horizontal, isNativeClean ? 24 : 16)
                    .padding(.top, isNativeClean ? 32 : 8)
                    .padding(.bottom, 190)
                    .sonicoveAdaptiveContentWidth()
                    }
                }
            }
            .sonicoveScrollIndicatorsHidden()
            .sonicovePullToRefresh {
                // 推荐页下拉刷新：重新拉取当前平台主页内容
                await load(force: true)
            }
            .fullScreenCover(isPresented: $showQishuiPage) {
                SonicoveNavigationStack {
                    QishuiDiscoverView(onSwitchPlatform: { showQishuiPage = false })
                }
                .environmentObject(player)
                .environmentObject(theme)
            }
            .overlay(alignment: .topLeading) {
                if showHomePlatformMenu {
                    ZStack(alignment: .topLeading) {
                        // 点空白处收起
                        Color.black.opacity(0.001)
                            .ignoresSafeArea()
                            .onTapGesture { closeHomePlatformMenu() }
                        VStack(alignment: .leading, spacing: 8) {
                            SonicovePlatformMenu(
                                providers: homeProviders,
                                current: source,
                                onSelect: { provider in
                                    guard provider != source else { return }
                                    homeSourceRaw = provider.rawValue
                                },
                                onDismiss: { closeHomePlatformMenu() }
                            )
                            // 汽水音乐入口：独立的账号体系与推荐接口，不并入平台枚举。
                            Button {
                                closeHomePlatformMenu()
                                showQishuiPage = true
                            } label: {
                                HStack(spacing: 7) {
                                    Image(systemName: "drop.fill")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(Color.sonicoveAmber)
                                    Text(sonicoveLocalized("汽水音乐", "Qishui Music"))
                                        .font(SonicoveFont.appFont(13.5, .medium))
                                        .foregroundStyle(Color.sonicoveLabel)
                                    Spacer(minLength: 8)
                                    Text(sonicoveLocalized("推荐", "For You"))
                                        .font(SonicoveFont.appFont(11))
                                        .foregroundStyle(Color.sonicoveComment)
                                }
                                .padding(.horizontal, 14)
                                .frame(width: 210, height: 42)
                                .background { SonicoveGlass(shape: RoundedRectangle(cornerRadius: 16, style: .continuous)) }
                            }
                            .buttonStyle(GlassPressButtonStyle(scale: 0.98))
                        }
                        .padding(.leading, 16)
                        .padding(.top, 54)
                    }
                }
            }
            .task(id: "charts-\(source.rawValue)") {
                await loadChartPlaylistsIfNeeded()
            }
            .task(id: "\(source.rawValue)-\(homeRenderingPaused)-\(homeReloadToken)") {
                guard !homeRenderingPaused else { return }
                let force = forceHomeReload
                let reloadToken = homeReloadToken
                await load(force: force)
                if force, reloadToken == homeReloadToken {
                    forceHomeReload = false
                }
            }
            .onAppear {
                guard !homeRenderingPaused else { return }
                guard let saved = SearchProvider(rawValue: homeSourceRaw), homeProviders.contains(saved) else {
                    homeSourceRaw = (homeProviders.first ?? .netease).rawValue
                    return
                }
            }
            .onReceive(platformPrefs.changes) { _ in
                guard !homeRenderingPaused else { return }
                let next = platformPrefs.ensureVisible(source)
                if next != source {
                    homeSourceRaw = next.rawValue
                }
            }
            .onChange(of: source) { _ in
                guard !homeRenderingPaused else { return }
                clearPlaylistSearch()
                homeOrder = SectionOrderStore.load(SectionOrderStore.homeKey, defaults: availableSections)
            }
            .onChange(of: disclaimerAccepted) { accepted in
                guard !homeRenderingPaused else { return }
                // 免责声明确认进入后：若首页加载失败则自动刷新（无需手动下拉）
                if accepted, errorMessage != nil {
                    Task { await load(force: true) }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .sonicoveNeteaseLoginDidUpdate)) { _ in
                guard !homeRenderingPaused else { return }
                guard platformPrefs.isEnabled(SearchProvider.netease) else { return }
                reloadAfterLoginUpdate(.netease)
            }
            .onReceive(NotificationCenter.default.publisher(for: .sonicoveQQLoginDidUpdate)) { _ in
                guard !homeRenderingPaused else { return }
                guard platformPrefs.isEnabled(SearchProvider.qq) else { return }
                reloadAfterLoginUpdate(.qq)
            }
            .onReceive(NotificationCenter.default.publisher(for: .sonicoveKugouLoginDidUpdate)) { _ in
                guard !homeRenderingPaused else { return }
                guard platformPrefs.isEnabled(SearchProvider.kugou) else { return }
                reloadAfterLoginUpdate(.kugou)
            }
            .sheet(isPresented: $showSectionSort) {
                SectionOrderSheet(
                    title: "主页板块排序",
                    sections: availableSections,
                    order: $homeOrder,
                    platformOrder: Binding(
                        get: { platformPrefs.orderedRaw },
                        set: { platformPrefs.orderedRaw = $0 }
                    )
                )
                    .onDisappear { SectionOrderStore.save(SectionOrderStore.homeKey, homeOrder) }
            }
            .sheet(isPresented: $showRecommendDownload) {
                DownloadSheet(songs: dailySongs, title: "推荐歌曲")
            }
            .sheet(isPresented: $showProfile) {
                ProfileView(forceHomeBackdrop: true)
                    .environmentObject(theme)
                    .environmentObject(auth)
                    .environmentObject(player)
                    .modifier(SonicoveProfileSheetBackground())
            }
        }
            .sonicoveNavigationDestination(for: DiscoverRoute.self) { route in
                discoverDestination(route)
            }
            .sonicoveHomeNavigationBarTransparent()
        }
    }

    @ViewBuilder
    private func discoverDestination(_ route: DiscoverRoute) -> some View {
        switch route {
        case .topList(let topList):
            TopListDetailView(topList: topList)
                .environmentObject(player)
                .environmentObject(auth)
        case .playlist(let playlist):
            PlaylistView(playlist: playlist)
                .environmentObject(player)
                .environmentObject(auth)
        case .album(let album):
            AlbumDetailView(album: album, embeddedInNavigation: true)
                .environmentObject(player)
        case .artist(let artist):
            ArtistHomeSheet(artist: artist, embeddedInNavigation: true)
                .environmentObject(player)
        case .qqTopList(let info):
            QQTopListDetailView(topID: info.id, name: info.name)
                .environmentObject(player)
                .environmentObject(auth)
        case .kugouTopList(let info):
            KugouTopListDetailView(topList: info)
                .environmentObject(player)
                .environmentObject(auth)
        case .dailySongs(let songs):
            DailySongsSheet(songs: songs, source: source) { refreshedSongs in
                replaceDailySongs(refreshedSongs, for: source)
            }
                .environmentObject(player)
                .environmentObject(auth)
        }
    }

    private func openRoute(_ route: DiscoverRoute) {
        if #available(iOS 16.0, *) {
            navigationPath.append(route)
        } else {
            legacyRoute = route
        }
    }

    /// 顶部问候区：大标题 + 刷新按钮
    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 顶部一行：左边平台胶囊，右边用户头像与工具入口
            HStack(alignment: .center, spacing: 10) {
                // 平台胶囊是主页唯一切换入口，不受「隐藏顶部平台列表」开关影响
                homePlatformChip
                Spacer(minLength: 8)
                homeProfileButton
                if !homeHeaderHideSort {
                    GlassIconButton(systemName: "arrow.up.arrow.down") {
                        SonicoveHaptics.tap()
                        showSectionSort = true
                    }
                }
                // 刷新入口始终显示：下拉手势之外，给一个一定可用的按钮
                GlassIconButton(systemName: "arrow.clockwise") {
                    SonicoveHaptics.tap()
                    Task {
                        await load(force: true)
                        ToastCenter.shared.show(sonicoveLocalized("已刷新", "Refreshed"))
                    }
                }
            }

            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(greetingLines.enumerated()), id: \.offset) { index, line in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Group {
                                if homeGreetingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    Text(LocalizedStringKey(line))
                                } else {
                                    Text(verbatim: line)
                                }
                            }
                            .font(SonicoveFont.greetingFont(isNativeClean ? max(42, greetingLineSize(index)) : greetingLineSize(index), .bold))
                            .foregroundStyle(greetingLineStyle(index))
                                    .overlay(alignment: .bottomLeading) {
                                        if homeGreetingUnderline {
                                            Rectangle()
                                                .fill(greetingLineColor(index))
                                                .frame(height: 1.5)
                                                .offset(y: 2)
                                        }
                                    }
                                    .shadow(
                                        color: homeGreetingGlowEnabled
                                            ? greetingLineColor(index).opacity(min(1, 0.75 * homeGreetingGlowIntensity))
                                            : .clear,
                                        radius: homeGreetingGlowEnabled
                                            ? 8 + 28 * homeGreetingGlowIntensity
                                            : 0
                                    )
                                    .shadow(
                                        color: homeGreetingGlowEnabled
                                            ? greetingLineColor(index).opacity(min(1, 0.95 * homeGreetingGlowIntensity))
                                            : .clear,
                                        radius: homeGreetingGlowEnabled
                                            ? 2 + 10 * homeGreetingGlowIntensity
                                            : 0
                                    )
                                    .fixedSize(horizontal: false, vertical: true)
                                    .offset(y: greetingLineOffsetY(index))
                                if index == 0 && !isNativeClean && !homePlatformHintDismissed {
                                    Button {
                                        homePlatformHintDismissed = true
                                        UserDefaults.standard.set(true, forKey: "sonicove.homePlatformHintDismissed")
                                    } label: {
                                        Text("点左上角可切换平台")
                                            .font(SonicoveFont.appFont(11, .medium))
                                            .foregroundStyle(Color.sonicoveComment)
                                            .fixedSize()
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("关闭平台切换提示")
                                }
                            }
                        }
                    }
                    .contentShape(Rectangle())
                    if !homeHideUsername {
                        Group {
                            if let nickname = auth.user?.nickname, !nickname.isEmpty {
                                Text(nickname)
                            } else {
                                Text(LocalizedStringKey("发现好音乐"))
                            }
                        }
                        .font(SonicoveFont.appFont(13))
                        .foregroundStyle(Color.sonicoveComment)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.top, isNativeClean ? 4 : 8)
        .frame(minHeight: homeGreetingHeight > 0 ? homeGreetingHeight : nil, alignment: .top)
    }

    /// 主页平台胶囊：点击在下方展开平台浮层（唯一切换入口）
    /// 主页左上角的平台图标：与右上角用户头像同尺寸的圆形玻璃钮。
    private var homePlatformChip: some View {
        Button {
            SonicoveHaptics.tap()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) {
                showHomePlatformMenu.toggle()
            }
        } label: {
            SonicovePlatformBadge(provider: source)
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.92))
        .accessibilityLabel(sonicoveLocalized("切换平台", "Switch platform"))
    }

    /// 收起平台切换浮层
    private func closeHomePlatformMenu() {
        withAnimation(.easeOut(duration: 0.16)) {
            showHomePlatformMenu = false
        }
    }

    /// 主页右上角的“我的”入口，复用我的页面头像并保持液态玻璃边框。
    private var homeProfileButton: some View {
        Button {
            SonicoveHaptics.tap()
            showProfile = true
        } label: {
            ZStack {
                SonicoveAvatarView(remoteURL: auth.user?.avatarURL, size: 38, useCustom: true)
            }
            .frame(width: 38, height: 38)
            .clipShape(Circle())
            .overlay {
                Circle()
                    .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8)
            }
            .padding(4)
            .background {
                SonicoveGlass(
                    shape: Circle(),
                    forceLiquid: true
                )
            }
            .clipShape(Circle())
            .contentShape(Circle())
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.92))
        .accessibilityLabel(sonicoveLocalized("我的", "Profile"))
    }

    /// 平台选择（网易云 / QQ音乐 / 酷狗音乐，样式与搜索页一致）
    private var providerPicker: some View {
        HStack(spacing: 4) {
            ForEach(homeProviders) { p in
                Button {
                    SonicoveHaptics.tap()
                    if source != p { homeSourceRaw = p.rawValue }
                } label: {
                    HStack(spacing: 6) {
                        if let imageName = p.brandImageName {
                            Image(imageName)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 14, height: 14)
                        } else {
                            Image(systemName: p.icon)
                                .font(.system(size: 11, weight: .semibold))
                        }
                        Text(LocalizedStringKey(p.rawValue))
                            .font(SonicoveFont.appFont(13, .semibold))
                    }
                    .foregroundStyle(source == p ? Color.white : Color.sonicoveComment)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background {
                        if source == p {
                            Capsule().fill(p.tint)
                        } else {
                            Capsule().fill(.clear)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background {
            if isNativeClean {
                SonicoveSurface(shape: Capsule())
            } else {
                SonicoveGlass(shape: Capsule())
            }
        }
        .clipShape(Capsule())
        .sonicoveCardShadow(radius: isNativeClean ? 2 : 6, y: isNativeClean ? 1 : 2)
    }

    /// Apple 简洁样式使用和搜索页一致的右上角快捷平台菜单，避免顶部再占一整行。
    private var greeting: String {
        let custom = homeGreetingText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty { return custom }
        // 参考图里的主页只显示大标题「推荐」，不再按时段问候
        return "推荐"
    }

    private var discoverLoadingState: some View {
        VStack(alignment: .leading, spacing: isNativeClean ? 34 : 26) {
            ForEach(homeOrder.filter { availableSections.contains($0) }, id: \.self) { key in
                switch key {
                case "每日推荐":
                    loadingRecommendationSection
                case "新碟上架":
                    loadingHorizontalCoverSection(titleWidth: 116, itemSize: isNativeClean ? 148 : 124, itemCount: 4)
                case "歌手":
                    loadingArtistSection
                case "排行榜":
                    loadingRankSection
                default:
                    EmptyView()
                }
            }
        }
        .accessibilityLabel(Text("加载中"))
    }

    private var loadingRecommendationSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !isNativeClean {
                SonicoveShimmerSkeleton(cornerRadius: 8)
                    .frame(width: 78, height: 24)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(0..<recommendationSkeletonCount, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 0) {
                            SonicoveShimmerSkeleton(cornerRadius: isNativeClean ? 16 : 18)
                                .frame(
                                    width: recommendationSkeletonSize.width,
                                    height: recommendationSkeletonSize.height
                                )
                            if index == 0 && dailySongsListStyle {
                                SonicoveShimmerSkeleton(cornerRadius: 5)
                                    .frame(width: 108, height: 12)
                                    .padding(.top, 8)
                                SonicoveShimmerSkeleton(cornerRadius: 5)
                                    .frame(width: 74, height: 10)
                                    .padding(.top, 8)
                            }
                        }
                    }
                    Color.clear.frame(width: 0, height: 1)
                }
                .padding(.vertical, 3)
                .frame(height: recommendationSkeletonHeight)
            }
            .sonicoveCompatScrollClipDisabled()
            .padding(.trailing, isNativeClean ? -24 : 0)
        }
    }

    private var recommendationSkeletonCount: Int {
        if dailySongsListStyle { return 4 }
        if source == .qq { return 1 }
        return source == .kugou ? 2 : 3
    }

    private var recommendationSkeletonSize: CGSize {
        if dailySongsListStyle {
            let side = isNativeClean ? 156.0 : 108.0
            return CGSize(width: side, height: side)
        }
        if source == .qq {
            return CGSize(width: isNativeClean ? 304 : 278, height: isNativeClean ? 172 : 160)
        }
        let side = isNativeClean ? 172.0 : 160.0
        return CGSize(width: side, height: side)
    }

    private var recommendationSkeletonHeight: CGFloat {
        if dailySongsListStyle { return isNativeClean ? 198 : 150 }
        return isNativeClean ? 178 : 166
    }

    private func loadingHorizontalCoverSection(titleWidth: CGFloat, itemSize: CGFloat, itemCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SonicoveShimmerSkeleton(cornerRadius: 8)
                .frame(width: titleWidth, height: isNativeClean ? 26 : 22)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(0..<itemCount, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 7) {
                            SonicoveShimmerSkeleton(cornerRadius: 6)
                                .frame(width: itemSize, height: itemSize)
                            SonicoveShimmerSkeleton(cornerRadius: 5)
                                .frame(width: index.isMultiple(of: 2) ? itemSize * 0.78 : itemSize * 0.58, height: 12)
                            SonicoveShimmerSkeleton(cornerRadius: 5)
                                .frame(width: itemSize * 0.48, height: 10)
                        }
                        .frame(width: itemSize, alignment: .leading)
                    }
                    Color.clear.frame(width: isNativeClean ? 0 : 8, height: 1)
                }
                .padding(.vertical, 2)
                .frame(height: itemSize + 50)
            }
            .sonicoveCompatScrollClipDisabled()
            .padding(.trailing, isNativeClean ? -24 : 0)
        }
    }

    private var loadingArtistSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SonicoveShimmerSkeleton(cornerRadius: 8)
                .frame(width: 64, height: isNativeClean ? 26 : 22)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 16) {
                    ForEach(0..<5, id: \.self) { index in
                        let size = isNativeClean ? 136.0 : 116.0
                        VStack(spacing: 8) {
                            SonicoveShimmerSkeleton(cornerRadius: size / 2)
                                .frame(width: size, height: size)
                            SonicoveShimmerSkeleton(cornerRadius: 5)
                                .frame(width: index.isMultiple(of: 2) ? 72 : 54, height: 12)
                        }
                        .frame(width: size)
                    }
                    Color.clear.frame(width: isNativeClean ? 0 : 8, height: 1)
                }
                .padding(.vertical, 2)
                .frame(height: isNativeClean ? 168 : 146)
            }
            .sonicoveCompatScrollClipDisabled()
            .padding(.trailing, isNativeClean ? -24 : 0)
        }
    }

    @ViewBuilder
    private var loadingRankSection: some View {
        if isNativeClean {
            loadingHorizontalCoverSection(titleWidth: 78, itemSize: 148, itemCount: 4)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                SonicoveShimmerSkeleton(cornerRadius: 8)
                    .frame(width: 78, height: 22)
                VStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { index in
                        HStack(spacing: 12) {
                            SonicoveShimmerSkeleton(cornerRadius: 5)
                                .frame(width: 24, height: 18)
                            SonicoveShimmerSkeleton(cornerRadius: 6)
                                .frame(width: 52, height: 52)
                            VStack(alignment: .leading, spacing: 8) {
                                SonicoveShimmerSkeleton(cornerRadius: 5)
                                    .frame(width: index == 1 ? 132 : 168, height: 13)
                                SonicoveShimmerSkeleton(cornerRadius: 5)
                                    .frame(width: 92, height: 10)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 8)
                        if index < 2 {
                            Divider().overlay(Color.sonicoveComment.opacity(0.12))
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Color.black.opacity(0.06))
                        .background {
                            SonicoveGlass(shape: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
                        }
                }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .sonicoveCardShadow(radius: 9, y: 3)
            }
        }
    }


    /// 每日推荐封面右下角播放状态：当前播放中显示动态指示器，暂停显示暂停，其余显示播放
    @ViewBuilder
    private func dailyPlayStateBadge(for song: Song) -> some View {
        let isCurrent = player.currentSong?.identityKey == song.identityKey
        ZStack {
            if isCurrent && player.isPlaying {
                NowPlayingIndicator()
                    .frame(width: 24, height: 24)
                    .background(.black.opacity(0.45), in: Circle())
            } else {
                Image(systemName: isCurrent ? "pause.fill" : "play.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(.black.opacity(0.45), in: Circle())
            }
        }
        .padding(7)
    }

    /// 酷我 / 咪咕：加载「热歌榜 / 飙升榜 / 新歌榜 / 华语榜」歌单作为排行榜
    @MainActor
    private func loadChartPlaylistsIfNeeded() async {
        guard source == .kuwo || source == .migu else {
            if !chartPlaylists.isEmpty { chartPlaylists = [] }
            return
        }
        let target = source
        let lists = await AdditionalCatalogSearchAPI.chartPlaylists(
            source: target == .kuwo ? .kuwo : .migu
        )
        guard source == target else { return }
        chartPlaylists = lists
        SonicoveLogger.shared.log(
            "附加平台榜单加载：平台=\(target.rawValue) 数量=\(lists.count)",
            level: lists.isEmpty ? .warn : .info
        )
    }

    /// 网易云排行榜：全部榜单保留，热歌榜置顶
    private var neteaseTopLists: [TopList] {
        let preferredIDs = [19_723_756, 3_779_629, 2_884_035, 3_778_678, 60_198]
        let byID = Dictionary(uniqueKeysWithValues: topLists.map { ($0.id, $0) })
        let preferred = preferredIDs.compactMap { byID[$0] }
        let preferredIDSet = Set(preferred.map { $0.id })
        var list = preferred + topLists.filter { !preferredIDSet.contains($0.id) }
        if let hot = list.first(where: { $0.name.contains("热歌榜") }),
           let idx = list.firstIndex(where: { $0.id == hot.id }), idx != 0 {
            list.remove(at: idx)
            list.insert(hot, at: 0)
        }
        return Array(list.prefix(10))
    }

    /// 每平台排行榜最多 10 个（收起只显示前 3，展开显示前 10）
    private var visibleRankCount: Int {
        switch source {
        case .netease: return neteaseTopLists.count
        case .qq: return qqTopLists.count
        case .kugou: return kugouTopLists.count
        case .kuwo, .migu, .qishui: return 0
        }
    }

    private var displayedRankCount: Int {
        ranksExpanded ? min(visibleRankCount, 10) : min(visibleRankCount, 3)
    }

    /// 当前平台是否有排行榜数据（网易云用 topLists，QQ 用 qqTopLists）
    private var hasRankData: Bool {
        switch source {
        case .netease: return !topLists.isEmpty
        case .qq: return !qqTopLists.isEmpty
        case .kugou: return !kugouTopLists.isEmpty
        case .kuwo, .migu, .qishui: return !chartPlaylists.isEmpty
        }
    }

    // MARK: - 官方排行榜（横向卡片）

    /// 参考图里的「官方排行榜」：横向滑动的封面对齐，名称在封面下方。
    private var rankRailSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "官方排行榜")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    if source == .netease {
                        ForEach(Array(neteaseTopLists.prefix(10))) { topList in
                            rankRailCard(name: sonicoveChartName(topList.name), coverURL: topList.coverURL) {
                                SonicoveHaptics.tap()
                                openRoute(DiscoverRoute.topList(topList))
                            }
                        }
                    } else if source == .qq {
                        ForEach(Array(qqTopLists.prefix(10))) { info in
                            rankRailCard(name: sonicoveChartName(info.name), coverURL: info.coverURL) {
                                SonicoveHaptics.tap()
                                openRoute(DiscoverRoute.qqTopList(info))
                            }
                        }
                    } else if source == .kugou {
                        ForEach(Array(kugouTopLists.prefix(10))) { info in
                            rankRailCard(name: sonicoveChartName(info.name), coverURL: info.coverURL) {
                                SonicoveHaptics.tap()
                                openRoute(DiscoverRoute.kugouTopList(info))
                            }
                        }
                    } else {
                        ForEach(chartPlaylists) { playlist in
                            rankRailCard(name: playlist.name, coverURL: playlist.coverURL) {
                                SonicoveHaptics.tap()
                                openRoute(DiscoverRoute.playlist(playlist))
                            }
                        }
                    }
                    Color.clear.frame(width: 0, height: 1)
                }
                .padding(.vertical, 2)
            }
            .sonicoveCompatScrollClipDisabled()
            .padding(.trailing, isNativeClean ? -24 : -16)
        }
        .id("rankTopSection")
    }

    private func rankRailCard(name: String, coverURL: URL?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                CoverImage(url: coverURL, size: 132, cornerRadius: 12)
                    .frame(width: 132, height: 132)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(name)
                    .font(SonicoveFont.appFont(14, .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                    .lineLimit(1)
                    .frame(width: 132, alignment: .leading)
            }
            .frame(width: 132, alignment: .leading)
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.96))
    }

    // MARK: - 推荐歌曲（图一列表：序号 + 封面 + 曲名 + 歌手 + 时长）

    private var recommendSongsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 8) {
                Text("推荐歌曲")
                    .font(SonicoveFont.appFont(isNativeClean ? 26 : 21, .bold))
                    .foregroundStyle(Color.sonicoveLabel)
                Spacer(minLength: 8)
                // 漫游 / 心动模式保留为右上角小入口，不额外占一整行
                if source == .netease {
                    GlassIconButton(systemName: "wave.3.right.circle", size: 34) {
                        SonicoveHaptics.tap()
                        startPersonalFM()
                    }
                    GlassIconButton(systemName: "heart.circle", size: 34) {
                        SonicoveHaptics.tap()
                        startHeartbeatMode()
                    }
                } else if source == .kugou {
                    GlassIconButton(systemName: "wave.3.right.circle", size: 34) {
                        SonicoveHaptics.tap()
                        startKugouPersonalFM()
                    }
                }
            }
            HStack(spacing: 10) {
                Text("\(dailySongs.count) 首歌曲")
                    .font(SonicoveFont.appFont(13, .medium))
                    .foregroundStyle(Color.sonicoveComment)
                Spacer(minLength: 8)
                Button {
                    SonicoveHaptics.tap()
                    showRecommendDownload = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 14, weight: .semibold))
                        Text("批量下载")
                            .font(SonicoveFont.appFont(13, .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background { Capsule().fill(Color.sonicoveAmber) }
                }
                .buttonStyle(GlassPressButtonStyle(scale: 0.96))
            }
            VStack(spacing: 0) {
                ForEach(Array(dailySongs.enumerated()), id: \.element.identityKey) { index, song in
                    recommendSongRow(index: index, song: song)
                }
            }
            Button {
                SonicoveHaptics.tap()
                openRoute(DiscoverRoute.dailySongs(dailySongs))
            } label: {
                Text("查看全部 \(dailySongs.count) 首")
                    .font(SonicoveFont.appFont(13, .semibold))
                    .foregroundStyle(Color.sonicoveAmber)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background { SonicoveGlass(shape: Capsule()) }
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.98))
        }
    }

    private func recommendSongRow(index: Int, song: Song) -> some View {
        Button {
            SonicoveHaptics.tap()
            player.play(songs: dailySongs, startAt: index)
        } label: {
            HStack(spacing: 12) {
                ZStack(alignment: .topLeading) {
                    CoverImage(url: song.coverURL, song: song, size: 48, cornerRadius: 8)
                    Text("\(index + 1)")
                        .font(SonicoveFont.appFont(10, .bold, .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .padding(3)
                }
                .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(song.name)
                            .font(SonicoveFont.appFont(15, .semibold))
                            .foregroundStyle(player.currentSong?.identityKey == song.identityKey ? Color.sonicoveAmber : Color.sonicoveLabel)
                            .lineLimit(1)
                        if showSongVIPBadge, song.isVIP {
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
                Spacer(minLength: 8)
                Text(song.formattedDuration)
                    .font(SonicoveFont.appFont(11))
                    .foregroundStyle(Color.sonicoveComment)
            }
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 排行榜（竖排行列表）

    @ViewBuilder
    private var topListsSection: some View {
        if isNativeClean {
            nativeCleanTopListsSection
        } else {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "排行榜")
            VStack(spacing: 0) {
                if ranksExpanded {
                    rankToggleButton(label: "收起", icon: "chevron.up")
                    Divider().overlay(Color.sonicoveComment.opacity(0.12))
                }
                rankRowsContent
                if !ranksExpanded, visibleRankCount > 3 {
                    rankToggleButton(label: "展开全部（\(min(visibleRankCount, 10))）", icon: "chevron.down")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color.black.opacity(0.06))
                    .background {
                        SonicoveGlass(shape: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
                    }
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .sonicoveCardShadow(radius: 9, y: 3)
            .id("rankTopSection")
        }
        }
    }

    private var nativeCleanTopListsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "排行榜")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 16) {
                    if source == .netease {
                        ForEach(Array(neteaseTopLists.prefix(min(visibleRankCount, 10)).enumerated()), id: \.element.id) { index, topList in
                            nativeRankCard(index: index, name: sonicoveChartName(topList.name), subtitle: sonicoveChartSubtitle(topList.updateFrequency), coverURL: topList.coverURL) {
                                openRoute(DiscoverRoute.topList(topList))
                            }
                        }
                    } else if source == .qq {
                        ForEach(Array(qqTopLists.prefix(min(visibleRankCount, 10)).enumerated()), id: \.element.id) { index, info in
                            nativeRankCard(index: index, name: sonicoveChartName(info.name), subtitle: sonicoveChartSubtitle(info.subTitle), coverURL: info.coverURL) {
                                openRoute(DiscoverRoute.qqTopList(info))
                            }
                        }
                    } else {
                        ForEach(Array(kugouTopLists.prefix(min(visibleRankCount, 10)).enumerated()), id: \.element.id) { index, info in
                            nativeRankCard(index: index, name: sonicoveChartName(info.name), subtitle: sonicoveChartSubtitle(info.updateFrequency), coverURL: info.coverURL) {
                                openRoute(DiscoverRoute.kugouTopList(info))
                            }
                        }
                    }
                    Color.clear.frame(width: 0, height: 1)
                }
                .padding(.vertical, 2)
                .frame(height: 202)
            }
            .sonicoveCompatScrollClipDisabled()
            // 保留首页左侧起始边距，右侧滚动时才延伸到屏幕边缘。
            .padding(.trailing, isNativeClean ? -24 : 0)
        }
        .id("rankTopSection")
    }

    private func nativeRankCard(index: Int, name: String, subtitle: String, coverURL: URL?, action: @escaping () -> Void) -> some View {
        Button {
            SonicoveHaptics.tap()
            action()
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                ZStack {
                    CoverImage(url: coverURL, size: 148, cornerRadius: 6)
                    LinearGradient(
                        colors: [.black.opacity(0.08), .black.opacity(0.68)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .frame(width: 148, height: 148)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(name)
                    .font(SonicoveFont.appFont(15, .bold))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                    .frame(width: 148, alignment: .leading)
                Text(subtitle)
                    .font(SonicoveFont.appFont(12, .medium))
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
            }
            .frame(width: 148, alignment: .leading)
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.96))
    }

    /// 排行榜行列表（按平台渲染）
    @ViewBuilder
    private var rankRowsContent: some View {
        if source == .netease {
            ForEach(Array(neteaseTopLists.prefix(displayedRankCount).enumerated()), id: \.element.id) { index, topList in
                rankRow(index: index, name: sonicoveChartName(topList.name), subtitle: sonicoveChartSubtitle(topList.updateFrequency), coverURL: topList.coverURL) {
                    SonicoveHaptics.tap()
                    openRoute(DiscoverRoute.topList(topList))
                }
                Divider().overlay(Color.sonicoveComment.opacity(0.12))
            }
        } else if source == .qq {
            ForEach(Array(qqTopLists.prefix(displayedRankCount).enumerated()), id: \.element.id) { index, info in
                rankRow(index: index, name: sonicoveChartName(info.name), subtitle: sonicoveChartSubtitle(info.subTitle), coverURL: info.coverURL) {
                    SonicoveHaptics.tap()
                    openRoute(DiscoverRoute.qqTopList(info))
                }
                Divider().overlay(Color.sonicoveComment.opacity(0.12))
            }
        } else if source == .kugou {
            ForEach(Array(kugouTopLists.prefix(displayedRankCount).enumerated()), id: \.element.id) { index, info in
                rankRow(index: index, name: sonicoveChartName(info.name), subtitle: sonicoveChartSubtitle(info.updateFrequency), coverURL: info.coverURL) {
                    SonicoveHaptics.tap()
                    openRoute(DiscoverRoute.kugouTopList(info))
                }
                Divider().overlay(Color.sonicoveComment.opacity(0.12))
            }
        } else {
            EmptyView()
        }
    }

    /// 展开 / 收起切换按钮
    private func rankToggleButton(label: String, icon: String) -> some View {
        Button {
            SonicoveHaptics.select()
            withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { ranksExpanded.toggle() }
        } label: {
            HStack(spacing: 6) {
                Text(label)
                    .font(SonicoveFont.appFont(13, .medium))
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(Color.sonicoveAmber)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func rankRow(index: Int, name: String, subtitle: String, coverURL: URL?, action: @escaping () -> Void) -> some View {
        Button {
            action()
        } label: {
            HStack(spacing: 12) {
                Text("\(index + 1)")
                    .font(SonicoveFont.appFont(16, .bold, .rounded))
                    .foregroundStyle(index < 3 ? Color.sonicoveAmber : Color.sonicoveComment)
                    .frame(width: 24)
                CoverImage(url: coverURL, size: 52, cornerRadius: 6)
                VStack(alignment: .leading, spacing: 3) {
                    Text(name)
                        .font(SonicoveFont.appFont(15, .semibold))
                        .foregroundStyle(Color.sonicoveLabel)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(SonicoveFont.appFont(12))
                        .foregroundStyle(Color.sonicoveComment)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.sonicoveComment.opacity(0.6))
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// QQ 峰尖榜占位渐变（保留备用）
    private func qqRankGradient(_ name: String) -> LinearGradient {
        let palettes: [[Color]] = [
            [Color(red: 0.35, green: 0.55, blue: 0.95), Color(red: 0.20, green: 0.30, blue: 0.65)],
            [Color(red: 0.95, green: 0.42, blue: 0.36), Color(red: 0.70, green: 0.18, blue: 0.20)],
            [Color(red: 0.20, green: 0.78, blue: 0.62), Color(red: 0.08, green: 0.52, blue: 0.44)],
            [Color(red: 0.92, green: 0.62, blue: 0.25), Color(red: 0.72, green: 0.38, blue: 0.12)],
            [Color(red: 0.62, green: 0.45, blue: 0.90), Color(red: 0.40, green: 0.25, blue: 0.68)],
            [Color(red: 0.30, green: 0.70, blue: 0.85), Color(red: 0.16, green: 0.45, blue: 0.65)]
        ]
        let seed = abs(name.hashValue) % palettes.count
        return LinearGradient(colors: palettes[seed], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    // MARK: - 每日推荐

    @ViewBuilder
    private var dailySection: some View {
        if dailySongsListStyle {
            dailySongCards
        } else if source == .netease {
            neteaseRecommendationCards
        } else if source == .qq {
            qqRecommendationCards
        } else if source == .kugou {
            kugouRecommendationCards
        } else {
            dailySongCards
        }
    }

    @ViewBuilder
    private var qqRecommendationCards: some View {
        let cardHeight: CGFloat = isNativeClean ? 172 : 160
        VStack(alignment: .leading, spacing: 14) {
            if !isNativeClean {
                SectionHeader(title: "推荐")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    neteaseRecommendationCard(
                        title: "每日推荐",
                        subtitle: dailyRecommendationSubtitle,
                        icon: "calendar",
                        coverURL: dailySongs.first?.coverURL,
                        gradient: [Color(red: 0.15, green: 0.55, blue: 0.92), Color(red: 0.20, green: 0.78, blue: 0.84)],
                        loadingKey: nil,
                        emphasized: true
                    ) {
                        SonicoveHaptics.tap()
                        openRoute(DiscoverRoute.dailySongs(dailySongs))
                    }
                    Color.clear.frame(width: 0, height: 1)
                }
                .padding(.vertical, 3)
                .frame(height: cardHeight + 6)
            }
            .sonicoveCompatScrollClipDisabled()
            .padding(.trailing, isNativeClean ? -24 : 0)
        }
    }

    private var kugouRecommendationCards: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !isNativeClean {
                SectionHeader(title: "推荐")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    neteaseRecommendationCard(
                        title: "每日推荐",
                        subtitle: dailyRecommendationSubtitle,
                        icon: "calendar",
                        coverURL: dailySongs.first?.coverURL,
                        gradient: [Color(red: 0.95, green: 0.36, blue: 0.28), Color(red: 0.96, green: 0.68, blue: 0.30)],
                        loadingKey: nil,
                        emphasized: true
                    ) {
                        SonicoveHaptics.tap()
                        openRoute(DiscoverRoute.dailySongs(dailySongs))
                    }

                    neteaseRecommendationCard(
                        title: "私人漫游",
                        subtitle: "从喜欢的歌开始漫游",
                        icon: "wave.3.right.circle.fill",
                        coverURL: nil,
                        gradient: [Color(red: 0.08, green: 0.46, blue: 0.82), Color(red: 0.18, green: 0.72, blue: 0.72)],
                        loadingKey: "kugouFM",
                        emphasized: true
                    ) {
                        startKugouPersonalFM()
                    }
                    Color.clear.frame(width: 0, height: 1)
                }
                .padding(.vertical, 3)
                .frame(height: isNativeClean ? 178 : 166)
            }
            .sonicoveCompatScrollClipDisabled()
            .padding(.trailing, isNativeClean ? -24 : 0)
        }
    }

    private var neteaseRecommendationCards: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !isNativeClean {
                SectionHeader(title: "推荐")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    neteaseRecommendationCard(
                        title: "每日推荐",
                        subtitle: dailyRecommendationSubtitle,
                        icon: "calendar",
                        coverURL: dailySongs.first?.coverURL,
                        gradient: [Color(red: 0.95, green: 0.36, blue: 0.28), Color(red: 0.96, green: 0.68, blue: 0.30)],
                        loadingKey: nil,
                        emphasized: true
                    ) {
                        SonicoveHaptics.tap()
                        openRoute(DiscoverRoute.dailySongs(dailySongs))
                    }

                    neteaseRecommendationCard(
                        title: "私人漫游",
                        subtitle: "从喜欢的歌开始漫游",
                        icon: "wave.3.right.circle.fill",
                        coverURL: nil,
                        gradient: [Color(red: 0.16, green: 0.22, blue: 0.42), Color(red: 0.41, green: 0.28, blue: 0.65)],
                        loadingKey: "fm",
                        emphasized: true
                    ) {
                        startPersonalFM()
                    }

                    neteaseRecommendationCard(
                        title: "心动模式",
                        subtitle: "你的红心歌曲和相似推荐",
                        icon: "heart.circle.fill",
                        coverURL: nil,
                        gradient: [Color(red: 0.84, green: 0.16, blue: 0.38), Color(red: 0.98, green: 0.43, blue: 0.35)],
                        loadingKey: "heartbeat",
                        emphasized: true
                    ) {
                        startHeartbeatMode()
                    }
                    Color.clear.frame(width: 0, height: 1)
                }
                .padding(.vertical, 3)
                .frame(height: isNativeClean ? 178 : 166)
            }
            .sonicoveCompatScrollClipDisabled()
            .padding(.trailing, isNativeClean ? -24 : 0)
        }
    }

    private var dailySongCards: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 横滑歌曲卡：每日推荐前 8 首
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(Array(dailySongs.prefix(8).enumerated()), id: \.element.identityKey) { index, song in
                        Button {
                            SonicoveHaptics.tap()
                            player.play(songs: dailySongs, startAt: index)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                CoverImage(url: song.coverURL, song: song, size: isNativeClean ? 156 : 108, cornerRadius: isNativeClean ? 14 : 16)
                                    .overlay(alignment: .topLeading) {
                                    if showSongVIPBadge, song.isVIP {
                                            Text("VIP")
                                                .font(SonicoveFont.appFont(9, .bold))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1.5)
                                                .background(Capsule().fill(Color(red: 0.93, green: 0.25, blue: 0.22)))
                                                .padding(6)
                                        }
                                    }
                                    .overlay(alignment: .bottomTrailing) {
                                        dailyPlayStateBadge(for: song)
                                    }
                                Text(song.name)
                                    .font(SonicoveFont.appFont(isNativeClean ? 15 : 12, isNativeClean ? .bold : .medium))
                                    .foregroundStyle(Color.sonicoveLabel)
                                    .lineLimit(1)
                                    .frame(width: isNativeClean ? 156 : 108, alignment: .leading)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                Text(song.artists.isEmpty ? song.album : song.artists)
                                    .font(SonicoveFont.appFont(10))
                                    .foregroundStyle(Color.sonicoveComment)
                                    .lineLimit(1)
                                    .frame(width: isNativeClean ? 156 : 108, alignment: .leading)
                            }
                        }
                        .buttonStyle(GlassPressButtonStyle(scale: 0.94))
                    }
                    Button {
                        SonicoveHaptics.tap()
                        openRoute(DiscoverRoute.dailySongs(dailySongs))
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 15, weight: .semibold))
                            Text("查看更多")
                                .font(SonicoveFont.appFont(11, .semibold))
                        }
                        .foregroundStyle(Color.sonicoveLabel)
                            .frame(width: isNativeClean ? 72 : 68, height: isNativeClean ? 132 : 96)
                        .background { SonicoveGlass(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)) }
                    }
                    .buttonStyle(GlassPressButtonStyle(scale: 0.94))
                    Color.clear.frame(width: isNativeClean ? 0 : 8, height: 1)
                }
                .padding(.vertical, 2)
            }
            .sonicoveCompatScrollClipDisabled()
            // 保留首页左侧起始边距，右侧滚动时才延伸到屏幕边缘。
            .padding(.trailing, isNativeClean ? -24 : 0)
        }
    }

    private var dailyRecommendationSubtitle: String {
        if dailySongs.isEmpty {
            return sonicoveLocalized("每天 6:00 更新", "Refreshes at 6:00 daily")
        }
        return String(format: sonicoveLocalized("%d 首 · 每天 6:00 更新", "%d songs · refreshes at 6:00 daily"), dailySongs.count)
    }

    @ViewBuilder
    private func neteaseRecommendationCard(
        title: String,
        subtitle: String,
        icon: String,
        coverURL: URL?,
        gradient: [Color],
        loadingKey: String?,
        emphasized: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let cardWidth: CGFloat = title == "每日推荐" && source == .qq
            ? (isNativeClean ? 304 : 278)
            : (emphasized ? (isNativeClean ? 172 : 160) : (isNativeClean ? 160 : 148))
        let cardHeight: CGFloat = title == "每日推荐" && source == .qq
            ? (isNativeClean ? 172 : 160)
            : (emphasized ? (isNativeClean ? 172 : 160) : (isNativeClean ? 160 : 148))
        Button(action: action) {
            ZStack(alignment: .bottomLeading) {
                if let coverURL {
                    CoverImage(url: coverURL, size: cardHeight, aspectRatio: cardWidth / cardHeight, cornerRadius: 6)
                        .overlay {
                            LinearGradient(
                                colors: [.black.opacity(0.05), .black.opacity(0.62)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        }
                } else {
                    RoundedRectangle(cornerRadius: isNativeClean ? 16 : 18, style: .continuous)
                        .fill(LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                        .overlay(alignment: .topTrailing) {
                            Circle()
                                .fill(.white.opacity(0.16))
                                .frame(width: 92, height: 92)
                                .blur(radius: 3)
                                .offset(x: 24, y: -26)
                        }
                        .overlay(alignment: .center) {
                            Image(systemName: icon)
                                .font(.system(size: 46, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.32))
                                .offset(x: 34, y: -18)
                        }
                }

                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 7) {
                        Image(systemName: icon)
                            .font(.system(size: 15, weight: .bold))
                        if let loadingKey, recommendationActionLoading == loadingKey {
                            ProgressView()
                                .tint(.white)
                                .scaleEffect(0.72)
                        }
                    }
                    .foregroundStyle(.white.opacity(0.92))
                    Spacer(minLength: 0)
                    Text(LocalizedStringKey(title))
                        .font(SonicoveFont.appFont(isNativeClean ? 20 : 18, .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(SonicoveFont.appFont(12, .semibold))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(2)
                        .minimumScaleFactor(0.82)
                }
                .padding(14)
            }
            .frame(width: cardWidth, height: cardHeight)
            .clipShape(RoundedRectangle(cornerRadius: isNativeClean ? 16 : 18, style: .continuous))
            .shadow(color: Color.black.opacity(isNativeClean ? 0.06 : 0.12), radius: 16, x: 0, y: 8)
            .contentShape(RoundedRectangle(cornerRadius: isNativeClean ? 16 : 18, style: .continuous))
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.95))
        .disabled(loadingKey != nil && recommendationActionLoading != nil)
    }

    @MainActor
    private func startPersonalFM() {
        guard auth.isLoggedIn else {
            ToastCenter.shared.show("请先登录网易云音乐")
            return
        }
        guard recommendationActionLoading == nil else { return }
        recommendationActionLoading = "fm"
        Task { @MainActor in
            var didStartPlayback = false
            do {
                _ = try await NetEaseAPI.shared.personalFM(limit: 60) { batch in
                    guard !batch.isEmpty else { return }
                    if didStartPlayback {
                        player.append(songs: batch)
                    } else {
                        didStartPlayback = true
                        player.play(songs: batch, startAt: 0)
                        recommendationActionLoading = nil
                        ToastCenter.shared.show("已开启私人漫游")
                    }
                }
                recommendationActionLoading = nil
                if !didStartPlayback { ToastCenter.shared.show("私人漫游暂时没有推荐") }
            } catch {
                recommendationActionLoading = nil
                SonicoveLogger.shared.log("私人漫游加载失败：\(error.localizedDescription)", level: .error)
                if !didStartPlayback { ToastCenter.shared.show("私人漫游加载失败") }
            }
        }
    }

    private func startKugouPersonalFM() {
        guard KugouMusicAuth.shared.isLoggedIn else {
            ToastCenter.shared.show("请先登录酷狗音乐")
            return
        }
        guard recommendationActionLoading == nil else { return }
        recommendationActionLoading = "kugouFM"
        Task {
            defer { Task { @MainActor in recommendationActionLoading = nil } }
            do {
                let songs = try await KugouMusicAPI.shared.personalFM(limit: 12)
                await MainActor.run {
                    if songs.isEmpty {
                        ToastCenter.shared.show("私人漫游暂时没有推荐")
                    } else {
                        player.play(songs: songs, startAt: 0)
                        ToastCenter.shared.show("已开启私人漫游")
                    }
                }
            } catch {
                await MainActor.run {
                    SonicoveLogger.shared.log("酷狗私人漫游加载失败：\(error.localizedDescription)", level: .error)
                    ToastCenter.shared.show("私人漫游加载失败")
                }
            }
        }
    }

    private func startHeartbeatMode() {
        guard let uid = auth.user?.uid else {
            ToastCenter.shared.show("请先登录网易云音乐")
            return
        }
        guard recommendationActionLoading == nil else { return }
        recommendationActionLoading = "heartbeat"
        Task {
            defer { Task { @MainActor in recommendationActionLoading = nil } }
            do {
                let playlists = try await NetEaseAPI.shared.userPlaylists(uid: uid)
                let liked = playlists.first(where: { $0.isNetEaseLikedPlaylist })
                let songs: [Song]
                if let liked {
                    let likedSongs = try await NetEaseAPI.shared.playlistTracks(id: liked.id)
                    guard let seed = likedSongs.randomElement() else {
                        await MainActor.run { ToastCenter.shared.show("先收藏一些喜欢的歌曲吧") }
                        return
                    }
                    songs = try await NetEaseAPI.shared.intelligenceList(songID: seed.id, playlistID: liked.id)
                    SonicoveLogger.shared.log("心动模式：喜欢歌单 specialType=\(liked.specialType) id=\(liked.id) seed=\(seed.id) 返回 \(songs.count) 首", level: songs.isEmpty ? .warn : .info)
                } else if let seed = dailySongs.randomElement() ?? player.currentSong {
                    songs = try await NetEaseAPI.shared.simiSongs(id: seed.id)
                    SonicoveLogger.shared.log("心动模式：未找到喜欢歌单，使用相似歌曲兜底 seed=\(seed.id) 返回 \(songs.count) 首", level: songs.isEmpty ? .warn : .info)
                } else {
                    await MainActor.run { ToastCenter.shared.show("先播放或收藏一些歌曲吧") }
                    return
                }
                await MainActor.run {
                    if songs.isEmpty {
                        ToastCenter.shared.show("心动模式暂时不可用")
                    } else {
                        player.play(songs: songs, startAt: 0)
                        ToastCenter.shared.show("已开启心动模式")
                    }
                }
            } catch {
                await MainActor.run {
                    SonicoveLogger.shared.log("心动模式加载失败：\(error.localizedDescription)", level: .error)
                    ToastCenter.shared.show("心动模式加载失败")
                }
            }
        }
    }

    @ViewBuilder
    private var catChips: [String] {
        if playlistCats.isEmpty {
            return ["全部", "华语", "流行", "经典", "摇滚", "民谣", "电子", "影视原声", "ACG", "怀旧", "欧美", "日韩", "粤语", "古风", "轻音乐", "治愈", "学习", "运动", "夜晚"]
        }
        return ["全部"] + Array(playlistCats.prefix(18))
    }

    private var personalizedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: playlistSectionTitle)
            if source != .kugou {
                playlistSearchField
            }
            if playlistSearchLoading && visiblePersonalizedPlaylists.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 88)
                    .tint(Color.sonicoveAmber)
            } else if visiblePersonalizedPlaylists.isEmpty {
                EmptyStateView(icon: "music.note.list", text: playlistEmptyText)
            } else if isNativeClean && !playlistsExpanded {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 16) {
                        ForEach(visiblePersonalizedPlaylists, id: \.id) { (playlist: Playlist) in
                            Button {
                                SonicoveHaptics.tap()
                                openRoute(DiscoverRoute.playlist(playlist))
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    CoverImage(url: playlist.coverURL, size: 166, cornerRadius: 6)
                                    Text(playlist.name)
                                        .font(SonicoveFont.appFont(15, .bold))
                                        .foregroundStyle(Color.primary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                        .frame(width: 166, alignment: .leading)
                                    if playlist.trackCount > 0 {
                                        Text(sonicoveSongCountText(playlist.trackCount))
                                            .font(SonicoveFont.appFont(12, .medium))
                                            .foregroundStyle(Color.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(width: 166, alignment: .leading)
                            }
                            .buttonStyle(GlassPressButtonStyle(scale: 0.96))
                        }
                        Color.clear.frame(width: isNativeClean ? 0 : 8, height: 1)
                    }
                    .padding(.vertical, 2)
                    .frame(height: 238)
                    .sonicoveCompatScrollClipDisabled()
                }
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(visiblePersonalizedPlaylists) { playlist in
                        Button {
                            openRoute(DiscoverRoute.playlist(playlist))
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                CoverImage(url: playlist.coverURL, size: 144, cornerRadius: 6)
                                    .frame(maxWidth: .infinity)
                                Text(playlist.name)
                                    .font(SonicoveFont.appFont(12, .medium))
                                    .foregroundStyle(Color.sonicoveLabel)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background {
                                if isNativeClean {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(Color.primary.opacity(0.04))
                                } else {
                                    SonicoveGlass(shape: RoundedRectangle(cornerRadius: 22, style: .continuous))
                                }
                            }
                        }
                        .buttonStyle(GlassPressButtonStyle(scale: 0.96))
                    }
                }
            }
            if playlistDisplayItems.count > collapsedPlaylistCount {
                Button {
                    SonicoveHaptics.select()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) {
                        playlistsExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(playlistsExpanded
                             ? sonicoveLocalized("收起歌单广场", "Collapse Playlist Square")
                             : sonicoveLocalized("展开全部（\(playlistDisplayItems.count)）", "Show all (\(playlistDisplayItems.count))"))
                            .font(SonicoveFont.appFont(13, .semibold))
                        Image(systemName: playlistsExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                    }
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
                    .contentShape(Rectangle())
                }
                .buttonStyle(GlassPressButtonStyle(scale: 0.97))
            }
        }
    }

    private var playlistSectionTitle: String {
        if playlistSearchActive {
            return sonicoveLocalized("歌单搜索结果", "Playlist Search Results")
        }
        switch source {
        case .netease: return "推荐歌单"
        case .qq: return "QQ音乐热门歌单"
        case .kugou: return "歌单广场"
        case .kuwo: return "酷我音乐歌单"
        case .migu: return "咪咕音乐歌单"
        case .qishui: return "汽水音乐歌单"
        }
    }

    private var playlistEmptyText: String {
        if playlistSearchActive {
            return sonicoveLocalized("没有找到相关歌单", "No matching playlists found")
        }
        switch source {
        case .netease: return "推荐歌单暂时没有内容"
        case .qq: return "QQ音乐热门歌单暂未加载成功\n请稍后重试"
        case .kugou: return "歌单广场暂时没有内容"
        case .kuwo, .migu, .qishui: return "歌单暂时没有内容"
        }
    }

    private var collapsedPlaylistCount: Int { 6 }

    private var playlistDisplayItems: [Playlist] {
        playlistSearchActive ? playlistSearchResults : personalized
    }

    private var visiblePersonalizedPlaylists: [Playlist] {
        playlistsExpanded ? playlistDisplayItems : Array(playlistDisplayItems.prefix(collapsedPlaylistCount))
    }

    @ViewBuilder
    private var playlistSearchField: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer {
                playlistSearchFieldContent
                    .glassEffect(.regular, in: .rect(cornerRadius: 16))
            }
        } else {
            playlistSearchFieldContent
                .background {
                    SonicoveGlass(shape: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
        }
    }

    // MARK: - 新碟与歌手

    private var newAlbumsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: sonicoveLocalized("新碟上架", "New Releases"))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(newAlbums) { album in
                        Button {
                            SonicoveHaptics.tap()
                            openRoute(.album(album))
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                CoverImage(url: album.coverURL, size: isNativeClean ? 148 : 124, cornerRadius: 6)
                                Text(album.name)
                                    .font(SonicoveFont.appFont(isNativeClean ? 14 : 12, .semibold))
                                    .foregroundStyle(Color.sonicoveLabel)
                                    .lineLimit(1)
                                    .frame(width: isNativeClean ? 148 : 124, alignment: .leading)
                                Text(album.artistName.isEmpty ? sonicoveLocalized("未知歌手", "Unknown artist") : album.artistName)
                                    .font(SonicoveFont.appFont(11))
                                    .foregroundStyle(Color.sonicoveComment)
                                    .lineLimit(1)
                                    .frame(width: isNativeClean ? 148 : 124, alignment: .leading)
                            }
                        }
                        .buttonStyle(GlassPressButtonStyle(scale: 0.95))
                    }
                    Color.clear.frame(width: isNativeClean ? 0 : 8, height: 1)
                }
                .padding(.vertical, 2)
                .frame(height: isNativeClean ? 198 : 170)
            }
            .sonicoveCompatScrollClipDisabled()
            .padding(.trailing, isNativeClean ? -24 : 0)
        }
    }

    private var artistsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: sonicoveLocalized("歌手", "Artists"))
            if topArtists.isEmpty {
                Text(sonicoveLocalized("暂无音乐人", "No artists available"))
                    .font(SonicoveFont.appFont(13))
                    .foregroundStyle(Color.sonicoveComment)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 18)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 16) {
                        ForEach(topArtists) { artist in
                            Button {
                                SonicoveHaptics.tap()
                                openRoute(.artist(artist))
                            } label: {
                                VStack(spacing: 8) {
                                    CoverImage(url: artist.coverURL, size: isNativeClean ? 136 : 116, cornerRadius: isNativeClean ? 68 : 58)
                                    Text(artist.name)
                                        .font(SonicoveFont.appFont(isNativeClean ? 14 : 12, .semibold))
                                        .foregroundStyle(Color.sonicoveLabel)
                                        .lineLimit(1)
                                        .frame(width: isNativeClean ? 136 : 116)
                                }
                            }
                            .buttonStyle(GlassPressButtonStyle(scale: 0.95))
                        }
                        Color.clear.frame(width: isNativeClean ? 0 : 8, height: 1)
                    }
                    .padding(.vertical, 2)
                    .frame(height: isNativeClean ? 168 : 146)
                }
                .sonicoveCompatScrollClipDisabled()
                .padding(.trailing, isNativeClean ? -24 : 0)
            }
        }
    }

    @ViewBuilder
    private var playlistSearchFieldContent: some View {
        if #available(iOS 26, *) {
            ZStack(alignment: .trailing) {
                NativeSearchBar(
                    text: $playlistSearchText,
                    placeholder: playlistSearchPrompt,
                    onTextChange: { value in
                        if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, playlistSearchActive {
                            clearPlaylistSearch()
                        }
                    },
                    onSubmit: { _ in submitPlaylistSearch() }
                )
                if playlistSearchLoading {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Color.sonicoveAmber)
                        .padding(.trailing, 14)
                        .allowsHitTesting(false)
                }
            }
            .frame(height: 46)
        } else {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.sonicoveComment)

                TextField(playlistSearchPrompt, text: $playlistSearchText)
                    .font(SonicoveFont.appFont(14))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { submitPlaylistSearch() }

                if playlistSearchLoading {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Color.sonicoveAmber)
                } else if !playlistSearchText.isEmpty {
                    Button { clearPlaylistSearch() } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(Color.sonicoveComment.opacity(0.85))
                    }
                    .buttonStyle(.plain)
                }

                Button { submitPlaylistSearch() } label: {
                    Image(systemName: "arrow.right.circle.fill")
                        .font(.system(size: 19))
                        .foregroundStyle(Color.sonicoveAmber)
                }
                .buttonStyle(.plain)
                .disabled(playlistSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || playlistSearchLoading)
                .opacity(playlistSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
            }
            .padding(.horizontal, 13)
            .frame(height: 42)
            .background {
                SonicoveGlass(shape: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    @MainActor
    private func submitPlaylistSearch() {
        let keyword = playlistSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        playlistSearchTask?.cancel()
        guard !keyword.isEmpty else {
            clearPlaylistSearch()
            return
        }

        playlistSearchActive = true
        playlistSearchLoading = true
        playlistSearchResults = []
        playlistsExpanded = true

        playlistSearchTask = Task {
            do {
                let results: [Playlist]
                switch source {
                case .netease:
                    results = try await NetEaseAPI.shared.searchPlaylists(keyword: keyword, limit: 30)
                case .qq:
                    results = try await QQMusicAPI.shared.searchPlaylists(keyword: keyword, limit: 30)
                case .kugou:
                    results = []
                case .kuwo:
                    results = (try? await AdditionalCatalogSearchAPI.searchKuwoPlaylists(keyword: keyword, limit: 30)) ?? []
                case .migu:
                    results = (try? await AdditionalCatalogSearchAPI.searchMiguPlaylists(keyword: keyword, limit: 30)) ?? []
                case .qishui:
                    results = (try? await QishuiService.searchPlaylists(keyword: keyword, limit: 30)) ?? []
                }
                guard !Task.isCancelled else { return }
                playlistSearchResults = results
            } catch {
                guard !Task.isCancelled else { return }
                playlistSearchResults = []
            }
            playlistSearchLoading = false
        }
    }

    private var playlistSearchPrompt: String {
        switch source {
        case .netease:
            return sonicoveLocalized("搜索网易云歌单", "Search NetEase playlists")
        case .qq:
            return sonicoveLocalized("搜索 QQ 音乐歌单", "Search QQ Music playlists")
        case .kugou:
            return ""
        case .kuwo:
            return sonicoveLocalized("搜索酷我音乐歌单", "Search Kuwo playlists")
        case .migu:
            return sonicoveLocalized("搜索咪咕音乐歌单", "Search Migu playlists")
        case .qishui:
            return sonicoveLocalized("搜索汽水音乐歌单", "Search Qishui playlists")
        }
    }

    @MainActor
    private func clearPlaylistSearch() {
        playlistSearchTask?.cancel()
        playlistSearchTask = nil
        playlistSearchText = ""
        playlistSearchResults = []
        playlistSearchActive = false
        playlistSearchLoading = false
        playlistsExpanded = false
    }

    // MARK: - 动作

    @MainActor
    private func load(force: Bool = false) async {
        guard !homeRenderingPaused else { return }
        let cache = DiscoverCache.shared
        let requestedSource = source
        // 网易云非「全部」分类的歌单不缓存（切换分类即重新拉取）
        let requestedCat = neteaseCat
        let loadKey = "\(requestedSource.rawValue)|\(requestedCat)"
        // 普通重复任务直接复用当前请求；强制刷新必须允许替换旧请求，
        // 否则登录通知到达时会被首次启动时尚未完成的匿名请求拦截。
        if activeLoadKey == loadKey, !force {
            return
        }
        if !force,
           lastLoadedKey == loadKey,
           Date().timeIntervalSince(lastLoadedAt) < 20,
           hasAnyData {
            loading = false
            errorMessage = nil
            return
        }
        let loadToken = UUID()
        activeLoadKey = loadKey
        activeLoadToken = loadToken
        defer {
            if activeLoadToken == loadToken {
                activeLoadToken = nil
                activeLoadKey = nil
            }
        }
        // 缓存始终可用：切换分类或返回首页时先展示旧数据，避免反复出现加载态
        let cacheable = true
        if let cached = cache.cached(for: requestedSource), !force, cacheable {
            guard !Task.isCancelled, activeLoadToken == loadToken, requestedSource == source else { return }
            apply(cached)
            loading = false
            errorMessage = nil
            lastLoadedKey = loadKey
            lastLoadedAt = Date()
            if cache.isFresh(cached, source: requestedSource), !SonicoveNetworkStatus.shared.isReachable { return }
            // 缓存过期：先用缓存展示，后台静默刷新
        } else {
            loading = !hasAnyData
            errorMessage = nil
        }

        do {
            // 记录刷新前的推荐歌曲，用来判断这次刷新是否真的换了内容
            let previousKeys = dailySongs.map(\.identityKey)
            let snapshot = try await fetchSnapshot(for: requestedSource, neteaseCat: requestedCat)
            guard !Task.isCancelled, activeLoadToken == loadToken, requestedSource == source else { return }
            apply(snapshot)
            if force, !previousKeys.isEmpty,
               previousKeys == dailySongs.map(\.identityKey) {
                // 平台当天返回同一批歌：换一批热门/新歌，保证刷新能看到变化
                await rotateRecommendations(platform: requestedSource)
            }
            if cacheable, !snapshot.isEmpty {
                cache.save(snapshot, for: requestedSource)
            }
            loading = false
            errorMessage = nil
            lastLoadedKey = loadKey
            lastLoadedAt = Date()
        } catch {
            guard !Task.isCancelled, activeLoadToken == loadToken, requestedSource == source else { return }
            loading = false
            // 下拉刷新导致的取消不算失败
            let nsError = error as NSError
            if error is CancellationError
                || (nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled) {
                return
            }
            if !hasAnyData {
                errorMessage = error.localizedDescription
            }
        }
    }

    private var greetingLines: [String] {
        let custom = homeGreetingText.trimmingCharacters(in: .whitespacesAndNewlines)
        if custom.isEmpty { return [greeting] }
        return custom.components(separatedBy: .newlines)
    }

    private func greetingLineSize(_ index: Int) -> CGFloat {
        guard index < 3 else { return CGFloat(homeGreetingSize) }
        let value: Double
        switch index {
        case 0: value = homeGreetingLine1Size
        case 1: value = homeGreetingLine2Size
        default: value = homeGreetingLine3Size
        }
        return CGFloat(value > 0 ? value : homeGreetingSize)
    }

    private func greetingLineColor(_ index: Int) -> Color {
        guard index < 3 else { return homeGreetingColor }
        let raw: String
        switch index {
        case 0: raw = homeGreetingLine1ColorHex
        case 1: raw = homeGreetingLine2ColorHex
        default: raw = homeGreetingLine3ColorHex
        }
        return Color(hex: raw) ?? homeGreetingColor
    }

    private func greetingLineStyle(_ index: Int) -> AnyShapeStyle {
        let color = greetingLineColor(index)
        if homeGreetingGradient {
            let startHex: String
            let endHex: String
            switch index {
            case 0:
                startHex = homeGreetingLine1GradientStartHex
                endHex = homeGreetingLine1GradientEndHex
            case 1:
                startHex = homeGreetingLine2GradientStartHex
                endHex = homeGreetingLine2GradientEndHex
            case 2:
                startHex = homeGreetingLine3GradientStartHex
                endHex = homeGreetingLine3GradientEndHex
            default:
                startHex = ""
                endHex = ""
            }
            let start = Color(hex: startHex) ?? Color(hex: homeGreetingGradientStartHex) ?? color
            let end = Color(hex: endHex) ?? Color(hex: homeGreetingGradientEndHex) ?? color.opacity(0.42)
            return AnyShapeStyle(LinearGradient(
                colors: [start, end],
                startPoint: .top,
                endPoint: .bottom
            ))
        }
        return AnyShapeStyle(color)
    }

    private func greetingLineOffsetY(_ index: Int) -> CGFloat {
        guard index < 3 else { return 0 }
        switch index {
        case 0: return CGFloat(homeGreetingLine1OffsetY)
        case 1: return CGFloat(homeGreetingLine2OffsetY)
        default: return CGFloat(homeGreetingLine3OffsetY)
        }
    }

    @MainActor
    private func reloadAfterLoginUpdate(_ provider: SearchProvider) {
        // 登录态会改变推荐内容和会员状态，先切到对应平台，再绕过旧快照刷新。
        forceHomeReload = true
        homeReloadToken += 1
        if source == provider {
            // 刷新令牌会重启 .task，避免在当前视图生命周期中遗留旧缓存。
        } else {
            homeSourceRaw = provider.rawValue
        }
    }

    @MainActor
    private func replaceDailySongs(_ songs: [Song], for source: SearchProvider) {
        guard !songs.isEmpty else { return }
        dailySongs = songs
        guard var snapshot = DiscoverCache.shared.cached(for: source) else { return }
        snapshot.dailySongs = songs
        snapshot.savedAt = Date()
        DiscoverCache.shared.save(snapshot, for: source)
    }

    private var homeGreetingColor: Color {
        if let color = Color(hex: homeGreetingColorHex) { return color }
        return Color.sonicoveLabel
    }

    /// 网易云歌单广场：切换官方分类时单独拉取（不写缓存）
    @MainActor
    private func loadPlaylists(cat: String) async {
        guard source == .netease else { return }
        do {
            let pp = cat == "全部"
                ? try await NetEaseAPI.shared.highQualityPlaylists(limit: 18)
                : try await NetEaseAPI.shared.playlistSquare(cat: cat, order: "hot", limit: 18)
            personalized = pp
            errorMessage = nil
        } catch {
            // 分类拉取失败：保留现有歌单，不打断用户
        }
    }

    /// 刷新时内容没变：按轮次换关键词，重新取一批推荐歌曲
    @MainActor
    private func rotateRecommendations(platform: SearchProvider) async {
        let keywords = ["热歌", "新歌", "华语", "抖音热歌", "粤语", "欧美"]
        let keyword = keywords[homeReloadToken % keywords.count]
        let songs: [Song]
        switch platform {
        case .netease:
            songs = (try? await NetEaseAPI.shared.search(keyword: keyword, limit: 30)) ?? []
        case .qq:
            songs = (try? await QQMusicAPI.shared.searchSongs(keyword: keyword, limit: 30)) ?? []
        case .kugou:
            songs = (try? await KugouMusicAPI.shared.searchSongs(keyword: keyword, limit: 30)) ?? []
        case .kuwo:
            songs = (try? await AdditionalCatalogSearchAPI.searchKuwo(keyword: keyword, limit: 30)) ?? []
        case .migu:
            songs = (try? await AdditionalCatalogSearchAPI.searchMigu(keyword: keyword, limit: 30)) ?? []
        case .qishui:
            songs = (try? await QishuiService.searchSongs(keyword: keyword, limit: 30)) ?? []
        }
        guard !songs.isEmpty, platform == source else { return }
        dailySongs = songs
        SonicoveLogger.shared.log("首页推荐刷新无变化，已切换关键词：\(keyword) 数量=\(songs.count)", level: .info)
    }

    /// 网易云首页推荐：优先每日推荐，未登录/失败时回落到热门搜索，避免首页空着反复加载
    private static func netEaseHomeRecommend() async -> [Song] {
        if let daily = try? await NetEaseAPI.shared.dailyRecommend(), !daily.isEmpty {
            return daily
        }
        if let hot = try? await NetEaseAPI.shared.search(keyword: "热门歌曲", limit: 30), !hot.isEmpty {
            return hot
        }
        return []
    }

    private func fetchSnapshot(for source: SearchProvider, neteaseCat: String) async throws -> DiscoverCache.Snapshot {
        var snapshot = DiscoverCache.Snapshot()
        snapshot.savedAt = Date()
        switch source {
        case .qq:
            async let a: [Song] = (try? await QQMusicAPI.shared.recommendSongs(limit: 30)) ?? []
            async let b: [QQTopInfo] = (try? await QQMusicAPI.shared.topLists()) ?? []
            async let c: [Album] = (try? await QQMusicAPI.shared.newAlbums(limit: 18)) ?? []
            async let d: [Artist] = (try? await QQMusicAPI.shared.topArtists(limit: 18)) ?? []
            async let e: [Playlist] = (try? await QQMusicAPI.shared.hotPlaylists(limit: 18)) ?? []
            let (dr, tl, albums, artists, playlists) = await (a, b, c, d, e)
            snapshot.dailySongs = dr
            snapshot.qqTopLists = tl
            snapshot.newAlbums = albums
            snapshot.topArtists = artists
            snapshot.personalized = playlists
        case .netease:
            async let a: [TopList] = (try? await NetEaseAPI.shared.topLists()) ?? []
            async let b: [Song] = await Self.netEaseHomeRecommend()
            async let c: [Album] = (try? await NetEaseAPI.shared.newAlbums(limit: 18)) ?? []
            async let d: [Artist] = (try? await NetEaseAPI.shared.topArtists(limit: 18)) ?? []
            async let e: [Playlist] = (try? await NetEaseAPI.shared.recommendedHomePlaylists(loggedIn: auth.isLoggedIn, limit: 18)) ?? []
            let (tl, dr, albums, artists, playlists) = await (a, b, c, d, e)
            snapshot.topLists = tl
            snapshot.dailySongs = dr
            snapshot.newAlbums = albums
            snapshot.topArtists = artists
            snapshot.personalized = playlists
        case .kugou:
            async let songs = loadKugouDailySongs(limit: 30)
            async let ranks = KugouMusicAPI.shared.topLists(limit: 10)
            async let albums: [Album] = (try? await KugouMusicAPI.shared.newAlbums(limit: 18)) ?? []
            async let artists: [Artist] = (try? await KugouMusicAPI.shared.topArtists(limit: 18)) ?? []
            async let playlists: [Playlist] = (try? await KugouMusicAPI.shared.recommendPlaylists(limit: 18)) ?? []
            let (daily, top, newAlbums, topArtists, personalized) = await (songs, ranks, albums, artists, playlists)
            snapshot.dailySongs = daily
            snapshot.kugouTopLists = top
            snapshot.newAlbums = newAlbums
            snapshot.topArtists = topArtists
            snapshot.personalized = personalized
        case .kuwo, .migu, .qishui:
            // 酷我 / 咪咕 没有聚合首页接口：用热门歌曲 + 热门歌单把首页填满。
            if source == .kuwo {
                async let daily: [Song] = (try? await AdditionalCatalogSearchAPI.searchKuwo(
                    keyword: sonicoveLocalized("热门歌曲", "Hot Songs"), limit: 30)) ?? []
                async let lists: [Playlist] = (try? await AdditionalCatalogSearchAPI.searchKuwoPlaylists(
                    keyword: sonicoveLocalized("热门", "Hot"), limit: 18)) ?? []
                snapshot.dailySongs = await daily
                snapshot.personalized = await lists
            } else {
                async let daily: [Song] = (try? await AdditionalCatalogSearchAPI.searchMigu(
                    keyword: sonicoveLocalized("热门歌曲", "Hot Songs"), limit: 30)) ?? []
                async let lists: [Playlist] = (try? await AdditionalCatalogSearchAPI.searchMiguPlaylists(
                    keyword: sonicoveLocalized("热门", "Hot"), limit: 18)) ?? []
                snapshot.dailySongs = await daily
                snapshot.personalized = await lists
            }
        }
        return snapshot
    }

    private func loadKugouDailySongs(limit: Int) async -> [Song] {
        if let songs = try? await KugouMusicAPI.shared.everydayRecommend(limit: limit), !songs.isEmpty {
            return songs
        }
        return (try? await KugouMusicAPI.shared.searchSongs(keyword: "热门歌曲", limit: limit)) ?? []
    }

    @MainActor
    private func apply(_ snapshot: DiscoverCache.Snapshot) {
        // 只替换有内容的板块：某一路请求失败时不会把已有内容清空
        if !snapshot.dailySongs.isEmpty { dailySongs = snapshot.dailySongs }
        if !snapshot.newAlbums.isEmpty { newAlbums = snapshot.newAlbums }
        if !snapshot.topArtists.isEmpty { topArtists = snapshot.topArtists }
        if !snapshot.topLists.isEmpty { topLists = snapshot.topLists }
        if !snapshot.personalized.isEmpty { personalized = snapshot.personalized }
        if !snapshot.qqTopLists.isEmpty { qqTopLists = snapshot.qqTopLists }
        if !snapshot.kugouTopLists.isEmpty { kugouTopLists = snapshot.kugouTopLists }
    }

    private var hasAnyData: Bool {
        !dailySongs.isEmpty || !newAlbums.isEmpty || !topArtists.isEmpty
            || !topLists.isEmpty || !personalized.isEmpty
            || !qqTopLists.isEmpty || !kugouTopLists.isEmpty
    }
}

// MARK: - QQ 峰尖榜详情

struct QQTopListDetailView: View {

    /// 当前页面可下载的歌曲（与「播放全部」使用同一份列表）
    private var playlistSongsForDownload: [Song] { filteredTracks }

    @EnvironmentObject private var player: PlayerManager
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var theme: ThemeStore

    let topID: Int
    let name: String
    @State private var tracks: [Song] = []
    @State private var loading = true
    @State private var errorMessage: String?
    @State private var searchText = ""

    init(topID: Int, name: String) {
        self.topID = topID
        self.name = name
    }

    var body: some View {
        let _ = theme.accent
        ZStack {
            GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
            if loading {
                SonicoveDetailSongsLoadingState(coverSize: 96, rowCount: 10, showsRank: false)
            } else if let errorMessage {
                ErrorStateView(message: errorMessage) {
                    Task { await load() }
                }
            } else {
                ImmersiveSongListPage(
                    coverURL: tracks.first?.coverURL,
                    title: name,
                    subtitle: "QQ音乐",
                    countText: "\(tracks.count) 首",
                    songs: tracks
                )
                .navigationBarHidden(true)
            }
        }
        .navigationBarHidden(true)
        .task { await load() }
    }

    private var filteredTracks: [Song] {
        let kw = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !kw.isEmpty else { return tracks }
        return tracks.filter { song in
            song.name.lowercased().contains(kw)
                || song.artists.lowercased().contains(kw)
                || song.album.lowercased().contains(kw)
        }
    }

    @MainActor
    private func load() async {
        let cache = DetailSongsCache.shared
        let cacheKey = "qq-top-\(topID)"
        if let cached = cache.cachedSongs(for: cacheKey) {
            tracks = cached.songs
            loading = false
            errorMessage = nil
            if cache.isFresh(cached), !SonicoveNetworkStatus.shared.isReachable {
                return
            }
        } else {
            loading = true
            errorMessage = nil
        }
        do {
            let songs = try await QQMusicAPI.shared.topListSongs(topid: topID)
            if !songs.isEmpty {
                tracks = songs
                cache.save(songs, for: cacheKey)
            }
            loading = false
        } catch {
            if tracks.isEmpty {
                errorMessage = error.localizedDescription
            } else {
                SonicoveLogger.shared.log(
                    "QQ 排行榜详情后台刷新失败，继续使用缓存 topID=\(topID) error=\(error.localizedDescription)",
                    level: .warn
                )
            }
            loading = false
        }
    }
}

// MARK: - QQ 歌单内歌曲

struct QQPlaylistSongsSheet: View {

    /// 当前页面可下载的歌曲（与「播放全部」使用同一份列表）
    private var playlistSongsForDownload: [Song] { filteredTracks }

    @EnvironmentObject private var player: PlayerManager
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var theme: ThemeStore

    let playlist: Playlist
    @State private var tracks: [Song] = []
    @State private var loading = true
    @State private var errorMessage: String?
    @State private var searchText = ""

    var body: some View {
        let _ = theme.accent
        ZStack {
                GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
                Group {
                if loading {
                    SonicoveDetailSongsLoadingState(coverSize: 88, rowCount: 10, showsRank: false)
                } else if let errorMessage {
                    ErrorStateView(message: errorMessage) {
                        Task { await load() }
                    }
                } else {
                    List {
                        Section {
                            HStack(spacing: 12) {
                                GlassButton(title: "播放全部", systemName: "play.fill", prominent: true) {
                                    guard !filteredTracks.isEmpty else { return }
                                    SonicoveHaptics.tap()
                                    player.play(songs: filteredTracks, startAt: 0)
                                }
                                GlassButton(title: "随机播放", systemName: "shuffle", forceLiquid: true) {
                                    guard !filteredTracks.isEmpty else { return }
                                    SonicoveHaptics.tap()
                                    player.play(songs: filteredTracks, startAt: Int.random(in: 0..<filteredTracks.count))
                                }
                                SonicoveDownloadButton(songs: playlistSongsForDownload)
                            }
                            .listRowBackground(Color.clear)
                            .padding(.vertical, 8)
                        }
                        Section {
                            ForEach(Array(filteredTracks.enumerated()), id: \.element.identityKey) { index, song in
                                SongCell(song: song, glassRow: true) {
                                    player.play(songs: filteredTracks, startAt: index)
                                }
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                            }
                        }
                    }
                    .sonicoveScrollContentBackgroundHidden()
                    .listStyle(.plain)
                }
            }
            }
            .navigationTitle(playlist.name)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: sonicoveLocalized("搜索歌单内歌曲", "Search playlist songs"))
        .task { await load() }
    }

    private var filteredTracks: [Song] {
        let kw = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !kw.isEmpty else { return tracks }
        return tracks.filter { song in
            song.name.lowercased().contains(kw)
                || song.artists.lowercased().contains(kw)
                || song.album.lowercased().contains(kw)
        }
    }

    @MainActor
    private func load() async {
        loading = true
        errorMessage = nil
        do {
            tracks = try await QQMusicAPI.shared.playlistSongs(listID: playlist.id)
            loading = false
        } catch {
            errorMessage = error.localizedDescription
            loading = false
        }
    }
}

// MARK: - 每日推荐全部歌曲

struct DailySongsSheet: View {

    /// 当前页面可下载的歌曲（与「播放全部」使用同一份列表）
    private var playlistSongsForDownload: [Song] { filteredSongs }

    @EnvironmentObject private var player: PlayerManager
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var theme: ThemeStore

    let songs: [Song]
    let source: SearchProvider
    var onRefreshed: (([Song]) -> Void)? = nil
    @State private var searchText = ""
    @State private var displayedSongs: [Song]
    @State private var isRefreshing = false
    @State private var refreshError: String?

    init(songs: [Song], source: SearchProvider, onRefreshed: (([Song]) -> Void)? = nil) {
        self.songs = songs
        self.source = source
        self.onRefreshed = onRefreshed
        _displayedSongs = State(initialValue: songs)
    }

    var body: some View {
        let _ = theme.accent
        ZStack {
                GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
                Group {
                if displayedSongs.isEmpty {
                    EmptyStateView(icon: "sparkles", text: "今日推荐加载中，请稍后重试")
                } else {
                    List {
                    if let refreshError {
                        Text(refreshError)
                            .font(SonicoveFont.appFont(12, .medium))
                            .foregroundStyle(.red)
                            .listRowBackground(Color.clear)
                    }
                    Section {
                        HStack(spacing: 12) {
                            GlassButton(title: "播放全部", systemName: "play.fill", prominent: true) {
                                guard !filteredSongs.isEmpty else { return }
                                SonicoveHaptics.tap()
                                player.play(songs: filteredSongs, startAt: 0)
                            }
                            GlassButton(title: "随机播放", systemName: "shuffle", forceLiquid: true) {
                                guard !filteredSongs.isEmpty else { return }
                                SonicoveHaptics.tap()
                                player.play(songs: filteredSongs, startAt: Int.random(in: 0..<filteredSongs.count))
                            }
                            SonicoveDownloadButton(songs: playlistSongsForDownload)
                        }
                        .listRowBackground(Color.clear)
                        .padding(.vertical, 8)
                    }
                    Section {
                        ForEach(Array(filteredSongs.enumerated()), id: \.element.identityKey) { index, song in
                            SongCell(song: song, glassRow: true) {
                                SonicoveHaptics.tap()
                                player.play(songs: filteredSongs, startAt: index)
                            }
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        }
                    }
                }
                .sonicoveScrollContentBackgroundHidden()
                .listStyle(.plain)
                .refreshable {
                    await refreshDailySongs()
                }
                }
            }
            }
            .navigationTitle("今日推荐")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: sonicoveLocalized("搜索每日推荐", "Search daily recommendations"))
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await refreshDailySongs() }
                    } label: {
                        Image(systemName: isRefreshing ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
                    }
                    .disabled(isRefreshing)
                    .accessibilityLabel(Text("刷新每日推荐"))
                }
            }
            .task {
                await refreshDailySongs()
            }
    }

    private var filteredSongs: [Song] {
        let kw = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !kw.isEmpty else { return displayedSongs }
        return displayedSongs.filter { song in
            song.name.lowercased().contains(kw)
                || song.artists.lowercased().contains(kw)
                || song.album.lowercased().contains(kw)
        }
    }

    @MainActor
    private func refreshDailySongs() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        refreshError = nil
        defer { isRefreshing = false }

        do {
            let refreshed: [Song]
            switch source {
            case .netease:
                refreshed = try await NetEaseAPI.shared.dailyRecommend()
            case .qq:
                refreshed = try await QQMusicAPI.shared.recommendSongs(limit: 30)
            case .kugou:
                if let songs = try? await KugouMusicAPI.shared.everydayRecommend(limit: 30), !songs.isEmpty {
                    refreshed = songs
                } else {
                    refreshed = try await KugouMusicAPI.shared.searchSongs(keyword: "热门歌曲", limit: 30)
                }
            case .kuwo:
                refreshed = try await AdditionalCatalogSearchAPI.searchKuwo(
                    keyword: sonicoveLocalized("热门歌曲", "Hot Songs"), limit: 30)
            case .migu:
                refreshed = try await AdditionalCatalogSearchAPI.searchMigu(
                    keyword: sonicoveLocalized("热门歌曲", "Hot Songs"), limit: 30)
            case .qishui:
                refreshed = (try? await QishuiService.searchSongs(
                    keyword: sonicoveLocalized("热门歌曲", "Hot Songs"), limit: 30)) ?? []
            }
            guard !refreshed.isEmpty else { throw SonicoveDailyRecommendError.empty }
            displayedSongs = refreshed
            onRefreshed?(refreshed)
        } catch {
            refreshError = "刷新失败：\(error.localizedDescription)"
        }
    }
}

struct SonicoveProfileSheetBackground: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 16.4, *) {
            content.presentationBackground(.clear)
        } else {
            content
        }
    }
}

private enum SonicoveDailyRecommendError: LocalizedError {
    case empty

    var errorDescription: String? {
        "当前账号没有返回新的每日推荐内容"
    }
}
// MARK: - 排行榜详情

struct TopListDetailView: View {

    /// 当前页面可下载的歌曲（与「播放全部」使用同一份列表）
    private var playlistSongsForDownload: [Song] { filteredTracks }

    @EnvironmentObject private var player: PlayerManager
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var auth: AuthStore

    let topList: TopList
    @State private var tracks: [Song] = []
    @State private var loading = true
    @State private var errorMessage: String?
    @State private var searchText = ""

    init(topList: TopList) {
        self.topList = topList
    }

    var body: some View {
        let _ = theme.accent
        ZStack {
            GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
            if loading {
                SonicoveDetailSongsLoadingState(coverSize: 96, rowCount: 10, showsRank: false)
            } else if let errorMessage {
                ErrorStateView(message: errorMessage) {
                    Task { await load() }
                }
            } else {
                ImmersiveSongListPage(
                    coverURL: topList.coverURL,
                    title: sonicoveChartName(topList.name),
                    subtitle: "网易云音乐",
                    countText: "\(tracks.count) 首 · \(sonicoveChartSubtitle(topList.updateFrequency))",
                    songs: tracks
                )
                .navigationBarHidden(true)
            }
        }
        .navigationBarHidden(true)
        .task { await load() }
    }

    private var header: some View {
        HStack(spacing: 14) {
            CoverImage(url: topList.coverURL, size: 88, cornerRadius: 6)
            VStack(alignment: .leading, spacing: 6) {
                Text(sonicoveChartName(topList.name))
                    .font(SonicoveFont.appFont(18, .bold))
                    .foregroundStyle(Color.sonicoveLabel)
                Text(sonicoveChartSubtitle(topList.updateFrequency))
                    .font(SonicoveFont.appFont(12))
                    .foregroundStyle(Color.sonicoveComment)
                Text(sonicoveSongCountText(tracks.count))
                    .font(SonicoveFont.appFont(12))
                    .foregroundStyle(Color.sonicoveComment)
            }
            Spacer()
        }
        .padding(14)
        .background {
            SonicoveGlass(shape: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .sonicoveCardShadow(radius: 8, y: 3)
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var filteredTracks: [Song] {
        let kw = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !kw.isEmpty else { return tracks }
        return tracks.filter { song in
            song.name.lowercased().contains(kw)
                || song.artists.lowercased().contains(kw)
                || song.album.lowercased().contains(kw)
        }
    }

    @MainActor
    private func load() async {
        let cache = DetailSongsCache.shared
        let cacheKey = "netease-top-\(topList.id)"
        if let cached = cache.cachedSongs(for: cacheKey) {
            tracks = cached.songs
            loading = false
            errorMessage = nil
            if cache.isFresh(cached), !SonicoveNetworkStatus.shared.isReachable {
                return
            }
        } else {
            loading = true
            errorMessage = nil
        }
        do {
            let songs = try await NetEaseAPI.shared.playlistTracks(id: topList.id)
            if !songs.isEmpty {
                tracks = songs
                cache.save(songs, for: cacheKey)
            }
            loading = false
        } catch {
            if tracks.isEmpty {
                errorMessage = error.localizedDescription
            } else {
                SonicoveLogger.shared.log(
                    "网易云排行榜详情后台刷新失败，继续使用缓存 id=\(topList.id) error=\(error.localizedDescription)",
                    level: .warn
                )
            }
            loading = false
        }
    }
}

// MARK: - 酷狗排行榜详情

struct KugouTopListDetailView: View {

    /// 当前页面可下载的歌曲（与「播放全部」使用同一份列表）
    private var playlistSongsForDownload: [Song] { filteredTracks }

    @EnvironmentObject private var player: PlayerManager
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.dismiss) private var dismiss

    let topList: KugouTopInfo
    @State private var tracks: [Song] = []
    @State private var loading = true
    @State private var errorMessage: String?
    @State private var searchText = ""

    init(topList: KugouTopInfo) {
        self.topList = topList
    }

    var body: some View {
        let _ = theme.accent
        ZStack {
            GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
            if loading {
                SonicoveDetailSongsLoadingState(coverSize: 96, rowCount: 10, showsRank: false)
            } else if let errorMessage {
                ErrorStateView(message: errorMessage) {
                    Task { await load() }
                }
            } else if tracks.isEmpty {
                EmptyStateView(icon: "music.note.list", text: sonicoveLocalized("该排行榜暂无歌曲", "This chart has no songs yet"))
            } else {
                ImmersiveSongListPage(
                    coverURL: topList.coverURL,
                    title: topList.name,
                    subtitle: "酷狗音乐",
                    countText: "\(tracks.count) 首",
                    songs: tracks
                )
                .navigationBarHidden(true)
            }
        }
        .navigationBarHidden(true)
        .task { await load() }
    }

    private var header: some View {
        HStack(spacing: 14) {
            CoverImage(url: topList.coverURL, size: 88, cornerRadius: 6)
            VStack(alignment: .leading, spacing: 6) {
                Text(sonicoveChartName(topList.name))
                    .font(SonicoveFont.appFont(18, .bold))
                    .foregroundStyle(Color.sonicoveLabel)
                    .lineLimit(2)
                if !topList.updateFrequency.isEmpty {
                    Text(sonicoveChartSubtitle(topList.updateFrequency))
                        .font(SonicoveFont.appFont(12))
                        .foregroundStyle(Color.sonicoveComment)
                }
                Text(sonicoveSongCountText(tracks.count))
                    .font(SonicoveFont.appFont(12))
                    .foregroundStyle(Color.sonicoveComment)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background {
            SonicoveGlass(shape: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .sonicoveCardShadow(radius: 8, y: 3)
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var filteredTracks: [Song] {
        let kw = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !kw.isEmpty else { return tracks }
        return tracks.filter { song in
            song.name.lowercased().contains(kw)
                || song.artists.lowercased().contains(kw)
                || song.album.lowercased().contains(kw)
        }
    }

    @MainActor
    private func load() async {
        let cache = DetailSongsCache.shared
        let cacheKey = "kugou-top-\(topList.id)"
        if let cached = cache.cachedSongs(for: cacheKey) {
            tracks = cached.songs
            loading = false
            errorMessage = nil
            if cache.isFresh(cached), !SonicoveNetworkStatus.shared.isReachable {
                return
            }
        } else {
            loading = true
            errorMessage = nil
        }
        do {
            let songs = try await KugouMusicAPI.shared.rankSongs(rankID: topList.id)
            if !songs.isEmpty {
                tracks = songs
                cache.save(songs, for: cacheKey)
            }
            loading = false
        } catch {
            if tracks.isEmpty {
                errorMessage = error.localizedDescription
            } else {
                SonicoveLogger.shared.log(
                    "酷狗排行榜详情后台刷新失败，继续使用缓存 id=\(topList.id) error=\(error.localizedDescription)",
                    level: .warn
                )
            }
            loading = false
        }
    }
}

private struct HomeUnifiedSearchSheet: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var player: PlayerManager
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var platformPrefs = PlatformPreferenceStore.shared

    @State private var keyword = ""
    @State private var results: [Song] = []
    @State private var searching = false
    @State private var errorMessage: String?
    @State private var searchTask: Task<Void, Never>?
    @State private var debounceTask: Task<Void, Never>?
    @State private var searchController = SearchFieldController()

    private var providers: [SearchProvider] {
        platformPrefs.enabledSearchProviders
    }

    var body: some View {
        SonicoveNavigationStack {
            ZStack {
                GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
            VStack(spacing: 12) {
                searchField
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .navigationTitle("全平台搜索")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .onChange(of: keyword) { newValue in
            debounceTask?.cancel()
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                results = []
                errorMessage = nil
                return
            }
            debounceTask = Task {
                try? await Task.sleep(nanoseconds: 420_000_000)
                guard !Task.isCancelled else { return }
                await startSearch(trimmed)
            }
        }
        .onDisappear {
            debounceTask?.cancel()
            searchTask?.cancel()
        }
    }

    @ViewBuilder
    private var searchField: some View {
        if #available(iOS 26, *) {
            NativeSearchBar(
                text: $keyword,
                controller: searchController,
                placeholder: sonicoveLocalized("搜索三平台歌曲", "Search across three platforms"),
                onSubmit: { text in
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    debounceTask?.cancel()
                    Task { await startSearch(trimmed) }
                }
            )
            .frame(height: 46)
        } else {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.sonicoveComment)
                SearchTextField(
                    text: $keyword,
                    controller: searchController,
                    placeholder: sonicoveLocalized("搜索三平台歌曲", "Search across three platforms"),
                    textColor: UIColor.sonicoveLabel,
                    onSubmit: { text in
                        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        debounceTask?.cancel()
                        Task { await startSearch(trimmed) }
                    }
                )
                .frame(height: 34)
                .frame(maxWidth: .infinity)
                ZStack {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Color.sonicoveAmber)
                        .opacity(searching ? 1 : 0)
                }
                .frame(width: 20, height: 22)
                .animation(nil, value: searching)
                ZStack {
                    Button {
                        keyword = ""
                        results = []
                        errorMessage = nil
                        debounceTask?.cancel()
                        searchTask?.cancel()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(Color.sonicoveComment.opacity(0.85))
                    }
                    .buttonStyle(.plain)
                    .opacity(keyword.isEmpty ? 0 : 1)
                    .disabled(keyword.isEmpty)
                }
                .frame(width: 20, height: 22)
                Button {
                    let text = searchController.commit()
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    debounceTask?.cancel()
                    Task { await startSearch(trimmed) }
                } label: {
                    Text("搜索")
                        .font(SonicoveFont.appFont(13, .semibold))
                        .foregroundStyle(Color.sonicoveAmber)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background { SonicoveGlass(shape: Capsule()) }
                }
                .buttonStyle(GlassPressButtonStyle(scale: 0.9))
                .frame(width: 54, height: 30)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background {
                SonicoveGlass(shape: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .sonicoveCardShadow(radius: 8, y: 3)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private var content: some View {
        if keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            EmptyStateView(icon: "magnifyingglass", text: "输入歌名后会同时搜索网易云、QQ音乐和酷狗音乐")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorMessage, results.isEmpty {
            ErrorStateView(message: errorMessage) {
                Task { await startSearch(keyword) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if searching && results.isEmpty {
            unifiedSearchLoadingState
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if results.isEmpty {
            EmptyStateView(icon: "music.note", text: "暂未找到相关歌曲")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Text(sonicoveLocalized("找到 \(results.count) 首 · 全平台", "Found \(results.count) songs · All Platforms"))
                            .font(SonicoveFont.appFont(12))
                            .foregroundStyle(Color.sonicoveComment)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                            .truncationMode(.tail)
                            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                            .layoutPriority(1)
                        Button {
                            SonicoveHaptics.tap()
                            player.play(songs: results, startAt: 0)
                        } label: {
                            Label("播放全部", systemImage: "play.fill")
                                .font(SonicoveFont.appFont(12, .semibold))
                                .foregroundStyle(Color.sonicoveAmber)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background { SonicoveGlass(shape: Capsule()) }
                        }
                        .buttonStyle(.plain)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)

                    ForEach(Array(results.enumerated()), id: \.element.identityKey) { index, song in
                        SongCell(song: song) {
                            SonicoveHaptics.tap()
                            player.play(songs: results, startAt: index)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background {
                            SonicoveGlass(shape: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 120)
            }
            .sonicoveScrollIndicatorsHidden()
            .sonicoveScrollDismissesKeyboard()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var unifiedSearchLoadingState: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                HStack(spacing: 8) {
                    SonicoveShimmerSkeleton(cornerRadius: 5)
                        .frame(width: 168, height: 12)
                    Spacer(minLength: 0)
                    SonicoveShimmerSkeleton(cornerRadius: 16)
                        .frame(width: 78, height: 30)
                }
                .padding(.vertical, 8)

                ForEach(0..<9, id: \.self) { index in
                    HStack(spacing: 12) {
                        SonicoveShimmerSkeleton(cornerRadius: 8)
                            .frame(width: 46, height: 46)
                        VStack(alignment: .leading, spacing: 8) {
                            SonicoveShimmerSkeleton(cornerRadius: 5)
                                .frame(height: 13)
                                .frame(maxWidth: index.isMultiple(of: 3) ? 220 : 160, alignment: .leading)
                            SonicoveShimmerSkeleton(cornerRadius: 5)
                                .frame(width: index.isMultiple(of: 2) ? 140 : 96, height: 10)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background {
                        SonicoveGlass(shape: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
        .sonicoveScrollIndicatorsHidden()
        .sonicoveScrollDismissesKeyboard()
    }

    @MainActor
    private func startSearch(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        searchTask?.cancel()
        searchTask = Task {
            searching = true
            errorMessage = nil
            SonicoveLogger.shared.log("主页聚合搜索：\(trimmed)", level: .info)
            defer { if !Task.isCancelled { searching = false } }

            let enabledProviders = providers
            async let netease: [Song] = searchSongs(on: .netease, keyword: trimmed, enabledProviders: enabledProviders)
            async let qq: [Song] = searchSongs(on: .qq, keyword: trimmed, enabledProviders: enabledProviders)
            async let kugou: [Song] = searchSongs(on: .kugou, keyword: trimmed, enabledProviders: enabledProviders)

            let merged = await (netease + qq + kugou)
            guard !Task.isCancelled else { return }
            results = deduplicated(merged)
            if results.isEmpty {
                errorMessage = "三个平台都没有返回可展示的歌曲"
            } else {
                SonicoveHaptics.success()
            }
            SonicoveLogger.shared.log("主页聚合搜索完成：\(trimmed) 结果=\(results.count)", level: .info)
        }
        await searchTask?.value
    }

    private func searchSongs(on provider: SearchProvider, keyword: String, enabledProviders: [SearchProvider]) async -> [Song] {
        guard enabledProviders.contains(provider) else { return [] }
        switch provider {
        case .netease:
            return (try? await NetEaseAPI.shared.search(keyword: keyword, limit: 30)) ?? []
        case .qq:
            return (try? await QQMusicAPI.shared.searchSongs(keyword: keyword, limit: 30)) ?? []
        case .kugou:
            return (try? await KugouMusicAPI.shared.searchSongs(keyword: keyword, limit: 30)) ?? []
        case .kuwo:
            return (try? await AdditionalCatalogSearchAPI.searchKuwo(keyword: keyword, limit: 30)) ?? []
        case .migu:
            return (try? await AdditionalCatalogSearchAPI.searchMigu(keyword: keyword, limit: 30)) ?? []
        case .qishui:
            return (try? await QishuiService.searchSongs(keyword: keyword, limit: 30)) ?? []
        }
    }

    private func deduplicated(_ songs: [Song]) -> [Song] {
        var seen = Set<String>()
        var output: [Song] = []
        for song in songs {
            let key = "\(song.source.rawValue)-\(song.name.lowercased())-\(song.artists.lowercased())"
            if seen.insert(key).inserted {
                output.append(song)
            }
        }
        return output
    }
}
