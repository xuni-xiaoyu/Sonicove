import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers

struct ProfileView: View {
    /// 由主页头像以 sheet 打开时，使用主页同一套壁纸背景。
    var forceHomeBackdrop = false
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var player: PlayerManager
    @Environment(\.sonicoveUsesSharedRootBackdrop) private var usesSharedRootBackdrop
    @AppStorage("sonicove.themeMode") private var themeModeRaw = SonicoveThemeMode.system.rawValue
    @AppStorage("sonicove.uiStyle") private var uiStyleRaw = SonicoveUIStyle.liquid.rawValue
    @AppStorage("sonicove.homeHeaderHideSort") private var homeHeaderHideSort = false
    @AppStorage("sonicove.pauseHomeRendering") private var homeRenderingPaused = false

    @State private var showHistory = false
    @State private var showCollection = false

    /// 设置页（外观 + 歌词翻译等）
    @State private var showSettings = false
    /// 手动检查更新
    @State private var checkingUpdate = false
    /// 更新下载走 GitHub 加速镜像
    @AppStorage(UpdateChecker.acceleratorKey) private var updateAcceleratorEnabled = true
    @State private var updateResult: UpdateChecker.CheckResult?
    @State private var showUpdateResult = false
    @State private var didRefreshProfileAccount = false
    @State private var showAvatarPicker = false
    /// 名片上传 / 预览 / 删除
    @State private var showCardPicker = false
    @State private var showCardPreview = false
    @State private var showDeleteCardConfirm = false
    /// 「平台显示」在账号音源与同步面板里的展开状态
    @State private var profilePlatformExpanded = false
    /// 头像 / 功能宫格点「账号」时的提示态（账号面板固定在顶部）
    @State private var profilePlatformFocused = false
    /// 下载管理面板
    @State private var showDownloadManager = false
    @State private var showSponsorship = false
    @State private var showCommunityGroup = false
    // 账号音源与同步：各平台登录弹窗与退出确认
    @State private var showNeteaseLogin = false
    @State private var showQQLogin = false
    @State private var showKugouLogin = false
    @State private var confirmNeteaseLogout = false
    @State private var confirmQQLogout = false
    @State private var confirmKugouLogout = false
    /// 长按柱状图弹出的动作面板（更换 / 删除）
    @State private var showCardActions = false
    @ObservedObject private var cardStore = ProfileCardStore.shared
    @AppStorage("sonicove.profile.customNickname") private var customNickname = ""
    @ObservedObject private var avatarStore = SonicoveAvatarStore.shared
    @ObservedObject private var qqAuth = QQMusicAuth.shared
    @ObservedObject private var kugouAuth = KugouMusicAuth.shared
    @ObservedObject private var platformPrefs = PlatformPreferenceStore.shared
    @AppStorage("sonicove.language") private var languageRaw = AppLanguage.chinese.rawValue
    @AppStorage("sonicove.globalFloatingEffect") private var globalFloatingEffectRaw = SonicoveGlobalFloatingEffect.off.rawValue
    @AppStorage("sonicove.globalFloatingDensity") private var globalFloatingDensity = 1.0
    @AppStorage("sonicove.globalFloatingSize") private var globalFloatingSize = 1.0
    @AppStorage("sonicove.globalFloatingSpeed") private var globalFloatingSpeed = 1.0
    @AppStorage("sonicove.globalFloatingText") private var globalFloatingText = "❄️"
    @AppStorage("sonicove.globalFloatingRotation") private var globalFloatingRotation = 0.0
    @AppStorage("sonicove.globalFloatingSkew") private var globalFloatingSkew = 0.0

    private var themeMode: SonicoveThemeMode {
        SonicoveThemeMode(rawValue: themeModeRaw) ?? .system
    }

    private var isNativeClean: Bool {
        SonicoveUIStyle(rawValue: uiStyleRaw) == .nativeClean
    }

    private var isEnglish: Bool { languageRaw == AppLanguage.english.rawValue }

    private var displayPlatformSummary: String {
        if !isEnglish { return platformPrefs.summaryText }
        return platformPrefs.enabledSearchProviders.map { provider in
            switch provider {
            case .netease: return "NetEase Cloud Music"
            case .qq: return "QQ Music"
            case .kugou: return "Kugou Music"
            case .kuwo: return "Kuwo Music"
            case .migu: return "Migu Music"
            case .qishui: return "Qishui Music"
            }
        }.joined(separator: " / ")
    }

    private var appVersionText: String {
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2"
        return "Sonicove · \(ver)"
    }

    /// 登录状态的合并提示（展示各平台真实昵称）
    private var accountStatusLine: String {
        var parts: [String] = []
        if platformPrefs.isEnabled(SearchProvider.netease), auth.isLoggedIn {
            if let nick = auth.user?.nickname, !nick.isEmpty {
                parts.append("网易云音乐 \(nick)")
            } else {
                parts.append("网易云音乐 UID \(auth.user?.uid ?? 0)")
            }
        }
        if platformPrefs.isEnabled(SearchProvider.qq), qqAuth.isLoggedIn {
                parts.append(qqAuth.nickname.isEmpty ? (isEnglish ? "QQ Music Logged In" : "QQ 已登录") : qqAuth.nickname)
        }
        if platformPrefs.isEnabled(SearchProvider.kugou), kugouAuth.isLoggedIn {
                parts.append(kugouAuth.nickname.isEmpty ? (isEnglish ? "Kugou Music Logged In" : "酷狗已登录") : kugouAuth.nickname)
        }
        if parts.isEmpty {
            return isEnglish ? "Sign in to sync \(displayPlatformSummary) playlists" : "登录后可同步 \(platformPrefs.summaryText) 歌单"
        }
        return parts.joined(separator: " · ")
    }

    private var hasVisibleAccountLogin: Bool {
        (platformPrefs.isEnabled(SearchProvider.netease) && auth.isLoggedIn)
            || (platformPrefs.isEnabled(SearchProvider.qq) && qqAuth.isLoggedIn)
            || (platformPrefs.isEnabled(SearchProvider.kugou) && kugouAuth.isLoggedIn)
    }

    /// Delay presentation by one main-queue turn so the active profile tab
    /// finishes its update before the settings controller is created.
    private func openSettings() {
        guard !showSettings else { return }
        SonicoveHaptics.tap()
        // 不再在呈现前暂停主页渲染：暂停/恢复会和半屏 sheet 的玻璃采样互相抢占，
        // 是「点击设置闪退」的主要来源；这里只保证状态干净，靠设置页自身的
        // 性能模式（sonicoveSettingsPerformanceMode）兜住开销。
        homeRenderingPaused = false
        DispatchQueue.main.async {
            showSettings = true
        }
    }

    private func settingsScreen(_ screen: SettingsView) -> some View {
        screen
            .environmentObject(theme)
            .environmentObject(player)
            .environmentObject(auth)
    }

