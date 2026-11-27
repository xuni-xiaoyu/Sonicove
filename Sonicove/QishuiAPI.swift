import Foundation

/// 汽水音乐原生接口（不走第三方 LX 脚本）。
///
/// 汽水没有公开的歌单 / 榜单 / 歌手接口，只有两件事可用：
///   - 搜索：`api-vehicle.volcengine.com/v2/search/type`，免签名，一次最多 30 条（翻页无效）
///   - 直链：`api.qishui.com/luna/h5/track`，**必须带 `device_platform=web`**，
///     否则返回 `status_code 1000062`（内置的第三方脚本就缺了这个参数）。
///
/// 直链会给出 3 档（URL 里的 `br` 参数：251 / 126 / 63），这里取最高档。
final class QishuiAPI {
    static let shared = QishuiAPI()

    /// 汽水没有热词接口，用一组固定分类词充数
    static let hotKeywords = ["热歌", "新歌", "说唱", "国风", "粤语", "怀旧", "电音", "治愈"]

    private let session: URLSession
    private let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)
    }

    // MARK: - 搜索

    func search(keyword: String, limit: Int = 30) async -> [Song] {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var components = URLComponents(string: "https://api-vehicle.volcengine.com/v2/search/type")
        components?.queryItems = [
            URLQueryItem(name: "keyword", value: trimmed),
            URLQueryItem(name: "search_type", value: "music"),
            URLQueryItem(name: "limit", value: String(max(1, min(limit, 30)))),
            URLQueryItem(name: "real_offset", value: "0"),
            URLQueryItem(name: "search_source", value: "qishui")
        ]
        guard let url = components?.url, let data = await fetch(url) else { return [] }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = root["data"] as? [String: Any],
              let list = payload["list"] as? [[String: Any]]
        else { return [] }
        return list.compactMap { Self.song(from: $0) }
    }

    // MARK: - 播放直链

    func playURL(trackID: String) async -> URL? {
        let trimmed = trackID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var components = URLComponents(string: "https://api.qishui.com/luna/h5/track")
        components?.queryItems = [
            URLQueryItem(name: "track_id", value: trimmed),
            URLQueryItem(name: "device_platform", value: "web")
        ]
        guard let url = components?.url,
              let data = await fetch(url, referer: "https://qishui.douyin.com/")
        else { return nil }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let player = root["track_player"] as? [String: Any],
              let modelString = player["video_model"] as? String,
              let modelData = modelString.data(using: .utf8),
              let model = try? JSONSerialization.jsonObject(with: modelData) as? [String: Any],
              let list = model["video_list"] as? [[String: Any]]
        else { return nil }

        // 三档直链靠 URL 里的 br 参数区分，取最高码率
        var bestBitrate = -1
        var bestURL: String?
        for item in list {
            guard let raw = item["main_url"] as? String, !raw.isEmpty else { continue }
            let bitrate = URLComponents(string: raw)?
                .queryItems?
                .first(where: { $0.name == "br" })?
                .value
                .flatMap { Int($0) } ?? 0
            if bitrate > bestBitrate {
                bestBitrate = bitrate
                bestURL = raw
            }
        }
        guard let picked = bestURL, let final = URL(string: picked) else { return nil }
        return final
    }

    // MARK: - 内部

    private func fetch(_ url: URL, referer: String? = nil) async -> Data? {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let referer {
            request.setValue(referer, forHTTPHeaderField: "Referer")
        }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            return data
        } catch {
            return nil
        }
    }

    /// 把一条搜索结果转成可播放的 Song。
    /// 汽水没有对应的 SongSource 枚举，用 .netease 占位，
    /// 真正的平台与曲目 id 通过 thirdPartyPlatform / thirdPartySongID 交给解析层。
    static func song(from row: [String: Any]) -> Song? {
        let title = ((row["title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let rawID: String
        if let value = row["item_id"] as? String {
            rawID = value
        } else if let value = row["item_id"] as? NSNumber {
            rawID = value.stringValue
        } else {
            return nil
        }
        guard !rawID.isEmpty else { return nil }

        let artist = ((row["author_info"] as? [String: Any])?["name"] as? String) ?? ""
        let album = (row["collection_name"] as? String) ?? ""
        let cover = (row["cover_url"] as? String) ?? ""
        let rawDuration = (row["duration"] as? NSNumber)?.doubleValue ?? 0
        let seconds = rawDuration > 1000 ? rawDuration / 1000 : rawDuration

        return Song(
            id: stableSongID(rawID),
            name: title,
            artists: artist,
            album: album,
            coverURL: cover.isEmpty ? nil : URL(string: cover),
            duration: seconds,
            source: .netease,
            thirdPartyPlatform: "qs",
            thirdPartySongID: rawID
        )
    }

    /// item_id 通常是 19 位数字，可能溢出 Int，溢出时用稳定哈希兜底。
    private static func stableSongID(_ raw: String) -> Int {
        if let value = Int(raw), value > 0 { return value }
        var hash = 5381
        for byte in raw.utf8 {
            hash = ((hash << 5) &+ hash) &+ Int(byte)
        }
        if hash == 0 || hash == Int.min { return raw.count }
        return abs(hash)
    }
}
