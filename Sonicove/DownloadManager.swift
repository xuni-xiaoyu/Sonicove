import Foundation
import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

// MARK: - 下载音质

/// 下载音质：复用播放音质档位，单独存一个偏好，避免改动用户的播放设置。
enum SonicoveDownloadQuality: String, CaseIterable, Identifiable {
    case standard
    case higher
    case exhigh
    case lossless
    case hires
    case master

    static let storageKey = "sonicove.downloadQuality"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return sonicoveLocalized("标准", "Standard")
        case .higher: return sonicoveLocalized("较高", "Higher")
        case .exhigh: return sonicoveLocalized("极高", "Very High")
        case .lossless: return sonicoveLocalized("无损", "Lossless")
        case .hires: return "Hi-Res"
        case .master: return "Master"
        }
    }

    /// 下载面板里的档位写法（跟随主流音乐 App：母带 / Hi-Res / 无损 / 码率）
    var sheetTitle: String {
        switch self {
        case .master: return "超清母带 / Master"
        case .hires: return "高清 / Hi-Res"
        case .lossless: return "无损 FLAC"
        case .exhigh: return "极高 320 kbps"
        case .higher: return "较高 192 kbps"
        case .standard: return "标准 128 kbps"
        }
    }

    /// 官方接口使用的档位
    var audioQuality: SonicoveAudioQuality {
        switch self {
        case .standard: return .standard
        case .higher: return .higher
        case .exhigh: return .exhigh
        case .lossless: return .lossless
        case .hires: return .hires
        case .master: return .master
        }
    }

    /// 第三方音源使用的档位
    var thirdPartyQuality: ThirdPartyAudioQuality {
        switch self {
        case .standard: return .kb128
        case .higher: return .kb320
        case .exhigh: return .kb320
        case .lossless: return .flac
        case .hires: return .hires
        case .master: return .master
        }
    }

    static var current: SonicoveDownloadQuality {
        let raw = UserDefaults.standard.string(forKey: storageKey) ?? SonicoveDownloadQuality.lossless.rawValue
        return SonicoveDownloadQuality(rawValue: raw) ?? .lossless
    }

    /// 档位由高到低，下载失败时按顺序降级
    var fallbackChain: [SonicoveDownloadQuality] {
        let order: [SonicoveDownloadQuality] = [.master, .hires, .lossless, .exhigh, .higher, .standard]
        guard let start = order.firstIndex(of: self) else { return order }
        return Array(order[start...])
    }
}

// MARK: - 单曲下载

/// 解析出的可下载地址
struct SonicoveDownloadSource {
    let url: URL
    let quality: SonicoveDownloadQuality
    let sourceName: String?
}

@MainActor
final class SongDownloader {
    static let shared = SongDownloader()

    private init() {}

    /// 解析一首歌的可下载地址：先走官方接口，再走第三方音源，档位逐级降级。
    func resolveSource(for song: Song, quality: SonicoveDownloadQuality) async -> SonicoveDownloadSource? {
        for current in quality.fallbackChain {
            if let source = await resolve(song: song, quality: current) {
                return source
            }
        }
        return nil
    }

    private func resolve(song: Song, quality: SonicoveDownloadQuality) async -> SonicoveDownloadSource? {
        switch song.source {
        case .netease:
            if let infos = try? await NetEaseAPI.shared.songURLInfo(ids: [song.id], level: quality.audioQuality.level),
               let info = infos[song.id],
               let raw = info.url,
               info.freeTrial != true,
               let url = URL(string: raw) {
                return SonicoveDownloadSource(url: url, quality: quality, sourceName: "网易云音乐")
            }
            if let resolved = await UnblockService.resolve(
                name: song.name,
                artists: song.artists,
                neteaseID: song.id,
                songSource: .netease,
                quality: quality.thirdPartyQuality,
                strict: false,
                thirdPartyPlatform: song.thirdPartyPlatform,
                thirdPartySongID: song.thirdPartySongID
            ) {
                return SonicoveDownloadSource(url: resolved.url, quality: quality, sourceName: resolved.source)
            }
            return nil

        case .qq:
            if let raw = try? await QQMusicAPI.shared.songURL(songmid: song.qqMid ?? String(song.id), mediaMid: song.qqMediaMid, br: Self.qqBR(for: quality)),
               let url = URL(string: raw) {
                return SonicoveDownloadSource(url: url, quality: quality, sourceName: "QQ音乐")
            }
            if let resolved = await UnblockService.resolve(
                name: song.name,
                artists: song.artists,
                neteaseID: song.id,
                songSource: .qq,
                qqMid: song.qqMid,
                qqMediaMid: song.qqMediaMid,
                quality: quality.thirdPartyQuality,
                strict: false,
                thirdPartyPlatform: song.thirdPartyPlatform,
                thirdPartySongID: song.thirdPartySongID
            ) {
                return SonicoveDownloadSource(url: resolved.url, quality: quality, sourceName: resolved.source)
            }
            return nil

        case .kugou:
            if let raw = try? await KugouMusicAPI.shared.songURL(song: song, quality: quality.audioQuality),
               let url = URL(string: raw) {
                return SonicoveDownloadSource(url: url, quality: quality, sourceName: "酷狗音乐")
            }
            if let resolved = await UnblockService.resolve(
                name: song.name,
                artists: song.artists,
                neteaseID: song.id,
                songSource: .kugou,
                kugouID: song.kugouHash,
                quality: quality.thirdPartyQuality,
                strict: false,
                thirdPartyPlatform: song.thirdPartyPlatform,
                thirdPartySongID: song.thirdPartySongID
            ) {
                return SonicoveDownloadSource(url: resolved.url, quality: quality, sourceName: resolved.source)
            }
            return nil

        case .kuwo, .migu:
            if let resolved = await UnblockService.resolve(
                name: song.name,
                artists: song.artists,
                neteaseID: song.id,
                songSource: song.source,
                quality: quality.thirdPartyQuality,
                strict: false,
                thirdPartyPlatform: song.thirdPartyPlatform,
                thirdPartySongID: song.thirdPartySongID
            ) {
                return SonicoveDownloadSource(url: resolved.url, quality: quality, sourceName: resolved.source)
            }
            return nil
        }
    }

