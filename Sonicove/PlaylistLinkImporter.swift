import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - 歌单导入
//
// 逻辑与 Moumusic 的 PlaylistImportSheet 保持一致，只保留三条路径：
// 1. 网易云歌单链接 / 歌单 ID → 直接按 ID 拉取曲目；
// 2. 歌单 JSON（以 { 或 [ 开头）→ 解析 name / songs 列表；
// 3. 纯文本，每行「歌名 - 歌手」→ 逐条到网易云搜索取最接近的一首。
// 导入结果只写入本机「本地歌单」，不会改动任何平台账号里的歌单。

/// 一条待匹配的歌曲条目（没有平台 ID 时靠歌名 + 歌手去搜索）
struct PlaylistImportEntry: Hashable {
    var name: String
    var artist: String
}

/// 导入统计
struct PlaylistImportSummary {
    var playlistName: String
    var requestedCount: Int
    var addedCount: Int
    var matchedCount: Int
    var unmatchedCount: Int
}

enum PlaylistImportError: LocalizedError {
    case emptyInput
    case unrecognized
    case emptyPlaylist
    case fetchFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return sonicoveLocalized("请输入歌单链接或歌单 JSON 内容", "Paste a playlist link or playlist JSON first")
        case .unrecognized:
            return sonicoveLocalized(
                "没有识别到歌单：请粘贴网易云歌单链接（含 163cn.tv 短链），或每行写一首「歌名 - 歌手」",
                "No playlist recognised: paste a NetEase playlist link (163cn.tv short links work), or one song per line as \"name - artist\""
            )
        case .emptyPlaylist:
            return sonicoveLocalized("歌单中没有可导入的歌曲", "No importable songs in this playlist")
        case .fetchFailed(let message):
            return sonicoveLocalized("读取歌单失败：\(message)", "Failed to load playlist: \(message)")
        }
    }
}

@MainActor
final class PlaylistLinkImporter: ObservableObject {
    static let shared = PlaylistLinkImporter()

    private init() {}

    // MARK: 一站式导入

    /// 解析 → 抓取 / 匹配 → 写入本地歌单。
    /// - Parameter progress: 进度文案（已在主线程回调）
    func importPlaylist(
        text rawText: String,
        progress: @escaping (String) -> Void
    ) async throws -> PlaylistImportSummary {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw PlaylistImportError.emptyInput }

        var name = sonicoveLocalized("导入歌单", "Imported Playlist")
        var songs: [Song] = []
        var requested = 0
        var unmatched = 0
        var coverURL: URL?
        var sourceLabel: String?
        var creatorName: String?

        if let id = await Self.neteasePlaylistIDAsync(in: text) {
            progress(sonicoveLocalized("正在读取网易云歌单…", "Loading NetEase playlist…"))
            do {
                songs = try await NetEaseAPI.shared.playlistTracks(id: id)
                // 部分歌单在未登录的 eapi 详情里返回空，这里补一次公开接口，避免“导入成功但 0 首”
                if songs.isEmpty {
                    songs = try await Self.neteasePublicPlaylistTracks(id: id)
                }
            } catch {
                songs = (try? await Self.neteasePublicPlaylistTracks(id: id)) ?? []
                if songs.isEmpty {
                    throw PlaylistImportError.fetchFailed(error.localizedDescription)
                }
            }
            // 带上歌单名 / 封面 / 创建者，导入后本地歌单也有完整信息
            if let meta = try? await NetEaseAPI.shared.playlistMeta(id: id) {
                if !meta.name.isEmpty { name = meta.name }
                coverURL = meta.coverURL
                creatorName = meta.creatorName.isEmpty ? nil : meta.creatorName
            } else {
                name = sonicoveLocalized("网易云歌单 \(id)", "NetEase Playlist \(id)")
            }
            sourceLabel = "网易云音乐"
            requested = songs.count
        } else {
            let parsed: (title: String?, entries: [PlaylistImportEntry])
            if text.hasPrefix("{") || text.hasPrefix("[") {
                guard let result = Self.parseJSON(text) else { throw PlaylistImportError.unrecognized }
                parsed = result
            } else {
                parsed = (nil, Self.parseLines(text))
            }
            if let title = parsed.title, !title.isEmpty { name = title }
            guard !parsed.entries.isEmpty else { throw PlaylistImportError.emptyPlaylist }

            requested = parsed.entries.count
            for (index, entry) in parsed.entries.enumerated() {
                progress(sonicoveLocalized(
                    "正在匹配 \(index + 1)/\(parsed.entries.count)：\(entry.name)",
                    "Matching \(index + 1)/\(parsed.entries.count): \(entry.name)"
                ))
                if let song = await match(entry) {
                    songs.append(song)
                } else {
                    unmatched += 1
                }
                // 少量间隔，避免搜索接口被限流
                try? await Task.sleep(nanoseconds: 160_000_000)
            }
        }

