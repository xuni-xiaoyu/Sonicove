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
                strict: false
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
                strict: false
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
                strict: false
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
                strict: false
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

    /// 下载目录：应用 Documents/Downloads，开启文件共享后可通过「文件」App 访问
    func directory() -> URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("Downloads", isDirectory: true)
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

@MainActor
final class BatchDownloader: ObservableObject {
    static let shared = BatchDownloader()

    @Published private(set) var isRunning = false
    @Published private(set) var title = ""
    @Published private(set) var finished = 0
    @Published private(set) var total = 0
    @Published private(set) var currentName = ""
    @Published private(set) var failed = 0

    private var task: Task<Void, Never>?

    private init() {}

    func start(songs: [Song], title: String, quality: SonicoveDownloadQuality) {
        guard !isRunning else { return }
        let unique = Self.deduplicated(songs)
        guard !unique.isEmpty else { return }
        self.title = title
        total = unique.count
        finished = 0
        failed = 0
        isRunning = true

        task = Task { [weak self] in
            guard let self else { return }
            for song in unique {
                if Task.isCancelled { break }
                self.currentName = song.name
                if self.store().isDownloaded(song) {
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
                } catch {
                    self.failed += 1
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

    func cancel() {
        task?.cancel()
        task = nil
        isRunning = false
    }

    private func store() -> DownloadStore { DownloadStore.shared }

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

    var body: some View {
        SonicoveNavigationStack {
            ZStack {
                GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        headerCard
                        qualityCard
                        songListCard
                        startButton
                    }
                    .padding(16)
                }
                .sonicoveScrollIndicatorsHidden()
            }
            .navigationTitle(sonicoveLocalized("下载", "Download"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(sonicoveLocalized("关闭", "Close")) { dismiss() }
                        .foregroundStyle(Color.sonicoveAmber)
                }
            }
        }
        .modifier(SonicoveSheetModifier(detents: [.fraction(0.62), .large], dragIndicator: true))
        .onAppear {
            guard !didInitSelection else { return }
            didInitSelection = true
            selectedKeys = Set(uniqueSongs.map(\.identityKey))
        }
    }

    private var headerCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 32))
                .foregroundStyle(Color.sonicoveAmber)
            VStack(alignment: .leading, spacing: 3) {
                Text(sonicoveLocalized("下载 \(selectedSongs.count) 首歌曲", "Download \(selectedSongs.count) songs"))
                    .font(SonicoveFont.appFont(17, .bold))
                    .foregroundStyle(Color.sonicoveLabel)
                Text(sonicoveLocalized("按顺序下载并保存到本地「下载」文件夹", "Saved in order to the local Downloads folder"))
                    .font(SonicoveFont.appFont(12))
                    .foregroundStyle(Color.sonicoveComment)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background { SonicoveGlass(shape: RoundedRectangle(cornerRadius: 20, style: .continuous)) }
    }

