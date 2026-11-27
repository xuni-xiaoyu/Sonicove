import SwiftUI
import UIKit
import Combine

// MARK: - 汽水音乐分享记录

/// 从汽水音乐分享文案里解析出来的一条记录。
/// 汽水没有公开接口，能拿到的是「歌名 / 歌手 / 分享链接」，
/// 播放时按同名到网易云找对应曲目。
struct QishuiClip: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var title: String
    var artists: String
    var link: String
    var addedAt: Date = Date()

    var searchKeyword: String {
        artists.isEmpty ? title : "\(title) \(artists)"
    }
}

final class QishuiClipStore: ObservableObject {
    static let shared = QishuiClipStore()

    private static let key = "sonicove.qishui.clips.v1"

    @Published private(set) var clips: [QishuiClip] = []

    private init() {
        guard let data = UserDefaults.standard.data(forKey: Self.key),
              let list = try? JSONDecoder().decode([QishuiClip].self, from: data) else {
            return
        }
        clips = list
    }

    var isEmpty: Bool { clips.isEmpty }

    /// 已存在同名同歌手时返回 false，避免重复添加。
    @discardableResult
    func add(title: String, artists: String, link: String) -> Bool {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return false }
        if clips.contains(where: {
            $0.title.caseInsensitiveCompare(trimmedTitle) == .orderedSame
                && $0.artists.caseInsensitiveCompare(artists) == .orderedSame
        }) {
            return false
        }
        clips.insert(QishuiClip(title: trimmedTitle, artists: artists, link: link), at: 0)
        save()
        return true
    }

    func remove(_ clip: QishuiClip) {
        clips.removeAll { $0.id == clip.id }
        save()
    }

    func removeAll() {
        clips.removeAll()
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(clips) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }
}

// MARK: - 分享文案解析

/// 汽水音乐分享出来的文案形如：
/// 「分享自汽水音乐：周杰伦 - 晴天 https://qishui.douyin.com/s/xxxxx/」
/// 这里只做本地文本解析，不请求网络。
enum QishuiShareParser {
    struct Parsed: Hashable {
        var title: String
        var artists: String
        var link: String
    }

    private static let noiseWords = [
        "分享自", "分享歌曲", "分享单曲", "汽水音乐", "打开汽水音乐", "打开汽水",
        "打开App", "打开APP", "打开app", "一起来听", "扫码听", "扫码", "单曲", "歌曲", "分享"
    ]

    static func parse(_ raw: String) -> Parsed? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        // 1. 先摘出链接
        var link = ""
        if let range = text.range(of: #"https?://[^\s，,、。；;）)」》】]+"#, options: .regularExpression) {
            link = String(text[range])
            text.removeSubrange(range)
        } else if let range = text.range(
            of: #"(qishui\.douyin\.com|music\.douyin\.com)[^\s，,、。；;）)」》】]*"#,
            options: .regularExpression
        ) {
            link = "https://" + String(text[range])
            text.removeSubrange(range)
        }

        // 2. 《书名号》里的就是歌名
        var title = ""
        if let range = text.range(of: #"《[^》]{1,60}》"#, options: .regularExpression) {
            title = String(text[range]).trimmingCharacters(in: CharacterSet(charactersIn: "《》"))
            text.removeSubrange(range)
        }

        // 3. 去掉噪音词
        for word in noiseWords {
            text = text.replacingOccurrences(of: word, with: " ")
        }
        if !title.isEmpty {
            text = text.replacingOccurrences(of: title, with: " ")
        }

        let pieces = text
            .components(separatedBy: CharacterSet(charactersIn: "-–—:：|/·"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != "分享" }

        var artists = ""
        if title.isEmpty {
            guard let first = pieces.first else { return nil }
            title = first
            artists = pieces.dropFirst().first ?? ""
        } else if let other = pieces.first(where: {
            $0.caseInsensitiveCompare(title) != .orderedSame
        }) {
            artists = other
        }

        title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        artists = artists.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        if artists == title { artists = "" }

        return Parsed(
            title: title,
            artists: artists,
            link: link.isEmpty ? "https://qishui.douyin.com" : link
        )
    }
}

// MARK: - 汽水音乐主页

