import AppKit
import Foundation
import Observation
import SwiftUI

// MARK: - Navigation

enum AppSection: String, CaseIterable, Identifiable, Sendable {
    case task, dashboard, learning, code, model

    var id: String { rawValue }

    var title: String {
        switch self {
        case .task: "New task"
        case .dashboard: "Dashboard"
        case .learning: "Learning"
        case .code: "Code"
        case .model: "3D"
        }
    }

    var icon: String {
        switch self {
        case .task: "square.and.pencil"
        case .dashboard: "square.grid.2x2"
        case .learning: "brain.head.profile"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .model: "cube"
        }
    }

    var shortcut: String { String((Self.allCases.firstIndex(of: self) ?? 0) + 1) }
}

enum SettingsGroup: String, CaseIterable, Identifiable, Sendable {
    case basics, capabilities, data

    var id: String { rawValue }

    var title: String {
        switch self {
        case .basics: "Basics"
        case .capabilities: "Agent capabilities"
        case .data: "Data and statistics"
        }
    }
}

enum SettingsPage: String, CaseIterable, Identifiable, Sendable {
    case general, appearance, model, shortcuts
    case memory, body, subagents, plugins, mcp, skills, commands, hooks
    case usage, archive

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .model: "Model settings"
        case .shortcuts: "Keyboard shortcuts"
        case .memory: "Memory & Persona"
        case .body: "Body"
        case .subagents: "Subagents"
        case .plugins: "Plugins"
        case .mcp: "MCP servers"
        case .skills: "Skills"
        case .commands: "Commands"
        case .hooks: "Hooks"
        case .usage: "Usage stats"
        case .archive: "Archive management"
        }
    }

    var icon: String {
        switch self {
        case .general: "slider.horizontal.3"
        case .appearance: "circle.lefthalf.filled"
        case .model: "cpu"
        case .shortcuts: "keyboard"
        case .memory: "brain.head.profile"
        case .body: "cpu"
        case .subagents: "person.2"
        case .plugins: "puzzlepiece.extension"
        case .mcp: "server.rack"
        case .skills: "book.closed"
        case .commands: "terminal"
        case .hooks: "arrow.triangle.branch"
        case .usage: "chart.bar"
        case .archive: "archivebox"
        }
    }

    var group: SettingsGroup {
        switch self {
        case .general, .appearance, .model, .shortcuts: .basics
        case .memory, .body, .subagents, .plugins, .mcp, .skills, .commands, .hooks: .capabilities
        case .usage, .archive: .data
        }
    }
}

enum RuntimeMode: String, Sendable {
    case probing, live, demo

    var isLive: Bool { self == .live }
}

enum ThemeMode: String, CaseIterable, Identifiable, Sendable {
    case light, dark
    var id: String { rawValue }
    var label: String { self == .light ? "Light" : "Dark" }
    var icon: String { self == .light ? "sun.max" : "moon" }
}

// MARK: - Chat model

enum ChatRole: Sendable { case user, assistant }

struct ChatMessage: Identifiable, Sendable {
    var id = UUID()
    var role: ChatRole
    var text: String
    var date = Date()
    var activities: [ToolActivity] = []
    var blocked: BlockInfo?
    var artifacts: [ArtifactItem] = []
    /// What the runtime is doing right now; empty when idle.
    var phase = ""
    /// The current step's thinking, live from the runtime; cleared when it settles.
    var thinking = ""
    var thinkingSeconds: Double = 0
    var thinkingActive = false
    /// The real steps this turn took, oldest first.
    var steps: [TurnStep] = []
    var attachments: [Attachment] = []
    var isStreaming = false
    var interrupted = false
}

struct TurnStep: Identifiable, Sendable {
    var id = UUID()
    var title: String
    var detail = ""
    /// The model's thinking for this step, once the step closed.
    var thinking = ""
    var thoughtSeconds: Double = 0
    var date = Date()
}

/// One line per backend status event, in the order the runtime does the work.
enum TurnPhase {
    static func text(_ payload: [String: Any]) -> String {
        let meta = payload["metadata"] as? [String: Any] ?? [:]
        switch payload["status"] as? String ?? "" {
        case "recall":
            let memories = meta["memories"] as? Int ?? 0
            let turns = meta["history"] as? Int ?? 0
            return memories > 0
                ? "Recalled \(memories) memories · \(turns) turns"
                : "No memories yet · \(turns) turns"
        case "model":
            let model = meta["model"] as? String ?? "the model"
            let step = meta["step"] as? Int ?? 1
            return step <= 1 ? "Asking \(model)" : "Reading the tool result"
        case "extract":
            return "Saving \(meta["messages"] as? Int ?? 0) messages to memory"
        case "learn":
            let stage = meta["stage"] as? String
            let target = meta["target"] as? String ?? "engine"
            return stage.map { "Learning \(target) · \($0)" } ?? "Learning · \(target)"
        default:
            return payload["status"] as? String ?? "working"
        }
    }
}

// MARK: - Learning progress

enum LearningStage: String, CaseIterable, Identifiable, Hashable, Sendable {
    case propose, validate, evaluate, commit

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// Live state for the dock learning indicator. Driven by the runtime's
/// `status: learn` events; no invented stages.
struct LearningActivity: Equatable, Sendable {
    var target: String
    var stage: LearningStage?
    var step: Int
    var total: Int
    var active: Bool
    var completed: Set<LearningStage>

    /// Current stage position as a percentage: each started stage counts.
    var percent: Int {
        let done = completed.count
        let current = stage == nil ? 0 : 1
        let reached = min(done + current, LearningStage.allCases.count)
        return Int((Double(reached) / Double(LearningStage.allCases.count) * 100).rounded())
    }
}

struct ChatSession: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var date: Date
    var messageCount: Int = 0
    var pinned: Bool = false
    var archived: Bool = false
}

struct ToolActivity: Identifiable, Sendable {
    var id = UUID()
    var name: String
    var summary: String
    var status: ToolStatus = .running
    var result: String = ""
    var startedAt = Date()
    var duration: TimeInterval = 0
}

enum ToolStatus: Sendable {
    case running, ok, failed, blocked

    var color: String {
        switch self {
        case .running: "cyan"
        case .ok: "green"
        case .failed: "red"
        case .blocked: "magenta"
        }
    }
}

enum BlockKind: Sendable {
    case publicAction, secret, hook, hardware
}

struct BlockInfo: Sendable {
    var kind: BlockKind
    var command: String
    var reason: String
    var recoverable: Bool
}

struct ArtifactItem: Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var kind: String
    var language: String
    var preview: String
    var detail: String
}

struct Attachment: Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var kind: AttachmentKind
    var path: String
}

enum AttachmentKind: Sendable {
    case file, image, device, workflow

    var icon: String {
        switch self {
        case .file: "doc"
        case .image: "photo"
        case .device: "cpu"
        case .workflow: "arrow.triangle.branch"
        }
    }
}

// MARK: - Body

struct DeviceMetric: Identifiable, Hashable, Sendable {
    var id = UUID()
    var label: String
    var value: String
    var icon: String
}

struct ESP32DeviceNode: Identifiable, Sendable {
    var id: String
    var name: String
    var kind: String
    var risk: String
    var online: Bool
    var address: String
    var metrics: [DeviceMetric]
    var sparkline: [Double]
    var framePreview: String?
    /// `false` until a probe has answered: an unchecked node is not "offline".
    var checked: Bool = true
    var telemetry: String = ""
    var error: String?
    /// "registry" (added in the app), "env" (deployment config) or "demo".
    var source: String = "demo"
    var removable: Bool = false
}

// MARK: - Learning

struct LessonItem: Identifiable, Sendable {
    var id = UUID()
    var cue: String
    var action: String
    var evidence: String
    var score: Double
    var target: String
    var date: Date
}

// MARK: - Workflows

struct WorkflowStep: Identifiable, Sendable {
    var id = UUID()
    var title: String
    var kind: String
    var detail: String
    var icon: String
}

struct AIWorkflow: Identifiable, Sendable {
    var id = UUID()
    var name: String
    var summary: String
    var mode: String
    var steps: [WorkflowStep]
}

// MARK: - Tools

struct MCPServerItem: Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var transport: String
    var command: String
    var url: String
    var enabled: Bool
    var tools: Int
}

struct ToolItem: Identifiable, Hashable, Sendable {
    var id: String { name }
    var name: String
    var description: String
    var source: String = "builtin"
    var enabled: Bool = true
}

struct SkillItem: Identifiable, Hashable, Sendable {
    var id: String { name }
    var name: String
    var description: String
    var scope: String
    var enabled: Bool = true
}

// MARK: - Memory & persona

struct MemoryPattern: Identifiable, Sendable {
    var id: Int
    var pattern: String
    var tools: [String]
    var occurrences: Int
    var status: String
    var date: Date
}

/// The live LLM provider. The key is never returned by the API — only whether one is set.
struct LLMSettings: Sendable {
    var provider: String = "openai"
    var baseURL: String = ""
    var model: String = ""
    var keySet: Bool = false

    static let empty = LLMSettings()
}

struct OceanVector: Hashable, Sendable {
    var openness: Int
    var conscientiousness: Int
    var extraversion: Int
    var agreeableness: Int
    var neuroticism: Int

    var temperature: Double {
        0.2 + 0.7 * Double(openness) / 100
    }

    var values: [Double] {
        [
            Double(openness), Double(conscientiousness), Double(extraversion),
            Double(agreeableness), Double(neuroticism)
        ]
    }
}

struct OceanProfile: Identifiable, Hashable, Sendable {
    var id: String { name }
    var name: String
    var ocean: OceanVector
}

// MARK: - Code