    private var qualityCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(sonicoveLocalized("下载音质", "Quality"))
                .font(SonicoveFont.appFont(12))
                .foregroundStyle(Color.sonicoveComment)
            Picker("下载音质", selection: $qualityRaw) {
                ForEach(SonicoveDownloadQuality.allCases) { item in
                    Text(item.title).tag(item.rawValue)
                }
            }
            .pickerStyle(.menu)
            .tint(Color.sonicoveAmber)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background { SonicoveGlass(shape: RoundedRectangle(cornerRadius: 20, style: .continuous)) }
    }

    private var songListCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title.isEmpty ? sonicoveLocalized("歌曲", "Songs") : title)
                    .font(SonicoveFont.appFont(13, .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                Spacer()
                Button {
                    SonicoveHaptics.select()
                    if selectedKeys.count == uniqueSongs.count {
                        selectedKeys.removeAll()
                    } else {
                        selectedKeys = Set(uniqueSongs.map(\.identityKey))
                    }
                } label: {
                    Text(selectedKeys.count == uniqueSongs.count
                         ? sonicoveLocalized("全不选", "Clear")
                         : sonicoveLocalized("全选", "All"))
                        .font(SonicoveFont.appFont(12, .semibold))
                        .foregroundStyle(Color.sonicoveAmber)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            ForEach(Array(uniqueSongs.prefix(200).enumerated()), id: \.element.identityKey) { index, song in
                Button {
                    SonicoveHaptics.tap()
                    if selectedKeys.contains(song.identityKey) {
                        selectedKeys.remove(song.identityKey)
                    } else {
                        selectedKeys.insert(song.identityKey)
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: selectedKeys.contains(song.identityKey) ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 17))
                            .foregroundStyle(selectedKeys.contains(song.identityKey) ? Color.sonicoveAmber : Color.sonicoveComment.opacity(0.6))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(song.name)
                                .font(SonicoveFont.appFont(14))
                                .foregroundStyle(Color.sonicoveLabel)
                                .lineLimit(1)
                            Text(song.artists)
                                .font(SonicoveFont.appFont(11))
                                .foregroundStyle(Color.sonicoveComment)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Text(song.formattedDuration)
                            .font(SonicoveFont.appFont(11))
                            .foregroundStyle(Color.sonicoveComment)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if index != min(uniqueSongs.count, 200) - 1 {
                    Rectangle()
                        .fill(Color.sonicoveLabel.opacity(0.06))
                        .frame(height: 1)
                        .padding(.leading, 45)
                }
            }
        }
        .background { SonicoveGlass(shape: RoundedRectangle(cornerRadius: 20, style: .continuous)) }
    }

    private var startButton: some View {
        VStack(spacing: 8) {
            if batch.isRunning {
                ProgressView(value: Double(batch.finished), total: Double(max(batch.total, 1)))
                    .tint(Color.sonicoveAmber)
                Text("\(batch.finished)/\(batch.total) · \(batch.currentName)")
                    .font(SonicoveFont.appFont(11))
                    .foregroundStyle(Color.sonicoveComment)
                    .lineLimit(1)
                Button(role: .destructive) {
                    batch.cancel()
                } label: {
                    Text(sonicoveLocalized("停止下载", "Stop"))
                        .font(SonicoveFont.appFont(14, .semibold))
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background { SonicoveGlass(shape: RoundedRectangle(cornerRadius: 16, style: .continuous)) }
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    SonicoveHaptics.tap()
                    let chosen = selectedSongs
                    guard !chosen.isEmpty else { return }
                    batch.start(songs: chosen, title: title, quality: quality)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.to.line")
                        Text(sonicoveLocalized("开始批量下载", "Start download"))
                    }
                    .font(SonicoveFont.appFont(15, .semibold))
                    .foregroundStyle(selectedSongs.isEmpty ? Color.sonicoveComment : Color.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(selectedSongs.isEmpty ? Color.sonicoveGlassFill.opacity(0.5) : Color.sonicoveAmber)
                    }
                }
                .buttonStyle(.plain)
                .disabled(selectedSongs.isEmpty)
            }
        }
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

/// 下载管理：列出已下载歌曲，支持播放、分享、删除与清空；空态与参考界面一致。
struct DownloadManagerSheet: View {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = DownloadStore.shared
    @State private var shareItem: URL?
    @State private var confirmClear = false

    var body: some View {
        SonicoveNavigationStack {
            ZStack {
                GlassBackdrop(customColor: theme.backgroundSyncAll ? theme.customBackground : nil)
                if store.records.isEmpty {
                    emptyState
                } else {
                    List {
                        Section {
                            ForEach(store.records) { record in
                                row(record)
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                            }
                        } header: {
                            HStack {
                                Text(sonicoveLocalized("已下载 \(store.records.count) 首", "\(store.records.count) downloaded"))
                                    .font(SonicoveFont.appFont(12))
                                    .foregroundStyle(Color.sonicoveComment)
                                Spacer()
                                Text(totalSizeText)
                                    .font(SonicoveFont.appFont(12))
                                    .foregroundStyle(Color.sonicoveComment)
                            }
                        }
                    }
                    .sonicoveScrollContentBackgroundHidden()
                    .listStyle(.plain)
                }
            }
            .navigationTitle(sonicoveLocalized("下载管理", "Downloads"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(sonicoveLocalized("完成", "Done")) { dismiss() }
                        .foregroundStyle(Color.sonicoveAmber)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        SonicoveHaptics.tap()
                        confirmClear = true
                    } label: {
                        Image(systemName: "folder")
                            .foregroundStyle(Color.sonicoveAmber)
                    }
                    .disabled(store.records.isEmpty)
                }
            }
        }
        .sheet(item: Binding(
            get: { shareItem.map(ShareItem.init) },
            set: { shareItem = $0?.url }
        )) { item in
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
    }

    private struct ShareItem: Identifiable {
        let url: URL
        var id: String { url.path }
    }

    private var totalSizeText: String {
        let bytes = store.records.reduce(0) { $0 + $1.bytes }
        let mb = Double(bytes) / 1024 / 1024
        return String(format: "%.1f MB", mb)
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
                "在歌曲列表或播放页点右侧的下载按钮即可开始",
                "Tap the download button next to any song list to start"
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
        .contextMenu {
            Button {
                shareItem = store.directory().appendingPathComponent(record.fileName)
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
}
