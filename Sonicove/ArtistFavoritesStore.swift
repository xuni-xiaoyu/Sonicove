import Foundation
import SwiftUI

/// 收藏的歌手（本机保存）。歌手页右下角的心形按钮写入这里。
@MainActor
final class ArtistFavoritesStore: ObservableObject {
    static let shared = ArtistFavoritesStore()

    /// 形如 "netease:周杰伦" 的唯一键
    @Published private(set) var keys: Set<String> = []

    private let defaults = UserDefaults.standard
    private let storageKey = "sonicove.artistFavorites.v1"

    private init() {
        let saved = defaults.stringArray(forKey: storageKey) ?? []
        keys = Set(saved)
    }

    private func key(name: String, source: SongSource, id: String?) -> String {
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let id, !id.isEmpty { return "\(source.rawValue):id:\(id)" }
        return "\(source.rawValue):name:\(normalized)"
    }

    func isFavorite(name: String, source: SongSource, id: String?) -> Bool {
        keys.contains(key(name: name, source: source, id: id))
    }

    /// 收藏 / 取消收藏，返回切换后的状态
    @discardableResult
    func toggle(name: String, source: SongSource, id: String?) -> Bool {
        let value = key(name: name, source: source, id: id)
        if keys.contains(value) {
            keys.remove(value)
            SonicoveHaptics.tap()
            save()
            return false
        }
        keys.insert(value)
        SonicoveHaptics.success()
        save()
        return true
    }

    private func save() {
        defaults.set(Array(keys), forKey: storageKey)
        defaults.synchronize()
    }
}
