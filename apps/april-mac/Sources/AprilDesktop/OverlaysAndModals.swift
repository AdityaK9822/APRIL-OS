import AppKit
import Carbon.HIToolbox
import SwiftUI

// MARK: - ⌘K palette

struct PaletteOverlay: View {
    @Environment(AppState.self) private var app
    @State private var query = ""
    @State private var filter: PaletteFilter = .all
    @State private var hoveringItem: PaletteItem.ID?
    @State private var selectedIndex = 0
    @State private var keyboardNavigating = false
    @FocusState private var focused: Bool

    private var results: [PaletteItem] {
        app.paletteItems
            .filter { matches($0, filter: filter) }
            .filter {
                query.isEmpty
                    || $0.title.localizedCaseInsensitiveContains(query)
                    || $0.subtitle.localizedCaseInsensitiveContains(query)
            }
            .prefix(40)
            .map { $0 }
    }

    private var selectedItem: PaletteItem? {
        results.indices.contains(selectedIndex) ? results[selectedIndex] : results.first
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.16)
                .ignoresSafeArea()
                .onTapGesture { app.paletteOpen = false }

            VStack(spacing: 0) {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Theme.muted)
                    TextField("Search sessions, devices, lessons, tools…", text: $query)
                        .textFieldStyle(.plain)
                        .font(Typeface.prompt)
                        .focused($focused)
                        .accessibilityLabel("Search sessions, devices, lessons, tools")
                        .onSubmit {
                            if let item = selectedItem { app.activate(item) }
                        }
                        .onKeyPress(.downArrow) {
                            guard !results.isEmpty else { return .ignored }
                            keyboardNavigating = true
                            selectedIndex = min(selectedIndex + 1, results.count - 1)
                            return .handled
                        }
                        .onKeyPress(.upArrow) {
                            guard !results.isEmpty else { return .ignored }
                            keyboardNavigating = true
                            selectedIndex = max(selectedIndex - 1, 0)
                            return .handled
                        }
                    Kbd(keys: "esc")
                }
                .padding(.horizontal, 16)
                .frame(height: 56)

                Separator()

                HStack {
                    Tabs(
                        selection: $filter,
                        options: PaletteFilter.allCases.map { ($0, $0.rawValue) }
                    )
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)

                Separator()

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            if results.isEmpty {
                                Text("No matches")
                                    .font(Typeface.micro)
                                    .foregroundStyle(Theme.muted)
                                    .padding(18)
                            } else {
                                ForEach(Array(results.enumerated()), id: \.element.id) { index, item in
                                    Button {
                                        app.activate(item)
                                    } label: {
                                        HStack(spacing: 9) {
                                            Image(systemName: item.icon)
                                                .font(.system(size: 14, weight: .medium))
                                                .foregroundStyle(Theme.accent)
                                                .frame(width: 18)
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(item.title)
                                                    .font(Typeface.ui)
                                                    .foregroundStyle(Theme.ink)
                                                    .lineLimit(1)
                                                Text(item.subtitle)
                                                    .font(Typeface.micro)
                                                    .foregroundStyle(Theme.muted)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                            Text(label(for: item.kind))
                                                .font(Typeface.micro)
                                                .foregroundStyle(Theme.muted)
                                        }
                                        .padding(.horizontal, 12)
                                        .frame(height: 44)
                                        .background(
                                            hoveringItem == item.id
                                                ? Theme.hover.opacity(0.6)
                                                : (selectedIndex == index ? Theme.accent.opacity(0.08) : .clear)
                                        )
                                        .overlay(alignment: .leading) {
                                            if selectedIndex == index {
                                                Capsule()
                                                    .fill(Theme.accent)
                                                    .frame(width: 2)
                                                    .padding(.vertical, 8)
                                                    .padding(.leading, 3)
                                                    .accessibilityHidden(true)
                                            }
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .focusRing().actionTarget()
                                    .onHover { inside in
                                        hoveringItem = inside ? item.id : nil
                                        if inside {
                                            keyboardNavigating = false
                                            selectedIndex = index
                                        }
                                    }
                                    .animation(Motion.fade, value: hoveringItem)
                                    .accessibilityLabel("\(item.title), \(label(for: item.kind))")
                                    .accessibilityAddTraits(selectedIndex == index ? .isSelected : [])
                                    .id(item.id)
                                }
                            }
                        }
                        .purpleScrollBar()
                    }
                    .frame(maxHeight: 360)
                    .scrollIndicators(.hidden)
                    .onChange(of: selectedIndex) { _, index in
                        guard keyboardNavigating, results.indices.contains(index) else { return }
                        proxy.scrollTo(results[index].id, anchor: .center)
                    }
                }
            }
            .frame(width: 640)
            .glassSurface(radius: Radius.lg, material: .popover, castsShadow: true)
            .accessibilityAddTraits(.isModal)
            .onAppear {
                focused = true
                selectedIndex = 0
            }
            .onChange(of: query) { _, _ in selectedIndex = 0 }
            .onChange(of: filter) { _, _ in selectedIndex = 0 }
            .onChange(of: results.count) { _, count in
                selectedIndex = min(selectedIndex, max(0, count - 1))
            }
            .onExitCommand { app.paletteOpen = false }
        }
    }

    private func matches(_ item: PaletteItem, filter: PaletteFilter) -> Bool {
        switch filter {
        case .all: true
        case .sessions: item.kind == .session
        case .devices: item.kind == .device
        case .lessons: item.kind == .lesson
        case .code: item.kind == .file
        }
    }

    private func label(for kind: PaletteKind) -> String {
        switch kind {
        case .tab: "tab"
        case .session: "session"
        case .tool: "tool"
        case .skill: "skill"
        case .lesson: "lesson"
        case .device: "device"
        case .file: "file"
        }
    }
}

