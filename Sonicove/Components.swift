import SwiftUI
import UIKit
import CryptoKit

private struct SonicoveSharedRootBackdropKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var sonicoveUsesSharedRootBackdrop: Bool {
        get { self[SonicoveSharedRootBackdropKey.self] }
        set { self[SonicoveSharedRootBackdropKey.self] = newValue }
    }
}

struct FavoriteHeartView: View {
    let mark: FavoriteMark
    var size: CGFloat = 17
    var inactiveColor: Color = .white.opacity(0.78)

    @ViewBuilder
    var body: some View {
        switch mark {
        case .both, .official, .local:
            Image(systemName: "heart.fill")
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(Color.red)
        case .none:
            Image(systemName: "heart")
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(inactiveColor)
        }
    }
}
import CoreImage.CIFilterBuiltins

private struct SonicoveSettingsPerformanceModeKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// 设置页在旧系统上使用轻量表面，避免展开大量控件时反复合成材质。
    var sonicoveSettingsPerformanceMode: Bool {
        get { self[SonicoveSettingsPerformanceModeKey.self] }
        set { self[SonicoveSettingsPerformanceModeKey.self] = newValue }
    }
}

extension View {
    /// 在紧凑宽度保持手机排版，在规则宽度适当放宽内容区域。
    func sonicoveAdaptiveContentWidth(compact: CGFloat = 860, regular: CGFloat = 1100) -> some View {
        modifier(SonicoveAdaptiveContentWidthModifier(compact: compact, regular: regular))
    }

    /// 横向卡片列表的滚动裁剪兼容：高系统允许卡片自然延伸，旧系统保持系统默认裁剪。
    @ViewBuilder
    func sonicoveCompatScrollClipDisabled() -> some View {
        if #available(iOS 17.0, *) {
            scrollClipDisabled()
        } else {
            self
        }
    }
}

private struct SonicoveAdaptiveContentWidthModifier: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    let compact: CGFloat
    let regular: CGFloat

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: horizontalSizeClass == .regular ? regular : compact)
            .frame(maxWidth: .infinity)
    }
}

// MARK: - 工具

func sonicoveSongCountText(_ count: Int) -> String {
    sonicoveLocalized("\(count) 首", "\(count) songs")
}

func sonicoveLocalSongCountText(_ count: Int) -> String {
    sonicoveLocalized("\(count) 首 · 本机", "\(count) songs · On device")
}

func sonicoveTimeString(_ seconds: Double) -> String {
    let total = max(0, Int(seconds))
    return String(format: "%d:%02d", total / 60, total % 60)
}

// MARK: - 触感反馈（复用生成器实例，避免每次点击创建新对象造成额外开销/发热）

enum SonicoveHaptics {
    static let enabledKey = "sonicove.haptics.enabled"

    private static let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private static let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private static let notification = UINotificationFeedbackGenerator()
    private static let selection = UISelectionFeedbackGenerator()

    private static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    static func prepare() {
        guard isEnabled else { return }
        lightImpact.prepare()
        mediumImpact.prepare()
        selection.prepare()
    }

    static func tap() {
        guard isEnabled else { return }
        lightImpact.impactOccurred()
    }

    static func medium() {
        guard isEnabled else { return }
        mediumImpact.impactOccurred()
    }

    static func success() {
        guard isEnabled else { return }
        notification.notificationOccurred(.success)
    }

    static func select() {
        guard isEnabled else { return }
        selection.selectionChanged()
    }
}

// MARK: - 按压动效

struct GlassPressButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.94

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .brightness(configuration.isPressed ? 0.025 : 0)
            .animation(.spring(response: 0.24, dampingFraction: 0.82), value: configuration.isPressed)
    }
}

// MARK: - 背景氛围（液态玻璃需要有可采样的动态内容）

struct GlassBackdrop: View {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.sonicoveSettingsPerformanceMode) private var settingsPerformanceMode
    @AppStorage("sonicove.uiStyle") private var uiStyleRaw = SonicoveUIStyle.liquid.rawValue
    /// 自定义背景色（nil 使用默认氛围渐变）
    var customColor: Color? = nil
    /// 主页模式：即使“同步到全部页面”关闭，也始终显示壁纸/背景色（仅发现页传 true）
    var homeMode: Bool = false
    /// 详情页使用原生氛围背景，不跟随全局壁纸同步
    var ignoreCustomBackground: Bool = false
    /// 主页壁纸额外模糊半径
    var wallpaperBlur: CGFloat = 0

    /// 当前页面是否启用自定义背景：同步开启时全部页面生效，关闭时仅主页生效
    private var showCustomBackground: Bool {
        !ignoreCustomBackground && (theme.backgroundSyncAll || homeMode)
    }

    /// 背景图上叠加的可读性遮罩：浅色模式几乎不压暗，深色模式适度压暗
    private var wallpaperOverlay: [Color] {
        colorScheme == .dark
            ? [.black.opacity(0.35), .black.opacity(0.55)]
            : [.black.opacity(0.08), .black.opacity(0.18)]
    }

    private var uiStyle: SonicoveUIStyle {
        uiStyleRaw == "outline" ? .clear : (SonicoveUIStyle(rawValue: uiStyleRaw) ?? .liquid)
    }

    var body: some View {
        let _ = theme.accent
        let activeBackgroundColor = theme.customBackground(for: colorScheme) ?? customColor
        let activeBackgroundImage = theme.customBackgroundImage(for: colorScheme)
        ZStack {
            if uiStyle == .nativeClean, !showCustomBackground || (activeBackgroundImage == nil && activeBackgroundColor == nil) {
                Color(UIColor.systemBackground)
            } else if let image = activeBackgroundImage, showCustomBackground {
                WallpaperImage(image: image, blurRadius: wallpaperBlur)
                    .id(image.hashValue)
                    .transition(.opacity)
                LinearGradient(colors: wallpaperOverlay, startPoint: .top, endPoint: .bottom)
            } else if showCustomBackground, let activeBackgroundColor {
                LinearGradient(
                    colors: [activeBackgroundColor.opacity(0.9), activeBackgroundColor.opacity(0.55)],
                    startPoint: .top, endPoint: .bottom
                )
            } else {
                LinearGradient.sonicoveBackdrop
            }
            if uiStyle != .nativeClean, !settingsPerformanceMode {
                Circle()
                    .fill(Color.sonicoveAmber.opacity(0.14))
                    .frame(width: 340, height: 340)
                    .blur(radius: 100)
                    .offset(x: 150, y: -300)
                Circle()
                    .fill(Color.sonicoveSage.opacity(0.12))
                    .frame(width: 300, height: 300)
                    .blur(radius: 110)
                    .offset(x: -160, y: 340)
            }
            GlobalFloatingEffectView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
        }
        // 壁纸恢复 / 切换时做淡入，去掉启动首帧的硬闪
        .animation(.easeInOut(duration: 0.3), value: activeBackgroundImage?.hashValue)
        .ignoresSafeArea()
    }
}

/// 全局背景漂浮效果：低频、低对比度绘制，避免遮挡正文和操作控件。
struct GlobalFloatingEffectView: View {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("sonicove.globalFloatingEffect") private var effectRaw = SonicoveGlobalFloatingEffect.off.rawValue
    @AppStorage("sonicove.globalFloatingDensity") private var density = 1.0
    @AppStorage("sonicove.globalFloatingSize") private var size = 1.0
    @AppStorage("sonicove.globalFloatingSpeed") private var speed = 1.0
    @AppStorage("sonicove.globalFloatingText") private var floatingText = "❄️"
    @AppStorage("sonicove.globalFloatingRotation") private var rotation = 0.0
    @AppStorage("sonicove.globalFloatingSkew") private var skew = 0.0
    @AppStorage("sonicove.globalFloatingImageData") private var floatingImageData = ""

    private var effect: SonicoveGlobalFloatingEffect {
        SonicoveGlobalFloatingEffect(rawValue: effectRaw) ?? .off
    }

    private var floatingImage: UIImage? {
        GlobalFloatingImageCache.shared.image(for: floatingImageData)
    }

