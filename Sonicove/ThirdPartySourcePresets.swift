import Foundation

/// 预置第三方音源：目前以 LX 音源地址的方式接入（汽水音乐没有公开接口，
/// 导入一个 LX 源后即可在搜索、播放、歌单里使用）。
struct ThirdPartySourcePreset: Identifiable, Hashable {
    let id: String
    let name: String
    let subtitle: String
    let icon: String
    /// 导入后强制使用的显示名（源文件里名字不规范时用它兜底）
    let preferredName: String
    /// 官方/推荐页面，方便用户去找 LX 源地址
    let helpURL: String?

    static let all: [ThirdPartySourcePreset] = [
        ThirdPartySourcePreset(
            id: "qishui",
            name: "汽水音乐",
            subtitle: "把汽水音乐 LX 源地址复制到剪贴板，点这里一键导入",
            icon: "drop.fill",
            preferredName: "汽水音乐",
            helpURL: nil
        )
    ]

    static func preset(id: String) -> ThirdPartySourcePreset? {
        all.first { $0.id == id }
    }
}