// MARK: - MCP add

struct MCPAddSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var transport = "stdio"
    @State private var command = ""
    @State private var url = ""
    @State private var error: String?

    private var valid: Bool {
        !name.isEmpty && (transport == "stdio" ? !command.isEmpty : !url.isEmpty)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add MCP server")
                .font(Typeface.assistantHeading)
                .foregroundStyle(Theme.ink)

            field("Name", text: $name, placeholder: "filesystem")
            HStack {
                Text("Transport")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .frame(width: 70, alignment: .leading)
                Tabs(
                    selection: $transport,
                    options: [("stdio", "stdio"), ("http", "http")]
                )
                .frame(width: 160)
                .accessibilityLabel("Transport")
            }
            if transport == "stdio" {
                field("Command", text: $command, placeholder: "npx @modelcontextprotocol/server-filesystem")
            } else {
                field("URL", text: $url, placeholder: "http://127.0.0.1:7801/mcp")
            }

            if let error {
                Text(error)
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.ink)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .controlSize(.large)
                    .keyboardShortcut(.cancelAction)
                Button("Add") {
                    Task {
                        do {
                            try await app.client.createMCP(
                                name: name,
                                transport: transport,
                                command: command,
                                url: url
                            )
                            app.mcpServers = try await app.client.fetchMCP()
                            dismiss()
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                }
                .controlSize(.large)
                .disabled(!valid)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 500)
        .background(GlassWindowBackground())
    }

    private func field(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        HStack {
            Text(label)
                .font(Typeface.micro)
                .foregroundStyle(Theme.muted)
                .frame(width: 70, alignment: .leading)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(Typeface.mono)
                .accessibilityLabel(label)
                .fieldStyle()
        }
    }
}

// MARK: - Artifact

struct ArtifactSheet: View {
    let artifact: ArtifactItem
    @Environment(\.dismiss) private var dismiss
    @State private var mode: ArtifactMode = .preview

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "doc.text")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(artifact.name)
                        .font(Typeface.uiMedium)
                        .foregroundStyle(Theme.ink)
                    Text("\(artifact.kind) · \(artifact.language)")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                }
                Spacer()

                Tabs(selection: $mode, options: [(.preview, "Preview"), (.code, "Code")])

                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(artifact.detail, forType: .string)
                }
                .font(Typeface.micro)
                .foregroundStyle(Theme.accent)
                .buttonStyle(.plain)
                .focusRing().actionTarget()

                ChromeIconButton(system: "xmark", help: "Close artifact", size: 24) { dismiss() }
            }
            .padding(.horizontal, 16)
            .frame(height: 56)

            Separator()

            ScrollView {
                Group {
                    if mode == .preview && artifact.language == "markdown" {
                        MarkdownView(text: artifact.detail)
                    } else {
                        Text(artifact.detail)
                            .font(Typeface.mono)
                            .foregroundStyle(Theme.bodyText)
                            .lineSpacing(Typeface.monoLineSpacing)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(18)
                .purpleScrollBar()
            }
            .scrollIndicators(.hidden)
        }
        .frame(width: 680, height: 560)
        .background(GlassWindowBackground())
    }

}

private enum ArtifactMode: Hashable { case preview, code }

// MARK: - Quick entry

