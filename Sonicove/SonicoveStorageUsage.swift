import Foundation
import SwiftUI

/// 储存占用统计与缓存清理：给「设置 → 储存与下载」用。
/// 只统计 App 自己的缓存目录与临时目录，手动下载的歌曲在 Documents/下载 里，不会被清理。
enum SonicoveStorageUsage {
    static var totalBytes: Int64 {
        imageCacheBytes + mediaTempBytes + tempBytes
    }

    /// 封面 / 图片缓存（URLCache + 图片文件缓存目录）
    static var imageCacheBytes: Int64 {
        Int64(URLCache.shared.currentDiskUsage) + directorySize(imageCacheDirectory)
    }

    /// 音频 / 视频临时文件
    static var mediaTempBytes: Int64 {
        directorySize(mediaTempDirectory)
    }

    /// 系统临时目录里的其它文件
    static var tempBytes: Int64 {
        directorySize(FileManager.default.temporaryDirectory)
    }

    /// 清空缓存：URLCache、图片缓存目录、临时目录（保留下载目录）
    static func clearCaches() {
        URLCache.shared.removeAllCachedResponses()
        for directory in [imageCacheDirectory, mediaTempDirectory] {
            guard let directory else { continue }
            try? FileManager.default.removeItem(at: directory)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let temp = FileManager.default.temporaryDirectory
        if let items = try? FileManager.default.contentsOfDirectory(at: temp, includingPropertiesForKeys: nil) {
            for item in items {
                try? FileManager.default.removeItem(at: item)
            }
        }
        SonicoveHaptics.success()
    }

    static func formatted(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0 KB" }
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    // MARK: - 目录

    private static var imageCacheDirectory: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("SonicoveCoverImageCache", isDirectory: true)
    }

    private static var mediaTempDirectory: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("SonicoveMediaTemp", isDirectory: true)
    }

    private static func directorySize(_ url: URL?) -> Int64 {
        guard let url,
              let enumerator = FileManager.default.enumerator(
                at: url,
                includingPropertiesForKeys: [.fileSizeKey, .totalFileAllocatedSizeKey],
                options: [.skipsHiddenFiles]
              ) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey])
            total += Int64(values?.totalFileAllocatedSize ?? values?.fileSize ?? 0)
        }
        return total
    }
}
