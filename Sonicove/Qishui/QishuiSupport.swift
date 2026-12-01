//
//  QishuiSupport.swift
//  Sonicove
//
//  汽水音乐模块的宿主适配层。
//
//  移植自 Coda（https://github.com/Wow-CaiCai/Coda，AGPL-3.0）的汽水音乐实现在
//  独立模块里假定存在一组宿主类型（路径、钥匙串服务名、平台上下文、凭证存储、
//  音质枚举、隔离 ID 生成）。Sonicove 的主工程没有这些类型，本文件提供最小等价
//  实现，使 QishuiMusicAPI / QishuiPassportSession / QishuiPlayback / QishuiAudio
//  可以原样工作，而不必改动 Sonicove 现有的 NetEase / QQ / 酷狗代码。
//
//  部署目标：iOS 15.0（不使用 iOS 16+ 才能用的 API）。
//

import Foundation
import CryptoKit
import Security

// MARK: - 应用目录

/// 汽水模块需要一处可写的应用支持目录（登录诊断、临时文件）。
enum SonicovePaths {
    static var applicationSupport: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Sonicove", isDirectory: true)
        if !FileManager.default.fileExists(atPath: base.path) {
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        }
        return base
    }
}

/// 钥匙串服务名。汽水会话、QQ / 酷狗凭证都写在这里，不落 UserDefaults。
enum SonicoveIdentity {
    static func keychainService(_ suffix: String) -> String {
        "com.sonicove.app.\(suffix)"
    }
}

// MARK: - 平台上下文

/// 支持的平台。汽水（qishui）与波点（bodian）走各自的原生接口。
enum MusicProvider: String, Codable, CaseIterable, Identifiable {
    case netease, qq, kugou, qishui, bodian

    var id: String { rawValue }

    var name: String {
        switch self {
        case .netease: return "网易云音乐"
        case .qq: return "QQ 音乐"
        case .kugou: return "酷狗音乐"
        case .qishui: return "汽水音乐"
        case .bodian: return "波点音乐"
        }
    }
}

/// 网络层读取当前平台和他的请求票据，不依赖 UI executor。
/// 切换平台会让票据失效，从而取消上一平台还在路上的请求。
final class MusicProviderContext: @unchecked Sendable {
    static let shared = MusicProviderContext()

    private let lock = NSLock()
    private let defaults: UserDefaults
    private var provider: MusicProvider
    private var revision = UUID()

    init(provider: MusicProvider? = nil, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.provider = provider
            ?? MusicProvider(rawValue: defaults.string(forKey: "music.provider") ?? "")
            ?? .netease
    }

    var current: MusicProvider {
        lock.lock()
        defer { lock.unlock() }
        return provider
    }

    var ticket: UUID {
        lock.lock()
        defer { lock.unlock() }
        return revision
    }

    func activate(_ value: MusicProvider) {
        lock.lock()
        provider = value
        revision = UUID()
        lock.unlock()
        defaults.set(value.rawValue, forKey: "music.provider")
    }

    func check(_ ticket: UUID) throws {
        try Task.checkCancellation()
        lock.lock()
        let current = revision
        lock.unlock()
        guard current == ticket else { throw CancellationError() }
    }
}

enum MusicProviderError: LocalizedError {
    case unsupported, missingTrack, storage(OSStatus)

    var errorDescription: String? {
        switch self {
        case .unsupported: return "当前音乐平台暂不支持此功能"
        case .missingTrack: return "歌曲来源信息已失效，请重新加载歌单或搜索"
        case .storage(let code): return "账号凭证保存失败（\(code)）"
        }
    }
}

// MARK: - 凭证存储（钥匙串）

/// 平台凭证一律进钥匙串；不写 UserDefaults，也不进日志。
final class ProviderCredentialDefaults {
    static let shared = ProviderCredentialDefaults()