struct QuickEntryView: View {
    var onSubmit: (String) -> Void
    var onClose: () -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            LogoMark(size: 24)
            TextField("Ask APRIL…", text: $text)
                .textFieldStyle(.plain)
                .font(Typeface.prompt)
                .accessibilityLabel("Ask APRIL")
                .focused($focused)
                .onSubmit {
                    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !value.isEmpty else { return }
                    onSubmit(value)
                    text = ""
                }
            Kbd(keys: "↵")
        }
        .padding(.horizontal, 16)
        .frame(height: 64)
        .glassSurface(
            radius: Radius.lg,
            material: .hudWindow,
            blendingMode: .behindWindow,
            castsShadow: true
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.8), lineWidth: 0.9)
        )
        .padding(4)
        .onAppear { focused = true }
        .onExitCommand { onClose() }
    }
}

@MainActor
final class QuickEntryPanelController {
    static let shared = QuickEntryPanelController()

    private var panel: QuickEntryPanel?
    private var app: AppState?
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    func install(app: AppState) {
        self.app = app
        registerHotKey()
    }

    func toggle() {
        guard app != nil else { return }
        if let panel, panel.isVisible {
            hide()
        } else {
            show()
        }
    }

    private func show() {
        guard let app else { return }
        let panel = panel ?? makePanel(app: app)
        self.panel = panel
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(
                NSPoint(
                    x: screen.midX - panel.frame.width / 2,
                    y: screen.minY + screen.height * 0.68
                )
            )
        } else {
            panel.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func hide() {
        panel?.orderOut(nil)
    }

    private func makePanel(app: AppState) -> QuickEntryPanel {
        let panel = QuickEntryPanel(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 78),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.becomesKeyOnlyIfNeeded = true

        let host = NSHostingView(
            rootView: QuickEntryView(
                onSubmit: { [weak self] text in
                    self?.app?.submit(text)
                    self?.hide()
                    for window in NSApp.windows where !(window is QuickEntryPanel) {
                        window.makeKeyAndOrderFront(nil)
                    }
                },
                onClose: { [weak self] in self?.hide() }
            )
            .environment(app)
        )
        host.frame = NSRect(x: 0, y: 0, width: 620, height: 78)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        return panel
    }

    private func registerHotKey() {
        let hotKey = EventHotKeyID(signature: OSType(0x4150524C), id: 1)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(optionKey),
            hotKey,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        guard status == noErr else { return }
        hotKeyRef = ref

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let handler: EventHandlerUPP = { _, event, refcon in
            guard let event, let refcon else { return noErr }
            var received = EventHotKeyID(signature: 0, id: 0)
            GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &received
            )
            if received.id == 1 {
                let controller = Unmanaged<QuickEntryPanelController>
                    .fromOpaque(refcon)
                    .takeUnretainedValue()
                MainActor.assumeIsolated {
                    controller.toggle()
                }
            }
            return noErr
        }
        InstallEventHandler(
            GetApplicationEventTarget(),
            handler,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &handlerRef
        )
    }
}

final class QuickEntryPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// MARK: - Limb registration