struct DiffLine: Identifiable, Sendable {
    var id = UUID()
    var kind: DiffKind
    var text: String
}

enum DiffKind: Sendable { case context, addition, removal, header }

struct DiffFile: Identifiable, Sendable {
    var id: String { path }
    var path: String
    var additions: Int
    var deletions: Int
    var lines: [DiffLine]
}

struct WorkspaceFile: Identifiable, Sendable {
    var id: String { path }
    var path: String
    var name: String
    var isDirectory: Bool
    var children: [WorkspaceFile] = []
}

/// One text prompt at a time in the Code tab.
enum CodePromptKind: String, Sendable {
    case newFile, newFolder, rename
}

/// An in-app file clipboard: cut moves, copy duplicates, paste lands in
/// `codeFolder`.
struct FileClipboard: Sendable {
    var path: String
    var cut: Bool
}

struct CodeMessage: Identifiable, Sendable {
    enum Role: Sendable { case user, assistant }
    var id = UUID()
    var role: Role
    var text: String
}

// MARK: - Runtime telemetry

/// The live log's filter groups. The label is the row's category tag.
enum LogCategory: String, CaseIterable, Identifiable, Sendable {
    case tools, runtime, errors, body, learning, system

    var id: String { rawValue }

    var label: String {
        switch self {
        case .tools: "Tools"
        case .runtime: "Runtime"
        case .errors: "Errors"
        case .body: "Body"
        case .learning: "Learning"
        case .system: "Logs"
        }
    }
}

/// The live log's two scopes: the chat you are in, or events with no chat.
enum LogScope: Hashable {
    case chat, app
}

/// One row in the live log. `subject` is what makes two consecutive rows "the
/// same thing" when the panel folds them; `serverId` dedupes replayed history.
struct RunEvent: Identifiable, Sendable {
    var id = UUID()
    var type: String
    var message: String
    var category: LogCategory = .runtime
    var subject = ""
    var sessionId: String?
    var serverId: String?
    var date = Date()
}

struct UsageInfo: Sendable {
    var prompt = 0
    var completion = 0
    var total = 0
    var calls = 0
    var cost = 0.0

    static let zero = UsageInfo()
}

/// One pending `question` tool call, waiting for an answer.
struct RuntimeQuestion: Identifiable, Sendable {
    struct Option: Identifiable, Sendable {
        var id: String { label }
        let label: String
        let description: String
    }

    let id: String
    let header: String
    let question: String
    let options: [Option]
    let multiple: Bool
}

/// What `/api/browser/status` reports for the viewer window.
struct BrowserStatus: Sendable {
    var available = false
    var open = false
    var url = ""
    var title = ""
    var width = 1200
    var height = 780
    var lastAction = ""
}

// MARK: - Palette

enum PaletteFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case sessions = "Sessions"
    case devices = "Devices"
    case lessons = "Lessons"
    case code = "Code"

    var id: String { rawValue }
}

enum PaletteKind: Sendable {
    case tab, session, tool, skill, lesson, device, file
}

struct PaletteItem: Identifiable, Sendable {
    var id: String
    var title: String
    var subtitle: String
    var icon: String
    var kind: PaletteKind
    var target: String
}

// MARK: - Rail panes

/// Selections shared by the context sidebar's rail and each tab's detail.
enum LearningPane: Hashable, Sendable {
    case chats
    case data
    case reflections
    case lesson(UUID)
}

enum MemoryPane: Hashable, Sendable {
    case profile
    case pattern(Int)
}

// MARK: - App state