/// 汽水音乐专属主页：平台切换里选中汽水后展示。
/// 汽水音乐没有公开目录接口，主页围绕「音源状态 + 分享链接导入 + 同名播放」组织。
struct QishuiHomeView: View {
    @EnvironmentObject private var theme: ThemeStore
    @ObservedObject private var clips = QishuiClipStore.shared
    @ObservedObject private var sources = UnblockSourceStore.shared

    @State private var input = ""
    @State private var genre: QishuiGenre = QishuiCatalog.defaultGenre
    @State private var feedRound = 0
    @State private var feedSongs: [Song] = []
    @State private var feedLoading = false
    @State private var feedKeywords: [String] = []
    @State private var feedTask: Task<Void, Never>?
    @State private var searchText = ""
    @State private var searching = false
    @State private var searchResults: [Song] = []
    @State private var searchMessage: String?
    @State private var showSourceSheet = false
    @State private var matchClip: QishuiClip?
    @State private var matchResults: [Song] = []
    @State private var matching = false
    @State private var matchKeyword = ""
    @State private var showMatchSheet = false
    @State private var showClearConfirm = false

    private var brandGradient: LinearGradient {
        LinearGradient(
            colors: [Color(red: 0.35, green: 0.42, blue: 1.00),
                     Color(red: 0.69, green: 0.30, blue: 1.00)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// 覆盖汽水的音源：名字里带「汽水」，或在脚本里声明了 qs 平台（如内置的非常刀）。
    private var qishuiSources: [ThirdPartySource] {
        sources.sources.filter { source in
            if source.name.contains("汽水") { return true }
            guard let script = source.script else { return false }
            return script.contains("'qs'") || script.contains("\"qs\"")
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                sourceCard
                searchCard
                catalogSection
                clipsSection
                importCard
                footnote
            }
            .padding(.top, 4)
            .padding(.bottom, 160)
        }
        .sonicoveScrollIndicatorsHidden()
        .onAppear {
            if feedSongs.isEmpty && !feedLoading {
                loadFeed()
            }
        }
        .sheet(isPresented: $showSourceSheet) {
            ThirdPartySourceManagerSheet()
                .environmentObject(theme)
        }
        .sheet(isPresented: $showMatchSheet) {
            matchSheet
        }
        .alert("清空全部记录？", isPresented: $showClearConfirm) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) {
                QishuiClipStore.shared.removeAll()
                SonicoveHaptics.success()
            }
        } message: {
            Text("只删除本机记录，不影响汽水音乐里的歌曲。")
        }
    }

    // MARK: 头部

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(brandGradient)
                    .frame(width: 52, height: 52)
                Image(systemName: "drop.fill")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("汽水音乐")
                    .font(SonicoveFont.appFont(26, .bold))
                    .foregroundStyle(Color.sonicoveLabel)
                Text("抖音旗下 · 分享链接导入后可在站内找同名播放")
                    .font(SonicoveFont.appFont(12))
                    .foregroundStyle(Color.sonicoveComment)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: 音源状态

