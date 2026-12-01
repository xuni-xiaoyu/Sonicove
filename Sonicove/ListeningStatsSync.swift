import Foundation
import Combine

// MARK: - 听歌时长 / 播放统计云端同步
//
// 目标：卸载重装后仍能恢复历史听歌时长与播放次数。
// 做法：把累计时长与每首歌的播放次数写进 iCloud 键值存储（NSUbiquitousKeyValueStore），
// 设备本地仍是唯一数据来源，云端只做「只增不减」的合并，避免两台设备互相覆盖。
//
// 降级策略：设备没有登录 iCloud 或没有 ubiquity-kvstore 权限时，同步自动失效，
// 本机统计照常记录，不会丢数据也不会报错打扰用户。

final class ListeningStatsSync: ObservableObject {
    static let shared = ListeningStatsSync()

    /// 开关（默认开启）
    static let enabledKey = "sonicove.listeningSync.enabled"
    /// 云端键
    private let cloudDurationKey = "sonicove.stats.listeningDuration"
    private let cloudCountsKey = "sonicove.stats.playCounts"
    private let cloudUpdatedKey = "sonicove.stats.updatedAt"
    /// 本机记录的上次成功同步时间
    private let lastSyncKey = "sonicove.listeningSync.lastSync"

    /// 播放器的键（与本机统计共用，保持格式一致）
    private let localDurationKey = PlayerManager.listeningDurationKey
    private let localCountsKey = "sonicove.playcounts"

    @Published private(set) var isSyncing = false
    @Published private(set) var lastSyncDate: Date?
    @Published private(set) var statusMessage: String?
    /// iCloud 是否可用（未登录 iCloud / 无权限时为 false）
    @Published private(set) var cloudAvailable: Bool = false

    private var scheduledPush: Task<Void, Never>?
    private var started = false
    /// 由 App 启动时注入的运行中播放器；用来把云端合并结果立刻回填到内存状态。
    private weak var player: PlayerManager?
    private var observer: NSObjectProtocol?

    private init() {
        let saved = UserDefaults.standard.object(forKey: lastSyncKey) as? Double
        lastSyncDate = saved.map { Date(timeIntervalSince1970: $0) }
    }

    var isEnabled: Bool {
        if UserDefaults.standard.object(forKey: Self.enabledKey) == nil { return true }
        return UserDefaults.standard.bool(forKey: Self.enabledKey)
    }