    private static func qqBR(for quality: SonicoveDownloadQuality) -> String {
        switch quality {
        case .standard: return "M500"
        case .higher, .exhigh: return "M800"
        default: return "F000"
        }
    }

    /// 下载到本地下载目录，返回保存后的文件路径。
    func download(song: Song, quality: SonicoveDownloadQuality, progress: ((Double) -> Void)? = nil) async throws -> URL {
        guard let source = await resolveSource(for: song, quality: quality) else {
            throw SongDownloadError.unavailable
        }
        var request = URLRequest(url: source.url)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")

        let (tempURL, response) = try await URLSession.shared.download(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw SongDownloadError.http(http.statusCode)
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: tempURL.path)[.size] as? Int) ?? 0
        guard size > 64 * 1024 else {
            try? FileManager.default.removeItem(at: tempURL)
            throw SongDownloadError.invalidAudio
        }

        let directory = DownloadStore.shared.directory()
        let fileName = DownloadStore.fileName(for: song, sourceName: source.sourceName)
        let destination = directory.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: tempURL, to: destination)
        progress?(1)
        return destination
    }
}

enum SongDownloadError: LocalizedError {
    case unavailable
    case http(Int)
    case invalidAudio

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return sonicoveLocalized("无法解析下载地址（可能是 VIP 歌曲或音源不可用）", "Could not resolve a download URL")
        case .http(let code):
            return sonicoveLocalized("下载失败（HTTP \(code)）", "Download failed (HTTP \(code))")
        case .invalidAudio:
            return sonicoveLocalized("返回内容不是有效音频", "Response is not valid audio")
        }
    }
}

// MARK: - 下载记录

struct DownloadRecord: Codable, Identifiable, Hashable {
    var id: String { identityKey }
    let identityKey: String
    let name: String
    let artists: String
    let album: String
    let fileName: String
    let quality: String
    let bytes: Int
    let createdAt: Date
}

@MainActor
final class DownloadStore: ObservableObject {
    static let shared = DownloadStore()

    @Published private(set) var records: [DownloadRecord] = []

    private let defaults = UserDefaults.standard
    private let key = "sonicove.downloads.v1"

    private init() {
        load()
    }

    /// 自定义下载目录（相对 Documents 的子目录名，默认 Downloads）
    static let folderKey = "sonicove.downloads.folder"
    @Published private(set) var folderName: String = UserDefaults.standard.string(forKey: DownloadStore.folderKey) ?? "Downloads"

