import SwiftUI
import UIKit

// MARK: - 本地音乐库区块（音乐库页面顶部：本机歌单，可新建 / 播放 / 添加歌曲）

struct LocalMusicSection: View {
    fileprivate enum SyncTarget: String, CaseIterable, Identifiable {
        case netease = "网易云音乐"
        case qq = "QQ音乐"
        case kugou = "酷狗音乐"

        var id: String { rawValue }
    }

    @ObservedObject private var store = LocalLibraryStore.shared
    @EnvironmentObject private var player: PlayerManager
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var favorites: FavoritesStore
    @EnvironmentObject private var theme: ThemeStore
    @AppStorage("sonicove.language") private var languageRaw = AppLanguage.chinese.rawValue

    @State private var showCreate = false
    @State private var showPlaylistOrder = false
    @State private var showImport = false
    @State private var newName = ""
    @State private var selected: LocalPlaylist?
    @State private var syncing = false
    @State private var syncMessage = ""
    @State private var showSyncPicker = false
    @State private var showLikedSongs = false
    @State private var selectedSyncTargets: Set<SyncTarget> = []

    /// 我喜欢的音乐（红心收藏，本机保存，登录网易云后同步）
    private var favoritesCard: some View {
        Button {
            SonicoveHaptics.tap()
            showLikedSongs = true
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.95, green: 0.33, blue: 0.31), Color(red: 0.85, green: 0.16, blue: 0.19)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 58, height: 58)
                    Image(systemName: "heart.fill")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("我喜欢的音乐")
                        .font(SonicoveFont.appFont(16, .semibold))
                        .foregroundStyle(Color.sonicoveLabel)
                        .lineLimit(1)
                    Text("红心歌曲保存在本机，登录网易云可同步")
                        .font(SonicoveFont.appFont(12))
                        .foregroundStyle(Color.sonicoveComment)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.sonicoveComment.opacity(0.55))
            }
            .padding(14)
            .background { SonicoveSurface(shape: RoundedRectangle(cornerRadius: 20, style: .continuous)) }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .sonicoveCardShadow(radius: 8, y: 3)
        }
        .buttonStyle(.plain)
    }

    /// 空态：中间图标 + 说明 + 导入歌单红色胶囊按钮
    private var emptyLocalState: some View {
        VStack(spacing: 12) {
            Image(systemName: "music.note.list")
                .font(.system(size: 54, weight: .light))
                .foregroundStyle(Color.sonicoveComment.opacity(0.5))
            Text("还没有本地歌单")
                .font(SonicoveFont.appFont(17, .semibold))
                .foregroundStyle(Color.sonicoveLabel)
            Text("可以导入其他音乐软件的歌单，或在歌曲页面点「加入歌单」")
                .font(SonicoveFont.appFont(12))
                .foregroundStyle(Color.sonicoveComment)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 26)
            Button {
                SonicoveHaptics.tap()
                showImport = true
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: 14, weight: .semibold))
                    Text("导入歌单")
                        .font(SonicoveFont.appFont(15, .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background { Capsule().fill(Color.sonicoveAmber) }
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.96))
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    /// 本地歌单列表（与参考图一致的整块卡片）
    private var localPlaylistList: some View {
        VStack(spacing: 0) {
            ForEach(store.playlists) { playlist in
                Button {
                    selected = playlist
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(LinearGradient(colors: [Color.sonicoveAmber.opacity(0.75), Color.sonicoveAmber.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 56, height: 56)
                            Image(systemName: "music.note.list")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(playlist.name)
                                .font(SonicoveFont.appFont(15, .medium))
                                .foregroundStyle(Color.sonicoveLabel)
                                .lineLimit(1)
                            Text(sonicoveLocalSongCountText(playlist.songs.count))
                                .font(SonicoveFont.appFont(12))
                                .foregroundStyle(Color.sonicoveComment)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.sonicoveComment.opacity(0.6))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button {
                        store.movePlaylist(id: playlist.id, offset: -1)
                    } label: {
                        Label("移到前面", systemImage: "arrow.up")
                    }
                    Button {
                        store.movePlaylist(id: playlist.id, offset: 1)
                    } label: {
                        Label("移到后面", systemImage: "arrow.down")
                    }
                    Button(role: .destructive) {
                        SonicoveHaptics.tap()
                        store.deletePlaylist(id: playlist.id)
                        ToastCenter.shared.show("已删除本地歌单")
                    } label: {
                        Label("删除歌单", systemImage: "trash")
                    }
                }
                Divider().overlay(Color.sonicoveComment.opacity(0.12))
            }
        }
        .padding(.vertical, 6)
        .background { SonicoveSurface(shape: RoundedRectangle(cornerRadius: 22, style: .continuous)) }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .sonicoveCardShadow(radius: 8, y: 3)
    }

    /// 同步 / 排序等次要入口，收成一行小胶囊，不抢主视觉
    private var secondaryActions: some View {
        HStack(spacing: 10) {
            GlassButton(
                title: syncing ? "正在同步歌单…" : "一键同步歌单",
                systemName: "arrow.triangle.2.circlepath"
            ) {
                showSyncPicker = true
            }
            .disabled(syncing)
            Button {
                SonicoveHaptics.tap()
                showPlaylistOrder = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 12, weight: .semibold))
                    Text("排序")
                        .font(SonicoveFont.appFont(13, .medium))
                }
                .foregroundStyle(Color.sonicoveComment)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background { SonicoveGlass(shape: Capsule()) }
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
        }
    }

    private var emptyLocalPlaylistText: String {
        if languageRaw == AppLanguage.english.rawValue {
            return "No local playlists yet\nCreate a playlist and save favorite songs on this device"
        }
        return "还没有本地歌单\n新建一个歌单，把喜欢的歌曲收藏到本机"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            favoritesCard
            if store.playlists.isEmpty {
                emptyLocalState
            } else {
                localPlaylistList
            }
            if !syncMessage.isEmpty {
                Text(syncMessage)
                    .font(SonicoveFont.appFont(12, .medium))
                    .foregroundStyle(Color.sonicoveSage)
            }
            if !store.playlists.isEmpty {
                secondaryActions
            }
        }
        .sheet(isPresented: $showLikedSongs) {
            LikedSongsSheet()
                .environmentObject(player)
                .environmentObject(favorites)
                .environmentObject(theme)
        }
        .alert("新建本地歌单", isPresented: $showCreate) {
            TextField("歌单名称", text: $newName)
            Button("创建") {
                let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                let playlist = store.createPlaylist(name: name)
                selected = playlist
                newName = ""
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("本地歌单保存在设备上，覆盖安装不会丢失，不依赖平台账号")
        }
        .sheet(isPresented: $showImport) {
            PlaylistImportSheet()
                .environmentObject(theme)
                .environmentObject(player)
        }
        .sheet(isPresented: $showSyncPicker) {
            SyncPlatformPicker(
                selectedTargets: $selectedSyncTargets,
                onCancel: {
                    showSyncPicker = false
                },
                onConfirm: {
                    let targets = selectedSyncTargets
                    showSyncPicker = false
                    Task { await sync(targets: targets) }
                }
            )
        }
        .sheet(isPresented: $showPlaylistOrder) {
            LocalPlaylistOrderSheet()
                .environmentObject(theme)
        }
        .sheet(item: $selected) { playlist in
            LocalPlaylistDetailSheet(playlistID: playlist.id)
                .environmentObject(player)
                .environmentObject(auth)
        }
    }

    private func sync(targets: Set<SyncTarget>) async {
        guard !syncing else { return }
        guard targets.count >= 2 else {
            ToastCenter.shared.show("至少选择两个平台")
            return
        }
        syncing = true
        syncMessage = ""
        var songs: [Song] = []
        var details: [String] = []
        if targets.contains(.netease), let user = auth.user, auth.isLoggedIn {
            do {
                let lists = try await NetEaseAPI.shared.userPlaylists(uid: user.uid)
                let liked = lists.first { list in
                    let name = list.name.replacingOccurrences(of: " ", with: "")
                    return name.contains("喜欢") || name.contains("我喜欢")
                }
                if let liked {
                    let neteaseSongs = try await NetEaseAPI.shared.playlistTracks(id: liked.id)
                    songs.append(contentsOf: neteaseSongs)
                    details.append(platformSongCount("网易云", neteaseSongs.count))
                } else {
                    details.append(NSLocalizedString("网易云未找到喜欢歌单", comment: ""))
                }
            } catch {
                SonicoveLogger.shared.log("三平台同步：网易云失败 \(error.localizedDescription)", level: .error)
                details.append(NSLocalizedString("网易云请求失败", comment: ""))
            }
        } else if targets.contains(.netease) {
            details.append(NSLocalizedString("网易云未登录", comment: ""))
        }
        if targets.contains(.netease), !favorites.neteaseFavoriteSongs.isEmpty {
            let cachedIDs = Set(songs.filter { $0.source == .netease }.map(\.id))
            let cached = favorites.neteaseFavoriteSongs.filter { !cachedIDs.contains($0.id) }
            songs.append(contentsOf: cached)
            if !cached.isEmpty { details.append(String(format: NSLocalizedString("网易云缓存补充 %d 首", comment: ""), cached.count)) }
        }
        if targets.contains(.qq), QQMusicAuth.shared.isLoggedIn {
            do {
                let qqSongs = try await QQMusicAPI.shared.favoriteSongs(limit: 0)
                songs.append(contentsOf: qqSongs)
                details.append(platformSongCount("QQ音乐", qqSongs.count))
            } catch {
                SonicoveLogger.shared.log("三平台同步：QQ音乐失败 \(error.localizedDescription)", level: .error)
                details.append(NSLocalizedString("QQ音乐请求失败", comment: ""))
            }
        } else if targets.contains(.qq) {
            details.append(NSLocalizedString("QQ音乐未登录", comment: ""))
        }
        if targets.contains(.kugou), KugouMusicAuth.shared.isLoggedIn {
            do {
                let lists = try await KugouMusicAPI.shared.userPlaylists()
                SonicoveLogger.shared.log("三平台同步：酷狗歌单 \(lists.map(\.name).joined(separator: "|"))", level: .info)
                let liked = lists.first { list in
                    let name = list.name.replacingOccurrences(of: " ", with: "")
                    return name.contains("喜欢") || name.contains("收藏") || name.contains("红心")
                }
                if let liked {
                    let kugouSongs = try await KugouMusicAPI.shared.playlistSongs(playlist: liked)
                    songs.append(contentsOf: kugouSongs)
                    details.append(platformSongCount("酷狗音乐", kugouSongs.count))
                } else {
                    details.append(NSLocalizedString("酷狗音乐未找到喜欢歌单", comment: ""))
                }
            } catch {
                SonicoveLogger.shared.log("三平台同步：酷狗音乐失败 \(error.localizedDescription)", level: .error)
                details.append(NSLocalizedString("酷狗音乐请求失败", comment: ""))
            }
        } else if targets.contains(.kugou) {
            details.append(NSLocalizedString("酷狗音乐未登录", comment: ""))
        }
        var unique: [Song] = []
        var seen = Set<String>()
        for song in songs where seen.insert(song.identityKey).inserted { unique.append(song) }
        let playlistName: String
        playlistName = targets
            .sorted { $0.rawValue < $1.rawValue }
            .map(\.rawValue)
            .joined(separator: " + ") + "喜欢"
        let added = store.syncSongs(unique, intoPlaylistNamed: playlistName)
        syncing = false
        syncMessage = details.joined(separator: NSLocalizedString("，", comment: "")) + String(format: NSLocalizedString("；合计 %d 首", comment: ""), unique.count)
        ToastCenter.shared.show(unique.isEmpty ? NSLocalizedString("没有获取到该平台的喜欢歌曲", comment: "") : String(format: NSLocalizedString("已同步 %d 首，新增 %d 首到本地歌单“%@”", comment: ""), unique.count, added, playlistName))
    }

    private func platformSongCount(_ platform: String, _ count: Int) -> String {
        String(format: NSLocalizedString("%@ %d 首", comment: ""), NSLocalizedString(platform, comment: ""), count)
    }
}

