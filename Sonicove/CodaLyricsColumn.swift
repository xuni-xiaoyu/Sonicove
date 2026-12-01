import SwiftUI
import UIKit

// MARK: - Coda 歌词页（大字号 + 逐字染色 + 点击跳转）
//
// 版面与交互移植自 Coda（Sources/Coda/Features/Player/AppleMusicLyricsColumn.swift）：
// 当前行放大加粗、逐字时间轴染色、翻译行随行显示、点击任意行跳转、
// 用户手动滚动时暂停自动跟随，停手 2.5 秒后恢复跟随。

struct CodaLyricsColumn: View {
    @EnvironmentObject private var player: PlayerManager
    @EnvironmentObject private var clock: PlaybackClock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let lyrics: [LyricLine]
    let isPlaying: Bool
    let scrollRevision: Int
    @Binding var userScrolling: Bool
    let onSeek: (LyricLine) -> Void

    @State private var resumeTask: Task<Void, Never>?

    var body: some View {
        Group {
            if lyrics.isEmpty {
                emptyState
            } else {
                list
            }
        }
        .onDisappear {
            resumeTask?.cancel()
            resumeTask = nil
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "quote.bubble")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.white.opacity(0.35))
            Text("暂无歌词")
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.5))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var list: some View {
        GeometryReader { geo in
            let fontSize = primaryFontSize(width: geo.size.width)
            TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !isPlaying)) { _ in
                let time = LyricTiming.effectiveProgress(clock.progress)
                let active = activeIndex(at: time)
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 20) {
                            Color.clear.frame(height: geo.size.height * 0.30)
                            ForEach(Array(lyrics.enumerated()), id: \.element.id) { index, line in
                                row(line: line, isActive: index == active,
                                    fontSize: fontSize, time: time)
                                    .id(line.id)
                            }
                            Color.clear.frame(height: geo.size.height * 0.45)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 24)
                    }
                    .onChange(of: active) { newValue in
                        guard !userScrolling, newValue >= 0, newValue < lyrics.count else { return }
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.4)) {
                            proxy.scrollTo(lyrics[newValue].id, anchor: .center)
                        }
                    }
                    .onChange(of: scrollRevision) { _ in
                        guard active >= 0, active < lyrics.count else { return }
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.36)) {
                            proxy.scrollTo(lyrics[active].id, anchor: .center)
                        }
                    }
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 8)
                            .onChanged { _ in beginUserScrolling() }
                            .onEnded { _ in endUserScrolling() }
                    )
                }
            }
        }
    }

    private func primaryFontSize(width: CGFloat) -> CGFloat {
        min(34, max(24, 24 + (width - 320) * 0.022))
    }

    private func row(line: LyricLine, isActive: Bool, fontSize: CGFloat, time: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            KaraokeLyricText(
                line: line,
                currentTime: time,
                isPlaying: isPlaying,
                isActive: isActive,
                enabled: true,
                font: .system(size: isActive ? fontSize + 2 : fontSize,
                              weight: isActive ? .bold : .semibold),
                style: AnyShapeStyle(Color.white),
                fallbackOpacity: 0.36
            )
            .lineSpacing(5)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: isActive)

            if let translation = line.translation,
               !translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(translation)
                    .font(.system(size: isActive ? fontSize * 0.62 : fontSize * 0.58))
                    .foregroundStyle(.white.opacity(isActive ? 0.76 : 0.28))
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

    private func activeIndex(at time: Double) -> Int {
        guard !lyrics.isEmpty else { return -1 }
        var low = 0
        var high = lyrics.count - 1
        var result = -1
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

    private func beginUserScrolling() {
        userScrolling = true
        resumeTask?.cancel()
    }

    private func endUserScrolling() {
        resumeTask?.cancel()
        resumeTask = Task {
            do { try await Task.sleep(nanoseconds: 2_500_000_000) } catch { return }
            guard !Task.isCancelled else { return }
            await MainActor.run { userScrolling = false }
        }
    }
}