    /// 修改下载目录名（只允许简单文件夹名，避免路径穿越）
    func setFolderName(_ name: String) {
        let cleaned = name
            .replacingOccurrences(of: "/", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        folderName = cleaned
        UserDefaults.standard.set(cleaned, forKey: Self.folderKey)
        objectWillChange.send()
    }

    /// 下载目录：应用 Documents/<自定义目录>，开启文件共享后可通过「文件」App 访问
    func directory() -> URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent(folderName, isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func fileName(for song: Song, sourceName: String?) -> String {
        let safe = song.name
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        let artist = song.artists.replacingOccurrences(of: "/", with: "_")
        let suffix = sourceName.map { "_\($0)" } ?? ""
        return "\(safe) - \(artist)\(suffix)-\(song.id).m4a"
    }

    func add(record: DownloadRecord) {
        records.removeAll { $0.identityKey == record.identityKey }
        records.insert(record, at: 0)
        save()
    }

    /// 把外部导入的音频复制进下载目录，并登记为一条下载记录
    @discardableResult
    func importFile(from url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let name = url.lastPathComponent
        let destination = directory().appendingPathComponent(name)
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.copyItem(at: url, to: destination)
        } catch {
            return false
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: destination.path)[.size] as? Int) ?? 0
        add(record: DownloadRecord(
            identityKey: "local-\(name)-\(size)",
            name: (name as NSString).deletingPathExtension,
            artists: sonicoveLocalized("本地文件", "Local file"),
            album: "",
            fileName: name,
            quality: sonicoveLocalized("本地", "Local"),
            bytes: size,
            createdAt: Date()
        ))
        return true
    }

    func isDownloaded(_ song: Song) -> Bool {
        records.contains { $0.identityKey == song.identityKey }
    }

    func remove(record: DownloadRecord) {
        let url = directory().appendingPathComponent(record.fileName)
        try? FileManager.default.removeItem(at: url)
        records.removeAll { $0.identityKey == record.identityKey }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(records) {
            defaults.set(data, forKey: key)
        }
    }

    private func load() {
        guard let data = defaults.data(forKey: key),
              let saved = try? JSONDecoder().decode([DownloadRecord].self, from: data) else { return }
        records = saved
    }
}

// MARK: - 批量下载管理

/// 单曲下载状态（正在下载分页按曲展示）
struct DownloadTaskItem: Identifiable, Hashable {
    enum State: String {
        case waiting
        case downloading
        case finished
        case failed
    }

    let song: Song
    var state: State
    var id: String { song.identityKey }
}

@MainActor
final class BatchDownloader: ObservableObject {
    static let shared = BatchDownloader()

    @Published private(set) var isRunning = false
    @Published private(set) var title = ""
    @Published private(set) var finished = 0
    @Published private(set) var total = 0
    @Published private(set) var currentName = ""
    @Published private(set) var failed = 0

    @Published private(set) var isPaused = false
    /// 本次批量下载的每一首歌及其状态（按曲显示）
    @Published private(set) var items: [DownloadTaskItem] = []
    /// 当前正在下载的那首歌的进度（0...1），无进度回调时为 nil
    @Published private(set) var currentProgress: Double = 0

    private var task: Task<Void, Never>?
    private var pendingSongs: [Song]?
    private var pendingQuality: SonicoveDownloadQuality?

    private init() {}

    func start(songs: [Song], title: String, quality: SonicoveDownloadQuality) {
        // 上一次任务如果被系统中断（后台/崩溃），isRunning 会残留为 true，这里做兜底清理
        if isRunning {
            if task == nil || task?.isCancelled == true {
                isRunning = false
            } else {
                return
            }
        }
        let unique = Self.deduplicated(songs)
        guard !unique.isEmpty else {
            ToastCenter.shared.show(sonicoveLocalized("没有可下载的歌曲", "Nothing to download"))
            return
        }
        self.title = title
        total = unique.count
        finished = 0
        failed = 0
        isRunning = true
        isPaused = false
        pendingSongs = nil
        pendingQuality = quality
        items = unique.map { DownloadTaskItem(song: $0, state: .waiting) }

        task = Task { [weak self] in
            guard let self else { return }
            defer {
                // 无论正常结束、取消还是抛错，都要把运行状态复位
                self.isRunning = false
                self.currentName = ""
            }
            for song in unique {
                if Task.isCancelled { break }
                if self.isPaused {
                    // 暂停：把当前及剩余歌曲留到「继续」时接着下载
                    if let startIndex = unique.firstIndex(of: song) {
                        self.pendingSongs = Array(unique[startIndex...])
                    }
                    self.pendingQuality = quality
                    break
                }
                self.currentName = song.name
                self.currentProgress = 0
                self.update(song: song, state: .downloading)
                if self.store().isDownloaded(song) {
                    self.update(song: song, state: .finished)
                    self.finished += 1
                    continue
                }
                do {
                    let url = try await SongDownloader.shared.download(song: song, quality: quality)
                    let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
                    self.store().add(record: DownloadRecord(
                        identityKey: song.identityKey,
                        name: song.name,
                        artists: song.artists,
                        album: song.album,
                        fileName: url.lastPathComponent,
                        quality: quality.title,
                        bytes: size,
                        createdAt: Date()
                    ))
                    self.update(song: song, state: .finished)
                    self.currentProgress = 1
                } catch {
                    self.failed += 1
                    self.update(song: song, state: .failed)
                    SonicoveLogger.shared.log("下载失败：\(song.name) \(error.localizedDescription)", level: .warn)
                }
                self.finished += 1
            }
            self.isRunning = false
            self.currentName = ""
            ToastCenter.shared.show(sonicoveLocalized(
                "批量下载完成：成功 \(self.finished - self.failed) 首",
                "Download finished: \(self.finished - self.failed) saved"
            ))
        }
    }