    /// 顶部标题 + 右上角设置齿轮
    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 6) {
                Text("我的")
                    .font(SonicoveFont.appFont(30, .bold))
                    .foregroundStyle(Color.sonicoveLabel)
            }
            Spacer()
            HStack(spacing: 10) {
                appearanceToggleButton
                GlassIconButton(systemName: "gearshape.fill", forceLiquid: true) {
                    openSettings()
                }
            }
        }
        .padding(.top, 8)
    }

    /// 标题右侧的深浅色切换：一个圆钮，太阳 / 月亮随当前模式切换，
    /// 点一下在浅色与深色之间来回切。
    private var appearanceToggleButton: some View {
        GlassIconButton(
            systemName: themeMode == .dark ? "moon.stars.fill" : "sun.max.fill",
            forceLiquid: true
        ) {
            SonicoveHaptics.select()
            withAnimation(.easeInOut(duration: 0.2)) {
                themeModeRaw = (themeMode == .dark ? SonicoveThemeMode.light : SonicoveThemeMode.dark).rawValue
            }
        }
        .accessibilityLabel(sonicoveLocalized("切换深浅色", "Toggle light or dark"))
    }

    private var appleHeader: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center) {
                Text("我的")
                    .font(SonicoveFont.appFont(38, .bold))
                    .foregroundStyle(Color.sonicoveLabel)
                Spacer(minLength: 12)
                appearanceToggleButton
                GlassIconButton(systemName: "gearshape", forceLiquid: true) {
                    openSettings()
                }
            }
            Rectangle()
                .fill(Color.sonicoveLabel.opacity(0.10))
                .frame(height: 1)
        }
        .padding(.top, 4)
    }

    var body: some View {
        let _ = theme.accent
        ZStack {
            if forceHomeBackdrop || !usesSharedRootBackdrop {
                // 头像入口作为主页延伸时始终沿用主页壁纸；常规“我的”页继续遵循同步开关。
                GlassBackdrop(
                    customColor: forceHomeBackdrop ? theme.customBackground : (theme.backgroundSyncAll ? theme.customBackground : nil),
                    homeMode: forceHomeBackdrop
                )
            }
            // 实例级 UITabBar 清透风格（固定全透明，无需调节）
            TabBarAppearanceConfigurator()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: isNativeClean ? 26 : 22) {
                    if isNativeClean {
                        appleHeader
                    } else {
                        header
                    }
                    customAvatarCard
                    accountEntryCard
                    recentAndDownloadsCard
                    appearanceCard
                    sponsorCard
                    profileVersionFooter
                }
                .padding(.horizontal, isNativeClean ? 24 : 16)
                .padding(.top, isNativeClean ? 14 : 8)
                .padding(.bottom, 190)
                .sonicoveAdaptiveContentWidth()
            }
            .sonicoveScrollIndicatorsHidden()
        }
        .task {
            guard !didRefreshProfileAccount else { return }
            didRefreshProfileAccount = true
            await auth.refreshAccount()
            if qqAuth.isLoggedIn {
                await qqAuth.fetchVIPStatus()
            }
        }
        .background {
            HighRefreshConfigurator()
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
        }
        .sheet(isPresented: $showCollection) {
            MyCollectionSheet()
                .environmentObject(theme)
                .environmentObject(player)
        }
        .sheet(isPresented: $showHistory) {
            HistoryView()
                .environmentObject(player)
                .environmentObject(auth)
                .environmentObject(theme)
        }
        .sheet(isPresented: $showAvatarPicker) {
            WallpaperPhotoPicker(allowsMultiple: false) { data in
                avatarStore.save(data: data)
            }
        }
        .sheet(isPresented: $showCommunityGroup) {
            CommunityGroupSheet()
                .environmentObject(theme)
        }
        .sheet(isPresented: $showSponsorship) {
            SponsorshipSheet()
                .environmentObject(theme)
        }
        .sheet(isPresented: $showDownloadManager) {
            DownloadManagerSheet()
                .environmentObject(theme)
        }
        .sheet(isPresented: $showNeteaseLogin) {
            LoginView()
                .environmentObject(theme)
                .environmentObject(auth)
        }
        .sheet(isPresented: $showQQLogin) {
            QQLoginSheet()
                .environmentObject(theme)
        }
        .sheet(isPresented: $showKugouLogin) {
            KugouLoginSheet()
                .environmentObject(theme)
        }
        .confirmationDialog("退出网易云登录？", isPresented: $confirmNeteaseLogout, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) {
                auth.logout()
                WebLoginDataCleaner.clearNetEase()
                ToastCenter.shared.show("已退出网易云账号")
            }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("退出 QQ 音乐？", isPresented: $confirmQQLogout, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) {
                qqAuth.logout()
                WebLoginDataCleaner.clearQQMusic()
                ToastCenter.shared.show("已退出 QQ 音乐")
            }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("退出酷狗音乐？", isPresented: $confirmKugouLogout, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) {
                kugouAuth.logout()
                WebLoginDataCleaner.clearKugou()
                ToastCenter.shared.show("已退出酷狗音乐")
            }
            Button("取消", role: .cancel) {}
        }
        .sheet(isPresented: $showCardPicker) {
            ProfileCardPicker { data, kind, duration in
                if cardStore.save(data: data, kind: kind, duration: duration) != nil {
                    SonicoveHaptics.success()
                    ToastCenter.shared.show(sonicoveLocalized("名片已更新", "Card updated"))
                } else {
                    ToastCenter.shared.show(sonicoveLocalized(
                        "名片保存失败，请换一张小于 20MB 的图片或视频",
                        "Could not save the card. Try an image or video under 20 MB"
                    ))
                }
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showCardPreview) {
            if let card = cardStore.current {
                ProfileCardPreviewSheet(item: card)
            }
        }
        .confirmationDialog(
            sonicoveLocalized("卡片背景", "Card background"),
            isPresented: $showCardActions,
            titleVisibility: .visible
        ) {
            Button(cardStore.current == nil
                   ? sonicoveLocalized("上传图片或视频", "Upload photo or video")
                   : sonicoveLocalized("更换图片或视频", "Replace photo or video")) {
                showCardPicker = true
            }
            if cardStore.current != nil {
                Button(sonicoveLocalized("删除卡片背景", "Remove card background"), role: .destructive) {
                    cardStore.removeCurrent()
                    SonicoveHaptics.success()
                    ToastCenter.shared.show(sonicoveLocalized("卡片背景已删除", "Card background removed"))
                }
            }
            Button(sonicoveLocalized("取消", "Cancel"), role: .cancel) {}
        }
        .confirmationDialog(
            sonicoveLocalized("删除当前名片？", "Delete this card?"),
            isPresented: $showDeleteCardConfirm,
            titleVisibility: .visible
        ) {
            Button(sonicoveLocalized("删除", "Delete"), role: .destructive) {
                cardStore.removeCurrent()
                SonicoveHaptics.success()
                ToastCenter.shared.show(sonicoveLocalized("名片已删除", "Card deleted"))
            }
            Button(sonicoveLocalized("取消", "Cancel"), role: .cancel) {}
        }
        .sheet(isPresented: $showSettings) {
            settingsScreen(SettingsView(onClose: { showSettings = false }))
                .modifier(SonicoveSheetModifier(detents: [.fraction(0.62), .large], dragIndicator: true))
                .modifier(SettingsLiquidSheetPresentation())
        }
        .alert("检查更新", isPresented: $showUpdateResult, presenting: updateResult) { result in
            switch result {
            case .update(let info):
                Button("立即更新") { UIApplication.shared.open(info.downloadURL) }
                Button("取消", role: .cancel) {}
            case .upToDate:
                Button("好", role: .cancel) {}
            case .failed:
                Button("好", role: .cancel) {}
            }
        } message: { result in
            switch result {
            case .update(let info):
                Text("发现新版本 \(info.version)，是否前往 GitHub 下载更新？")
            case .upToDate:
                Text("当前已是最新版本 \(UpdateChecker.currentVersion)")
            case .failed:
                Text("检查失败，请检查网络后重试")
            }
        }
    }

    private var totalPlayCount: Int {
        player.playCounts.values.reduce(0, +)
    }

    private var customAvatarCard: some View {
        VStack(spacing: 15) {
            HStack(spacing: 13) {
                Button {
                    SonicoveHaptics.tap()
                    showAvatarPicker = true
                } label: {
                    SonicoveAvatarView(remoteURL: nil, size: 58, useCustom: true)
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Color.white)
                                .frame(width: 20, height: 20)
                                .background(Color.sonicoveAmber, in: Circle())
                                .overlay(Circle().stroke(Color.sonicoveBackground, lineWidth: 2))
                        }
                }
                .buttonStyle(GlassPressButtonStyle(scale: 0.94))

                VStack(alignment: .leading, spacing: 5) {
                    TextField(isEnglish ? "Nickname" : "自定义昵称", text: $customNickname)
                        .font(SonicoveFont.appFont(17, .semibold))
                        .foregroundStyle(cardStore.current == nil ? Color.sonicoveLabel : Color.white)
                        .textFieldStyle(.plain)
                        .lineLimit(1)
                    Text(isEnglish ? "Your Sonicove listening record" : "Sonicove 本机听歌记录")
                        .font(SonicoveFont.appFont(12, .medium))
                        .foregroundStyle(cardStore.current == nil ? Color.sonicoveSecondary : Color.white.opacity(0.78))
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                profileCardButton
            }

            Rectangle()
                .fill(Color.sonicoveLabel.opacity(0.10))
                .frame(height: 1)

            HStack(spacing: 0) {
                profileStat(
                    title: isEnglish ? "Listening time" : "听歌时长",
                    value: player.formattedListeningDuration,
                    icon: "clock"
                )
                Rectangle()
                    .fill(Color.sonicoveLabel.opacity(0.10))
                    .frame(width: 1, height: 31)
                profileStat(
                    title: isEnglish ? "Play count" : "播放次数",
                    value: "\(totalPlayCount) \(isEnglish ? "plays" : "次")",
                    icon: "music.note"
                )
            }

        }
        .padding(16)
        .background {
            ZStack {
                // 名片作为整张卡片的背景（图片 / 视频），没设置时回落到玻璃底
                if let card = cardStore.current {
                    ProfileCardBackdrop(item: card, cornerRadius: 18)
                } else {
                    SonicoveGlass(shape: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .sonicoveCardShadow(radius: 8, y: 3)
    }

    private func profileStat(title: String, value: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.sonicoveAmber)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(SonicoveFont.appFont(11, .medium))
                    .foregroundStyle(Color.sonicoveSecondary)
                Text(value)
                    .font(SonicoveFont.appFont(15, .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            Spacer(minLength: 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 账号音源与同步（固定显示）

    /// 账号音源与同步面板：各平台固定列出，点平台行登录 / 退出；
    /// 「平台显示」收在这一组的最后一行，点按后展开勾选。
    private var accountEntryCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "person.2.badge.gearshape")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.sonicoveAmber)
                Text(sonicoveLocalized("账号音源与同步", "Accounts & Sync"))
                    .font(SonicoveFont.appFont(16, .bold))
                    .foregroundStyle(Color.sonicoveLabel)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 8)

            neteaseAccountRow
            accountRowDivider
            qqAccountRow
            accountRowDivider
            kugouAccountRow
            accountRowDivider
            platformDisplayRow

            Text(sonicoveLocalized(
                "点已登录的平台可退出登录或同步歌单；「平台显示」决定首页与歌单页可切换哪些平台。",
                "Tap a signed-in platform to sign out. Platforms controls which platforms appear elsewhere."
            ))
            .font(SonicoveFont.appFont(11))
            .foregroundStyle(Color.sonicoveComment)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 14)
        }
        .background {
            SonicoveGlass(shape: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.sonicoveAmber.opacity(profilePlatformFocused ? 0.65 : 0), lineWidth: 1.5)
                .allowsHitTesting(false)
        }
        .sonicoveCardShadow(radius: 8, y: 3)
    }

    /// 头像 / 宫格点到「账号」时：让账号面板轻微高亮，避免看不出入口在哪
    /// 最近播放 + 下载管理：同一张卡片里上下两行，中间只有细分割线，没有任何间距
    private var recentAndDownloadsCard: some View {
        VStack(spacing: 0) {
            profileEntryRow(
                icon: "bubble.left.and.bubble.right.fill",
                iconTint: Color(red: 0.14, green: 0.62, blue: 0.85),
                title: sonicoveLocalized("交流群", "Community"),
                trailingText: "t.me/Sonicove8"
            ) {
                showCommunityGroup = true
            }
            Rectangle()
                .fill(Color.sonicoveLabel.opacity(0.08))
                .frame(height: 1)
                .padding(.leading, 64)
            profileEntryRow(
                icon: "clock.fill",
                iconTint: Color(red: 0.98, green: 0.60, blue: 0.18),
                title: sonicoveLocalized("最近播放", "Recently played"),
                trailingText: player.history.isEmpty ? nil : "\(player.history.count)"
            ) {
                showHistory = true
            }
            Rectangle()
                .fill(Color.sonicoveLabel.opacity(0.08))
                .frame(height: 1)
                .padding(.leading, 64)
            profileEntryRow(
                icon: "bookmark.fill",
                iconTint: Color(red: 0.98, green: 0.76, blue: 0.20),
                title: sonicoveLocalized("收藏的歌单与专辑", "Saved playlists & albums"),
                trailingText: nil
            ) {
                showCollection = true
            }
            Rectangle()
                .fill(Color.sonicoveLabel.opacity(0.08))
                .frame(height: 1)
                .padding(.leading, 64)
            profileEntryRow(
                icon: "arrow.down.circle.fill",
                iconTint: Color(red: 0.15, green: 0.51, blue: 0.96),
                title: sonicoveLocalized("下载管理", "Downloads"),
                trailingText: nil
            ) {
                showDownloadManager = true
            }
        }
        .background {
            SonicoveGlass(shape: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .sonicoveCardShadow(radius: 8, y: 3)
    }

    /// 卡片里的入口行：彩色圆形图标 + 标题 + 右侧数量 + 箭头
    private func profileEntryRow(
        icon: String,
        iconTint: Color,
        title: String,
        trailingText: String?,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            SonicoveHaptics.tap()
            action()
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(iconTint)
                        .frame(width: 34, height: 34)
                    Image(systemName: icon)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                }
                Text(title)
                    .font(SonicoveFont.appFont(16, .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                Spacer(minLength: 8)
                if let trailingText {
                    Text(trailingText)
                        .font(SonicoveFont.appFont(13, .medium))
                        .foregroundStyle(Color.sonicoveComment)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.sonicoveComment.opacity(0.6))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .contentShape(Rectangle())
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.985))
    }

    /// 支持项目：底部入口，点开赞助页面
    private var sponsorCard: some View {
        Button {
            SonicoveHaptics.tap()
            showSponsorship = true
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "heart.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.sonicoveAmber)
                    Text(sonicoveLocalized("支持项目", "Support"))
                        .font(SonicoveFont.appFont(16, .semibold))
                        .foregroundStyle(Color.sonicoveAmber)
                }
                HStack(spacing: 12) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.sonicoveAmber)
                    Text(sonicoveLocalized("赞赏支持项目", "Sponsor this project"))
                        .font(SonicoveFont.appFont(16))
                        .foregroundStyle(Color.sonicoveLabel)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.sonicoveComment.opacity(0.6))
                }
                Text(sonicoveLocalized("感谢每一位支持 Sonicove 的朋友。", "Thanks to everyone supporting Sonicove."))
                    .font(SonicoveFont.appFont(11))
                    .foregroundStyle(Color.sonicoveComment)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { SonicoveGlass(shape: RoundedRectangle(cornerRadius: 18, style: .continuous)) }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .sonicoveCardShadow(radius: 8, y: 3)
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.98))
    }

    /// 外观：跟随系统 / 浅色 / 深色（原设置页的「主题模式」，移到这里）
    private var appearanceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "circle.lefthalf.filled")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                Text(sonicoveLocalized("外观", "Appearance"))
                    .font(SonicoveFont.appFont(16, .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                Spacer(minLength: 8)
            }
            Picker("外观", selection: $themeModeRaw) {
                ForEach(SonicoveThemeMode.allCases) { mode in
                    Text(LocalizedStringKey(mode.title)).tag(mode.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .tint(Color.sonicoveAmber)

            Text(sonicoveLocalized("外观设置会同步应用、播放器和设置页面。", "Appearance applies to the app, player and settings."))
                .font(SonicoveFont.appFont(11))
                .foregroundStyle(Color.sonicoveComment)
        }
        .padding(16)
        .background {
            SonicoveGlass(shape: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .sonicoveCardShadow(radius: 8, y: 3)
    }

    private func focusProfileAccounts() {
        withAnimation(.easeInOut(duration: 0.2)) {
            profilePlatformFocused = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            withAnimation(.easeOut(duration: 0.3)) {
                profilePlatformFocused = false
            }
        }
    }

    private var accountRowDivider: some View {
        Rectangle()
            .fill(Color.sonicoveLabel.opacity(0.08))
            .frame(height: 1)
            .padding(.leading, 66)
    }

    private var neteaseAccountRow: some View {
        accountPlatformRow(
            brand: "BrandNetease",
            title: sonicoveLocalized("网易云音乐", "NetEase Cloud Music"),
            subtitle: auth.isLoggedIn
                ? (auth.user?.nickname ?? sonicoveLocalized("已登录", "Signed in"))
                : sonicoveLocalized("未登录 · 同步歌单与播放记录", "Not signed in"),
            isLoggedIn: auth.isLoggedIn,
            action: {
                if auth.isLoggedIn { confirmNeteaseLogout = true } else { showNeteaseLogin = true }
            }
        )
    }

    private var qqAccountRow: some View {
        accountPlatformRow(
            brand: "BrandQQ",
            title: sonicoveLocalized("QQ 音乐", "QQ Music"),
            subtitle: qqAuth.isLoggedIn
                ? sonicoveLocalized("已登录", "Signed in")
                : sonicoveLocalized("未登录 · 同步账号资料", "Not signed in"),
            isLoggedIn: qqAuth.isLoggedIn,
            action: {
                if qqAuth.isLoggedIn { confirmQQLogout = true } else { showQQLogin = true }
            }
        )
    }

    private var kugouAccountRow: some View {
        accountPlatformRow(
            brand: "BrandKugou",
            title: sonicoveLocalized("酷狗音乐", "Kugou Music"),
            subtitle: kugouAuth.isLoggedIn
                ? sonicoveLocalized("已登录", "Signed in")
                : sonicoveLocalized("未登录 · 同步账号资料", "Not signed in"),
            isLoggedIn: kugouAuth.isLoggedIn,
            action: {
                if kugouAuth.isLoggedIn { confirmKugouLogout = true } else { showKugouLogin = true }
            }
        )
    }

    private func accountPlatformRow(
        brand: String,
        title: String,
        subtitle: String,
        isLoggedIn: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            SonicoveHaptics.tap()
            action()
        } label: {
            HStack(spacing: 14) {
                Image(brand)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(SonicoveFont.appFont(15, .semibold))
                        .foregroundStyle(Color.sonicoveLabel)
                    Text(subtitle)
                        .font(SonicoveFont.appFont(12))
                        .foregroundStyle(Color.sonicoveComment)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if isLoggedIn {
                    Text(sonicoveLocalized("已登录", "Signed in"))
                        .font(SonicoveFont.appFont(11, .semibold))
                        .foregroundStyle(Color.sonicoveAmber)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.sonicoveComment.opacity(0.55))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.99))
    }

    /// 平台显示：点按展开，勾选要在 App 内显示 / 可切换的平台
    private var platformDisplayRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                SonicoveHaptics.select()
                withAnimation(.easeInOut(duration: 0.22)) {
                    profilePlatformExpanded.toggle()
                }
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "checklist")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.sonicoveAmber)
                        .frame(width: 34, height: 34)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sonicoveLocalized("平台显示", "Platforms"))
                            .font(SonicoveFont.appFont(15, .semibold))
                            .foregroundStyle(Color.sonicoveLabel)
                        Text(profilePlatformSummary)
                            .font(SonicoveFont.appFont(12))
                            .foregroundStyle(Color.sonicoveComment)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: profilePlatformExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.sonicoveComment.opacity(0.55))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.99))

            if profilePlatformExpanded {
                PlatformPreferencePicker()
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var profilePlatformSummary: String {
        let names = platformPrefs.enabledSearchProviders.map(\.rawValue)
        return names.isEmpty
            ? sonicoveLocalized("选择要显示的平台", "Choose platforms")
            : names.joined(separator: " / ")
    }

    private var userCard: some View {
        VStack(spacing: 16) {
            Button {
                SonicoveHaptics.tap()
                // 登录入口统一在「账号音源与同步」面板里
                focusProfileAccounts()
            } label: {
                HStack(spacing: 14) {
                    // 头像：主题渐变描边环
                    SonicoveAvatarView(remoteURL: auth.user?.avatarURL, size: 64, useCustom: true)
                    .background(Color.sonicoveGlassFill, in: Circle())

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(auth.user?.nickname ?? (auth.isLoggedIn ? (isEnglish ? "NetEase Cloud Music Logged In" : "网易云音乐已登录") : (isEnglish ? "Guest · Tap to Sign In" : "免登录 · 点击登录")))
                                .font(SonicoveFont.appFont(20, .bold))
                                .foregroundStyle(Color.sonicoveLabel)
                                .lineLimit(1)
                            if auth.isLoggedIn, let badge = auth.user?.vipBadge {
                                VIPBadgeView(text: badge)
                            }
                        }
                        Text(accountStatusLine)
                            .font(SonicoveFont.appFont(12, .regular, .monospaced))
                            .foregroundStyle(Color.sonicoveComment)
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.sonicoveComment.opacity(0.7))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if (platformPrefs.isEnabled(SearchProvider.netease) && auth.isLoggedIn)
                || (platformPrefs.isEnabled(SearchProvider.qq) && qqAuth.isLoggedIn)
                || (platformPrefs.isEnabled(SearchProvider.kugou) && kugouAuth.isLoggedIn) {
                platformStatusRow
            }
        }
        .padding(16)
        .background {
                        SonicoveGlass(shape: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .sonicoveCardShadow(radius: 10, y: 4)
    }

    /// 每个登录平台单独展示登录成功状态（网易云 / QQ 音乐）
    private var platformStatusRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            if platformPrefs.isEnabled(SearchProvider.netease), auth.isLoggedIn {
                platformChip(imageName: "BrandNetease", name: "网易云音乐", status: auth.user?.nickname ?? "已登录", badge: auth.user?.vipBadge)
            }
            if platformPrefs.isEnabled(SearchProvider.qq), qqAuth.isLoggedIn {
                platformChip(imageName: "BrandQQ", name: "QQ 音乐", status: qqAuth.nickname.isEmpty ? "已登录" : qqAuth.nickname, badge: qqAuth.vipBadge)
            }
            if platformPrefs.isEnabled(SearchProvider.kugou), kugouAuth.isLoggedIn {
                platformChip(imageName: "BrandKugou", name: "酷狗音乐", status: kugouAuth.nickname.isEmpty ? "已登录" : kugouAuth.nickname, badge: kugouAuth.vipBadge)
            }
        }
        .padding(.top, 2)
    }

    private func platformChip(imageName: String, name: String, status: String, badge: String?) -> some View {
        HStack(spacing: 6) {
            Image(imageName)
                .resizable()
                .scaledToFit()
                .frame(width: 16, height: 16)
            Text(name)
                .font(SonicoveFont.appFont(12, .semibold))
                .foregroundStyle(Color.sonicoveLabel)
            Text(status)
                .font(SonicoveFont.appFont(11))
                .foregroundStyle(Color.sonicoveComment)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if let badge {
                VIPBadgeView(text: badge)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background { SonicoveSurface(shape: Capsule()) }
    }



    /// 壁纸格子：点击应用为当前背景；使用中的壁纸显示主题色边框+勾选；右上角删除
    private func wallpaperCell(path: String) -> some View {
        let isActive = path == theme.backgroundImagePath
        return ZStack(alignment: .topTrailing) {
            Button {
                SonicoveHaptics.tap()
                theme.applyWallpaper(at: path)
            } label: {
                Group {
                    if let img = SonicoveImageFileCache.image(at: path) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Color.sonicoveGlassFill
                    }
                }
                .frame(height: 108)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(alignment: .bottomTrailing) {
                    if isActive {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(Color.sonicoveAmber)
                            .background { SonicoveSurface(shape: Circle()) }
                            .padding(5)
                    }
                }
            }
            .buttonStyle(.plain)

            Button {
                SonicoveHaptics.medium()
                theme.deleteWallpaper(at: path)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.sonicoveComment)
                    .frame(width: 28, height: 28)
                    .background { SonicoveSurface(shape: Circle()) }
                    .clipShape(Circle())
                    .contentShape(Circle())
                    .padding(6)
            }
            .buttonStyle(.plain)
            .zIndex(2)
        }
    }

    /// 功能宫格：常用功能统一整合排版
    private var featuresGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "我的功能")
            VStack(spacing: 12) {
                featureCell(icon: "clock.arrow.circlepath", title: "播放历史", subtitle: String(format: NSLocalizedString("最近播放 %d 首", comment: ""), player.history.count)) {
                    showHistory = true
                }
                featureCell(icon: hasVisibleAccountLogin ? "checkmark.seal.fill" : "globe", title: isEnglish ? "Accounts and Sign-in" : "账号与登录", subtitle: hasVisibleAccountLogin ? accountStatusLine : (isEnglish ? "Sign in to \(displayPlatformSummary)" : "登录 \(platformPrefs.summaryText)")) {
                    SonicoveHaptics.tap()
                    // 账号面板已固定显示在页面顶部，这里只做定位提示
                    focusProfileAccounts()
                }
            }
        }
    }

    private func featureCell(icon: String, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        Button {
            SonicoveHaptics.tap()
            action()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15))
                    .foregroundStyle(Color.sonicoveAmber)
                    .frame(width: 34, height: 34)
                    .background(Color.sonicoveGlassFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(title))
                        .font(SonicoveFont.appFont(14, .semibold))
                        .foregroundStyle(Color.sonicoveLabel)
                        .lineLimit(2)
                        .minimumScaleFactor(0.82)
                    Text(subtitle)
                        .font(SonicoveFont.appFont(11))
                        .foregroundStyle(Color.sonicoveComment)
                        .lineLimit(2)
                        .minimumScaleFactor(0.78)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background {
                                SonicoveGlass(shape: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.97))
    }

    /// 检查更新
    private var updateLinkCard: some View {
        VStack(spacing: 0) {
            Button {
                SonicoveHaptics.tap()
                guard !checkingUpdate else { return }
                checkingUpdate = true
                Task {
                    let result = await UpdateChecker.checkNow()
                    await MainActor.run {
                        checkingUpdate = false
                        updateResult = result
                        showUpdateResult = true
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: checkingUpdate ? "arrow.triangle.2.circlepath" : "checkmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.sonicoveHighlight)
                        .frame(width: 26)
                        .rotationEffect(.degrees(checkingUpdate ? 360 : 0))
                        .animation(checkingUpdate ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: checkingUpdate)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(checkingUpdate ? "正在检查…" : "检查更新")
                            .font(SonicoveFont.appFont(14, .semibold))
                            .foregroundStyle(Color.sonicoveLabel)
                    }
                    Spacer()
                }
                .padding(16)
            }
            .buttonStyle(.plain)
            .disabled(checkingUpdate)

            Divider()
                .overlay(Color.sonicoveComment.opacity(0.14))
                .padding(.horizontal, 16)

            HStack(spacing: 10) {
                Image(systemName: "bolt.horizontal.circle.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.sonicoveHighlight)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text("更新下载走加速")
                        .font(SonicoveFont.appFont(14, .semibold))
                        .foregroundStyle(Color.sonicoveLabel)
                    Text("镜像加速 GitHub，直连慢时保持开启")
                        .font(SonicoveFont.appFont(11))
                        .foregroundStyle(Color.sonicoveComment)
                }
                Spacer(minLength: 8)
                Toggle("", isOn: $updateAcceleratorEnabled)
                    .labelsHidden()
                    .tint(Color.sonicoveHighlight)
            }
            .padding(16)
        }
        .background {
            SonicoveGlass(shape: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .sonicoveCardShadow(radius: 9, y: 3)
    }

    /// ID 右侧的音频柱状图：点击上传名片，长按删除当前名片
    private var profileCardButton: some View {
        Button {
            SonicoveHaptics.tap()
            // 点击频谱：上传卡片背景；已有卡片时再点即更换，删除走长按菜单
            showCardPicker = true
        } label: {
            SonicoveAudioBars(
                animating: player.isPlaying,
                tint: cardStore.current == nil ? Color.sonicoveAmber : Color.white.opacity(0.9)
            )
            .frame(width: 30, height: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(cardStore.current == nil
                            ? sonicoveLocalized("上传卡片背景", "Upload card background")
                            : sonicoveLocalized("更换卡片背景", "Change card background"))
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.6).onEnded { _ in
                SonicoveHaptics.tap()
                showCardActions = true
            }
        )
    }

    /// 我的页底部交流群入口
    private var profileVersionFooter: some View {
        Text(appVersionText)
            .font(SonicoveFont.appFont(11))
            .foregroundStyle(Color.sonicoveComment.opacity(0.7))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 2)
    }

}

// MARK: - 交流群二维码

struct CommunityQRSheet: View {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SonicoveNavigationStack {
            ZStack {
                GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
                VStack(spacing: 18) {
                    Image("CommunityQR")
                        .resizable()
                        .interpolation(.none)
                        .scaledToFit()
                        .padding(12)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .strokeBorder(Color.sonicoveComment.opacity(0.16), lineWidth: 0.8)
                        }
                        .padding(.horizontal, 24)
                    Text("扫码加入交流群")
                        .font(SonicoveFont.appFont(15, .semibold))
                        .foregroundStyle(Color.sonicoveLabel)
                    Text("如二维码过期，可在 GitHub 或更新说明中获取最新入口")
                        .font(SonicoveFont.appFont(11))
                        .foregroundStyle(Color.sonicoveComment)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 30)
                }
                .padding(.vertical, 22)
            }
            .navigationTitle("交流群")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .modifier(SonicoveSheetModifier(detents: [.medium, .large]))
    }
}

// MARK: - 统一账号登录面板（网易云 + QQ 音乐整合）

