import AppKit
import SwiftUI

@main
struct AprilDesktopApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var app = AppState.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var codeActive: Bool { app.tab == .code && !app.settingsOpen }

    var body: some Scene {
        Window("APRIL", id: "main") {
            ContentView()
                .environment(app)
                .background(WindowConfigurator())
                .frame(minWidth: 1120, minHeight: 640)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1320, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New task") {
                    Task { await app.newTask() }
                }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(app.isStreaming)

                Button("Quick Entry…") {
                    QuickEntryPanelController.shared.toggle()
                }
            }

            CommandMenu("Navigate") {
                Button("Quick search…") { app.paletteOpen = true }
                    .keyboardShortcut("k", modifiers: .command)
                Button("Toggle Sidebar") {
                    withAnimation(Motion.enabled(Motion.layout, reduce: reduceMotion)) { app.sidebarVisible.toggle() }
                }
                .keyboardShortcut("\\", modifiers: .command)
                .disabled(app.settingsOpen)
                Button("Toggle Live Logs") {
                    withAnimation(Motion.enabled(Motion.layout, reduce: reduceMotion)) { app.logsOpen.toggle() }
                }
                .keyboardShortcut("i", modifiers: .command)
                Button("Settings…") {
                    if app.settingsOpen { app.closeSettings() } else { app.openSettings() }
                }
                .keyboardShortcut(",", modifiers: .command)

                Divider()

                ForEach(AppSection.allCases) { section in
                    Button(section.title) { app.select(section) }
                        .keyboardShortcut(KeyEquivalent(Character(section.shortcut)), modifiers: .command)
                }
            }

            // Every file action has a keyboard path here, not only a context
            // menu; the Code tab's toolbar repeats the two most common.
            CommandMenu("Code") {
                Button("New File…") { app.beginCodePrompt(.newFile) }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                    .disabled(!codeActive || app.workspacePath.isEmpty)
                Button("New Folder…") { app.beginCodePrompt(.newFolder) }
                    .disabled(!codeActive || app.workspacePath.isEmpty)
                Divider()
                Button("Save") { app.saveCode() }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!codeActive || !app.codeDirty.contains(app.codePane))
                Button("Cut File") { app.cutCode(app.codePane) }
                    .keyboardShortcut("x", modifiers: [.command, .option])
                    .disabled(!codeActive || app.codePane.isEmpty)
                Button("Copy File") { app.copyCode(app.codePane) }
                    .keyboardShortcut("c", modifiers: [.command, .option])
                    .disabled(!codeActive || app.codePane.isEmpty)
                Button("Paste File") { app.pasteCode() }
                    .keyboardShortcut("v", modifiers: [.command, .option])
                    .disabled(!codeActive || app.fileClipboard == nil)
                Button("Rename…") { app.beginCodePrompt(.rename, target: app.codePane) }
                    .disabled(!codeActive || app.codePane.isEmpty)
                Button("Move to Trash") { app.codeDeleteTarget = app.codePane }
                    .disabled(!codeActive || app.codePane.isEmpty)
                Divider()
                Button("Code Assistant") {
                    withAnimation(Motion.enabled(Motion.overlay, reduce: reduceMotion)) {
                        app.codeAssistantOpen.toggle()
                    }
                }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(!codeActive || app.workspacePath.isEmpty)
                Divider()
                Button("Increase Editor Text") { app.setCodeFontSize(app.codeFontSize + 2) }
                    .keyboardShortcut("=", modifiers: .command)
                    .disabled(!codeActive)
                Button("Decrease Editor Text") { app.setCodeFontSize(app.codeFontSize - 2) }
                    .keyboardShortcut("-", modifiers: .command)
                    .disabled(!codeActive)
                Button("Actual Size") { app.setCodeFontSize(14) }
                    .keyboardShortcut("0", modifiers: .command)
                    .disabled(!codeActive)
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        AppState.shared.setTheme(AppState.shared.themeMode)
        QuickEntryPanelController.shared.install(app: AppState.shared)
        #if DEBUG
        ClientSelfCheck.run()
        #endif
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        WindowProbeView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

