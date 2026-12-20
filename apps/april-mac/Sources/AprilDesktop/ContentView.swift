import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        @Bindable var app = app
        ZStack(alignment: .topTrailing) {
            HStack(spacing: 0) {
                if app.settingsOpen {
                    SettingsView()
                } else {
                    if app.sidebarVisible {
                        SidebarView()
                            .transition(.move(edge: .leading))
                    }

                    ContentPanel(title: panelTitle) {
                        workspace
                    }
                }
            }

            if app.paletteOpen {
                PaletteOverlay()
            }
        }
        .background {
            ZStack {
                if reduceTransparency {
                    Theme.canvas
                } else {
                    // Behind-window vibrancy: the window is non-opaque, so the
                    // sidebar samples the desktop and the apps behind APRIL.
                    VisualEffectView(
                        material: .underWindowBackground,
                        blendingMode: .behindWindow
                    )
                    Theme.windowGlass
                    RadialGradient(
                        colors: [Color.white.opacity(0.055), .clear],
                        center: .topLeading,
                        startRadius: 0,
                        endRadius: 900
                    )
                    RadialGradient(
                        colors: [Color.white.opacity(0.035), .clear],
                        center: .bottomTrailing,
                        startRadius: 0,
                        endRadius: 800
                    )
                }
            }
            .ignoresSafeArea()
        }
        .ignoresSafeArea(.container, edges: .top)
        .sheet(isPresented: $app.mcpAddOpen) {
            MCPAddSheet()
                .environment(app)
                .presentationBackground(.clear)
        }
        .sheet(isPresented: $app.limbRegisterOpen) {
            LimbRegisterSheet()
                .environment(app)
                .presentationBackground(.clear)
        }
        .sheet(item: $app.selectedArtifact) { artifact in
            ArtifactSheet(artifact: artifact)
                .environment(app)
                .presentationBackground(.clear)
        }
        .sheet(item: $app.pendingQuestion) { question in
            QuestionSheet(question: question)
                .environment(app)
                .presentationBackground(.clear)
        }
        .alert(codePromptTitle, isPresented: codePromptPresented) {
            TextField("Name", text: $app.codePromptText)
                .onSubmit { app.commitCodePrompt() }
            Button(codePromptAction) { app.commitCodePrompt() }
            Button("Cancel", role: .cancel) {
                app.codePrompt = nil
                app.codePromptText = ""
            }
        } message: {
            Text("A name cannot contain slashes.")
        }
        .confirmationDialog(
            "Move “\(codeDeleteName)” to Trash?",
            isPresented: codeDeletePresented
        ) {
            Button("Move to Trash", role: .destructive) { app.commitCodeDelete() }
            Button("Cancel", role: .cancel) { app.codeDeleteTarget = nil }
        } message: {
            Text("It goes to the macOS Trash and can be put back.")
        }
        .task { await app.boot() }
    }

    private var panelTitle: String {
        if app.tab == .task {
            return app.savedSessions.first { $0.id == app.activeSessionID }?.title
                ?? (app.messages.isEmpty ? "New task" : "Task")
        }
        return app.tab.title
    }

    private var codePromptPresented: Binding<Bool> {
        Binding(
            get: { app.codePrompt != nil },
            set: { if !$0 { app.codePrompt = nil } }
        )
    }

    private var codePromptTitle: String {
        let folder = app.codeFolderPath()
        switch app.codePrompt {
        case .newFile: return folder.isEmpty ? "New file" : "New file in \(folder)"
        case .newFolder: return folder.isEmpty ? "New folder" : "New folder in \(folder)"
        case .rename: return "Rename \((app.codePromptTarget as NSString).lastPathComponent)"
        case nil: return ""
        }
    }

    private var codePromptAction: String {
        app.codePrompt == .rename ? "Rename" : "Create"
    }

    private var codeDeletePresented: Binding<Bool> {
        Binding(
            get: { app.codeDeleteTarget != nil },
            set: { if !$0 { app.codeDeleteTarget = nil } }
        )
    }

    private var codeDeleteName: String {
        guard let path = app.codeDeleteTarget else { return "" }
        return (path as NSString).lastPathComponent
    }

    @ViewBuilder
    private var workspace: some View {
        switch app.tab {
        case .task:
            TaskView()
        case .dashboard:
            DashboardView()
        case .learning:
            LearningTabView()
        case .code:
            CodeTabView()
        case .model:
            ModelTabView()
        }
    }
}

/// ZCode's inset content sheet: window background around a rounded panel, a
/// quiet top bar with the utilities, and the live log docked inside the sheet.
struct ContentPanel<Content: View>: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(title)
                    .font(Typeface.uiMedium)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(title)
                Spacer(minLength: 8)
                PanelUtilities()
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .frame(height: 44)

            // Failed actions have to be visible: lastError is written across
            // the client and this strip is the one place that reads it.
            if let error = app.lastError {
                errorStrip(error)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            ZStack(alignment: .trailing) {
                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()

                if app.logsOpen {
                    LiveLogSidebar()
                        .transition(.move(edge: .trailing))
                        .zIndex(2)
                }
            }
        }
        .animation(Motion.enabled(Motion.fade, reduce: reduceMotion), value: app.lastError)
        .background(Theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.5)
        }
        .padding(.top, 8)
        .padding(.trailing, 8)
        .padding(.bottom, 8)
    }

    /// The app's own error card anatomy, one row tall: ink weight carries the
    /// warning, never a second hue. Dismissal clears the state, not the record —
    /// the live log keeps the event.
    private func errorStrip(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.ink)
                .padding(.top, 1)
            Text(text)
                .font(Typeface.micro)
                .foregroundStyle(Theme.bodyText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            Button("Dismiss") { app.lastError = nil }
                .font(Typeface.micro)
                .foregroundStyle(Theme.accent)
                .buttonStyle(.plain)
                .focusRing().actionTarget()
                .accessibilityLabel("Dismiss error")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .cardSurface(radius: Radius.sm, border: Theme.ink.opacity(0.5), lineWidth: 1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Runtime error")
    }
}
