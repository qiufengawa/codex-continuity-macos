import SwiftUI
import AppKit
import Foundation

struct SessionRow: Identifiable, Hashable {
    let id: String
    let updated: String
    let provider: String
    let turns: String
    let nameAndCwd: String
}

struct CommandResult {
    let status: Int32
    let output: String
}

struct LocalMessage {
    let timestamp: String
    let role: String
    let text: String
    let source: String
}

struct LocalSession {
    var id: String
    var path: URL
    var firstTimestamp = ""
    var lastTimestamp = ""
    var cwd = ""
    var provider = ""
    var model = ""
    var source = ""
    var threadName = ""
    var messages: [LocalMessage] = []
    var errors: [String] = []
    var eventTypes: [String] = []

    var userTurns: Int { messages.filter { $0.role == "user" }.count }
    var assistantTurns: Int { messages.filter { $0.role == "assistant" }.count }
    var abortedTurns: Int { eventTypes.filter { $0 == "turn_aborted" }.count }
    var rolledBackTurns: Int { eventTypes.filter { $0 == "thread_rolled_back" }.count }
    var isArchive: Bool {
        let pathText = path.path
        return pathText.contains("/archived_sessions/") || pathText.contains("/restore-backup-")
    }
}

struct ConfigSummary {
    var values: [String: String] = [:]
    var providers: Set<String> = []
}

struct ProviderChange {
    let path: URL
    let oldProvider: String
    let newProvider: String
    let kind: String
}

@main
struct CodexContinuity: App {
    init() {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url) {
            NSApplication.shared.applicationIconImage = image
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 1060, minHeight: 680)
        }
        .windowStyle(.titleBar)
    }
}

struct ContentView: View {
    @State private var sessions: [SessionRow] = []
    @State private var sessionStore: [String: LocalSession] = [:]
    @State private var selected: SessionRow?
    @State private var detailText = "Loading sessions..."
    @State private var query = ""
    @State private var exportStatus = ""
    @State private var includeArchived = false
    @State private var isBusy = false
    @State private var progress = 0.0
    @State private var progressTitle = ""
    @State private var progressDetail = ""
    @State private var progressTimer: Timer?
    @State private var progressGeneration = 0
    @State private var pulse = false

