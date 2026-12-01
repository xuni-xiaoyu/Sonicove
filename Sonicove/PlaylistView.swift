import SwiftUI

/// 歌单内排序方式
enum PlaylistSortMode: String, CaseIterable, Identifiable {
    case original = "默认"
    case name = "歌名"
    case duration = "时长"
    var id: String { rawValue }
}

struct PlaylistView: View {

    /// 当前页面可下载的歌曲（与「播放全部」使用同一份列表）
    private var playlistSongsForDownload: [Song] { displayedTracks }

    @EnvironmentObject private var player: PlayerManager
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var theme: ThemeStore
    @ObservedObject private var favorites = FavoritesStore.shared

    let playlist: Playlist
    @State private var tracks: [Song] = []
    @State private var loading = true
    /// 简介是否展开（默认 3 行，点开看全文）
    @State private var descriptionExpanded = false
    @State private var showDownload = false
    @State private var showSearch = false
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var collectionStore = PlaylistCollectionStore.shared

    init(playlist: Playlist) {
        self.playlist = playlist
        // 已缓存的歌单首帧直接出内容，重新打开时不再闪一下骨架屏。
        if let cached = SyncedPlaylistCache.shared.cachedSongsIgnoringAccount(playlist: playlist),
           !cached.songs.isEmpty {
            _tracks = State(initialValue: cached.songs)
            _loading = State(initialValue: false)
        }
    }
    @State private var errorMessage: String?
    @State private var searchText = ""
    @State private var sortMode: PlaylistSortMode = .original
    @AppStorage("sonicove.homeHeaderHideSort") private var hideSortButton = false
    @AppStorage("sonicove.uiStyle") private var uiStyleRaw = SonicoveUIStyle.liquid.rawValue

    private var isNativeClean: Bool {
        SonicoveUIStyle(rawValue: uiStyleRaw) == .nativeClean
    }

    private var cacheAccountID: String {
        switch playlist.source {
        case .netease:
            return "\(auth.user?.uid ?? 0)"
        case .qq:
            let qqAuth = QQMusicAuth.shared
            return qqAuth.rawUin.isEmpty ? qqAuth.playlistUin : qqAuth.rawUin
        case .kugou:
            return KugouMusicAuth.shared.userId
        case .kuwo, .migu, .qishui:
            return ""
        }
    }

    var body: some View {
        let _ = theme.accent
        ZStack {
            GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
            if loading {
                SonicoveDetailSongsLoadingState(coverSize: 96, rowCount: 10)
            } else if let errorMessage {
                ErrorStateView(message: errorMessage) {
                    Task { await load(force: true) }
                }
            } else {
                ImmersiveSongListPage(
                    coverURL: playlist.coverURL,
                    title: playlist.name,
                    subtitle: creatorLine,
                    countText: "\(displayedTracks.count) 首",
                    descriptionText: trimmedDescription,
                    songs: displayedTracks,
                    isCollected: isCollected,
                    onToggleCollect: { toggleCollect() }
                )
            }
        }
        .task { await load() }
    }

    private var creatorLine: String {
        let parts = [platformName, playlist.creatorName].filter { !$0.isEmpty }
        return parts.joined(separator: " · ")
    }

    private var trimmedDescription: String {
        playlist.playlistDescription.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var platformName: String {
        switch playlist.source {
        case .netease: return "网易云音乐"
        case .qq: return "QQ音乐"
        case .kugou: return "酷狗音乐"
        case .kuwo: return "酷我音乐"
        case .migu: return "咪咕音乐"
        case .qishui: return "汽水音乐"
        }
    }

    // MARK: - 收藏

    private func toggleCollect() {
        let store = PlaylistCollectionStore.shared
        store.toggle(playlist)
        ToastCenter.shared.show(store.contains(playlist) ? "已收藏到「我的收藏」" : "已取消收藏")
    }

    private var isCollected: Bool {
        collectionStore.contains(playlist)
    }

    private func formatPlaylistPlayCount(_ count: Int) -> String {
        if count >= 100_000_000 { return String(format: "%.1f亿", Double(count) / 100_000_000) }
        if count >= 10_000 { return String(format: "%.1f万", Double(count) / 10_000) }
        return "\(count)"
    }

    /// 歌单内搜索 + 排序后的列表
    private var displayedTracks: [Song] {
        var list = tracks
        let kw = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !kw.isEmpty {
            list = list.filter { song in
                song.name.lowercased().contains(kw)
                    || song.artists.lowercased().contains(kw)
                    || song.album.lowercased().contains(kw)
            }
        }
        switch sortMode {
        case .original: break
        case .name:
            list.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .duration:
            list.sort { $0.duration < $1.duration }
        }
        return list
    }

    private func load(force: Bool = false) async {
        let cache = SyncedPlaylistCache.shared
        if let cached = cache.cachedSongs(playlist: playlist, accountID: cacheAccountID) {
            tracks = cached.songs
            loading = false
            if !force, cache.isFresh(cached), !SonicoveNetworkStatus.shared.isReachable {
                return
            }
        } else {
            loading = true
        }
        errorMessage = nil
        SonicoveLogger.shared.log("歌单页面打开 source=\(playlist.source.rawValue) id=\(playlist.id) name=\(playlist.name) advertisedCount=\(playlist.trackCount)", level: .info)
        do {
            if playlist.source == .kugou {
                tracks = try await KugouMusicAPI.shared.playlistSongs(playlist: playlist)
            } else if playlist.source == .qq {
                tracks = try await QQMusicAPI.shared.playlistSongs(listID: playlist.id)
                // 云端收藏接口临时被风控或返回空时，至少展示已同步到本机的 QQ 收藏，
                // 避免“我的喜欢”进入后变成空白页面。
                if tracks.isEmpty, playlist.id == QQMusicAPI.qqLikedPlaylistID {
                    tracks = favorites.qqFavoriteSongs
                    SonicoveLogger.shared.log("QQ 我的喜欢页面网络结果为空，使用本地收藏回退 count=\(tracks.count)", level: tracks.isEmpty ? .warn : .info)
                }
            } else if playlist.source == .kuwo || playlist.source == .migu {
                tracks = try await AdditionalCatalogSearchAPI.playlistSongs(source: playlist.source, id: playlist.id)
            } else {
                tracks = try await NetEaseAPI.shared.playlistTracks(id: playlist.id)
            }
            if !tracks.isEmpty {
                cache.saveSongs(tracks, playlist: playlist, accountID: cacheAccountID)
            }
            SonicoveLogger.shared.log("歌单页面加载完成 source=\(playlist.source.rawValue) id=\(playlist.id) name=\(playlist.name) count=\(tracks.count) error=无", level: tracks.isEmpty ? .warn : .info)
            loading = false
        } catch {
            if tracks.isEmpty {
                errorMessage = error.localizedDescription
            } else {
                SonicoveLogger.shared.log("歌单页面刷新失败，继续使用缓存 source=\(playlist.source.rawValue) id=\(playlist.id) error=\(error.localizedDescription)", level: .warn)
            }
            SonicoveLogger.shared.log("歌单页面加载失败 source=\(playlist.source.rawValue) id=\(playlist.id) name=\(playlist.name) error=\(error.localizedDescription)", level: .error)
            loading = false
        }
    }
}