struct AccountHubSheet: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var auth: AuthStore
    @ObservedObject private var qqAuth = QQMusicAuth.shared
    @ObservedObject private var kugouAuth = KugouMusicAuth.shared
    @ObservedObject private var platformPrefs = PlatformPreferenceStore.shared
    @AppStorage("sonicove.language") private var languageRaw = AppLanguage.chinese.rawValue
    @Environment(\.dismiss) private var dismiss

    @State private var showNeteaseLogin = false
    @State private var showQQLogin = false
    @State private var showKugouLogin = false
    @State private var confirmNeteaseLogout = false
    @State private var confirmQQLogout = false
    @State private var confirmKugouLogout = false

    private var isEnglish: Bool { languageRaw == AppLanguage.english.rawValue }
    private var displayPlatformSummary: String {
        if !isEnglish { return platformPrefs.summaryText }
        return platformPrefs.enabledSearchProviders.map { provider in
            switch provider {
            case .netease: return "NetEase Cloud Music"
            case .qq: return "QQ Music"
            case .kugou: return "Kugou Music"
            case .kuwo: return "Kuwo Music"
            case .migu: return "Migu Music"
            case .qishui: return "Qishui Music"
            }
        }.joined(separator: " / ")
    }

    var body: some View {
        SonicoveNavigationStack {
            ZStack {
                GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionHeader(title: "账号")
                        if platformPrefs.isEnabled(SearchProvider.netease) { neteaseCard }
                        if platformPrefs.isEnabled(SearchProvider.qq) { qqCard }
                        if platformPrefs.isEnabled(SearchProvider.kugou) { kugouCard }
                    }
                    .padding(16)
                }
                .sonicoveScrollIndicatorsHidden()
            }
            .navigationTitle("账号登录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .sheet(isPresented: $showNeteaseLogin) {
            LoginView()
                .environmentObject(auth)
                .environmentObject(theme)
        }
        .sheet(isPresented: $showQQLogin) {
            QQLoginSheet()
                .environmentObject(theme)
        }
        .sheet(isPresented: $showKugouLogin) {
            KugouLoginSheet()
                .environmentObject(theme)
        }
        .confirmationDialog("退出网易云登录？", isPresented: $confirmNeteaseLogout, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) {
                auth.logout()
                WebLoginDataCleaner.clearNetEase()
                ToastCenter.shared.show("已退出网易云账号")
            }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("退出 QQ 音乐？", isPresented: $confirmQQLogout, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) {
                qqAuth.logout()
                WebLoginDataCleaner.clearQQMusic()
                ToastCenter.shared.show("已退出 QQ 音乐")
            }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("退出酷狗音乐？", isPresented: $confirmKugouLogout, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) {
                kugouAuth.logout()
                WebLoginDataCleaner.clearKugou()
                ToastCenter.shared.show("已退出酷狗音乐")
            }
            Button("取消", role: .cancel) {}
        }
    }

    /// 网易云账号卡片
    private var neteaseCard: some View {
        Button {
            SonicoveHaptics.tap()
            if auth.isLoggedIn { confirmNeteaseLogout = true } else { showNeteaseLogin = true }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(.white.opacity(0.06))
                        .frame(width: 48, height: 48)
                    Image("BrandNetease")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("网易云音乐")
                        .font(SonicoveFont.appFont(15, .semibold))
                        .foregroundStyle(Color.sonicoveLabel)
                    HStack(spacing: 6) {
                        Group {
                            if auth.isLoggedIn {
                                Text(auth.user?.nickname ?? NSLocalizedString("已登录", comment: ""))
                            } else {
                                Text(LocalizedStringKey("未登录 · 扫码登录同步歌单"))
                            }
                        }
                        .font(SonicoveFont.appFont(12))
                        .foregroundStyle(Color.sonicoveComment)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        if auth.isLoggedIn, let badge = auth.user?.vipBadge {
                            VIPBadgeView(text: badge)
                        }
                    }
                }
                Spacer()
                Text(auth.isLoggedIn ? "退出" : "登录")
                    .font(SonicoveFont.appFont(13, .medium))
                    .foregroundStyle(auth.isLoggedIn ? Color.red : Color.sonicoveAmber)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background { SonicoveSurface(shape: Capsule()) }
            }
            .padding(14)
            .background {
                                SonicoveGlass(shape: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.97))
    }

    /// QQ 音乐账号卡片
    private var qqCard: some View {
        Button {
            SonicoveHaptics.tap()
            if qqAuth.isLoggedIn { confirmQQLogout = true } else { showQQLogin = true }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(.white.opacity(0.06))
                        .frame(width: 48, height: 48)
                    Image("BrandQQ")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("QQ 音乐")
                        .font(SonicoveFont.appFont(15, .semibold))
                        .foregroundStyle(Color.sonicoveLabel)
                    HStack(spacing: 6) {
                        Group {
                            if qqAuth.isLoggedIn {
                                Text(qqAuth.nickname.isEmpty ? NSLocalizedString("已登录", comment: "") : qqAuth.nickname)
                            } else {
                                Text(LocalizedStringKey("未登录 · 网页 / 扫码 / Cookie 登录"))
                            }
                        }
                        .font(SonicoveFont.appFont(12))
                        .foregroundStyle(Color.sonicoveComment)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        if qqAuth.isLoggedIn, let badge = qqAuth.vipBadge {
                            VIPBadgeView(text: badge)
                        }
                    }
                }
                Spacer()
                Text(qqAuth.isLoggedIn ? "退出" : "登录")
                    .font(SonicoveFont.appFont(13, .medium))
                    .foregroundStyle(qqAuth.isLoggedIn ? Color.red : Color.sonicoveAmber)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background { SonicoveSurface(shape: Capsule()) }
            }
            .padding(14)
            .background {
                                SonicoveGlass(shape: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.97))
    }

    private var kugouCard: some View {
        Button {
            SonicoveHaptics.tap()
            if kugouAuth.isLoggedIn { confirmKugouLogout = true } else { showKugouLogin = true }
        } label: {
            HStack(spacing: 14) {
                Image("BrandKugou")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .shadow(color: Color(red: 0.08, green: 0.43, blue: 1.0).opacity(0.22), radius: 10, y: 4)
                VStack(alignment: .leading, spacing: 3) {
                    Text("酷狗音乐")
                        .font(SonicoveFont.appFont(15, .semibold))
                        .foregroundStyle(Color.sonicoveLabel)
                    HStack(spacing: 6) {
                        Group {
                            if kugouAuth.isLoggedIn {
                                Text(kugouAuth.nickname.isEmpty ? NSLocalizedString("已登录", comment: "") : kugouAuth.nickname)
                            } else {
                                Text(LocalizedStringKey("未登录 · App 扫码同步歌单"))
                            }
                        }
                        .font(SonicoveFont.appFont(12))
                        .foregroundStyle(Color.sonicoveComment)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        if kugouAuth.isLoggedIn, let badge = kugouAuth.vipBadge {
                            VIPBadgeView(text: badge)
                        }
                    }
                }
                Spacer()
                Text(kugouAuth.isLoggedIn ? "退出" : "登录")
                    .font(SonicoveFont.appFont(13, .medium))
                    .foregroundStyle(kugouAuth.isLoggedIn ? Color.red : Color.sonicoveAmber)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background { SonicoveSurface(shape: Capsule()) }
            }
            .padding(14)
            .background {
                SonicoveGlass(shape: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.97))
    }

}

// MARK: - 设置页（外观 + 歌词翻译，从「我的」右上角齿轮进入）

struct SettingsView: View {
    var onClose: (() -> Void)? = nil
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var player: PlayerManager
    @EnvironmentObject private var auth: AuthStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("sonicove.themeMode") private var themeModeRaw = SonicoveThemeMode.system.rawValue
    @AppStorage("sonicove.uiStyle") private var uiStyleRaw = SonicoveUIStyle.liquid.rawValue
    @AppStorage("sonicove.disableLiquidGlass") private var disableLiquidGlass = false
    @AppStorage("sonicove.language") private var languageRaw = AppLanguage.chinese.rawValue
    @AppStorage("sonicove.globalFloatingEffect") private var globalFloatingEffectRaw = SonicoveGlobalFloatingEffect.off.rawValue
    // 液态容器着色（SonicoveGlass / GlassCard 统一读取）
    @AppStorage(SonicoveLiquidTint.enabledKey) private var liquidTintEnabled = false
    @AppStorage(SonicoveLiquidTint.hexKey) private var liquidTintColorHex = SonicoveLiquidTint.accentToken
    @AppStorage(SonicoveLiquidTint.opacityKey) private var liquidTintOpacity = SonicoveLiquidTint.defaultOpacity
    // 界面精简开关
    @AppStorage("sonicove.hideAppearanceToggle") private var hideAppearanceToggle = false
    @AppStorage("sonicove.hideSponsorEntry") private var hideSponsorEntry = false
    @AppStorage("sonicove.globalFloatingDensity") private var globalFloatingDensity = 1.0
    @AppStorage("sonicove.globalFloatingSize") private var globalFloatingSize = 1.0
    @AppStorage("sonicove.globalFloatingSpeed") private var globalFloatingSpeed = 1.0
    @AppStorage("sonicove.globalFloatingText") private var globalFloatingText = "❄️"
    @AppStorage("sonicove.globalFloatingRotation") private var globalFloatingRotation = 0.0
    @AppStorage("sonicove.globalFloatingSkew") private var globalFloatingSkew = 0.0
    @AppStorage("sonicove.globalFloatingImageData") private var globalFloatingImageData = ""
    @AppStorage("sonicove.homeWallpaperBlur") private var homeWallpaperBlur = 0.0
    /// 底栏是否显示文字（关闭后只显示图标）
    @AppStorage("sonicove.tabLabelsVisible") private var tabLabelsVisible = true
    @AppStorage("sonicove.tabIconStyle") private var tabIconStyleRaw = SonicoveTabIconStyle.sfSymbols.rawValue
    @AppStorage("sonicove.legacyTabCornerRadius") private var legacyTabCornerRadius = 32.0
    @AppStorage("sonicove.legacyTabWidth") private var legacyTabWidth = 356.0
    @AppStorage("sonicove.legacyTabOffsetX") private var legacyTabOffsetX = 0.0
    @AppStorage("sonicove.legacyTabOffsetY") private var legacyTabOffsetY = 0.0
    /// 第三方音源播放会员歌成功时提醒，默认开启
    @AppStorage("sonicove.showThirdPartyVIPNotice") private var showThirdPartyVIPNotice = true
    @AppStorage("sonicove.showSongVIPBadge") private var showSongVIPBadge = true
    /// 高刷新率请求，默认开启
    @AppStorage("sonicove.enableHighRefresh") private var enableHighRefresh = true
    @AppStorage(SonicoveDownloadQuality.storageKey) private var downloadQualityRaw = SonicoveDownloadQuality.lossless.rawValue
    @AppStorage("sonicove.download.saveLyric") private var saveLyricWithDownload = true
    @State private var storageRefreshTick = 0
    @AppStorage("sonicove.audio.mixothers.v1") private var mixesWithOthers = false
    @AppStorage("sonicove.nowPlaying.enabled.v1") private var nowPlayingEnabled = true
    @AppStorage("sonicove.audioQuality") private var playbackAudioQualityRaw = SonicoveAudioQuality.hires.rawValue
    @AppStorage(PlayerManager.autoCrossPlatformFallbackKey) private var autoCrossPlatformFallback = true
    @AppStorage(PlayerManager.playbackSourcePreferenceKey) private var playbackSourcePreferenceRaw = PlaybackSourcePreference.automatic.rawValue
    @AppStorage(NetworkAudioQuality.connectionAwareKey) private var connectionAwareQuality = false
    @AppStorage(NetworkAudioQuality.wifiOfficialKey) private var wifiPlaybackAudioQualityRaw = SonicoveAudioQuality.hires.rawValue
    @AppStorage(NetworkAudioQuality.cellularOfficialKey) private var cellularPlaybackAudioQualityRaw = SonicoveAudioQuality.higher.rawValue
    @AppStorage("sonicove.favoriteDestination") private var favoriteDestinationRaw = FavoriteDestination.local.rawValue
    @AppStorage(SonicoveHaptics.enabledKey) private var hapticsEnabled = true
    @AppStorage("sonicove.playback.autoResumeLast") private var autoResumeLastPlayback = false
    @AppStorage("sonicove.labelColorHex") private var labelColorHex = ""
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
    @AppStorage("sonicove.pauseHomeRendering") private var homeRenderingPaused = false
    @AppStorage("sonicove.homeHideUsername") private var homeHideUsername = false
    @AppStorage("sonicove.homeHeaderHideSort") private var homeHeaderHideSort = false
    @AppStorage("sonicove.homeHeaderHideRefresh") private var homeHeaderHideRefresh = true
    @AppStorage(PlatformPreferenceStore.hidePickerKey) private var hidePlatformPicker = false
    @AppStorage("sonicove.home.dailySongsListStyle") private var dailySongsListStyle = false
    @ObservedObject private var sourceStore = UnblockSourceStore.shared
    @ObservedObject private var equalizer = SonicoveEqualizer.shared
    @AppStorage(ThirdPartyAudioQuality.storageKey) private var thirdPartyAudioQualityRaw = ThirdPartyAudioQuality.kb320.rawValue
    @AppStorage(NetworkAudioQuality.wifiThirdPartyKey) private var wifiThirdPartyAudioQualityRaw = ThirdPartyAudioQuality.flac.rawValue
    @AppStorage(NetworkAudioQuality.cellularThirdPartyKey) private var cellularThirdPartyAudioQualityRaw = ThirdPartyAudioQuality.kb320.rawValue
    @ObservedObject private var platformPrefs = PlatformPreferenceStore.shared
    @ObservedObject private var qqAuth = QQMusicAuth.shared
    @ObservedObject private var kugouAuth = KugouMusicAuth.shared

    @State private var appearanceExpanded = false
    @State private var appearanceDetailsExpanded = false
    @State private var platformExpanded = false
    @State private var playbackExpanded = false
    @State private var audioQualityExpanded = false
    @State private var showWallpaperPicker = false
    @State private var wallpaperAppearanceTarget: SonicoveWallpaperAppearance = .light
    @State private var showFontImporter = false
    @State private var showGreetingFontImporter = false
    /// 更新日志
    @State private var showChangelog = false
    @State private var backupDoc: BackupDocument?
    @State private var showExportBackup = false
    @State private var showRestorePicker = false
    @State private var pendingRestore: [String: Any]?
    @State private var showRestoreConfirm = false
    @State private var showSourceManager = false
    @State private var showEqualizer = false
    @State private var backupExpanded = false
    @State private var backupIncludeAccounts = false
    @State private var backupIncludeWallpapers = false
    @State private var backupMessage: String?
    @State private var clearingImageCache = false
    @State private var showAccountHub = false
    @State private var checkingUpdate = false
    @State private var updateResult: UpdateChecker.CheckResult?
    @State private var showUpdateResult = false
    @State private var disclaimerExpanded = false
    @State private var showFloatingImagePicker = false
    @State private var showTabVisibilitySettings = false
    @State private var settingsSearchText = ""
    @State private var settingsContentReady = false
    /// 听歌时长 / 播放统计云同步状态
    @ObservedObject private var listeningSync = ListeningStatsSync.shared

    private var themeMode: SonicoveThemeMode {
        SonicoveThemeMode(rawValue: themeModeRaw) ?? .system
    }

    private var isNativeClean: Bool {
        SonicoveUIStyle(rawValue: uiStyleRaw) == .nativeClean
    }

    private var usesCustomWallpaper: Bool {
        theme.backgroundSyncAll && theme.customBackgroundImage(for: colorScheme) != nil
    }

    /// iOS/iPadOS 26 and earlier can tear down a large full-screen SwiftUI tree
    /// while its presenting tab is being recomputed.  Present a stable shell
    /// first, then attach the existing settings content on the next run loop.
    private var defersSettingsContentForCompatibility: Bool {
        if #available(iOS 27, *) { return false }
        return true
    }

    private func settingsMatches(_ terms: String...) -> Bool {
        let query = settingsSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return terms.joined(separator: " ").localizedCaseInsensitiveContains(query)
    }

    private var customSourceCount: Int {
        sourceStore.managementVisibleSources.count
    }

    private var thirdPartyAudioQualityOptions: [ThirdPartyAudioQuality] {
        let options = sourceStore.availableThirdPartyQualities()
        return options.isEmpty ? ThirdPartyAudioQuality.allCases : options
    }

    private var thirdPartyAudioQualitySelection: Binding<ThirdPartyAudioQuality> {
        Binding(
            get: {
                let stored = ThirdPartyAudioQuality(sourceValue: thirdPartyAudioQualityRaw) ?? .kb320
                return thirdPartyAudioQualityOptions.first(where: { $0 == stored }) ?? thirdPartyAudioQualityOptions.first ?? .kb320
            },
            set: { newValue in
                thirdPartyAudioQualityRaw = newValue.rawValue
            }
        )
    }

    private var thirdPartyAudioQualityTitle: String {
        sonicoveLocalized("第三方音源音质", "Third-party source quality")
    }

    private var thirdPartyAudioQualityHint: String {
        sonicoveLocalized("会优先按所选音质解析第三方音源，不可用时会自动降级。", "Third-party sources will try the selected quality first and downgrade automatically when unavailable.")
    }

    private var thirdPartyAudioQualityOptionsSignature: String {
        thirdPartyAudioQualityOptions.map(\.rawValue).joined(separator: ",")
    }

    @ViewBuilder
    private func liquidQualityOptionBackground(selected: Bool) -> some View {
        ZStack {
            SonicoveGlass(shape: Capsule(), forceLiquid: true)
            if selected {
                Capsule()
                    .fill(Color.sonicoveAmber.opacity(0.16))
            }
        }
    }

    private func normalizeThirdPartyAudioQualitySelection() {
        let valid = thirdPartyAudioQualityOptions.first(where: { $0.rawValue == thirdPartyAudioQualityRaw }) ?? thirdPartyAudioQualityOptions.first ?? .kb320
        if valid.rawValue != thirdPartyAudioQualityRaw {
            thirdPartyAudioQualityRaw = valid.rawValue
        }
    }

    private var playbackAudioQualitySelection: Binding<SonicoveAudioQuality> {
        Binding(
            get: { SonicoveAudioQuality(rawValue: playbackAudioQualityRaw) ?? .hires },
            set: { playbackAudioQualityRaw = $0.rawValue }
        )
    }

    private var wifiPlaybackAudioQualitySelection: Binding<SonicoveAudioQuality> {
        Binding(
            get: { SonicoveAudioQuality(rawValue: wifiPlaybackAudioQualityRaw) ?? .hires },
            set: { wifiPlaybackAudioQualityRaw = $0.rawValue }
        )
    }

    private var cellularPlaybackAudioQualitySelection: Binding<SonicoveAudioQuality> {
        Binding(
            get: { SonicoveAudioQuality(rawValue: cellularPlaybackAudioQualityRaw) ?? .higher },
            set: { cellularPlaybackAudioQualityRaw = $0.rawValue }
        )
    }

    private var wifiThirdPartyAudioQualitySelection: Binding<ThirdPartyAudioQuality> {
        thirdPartyAudioQualityBinding(rawValue: $wifiThirdPartyAudioQualityRaw)
    }

    private var cellularThirdPartyAudioQualitySelection: Binding<ThirdPartyAudioQuality> {
        thirdPartyAudioQualityBinding(rawValue: $cellularThirdPartyAudioQualityRaw)
    }

    private func thirdPartyAudioQualityBinding(rawValue: Binding<String>) -> Binding<ThirdPartyAudioQuality> {
        Binding(
            get: {
                let stored = ThirdPartyAudioQuality(sourceValue: rawValue.wrappedValue) ?? .kb320
                return thirdPartyAudioQualityOptions.first(where: { $0 == stored }) ?? thirdPartyAudioQualityOptions.first ?? .kb320
            },
            set: { rawValue.wrappedValue = $0.rawValue }
        )
    }

