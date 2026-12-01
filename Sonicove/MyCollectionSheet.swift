import SwiftUI

/// 「我的收藏」：专辑 / 歌手（收藏的歌单与专辑入口进来后的分页）
/// 图四：顶部返回圆钮 + 居中标题，下方三段式切换，空态一颗心 + 文案。
struct MyCollectionSheet: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var player: PlayerManager
    @Environment(\.dismiss) private var dismiss

    @ObservedObject private var store = PlaylistCollectionStore.shared

    /// 0 = 专辑，1 = 歌手，2 = 收藏
    @State private var tab = 2

    private var collectedPlaylists: [Playlist] { store.playlists }
    private var collectedAlbums: [Album] { store.albums }

    var body: some View {
        SonicoveNavigationStack {
            ZStack {
                GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
                VStack(spacing: 14) {
                    segment
                        .padding(.horizontal, 16)
                    content
                    Spacer(minLength: 0)
                }
                .padding(.top, 6)
            }
            .navigationTitle("我的收藏")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Color.sonicoveLabel)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(Color.sonicoveLabel.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("返回")
                }
            }
        }
    }

    /// 三段式切换：整条灰色胶囊 + 选中项白色滑块
    private var segment: some View {
        HStack(spacing: 0) {
            ForEach(Array(["专辑", "歌手", "收藏"].enumerated()), id: \.offset) { index, title in
                Button {
                    SonicoveHaptics.select()
                    withAnimation(.easeInOut(duration: 0.2)) { tab = index }
                } label: {
                    Text(LocalizedStringKey(title))
                        .font(SonicoveFont.appFont(15, .semibold))
                        .foregroundStyle(Color.sonicoveLabel)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background {
                            if tab == index {
                                Capsule().fill(Color.sonicoveLabel.opacity(0.10))
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Capsule().fill(Color.sonicoveLabel.opacity(0.05)))
    }

    @ViewBuilder
    private var content: some View {
        switch tab {
        case 0:
            if collectedAlbums.isEmpty {
                emptyState("还没有收藏内容")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(collectedAlbums) { album in
                            NavigationLink {
                                AlbumDetailView(album: album)
                                    .environmentObject(player)
                                    .environmentObject(theme)
                            } label: {
                                collectionRow(
                                    cover: album.coverURL,
                                    title: album.name,
                                    subtitle: album.artistName
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        case 1:
            emptyState("还没有收藏内容")
        default:
            if collectedPlaylists.isEmpty {
                emptyState("还没有收藏内容")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(collectedPlaylists) { playlist in
                            NavigationLink {
                                PlaylistView(playlist: playlist)
                                    .environmentObject(player)
                                    .environmentObject(theme)
                            } label: {
                                collectionRow(
                                    cover: playlist.coverURL,
                                    title: playlist.name,
                                    subtitle: playlist.creatorName.isEmpty ? sonicoveSongCountText(playlist.trackCount) : playlist.creatorName
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
    }

    private func collectionRow(cover: URL?, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            CoverImage(url: cover, size: 52, cornerRadius: 10)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(SonicoveFont.appFont(15, .medium))
                    .foregroundStyle(Color.sonicoveLabel)
                    .lineLimit(1)
                Text(subtitle)
                    .font(SonicoveFont.appFont(12))
                    .foregroundStyle(Color.sonicoveComment)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.sonicoveComment.opacity(0.55))
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private func emptyState(_ text: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "heart")
                .font(.system(size: 54, weight: .light))
                .foregroundStyle(Color.sonicoveComment.opacity(0.45))
            Text(LocalizedStringKey(text))
                .font(SonicoveFont.appFont(15, .semibold))
                .foregroundStyle(Color.sonicoveLabel)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 160)
    }
}
