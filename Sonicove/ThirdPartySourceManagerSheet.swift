import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct ThirdPartySourceManagerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = UnblockSourceStore.shared

    @State private var importMode: ThirdPartySourceImportMode = .paste
    @State private var importText = ""
    @State private var importURL = ""
    @State private var importStatus: String?
    @State private var showImportErrorAlert = false
    @State private var importErrorMessage = ""
    @State private var showFilePicker = false
    @State private var editingDraft: ThirdPartySourceDraft?
    @State private var testingSourceID: String?
    @State private var sourceCheckResults: [String: LXScriptSourceRunner.SourceCheckResult] = [:]

    var body: some View {
        NavigationView {
            ScrollView {
                LazyVStack(spacing: 14) {
                    headerCard
                    presetCard
                    importCard
                    sourceListCard
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
                .sonicoveAdaptiveContentWidth()
            }
            .background(GlassBackdrop())
            .navigationTitle(sonicoveLocalized("自定义音源", "Custom Sources"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(sonicoveLocalized("完成", "Done")) { dismiss() }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        editingDraft = ThirdPartySourceDraft()
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .sheet(item: $editingDraft) { draft in
            SourceEditorSheet(draft: draft) { updated in
                store.upsert(updated.toSource())
            }
        }
        .fullScreenCover(isPresented: $showFilePicker) {
            SourceDocumentPicker(
                onPick: { url in
                    showFilePicker = false
                    Task { await importFile(url) }
                },
                onCancel: {
                    showFilePicker = false
                }
            )
            .ignoresSafeArea()
        }
        .alert(sonicoveLocalized("导入失败", "Import Failed"), isPresented: $showImportErrorAlert) {
            Button(sonicoveLocalized("知道了", "OK"), role: .cancel) {}
        } message: {
            Text(importErrorMessage)
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(sonicoveLocalized("导入与管理", "Import & Manage"))
                        .font(SonicoveFont.appFont(18, .bold))
                        .foregroundStyle(Color.sonicoveLabel)
                    Text(sonicoveLocalized("支持本地文件、远程 URL 和粘贴文本。", "Supports local files, remote URLs, and pasted text."))
                        .font(SonicoveFont.appFont(12))
                        .foregroundStyle(Color.sonicoveComment)
                    Text(sonicoveLocalized("支持 LX User API 的 JSON、JS、本地文件与在线 URL；在线导入后会保存本地副本。", "Supports LX User API JSON, JS, local files and online URLs; online imports are saved locally."))
                        .font(SonicoveFont.appFont(12))
                        .foregroundStyle(Color.sonicoveComment)
                }
                Spacer()
                Button {
                    editingDraft = ThirdPartySourceDraft()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 34, height: 34)
                        .background(Color.black, in: Circle())
                }
                .buttonStyle(GlassPressButtonStyle(scale: 0.95))
            }

            if let importStatus {
                Text(importStatus)
                    .font(SonicoveFont.appFont(12))
                    .foregroundStyle(Color.sonicoveAmber)
                    .lineLimit(2)
            }
        }
        .padding(16)
        .background {
            SonicoveGlass(shape: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .sonicoveCardShadow(radius: 8, y: 3)
    }

    private var importCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(sonicoveLocalized("导入音源", "Import Sources"))
                    .font(SonicoveFont.appFont(15, .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                Spacer()
                Picker("", selection: $importMode) {
                    ForEach(ThirdPartySourceImportMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
            }

            Group {
                switch importMode {
                case .paste:
                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $importText)
                            .frame(minHeight: 150)
                            .padding(8)
                            .background(Color.clear)
                            .modifier(ScrollContentBackgroundHidden())
                        if importText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(sonicoveLocalized("粘贴 JSON / 配置 / 脚本内容", "Paste JSON / config / script text"))
                                .font(SonicoveFont.appFont(13))
                                .foregroundStyle(Color.sonicoveComment.opacity(0.8))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 16)
                        }
                    }
                case .url:
                    VStack(alignment: .leading, spacing: 10) {
                        TextField(sonicoveLocalized("输入远程音源地址", "Enter remote source URL"), text: $importURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .font(SonicoveFont.appFont(14))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background { SonicoveSurface(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)) }
                        Button {
                            Task { await importRemoteURL() }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.down.circle.fill")
                                Text(sonicoveLocalized("识别并导入", "Recognize & Import"))
                            }
                            .font(SonicoveFont.appFont(13, .semibold))
                            .foregroundStyle(Color.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.black, in: Capsule())
                        }
                        .buttonStyle(GlassPressButtonStyle(scale: 0.97))
                    }
                case .file:
                    VStack(alignment: .leading, spacing: 10) {
                        Button {
                            showFilePicker = true
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "doc.badge.plus")
                                Text(sonicoveLocalized("选择本地文件", "Choose Local File"))
                            }
                            .font(SonicoveFont.appFont(13, .semibold))
                            .foregroundStyle(Color.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.black, in: Capsule())
                        }
                        .buttonStyle(GlassPressButtonStyle(scale: 0.97))
                        Text(sonicoveLocalized("支持 JSON、JS、TXT 等文本文件。", "Supports JSON, JS, TXT and other text files."))
                            .font(SonicoveFont.appFont(12))
                            .foregroundStyle(Color.sonicoveComment)
                    }
                }
            }

            if importMode != .url {
                Button {
                    Task { await importCurrentInput() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                        Text(sonicoveLocalized("识别并导入", "Recognize & Import"))
                    }
                    .font(SonicoveFont.appFont(13, .semibold))
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color.black, in: Capsule())
                }
                .buttonStyle(GlassPressButtonStyle(scale: 0.97))
            }

            Text(sonicoveLocalized("支持 JSON 数组、LX User API 导出 JSON、JS 脚本、`SERVER_SCRIPT_CONFIG` 片段，以及 `@name` / `@template` 头部格式。", "Supports JSON arrays, LX User API export JSON, JS scripts, `SERVER_SCRIPT_CONFIG` fragments, and `@name` / `@template` header-style blocks."))
                .font(SonicoveFont.appFont(11))
                .foregroundStyle(Color.sonicoveComment)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background {
            SonicoveGlass(shape: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .sonicoveCardShadow(radius: 8, y: 3)
    }

    private var sourceListCard: some View {
        let visibleSources = store.managementVisibleSources
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(sonicoveLocalized("音源列表", "Source List"))
                    .font(SonicoveFont.appFont(15, .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                Spacer()
                Text("\(visibleSources.count)")
                    .font(SonicoveFont.appFont(12))
                    .foregroundStyle(Color.sonicoveComment)
            }

            if visibleSources.isEmpty {
                EmptyStateView(icon: "shippingbox.fill", text: sonicoveLocalized("还没有音源，先导入一个吧。", "No sources yet. Import one first."))
            } else {
                VStack(spacing: 10) {
                    ForEach(Array(visibleSources.enumerated()), id: \.element.id) { index, source in
                        SourceRow(
                            source: source,
                            canMoveUp: index > 0,
                            canMoveDown: index < visibleSources.count - 1,
                            onEdit: {
                                editingDraft = ThirdPartySourceDraft(source: source)
                            },
                            onRemove: {
                                if store.removeSource(id: source.id) {
                                    importStatus = sonicoveLocalized("已删除音源：\(source.name)", "Deleted source: \(source.name)")
                                }
                            },
                            onMoveUp: {
                                store.moveManagementSource(id: source.id, by: -1)
                            },
                            onMoveDown: {
                                store.moveManagementSource(id: source.id, by: 1)
                            },
                            onToggle: { enabled in
                                store.updateEnabled(id: source.id, enabled: enabled)
                            },
                            onCheck: {
                                checkSource(source)
                            },
                            isChecking: testingSourceID == source.id,
                            checkResult: sourceCheckResults[source.id]
                        )
                    }
                }
            }
        }
        .padding(16)
        .background {
            SonicoveGlass(shape: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .sonicoveCardShadow(radius: 8, y: 3)
    }

    /// 预置音源：一键从剪贴板导入（汽水音乐等）
    private var presetCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(sonicoveLocalized("预置音源", "Preset sources"))
                .font(SonicoveFont.appFont(15, .semibold))
                .foregroundStyle(Color.sonicoveLabel)

            ForEach(ThirdPartySourcePreset.all) { preset in
                Button {
                    Task { await importPreset(preset) }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: preset.icon)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Color.sonicoveAmber)
                            .frame(width: 30, height: 30)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(preset.name)
                                .font(SonicoveFont.appFont(15, .semibold))
                                .foregroundStyle(Color.sonicoveLabel)
                            Text(preset.subtitle)
                                .font(SonicoveFont.appFont(11))
                                .foregroundStyle(Color.sonicoveComment)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        Text(sonicoveLocalized("导入", "Import"))
                            .font(SonicoveFont.appFont(13, .semibold))
                            .foregroundStyle(Color.sonicoveAmber)
                    }
                    .padding(14)
                    .background { SonicoveGlass(shape: RoundedRectangle(cornerRadius: 16, style: .continuous)) }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(GlassPressButtonStyle(scale: 0.98))
            }

            if let importStatus {
                Text(importStatus)
                    .font(SonicoveFont.appFont(11))
                    .foregroundStyle(Color.sonicoveComment)
            }
        }
    }

    /// 一键导入预置音源：优先剪贴板里的 LX 源地址
    @MainActor
    private func importPreset(_ preset: ThirdPartySourcePreset) async {
        SonicoveHaptics.tap()

        // 内置脚本：不需要剪贴板，点一下直接装进音源列表并启用
        if preset.hasBuiltinScript {
            guard var source = preset.makeBuiltinSource() else {
                importStatus = sonicoveLocalized(
                    "内置脚本读取失败，重装 App 后再试",
                    "Built-in script unavailable"
                )
                return
            }
            source.id = ThirdPartySourcePreset.feidaoBuiltinID
            source.enabled = true
            importStatus = sonicoveLocalized("正在安装内置音源…", "Installing built-in source…")
            store.upsert(source)
            importStatus = sonicoveLocalized(
                "已启用：\(source.name)（\(preset.platforms)）",
                "Enabled: \(source.name)"
            )
            SonicoveHaptics.success()
            return
        }

        let clipboard = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if let url = URL(string: clipboard), let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            importStatus = sonicoveLocalized("正在从链接导入 \(preset.name)…", "Importing \(preset.name)…")
            do {
                let sources = try await ThirdPartySourceImportParser.fetch(url: url)
                try await finishImport(named: preset.preferredName, sources: sources)
            } catch {
                importStatus = nil
                await showImportError(message: error.localizedDescription)
            }
            return
        }

        if !clipboard.isEmpty, clipboard.hasPrefix("{") || clipboard.hasPrefix("[") {
            importStatus = sonicoveLocalized("正在从剪贴板导入 \(preset.name)…", "Importing \(preset.name)…")
            do {
                let sources = try ThirdPartySourceImportParser.parse(text: clipboard, fallbackName: preset.preferredName)
                try await finishImport(named: preset.preferredName, sources: sources)
            } catch {
                importStatus = nil
                await showImportError(message: error.localizedDescription)
            }
            return
        }

        // 剪贴板里没有可用内容：切到「链接」模式，让用户手动粘贴提示文字
        importMode = .url
        importURL = clipboard
        importStatus = sonicoveLocalized(
            "把 \(preset.name) 的 LX 源地址复制后，再点一次「导入」",
            "Copy the \(preset.name) LX source URL, then tap Import again"
        )
    }

    /// 导入时用预置名兜底，避免源文件里名字是一串随机字符
    private func finishImport(named preferredName: String, sources: [ThirdPartySource]) async throws {
        let renamed = sources.map { source -> ThirdPartySource in
            var updated = source
            if updated.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || updated.name.count <= 3 {
                updated.name = preferredName
            }
            return updated
        }
        try await finishImport(renamed)
    }

    private func importCurrentInput() async {
        do {
            let sources = try ThirdPartySourceImportParser.parse(
                text: importText,
                fallbackName: sonicoveLocalized("粘贴导入", "Pasted Import")
            )
            try await finishImport(sources)
        } catch {
            await showImportError(message: error.localizedDescription)
        }
    }

    private func importRemoteURL() async {
        let trimmed = importURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed) else {
            await showImportError(message: ThirdPartySourceImportError.invalidURL.localizedDescription)
            return
        }
        do {
            let sources = try await ThirdPartySourceImportParser.fetch(url: url)
            try await finishImport(sources)
        } catch {
            await showImportError(message: error.localizedDescription)
        }
    }

    private func importFile(_ url: URL) async {
        do {
            let sources = try ThirdPartySourceImportParser.parse(fileURL: url)
            try await finishImport(sources)
        } catch {
            await showImportError(message: error.localizedDescription)
        }
    }

    private func finishImport(_ sources: [ThirdPartySource]) async throws {
        let normalized = sources.map { source in
            var updated = source
            updated.id = UUID().uuidString
            return updated
        }
        guard !normalized.isEmpty else {
            throw ThirdPartySourceImportError.noValidSource
        }
        await MainActor.run {
            store.addSources(normalized)
            importStatus = sonicoveLocalized("已导入 \(normalized.count) 个音源", "Imported \(normalized.count) sources")
            importText = ""
            if importMode == .url { importURL = "" }
            SonicoveHaptics.success()
        }
    }

    private func checkSource(_ source: ThirdPartySource) {
        guard testingSourceID == nil else { return }
        testingSourceID = source.id
        Task {
            let result = await LXScriptSourceRunner.shared.inspect(source: source)
            await MainActor.run {
                sourceCheckResults[source.id] = result
                testingSourceID = nil
            }
        }
    }

    @MainActor
    private func showImportError(message: String) {
        importErrorMessage = message
        showImportErrorAlert = true
    }
}