    /// 暂停：当前歌曲下载完后不再继续下一首
    func pause() {
        isPaused = true
        SonicoveLogger.shared.log("批量下载已暂停", level: .info)
    }

    /// 继续：接着当前进度往下下载
    func resume() {
        guard isPaused else { return }
        isPaused = false
        if !isRunning, let remaining = pendingSongs, !remaining.isEmpty {
            let quality = pendingQuality ?? .current
            start(songs: remaining, title: title, quality: quality)
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        isRunning = false
        isPaused = false
        pendingSongs = nil
    }

    private func store() -> DownloadStore { DownloadStore.shared }

    /// 更新某首歌在本次任务里的状态
    private func update(song: Song, state: DownloadTaskItem.State) {
        guard let index = items.firstIndex(where: { $0.song.identityKey == song.identityKey }) else { return }
        items[index].state = state
    }

    private static func deduplicated(_ songs: [Song]) -> [Song] {
        var seen = Set<String>()
        return songs.filter { seen.insert($0.identityKey).inserted }
    }
}

// MARK: - 下载面板（半屏可拉起全屏）

struct DownloadSheet: View {
    let songs: [Song]
    let title: String

    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var batch = BatchDownloader.shared
    @AppStorage(SonicoveDownloadQuality.storageKey) private var qualityRaw = SonicoveDownloadQuality.lossless.rawValue
    @State private var selectedKeys: Set<String> = []
    @State private var didInitSelection = false

    private var quality: SonicoveDownloadQuality {
        SonicoveDownloadQuality(rawValue: qualityRaw) ?? .lossless
    }

    private var uniqueSongs: [Song] {
        var seen = Set<String>()
        return songs.filter { seen.insert($0.identityKey).inserted }
    }

    private var selectedSongs: [Song] {
        uniqueSongs.filter { selectedKeys.contains($0.identityKey) }
    }

    private var allSelected: Bool {
        !uniqueSongs.isEmpty && selectedKeys.count == uniqueSongs.count
    }