    var body: some View {
        Group {
            if effect != .off {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                let time = timeline.date.timeIntervalSinceReferenceDate * max(0.25, min(speed, 2.0))
                let accent = theme.customAccent ?? (colorScheme == .dark ? Color.sonicoveAmber : Color.sonicoveHighlight)
                let count = max(8, min(64, Int((18 * density).rounded())))
                ZStack {
                    Canvas { context, canvasSize in
                        guard canvasSize.width > 1, canvasSize.height > 1 else { return }
                        if effect == .snow {
                            for index in 0..<count {
                                let seed = Double(index)
                                let x = ((seed * 0.173).truncatingRemainder(dividingBy: 1.0)) * canvasSize.width
                                let fall = ((time * (0.035 + seed.truncatingRemainder(dividingBy: 7) * 0.006) + seed * 0.071).truncatingRemainder(dividingBy: 1.15))
                                let y = fall * canvasSize.height - canvasSize.height * 0.08
                                let drift = sin(time * 0.32 + seed * 1.7) * canvasSize.width * 0.012
                                let center = CGPoint(x: x + drift, y: y)
                                let arm = max(3.4, min(10.5, size * (4.0 + seed.truncatingRemainder(dividingBy: 3) * 1.4)))
                                var flake = Path()
                                for armIndex in 0..<3 {
                                    let angle = Double(armIndex) * .pi / 3
                                    let dx = cos(angle) * arm
                                    let dy = sin(angle) * arm
                                    flake.move(to: CGPoint(x: center.x - dx, y: center.y - dy))
                                    flake.addLine(to: CGPoint(x: center.x + dx, y: center.y + dy))
                                }
                                context.stroke(
                                    flake,
                                    with: .color(.white.opacity(0.34 + 0.14 * sin(seed))),
                                    lineWidth: max(0.8, min(1.5, size * 0.9))
                                )
                            }
                        }
                    }
                    if effect == .customText {
                        GeometryReader { geometry in
                            ForEach(0..<count, id: \.self) { index in
                                let seed = Double(index)
                                let x = ((seed * 0.173).truncatingRemainder(dividingBy: 1.0)) * geometry.size.width
                                let y = ((time * (0.035 + seed.truncatingRemainder(dividingBy: 7) * 0.006) + seed * 0.071).truncatingRemainder(dividingBy: 1.15)) * geometry.size.height
                                Group {
                                    if let floatingImage {
                                        Image(uiImage: floatingImage)
                                            .resizable()
                                            .scaledToFit()
                                    } else {
                                        Text(floatingText.isEmpty ? "✦" : floatingText)
                                            .font(.system(size: max(10, min(30, size * 14)), weight: .medium))
                                            .foregroundStyle(accent.opacity(0.24))
                                    }
                                }
                                .frame(width: max(14, min(42, size * 20)), height: max(14, min(42, size * 20)))
                                .opacity(floatingImage == nil ? 1 : 0.72)
                                .rotationEffect(.degrees(rotation + sin(time * 0.4 + seed) * 8))
                                .transformEffect(CGAffineTransform(a: 1, b: 0, c: CGFloat(tan(skew * .pi / 180)), d: 1, tx: 0, ty: 0))
                                .position(x: x, y: y)
                            }
                        }
                    }
                }
            }
            }
        }
        .allowsHitTesting(false)
    }
}

private final class GlobalFloatingImageCache {
    static let shared = GlobalFloatingImageCache()

    private var encodedValue = ""
    private var cachedImage: UIImage?

    func image(for encodedValue: String) -> UIImage? {
        guard encodedValue != self.encodedValue else { return cachedImage }
        self.encodedValue = encodedValue
        guard !encodedValue.isEmpty, let data = Data(base64Encoded: encodedValue) else {
            cachedImage = nil
            return nil
        }
        cachedImage = UIImage(data: data)
        return cachedImage
    }
}


// MARK: - 背景墙纸（上传图片：固定全屏布局，不影响其他 UI 尺寸；小图轻度柔化避免像素感）

struct WallpaperImage: View {
    let image: UIImage
    var blurRadius: CGFloat = 0

    /// 小于约 700x700 视为小图：放大时轻度模糊柔化，避免满屏马赛克
    private static func isSmall(_ image: UIImage) -> Bool {
        image.size.width * image.size.height < 480_000
    }

    var body: some View {
        // 用 GeometryReader 明确采用父容器尺寸渲染，图片尺寸/比例与 UI 布局完全隔离
        GeometryReader { geo in
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
                .blur(radius: max(Self.isSmall(image) ? 5 : 0, blurRadius))
        }
        .ignoresSafeArea()
    }
}

// MARK: - 全局容器（跟随全局 UI 样式）

struct SonicoveGlass<S: Shape>: View {
    @AppStorage("sonicove.uiStyle") private var uiStyleRaw = SonicoveUIStyle.liquid.rawValue
    @AppStorage("sonicove.disableLiquidGlass") private var disableLiquidGlass = false
    @AppStorage(SonicoveLiquidTint.enabledKey) private var liquidTintEnabled = false
    @AppStorage(SonicoveLiquidTint.hexKey) private var liquidTintHex = SonicoveLiquidTint.accentToken
    @AppStorage(SonicoveLiquidTint.opacityKey) private var liquidTintOpacityValue = SonicoveLiquidTint.defaultOpacity
    @Environment(\.sonicoveSettingsPerformanceMode) private var settingsPerformanceMode

    let shape: S
    var forceLiquid = false

    /// 液态容器着色：关闭时为 nil，不产生任何额外图层。
    private var liquidTintColor: Color? {
        SonicoveLiquidTint.resolvedColor(enabled: liquidTintEnabled, hex: liquidTintHex)
    }

    private var liquidTintOpacity: Double {
        SonicoveLiquidTint.clampedOpacity(liquidTintOpacityValue)
    }

    private var uiStyle: SonicoveUIStyle {
        uiStyleRaw == "outline" ? .clear : (SonicoveUIStyle(rawValue: uiStyleRaw) ?? .liquid)
    }

    private var isLiquid: Bool {
        !disableLiquidGlass && (forceLiquid || uiStyle == .liquid || uiStyle == .nativeClean)
    }

    @ViewBuilder
    private var regularBody: some View {
        Group {
            if disableLiquidGlass {
                // Disabling liquid glass must not fall back to a live blur.
                // A stable opaque fill is cheaper to composite while scrolling.
                shape
                    .fill(Color.sonicoveGlassFill.opacity(0.94))
            } else if isLiquid {
                if #available(iOS 26, *) {
                    GlassEffectContainer {
                        if #available(iOS 27, *) {
                            shape
                                .fill(.clear)
                                .glassEffect(.clear, in: shape)
                        } else if forceLiquid {
                            // Match the same transparent native glass used by the
                            // home cards. The sheet itself stays transparent, so
                            // wallpaper remains visible through the settings UI.
                            shape
                                .fill(.clear)
                                .glassEffect(.clear, in: shape)
                        } else {
                            shape
                                .fill(.clear)
                                .glassEffect(.clear, in: shape)
                        }
                    }
                } else {
                    shape
                        .fill(.ultraThinMaterial)
                }
            } else {
                switch uiStyle {
                case .clear, .liquid:
                    shape
                        .fill(.ultraThinMaterial)
                case .compact:
                    shape
                        .fill(Color.sonicoveGlassFill.opacity(0.74))
                case .nativeClean:
                    shape
                        .fill(Color.sonicoveGlassFill.opacity(0.62))
                }
            }
        }
        // iOS 26 的玻璃容器只负责绘制背景，不能拦截设置控件的触摸。
        .allowsHitTesting(false)
        // 液态容器着色：只叠一层低透明度纯色，不改变玻璃本身的采样与模糊。
        .overlay {
            if let liquidTintColor, !settingsPerformanceMode {
                shape
                    .fill(liquidTintColor)
                    .opacity(liquidTintOpacity)
                    .allowsHitTesting(false)
            }
        }
    }

    var body: some View {
        if settingsPerformanceMode {
            // Use an opaque system surface in settings. This preserves clear
            // control boundaries without a liquid or live-blur layer.
            shape
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
                .allowsHitTesting(false)
        } else {
            regularBody
        }
    }
}

/// 统一表面容器：Apple 简洁样式使用低存在感的平面底色，
/// 其他样式继续沿用原有的玻璃材质，避免页面局部出现不同质感。
struct SonicoveSurface<S: Shape>: View {
    @AppStorage("sonicove.uiStyle") private var uiStyleRaw = SonicoveUIStyle.liquid.rawValue

    let shape: S

    private var uiStyle: SonicoveUIStyle {
        uiStyleRaw == "outline" ? .clear : (SonicoveUIStyle(rawValue: uiStyleRaw) ?? .liquid)
    }

    var body: some View {
        SonicoveGlass(shape: shape)
    }
}

// MARK: - 通用卡片（跟随全局 UI 样式）

struct GlassCard<Content: View>: View {
    var cornerRadius: CGFloat = 24
    @AppStorage("sonicove.uiStyle") private var uiStyleRaw = SonicoveUIStyle.liquid.rawValue
    @AppStorage("sonicove.disableLiquidGlass") private var disableLiquidGlass = false
    @AppStorage(SonicoveLiquidTint.enabledKey) private var liquidTintEnabled = false
    @AppStorage(SonicoveLiquidTint.hexKey) private var liquidTintHex = SonicoveLiquidTint.accentToken
    @AppStorage(SonicoveLiquidTint.opacityKey) private var liquidTintOpacityValue = SonicoveLiquidTint.defaultOpacity
    @ViewBuilder var content: () -> Content