    private var playbackQualitySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Image(systemName: "waveform")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.sonicoveAmber)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(sonicoveLocalized("播放音质", "Playback quality"))
                        .font(SonicoveFont.appFont(14, .semibold))
                        .foregroundStyle(Color.sonicoveLabel)
                    Text(sonicoveLocalized("按列表选择，无法使用时会由平台自动降级。", "Choose a quality below; the platform will downgrade automatically when unavailable."))
                        .font(SonicoveFont.appFont(10))
                        .foregroundStyle(Color.sonicoveComment)
                        .lineLimit(1)
                }
                Spacer()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(SonicoveAudioQuality.allCases) { quality in
                        let selected = playbackAudioQualitySelection.wrappedValue == quality
                        Button {
                            playbackAudioQualitySelection.wrappedValue = quality
                            SonicoveHaptics.select()
                        } label: {
                            HStack(spacing: 5) {
                                Text(quality.displayName)
                                if selected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9, weight: .bold))
                                }
                            }
                            .font(SonicoveFont.appFont(12, selected ? .semibold : .medium))
                            .foregroundStyle(selected ? Color.sonicoveAmber : Color.sonicoveLabel)
                            .padding(.horizontal, 12)
                            .frame(height: 31)
                            .background {
                                liquidQualityOptionBackground(selected: selected)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 1)
            }
        }
    }

    private var homeGreetingLines: [String] {
        let custom = homeGreetingText.trimmingCharacters(in: .whitespacesAndNewlines)
        if custom.isEmpty { return ["自动问候"] }
        return custom.components(separatedBy: .newlines)
    }

    private func greetingLineSizeBinding(_ index: Int) -> Binding<Double> {
        Binding(
            get: {
                switch index {
                case 0: return homeGreetingLine1Size > 0 ? homeGreetingLine1Size : homeGreetingSize
                case 1: return homeGreetingLine2Size > 0 ? homeGreetingLine2Size : homeGreetingSize
                default: return homeGreetingLine3Size > 0 ? homeGreetingLine3Size : homeGreetingSize
                }
            },
            set: { value in
                switch index {
                case 0: homeGreetingLine1Size = value
                case 1: homeGreetingLine2Size = value
                default: homeGreetingLine3Size = value
                }
            }
        )
    }

    private func greetingLineColorBinding(_ index: Int) -> Binding<Color> {
        Binding(
            get: {
                let raw: String
                switch index {
                case 0: raw = homeGreetingLine1ColorHex
                case 1: raw = homeGreetingLine2ColorHex
                default: raw = homeGreetingLine3ColorHex
                }
                return Color(hex: raw) ?? (Color(hex: homeGreetingColorHex) ?? Color.sonicoveLabel)
            },
            set: { color in
                let hex = color.hexString
                switch index {
                case 0: homeGreetingLine1ColorHex = hex
                case 1: homeGreetingLine2ColorHex = hex
                default: homeGreetingLine3ColorHex = hex
                }
            }
        )
    }

    private func greetingLineOffsetBinding(_ index: Int) -> Binding<Double> {
        Binding(
            get: {
                switch index {
                case 0: return homeGreetingLine1OffsetY
                case 1: return homeGreetingLine2OffsetY
                default: return homeGreetingLine3OffsetY
                }
            },
            set: { value in
                switch index {
                case 0: homeGreetingLine1OffsetY = value
                case 1: homeGreetingLine2OffsetY = value
                default: homeGreetingLine3OffsetY = value
                }
            }
        )
    }

    private func greetingLineGradientStartBinding(_ index: Int) -> Binding<Color> {
        Binding(
            get: {
                let raw: String
                switch index {
                case 0: raw = homeGreetingLine1GradientStartHex
                case 1: raw = homeGreetingLine2GradientStartHex
                default: raw = homeGreetingLine3GradientStartHex
                }
                return Color(hex: raw) ?? (Color(hex: homeGreetingGradientStartHex) ?? Color.sonicoveLabel)
            },
            set: { color in
                switch index {
                case 0: homeGreetingLine1GradientStartHex = color.hexString
                case 1: homeGreetingLine2GradientStartHex = color.hexString
                default: homeGreetingLine3GradientStartHex = color.hexString
                }
            }
        )
    }

    private func greetingLineGradientEndBinding(_ index: Int) -> Binding<Color> {
        Binding(
            get: {
                let raw: String
                switch index {
                case 0: raw = homeGreetingLine1GradientEndHex
                case 1: raw = homeGreetingLine2GradientEndHex
                default: raw = homeGreetingLine3GradientEndHex
                }
                return Color(hex: raw) ?? (Color(hex: homeGreetingGradientEndHex) ?? Color.sonicoveLabel)
            },
            set: { color in
                switch index {
                case 0: homeGreetingLine1GradientEndHex = color.hexString
                case 1: homeGreetingLine2GradientEndHex = color.hexString
                default: homeGreetingLine3GradientEndHex = color.hexString
                }
            }
        )
    }

    private func resetGreetingLineStyle(_ index: Int) {
        switch index {
        case 0:
            homeGreetingLine1Size = 0
            homeGreetingLine1ColorHex = ""
            homeGreetingLine1OffsetY = 0
            homeGreetingLine1GradientStartHex = ""
            homeGreetingLine1GradientEndHex = ""
        case 1:
            homeGreetingLine2Size = 0
            homeGreetingLine2ColorHex = ""
            homeGreetingLine2OffsetY = 0
            homeGreetingLine2GradientStartHex = ""
            homeGreetingLine2GradientEndHex = ""
        default:
            homeGreetingLine3Size = 0
            homeGreetingLine3ColorHex = ""
            homeGreetingLine3OffsetY = 0
            homeGreetingLine3GradientStartHex = ""
            homeGreetingLine3GradientEndHex = ""
        }
    }

    var body: some View {
        ZStack {
            // Settings is presented over the home screen. Sample the same
            // wallpaper/backdrop as the home cards so its clear glass does not
            // turn into a milky white surface at either sheet detent.
            GlassBackdrop(customColor: theme.customBackground, homeMode: true)
            SettingsCompactGlassSurface()
            if settingsContentReady {
                settingsScrollContent
            } else {
                ProgressView()
                    .tint(Color.sonicoveAmber)
                    .controlSize(.regular)
            }
        }
        .environment(\.sonicoveSettingsPerformanceMode, false)
        .preferredColorScheme(themeMode.colorScheme)
        .onDisappear {
            // 设置关闭后必须复位主页渲染暂停，避免返回主页后一直停在暂停状态
            homeRenderingPaused = false
        }
        .onAppear {
            wallpaperAppearanceTarget = colorScheme == .dark ? .dark : .light
            if defersSettingsContentForCompatibility {
                DispatchQueue.main.async {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        settingsContentReady = true
                    }
                }
            } else {
                settingsContentReady = true
            }
            if #unavailable(iOS 26) {
                HighRefreshKeeper.shared.suspendTemporarily()
            }
        }
        .sheet(isPresented: $showWallpaperPicker) {
            WallpaperPhotoPicker { data in
                theme.addWallpaper(data, for: wallpaperAppearanceTarget.colorScheme)
                SonicoveHaptics.success()
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showFloatingImagePicker) {
            WallpaperPhotoPicker(allowsMultiple: false) { data in
                if let base64 = normalizedFloatingImageBase64(from: data) {
                    globalFloatingImageData = base64
                }
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showFontImporter) {
            FontDocumentPicker { url in
                installFont(from: url)
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showGreetingFontImporter) {
            FontDocumentPicker { url in
                installGreetingFont(from: url)
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showChangelog) {
            ChangelogListView()
                .environmentObject(theme)
        }
        .fileExporter(
            isPresented: $showExportBackup,
            document: backupDoc,
            contentType: .json,
            defaultFilename: "Sonicove设置备份-\(Self.backupDateString())"
        ) { result in
            switch result {
            case .success:
                backupMessage = "配置备份已导出"
                ToastCenter.shared.show("配置备份已导出")
            case .failure(let error):
                backupMessage = "导出失败：\(error.localizedDescription)"
                ToastCenter.shared.show("导出失败")
            }
        }
        .sheet(isPresented: $showSourceManager) {
            ThirdPartySourceManagerSheet()
                .environmentObject(theme)
        }
        .alert("检查更新", isPresented: $showUpdateResult, presenting: updateResult) { result in
            switch result {
            case .update(let info):
                Button("立即更新") { UIApplication.shared.open(info.downloadURL) }
                Button("取消", role: .cancel) {}
            case .upToDate, .failed:
                Button("好", role: .cancel) {}
            }
        } message: { result in
            switch result {
            case .update(let info):
                Text("发现新版本 (info.version)，是否前往更新页？")
            case .upToDate:
                Text("当前已是最新版本")
            case .failed:
                Text("检查失败，请检查网络后重试")
            }
        }
        .sheet(isPresented: $showEqualizer) {
            EqualizerSettingsView()
                .environmentObject(theme)
        }
        .sheet(isPresented: $showTabVisibilitySettings) {
            TabVisibilitySettingsSheet()
                .environmentObject(theme)
        }
        .fullScreenCover(isPresented: $showRestorePicker) {
            BackupDocumentPicker { url in
                handleBackupImport(url)
            }
            .ignoresSafeArea()
        }
        .confirmationDialog("导入备份将覆盖当前部分设置，是否继续？", isPresented: $showRestoreConfirm, titleVisibility: .visible) {
            Button("恢复", role: .destructive) {
                applyRestore(pendingRestore)
            }
            Button("取消", role: .cancel) {}
        }
        .onAppear {
            homeRenderingPaused = true
        }
        .onDisappear {
            homeRenderingPaused = false
            if #unavailable(iOS 26) {
                HighRefreshKeeper.shared.resumeAfterTemporaryPause()
            }
        }
    }

    private var settingsScrollContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                AnyView(settingsHeader)
                AnyView(settingsSearchField)
                AnyView(coreSettingsGroup)
                AnyView(playbackSettingsGroup)
                AnyView(utilitySettingsGroup)
                AnyView(advancedSettingsGroup)
                if !hasSettingsSearchResults {
                    Text("没有找到相关设置")
                        .font(SonicoveFont.appFont(14))
                        .foregroundStyle(Color.sonicoveComment)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 40)
            .sonicoveAdaptiveContentWidth()
        }
        .sonicoveScrollIndicatorsHidden()
    }

    private func closeSettings() {
        SonicoveHaptics.tap()
        // 关闭设置时复位主页渲染暂停，避免返回后主页一直不刷新
        homeRenderingPaused = false
        onClose?()
        dismiss()
    }

    /// 账号登录已移到「我的」页，设置里不再提供入口
    private var showAccountSettings: Bool { false }

    private var settingsSearchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.sonicoveComment)
            TextField("搜索设置", text: $settingsSearchText)
                .font(SonicoveFont.appFont(16, .medium))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !settingsSearchText.isEmpty {
                Button {
                    settingsSearchText = ""
                    SonicoveHaptics.tap()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.sonicoveComment.opacity(0.7))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
        .background {
            SonicoveGlass(shape: Capsule(), forceLiquid: true)
        }
        .overlay {
            Capsule()
                .strokeBorder(Color.sonicoveLabel.opacity(0.08), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private var showAppearanceSettings: Bool { settingsMatches("主题 外观 背景 壁纸 字体 底栏 颜色") }
    private var showPlatformSettings: Bool { settingsMatches("平台 显示 网易云 QQ 酷狗") }
    private var showAudioSettings: Bool { settingsMatches("音源 音质 网络 Wi-Fi 蜂窝 导入") }
    private var showPlaybackSettings: Bool { settingsMatches("播放 触感 锁屏 灵动岛 收藏") }
    private var showEqualizerSettings: Bool { settingsMatches("均衡器 音效") }
    private var showBackupSettings: Bool { settingsMatches("备份 恢复 导出 导入 缓存") }
    private var showChangelogSettings: Bool { settingsMatches("更新 日志 版本") }
    private var showSupportSettings: Bool { settingsMatches("帮助 声明 检查更新") }
    private var showListeningStatsSettings: Bool { settingsMatches("听歌时长 播放统计 云同步 同步 iCloud") }
    private var showRuntimeSettings: Bool { settingsMatches("运行环境 设备 系统 型号 标识 屏幕 尺寸 版本") }

    private var hasSettingsSearchResults: Bool {
        showAccountSettings || showAppearanceSettings || showPlatformSettings
            || showAudioSettings || showPlaybackSettings || showEqualizerSettings
            || showBackupSettings || showChangelogSettings || showSupportSettings
            || showListeningStatsSettings || showRuntimeSettings
    }

    @ViewBuilder
    private var coreSettingsGroup: some View {
        if showAccountSettings || showAppearanceSettings || showPlatformSettings {
            SettingsCatalogGroup {
                if showAppearanceSettings { appearanceSection }
            }
        }
    }

    @ViewBuilder
    private var playbackSettingsGroup: some View {
        if showAudioSettings || showPlaybackSettings || showEqualizerSettings {
            SettingsCatalogGroup {
                if showAudioSettings { audioQualitySection }
                if showAudioSettings && (showPlaybackSettings || showEqualizerSettings) { catalogDivider }
                if showPlaybackSettings { playbackSection }
                if showPlaybackSettings && showEqualizerSettings { catalogDivider }
                if showEqualizerSettings { performanceSection }
                if showEqualizerSettings { catalogDivider }
                if showEqualizerSettings { equalizerSection }
            }
        }
    }

    @ViewBuilder
    private var utilitySettingsGroup: some View {
        if showBackupSettings || showChangelogSettings || showSupportSettings {
            SettingsCatalogGroup {
                if showBackupSettings { storageSection }
                if showBackupSettings { catalogDivider }
                if showBackupSettings { backupSection }
                if showBackupSettings && (showChangelogSettings || showSupportSettings) { catalogDivider }
                if showChangelogSettings { changelogSection }
                if showChangelogSettings && showSupportSettings { catalogDivider }
                if showSupportSettings { settingsSupportSection }
            }
        }
    }

    // MARK: - 设置页头部与关闭

    /// 设置页顶部：标题 + 明确的关闭按钮。
    /// 半屏 sheet 原本只能靠下滑关闭，部分机型下滑手势会被内容滚动吃掉，
    /// 这里补一个固定入口，保证「设置界面无法返回」不会再出现。
    private var settingsHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(sonicoveLocalized("设置", "Settings"))
                .font(SonicoveFont.appFont(24, .bold))
                .foregroundStyle(Color.sonicoveLabel)
            Spacer(minLength: 8)
            Button {
                closeSettings()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.sonicoveLabel)
                    .frame(width: 32, height: 32)
                    .background {
                        SonicoveGlass(shape: Circle(), forceLiquid: true)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(sonicoveLocalized("关闭设置", "Close settings"))
        }
        .padding(.horizontal, 4)
        .padding(.top, 4)
    }

    // MARK: - 液态容器颜色调节

    private var liquidTintSettingsBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "paintbrush.pointed.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.sonicoveAmber)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(sonicoveLocalized("液态容器颜色", "Liquid container tint"))
                        .font(SonicoveFont.appFont(15))
                        .foregroundStyle(Color.sonicoveLabel)
                    Text(sonicoveLocalized("统一调整所有液态玻璃容器的着色", "Tint every liquid glass surface at once"))
                        .font(SonicoveFont.appFont(11))
                        .foregroundStyle(Color.sonicoveComment)
                }
                Spacer(minLength: 8)
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(liquidTintPreviewColor)
                    .frame(width: 34, height: 22)
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                    }
            }

            Picker("液态容器颜色", selection: liquidTintPresetBinding) {
                ForEach(SonicoveLiquidTintPreset.allCases) { preset in
                    Text(LocalizedStringKey(preset.title)).tag(preset.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .tint(Color.sonicoveAmber)

            if liquidTintPresetRaw == SonicoveLiquidTintPreset.custom.rawValue {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Self.liquidTintPalette, id: \.self) { hex in
                            let selected = liquidTintColorHex.caseInsensitiveCompare(hex) == .orderedSame
                            Button {
                                liquidTintColorHex = hex
                                SonicoveHaptics.select()
                            } label: {
                                Circle()
                                    .fill(Color(hex: hex) ?? Color.gray)
                                    .frame(width: 26, height: 26)
                                    .overlay {
                                        Circle()
                                            .strokeBorder(
                                                selected ? Color.sonicoveAmber : Color.primary.opacity(0.12),
                                                lineWidth: selected ? 2 : 1
                                            )
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 1)
                }
                TextField("#RRGGBB", text: $liquidTintColorHex)
                    .textFieldStyle(.roundedBorder)
                    .font(SonicoveFont.appFont(13))
                    .autocapitalization(.allCharacters)
                    .disableAutocorrection(true)
            }

            if liquidTintPresetRaw != SonicoveLiquidTintPreset.off.rawValue {
                HStack(spacing: 10) {
                    Text(sonicoveLocalized("强度", "Strength"))
                        .font(SonicoveFont.appFont(13))
                        .foregroundStyle(Color.sonicoveComment)
                    Slider(value: $liquidTintOpacity, in: 0...SonicoveLiquidTint.maxOpacity, step: 0.02)
                        .tint(Color.sonicoveAmber)
                    Text("\(Int((liquidTintOpacity * 100).rounded()))%")
                        .font(SonicoveFont.appFont(12, .semibold))
                        .foregroundStyle(Color.sonicoveLabel)
                        .frame(width: 44, alignment: .trailing)
                }
            }
        }
    }

    private static let liquidTintPalette: [String] = [
        "FF5E5E", "FF9F45", "FFD166", "7BD88F",
        "4FC3F7", "7C8CFF", "B07CFF", "FF7AB6",
        "FFFFFF", "101010"
    ]

    /// 当前预设（关闭 / 跟随强调色 / 自定义）由三个存储键共同推导
    private var liquidTintPresetRaw: String {
        guard liquidTintEnabled else { return SonicoveLiquidTintPreset.off.rawValue }
        return liquidTintColorHex == SonicoveLiquidTint.accentToken
            ? SonicoveLiquidTintPreset.accent.rawValue
            : SonicoveLiquidTintPreset.custom.rawValue
    }

    private var liquidTintPresetBinding: Binding<String> {
        Binding(
            get: { liquidTintPresetRaw },
            set: { newValue in
                switch SonicoveLiquidTintPreset(rawValue: newValue) ?? .off {
                case .off:
                    liquidTintEnabled = false
                case .accent:
                    liquidTintEnabled = true
                    liquidTintColorHex = SonicoveLiquidTint.accentToken
                case .custom:
                    liquidTintEnabled = true
                    if liquidTintColorHex == SonicoveLiquidTint.accentToken
                        || Color(hex: liquidTintColorHex) == nil {
                        liquidTintColorHex = theme.accent.highlight.hexString
                    }
                }
            }
        )
    }

    private var liquidTintPreviewColor: Color {
        SonicoveLiquidTint.resolvedColor(enabled: liquidTintEnabled, hex: liquidTintColorHex) ?? Color.clear
    }

    // MARK: - 听歌时长云同步

    private var listeningStatsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.sonicoveAmber)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(sonicoveLocalized("听歌时长云同步", "Listening stats sync"))
                        .font(SonicoveFont.appFont(15))
                        .foregroundStyle(Color.sonicoveLabel)
                    Text(sonicoveLocalized("卸载重装后仍可恢复历史听歌时长与播放统计", "Restores listening time and play counts after a reinstall"))
                        .font(SonicoveFont.appFont(11))
                        .foregroundStyle(Color.sonicoveComment)
                }
                Spacer(minLength: 8)
                Toggle("", isOn: Binding(
                    get: { listeningSync.isEnabled },
                    set: { listeningSync.setEnabled($0) }
                ))
                .labelsHidden()
                .tint(Color.sonicoveAmber)
            }

            HStack(spacing: 10) {
                statisticPill(
                    title: sonicoveLocalized("累计听歌", "Listening"),
                    value: player.formattedListeningDuration
                )
                statisticPill(
                    title: sonicoveLocalized("播放次数", "Play count"),
                    value: "\(player.playCounts.values.reduce(0, +))"
                )
            }

            HStack(spacing: 8) {
                Text(sonicoveLocalized("上次同步", "Last sync"))
                    .font(SonicoveFont.appFont(12))
                    .foregroundStyle(Color.sonicoveComment)
                Text(listeningSync.lastSyncText)
                    .font(SonicoveFont.appFont(12, .medium))
                    .foregroundStyle(Color.sonicoveLabel)
                Spacer(minLength: 8)
                Button {
                    SonicoveHaptics.tap()
                    Task { await listeningSync.syncNow() }
                } label: {
                    Text(listeningSync.isSyncing
                         ? sonicoveLocalized("同步中…", "Syncing…")
                         : sonicoveLocalized("立即同步", "Sync now"))
                        .font(SonicoveFont.appFont(12, .semibold))
                        .foregroundStyle(Color.sonicoveAmber)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background {
                            SonicoveGlass(shape: Capsule(), forceLiquid: true)
                        }
                }
                .buttonStyle(.plain)
                .disabled(listeningSync.isSyncing)
            }

            if let message = listeningSync.statusMessage {
                Text(message)
                    .font(SonicoveFont.appFont(11))
                    .foregroundStyle(Color.sonicoveComment)
            }
        }
    }

    private func statisticPill(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(SonicoveFont.appFont(11))
                .foregroundStyle(Color.sonicoveComment)
            Text(value)
                .font(SonicoveFont.appFont(15, .semibold))
                .foregroundStyle(Color.sonicoveLabel)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - 运行环境信息

    private var runtimeInfoSection: some View {
        let info = RuntimeInfo.current
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(info.rows.enumerated()), id: \.offset) { index, row in
                HStack(alignment: .top, spacing: 12) {
                    Text(row.0)
                        .font(SonicoveFont.appFont(13))
                        .foregroundStyle(Color.sonicoveComment)
                        .frame(width: 86, alignment: .leading)
                    Text(row.1)
                        .font(SonicoveFont.appFont(13, .medium))
                        .foregroundStyle(Color.sonicoveLabel)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 9)
                if index != info.rows.count - 1 {
                    catalogDivider
                }
            }
            Button {
                SonicoveHaptics.success()
                UIPasteboard.general.string = info.copyText
                ToastCenter.shared.show(sonicoveLocalized("运行环境信息已复制", "Environment info copied"))
            } label: {
                Label(sonicoveLocalized("复制全部信息", "Copy all"), systemImage: "doc.on.doc")
                    .font(SonicoveFont.appFont(14, .semibold))
                    .foregroundStyle(Color.sonicoveAmber)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 10)
        }
    }

    /// 听歌统计与运行环境：独立分组，避免和原有分组的分隔线纠缠。
    @ViewBuilder
    private var advancedSettingsGroup: some View {
        if showListeningStatsSettings || showRuntimeSettings {
            SettingsCatalogGroup {
                if showListeningStatsSettings { listeningStatsSection }
                if showListeningStatsSettings && showRuntimeSettings { catalogDivider }
                if showRuntimeSettings { runtimeInfoSection }
            }
        }
    }

    private var catalogDivider: some View {
        Divider()
            .overlay(Color.primary.opacity(0.09))
            .padding(.leading, 48)
    }

    private func officialQualityPills(_ selection: Binding<SonicoveAudioQuality>) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SonicoveAudioQuality.allCases) { quality in
                    let selected = selection.wrappedValue == quality
                    Button {
                        selection.wrappedValue = quality
                        SonicoveHaptics.select()
                    } label: {
                        Text(quality.displayName)
                            .font(SonicoveFont.appFont(12, selected ? .semibold : .medium))
                            .foregroundStyle(selected ? Color.sonicoveAmber : Color.sonicoveLabel)
                            .padding(.horizontal, 12)
                            .frame(height: 31)
                            .background { liquidQualityOptionBackground(selected: selected) }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 1)
        }
    }

    private func thirdPartyQualityPills(_ selection: Binding<ThirdPartyAudioQuality>) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(thirdPartyAudioQualityOptions) { quality in
                    let selected = selection.wrappedValue == quality
                    Button {
                        selection.wrappedValue = quality
                        SonicoveHaptics.select()
                    } label: {
                        Text(quality.displayName)
                            .font(SonicoveFont.appFont(12, selected ? .semibold : .medium))
                            .foregroundStyle(selected ? Color.sonicoveAmber : Color.sonicoveLabel)
                            .padding(.horizontal, 12)
                            .frame(height: 31)
                            .background { liquidQualityOptionBackground(selected: selected) }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 1)
        }
    }

    private func networkQualityRow(
        title: String,
        icon: String,
        officialSelection: Binding<SonicoveAudioQuality>,
        thirdPartySelection: Binding<ThirdPartyAudioQuality>
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(title, systemImage: icon)
                .font(SonicoveFont.appFont(14, .semibold))
                .foregroundStyle(Color.sonicoveLabel)
            Text("官方音质")
                .font(SonicoveFont.appFont(11))
                .foregroundStyle(Color.sonicoveComment)
            officialQualityPills(officialSelection)
            Text("第三方音源")
                .font(SonicoveFont.appFont(11))
                .foregroundStyle(Color.sonicoveComment)
            thirdPartyQualityPills(thirdPartySelection)
        }
        .padding(12)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var audioQualitySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                SonicoveHaptics.select()
                withAnimation(.easeInOut(duration: 0.22)) {
                    audioQualityExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                Image(systemName: "waveform")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.sonicoveAmber)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("音源与音质")
                            .font(SonicoveFont.appFont(15))
                            .foregroundStyle(Color.sonicoveLabel)
                        Text(connectionAwareQuality ? "已按 Wi-Fi / 蜂窝网络分别选择" : "统一音质")
                            .font(SonicoveFont.appFont(11))
                            .foregroundStyle(Color.sonicoveComment)
                    }
                    Spacer()
                    Image(systemName: audioQualityExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.sonicoveComment.opacity(0.6))
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.98))

            if audioQualityExpanded {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("播放来源")
                            .font(SonicoveFont.appFont(14, .semibold))
                            .foregroundStyle(Color.sonicoveLabel)
                        Picker("播放来源", selection: $playbackSourcePreferenceRaw) {
                            ForEach(PlaybackSourcePreference.allCases) { preference in
                                Text(preference.title).tag(preference.rawValue)
                            }
                        }
                        .pickerStyle(.segmented)
                        Text((PlaybackSourcePreference(rawValue: playbackSourcePreferenceRaw) ?? .automatic).detail)
                            .font(SonicoveFont.appFont(11))
                            .foregroundStyle(Color.sonicoveComment)
                    }

                    Divider().overlay(Color.sonicoveComment.opacity(0.15))
                    Toggle("按网络类型选择音质", isOn: $connectionAwareQuality)
                        .font(SonicoveFont.appFont(14))
                        .tint(Color.sonicoveAmber)

                    if connectionAwareQuality {
                        networkQualityRow(
                            title: "Wi-Fi",
                            icon: "wifi",
                            officialSelection: wifiPlaybackAudioQualitySelection,
                            thirdPartySelection: wifiThirdPartyAudioQualitySelection
                        )
                        networkQualityRow(
                            title: "蜂窝数据",
                            icon: "antenna.radiowaves.left.and.right",
                            officialSelection: cellularPlaybackAudioQualitySelection,
                            thirdPartySelection: cellularThirdPartyAudioQualitySelection
                        )
                    } else {
                        playbackQualitySection
                        Divider().overlay(Color.sonicoveComment.opacity(0.15))
                        Text(thirdPartyAudioQualityTitle)
                            .font(SonicoveFont.appFont(14, .semibold))
                            .foregroundStyle(Color.sonicoveLabel)
                        thirdPartyQualityPills(thirdPartyAudioQualitySelection)
                    }

                    Divider().overlay(Color.sonicoveComment.opacity(0.15))
                    Toggle(isOn: $autoCrossPlatformFallback) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("播放失败时切换平台")
                                .font(SonicoveFont.appFont(14, .semibold))
                            Text("当前平台及其音源失败后，会匹配其它平台的同一歌曲并交给已启用音源解析。")
                                .font(SonicoveFont.appFont(11))
                                .foregroundStyle(Color.sonicoveComment)
                        }
                    }
                    .tint(Color.sonicoveAmber)

                    Divider().overlay(Color.sonicoveComment.opacity(0.15))
                    Button {
                        showSourceManager = true
                        SonicoveHaptics.tap()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "shippingbox.fill")
                            Text("管理 / 导入音源")
                            Spacer()
                            Text("\(customSourceCount) 个")
                                .foregroundStyle(Color.sonicoveComment)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .font(SonicoveFont.appFont(13, .semibold))
                        .foregroundStyle(Color.sonicoveLabel)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 14)
                .transition(.opacity.combined(with: .move(edge: .top)))
                .task(id: thirdPartyAudioQualityOptionsSignature) {
                    normalizeThirdPartyAudioQualitySelection()
                }
            }
        }
    }

    /// 主题相关设置统一归组，避免平台和排行榜外观选项散落在设置页。
    private var themeSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            appearanceSection
            platformSection
        }
    }

    private func installFont(from url: URL) {
        let ext = url.pathExtension.lowercased()
        guard ["ttf", "otf", "ttc"].contains(ext) else {
            ToastCenter.shared.show("请选择 ttf / otf 字体文件")
            return
        }
        if let name = FontManager.install(from: url) {
            SonicoveHaptics.success()
            ToastCenter.shared.show("字体已应用：\(name)")
        } else {
            ToastCenter.shared.show("字体安装失败，请使用 ttf / otf 文件")
        }
    }

    private func installGreetingFont(from url: URL) {
        let ext = url.pathExtension.lowercased()
        guard ["ttf", "otf", "ttc"].contains(ext) else {
            ToastCenter.shared.show("请选择 ttf / otf 字体文件")
            return
        }
        if let name = FontManager.installGreeting(from: url) {
            homeGreetingFontName = name
            SonicoveHaptics.success()
            ToastCenter.shared.show("主页问候字体已应用：\(name)")
        } else {
            ToastCenter.shared.show("主页问候字体安装失败，请使用 ttf / otf 文件")
        }
    }

    private var platformSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                SonicoveHaptics.select()
                withAnimation(.easeInOut(duration: 0.22)) {
                    platformExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "checklist")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.sonicoveAmber)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("平台显示")
                            .font(SonicoveFont.appFont(15))
                            .foregroundStyle(Color.sonicoveLabel)
                    }
                    Spacer()
                    Image(systemName: platformExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.sonicoveComment.opacity(0.6))
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.98))

            if platformExpanded {
                PlatformPreferencePicker()
                    .padding(.horizontal, 4)
                    .padding(.bottom, 14)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    /// 外观设置（原「我的」页外观折叠内容）
    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 外观设置行：点击展开 / 收起全部外观设置
            Button {
                SonicoveHaptics.select()
                withAnimation(.easeInOut(duration: 0.25)) {
                    appearanceExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "paintpalette.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.sonicoveAmber)
                        .frame(width: 28)
                    Text("主题模式")
                        .font(SonicoveFont.appFont(15))
                        .foregroundStyle(Color.sonicoveLabel)
                    Spacer()
                    Image(systemName: appearanceExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.sonicoveComment.opacity(0.6))
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.98))

            if appearanceExpanded {
            VStack(alignment: .leading, spacing: 14) {
                Picker("语言", selection: $languageRaw) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.title).tag(language.rawValue)
                    }
                }
                .pickerStyle(.menu)
                .tint(Color.sonicoveAmber)

                if #available(iOS 26, *) {
                    Toggle("关闭液态模式", isOn: $disableLiquidGlass)
                        .font(SonicoveFont.appFont(15))
                        .tint(Color.sonicoveAmber)
                }

                liquidTintSettingsBlock

                Toggle(isOn: $hideAppearanceToggle) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sonicoveLocalized("隐藏右上角深浅切换按钮", "Hide appearance switch"))
                            .font(SonicoveFont.appFont(15))
                            .foregroundStyle(Color.sonicoveLabel)
                        Text(sonicoveLocalized("主页右上角的浅色 / 深色切换入口不再显示", "Hides the light/dark switch in the top-right corner"))
                            .font(SonicoveFont.appFont(11))
                            .foregroundStyle(Color.sonicoveComment)
                    }
                }
                .tint(Color.sonicoveAmber)

                Toggle(isOn: $hideSponsorEntry) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sonicoveLocalized("隐藏自愿赞助入口", "Hide sponsor entry"))
                            .font(SonicoveFont.appFont(15))
                            .foregroundStyle(Color.sonicoveLabel)
                        Text(sonicoveLocalized("隐藏「自愿赞助」入口，界面更干净", "Hides the voluntary sponsor entry"))
                            .font(SonicoveFont.appFont(11))
                            .foregroundStyle(Color.sonicoveComment)
                    }
                }
                .tint(Color.sonicoveAmber)

                DisclosureGroup(isExpanded: $appearanceDetailsExpanded) {
                    VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.sonicoveAmber)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("全局漂浮特效")
                                .font(SonicoveFont.appFont(15))
                                .foregroundStyle(Color.sonicoveLabel)
                        }
                    }
                    Picker("全局漂浮特效", selection: $globalFloatingEffectRaw) {
                        ForEach(SonicoveGlobalFloatingEffect.allCases) { effect in
                            Label(effect.title, systemImage: effect.icon).tag(effect.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .tint(Color.sonicoveAmber)
                    if globalFloatingEffectRaw != SonicoveGlobalFloatingEffect.off.rawValue {
                        layoutSettingSlider("特效密度", value: $globalFloatingDensity, range: 0.4...2.4, step: 0.1, format: "%.1fx")
                        layoutSettingSlider("粒子大小", value: $globalFloatingSize, range: 0.6...2.2, step: 0.1, format: "%.1fx")
                        layoutSettingSlider("动画速度", value: $globalFloatingSpeed, range: 0.4...1.8, step: 0.1, format: "%.1fx")
                        if globalFloatingEffectRaw == SonicoveGlobalFloatingEffect.customText.rawValue {
                            TextField("文字或 Emoji", text: $globalFloatingText)
                                .textFieldStyle(.roundedBorder)
                                .font(SonicoveFont.appFont(14))
                            HStack(spacing: 12) {
                                Button {
                                    showFloatingImagePicker = true
                                } label: {
                                    Label(
                                        globalFloatingImageData.isEmpty ? "上传漂浮图片" : "更换漂浮图片",
                                        systemImage: "photo.badge.plus"
                                    )
                                    .font(SonicoveFont.appFont(13, .medium))
                                    .foregroundStyle(Color.sonicoveAmber)
                                }
                                .buttonStyle(.plain)
                                if !globalFloatingImageData.isEmpty {
                                    Button("清除图片") {
                                        globalFloatingImageData = ""
                                    }
                                    .font(SonicoveFont.appFont(12))
                                    .foregroundStyle(Color.sonicoveComment)
                                    .buttonStyle(.plain)
                                }
                            }
                            layoutSettingSlider("旋转", value: $globalFloatingRotation, range: -180...180, step: 1, format: "%.0f°")
                            layoutSettingSlider("倾斜", value: $globalFloatingSkew, range: -45...45, step: 1, format: "%.0f°")
                        }
                    }
                }

                Toggle(isOn: $tabLabelsVisible) {
                    HStack(spacing: 12) {
                        Image(systemName: "rectangle.3.group")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.sonicoveAmber)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("底栏显示文字")
                                .font(SonicoveFont.appFont(15))
                                .foregroundStyle(Color.sonicoveLabel)
                        }
                    }
                }
                .toggleStyle(.switch)
                .tint(Color.sonicoveAmber)

                Button {
                    SonicoveHaptics.tap()
                    showTabVisibilitySettings = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "rectangle.3.group.bubble")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.sonicoveAmber)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("底部栏显示")
                                .font(SonicoveFont.appFont(15))
                                .foregroundStyle(Color.sonicoveLabel)
                            Text("选择要显示的主页入口")
                                .font(SonicoveFont.appFont(12))
                                .foregroundStyle(Color.sonicoveComment)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.sonicoveComment)
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.sonicoveAmber)
                            .frame(width: 28)
                        Text("底栏图标样式")
                            .font(SonicoveFont.appFont(15))
                            .foregroundStyle(Color.sonicoveLabel)
                    }
                    Picker("底栏图标样式", selection: $tabIconStyleRaw) {
                        ForEach(SonicoveTabIconStyle.allCases) { style in
                            Text(style.title).tag(style.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .tint(Color.sonicoveAmber)
                }

                Toggle(isOn: $showSongVIPBadge) {
                    HStack(spacing: 12) {
                        Image(systemName: "crown.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.sonicoveAmber)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("显示歌曲 VIP 图标")
                                .font(SonicoveFont.appFont(15))
                                .foregroundStyle(Color.sonicoveLabel)
                        }
                    }
                }
                .toggleStyle(.switch)
                .tint(Color.sonicoveAmber)

                Divider().overlay(Color.sonicoveComment.opacity(0.15))

                Divider().overlay(Color.sonicoveComment.opacity(0.15))

                if #unavailable(iOS 26) {
                    legacyTabBarSettings

                    Divider().overlay(Color.sonicoveComment.opacity(0.15))
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "square.stack.3d.up.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.sonicoveAmber)
                            .frame(width: 28)
                        Text("全局 UI 样式")
                            .font(SonicoveFont.appFont(15))
                            .foregroundStyle(Color.sonicoveLabel)
                        Spacer()
                    }
                    Picker("全局 UI 样式", selection: Binding(
                        get: { theme.uiStyle },
                        set: { theme.setUIStyle($0) }
                    )) {
                        ForEach(SonicoveUIStyle.allCases, id: \.self) { style in
                            Text(LocalizedStringKey(style.title)).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Divider().overlay(Color.sonicoveComment.opacity(0.15))

                HStack {
                    Image(systemName: "eyedropper.halffull")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.sonicoveAmber)
                        .frame(width: 28)
                    Text("自定义强调色")
                        .font(SonicoveFont.appFont(15))
                        .foregroundStyle(Color.sonicoveLabel)
                    Spacer()
                    ColorPicker("", selection: Binding(
                        get: { theme.customAccent ?? Color.sonicoveAmber },
                        set: { theme.setCustomAccent($0.hexString) }
                    ))
                    .labelsHidden()
                }
                HStack(spacing: 12) {
                    Button {
                        theme.clearCustomAccent()
                        SonicoveHaptics.select()
                    } label: {
                        Text("恢复预设")
                            .font(SonicoveFont.appFont(13, .medium))
                            .foregroundStyle(Color.sonicoveAmber)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background { SonicoveSurface(shape: Capsule()) }
                    }
                    .buttonStyle(.plain)
                    Spacer()
                            Text(LocalizedStringKey(theme.customAccentHex == nil ? "使用预设主题" : "已自定义"))
                        .font(SonicoveFont.appFont(12))
                        .foregroundStyle(Color.sonicoveComment)
                }

                    Divider().overlay(Color.sonicoveComment.opacity(0.15))

                    HStack {
                        Image(systemName: "photo.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.sonicoveAmber)
                            .frame(width: 28)
                        Text(sonicoveLocalized("主页背景色", "Home Background Color"))
                            .font(SonicoveFont.appFont(15))
                            .foregroundStyle(Color.sonicoveLabel)
                        Spacer()
                    }
                    Picker(sonicoveLocalized("背景模式", "Background Mode"), selection: $wallpaperAppearanceTarget) {
                        ForEach(SonicoveWallpaperAppearance.allCases) { appearance in
                            Text(appearance.title).tag(appearance)
                        }
                    }
                    .pickerStyle(.segmented)
                    .tint(Color.sonicoveAmber)
                    HStack {
                        Image(systemName: "circle.lefthalf.filled")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.sonicoveAmber)
                            .frame(width: 28)
                        Text(sonicoveLocalized("背景颜色", "Background Color"))
                            .font(SonicoveFont.appFont(15))
                            .foregroundStyle(Color.sonicoveLabel)
                        Spacer()
                        ColorPicker("", selection: Binding(
                            get: { theme.customBackground(for: wallpaperAppearanceTarget.colorScheme) ?? Color.sonicoveBackground },
                            set: { theme.setBackground($0.hexString, for: wallpaperAppearanceTarget.colorScheme) }
                        ))
                        .labelsHidden()
                    }

                    HStack(spacing: 10) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.sonicoveAmber)
                            .frame(width: 28)
                        Button {
                            showWallpaperPicker = true
                        } label: {
                            HStack(spacing: 8) {
                                Text("上传壁纸（可多张）")
                                    .font(SonicoveFont.appFont(15))
                                    .foregroundStyle(Color.sonicoveLabel)
                                Spacer()
                                Image(systemName: "plus.circle.fill")
                                    .font(.system(size: 22))
                                    .foregroundStyle(Color.sonicoveAmber)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    // 壁纸库：所有已上传壁纸，点击即应用为当前背景
                    if !theme.wallpaperPaths.isEmpty {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                            ForEach(theme.wallpaperPaths, id: \.self) { path in
                                wallpaperCell(path: path, appearance: wallpaperAppearanceTarget)
                            }
                        }
                    } else {
                        HStack(spacing: 12) {
                            Image(systemName: "photo.stack")
                                .font(.system(size: 13))
                                .foregroundStyle(Color.sonicoveComment)
                            Text("还没有壁纸，上传后会显示在这里")
                                .font(SonicoveFont.appFont(12))
                                .foregroundStyle(Color.sonicoveComment)
                            Spacer()
                        }
                    }
                    HStack(spacing: 12) {
                        if theme.customBackgroundImage(for: wallpaperAppearanceTarget.colorScheme) != nil {
                            Button {
                                theme.clearBackgroundImage(for: wallpaperAppearanceTarget.colorScheme)
                                SonicoveHaptics.select()
                            } label: {
                                Text("清除当前背景")
                                    .font(SonicoveFont.appFont(13, .medium))
                                    .foregroundStyle(.red)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background { SonicoveSurface(shape: Capsule()) }
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                            Text(LocalizedStringKey(theme.customBackgroundImage(for: wallpaperAppearanceTarget.colorScheme) == nil ? "当前：默认背景" : "当前：已应用壁纸"))
                            .font(SonicoveFont.appFont(12))
                            .foregroundStyle(Color.sonicoveComment)
                    }
                Toggle(isOn: Binding(
                    get: { theme.backgroundSyncAll },
                    set: { theme.setBackgroundSyncAll($0) }
                )) {
                    HStack(spacing: 8) {
                        Image(systemName: "square.grid.2x2.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.sonicoveAmber)
                        Text(LocalizedStringKey("同步到搜索 / 音乐库 / 我的"))
                            .font(SonicoveFont.appFont(13))
                            .foregroundStyle(Color.sonicoveLabel)
                    }
                }
                .toggleStyle(.switch)
                .tint(Color.sonicoveAmber)

                Divider().overlay(Color.sonicoveComment.opacity(0.15))

                HStack {
                    Button {
                        theme.setBackground("")
                        SonicoveHaptics.select()
                    } label: {
                        Text("恢复默认背景")
                            .font(SonicoveFont.appFont(13, .medium))
                            .foregroundStyle(Color.sonicoveAmber)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                        .background { SonicoveSurface(shape: Capsule()) }
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }

                Divider().overlay(Color.sonicoveComment.opacity(0.15))

                HStack {
                    Image(systemName: "text.quote")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.sonicoveAmber)
                        .frame(width: 28)
                    Text("注释文字颜色")
                        .font(SonicoveFont.appFont(15))
                        .foregroundStyle(Color.sonicoveLabel)
                    Spacer()
                    ColorPicker("", selection: Binding(
                        get: {
                            if let raw = UserDefaults.standard.string(forKey: "sonicove.commentColorHex"),
                               let c = Color(hex: raw) { return c }
                            return Color.sonicoveComment
                        },
                        set: { UserDefaults.standard.set($0.hexString, forKey: "sonicove.commentColorHex") }
                    ))
                    .labelsHidden()
                }
                HStack(spacing: 12) {
                    Button {
                        UserDefaults.standard.removeObject(forKey: "sonicove.commentColorHex")
                        SonicoveHaptics.select()
                    } label: {
                        Text("恢复默认")
                            .font(SonicoveFont.appFont(13, .medium))
                            .foregroundStyle(Color.sonicoveAmber)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                        .background { SonicoveSurface(shape: Capsule()) }
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Text(LocalizedStringKey("全 App 说明文字颜色"))
                        .font(SonicoveFont.appFont(12))
                        .foregroundStyle(Color.sonicoveComment)
                }

                Divider().overlay(Color.sonicoveComment.opacity(0.15))

                HStack {
                    Image(systemName: "house.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.sonicoveAmber)
                        .frame(width: 28)
                    Text("主文字颜色")
                        .font(SonicoveFont.appFont(15))
                        .foregroundStyle(Color.sonicoveLabel)
                    Spacer()
                    ColorPicker("", selection: Binding(
                        get: {
                            if let c = Color(hex: labelColorHex) { return c }
                            return Color.sonicoveLabel
                        },
                        set: {
                            labelColorHex = $0.hexString
                            theme.objectWillChange.send()
                        }
                    ), supportsOpacity: false)
                    .labelsHidden()
                }
                HStack(spacing: 12) {
                    Button {
                        labelColorHex = ""
                        theme.objectWillChange.send()
                        SonicoveHaptics.select()
                    } label: {
                        Text("恢复默认")
                            .font(SonicoveFont.appFont(13, .medium))
                            .foregroundStyle(Color.sonicoveAmber)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                        .background { SonicoveSurface(shape: Capsule()) }
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Text(LocalizedStringKey("全 App 主文字颜色"))
                        .font(SonicoveFont.appFont(12))
                        .foregroundStyle(Color.sonicoveComment)
                }

                Divider().overlay(Color.sonicoveComment.opacity(0.15))

                // Greeting customization was removed; retain only wallpaper controls below.
                if false {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "text.badge.star")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.sonicoveAmber)
                            .frame(width: 28)
                        Text("主页问候文字")
                            .font(SonicoveFont.appFont(15))
                            .foregroundStyle(Color.sonicoveLabel)
                        Spacer()
                        ColorPicker("", selection: Binding(
                            get: { Color(hex: homeGreetingColorHex) ?? Color.sonicoveLabel },
                            set: { homeGreetingColorHex = $0.hexString }
                        ), supportsOpacity: false)
                        .labelsHidden()
                    }

                    HStack {
                        Image(systemName: "drop.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.sonicoveAmber)
                            .frame(width: 28)
                        Text("主页壁纸模糊度")
                            .font(SonicoveFont.appFont(15))
                            .foregroundStyle(Color.sonicoveLabel)
                        Spacer()
                        Text("\(Int(homeWallpaperBlur))")
                            .font(SonicoveFont.appFont(12))
                            .foregroundStyle(Color.sonicoveComment)
                    }
                    Slider(value: $homeWallpaperBlur, in: 0...30, step: 1)
                        .tint(Color.sonicoveAmber)
                    TextEditor(text: $homeGreetingText)
                        .font(SonicoveFont.appFont(15))
                        .frame(minHeight: 88, maxHeight: 180)
                        .padding(6)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay {
                            if homeGreetingText.isEmpty {
                                Text(LocalizedStringKey("留空自动显示早上好/下午好/晚上好"))
                                    .font(SonicoveFont.appFont(13))
                                    .foregroundStyle(Color.sonicoveComment.opacity(0.8))
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 14)
                                    .allowsHitTesting(false)
                            }
                        }
                    VStack(spacing: 8) {
                        HStack {
                            Text("文字大小")
                            Spacer()
                            Text("\(Int(homeGreetingSize))")
                                .foregroundStyle(Color.sonicoveComment)
                        }
                        Slider(value: $homeGreetingSize, in: 20...64, step: 1)
                        HStack {
                            Text("标题区高度")
                            Spacer()
                            Text(homeGreetingHeight <= 0 ? "自动" : "\(Int(homeGreetingHeight))")
                                .foregroundStyle(Color.sonicoveComment)
                        }
                        Slider(value: $homeGreetingHeight, in: 0...260, step: 1)
                    }
                    .font(SonicoveFont.appFont(12))
                    .foregroundStyle(Color.sonicoveLabel)
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("开启文字背景发光", isOn: $homeGreetingGlowEnabled)
                        HStack {
                            Text("发光强度")
                            Spacer()
                            Text("\(Int(homeGreetingGlowIntensity * 100))%")
                                .foregroundStyle(Color.sonicoveComment)
                        }
                        Slider(value: $homeGreetingGlowIntensity, in: 0...2, step: 0.01)
                            .tint(Color.sonicoveAmber)
                            .disabled(!homeGreetingGlowEnabled)
                    }
                    .font(SonicoveFont.appFont(12))
                    .foregroundStyle(Color.sonicoveLabel)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: "textformat")
                                .foregroundStyle(Color.sonicoveAmber)
                            Text("问候语专属字体")
                            Spacer()
                            Text(LocalizedStringKey(homeGreetingFontName.isEmpty ? "跟随全局" : "已设置"))
                                .foregroundStyle(Color.sonicoveComment)
                        }
                        HStack(spacing: 10) {
                            Button {
                                showGreetingFontImporter = true
                            } label: {
                                Label("选择字体", systemImage: "text.badge.plus")
                            }
                            .buttonStyle(.bordered)
                            .tint(Color.sonicoveAmber)
                            if !homeGreetingFontName.isEmpty {
                                Button("清除专属字体") {
                                    FontManager.clearGreeting()
                                    homeGreetingFontName = ""
                                    SonicoveHaptics.select()
                                }
                                .buttonStyle(.bordered)
                                .tint(Color.sonicoveComment)
                            }
                        }
                        Text("仅主页问候语使用该字体；清除后跟随全局字体，没有全局字体时使用系统字体。")
                            .font(SonicoveFont.appFont(11))
                            .foregroundStyle(Color.sonicoveComment)
                    }
                    .font(SonicoveFont.appFont(12))
                    .foregroundStyle(Color.sonicoveLabel)
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("显示底部横线", isOn: $homeGreetingUnderline)
                        Toggle("开启上下渐变字", isOn: $homeGreetingGradient)
                        if homeGreetingGradient {
                            ColorPicker("渐变起始颜色", selection: Binding(
                                get: { Color(hex: homeGreetingGradientStartHex) ?? (Color(hex: homeGreetingColorHex) ?? Color.sonicoveLabel) },
                                set: { homeGreetingGradientStartHex = $0.hexString }
                            ), supportsOpacity: false)
                            ColorPicker("渐变结束颜色", selection: Binding(
                                get: { Color(hex: homeGreetingGradientEndHex) ?? (Color(hex: homeGreetingColorHex) ?? Color.sonicoveLabel) },
                                set: { homeGreetingGradientEndHex = $0.hexString }
                            ), supportsOpacity: false)
                        }
                    }
                    .font(SonicoveFont.appFont(12))
                    .foregroundStyle(Color.sonicoveLabel)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("逐行调节")
                            .font(SonicoveFont.appFont(13, .semibold))
                            .foregroundStyle(Color.sonicoveLabel)
                        ForEach(Array(homeGreetingLines.prefix(3).enumerated()), id: \.offset) { index, line in
                            VStack(alignment: .leading, spacing: 7) {
                                HStack {
                                    Text(String(format: NSLocalizedString("第%d行", comment: ""), index + 1))
                                        .font(SonicoveFont.appFont(12, .semibold))
                                    Text(line.isEmpty ? "空行" : line)
                                        .font(SonicoveFont.appFont(11))
                                        .foregroundStyle(Color.sonicoveComment)
                                        .lineLimit(1)
                                    Spacer()
                                    Button("跟随全局") {
                                        resetGreetingLineStyle(index)
                                    }
                                    .font(SonicoveFont.appFont(11, .medium))
                                    .foregroundStyle(Color.sonicoveAmber)
                                    .buttonStyle(.plain)
                                }
                                HStack {
                                    Text("字号")
                                    Spacer()
                                    Text("\(Int(greetingLineSizeBinding(index).wrappedValue))")
                                        .foregroundStyle(Color.sonicoveComment)
                                }
                                Slider(value: greetingLineSizeBinding(index), in: 12...80, step: 1)
                                    .tint(Color.sonicoveAmber)
                                HStack(spacing: 12) {
                                    ColorPicker("颜色", selection: greetingLineColorBinding(index), supportsOpacity: false)
                                    Spacer()
                                    Text("上下偏移 \(Int(greetingLineOffsetBinding(index).wrappedValue))")
                                        .foregroundStyle(Color.sonicoveComment)
                                }
                                Slider(value: greetingLineOffsetBinding(index), in: -80...80, step: 1)
                                    .tint(Color.sonicoveAmber)
                                if homeGreetingGradient {
                                    HStack(spacing: 12) {
                                        ColorPicker("渐变起始", selection: greetingLineGradientStartBinding(index), supportsOpacity: false)
                                        Spacer()
                                        ColorPicker("渐变结束", selection: greetingLineGradientEndBinding(index), supportsOpacity: false)
                                    }
                                }
                            }
                            .padding(10)
                            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    .font(SonicoveFont.appFont(12))
                    .foregroundStyle(Color.sonicoveLabel)
                }

                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("主页壁纸模糊度")
                        Spacer()
                        Text("\(Int(homeWallpaperBlur))")
                            .foregroundStyle(Color.sonicoveComment)
                    }
                    .font(SonicoveFont.appFont(12))
                    Slider(value: $homeWallpaperBlur, in: 0...30, step: 1)
                        .tint(Color.sonicoveAmber)
                }

                Divider().overlay(Color.sonicoveComment.opacity(0.15))

                appearanceToggle("隐藏主页用户名", isOn: $homeHideUsername)
                appearanceToggle("隐藏所有界面排序按钮", isOn: $homeHeaderHideSort)
                appearanceToggle("隐藏顶部平台列表", isOn: $hidePlatformPicker)
                appearanceToggle("隐藏主页刷新按钮", isOn: $homeHeaderHideRefresh)
                appearanceToggle("每日推荐使用旧版样式", isOn: $dailySongsListStyle)

                HStack {
                    Image(systemName: "textformat")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.sonicoveAmber)
                        .frame(width: 28)
                    Text("全局字体")
                        .font(SonicoveFont.appFont(15))
                        .foregroundStyle(Color.sonicoveLabel)
                    Spacer()
                    Text(FontManager.installedFontName ?? "系统默认")
                        .font(SonicoveFont.appFont(12))
                        .foregroundStyle(Color.sonicoveComment)
                }
                HStack(spacing: 12) {
                    Button {
                        showFontImporter = true
                    } label: {
                        Text("上传字体")
                            .font(SonicoveFont.appFont(13, .medium))
                            .foregroundStyle(Color.sonicoveAmber)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                    .background { SonicoveSurface(shape: Capsule()) }
                    }
                    .buttonStyle(.plain)
                    Button {
                        FontManager.clear()
                        SonicoveHaptics.select()
                        ToastCenter.shared.show("已恢复系统默认字体")
                    } label: {
                        Text("恢复默认字体")
                            .font(SonicoveFont.appFont(13, .medium))
                            .foregroundStyle(Color.sonicoveAmber)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                    .background { SonicoveSurface(shape: Capsule()) }
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
                    }
                } label: {
                    Label("更多外观与主页设置", systemImage: "slider.horizontal.3")
                        .font(SonicoveFont.appFont(14, .semibold))
                        .foregroundStyle(Color.sonicoveLabel)
                }
                .tint(Color.sonicoveAmber)
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 14)
            }
        }
    }

    private func appearanceToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .font(SonicoveFont.appFont(13))
            .toggleStyle(.switch)
            .tint(Color.sonicoveAmber)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 10)
            .contentShape(Rectangle())
    }

    /// 显示与性能：强制高刷新率 + 帧率说明（设置在均衡器上方）
    @ViewBuilder
    private var performanceSection: some View {
        Toggle(isOn: Binding(
            get: { enableHighRefresh },
            set: { value in
                enableHighRefresh = value
                HighRefreshKeeper.shared.configure(enabled: value)
                SonicoveHaptics.select()
            }
        )) {
            HStack(spacing: 12) {
                Image(systemName: "speedometer")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.sonicoveAmber)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text(sonicoveLocalized("强制 120Hz", "Force 120Hz"))
                        .font(SonicoveFont.appFont(15))
                        .foregroundStyle(Color.sonicoveLabel)
                    Text(sonicoveLocalized("开启后保持最高刷新率，歌词与动画更顺；更耗电、更热。", "Keeps the highest refresh rate. Smoother lyrics and animations, more heat and battery use."))
                        .font(SonicoveFont.appFont(11))
                        .foregroundStyle(Color.sonicoveComment)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .toggleStyle(.switch)
        .tint(Color.sonicoveAmber)
        .padding(.horizontal, 4)
        .padding(.vertical, 14)
        .onAppear {
            HighRefreshKeeper.shared.configure(enabled: enableHighRefresh)
        }
    }

    /// 播放与歌词设置。
    private var equalizerSection: some View {
        Button {
            SonicoveHaptics.select()
            showEqualizer = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.sonicoveAmber)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(sonicoveLocalized("均衡器", "Equalizer"))
                        .font(SonicoveFont.appFont(15))
                        .foregroundStyle(Color.sonicoveLabel)
                }
                Spacer()
                Text(equalizer.isEnabled ? sonicoveLocalized("已开启", "On") : sonicoveLocalized("已关闭", "Off"))
                    .font(SonicoveFont.appFont(12, .medium))
                    .foregroundStyle(equalizer.isEnabled ? Color.sonicoveAmber : Color.sonicoveComment)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.sonicoveComment.opacity(0.6))
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.98))
    }

    private var playbackSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                SonicoveHaptics.select()
                withAnimation(.easeInOut(duration: 0.22)) {
                    playbackExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.sonicoveAmber)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("播放设置")
                            .font(SonicoveFont.appFont(15))
                            .foregroundStyle(Color.sonicoveLabel)
                    }
                    Spacer()
                    Image(systemName: playbackExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.sonicoveComment.opacity(0.6))
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.98))

            if playbackExpanded {
            VStack(spacing: 14) {
                Toggle(isOn: $mixesWithOthers) {
                    HStack(spacing: 12) {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.sonicoveAmber)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("与其他音频同时播放")
                                .font(SonicoveFont.appFont(15))
                                .foregroundStyle(Color.sonicoveLabel)
                        }
                    }
                }
                .toggleStyle(.switch)
                .tint(Color.sonicoveAmber)
                .onChange(of: mixesWithOthers) { value in
                    player.setMixesWithOthers(value)
                }

                Divider().overlay(Color.sonicoveComment.opacity(0.15))

                Toggle(isOn: $nowPlayingEnabled) {
                    HStack(spacing: 12) {
                        Image(systemName: "lock.iphone")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.sonicoveAmber)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(sonicoveLocalized("显示锁屏与灵动岛播放器", "Show Lock Screen and Dynamic Island player"))
                                .font(SonicoveFont.appFont(15))
                                .foregroundStyle(Color.sonicoveLabel)
                        }
                    }
                }
                .toggleStyle(.switch)
                .tint(Color.sonicoveAmber)
                .onChange(of: nowPlayingEnabled) { value in
                    player.setNowPlayingEnabled(value)
                }


                Divider().overlay(Color.sonicoveComment.opacity(0.15))

                Toggle(isOn: $autoResumeLastPlayback) {
                    HStack(spacing: 12) {
                        Image(systemName: "play.square.stack.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.sonicoveAmber)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(sonicoveLocalized("启动时自动播放上次歌曲", "Auto-play the last song on launch"))
                                .font(SonicoveFont.appFont(15))
                                .foregroundStyle(Color.sonicoveLabel)
                            Text(sonicoveLocalized("打开软件后自动恢复上次未播放完的歌曲", "Automatically resume the last unfinished song when the app starts."))
                                .font(SonicoveFont.appFont(11))
                                .foregroundStyle(Color.sonicoveComment)
                        }
                    }
                }
                .toggleStyle(.switch)
                .tint(Color.sonicoveAmber)

                Divider().overlay(Color.sonicoveComment.opacity(0.15))

                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 12) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.sonicoveAmber)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("收藏保存位置")
                                .font(SonicoveFont.appFont(15))
                                .foregroundStyle(Color.sonicoveLabel)
                            Text("QQ 音乐始终保存到本地收藏")
                                .font(SonicoveFont.appFont(11))
                                .foregroundStyle(Color.sonicoveComment)
                        }
                    }
                    Picker("收藏保存位置", selection: $favoriteDestinationRaw) {
                        ForEach(FavoriteDestination.allCases) { destination in
                            Text(destination.title).tag(destination.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Divider().overlay(Color.sonicoveComment.opacity(0.15))

                Toggle(isOn: $hapticsEnabled) {
                    HStack(spacing: 12) {
                        Image(systemName: "iphone.radiowaves.left.and.right")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.sonicoveAmber)
                            .frame(width: 28)
                        Text(sonicoveLocalized("触感反馈", "Haptic Feedback"))
                            .font(SonicoveFont.appFont(15))
                            .foregroundStyle(Color.sonicoveLabel)
                    }
                }
                .toggleStyle(.switch)
                .tint(Color.sonicoveAmber)

                Divider().overlay(Color.sonicoveComment.opacity(0.15))

                Toggle(isOn: $showThirdPartyVIPNotice) {
                    HStack(spacing: 12) {
                        Image(systemName: "bell.badge.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.sonicoveAmber)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(sonicoveLocalized("第三方播放会员歌提醒", "VIP song notice for third-party playback"))
                                .font(SonicoveFont.appFont(15))
                                .foregroundStyle(Color.sonicoveLabel)
                        }
                    }
                }
                .toggleStyle(.switch)
                .tint(Color.sonicoveAmber)

            }
            .padding(.horizontal, 4)
            .padding(.bottom, 14)
            .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    /// 更新日志入口
    private var changelogSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                SonicoveHaptics.tap()
                showChangelog = true
            } label: {
                HStack(spacing: 12) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.sonicoveAmber)
                        .frame(width: 28)
                    Text("更新日志")
                        .font(SonicoveFont.appFont(15))
                        .foregroundStyle(Color.sonicoveLabel)
                    Spacer()
                    Text("v\(ChangelogStore.currentVersion)")
                        .font(SonicoveFont.appFont(12))
                        .foregroundStyle(Color.sonicoveComment)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.sonicoveComment.opacity(0.6))
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 14)
            }
            .buttonStyle(.plain)
        }
    }
    /// 储存与下载：真实缓存统计 + 一键清理 + 下载音质 + 保存歌词
    @ViewBuilder
    private var storageSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "internaldrive.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.sonicoveAmber)
                    .frame(width: 28)
                Text(sonicoveLocalized("储存与下载", "Storage & downloads"))
                    .font(SonicoveFont.appFont(15, .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                Spacer(minLength: 8)
                Text(SonicoveStorageUsage.formatted(SonicoveStorageUsage.totalBytes))
                    .font(SonicoveFont.appFont(13, .medium))
                    .foregroundStyle(Color.sonicoveComment)
            }

            VStack(alignment: .leading, spacing: 10) {
                storageRow(
                    icon: "photo.on.rectangle",
                    title: sonicoveLocalized("封面与图片缓存", "Cover & image cache"),
                    bytes: SonicoveStorageUsage.imageCacheBytes
                )
                storageRow(
                    icon: "waveform",
                    title: sonicoveLocalized("音频与视频临时文件", "Audio & video temp files"),
                    bytes: SonicoveStorageUsage.mediaTempBytes
                )
                storageRow(
                    icon: "clock.arrow.circlepath",
                    title: sonicoveLocalized("临时文件", "Temporary files"),
                    bytes: SonicoveStorageUsage.tempBytes
                )
            }

            Button {
                SonicoveHaptics.tap()
                SonicoveStorageUsage.clearCaches()
                storageRefreshTick += 1
                ToastCenter.shared.show(sonicoveLocalized("缓存已清理", "Cache cleared"))
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "trash")
                    Text(sonicoveLocalized("清除缓存", "Clear cache"))
                }
                .font(SonicoveFont.appFont(14, .semibold))
                .foregroundStyle(Color.sonicoveAmber)
            }
            .buttonStyle(.plain)

            Text(sonicoveLocalized("清理缓存不会删除「下载管理」里手动下载的歌曲。", "Clearing the cache never deletes songs you downloaded in Downloads."))
                .font(SonicoveFont.appFont(11))
                .foregroundStyle(Color.sonicoveComment)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 12) {
                Text(sonicoveLocalized("下载音质", "Download quality"))
                    .font(SonicoveFont.appFont(14))
                    .foregroundStyle(Color.sonicoveLabel)
                Spacer(minLength: 8)
                Picker("", selection: $downloadQualityRaw) {
                    ForEach(SonicoveDownloadQuality.allCases) { quality in
                        Text(quality.title).tag(quality.rawValue)
                    }
                }
                .pickerStyle(.menu)
                .tint(Color.sonicoveAmber)
            }

            Toggle(isOn: $saveLyricWithDownload) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(sonicoveLocalized("下载歌曲时同时保存歌词（.lrc）", "Save lyrics (.lrc) with downloads"))
                        .font(SonicoveFont.appFont(14))
                        .foregroundStyle(Color.sonicoveLabel)
                    Text(sonicoveLocalized("歌词与歌曲同名，放在下载目录里，可直接给其他播放器使用。", "Lyrics share the song's name and sit next to it in the downloads folder."))
                        .font(SonicoveFont.appFont(11))
                        .foregroundStyle(Color.sonicoveComment)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch)
            .tint(Color.sonicoveAmber)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 14)
        .id(storageRefreshTick)
    }

    private func storageRow(icon: String, title: String, bytes: Int64) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.sonicoveComment)
                .frame(width: 24)
            Text(title)
                .font(SonicoveFont.appFont(13))
                .foregroundStyle(Color.sonicoveLabel)
            Spacer(minLength: 8)
            Text(SonicoveStorageUsage.formatted(bytes))
                .font(SonicoveFont.appFont(12, .medium))
                .foregroundStyle(Color.sonicoveComment)
        }
    }

    private var backupSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                SonicoveHaptics.select()
                withAnimation(.easeInOut(duration: 0.22)) {
                    backupExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "externaldrive.fill")
                        .foregroundStyle(Color.sonicoveAmber)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("备份与恢复")
                            .font(SonicoveFont.appFont(15))
                            .foregroundStyle(Color.sonicoveLabel)
                    }
                    Spacer()
                    Image(systemName: backupExpanded ? "chevron.up" : "chevron.down")
                        .foregroundStyle(Color.sonicoveComment)
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 14)
            }
            .buttonStyle(.plain)

            if backupExpanded {
            VStack(spacing: 10) {
                Toggle("备份登录信息", isOn: $backupIncludeAccounts)
                    .tint(Color.sonicoveAmber)
                    .font(SonicoveFont.appFont(13))
                Divider().opacity(0.35)
                Toggle("备份壁纸图片", isOn: $backupIncludeWallpapers)
                    .tint(Color.sonicoveAmber)
                    .font(SonicoveFont.appFont(13))
                Divider().opacity(0.35)
                Text("默认不带账号登录信息；关闭壁纸后只备份普通设置，不写入壁纸图片数据")
                    .font(SonicoveFont.appFont(11))
                    .foregroundStyle(Color.sonicoveComment)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .background {
                SonicoveGlass(shape: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            HStack(spacing: 10) {
                backupActionButton(icon: "square.and.arrow.up", title: "导出备份") {
                    SonicoveHaptics.tap()
                    exportBackup(includeAccounts: backupIncludeAccounts, includeWallpapers: backupIncludeWallpapers)
                }
                backupActionButton(icon: "square.and.arrow.down", title: "导入恢复") {
                    SonicoveHaptics.tap()
                    showRestorePicker = true
                }
            }
            backupActionButton(
                icon: clearingImageCache ? "arrow.triangle.2.circlepath" : "trash",
                title: clearingImageCache ? "正在清除图片缓存…" : "清除图片缓存"
            ) {
                guard !clearingImageCache else { return }
                clearingImageCache = true
                SonicoveCoverImageStore.clearCache { success in
                    clearingImageCache = false
                    backupMessage = success ? "已清除封面图片缓存" : "清除图片缓存失败"
                }
            }
            .disabled(clearingImageCache)
            if let backupMessage {
                Text(backupMessage)
                    .font(SonicoveFont.appFont(11))
                    .foregroundStyle(Color.sonicoveComment)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            }
        }
    }

    private func backupActionButton(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(LocalizedStringKey(title))
            }
            .font(SonicoveFont.appFont(14, .semibold))
            .foregroundStyle(Color.sonicoveLabel)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background {
                SonicoveGlass(shape: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.95))
    }

    private static func isAccountBackupKey(_ key: String) -> Bool {
        key == "sonicove.user"
            || key.hasPrefix("sonicove.netease.")
            || key.hasPrefix("sonicove.qqmusic.")
            || key.hasPrefix("sonicove.kugou.")
    }

    private static func isPrivacyBackupKey(_ key: String) -> Bool {
        key.hasPrefix("sonicove.search.")
            || key.hasPrefix("sonicove.log")
            || key.hasPrefix("sonicove.crash")
            || key == "sonicove.thirdPartyAPIKeys"
            || key == "sonicove.launchInProgress"
            || key == "sonicove.wallpapers.deleted"
    }

    private static func isWallpaperBackupKey(_ key: String) -> Bool {
        key == "sonicove.background.image"
            || key == "sonicove.background.image.light"
            || key == "sonicove.background.image.dark"
            || key == "sonicove.background.custom"
            || key == "sonicove.background.custom.light"
            || key == "sonicove.background.custom.dark"
            || key == "sonicove.wallpapers.list"
            || key == "sonicove.wallpapers.data"
            || key == "sonicove.lyricBackground.image"
            || key == "sonicove.lyricBackground.data"
    }

    private static func isSystemBackupKey(_ key: String) -> Bool {
        key.hasPrefix("Apple")
            || key.hasPrefix("NS")
            || key.hasPrefix("com.apple.")
            || key == "AddingEmojiKeybordHandled"
    }

    private static func isBackupCandidateKey(_ key: String) -> Bool {
        key.hasPrefix("sonicove.") && !isSystemBackupKey(key)
    }

    private static func isExcludedBackupKey(_ key: String, includeAccounts: Bool = false, includeWallpapers: Bool = true) -> Bool {
        (!includeAccounts && isAccountBackupKey(key))
            || (!includeWallpapers && isWallpaperBackupKey(key))
            || isPrivacyBackupKey(key)
            || key == "sonicove.backup.meta"
            || key == "sonicove.font.restore"
    }

    /// 导出：收集本 App 设置，排除账号、搜索记录和日志，交给系统原生导出面板
    private func exportBackup(includeAccounts: Bool, includeWallpapers: Bool) {
        let defaults = UserDefaults.standard
        var payload: [String: Any] = [:]
        if includeWallpapers {
            theme.refreshWallpaperBackupForExport()
            LyricBackgroundStore.refreshForExport()
        }
        for (key, value) in defaults.dictionaryRepresentation() {
            guard Self.isBackupCandidateKey(key) else { continue }
            guard !Self.isExcludedBackupKey(key, includeAccounts: includeAccounts, includeWallpapers: includeWallpapers) else { continue }
            // 超大原始 Data 直接跳过（壁纸 base64 已以字符串形式存于 sonicove.wallpapers.data，不受影响）
            if let data = value as? Data, data.count > 2 * 1024 * 1024 { continue }
            let safe = backupJSONSafe(value)
            // 逐个校验可序列化，异常类型直接跳过，避免整份备份生成失败
            guard JSONSerialization.isValidJSONObject([key: safe]) else { continue }
            payload[key] = safe
        }
        // 字体文件（Documents/Fonts）随备份一起导出
        if let font = FontManager.exportFontData() {
            payload["sonicove.font.restore"] = [
                "name": font.name,
                "data": font.data.base64EncodedString(),
            ] as [String: Any]
        }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        payload["sonicove.backup.meta"] = [
            "app": "Sonicove",
            "created": ISO8601DateFormatter().string(from: Date()),
            "version": version,
            "includedAccounts": includeAccounts,
            "includedWallpapers": includeWallpapers,
            "excluded": [
                includeAccounts ? nil : "account",
                includeWallpapers ? nil : "wallpapers",
                "search history",
                "logs",
            ].compactMap { $0 }.joined(separator: ", "),
        ] as [String: Any]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) else {
            backupMessage = "备份生成失败：存在无法序列化的设置项"
            ToastCenter.shared.show("备份生成失败")
            return
        }
        backupDoc = BackupDocument(data: data)
        backupMessage = nil
        SonicoveLogger.shared.log("导出配置备份（\(payload.count) 项，账号=\(includeAccounts ? "包含" : "排除") 壁纸=\(includeWallpapers ? "包含" : "排除")）", level: .info)
        showExportBackup = true
    }

    private static func backupDateString() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    /// 读取用户选择的备份文件并解析，弹确认后恢复
    private func handleBackupImport(_ url: URL) {
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            ToastCenter.shared.show("备份文件解析失败")
            return
        }
        pendingRestore = json
        showRestoreConfirm = true
    }

    /// 恢复：把 JSON 备份中除账号、搜索记录和日志外的本 App 设置写回 UserDefaults
    private func applyRestore(_ json: [String: Any]?) {
        guard let json else { return }
        let defaults = UserDefaults.standard
        var count = 0
        for (key, value) in json {
            guard Self.isBackupCandidateKey(key) else { continue }
            guard !Self.isExcludedBackupKey(key, includeAccounts: true, includeWallpapers: true) else { continue }
            guard let restored = backupPlistSafe(value) else { continue }
            defaults.set(restored, forKey: key)
            count += 1
        }
        // 兼容旧备份：旧版本只有一套背景，恢复后让浅色和深色都继承它。
        if json["sonicove.background.custom.light"] == nil,
           json["sonicove.background.custom.dark"] == nil,
           let legacy = json["sonicove.background.custom"] as? String {
            defaults.set(legacy, forKey: "sonicove.background.custom.light")
            defaults.set(legacy, forKey: "sonicove.background.custom.dark")
        }
        if json["sonicove.background.image.light"] == nil,
           json["sonicove.background.image.dark"] == nil,
           let legacy = json["sonicove.background.image"] as? String {
            defaults.set(legacy, forKey: "sonicove.background.image.light")
            defaults.set(legacy, forKey: "sonicove.background.image.dark")
        }
        theme.reloadBackgroundSettings()
        defaults.removeObject(forKey: "sonicove.wallpapers.deleted")
        // 恢复壁纸：写回 sonicove.wallpapers.* 后重建文件（沙盒路径变化也能恢复）
        theme.reloadWallpapersFromBackup()
        // 恢复歌词背景图片：路径变化时按备份的 base64 重建文件
        LyricBackgroundStore.restoreFromBackup()
        // 恢复字体文件
        if let fontPayload = json["sonicove.font.restore"] as? [String: Any],
           let name = fontPayload["name"] as? String,
           let b64 = fontPayload["data"] as? String,
           let fontData = Data(base64Encoded: b64) {
            if FontManager.restoreFont(name: name, data: fontData) {
                count += 1
            }
        }
        SonicoveLogger.shared.log("恢复配置备份：\(count) 项设置", level: .info)
        if count > 0 {
            SonicoveHaptics.success()
            backupMessage = "已恢复 \(count) 项设置，部分设置需重启应用后完全生效"
            ToastCenter.shared.show("已恢复 \(count) 项设置")
        } else {
            backupMessage = "备份中未找到可恢复的设置"
        }
    }

    private var legacyTabBarSettings: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "iphone.gen3")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.sonicoveAmber)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("低系统悬浮底栏")
                        .font(SonicoveFont.appFont(15))
                        .foregroundStyle(Color.sonicoveLabel)
                    Text("仅 iOS 26 以下生效，用来模拟高系统悬浮底栏")
                        .font(SonicoveFont.appFont(11))
                        .foregroundStyle(Color.sonicoveComment)
                }
                Spacer()
                Button("默认") {
                    resetLegacyTabBar()
                    SonicoveHaptics.select()
                }
                .font(SonicoveFont.appFont(12, .semibold))
                .foregroundStyle(Color.sonicoveAmber)
                .buttonStyle(.plain)
            }
            settingsSlider("圆润度", valueText: "\(Int(legacyTabCornerRadius))") {
                Slider(value: $legacyTabCornerRadius, in: 18...42, step: 1)
                    .tint(Color.sonicoveAmber)
            }
            settingsSlider("长度", valueText: "\(Int(legacyTabWidth))") {
                Slider(value: $legacyTabWidth, in: 300...420, step: 1)
                    .tint(Color.sonicoveAmber)
            }
            settingsSlider("X 位置", valueText: signedIntText(legacyTabOffsetX)) {
                Slider(value: $legacyTabOffsetX, in: -40...40, step: 1)
                    .tint(Color.sonicoveAmber)
            }
            settingsSlider("Y 位置", valueText: signedIntText(legacyTabOffsetY)) {
                Slider(value: $legacyTabOffsetY, in: -36...36, step: 1)
                    .tint(Color.sonicoveAmber)
            }
        }
        .padding(14)
        .background {
            SonicoveGlass(shape: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private func resetLegacyTabBar() {
        legacyTabCornerRadius = 32
        legacyTabWidth = 356
        legacyTabOffsetX = 0
        legacyTabOffsetY = 0
    }

    private func signedIntText(_ value: Double) -> String {
        let intValue = Int(value.rounded())
        if intValue == 0 { return "0" }
        return intValue > 0 ? "+\(intValue)" : "\(intValue)"
    }

    private func layoutSettingSlider(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        format: String
    ) -> some View {
        settingsSlider(title, valueText: String(format: format, value.wrappedValue)) {
            Slider(value: value, in: range, step: step)
                .tint(Color.sonicoveAmber)
        }
    }

    private func settingsSlider<Content: View>(_ title: String, valueText: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 5) {
            HStack {
                Text(LocalizedStringKey(title))
                    .font(SonicoveFont.appFont(13))
                    .foregroundStyle(Color.sonicoveLabel)
                Spacer()
                Text(valueText)
                    .font(SonicoveFont.appFont(12, .semibold))
                    .foregroundStyle(Color.sonicoveAmber)
            }
            content()
                .transaction { transaction in transaction.animation = nil }
        }
    }

    /// 任意 UserDefaults 值 → JSON 可序列化（Data 转 base64、Date 转时间戳）
    private func backupJSONSafe(_ value: Any) -> Any {
        if let data = value as? Data {
            return ["__sonicoveData__": data.base64EncodedString()]
        }
        if let date = value as? Date { return date.timeIntervalSince1970 }
        if let dict = value as? [String: Any] { return dict.mapValues { backupJSONSafe($0) } }
        if let array = value as? [Any] { return array.map { backupJSONSafe($0) } }
        if let dict = value as? [String: String] { return dict }
        if let array = value as? [String] { return array }
        return value
    }

    /// JSON 值 → UserDefaults 可存类型（只保留 plist 兼容类型）
    private func backupPlistSafe(_ value: Any) -> Any? {
        if let dict = value as? [String: Any], dict.count == 1,
           let b64 = dict["__sonicoveData__"] as? String,
           let data = Data(base64Encoded: b64) {
            return data
        }
        if value is String || value is NSNumber { return value }
        if let array = value as? [Any] {
            let mapped = array.compactMap { backupPlistSafe($0) }
            return mapped.count == array.count ? mapped : nil
        }
        if let dict = value as? [String: Any] {
            var result: [String: Any] = [:]
            for (k, v) in dict {
                guard let mv = backupPlistSafe(v) else { return nil }
                result[k] = mv
            }
            return result
        }
        return nil
    }

    private var settingsSupportSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 0) {
                settingsSupportButton(
                    icon: checkingUpdate ? "arrow.triangle.2.circlepath" : "checkmark.circle.fill",
                    title: checkingUpdate ? "正在检查更新…" : "检查更新",
                    tint: Color.sonicoveAmber
                ) {
                    guard !checkingUpdate else { return }
                    checkingUpdate = true
                    Task {
                        let result = await UpdateChecker.checkNow()
                        await MainActor.run {
                            checkingUpdate = false
                            updateResult = result
                            showUpdateResult = true
                        }
                    }
                }
            }
            catalogDivider
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { disclaimerExpanded.toggle() }
                } label: {
                    HStack(spacing: 9) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.sonicoveAmber)
                        Text("免责声明")
                        .font(SonicoveFont.appFont(14, .semibold))
                            .foregroundStyle(Color.sonicoveLabel)
                        Spacer()
                        Image(systemName: disclaimerExpanded ? "chevron.up" : "chevron.down")
                            .foregroundStyle(Color.sonicoveComment)
                    }
                }
                .buttonStyle(.plain)
                if disclaimerExpanded {
                    VStack(alignment: .leading, spacing: 9) {
                        disclaimerRow(1, "本软件仅为个人技术学习与开源展示用途，非商业软件、无任何盈利行为。")
                        disclaimerRow(2, "本软件所有音乐、歌词、图片等内容版权归原版权方所有，仅来源于公开网络接口聚合展示。")
                        disclaimerRow(3, "本软件不存储、不上传、不私自分发任何版权资源，仅提供在线试听与检索工具能力。")
                        disclaimerRow(4, "用户下载、保存、传播音频资源的一切行为由用户自行承担法律责任，与软件开发者无关。")
                        disclaimerRow(5, "若有版权侵权问题，版权方可联系开发者，我方将第一时间下架相关内容。")
                        disclaimerRow(6, "使用者默认同意本免责条款，禁止用于商业、盈利、侵权传播场景。")
                    }
                    .padding(.top, 8)
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 14)
        }
    }

    private func disclaimerRow(_ index: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Text("\(index)")
                .font(SonicoveFont.appFont(11, .bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.sonicoveAmber, Color.sonicoveHighlight],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
            Text(text)
                .font(SonicoveFont.appFont(13, .semibold))
                .foregroundStyle(Color.sonicoveAmber)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.sonicoveAmber.opacity(0.075))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.sonicoveAmber.opacity(0.22), lineWidth: 0.8)
                }
        )
    }

    private func settingsSupportButton(
        icon: String,
        title: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 28)
                Text(title)
                    .font(SonicoveFont.appFont(14, .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.sonicoveComment.opacity(0.65))
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.98))
        .disabled(checkingUpdate && title.hasPrefix("正在"))
    }

    private func normalizedFloatingImageBase64(from data: Data) -> String? {
        guard let image = UIImage(data: data) else { return nil }
        let maxDimension: CGFloat = 240
        let longestSide = max(image.size.width, image.size.height)
        let scale = longestSide > maxDimension ? maxDimension / longestSide : 1
        let size = CGSize(
            width: max(1, image.size.width * scale),
            height: max(1, image.size.height * scale)
        )
        let renderer = UIGraphicsImageRenderer(size: size)
        let normalized = renderer.jpegData(withCompressionQuality: 0.82) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return normalized.base64EncodedString()
    }

    /// 壁纸格子：点击应用到所选外观；使用中的壁纸显示主题色边框+勾选；右上角删除
    private func wallpaperCell(path: String, appearance: SonicoveWallpaperAppearance) -> some View {
        let isActive = path == theme.backgroundImagePath(for: appearance.colorScheme)
        return ZStack(alignment: .topTrailing) {
            Button {
                SonicoveHaptics.tap()
                theme.applyWallpaper(at: path, for: appearance.colorScheme)
            } label: {
                Group {
                    if let img = SonicoveImageFileCache.image(at: path) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Color.sonicoveGlassFill
                    }
                }
                .frame(height: 108)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(alignment: .bottomTrailing) {
                    if isActive {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(Color.sonicoveAmber)
                            .background { SonicoveSurface(shape: Circle()) }
                            .padding(5)
                    }
                }
            }
            .buttonStyle(.plain)

            Button {
                SonicoveHaptics.medium()
                theme.deleteWallpaper(at: path)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.sonicoveComment)
                    .frame(width: 28, height: 28)
                    .background { SonicoveSurface(shape: Circle()) }
                    .clipShape(Circle())
                    .contentShape(Circle())
                    .padding(6)
            }
            .buttonStyle(.plain)
            .zIndex(2)
        }
    }
}

