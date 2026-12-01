import SwiftUI
import UIKit

@main
struct SonicoveApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var auth = AuthStore()
    @StateObject private var player = PlayerManager()
    @StateObject private var theme = ThemeStore.shared
    @StateObject private var favorites = FavoritesStore.shared
    /// 免责声明确认状态：未确认前主界面在模糊层下方可见，确认后移除门禁
    @AppStorage("sonicove.disclaimerAccepted") private var disclaimerAccepted = false
    @AppStorage("sonicove.language") private var languageRaw = AppLanguage.chinese.rawValue
    @State private var showEasterEgg = false

    init() {
        // 主页暂停只应在设置页打开期间生效，避免异常退出后把暂停状态永久写入本地。
        UserDefaults.standard.set(false, forKey: "sonicove.pauseHomeRendering")
        // 新安装默认开启高刷新率；老用户保留自己手动关闭的选择。
        HighRefreshKeeper.registerDefaults()
        HighRefreshKeeper.shared.configureFromDefaults()
        UserDefaults.standard.register(defaults: [
            "sonicove.uiStyle": SonicoveUIStyle.nativeClean.rawValue,
            "sonicove.coverPlayerStyle": SonicoveCoverPlayerStyle.appleMusic.rawValue,
            "sonicove.appleMusic.showVolume": false,
            "sonicove.homeHideUsername": true,
            "sonicove.homeHeaderHideSort": true,
            "sonicove.homeHeaderHideRefresh": true,
            PlatformPreferenceStore.hidePickerKey: true,
            "sonicove.homeWallpaperBlur": 0.0,
            "sonicove.haptics.enabled": true,
            "sonicove.playback.autoResumeLast": false,
            "sonicove.playback.autoSkipOnFailure": true,
            "sonicove.nowPlaying.enabled.v1": true
        ])
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootView()
                    .environmentObject(auth)
                    .environmentObject(player)
                    .environmentObject(theme)
                    .environmentObject(favorites)
                // 未确认前展示首次使用引导页（分页引导 + 免责确认）
                if !disclaimerAccepted {
                    OnboardingView { disclaimerAccepted = true }
                }
                if showEasterEgg {
                    EasterEggOverlay {
                        showEasterEgg = false
                    }
                    .transition(.opacity)
                    .zIndex(100)
                }
            }
            .environment(\.locale, Locale(identifier: languageRaw))
            .onReceive(NotificationCenter.default.publisher(for: .sonicoveEasterEggRequested)) { _ in
                guard !showEasterEgg else { return }
                withAnimation(.easeInOut(duration: 0.2)) {
                    showEasterEgg = true
                }
            }
            .onAppear {
                SonicoveCarPlayCoordinator.shared.configure(player: player)
            }
            .task {
                // 先让系统完成首帧，再恢复仅影响已安装用户的数据与媒体偏好。
                await Task.yield()
                player.restorePersistedPlayMode()
                player.resumePersistedPlaybackIfEnabled()
                FontManager.reinstallIfNeeded()
                theme.restoreWallpapersIfNeeded()
                // 听歌时长 / 播放统计的云端同步：卸载重装后从 iCloud 恢复历史数据
                ListeningStatsSync.shared.attach(player: player)
                ListeningStatsSync.shared.start()
            }
            .onChange(of: scenePhase) { phase in
                guard phase == .active else { return }
            }
        }
    }
}