    private var liquidTintColor: Color? {
        SonicoveLiquidTint.resolvedColor(enabled: liquidTintEnabled, hex: liquidTintHex)
    }

    private var uiStyle: SonicoveUIStyle {
        uiStyleRaw == "outline" ? .clear : (SonicoveUIStyle(rawValue: uiStyleRaw) ?? .liquid)
    }

    private var isLiquid: Bool {
        !disableLiquidGlass && (uiStyle == .liquid || uiStyle == .nativeClean)
    }

    private var resolvedCornerRadius: CGFloat {
        if uiStyle == .compact { return min(cornerRadius, 16) }
        if uiStyle == .nativeClean { return min(cornerRadius, 18) }
        return cornerRadius
    }

    private var resolvedPadding: CGFloat {
        if uiStyle == .compact { return 12 }
        if uiStyle == .nativeClean { return 13 }
        return 16
    }

    var body: some View {
        baseBody
            .overlay {
                if let liquidTintColor {
                    RoundedRectangle(cornerRadius: resolvedCornerRadius, style: .continuous)
                        .fill(liquidTintColor)
                        .opacity(SonicoveLiquidTint.clampedOpacity(liquidTintOpacityValue))
                        .allowsHitTesting(false)
                }
            }
    }

    @ViewBuilder
    private var baseBody: some View {
        if isLiquid {
            if #available(iOS 26, *) {
                GlassEffectContainer {
                    content()
                        .padding(resolvedPadding)
                        .glassEffect(.clear, in: .rect(cornerRadius: resolvedCornerRadius))
                }
                .sonicoveCardShadow(radius: 9, y: 3)
            } else {
                content()
                    .padding(resolvedPadding)
                    .background(RoundedRectangle(cornerRadius: resolvedCornerRadius, style: .continuous).fill(.ultraThinMaterial))
                    .clipShape(RoundedRectangle(cornerRadius: resolvedCornerRadius, style: .continuous))
                    .sonicoveCardShadow(radius: 9, y: 3)
            }
        } else {
            content()
                .padding(resolvedPadding)
                .background {
                    RoundedRectangle(cornerRadius: resolvedCornerRadius, style: .continuous)
                        .fill(uiStyle == .compact ? Color.sonicoveGlassFill.opacity(0.72) : Color.clear)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: resolvedCornerRadius, style: .continuous))
                }
                .clipShape(RoundedRectangle(cornerRadius: resolvedCornerRadius, style: .continuous))
                .sonicoveCardShadow(radius: 9, y: 3)
        }
    }
}

/// 播放/暂停图标切换过渡：iOS 17+ 使用符号替换动画，低版本回退透明度过渡
struct SonicoveSymbolReplace: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 17, *) {
            content.contentTransition(.symbolEffect(.replace))
        } else if #available(iOS 16, *) {
            content.contentTransition(.opacity)
        } else {
            content
        }
    }
}

/// 播放/暂停 morph 图标：三角播放态与双竖线暂停态共享一个固定画布，避免按钮尺寸跳动。
struct PlayPauseMorphIcon: View {
    let isPlaying: Bool
    var size: CGFloat = 22

    private var progress: CGFloat { isPlaying ? 1 : 0 }

    var body: some View {
        ZStack {
            Image(systemName: "play.fill")
                .font(.system(size: size, weight: .semibold))
                .opacity(1 - progress)
                .scaleEffect(1 - progress * 0.18)
                .offset(x: progress * 5)
            HStack(spacing: max(3, size * 0.18)) {
                RoundedRectangle(cornerRadius: max(1.5, size * 0.08), style: .continuous)
                    .frame(width: max(4, size * 0.24), height: size * 0.86)
                RoundedRectangle(cornerRadius: max(1.5, size * 0.08), style: .continuous)
                    .frame(width: max(4, size * 0.24), height: size * 0.86)
            }
            .opacity(progress)
            .scaleEffect(0.82 + progress * 0.18)
            .offset(x: (1 - progress) * -5)
        }
        .frame(width: size + 6, height: size + 6)
        .animation(.spring(response: 0.28, dampingFraction: 0.78), value: isPlaying)
    }
}


// MARK: - iOS 15 兼容包装（低版本自动降级）

/// iOS 16+ 使用 NavigationStack，iOS 15 回退 NavigationView（堆栈样式）
struct SonicoveNavigationStack<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(iOS 16, *) {
            NavigationStack {
                content()
                    .background(SonicoveNavigationSurfaceClearer())
            }
        } else {
            NavigationView {
                content()
                    .background(SonicoveNavigationSurfaceClearer())
            }
            .navigationViewStyle(.stack)
        }
    }
}

/// 带可编程路径的导航堆栈，用于从卡片点击进入统一的详情页。
struct SonicoveNavigationStackWithPath<Route: Hashable, Content: View>: View {
    @Binding var path: [Route]
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(iOS 16, *) {
            NavigationStack(path: $path) {
                content()
                    .background(SonicoveNavigationSurfaceClearer())
            }
        } else {
            NavigationView {
                content()
                    .background(SonicoveNavigationSurfaceClearer())
            }
            .navigationViewStyle(.stack)
        }
    }
}

/// SwiftUI 的 NavigationStack 会在透明内容后方保留系统默认底色。
/// 将导航容器和承载控制器设为透明后，iPad 横屏页面才能透出根层唯一的主页壁纸。
private struct SonicoveNavigationSurfaceClearer: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        controller.view.backgroundColor = .clear
        controller.view.isUserInteractionEnabled = false
        return controller
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        DispatchQueue.main.async {
            var current: UIViewController? = uiViewController
            while let controller = current {
                controller.view.backgroundColor = .clear
                if let navigationController = controller as? UINavigationController {
                    navigationController.view.backgroundColor = .clear
                    navigationController.topViewController?.view.backgroundColor = .clear
                    break
                }
                current = controller.parent
            }
        }
    }
}

extension View {
    /// iOS 16+ 的类型化导航目的地，低版本保持原有页面结构。
    @ViewBuilder
    func sonicoveNavigationDestination<Route: Hashable, Destination: View>(
        for route: Route.Type,
        @ViewBuilder destination: @escaping (Route) -> Destination
    ) -> some View {
        if #available(iOS 16, *) {
            navigationDestination(for: route, destination: destination)
        } else {
            self
        }
    }
}

/// 弹窗尺寸（自定义枚举，避免在低版本引用 iOS 16 类型）
enum SonicoveDetent {
    case medium
    case large
    case fraction(CGFloat)
    case height(CGFloat)
}

/// 弹窗尺寸与拖拽指示条：iOS 16+ 生效，低版本全屏展示
struct SonicoveSheetModifier: ViewModifier {
    let detents: [SonicoveDetent]
    var dragIndicator: Bool?

    @available(iOS 16, *)
    private static func makeDetents(_ detents: [SonicoveDetent]) -> Set<PresentationDetent> {
        var result: Set<PresentationDetent> = []
        for detent in detents {
            switch detent {
            case .medium: result.insert(.medium)
            case .large: result.insert(.large)
            case .fraction(let f): result.insert(.fraction(f))
            case .height(let h): result.insert(.height(h))
            }
        }
        return result
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 16, *) {
            if let dragIndicator {
                content
                    .presentationDetents(Self.makeDetents(detents))
                    .presentationDragIndicator(dragIndicator ? .visible : .hidden)
            } else {
                content
                    .presentationDetents(Self.makeDetents(detents))
            }
        } else {
            content
        }
    }
}

extension View {
    /// 主页在 iOS 26+ 使用透明导航栏，让壁纸和内容可延伸到顶部安全区域。
    @ViewBuilder
    func sonicoveHomeNavigationBarTransparent() -> some View {
        if #available(iOS 26, *) {
            self.toolbarBackground(.hidden, for: .navigationBar)
        } else {
            self
        }
    }

    /// iOS 16+ 隐藏滚动条，低版本保持默认
    @ViewBuilder
    func sonicoveScrollIndicatorsHidden() -> some View {
        if #available(iOS 16, *) { self.scrollIndicators(.hidden) } else { self }
    }

    /// iOS 16+ 滚动时收起键盘，低版本保持默认
    @ViewBuilder
    func sonicoveScrollDismissesKeyboard() -> some View {
        if #available(iOS 16, *) { self.scrollDismissesKeyboard(.interactively) } else { self }
    }

    /// iOS 16+ 隐藏滚动内容默认背景，低版本保持默认
    @ViewBuilder
    func sonicoveScrollContentBackgroundHidden() -> some View {
        if #available(iOS 16, *) { self.scrollContentBackground(.hidden) } else { self }
    }

    /// 在歌单、排行榜等详情页底部保留可用的迷你播放器。
    func sonicoveDetailMiniPlayer() -> some View {
        modifier(SonicoveDetailMiniPlayerModifier())
    }
}

