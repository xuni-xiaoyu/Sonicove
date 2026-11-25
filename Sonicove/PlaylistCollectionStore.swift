import Foundation
import SwiftUI

/// 收藏的歌单与专辑：保存在设备本机，不依赖任何平台账号。
/// 图三「收藏的歌单与专辑」入口读取这里的数据。
@MainActor
final class PlaylistCollectionStore: ObservableObject {
    static let shared = PlaylistCollectionStore()

    @Published private(set) var playlists: [Playlist] = []
    @Published private(set) var albums: [Album] = []

    private let defaults = UserDefaults.standard
    private let playlistKey = "sonicove.collection.playlists.v1"
    private let albumKey = "sonicove.collection.albums.v1"

    private init() {
        playlists = Self.load([Playlist].self, key: playlistKey) ?? []
        albums = Self.load([Album].self, key: albumKey) ?? []
    }

    // MARK: - 歌单

    func contains(_ playlist: Playlist) -> Bool {
        playlists.contains { $0.id == playlist.id && $0.source == playlist.source }
    }

    func toggle(_ playlist: Playlist) {
        if contains(playlist) {
            remove(playlist)
        } else {
            add(playlist)
        }
    }

    func add(_ playlist: Playlist) {
        guard !contains(playlist) else { return }
        playlists.insert(playlist, at: 0)
        save(playlists, key: playlistKey)
        SonicoveHaptics.success()
    }

    func remove(_ playlist: Playlist) {
        playlists.removeAll { $0.id == playlist.id && $0.source == playlist.source }
        save(playlists, key: playlistKey)
    }

    func removePlaylists(at offsets: IndexSet) {
        playlists.remove(atOffsets: offsets)
        save(playlists, key: playlistKey)
    }

    // MARK: - 专辑

    func contains(_ album: Album) -> Bool {
        albums.contains { $0.id == album.id && $0.source == album.source }
    }

    func toggle(_ album: Album) {
        if contains(album) {
            albums.removeAll { $0.id == album.id && $0.source == album.source }
            SonicoveHaptics.tap()
        } else {
            albums.insert(album, at: 0)
            SonicoveHaptics.success()
        }
        save(albums, key: albumKey)
    }

    func removeAlbums(at offsets: IndexSet) {
        albums.remove(atOffsets: offsets)
        save(albums, key: albumKey)
    }

    // MARK: - 持久化

    private func save<T: Encodable>(_ value: T, key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }

    private static func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