        // 同一首歌只保留一次
        var seen = Set<String>()
        let uniqueSongs = songs.filter { seen.insert($0.identityKey).inserted }
        guard !uniqueSongs.isEmpty else { throw PlaylistImportError.emptyPlaylist }

        progress(sonicoveLocalized("正在写入本地歌单…", "Saving to local playlists…"))
        let playlist = LocalLibraryStore.shared.createPlaylist(
            name: name,
            coverURL: coverURL ?? uniqueSongs.first?.coverURL,
            sourceLabel: sourceLabel,
            creatorName: creatorName
        )
        let added = LocalLibraryStore.shared.addSongs(uniqueSongs, to: playlist.id)

        return PlaylistImportSummary(
            playlistName: name,
            requestedCount: requested,
            addedCount: added,
            matchedCount: uniqueSongs.count,
            unmatchedCount: unmatched
        )
    }

    // MARK: 解析（与 Moumusic 一致）

    /// 从链接 / 歌单 ID / 分享文案里取出网易云歌单 ID
    /// 异步识别网易云歌单：支持短链（163cn.tv）、分享文本里夹带的链接
    static func neteasePlaylistIDAsync(in text: String) async -> Int? {
        if let id = neteasePlaylistID(in: text) { return id }
        guard let url = firstLink(in: text) else { return nil }
        let host = (url.host ?? "").lowercased()
        guard host.contains("163") else { return nil }
        if let resolved = try? await followRedirect(url), let id = neteasePlaylistID(in: resolved) {
            return id
        }
        return neteasePlaylistID(in: url.absoluteString)
    }

    /// 从任意文本里抓第一个链接（分享文案常见「歌单名 https://…」）
    static func firstLink(in text: String) -> URL? {
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let range = NSRange(text.startIndex..., in: text)
            if let match = detector.firstMatch(in: text, range: range),
               let url = match.url {
                return url
            }
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("http"), let url = URL(string: trimmed) { return url }
        return nil
    }

    /// 跟随重定向，拿到最终链接（网易云短链会跳到带 id 的地址）
    private static func followRedirect(_ url: URL) async throws -> String {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 12
        let (_, response) = try await URLSession.shared.data(for: request)
        if let final = response.url?.absoluteString { return final }
        return url.absoluteString
    }

    static func neteasePlaylistID(in text: String) -> Int? {
        let lower = text.lowercased()
        // 纯数字：直接当歌单 ID
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, trimmed.allSatisfy({ $0.isNumber }), let id = Int(trimmed), id > 0 {
            return id
        }
        guard lower.contains("163.com") || lower.contains("music.163") || lower.contains("163cn.tv") else {
            return nil
        }
        let patterns = [#"playlist\?id=(\d+)"#, #"playlist/(\d+)"#, #"id[=:](\d+)"#, #"/(\d{5,})"#]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  match.numberOfRanges > 1,
                  let range = Range(match.range(at: 1), in: text),
                  let id = Int(text[range]) else { continue }
            return id
        }
        return nil
    }

    static func parseLines(_ text: String) -> [PlaylistImportEntry] {
        text.components(separatedBy: .newlines).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { return nil }
            for separator in [" - ", " – ", " — ", "-", "／", "/"] {
                if let range = line.range(of: separator) {
                    let name = String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                    let artist = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty { return PlaylistImportEntry(name: name, artist: artist) }
                }
            }
            return PlaylistImportEntry(name: line, artist: "")
        }
    }

    static func parseJSON(_ text: String) -> (title: String?, entries: [PlaylistImportEntry])? {
        guard let data = text.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) else { return nil }

        var title: String?
        var array: [Any] = []
        if let list = root as? [Any] {
            array = list
        } else if let dict = root as? [String: Any] {
            title = dict["name"] as? String ?? dict["title"] as? String
            if let playlist = dict["playlist"] as? [String: Any] {
                title = title ?? playlist["name"] as? String
                array = playlist["tracks"] as? [Any] ?? []
            }
            if array.isEmpty {
                for key in ["songs", "tracks", "list", "musicList", "data"] {
                    if let list = dict[key] as? [Any] { array = list; break }
                }
            }
        }

        let entries: [PlaylistImportEntry] = array.compactMap { item in
            guard let dict = item as? [String: Any] else { return nil }
            let name = (dict["name"] ?? dict["title"] ?? dict["songName"] ?? dict["songname"]) as? String ?? ""
            guard !name.isEmpty else { return nil }
            var artist = ""
            if let single = (dict["artist"] ?? dict["singer"]) as? String {
                artist = single
            } else if let list = (dict["artists"] ?? dict["ar"] ?? dict["singers"]) as? [Any] {
                artist = list.compactMap { value -> String? in
                    if let dict = value as? [String: Any] { return dict["name"] as? String }
                    return value as? String
                }.joined(separator: " ")
            }
            return PlaylistImportEntry(name: name, artist: artist)
        }
        return (title, entries)
    }

    // MARK: 兜底抓取

    /// 免登录公开歌单接口：只用于 App 内 eapi 详情返回空 / 报错时补全曲目。
    private static func neteasePublicPlaylistTracks(id: Int) async throws -> [Song] {
        guard let url = URL(string: "https://music.163.com/api/playlist/detail?id=\(id)&n=1000") else {
            throw PlaylistImportError.fetchFailed("歌单地址无效")
        }
        var request = URLRequest(url: url)
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue("https://music.163.com", forHTTPHeaderField: "Referer")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PlaylistImportError.fetchFailed("接口返回异常")
        }
        let playlist = json["result"] as? [String: Any] ?? [:]
        let tracks = playlist["tracks"] as? [[String: Any]] ?? []
        return tracks.compactMap(Song.init(json:))
    }

    /// 没有平台 ID 的条目：按「歌名 歌手」搜索，取最接近的一首。
    private func match(_ entry: PlaylistImportEntry) async -> Song? {
        let keyword = [entry.name, entry.artist].filter { !$0.isEmpty }.joined(separator: " ")
        guard let candidates = try? await NetEaseAPI.shared.search(keyword: keyword, limit: 6),
              !candidates.isEmpty else { return nil }

        let wantedName = Self.normalized(entry.name)
        let wantedArtist = Self.normalized(entry.artist)
        if let exact = candidates.first(where: { Self.normalized($0.name) == wantedName }) {
            return exact
        }
        if let fuzzy = candidates.first(where: {
            let candidate = Self.normalized($0.name)
            return candidate.contains(wantedName) || wantedName.contains(candidate)
        }) {
            if !wantedArtist.isEmpty,
               let sameArtist = candidates.first(where: {
                   Self.normalized($0.artists).contains(wantedArtist)
               }) {
                return sameArtist
            }
            return fuzzy
        }
        return candidates.first
    }

    static func normalized(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "（", with: "(")
            .replacingOccurrences(of: "）", with: ")")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - 导入界面（与 Moumusic 的布局一致：一个输入框 + 选择文件 + 导入）