    private var sourceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: qishuiSources.isEmpty ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(qishuiSources.isEmpty ? Color.sonicoveAmber : Color.green)
                Text(qishuiSources.isEmpty ? "还没有汽水音乐音源" : "汽水音乐音源已就绪")
                    .font(SonicoveFont.appFont(15, .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                Spacer(minLength: 0)
            }

            if qishuiSources.isEmpty {
                Text("App 内置的「非常刀」音源已覆盖汽水，若被手动删除，可在自定义音源页一键装回。")
                    .font(SonicoveFont.appFont(12))
                    .foregroundStyle(Color.sonicoveComment)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    SonicoveHaptics.tap()
                    showSourceSheet = true
                } label: {
                    Text("去导入音源")
                        .font(SonicoveFont.appFont(14, .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(brandGradient)
                        }
                }
                .buttonStyle(.plain)
            } else {
                ForEach(qishuiSources) { source in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 6, height: 6)
                        Text(source.name)
                            .font(SonicoveFont.appFont(13))
                            .foregroundStyle(Color.sonicoveLabel)
                        Spacer(minLength: 0)
                        Text(source.enabled ? "已启用" : "已停用")
                            .font(SonicoveFont.appFont(11))
                            .foregroundStyle(source.enabled ? Color.green : Color.sonicoveComment)
                    }
                }
                Button {
                    SonicoveHaptics.tap()
                    showSourceSheet = true
                } label: {
                    Text("管理音源")
                        .font(SonicoveFont.appFont(13, .semibold))
                        .foregroundStyle(Color.sonicoveAmber)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8)
        }
    }

    // MARK: 分类推荐流

    private var catalogSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(QishuiCatalog.genres) { item in
                        genreChip(item)
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 2)
            }

            HStack(alignment: .center, spacing: 8) {
                Text("\(genre.name)推荐")
                    .font(SonicoveFont.appFont(21, .bold))
                    .foregroundStyle(Color.sonicoveLabel)
                if feedLoading {
                    ProgressView()
                        .scaleEffect(0.7)
                }
                Spacer(minLength: 0)
                Button {
                    SonicoveHaptics.tap()
                    nextBatch()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 12, weight: .semibold))
                        Text("换一批")
                            .font(SonicoveFont.appFont(13))
                    }
                    .foregroundStyle(Color.sonicoveAmber)
                }
                .buttonStyle(.plain)
                .disabled(feedLoading && feedSongs.isEmpty)
            }

            if feedSongs.isEmpty {
                if feedLoading {
                    feedSkeleton
                } else {
                    feedEmpty
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(feedSongs.enumerated()), id: \.offset) { index, song in
                        SongCell(
                            song: song,
                            playbackContext: feedSongs,
                            playbackIndex: index
                        )
                        if index < feedSongs.count - 1 {
                            Divider()
                                .opacity(0.3)
                                .padding(.leading, 58)
                        }
                    }
                }
                .padding(.vertical, 4)
                .background {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.primary.opacity(0.04))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8)
                }
            }

            if !feedKeywords.isEmpty, !feedSongs.isEmpty {
                Text("本批关键词：" + feedKeywords.joined(separator: " · "))
                    .font(SonicoveFont.appFont(11))
                    .foregroundStyle(Color.sonicoveComment)
            }
        }
    }

    private func genreChip(_ item: QishuiGenre) -> some View {
        let selected = item.id == genre.id
        return Button {
            SonicoveHaptics.select()
            selectGenre(item)
        } label: {
            Text(item.name)
                .font(SonicoveFont.appFont(13, selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.white : Color.sonicoveLabel)
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background {
                    if selected {
                        Capsule().fill(brandGradient)
                    } else {
                        Capsule().fill(Color.primary.opacity(0.06))
                    }
                }
        }
        .buttonStyle(.plain)
    }

    private var feedSkeleton: some View {
        VStack(spacing: 0) {
            ForEach(0..<5, id: \.self) { _ in
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                        .frame(width: 46, height: 46)
                    VStack(alignment: .leading, spacing: 7) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.primary.opacity(0.08))
                            .frame(width: 150, height: 12)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.primary.opacity(0.05))
                            .frame(width: 90, height: 10)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
        }
        .padding(.vertical, 4)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.primary.opacity(0.03))
        }
    }

    private var feedEmpty: some View {
        VStack(spacing: 8) {
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(Color.sonicoveComment)
            Text(qishuiSources.isEmpty ? "先导入汽水音源" : "这批没拉到内容")
                .font(SonicoveFont.appFont(14, .semibold))
                .foregroundStyle(Color.sonicoveLabel)
            Text(qishuiSources.isEmpty
                 ? "上面的音源卡片里一键启用「非常刀」即可"
                 : "点右上角「换一批」，或换个分类试试")
                .font(SonicoveFont.appFont(12))
                .foregroundStyle(Color.sonicoveComment)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.primary.opacity(0.03))
        }
    }

    // MARK: 搜索（真·汽水曲库）

    private var searchCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("搜索汽水曲库")
                .font(SonicoveFont.appFont(16, .semibold))
                .foregroundStyle(Color.sonicoveLabel)

            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color.sonicoveComment)
                    TextField("歌名 / 歌手", text: $searchText)
                        .font(SonicoveFont.appFont(14))
                        .foregroundStyle(Color.sonicoveLabel)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit { runSearch() }
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                            searchResults = []
                            searchMessage = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(Color.sonicoveComment)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                }

                Button {
                    runSearch()
                } label: {
                    Group {
                        if searching {
                            ProgressView()
                                .scaleEffect(0.8)
                        } else {
                            Text("搜索")
                                .font(SonicoveFont.appFont(14, .semibold))
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(width: 62, height: 44)
                    .background {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                  ? AnyShapeStyle(Color.primary.opacity(0.12))
                                  : AnyShapeStyle(brandGradient))
                    }
                }
                .buttonStyle(.plain)
                .disabled(searching || searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if let searchMessage {
                Text(searchMessage)
                    .font(SonicoveFont.appFont(12))
                    .foregroundStyle(Color.sonicoveComment)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !searchResults.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(searchResults.enumerated()), id: \.element.id) { index, song in
                        SongCell(
                            song: song,
                            playbackContext: searchResults,
                            playbackIndex: index
                        )
                        if song.id != searchResults.last?.id {
                            Divider()
                                .opacity(0.3)
                                .padding(.leading, 58)
                        }
                    }
                }
                .padding(.vertical, 4)
                .background {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.primary.opacity(0.04))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8)
                }
            }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.9)
        }
    }

    // MARK: 导入

    private var importCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("粘贴汽水分享链接")
                .font(SonicoveFont.appFont(16, .semibold))
                .foregroundStyle(Color.sonicoveLabel)

            Text("在汽水音乐里点分享 → 复制链接，把整段文案粘进来即可，会自动认出歌名和歌手。")
                .font(SonicoveFont.appFont(12))
                .foregroundStyle(Color.sonicoveComment)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                TextField("分享链接或文案", text: $input)
                    .font(SonicoveFont.appFont(14))
                    .foregroundStyle(Color.sonicoveLabel)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 12)
                    .frame(height: 44)
                    .background {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    }

                Button {
                    SonicoveHaptics.tap()
                    if let text = UIPasteboard.general.string {
                        input = text
                    }
                } label: {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.sonicoveAmber)
                        .frame(width: 44, height: 44)
                        .background {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        }
                }
                .buttonStyle(.plain)
            }

            Button {
                addFromInput()
            } label: {
                Text("添加到我的汽水")
                    .font(SonicoveFont.appFont(14, .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                  ? AnyShapeStyle(Color.primary.opacity(0.12))
                                  : AnyShapeStyle(brandGradient))
                    }
            }
            .buttonStyle(.plain)
            .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.9)
        }
    }

    // MARK: 我的汽水

    private var clipsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                Text("我的汽水")
                    .font(SonicoveFont.appFont(21, .bold))
                    .foregroundStyle(Color.sonicoveLabel)
                Text("\(clips.clips.count)")
                    .font(SonicoveFont.appFont(12, .semibold))
                    .foregroundStyle(Color.sonicoveComment)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
                Spacer(minLength: 0)
                if !clips.isEmpty {
                    Button {
                        SonicoveHaptics.tap()
                        showClearConfirm = true
                    } label: {
                        Text("清空")
                            .font(SonicoveFont.appFont(13))
                            .foregroundStyle(Color.sonicoveComment)
                    }
                    .buttonStyle(.plain)
                }
            }

            if clips.isEmpty {
                emptyState
            } else {
                VStack(spacing: 0) {
                    ForEach(clips.clips) { clip in
                        clipRow(clip)
                        if clip.id != clips.clips.last?.id {
                            Divider()
                                .opacity(0.35)
                                .padding(.leading, 56)
                        }
                    }
                }
                .padding(.vertical, 4)
                .background {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.primary.opacity(0.04))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.8)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "music.note.list")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Color.sonicoveComment)
            Text("还没有记录")
                .font(SonicoveFont.appFont(14, .semibold))
                .foregroundStyle(Color.sonicoveLabel)
            Text("粘贴一条汽水分享链接试试")
                .font(SonicoveFont.appFont(12))
                .foregroundStyle(Color.sonicoveComment)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.primary.opacity(0.03))
        }
    }

    private func clipRow(_ clip: QishuiClip) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(brandGradient)
                    .frame(width: 42, height: 42)
                Image(systemName: "drop.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(clip.title)
                    .font(SonicoveFont.appFont(15))
                    .foregroundStyle(Color.sonicoveLabel)
                    .lineLimit(1)
                Text(clip.artists.isEmpty ? "汽水音乐" : clip.artists)
                    .font(SonicoveFont.appFont(12))
                    .foregroundStyle(Color.sonicoveComment)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                SonicoveHaptics.tap()
                findMatch(for: clip)
            } label: {
                Text("找同名")
                    .font(SonicoveFont.appFont(12, .semibold))
                    .foregroundStyle(Color.sonicoveAmber)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background {
                        Capsule().fill(Color.sonicoveAmber.opacity(0.14))
                    }
            }
            .buttonStyle(.plain)

            Menu {
                Button {
                    UIPasteboard.general.string = clip.link
                    SonicoveHaptics.success()
                } label: {
                    Label("复制链接", systemImage: "doc.on.doc")
                }
                Button(role: .destructive) {
                    QishuiClipStore.shared.remove(clip)
                    SonicoveHaptics.tap()
                } label: {
                    Label("删除", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.sonicoveComment)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
    }

    private var footnote: some View {
        Text("汽水音乐暂未开放公开目录接口，因此这里不提供榜单和推荐；站点内的播放会按同名匹配到网易云曲库。")
            .font(SonicoveFont.appFont(11))
            .foregroundStyle(Color.sonicoveComment)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: 同名匹配结果

    private var matchSheet: some View {
        NavigationView {
            Group {
                if matching {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("正在找《\(matchKeyword)》…")
                            .font(SonicoveFont.appFont(13))
                            .foregroundStyle(Color.sonicoveComment)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if matchResults.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 26, weight: .light))
                            .foregroundStyle(Color.sonicoveComment)
                        Text("没找到同名歌曲")
                            .font(SonicoveFont.appFont(14, .semibold))
                            .foregroundStyle(Color.sonicoveLabel)
                        Text("换个关键词，或直接复制链接去汽水音乐里听")
                            .font(SonicoveFont.appFont(12))
                            .foregroundStyle(Color.sonicoveComment)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(Array(matchResults.enumerated()), id: \.element.id) { index, song in
                            SongCell(
                                song: song,
                                playbackContext: matchResults,
                                playbackIndex: index
                            )
                            .listRowInsets(EdgeInsets(top: 2, leading: 12, bottom: 2, trailing: 12))
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle(matchKeyword.isEmpty ? "找同名" : "《\(matchKeyword)》")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        showMatchSheet = false
                    }
                }
            }
        }
    }

    // MARK: 搜索动作

    private func selectGenre(_ item: QishuiGenre) {
        guard item.id != genre.id else { return }
        genre = item
        feedRound = 0
        loadFeed()
    }

    private func nextBatch() {
        feedRound += 1
        loadFeed()
    }

    /// 用一个分类的多组关键词并发拉取，合并去重成推荐流。
    /// 汽水 search 一次最多 30 条且翻页无效，所以靠换关键词凑出更多曲目。
    private func loadFeed() {
        feedTask?.cancel()
        guard let source = qishuiSources.first(where: { $0.enabled }) ?? qishuiSources.first,
              let script = source.script,
              !script.isEmpty else {
            feedSongs = []
            feedKeywords = []
            feedLoading = false
            return
        }
        let keywords = QishuiCatalog.keywordWindow(for: genre, round: feedRound)
        guard !keywords.isEmpty else { return }
        feedKeywords = keywords
        feedSongs = []
        feedLoading = true
        feedTask = Task {
            var seen = Set<String>()
            var collected: [Song] = []
            for keyword in keywords {
                if Task.isCancelled { return }
                let rows = await LXScriptSourceRunner.shared.search(
                    source: source,
                    script: script,
                    platform: "qs",
                    keyword: keyword,
                    limit: 30
                )
                for row in rows {
                    guard let song = Self.song(from: row) else { continue }
                    let key = song.thirdPartySongID ?? song.identityKey
                    if seen.insert(key).inserted {
                        collected.append(song)
                    }
                }
                // 渐进式出结果：每拉完一组就刷新一次，不用等全部结束
                let snapshot = collected
                await MainActor.run {
                    self.feedSongs = snapshot
                }
            }
            await MainActor.run {
                self.feedLoading = false
            }
        }
    }

    private func runSearch() {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        guard let source = qishuiSources.first(where: { $0.enabled }) ?? qishuiSources.first,
              let script = source.script,
              !script.isEmpty else {
            searchMessage = "还没有可用的汽水音源，先在上面导入「非常刀」"
            return
        }
        searching = true
        searchMessage = nil
        searchResults = []
        Task {
            let rows = await LXScriptSourceRunner.shared.search(
                source: source,
                script: script,
                platform: "qs",
                keyword: keyword,
                limit: 30
            )
            let songs = rows.compactMap { Self.song(from: $0) }
            await MainActor.run {
                self.searchResults = songs
                self.searching = false
                if songs.isEmpty {
                    self.searchMessage = "没搜到「\(keyword)」，换个关键词或直接用分享链接导入"
                }
            }
        }
    }

    /// 把脚本 search 返回的一行转成可播放的 Song。
    /// 汽水没有对应的 SongSource 枚举，因此用 .netease 占位，
    /// 真正的平台与曲目 id 通过 thirdPartyPlatform / thirdPartySongID 传给解析层。
    private static func song(from row: [String: Any]) -> Song? {
        let name = (row["name"] as? String) ?? ""
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let rawID: String
        if let value = row["id"] as? String {
            rawID = value
        } else if let value = row["id"] as? NSNumber {
            rawID = value.stringValue
        } else {
            return nil
        }
        guard !rawID.isEmpty else { return nil }
        let singer = (row["singer"] as? String) ?? ""
        let album = (row["albumName"] as? String) ?? ""
        let cover = (row["img"] as? String) ?? (row["pic"] as? String) ?? ""
        let interval = (row["interval"] as? String) ?? ""
        return Song(
            id: stableSongID(rawID),
            name: name,
            artists: singer,
            album: album,
            coverURL: cover.isEmpty ? nil : URL(string: cover),
            duration: seconds(from: interval),
            source: .netease,
            thirdPartyPlatform: "qs",
            thirdPartySongID: rawID
        )
    }

    /// 汽水 item_id 通常是 19 位数字，可能超出 Int 范围，溢出时用稳定哈希兜底。
    private static func stableSongID(_ raw: String) -> Int {
        if let value = Int(raw), value > 0 { return value }
        var hash = 5381
        for byte in raw.utf8 {
            hash = ((hash << 5) &+ hash) &+ Int(byte)
        }
        if hash == 0 { return raw.count }
        if hash == Int.min { return raw.count }
        return abs(hash)
    }

    private static func seconds(from interval: String) -> TimeInterval {
        let parts = interval.split(separator: ":")
        guard parts.count >= 2,
              let minutes = Int(parts[0]),
              let secs = Int(parts[1]) else { return 0 }
        return TimeInterval(minutes * 60 + secs)
    }

    // MARK: 动作

    private func addFromInput() {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        guard let parsed = QishuiShareParser.parse(raw) else {
            ToastCenter.shared.show("没认出歌名，把整段分享文案一起粘进来试试")
            return
        }
        let added = QishuiClipStore.shared.add(
            title: parsed.title,
            artists: parsed.artists,
            link: parsed.link
        )
        if added {
            SonicoveHaptics.success()
            ToastCenter.shared.show("已添加《\(parsed.title)》")
            input = ""
        } else {
            ToastCenter.shared.show("这条已经在列表里了")
        }
    }

    private func findMatch(for clip: QishuiClip) {
        matchKeyword = clip.title
        matchResults = []
        matching = true
        showMatchSheet = true
        let keyword = clip.searchKeyword
        Task {
            do {
                let songs = try await NetEaseAPI.shared.search(keyword: keyword, limit: 20)
                await MainActor.run {
                    self.matchResults = songs
                    self.matching = false
                }
            } catch {
                await MainActor.run {
                    self.matchResults = []
                    self.matching = false
                }
            }
        }
    }
}
