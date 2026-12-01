import SwiftUI
import UIKit
import MediaPlayer

// MARK: - Coda 风格沉浸式播放页（iPhone 竖屏）
//
// 版面移植自 Coda（Sources/Coda/Features/Player/NowPlayingView.swift）的竖屏布局：
//   · 封面驱动的流动背景（封面模糊铺底 + 主色光斑缓慢漂移）
//   · 大封面页 / 歌词页 / 待播清单页 三页切换，封面页与歌词页之间是空间位移而不是简单淡入
//   · 白字极简控件：拖拽进度条、五键运输控件、系统音量、底部工具条
//   · 歌词页 3 秒无操作自动收起控件，点歌词空白处再唤出
//
// 只依赖 Sonicove 现有的 PlayerManager / PlaybackClock，不改动播放内核。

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
    @State private var dominantColor: RGBColor?
    @State private var loadedCoverKey = ""
    /// 歌词页控件是否自动收起（3 秒无操作）
    @State private var controlsCollapsed = false
    /// 每次用户操作递增，用来重置自动收起的计时
    @State private var activityGeneration = 0
    @State private var lyricsScrollRevision = 0
    @State private var lyricsUserScrolling = false
    @State private var lyricsResumeTask: Task<Void, Never>?

    private var coverURL: URL? {
        if let song, let custom = customCovers.url(for: song) { return custom }
        return song?.coverURL
    }

    private var isFavorite: Bool {
        guard let song else { return false }
        return localLibrary.containsSong(song)
    }

    private var accent: Color {
        guard let dominantColor else { return Color(white: 0.92) }
        return dominantColor.withSaturation(0.62).withLightness(0.74).color
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                backdrop(size: geo.size)
                pageContent(size: geo.size)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .environment(\.colorScheme, .dark)
        .task(id: coverURL) { await loadCover() }
        .onChange(of: song?.identityKey) { _ in
            lyricsScrollRevision += 1
        }
        .onDisappear {
            lyricsResumeTask?.cancel()
            lyricsResumeTask = nil
        }
    }

    // MARK: - 背景

    private func backdrop(size: CGSize) -> some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.06)

            if let coverImage {
                Image(uiImage: coverImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .blur(radius: 60)
                    .scaleEffect(1.35)
                    .opacity(0.55)
            }

            // 主色光斑缓慢漂移，暂停时静止（与 Coda 的封面流动同一意图，纯 CPU 绘制）
            CodaGlowLayer(
                color: accent,
                isPlaying: player.isPlaying,
                reduced: reduceMotion
            )

            LinearGradient(
                colors: [Color.black.opacity(0.18), Color.black.opacity(0.42), Color.black.opacity(0.62)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: - 页面

    @ViewBuilder
    private func pageContent(size: CGSize) -> some View {
        if showQueue {
            queuePage(size: size)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if showLyrics {
            lyricsPage(size: size)
                .transition(.opacity)
        } else {
            artworkPage(size: size)
                .transition(.opacity)
        }
    }

    // MARK: - 顶栏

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
                    .background {
                        Circle().fill(.white.opacity(0.12))
                    }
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
                Button {
                    onFavorite()
                } label: {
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
                    .background {
                        Circle().fill(.white.opacity(0.12))
                    }
            }
            .accessibilityLabel(Text("更多操作"))
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
    }

    // MARK: - 大封面页

    private func artworkPage(size: CGSize) -> some View {
        let horizontalInset: CGFloat = 24
        let controlsWidth = max(0, min(size.width - horizontalInset * 2 - 16, 420))
        let metrics = CodaControlMetrics(width: controlsWidth)
        let controlsHeight = metrics.progressHeight + metrics.progressGap
            + metrics.transportHeight + metrics.transportGap
            + metrics.volumeHeight + metrics.utilityGap + metrics.utilityHeight
        let coverSide = max(0, min(controlsWidth,
            size.height - controlsHeight - 150))

        return VStack(spacing: 0) {
            topBar

            Spacer(minLength: 10)

            artworkCard(side: coverSide, expanded: true)

            trackInfoRow(width: controlsWidth)
                .padding(.top, 20)
                .padding(.bottom, 12)

            CodaScrubber(rowHeight: metrics.progressHeight,
                         trackHeight: metrics.trackHeight,
                         tint: .white,
                         showsRemaining: true)
                .frame(width: controlsWidth)

            Color.clear.frame(height: metrics.progressGap)

            CodaTransportRow(width: controlsWidth, height: metrics.transportHeight)
                .frame(width: controlsWidth)

            Color.clear.frame(height: metrics.transportGap)

            CodaVolumeRow(width: controlsWidth)
                .frame(width: controlsWidth, height: metrics.volumeHeight)

            Color.clear.frame(height: metrics.utilityGap)

            utilityBar(width: controlsWidth, allowsArtwork: true)
                .frame(width: controlsWidth, height: metrics.utilityHeight)

            Spacer(minLength: 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 歌词页

    private func lyricsPage(size: CGSize) -> some View {
        let horizontalInset: CGFloat = 24
        let controlsWidth = max(0, min(size.width - horizontalInset * 2 - 16, 420))
        let metrics = CodaControlMetrics(width: controlsWidth)

        return VStack(spacing: 10) {
            lyricsHeader(width: size.width - horizontalInset * 2, controlsWidth: controlsWidth)

            CodaLyricsPanel(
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

            VStack(spacing: 0) {
                CodaScrubber(rowHeight: metrics.progressHeight * 0.86,
                             trackHeight: metrics.trackHeight,
                             tint: .white,
                             showsRemaining: true)
                    .frame(width: controlsWidth)
                CodaTransportRow(width: controlsWidth, height: metrics.transportHeight * 0.92)
                    .frame(width: controlsWidth)
                utilityBar(width: controlsWidth, allowsArtwork: true)
                    .frame(width: controlsWidth, height: metrics.utilityHeight)
            }
            .padding(.bottom, 8)
            .offset(y: controlsCollapsed && !reduceMotion ? 120 : 0)
            .opacity(controlsCollapsed ? 0 : 1)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.26), value: controlsCollapsed)
            .allowsHitTesting(!controlsCollapsed)
        }
        .task(id: activityGeneration) {
            guard showLyrics, player.isPlaying, !controlsCollapsed, !lyricsUserScrolling else { return }
            do { try await Task.sleep(nanoseconds: 3_000_000_000) } catch { return }
            guard !Task.isCancelled, showLyrics else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                controlsCollapsed = true
            }
        }
        .onTapGesture {
            guard showLyrics else { return }
            if controlsCollapsed {
                revealControls()
            } else {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                    controlsCollapsed = true
                }
            }
        }
    }

    private func lyricsHeader(width: CGFloat, controlsWidth: CGFloat) -> some View {
        HStack(spacing: 12) {
            artworkCard(side: 56, expanded: false)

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
        }
        .frame(width: controlsWidth, alignment: .leading)
        .padding(.top, 4)
        .padding(.horizontal, (width - controlsWidth) / 2)
    }

    // MARK: - 待播清单页

    private func queuePage(size: CGSize) -> some View {
        VStack(spacing: 0) {
            topBar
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
            .padding(.top, 10)
            .padding(.bottom, 12)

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
                .padding(.bottom, 24)
            }
        }
    }

    private func isCurrent(_ item: Song) -> Bool {
        item.identityKey == player.currentSong?.identityKey
    }

    // MARK: - 封面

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
                            .font(.system(size: expanded ? 44 : 20, weight: .light))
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

    // MARK: - 底部工具条

    private func utilityBar(width: CGFloat, allowsArtwork: Bool) -> some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)

            HStack(spacing: 18) {
                utilityButton(icon: "text.bubble", selected: false) {
                    onComments()
                }
                utilityButton(icon: "list.bullet", selected: showQueue) {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                        showQueue.toggle()
                        if showQueue { showLyrics = false }
                    }
                }
                utilityButton(icon: "quote.bubble", selected: showLyrics) {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.28)) {
                        showLyrics.toggle()
                    }
                    if !allowsArtwork { revealControls() }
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

    // MARK: - 封面加载

    private func loadCover() async {
        guard let url = coverURL else {
            coverImage = nil
            dominantColor = nil
            loadedCoverKey = ""
            return
        }
        let key = url.absoluteString
        if key == loadedCoverKey, coverImage != nil { return }

        if let custom = customCovers.url(for: song), custom == url,
           let local = UIImage(contentsOfFile: custom.path) {
            await applyLocal(local, key: key)
            return
        }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            guard !Task.isCancelled, let image = UIImage(data: data) else { return }
            await applyLocal(image, key: key)
        } catch {
            // 封面失败不影响播放，保留占位
        }
    }

    @MainActor
    private func applyLocal(_ image: UIImage, key: String) async {
        coverImage = image
        loadedCoverKey = key
        dominantColor = PaletteExtractor.dominantColor(in: image)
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
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: isDragging || (!player.isPlaying && !isDragging))) { _ in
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
            transportButton(icon: "shuffle", size: 18 * glyphScale, active: isShuffle, disabled: false) {
                if !isShuffle { player.togglePlayMode() }
            }
            transportButton(icon: "backward.fill", size: 26 * glyphScale, active: false, disabled: false) {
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

            transportButton(icon: "forward.fill", size: 26 * glyphScale, active: false, disabled: false) {
                SonicoveHaptics.tap()
                player.next()
            }
            transportButton(icon: repeatIcon, size: 18 * glyphScale, active: repeatActive, disabled: false) {
                player.togglePlayMode()
            }
        }
        .frame(width: width, height: height)
    }

    private func transportButton(icon: String, size: CGFloat,
                                 active: Bool, disabled: Bool,
                                 action: @escaping () -> Void) -> some View {
        Button {
            SonicoveHaptics.select()
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(active ? PlayerTransportTint.active : .white)
                .frame(width: width / 5, height: height)
                .contentShape(Rectangle())
        }
        .buttonStyle(CodaPressButtonStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
    }
}

