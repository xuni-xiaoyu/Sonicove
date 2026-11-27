import Foundation

/// 预置第三方音源。
/// - `feidao`：内置在 App 里的「非常刀」聚合 LX 脚本，声明了网易云 / QQ / 酷狗 / 酷我 / 咪咕 / 汽水音乐，
///   汽水走 `api.qishui.com` 免费直链，是当前唯一能真正解析汽水歌曲的来源。
/// - `qishui`：从剪贴板导入用户自备的汽水 LX 源地址（保留旧路径，不覆盖内置源）。
struct ThirdPartySourcePreset: Identifiable, Hashable {
    let id: String
    let name: String
    let subtitle: String
    let icon: String
    /// 导入后强制使用的显示名（源文件里名字不规范时用它兜底）
    let preferredName: String
    /// 官方/推荐页面，方便用户去找 LX 源地址
    let helpURL: String?
    /// 内置脚本资源名（不含扩展名）。有值时无需剪贴板，点一下即可直接导入。
    var builtinScriptResource: String? = nil
    /// 该音源覆盖的平台，用于界面说明
    var platforms: String = ""

    /// 从主 bundle 读取内置 LX 脚本；读不到返回 nil。
    var bundledScript: String? {
        guard let resource = builtinScriptResource else { return nil }
        // 资源可能被平铺到 bundle 根，也可能保留 Resources 子目录，两种都试
        let url = Bundle.main.url(forResource: resource, withExtension: "js", subdirectory: "Resources")
            ?? Bundle.main.url(forResource: resource, withExtension: "js")
        guard let url,
              let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return text
    }

    var hasBuiltinScript: Bool { builtinScriptResource != nil }

    static let all: [ThirdPartySourcePreset] = [
        ThirdPartySourcePreset(
            id: "feidao",
            name: "非常刀（六平台聚合）",
            subtitle: "已内置在 App 内，点一下就启用：网易云 / QQ / 酷狗 / 酷我 / 咪咕 / 汽水音乐",
            icon: "drop.fill",
            preferredName: "非常刀 · 汽水音乐",
            helpURL: "https://github.com/Mac-XK/KMusic",
            builtinScriptResource: "feidao",
            platforms: "网易云 · QQ · 酷狗 · 酷我 · 咪咕 · 汽水"
        ),
        ThirdPartySourcePreset(
            id: "qishui",
            name: "汽水音乐（导入自己的 LX 源）",
            subtitle: "把汽水音乐 LX 源地址复制到剪贴板，点这里一键导入",
            icon: "arrow.down.circle",
            preferredName: "汽水音乐",
            helpURL: nil
        )
    ]

    static func preset(id: String) -> ThirdPartySourcePreset? {
        all.first { $0.id == id }
    }

    /// 用内置脚本构造一条可直接入库的第三方音源。
    func makeBuiltinSource() -> ThirdPartySource? {
        guard let script = bundledScript else { return nil }
        return ThirdPartySource(
            name: preferredName,
            kind: "script",
            template: "",
            script: script,
            sourceDescription: platforms,
            version: "v5",
            author: "Mac-XK / 非常刀",
            homepage: "https://github.com/Mac-XK/KMusic",
            sourceURL: helpURL
        )
    }

    /// 内置源的稳定 id：重启后不会重复安装。
    static let feidaoBuiltinID = "sonicove.builtin.feidao.v5"
}