private struct SonicoveDetailMiniPlayerModifier: ViewModifier {
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var player: PlayerManager
    @EnvironmentObject private var theme: ThemeStore
    @ObservedObject private var favorites = FavoritesStore.shared
    @State private var showPlayer = false

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if player.currentSong != nil {
                    MiniPlayerView(
                        showPlayer: $showPlayer,
                        presentation: .dock
                    )
                    .environmentObject(player.clock)
                    .environmentObject(theme)
                    .environmentObject(favorites)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .fullScreenCover(isPresented: $showPlayer) {
                // 详情页使用与主页相同的播放页容器，确保顶部下拉手势可以关闭播放器。
                SonicoveNowPlayingPresentation(
                    isPresented: $showPlayer,
                    usesSystemInteractiveDismissal: false
                ) {
                    PlayerView(isPresented: $showPlayer)
                        .environmentObject(auth)
                        .environmentObject(player)
                        .environmentObject(player.clock)
                        .environmentObject(theme)
                        .environmentObject(favorites)
                }
            }
    }
}

// MARK: - 封面图

/// 固定尺寸的扫光骨架，占位期间不改变父布局尺寸。
struct SonicoveShimmerSkeleton: View {
    var cornerRadius: CGFloat = 12
    var baseOpacity: Double = 0.12

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let bandWidth = max(width * 0.6, 1)
            let baseColor = colorScheme == .dark ? Color.white : Color.black
            let highlightColor = colorScheme == .dark ? Color.white : Color.white

            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(baseColor.opacity(max(baseOpacity, 0.14)))
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(baseColor.opacity(0.10), lineWidth: 0.6)
                    }

                if reduceMotion {
                    Color.clear
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                        let phase = context.date.timeIntervalSinceReferenceDate
                            .truncatingRemainder(dividingBy: 1.5) / 1.5

                        LinearGradient(
                            colors: [
                                .clear,
                                highlightColor.opacity(0.22),
                                baseColor.opacity(0.08),
                                .clear
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: bandWidth, height: height)
                        .offset(x: (width * 1.6) * phase - bandWidth)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }
}

struct CoverImage: View {
    let url: URL?
    var song: Song? = nil
    var size: CGFloat
    var aspectRatio: CGFloat = 1
    var cornerRadius: CGFloat = 12
    /// 封面未加载时的提示文字（播放器大封面用：等待开始播放）；nil 显示中性图标
    var emptyHint: String? = nil
    var playsCoverVideoAudio = false

    @StateObject private var imageLoader = SonicoveCoverImageLoader()
    @ObservedObject private var customCovers = CustomSongCoverStore.shared

    // 布局尺寸完全由外层固定容器决定；AsyncImage 只放在 overlay 中渲染，
    // 图片加载完成与否都不会改变任何布局尺寸（根治"封面加载后错乱"）。
    var body: some View {
        let resolvedURL = customCovers.url(for: song) ?? customCovers.resolvedURL(for: url)
        let usesCustomMediaRenderer = customCovers.isStoredCover(resolvedURL)
        // Do not synchronously decode disk cache entries from body. A scroll can
        // create many CoverImage values in one frame, so body only reads the
        // loader's in-memory result while disk rehydration runs off the main thread.
        let cachedImage = imageLoader.image(for: resolvedURL)
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.sonicoveGlassFill)
            .frame(width: size * max(aspectRatio, 0.1), height: size)
            .overlay {
                Group {
                    if let resolvedURL, usesCustomMediaRenderer {
                        CustomCoverMediaView(
                            url: resolvedURL,
                            isMuted: !playsCoverVideoAudio || !customCovers.videoAudioEnabled(for: resolvedURL)
                        )
                    } else if let image = cachedImage {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .transition(.opacity.animation(.easeIn(duration: 0.22)))
                    } else if url == nil || imageLoader.didFail {
                        placeholderIcon
                    } else {
                        SonicoveShimmerSkeleton(cornerRadius: cornerRadius)
                    }
                }
                .frame(width: size * max(aspectRatio, 0.1), height: size)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .onAppear {
                if !usesCustomMediaRenderer { imageLoader.load(url: resolvedURL) }
            }
            .onChange(of: url) { nextURL in
                let resolvedURL = customCovers.url(for: song) ?? customCovers.resolvedURL(for: nextURL)
                if !customCovers.isStoredCover(resolvedURL) {
                    imageLoader.load(url: resolvedURL)
                }
            }
            .onChange(of: song?.identityKey) { _ in
                let resolvedURL = customCovers.url(for: song) ?? customCovers.resolvedURL(for: url)
                if !customCovers.isStoredCover(resolvedURL) {
                    imageLoader.load(url: resolvedURL)
                }
            }
    }

    private var placeholderIcon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.sonicoveGlassFill)
            if let emptyHint {
                Text(emptyHint)
                    .font(SonicoveFont.appFont(max(11, min(size * 0.09, 15)), .medium))
                    .foregroundStyle(Color.sonicoveComment)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, 8)
            } else {
                // 中性等待图标（不再使用音乐音符）
                Image(systemName: "waveform")
                    .font(.system(size: size * 0.28, weight: .medium))
                    .foregroundStyle(Color.sonicoveComment)
            }
        }
            .frame(width: size * max(aspectRatio, 0.1), height: size)
    }
}

/// 所有歌曲封面共用的内存与 URLCache 缓存，避免详情页每次进入都重新下载封面。
/// 封面图片共享缓存：内存缓存负责当前页面快速显示，URLCache 负责跨页面和重启后的磁盘缓存。
/// 预加载器与 CoverImage 使用同一个 URLSession，避免启动时预加载的图片无法被页面复用。
final class SonicoveCoverImageStore {
    static let memoryCache = NSCache<NSURL, UIImage>()
    private static let diskCacheLimit = 300 * 1024 * 1024
    private static let diskQueue = DispatchQueue(label: "com.sonicove.music.cover-image-cache", qos: .utility)
    private static let diskCacheDirectory: URL = {
        let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let directory = root.appendingPathComponent("SonicoveCoverImageFiles", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.urlCache = URLCache(
            memoryCapacity: 50 * 1024 * 1024,
            diskCapacity: 200 * 1024 * 1024,
            diskPath: "SonicoveCoverImageCache"
        )
        return URLSession(configuration: configuration)
    }()

    /// Read decoded memory or disk-backed URLCache data synchronously.
    /// CoverImage uses this during its first body evaluation to avoid a
    /// skeleton flash when the cover was already cached.
    static func cachedImage(for url: URL?) -> UIImage? {
        guard let url else { return nil }
        if url.isFileURL {
            return CustomCoverMedia.previewImage(at: url)
        }
        if let image = memoryCache.object(forKey: url as NSURL) {
            return image
        }
        let fileURL = diskFileURL(for: url)
        if let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe),
           let image = UIImage(data: data) {
            memoryCache.setObject(image, forKey: url as NSURL)
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: fileURL.path)
            return image
        }
        var request = URLRequest(url: url)
        request.cachePolicy = .returnCacheDataElseLoad
        guard let response = session.configuration.urlCache?.cachedResponse(for: request),
              let image = UIImage(data: response.data) else { return nil }
        persist(data: response.data, for: url)
        memoryCache.setObject(image, forKey: url as NSURL)
        return image
    }

    /// Rehydrate persisted covers away from SwiftUI's rendering path. The
    /// completion always returns on the main queue so callers can update view state.
    static func loadCachedImage(for url: URL, completion: @escaping (UIImage?) -> Void) {
        if url.isFileURL {
            DispatchQueue.main.async {
                completion(CustomCoverMedia.previewImage(at: url))
            }
            return
        }
        if let image = memoryCache.object(forKey: url as NSURL) {
            DispatchQueue.main.async { completion(image) }
            return
        }

        let fileURL = diskFileURL(for: url)
        diskQueue.async {
            let image: UIImage?
            if let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe),
               let cachedImage = UIImage(data: data) {
                memoryCache.setObject(cachedImage, forKey: url as NSURL)
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: fileURL.path)
                image = cachedImage
            } else {
                var request = URLRequest(url: url)
                request.cachePolicy = .returnCacheDataElseLoad
                if let response = session.configuration.urlCache?.cachedResponse(for: request),
                   let cachedImage = UIImage(data: response.data) {
                    memoryCache.setObject(cachedImage, forKey: url as NSURL)
                    persist(data: response.data, for: url)
                    image = cachedImage
                } else {
                    image = nil
                }
            }
            DispatchQueue.main.async { completion(image) }
        }
    }

    static func clearCache(completion: @escaping (Bool) -> Void) {
        memoryCache.removeAllObjects()
        session.configuration.urlCache?.removeAllCachedResponses()
        let directory = diskCacheDirectory
        diskQueue.async {
            do {
                if FileManager.default.fileExists(atPath: directory.path) {
                    try FileManager.default.removeItem(at: directory)
                }
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                DispatchQueue.main.async { completion(true) }
            } catch {
                DispatchQueue.main.async { completion(false) }
            }
        }
    }

    /// 分批下载封面，避免首次启动时同时创建大量网络任务。
    static func prefetch(urls: Set<URL>) async {
        let uniqueURLs = Array(urls)
        guard !uniqueURLs.isEmpty else { return }

        let batchSize = 6
        for start in stride(from: 0, to: uniqueURLs.count, by: batchSize) {
            if Task.isCancelled { return }
            let end = min(start + batchSize, uniqueURLs.count)
            let batch = Array(uniqueURLs[start..<end])
            await withTaskGroup(of: Void.self) { group in
                for url in batch {
                    group.addTask {
                        await prefetch(url: url)
                    }
                }
            }
        }
    }

    private static func prefetch(url: URL) async {
        if memoryCache.object(forKey: url as NSURL) != nil { return }
        do {
            var request = URLRequest(url: url)
            request.cachePolicy = .returnCacheDataElseLoad
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  200..<300 ~= http.statusCode,
                  !data.isEmpty else { return }
            // 显式写入磁盘缓存，兼容部分封面服务器没有返回可缓存响应头的情况。
            session.configuration.urlCache?.storeCachedResponse(
                CachedURLResponse(response: response, data: data),
                for: request
            )
            persist(data: data, for: url)
        } catch {
            // 预加载失败不影响页面显示，进入页面后 CoverImage 仍会按需重试。
        }
    }

    static func persist(data: Data, for url: URL) {
        guard !data.isEmpty else { return }
        let destination = diskFileURL(for: url)
        diskQueue.async {
            do {
                try FileManager.default.createDirectory(at: diskCacheDirectory, withIntermediateDirectories: true)
                try data.write(to: destination, options: .atomic)
                trimDiskCacheIfNeeded()
            } catch {
                // Disk caching is opportunistic; rendering falls back to URLCache or the network.
            }
        }
    }

    private static func diskFileURL(for url: URL) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        let filename = digest.map { String(format: "%02x", $0) }.joined()
        return diskCacheDirectory.appendingPathComponent(filename).appendingPathExtension("cover")
    }

    private static func trimDiskCacheIfNeeded() {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: diskCacheDirectory,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else { return }
        var entries = files.compactMap { url -> (URL, Int, Date)? in
            guard let values = try? url.resourceValues(forKeys: keys) else { return nil }
            return (url, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }
        var total = entries.reduce(0) { $0 + $1.1 }
        guard total > diskCacheLimit else { return }
        entries.sort { $0.2 < $1.2 }
        for entry in entries where total > diskCacheLimit {
            try? FileManager.default.removeItem(at: entry.0)
            total -= entry.1
        }
    }
}