// MARK: - 均衡器

private struct SettingsCatalogGroup<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
            .padding(.horizontal, 16)
            .background {
                let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
                SonicoveGlass(shape: shape, forceLiquid: true)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.055), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

private struct SettingsLiquidSheetPresentation: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 16.4, *) {
            content
                .presentationBackground(.clear)
                .presentationCornerRadius(28)
        } else {
            content
        }
    }
}

/// The iOS 26 sheet host can drop its glass sampling layer at the compact
/// detent. Keep a single transparent glass surface only while compact, rather
/// than stacking another glass layer after the sheet has expanded.
private struct SettingsCompactGlassSurface: View {
    var body: some View {
        GeometryReader { proxy in
            if #available(iOS 26, *), proxy.size.height < UIScreen.main.bounds.height * 0.82 {
                GlassEffectContainer {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(.clear)
                        .glassEffect(.clear, in: .rect(cornerRadius: 28))
                }
                .ignoresSafeArea()
            }
        }
        .allowsHitTesting(false)
    }
}

/// 单独呈现底栏可见项编辑，避免首次打开设置时同时创建多组 Tab 状态绑定。
private struct TabVisibilitySettingsSheet: View {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.dismiss) private var dismiss
    @State private var visibility = SonicoveTabVisibility.load()

    private var visibleTabCount: Int {
        RootTab.bottomTabs.filter { visibility.isVisible($0) }.count
    }

    var body: some View {
        SonicoveNavigationStack {
            ZStack {
                GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
                SettingsCatalogGroup {
                    tabToggle("主页", systemName: "house.fill", tab: .discover)
                    Divider().overlay(Color.sonicoveComment.opacity(0.15))
                    tabToggle("精选", systemName: "dot.radiowaves.left.and.right", tab: .playlists)
                    Divider().overlay(Color.sonicoveComment.opacity(0.15))
                    tabToggle("歌单", systemName: "music.note.list", tab: .library)
                    Divider().overlay(Color.sonicoveComment.opacity(0.15))
                    tabToggle("我的", systemName: "person.crop.circle", tab: .profile)
                    Divider().overlay(Color.sonicoveComment.opacity(0.15))
                    tabToggle("搜索", systemName: "magnifyingglass", tab: .search)
                }
                .padding(16)
            }
            .navigationTitle("底部栏显示")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                    .foregroundStyle(Color.sonicoveAmber)
                }
            }
        }
        .modifier(SonicoveSheetModifier(detents: [.fraction(0.5)], dragIndicator: true))
    }

    private func tabToggle(_ title: String, systemName: String, tab: RootTab) -> some View {
        Toggle(isOn: visibilityBinding(for: tab)) {
            Label(title, systemImage: systemName)
                .font(SonicoveFont.appFont(15))
                .foregroundStyle(Color.sonicoveLabel)
        }
        .toggleStyle(.switch)
        .tint(Color.sonicoveAmber)
        .padding(.vertical, 10)
        .disabled(visibility.isVisible(tab) && visibleTabCount <= 1)
    }

    private func visibilityBinding(for tab: RootTab) -> Binding<Bool> {
        Binding(
            get: { visibility.isVisible(tab) },
            set: { isVisible in
                guard !(visibility.isVisible(tab) && !isVisible && visibleTabCount <= 1) else { return }
                visibility.setVisible(isVisible, for: tab)
                visibility.save()
            }
        )
    }
}