    private let service = SonicoveIdentity.keychainService("music-accounts")
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
    }

    private(set) var lastError: OSStatus?

    func data(forKey key: String) -> Data? {
        var q = query
        q[kSecAttrAccount as String] = key
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        lastError = status == errSecSuccess ? nil : status
        return status == errSecSuccess ? result as? Data : nil
    }

    func dictionary(forKey key: String) -> [String: Any]? {
        guard let data = data(forKey: key) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    func string(forKey key: String) -> String? {
        data(forKey: key).flatMap { String(data: $0, encoding: .utf8) }
    }

    @discardableResult
    func set(_ value: Any, forKey key: String) -> Bool {
        let data: Data?
        if let bytes = value as? Data {
            data = bytes
        } else if let text = value as? String {
            data = Data(text.utf8)
        } else {
            data = try? JSONSerialization.data(withJSONObject: value)
        }
        guard let data else { return false }

        var q = query
        q[kSecAttrAccount as String] = key
        let attributes = [kSecValueData as String: data]
        var status = SecItemUpdate(q as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(q as CFDictionary, nil)
        }
        lastError = status == errSecSuccess ? nil : status
        return status == errSecSuccess
    }

    func removeObject(forKey key: String) {
        var q = query
        q[kSecAttrAccount as String] = key
        let status = SecItemDelete(q as CFDictionary)
        lastError = status == errSecSuccess || status == errSecItemNotFound ? nil : status
    }
}

// MARK: - 音质

/// 汽水播放层的音质档位。rawValue 与上游返回的档位字符串一一对应。
enum AudioQuality: String, CaseIterable, Identifiable {
    case standard
    case higher
    case exhigh
    case lossless
    case hires
    case jyeffect
    case sky
    case jymaster

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .standard: return "标准"
        case .higher: return "较高"
        case .exhigh: return "极高"
        case .lossless: return "无损"
        case .hires: return "Hi-Res"
        case .jyeffect: return "高清臻音"
        case .sky: return "沉浸环绕声"
        case .jymaster: return "超清母带"
        }
    }
}

/// 音质选项（带实测码率说明）。
struct AudioQualityOption: Identifiable, Equatable {
    let quality: AudioQuality
    let title: String

    var id: String { quality.rawValue }

    static func unifiedTitle(quality: AudioQuality, bitrate: Double?, estimated: Bool) -> String {
        guard let bitrate, bitrate > 0 else { return quality.displayName }
        let kbps = Int((bitrate / 1000).rounded())
        return "\(quality.displayName) \(kbps)kbps\(estimated ? "≈" : "")"
    }

    /// 由汽水返回的码率/字节数推算可展示的档位说明。
    static func qishui(quality: AudioQuality, bitrate: Int?, byteCount: Int, durationMS: Int) -> Self {
        let measured = measuredBitrate(
            reported: bitrate.map(Double.init),
            byteCount: Double(byteCount),
            durationSeconds: Double(durationMS) / 1000
        )
        return .init(
            quality: quality,
            title: unifiedTitle(
                quality: quality,
                bitrate: measured?.value,
                estimated: measured?.estimated ?? false
            )
        )
    }

    static func measuredBitrate(
        reported: Double?,
        byteCount: Double,
        durationSeconds: Double
    ) -> (value: Double, estimated: Bool)? {
        if let reported, reported > 0 { return (reported, false) }
        guard byteCount > 0, durationSeconds > 0 else { return nil }
        return (byteCount * 8 / durationSeconds, true)
    }
}

// MARK: - 隔离 ID

/// 汽水歌曲、歌单、评论的原始 ID 是长数字字符串，直接当 Int 会与网易云撞车。
/// 这里用稳定哈希生成负数内部 ID，并保证同一 (平台, 类型, 原始 ID) 永远得到同一个值。
enum PlatformMusicAPI {
    static func identifier(provider: MusicProvider, kind: String, value: String) -> Int {
        let digest = SHA256.hash(data: Data("\(provider.rawValue):\(kind):\(value)".utf8))
        let number = digest.prefix(7).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        return -Int(number + 1)
    }