@MainActor
private final class SonicoveCoverImageLoader: ObservableObject {

    @Published private(set) var image: UIImage?
    @Published private(set) var didFail = false
    private var task: Task<Void, Never>?
    private var loadedURL: URL?

    /// SwiftUI may keep this StateObject alive while a row changes songs. Never
    /// render the previous request's bitmap during that handoff.
    func image(for url: URL?) -> UIImage? {
        loadedURL == url ? image : nil
    }

    func load(url: URL?) {
        task?.cancel()
        didFail = false
        loadedURL = url
        guard let url else {
            image = nil
            return
        }
        image = nil
        SonicoveCoverImageStore.loadCachedImage(for: url) { [weak self] cachedImage in
            guard let self, self.loadedURL == url else { return }
            if let cachedImage {
                self.image = cachedImage
                return
            }
            if url.isFileURL {
                self.didFail = true
                return
            }
            self.task = Task { [weak self] in
                do {
                    var request = URLRequest(url: url)
                    request.cachePolicy = .returnCacheDataElseLoad
                    let (data, response) = try await SonicoveCoverImageStore.session.data(for: request)
                    guard !Task.isCancelled, let self, self.loadedURL == url else { return }
                    guard let http = response as? HTTPURLResponse,
                          200..<300 ~= http.statusCode,
                          let image = UIImage(data: data) else {
                        self.didFail = true
                        return
                    }
                    SonicoveCoverImageStore.session.configuration.urlCache?.storeCachedResponse(
                        CachedURLResponse(response: response, data: data),
                        for: request
                    )
                    SonicoveCoverImageStore.persist(data: data, for: url)
                    SonicoveCoverImageStore.memoryCache.setObject(image, forKey: url as NSURL)
                    self.image = image
                } catch {
                    guard !Task.isCancelled, let self, self.loadedURL == url else { return }
                    self.didFail = true
                }
            }
        }
    }

    deinit { task?.cancel() }
}

// MARK: - 会员标识小标（SVIP 金色 / VIP 红色）

struct VIPBadgeView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(SonicoveFont.appFont(9, .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(text == "SVIP" ? Color(red: 0.85, green: 0.62, blue: 0.18) : Color(red: 0.93, green: 0.25, blue: 0.22)))
    }
}

// MARK: - 玻璃图标按钮（清透 + 按压动效）

struct GlassIconButton: View {
    @EnvironmentObject private var theme: ThemeStore
    @AppStorage("sonicove.uiStyle") private var uiStyleRaw = SonicoveUIStyle.liquid.rawValue
    let systemName: String
    var size: CGFloat = 44
    var active = false
    var forceLiquid = false
    let action: () -> Void

    private var isNativeClean: Bool {
        SonicoveUIStyle(rawValue: uiStyleRaw) == .nativeClean
    }

    var body: some View {
        let _ = theme.accent
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * (isNativeClean ? 0.42 : 0.38), weight: .semibold))
                .foregroundStyle(active ? Color.sonicoveAmber : (isNativeClean ? Color.primary : Color.sonicoveLabel))
                .frame(width: size, height: size)
                .background {
                    if isNativeClean && !forceLiquid {
                        Circle().fill(active ? Color.sonicoveAmber.opacity(0.12) : .clear)
                    } else {
                        SonicoveGlass(shape: Circle())
                    }
                }
                .clipShape(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(GlassPressButtonStyle())
    }
}

// MARK: - 玻璃按钮（清透 + 按压动效）

struct GlassButton: View {
    @EnvironmentObject private var theme: ThemeStore
    @AppStorage("sonicove.uiStyle") private var uiStyleRaw = SonicoveUIStyle.liquid.rawValue
    let title: String
    var systemName: String?
    var prominent = false
    var forceLiquid = false
    let action: () -> Void

    private var isNativeClean: Bool {
        SonicoveUIStyle(rawValue: uiStyleRaw) == .nativeClean
    }

    var body: some View {
        let _ = theme.accent
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemName {
                    Image(systemName: systemName)
                }
                Text(LocalizedStringKey(title))
            }
            .font(SonicoveFont.appFont(15, .semibold))
            .foregroundStyle(prominent ? Color.white : Color.sonicoveLabel)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background {
                if prominent {
                    ZStack {
                        SonicoveGlass(shape: Capsule(), forceLiquid: true)
                        Capsule().fill(Color.sonicoveAmber.opacity(0.78))
                    }
                } else if forceLiquid {
                    SonicoveGlass(shape: Capsule(), forceLiquid: true)
                } else if isNativeClean {
                    Capsule().fill(Color.primary.opacity(0.055))
                } else {
                    Capsule().fill(.thinMaterial)
                }
            }
            .overlay {
                if isNativeClean && !prominent && !forceLiquid {
                    Capsule().strokeBorder(Color.primary.opacity(0.075), lineWidth: 0.7)
                }
            }
            .clipShape(Capsule())
        }
        .buttonStyle(GlassPressButtonStyle())
    }
}

// MARK: - 区块标题

struct SectionHeader: View {
    @AppStorage("sonicove.uiStyle") private var uiStyleRaw = SonicoveUIStyle.liquid.rawValue
    let title: String
    var trailing: String?
    var titleColor: Color = Color.sonicoveLabel
    var trailingColor: Color = Color.sonicoveComment
    var onTrailingTap: (() -> Void)?

    private var isNativeClean: Bool {
        SonicoveUIStyle(rawValue: uiStyleRaw) == .nativeClean
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(LocalizedStringKey(title))
                .font(SonicoveFont.appFont(isNativeClean ? 26 : 21, .bold))
                .foregroundStyle(titleColor)
            Spacer()
            if let trailing {
                Button {
                    onTrailingTap?()
                } label: {
                    HStack(spacing: 3) {
                        Text(LocalizedStringKey(trailing))
                            .font(SonicoveFont.appFont(13, .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(trailingColor)
                }
                .buttonStyle(GlassPressButtonStyle(scale: 0.9))
            }
        }
    }
}

// MARK: - 空态 / 错误 / 加载

struct EmptyStateView: View {
    let icon: String
    let text: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(Color.sonicoveComment)
            Text(LocalizedStringKey(text))
                .font(SonicoveFont.appFont(14))
                .foregroundStyle(Color.sonicoveComment)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

struct ErrorStateView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Color.sonicoveComment)
            Text(message)
                .font(SonicoveFont.appFont(14))
                .foregroundStyle(Color.sonicoveComment)
                .multilineTextAlignment(.center)
            GlassButton(title: "重试", systemName: "arrow.clockwise", action: retry)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}

struct LoadingStateView: View {
    @EnvironmentObject private var theme: ThemeStore

