//
//  QishuiDiscoverView.swift
//  Sonicove
//
//  推荐页（汽水音乐）。
//
//  版面移植自 Coda 的 QishuiHomeView：听歌模式 → 榜单 → 推荐歌单。
//  Sonicove 原有的左上角平台胶囊在这里保留 —— 它就是本页的导航标识，
//  点开可以切换回其他平台，登录入口也挂在同一行右侧。
//

import SwiftUI

struct QishuiDiscoverView: View {
    @EnvironmentObject private var player: PlayerManager
    @EnvironmentObject private var theme: ThemeStore
    @ObservedObject private var account = QishuiAccountStore.shared

    /// true：作为首页「推荐」板块内嵌渲染（不再自带滚动容器与导航标题）。
    var embedded: Bool = false
    /// 宿主的强制刷新令牌；嵌入模式下递增即重新拉取。
    var externalRefreshToken: Int = 0
    /// 非嵌入模式下的关闭回调（保留给独立呈现场景）。
    var onSwitchPlatform: (() -> Void)? = nil

    @State private var scenes: [QishuiListeningScene] = []
    @State private var charts: [Playlist] = []
    @State private var recommended: [Playlist] = []
    @State private var chartSongs: [Song] = []
    @State private var selectedChart: Playlist?
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var showLogin = false
    @State private var refreshToken = UUID()

    private let contentInset: CGFloat = 16

    var body: some View {
        Group {
            if embedded {
                // 首页板块：外层 DiscoverView 已提供滚动视图、导航与平台胶囊
                content
            } else {
                ScrollView {
                    content
                        .padding(.horizontal, contentInset)
                        .padding(.top, 8)
                }
                .background(GlassBackdrop())
                .navigationTitle(sonicoveLocalized("推荐", "Recommend"))
                .navigationBarTitleDisplayMode(.inline)
            }
        }
        .task(id: loadKey) { await load() }
        .sheet(isPresented: $showLogin) {
            QishuiLoginSheet()
        }
    }

    /// 内嵌时由宿主的刷新令牌驱动，独立呈现时用自己的刷新令牌。
    private var loadKey: String {
        embedded ? "embed-\(externalRefreshToken)" : "solo-\(refreshToken.uuidString)"
    }

