//
//  QishuiBridge.swift
//  Sonicove
//
//  汽水音乐模块与 Sonicove 现有模型之间的桥。
//
//  QishuiMusicAPI 内部使用 ProviderSong / ProviderPlaylist（移植自 Coda 的
//  provider 模型），Sonicove 的列表、播放器和收藏用 Song / Playlist。
//  这里做双向转换，并把页面需要的几个调用收成一个门面，UI 层只碰 Sonicove 类型。
//

import Foundation

// MARK: - 模型转换

extension ProviderSong {
    /// 汽水歌曲 → Sonicove 歌曲。
    /// id 已经是 QishuiMusicAPI 生成的负数隔离 ID（platform:kind:value 的稳定哈希），
    /// 不会与网易云 / QQ / 酷狗的同名数字 ID 撞车。
    var sonicoveSong: Song {
        Song(
            id: id,
            name: name,
            artists: artists,
            album: album,
            coverURL: coverURL,
            duration: duration,
            source: .qishui,
            qishuiTrackID: qishui?.trackID,
            fee: fee
        )
    }
}

extension ProviderPlaylist {
    var sonicovePlaylist: Playlist {
        Playlist(
            id: id,
            name: name,
            coverURL: coverURL,
            trackCount: trackCount,
            creatorName: creatorName,
            source: .qishui,
            qishuiPlaylistID: qishui?.playlistID
        )
    }
}

extension ProviderArtist {
    /// 汽水歌手 → Sonicove 歌手条目（两者字段同构，直接映射）。
    var sonicoveArtist: Artist {
        Artist(id: id, name: name, coverURL: coverURL, source: .qishui)
    }
}

extension ProviderAlbum {
    var sonicoveAlbum: Album {
        Album(id: id, name: name, artistName: artistName, coverURL: coverURL, source: .qishui)
    }
}

// MARK: - 门面

/// 页面层只调这里，不直接碰 QishuiMusicAPI 的 provider 类型。
@MainActor
enum QishuiService {
    private static var api: QishuiMusicAPI { QishuiMusicAPI.shared }
    private static var account: QishuiAccountStore { QishuiAccountStore.shared }

    static var isLoggedIn: Bool { QishuiMusicAPI.shared.isLoggedIn }

    // MARK: 推荐

    static func recommendedPlaylists(limit: Int = 12) async throws -> [Playlist] {
        try await api.recommendedPlaylists(limit: limit).map(\.sonicovePlaylist)
    }

    static func discoveryPlaylists(excluding: [UInt64] = []) async throws -> [Playlist] {
        let page = try await api.discoveryPlaylists(excluding: excluding)
        return page.items.map(\.sonicovePlaylist)
    }

    static func charts() async throws -> [Playlist] {
        try await api.charts().map(\.sonicovePlaylist)
    }

    static func chartSongs(id: Int, limit: Int = 50) async throws -> [Song] {
        let entries = try await api.chartEntries(id: id)
        return Array(entries.prefix(limit)).map { $0.song.sonicoveSong }
    }

    // MARK: 听歌模式（需登录）

    static func listeningScenes() async throws -> [QishuiListeningScene] {
        try await api.listeningScenes()
    }

    /// 听歌模式第一页。后续翻页由 QishuiQueueContinuation 负责。
    static func sceneFirstPage(_ scene: QishuiListeningScene) async throws -> (songs: [Song], state: QishuiFeedState) {
        let state = api.feedState(.scene(scene))
        let page = try await api.feedPage(state)
        return (page.songs.map(\.sonicoveSong), page.state)
    }

    static func continueFeed(_ state: QishuiFeedState, excluding: [Song]) async throws -> (songs: [Song], state: QishuiFeedState) {
        let ids = Set(excluding.compactMap(\.qishuiTrackID))
        let page = try await api.continueFeed(state, excluding: ids, played: [])
        return (page.songs.map(\.sonicoveSong), page.state)
    }

    // MARK: 歌单

    static func playlistSongs(playlistID: String, type: Int) async throws -> [Song] {
        let reference = QishuiPlaylistReference(playlistID: playlistID, type: type)
        return try await api.playlistSongs(reference).map(\.sonicoveSong)
    }

    // MARK: 搜索

    static func searchSongs(keyword: String, limit: Int = 30, offset: Int = 0) async throws -> [Song] {
        try await api.search(keyword: keyword, type: .songs, limit: limit, offset: offset)
            .songs.map(\.sonicoveSong)
    }

    static func searchArtists(keyword: String, limit: Int = 30, offset: Int = 0) async throws -> [Artist] {
        try await api.search(keyword: keyword, type: .artists, limit: limit, offset: offset)
            .artists.map(\.sonicoveArtist)
    }

    static func searchAlbums(keyword: String, limit: Int = 30, offset: Int = 0) async throws -> [Album] {
        try await api.search(keyword: keyword, type: .albums, limit: limit, offset: offset)
            .albums.map(\.sonicoveAlbum)
    }

    static func searchPlaylists(keyword: String, limit: Int = 30, offset: Int = 0) async throws -> [Playlist] {
        try await api.search(keyword: keyword, type: .playlists, limit: limit, offset: offset)
            .playlists.map(\.sonicovePlaylist)
    }

    // MARK: 歌词与播放

    static func lyric(trackID: String) async throws -> String {
        let response = try await api.lyric(trackID: trackID)
        return response.lrc?.lyric ?? ""
    }

    /// 取汽水播放地址。加密资源由 QishuiAudio 用 play_auth 本地解密后返回可播 URL。
    static func playbackURL(trackID: String) async throws -> URL {
        let resource = try await api.playback(trackID: trackID, quality: nil)
        if let local = QishuiAudio.localURL(URL(string: resource.url) ?? URL(fileURLWithPath: "/")) {
            return local
        }
        guard let url = URL(string: resource.url) else { throw QishuiError.unavailable }
        return url
    }
}