    var body: some View {
        let _ = theme.accent
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 12) {
                SonicoveShimmerSkeleton(cornerRadius: 8)
                    .frame(width: 128, height: 22)
                Spacer(minLength: 0)
                SonicoveShimmerSkeleton(cornerRadius: 8)
                    .frame(width: 72, height: 22)
            }

            HStack(spacing: 14) {
                ForEach(0..<3, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 8) {
                        SonicoveShimmerSkeleton(cornerRadius: 14)
                            .aspectRatio(1, contentMode: .fit)
                            .frame(maxWidth: .infinity)
                        SonicoveShimmerSkeleton(cornerRadius: 5)
                            .frame(height: 12)
                            .frame(maxWidth: index == 2 ? 74 : 116, alignment: .leading)
                    }
                }
            }

            ForEach(0..<3, id: \.self) { index in
                HStack(spacing: 12) {
                    SonicoveShimmerSkeleton(cornerRadius: 10)
                        .frame(width: 54, height: 54)
                    VStack(alignment: .leading, spacing: 8) {
                        SonicoveShimmerSkeleton(cornerRadius: 5)
                            .frame(height: 12)
                            .frame(maxWidth: index == 1 ? 170 : 230, alignment: .leading)
                        SonicoveShimmerSkeleton(cornerRadius: 5)
                            .frame(width: 112, height: 10)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 28)
    }
}

struct SonicoveSongRowsLoadingState: View {
    var rowCount = 8
    var coverSize: CGFloat = 46
    var showsRank = false
    var horizontalPadding: CGFloat = 20

    var body: some View {
        LazyVStack(spacing: 8) {
            ForEach(0..<rowCount, id: \.self) { index in
                HStack(spacing: 12) {
                    if showsRank {
                        SonicoveShimmerSkeleton(cornerRadius: 5)
                            .frame(width: 24, height: 18)
                    }
                    SonicoveShimmerSkeleton(cornerRadius: coverSize / 5)
                        .frame(width: coverSize, height: coverSize)
                    VStack(alignment: .leading, spacing: 8) {
                        SonicoveShimmerSkeleton(cornerRadius: 5)
                            .frame(height: 13)
                            .frame(maxWidth: index.isMultiple(of: 3) ? 210 : 150, alignment: .leading)
                        SonicoveShimmerSkeleton(cornerRadius: 5)
                            .frame(width: index.isMultiple(of: 2) ? 128 : 86, height: 10)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background {
                    SonicoveSurface(shape: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
        .padding(.horizontal, horizontalPadding)
    }
}

struct SonicoveDetailSongsLoadingState: View {
    var coverSize: CGFloat = 92
    var rowCount = 9
    var showsRank = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    SonicoveShimmerSkeleton(cornerRadius: 16)
                        .frame(width: coverSize, height: coverSize)
                    VStack(alignment: .leading, spacing: 9) {
                        SonicoveShimmerSkeleton(cornerRadius: 6)
                            .frame(height: 18)
                            .frame(maxWidth: 220, alignment: .leading)
                        SonicoveShimmerSkeleton(cornerRadius: 5)
                            .frame(width: 130, height: 12)
                        SonicoveShimmerSkeleton(cornerRadius: 5)
                            .frame(width: 84, height: 11)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .background {
                    SonicoveSurface(shape: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                .padding(.horizontal, 16)

                HStack(spacing: 12) {
                    SonicoveShimmerSkeleton(cornerRadius: 16)
                        .frame(height: 42)
                    SonicoveShimmerSkeleton(cornerRadius: 16)
                        .frame(height: 42)
                }
                .padding(.horizontal, 16)

                SonicoveSongRowsLoadingState(rowCount: rowCount, coverSize: 46, showsRank: showsRank, horizontalPadding: 16)
            }
            .padding(.top, 8)
            .padding(.bottom, 170)
        }
        .sonicoveScrollIndicatorsHidden()
    }
}

// MARK: - 二维码

struct QRCodeView: View {
    let text: String
    var size: CGFloat = 220

    var body: some View {
        if let image = Self.generateQR(from: text) {
            Image(uiImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            EmptyView()
        }
    }

    private static func generateQR(from text: String) -> UIImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

// MARK: - 当前播放指示（均衡器动效）

struct NowPlayingIndicator: View {
    @EnvironmentObject private var theme: ThemeStore
    @State private var animating = false

    var body: some View {
        let _ = theme.accent
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<3, id: \.self) { index in
                Capsule()
                    .fill(Color.sonicoveAmber)
                    .frame(width: 3, height: animating ? 14 : 5)
                    .animation(
                        .easeInOut(duration: 0.35)
                            .repeatForever(autoreverses: true)
                            .delay(Double(index) * 0.12),
                        value: animating
                    )
            }
        }
        .frame(height: 16)
        .onAppear { animating = true }
        .onDisappear { animating = false }
    }
}

// MARK: - 播放进度线（迷你播放器用）

struct ProgressLine: View {
    @EnvironmentObject private var theme: ThemeStore
    let progress: Double
    let duration: Double

    private var ratio: Double {
        guard duration > 0.001 else { return 0 }
        return min(max(progress / duration, 0), 1)
    }

    var body: some View {
        let _ = theme.accent
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.sonicoveComment.opacity(0.25))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [Color.sonicoveAmber, Color.sonicoveAmber.opacity(0.5)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(geo.size.width * ratio, 6))
                    .shadow(color: Color.sonicoveAmber.opacity(0.5), radius: 3, y: 1)
                    .overlay(alignment: .trailing) {
                        ZStack {
                            // 柔圆光晕（替代生硬方边阴影）
                            Circle()
                                .fill(Color.sonicoveAmber.opacity(0.45))
                                .blur(radius: 4)
                                .frame(width: 14, height: 14)
                            Circle()
                                .fill(Color.sonicoveAmber)
                                .frame(width: 5, height: 5)
                                .shadow(color: Color.sonicoveAmber.opacity(0.8), radius: 2)
                        }
                    }
            }
        }
    }
}
// MARK: - 板块进入动画（首页错落渐入，纯视觉不影响布局）

struct SectionEntrance: ViewModifier {
    @State private var appeared = false
    var delay: Double = 0

    func body(content: Content) -> some View {
        content
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 14)
            .onAppear {
                withAnimation(.easeOut(duration: 0.5).delay(delay)) {
                    appeared = true
                }
            }
    }
}

extension View {
    /// 页面内板块错落渐入：opacity + 轻微上移，不影响布局
    func sectionEntrance(delay: Double = 0) -> some View {
        modifier(SectionEntrance(delay: delay))
    }
}

// MARK: - 全局轻提示（Toast，收藏/歌单等操作反馈用）

@MainActor
final class ToastCenter: ObservableObject {
    static let shared = ToastCenter()

    @Published var message: String?
    private var dismissTask: Task<Void, Never>?

    private init() {}

    func show(_ text: String, duration: Double = 2.2) {
        dismissTask?.cancel()
        message = text
        dismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.message = nil
        }
    }
}

struct ToastView: View {
    @ObservedObject var center: ToastCenter
    @EnvironmentObject private var theme: ThemeStore

    var body: some View {
        let _ = theme.accent
        Text(center.message ?? "")
            .font(SonicoveFont.appFont(14, .medium))
            .foregroundStyle(Color.sonicoveLabel)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay {
                        Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
                    }
            }
            .clipShape(Capsule())
            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
            .padding(.horizontal, 30)
            .padding(.bottom, 92)
            .opacity(center.message == nil ? 0 : 1)
            .offset(y: center.message == nil ? 16 : 0)
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: center.message)
            .allowsHitTesting(false)
    }
}

// MARK: - 平台圆形图标

/// 圆形品牌图标：玻璃圆底 + 平台图标，尺寸与右上角用户头像一致（38pt + 4pt 内边距）。
/// 没有内置品牌图的平台（酷我 / 咪咕）用平台主色圆底 + 白色符号。
struct SonicovePlatformBadge: View {
    let provider: SearchProvider
    /// 图标内容尺寸：与右上角用户头像一致（38pt）
    var iconSize: CGFloat = 38
    /// true 时用玻璃圆底（主页 / 歌单页顶部），false 时不加底
    var showsGlass: Bool = true
    /// 汽水音乐不在 SearchProvider 体系内，单独用品牌渐变 + 气泡图标
    var isQishui: Bool = false

