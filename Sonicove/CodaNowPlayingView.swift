import SwiftUI
import UIKit
import MediaPlayer

// MARK: - Coda 风格沉浸式播放页（iPhone 竖屏）
//
// 完整移植 Coda（Sources/Coda/Features/Player/NowPlayingView.swift）的竖屏版面：
//   · GPU 封面流动背景（CodaFluidBackground，内联 MSL 实时渲染）
//   · 大封面页 / 歌词页 / 待播清单页 三页切换，封面在两种尺寸之间连带位移
//   · 白字极简控件：拖拽进度条、五键运输、系统音量、底部工具条
//   · 歌词页 3 秒无操作自动收起控件，点歌词空白处再唤出
//
// 依赖 Sonicove 现有 PlayerManager / PlaybackClock；评论与「加到歌单」沿用宿主 sheet。

struct CodaNowPlayingView: View {
    @EnvironmentObject private var player: PlayerManager
    @EnvironmentObject private var clock: PlaybackClock
    @ObservedObject private var localLibrary = LocalLibraryStore.shared
    @ObservedObject private var customCovers = CustomSongCoverStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let song: Song?
    let lyrics: [LyricLine]
    @Binding var showLyrics: Bool
    @Binding var showQueue: Bool
    let onFavorite: () -> Void
    let onComments: () -> Void
    let onSleepTimer: () -> Void
    let onAddToLocalPlaylist: () -> Void
    let onPlayerSettings: () -> Void
    let onArtist: () -> Void
    let onClose: () -> Void

    @State private var coverImage: UIImage?
    @State private var artworkColors = CodaArtworkColors.fallback
    @State private var loadedCoverKey = ""
    /// 歌词页控件是否自动收起（3 秒无操作）
    @State private var controlsCollapsed = false
    /// 每次用户操作递增，用来重置自动收起的计时
    @State private var activityGeneration = 0
    @State private var lyricsScrollRevision = 0
    @State private var lyricsUserScrolling = false
    @Namespace private var artworkNamespace

    private var coverURL: URL? {
        if let song, let custom = customCovers.url(for: song) { return custom }
        return song?.coverURL
    }

    private var isFavorite: Bool {
        guard let song else { return false }
        return localLibrary.containsSong(song)
    }

    private var accent: Color {
        Color(uiColor: artworkColors.primary).opacity(0.95)
    }

    // MARK: 页面

    private enum Page {
        case artwork
        case lyrics
        case queue
    }

    private var page: Page {
        if showQueue { return .queue }
        return showLyrics ? .lyrics : .artwork
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                CodaFluidBackground(
                    artwork: coverImage,
                    artworkKey: loadedCoverKey,
                    colors: artworkColors,
                    playing: player.isPlaying
                )
                .ignoresSafeArea()

                Color.black.opacity(0.12)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                content(size: geo.size)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .environment(\.colorScheme, .dark)
        .task(id: coverURL) { await loadCover() }
        .onChange(of: showLyrics) { newValue in
            if newValue { activityGeneration += 1 }
            lyricsScrollRevision += 1
        }
        .onChange(of: song?.identityKey) { _ in
            lyricsScrollRevision += 1
        }
        .onChange(of: player.isPlaying) { _ in
            if showLyrics { activityGeneration += 1 }
        }
    }

    @ViewBuilder
    private func content(size: CGSize) -> some View {
        VStack(spacing: 0) {
            topBar

            switch page {
            case .artwork:
                artworkPage(size: size)
            case .lyrics:
                lyricsPage(size: size)
            case .queue:
                queuePage(size: size)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: showLyrics)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: showQueue)
    }