    private let codexHome = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".codex")

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(spacing: 0) {
                sidebar
                Divider()
                detailPane
            }
        }
        .overlay {
            if isBusy {
                progressOverlay
            }
        }
        .onAppear(perform: refreshAsync)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Codex Continuity")
                .font(.title2.bold())
            Text("API 切换后，用本地 JSONL 恢复会话上下文")
                .foregroundColor(.secondary)
            Spacer()
            Toggle("包含归档", isOn: $includeArchived)
                .toggleStyle(.checkbox)
                .onChange(of: includeArchived) { _ in refreshAsync() }
            Button {
                refreshAsync()
            } label: {
                headerButtonText("刷新")
            }
            Button {
                configCheckAsync()
            } label: {
                headerButtonText("配置检查")
            }
            Button {
                NSWorkspace.shared.open(codexHome.appendingPathComponent("sessions"))
            } label: {
                headerButtonText("打开 sessions")
            }
        }
        .padding(14)
    }

    private var sidebar: some View {
        VStack(spacing: 10) {
            HStack {
                Image(systemName: "magnifyingglass")
                TextField("搜索会话 ID、名称、路径", text: $query)
                    .textFieldStyle(.plain)
            }
            .padding(8)
            .background(Color(nsColor: .controlBackgroundColor))
            .cornerRadius(8)
            .padding([.horizontal, .top], 12)

            List(filteredSessions, selection: $selected) { session in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(displayName(session))
                            .font(.headline)
                            .lineLimit(1)
                        Spacer()
                        Text(session.provider)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Text(session.id)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundColor(.secondary)
                    HStack {
                        Text(session.updated)
                        Text("turns \(session.turns)")
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
                .padding(.vertical, 4)
                .tag(session)
            }
            .onChange(of: selected) { newValue in
                guard let row = newValue else { return }
                preview(row)
            }
        }
        .frame(minWidth: 390, idealWidth: 430)
    }

    private var detailPane: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        guard let row = selected else { return }
                        nativeResumeAsync(row)
                    } label: {
                        toolbarButtonText("原生恢复命令")
                    }
                    .disabled(selected == nil)

                    Button {
                        guard let row = selected else { return }
                        doctorAsync(row)
                    } label: {
                        toolbarButtonText("诊断 /resume 风险")
                    }
                    .disabled(selected == nil)

                    Button {
                        guard let row = selected else { return }
                        showAsync(row)
                    } label: {
                        toolbarButtonText("显示详情")
                    }
                    .disabled(selected == nil)

                    Spacer(minLength: 8)
                    Text(exportStatus)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.trailing)
                }

                HStack(spacing: 8) {
                    Button {
                        previewSyncProvider()
                    } label: {
                        toolbarButtonText("预览同步")
                    }

                    Button {
                        syncProvider()
                    } label: {
                        toolbarButtonText("同步到当前 Provider")
                    }

                    Button {
                        exportSelected()
                    } label: {
                        toolbarButtonText("导出恢复文件")
                    }
                    .disabled(selected == nil)

                    Button {
                        copyRestorePrompt()
                    } label: {
                        toolbarButtonText("复制恢复提示词")
                    }
                    .disabled(selected == nil)

                    Spacer(minLength: 8)
                }
            }
            .padding(12)

            Divider()

            ScrollView {
                Text(detailText)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(14)
            }
        }
    }

    private var progressOverlay: some View {
        ZStack {
            Color.black.opacity(0.18)
                .ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView()
                    .scaleEffect(1.15)
                    .padding(6)
                    .background(Circle().fill(Color.accentColor.opacity(pulse ? 0.18 : 0.06)))
                    .scaleEffect(pulse ? 1.08 : 0.96)
                    .animation(.easeInOut(duration: 0.65).repeatForever(autoreverses: true), value: pulse)
                Text(progressTitle)
                    .font(.headline)
                    .lineLimit(1)
                ProgressView(value: progress, total: 1.0)
                    .frame(width: 280)
                Text("\(Int(progress * 100))%")
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                Text(progressDetail)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(width: 320)
            }
            .padding(26)
            .background(.regularMaterial)
            .cornerRadius(18)
            .shadow(radius: 24)
        }
    }

    private func headerButtonText(_ text: String) -> some View {
        Text(text)
            .multilineTextAlignment(.center)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .frame(minHeight: 30)
    }

    private func toolbarButtonText(_ text: String) -> some View {
        Text(text)
            .multilineTextAlignment(.center)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .frame(minHeight: 34)
    }

    private var filteredSessions: [SessionRow] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return sessions }
        return sessions.filter {
            $0.id.lowercased().contains(needle)
                || $0.nameAndCwd.lowercased().contains(needle)
                || $0.provider.lowercased().contains(needle)
        }
    }

    private func refreshAsync() {
        runNativeTask(title: "刷新会话列表", detail: "读取 ~/.codex/sessions") {
            let loaded = try loadSessions(codexHome: codexHome, includeArchived: includeArchived)
            let rows = loaded.map { sessionToRow($0) }
            let store = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
            return (rows, store)
        } completion: { result in
            switch result {
            case .success(let value):
                let oldSelectedID = selected?.id
                sessions = value.0
                sessionStore = value.1
                if let oldSelectedID,
                   let row = sessions.first(where: { $0.id == oldSelectedID }) {
                    selected = row
                } else {
                    selected = sessions.first
                }
                if let row = selected {
                    preview(row)
                } else {
                    detailText = "No local sessions found."
                }
            case .failure(let error):
                sessions = []
                sessionStore = [:]
                detailText = "error: \(error.localizedDescription)"
            }
        }
    }

    private func preview(_ row: SessionRow) {
        exportStatus = ""
        detailText = """
        已选择会话

        id:       \(row.id)
        updated:  \(row.updated)
        provider: \(row.provider)
        turns:    \(row.turns)
        context:  \(row.nameAndCwd)

        点击“显示详情”读取完整信息，或直接执行诊断 / 原生恢复 / 同步操作。
        """
    }

    private func showAsync(_ row: SessionRow) {
        exportStatus = ""
        runSessionTask(row, title: "读取会话详情", detail: row.id) { session in
            renderSessionDetail(session, prompts: 20)
        }
    }

    private func nativeResumeAsync(_ row: SessionRow) {
        runSessionTask(row, title: "生成原生恢复命令", detail: row.id) { session in
            renderNativeResume(codexHome: codexHome, session: session)
        }
    }

    private func doctorAsync(_ row: SessionRow) {
        runSessionTask(row, title: "诊断恢复风险", detail: row.id) { session in
            renderResumeDoctor(codexHome: codexHome, session: session)
        }
    }

    private func configCheckAsync() {
        runNativeTask(title: "配置检查", detail: "检查 provider 定义和 agent 引用") {
            renderConfigCheck(codexHome: codexHome)
        } completion: { result in
            detailText = resultText(result)
        }
    }

    private func previewSyncProvider() {
        runNativeTask(title: "预览 Provider 同步", detail: "扫描历史会话 metadata") {
            try renderSyncProvider(codexHome: codexHome, includeSessions: true, includeArchived: false, dryRun: true)
        } completion: { result in
            detailText = resultText(result)
        }
    }

    private func exportSelected() {
        guard let row = selected else { return }
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
        let output = downloads.appendingPathComponent("codex-restore-\(shortID(row.id)).md")

        runSessionTask(row, title: "导出恢复文件", detail: row.id) { session in
            let prompt = renderLightRestorePrompt(session)
            try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
            try prompt.write(to: output, atomically: true, encoding: .utf8)
            return "Wrote restoration prompt: \(output.path)"
        } completion: { result in
            detailText = resultText(result)
            if case .success = result {
                exportStatus = "已导出到 Downloads"
                NSWorkspace.shared.activateFileViewerSelecting([output])
            } else {
                exportStatus = "导出失败"
            }
        }
    }

    private func copyRestorePrompt() {
        guard let row = selected else { return }
        runSessionTask(row, title: "复制恢复提示词", detail: row.id) { session in
            renderLightRestorePrompt(session)
        } completion: { result in
            switch result {
            case .success(let prompt):
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(prompt, forType: .string)
                detailText = "恢复提示词已复制到剪贴板。\n\n" + prompt
                exportStatus = "已复制"
            case .failure(let error):
                detailText = "error: \(error.localizedDescription)"
                exportStatus = "复制失败"
            }
        }
    }

    private func syncProvider() {
        let alert = NSAlert()
        alert.messageText = "同步历史会话 Provider？"
        alert.informativeText = "这会先备份 ~/.codex/sessions，然后把历史会话 metadata 的 provider 同步为当前 config.toml 的 model_provider。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "同步")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        runNativeTask(title: "同步到当前 Provider", detail: "备份并更新历史会话 metadata") {
            try renderSyncProvider(codexHome: codexHome, includeSessions: true, includeArchived: false, dryRun: false)
        } completion: { result in
            detailText = resultText(result)
            if case .success = result {
                exportStatus = "已同步"
            } else {
                exportStatus = "同步失败"
            }
            refreshAsync()
        }
    }

    private func runSessionTask(
        _ row: SessionRow,
        title: String,
        detail: String,
        work: @escaping (LocalSession) throws -> String,
        completion: ((Result<String, Error>) -> Void)? = nil
    ) {
        runNativeTask(title: title, detail: detail) {
            let session = try resolveSession(codexHome: codexHome, selector: row.id, includeArchived: true)
            return try work(session)
        } completion: { result in
            if let completion {
                completion(result)
            } else {
                detailText = resultText(result)
            }
        }
    }

    private func runNativeTask<T>(
        title: String,
        detail: String,
        work: @escaping () throws -> T,
        completion: @escaping (Result<T, Error>) -> Void
    ) {
        let generation = startProgress(title: title, detail: detail)
        DispatchQueue.global(qos: .userInitiated).async {
            let result: Result<T, Error>
            do {
                result = .success(try work())
            } catch {
                result = .failure(error)
            }
            DispatchQueue.main.async {
                completion(result)
                finishProgress(generation: generation)
            }
        }
    }

    private func startProgress(title: String, detail: String) -> Int {
        progressGeneration += 1
        let generation = progressGeneration
        progressTimer?.invalidate()
        progressTitle = title
        progressDetail = detail
        progress = 0.08
        isBusy = true
        pulse = false
        DispatchQueue.main.async {
            if generation == progressGeneration {
                pulse = true
            }
        }
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { _ in
            guard generation == progressGeneration else { return }
            if progress < 0.92 {
                let remaining = 0.92 - progress
                progress += max(0.01, remaining * 0.1)
            }
        }
        return generation
    }

    private func finishProgress(generation: Int) {
        guard generation == progressGeneration else { return }
        progressTimer?.invalidate()
        progressTimer = nil
        progress = 1.0
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            guard generation == progressGeneration else { return }
            isBusy = false
            pulse = false
            progressTitle = ""
            progressDetail = ""
        }
    }

    private func resultText(_ result: Result<String, Error>) -> String {
        switch result {
        case .success(let text): return limitOutput(text)
        case .failure(let error): return "error: \(error.localizedDescription)"
        }
    }

    private func sessionToRow(_ session: LocalSession) -> SessionRow {
        SessionRow(
            id: session.id,
            updated: compactTime(session.lastTimestamp),
            provider: String((session.provider.isEmpty ? "unknown" : session.provider).prefix(10)),
            turns: String(session.userTurns),
            nameAndCwd: "\(session.threadName.isEmpty ? "unnamed" : session.threadName) | \(session.cwd.isEmpty ? "unknown cwd" : session.cwd)"
        )
    }

    private func displayName(_ row: SessionRow) -> String {
        let name = row.nameAndCwd.components(separatedBy: " | ").first ?? row.id
        return name == "unnamed" ? shortID(row.id) : name
    }

    private func shortID(_ id: String) -> String {
        String(id.prefix(8))
    }
}