    var body: some View {
        ZStack {
            if isQishui {
                Circle()
                    .fill(LinearGradient(
                        colors: [Color(red: 0.35, green: 0.42, blue: 1.00),
                                 Color(red: 0.69, green: 0.30, blue: 1.00)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing))
                    .frame(width: iconSize + 2, height: iconSize + 2)
                Image(systemName: "drop.fill")
                    .font(.system(size: iconSize * 0.5, weight: .semibold))
                    .foregroundStyle(Color.white)
            } else if let imageName = provider.brandImageName {
                Image(imageName)
                    .resizable()
                    .scaledToFill()
                    .frame(width: iconSize, height: iconSize)
                    .clipShape(Circle())
            } else {
                Circle()
                    .fill(provider.tint)
                    .frame(width: iconSize + 2, height: iconSize + 2)
                Image(systemName: provider.icon)
                    .font(.system(size: iconSize * 0.55, weight: .semibold))
                    .foregroundStyle(Color.white)
            }
        }
        .frame(width: 38, height: 38)
        .overlay {
            if showsGlass {
                Circle()
                    .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8)
                    .allowsHitTesting(false)
            }
        }
        .padding(showsGlass ? 4 : 0)
        .background {
            if showsGlass {
                SonicoveGlass(shape: Circle(), forceLiquid: true)
            }
        }
        .clipShape(Circle())
    }
}

// MARK: - 平台切换浮层

/// 平台切换浮层：整块玻璃面板 + 平台列表，当前平台右侧打勾。
/// 交互与参考实现一致：点平台按钮展开，点空白处或选择后收起。
struct SonicovePlatformMenu: View {
    let providers: [SearchProvider]
    let current: SearchProvider
    var onSelect: (SearchProvider) -> Void
    var onDismiss: () -> Void
    /// 额外入口：汽水音乐不在 SearchProvider 体系内，选中后进入专属主页。
    var extraTitle: String? = nil
    var extraIsSelected: Bool = false
    var extraAction: (() -> Void)? = nil

    private let panelWidth: CGFloat = 208

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(providers) { provider in
                row(provider)
            }
            if let extraTitle = extraTitle, let extraAction = extraAction {
                extraRow(title: extraTitle, action: extraAction)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .frame(width: panelWidth, alignment: .leading)
        .background {
            SonicoveGlass(shape: RoundedRectangle(cornerRadius: 26, style: .continuous), forceLiquid: true)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .sonicoveCardShadow(radius: 16, y: 8)
        .transition(.opacity.combined(with: .scale(scale: 0.88, anchor: .topLeading)))
    }

    private func row(_ provider: SearchProvider) -> some View {
        let isCurrent = provider == current
        return Button {
            SonicoveHaptics.select()
            onSelect(provider)
            onDismiss()
        } label: {
            HStack(spacing: 12) {
                providerMark(provider)
                    .frame(width: 22, alignment: .center)
                Text(LocalizedStringKey(provider.rawValue))
                    .font(SonicoveFont.appFont(16))
                    .foregroundStyle(Color.sonicoveLabel)
                Spacer(minLength: 12)
                if isCurrent {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.sonicoveAmber)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 汽水音乐：图标用品牌渐变，选中态与普通平台一致。
    private func extraRow(title: String, action: @escaping () -> Void) -> some View {
        Button {
            SonicoveHaptics.select()
            action()
            onDismiss()
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(LinearGradient(
                            colors: [Color(red: 0.35, green: 0.42, blue: 1.00),
                                     Color(red: 0.69, green: 0.30, blue: 1.00)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing))
                        .frame(width: 20, height: 20)
                    Image(systemName: "drop.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 22, alignment: .center)

                Text(title)
                    .font(SonicoveFont.appFont(16))
                    .foregroundStyle(Color.sonicoveLabel)
                Spacer(minLength: 12)
                if extraIsSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.sonicoveAmber)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func providerMark(_ provider: SearchProvider) -> some View {
        if let imageName = provider.brandImageName {
            Image(imageName)
                .resizable()
                .scaledToFill()
                .frame(width: 20, height: 20)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        } else {
            Image(systemName: provider.icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.sonicoveAmber)
                .frame(width: 18, height: 18)
        }
    }
}

// MARK: - 返回圆钮（沉浸式详情页用）

struct BackCircleButton: View {
    enum Style {
        /// 普通页面：跟随主题文字色
        case normal
        /// 压在封面 / 模糊背景上：白字 + 半透明底
        case onCover
    }

    @Environment(\.dismiss) private var dismiss
    var style: Style = .normal

    var body: some View {
        Button {
            SonicoveHaptics.tap()
            dismiss()
        } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(style == .onCover ? Color.white : Color.sonicoveLabel)
                .frame(width: 42, height: 42)
                .background {
                    if style == .onCover {
                        Circle().fill(Color.white.opacity(0.16))
                    } else {
                        SonicoveGlass(shape: Circle(), forceLiquid: true)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.94))
        .accessibilityLabel("返回")
    }
}

// MARK: - 歌曲列表工具条（搜索框 + 收藏星标，参考视频成品）

struct SongListToolbar: View {
    @Binding var searchText: String
    var prompt: String
    var isBookmarked: Bool
    var onBookmark: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.sonicoveComment)
                TextField(LocalizedStringKey(prompt), text: $searchText)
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
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                SonicoveHaptics.tap()
                onBookmark()
            } label: {
                Image(systemName: isBookmarked ? "star.fill" : "star")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(isBookmarked ? Color.sonicoveAmber : Color.sonicoveComment)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isBookmarked ? "取消收藏" : "收藏")
        }
        .padding(.vertical, 4)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.sonicoveLabel.opacity(0.10))
                .frame(height: 0.8)
        }
    }
}

// MARK: - 沉浸式歌单 / 榜单页（所有能打开的歌单统一成这一套）

/// 大封面 + 居中标题 + 三圆钮（随机 / 播放 / 收藏）+ 简介 + 搜索与收藏工具条 + 批量下载 + 曲目列表。
/// 榜榜单、平台歌单、本地歌单一律复用这一套布局，避免各处长得不一样。
struct ImmersiveSongListPage: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var player: PlayerManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var coverURL: URL?
    var title: String
    var subtitle: String
    var countText: String
    var descriptionText: String = ""
    var songs: [Song]
    /// 收藏状态与切换（不需要收藏时传 nil）
    var isCollected: Bool? = nil
    var onToggleCollect: (() -> Void)? = nil
    /// 额外动作（本地歌单的「添加歌曲」）
    var extraActionIcon: String? = nil
    var onExtraAction: (() -> Void)? = nil

    @State private var searchText = ""
    @State private var showSearch = false
    @State private var descriptionExpanded = false
    @State private var showDownload = false
    /// 封面主色（用于把封面自然过渡到同色底）
    @State private var dominantColor: RGBColor?

    /// 封面下方的背景底色：取封面主色压暗；拿不到就用纯黑/浅灰兜底
    private var backdropTint: Color {
        if let dominantColor {
            return dominantColor
                .withSaturation(colorScheme == .dark ? 0.30 : 0.34)
                .withLightness(colorScheme == .dark ? 0.10 : 0.88)
                .color
        }
        return colorScheme == .dark
            ? Color(red: 0.05, green: 0.05, blue: 0.07)
            : Color(red: 0.96, green: 0.96, blue: 0.97)
    }

    private var filteredSongs: [Song] {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !keyword.isEmpty else { return songs }
        return songs.filter {
            $0.name.lowercased().contains(keyword)
                || $0.artists.lowercased().contains(keyword)
                || $0.album.lowercased().contains(keyword)
        }
    }

