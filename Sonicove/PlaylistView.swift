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
                        // 参考视频：大封面标题区 → 全部播放 / 随机 → 说明 → 搜索 → 曲目数 + 批量下载
                        playlistHero
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets())
                        playAndShuffleRow
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        if !trimmedDescription.isEmpty {
                            descriptionBlock
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }
                        searchRow
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        countAndDownloadRow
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
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private var trimmedDescription: String {
        playlist.playlistDescription.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - 头部：封面 + 歌单名 + 平台 + 首数 / 播放量

    private var playlistHero: some View {
        VStack(spacing: 14) {
            CoverImage(url: playlist.coverURL, size: 168, cornerRadius: 16)
                .shadow(color: .black.opacity(0.28), radius: 18, y: 10)
            VStack(spacing: 6) {
                Text(playlist.name)
                    .font(SonicoveFont.appFont(24, .bold))
                    .foregroundStyle(Color.sonicoveLabel)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                Text(platformName)
                    .font(SonicoveFont.appFont(13, .semibold))
                    .foregroundStyle(Color.sonicoveLabel.opacity(0.72))
                HStack(spacing: 6) {
                    Text(sonicoveSongCountText(displayedTracks.count))
                    if playlist.playCount > 0 {
                        Text("·")
                        Text(formatPlaylistPlayCount(playlist.playCount) + " 次播放")
                    }
                }
                .font(SonicoveFont.appFont(12))
                .foregroundStyle(Color.sonicoveComment)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 18)
        .padding(.bottom, 4)
    }

    private var platformName: String {
        switch playlist.source {
        case .netease: return "网易云音乐"
        case .qq: return "QQ音乐"
        case .kugou: return "酷狗音乐"
        case .kuwo: return "酷我音乐"
        case .migu: return "咪咕音乐"
        }
    }

    // MARK: - 全部播放 + 随机播放

    private var playAndShuffleRow: some View {
        HStack(spacing: 12) {
            Button {
                SonicoveHaptics.tap()
                guard !displayedTracks.isEmpty else { return }
                player.play(songs: displayedTracks, startAt: 0)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 15, weight: .bold))
                    Text(sonicoveLocalized("全部播放", "Play all"))
                        .font(SonicoveFont.appFont(16, .bold))
                }
                .foregroundStyle(Color.sonicoveBackground)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background { Capsule().fill(Color.sonicoveLabel) }
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.97))
            .disabled(displayedTracks.isEmpty)

            Button {
                SonicoveHaptics.tap()
                guard !displayedTracks.isEmpty else { return }
                player.play(songs: displayedTracks, startAt: Int.random(in: 0..<displayedTracks.count))
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                    .frame(width: 50, height: 50)
                    .background { SonicoveGlass(shape: Circle(), forceLiquid: true) }
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.94))
            .disabled(displayedTracks.isEmpty)
        }
        .padding(.horizontal, 4)
    }

    // MARK: - 简介

    private var descriptionBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(trimmedDescription)
                .font(SonicoveFont.appFont(12))
                .foregroundStyle(Color.sonicoveComment)
                .lineLimit(descriptionExpanded ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
            if trimmedDescription.count > 40 {
                Button {
                    SonicoveHaptics.select()
                    withAnimation(.easeInOut(duration: 0.2)) {
                        descriptionExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 2) {
                        Text(descriptionExpanded
                             ? sonicoveLocalized("收起", "Collapse")
                             : sonicoveLocalized("展开", "More"))
                        Image(systemName: descriptionExpanded ? "chevron.up" : "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                    }
                    .font(SonicoveFont.appFont(12, .semibold))
                    .foregroundStyle(Color.sonicoveComment.opacity(0.85))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
    }

    // MARK: - 搜索 + 排序

    private var searchRow: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.sonicoveComment)
                TextField(sonicoveLocalized("搜索歌单内歌曲", "Search songs in playlist"), text: $searchText)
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
            .padding(.horizontal, 12)
            .frame(height: 42)
            .background { Capsule().fill(Color.sonicoveLabel.opacity(0.06)) }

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
                        .frame(width: 42, height: 42)
                        .background { SonicoveGlass(shape: Circle()) }
                }
                .buttonStyle(GlassPressButtonStyle())
            }
        }
        .padding(.horizontal, 4)
    }

    // MARK: - 曲目数 + 批量下载

    private var countAndDownloadRow: some View {
        HStack(spacing: 8) {
            Text("\(displayedTracks.count) 首歌曲")
                .font(SonicoveFont.appFont(13, .semibold))
                .foregroundStyle(Color.sonicoveComment)
            Spacer(minLength: 8)
            Button {
                SonicoveHaptics.tap()
                showDownload = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                    Text("批量下载")
                        .font(SonicoveFont.appFont(13, .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background { Capsule().fill(Color.sonicoveAmber) }
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.96))
            .disabled(displayedTracks.isEmpty)
        }
        .padding(.horizontal, 8)
        .sheet(isPresented: $showDownload) {
            DownloadSheet(songs: playlistSongsForDownload, title: playlist.name)
        }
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