private enum ThirdPartySourceImportMode: String, CaseIterable, Identifiable {
    case paste
    case url
    case file

    var id: String { rawValue }

    var title: String {
        switch self {
        case .paste: return sonicoveLocalized("文本", "Text")
        case .url: return sonicoveLocalized("链接", "URL")
        case .file: return sonicoveLocalized("文件", "File")
        }
    }
}

private struct SourceRow: View {
    let source: ThirdPartySource
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onEdit: () -> Void
    let onRemove: () -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onToggle: (Bool) -> Void
    let onCheck: () -> Void
    let isChecking: Bool
    let checkResult: LXScriptSourceRunner.SourceCheckResult?

    private var subtitle: String {
        let platform = source.headers["source"].map { ThirdPartySourcePlatform(code: $0).title } ?? ""
        let kind = source.script?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? sonicoveLocalized("脚本", "Script")
            : source.kind.uppercased()
        let path = source.script?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? "" : source.urlPath
        let parts = [
            kind,
            source.quality,
            platform,
            path
        ].filter { !$0.isEmpty }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(source.name)
                            .font(SonicoveFont.appFont(14, .semibold))
                            .foregroundStyle(Color.sonicoveLabel)
                            .lineLimit(1)
                    }
                    Text(subtitle)
                        .font(SonicoveFont.appFont(11))
                        .foregroundStyle(Color.sonicoveComment)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    if !source.sourceDescription.isEmpty {
                        Text(source.sourceDescription)
                            .font(SonicoveFont.appFont(11))
                            .foregroundStyle(Color.sonicoveComment.opacity(0.86))
                            .lineLimit(2)
                    }
                    if let checkResult {
                        Label(checkResult.message, systemImage: checkResult.isAvailable ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .font(SonicoveFont.appFont(11, .medium))
                            .foregroundStyle(checkResult.isAvailable ? Color.green : Color.red)
                            .lineLimit(2)
                        Text(checkResult.detail)
                            .font(SonicoveFont.appFont(10))
                            .foregroundStyle(Color.sonicoveComment)
                            .lineLimit(3)
                    }
                }
                Spacer()
                Toggle("", isOn: Binding(get: { source.enabled }, set: onToggle))
                    .labelsHidden()
                    .tint(Color.sonicoveAmber)
            }

            HStack(spacing: 8) {
                Button {
                    onEdit()
                } label: {
                    Label(sonicoveLocalized("编辑", "Edit"), systemImage: "slider.horizontal.3")
                        .foregroundStyle(Color.sonicoveAmber)
                }
                .buttonStyle(GlassPressButtonStyle(scale: 0.96))

                Button(action: onCheck) {
                    if isChecking {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 28, height: 28)
                    } else {
                        Image(systemName: "checkmark.shield")
                            .foregroundStyle(Color.sonicoveAmber)
                            .frame(width: 28, height: 28)
                    }
                }
                .buttonStyle(.plain)
                .disabled(isChecking)
                .accessibilityLabel(sonicoveLocalized("检测音源状态", "Check source status"))

                Button {
                    onMoveUp()
                } label: {
                    Image(systemName: "chevron.up")
                }
                .buttonStyle(.plain)
                .disabled(!canMoveUp)
                .foregroundStyle(canMoveUp ? Color.sonicoveAmber : Color.sonicoveComment.opacity(0.35))

                Button {
                    onMoveDown()
                } label: {
                    Image(systemName: "chevron.down")
                }
                .buttonStyle(.plain)
                .disabled(!canMoveDown)
                .foregroundStyle(canMoveDown ? Color.sonicoveAmber : Color.sonicoveComment.opacity(0.35))

                Spacer()

                Button {
                    onRemove()
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(Color.red.opacity(0.9))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background {
            SonicoveSurface(shape: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
}

private struct ThirdPartySourceDraft: Identifiable {
    var id: String = UUID().uuidString
    var name: String = ""
    var kind: String = "keyword"
    var template: String = ""
    var urlPath: String = "url"
    var headersText: String = ""
    var quality: String = "320k"
    var scriptText: String = ""
    var sourceDescription: String = ""
    var version: String = ""
    var author: String = ""
    var homepage: String = ""
    var sourceURL: String?
    var enabled: Bool = true
    var platform: ThirdPartySourcePlatform = .all

    init() {}

    init(source: ThirdPartySource) {
        id = source.id
        name = source.name
        kind = source.kind
        template = source.template
        urlPath = source.urlPath
        quality = source.quality.isEmpty ? "320k" : source.quality
        scriptText = source.script ?? ""
        sourceDescription = source.sourceDescription
        version = source.version
        author = source.author
        homepage = source.homepage
        sourceURL = source.sourceURL
        enabled = source.enabled
        if let code = source.headers["source"] {
            platform = ThirdPartySourcePlatform(code: code)
        }
        headersText = source.headers
            .filter { $0.key != "source" && $0.key != "quality" && $0.key != "br" }
            .sorted { $0.key < $1.key }
            .map { "\($0.key): \($0.value)" }
            .joined(separator: "\n")
    }

    func toSource() -> ThirdPartySource {
        var headers = Self.parseHeaders(headersText)
        if let code = platform.code {
            headers["source"] = code
        }
        headers["quality"] = quality.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "320k" : quality
        return ThirdPartySource(
            id: id,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? sonicoveLocalized("未命名音源", "Untitled source") : name,
            kind: kind.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "keyword" : kind,
            template: template.trimmingCharacters(in: .whitespacesAndNewlines),
            urlPath: urlPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "url" : urlPath,
            headers: headers,
            quality: quality.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "320k" : quality,
            script: scriptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : scriptText,
            sourceDescription: sourceDescription.trimmingCharacters(in: .whitespacesAndNewlines),
            version: version.trimmingCharacters(in: .whitespacesAndNewlines),
            author: author.trimmingCharacters(in: .whitespacesAndNewlines),
            homepage: homepage.trimmingCharacters(in: .whitespacesAndNewlines),
            sourceURL: sourceURL,
            enabled: enabled
        )
    }

    private static func parseHeaders(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let separators: [Character] = [":", "="]
            if let separator = separators.first(where: { line.contains($0) }) {
                let pieces = line.split(separator: separator, maxSplits: 1, omittingEmptySubsequences: false)
                if pieces.count == 2 {
                    let key = pieces[0].trimmingCharacters(in: .whitespacesAndNewlines)
                    let value = pieces[1].trimmingCharacters(in: .whitespacesAndNewlines)
                    if !key.isEmpty, !value.isEmpty {
                        result[key] = value
                    }
                }
            }
        }
        return result
    }
}

private enum ThirdPartySourcePlatform: String, CaseIterable, Identifiable {
    case all
    case netease
    case qq
    case kugou
    case kuwo
    case migu

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return sonicoveLocalized("全部平台", "All Platforms")
        case .netease: return sonicoveLocalized("网易云音乐", "NetEase Cloud Music")
        case .qq: return sonicoveLocalized("QQ音乐", "QQ Music")
        case .kugou: return sonicoveLocalized("酷狗音乐", "Kugou Music")
        case .kuwo: return sonicoveLocalized("酷我音乐", "Kuwo Music")
        case .migu: return sonicoveLocalized("咪咕音乐", "Migu Music")
        }
    }

    var code: String? {
        switch self {
        case .all: return nil
        case .netease: return "wy"
        case .qq: return "tx"
        case .kugou: return "kg"
        case .kuwo: return "kw"
        case .migu: return "mg"
        }
    }

    init(code: String) {
        switch code.lowercased() {
        case "wy", "netease", "cloud":
            self = .netease
        case "tx", "qq", "qqmusic":
            self = .qq
        case "kg", "kugou":
            self = .kugou
        case "kw", "kuwo":
            self = .kuwo
        case "mg", "migu":
            self = .migu
        default:
            self = .all
        }
    }
}