enum LocalResumeError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

private let noisePrefixes = ["<environment_context>", "# AGENTS.md instructions"]

private func loadSessions(codexHome: URL, includeArchived: Bool) throws -> [LocalSession] {
    let paths = sessionPaths(codexHome: codexHome, includeArchived: includeArchived)
    let names = loadThreadNames(codexHome: codexHome)
    var sessions: [LocalSession] = []
    var seenCurrentIDs = Set<String>()

    for path in paths {
        var session = parseSession(path)
        if session.id.isEmpty { continue }
        session.threadName = names[session.id] ?? ""
        if session.isArchive && seenCurrentIDs.contains(session.id) {
            continue
        }
        if !session.isArchive {
            seenCurrentIDs.insert(session.id)
        }
        sessions.append(session)
    }

    return sessions.sorted { lhs, rhs in
        let left = lhs.firstTimestamp.isEmpty ? lhs.path.lastPathComponent : lhs.firstTimestamp
        let right = rhs.firstTimestamp.isEmpty ? rhs.path.lastPathComponent : rhs.firstTimestamp
        return left < right
    }
}

private func sessionPaths(codexHome: URL, includeArchived: Bool) -> [URL] {
    let fm = FileManager.default
    var paths: [URL] = []
    paths.append(contentsOf: rolloutFiles(under: codexHome.appendingPathComponent("sessions"), recursive: true))
    if includeArchived {
        paths.append(contentsOf: rolloutFiles(under: codexHome.appendingPathComponent("archived_sessions"), recursive: false))
        if let items = try? fm.contentsOfDirectory(at: codexHome, includingPropertiesForKeys: nil) {
            for item in items where item.lastPathComponent.hasPrefix("restore-backup-") {
                paths.append(contentsOf: rolloutFiles(under: item, recursive: false))
            }
        }
    }
    return paths.sorted { $0.path < $1.path }
}

