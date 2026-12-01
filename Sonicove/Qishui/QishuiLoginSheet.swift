//
//  QishuiLoginSheet.swift
//  Sonicove
//
//  汽水音乐扫码登录。
//
//  流程移植自 Coda（AGPL-3.0）：用官方 Passport 创建二维码，轮询扫码状态，
//  确认后收到会话 —— 期间所有 Passport 请求都由 QishuiPassportSession 内的
//  WebKit 会话加载官方组件生成签名，本文件只负责界面与状态机。
//
//  需要 2046 安全验证时，官方组件在自己的 WebView 里完成，Sonicove 不伪造验证。
//

import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit
import WebKit

struct QishuiLoginSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var account = QishuiAccountStore.shared
    @ObservedObject private var auth = QishuiMusicAPI.shared

    @State private var qrImage: UIImage?
    @State private var status = "正在获取二维码…"
    @State private var refreshToken = UUID()
    @State private var pollTask: Task<Void, Never>?
    @State private var isFinishing = false
    @State private var errorText: String?

    var body: some View {
        VStack(spacing: 18) {
            Text(account.isLoggedIn ? "汽水音乐已登录" : "登录汽水音乐")
                .font(SonicoveFont.appFont(20, .bold))
                .foregroundStyle(Color.sonicoveLabel)
                .padding(.top, 20)

            Text("请使用已登录的汽水音乐 App 扫码并确认登录")
                .font(SonicoveFont.appFont(12))
                .foregroundStyle(Color.sonicoveComment)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            qrFrame

            Text(status)
                .font(SonicoveFont.appFont(12))
                .foregroundStyle(Color.sonicoveComment)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .frame(minHeight: 34)

            if let errorText {
                Text(errorText)
                    .font(SonicoveFont.appFont(11))
                    .foregroundStyle(.red.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }

            Button {
                refreshToken = UUID()
            } label: {
                Text("刷新二维码")
                    .font(SonicoveFont.appFont(13, .medium))
                    .foregroundStyle(Color.sonicoveAmber)
            }
            .buttonStyle(.plain)
            .disabled(isFinishing)

            if account.isLoggedIn {
                Button {
                    account.logout()
                    status = "已退出汽水音乐"
                    qrImage = nil
                } label: {
                    Text("退出当前账号")
                        .font(SonicoveFont.appFont(13, .medium))
                        .foregroundStyle(.red.opacity(0.85))
                }
                .buttonStyle(.plain)
                .disabled(isFinishing)
            }

            Spacer(minLength: 0)

            Button {
                dismiss()
            } label: {
                Text("关闭")
                    .font(SonicoveFont.appFont(14, .medium))
                    .foregroundStyle(Color.sonicoveComment)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background { SonicoveGlass(shape: Capsule()) }
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.98))
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
            .disabled(isFinishing)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GlassBackdrop())
        .task(id: refreshToken) { await runLoginFlow() }
        .onDisappear {
            pollTask?.cancel()
            pollTask = nil
            auth.cancelLogin()
        }
        .sheet(isPresented: Binding(
            get: { auth.verificationWebView != nil },
            set: { if !$0 { auth.cancelVerification() } }
        )) {
            if let web = auth.verificationWebView {
                QishuiSecurityVerificationView(webView: web) { auth.cancelVerification() }
            }
        }
    }

    // MARK: - 二维码

    @ViewBuilder
    private var qrFrame: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.white)
            if let qrImage {
                Image(uiImage: qrImage)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .padding(14)
            } else {
                ProgressView()
            }
        }
        .frame(width: 230, height: 230)
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.22), radius: 16, y: 6)
    }

    // MARK: - 登录状态机

    private func runLoginFlow() async {
        pollTask?.cancel()
        errorText = nil
        qrImage = nil
        status = "正在获取二维码…"
        auth.cancelLogin()

        do {
            let qr = try await auth.qrCode()
            guard let image = Self.qrImage(qr.scanURL.absoluteString) else {
                status = "二维码渲染失败"
                return
            }
            qrImage = image
            status = "等待使用汽水音乐扫码"

            let task = Task { @MainActor in
                await poll(token: qr.token)
            }
            pollTask = task
            await task.value
        } catch is CancellationError {
            return
        } catch {
            status = "二维码获取失败"
            errorText = error.localizedDescription
        }
    }

    private func poll(token: String) async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if Task.isCancelled { return }
            if auth.isQRCodeExpired(token: token) {
                status = "二维码已过期，请刷新"
                return
            }
            do {
                let state = try await auth.pollQRCode(token: token)
                if Task.isCancelled { return }
                switch state {
                case .waiting:
                    status = "等待使用汽水音乐扫码"
                case .scanned:
                    status = "已扫码，请在汽水音乐中确认"
                case .processing:
                    status = "正在等待平台完成登录，请稍候…"
                case .expired:
                    status = "二维码已过期，请刷新"
                    return
                case .confirmed(let credentials):
                    isFinishing = true
                    defer { isFinishing = false }
                    status = "正在校验账号…"
                    do {
                        try await account.finishLogin(credentials: credentials)
                        status = "登录成功：\(account.nickname)"
                        SonicoveHaptics.success()
                        dismiss()
                    } catch {
                        status = "登录校验失败"
                        errorText = error.localizedDescription
                    }
                    return
                }
            } catch is CancellationError {
                return
            } catch {
                status = "轮询失败，正在重试…"
                errorText = error.localizedDescription
            }
        }
    }

    private static func qrImage(_ value: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(value.utf8)
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// 官方安全验证组件承载窗口。验证 UI 属于汽水，原生侧只提供容器与取消。
struct QishuiSecurityVerificationView: View {
    let webView: WKWebView
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text("汽水音乐安全验证")
                .font(SonicoveFont.appFont(17, .semibold))
                .foregroundStyle(Color.sonicoveLabel)
            QishuiVerificationBrowser(webView: webView)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            Button(action: onCancel) {
                Text("取消验证")
                    .font(SonicoveFont.appFont(14, .medium))
                    .foregroundStyle(Color.sonicoveComment)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background { SonicoveGlass(shape: Capsule()) }
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.98))
        }
        .padding(18)
        .background(GlassBackdrop())
    }
}

private struct QishuiVerificationBrowser: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
