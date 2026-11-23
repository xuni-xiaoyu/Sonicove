import Foundation
import SwiftUI
import AVKit
import PhotosUI
import UniformTypeIdentifiers

// MARK: - 我的名片（图片 / 视频）
//
// 名片存在本机：文件放在 Application Support/ProfileCards/，元数据存 UserDefaults。
// 入口是「我的」页 ID 右侧的音频柱状图：点击上传，长按删除。

struct ProfileCardItem: Codable, Equatable, Identifiable {
    enum Kind: String, Codable {
        case image
        case video
    }

    let id: UUID
    let kind: Kind
    /// 文件名（存在 ProfileCards 目录下）
    let fileName: String
    let createdAt: Date
    /// 视频时长（秒），图片为 nil
    let duration: TimeInterval?

    var isVideo: Bool { kind == .video }
}

final class ProfileCardStore: ObservableObject {
    static let shared = ProfileCardStore()

    /// 单条名片体积上限：20MB，避免把缓存目录写爆
    static let maxBytes = 20 * 1024 * 1024

    @Published private(set) var current: ProfileCardItem?

    private let defaults = UserDefaults.standard
    private let storageKey = "sonicove.profileCard.current"

    private init() {
        load()
    }

    // MARK: 目录

    static func directory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("ProfileCards", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    func fileURL(for item: ProfileCardItem) -> URL? {
        let url = Self.directory().appendingPathComponent(item.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    // MARK: 增删

    /// 保存一条名片（新的会替换旧的）。
    @discardableResult
    func save(data: Data, kind: ProfileCardItem.Kind, duration: TimeInterval? = nil) -> ProfileCardItem? {
        guard !data.isEmpty, data.count <= Self.maxBytes else { return nil }
        removeCurrent(keepingStorage: false)
        let id = UUID()
        let ext = kind == .video ? "mov" : "jpg"
        let fileName = "card-\(id.uuidString).\(ext)"
        let url = Self.directory().appendingPathComponent(fileName)
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            return nil
        }
        let item = ProfileCardItem(id: id, kind: kind, fileName: fileName, createdAt: Date(), duration: duration)
        current = item
        persist(item)
        return item
    }

    /// 删除当前名片（同时清掉磁盘文件）。
    func removeCurrent(keepingStorage: Bool = false) {
        if let item = current, !keepingStorage, let url = fileURL(for: item) {
            try? FileManager.default.removeItem(at: url)
        }
        current = nil
        defaults.removeObject(forKey: storageKey)
    }

    // MARK: 读取

    private func persist(_ item: ProfileCardItem) {
        if let data = try? JSONEncoder().encode(item) {
            defaults.set(data, forKey: storageKey)
        }
    }

    private func load() {
        guard let data = defaults.data(forKey: storageKey),
              let item = try? JSONDecoder().decode(ProfileCardItem.self, from: data) else { return }
        // 文件丢了就当作没有名片，避免界面显示一个打不开的占位
        guard FileManager.default.fileExists(atPath: Self.directory().appendingPathComponent(item.fileName).path) else {
            current = nil
            defaults.removeObject(forKey: storageKey)
            return
        }
        current = item
    }

    /// 图片名片缩略图
    func image(for item: ProfileCardItem) -> UIImage? {
        guard !item.isVideo, let url = fileURL(for: item) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    /// 视频名片首帧（后台线程生成，避免卡主线程）
    func thumbnail(for item: ProfileCardItem) async -> UIImage? {
        guard item.isVideo, let url = fileURL(for: item) else { return nil }
        let size = CGSize(width: 240, height: 240)
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let asset = AVURLAsset(url: url)
                let generator = AVAssetImageGenerator(asset: asset)
                generator.appliesPreferredTrackTransform = true
                generator.maximumSize = size
                if let cg = try? generator.copyCGImage(at: .zero, actualTime: nil) {
                    continuation.resume(returning: UIImage(cgImage: cg))
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}

// MARK: - 音频柱状图（名片入口）

/// 五根柱子的迷你频谱动画。做设置页性能优化时传 animating: false 即可停下来。
struct SonicoveAudioBars: View {
    var animating: Bool = true
    var tint: Color = Color.sonicoveAmber
    @State private var alternate = false

    private var heights: [CGFloat] {
        alternate ? [15, 8, 16, 10, 13] : [8, 16, 9, 15, 7]
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<5, id: \.self) { index in
                Capsule()
                    .fill(tint)
                    .frame(width: 3, height: heights[index])
            }
        }
        .frame(height: 18, alignment: .bottom)
        .onAppear {
            guard animating else { return }
            withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
                alternate = true
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - 选择器（图片 / 视频）

struct ProfileCardPicker: UIViewControllerRepresentable {
    var onPick: (Data, ProfileCardItem.Kind, TimeInterval?) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.filter = .any(of: [.images, .videos])
        configuration.selectionLimit = 1
        configuration.preferredAssetRepresentationMode = .current
        let controller = PHPickerViewController(configuration: configuration)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        private let onPick: (Data, ProfileCardItem.Kind, TimeInterval?) -> Void

        init(onPick: @escaping (Data, ProfileCardItem.Kind, TimeInterval?) -> Void) {
            self.onPick = onPick
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            guard let provider = results.first?.itemProvider else { return }

            if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
                // 视频：先拷到临时目录再读，系统给的临时文件在闭包返回后即失效
                provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { url, _ in
                    guard let url else { return }
                    // 时长要在临时文件失效前读出来
                    let asset = AVURLAsset(url: url)
                    let seconds = CMTimeGetSeconds(asset.duration)
                    let duration: TimeInterval? = seconds.isFinite ? seconds : nil
                    let temp = URL(fileURLWithPath: NSTemporaryDirectory())
                        .appendingPathComponent("card-\(UUID().uuidString).mov")
                    try? FileManager.default.copyItem(at: url, to: temp)
                    guard let data = try? Data(contentsOf: temp) else { return }
                    try? FileManager.default.removeItem(at: temp)
                    DispatchQueue.main.async {
                        self.onPick(data, .video, duration)
                    }
                }
                return
            }

            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                guard let data else { return }
                DispatchQueue.main.async {
                    self.onPick(data, .image, nil)
                }
            }
        }
    }
}

// MARK: - 名片预览

struct ProfileCardPreviewSheet: View {
    let item: ProfileCardItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if item.isVideo, let url = ProfileCardStore.shared.fileURL(for: item) {
                VideoPlayer(player: AVPlayer(url: url))
                    .ignoresSafeArea()
            } else if let image = ProfileCardStore.shared.image(for: item) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .ignoresSafeArea()
            } else {
                Text(sonicoveLocalized("名片已丢失", "Card is missing"))
                    .font(SonicoveFont.appFont(15))
                    .foregroundStyle(.white)
            }
            VStack {
                HStack {
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
                Spacer()
            }
        }
    }
}

// MARK: - 名片缩略图

/// 名片缩略图：图片直接读文件，视频异步取首帧。
struct ProfileCardThumbnailView: View {
    let item: ProfileCardItem
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Color.sonicoveGlassFill.opacity(0.5)
                Image(systemName: item.isVideo ? "video.fill" : "photo.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.sonicoveAmber)
            }
        }
        .task(id: item.id) {
            if item.isVideo {
                image = await ProfileCardStore.shared.thumbnail(for: item)
            } else {
                image = ProfileCardStore.shared.image(for: item)
            }
        }
    }
}