private func rolloutFiles(under root: URL, recursive: Bool) -> [URL] {
    let fm = FileManager.default
    guard fm.fileExists(atPath: root.path) else { return [] }
    if recursive {
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { return [] }
        return enumerator.compactMap { item in
            guard let url = item as? URL else { return nil }
            let name = url.lastPathComponent
            return name.hasPrefix("rollout-") && name.hasSuffix(".jsonl") ? url : nil
        }.sorted { $0.path < $1.path }
    }
    guard let items = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return [] }
    return items.filter { $0.lastPathComponent.hasPrefix("rollout-") && $0.lastPathComponent.hasSuffix(".jsonl") }
        .sorted { $0.path < $1.path }
}

private func loadThreadNames(codexHome: URL) -> [String: String] {
    let path = codexHome.appendingPathComponent("session_index.jsonl")
    guard let lines = try? String(contentsOf: path, encoding: .utf8).components(separatedBy: .newlines) else {
        return [:]
    }
    var names: [String: String] = [:]
    for line in lines {
        guard let obj = parseJSONObject(line),
              let id = obj["id"] as? String,
              let name = obj["thread_name"] as? String else { continue }
        names[id] = name
    }
    return names
}

private func parseSession(_ path: URL) -> LocalSession {
    var session = LocalSession(id: "", path: path)
    guard let text = try? String(contentsOf: path, encoding: .utf8) else {
        session.id = sessionIDFromFilename(path)
        return session
    }

    for rawLine in text.components(separatedBy: .newlines) {
        guard let obj = parseJSONObject(rawLine) else { continue }
        let timestamp = obj["timestamp"] as? String ?? ""
        if !timestamp.isEmpty {
            if session.firstTimestamp.isEmpty { session.firstTimestamp = timestamp }
            session.lastTimestamp = timestamp
        }
        let recordType = obj["type"] as? String ?? ""
        let payload = obj["payload"] as? [String: Any]

        if recordType == "session_meta", let payload {
            session.id = stringValue(payload["id"]) ?? session.id
            session.cwd = stringValue(payload["cwd"]) ?? session.cwd
            session.provider = stringValue(payload["model_provider"]) ?? session.provider
            session.model = stringValue(payload["model"]) ?? session.model
            session.source = sourceToText(payload["source"] ?? payload["originator"] ?? "")
            continue
        }

        if recordType == "turn_context", let payload {
            session.cwd = stringValue(payload["cwd"]) ?? session.cwd
            session.model = stringValue(payload["model"]) ?? session.model
            continue
        }

        if recordType == "event_msg", let payload {
            if let type = payload["type"] as? String {
                session.eventTypes.append(type)
                if type == "error", let message = payload["message"] {
                    session.errors.append(sanitize(String(describing: message)))
                }
                if type == "user_message", let message = payload["message"] {
                    let text = sanitize(String(describing: message))
                    if !text.isEmpty && !isNoiseMessage(text) {
                        session.messages.append(LocalMessage(timestamp: timestamp, role: "user", text: text, source: "event_msg"))
                    }
                }
            }
            continue
        }

        if recordType == "response_item", let payload,
           let message = messageFromResponseItem(timestamp: timestamp, payload: payload),
           !isNoiseMessage(message.text) {
            if message.source == "response_item" && isDuplicateEventUser(session.messages, message) {
                continue
            }
            session.messages.append(message)
        }
    }

    if session.id.isEmpty {
        session.id = sessionIDFromFilename(path)
    }
    dedupeAdjacentMessages(&session.messages)
    return session
}

private func resolveSession(codexHome: URL, selector: String, includeArchived: Bool) throws -> LocalSession {
    let asPath = URL(fileURLWithPath: NSString(string: selector).expandingTildeInPath)
    if FileManager.default.fileExists(atPath: asPath.path) {
        return parseSession(asPath)
    }
    let sessions = try loadSessions(codexHome: codexHome, includeArchived: includeArchived)
    let matches = sessions.filter { session in
        session.id.hasPrefix(selector) || session.threadName.lowercased().contains(selector.lowercased())
    }
    if matches.isEmpty {
        throw LocalResumeError.message("no session matches \(selector)")
    }
    if matches.count > 1 {
        let choices = matches.prefix(8).map { "\($0.id) (\($0.threadName.isEmpty ? "unnamed" : $0.threadName))" }.joined(separator: ", ")
        throw LocalResumeError.message("selector is ambiguous: \(choices)")
    }
    return matches[0]
}

private func renderSessionDetail(_ session: LocalSession, prompts: Int) -> String {
    var lines: [String] = []
    lines.append("id:        \(session.id)")
    lines.append("name:      \(session.threadName.isEmpty ? "unnamed" : session.threadName)")
    lines.append("path:      \(session.path.path)")
    lines.append("time:      \(session.firstTimestamp) -> \(session.lastTimestamp)")
    lines.append("cwd:       \(session.cwd.isEmpty ? "unknown" : session.cwd)")
    lines.append("provider:  \(session.provider.isEmpty ? "unknown" : session.provider)")
    lines.append("model:     \(session.model.isEmpty ? "unknown" : session.model)")
    lines.append("source:    \(session.source.isEmpty ? "unknown" : session.source)")
    lines.append("turns:     user=\(session.userTurns) assistant=\(session.assistantTurns)")
    lines.append("events:    aborted=\(session.abortedTurns) rolled_back=\(session.rolledBackTurns)")
    if !session.errors.isEmpty {
        lines.append("errors:")
        for error in session.errors.prefix(5) {
            lines.append("  - \(oneLine(error, limit: 180))")
        }
    }
    let userMessages = session.messages.filter { $0.role == "user" }
    if !userMessages.isEmpty {
        lines.append("recent user prompts:")
        for msg in userMessages.suffix(prompts) {
            lines.append("  - \(compactTime(msg.timestamp)) \(oneLine(msg.text, limit: 220))")
        }
    }
    return lines.joined(separator: "\n") + "\n"
}

