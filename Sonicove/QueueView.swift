import SwiftUI

/// 播放队列页面：直接复用播放器里的「继续播放」队列组件，
/// 与播放器内队列行为完全一致（按住整行即可拖动排序，无需先点「排序」）。
struct QueueView: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var player: PlayerManager
    @AppStorage("sonicove.queueOverlayPresented") private var queueOverlayPresented = false

    var body: some View {
        let _ = theme.accent
        SonicoveNavigationStack {
            ZStack {
                LinearGradient.sonicoveBackdrop
                    .ignoresSafeArea()
                VStack(spacing: 0) {
                    if player.queue.isEmpty {
                        EmptyStateView(icon: "music.note.list", text: "播放队列为空")
                    } else {
                        AppleMusicCompactQueueContent()
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 8)
            }
            .navigationTitle("播放队列")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismissSelf() }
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

    @Environment(\.dismiss) private var dismiss
    private func dismissSelf() { dismiss() }
}