    static func decode<T: Decodable>(_ type: T.Type = T.self, _ object: [String: Any]) throws -> T {
        try JSONDecoder().decode(type, from: JSONSerialization.data(withJSONObject: object))
    }
}

// MARK: - 波点占位

/// ProviderModels 里为波点音乐留了字段；汽水模块不使用波点，
/// 这里给出可编解码的占位，保持移植过来的模型结构完整。
struct BodianTrackReference: Codable, Hashable, Sendable {
    let musicID: String
}

struct BodianPlaylistReference: Codable, Hashable, Sendable {
    let playlistID: String
}

// MARK: - 搜索类型

/// 汽水搜索的实体类型。原来引用 Coda 的 NeteaseAPI.SearchType，
/// 这里给汽水一套自己的，避免把网易云的搜索枚举拖进模块。
enum QishuiSearchType: Int {
    case songs = 1
    case albums = 10
    case artists = 100
    case playlists = 1000
}

// MARK: - 小工具

func providerLocalized(_ chinese: String, _ english: String) -> String {
    Locale.preferredLanguages.first?.hasPrefix("zh") == true ? chinese : english
}

// MARK: - 歌词

/// 汽水歌词响应。结构与 Sonicove 主工程的歌词解析契约一致（两者同源），
/// 但主工程没有公开这个类型，汽水模块自带一份，避免改动现有歌词链路。
struct LyricResponse: Codable {
    struct LyricBody: Codable {
        let lyric: String?
    }

    let lrc: LyricBody?
    var tlyric: LyricBody?
    let romalrc: LyricBody?
    /// 逐字歌词（原生 YRC 或换算后的 QRC / KRC）。
    let yrc: LyricBody?
    let ytlrc: LyricBody?
    let yromalrc: LyricBody?
    var pureMusic: Bool? = nil
}

/// 最小 LRC 解析器：只用来判断一段文本是否含有效歌词行。
/// 汽水模块只关心「有没有翻译歌词」，不参与主工程逐行时间轴渲染。
enum LyricsParser {
    /// 解析标准 LRC 时间标签，返回去掉标签后的歌词行（空行与非歌词行丢弃）。
    static func parseLRC(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }).compactMap { rawLine -> String? in
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("["), let close = line.firstIndex(of: "]") else { return nil }
            let stamp = String(line[line.index(after: line.startIndex)..<close])
            let parts = stamp.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2,
                  Double(parts[0]) != nil,
                  Double(parts[1].replacingOccurrences(of: ".", with: "")) != nil else { return nil }
            let content = String(line[line.index(after: close)...]).trimmingCharacters(in: .whitespaces)
            return content.isEmpty ? nil : content
        }
    }
}

/// 取代 Coda 的 AlternativeLyricsAPI：汽水只需要构造响应和纯音乐占位，
/// 多平台歌词优选不在移植范围内。
enum QishuiLyricSupport {
    enum Failure: LocalizedError {
        case noMatch
        var errorDescription: String? { "汽水音乐未提供歌词" }
    }

    static func response(lrc: String, translation: String? = nil, yrc: String? = nil) -> LyricResponse {
        LyricResponse(
            lrc: .init(lyric: lrc),
            tlyric: translation.map { .init(lyric: $0) },
            romalrc: nil,
            yrc: yrc.map { .init(lyric: $0) },
            ytlrc: nil,
            yromalrc: nil,
            pureMusic: false
        )
    }

    static func instrumentalResponse() -> LyricResponse {
        LyricResponse(
            lrc: .init(lyric: "[00:00.00]纯音乐，请欣赏"),
            tlyric: nil,
            romalrc: nil,
            yrc: nil,
            ytlrc: nil,
            yromalrc: nil,
            pureMusic: true
        )
    }

    /// 汽水不提供 KRC；保留签名让上层解析失败后回退到 LRC。
    static func parseKRC(_ content: String) throws -> LyricResponse {
        throw Failure.noMatch
    }
}
