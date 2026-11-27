import Foundation

struct UpdateChecker {
    /// 更新源仓库
    static let repoPath = "xuni-xiaoyu/Sonicove"
    static let releasePageURL = URL(string: "https://github.com/\(repoPath)/releases/latest")!

    /// 内置 GitHub 加速：直连慢或被阻断时，下载链接与 API 请求会自动走镜像。
    /// 关闭开关后仅走 GitHub 直连。
    static let acceleratorKey = "sonicove.update.acceleratorEnabled"
    /// 下载加速镜像前缀（按顺序取用，第一个作为默认）
    static let acceleratorPrefixes = [
        "https://ghfast.top/",
        "https://gh-proxy.com/",
        "https://github.moeyy.xyz/"
    ]
    /// GitHub API 镜像（api.github.com 在国内经常不可达）
    static let apiMirrorPrefixes = [
        "https://api.kkgithub.com",
        "https://gh-proxy.com/https://api.github.com",
        "https://ghfast.top/https://api.github.com"
    ]

    private static let latestPath = "/repos/\(repoPath)/releases/latest"
    private static let releasesPath = "/repos/\(repoPath)/releases?per_page=100"
    private static let minimumHistoryVersion = "1.6.5"
    private static let suppressedVersionKey = "sonicove.updateCheck.suppressedVersion"

    // MARK: - 加速开关