private func renderLightRestorePrompt(_ session: LocalSession) -> String {
    let latestUser = session.messages.reversed().first { $0.role == "user" }
    let title = session.threadName.isEmpty ? session.id : session.threadName
    var lines = [
        "# Codex Local Session Restore",
        "",
        "请恢复下面这个本地 Codex 会话，并继续工作。",
        "",
        "不要要求我手动粘贴完整历史。你可以直接读取本机 JSONL 会话文件，按需提取最近目标、约束、已完成工作、未完成事项和错误信息。",
        "",
        "## 会话",
        "",
        "- Session id: `\(session.id)`",
        "- Thread name: `\(title)`",
        "- Original cwd: `\(session.cwd.isEmpty ? "unknown" : session.cwd)`",
        "- Original provider: `\(session.provider.isEmpty ? "unknown" : session.provider)`",
        "- Time range: `\(session.firstTimestamp)` -> `\(session.lastTimestamp)`",
        "- Local JSONL: `\(session.path.path)`",
        "",
        "## 恢复要求",
        "",
        "1. 先读取 `Local JSONL`，不要依赖服务端 `/resume`。",
        "2. 总结旧会话的最新目标、关键约束、已修改/相关文件、验证状态、未完成事项。",
        "3. 以旧会话最后一条真实用户请求为当前任务起点。",
        "4. 如果旧会话提到工作区路径，先检查当前工作区是否匹配；不匹配时说明差异再继续。"
    ]
    if let latestUser {
        lines += ["", "## 最后一条用户请求", "", latestUser.text]
    }
    if !session.errors.isEmpty {
        lines += ["", "## 已记录错误", ""]
        for error in session.errors.prefix(5) {
            lines.append("- \(oneLine(error, limit: 220))")
        }
    }
    return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
}

private func renderResumeDoctor(codexHome: URL, session: LocalSession) -> String {
    let config = readConfigSummary(codexHome.appendingPathComponent("config.toml"))
    let currentProvider = config.values["model_provider"] ?? ""
    var risks: [String] = []

    if !currentProvider.isEmpty && !session.provider.isEmpty && currentProvider != session.provider {
        risks.append("provider changed: session used '\(session.provider)', current config uses '\(currentProvider)'")
    }
    if config.values["disable_response_storage"] == "true" {
        risks.append("disable_response_storage is true, so server-side response-chain resume may be unavailable")
    }
    if config.values["wire_api"] == "responses" {
        risks.append("current provider uses the Responses API; provider compatibility must include response storage/readback")
    }
    if session.assistantTurns == 0 {
        risks.append("session has no completed assistant messages in local JSONL; it may have been interrupted before a resumable response existed")
    }
    if session.abortedTurns > 0 {
        risks.append("session records \(session.abortedTurns) aborted turn(s)")
    }
    if session.rolledBackTurns > 0 {
        risks.append("session records \(session.rolledBackTurns) rollback event(s)")
    }
    for error in session.errors {
        if error.contains("/v1/responses") || error.contains("Invalid URL") || error.contains("Bad Gateway") {
            risks.append("session already recorded API error: \(oneLine(error, limit: 160))")
            break
        }
        if error.contains("stream disconnected before completion") {
            risks.append("session recorded a stream that closed before response.completed")
            break
        }
    }

    var lines: [String] = []
    lines.append("session:          \(session.id) (\(session.threadName.isEmpty ? "unnamed" : session.threadName))")
    lines.append("session provider: \(session.provider.isEmpty ? "unknown" : session.provider)")
    lines.append("current provider: \(currentProvider.isEmpty ? "unknown" : currentProvider)")
    lines.append("current base_url: \(config.values["base_url"] ?? "unknown")")
    lines.append("wire_api:         \(config.values["wire_api"] ?? "unknown")")
    lines.append("storage disabled: \(config.values["disable_response_storage"] ?? "unknown")")
    lines.append("provider exists:  \((!session.provider.isEmpty && config.providers.contains(session.provider)) ? "true" : "false")")
    lines.append("assistant turns:  \(session.assistantTurns)")
    lines.append("aborted turns:    \(session.abortedTurns)")
    lines.append("rollback events:  \(session.rolledBackTurns)")
    if risks.isEmpty {
        lines.append("resume risk:      no obvious local risk found")
    } else {
        lines.append("resume risk:      high")
        lines.append("why:")
        for risk in Array(NSOrderedSet(array: risks)) as? [String] ?? risks {
            lines.append("  - \(risk)")
        }
        lines.append("native-first:")
        if !session.provider.isEmpty && config.providers.contains(session.provider) {
            lines.append("  codex resume \(session.id) -c model_provider=\(quoteTOMLString(session.provider)) -c disable_response_storage=false")
        } else if !session.provider.isEmpty {
            lines.append("  missing provider definition for '\(session.provider)' in \(codexHome.appendingPathComponent("config.toml").path)")
            lines.append("  restore that provider config first, then retry native resume")
        } else {
            lines.append("  session does not record an original provider")
        }
        lines.append("fallback:")
        lines.append("  use 导出恢复文件 or 复制恢复提示词")
    }
    return lines.joined(separator: "\n") + "\n"
}