struct EqualizerSettingsView: View {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var equalizer = SonicoveEqualizer.shared
    @State private var newPresetName = ""
    @State private var showPresetNamePrompt = false

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { equalizer.isEnabled },
            set: { equalizer.setEnabled($0) }
        )
    }

    private func gainBinding(_ index: Int) -> Binding<Double> {
        Binding(
            get: { equalizer.bandGains.indices.contains(index) ? equalizer.bandGains[index] : 0 },
            set: { equalizer.setBandGain(at: index, to: $0) }
        )
    }

    private var preampBinding: Binding<Double> {
        Binding(
            get: { equalizer.preampGain },
            set: { equalizer.setPreampGain($0) }
        )
    }

    var body: some View {
        SonicoveNavigationStack {
            ZStack {
                GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        EqualizerResponseView(
                            gains: equalizer.bandGains,
                            preampGain: equalizer.preampGain
                        )
                        controlCard
                        presetCard
                        bandsCard
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 32)
                    .sonicoveAdaptiveContentWidth(compact: 680, regular: 980)
                }
                .sonicoveScrollIndicatorsHidden()
            }
            .navigationTitle(sonicoveLocalized("均衡器", "Equalizer"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(sonicoveLocalized("完成", "Done")) { dismiss() }
                }
            }
            .alert(
                sonicoveLocalized("保存自定义预设", "Save custom preset"),
                isPresented: $showPresetNamePrompt
            ) {
                TextField(
                    sonicoveLocalized("预设名称", "Preset name"),
                    text: $newPresetName
                )
                Button(sonicoveLocalized("保存", "Save")) {
                    if equalizer.saveCustomPreset(name: newPresetName) {
                        SonicoveHaptics.select()
                    }
                    newPresetName = ""
                }
                Button(sonicoveLocalized("取消", "Cancel"), role: .cancel) {
                    newPresetName = ""
                }
            } message: {
                Text(sonicoveLocalized("保存当前频段和前级增益，之后可以一键恢复。", "Save the current bands and preamp for one-tap recall later."))
            }
        }
    }

    private var controlCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: enabledBinding) {
                HStack(spacing: 11) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.sonicoveAmber)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sonicoveLocalized("启用均衡器", "Enable Equalizer"))
                            .font(SonicoveFont.appFont(15, .semibold))
                            .foregroundStyle(Color.sonicoveLabel)
                    }
                }
            }
            .toggleStyle(.switch)
            .tint(Color.sonicoveAmber)

            Divider().overlay(Color.sonicoveComment.opacity(0.14))

            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(sonicoveLocalized("前级增益", "Preamp"))
                        .font(SonicoveFont.appFont(13, .medium))
                        .foregroundStyle(Color.sonicoveLabel)
                    Spacer()
                    Text(String(format: "%+.1f dB", equalizer.preampGain))
                        .font(SonicoveFont.appFont(12, .semibold))
                        .foregroundStyle(abs(equalizer.preampGain) > 0.01 ? Color.sonicoveAmber : Color.sonicoveComment)
                        .monospacedDigit()
                }
                Slider(value: preampBinding, in: -SonicoveEqualizer.maximumGain...SonicoveEqualizer.maximumGain, step: 0.5)
                    .tint(Color.sonicoveAmber)
                    .transaction { transaction in transaction.animation = nil }
                HStack {
                    Text("-12")
                    Spacer()
                    Text(sonicoveLocalized("不增益", "Unity"))
                    Spacer()
                    Text("+12")
                }
                .font(SonicoveFont.appFont(10))
                .foregroundStyle(Color.sonicoveComment.opacity(0.75))
            }
        }
        .padding(14)
        .background { SonicoveGlass(shape: RoundedRectangle(cornerRadius: 18, style: .continuous)) }
    }

    private var presetCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(sonicoveLocalized("预设", "Preset"))
                    .font(SonicoveFont.appFont(14, .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                Spacer()
                Menu {
                    ForEach(SonicoveEqualizerPreset.allCases.filter { $0 != .custom }) { preset in
                        Button(preset.displayName) {
                            equalizer.applyPreset(preset)
                            SonicoveHaptics.select()
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(equalizer.selectedCustomPresetName ?? equalizer.selectedPreset.displayName)
                            .font(SonicoveFont.appFont(13, .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(Color.sonicoveAmber)
                    .padding(.horizontal, 11)
                    .frame(height: 31)
                    .background { SonicoveSurface(shape: Capsule()) }
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(SonicoveEqualizerPreset.allCases.filter { $0 != .custom }) { preset in
                    let selected = equalizer.selectedPreset == preset
                    Button {
                        equalizer.applyPreset(preset)
                        SonicoveHaptics.select()
                    } label: {
                        Text(preset.displayName)
                            .font(SonicoveFont.appFont(11.5, selected ? .semibold : .regular))
                            .foregroundStyle(selected ? Color.sonicoveAmber : Color.sonicoveLabel)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                            .background {
                                Capsule().fill(selected ? Color.sonicoveAmber.opacity(0.14) : Color.primary.opacity(0.035))
                            }
                            .overlay {
                                Capsule().strokeBorder(selected ? Color.sonicoveAmber.opacity(0.42) : Color.primary.opacity(0.06), lineWidth: 0.8)
                            }
                    }
                    .buttonStyle(.plain)
                }
            }

            if !equalizer.customPresets.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Text(sonicoveLocalized("我的预设", "My presets"))
                        .font(SonicoveFont.appFont(12, .semibold))
                        .foregroundStyle(Color.sonicoveComment)
                    ForEach(equalizer.customPresets) { preset in
                        HStack(spacing: 8) {
                            Button {
                                equalizer.applyCustomPreset(preset)
                                SonicoveHaptics.select()
                            } label: {
                                HStack(spacing: 7) {
                                    Image(systemName: equalizer.selectedCustomPresetName == preset.name ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(equalizer.selectedCustomPresetName == preset.name ? Color.sonicoveAmber : Color.sonicoveComment)
                                    Text(preset.name)
                                        .font(SonicoveFont.appFont(12.5, .medium))
                                        .foregroundStyle(Color.sonicoveLabel)
                                        .lineLimit(1)
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)
                            Button {
                                equalizer.deleteCustomPreset(preset)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Color.sonicoveComment)
                                    .frame(width: 28, height: 28)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                Button {
                    newPresetName = equalizer.selectedCustomPresetName ?? ""
                    showPresetNamePrompt = true
                } label: {
                    Label(sonicoveLocalized("保存当前预设", "Save current preset"), systemImage: "square.and.arrow.down")
                        .font(SonicoveFont.appFont(12.5, .medium))
                        .foregroundStyle(Color.sonicoveAmber)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background { SonicoveSurface(shape: RoundedRectangle(cornerRadius: 10, style: .continuous)) }
                }
                .buttonStyle(.plain)

                Button {
                    equalizer.reset()
                    SonicoveHaptics.select()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.sonicoveComment)
                        .frame(width: 42, height: 34)
                        .background { SonicoveSurface(shape: RoundedRectangle(cornerRadius: 10, style: .continuous)) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(sonicoveLocalized("重置调节", "Reset adjustments"))
            }
        }
        .padding(14)
        .background { SonicoveGlass(shape: RoundedRectangle(cornerRadius: 18, style: .continuous)) }
    }

    private var bandsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(sonicoveLocalized("自定义调节", "Custom tuning"))
                        .font(SonicoveFont.appFont(14, .semibold))
                        .foregroundStyle(Color.sonicoveLabel)
                    Text(sonicoveLocalized("范围 -12 dB 至 +12 dB", "Range: -12 dB to +12 dB"))
                        .font(SonicoveFont.appFont(11))
                        .foregroundStyle(Color.sonicoveComment)
                }
                Spacer()
            }

            ForEach(Array(SonicoveEqualizer.bandFrequencies.enumerated()), id: \.offset) { index, frequency in
                equalizerBandRow(index: index, frequency: frequency)
                if index < SonicoveEqualizer.bandFrequencies.count - 1 {
                    Divider().overlay(Color.sonicoveComment.opacity(0.14))
                }
            }
        }
        .padding(14)
        .background { SonicoveGlass(shape: RoundedRectangle(cornerRadius: 18, style: .continuous)) }
    }

    private func equalizerBandRow(index: Int, frequency: Double) -> some View {
        let gain = equalizer.bandGains.indices.contains(index) ? equalizer.bandGains[index] : 0
        return VStack(spacing: 6) {
            HStack {
                Text(frequencyLabel(frequency))
                    .font(SonicoveFont.appFont(13, .medium))
                    .foregroundStyle(Color.sonicoveLabel)
                Spacer()
                Text(String(format: "%+.1f dB", gain))
                    .font(SonicoveFont.appFont(12, .semibold))
                    .foregroundStyle(abs(gain) > 0.01 ? Color.sonicoveAmber : Color.sonicoveComment)
                    .monospacedDigit()
            }
            Slider(value: gainBinding(index), in: -SonicoveEqualizer.maximumGain...SonicoveEqualizer.maximumGain, step: 0.5)
                .tint(Color.sonicoveAmber)
                .transaction { transaction in transaction.animation = nil }
            HStack {
                Text("-12")
                Spacer()
                Text("0")
                Spacer()
                Text("+12")
            }
            .font(SonicoveFont.appFont(10))
            .foregroundStyle(Color.sonicoveComment.opacity(0.75))
        }
    }

    private func frequencyLabel(_ frequency: Double) -> String {
        if frequency >= 1_000 {
            let value = frequency / 1_000
            return value.rounded() == value ? "\(Int(value)) kHz" : String(format: "%.1f kHz", value)
        }
        return "\(Int(frequency)) Hz"
    }
}

private struct EqualizerResponseView: View {
    let gains: [Double]
    let preampGain: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(sonicoveLocalized("频响预览", "Response preview"))
                        .font(SonicoveFont.appFont(14, .semibold))
                        .foregroundStyle(Color.sonicoveLabel)
                    Text(sonicoveLocalized("拖动下方频段，实时塑造声音", "Shape the sound in real time by tuning each band below"))
                        .font(SonicoveFont.appFont(11))
                        .foregroundStyle(Color.sonicoveComment)
                }
                Spacer()
                Image(systemName: "waveform.path")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Color.sonicoveAmber)
            }

            GeometryReader { geometry in
                let width = geometry.size.width
                let height = geometry.size.height
                let values = responseValues
                ZStack {
                    VStack(spacing: 0) {
                        ForEach(0..<5, id: \.self) { _ in
                            Divider().overlay(Color.sonicoveComment.opacity(0.12))
                            Spacer()
                        }
                    }
                    Path { path in
                        guard let first = values.first else { return }
                        path.move(to: CGPoint(x: 0, y: yPosition(first, height: height)))
                        for index in values.indices.dropFirst() {
                            let x = width * CGFloat(index) / CGFloat(max(values.count - 1, 1))
                            path.addLine(to: CGPoint(x: x, y: yPosition(values[index], height: height)))
                        }
                    }
                    .stroke(
                        LinearGradient(
                            colors: [Color.sonicoveAmber.opacity(0.65), Color.sonicoveAmber, Color.sonicoveHighlight],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
                    )
                    Path { path in
                        guard let first = values.first else { return }
                        path.move(to: CGPoint(x: 0, y: height))
                        path.addLine(to: CGPoint(x: 0, y: yPosition(first, height: height)))
                        for index in values.indices.dropFirst() {
                            let x = width * CGFloat(index) / CGFloat(max(values.count - 1, 1))
                            path.addLine(to: CGPoint(x: x, y: yPosition(values[index], height: height)))
                        }
                        path.addLine(to: CGPoint(x: width, y: height))
                        path.closeSubpath()
                    }
                    .fill(
                        LinearGradient(
                            colors: [Color.sonicoveAmber.opacity(0.22), Color.sonicoveAmber.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
            }
            .frame(height: 108)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(0.035))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.7)
            }

            HStack {
                Text("31 Hz")
                Spacer()
                Text("1 kHz")
                Spacer()
                Text("16 kHz")
            }
            .font(SonicoveFont.appFont(10))
            .foregroundStyle(Color.sonicoveComment)
        }
        .padding(14)
        .background { SonicoveGlass(shape: RoundedRectangle(cornerRadius: 18, style: .continuous)) }
    }

    private var responseValues: [Double] {
        guard !gains.isEmpty else { return [preampGain] }
        return gains.map { min(max($0 + preampGain * 0.35, -12), 12) }
    }

    private func yPosition(_ value: Double, height: CGFloat) -> CGFloat {
        let normalized = (value + 12) / 24
        return height * CGFloat(1 - normalized)
    }
}

