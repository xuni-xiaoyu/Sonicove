import Foundation

extension Notification.Name {
    static let sonicoveNeteaseLoginDidUpdate = Notification.Name("sonicove.netease.login.didUpdate")
    /// 歌单页右上角「同步平台歌单」按钮：通知本地音乐库弹出同步面板
    static let sonicoveRequestPlatformSync = Notification.Name("sonicove.request.platform.sync")
    static let sonicoveQQLoginDidUpdate = Notification.Name("sonicove.qq.login.didUpdate")
    static let sonicoveKugouLoginDidUpdate = Notification.Name("sonicove.kugou.login.didUpdate")
    static let sonicoveSearchBackRequested = Notification.Name("sonicove.search.backRequested")
}