private enum PlayerTransportTint {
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

// MARK: - 歌词面板

private struct CodaLyricsPanel: View {
    @EnvironmentObject private var player: PlayerManager
    @EnvironmentObject private var clock: PlaybackClock

    let lyrics: [LyricLine]
    let isPlaying: Bool
    let scrollRevision: Int
    @Binding var userScrolling: Bool
    let onSeek: (LyricLine) -> Void

    @State private var focusedID: UUID?

    var body: some View {
        Group {
            if lyrics.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(.white.opacity(0.35))
                    Text("暂无歌词")
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !isPlaying)) { _ in
                    let time = LyricTiming.effectiveProgress(clock.progress)
                    let active = activeIndex(at: time)
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 18) {
                                Color.clear.frame(height: 90)
                                ForEach(Array(lyrics.enumerated()), id: \.element.id) { index, line in
                                    lyricRow(line: line, isActive: index == active)
                                        .id(line.id)
                                }
                                Color.clear.frame(height: 140)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 26)
                        }
                        .onChange(of: active) { newValue in
                            guard !userScrolling, newValue >= 0, newValue < lyrics.count else { return }
                            withAnimation(.easeOut(duration: 0.36)) {
                                proxy.scrollTo(lyrics[newValue].id, anchor: .center)
                            }
                        }
                        .onChange(of: scrollRevision) { _ in
                            guard active >= 0, active < lyrics.count else { return }
                            proxy.scrollTo(lyrics[active].id, anchor: .center)
                        }
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 8)
                                .onChanged { _ in
                                    userScrolling = true
                                }
                                .onEnded { _ in
                                    userScrolling = false
                                }
                        )
                    }
                }
            }
        }
    }

    private func activeIndex(at time: Double) -> Int {
        guard !lyrics.isEmpty else { return -1 }
        var low = 0, high = lyrics.count - 1, result = -1
        while low <= high {
            let mid = (low + high) / 2
            if lyrics[mid].time <= time {
                result = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return result
    }

    private func lyricRow(line: LyricLine, isActive: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(line.text.isEmpty ? "♪" : line.text)
                .font(.system(size: isActive ? 24 : 21, weight: isActive ? .bold : .semibold))
                .foregroundStyle(.white.opacity(isActive ? 1 : 0.38))
                .lineSpacing(4)
                .blur(radius: isActive ? 0 : 0.35)
                .animation(.easeOut(duration: 0.24), value: isActive)

            if let translation = line.translation,
               !translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(translation)
                    .font(.system(size: isActive ? 15 : 14))
                    .foregroundStyle(.white.opacity(isActive ? 0.75 : 0.28))
                    .lineSpacing(3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            SonicoveHaptics.tap()
            onSeek(line)
        }
    }
}

// MARK: - 背景光斑

private struct CodaGlowLayer: View {
    let color: Color
    let isPlaying: Bool
    let reduced: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20,
                                paused: !isPlaying || reduced)) { timeline in
            Canvas { context, size in
                guard size.width > 0, size.height > 0 else { return }
                let t = timeline.date.timeIntervalSinceReferenceDate
                let w = size.width, h = size.height

                let cx = w * (0.5 + 0.16 * sin(t * 0.22))
                let cy = h * (0.32 + 0.10 * cos(t * 0.18))
                let r1 = min(w, h) * 0.62
                let breathe = 0.86 + 0.14 * sin(t * 0.9)
                context.fill(
                    Path(ellipseIn: CGRect(x: cx - r1, y: cy - r1, width: r1 * 2, height: r1 * 2)),
                    with: .radialGradient(
                        Gradient(colors: [color.opacity(0.26 * breathe), color.opacity(0)]),
                        center: CGPoint(x: cx, y: cy),
                        startRadius: 0,
                        endRadius: r1
                    )
                )

                let cx2 = w * (0.5 + 0.18 * cos(t * 0.19 + 1.7))
                let cy2 = h * (0.74 + 0.10 * sin(t * 0.15 + 2.3))
                let r2 = min(w, h) * 0.48
                context.fill(
                    Path(ellipseIn: CGRect(x: cx2 - r2, y: cy2 - r2, width: r2 * 2, height: r2 * 2)),
                    with: .radialGradient(
                        Gradient(colors: [color.opacity(0.18), color.opacity(0)]),
                        center: CGPoint(x: cx2, y: cy2),
                        startRadius: 0,
                        endRadius: r2
                    )
                )
            }
        }
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
    }
}