private func renderNativeResume(codexHome: URL, session: LocalSession) -> String {
    let configPath = codexHome.appendingPathComponent("config.toml")
    let config = readConfigSummary(configPath)
    let currentProvider = config.values["model_provider"] ?? ""

    var lines: [String] = []
    lines.append("session:          \(session.id) (\(session.threadName.isEmpty ? "unnamed" : session.threadName))")
    lines.append("session provider: \(session.provider.isEmpty ? "unknown" : session.provider)")
    lines.append("current provider: \(currentProvider.isEmpty ? "unknown" : currentProvider)")
    lines.append("config:           \(configPath.path)")

    if session.provider.isEmpty {
        lines.append("native status:    blocked")
        lines.append("reason:           session JSONL does not record its original provider")
        lines.append("fallback:         use 导出恢复文件 or 复制恢复提示词")
        return lines.joined(separator: "\n") + "\n"
    }

    if !config.providers.contains(session.provider) {
        lines.append("native status:    blocked")
        lines.append("reason:           provider '\(session.provider)' is not defined in current config")
        lines.append("what to do:       restore/add the old provider block first, then run the command below")
        lines.append("candidate command after provider is restored:")
    } else {
        lines.append("native status:    possible")
        lines.append("note:             this still requires the provider to support Responses API server-side resume")
    }

    var args = ["codex", "resume", session.id, "-c", "model_provider=\(quoteTOMLString(session.provider))", "-c", "disable_response_storage=false"]
    if !session.cwd.isEmpty {
        args += ["-C", session.cwd]
    }
    lines.append("command:")
    lines.append("  " + args.map(shellQuote).joined(separator: " "))
    lines.append("fallback:")
    lines.append("  use 导出恢复文件 or 复制恢复提示词")
    return lines.joined(separator: "\n") + "\n"
}

private func renderConfigCheck(codexHome: URL) -> String {
    let configPath = codexHome.appendingPathComponent("config.toml")
    let config = readConfigSummary(configPath)
    let currentProvider = config.values["model_provider"] ?? ""
    let missing = missingAgentProviderRefs(codexHome: codexHome, providers: config.providers)
    var lines: [String] = []
    lines.append("config:           \(configPath.path)")
    lines.append("current provider: \(currentProvider.isEmpty ? "unknown" : currentProvider)")
    lines.append("defined providers:\(config.providers.isEmpty ? " none" : " " + config.providers.sorted().joined(separator: ", "))")
    lines.append("missing refs:     \(missing.count)")
    if missing.isEmpty {
        lines.append("status:           ok")
    } else {
        for item in missing {
            lines.append("  - \(item.path.path): '\(item.oldProvider)' is not defined")
        }
        lines.append("fix:              use 同步到当前 Provider")
    }
    return lines.joined(separator: "\n") + "\n"
}

private func renderSyncProvider(codexHome: URL, includeSessions: Bool, includeArchived: Bool, dryRun: Bool) throws -> String {
    let configPath = codexHome.appendingPathComponent("config.toml")
    let config = readConfigSummary(configPath)
    let currentProvider = config.values["model_provider"] ?? ""
    var lines: [String] = []
    lines.append("current provider: \(currentProvider.isEmpty ? "unknown" : currentProvider)")
    lines.append("defined providers:\(config.providers.isEmpty ? " none" : " " + config.providers.sorted().joined(separator: ", "))")
    lines.append("dry run:          \(dryRun ? "true" : "false")")
    guard !currentProvider.isEmpty && config.providers.contains(currentProvider) else {
        throw LocalResumeError.message("current model_provider is missing or not defined")
    }

    let timestamp = backupTimestamp()
    let backupRoot = codexHome.appendingPathComponent("provider-sync-backup-\(timestamp)")
    let agentChanges = try syncAgentProviders(codexHome: codexHome, currentProvider: currentProvider, backupRoot: backupRoot, dryRun: dryRun)
    for change in agentChanges {
        lines.append("  agent \(change.path.lastPathComponent): \(change.oldProvider) -> \(change.newProvider)")
    }
    lines.append("agent refs:       \(agentChanges.count) change(s)")

    var sessionChanges: [ProviderChange] = []
    if includeSessions {
        sessionChanges = try syncSessionProviders(codexHome: codexHome, currentProvider: currentProvider, includeArchived: includeArchived, backupRoot: backupRoot, dryRun: dryRun)
        for change in sessionChanges {
            lines.append("  session \(change.path.lastPathComponent): \(change.oldProvider) -> \(change.newProvider)")
        }
        lines.append("session refs:     \(sessionChanges.count) change(s)")
    } else {
        lines.append("session refs:     skipped")
    }

    if !dryRun && (!agentChanges.isEmpty || !sessionChanges.isEmpty) {
        lines.append("backup:           \(backupRoot.path)")
    } else if agentChanges.isEmpty && sessionChanges.isEmpty {
        lines.append("status:           already synced")
    }
    return lines.joined(separator: "\n") + "\n"
}

