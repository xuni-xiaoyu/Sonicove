import SwiftUI
import UIKit

/// 交流群：Telegram 群入口
struct CommunityGroupSheet: View {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    static let groupURL = URL(string: "https://t.me/Sonicove8")!

    /// 复制到剪贴板的纯链接文本
    private var groupLinkText: String { "https://t.me/Sonicove8" }

    @State private var copied = false

    var body: some View {
        SonicoveNavigationStack {
            ZStack {
                GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
                VStack(spacing: 18) {
                    ZStack {
                        Circle()
                            .fill(Color(red: 0.14, green: 0.62, blue: 0.85).opacity(0.16))
                            .frame(width: 96, height: 96)
                        Image(systemName: "bubble.left.and.bubble.right.fill")
                            .font(.system(size: 40, weight: .semibold))
                            .foregroundStyle(Color(red: 0.14, green: 0.62, blue: 0.85))
                    }
                    .padding(.top, 24)

                    VStack(spacing: 6) {
                        Text(sonicoveLocalized("Sonicove 交流群", "Sonicove community"))
                            .font(SonicoveFont.appFont(19, .bold))
                            .foregroundStyle(Color.sonicoveLabel)
                        Text(sonicoveLocalized("使用问题、更新通知与反馈都可以在群里聊。", "Ask questions, get update notices and share feedback in the group."))
                            .font(SonicoveFont.appFont(12))
                            .foregroundStyle(Color.sonicoveComment)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }

                    Button {
                        SonicoveHaptics.tap()
                        openURL(Self.groupURL)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "paperplane.fill")
                                .font(.system(size: 15, weight: .semibold))
                            Text(sonicoveLocalized("打开 Telegram 群", "Open Telegram group"))
                                .font(SonicoveFont.appFont(16, .bold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(Capsule().fill(Color(red: 0.14, green: 0.62, blue: 0.85)))
                    }
                    .buttonStyle(GlassPressButtonStyle(scale: 0.97))
                    .padding(.horizontal, 24)

                    Button {
                        UIPasteboard.general.string = groupLinkText
                        copied = true
                        SonicoveHaptics.success()
                        ToastCenter.shared.show(sonicoveLocalized("群链接已复制", "Group link copied"))
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: copied ? "checkmark.circle.fill" : "link")
                            Text(groupLinkText)
                                .font(SonicoveFont.appFont(13, .medium))
                        }
                        .foregroundStyle(Color.sonicoveComment)
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 0)
                }
            }
            .navigationTitle(sonicoveLocalized("交流群", "Community"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(sonicoveLocalized("完成", "Done")) { dismiss() }
                }
            }
        }
        .modifier(SonicoveSheetModifier(detents: [.medium, .large], dragIndicator: true))
    }
}
