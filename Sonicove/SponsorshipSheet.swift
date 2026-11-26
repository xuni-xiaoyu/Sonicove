import SwiftUI

/// 支持项目：金额选择 + 打开爱发电完成支付。
struct SponsorshipSheet: View {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private let amounts = [5, 10, 30, 68]
    @State private var selected = 30

    /// 作者的赞助页面
    static let sponsorURL = URL(string: "https://afdian.com/a/xiaoyu888y?utm_source=copylink&utm_medium=link")!

    var body: some View {
        SonicoveNavigationStack {
            ZStack {
                GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        headerCard
                        amountGrid
                        sponsorButton
                        supportersHint
                    }
                    .padding(16)
                    .padding(.bottom, 40)
                }
                .sonicoveScrollIndicatorsHidden()
            }
            .navigationTitle(sonicoveLocalized("赞助与支持", "Sponsor"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(sonicoveLocalized("关闭", "Close")) { dismiss() }
                        .foregroundStyle(Color.sonicoveAmber)
                }
            }
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color.sonicoveAmber.opacity(0.18))
                        .frame(width: 56, height: 56)
                    Image(systemName: "heart.fill")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(Color.sonicoveAmber)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(sonicoveLocalized("支持 Sonicove", "Support Sonicove"))
                        .font(SonicoveFont.appFont(19, .bold))
                        .foregroundStyle(Color.sonicoveLabel)
                    Text(sonicoveLocalized("每一份支持都会回到维护、修复和新的播放体验里。", "Every contribution goes back into maintenance, fixes and new playback features."))
                        .font(SonicoveFont.appFont(12))
                        .foregroundStyle(Color.sonicoveComment)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Text(sonicoveLocalized(
                "选择合适的金额后，会在爱发电官方页面完成支付，金额和订单由爱发电处理。",
                "After choosing an amount you finish payment on Afdian. Amounts and orders are handled by Afdian."
            ))
            .font(SonicoveFont.appFont(12))
            .foregroundStyle(Color.sonicoveComment)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background { SonicoveGlass(shape: RoundedRectangle(cornerRadius: 20, style: .continuous)) }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var amountGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(sonicoveLocalized("选择支持金额", "Choose an amount"))
                .font(SonicoveFont.appFont(14, .semibold))
                .foregroundStyle(Color.sonicoveLabel)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(amounts, id: \.self) { amount in
                    Button {
                        SonicoveHaptics.select()
                        selected = amount
                    } label: {
                        Text("¥\(amount)")
                            .font(SonicoveFont.appFont(17, .semibold))
                            .foregroundStyle(selected == amount ? Color.sonicoveAmber : Color.sonicoveLabel)
                            .frame(maxWidth: .infinity)
                            .frame(height: 58)
                            .background {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(selected == amount
                                          ? Color.sonicoveAmber.opacity(0.12)
                                          : Color.sonicoveLabel.opacity(0.05))
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(selected == amount ? Color.sonicoveAmber : .clear, lineWidth: 1.6)
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var sponsorButton: some View {
        Button {
            SonicoveHaptics.tap()
            openURL(Self.sponsorURL)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 15, weight: .semibold))
                Text(sonicoveLocalized("支持 ¥\(selected)", "Support ¥\(selected)"))
                    .font(SonicoveFont.appFont(17, .bold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(Capsule().fill(Color.sonicoveAmber))
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.97))
    }

    private var supportersHint: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(sonicoveLocalized("赞助者名单", "Supporters"))
                    .font(SonicoveFont.appFont(14, .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                Spacer(minLength: 8)
                Button {
                    SonicoveHaptics.tap()
                    openURL(Self.sponsorURL)
                } label: {
                    Text(sonicoveLocalized("网页完整名单", "Full list"))
                        .font(SonicoveFont.appFont(13, .medium))
                        .foregroundStyle(Color.sonicoveAmber)
                }
                .buttonStyle(.plain)
            }
            Text(sonicoveLocalized(
                "名单与订单都在爱发电页面实时更新，点上面的按钮即可查看。感谢每一位支持者。",
                "The list and orders live on the Afdian page — tap above to open it. Thank you to every supporter."
            ))
            .font(SonicoveFont.appFont(11))
            .foregroundStyle(Color.sonicoveComment)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
    }
}