    // MARK: 顶栏

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                SonicoveHaptics.tap()
                onClose()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(width: 38, height: 38)
                    .background { Circle().fill(.white.opacity(0.12)) }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("收起播放页"))

            Spacer(minLength: 0)

            VStack(spacing: 2) {
                Text(player.isBuffering ? "加载中…" : (player.isPlaying ? "正在播放" : "已暂停"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.72))
                Text(song?.album ?? "Sonicove")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Menu {
                Button { onFavorite() } label: {
                    Label(isFavorite ? "取消收藏" : "收藏",
                          systemImage: isFavorite ? "heart.fill" : "heart")
                }
                Button { onComments() } label: { Label("评论", systemImage: "text.bubble") }
                Button { onAddToLocalPlaylist() } label: { Label("加到本地歌单", systemImage: "plus.circle") }
                Button { onArtist() } label: { Label("查看歌手", systemImage: "person.crop.circle") }
                Button { onSleepTimer() } label: { Label("定时关闭", systemImage: "moon.zzz") }
                Button { onPlayerSettings() } label: { Label("播放器设置", systemImage: "slider.horizontal.3") }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(width: 38, height: 38)
                    .background { Circle().fill(.white.opacity(0.12)) }
            }
            .accessibilityLabel(Text("更多操作"))
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
    }

    // MARK: 大封面页

    private func artworkPage(size: CGSize) -> some View {
        let inset: CGFloat = 24
        let controlsWidth = max(0, min(size.width - inset * 2 - 16, 420))
        let metrics = CodaControlMetrics(width: controlsWidth)
        let controlsHeight = metrics.progressHeight + metrics.progressGap
            + metrics.transportHeight + metrics.transportGap
            + metrics.volumeHeight + metrics.utilityGap + metrics.utilityHeight
        let coverSide = max(0, min(controlsWidth, size.height - controlsHeight - 190))

        return VStack(spacing: 0) {
            Spacer(minLength: 6)

            artworkCard(side: coverSide, expanded: true)
                .matchedGeometryEffect(id: "artwork", in: artworkNamespace)
                .padding(.bottom, 18)

            trackInfoRow(width: controlsWidth)
                .padding(.bottom, 10)

            Spacer(minLength: 8)

            controlsBlock(width: controlsWidth, metrics: metrics, collapsed: false)
                .padding(.bottom, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: 歌词 / 队列页

    private func lyricsPage(size: CGSize) -> some View {
        let inset: CGFloat = 24
        let controlsWidth = max(0, min(size.width - inset * 2 - 16, 420))
        let metrics = CodaControlMetrics(width: controlsWidth)

        return VStack(spacing: 8) {
            panelHeader(width: controlsWidth)

            CodaLyricsColumn(
                lyrics: lyrics,
                isPlaying: player.isPlaying,
                scrollRevision: lyricsScrollRevision,
                userScrolling: $lyricsUserScrolling,
                onSeek: { line in
                    player.seekPrecisely(to: LyricTiming.seekTime(for: line))
                    lyricsScrollRevision += 1
                    revealControls()
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            controlsBlock(width: controlsWidth, metrics: metrics, collapsed: controlsCollapsed)
                .padding(.bottom, 8)
                .task(id: activityGeneration) {
                    guard showLyrics, player.isPlaying, !controlsCollapsed, !lyricsUserScrolling else { return }
                    do { try await Task.sleep(nanoseconds: 3_000_000_000) } catch { return }
                    guard !Task.isCancelled, showLyrics else { return }
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                        controlsCollapsed = true
                    }
                }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if controlsCollapsed { revealControls(); return }
            guard showLyrics, player.isPlaying else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                controlsCollapsed = true
            }
        }
    }

    private func queuePage(size: CGSize) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("待播清单")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                Text("\(player.queue.count) 首")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 10)

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 0) {
                    ForEach(Array(player.queue.enumerated()), id: \.element.identityKey) { index, item in
                        Button {
                            SonicoveHaptics.tap()
                            player.play(songs: player.queue, startAt: index)
                        } label: {
                            HStack(spacing: 12) {
                                Text("\(index + 1)")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.white.opacity(isCurrent(item) ? 0.9 : 0.4))
                                    .frame(width: 24, alignment: .trailing)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                        .font(.system(size: 14.5, weight: isCurrent(item) ? .semibold : .regular))
                                        .foregroundStyle(.white.opacity(isCurrent(item) ? 1 : 0.86))
                                        .lineLimit(1)
                                    Text(item.artists)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.white.opacity(0.5))
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                Text(item.formattedDuration)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.4))
                            }
                            .padding(.horizontal, 24)
                            .padding(.vertical, 9)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.bottom, 40)
            }
        }
    }

    private func isCurrent(_ item: Song) -> Bool {
        item.identityKey == player.currentSong?.identityKey
    }

    // MARK: 面板头部（小封面 + 曲目）

    private func panelHeader(width: CGFloat) -> some View {
        HStack(spacing: 12) {
            artworkCard(side: 56, expanded: false)
                .matchedGeometryEffect(id: "artwork", in: artworkNamespace)

            VStack(alignment: .leading, spacing: 2) {
                Text(song?.name ?? "未在播放")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(song?.artists ?? "")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Button {
                SonicoveHaptics.tap()
                onFavorite()
            } label: {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(isFavorite ? accent : .white.opacity(0.7))
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(width: width, alignment: .leading)
        .padding(.top, 4)
    }

    // MARK: 封面

    private func artworkCard(side: CGFloat, expanded: Bool) -> some View {
        Group {
            if let coverImage {
                Image(uiImage: coverImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Rectangle()
                    .fill(.white.opacity(0.08))
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: expanded ? 44 : 18, weight: .light))
                            .foregroundStyle(.white.opacity(0.35))
                    }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: expanded ? 12 : 8, style: .continuous))
        .shadow(color: .black.opacity(expanded ? (player.isPlaying ? 0.34 : 0.2) : 0),
                radius: expanded ? (player.isPlaying ? 26 : 14) : 0,
                y: expanded ? (player.isPlaying ? 15 : 8) : 0)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: player.isPlaying)
        .onTapGesture {
            guard expanded else { return }
            SonicoveHaptics.tap()
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.28)) {
                showLyrics = true
            }
            revealControls()
        }
    }

    private func trackInfoRow(width: CGFloat) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(song?.name ?? "未在播放")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(song?.artists ?? "Sonicove")
                    .font(.system(size: 16))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                SonicoveHaptics.tap()
                onFavorite()
            } label: {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(isFavorite ? accent : .white.opacity(0.75))
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("收藏"))
        }
        .frame(width: width, alignment: .leading)
    }

    // MARK: 控件区

    private func controlsBlock(width: CGFloat, metrics: CodaControlMetrics,
                               collapsed: Bool) -> some View {
        VStack(spacing: 0) {
            CodaScrubber(rowHeight: metrics.progressHeight,
                         trackHeight: metrics.trackHeight,
                         tint: .white,
                         showsRemaining: true)
                .frame(width: width)

            Color.clear.frame(height: metrics.progressGap)

            CodaTransportRow(width: width, height: metrics.transportHeight)

            Color.clear.frame(height: metrics.transportGap)

            CodaVolumeRow(width: width)
                .frame(height: metrics.volumeHeight)

            Color.clear.frame(height: metrics.utilityGap)

            utilityBar(width: width)
                .frame(height: metrics.utilityHeight)
        }
        .frame(width: width)
        .offset(y: collapsed && !reduceMotion ? 90 : 0)
        .opacity(collapsed ? 0 : 1)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: collapsed)
        .allowsHitTesting(!collapsed)
    }

    private func utilityBar(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            HStack(spacing: 18) {
                utilityButton(icon: "text.bubble", selected: false) { onComments() }
                utilityButton(icon: "list.bullet", selected: showQueue) {
                    showQueue.toggle()
                    if showQueue { showLyrics = false }
                }
                utilityButton(icon: "quote.bubble", selected: showLyrics) {
                    showLyrics.toggle()
                    if showLyrics { revealControls() }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(width: width)
    }

    private func utilityButton(icon: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            SonicoveHaptics.tap()
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(selected ? accent : .white.opacity(0.55))
                .frame(width: 38, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func revealControls() {
        activityGeneration &+= 1
        if controlsCollapsed {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.26)) {
                controlsCollapsed = false
            }
        }
    }

    // MARK: 封面加载

    private func loadCover() async {
        guard let url = coverURL else {
            coverImage = nil
            artworkColors = .fallback
            loadedCoverKey = ""
            return
        }
        let key = url.absoluteString
        if key == loadedCoverKey, coverImage != nil { return }

        if let custom = customCovers.url(for: song), custom == url,
           let local = UIImage(contentsOfFile: custom.path) {
            await apply(local, key: key)
            return
        }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            guard !Task.isCancelled, let image = UIImage(data: data) else { return }
            await apply(image, key: key)
        } catch {
            // 封面失败不影响播放，保留占位
        }
    }

    @MainActor
    private func apply(_ image: UIImage, key: String) async {
        coverImage = image
        loadedCoverKey = key
        artworkColors = CodaArtworkPalette.extract(from: image, cacheKey: key)
    }
}

