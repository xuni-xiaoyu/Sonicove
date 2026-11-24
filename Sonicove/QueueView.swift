import SwiftUI
import UniformTypeIdentifiers

/// 经典播放器使用的原始播放队列列表。
struct QueueView: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var player: PlayerManager
    @AppStorage("sonicove.queueOverlayPresented") private var queueOverlayPresented = false
    /// 当前正在拖动的歌曲（用于拖拽排序）
    @State private var draggingSongKey: String?

    var body: some View {
        let _ = theme.accent
        SonicoveNavigationStack {
            Group {
                if player.queue.isEmpty {
                    EmptyStateView(icon: "music.note.list", text: "播放队列为空")
                } else {
                    List {
                        Section("接下来 (\(player.queue.count) 首)") {
                            ForEach(Array(player.queue.enumerated()), id: \.element.identityKey) { index, song in
                                HStack(spacing: 8) {
                                    row(song, index: index)
                                    // 右侧三横杠：长按拖动即可调整播放顺序（与参考界面一致）
                                    Image(systemName: "line.3.horizontal")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(Color.sonicoveComment.opacity(0.75))
                                        .frame(width: 34, height: 44)
                                        .contentShape(Rectangle())
                                        .onDrag {
                                            draggingSongKey = song.identityKey
                                            return NSItemProvider(object: song.identityKey as NSString)
                                        }
                                        .onDrop(
                                            of: [.text],
                                            delegate: QueueDropDelegate(
                                                target: song,
                                                songKey: $draggingSongKey,
                                                player: player
                                            )
                                        )
                                }
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                            }
                            .onDelete { offsets in
                                for index in offsets.sorted(by: >) where player.queue.indices.contains(index) {
                                    player.removeFromQueue(at: index)
                                }
                            }
                            // 编辑模式下也能直接拖动整行排序
                            .onMove { offsets, destination in
                                SonicoveHaptics.select()
                                player.moveQueue(from: offsets, to: destination)
                            }
                        }
                    }
                    .sonicoveScrollContentBackgroundHidden()
                    .listStyle(.plain)
                    .background(LinearGradient.sonicoveBackdrop)
                }
            }
            .navigationTitle("播放队列")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    EditButton()
                        .tint(Color.sonicoveAmber)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(role: .destructive) {
                            player.clearQueue()
                        } label: {
                            Label("清空队列", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .onAppear { queueOverlayPresented = true }
        .onDisappear { queueOverlayPresented = false }
    }

    private func row(_ song: Song, index: Int) -> some View {
        let isCurrent = index == player.currentIndex
        return Button {
            guard player.queue.indices.contains(index) else { return }
            player.playQueueIndex(index)
        } label: {
            HStack(spacing: 12) {
                CoverImage(url: song.coverURL, song: song, size: 42, cornerRadius: 9)
                VStack(alignment: .leading, spacing: 3) {
                    Text(song.name)
                        .font(SonicoveFont.appFont(15, isCurrent ? .semibold : .regular))
                        .foregroundStyle(isCurrent ? Color.sonicoveAmber : Color.sonicoveLabel)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(song.artists)
                        .font(SonicoveFont.appFont(12))
                        .foregroundStyle(Color.sonicoveComment)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

                if isCurrent {
                    if player.isPlaying {
                        NowPlayingIndicator()
                    } else {
                        Image(systemName: "pause.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.sonicoveAmber)
                    }
                } else {
                    Text(song.formattedDuration)
                        .font(SonicoveFont.appFont(12, .regular, .monospaced))
                        .foregroundStyle(Color.sonicoveComment)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
            .background {
                SonicoveGlass(shape: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.985))
        .contextMenu {
            Button(role: .destructive) {
                player.removeFromQueue(at: index)
            } label: {
                Label("移除", systemImage: "trash")
            }
        }
    }
}

// MARK: - 拖动排序代理

/// 队列拖拽：拖动右侧三横杠把歌曲放到目标行上，实时交换并保持播放不中断。
private struct QueueDropDelegate: DropDelegate {
    let target: Song
    @Binding var songKey: String?
    let player: PlayerManager

    func dropEntered(info: DropInfo) {
        guard let sourceKey = songKey,
              sourceKey != target.identityKey,
              let from = player.queue.firstIndex(where: { $0.identityKey == sourceKey }),
              let to = player.queue.firstIndex(where: { $0.identityKey == target.identityKey }) else { return }
        // onMove 的 destination 语义：向下移动时需要 +1
        let destination = to > from ? to + 1 : to
        withAnimation(.easeInOut(duration: 0.18)) {
            player.moveQueue(from: IndexSet(integer: from), to: destination)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        songKey = nil
        return true
    }
}