private func syncAgentProviders(codexHome: URL, currentProvider: String, backupRoot: URL, dryRun: Bool) throws -> [ProviderChange] {
    let agentsDir = codexHome.appendingPathComponent("agents")
    guard let files = try? FileManager.default.contentsOfDirectory(at: agentsDir, includingPropertiesForKeys: nil) else { return [] }
    var changes: [ProviderChange] = []
    let backupDir = backupRoot.appendingPathComponent("agents")
    for path in files.sorted(by: { $0.path < $1.path }) where path.pathExtension == "toml" {
        let provider = readAgentProvider(path)
        guard !provider.isEmpty && provider != currentProvider else { continue }
        changes.append(ProviderChange(path: path, oldProvider: provider, newProvider: currentProvider, kind: "agent"))
        if dryRun { continue }
        let text = try String(contentsOf: path, encoding: .utf8)
        try FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)
        try text.write(to: backupDir.appendingPathComponent(path.lastPathComponent), atomically: true, encoding: .utf8)
        let updated = replaceFirstModelProvider(in: text, with: currentProvider)
        try updated.write(to: path, atomically: true, encoding: .utf8)
    }
    return changes
}

private func syncSessionProviders(codexHome: URL, currentProvider: String, includeArchived: Bool, backupRoot: URL, dryRun: Bool) throws -> [ProviderChange] {
    var changes: [ProviderChange] = []
    let backupDir = backupRoot.appendingPathComponent("sessions")
    for path in sessionPaths(codexHome: codexHome, includeArchived: includeArchived) {
        let text = (try? String(contentsOf: path, encoding: .utf8)) ?? ""
        let lines = text.components(separatedBy: .newlines)
        var updatedLines: [String] = []
        var fileChanged = false
        var oldProvider = ""
        for line in lines {
            guard !line.isEmpty else {
                updatedLines.append(line)
                continue
            }
            guard var obj = parseJSONObject(line),
                  obj["type"] as? String == "session_meta",
                  var payload = obj["payload"] as? [String: Any] else {
                updatedLines.append(line)
                continue
            }
            oldProvider = stringValue(payload["model_provider"]) ?? ""
            if !oldProvider.isEmpty && oldProvider != currentProvider {
                payload["model_provider"] = currentProvider
                obj["payload"] = payload
                if let updated = jsonLine(obj) {
                    updatedLines.append(updated)
                    fileChanged = true
                    continue
                }
            }
            updatedLines.append(line)
        }
        guard fileChanged else { continue }
        changes.append(ProviderChange(path: path, oldProvider: oldProvider, newProvider: currentProvider, kind: "session"))
        if dryRun { continue }
        try FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)
        try text.write(to: backupDir.appendingPathComponent(path.lastPathComponent), atomically: true, encoding: .utf8)
        var updatedText = updatedLines.joined(separator: "\n")
        if !updatedText.hasSuffix("\n") { updatedText += "\n" }
        try updatedText.write(to: path, atomically: true, encoding: .utf8)
    }
    return changes
}

private func readConfigSummary(_ path: URL) -> ConfigSummary {
    guard let text = try? String(contentsOf: path, encoding: .utf8) else { return ConfigSummary() }
    var summary = ConfigSummary()
    var currentProvider = ""
    var inCurrentProvider = false
    for rawLine in text.components(separatedBy: .newlines) {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        if line.isEmpty || line.hasPrefix("#") { continue }
        if line.hasPrefix("model_provider") {
            summary.values["model_provider"] = tomlValue(line)
            currentProvider = summary.values["model_provider"] ?? ""
            continue
        }
        if line.hasPrefix("disable_response_storage") {
            summary.values["disable_response_storage"] = tomlValue(line)
            continue
        }
        if let name = providerHeaderName(line) {
            summary.providers.insert(name)
            inCurrentProvider = name == currentProvider
            continue
        }
        if inCurrentProvider && line.hasPrefix("base_url") {
            summary.values["base_url"] = tomlValue(line)
        }
        if inCurrentProvider && line.hasPrefix("wire_api") {
            summary.values["wire_api"] = tomlValue(line)
        }
    }
    return summary
}

private func missingAgentProviderRefs(codexHome: URL, providers: Set<String>) -> [ProviderChange] {
    let agentsDir = codexHome.appendingPathComponent("agents")
    guard let files = try? FileManager.default.contentsOfDirectory(at: agentsDir, includingPropertiesForKeys: nil) else { return [] }
    return files.sorted(by: { $0.path < $1.path }).compactMap { path in
        guard path.pathExtension == "toml" else { return nil }
        let provider = readAgentProvider(path)
        if !provider.isEmpty && !providers.contains(provider) {
            return ProviderChange(path: path, oldProvider: provider, newProvider: "", kind: "agent")
        }
        return nil
    }
}

private func readAgentProvider(_ path: URL) -> String {
    guard let text = try? String(contentsOf: path, encoding: .utf8) else { return "" }
    for rawLine in text.components(separatedBy: .newlines) {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        if line.hasPrefix("model_provider") { return tomlValue(line) }
    }
    return ""
}

private func parseJSONObject(_ line: String) -> [String: Any]? {
    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return nil }
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
}

private func jsonLine(_ obj: [String: Any]) -> String? {
    guard JSONSerialization.isValidJSONObject(obj),
          let data = try? JSONSerialization.data(withJSONObject: obj, options: []) else { return nil }
    return String(data: data, encoding: .utf8)
}

private func messageFromResponseItem(timestamp: String, payload: [String: Any]) -> LocalMessage? {
    guard payload["type"] as? String == "message" else { return nil }
    guard let role = payload["role"] as? String, ["user", "assistant", "tool", "function"].contains(role) else { return nil }
    let text = sanitize(contentToText(payload["content"]))
    guard !text.isEmpty else { return nil }
    return LocalMessage(timestamp: timestamp, role: role, text: text, source: "response_item")
}