/// The Body rail's "+" opens this sheet; the form no longer lives in the tab.
struct LimbRegisterSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var transport = "http"
    @State private var address = ""
    @State private var busy = false
    @State private var notice: String?
    @State private var noticeIsError = false

    private var canSubmit: Bool {
        app.runtime.isLive
            && !busy
            && !name.trimmingCharacters(in: .whitespaces).isEmpty
            && !address.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Register a limb")
                .font(Typeface.assistantHeading)
                .foregroundStyle(Theme.ink)

            HStack(spacing: 8) {
                TextField("Name", text: $name)
                    .textFieldStyle(.plain)
                    .fieldStyle()
                    .frame(maxWidth: 220)
                    .accessibilityLabel("Limb name")

                Picker("Transport", selection: $transport) {
                    Text("HTTP").tag("http")
                    Text("Serial").tag("serial")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 140)
            }

            HStack(spacing: 8) {
                TextField(
                    transport == "http" ? "http://192.168.1.42/" : "/dev/cu.usbmodem1101",
                    text: $address
                )
                .textFieldStyle(.plain)
                .fieldStyle()
                .accessibilityLabel("Limb address")

                AprilButton(
                    variant: .primary,
                    size: .sm,
                    title: busy ? "Adding…" : "Add limb",
                    systemImage: "plus",
                    isDisabled: !canSubmit
                ) {
                    Task { await register() }
                }
            }

            if transport == "serial" {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(
                            app.serialPorts.isEmpty
                                ? "No USB tty detected — plug the board in, then refresh."
                                : "Detected ports"
                        )
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                        Spacer()
                        Button("Refresh") {
                            Task { await app.refreshLimbs() }
                        }
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.accent)
                        .buttonStyle(.plain)
                        .focusRing().actionTarget()
                        .disabled(!app.runtime.isLive)
                    }
                    ForEach(app.serialPorts, id: \.self) { port in
                        Button {
                            address = port
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "cable.connector")
                                    .font(.system(size: 11, weight: .medium))
                                Text(port)
                                    .font(Typeface.micro)
                            }
                            .foregroundStyle(Theme.bodyText)
                            .padding(.horizontal, 8)
                            .frame(height: Control.xs)
                            .background(
                                RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                                    .fill(Theme.pill)
                            )
                        }
                        .buttonStyle(.plain)
                        .focusRing().actionTarget()
                        .help("Use \(port)")
                    }
                }
            }

            if !app.runtime.isLive {
                Text("Demo mode: start the Python runtime to register a limb.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            } else if let notice {
                Text(notice)
                    .font(Typeface.micro)
                    .foregroundStyle(noticeIsError ? Theme.ink : Theme.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .controlSize(.large)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 560)
        .background(GlassWindowBackground())
        .onChange(of: transport) { _, value in
            guard value == "serial",
                  address.isEmpty || address.hasPrefix("http"),
                  let first = app.serialPorts.first
            else { return }
            address = first
        }
        .task { await app.refreshLimbs() }
    }

    private func register() async {
        busy = true
        notice = nil
        defer { busy = false }
        let wanted = name.trimmingCharacters(in: .whitespaces)
        if let error = await app.registerLimb(
            name: wanted,
            transport: transport,
            address: address.trimmingCharacters(in: .whitespaces)
        ) {
            notice = error
            noticeIsError = true
            return
        }
        name = ""
        address = ""
        noticeIsError = false
        guard let added = app.devices.first(where: { $0.name == wanted }) else {
            notice = "Registered \(wanted)."
            app.bodyPane = app.devices.first?.id
            return
        }
        app.bodyPane = added.id
        notice = "Registered \(added.name). Probing…"
        await app.probeLimb(id: added.id)
        let online = app.devices.first { $0.id == added.id }?.online ?? false
        notice = online
            ? "\(added.name) answered."
            : "\(added.name) saved, but it did not answer — check the address."
    }
}

/// The `question` tool's sheet: an ask raised mid-turn, answered out of band.
struct QuestionSheet: View {
    @Environment(AppState.self) private var app
    let question: RuntimeQuestion

    @State private var text = ""
    @FocusState private var fieldFocused: Bool

    private var selected: Set<String> {
        Set(
            text.split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        )
    }

    private var trimmed: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !question.header.isEmpty {
                Text(question.header)
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            }

            Text(question.question)
                .font(Typeface.assistantHeading)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)

            if !question.options.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(question.options) { option in
                        Button {
                            choose(option)
                        } label: {
                            HStack(alignment: .top, spacing: 8) {
                                Image(
                                    systemName: selected.contains(option.label)
                                        ? "checkmark.circle.fill"
                                        : "circle"
                                )
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(
                                    selected.contains(option.label)
                                        ? Theme.accent
                                        : Theme.muted
                                )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(option.label)
                                        .font(Typeface.ui)
                                        .foregroundStyle(Theme.ink)
                                    if !option.description.isEmpty {
                                        Text(option.description)
                                            .font(Typeface.micro)
                                            .foregroundStyle(Theme.muted)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .focusRing().actionTarget()
                    }
                }
            }

            TextField("Type an answer", text: $text)
                .textFieldStyle(.plain)
                .fieldStyle()
                .focused($fieldFocused)
                .accessibilityLabel("Answer")

            HStack(spacing: 8) {
                Button("Skip") { app.answerQuestion("") }
                    .controlSize(.large)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                AprilButton(
                    variant: .primary,
                    size: .sm,
                    title: "Answer",
                    systemImage: "arrow.up",
                    isDisabled: trimmed.isEmpty
                ) {
                    app.answerQuestion(trimmed)
                }
            }
        }
        .padding(24)
        .frame(width: 520)
        .background(GlassWindowBackground())
        .onAppear { fieldFocused = question.options.isEmpty }
    }

    private func choose(_ option: RuntimeQuestion.Option) {
        guard question.multiple else {
            text = option.label
            return
        }
        var parts = selected
        if parts.contains(option.label) {
            parts.remove(option.label)
        } else {
            parts.insert(option.label)
        }
        text = parts.sorted().joined(separator: ", ")
    }
}
