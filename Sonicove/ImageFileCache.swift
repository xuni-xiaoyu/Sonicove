import UIKit
import SwiftUI

/// 主页和“我的”共用的自定义头像，图片只保存在本机沙盒内。
@MainActor
final class SonicoveAvatarStore: ObservableObject {
    static let shared = SonicoveAvatarStore()

    @Published private(set) var path: String
    private let defaultsKey = "sonicove.profile.customAvatarPath"
    private let dataKey = "sonicove.profile.customAvatarData"

    private init() {
        let defaults = UserDefaults.standard
        let storedPath = defaults.string(forKey: defaultsKey) ?? ""
        if !storedPath.isEmpty, FileManager.default.fileExists(atPath: storedPath) {
            path = storedPath
        } else if let encoded = defaults.string(forKey: dataKey),
                  let data = Data(base64Encoded: encoded),
                  let image = UIImage(data: data),
                  let jpeg = image.jpegData(compressionQuality: 0.88) {
            let fileURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("SonicoveProfileAvatar.jpg")
            do {
                try FileManager.default.createDirectory(
                    at: fileURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try jpeg.write(to: fileURL, options: .atomic)
                path = fileURL.path
                defaults.set(path, forKey: defaultsKey)
            } catch {
                path = ""
            }
        } else {
            path = ""
        }
    }

    func save(data: Data) {
        let fileURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SonicoveProfileAvatar.jpg")
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            guard let image = UIImage(data: data),
                  let jpeg = image.jpegData(compressionQuality: 0.88) else { return }
            try jpeg.write(to: fileURL, options: .atomic)
            path = fileURL.path
            UserDefaults.standard.set(path, forKey: defaultsKey)
            UserDefaults.standard.set(jpeg.base64EncodedString(), forKey: dataKey)
            SonicoveImageFileCache.remove(path)
        } catch {
            SonicoveLogger.shared.log("自定义头像保存失败：\(error.localizedDescription)", level: .warn)
        }
    }

    func clear() {
        if !path.isEmpty {
            try? FileManager.default.removeItem(atPath: path)
            SonicoveImageFileCache.remove(path)
        }
        path = ""
        UserDefaults.standard.removeObject(forKey: defaultsKey)
        UserDefaults.standard.removeObject(forKey: dataKey)
    }
}

struct SonicoveAvatarView: View {
    let remoteURL: URL?
    var size: CGFloat = 40
    var useCustom: Bool = false

    @ObservedObject private var store = SonicoveAvatarStore.shared

    var body: some View {
        Group {
            if useCustom, let custom = SonicoveImageFileCache.image(at: store.path) {
                Image(uiImage: custom)
                    .resizable()
                    .scaledToFill()
            } else if let remoteURL {
                CoverImage(url: remoteURL, size: size, cornerRadius: size / 2)
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(Color.sonicoveComment)
                    .frame(width: size, height: size)
                    .background(Color.sonicoveGlassFill)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

/// 各主页面共用的“我的”快捷入口，始终优先显示用户选择的本地头像。
struct SonicoveProfileShortcutButton: View {
    @EnvironmentObject private var auth: AuthStore
    var action: () -> Void

    var body: some View {
        Button {
            SonicoveHaptics.tap()
            action()
        } label: {
            SonicoveAvatarView(remoteURL: auth.user?.avatarURL, size: 38, useCustom: true)
                .frame(width: 38, height: 38)
                .overlay {
                    Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8)
                }
                .padding(4)
                .background {
                    SonicoveGlass(shape: Circle(), forceLiquid: true)
                }
                .clipShape(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.92))
        .accessibilityLabel(sonicoveLocalized("我的", "Profile"))
    }
}

/// 复用本地图片解码结果，避免设置页/歌词页滚动时反复从磁盘解码大图。
enum SonicoveImageFileCache {
    private static let cache = NSCache<NSString, UIImage>()

    static func image(at path: String) -> UIImage? {
        guard !path.isEmpty else { return nil }
        let key = path as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        guard let image = UIImage(contentsOfFile: path) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    static func remove(_ path: String) {
        guard !path.isEmpty else { return }
        cache.removeObject(forKey: path as NSString)
    }

    static func removeAll() {
        cache.removeAllObjects()
    }
}
