import Foundation
import UIKit

// MARK: - 运行环境信息
//
// 设置页「运行环境信息」分组的数据源：设备型号标识、系统版本与 build、设备标识、
// 界面尺寸等，用于排查问题或反馈 bug 时快速复制一段环境摘要。

struct RuntimeInfo {
    /// 设备型号标识（例如 iPhone14,3），来自 uname.machine
    let machineIdentifier: String
    /// 友好机型名（能从标识映射出来时展示，否则同 machineIdentifier）
    let deviceName: String
    /// 系统名（iOS / iPadOS）
    let systemName: String
    /// 系统版本号（例如 17.4.1）
    let systemVersion: String
    /// 系统 build（例如 21E236），取不到时为空
    let systemBuild: String
    /// identifierForVendor；取不到时返回 nil（用户抹机后可能为空）
    let vendorIdentifier: String?
    /// 屏幕逻辑尺寸（points）
    let screenSize: CGSize
    /// 屏幕缩放（@2x / @3x）
    let screenScale: CGFloat
    /// 设备类型（iPhone / iPad）
    let interfaceIdiom: String
    /// 安全区（竖屏下的上/下内边距）
    let safeAreaInsets: UIEdgeInsets

    static var current: RuntimeInfo {
        RuntimeInfo(
            machineIdentifier: Self.machineIdentifier(),
            deviceName: Self.friendlyDeviceName(for: Self.machineIdentifier()),
            systemName: UIDevice.current.systemName,
            systemVersion: UIDevice.current.systemVersion,
            systemBuild: Self.systemBuild(),
            vendorIdentifier: UIDevice.current.identifierForVendor?.uuidString,
            screenSize: UIScreen.main.bounds.size,
            screenScale: UIScreen.main.scale,
            interfaceIdiom: Self.idiomName(UIDevice.current.userInterfaceIdiom),
            safeAreaInsets: Self.keyWindowSafeAreaInsets()
        )
    }

    /// 逐行展示用的键值对（顺序固定）
    var rows: [(String, String)] {
        var result: [(String, String)] = [
            (sonicoveLocalized("设备", "Device"), deviceName),
            (sonicoveLocalized("设备标识", "Model identifier"), machineIdentifier),
            (sonicoveLocalized("系统版本", "System version"),
             systemBuild.isEmpty ? "\(systemName) \(systemVersion)" : "\(systemName) \(systemVersion) (\(systemBuild))"),
            (sonicoveLocalized("设备类型", "Device type"), interfaceIdiom),
            (sonicoveLocalized("界面尺寸", "Screen size"),
             String(format: "%.0f × %.0f pt · @%.0fx · %.0f × %.0f px",
                    screenSize.width, screenSize.height, screenScale,
                    screenSize.width * screenScale, screenSize.height * screenScale)),
            (sonicoveLocalized("安全区", "Safe area"),
             String(format: "top %.0f · bottom %.0f", safeAreaInsets.top, safeAreaInsets.bottom))
        ]
        result.append((sonicoveLocalized("设备标识符", "Vendor identifier"),
                       vendorIdentifier ?? sonicoveLocalized("不可用", "Unavailable")))
        result.append((sonicoveLocalized("App 版本", "App version"), Self.appVersionText()))
        return result
    }

    /// 一键复制用的纯文本摘要
    var copyText: String {
        rows.map { "\($0.0)：\($0.1)" }.joined(separator: "\n")
    }

    // MARK: 取值辅助

    private static func machineIdentifier() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let mirror = Mirror(reflecting: systemInfo.machine)
        var identifier = ""
        for child in mirror.children {
            guard let value = child.value as? Int8, value != 0 else { continue }
            identifier.append(Character(UnicodeScalar(UInt8(value))))
        }
        return identifier.isEmpty ? "Unknown" : identifier
    }

    private static func systemBuild() -> String {
        var size = 0
        if sysctlbyname("kern.osversion", nil, &size, nil, 0) == 0, size > 0 {
            var buffer = [CChar](repeating: 0, count: size)
            if sysctlbyname("kern.osversion", &buffer, &size, nil, 0) == 0 {
                return String(cString: buffer)
            }
        }
        return ""
    }

    private static func idiomName(_ idiom: UIUserInterfaceIdiom) -> String {
        switch idiom {
        case .phone: return "iPhone"
        case .pad: return "iPad"
        case .tv: return "Apple TV"
        case .carPlay: return "CarPlay"
        case .mac: return "Mac"
        default: return "Unknown"
        }
    }

    private static func keyWindowSafeAreaInsets() -> UIEdgeInsets {
        let scenes = UIApplication.shared.connectedScenes
        for scene in scenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            let window = windowScene.windows.first { $0.isKeyWindow } ?? windowScene.windows.first
            if let window {
                return window.safeAreaInsets
            }
        }
        return .zero
    }

    private static func appVersionText() -> String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "-"
        let build = info?["CFBundleVersion"] as? String ?? "-"
        return "\(version) (\(build))"
    }

    /// 常见机型标识 → 友好名称。表里没有的直接回落标识本身。
    private static func friendlyDeviceName(for identifier: String) -> String {
        let map: [String: String] = [
            "iPhone12,1": "iPhone 11",
            "iPhone12,3": "iPhone 11 Pro",
            "iPhone12,5": "iPhone 11 Pro Max",
            "iPhone12,8": "iPhone SE (2nd)",
            "iPhone13,1": "iPhone 12 mini",
            "iPhone13,2": "iPhone 12",
            "iPhone13,3": "iPhone 12 Pro",
            "iPhone13,4": "iPhone 12 Pro Max",
            "iPhone14,2": "iPhone 13 Pro",
            "iPhone14,3": "iPhone 13 Pro Max",
            "iPhone14,4": "iPhone 13 mini",
            "iPhone14,5": "iPhone 13",
            "iPhone14,6": "iPhone SE (3rd)",
            "iPhone14,7": "iPhone 14",
            "iPhone14,8": "iPhone 14 Plus",
            "iPhone15,2": "iPhone 14 Pro",
            "iPhone15,3": "iPhone 14 Pro Max",
            "iPhone15,4": "iPhone 15",
            "iPhone15,5": "iPhone 15 Plus",
            "iPhone16,1": "iPhone 15 Pro",
            "iPhone16,2": "iPhone 15 Pro Max",
            "iPhone17,1": "iPhone 16 Pro",
            "iPhone17,2": "iPhone 16 Pro Max",
            "iPhone17,3": "iPhone 16",
            "iPhone17,4": "iPhone 16 Plus",
            "iPhone18,1": "iPhone 17 Pro",
            "iPhone18,2": "iPhone 17 Pro Max",
            "iPhone18,3": "iPhone 17",
            "iPad13,18": "iPad (10th)",
            "iPad14,1": "iPad mini (6th)",
            "iPad14,3": "iPad Pro 11 (4th)",
            "iPad14,5": "iPad Pro 12.9 (6th)"
        ]
        return map[identifier] ?? identifier
    }
}