    var body: some View {
        GeometryReader { geo in
            // Apple Music 风格：封面按宽度铺满顶部（近方形），高度受屏高约束
            let coverHeight = min(geo.size.width, geo.size.height * 0.52)

            ZStack(alignment: .topLeading) {
                // 背景：封面主色压暗后的整页底色，顶部封面渐隐进这个色
                backdropTint.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        // 顶部大封面：铺满宽度（近方形），下沿长渐变融进同色底
                        CoverImage(url: coverURL, size: geo.size.width, cornerRadius: 0)
                            .frame(width: geo.size.width, height: coverHeight)
                            .clipped()
                            .overlay(alignment: .bottom) {
                                LinearGradient(
                                    stops: [
                                        .init(color: backdropTint.opacity(0), location: 0),
                                        .init(color: backdropTint.opacity(0.35), location: 0.45),
                                        .init(color: backdropTint.opacity(0.82), location: 0.75),
                                        .init(color: backdropTint, location: 1)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                                .frame(height: coverHeight * 0.62)
                                .offset(y: coverHeight * 0.16)
                                .allowsHitTesting(false)
                            }
                        VStack(alignment: .leading, spacing: 16) {
                            // 标题区
                            VStack(spacing: 7) {
                                Text(title)
                                    .font(SonicoveFont.appFont(25, .bold))
                                    .foregroundStyle(.white)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(3)
                                if !subtitle.isEmpty {
                                    Text(subtitle)
                                        .font(SonicoveFont.appFont(14, .semibold))
                                        .foregroundStyle(.white.opacity(0.78))
                                        .lineLimit(1)
                                }
                                if !countText.isEmpty {
                                    Text(countText)
                                        .font(SonicoveFont.appFont(13))
                                        .foregroundStyle(.white.opacity(0.56))
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 14)

                            actionRow

                            if !descriptionText.isEmpty {
                                Button {
                                    SonicoveHaptics.select()
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        descriptionExpanded.toggle()
                                    }
                                } label: {
                                    HStack(alignment: .top, spacing: 6) {
                                        Text(descriptionText)
                                            .font(SonicoveFont.appFont(13))
                                            .foregroundStyle(.white.opacity(0.72))
                                            .lineLimit(descriptionExpanded ? nil : 3)
                                            .multilineTextAlignment(.leading)
                                            .fixedSize(horizontal: false, vertical: true)
                                        if !descriptionExpanded {
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(.white.opacity(0.5))
                                                .padding(.top, 4)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                            }

                            if showSearch {
                                searchField
                            }

                            countAndDownloadRow

                            LazyVStack(spacing: 0) {
                                ForEach(Array(filteredSongs.enumerated()), id: \.element.identityKey) { index, song in
                                    SongCell(song: song, glassRow: false) {
                                        player.play(songs: filteredSongs, startAt: index)
                                    }
                                }
                            }
                            .padding(.bottom, geo.safeAreaInsets.bottom + 150)
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .ignoresSafeArea(edges: .top)
                .sonicoveScrollIndicatorsHidden()

                // 浮在封面上的返回 / 搜索圆钮
                HStack {
                    BackCircleButton(style: .onCover)
                    Spacer(minLength: 0)
                    Button {
                        SonicoveHaptics.tap()
                        withAnimation(.easeInOut(duration: 0.2)) { showSearch.toggle() }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(Color.sonicoveAmber)
                            .frame(width: 42, height: 42)
                            .background { SonicoveGlass(shape: Circle(), forceLiquid: true) }
                            .contentShape(Circle())
                    }
                    .buttonStyle(GlassPressButtonStyle(scale: 0.94))
                    .accessibilityLabel("搜索歌单内歌曲")
                }
                .padding(.horizontal, 16)
                .padding(.top, geo.safeAreaInsets.top + 2)
            }
            .ignoresSafeArea(edges: .top)
        }
        .navigationBarHidden(true)
        .navigationBarBackButtonHidden(true)
        .task(id: coverURL) { await extractDominantColor() }
    }

    /// 一次性读取封面主色（失败就保持兜底色，不影响布局）
    private func extractDominantColor() async {
        guard let url = coverURL else { return }
        let image: UIImage?
        if url.isFileURL {
            image = UIImage(contentsOfFile: url.path)
        } else if let data = try? await URLSession.shared.data(from: url).0 {
            image = UIImage(data: data)
        } else {
            image = nil
        }
        guard let image, let dominant = PaletteExtractor.dominantColor(in: image) else { return }
        withAnimation(.easeInOut(duration: 0.35)) {
            dominantColor = dominant
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
            TextField("搜索歌单内歌曲", text: $searchText)
                .font(SonicoveFont.appFont(14))
                .foregroundStyle(.white)
                .accentColor(Color.sonicoveAmber)
                .autocorrectionDisabled()
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background { Capsule().fill(Color.white.opacity(0.10)) }
    }

    // MARK: - 三个圆钮：收藏 / 播放 / 随机（与参考图一致）

    private var actionRow: some View {
        HStack(spacing: 14) {
            Button {
                SonicoveHaptics.tap()
                onToggleCollect?()
            } label: {
                Image(systemName: (isCollected ?? false) ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle((isCollected ?? false) ? Color.sonicoveAmber : .white)
                    .frame(width: 50, height: 50)
                    .background { Circle().fill(Color.white.opacity(0.16)) }
                    .contentShape(Circle())
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.94))
            .opacity(onToggleCollect == nil ? 0 : 1)
            .disabled(onToggleCollect == nil)
            .accessibilityLabel((isCollected ?? false) ? "取消收藏" : "收藏")

            Button {
                SonicoveHaptics.tap()
                guard !filteredSongs.isEmpty else { return }
                player.play(songs: filteredSongs, startAt: 0)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 16, weight: .bold))
                    Text("播放")
                        .font(SonicoveFont.appFont(17, .semibold))
                }
                .foregroundStyle(Color.black.opacity(0.86))
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(Capsule().fill(Color.white))
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.97))
            .disabled(songs.isEmpty)

            Button {
                SonicoveHaptics.tap()
                guard !filteredSongs.isEmpty else { return }
                player.play(songs: filteredSongs.shuffled(), startAt: 0)
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 50, height: 50)
                    .background { Circle().fill(Color.white.opacity(0.16)) }
                    .contentShape(Circle())
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.94))
            .disabled(songs.isEmpty)
            .accessibilityLabel("随机播放")

            if let icon = extraActionIcon {
                Button {
                    SonicoveHaptics.tap()
                    onExtraAction?()
                } label: {
                    Image(systemName: icon)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 50, height: 50)
                        .background { Circle().fill(Color.white.opacity(0.16)) }
                        .contentShape(Circle())
                }
                .buttonStyle(GlassPressButtonStyle(scale: 0.94))
                .accessibilityLabel("添加歌曲")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var countAndDownloadRow: some View {
        HStack(spacing: 8) {
            Text("\(filteredSongs.count) 首歌曲")
                .font(SonicoveFont.appFont(13, .semibold))
                .foregroundStyle(.white.opacity(0.62))
            Spacer(minLength: 8)
            Button {
                SonicoveHaptics.tap()
                showDownload = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                    Text("批量下载")
                        .font(SonicoveFont.appFont(13, .semibold))
                }
                .foregroundStyle(Color.sonicoveAmber)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(Color.sonicoveAmber.opacity(0.18)))
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.96))
            .disabled(filteredSongs.isEmpty)
        }
        .padding(.top, 2)
        .sheet(isPresented: $showDownload) {
            DownloadSheet(songs: filteredSongs, title: title)
        }
    }
}

// MARK: - 下拉刷新（自绘：滚动偏移检测，iOS 15 也稳定）

struct SonicoveScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// 放在 ScrollView 内容最顶部：把滚动偏移通过 preference 传出去
struct SonicoveScrollOffsetReader: View {
    var body: some View {
        GeometryReader { proxy in
            Color.clear
                .preference(
                    key: SonicoveScrollOffsetKey.self,
                    value: proxy.frame(in: .named(SonicovePullToRefresh.spaceName)).minY
                )
        }
        .frame(height: 0)
    }
}

struct SonicovePullToRefresh: ViewModifier {
    static let spaceName = "sonicovePullRefreshSpace"

    var threshold: CGFloat = 70
    let action: () async -> Void

    @State private var armed = false
    @State private var running = false
    @State private var progress: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .coordinateSpace(name: Self.spaceName)
            .onPreferenceChange(SonicoveScrollOffsetKey.self) { value in
                guard !running else { return }
                progress = max(0, min(1, value / threshold))
                if value > threshold, !armed {
                    armed = true
                    SonicoveHaptics.select()
                }
                if value < 12, armed {
                    armed = false
                    running = true
                    Task {
                        await action()
                        withAnimation(.easeOut(duration: 0.2)) { progress = 0 }
                        running = false
                    }
                }
            }
            .overlay(alignment: .top) {
                if running || progress > 0.05 {
                    ZStack {
                        Circle()
                            .fill(Color.sonicoveLabel.opacity(0.08))
                            .frame(width: 30, height: 30)
                        if running {
                            ProgressView()
                                .scaleEffect(0.7)
                                .tint(Color.sonicoveAmber)
                        } else {
                            Image(systemName: "arrow.down")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Color.sonicoveComment)
                                .rotationEffect(.degrees(progress >= 1 ? 180 : 0))
                        }
                    }
                    .padding(.top, 6)
                    .frame(maxWidth: .infinity)
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
    }
}

extension View {
    /// 自绘下拉刷新：内容顶部放一个 `SonicoveScrollOffsetReader()`
    func sonicovePullToRefresh(threshold: CGFloat = 70, action: @escaping () async -> Void) -> some View {
        modifier(SonicovePullToRefresh(threshold: threshold, action: action))
    }
}