private struct SourceEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ThirdPartySourceDraft
    let onSave: (ThirdPartySourceDraft) -> Void

    init(draft: ThirdPartySourceDraft, onSave: @escaping (ThirdPartySourceDraft) -> Void) {
        _draft = State(initialValue: draft)
        self.onSave = onSave
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 14) {
                    editorCard
                }
                .padding(16)
                .sonicoveAdaptiveContentWidth()
            }
            .background(GlassBackdrop())
            .navigationTitle(sonicoveLocalized("编辑音源", "Edit Source"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(sonicoveLocalized("保存", "Save")) {
                        onSave(draft)
                        dismiss()
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button(sonicoveLocalized("取消", "Cancel")) { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private var editorCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField(sonicoveLocalized("音源名称", "Source Name"), text: $draft.name)
                .font(SonicoveFont.appFont(14))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background { SonicoveSurface(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)) }

            TextField(sonicoveLocalized("作者（可选）", "Author (optional)"), text: $draft.author)
                .font(SonicoveFont.appFont(14))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background { SonicoveSurface(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)) }

            TextField(sonicoveLocalized("版本（可选）", "Version (optional)"), text: $draft.version)
                .font(SonicoveFont.appFont(14))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background { SonicoveSurface(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)) }

            TextField(sonicoveLocalized("描述（可选）", "Description (optional)"), text: $draft.sourceDescription)
                .font(SonicoveFont.appFont(14))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background { SonicoveSurface(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)) }

            TextField(sonicoveLocalized("主页（可选）", "Homepage (optional)"), text: $draft.homepage)
                .font(SonicoveFont.appFont(14))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background { SonicoveSurface(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)) }

            TextField(sonicoveLocalized("类型", "Type"), text: $draft.kind)
                .font(SonicoveFont.appFont(14))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background { SonicoveSurface(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)) }

            Picker(sonicoveLocalized("适用平台", "Platform"), selection: $draft.platform) {
                ForEach(ThirdPartySourcePlatform.allCases) { platform in
                    Text(platform.title).tag(platform)
                }
            }
            .pickerStyle(.segmented)

            Picker(sonicoveLocalized("音质", "Quality"), selection: $draft.quality) {
                Text("128k").tag("128k")
                Text("192k").tag("192k")
                Text("320k").tag("320k")
                Text("FLAC").tag("flac")
                Text("FLAC 24-bit").tag("flac24bit")
                Text("Hi-Res").tag("hires")
                Text("Master").tag("master")
            }
            .pickerStyle(.menu)
            .tint(Color.sonicoveAmber)

            if !draft.kind.lowercased().contains("script") {
                TextField(sonicoveLocalized("URL 模板", "URL Template"), text: $draft.template)
                    .font(SonicoveFont.appFont(14))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background { SonicoveSurface(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)) }
            }

            if draft.kind.lowercased().contains("script") || !draft.scriptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(sonicoveLocalized("脚本内容", "Script Content"))
                        .font(SonicoveFont.appFont(13, .semibold))
                        .foregroundStyle(Color.sonicoveLabel)
                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $draft.scriptText)
                            .frame(minHeight: 180)
                            .padding(8)
                            .background(Color.clear)
                            .modifier(ScrollContentBackgroundHidden())
                        if draft.scriptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(sonicoveLocalized("粘贴 LX / Baka 风格 JS 音源脚本", "Paste LX / Baka style JS source script"))
                                .font(SonicoveFont.appFont(12))
                                .foregroundStyle(Color.sonicoveComment.opacity(0.85))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 16)
                        }
                    }
                    .background { SonicoveSurface(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)) }
                }
            }

            if !draft.kind.lowercased().contains("script") {
                TextField(sonicoveLocalized("字段路径", "Value Path"), text: $draft.urlPath)
                    .font(SonicoveFont.appFont(14))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background { SonicoveSurface(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)) }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(sonicoveLocalized("请求头", "Headers"))
                    .font(SonicoveFont.appFont(13, .semibold))
                    .foregroundStyle(Color.sonicoveLabel)
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $draft.headersText)
                        .frame(minHeight: 140)
                        .padding(8)
                        .background(Color.clear)
                        .modifier(ScrollContentBackgroundHidden())
                    if draft.headersText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(sonicoveLocalized("每行一个 key: value", "One key: value per line"))
                            .font(SonicoveFont.appFont(12))
                            .foregroundStyle(Color.sonicoveComment.opacity(0.85))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 16)
                    }
                }
                .background { SonicoveSurface(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)) }
            }

            Toggle(isOn: $draft.enabled) {
                Text(sonicoveLocalized("启用", "Enabled"))
                    .font(SonicoveFont.appFont(14))
                    .foregroundStyle(Color.sonicoveLabel)
            }
            .tint(Color.sonicoveAmber)

        }
        .padding(16)
        .background {
            SonicoveGlass(shape: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .sonicoveCardShadow(radius: 8, y: 3)
    }
}

private struct ScrollContentBackgroundHidden: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.scrollContentBackground(.hidden)
        } else {
            content
        }
    }
}

private struct SourceDocumentPicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: [.json, .plainText, .item],
            asCopy: true
        )
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: SourceDocumentPicker
        init(_ parent: SourceDocumentPicker) { self.parent = parent }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { return }
            parent.onPick(url)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.onCancel()
        }
    }
}