private struct LocalPlaylistOrderSheet: View {
    @ObservedObject private var store = LocalLibraryStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var editMode: EditMode = .active

    var body: some View {
        SonicoveNavigationStack {
            List {
                ForEach(store.playlists) { playlist in
                    HStack(spacing: 12) {
                        Image(systemName: "music.note.list")
                            .foregroundStyle(Color.sonicoveAmber)
                        Text(playlist.name)
                            .foregroundStyle(Color.sonicoveLabel)
                        Spacer()
                        Text(sonicoveLocalSongCountText(playlist.songs.count))
                            .font(SonicoveFont.appFont(12))
                            .foregroundStyle(Color.sonicoveComment)
                    }
                }
                .onMove { offsets, destination in
                    store.movePlaylists(from: offsets, to: destination)
                }
            }
            .environment(\.editMode, $editMode)
            .listStyle(.plain)
            .sonicoveScrollContentBackgroundHidden()
            .navigationTitle("歌单排序")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

fileprivate struct SyncPlatformPicker: View {
    @Binding var selectedTargets: Set<LocalMusicSection.SyncTarget>
    let onCancel: () -> Void
    let onConfirm: () -> Void

    private var canConfirm: Bool {
        selectedTargets.count >= 2
    }

    var body: some View {
        SonicoveNavigationStack {
            List {
                Section {
                    ForEach(LocalMusicSection.SyncTarget.allCases) { target in
                        Toggle(isOn: Binding(
                            get: { selectedTargets.contains(target) },
                            set: { isSelected in
                                if isSelected {
                                    selectedTargets.insert(target)
                                } else {
                                    selectedTargets.remove(target)
                                }
                            }
                        )) {
                            Label(target.rawValue, systemImage: icon(for: target))
                        }
                    }
                } header: {
                    Text("同步平台")
                } footer: {
                    Text(LocalizedStringKey(canConfirm ? "所选平台的喜欢歌曲会合并到同一个本地歌单。" : "至少选择两个平台。"))
                }
            }
            .navigationTitle("一键同步歌单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("开始同步", action: onConfirm)
                        .disabled(!canConfirm)
                }
            }
        }
        .onAppear {
            selectedTargets = []
        }
        .modifier(SonicoveSheetModifier(detents: [.fraction(0.5)], dragIndicator: true))
    }

    private func icon(for target: LocalMusicSection.SyncTarget) -> String {
        switch target {
        case .netease: return "music.note"
        case .qq: return "q.circle"
        case .kugou: return "dog"
        }
    }
}

// MARK: - 本地歌单详情（播放全部 / 单曲播放 / 移除歌曲 / 添加歌曲）

struct LocalPlaylistDetailSheet: View {

    /// 当前页面可下载的歌曲（与「播放全部」使用同一份列表）
    private var playlistSongsForDownload: [Song] { visibleSongs.map(\.element) }

    @ObservedObject private var store = LocalLibraryStore.shared
    @EnvironmentObject private var player: PlayerManager
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.dismiss) private var dismiss

    let playlistID: UUID

    @State private var showSearchAdd = false
    @State private var showRename = false
    @State private var renameText = ""
    @State private var playlistSearchText = ""
    @State private var multiSelectMode = false
    @State private var selectedSongKeys: Set<String> = []
    @State private var showAddSelectedDestination = false
    @State private var exportFile: ShareFileItem?
    @State private var showDownloadSheet = false

    private var playlist: LocalPlaylist? {
        store.playlists.first { $0.id == playlistID }
    }

    private var visibleSongs: [(offset: Int, element: Song)] {
        guard let playlist else { return [] }
        let keyword = playlistSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let songs = Array(playlist.songs.enumerated())
        guard !keyword.isEmpty else { return songs }
        return songs.filter { _, song in
            song.name.lowercased().contains(keyword)
                || song.artists.lowercased().contains(keyword)
                || song.album.lowercased().contains(keyword)
        }
    }

    /// 本地歌单头部：与在线歌单一致（歌名 + 来源 + 首数，居中）
    @ViewBuilder
    private func localPlaylistHeader(_ playlist: LocalPlaylist) -> some View {
        VStack(spacing: 5) {
            Text(playlist.name)
                .font(SonicoveFont.appFont(22, .semibold))
                .foregroundStyle(Color.sonicoveLabel)
                .multilineTextAlignment(.center)
                .lineLimit(3)
            Text("本地歌单")
                .font(SonicoveFont.appFont(14, .medium))
                .foregroundStyle(Color.sonicoveComment)
            Text(sonicoveLocalSongCountText(playlist.songs.count))
                .font(SonicoveFont.appFont(12))
                .foregroundStyle(Color.sonicoveComment.opacity(0.8))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    /// 三个圆钮：随机 / 播放 / 添加（与在线歌单一致）
    @ViewBuilder
    private func localActionRow(_ playlist: LocalPlaylist) -> some View {
        HStack(spacing: 14) {
            Button {
                SonicoveHaptics.tap()
                let songs = visibleSongs.map(\.element)
                guard !songs.isEmpty else { return }
                player.play(songs: songs.shuffled(), startAt: 0)
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                    .frame(width: 50, height: 50)
                    .background { SonicoveGlass(shape: Circle(), forceLiquid: true) }
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.94))
            .disabled(playlist.songs.isEmpty)

            Button {
                SonicoveHaptics.tap()
                let songs = visibleSongs.map(\.element)
                guard !songs.isEmpty else { return }
                player.play(songs: songs, startAt: 0)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 16, weight: .bold))
                    Text("播放")
                        .font(SonicoveFont.appFont(17, .semibold))
                }
                .foregroundStyle(Color.sonicoveBackground)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(Capsule().fill(Color.sonicoveLabel))
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.97))
            .disabled(playlist.songs.isEmpty)