    private var content: some View {
        LazyVStack(alignment: .leading, spacing: 22) {
            if embedded {
                accountRow
            } else {
                platformCapsule
            }
            listeningModes
            if !chartSongs.isEmpty {
                chartSection
            }
            if !charts.isEmpty {
                chartsSection
            }
            if !recommended.isEmpty {
                recommendedSection
            }
            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 80)
            }
            if let errorText {
                Text(errorText)
                    .font(SonicoveFont.appFont(12))
                    .foregroundStyle(Color.sonicoveComment)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - 左上角平台胶囊

    private var platformCapsule: some View {
        HStack(spacing: 8) {
            Button {
                onSwitchPlatform?()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "drop.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.sonicoveAmber)
                    Text(sonicoveLocalized("汽水音乐", "Qishui Music"))
                        .font(SonicoveFont.appFont(13, .semibold))
                        .foregroundStyle(Color.sonicoveLabel)
                    if onSwitchPlatform != nil {
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Color.sonicoveComment)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background { SonicoveSurface(shape: Capsule()) }
            }
            .buttonStyle(.plain)

            Spacer(minLength: 8)

            accountButton
        }
    }

    /// 内嵌到首页时只保留账号入口（平台胶囊由首页头部提供）。
    private var accountRow: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            accountButton
        }
    }

    private var accountButton: some View {
            Button {
                if account.isLoggedIn {
                    Task { await account.refreshProfile() }
                } else {
                    showLogin = true
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: account.isLoggedIn ? "person.crop.circle.fill" : "person.crop.circle")
                        .font(.system(size: 13, weight: .semibold))
                    Text(account.isLoggedIn
                         ? (account.nickname.isEmpty ? sonicoveLocalized("已登录", "Signed in") : account.nickname)
                         : sonicoveLocalized("登录", "Sign in"))
                        .font(SonicoveFont.appFont(12.5, .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(Color.sonicoveLabel)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background { SonicoveSurface(shape: Capsule()) }
            }
            .buttonStyle(.plain)
    }

    // MARK: - 听歌模式

    @ViewBuilder
    private var listeningModes: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: sonicoveLocalized("听歌模式", "Listening modes"))
            if account.isLoggedIn {
                let items = scenes.isEmpty ? QishuiListeningScene.preferences : scenes
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: 10)], spacing: 10) {
                    ForEach(items) { scene in
                        Button {
                            Task { await playScene(scene) }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Image(systemName: "waveform")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(Color.sonicoveAmber)
                                Text(scene.title)
                                    .font(SonicoveFont.appFont(13, .semibold))
                                    .foregroundStyle(Color.sonicoveLabel)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background { SonicoveGlass(shape: RoundedRectangle(cornerRadius: 16, style: .continuous)) }
                        }
                        .buttonStyle(GlassPressButtonStyle(scale: 0.97))
                    }
                }
            } else {
                loginPrompt
            }
        }
    }

    private var loginPrompt: some View {
        Button {
            showLogin = true
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(sonicoveLocalized("登录后可按口味连续推荐", "Sign in to get personal feeds"))
                    .font(SonicoveFont.appFont(13, .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                Text(sonicoveLocalized("听歌模式会根据你的口味连续推荐，需登录汽水音乐账号", "Listening modes need a Qishui account"))
                    .font(SonicoveFont.appFont(11))
                    .foregroundStyle(Color.sonicoveComment)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background { SonicoveGlass(shape: RoundedRectangle(cornerRadius: 18, style: .continuous)) }
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.98))
    }

    // MARK: - 榜单

    private var chartSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(
                title: selectedChart?.name ?? sonicoveLocalized("汽水热歌", "Qishui charts"),
                trailing: sonicoveLocalized("刷新", "Refresh")
            ) {
                refreshToken = UUID()
            }
            ForEach(Array(chartSongs.prefix(20).enumerated()), id: \.element.identityKey) { index, song in
                Button {
                    player.play(songs: chartSongs, startAt: index)
                    SonicoveHaptics.tap()
                } label: {
                    HStack(spacing: 10) {
                        Text("\(index + 1)")
                            .font(SonicoveFont.appFont(12, .medium))
                            .foregroundStyle(Color.sonicoveComment)
                            .frame(width: 22, alignment: .trailing)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(song.name)
                                .font(SonicoveFont.appFont(13.5, .medium))
                                .foregroundStyle(Color.sonicoveLabel)
                                .lineLimit(1)
                            Text(song.artists)
                                .font(SonicoveFont.appFont(11))
                                .foregroundStyle(Color.sonicoveComment)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        Text(song.formattedDuration)
                            .font(SonicoveFont.appFont(11))
                            .foregroundStyle(Color.sonicoveComment)
                    }
                    .padding(.vertical, 5)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var chartsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: sonicoveLocalized("榜单", "Charts"))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(charts) { chart in
                        Button {
                            Task { await loadChart(chart) }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                cover(chart.coverURL)
                                    .frame(width: 132, height: 132)
                                Text(chart.name)
                                    .font(SonicoveFont.appFont(12.5, .medium))
                                    .foregroundStyle(Color.sonicoveLabel)
                                    .lineLimit(2)
                                    .frame(width: 132, alignment: .leading)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - 推荐歌单

    private var recommendedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: sonicoveLocalized("推荐歌单", "Recommended playlists"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: 12)], spacing: 14) {
                ForEach(recommended) { list in
                    Button {
                        Task { await loadPlaylist(list) }
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            cover(list.coverURL)
                                .aspectRatio(1, contentMode: .fit)
                            Text(list.name)
                                .font(SonicoveFont.appFont(12.5, .medium))
                                .foregroundStyle(Color.sonicoveLabel)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text("\(list.trackCount) \(sonicoveLocalized("首", "tracks"))")
                                .font(SonicoveFont.appFont(10.5))
                                .foregroundStyle(Color.sonicoveComment)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func cover(_ url: URL?) -> some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        placeholderCover
                    }
                }
            } else {
                placeholderCover
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var placeholderCover: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.primary.opacity(0.08))
            .overlay {
                Image(systemName: "music.note")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.sonicoveComment)
            }
    }

    // MARK: - 数据

    private func load() async {
        isLoading = true
        errorText = nil
        defer { isLoading = false }

        do {
            charts = try await QishuiService.charts()
            if let first = charts.first {
                await loadChart(first)
            }
        } catch is CancellationError {
            return
        } catch {
            errorText = error.localizedDescription
        }

        recommended = (try? await QishuiService.recommendedPlaylists(limit: 12)) ?? []

        if account.isLoggedIn {
            scenes = (try? await QishuiService.listeningScenes()) ?? []
        } else {
            scenes = []
        }
    }

    private func loadChart(_ chart: Playlist) async {
        selectedChart = chart
        chartSongs = (try? await QishuiService.chartSongs(id: chart.id, limit: 30)) ?? []
    }

    private func loadPlaylist(_ list: Playlist) async {
        // 汽水歌单通过原始 playlistID + type 拉取；这里用稳定 ID 反查。
        guard let rawID = list.qishuiPlaylistID, !rawID.isEmpty else {
            errorText = sonicoveLocalized("这个歌单缺少汽水原始 ID", "Missing playlist id")
            return
        }
        let songs = (try? await QishuiService.playlistSongs(playlistID: rawID, type: 4)) ?? []
        guard !songs.isEmpty else {
            errorText = sonicoveLocalized("这个歌单暂时读不到歌曲", "No tracks available")
            return
        }
        player.play(songs: songs, startAt: 0)
        SonicoveHaptics.success()
    }

    private func playScene(_ scene: QishuiListeningScene) async {
        do {
            let page = try await QishuiService.sceneFirstPage(scene)
            guard !page.songs.isEmpty else {
                errorText = sonicoveLocalized("这个听歌模式暂时没有返回歌曲", "No tracks returned")
                return
            }
            player.play(songs: page.songs, startAt: 0)
            SonicoveHaptics.success()
        } catch {
            errorText = error.localizedDescription
        }
    }
}