// MARK: - 控件尺寸（对齐 Coda 的 ControlMetrics）

private struct CodaControlMetrics {
    let scale: CGFloat

    init(width: CGFloat) {
        scale = min(1.15, max(0.95, width / 356))
    }

    var progressHeight: CGFloat { 46 * scale }
    var progressGap: CGFloat { 18 * scale }
    var transportHeight: CGFloat { 76 * scale }
    var transportGap: CGFloat { 26 * scale }
    var volumeHeight: CGFloat { 30 * scale }
    var utilityGap: CGFloat { 4 * scale }
    var utilityHeight: CGFloat { 44 * scale }
    var trackHeight: CGFloat { 7 * scale }
}

// MARK: - 进度条

private struct CodaScrubber: View {
    @EnvironmentObject private var player: PlayerManager
    @EnvironmentObject private var clock: PlaybackClock

    var rowHeight: CGFloat = 44
    var trackHeight: CGFloat = 7
    var tint: Color = .white
    var showsRemaining = true

    @State private var isDragging = false
    @State private var dragProgress: Double = 0
    @State private var dragDuration: Double = 0
    @State private var dragSongKey = ""

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !player.isPlaying && !isDragging)) { _ in
            let duration = isDragging ? dragDuration : max(player.duration, clock.duration)
            let elapsed = isDragging ? dragProgress : max(clock.progress, 0)
            let fraction = duration.isFinite && duration > 0 ? min(max(elapsed / duration, 0), 1) : 0
            scrubber(fraction: fraction, elapsed: elapsed, duration: duration)
        }
        .frame(height: rowHeight)
    }

    private func scrubber(fraction: Double, elapsed: Double, duration: Double) -> some View {
        GeometryReader { geo in
            VStack(spacing: 6) {
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(tint.opacity(0.22))
                        .frame(height: trackHeight)
                    Capsule()
                        .fill(tint.opacity(0.92))
                        .frame(width: max(0, geo.size.width * fraction), height: trackHeight)
                }
                .frame(height: 22)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard duration.isFinite, duration > 0 else { return }
                            if !isDragging {
                                isDragging = true
                                dragDuration = duration
                                dragSongKey = player.currentSong?.identityKey ?? ""
                            }
                            guard dragSongKey == (player.currentSong?.identityKey ?? "") else { return }
                            let ratio = min(max(value.location.x / max(geo.size.width, 1), 0), 1)
                            dragProgress = ratio * dragDuration
                        }
                        .onEnded { value in
                            guard isDragging else { return }
                            let ratio = min(max(value.location.x / max(geo.size.width, 1), 0), 1)
                            let target = ratio * dragDuration
                            isDragging = false
                            if dragSongKey == (player.currentSong?.identityKey ?? "") {
                                player.seek(to: target)
                            }
                            dragSongKey = ""
                        }
                )

                HStack {
                    Text(sonicoveTimeString(elapsed))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(tint.opacity(0.6))
                    Spacer(minLength: 8)
                    Text(showsRemaining
                         ? "-" + sonicoveTimeString(max(0, duration - elapsed))
                         : sonicoveTimeString(duration))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(tint.opacity(0.6))
                }
            }
        }
    }
}