    func setEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
        if enabled {
            Task { _ = await self.syncNow() }
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.statusMessage = sonicoveLocalized("云端同步已关闭", "Cloud sync is off")
            }
        }
    }

    // MARK: 生命周期

    /// App 启动时注入当前播放器实例。
    func attach(player: PlayerManager) {
        self.player = player
    }

    /// App 启动时调用一次：监听云端变化 + 首次合并。
    func start() {
        guard !started else { return }
        started = true
        let available = FileManager.default.ubiquityIdentityToken != nil
        DispatchQueue.main.async { [weak self] in
            self?.cloudAvailable = available
        }
        guard available else {
            statusMessage = sonicoveLocalized(
                "未登录 iCloud，统计暂存本机",
                "iCloud is unavailable; stats stay on this device"
            )
            return
        }
        if observer == nil {
            observer = NotificationCenter.default.addObserver(
                forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                object: NSUbiquitousKeyValueStore.default,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.mergeFromCloud()
                }
            }
        }
        NSUbiquitousKeyValueStore.default.synchronize()
        guard isEnabled else { return }
        Task { await mergeFromCloud() }
    }

    /// 播放过程中调用：延迟合并上传，避免每 15 秒都写一次 iCloud。
    func schedulePush() {
        guard isEnabled, cloudAvailable, started else { return }
        scheduledPush?.cancel()
        scheduledPush = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 60 * 1_000_000_000)
            guard !Task.isCancelled else { return }
            await self?.pushToCloud()
        }
    }

    // MARK: 手动同步

    @discardableResult
    @MainActor
    func syncNow() async -> Bool {
        guard !isSyncing else { return false }
        guard isEnabled else {
            statusMessage = sonicoveLocalized("云端同步已关闭", "Cloud sync is off")
            return false
        }
        isSyncing = true
        cloudAvailable = FileManager.default.ubiquityIdentityToken != nil
        statusMessage = nil

        guard cloudAvailable else {
            isSyncing = false
            statusMessage = sonicoveLocalized(
                "未登录 iCloud，统计暂存本机",
                "iCloud is unavailable; stats stay on this device"
            )
            return false
        }

        NSUbiquitousKeyValueStore.default.synchronize()
        await mergeFromCloud()
        await pushToCloud()
        isSyncing = false
        let now = Date()
        lastSyncDate = now
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: lastSyncKey)
        statusMessage = sonicoveLocalized("已完成同步", "Synced")
        return true
    }

    // MARK: 合并逻辑

    /// 从云端拉取并与本机合并（只增不减），返回是否有数据变化。
    @discardableResult
    @MainActor
    func mergeFromCloud() async -> Bool {
        let store = NSUbiquitousKeyValueStore.default
        let cloudDuration = store.double(forKey: cloudDurationKey)
        var cloudCounts: [String: Int] = [:]
        if let data = store.data(forKey: cloudCountsKey) {
            cloudCounts = (try? JSONDecoder().decode([String: Int].self, from: data)) ?? [:]
        }
        guard cloudDuration > 0 || !cloudCounts.isEmpty else { return false }

        let defaults = UserDefaults.standard
        let localDuration = defaults.double(forKey: localDurationKey)
        var localCounts: [String: Int] = [:]
        if let data = defaults.data(forKey: localCountsKey) {
            localCounts = (try? JSONDecoder().decode([String: Int].self, from: data)) ?? [:]
        }

        var changed = false
        if cloudDuration > localDuration + 1 {
            defaults.set(cloudDuration, forKey: localDurationKey)
            player?.applySyncedStats(duration: cloudDuration, playCounts: nil)
            changed = true
        }
        let mergedCounts = Self.mergedCounts(local: localCounts, cloud: cloudCounts)
        if mergedCounts != localCounts {
            if let data = try? JSONEncoder().encode(mergedCounts) {
                defaults.set(data, forKey: localCountsKey)
            }
            player?.applySyncedStats(duration: nil, playCounts: mergedCounts)
            changed = true
        }
        if changed {
            let now = Date()
            lastSyncDate = now
            defaults.set(now.timeIntervalSince1970, forKey: lastSyncKey)
        }
        return changed
    }

    /// 把本机统计推到云端（只覆盖更小的云端值）。
    @MainActor
    func pushToCloud() async {
        guard cloudAvailable else { return }
        let store = NSUbiquitousKeyValueStore.default
        let defaults = UserDefaults.standard

        let localDuration = defaults.double(forKey: localDurationKey)
        if localDuration > store.double(forKey: cloudDurationKey) + 1 {
            store.set(localDuration, forKey: cloudDurationKey)
        }

        var localCounts: [String: Int] = [:]
        if let data = defaults.data(forKey: localCountsKey) {
            localCounts = (try? JSONDecoder().decode([String: Int].self, from: data)) ?? [:]
        }
        if !localCounts.isEmpty {
            var cloudCounts: [String: Int] = [:]
            if let data = store.data(forKey: cloudCountsKey) {
                cloudCounts = (try? JSONDecoder().decode([String: Int].self, from: data)) ?? [:]
            }
            let merged = Self.mergedCounts(local: localCounts, cloud: cloudCounts)
            if merged != cloudCounts, let data = try? JSONEncoder().encode(merged) {
                // iCloud 键值存储单键上限 1 MB，超出时按次数取前 4000 首，避免写失败。
                if data.count < 900_000 {
                    store.set(data, forKey: cloudCountsKey)
                } else {
                    let ranked = merged.sorted(by: { $0.value > $1.value })
                    let trimmed = Dictionary(uniqueKeysWithValues: Array(ranked.prefix(4000)))
                    if let small = try? JSONEncoder().encode(trimmed) {
                        store.set(small, forKey: cloudCountsKey)
                    }
                }
            }
        }

        store.set(Date(), forKey: cloudUpdatedKey)
        store.synchronize()

        let now = Date()
        lastSyncDate = now
        defaults.set(now.timeIntervalSince1970, forKey: lastSyncKey)
    }

    /// 每首歌取两边更大的播放次数。
    static func mergedCounts(local: [String: Int], cloud: [String: Int]) -> [String: Int] {
        var merged = local
        for (key, value) in cloud where value > (merged[key] ?? 0) {
            merged[key] = value
        }
        return merged
    }

    /// 展示用：上次同步时间的可读文案
    var lastSyncText: String {
        guard let lastSyncDate else {
            return sonicoveLocalized("尚未同步", "Not synced yet")
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: lastSyncDate)
    }
}