@MainActor
enum ClientSelfCheck {
    static func run() {
        MarkdownView.selfCheck()
        assert(abs(MockData.aprilOcean.temperature - 0.69) < 0.0001, "temperature derivation")
        assert(!MockData.reply(for: "poll the nodes").activities.isEmpty, "body demo turn")
        assert(BarChart.fraction(50, of: 100) == 0.5, "chart fraction")
        assert(BarChart.fraction(-10, of: 100) == 0, "chart clamps low")
        assert(BarChart.fraction(150, of: 100) == 1, "chart clamps high")
        assert(AppSection.allCases.map(\.title) == ["New task", "Dashboard", "Learning", "Code", "3D"], "navigation order")
        assert(AppSection.allCases.map(\.shortcut) == ["1", "2", "3", "4", "5"], "navigation shortcuts")
        assert(SettingsPage.allCases.map(\.group) == [
            .basics, .basics, .basics, .basics,
            .capabilities, .capabilities, .capabilities, .capabilities,
            .capabilities, .capabilities, .capabilities, .capabilities,
            .data, .data,
        ], "settings groups")
        assert(Typeface.textSizes.allSatisfy { $0 >= 12 }, "type scale floor")
        assert(zip(Typeface.textSizes, Typeface.textSizes.dropFirst()).allSatisfy { $0 >= $1 },
               "type scale must not invert")
        assert(TurnPhase.text(["status": "model", "metadata": ["model": "m", "step": 1]]) == "Asking m")
        assert(TurnPhase.text(["status": "model", "metadata": ["model": "m", "step": 2]]) == "Reading the tool result")
        assert(TurnPhase.text(["status": "extract", "metadata": ["messages": 2]]) == "Saving 2 messages to memory")
        assert(TurnPhase.text(["status": "recall", "metadata": ["memories": 0, "history": 3]]) == "No memories yet · 3 turns")
        assert(TurnPhase.text(["status": "recall", "metadata": ["memories": 4, "history": 9]]) == "Recalled 4 memories · 9 turns")
        assert(TurnPhase.text(["status": "learn", "metadata": ["target": "memory"]]) == "Learning · memory")
        // Live log: chat stays out, rows are categorised, similar runs fold.
        assert(AppState.logEntry(
            type: "message.done",
            payload: ["full_content": "hi"],
            serverId: nil
        ) == nil, "chat replies are not log rows")
        assert(AppState.logEntry(type: "thinking", payload: [:], serverId: nil) == nil,
               "thinking is not a log row")
        let recall = AppState.logEntry(
            type: "status",
            payload: ["status": "recall", "metadata": ["memories": 4, "history": 9]],
            serverId: "e1"
        )
        assert(recall?.category == .runtime && recall?.subject == "recall", "status category")
        assert(recall?.message == "Recalled 4 memories · 9 turns", "status wording")
        let tool = AppState.logEntry(
            type: "tool_call.done",
            payload: ["tool_name": "read_file", "success": true, "result": "ok"],
            serverId: nil
        )
        assert(tool?.category == .tools && tool?.subject == "read_file", "tool category")
        let stamped = AppState.logEntry(
            type: "status",
            payload: ["status": "extract", "metadata": ["messages": 2]],
            serverId: "e2",
            sessionId: "s1"
        )
        assert(stamped?.sessionId == "s1", "events keep their chat id")
        assert(AppState.logEntry(
            type: "log",
            payload: ["level": "INFO", "message": "x"],
            serverId: nil
        )?.sessionId == nil, "app events stay untagged")
        let first = RunEvent(type: "telemetry", message: "a", category: .body, subject: "node")
        let second = RunEvent(type: "telemetry", message: "b", category: .body, subject: "node")
        let other = RunEvent(type: "telemetry", message: "c", category: .body, subject: "other")
        let errorA = RunEvent(type: "error", message: "x", category: .errors, subject: "e")
        let errorB = RunEvent(type: "error", message: "y", category: .errors, subject: "e")
        assert(LiveLogSidebar.folded([first, second]).count == 1, "similar entries fold")
        assert(LiveLogSidebar.folded([first, other]).count == 2, "different subjects stay apart")
        assert(LiveLogSidebar.folded([errorA, errorB]).count == 2, "errors never fold")
        FileHandle.standardError.write(Data("april-desktop self-check ok\n".utf8))
    }
}

@MainActor
final class WindowRef {
    static let shared = WindowRef()
    weak var window: NSWindow?
}

final class WindowProbeView: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        window.title = "APRIL"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask.insert(.fullSizeContentView)
        window.isMovableByWindowBackground = true
        window.minSize = NSSize(width: 1120, height: 640)
        // Let the content's behind-window vibrancy show the desktop; an opaque
        // window background would flatten the glass to charcoal.
        window.isOpaque = false
        window.backgroundColor = .clear

        // The dock draws its own 14pt controls; the system ones would sit in
        // the 28pt titlebar strip instead of centring in the 52pt bar.
        WindowRef.shared.window = window
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(type)?.isHidden = true
        }

        // SwiftUI restores the last frame; a display change can leave that frame
        // fully off-screen. Center only when no screen shows a usable slice.
        DispatchQueue.main.async {
            let usable = NSScreen.screens.map(\.visibleFrame).contains { screen in
                let intersection = screen.intersection(window.frame)
                return !intersection.isNull && intersection.width > 240 && intersection.height > 240
            }
            if !usable {
                window.center()
            }
        }
    }
}