// MARK: - 运输控件

private struct CodaTransportRow: View {
    @EnvironmentObject private var player: PlayerManager

    let width: CGFloat
    var height: CGFloat = 72

    private var glyphScale: CGFloat { min(1, width / 300) }
    private var isShuffle: Bool { player.playMode == .shuffle }
    private var repeatActive: Bool { player.playMode == .repeatAll || player.playMode == .repeatOne }
    private var repeatIcon: String { player.playMode == .repeatOne ? "repeat.1" : "repeat" }

    var body: some View {
        HStack(spacing: 0) {
            transportButton(icon: "shuffle", size: 18 * glyphScale, active: isShuffle) {
                if !isShuffle { player.togglePlayMode() }
            }
            transportButton(icon: "backward.fill", size: 26 * glyphScale, active: false) {
                SonicoveHaptics.tap()
                player.previous()
            }

            Button {
                SonicoveHaptics.tap()
                player.togglePlayPause()
            } label: {
                ZStack {
                    if player.isBuffering {
                        ProgressView()
                            .progressViewStyle(.circular)
                            .tint(.white)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 32 * glyphScale, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: width / 5, height: height)
                .contentShape(Rectangle())
            }
            .buttonStyle(CodaPressButtonStyle())
            .accessibilityLabel(Text(player.isPlaying ? "暂停" : "播放"))

            transportButton(icon: "forward.fill", size: 26 * glyphScale, active: false) {
                SonicoveHaptics.tap()
                player.next()
            }
            transportButton(icon: repeatIcon, size: 18 * glyphScale, active: repeatActive) {
                player.togglePlayMode()
            }
        }
        .frame(width: width, height: height)
    }

    private func transportButton(icon: String, size: CGFloat, active: Bool,
                                 action: @escaping () -> Void) -> some View {
        Button {
            SonicoveHaptics.select()
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(active ? CodaTransportTint.active : .white)
                .frame(width: width / 5, height: height)
                .contentShape(Rectangle())
        }
        .buttonStyle(CodaPressButtonStyle())
    }
}

private enum CodaTransportTint {
    static let active = Color(red: 0.98, green: 0.42, blue: 0.42)
}

private struct CodaPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - 系统音量

private struct CodaVolumeRow: View {
    let width: CGFloat

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "speaker.fill")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.45))
            CodaSystemVolumeSlider()
                .frame(height: 26)
            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.45))
        }
        .frame(width: width)
    }
}

/// MPVolumeView 包装：系统音量滑杆，去掉右侧 AirPlay 路由按钮。
private struct CodaSystemVolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        view.showsRouteButton = false
        view.tintColor = UIColor.white.withAlphaComponent(0.8)
        return view
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) {
        uiView.showsRouteButton = false
    }
}