            Button {
                SonicoveHaptics.tap()
                showSearchAdd = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                    .frame(width: 50, height: 50)
                    .background { SonicoveGlass(shape: Circle(), forceLiquid: true) }
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.94))
            .accessibilityLabel("添加歌曲")
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    /// 歌单头部：封面 + 歌名 + 首数与平台 + 「全部播放」白色胶囊（参考视频布局）
    @ViewBuilder
    private func playlistHeader(_ playlist: LocalPlaylist) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.sonicoveAmber.opacity(0.85), Color.sonicoveAmber.opacity(0.4)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 96, height: 96)
                    Image(systemName: "music.note.list")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(playlist.name)
                        .font(SonicoveFont.appFont(20, .bold))
                        .foregroundStyle(Color.sonicoveLabel)
                        .lineLimit(2)
                    Text("本地歌单")
                        .font(SonicoveFont.appFont(12, .medium))
                        .foregroundStyle(Color.sonicoveComment)
                    Text(sonicoveLocalSongCountText(playlist.songs.count))
                        .font(SonicoveFont.appFont(12))
                        .foregroundStyle(Color.sonicoveComment)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 4)
    }

    var body: some View {
        SonicoveNavigationStack {
            ZStack {
                GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
                Group {
                if let playlist {
                    List {
                        Section {
                            localPlaylistHeader(playlist)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                            localActionRow(playlist)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                            SongListToolbar(
                                searchText: $playlistSearchText,
                                prompt: "搜索歌单内歌曲",
                                isBookmarked: false,
                                onBookmark: {}
                            )
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            HStack(spacing: 8) {
                                Text("\(visibleSongs.count) 首歌曲")
                                    .font(SonicoveFont.appFont(13, .semibold))
                                    .foregroundStyle(Color.sonicoveComment)
                                Spacer(minLength: 8)
                                Button {
                                    SonicoveHaptics.tap()
                                    showDownloadSheet = true
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "arrow.down.circle.fill")
                                            .font(.system(size: 14, weight: .semibold))
                                        Text("批量下载")
                                            .font(SonicoveFont.appFont(13, .semibold))
                                    }
                                    .foregroundStyle(Color.sonicoveAmber)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(Capsule().fill(Color.sonicoveAmber.opacity(0.16)))
                                }
                                .buttonStyle(GlassPressButtonStyle(scale: 0.96))
                                .disabled(playlistSongsForDownload.isEmpty)
                            }
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        }
                        Section {
                            if visibleSongs.isEmpty {
                                EmptyStateView(icon: "magnifyingglass", text: "没有找到匹配歌曲")
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                            } else {
                                ForEach(visibleSongs, id: \.element.identityKey) { index, song in
                                    if multiSelectMode {
                                        HStack(spacing: 10) {
                                            Image(systemName: selectedSongKeys.contains(song.identityKey) ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 20, weight: .semibold))
                                                .foregroundStyle(selectedSongKeys.contains(song.identityKey) ? Color.sonicoveAmber : Color.sonicoveComment)
                                            SongCell(song: song, glassRow: true) {
                                                toggleSelection(song)
                                            }
                                        }
                                        .contentShape(Rectangle())
                                        .onTapGesture {
                                            toggleSelection(song)
                                        }
                                        .listRowBackground(Color.clear)
                                        .listRowSeparator(.hidden)
                                    } else {
                                        SongCell(song: song, glassRow: true, playbackContext: playlist.songs, playbackIndex: index) {
                                            player.play(songs: playlist.songs, startAt: index)
                                        }
                                        .listRowBackground(Color.clear)
                                        .listRowSeparator(.hidden)
                                        .swipeActions(edge: .trailing) {
                                            Button(role: .destructive) {
                                                SonicoveHaptics.tap()
                                                store.removeSong(playlistID: playlistID, songIdentity: song.identityKey)
                                            } label: {
                                                Label("移除", systemImage: "trash")
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .sonicoveScrollContentBackgroundHidden()
                    .listStyle(.plain)
                    .searchable(text: $playlistSearchText, placement: .navigationBarDrawer(displayMode: .always), prompt: LocalizedStringKey("搜索本地歌单歌曲"))
                } else {
                    EmptyStateView(icon: "music.note.list", text: "歌单不存在或已删除")
                }
            }
            }
            .navigationTitle(playlist?.name ?? "本地歌单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            multiSelectMode.toggle()
                            if !multiSelectMode {
                                selectedSongKeys.removeAll()
                            }
                        } label: {
                            Label(multiSelectMode ? "退出多选" : "多选编辑", systemImage: multiSelectMode ? "xmark.circle" : "checklist")
                        }
                        if multiSelectMode {
                            Button {
                                copyAllSongTitles()
                            } label: {
                                Label("复制全部歌名", systemImage: "doc.on.doc")
                            }
                            Button {
                                exportPlaylistAsText()
                            } label: {
                                Label("导出 TXT", systemImage: "square.and.arrow.up")
                            }
                            Button(role: .destructive) {
                                removeSelectedSongs()
                            } label: {
                                Label("移除选中歌曲", systemImage: "trash")
                            }
                            .disabled(selectedSongKeys.isEmpty)
                            Button {
                                showAddSelectedDestination = true
                            } label: {
                                Label("添加到其他本地歌单", systemImage: "folder.badge.plus")
                            }
                            .disabled(selectedSongKeys.isEmpty || !hasOtherPlaylist)
                        }
                        Button {
                            if let song = player.currentSong {
                                store.addSong(song, to: playlistID)
                                SonicoveHaptics.success()
                                ToastCenter.shared.show("已加入本地歌单")
                            } else {
                                ToastCenter.shared.show("当前没有播放中的歌曲")
                            }
                        } label: {
                            Label("添加当前播放歌曲", systemImage: "plus.circle")
                        }
                        Button {
                            showSearchAdd = true
                        } label: {
                            Label("搜索添加歌曲", systemImage: "magnifyingglass")
                        }
                        Button {
                            renameText = playlist?.name ?? ""
                            showRename = true
                        } label: {
                            Label("重命名歌单", systemImage: "pencil")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 17, weight: .semibold))
                    }
                }
            }
        }
        .sheet(isPresented: $showDownloadSheet) {
            DownloadSheet(songs: playlistSongsForDownload, title: playlist?.name ?? "本地歌单")
        }
        .sheet(isPresented: $showSearchAdd) {
            LocalSearchAddSheet(playlistID: playlistID)
                .environmentObject(player)
                .environmentObject(auth)
        }
        .sheet(item: $exportFile) { item in
            ShareSheet(items: [item.url])
        }
        .alert("重命名歌单", isPresented: $showRename) {
            TextField("歌单名称", text: $renameText)
            Button("保存") {
                let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                store.renamePlaylist(id: playlistID, name: name)
            }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog(
            "添加 \(selectedSongKeys.count) 首歌曲到其他本地歌单",
            isPresented: $showAddSelectedDestination,
            titleVisibility: .visible
        ) {
            ForEach(store.playlists.filter { $0.id != playlistID }) { target in
                Button(target.name) {
                    addSelectedSongs(to: target.id)
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("已选歌曲会复制到目标歌单，当前歌单中的歌曲不会被移除。")
        }
        .modifier(SonicoveSheetModifier(detents: [.medium, .large], dragIndicator: true))
    }

    private var hasOtherPlaylist: Bool {
        store.playlists.contains { $0.id != playlistID }
    }

    private var selectedSongs: [Song] {
        playlist?.songs.filter { selectedSongKeys.contains($0.identityKey) } ?? []
    }

    private func toggleSelection(_ song: Song) {
        SonicoveHaptics.select()
        if selectedSongKeys.contains(song.identityKey) {
            selectedSongKeys.remove(song.identityKey)
        } else {
            selectedSongKeys.insert(song.identityKey)
        }
    }

    private func removeSelectedSongs() {
        guard !selectedSongKeys.isEmpty else { return }
        let count = selectedSongKeys.count
        selectedSongKeys.forEach { key in
            store.removeSong(playlistID: playlistID, songIdentity: key)
        }
        selectedSongKeys.removeAll()
        multiSelectMode = false
        SonicoveHaptics.success()
        ToastCenter.shared.show("已移除 \(count) 首歌曲")
    }

    private func addSelectedSongs(to destinationID: UUID) {
        guard let playlist else { return }
        let songs = playlist.songs.filter { selectedSongKeys.contains($0.identityKey) }
        let added = store.addSongs(songs, to: destinationID)
        selectedSongKeys.removeAll()
        multiSelectMode = false
        SonicoveHaptics.success()
        let targetName = store.playlists.first(where: { $0.id == destinationID })?.name ?? "目标歌单"
        ToastCenter.shared.show(added == songs.count
            ? "已添加 \(added) 首到「\(targetName)」"
            : "已添加 \(added) 首到「\(targetName)」（重复歌曲已跳过）")
    }

    private func copyAllSongTitles() {
        guard let playlist, !playlist.songs.isEmpty else {
            ToastCenter.shared.show("当前歌单没有歌曲")
            return
        }
        UIPasteboard.general.string = playlist.songs.map(\.name).joined(separator: "\n")
        SonicoveHaptics.success()
        ToastCenter.shared.show("已复制全部歌名")
    }

    private func exportPlaylistAsText() {
        guard let playlist, !playlist.songs.isEmpty else {
            ToastCenter.shared.show("当前歌单没有歌曲")
            return
        }
        let lines = playlist.songs.map { song in
            let link = song.officialURL?.absoluteString ?? "无"
            return [
                "平台：\(sourceName(for: song))",
                "歌手：\(song.artists.isEmpty ? "未知" : song.artists)",
                "歌名：\(song.name)",
                "时长：\(song.formattedDuration)",
                "官方链接：\(link)",
            ].joined(separator: "\n")
        }
        let content = lines.joined(separator: "\n\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(playlist.name)-歌曲清单-\(Int(Date().timeIntervalSince1970)).txt")
        do {
            try content.write(to: fileURL, atomically: true, encoding: .utf8)
            exportFile = ShareFileItem(url: fileURL)
        } catch {
            ToastCenter.shared.show("导出失败：\(error.localizedDescription)")
        }
    }

    private func sourceName(for song: Song) -> String {
        switch song.source {
        case .netease: return "网易云音乐"
        case .qq: return "QQ音乐"
        case .kugou: return "酷狗音乐"
        case .kuwo: return "酷我音乐"
        case .migu: return "咪咕音乐"
        }
    }
}

// MARK: - 本地歌单搜索添加（网易云 / QQ 音乐）

struct LocalSearchAddSheet: View {
    @ObservedObject private var store = LocalLibraryStore.shared
    @ObservedObject private var platformPrefs = PlatformPreferenceStore.shared
    @EnvironmentObject private var player: PlayerManager
    @EnvironmentObject private var auth: AuthStore
    @Environment(\.dismiss) private var dismiss

    let playlistID: UUID
    @State private var keyword = ""
    @State private var results: [Song] = []
    @State private var searching = false
    @State private var provider: SearchProvider = .netease
    private var searchProviders: [SearchProvider] { platformPrefs.enabledSearchProviders }
    @State private var task: Task<Void, Never>?

    var body: some View {
        SonicoveNavigationStack {
            VStack(spacing: 0) {
                if #available(iOS 26, *) {
                    NativeSearchBar(
                        text: $keyword,
                        placeholder: sonicoveLocalized("输入歌名搜索", "Search by song title"),
                        onSubmit: { _ in runSearch() }
                    )
                    .frame(height: 46)
                    .padding(12)
                } else {
                    HStack(spacing: 8) {
                        TextField(sonicoveLocalized("输入歌名搜索", "Search by song title"), text: $keyword)
                            .textFieldStyle(.plain)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(Color.sonicoveGlassFill))
                            .submitLabel(.search)
                            .onSubmit { runSearch() }
                        Button {
                            runSearch()
                        } label: {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 38, height: 38)
                                .background(Circle().fill(Color.sonicoveAmber))
                        }
                    }
                    .padding(12)
                }
                Picker("平台", selection: $provider) {
                    ForEach(searchProviders) { p in
                        Text(LocalizedStringKey(p.rawValue)).tag(p)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                if searching {
                    Spacer()
                    ProgressView().tint(Color.sonicoveAmber)
                    Spacer()
                } else if results.isEmpty {
                    Spacer()
                    Text("输入歌名搜索，点击结果加入本地歌单")
                        .font(SonicoveFont.appFont(13))
                        .foregroundStyle(Color.sonicoveComment)
                    Spacer()
                } else {
                    List {
                        ForEach(Array(results.enumerated()), id: \.element.identityKey) { index, song in
                            SongCell(song: song, glassRow: true) {
                                store.addSong(song, to: playlistID)
                                SonicoveHaptics.success()
                                ToastCenter.shared.show("已加入本地歌单")
                            }
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("添加歌曲")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .modifier(SonicoveSheetModifier(detents: [.medium, .large], dragIndicator: true))
        .onAppear {
            provider = platformPrefs.ensureVisible(provider)
        }
        .onReceive(platformPrefs.changes) { _ in
            let next = platformPrefs.ensureVisible(provider)
            if next != provider { provider = next }
        }
    }

    private func runSearch() {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        task?.cancel()
        task = Task {
            searching = true
            defer { if !Task.isCancelled { searching = false } }
            do {
                let songs: [Song]
                switch provider {
                case .netease:
                    songs = try await NetEaseAPI.shared.search(keyword: trimmed, limit: 30)
                case .qq:
                    songs = try await QQMusicAPI.shared.searchSongs(keyword: trimmed)
                case .kugou:
                    songs = try await KugouMusicAPI.shared.searchSongs(keyword: trimmed)
                case .kuwo:
                    songs = try await AdditionalCatalogSearchAPI.searchKuwo(keyword: trimmed, limit: 30)
                case .migu:
                    songs = try await AdditionalCatalogSearchAPI.searchMigu(keyword: trimmed, limit: 30)
                }
                guard !Task.isCancelled else { return }
                results = songs
            } catch {
                guard !Task.isCancelled else { return }
                ToastCenter.shared.show("搜索失败，请稍后再试")
            }
        }
    }

}


// MARK: - 加入本地歌单（播放页入口：选择已创建的本地歌单，或新建并加入）

struct AddToLocalPlaylistSheet: View {
    @ObservedObject private var store = LocalLibraryStore.shared
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.dismiss) private var dismiss

    let song: Song
    @State private var showCreateField = false
    @State private var newName = ""
    @State private var message: String?

    var body: some View {
        let _ = theme.accent
        SonicoveNavigationStack {
            List {
                if store.playlists.isEmpty {
                    Text("还没有本地歌单，先创建一个吧")
                        .foregroundStyle(Color.sonicoveComment)
                } else {
                    Section("选择本地歌单") {
                        ForEach(store.playlists) { playlist in
                            Button {
                                store.addSong(song, to: playlist.id)
                                SonicoveHaptics.success()
                                ToastCenter.shared.show("已加入「\(playlist.name)」")
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(LinearGradient(colors: [Color.sonicoveAmber.opacity(0.75), Color.sonicoveAmber.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                            .frame(width: 40, height: 40)
                                        Image(systemName: "music.note.list")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(.white)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(playlist.name)
                                            .font(SonicoveFont.appFont(15, .medium))
                                            .foregroundStyle(Color.sonicoveLabel)
                                            .lineLimit(1)
                                        Text(sonicoveLocalSongCountText(playlist.songs.count))
                                            .font(SonicoveFont.appFont(11))
                                            .foregroundStyle(Color.sonicoveComment)
                                    }
                                    Spacer()
                                    Image(systemName: "plus.circle.fill")
                                        .font(.system(size: 15))
                                        .foregroundStyle(Color.sonicoveAmber)
                                }
                            }
                        }
                    }
                }

                if showCreateField {
                    Section("新建本地歌单") {
                        TextField("歌单名称", text: $newName)
                            .submitLabel(.done)
                        Button {
                            createAndAdd()
                        } label: {
                            Text("创建并加入")
                                .font(SonicoveFont.appFont(15, .semibold))
                                .foregroundStyle(Color.sonicoveAmber)
                        }
                    }
                } else {
                    Section {
                        Button {
                            showCreateField = true
                        } label: {
                            Label("新建歌单并加入", systemImage: "plus.circle")
                        }
                    }
                }

                if let message {
                    Section {
                        Text(message)
                            .font(SonicoveFont.appFont(13))
                            .foregroundStyle(Color.sonicoveSage)
                    }
                }
            }
            .navigationTitle("加入本地歌单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .modifier(SonicoveSheetModifier(detents: [.medium, .large], dragIndicator: true))
        .onAppear {
            if store.playlists.isEmpty {
                ToastCenter.shared.show(store.addToDefaultFavorites(song))
                SonicoveHaptics.success()
                dismiss()
            }
        }
    }

    private func createAndAdd() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let playlist = store.createPlaylist(name: name)
        store.addSong(song, to: playlist.id)
        SonicoveHaptics.success()
        ToastCenter.shared.show("已创建「\(name)」并加入")
        dismiss()
    }
}

// MARK: - 我喜欢的音乐（红心收藏列表）

struct LikedSongsSheet: View {
    @EnvironmentObject private var player: PlayerManager
    @EnvironmentObject private var favorites: FavoritesStore
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.dismiss) private var dismiss

    /// 三个平台的红心歌曲按 identityKey 去重合并
    private var songs: [Song] {
        var seen = Set<String>()
        let merged = favorites.neteaseFavoriteSongs + favorites.qqFavoriteSongs + favorites.kugouFavoriteSongs
        return merged.filter { seen.insert($0.identityKey).inserted }
    }

    var body: some View {
        SonicoveNavigationStack {
            ZStack {
                GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
                if songs.isEmpty {
                    EmptyStateView(icon: "heart", text: "还没有红心歌曲\n在播放页点红心即可收藏到本机")
                } else {
                    List {
                        ForEach(Array(songs.enumerated()), id: \.element.identityKey) { index, song in
                            SongCell(song: song) {
                                player.play(songs: songs, startAt: index)
                            }
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        }
                    }
                    .sonicoveScrollContentBackgroundHidden()
                    .listStyle(.plain)
                }
            }
            .navigationTitle("我喜欢的音乐")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}


// MARK: - 歌单动作行（全部播放 / 随机 / 批量下载，参考视频）

struct PlaylistActionRow: View {
    let count: Int
    let songs: [Song]
    let onPlay: () -> Void
    let onShuffle: () -> Void

    @State private var showDownload = false

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Button {
                    SonicoveHaptics.tap()
                    onPlay()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 15, weight: .bold))
                        Text("全部播放")
                            .font(SonicoveFont.appFont(16, .bold))
                    }
                    .foregroundStyle(Color.sonicoveBackground)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background { Capsule().fill(Color.sonicoveLabel) }
                }
                .buttonStyle(GlassPressButtonStyle(scale: 0.97))
                .disabled(songs.isEmpty)

                Button {
                    SonicoveHaptics.tap()
                    onShuffle()
                } label: {
                    Image(systemName: "shuffle")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.sonicoveLabel)
                        .frame(width: 48, height: 48)
                        .background { SonicoveGlass(shape: Circle(), forceLiquid: true) }
                }
                .buttonStyle(GlassPressButtonStyle(scale: 0.94))
                .disabled(songs.isEmpty)
            }
            HStack(spacing: 8) {
                Text("\(count) 首歌曲")
                    .font(SonicoveFont.appFont(12, .medium))
                    .foregroundStyle(Color.sonicoveComment)
                Spacer(minLength: 8)
                Button {
                    SonicoveHaptics.tap()
                    showDownload = true
                } label: {
                    // 参考视频：红底白字的「批量下载」胶囊
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text("批量下载")
                            .font(SonicoveFont.appFont(13, .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background { Capsule().fill(Color.sonicoveAmber) }
                }
                .buttonStyle(GlassPressButtonStyle(scale: 0.96))
                .disabled(songs.isEmpty)
            }
        }
        .sheet(isPresented: $showDownload) {
            DownloadSheet(songs: songs, title: "")
        }
    }
}