    var body: some View {
        SonicoveNavigationStack {
            ZStack {
                GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
                VStack(spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            qualityBlock
                            songBlock
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                        .padding(.bottom, 16)
                    }
                    .sonicoveScrollIndicatorsHidden()
                    bottomBar
                }
            }
            .navigationTitle(sonicoveLocalized("下载设置", "Download settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        SonicoveHaptics.tap()
                        dismiss()
                    } label: {
                        Text(sonicoveLocalized("取消", "Cancel"))
                            .font(SonicoveFont.appFont(15, .semibold))
                            .foregroundStyle(Color.sonicoveAmber)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background { Capsule().fill(Color.sonicoveComment.opacity(0.18)) }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .modifier(SonicoveSheetModifier(detents: [.large], dragIndicator: true))
        .onAppear {
            guard !didInitSelection else { return }
            didInitSelection = true
            selectedKeys = Set(uniqueSongs.map(\.identityKey))
        }
    }

    // MARK: - 下载音质（整块卡片，选中行右侧打勾）

    private var qualityBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(sonicoveLocalized("下载音质", "Download quality"))
                .font(SonicoveFont.appFont(13, .semibold))
                .foregroundStyle(Color.sonicoveComment)
                .padding(.leading, 6)
            VStack(spacing: 0) {
                ForEach(Array(SonicoveDownloadQuality.allCases.enumerated()), id: \.element.id) { index, item in
                    if index > 0 {
                        Rectangle()
                            .fill(Color.sonicoveLabel.opacity(0.08))
                            .frame(height: 1)
                            .padding(.leading, 16)
                    }
                    Button {
                        SonicoveHaptics.select()
                        qualityRaw = item.rawValue
                    } label: {
                        HStack(spacing: 12) {
                            Text(item.sheetTitle)
                                .font(SonicoveFont.appFont(15, .semibold))
                                .foregroundStyle(Color.sonicoveLabel)
                            Spacer(minLength: 8)
                            if item == quality {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(Color.sonicoveAmber)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 18)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Text(sonicoveLocalized("不支持音质会自动降级，并显示实际下载音质", "Unsupported quality is downgraded automatically"))
                    .font(SonicoveFont.appFont(12))
                    .foregroundStyle(Color.sonicoveComment)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 2)
                    .padding(.bottom, 18)
            }
            .background { SonicoveGlass(shape: RoundedRectangle(cornerRadius: 22, style: .continuous)) }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    // MARK: - 选择歌曲

    private var songBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(sonicoveLocalized("选择歌曲", "Select songs") + "（\(selectedSongs.count)/\(uniqueSongs.count)）")
                    .font(SonicoveFont.appFont(13, .semibold))
                    .foregroundStyle(Color.sonicoveComment)
                Spacer(minLength: 8)
                Button {
                    SonicoveHaptics.select()
                    if allSelected {
                        selectedKeys.removeAll()
                    } else {
                        selectedKeys = Set(uniqueSongs.map(\.identityKey))
                    }
                } label: {
                    Text(allSelected ? sonicoveLocalized("全不选", "Clear") : sonicoveLocalized("全选", "All"))
                        .font(SonicoveFont.appFont(13, .semibold))
                        .foregroundStyle(Color.sonicoveAmber)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 6)

            VStack(spacing: 0) {
                ForEach(Array(uniqueSongs.prefix(200).enumerated()), id: \.element.identityKey) { index, song in
                    if index > 0 {
                        Rectangle()
                            .fill(Color.sonicoveLabel.opacity(0.08))
                            .frame(height: 1)
                            .padding(.leading, 52)
                    }
                    downloadRow(song)
                }
            }
            .background { SonicoveGlass(shape: RoundedRectangle(cornerRadius: 22, style: .continuous)) }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    private func downloadRow(_ song: Song) -> some View {
        let isOn = selectedKeys.contains(song.identityKey)
        return Button {
            SonicoveHaptics.tap()
            if isOn {
                selectedKeys.remove(song.identityKey)
            } else {
                selectedKeys.insert(song.identityKey)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(isOn ? Color.sonicoveAmber : Color.sonicoveComment.opacity(0.55))
                VStack(alignment: .leading, spacing: 3) {
                    Text(song.name)
                        .font(SonicoveFont.appFont(15, .medium))
                        .foregroundStyle(Color.sonicoveLabel)
                        .lineLimit(1)
                    Text(song.artists.isEmpty ? song.album : song.artists)
                        .font(SonicoveFont.appFont(12))
                        .foregroundStyle(Color.sonicoveComment)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(song.formattedDuration)
                    .font(SonicoveFont.appFont(11))
                    .foregroundStyle(Color.sonicoveComment)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 底部固定下载按钮

    private var bottomBar: some View {
        VStack(spacing: 10) {
            if batch.isRunning {
                VStack(spacing: 6) {
                    ProgressView(value: Double(batch.finished), total: Double(max(batch.total, 1)))
                        .tint(Color.sonicoveAmber)
                    HStack(spacing: 8) {
                        Text("\(batch.finished)/\(batch.total) · \(batch.currentName)")
                            .font(SonicoveFont.appFont(11))
                            .foregroundStyle(Color.sonicoveComment)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Button(role: .destructive) {
                            batch.cancel()
                        } label: {
                            Text(sonicoveLocalized("停止下载", "Stop"))
                                .font(SonicoveFont.appFont(12, .semibold))
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
            }
            Button {
                let chosen = selectedSongs
                guard !chosen.isEmpty else {
                    ToastCenter.shared.show(sonicoveLocalized("请先选择要下载的歌曲", "Select songs first"))
                    return
                }
                SonicoveHaptics.success()
                batch.start(songs: chosen, title: title, quality: quality)
                ToastCenter.shared.show(sonicoveLocalized(
                    "开始下载 \(chosen.count) 首",
                    "Downloading \(chosen.count) songs"
                ))
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 18, weight: .semibold))
                    Text(sonicoveLocalized("下载所选歌曲", "Download selected") + "（\(selectedSongs.count)）")
                        .font(SonicoveFont.appFont(17, .bold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background {
                    Capsule().fill(selectedSongs.isEmpty ? Color.sonicoveComment.opacity(0.35) : Color.sonicoveAmber)
                }
            }
            .buttonStyle(GlassPressButtonStyle(scale: 0.97))
            // 只按「是否选了歌」禁用：即使上次任务状态残留，点一下也能恢复
            .disabled(selectedSongs.isEmpty)
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
        }
        .padding(.top, 8)
        .background(.ultraThinMaterial)
    }
}

// MARK: - 详情页下载按钮（播放按钮旁）

/// 播放列表 / 榜单 / 每日推荐等页面通用：播放按钮右侧的圆形下载入口。
struct SonicoveDownloadButton: View {
    let songs: [Song]
    var title: String = ""
    @State private var showSheet = false

    var body: some View {
        Button {
            SonicoveHaptics.tap()
            showSheet = true
        } label: {
            Image(systemName: "arrow.down")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.sonicoveLabel)
                .frame(width: 46, height: 46)
                .background {
                    SonicoveGlass(shape: Circle(), forceLiquid: true)
                }
        }
        .buttonStyle(GlassPressButtonStyle(scale: 0.94))
        .disabled(songs.isEmpty)
        .sheet(isPresented: $showSheet) {
            DownloadSheet(songs: songs, title: title)
        }
    }
}

// MARK: - 下载管理页面（我的 → 下载管理）

struct DownloadManagerSheet: View {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.dismiss) private var dismissAction
    @ObservedObject private var store = DownloadStore.shared
    @ObservedObject private var batch = BatchDownloader.shared

    @State private var shareItem: ShareURL?
    @State private var confirmClear = false
    @State private var showFileImporter = false
    @State private var showFolderPrompt = false
    @State private var folderDraft = ""
    @State private var selection: Set<String> = []
    @State private var isSelecting = false
    /// 两个分页：正在下载 / 已下载
    @State private var tab = 0
    @State private var confirmDeleteSelection = false

    private struct ShareURL: Identifiable {
        let url: URL
        var id: String { url.path }
    }

    var body: some View {
        SonicoveNavigationStack {
            ZStack {
                GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
                VStack(spacing: 0) {
                    Picker("", selection: $tab) {
                        Text(sonicoveLocalized("正在下载", "Downloading"))
                            .tag(0)
                        Text(sonicoveLocalized("已下载", "Downloaded"))
                            .tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 6)

                    if tab == 0 {
                        downloadingPage
                    } else {
                        downloadedPage
                    }
                }
            }
            .navigationTitle(isSelecting
                             ? sonicoveLocalized("已选 \(selection.count) 首", "\(selection.count) selected")
                             : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.audio],
            allowsMultipleSelection: true
        ) { result in
            guard case .success(let urls) = result else { return }
            var imported = 0
            for url in urls where store.importFile(from: url) { imported += 1 }
            ToastCenter.shared.show(sonicoveLocalized(
                imported > 0 ? "已添加 \(imported) 个本地文件" : "添加失败，请换一个音频文件",
                imported > 0 ? "Added \(imported) file(s)" : "Import failed"
            ))
        }
        .alert(sonicoveLocalized("自定义下载位置", "Download location"), isPresented: $showFolderPrompt) {
            TextField("Downloads", text: $folderDraft)
            Button(sonicoveLocalized("保存", "Save")) {
                store.setFolderName(folderDraft)
                ToastCenter.shared.show(sonicoveLocalized("下载目录已改为 \(store.folderName)", "Folder set to \(store.folderName)"))
            }
            Button(sonicoveLocalized("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(sonicoveLocalized(
                "新下载的歌曲会保存到「文件」App 中 Sonicove/\(folderDraft.isEmpty ? "Downloads" : folderDraft) 目录。",
                "New downloads are saved under the app folder in Files."
            ))
        }
        .sheet(item: $shareItem) { item in
            ShareSheet(items: [item.url])
        }
        .confirmationDialog(
            sonicoveLocalized("清空全部下载？", "Clear all downloads?"),
            isPresented: $confirmClear,
            titleVisibility: .visible
        ) {
            Button(sonicoveLocalized("清空", "Clear"), role: .destructive) {
                for record in store.records { store.remove(record: record) }
                SonicoveHaptics.success()
            }
            Button(sonicoveLocalized("取消", "Cancel"), role: .cancel) {}
        }
        .confirmationDialog(
            sonicoveLocalized("删除选中的 \(selection.count) 首？", "Delete \(selection.count) items?"),
            isPresented: $confirmDeleteSelection,
            titleVisibility: .visible
        ) {
            Button(sonicoveLocalized("删除", "Delete"), role: .destructive) {
                for record in store.records where selection.contains(record.identityKey) {
                    store.remove(record: record)
                }
                selection.removeAll()
                isSelecting = false
                SonicoveHaptics.success()
            }
            Button(sonicoveLocalized("取消", "Cancel"), role: .cancel) {}
        }
    }

    // MARK: 工具栏

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            if isSelecting {
                Button(sonicoveLocalized("取消", "Cancel")) {
                    selection.removeAll()
                    isSelecting = false
                }
                .foregroundStyle(Color.sonicoveAmber)
            } else {
                Button(sonicoveLocalized("完成", "Done")) { dismissAction() }
                    .foregroundStyle(Color.sonicoveAmber)
            }
        }
        ToolbarItemGroup(placement: .confirmationAction) {
            if isSelecting {
                Button {
                    SonicoveHaptics.tap()
                    confirmDeleteSelection = true
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(selection.isEmpty ? Color.sonicoveComment : Color.red)
                }
                .disabled(selection.isEmpty)
            } else {
                // 添加本地文件
                Button {
                    SonicoveHaptics.tap()
                    showFileImporter = true
                } label: {
                    Image(systemName: "doc.badge.plus")
                        .foregroundStyle(Color.sonicoveAmber)
                }
                // 自定义下载位置
                Button {
                    SonicoveHaptics.tap()
                    folderDraft = store.folderName
                    showFolderPrompt = true
                } label: {
                    Image(systemName: "folder")
                        .foregroundStyle(Color.sonicoveAmber)
                }
                // 清空
                Button {
                    SonicoveHaptics.tap()
                    confirmClear = true
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(Color.sonicoveAmber)
                }
                .disabled(store.records.isEmpty && !batch.isRunning)
            }
        }
    }

    // MARK: 列表

    /// 正在下载：按曲展示每一首的下载状态（不合并成一个进度条）
    @ViewBuilder
    private var downloadingPage: some View {
        if batch.isRunning || batch.isPaused {
            List {
                Section {
                    ForEach(batch.items) { item in
                        downloadTaskRow(item)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                } header: {
                    HStack {
                        Text(batch.isPaused
                             ? sonicoveLocalized("已暂停", "Paused")
                             : sonicoveLocalized("正在下载 \(batch.finished)/\(batch.total)", "Downloading \(batch.finished)/\(batch.total)"))
                        Spacer()
                        Button {
                            SonicoveHaptics.tap()
                            batch.isPaused ? batch.resume() : batch.pause()
                        } label: {
                            Image(systemName: batch.isPaused ? "play.circle.fill" : "pause.circle.fill")
                                .font(.system(size: 20))
                                .foregroundStyle(Color.sonicoveAmber)
                        }
                        .buttonStyle(.plain)
                    }
                    .font(SonicoveFont.appFont(12))
                    .foregroundStyle(Color.sonicoveComment)
                }
            }
            .sonicoveScrollContentBackgroundHidden()
            .listStyle(.plain)
        } else {
            VStack(spacing: 12) {
                Image(systemName: "arrow.down.to.line.circle")
                    .font(.system(size: 48, weight: .light))
                    .foregroundStyle(Color.sonicoveComment.opacity(0.7))
                Text(sonicoveLocalized("没有正在下载的任务", "No active downloads"))
                    .font(SonicoveFont.appFont(16, .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                Text(sonicoveLocalized("在歌曲列表点右侧下载按钮开始下载", "Start from any song list"))
                    .font(SonicoveFont.appFont(12))
                    .foregroundStyle(Color.sonicoveComment)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// 已下载：完整列表（长按多选、左滑分享 / 删除）
    @ViewBuilder
    private var downloadedPage: some View {
        if store.records.isEmpty {
            emptyState
        } else {
            contentList
        }
    }

    /// 已下载列表本体
    private var contentList: some View {
        List {
            Section {
                ForEach(store.records) { record in
                    row(record)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                store.remove(record: record)
                                SonicoveHaptics.success()
                            } label: {
                                Label(sonicoveLocalized("删除", "Delete"), systemImage: "trash")
                            }
                            Button {
                                shareItem = ShareURL(url: store.directory().appendingPathComponent(record.fileName))
                            } label: {
                                Label(sonicoveLocalized("分享", "Share"), systemImage: "square.and.arrow.up")
                            }
                            .tint(Color.sonicoveAmber)
                        }
                        .contextMenu {
                            Button {
                                isSelecting = true
                                selection = [record.identityKey]
                            } label: {
                                Label(sonicoveLocalized("多选", "Select"), systemImage: "checkmark.circle")
                            }
                            Button {
                                shareItem = ShareURL(url: store.directory().appendingPathComponent(record.fileName))
                            } label: {
                                Label(sonicoveLocalized("分享文件", "Share file"), systemImage: "square.and.arrow.up")
                            }
                            Button(role: .destructive) {
                                store.remove(record: record)
                                SonicoveHaptics.success()
                            } label: {
                                Label(sonicoveLocalized("删除", "Delete"), systemImage: "trash")
                            }
                        }
                }
            } header: {
                HStack {
                    Text(sonicoveLocalized("已下载 \(store.records.count) 首", "\(store.records.count) downloaded"))
                    Spacer()
                    Text(totalSizeText)
                }
                .font(SonicoveFont.appFont(12))
                .foregroundStyle(Color.sonicoveComment)
            }
        }
        .sonicoveScrollContentBackgroundHidden()
        .listStyle(.plain)
        .environment(\.editMode, .constant(isSelecting ? .active : .inactive))
    }

    /// 正在下载里的单曲行：图标 + 歌名 + 状态（等待 / 下载中 / 完成 / 失败）
    private func downloadTaskRow(_ item: DownloadTaskItem) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon(for: item.state))
                .font(.system(size: 20))
                .foregroundStyle(color(for: item.state))
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.song.name)
                    .font(SonicoveFont.appFont(14, .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                    .lineLimit(1)
                Text("\(item.song.artists) · \(statusText(item.state))")
                    .font(SonicoveFont.appFont(11))
                    .foregroundStyle(Color.sonicoveComment)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if item.state == .downloading {
                ProgressView()
                    .tint(Color.sonicoveAmber)
            }
        }
        .padding(.vertical, 6)
    }

    private func icon(for state: DownloadTaskItem.State) -> String {
        switch state {
        case .waiting: return "clock"
        case .downloading: return "arrow.down.circle"
        case .finished: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle"
        }
    }

    private func color(for state: DownloadTaskItem.State) -> Color {
        switch state {
        case .waiting: return Color.sonicoveComment.opacity(0.8)
        case .downloading: return Color.sonicoveAmber
        case .finished: return .green
        case .failed: return .red
        }
    }

    private func statusText(_ state: DownloadTaskItem.State) -> String {
        switch state {
        case .waiting: return sonicoveLocalized("等待下载", "Waiting")
        case .downloading: return sonicoveLocalized("正在下载", "Downloading")
        case .finished: return sonicoveLocalized("已完成", "Done")
        case .failed: return sonicoveLocalized("下载失败", "Failed")
        }
    }

    private var activeDownloadRow: some View {
        HStack(spacing: 12) {
            Image(systemName: batch.isPaused ? "pause.circle.fill" : "arrow.down.circle.fill")
                .font(.system(size: 22))
                .foregroundStyle(Color.sonicoveAmber)
            VStack(alignment: .leading, spacing: 3) {
                Text(batch.isPaused
                     ? sonicoveLocalized("已暂停", "Paused")
                     : sonicoveLocalized("正在下载 \(batch.finished)/\(batch.total)", "Downloading \(batch.finished)/\(batch.total)"))
                    .font(SonicoveFont.appFont(14, .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                Text(batch.currentName)
                    .font(SonicoveFont.appFont(11))
                    .foregroundStyle(Color.sonicoveComment)
                    .lineLimit(1)
                ProgressView(value: Double(batch.finished), total: Double(max(batch.total, 1)))
                    .tint(Color.sonicoveAmber)
            }
            Spacer(minLength: 8)
            if batch.isPaused {
                Button {
                    SonicoveHaptics.tap()
                    batch.resume()
                } label: {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(Color.sonicoveAmber)
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    SonicoveHaptics.tap()
                    batch.pause()
                } label: {
                    Image(systemName: "pause.circle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(Color.sonicoveAmber)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background { SonicoveGlass(shape: RoundedRectangle(cornerRadius: 18, style: .continuous)) }
    }

    private var totalSizeText: String {
        let bytes = store.records.reduce(0) { $0 + $1.bytes }
        return String(format: "%.1f MB", Double(bytes) / 1024 / 1024)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(Color.sonicoveComment.opacity(0.7))
            Text(sonicoveLocalized("暂无下载", "Nothing downloaded yet"))
                .font(SonicoveFont.appFont(17, .semibold))
                .foregroundStyle(Color.sonicoveLabel)
            Text(sonicoveLocalized(
                "在歌曲列表点右侧下载按钮，或用右上角「添加本地文件」导入音频",
                "Tap the download button in any song list, or add local files from the toolbar"
            ))
            .font(SonicoveFont.appFont(12))
            .foregroundStyle(Color.sonicoveComment)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func row(_ record: DownloadRecord) -> some View {
        HStack(spacing: 12) {
            if isSelecting {
                Image(systemName: selection.contains(record.identityKey) ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 19))
                    .foregroundStyle(selection.contains(record.identityKey) ? Color.sonicoveAmber : Color.sonicoveComment.opacity(0.6))
            }
            Image(systemName: "music.note")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.sonicoveAmber)
                .frame(width: 44, height: 44)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(record.name)
                    .font(SonicoveFont.appFont(14, .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                    .lineLimit(1)
                Text("\(record.artists) · \(record.quality)")
                    .font(SonicoveFont.appFont(11))
                    .foregroundStyle(Color.sonicoveComment)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(String(format: "%.1f MB", Double(record.bytes) / 1024 / 1024))
                .font(SonicoveFont.appFont(11))
                .foregroundStyle(Color.sonicoveComment)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture {
            guard isSelecting else { return }
            SonicoveHaptics.tap()
            if selection.contains(record.identityKey) {
                selection.remove(record.identityKey)
            } else {
                selection.insert(record.identityKey)
            }
        }
        .onLongPressGesture(minimumDuration: 0.45) {
            SonicoveHaptics.select()
            withAnimation(.easeInOut(duration: 0.18)) {
                isSelecting = true
                selection.insert(record.identityKey)
            }
        }
    }
}