struct PlaylistImportSheet: View {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.dismiss) private var dismiss

    @State private var input = ""
    @State private var working = false
    @State private var progressText = ""
    @State private var errorText: String?
    @State private var showFileImporter = false

    var body: some View {
        SonicoveNavigationStack {
            ZStack {
                Color.sonicoveBackground.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        // 粘贴歌单
                        HStack(spacing: 8) {
                            Text(sonicoveLocalized("粘贴歌单", "Paste playlist"))
                                .font(SonicoveFont.appFont(14, .semibold))
                                .foregroundStyle(Color.sonicoveComment)
                            Spacer(minLength: 8)
                            Button {
                                SonicoveHaptics.tap()
                                if let text = UIPasteboard.general.string, !text.isEmpty {
                                    input = text
                                    errorText = nil
                                } else {
                                    errorText = sonicoveLocalized("剪贴板里没有可粘贴的内容", "Clipboard is empty")
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "doc.on.clipboard")
                                    Text(sonicoveLocalized("粘贴", "Paste"))
                                }
                                .font(SonicoveFont.appFont(13, .semibold))
                                .foregroundStyle(Color.sonicoveAmber)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.leading, 4)

                        TextEditor(text: $input)
                            .font(SonicoveFont.appFont(14))
                            .foregroundStyle(Color.sonicoveLabel)
                            .sonicoveScrollContentBackgroundHidden()
                            .padding(10)
                            .frame(minHeight: 210, alignment: .topLeading)
                            .background {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(Color.sonicoveLabel.opacity(0.06))
                            }
                            .overlay(alignment: .topLeading) {
                                if input.isEmpty {
                                    Text(sonicoveLocalized(
                                        "粘贴网易云歌单链接，也可粘贴其他平台导出的歌单 JSON。歌单只保存到本机，不会修改原音乐软件。",
                                        "Paste a NetEase playlist link or a playlist JSON. Playlists are saved on this device only."
                                    ))
                                    .font(SonicoveFont.appFont(14))
                                    .foregroundStyle(Color.sonicoveComment.opacity(0.85))
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 18)
                                    .allowsHitTesting(false)
                                }
                            }
                            .autocapitalization(.none)
                            .disableAutocorrection(true)

                        // 选择文件 + 开始导入
                        VStack(spacing: 0) {
                            Button {
                                SonicoveHaptics.tap()
                                showFileImporter = true
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "doc.badge.plus")
                                        .font(.system(size: 17, weight: .semibold))
                                    Text(sonicoveLocalized("选择 JSON / 文本文件", "Choose JSON / text file"))
                                        .font(SonicoveFont.appFont(15, .semibold))
                                    Spacer(minLength: 0)
                                }
                                .foregroundStyle(Color.sonicoveAmber)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 16)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Rectangle()
                                .fill(Color.sonicoveLabel.opacity(0.08))
                                .frame(height: 1)
                                .padding(.leading, 16)

                            Button {
                                Task { await runImport() }
                            } label: {
                                HStack(spacing: 10) {
                                    Text(working
                                         ? sonicoveLocalized("正在导入…", "Importing…")
                                         : sonicoveLocalized("开始导入", "Start import"))
                                        .font(SonicoveFont.appFont(15, .semibold))
                                    Spacer(minLength: 0)
                                    if working { ProgressView().tint(Color.sonicoveComment) }
                                }
                                .foregroundStyle(working || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                                 ? Color.sonicoveComment
                                                 : Color.sonicoveLabel)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 16)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(working || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        .background {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(Color.sonicoveLabel.opacity(0.06))
                        }

                        if let errorText {
                            Text(errorText)
                                .font(SonicoveFont.appFont(13))
                                .foregroundStyle(Color.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if working, !progressText.isEmpty {
                            Text(progressText)
                                .font(SonicoveFont.appFont(12))
                                .foregroundStyle(Color.sonicoveComment)
                        }

                        // 说明
                        Text(sonicoveLocalized("说明", "Notes"))
                            .font(SonicoveFont.appFont(14, .semibold))
                            .foregroundStyle(Color.sonicoveComment)
                            .padding(.leading, 4)
                            .padding(.top, 4)
                        Text(sonicoveLocalized(
                            "歌单只保存到本机，不会修改原音乐软件。支持网易云歌单链接与各平台导出的歌单 JSON。",
                            "Playlists stay on this device and never touch the original service. NetEase links and exported playlist JSON are supported."
                        ))
                        .font(SonicoveFont.appFont(13))
                        .foregroundStyle(Color.sonicoveLabel.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(Color.sonicoveLabel.opacity(0.06))
                        }
                    }
                    .padding(16)
                    .padding(.bottom, 30)
                }
                .sonicoveScrollIndicatorsHidden()
            }
            .navigationTitle(sonicoveLocalized("导入歌单", "Import playlist"))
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
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.json, .plainText, .text],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) {
                    input = text
                    errorText = nil
                } else {
                    errorText = sonicoveLocalized("读取文件失败", "Failed to read the file")
                }
            case .failure(let error):
                errorText = error.localizedDescription
            }
        }
    }

    private func runImport() async {
        guard !working else { return }
        SonicoveHaptics.tap()
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorText = sonicoveLocalized("请先粘贴歌单链接或导入文件", "Paste a playlist link or import a file first")
            return
        }
        working = true
        errorText = nil
        progressText = sonicoveLocalized("准备中…", "Preparing…")
        defer { working = false }

        do {
            let summary = try await PlaylistLinkImporter.shared.importPlaylist(text: trimmed) { text in
                progressText = text
            }
            ToastCenter.shared.show(sonicoveLocalized(
                "歌单已导入到本地音乐库（\(summary.addedCount) 首）",
                "Imported \(summary.addedCount) songs into local playlists"
            ))
            dismiss()
        } catch {
            errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
