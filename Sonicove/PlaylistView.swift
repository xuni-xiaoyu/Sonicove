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
        case .kuwo, .migu:
            return ""
        }
    }

    var body: some View {
        let _ = theme.accent
        ZStack {
                GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
                Group {
                if loading {
                    SonicoveDetailSongsLoadingState(coverSize: 96, rowCount: 10)
                } else if let errorMessage {
                    ErrorStateView(message: errorMessage) {
                        Task { await load(force: true) }
                    }
                } else {
                    List {
                        header
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        Section {
                            ForEach(Array(displayedTracks.enumerated()), id: \.element.identityKey) { index, song in
                                SongCell(song: song, glassRow: true, playbackContext: displayedTracks, playbackIndex: index) {
                                    player.play(songs: displayedTracks, startAt: index)
                                }
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                            }
                        }
                    }
                    .sonicoveScrollContentBackgroundHidden()
                    .listStyle(.plain)
                }
            }
            }
            .navigationTitle(playlist.name)
            .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: isNativeClean ? 18 : 14) {
                CoverImage(url: playlist.coverURL, size: 96, cornerRadius: 18)
                VStack(alignment: .leading, spacing: 6) {
                    Text(playlist.name)
                        .font(SonicoveFont.appFont(18, .bold))
                        .foregroundStyle(Color.sonicoveLabel)
                        .lineLimit(2)
                    if !playlist.creatorName.isEmpty {
                        HStack(spacing: 6) {
                            CoverImage(url: playlist.creatorAvatarURL, size: 22, cornerRadius: 11)
                            Text(playlist.creatorName)
                                .font(SonicoveFont.appFont(12))
                                .foregroundStyle(Color.sonicoveComment)
                        }
                    }
                    Text(sonicoveSongCountText(tracks.count))
                        .font(SonicoveFont.appFont(12))
                        .foregroundStyle(Color.sonicoveComment)
                    if playlist.playCount > 0 {
                        Text("播放 \(formatPlaylistPlayCount(playlist.playCount))")
                            .font(SonicoveFont.appFont(12))
                            .foregroundStyle(Color.sonicoveComment)
                    }
                }
                Spacer(minLength: 0)
            }
            if !playlist.playlistDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(playlist.playlistDescription)
                        .font(SonicoveFont.appFont(12))
                        .foregroundStyle(Color.sonicoveComment)
                        .lineLimit(descriptionExpanded ? nil : 3)
                        .fixedSize(horizontal: false, vertical: true)
                    if playlist.playlistDescription.count > 60 {
                        Button {
                            SonicoveHaptics.select()
                            withAnimation(.easeInOut(duration: 0.2)) {
                                descriptionExpanded.toggle()
                            }
                        } label: {
                            Text(descriptionExpanded
                                 ? sonicoveLocalized("收起", "Collapse")
                                 : sonicoveLocalized("展开简介", "Show more"))
                                .font(SonicoveFont.appFont(12, .semibold))
                                .foregroundStyle(Color.sonicoveAmber)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            HStack(spacing: 10) {
                GlassButton(title: "播放全部", systemName: "play.fill", prominent: true) {
                    player.play(songs: displayedTracks, startAt: 0)
                }
                GlassButton(title: "随机播放", systemName: "shuffle", forceLiquid: true) {
                    if !displayedTracks.isEmpty {
                        player.play(songs: displayedTracks, startAt: Int.random(in: 0..<displayedTracks.count))
                    }
                }
                SonicoveDownloadButton(songs: playlistSongsForDownload)
            }
            if tracks.count > 1 {
                HStack {
                    Text(sonicoveSongCountText(displayedTracks.count))
                        .font(SonicoveFont.appFont(12))
                        .foregroundStyle(Color.sonicoveComment)
                    Spacer()
                }
            }
            HStack(spacing: 10) {
                if #available(iOS 26, *) {
                    NativeSearchBar(
                        text: $searchText,
                        placeholder: sonicoveLocalized("搜索歌单内歌曲", "Search songs in playlist"),
                        onSubmit: { _ in }
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.sonicoveComment)
                        TextField(sonicoveLocalized("搜索歌单内歌曲", "Search songs in playlist"), text: $searchText)
                            .font(SonicoveFont.appFont(14))
                            .autocorrectionDisabled()
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(Color.sonicoveComment)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background { SonicoveSurface(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)) }
                }

                if !hideSortButton {
                    Menu {
                        Picker("排序", selection: $sortMode) {
                            ForEach(PlaylistSortMode.allCases) { mode in
                                Text(LocalizedStringKey(mode.rawValue)).tag(mode)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.sonicoveAmber)
                            .frame(width: 38, height: 38)
                            .background { SonicoveSurface(shape: Circle()) }
                    }
                    .buttonStyle(GlassPressButtonStyle())
                }
            }
        }
        .padding(14)
        .background { SonicoveSurface(shape: RoundedRectangle(cornerRadius: 24, style: .continuous)) }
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