@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    // shell
    var tab: AppSection = .task {
        didSet { pushHistory(tab) }
    }
    var sidebarVisible = true
    var themeMode: ThemeMode = .dark
    var paletteOpen = false
    var logsOpen = false
    var settingsOpen = false
    var settingsPage: SettingsPage = .general
    var mcpAddOpen = false
    var limbRegisterOpen = false
    var selectedArtifact: ArtifactItem?
    /// Set by a `question.request` event; the sheet answers it out of band.
    var pendingQuestion: RuntimeQuestion?
    /// The in-app viewer for the Playwright browser.
    @ObservationIgnored
    let browserWindow = BrowserWindowController()

    func openBrowserWindow() {
        browserWindow.show(app: self)
    }

    // runtime
    var runtime: RuntimeMode = .probing
    var endpoint = "127.0.0.1:8000"
    var workspacePath = UserDefaults.standard.string(forKey: "april.workspacePath") ?? "" {
        didSet { UserDefaults.standard.set(workspacePath, forKey: "april.workspacePath") }
    }
    /// Newest first, capped at five. Disconnect leaves the entry here for a
    /// one-click remount.
    var recentWorkspaces = UserDefaults.standard.stringArray(forKey: "april.workspaceRecents") ?? [] {
        didSet { UserDefaults.standard.set(recentWorkspaces, forKey: "april.workspaceRecents") }
    }
    /// The mounted folder's display name; empty when nothing is mounted.
    var workspaceLabel: String {
        workspacePath.isEmpty ? "" : (workspacePath as NSString).lastPathComponent
    }
    /// A failed mount has to be visible here: `lastError` is write-only in this
    /// client, so it would swallow a folder that moved.
    var workspaceNotice: String?
    var sessionID = "default"
    /// `default` sends no reasoning field; everything else is a level the
    /// configured model actually advertises (`/api/intelligence`).
    var thinkLevel = UserDefaults.standard.string(forKey: "april.thinkLevel") ?? "default" {
        didSet { UserDefaults.standard.set(thinkLevel, forKey: "april.thinkLevel") }
    }
    var intelligenceModes: [String] = ["default", "low", "medium", "high"]
    var thinkEnabled: Bool { thinkLevel != "default" }

    /// Keep the stored level only if this model offers it; otherwise Default.
    func applyIntelligence(_ modes: [String]) {
        let list = modes.isEmpty ? ["default"] : modes
        intelligenceModes = list
        if !list.contains(thinkLevel) { thinkLevel = "default" }
    }

    /// What `/api/chat` sends: `null` = provider default, bool for on/off
    /// models, a level string for models that enumerate efforts.
    var thinkPayload: Any {
        switch thinkLevel {
        case "default": return NSNull()
        case "off": return false
        case "on": return true
        default: return thinkLevel
        }
    }

    var passiveLearning = UserDefaults.standard.bool(forKey: "april.passiveLearning") {
        didSet { UserDefaults.standard.set(passiveLearning, forKey: "april.passiveLearning") }
    }
    var lastError: String?
    var usage = UsageInfo.zero

    // conversation
    var sessions: [ChatSession] = []

    /// Only sessions with at least one stored turn belong in history; a new
    /// window is just an active id until its first message is sent.
    var savedSessions: [ChatSession] {
        sessions.filter { $0.messageCount > 0 }
    }

    var activeSessionID: String?
    var messages: [ChatMessage] = []
    var draft = ""
    var attachments: [Attachment] = []
    var isStreaming = false
    var queuedPrompt: String?
    var pinned: Set<String> = []
    var unread: Set<String> = []
    var archived: Set<String> = []

    // rail selections: each section's rail and detail share these
    var bodyPane: String?
    var learningPane: LearningPane? = .chats
    var learningActivity: LearningActivity?
    var memoryPane: MemoryPane? = .profile
    var codePane = ""
    /// Folder that New File / Paste target; nil falls back to the open file's
    /// parent (or the workspace root).
    var codeFolder: String?
    /// Unsaved editor text per path. Keeping drafts per file means switching
    /// files never loses edits and never needs a blocking "discard?" prompt.
    var codeDrafts: [String: String] = [:]
    var codeDirty: Set<String> = []
    var codeSelection = NSRange(location: 0, length: 0)
    /// Editor text size; ⌘= / ⌘- in the Code menu reach 200% (14 → 28).
    var codeFontSize = UserDefaults.standard.double(forKey: "april.codeFontSize") > 0
        ? UserDefaults.standard.double(forKey: "april.codeFontSize")
        : 14
    var fileClipboard: FileClipboard?
    /// Last save/file-operation result; shown in the Code status bar and announced.
    var codeNotice: String?
    /// One text prompt at a time: new file, new folder, or rename.
    var codePrompt: CodePromptKind?
    var codePromptTarget = ""
    var codePromptText = ""
    var codeDeleteTarget: String?
    // AI assistant drawer
    var codeAssistantOpen = false
    var codeAssistant: [CodeMessage] = []
    var codeAssistantBusy = false
    var codeAssistantError: String?

    // data
    var devices: [ESP32DeviceNode] = []
    /// True when the runtime mounts the file-backed limb registry (add/remove).
    var limbsWired = false
    /// USB ttys the backend detected (`/dev/cu.usbmodem*` and friends).
    var serialPorts: [String] = []
    var deviceEvents: [RunEvent] = []
    /// Every runtime event, oldest first; the live-log sidebar renders this.
    /// The bus, bucketed by the chat that emitted it. Events with no chat
    /// (startup, reflection/workflow intake, dashboard reads) live in `appLogs`.
    var logsBySession: [String: [RunEvent]] = [:]
    var appLogs: [RunEvent] = []

    /// The open chat's log. The panel's App view reads `appLogs` directly.
    var logs: [RunEvent] { logsBySession[sessionID] ?? [] }
    var lessons: [LessonItem] = []
    var workflows: [AIWorkflow] = []
    var patterns: [MemoryPattern] = []
    var llm = LLMSettings.empty
    var learnTargets: [String] = []
    var mcpServers: [MCPServerItem] = []
    var tools: [ToolItem] = []
    var skills: [SkillItem] = []
    var ocean = MockData.aprilOcean
    var profiles: [OceanProfile] = MockData.profiles
    var files: [WorkspaceFile] = []
    var diffs: [DiffFile] = MockData.diffs
    var codeComments: [String: [String]] = [:]

    // internal
    let client = AprilRuntimeClient()
    private var demoTranscripts: [String: [ChatMessage]] = [:]
    private var streamTask: Task<Void, Never>?
    private var hasBooted = false
    private var history: [AppSection] = [.task]
    private var historyIndex = 0
    private var pushingHistory = false
    /// Titles renamed locally; the runtime has no rename route, so these live in
    /// UserDefaults and are re-applied whenever the session list is reloaded.
    private var titleOverrides: [String: String] = [:]

    private init() {
        themeMode = ThemeMode(
            rawValue: UserDefaults.standard.string(forKey: "april.theme") ?? ""
        ) ?? .dark
        pinned = Self.loadSet("april.pinned")
        unread = Self.loadSet("april.unread")
        archived = Self.loadSet("april.archived")
        titleOverrides = UserDefaults.standard.dictionary(forKey: "april.titles") as? [String: String] ?? [:]
        // The old key held only a folder name, which cannot resolve to a path —
        // it made a workspace look mounted before one was ever picked.
        UserDefaults.standard.removeObject(forKey: "april.workspace")
        applyTheme()
    }

    // MARK: Boot

    func boot() async {
        guard !hasBooted else { return }
        hasBooted = true
        if await client.probe() {
            runtime = .live
            await loadLive(restoreTranscript: false)
            await newSession()
        } else {
            runtime = .demo
            loadDemo()
            await newSession()
        }
        reloadWorkspace()
    }

    func reconnect() async {
        runtime = .probing
        client.stopEventStream()
        if await client.probe() {
            runtime = .live
            await loadLive()
        } else {
            runtime = .demo
            loadDemo()
            lastError = "No runtime on \(endpoint). Showing demo data; start the API with the command in Settings."
        }
        reloadWorkspace()
    }

    func saveLLM(provider: String, baseURL: String, model: String, apiKey: String) async -> String? {
        guard runtime.isLive else { return "Start the Python runtime first." }
        do {
            llm = try await client.updateLLMSettings(
                provider: provider, baseURL: baseURL, model: model, apiKey: apiKey
            )
            // A model swap swaps its levels too; never hold up the sheet on it.
            Task {
                if let modes = try? await client.fetchIntelligence() { applyIntelligence(modes) }
            }
            return nil
        } catch {
            return "Could not save the provider. Check the base URL and API key, then try again. (\(error.localizedDescription))"
        }
    }

    private func loadLive(restoreTranscript: Bool = true) async {
        lastError = nil
        pendingQuestion = nil
        devices = []
        deviceEvents = []
        logsBySession = [:]
        appLogs = []
        lessons = []
        workflows = []
        files = []
        diffs = []
        learnTargets = []
        // Attach before the fetch chain: one failing side route must not leave
        // the live log dead for the rest of the session.
        client.startEventStream { [weak self] message in
            self?.handleRuntimeEvent(message)
        }
        do {
            sessions = try await client.fetchSessions().map { row in
                ChatSession(
                    id: row.id,
                    title: row.title ?? "Session \(row.id.prefix(8))",
                    date: row.date,
                    messageCount: row.messageCount,
                    pinned: row.pinned,
                    archived: row.archived
                )
            }
            if restoreTranscript {
                let current = try await client.fetchCurrentSession()
                sessionID = current.id
                activeSessionID = current.id
                messages = current.messages
            } else {
                // Launch opens a new task; the transcript is not restored.
                sessionID = "default"
                activeSessionID = nil
                messages = []
            }
            usage = try await client.fetchUsage()
            tools = try await client.fetchTools()
            skills = try await client.fetchSkills().skills
            let mcp = try await client.fetchMCP()
            mcpServers = mcp
            patterns = try await client.fetchPatterns()
            llm = (try? await client.fetchLLMSettings()) ?? .empty
            if let learning = try? await client.fetchLearningSettings() {
                passiveLearning = learning.passiveLearning
            }
            // The event stream does not replay history, so a question that
            // arrived before this launch is recovered here.
            if let pending = try? await client.fetchQuestion() {
                pendingQuestion = pending
            }
        } catch {
            lastError = "Runtime connected, but a route failed: \(error.localizedDescription)"
        }
        await seedLog(sessionID: sessionID)
        await refreshLimbs()
        // Provider metadata, not the boot path: a dead or slow endpoint costs
        // the first paint nothing.
        Task {
            if let modes = try? await client.fetchIntelligence() {
                applyIntelligence(modes)
            }
        }
    }

    /// Send the sheet's answer to the waiting tool call.
    func answerQuestion(_ answer: String) {
        guard let question = pendingQuestion else { return }
        pendingQuestion = nil
        Task {
            do {
                try await client.answerQuestion(id: question.id, answer: answer)
            } catch {
                lastError = error.localizedDescription
            }
        }
    }

    /// Fills one chat's log from the runtime's replay ring. Called when a chat
    /// opens or is restored; events the live stream already delivered are
    /// deduped by server id.
    private func seedLog(sessionID: String) async {
        guard !sessionID.isEmpty, sessionID != "default" else { return }
        guard let history = try? await client.fetchEventHistory(
            limit: 200,
            sessionID: sessionID
        ) else { return }
        let existing = logsBySession[sessionID] ?? []
        let known = Set(existing.compactMap(\.serverId))
        let older = history.compactMap { row in
            Self.logEntry(
                type: row.type,
                payload: row.payload,
                serverId: row.id,
                sessionId: row.sessionId,
                date: row.date
            )
        }.filter { entry in
            guard let id = entry.serverId else { return false }
            return !known.contains(id)
        }
        guard !older.isEmpty else { return }
        var rows = older + existing
        if rows.count > 200 { rows.removeFirst(rows.count - 200) }
        logsBySession[sessionID] = rows
    }

    private func loadDemo() {
        sessions = MockData.sessions.map { session in
            var copy = session
            copy.pinned = pinned.contains(session.id)
            copy.archived = archived.contains(session.id)
            if let renamed = titleOverrides[session.id] { copy.title = renamed }
            return copy
        }
        demoTranscripts = MockData.transcripts
        activeSessionID = sessions.first?.id
        messages = demoTranscripts[activeSessionID ?? ""] ?? []
        sessionID = activeSessionID ?? "demo"
        devices = MockData.devices
        deviceEvents = MockData.deviceEvents
        logsBySession = [:]
        appLogs = MockData.deviceEvents
        lessons = MockData.lessons
        workflows = MockData.workflows
        patterns = MockData.patterns
        mcpServers = MockData.mcpServers
        tools = []
        skills = MockData.skills
        ocean = MockData.aprilOcean
        files = []
        diffs = []
        learnTargets = ["memory", "device"]
        usage = UsageInfo(prompt: 18420, completion: 6210, total: 24630, calls: 14, cost: 0.0)
    }

    // MARK: Body (limb registry)

    func refreshLimbs() async {
        guard runtime.isLive else { return }
        do {
            let envelope = try await client.fetchLimbs()
            limbsWired = envelope.registry
            serialPorts = envelope.ports ?? []
            devices = envelope.devices.map { Self.node($0) }
        } catch {
            limbsWired = false
            lastError = "Could not read the body: \(error.localizedDescription)"
        }
    }

    /// Re-read the runtime's tool catalog; the list is server-owned.
    func refreshTools() async {
        guard runtime.isLive else { return }
        if let list = try? await client.fetchTools() {
            tools = list
        }
    }

    func probeLimb(id: String) async {
        guard runtime.isLive else { return }
        do {
            let probe = try await client.probeLimb(id: id)
            update(id: id) { node in
                node.checked = true
                node.online = probe.ok
                node.error = probe.ok ? nil : (probe.error.isEmpty ? "unreachable" : probe.error)
                node.telemetry = Self.prettyJSON(probe.summary)
                node.metrics = Self.parseMetrics(probe.summary)
            }
        } catch {
            update(id: id) { node in
                node.checked = true
                node.online = false
                node.error = error.localizedDescription
            }
        }
    }

    func probeAllLimbs() async {
        for node in devices {
            await probeLimb(id: node.id)
        }
    }

    func registerLimb(name: String, transport: String, address: String) async -> String? {
        guard runtime.isLive else { return "Start the Python runtime to register a limb." }
        do {
            _ = try await client.createLimb(name: name, transport: transport, address: address)
            await refreshLimbs()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func removeLimb(id: String) async -> String? {
        guard runtime.isLive else { return "Start the Python runtime to remove a limb." }
        do {
            try await client.deleteLimb(id: id)
            await refreshLimbs()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private func update(id: String, _ body: (inout ESP32DeviceNode) -> Void) {
        guard let index = devices.firstIndex(where: { $0.id == id }) else { return }
        body(&devices[index])
    }

    private static func node(_ record: LimbRecord) -> ESP32DeviceNode {
        ESP32DeviceNode(
            id: record.id,
            name: record.name,
            kind: record.kind,
            risk: record.risk,
            online: false,
            address: record.address,
            metrics: [],
            sparkline: [],
            framePreview: nil,
            checked: false,
            source: record.source,
            removable: record.removable
        )
    }

    private static func parseMetrics(_ summary: String) -> [DeviceMetric] {
        guard
            let data = summary.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [] }
        var out: [DeviceMetric] = []
        if let pins = object["pins"] as? [Any] {
            out.append(DeviceMetric(label: "pins", value: "\(pins.count)", icon: "cpu"))
        }
        if let heap = object["heap"] as? Int {
            out.append(DeviceMetric(label: "heap", value: "\(heap / 1024)k", icon: "memorychip"))
        }
        if let rssi = object["rssi"] as? Int {
            out.append(DeviceMetric(label: "rssi", value: "\(rssi) dBm", icon: "wifi"))
        } else if let uptime = object["uptime_ms"] as? Int {
            out.append(DeviceMetric(label: "uptime", value: "\(uptime / 1000)s", icon: "clock"))
        }
        return Array(out.prefix(3))
    }

    private static func prettyJSON(_ summary: String) -> String {
        guard
            !summary.isEmpty,
            let data = summary.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data),
            let pretty = try? JSONSerialization.data(
                withJSONObject: object, options: [.prettyPrinted, .sortedKeys]
            ),
            let text = String(data: pretty, encoding: .utf8)
        else { return summary }
        return text
    }

    // MARK: Sessions

    func newSession() async {
        defer { select(.task) }
        settingsOpen = false
        if runtime.isLive {
            do {
                let id = try await client.newSession()
                sessionID = id
                activeSessionID = id
                messages = []
                sessions = try await client.fetchSessions().map {
                    ChatSession(id: $0.id, title: $0.title ?? "Session \($0.id.prefix(8))", date: $0.date, messageCount: $0.messageCount, pinned: $0.pinned, archived: $0.archived)
                }
            } catch {
                lastError = "Could not start a new task: \(error.localizedDescription)"
            }
            return
        }
        let id = "local-\(UUID().uuidString.prefix(6))"
        demoTranscripts[id] = []
        activeSessionID = id
        sessionID = id
        messages = []
        // No history row until the first message; `submit` inserts it.
    }

    /// Sidebar/menu New task: no-op on an already-empty task, and never clears
    /// a turn that is still streaming.
    func newTask() async {
        guard !isStreaming else { return }
        if tab == .task, messages.isEmpty {
            settingsOpen = false
            return
        }
        await newSession()
    }

    func restoreSession(_ session: ChatSession) async {
        if activeSessionID == session.id {
            select(.task)
            return
        }
        unread.remove(session.id)
        Self.saveSet(unread, "april.unread")
        if runtime.isLive {
            do {
                try await client.restore(id: session.id)
                let current = try await client.fetchSession(id: session.id)
                sessionID = session.id
                activeSessionID = session.id
                messages = current.messages
                await seedLog(sessionID: session.id)
                usage = try await client.fetchUsage()
                select(.task)
            } catch {
                lastError = "Could not restore \(session.id): \(error.localizedDescription)"
            }
            return
        }
        if let active = activeSessionID {
            demoTranscripts[active] = messages
        }
        activeSessionID = session.id
        sessionID = session.id
        messages = demoTranscripts[session.id] ?? []
        select(.task)
    }

    /// Live mode writes through to the runtime; demo mode keeps its local view.
    private func persist(
        _ session: ChatSession,
        title: String? = nil,
        pinned: Bool? = nil,
        archived: Bool? = nil
    ) async -> Bool {
        guard runtime.isLive else { return true }
        do {
            try await client.updateSession(id: session.id, title: title, pinned: pinned, archived: archived)
            return true
        } catch {
            lastError = "Could not update \(session.id): \(error.localizedDescription)"
            return false
        }
    }

    func togglePin(_ session: ChatSession) async {
        let next = !session.pinned
        guard await persist(session, pinned: next) else { return }
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index].pinned = next
        }
        if !runtime.isLive {
            if next { pinned.insert(session.id) } else { pinned.remove(session.id) }
            Self.saveSet(pinned, "april.pinned")
        }
    }

    func markUnread(_ session: ChatSession) {
        unread.insert(session.id)
        Self.saveSet(unread, "april.unread")
    }

    func rename(_ session: ChatSession, to title: String) async {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, await persist(session, title: trimmed) else { return }
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index].title = trimmed
        }
        if !runtime.isLive {
            titleOverrides[session.id] = trimmed
            UserDefaults.standard.set(titleOverrides, forKey: "april.titles")
        }
    }

    func setArchived(_ session: ChatSession, _ value: Bool) async {
        guard await persist(session, archived: value) else { return }
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index].archived = value
        }
        if !runtime.isLive {
            if value { archived.insert(session.id) } else { archived.remove(session.id) }
            Self.saveSet(archived, "april.archived")
        }
    }

    /// Deletes the session and its transcript. Structured memories survive.
    func deleteSession(_ session: ChatSession) async {
        if runtime.isLive {
            do {
                try await client.deleteSession(id: session.id)
            } catch {
                lastError = "Could not delete \(session.id): \(error.localizedDescription)"
                return
            }
        }
        sessions.removeAll { $0.id == session.id }
        demoTranscripts[session.id] = nil
        logsBySession[session.id] = nil
        pinned.remove(session.id)
        unread.remove(session.id)
        archived.remove(session.id)
        titleOverrides[session.id] = nil
        Self.saveSet(pinned, "april.pinned")
        Self.saveSet(unread, "april.unread")
        Self.saveSet(archived, "april.archived")
        UserDefaults.standard.set(titleOverrides, forKey: "april.titles")
        if activeSessionID == session.id {
            activeSessionID = nil
            sessionID = "default"
            messages = []
        }
    }

    // MARK: Learning intake

    /// Starts the engine-path animation before the first SSE event arrives.
    func beginLearning(_ target: String) {
        learningActivity = LearningActivity(
            target: target,
            stage: nil,
            step: 0,
            total: 1,
            active: true,
            completed: []
        )
    }

    /// Clears a judging-only activity when the request ends without an engine
    /// pass (rejected, unavailable, or an error). A started engine keeps its
    /// state until its own `done` event.
    func endLearningRequest() {
        guard let activity = learningActivity, activity.active, activity.stage == nil else { return }
        learningActivity = nil
    }

    private func noteLearning(_ metadata: [String: Any]) {
        let target = metadata["target"] as? String ?? learningActivity?.target ?? "engine"
        let stageRaw = metadata["stage"] as? String
        let index = metadata["index"] as? Int ?? 0
        let total = max(metadata["k"] as? Int ?? 1, 1)

        var activity = learningActivity ?? LearningActivity(
            target: target,
            stage: nil,
            step: 0,
            total: total,
            active: true,
            completed: []
        )
        if activity.target != target {
            activity.completed = []
            activity.stage = nil
            activity.step = 0
        }
        activity.target = target
        activity.total = total

        switch stageRaw {
        case "propose":
            activity.completed = []
            activity.stage = .propose
            activity.step = index
            activity.active = true
        case "validate":
            activity.completed.insert(.propose)
            activity.stage = .validate
            activity.active = true
        case "evaluate":
            activity.completed.insert(.validate)
            activity.stage = .evaluate
            activity.active = true
        case "commit":
            activity.completed.insert(.evaluate)
            activity.stage = .commit
            activity.active = true
        case "done":
            activity.completed = Set(LearningStage.allCases)
            activity.stage = nil
            activity.active = false
        default:
            activity.completed = []
            activity.stage = nil
            activity.step = 0
            activity.active = true
        }
        learningActivity = activity
    }

    /// Channel 1: send a selected chat to the learning engine through the judge gate.
    /// Returns the verdict line, or nil when the runtime is not live or the call failed.
    @discardableResult
    func sendToLearning(_ session: ChatSession) async -> String? {
        guard runtime.isLive else {
            lastError = "Learning intake needs the live runtime."
            return nil
        }
        beginLearning("Judging evidence")
        defer { endLearningRequest() }
        do {
            let decision = try await client.sendToLearning(sessionID: session.id)
            let note = decision.admitted
                ? "learning: admitted “\(session.title)” → targets: \(decision.lessons.joined(separator: ", "))"
                : "learning: rejected “\(session.title)” — \(decision.reason)"
            appendLog([
                RunEvent(
                    type: "intake",
                    message: note,
                    category: .learning,
                    sessionId: session.id
                )
            ])
            return note
        } catch {
            lastError = "Could not send \(session.id) to learning: \(error.localizedDescription)"
            return nil
        }
    }

    /// Channel 2: data in any format → model-authors a workflow → engine pass.
    /// Returns nil on success or the rejection/error reason.
    func learnWorkflow(from data: String, title: String) async -> String? {
        guard runtime.isLive else { return "Learning intake needs the live runtime." }
        beginLearning("Authoring workflow")
        defer { endLearningRequest() }
        do {
            let result = try await client.learnFromData(data: data, title: title)
            appendLog([
                RunEvent(
                    type: "intake",
                    message: result.admitted
                        ? "learning: workflow authored → \(result.path)"
                        : "learning: rejected — \(result.reason)",
                    category: .learning
                )
            ])
            return result.admitted ? nil : result.reason
        } catch {
            return error.localizedDescription
        }
    }

    /// Channel 3: captured thinking traces → judge → learn targets.
    /// Returns a short status line for the Learning tab.
    func learnFromReflections() async -> String? {
        guard runtime.isLive else { return "Learning intake needs the live runtime." }
        beginLearning("Judging reflections")
        defer { endLearningRequest() }
        do {
            let records = try await client.learnFromReflections(limit: 5)
            if records.isEmpty { return "No reflections captured yet." }
            let admitted = records.filter(\.admitted).count
            appendLog([
                RunEvent(
                    type: "intake",
                    message: "learning: reflections \(admitted)/\(records.count) admitted",
                    category: .learning
                )
            ])
            return "\(admitted) of \(records.count) admitted."
        } catch {
            return error.localizedDescription
        }
    }

    /// The passive-learning toggle: when on, admitted turns learn in the background.
    /// Local state sets synchronously; the runtime write-through is async behind it.
    func setPassiveLearning(_ value: Bool) {
        passiveLearning = value
        guard runtime.isLive else { return }
        Task { [weak self] in
            guard let self else { return }
            do {
                let saved = try await self.client.updateLearningSettings(passive: value)
                self.passiveLearning = saved.passiveLearning
            } catch {
                self.lastError =
                    "Could not save the learning toggle: \(error.localizedDescription)"
            }
        }
    }

    /// A skill's enable state lives in its own directory (`.disabled` marker),
    /// so the runtime is the source of truth and every caller follows it.
    func setSkillEnabled(_ skill: SkillItem, _ value: Bool) {
        if let index = skills.firstIndex(where: { $0.name == skill.name }) {
            skills[index].enabled = value
        }
        guard runtime.isLive else { return }
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.client.setSkillEnabled(name: skill.name, enabled: value)
            } catch {
                if let index = self.skills.firstIndex(where: { $0.name == skill.name }) {
                    self.skills[index].enabled = !value
                }
                self.lastError =
                    "Could not \(value ? "enable" : "disable") \(skill.name): \(error.localizedDescription)"
            }
        }
    }

    /// A disabled tool is dropped from the toolset's model-facing schemas and
    /// refused at dispatch; the runtime persists the set in `.ade/tools.json`.
    func setToolEnabled(_ tool: ToolItem, _ value: Bool) {
        if let index = tools.firstIndex(where: { $0.name == tool.name }) {
            tools[index].enabled = value
        }
        guard runtime.isLive else { return }
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.client.setToolEnabled(name: tool.name, enabled: value)
            } catch {
                if let index = self.tools.firstIndex(where: { $0.name == tool.name }) {
                    self.tools[index].enabled = !value
                }
                self.lastError =
                    "Could not \(value ? "enable" : "disable") \(tool.name): \(error.localizedDescription)"
            }
        }
    }

    // MARK: Sending

    func submit(_ raw: String? = nil) {
        let text = (raw ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if isStreaming {
            queuedPrompt = text
            if raw == nil { draft = "" }
            return
        }
        if raw == nil { draft = "" }
        if handleSlash(text) { return }

        let attached = attachments
        attachments = []
        var outgoing = text
        if !attached.isEmpty {
            outgoing += "\n\nAttached context:\n" + attached.map { "- \($0.kind == .device ? "device" : "file"): \($0.path)" }.joined(separator: "\n")
        }

        // Make sure the active chat shows up in history as soon as a message is
        // sent — including the default chat window, which only becomes a real
        // session row on the backend once a turn is remembered.
        if activeSessionID == nil { activeSessionID = sessionID }
        if let id = activeSessionID, !sessions.contains(where: { $0.id == id }) {
            sessions.insert(ChatSession(id: id, title: "New task", date: Date()), at: 0)
        }

        var user = ChatMessage(role: .user, text: text)
        user.attachments = attached
        messages.append(user)
        updateSessionMeta()

        var assistant = ChatMessage(role: .assistant, text: "")
        assistant.isStreaming = true
        // Seed the trace so even an instant or event-less reply keeps an
        // inspectable "Worked for …" disclosure once it completes.
        assistant.steps = [TurnStep(title: "Sending to the runtime")]
        messages.append(assistant)
        let assistantID = assistant.id
        isStreaming = true

        streamTask = Task { [weak self] in
            guard let self else { return }
            let stream = self.runtime.isLive
                ? self.client.chat(prompt: outgoing, sessionID: self.sessionID, think: self.thinkPayload)
                : self.client.demoChat(prompt: text)
            var finalText = ""
            for await event in stream {
                if Task.isCancelled { break }
                switch event {
                case .started:
                    self.updateMessage(assistantID) { $0.phase = "Sending to the runtime" }
                case .phase(let text):
                    self.updateMessage(assistantID) { message in
                        message.phase = text
                        if message.steps.last?.title != text {
                            message.steps.append(TurnStep(title: text))
                        }
                    }
                case .delta(let chunk):
                    finalText += chunk
                    self.updateMessage(assistantID) { $0.text = finalText }
                case .activity(let activity):
                    self.updateMessage(assistantID) { $0.activities.append(activity) }
                case .activityUpdate(let id, let status, let result):
                    self.updateMessage(assistantID) { message in
                        guard let index = message.activities.firstIndex(where: { $0.id == id }) else { return }
                        message.activities[index].status = status
                        message.activities[index].result = result
                        message.activities[index].duration = Date().timeIntervalSince(
                            message.activities[index].startedAt
                        )
                    }
                case .blocked(let block):
                    self.updateMessage(assistantID) { $0.blocked = block }
                case .artifact(let artifact):
                    self.updateMessage(assistantID) { $0.artifacts.append(artifact) }
                case .done(let full):
                    self.updateMessage(assistantID) {
                        $0.text = full.isEmpty ? finalText : full
                        self.settleLive(&$0)
                        self.closeTrace(&$0, title: "Replied")
                        $0.isStreaming = false
                        $0.phase = ""
                    }
                case .failed(let message):
                    self.updateMessage(assistantID) {
                        $0.text = $0.text.isEmpty ? "The runtime returned an error." : $0.text
                        self.settleLive(&$0)
                        self.closeTrace(&$0, title: "Failed", detail: message)
                        $0.isStreaming = false
                        $0.phase = ""
                        $0.activities.append(
                            ToolActivity(name: "error", summary: message, status: .failed, result: message)
                        )
                    }
                }
            }
            if Task.isCancelled {
                self.updateMessage(assistantID) {
                    self.settleLive(&$0)
                    self.closeTrace(&$0, title: "Stopped")
                    $0.isStreaming = false
                    $0.interrupted = true
                    $0.phase = ""
                }
            }
            self.finishTurn()
        }
    }

    /// One terminal step per turn, so a completed reply always exposes its
    /// trace after streaming stops.
    private func closeTrace(_ message: inout ChatMessage, title: String, detail: String = "") {
        if message.steps.last?.title != title {
            message.steps.append(TurnStep(title: title, detail: detail))
        }
    }

    private func finishTurn() {
        isStreaming = false
        updateSessionMeta()
        if runtime.isLive {
            Task { [weak self] in
                guard let self else { return }
                if let fresh = try? await self.client.fetchUsage() {
                    self.usage = fresh
                }
                if let rows = try? await self.client.fetchSessions() {
                    self.sessions = rows.map {
                        ChatSession(
                            id: $0.id,
                            title: $0.title ?? "Session \\($0.id.prefix(8))",
                            date: $0.date,
                            messageCount: $0.messageCount,
                            pinned: $0.pinned,
                            archived: $0.archived
                        )
                    }
                }
            }
        }
        if let queued = queuedPrompt {
            queuedPrompt = nil
            submit(queued)
        }
    }

    func stop() {
        streamTask?.cancel()
        streamTask = nil
        isStreaming = false
        if let last = messages.indices.last, messages[last].role == .assistant {
            messages[last].isStreaming = false
            messages[last].interrupted = true
        }
    }

    func cancelQueued() {
        queuedPrompt = nil
    }

    func editQueued(_ text: String) {
        draft = text
        queuedPrompt = nil
    }

    func retry(assistantID: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == assistantID }) else { return }
        let prior = messages[..<index].last(where: { $0.role == .user })
        guard let text = prior?.text else { return }
        submit(text)
    }

    func approveBlocked(_ block: BlockInfo, messageID: UUID) {
        guard block.recoverable else { return }
        let prompt = "\(block.command)  # user approved"
        updateMessage(messageID) { $0.blocked = nil }
        submit(prompt)
    }

    func dismissBlocked(messageID: UUID) {
        updateMessage(messageID) { $0.blocked = nil }
    }

    // MARK: Slash commands

    private func handleSlash(_ text: String) -> Bool {
        guard text.hasPrefix("/") else { return false }
        let command = text.split(separator: " ").first.map(String.init) ?? text
        switch command {
        case "/new", "/clear":
            Task { await newTask() }
        case "/home", "/task":
            select(.task)
        case "/body", "/dashboard":
            select(.dashboard)
        case "/learning":
            select(.learning)
        case "/workflows":
            learningPane = .data
            select(.learning)
        case "/mcp":
            openSettings(.mcp)
        case "/tools":
            openSettings(.plugins)
        case "/memory", "/persona":
            openSettings(.memory)
        case "/settings":
            openSettings(.general)
        case "/shortcuts":
            openSettings(.shortcuts)
        case "/code":
            select(.code)
        case "/help":
            messages.append(ChatMessage(role: .assistant, text: MockData.slashHelp))
        default:
            return false
        }
        return true
    }

    // MARK: Runtime events (live)

    private func handleRuntimeEvent(_ message: SSEMessage) {
        guard
            let data = message.data.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return }
        let type = object["type"] as? String ?? message.event
        let payload = object["payload"] as? [String: Any] ?? [:]

        switch type {
        case "tool_call.start":
            let name = payload["tool_name"] as? String ?? "tool"
            let callID = payload["tool_call_id"] as? String ?? UUID().uuidString
            let args = payload["tool_args"].flatMap { Self.summary($0) } ?? ""
            let activity = ToolActivity(id: UUID(), name: name, summary: args)
            appendActivity(activity, callID: callID)
            recordPhase("Running \(name)", detail: args)
            if name == "browser_open" { openBrowserWindow() }
        case "tool_call.done":
            let callID = payload["tool_call_id"] as? String ?? ""
            let success = payload["success"] as? Bool ?? false
            let result = payload["result"] as? String ?? ""
            completeActivity(callID: callID, success: success, result: result)
            let name = payload["tool_name"] as? String ?? "tool"
            recordPhase(
                success ? "\(name) returned" : "\(name) failed",
                detail: String(result.prefix(160))
            )
        case "question.request":
            let id = payload["id"] as? String ?? ""
            guard !id.isEmpty else { break }
            let options = (payload["options"] as? [[String: Any]] ?? []).compactMap {
                row -> RuntimeQuestion.Option? in
                guard let label = row["label"] as? String else { return nil }
                return RuntimeQuestion.Option(
                    label: label,
                    description: row["description"] as? String ?? ""
                )
            }
            pendingQuestion = RuntimeQuestion(
                id: id,
                header: payload["header"] as? String ?? "",
                question: payload["question"] as? String ?? "",
                options: options,
                multiple: payload["multiple"] as? Bool ?? false
            )
        case "status":
            let status = payload["status"] as? String ?? "status"
            if status == "learn" {
                noteLearning(payload["metadata"] as? [String: Any] ?? [:])
            }
            deviceEvents.append(RunEvent(type: "status", message: status))
            recordPhase(TurnPhase.text(payload))
        case "thinking":
            settleThinking(payload)
        case "error":
            let text = payload["message"] as? String ?? "runtime error"
            lastError = text
            appendActivity(
                ToolActivity(name: "error", summary: text, status: .failed, result: text),
                callID: UUID().uuidString
            )
        case "telemetry":
            let text = payload["message"] as? String ?? Self.summary(payload)
            deviceEvents.append(RunEvent(type: "telemetry", message: text))
            if deviceEvents.count > 120 { deviceEvents.removeFirst(deviceEvents.count - 120) }
        default:
            break
        }

        guard type != "message.delta" else { return }
        guard let entry = Self.logEntry(
            type: type,
            payload: payload,
            serverId: object["id"] as? String,
            sessionId: object["session_id"] as? String
        ) else { return }
        appendLog([entry])
    }

    /// Maps one bus event to a log row. Chat content is not a log row — the
    /// transcript already shows the reply and its thinking.
    static func logEntry(
        type: String,
        payload: [String: Any],
        serverId: String?,
        sessionId: String? = nil,
        date: Date = Date()
    ) -> RunEvent? {
        var category: LogCategory = .runtime
        var subject = ""
        let message: String
        switch type {
        case "message.start", "message.delta", "message.done", "thinking":
            return nil
        case "tool_call.start":
            let name = payload["tool_name"] as? String ?? "tool"
            let args = payload["tool_args"].flatMap { summary($0) } ?? ""
            message = args.isEmpty ? name : "\(name)  \(args)"
            category = .tools
            subject = name
        case "tool_call.done":
            let name = payload["tool_name"] as? String ?? "tool"
            let ok = payload["success"] as? Bool ?? false
            let result = payload["result"] as? String ?? ""
            message = "\(name) · \(ok ? "ok" : "failed") · \(result.prefix(160))"
            category = .tools
            subject = name
        case "tool_call.output":
            message = String(((payload["text"] as? String) ?? summary(payload)).prefix(240))
            category = .tools
            subject = payload["tool_call_id"] as? String ?? ""
        case "telemetry":
            message = payload["message"] as? String ?? summary(payload)
            category = .body
            subject = payload["source"] as? String ?? payload["category"] as? String ?? ""
        case "status":
            let status = payload["status"] as? String ?? "status"
            message = TurnPhase.text(payload)
            category = status == "learn" ? .learning : .runtime
            subject = status
        case "error":
            message = payload["message"] as? String ?? "runtime error"
            category = .errors
            subject = payload["error_type"] as? String ?? ""
        case "log":
            let level = payload["level"] as? String ?? "log"
            message = "\(level) · \(payload["message"] as? String ?? "")"
            category = .system
            subject = payload["source"] as? String ?? level
        case "intake":
            message = payload["message"] as? String ?? summary(payload)
            category = .learning
        default:
            message = (payload["message"] as? String)
                ?? (payload["status"] as? String)
                ?? summary(payload)
        }
        return RunEvent(
            type: type,
            message: message,
            category: category,
            subject: subject,
            sessionId: sessionId,
            serverId: serverId,
            date: date
        )
    }

    /// Routes bus rows to their chat's bucket (or App for sessionless events)
    /// and keeps every bucket at 200 rows.
    private func appendLog(_ entries: [RunEvent]) {
        for entry in entries {
            if let session = entry.sessionId, !session.isEmpty {
                var rows = logsBySession[session] ?? []
                rows.append(entry)
                if rows.count > 200 { rows.removeFirst(rows.count - 200) }
                logsBySession[session] = rows
            } else {
                appLogs.append(entry)
                if appLogs.count > 200 { appLogs.removeFirst(appLogs.count - 200) }
            }
        }
    }

    private func recordPhase(_ title: String, detail: String = "") {
        guard let index = activeAssistantIndex() else { return }
        messages[index].phase = title
        if messages[index].steps.last?.title != title {
            messages[index].steps.append(TurnStep(title: title, detail: detail))
        }
    }

    /// The model's thinking for the step in flight: shown live, then attached to
    /// that step when it closes so the finished trace still carries it.
    private func settleThinking(_ payload: [String: Any]) {
        guard isStreaming, let index = activeAssistantIndex() else { return }
        let text = payload["text"] as? String ?? ""
        let seconds = (payload["elapsed"] as? NSNumber)?.doubleValue ?? 0
        if payload["done"] as? Bool ?? false {
            if !text.isEmpty {
                messages[index].thinking = text
                messages[index].thinkingSeconds = seconds
            }
            settleLive(&messages[index])
        } else if !text.isEmpty {
            messages[index].thinking = text
            messages[index].thinkingSeconds = seconds
            messages[index].thinkingActive = true
        }
    }

    /// Parks the live thinking on the last step and clears the card. Called on
    /// the closing event and again when the reply lands, so a lost or late
    /// `done` event cannot drop the thought process.
    private func settleLive(_ message: inout ChatMessage) {
        if !message.thinking.isEmpty,
           let step = message.steps.indices.last,
           message.steps[step].thinking.isEmpty {
            message.steps[step].thinking = message.thinking
            message.steps[step].thoughtSeconds = message.thinkingSeconds
        }
        message.thinking = ""
        message.thinkingActive = false
    }

    private func appendActivity(_ activity: ToolActivity, callID: String) {        guard let index = activeAssistantIndex() else { return }
        var copy = activity
        copy.id = UUID()
        messages[index].activities.append(copy)
        activityCallIDs[copy.id] = callID
    }

    private func completeActivity(callID: String, success: Bool, result: String) {
        guard let index = activeAssistantIndex() else { return }
        guard let activityIndex = messages[index].activities.firstIndex(where: {
            activityCallIDs[$0.id] == callID
        }) else { return }
        messages[index].activities[activityIndex].status = success ? .ok : .failed
        messages[index].activities[activityIndex].result = result
        messages[index].activities[activityIndex].duration = Date().timeIntervalSince(
            messages[index].activities[activityIndex].startedAt
        )
    }

    private var activityCallIDs: [UUID: String] = [:]

    private func activeAssistantIndex() -> Int? {
        if isStreaming, let last = messages.indices.last, messages[last].role == .assistant {
            return last
        }
        return messages.indices.last(where: { messages[$0].role == .assistant })
    }

    // MARK: Attachments & panels

    func pickFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Attach"
        if panel.runModal() == .OK {
            for url in panel.urls {
                attachments.append(
                    Attachment(
                        name: url.lastPathComponent,
                        kind: url.pathExtension.lowercased() == "png" || url.pathExtension.lowercased() == "jpg" ? .image : .file,
                        path: url.path
                    )
                )
            }
        }
    }

    func attachDevice(_ device: ESP32DeviceNode) {
        attachments.append(
            Attachment(name: device.name, kind: .device, path: device.address.isEmpty ? device.id : device.address)
        )
    }

    func attachWorkflow(_ workflow: AIWorkflow) {
        attachments.append(Attachment(name: workflow.name, kind: .workflow, path: workflow.mode))
    }

    func removeAttachment(_ attachment: Attachment) {
        attachments.removeAll { $0.id == attachment.id }
    }

    func pickWorkspace() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.prompt = "Use workspace"
        if panel.runModal() == .OK, let url = panel.url {
            mountWorkspace(url.path)
        }
    }

    func mountWorkspace(_ path: String) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            workspaceNotice = "Folder not found: \(path)"
            recentWorkspaces.removeAll { $0 == path }
            return
        }
        workspaceNotice = nil
        workspacePath = path
        recentWorkspaces.removeAll { $0 == path }
        recentWorkspaces.insert(path, at: 0)
        recentWorkspaces = Array(recentWorkspaces.prefix(5))
        reloadWorkspace()
    }

    func removeWorkspace() {
        workspacePath = ""
        codePane = ""
        codeFolder = nil
        codeSelection = NSRange(location: 0, length: 0)
        files = []
        workspaceNotice = nil
    }

    /// Re-read the mounted folder off the main actor. The old tree stays up
    /// until the new one lands, and `codePane` is fixed in the same turn as
    /// `files`, so a frame can never pair a new tree with a stale selection.
    func reloadWorkspace() {
        let root = workspacePath
        guard !root.isEmpty else { return }
        Task {
            let tree = await Task.detached { Self.readTree(root) }.value
            guard workspacePath == root else { return }
            files = tree
            if !Self.tree(tree, has: codePane) {
                codePane = Self.firstFile(in: tree)?.path ?? ""
            }
        }
    }

    // MARK: Workspace reads

    /// A read-only tree of the picked folder. `shortcut: 6 levels / 3000
    /// entries` — a deeper tree truncates silently; upgrade if the Code tab
    /// needs a real index.
    nonisolated static func readTree(_ root: String) -> [WorkspaceFile] {
        let base = URL(fileURLWithPath: root, isDirectory: true)
        var budget = 3000
        func walk(_ dir: URL, _ relative: String, _ depth: Int) -> [WorkspaceFile] {
            guard depth < 6, budget > 0,
                  let urls = try? FileManager.default.contentsOfDirectory(
                      at: dir,
                      includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                      options: .skipsHiddenFiles
                  ) else { return [] }
            var nodes: [WorkspaceFile] = []
            for url in urls {
                guard budget > 0 else { break }
                let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                // A symlink can point back up the tree; never follow one.
                if values?.isSymbolicLink == true { continue }
                let name = url.lastPathComponent
                let path = relative.isEmpty ? name : relative + "/" + name
                if values?.isDirectory == true {
                    if ["node_modules", "build", "dist", "__pycache__"].contains(name) { continue }
                    nodes.append(
                        WorkspaceFile(path: path, name: name, isDirectory: true,
                                      children: walk(url, path, depth + 1))
                    )
                } else {
                    nodes.append(WorkspaceFile(path: path, name: name, isDirectory: false))
                }
                budget -= 1
            }
            return nodes.sorted { a, b in
                a.isDirectory == b.isDirectory
                    ? a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
                    : a.isDirectory
            }
        }
        return walk(base, "", 0)
    }

    /// `shortcut: 256 KB preview` — a larger file is shown truncated.
    nonisolated static func readSource(root: String, path: String) -> String {
        guard !path.isEmpty else { return "" }
        let url = URL(fileURLWithPath: root, isDirectory: true).appendingPathComponent(path)
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return "Could not open \(path)"
        }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: 256 * 1024)) ?? Data()
        if data.contains(0) { return "Binary file — not shown" }
        return String(decoding: data, as: UTF8.self)
    }

    nonisolated static func tree(_ nodes: [WorkspaceFile], has path: String) -> Bool {
        nodes.contains { node in
            node.path == path || (node.isDirectory && tree(node.children, has: path))
        }
    }

    nonisolated static func firstFile(in nodes: [WorkspaceFile]) -> WorkspaceFile? {
        for node in nodes {
            if !node.isDirectory { return node }
            if let found = firstFile(in: node.children) { return found }
        }
        return nil
    }

    // MARK: Code files

    /// Resolve a workspace-relative path, refusing anything outside the mounted
    /// folder. Every write goes through here.
    private func workspaceURL(_ relative: String) -> URL? {
        guard !workspacePath.isEmpty, !relative.isEmpty, !relative.hasPrefix("/") else { return nil }
        let root = URL(fileURLWithPath: workspacePath, isDirectory: true).resolvingSymlinksInPath()
        let url = root.appendingPathComponent(relative).standardizedFileURL.resolvingSymlinksInPath()
        guard url.path == root.path || url.path.hasPrefix(root.path + "/") else { return nil }
        return url
    }

    /// The editor's text for a path: the unsaved draft, else empty until loaded.
    func codeText(_ path: String) -> String {
        codeDrafts[path] ?? ""
    }

    /// Read a file into its draft once. The view calls this when selection moves.
    func loadCode(_ path: String) async {
        guard !path.isEmpty, !workspacePath.isEmpty, codeDrafts[path] == nil else { return }
        let root = workspacePath
        let text = await Task.detached { Self.readSource(root: root, path: path) }.value
        guard workspacePath == root, codeDrafts[path] == nil else { return }
        codeDrafts[path] = text
    }

    func editCode(_ path: String, text: String) {
        guard !path.isEmpty else { return }
        codeDrafts[path] = text
        codeDirty.insert(path)
    }

    @discardableResult
    func saveCode() -> Bool {
        let path = codePane
        guard !path.isEmpty,
              let text = codeDrafts[path],
              !Self.isCodeSentinel(text),
              let url = workspaceURL(path) else { return false }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            codeDirty.remove(path)
            note("Saved \(path)", announce: true)
            return true
        } catch {
            note("Could not save \(path): \(error.localizedDescription)", announce: true)
            return false
        }
    }

    /// Where New File and Paste land: the picked folder, else the open file's.
    func codeFolderPath() -> String {
        if let folder = codeFolder, !folder.isEmpty { return folder }
        let parent = (codePane as NSString).deletingLastPathComponent
        return parent == "." ? "" : parent
    }

    func beginCodePrompt(_ kind: CodePromptKind, in folder: String? = nil, target: String = "") {
        if let folder { codeFolder = folder }
        codePromptTarget = target
        codePromptText = target.isEmpty ? "" : (target as NSString).lastPathComponent
        codePrompt = kind
    }

    func setCodeFontSize(_ size: Double) {
        let clamped = min(max(size, 10), 28)
        codeFontSize = clamped
        UserDefaults.standard.set(clamped, forKey: "april.codeFontSize")
    }

    func commitCodePrompt() {
        let raw = codePromptText
        let kind = codePrompt
        let target = codePromptTarget
        codePrompt = nil
        codePromptText = ""
        codePromptTarget = ""
        guard let name = Self.codeName(raw) else {
            note("Enter a name with no slashes.", announce: true)
            return
        }
        switch kind {
        case .newFile: createCodeFile(named: name)
        case .newFolder: createCodeFolder(named: name)
        case .rename: renameCode(target, to: name)
        case nil: break
        }
    }

    func commitCodeDelete() {
        guard let path = codeDeleteTarget else { return }
        codeDeleteTarget = nil
        trashCode(path)
    }

    private func createCodeFile(named name: String) {
        let folder = codeFolderPath()
        let path = folder.isEmpty ? name : folder + "/" + name
        guard let url = workspaceURL(path) else {
            note("That path is outside the workspace.", announce: true)
            return
        }
        guard !FileManager.default.fileExists(atPath: url.path) else {
            note("\(path) already exists.", announce: true)
            return
        }
        do {
            try Data().write(to: url)
            codeDrafts[path] = ""
            codeDirty.remove(path)
            codePane = path
            reloadWorkspace()
            note("Created \(path)", announce: true)
        } catch {
            note("Could not create \(path): \(error.localizedDescription)", announce: true)
        }
    }

    private func createCodeFolder(named name: String) {
        let folder = codeFolderPath()
        let path = folder.isEmpty ? name : folder + "/" + name
        guard let url = workspaceURL(path) else {
            note("That path is outside the workspace.", announce: true)
            return
        }
        guard !FileManager.default.fileExists(atPath: url.path) else {
            note("\(path) already exists.", announce: true)
            return
        }
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            codeFolder = path
            reloadWorkspace()
            note("Created folder \(path)", announce: true)
        } catch {
            note("Could not create \(path): \(error.localizedDescription)", announce: true)
        }
    }

    func renameCode(_ path: String, to name: String) {
        let folder = (path as NSString).deletingLastPathComponent
        let target = folder.isEmpty ? name : folder + "/" + name
        guard let from = workspaceURL(path), let to = workspaceURL(target), from.path != to.path else {
            note("That path is outside the workspace.", announce: true)
            return
        }
        guard !FileManager.default.fileExists(atPath: to.path) else {
            note("\(target) already exists.", announce: true)
            return
        }
        do {
            try FileManager.default.moveItem(at: from, to: to)
            migrateCode(from: path, to: target)
            reloadWorkspace()
            note("Renamed to \(target)", announce: true)
        } catch {
            note("Could not rename: \(error.localizedDescription)", announce: true)
        }
    }

    func trashCode(_ path: String) {
        guard let url = workspaceURL(path) else { return }
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            discardCode(path)
            reloadWorkspace()
            note("Moved \(path) to Trash.", announce: true)
        } catch {
            note("Could not delete \(path): \(error.localizedDescription)", announce: true)
        }
    }

    func cutCode(_ path: String) {
        guard !path.isEmpty else { return }
        fileClipboard = FileClipboard(path: path, cut: true)
        note("Cut \((path as NSString).lastPathComponent).", announce: true)
    }

    func copyCode(_ path: String) {
        guard !path.isEmpty else { return }
        fileClipboard = FileClipboard(path: path, cut: false)
        note("Copied \((path as NSString).lastPathComponent).", announce: true)
    }

    func pasteCode() {
        guard let clip = fileClipboard else {
            note("Nothing to paste.", announce: true)
            return
        }
        guard let from = workspaceURL(clip.path) else {
            note("The copied file is gone.", announce: true)
            return
        }
        let folder = codeFolderPath()
        let name = (clip.path as NSString).lastPathComponent
        let target = folder.isEmpty ? name : folder + "/" + name
        guard let to = workspaceURL(target) else {
            note("That path is outside the workspace.", announce: true)
            return
        }
        guard !FileManager.default.fileExists(atPath: to.path) else {
            note("\(target) already exists.", announce: true)
            return
        }
        if clip.cut, target == clip.path || target.hasPrefix(clip.path + "/") {
            note("Cannot move a folder into itself.", announce: true)
            return
        }
        do {
            if clip.cut {
                try FileManager.default.moveItem(at: from, to: to)
                migrateCode(from: clip.path, to: target)
                fileClipboard = nil
            } else {
                try FileManager.default.copyItem(at: from, to: to)
            }
            reloadWorkspace()
            let verb = clip.cut ? "Moved" : "Copied"
            note("\(verb) \(name) → \(folder.isEmpty ? "workspace root" : folder)", announce: true)
        } catch {
            note("Could not paste: \(error.localizedDescription)", announce: true)
        }
    }

    // MARK: Code assistant

    func askCode(_ instruction: String) async {
        let question = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !codeAssistantBusy else { return }
        guard runtime.isLive else {
            codeAssistantError = "Start the Python runtime to use the assistant."
            return
        }
        let path = codePane
        let content = codeText(path)
        let selection = selectedCode()
        codeAssistant.append(CodeMessage(role: .user, text: question))
        codeAssistantBusy = true
        codeAssistantError = nil
        defer { codeAssistantBusy = false }
        do {
            let reply = try await client.codeAssist(
                path: path, content: content, selection: selection, instruction: question
            )
            codeAssistant.append(CodeMessage(role: .assistant, text: reply))
            AccessibilityNotification.Announcement("Assistant replied").post()
        } catch {
            codeAssistantError = error.localizedDescription
            note("Assistant: \(error.localizedDescription)", announce: true)
        }
    }

    func selectedCode() -> String {
        let text = codeText(codePane) as NSString
        guard codeSelection.location != NSNotFound,
              codeSelection.length > 0,
              codeSelection.location <= text.length else { return "" }
        let range = NSRange(
            location: codeSelection.location,
            length: min(codeSelection.length, text.length - codeSelection.location)
        )
        return text.substring(with: range)
    }

    /// Apply an assistant reply to the open file as an unsaved edit.
    func applyCode(_ raw: String, replaceSelection: Bool) {
        let path = codePane
        guard !path.isEmpty else { return }
        let text = Self.stripCodeFence(raw)
        guard !text.isEmpty else { return }
        let current = codeText(path) as NSString
        let start = codeSelection.location == NSNotFound
            ? current.length
            : min(max(codeSelection.location, 0), current.length)
        let length = replaceSelection
            ? min(max(codeSelection.length, 0), current.length - start)
            : 0
        let replaced = current.replacingCharacters(
            in: NSRange(location: start, length: length), with: text
        )
        codeDrafts[path] = replaced
        codeDirty.insert(path)
        codeSelection = NSRange(location: start + (text as NSString).length, length: 0)
        note(replaceSelection ? "Replaced the selection — unsaved." : "Inserted — unsaved.", announce: true)
    }

    // MARK: Code helpers

    nonisolated static func codeName(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\0") else {
            return nil
        }
        return name
    }

    /// A tree/read error must never be edited and saved back over a binary.
    nonisolated static func isCodeSentinel(_ text: String) -> Bool {
        text.hasPrefix("Binary file — not shown") || text.hasPrefix("Could not open ")
    }

    /// The first fenced block, or the text as-is when it has no fence.
    nonisolated static func stripCodeFence(_ raw: String) -> String {
        guard let open = raw.range(of: "```") else {
            return raw.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let afterOpen = raw[open.upperBound...]
        let body = afterOpen.drop(while: { $0 != "\n" })
        guard !body.isEmpty else { return "" }
        let inner = body.dropFirst()
        guard let close = inner.range(of: "```") else {
            return String(inner).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return String(inner[..<close.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func rebased(_ path: String, from: String, to: String) -> String? {
        if path == from { return to }
        if path.hasPrefix(from + "/") { return to + path.dropFirst(from.count) }
        return nil
    }

    private func migrateCode(from: String, to: String) {
        for path in Array(codeDrafts.keys) {
            guard let moved = Self.rebased(path, from: from, to: to) else { continue }
            codeDrafts[moved] = codeDrafts.removeValue(forKey: path)
        }
        for path in Array(codeDirty) {
            guard let moved = Self.rebased(path, from: from, to: to) else { continue }
            codeDirty.remove(path)
            codeDirty.insert(moved)
        }
        if let moved = Self.rebased(codePane, from: from, to: to) { codePane = moved }
        if let folder = codeFolder, let moved = Self.rebased(folder, from: from, to: to) { codeFolder = moved }
        if let clip = fileClipboard, let moved = Self.rebased(clip.path, from: from, to: to) {
            fileClipboard?.path = moved
        }
    }

    private func discardCode(_ path: String) {
        for candidate in Array(codeDrafts.keys) where candidate == path || candidate.hasPrefix(path + "/") {
            codeDrafts[candidate] = nil
        }
        codeDirty = codeDirty.filter { $0 != path && !$0.hasPrefix(path + "/") }
        if codePane == path || codePane.hasPrefix(path + "/") { codePane = "" }
        if let folder = codeFolder, folder == path || folder.hasPrefix(path + "/") { codeFolder = nil }
    }

    private func note(_ text: String, announce: Bool = false) {
        codeNotice = text
        if announce { AccessibilityNotification.Announcement(text).post() }
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func setTheme(_ mode: ThemeMode) {
        themeMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: "april.theme")
        applyTheme()
    }

    private func applyTheme() {
        NSApp?.appearance = NSAppearance(named: themeMode == .dark ? .darkAqua : .aqua)
    }

    // MARK: Tabs

    func select(_ section: AppSection) {
        settingsOpen = false
        if tab == section { return }
        tab = section
    }

    func openSettings(_ page: SettingsPage = .general) {
        settingsPage = page
        settingsOpen = true
        paletteOpen = false
    }

    func closeSettings() {
        settingsOpen = false
    }

    func goBack() {
        guard historyIndex > 0 else { return }
        historyIndex -= 1
        pushingHistory = true
        settingsOpen = false
        tab = history[historyIndex]
        pushingHistory = false
    }

    func goForward() {
        guard historyIndex < history.count - 1 else { return }
        historyIndex += 1
        pushingHistory = true
        settingsOpen = false
        tab = history[historyIndex]
        pushingHistory = false
    }

    var canGoBack: Bool { historyIndex > 0 }
    var canGoForward: Bool { historyIndex < history.count - 1 }

    private func pushHistory(_ tab: AppSection) {
        guard !pushingHistory else { return }
        if history[historyIndex] == tab { return }
        history = Array(history.prefix(historyIndex + 1))
        history.append(tab)
        historyIndex = history.count - 1
    }

    // MARK: Palette

    var paletteItems: [PaletteItem] {
        var items: [PaletteItem] = []

        for tab in AppSection.allCases {
            items.append(
                PaletteItem(
                    id: "tab-\(tab.rawValue)",
                    title: tab.title,
                    subtitle: "Section · ⌘\(tab.shortcut)",
                    icon: tab.icon,
                    kind: .tab,
                    target: tab.rawValue
                )
            )
        }
        for session in savedSessions {
            items.append(
                PaletteItem(
                    id: "session-\(session.id)",
                    title: session.title,
                    subtitle: "\(session.messageCount) messages · session",
                    icon: "bubble.left.and.bubble.right",
                    kind: .session,
                    target: session.id
                )
            )
        }
        for device in devices {
            items.append(
                PaletteItem(
                    id: "device-\(device.id)",
                    title: device.name,
                    subtitle: "\(device.kind) · risk \(device.risk) · \(device.online ? "online" : "offline")",
                    icon: "cpu",
                    kind: .device,
                    target: device.id
                )
            )
        }
        for lesson in lessons {
            items.append(
                PaletteItem(
                    id: "lesson-\(lesson.id)",
                    title: lesson.cue,
                    subtitle: "\(lesson.target) · score \(String(format: "%.2f", lesson.score))",
                    icon: "graduationcap",
                    kind: .lesson,
                    target: lesson.cue
                )
            )
        }
        for tool in tools {
            items.append(
                PaletteItem(
                    id: "tool-\(tool.name)",
                    title: tool.name,
                    subtitle: "builtin tool",
                    icon: "wrench.and.screwdriver",
                    kind: .tool,
                    target: tool.name
                )
            )
        }
        for skill in skills {
            items.append(
                PaletteItem(
                    id: "skill-\(skill.name)",
                    title: skill.name,
                    subtitle: "skill · \(skill.scope)",
                    icon: "book.closed",
                    kind: .skill,
                    target: skill.name
                )
            )
        }
        for diff in diffs {
            items.append(
                PaletteItem(
                    id: "file-\(diff.path)",
                    title: diff.path,
                    subtitle: "+\(diff.additions) −\(diff.deletions)",
                    icon: "doc.text",
                    kind: .file,
                    target: diff.path
                )
            )
        }
        return items
    }

    func activate(_ item: PaletteItem) {
        switch item.kind {
        case .tab:
            if let section = AppSection(rawValue: item.target) { select(section) }
        case .session:
            if let session = sessions.first(where: { $0.id == item.target }) {
                Task { await restoreSession(session) }
            }
        case .device:
            bodyPane = item.target
            select(.dashboard)
        case .lesson:
            if let lesson = lessons.first(where: { $0.cue == item.target }) {
                learningPane = .lesson(lesson.id)
            }
            select(.learning)
        case .tool:
            openSettings(.plugins)
        case .skill:
            openSettings(.skills)
        case .file:
            codePane = item.target
            select(.code)
        }
        paletteOpen = false
    }

    // MARK: Helpers

    private func updateMessage(_ id: UUID, _ body: (inout ChatMessage) -> Void) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        body(&messages[index])
    }

    private func updateSessionMeta() {
        guard let id = activeSessionID, let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[index].messageCount = messages.count
        if sessions[index].title.hasPrefix("New task")
            || sessions[index].title.hasPrefix("New session")
            || sessions[index].title.hasPrefix("Local")
            || sessions[index].title.hasPrefix("Session ") {
            if let firstUser = messages.first(where: { $0.role == .user })?.text {
                sessions[index].title = String(firstUser.prefix(42))
            }
        }
        if !runtime.isLive {
            demoTranscripts[id] = messages
        }
    }

    private static func summary(_ value: Any) -> String {
        if let string = value as? String { return string }
        if let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]),
           let text = String(data: data, encoding: .utf8) {
            return text
        }
        return String(describing: value)
    }

    private static func loadSet(_ key: String) -> Set<String> {
        guard let data = UserDefaults.standard.data(forKey: key),
              let ids = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return Set(ids)
    }

    private static func saveSet(_ ids: Set<String>, _ key: String) {
        guard let data = try? JSONEncoder().encode(Array(ids).sorted()) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