    static var isAcceleratorEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: acceleratorKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: acceleratorKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: acceleratorKey)
            UserDefaults.standard.synchronize()
        }
    }

    /// 给 github.com 链接套上加速前缀；不可加速时返回 nil。
    static func acceleratedURL(_ url: URL) -> URL? {
        guard isAcceleratorEnabled,
              let host = url.host?.lowercased(),
              host == "github.com" || host.hasSuffix(".github.com") || host.hasSuffix("githubusercontent.com"),
              let prefix = acceleratorPrefixes.first
        else { return nil }
        let raw = url.absoluteString
        if acceleratorPrefixes.contains(where: { raw.hasPrefix($0) }) { return nil }
        return URL(string: prefix + raw)
    }

    /// 下载链接的候选地址（加速优先，直连兜底）
    static func downloadCandidates(_ url: URL) -> [URL] {
        guard isAcceleratorEnabled else { return [url] }
        let host = url.host?.lowercased() ?? ""
        guard host == "github.com" || host.hasSuffix(".github.com") else { return [url] }
        let raw = url.absoluteString
        if acceleratorPrefixes.contains(where: { raw.hasPrefix($0) }) { return [url] }
        let mirrors = acceleratorPrefixes.compactMap { URL(string: $0 + raw) }
        return mirrors + [url]
    }

    /// 实际用于「立即更新」的地址
    static func preferredDownloadURL(_ url: URL) -> URL {
        downloadCandidates(url).first ?? url
    }

    // MARK: - 数据结构

    struct ReleaseInfo {
        let version: String
        let name: String
        let body: String
        let htmlURL: URL
        let notesImageURL: URL?
        let notesTextColorHex: String?
        /// Release 里上传的 IPA 直链（未加速）
        var ipaURL: URL?

        init(version: String,
             name: String,
             body: String,
             htmlURL: URL,
             notesImageURL: URL?,
             notesTextColorHex: String?,
             ipaURL: URL? = nil) {
            self.version = version
            self.name = name
            self.body = body
            self.htmlURL = htmlURL
            self.notesImageURL = notesImageURL
            self.notesTextColorHex = notesTextColorHex
            self.ipaURL = ipaURL
        }

        /// 点了「立即更新」后打开的地址：优先加速的 IPA 直链，其次加速后的发布页。
        var downloadURL: URL {
            if let ipaURL { return UpdateChecker.preferredDownloadURL(ipaURL) }
            // 没有 IPA 直链时，发布页也走加速镜像，避免直连打不开
            return UpdateChecker.acceleratedURL(htmlURL) ?? htmlURL
        }

        /// 所有可用下载地址，按可用性排序
        var downloadAlternatives: [URL] {
            if let ipaURL { return UpdateChecker.downloadCandidates(ipaURL) }
            return [htmlURL]
        }
    }

    enum CheckResult {
        case update(ReleaseInfo)
        case upToDate
        case failed
    }

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    // MARK: - 检查更新

    static func checkIfNeeded() async -> ReleaseInfo? {
        guard let info = try? await fetchLatest(), isNewer(info.version, than: currentVersion) else { return nil }
        if UserDefaults.standard.string(forKey: suppressedVersionKey) == info.version { return nil }
        return info
    }

    static func checkNow() async -> CheckResult {
        do {
            let info = try await fetchLatest()
            return isNewer(info.version, than: currentVersion) ? .update(info) : .upToDate
        } catch {
            return .failed
        }
    }

    static func suppress(version: String) {
        UserDefaults.standard.set(version, forKey: suppressedVersionKey)
        UserDefaults.standard.synchronize()
    }

    static func fetchLatest() async throws -> ReleaseInfo {
        let data = try await fetchJSON(path: latestPath, timeout: 10)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let html = json["html_url"] as? String,
              let url = URL(string: html) else {
            throw URLError(.cannotParseResponse)
        }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return ReleaseInfo(
            version: version,
            name: json["name"] as? String ?? tag,
            body: json["body"] as? String ?? "",
            htmlURL: url,
            notesImageURL: nil,
            notesTextColorHex: nil,
            ipaURL: ipaURL(fromAssets: json["assets"])
        )
    }

    static func fetchHistory() async throws -> [ReleaseInfo] {
        let githubHistory = try await fetchGitHubHistory()
        return githubHistory.filter { !isNewer(minimumHistoryVersion, than: $0.version) }
    }

    private static func fetchGitHubHistory() async throws -> [ReleaseInfo] {
        let data = try await fetchJSON(path: releasesPath, timeout: 8)
        let releases = try JSONDecoder().decode([GitHubReleasePayload].self, from: data)
        return releases.compactMap { release in
            guard !release.draft, !release.prerelease,
                  let tag = release.tagName,
                  let htmlURL = URL(string: release.htmlURL) else { return nil }
            let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            let ipa = release.assets?.first { ($0.name ?? "").hasSuffix(".ipa") }
            return ReleaseInfo(
                version: version,
                name: release.name ?? tag,
                body: release.body ?? "",
                htmlURL: htmlURL,
                notesImageURL: nil,
                notesTextColorHex: nil,
                ipaURL: ipa.flatMap { $0.browserDownloadURL }.flatMap { URL(string: $0) }
            )
        }
    }

    // MARK: - 网络（直连优先，失败自动切换镜像）

    private static func fetchJSON(path: String, timeout: TimeInterval) async throws -> Data {
        var lastError: Error = URLError(.badServerResponse)
        var bases = ["https://api.github.com"]
        if isAcceleratorEnabled { bases += apiMirrorPrefixes }
        for base in bases {
            guard let url = URL(string: base + path) else { continue }
            var request = URLRequest(url: url)
            request.timeoutInterval = timeout
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.setValue("Sonicove/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                    lastError = URLError(.badServerResponse)
                    continue
                }
                // 镜像偶尔会返回 200 的 HTML 错误页，必须校验确实是 JSON
                guard (try? JSONSerialization.jsonObject(with: data)) != nil else {
                    lastError = URLError(.cannotParseResponse)
                    continue
                }
                return data
            } catch {
                lastError = error
                continue
            }
        }
        throw lastError
    }

    private static func ipaURL(fromAssets assets: Any?) -> URL? {
        guard let list = assets as? [[String: Any]] else { return nil }
        for asset in list {
            guard let name = asset["name"] as? String, name.hasSuffix(".ipa"),
                  let raw = asset["browser_download_url"] as? String,
                  let url = URL(string: raw) else { continue }
            return url
        }
        return nil
    }

    // MARK: - 版本比较

    static func isNewer(_ remote: String, than current: String) -> Bool {
        func parts(_ v: String) -> [Int] {
            v.split(separator: ".").compactMap { Int($0) }
        }
        let r = parts(remote)
        let c = parts(current)
        let count = max(r.count, c.count)
        for i in 0..<count {
            let a = i < r.count ? r[i] : 0
            let b = i < c.count ? c[i] : 0
            if a != b { return a > b }
        }
        return false
    }

}

private struct GitHubReleasePayload: Decodable {
    let tagName: String?
    let name: String?
    let body: String?
    let htmlURL: String
    let draft: Bool
    let prerelease: Bool
    let assets: [GitHubAssetPayload]?

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlURL = "html_url"
        case draft
        case prerelease
        case assets
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tagName = try container.decodeIfPresent(String.self, forKey: .tagName)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        body = try container.decodeIfPresent(String.self, forKey: .body)
        htmlURL = try container.decode(String.self, forKey: .htmlURL)
        draft = try container.decodeIfPresent(Bool.self, forKey: .draft) ?? false
        prerelease = try container.decodeIfPresent(Bool.self, forKey: .prerelease) ?? false
        assets = try container.decodeIfPresent([GitHubAssetPayload].self, forKey: .assets)
    }
}

private struct GitHubAssetPayload: Decodable {
    let name: String?
    let browserDownloadURL: String?

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        browserDownloadURL = try container.decodeIfPresent(String.self, forKey: .browserDownloadURL)
    }
}