private func contentToText(_ content: Any?) -> String {
    if let text = content as? String { return text }
    if let array = content as? [Any] {
        var parts: [String] = []
        for item in array {
            if let dict = item as? [String: Any] {
                if let value = dict["text"] ?? dict["content"] ?? dict["output"] {
                    if JSONSerialization.isValidJSONObject(value),
                       let data = try? JSONSerialization.data(withJSONObject: value, options: []),
                       let encoded = String(data: data, encoding: .utf8) {
                        parts.append(encoded)
                    } else {
                        parts.append(String(describing: value))
                    }
                }
            } else {
                parts.append(String(describing: item))
            }
        }
        return parts.joined(separator: "\n")
    }
    if let content { return String(describing: content) }
    return ""
}

private func sourceToText(_ source: Any) -> String {
    if let text = source as? String { return text }
    if let dict = source as? [String: Any] {
        if dict.keys.contains("subagent") { return "subagent" }
        if let data = try? JSONSerialization.data(withJSONObject: dict, options: []),
           let encoded = String(data: data, encoding: .utf8) {
            return encoded
        }
    }
    return String(describing: source)
}

private func stringValue(_ value: Any?) -> String? {
    guard let value else { return nil }
    if let string = value as? String { return string }
    return String(describing: value)
}

private func sanitize(_ text: String) -> String {
    var clean = text.replacingOccurrences(of: "\0", with: "")
    clean = clean.replacingOccurrences(of: #"(?i)(api[_-]?key|token|password|secret|bearer)\s*[:=]\s*[^\s,;]+"#, with: "$1=<redacted>", options: .regularExpression)
    clean = clean.replacingOccurrences(of: #"sk-[A-Za-z0-9_\-]{16,}"#, with: "<redacted>", options: .regularExpression)
    return clean.trimmingCharacters(in: .whitespacesAndNewlines)
}

private func isNoiseMessage(_ text: String) -> Bool {
    let stripped = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return noisePrefixes.contains { stripped.hasPrefix($0) }
}

private func isDuplicateEventUser(_ messages: [LocalMessage], _ message: LocalMessage) -> Bool {
    guard message.role == "user" else { return false }
    return messages.suffix(3).contains { $0.role == "user" && $0.text == message.text }
}

private func dedupeAdjacentMessages(_ messages: inout [LocalMessage]) {
    var kept: [LocalMessage] = []
    for message in messages {
        if let last = kept.last, last.role == message.role && last.text == message.text { continue }
        kept.append(message)
    }
    messages = kept
}

private func sessionIDFromFilename(_ path: URL) -> String {
    let name = path.lastPathComponent
    guard name.hasPrefix("rollout-"), name.hasSuffix(".jsonl") else { return path.deletingPathExtension().lastPathComponent }
    let stem = String(name.dropLast(6))
    let parts = stem.split(separator: "-", maxSplits: 3).map(String.init)
    return parts.count == 4 ? parts[3] : stem
}

private func providerHeaderName(_ line: String) -> String? {
    guard line.hasPrefix("[model_providers."), line.hasSuffix("]") else { return nil }
    var name = String(line.dropFirst("[model_providers.".count).dropLast())
    name = name.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    return name
}

private func tomlValue(_ line: String) -> String {
    guard let idx = line.firstIndex(of: "=") else { return "" }
    var value = String(line[line.index(after: idx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
    if value.hasPrefix("\"") && value.hasSuffix("\"") && value.count >= 2 {
        value.removeFirst()
        value.removeLast()
    }
    return value
}

private func quoteTOMLString(_ value: String) -> String {
    let escaped = value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    return "\"\(escaped)\""
}

private func shellQuote(_ value: String) -> String {
    if value.range(of: #"^[A-Za-z0-9_@%+=:,./-]+$"#, options: .regularExpression) != nil {
        return value
    }
    return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

private func replaceFirstModelProvider(in text: String, with provider: String) -> String {
    guard let range = text.range(of: #"(?m)^model_provider\s*=\s*\"[^\"]+\""#, options: .regularExpression) else { return text }
    return text.replacingCharacters(in: range, with: "model_provider = \(quoteTOMLString(provider))")
}

private func compactTime(_ value: String) -> String {
    guard !value.isEmpty else { return "-" }
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    var date = formatter.date(from: value)
    if date == nil {
        let fallback = ISO8601DateFormatter()
        fallback.formatOptions = [.withInternetDateTime]
        date = fallback.date(from: value)
    }
    guard let date else { return String(value.prefix(19)) }
    let output = DateFormatter()
    output.dateFormat = "yyyy-MM-dd HH:mm"
    return output.string(from: date)
}

private func oneLine(_ text: String, limit: Int) -> String {
    let compact = text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    if compact.count <= limit { return compact }
    return String(compact.prefix(max(0, limit - 1))).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
}

private func backupTimestamp() -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyyMMdd-HHmmss"
    return formatter.string(from: Date())
}

private func limitOutput(_ text: String) -> String {
    let maxCharacters = 60_000
    if text.count <= maxCharacters {
        return text
    }
    let suffix = text.suffix(maxCharacters)
    return """
    [输出较长，已保留最后 \(maxCharacters) 字符以避免界面卡顿]

    \(suffix)
    """
}