// MARK: - 壁纸照片选择器（PHPicker 封装：iOS 14+ 兼容，支持多选图片）

struct WallpaperPhotoPicker: UIViewControllerRepresentable {
    var allowsMultiple = true
    let onPicked: (Data) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = allowsMultiple ? 0 : 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: WallpaperPhotoPicker
        init(_ parent: WallpaperPhotoPicker) { self.parent = parent }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            for result in results {
                let provider = result.itemProvider
                if provider.canLoadObject(ofClass: UIImage.self) {
                    provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                        guard let data, !data.isEmpty else { return }
                        DispatchQueue.main.async {
                            self.parent.onPicked(data)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 字体文件选择器（UIDocumentPicker 包装，比 SwiftUI fileImporter 稳定：所有文件可选，系统 asCopy 复制到沙盒）

struct FontDocumentPicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: FontDocumentPicker
        init(_ parent: FontDocumentPicker) { self.parent = parent }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { return }
            parent.onPick(url)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {}
    }
}
// MARK: - 配置备份文档（SwiftUI 原生 fileExporter 导出，稳定可靠）

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
// MARK: - 配置备份文件选择器（UIDocumentPicker 封装：比 SwiftUI fileImporter 稳定，所有文件可选）

struct BackupDocumentPicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json, .plainText, .item], asCopy: true)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: BackupDocumentPicker
        init(_ parent: BackupDocumentPicker) { self.parent = parent }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { return }
            parent.onPick(url)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {}
    }
}
