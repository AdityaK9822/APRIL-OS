import SwiftUI

// MARK: - Settings

struct SettingsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var portText = ""
    @State private var provider = "openrouter"
    @State private var baseURL = ""
    @State private var model = ""
    @State private var apiKey = ""
    @State private var saveNote: String?
    @State private var saving = false
    @State private var testResult: [String: String] = [:]
    @State private var skillQuery = ""
    @State private var skillDetails: SkillItem?
    @State private var toolQuery = ""
    @State private var mcpQuery = ""
    @State private var collapsedToolGroups: Set<String> = []
    @State private var mcpDeleteTarget: MCPServerItem?

    private let providers = [
        ProviderOption(id: "openrouter", name: "OpenRouter", host: "openrouter.ai", icon: "network"),
        ProviderOption(id: "ollama", name: "Ollama", host: "localhost:11434", icon: "desktopcomputer"),
        ProviderOption(id: "openai", name: "OpenAI", host: "api.openai.com", icon: "sparkles"),
        ProviderOption(id: "custom", name: "Custom", host: "custom endpoint", icon: "slider.horizontal.3"),
    ]

    private let shortcutGroups: [(String, [(String, String)])] = [
        ("General", [
            ("New task", "⌘N"),
            ("Quick search", "⌘K"),
            ("Settings", "⌘,"),
            ("Toggle sidebar", "⌘\\"),
            ("Toggle live logs", "⌘I"),
            ("Quick Entry", "⌥Space"),
        ]),
        ("Sections", [
            ("New task", "⌘1"),
            ("Dashboard", "⌘2"),
            ("Learning", "⌘3"),
            ("Code", "⌘4"),
        ]),
        ("Composer", [
            ("Send", "⏎"),
            ("New line", "⇧⏎"),
            ("Queue for next turn", "⌘⏎"),
            ("Dismiss", "esc"),
        ]),
        ("Palette", [
            ("Move selection", "↑ ↓"),
            ("Open", "⏎"),
            ("Close", "esc"),
        ]),
        ("Code", [
            ("New file", "⇧⌘N"),
            ("Save", "⌘S"),
            ("Cut file", "⌥⌘X"),
            ("Copy file", "⌥⌘C"),
            ("Paste file", "⌥⌘V"),
            ("Code assistant", "⌥⌘I"),
            ("Editor text larger", "⌘="),
            ("Editor text smaller", "⌘-"),
            ("Editor text reset", "⌘0"),
        ]),
    ]

    private var dirty: Bool {
        provider != presetName(app.llm)
            || baseURL != app.llm.baseURL
            || model != app.llm.model
            || !apiKey.isEmpty
    }

    private var urlValid: Bool {
        baseURL.hasPrefix("http://") || baseURL.hasPrefix("https://")
    }

    private var canSave: Bool {
        app.runtime.isLive
            && dirty
            && urlValid
            && !model.trimmingCharacters(in: .whitespaces).isEmpty
            && !saving
    }

    private var validPort: Bool {
        guard let port = Int(portText) else { return false }
        return (1...65535).contains(port)
    }

    private var filteredSkills: [SkillItem] {
        let query = skillQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return app.skills }
        return app.skills.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.description.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar

            ContentPanel(title: "Settings / \(app.settingsPage.title)") {
                VStack(spacing: 0) {
                    PageHeader(title: app.settingsPage.title)
                        .frame(maxWidth: 760, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.horizontal, 28)
                        .padding(.top, 18)
                        .padding(.bottom, 6)

                    pageBody
                        .id(app.settingsPage)
                        .transition(.opacity)
                        .animation(
                            Motion.enabled(Motion.fade, reduce: reduceMotion),
                            value: app.settingsPage
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onAppear(perform: seed)
        .sheet(item: $skillDetails) { skill in
            SkillDescriptionSheet(skill: skill)
                .presentationBackground(.clear)
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        Sidebar(width: 240, showsHeader: false) {
            EmptyView()
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    WindowControls()
                    Spacer()
                }
                .padding(.leading, 14)
                .frame(height: 44)

                backRow

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(SettingsGroup.allCases) { group in
                            VStack(alignment: .leading, spacing: 1) {
                                MicroLabel(text: group.title)
                                    .padding(.horizontal, 10)
                                    .padding(.top, 14)
                                    .padding(.bottom, 4)
                                    .accessibilityAddTraits(.isHeader)

                                ForEach(SettingsPage.allCases.filter { $0.group == group }) { page in
                                    pageRow(page)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                    .purpleScrollBar()
                }
                .frame(maxHeight: .infinity)
                .scrollIndicators(.hidden)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        } footer: {
            statusFooter
        }
    }

    private var backRow: some View {
        SourceRow(selected: false) {
            app.closeSettings()
        } content: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.left")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.bodyText)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                Text("Back to task")
                    .font(Typeface.ui)
                    .foregroundStyle(Theme.bodyText)
                Spacer()
            }
            .frame(height: 32)
        }
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .padding(.bottom, 2)
        .help("Back to task  ⌘,")
    }

    private func pageRow(_ page: SettingsPage) -> some View {
        let selected = app.settingsPage == page
        return SourceRow(selected: selected) {
            app.settingsPage = page
        } content: {
            HStack(spacing: 9) {
                Image(systemName: page.icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(selected ? Theme.accent : Theme.muted)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                Text(page.title)
                    .font(Typeface.ui)
                    .foregroundStyle(selected ? Theme.ink : Theme.bodyText)
                    .lineLimit(1)
                Spacer()
            }
            .frame(height: 30)
        }
        .help(page.title)
    }

    private var statusFooter: some View {
        VStack(alignment: .leading, spacing: 5) {
            Separator()

            HStack(spacing: 6) {
                LogoMark(size: 18)
                Text("APRIL")
                    .font(Typeface.uiMedium)
                    .foregroundStyle(Theme.ink)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.top, 2)

            HStack(spacing: 6) {
                StatusDot(color: app.runtime.isLive ? Theme.accent : Theme.muted)
                Text(app.runtime.isLive ? "Live" : "Demo")
                    .font(Typeface.micro)
                    .foregroundStyle(app.runtime.isLive ? Theme.accent : Theme.muted)
                Spacer()
            }
            .padding(.horizontal, 12)

            Text(app.endpoint)
                .font(Typeface.meta)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 12)
        }
        .padding(.top, 8)
        .padding(.bottom, 10)
        .accessibilityElement(children: .combine)
    }

    // MARK: Pages

    @ViewBuilder
    private var pageBody: some View {
        switch app.settingsPage {
        case .general:
            scrollingPage { generalPage }
        case .appearance:
            scrollingPage { appearancePage }
        case .model:
            scrollingPage { modelPage }
        case .shortcuts:
            scrollingPage { shortcutsPage }
        case .memory:
            memoryPage
        case .body:
            bodyPage
        case .skills:
            skillsPage
        case .plugins:
            pluginsPage
        case .mcp:
            scrollingPage { mcpPage }
        case .subagents:
            shellPage(
                icon: "person.2",
                title: "No subagents yet",
                detail: "This page will list subagent profiles when the client exposes them."
            )
        case .commands:
            shellPage(
                icon: "terminal",
                title: "No commands yet",
                detail: "Local commands run from the composer. A command editor is not wired."
            )
        case .hooks:
            shellPage(
                icon: "arrow.triangle.branch",
                title: "No hooks yet",
                detail: "Hook configuration is not wired in this client."
            )
        case .usage:
            shellPage(
                icon: "chart.bar",
                title: "Usage stats are not wired here yet",
                detail: "Token and cost usage stays in the live log for now."
            )
        case .archive:
            shellPage(
                icon: "archivebox",
                title: "Archive management is not wired here yet",
                detail: "Archived tasks stay visible in the sidebar’s Archived group."
            )
        }
    }

    private func scrollingPage<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                content()
            }
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(24)
            .purpleScrollBar()
        }
        .defaultScrollAnchor(.top)
        .scrollIndicators(.hidden)
    }

    private func shellPage(icon: String, title: String, detail: String) -> some View {
        scrollingPage {
            SettingsCard(title: "Coming later") {
                EmptyState(icon: icon, title: title, detail: detail)
            }
        }
    }

    // MARK: General

    private var generalPage: some View {
        SettingsCard(title: "Runtime bridge") {
            SettingsField(label: "FastAPI port") {
                HStack(spacing: 8) {
                    HStack(spacing: 0) {
                        Text("127.0.0.1:")
                            .font(Typeface.mono)
                            .foregroundStyle(Theme.muted)
                            .fixedSize()
                        TextField("8000", text: $portText)
                            .textFieldStyle(.plain)
                            .font(Typeface.mono)
                            .foregroundStyle(Theme.ink)
                            .accessibilityLabel("API port")
                            .padding(.leading, 6)
                    }
                    .fieldStyle()
                    .frame(width: 210)
                    AprilButton(
                        variant: .outline,
                        size: .md,
                        title: "Reconnect",
                        isDisabled: !validPort
                    ) {
                        guard let port = Int(portText), (1...65535).contains(port) else { return }
                        app.client.port = port
                        app.endpoint = "127.0.0.1:\(port)"
                        Task { await app.reconnect() }
                    }
                    Spacer()
                }
            }

            SettingsField(label: "Start the front door") {
                HStack(spacing: 10) {
                    Text("python3 -m april.cli.main --api")
                        .font(Typeface.mono)
                        .foregroundStyle(Theme.bodyText)
                        .textSelection(.enabled)
                    Spacer()
                    Button {
                        app.copy("python3 -m april.cli.main --api")
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.muted)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(TactileButtonStyle())
                    .focusRing().actionTarget()
                    .help("Copy command")
                    .accessibilityLabel("Copy start command")
                }
                .padding(.horizontal, 12)
                .frame(height: Control.md)
                .cardSurface(fill: Theme.pill)
            }
        }
    }

    // MARK: Appearance

    private var appearancePage: some View {
        SettingsCard(title: "Appearance") {
            Tabs(
                selection: Binding(
                    get: { app.themeMode },
                    set: { app.setTheme($0) }
                ),
                options: ThemeMode.allCases.map { ($0, $0.label) }
            )
            .frame(maxWidth: 240, alignment: .leading)
            .accessibilityLabel("Appearance")
        }
    }

    // MARK: Model

    private var modelPage: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsCard(title: "Model provider") {
                MicroLabel(text: "Provider")
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 10),
                        GridItem(.flexible(), spacing: 10),
                    ],
                    spacing: 10
                ) {
                    ForEach(providers) { option in
                        ProviderTile(option: option, selected: provider == option.id) {
                            provider = option.id
                            applyPreset(option.id)
                            saveNote = nil
                        }
                    }
                }
                .animation(Motion.enabled(Motion.fade, reduce: reduceMotion), value: provider)

                SettingsField(
                    label: "Base URL",
                    hint: urlValid ? nil : "Must start with http:// or https://."
                ) {
                    TextField("https://openrouter.ai/api/v1", text: $baseURL)
                        .textFieldStyle(.plain)
                        .font(Typeface.mono)
                        .foregroundStyle(Theme.ink)
                        .accessibilityLabel("Provider base URL")
                        .fieldStyle()
                }

                SettingsField(label: "Model") {
                    TextField("provider/model-id", text: $model)
                        .textFieldStyle(.plain)
                        .font(Typeface.mono)
                        .foregroundStyle(Theme.ink)
                        .accessibilityLabel("Model")
                        .fieldStyle()
                }

                SettingsField(
                    label: "API key",
                    hint: app.llm.keySet
                        ? "A key is stored. Leave this blank to keep it."
                        : "Stored in .env; never shown again."
                ) {
                    HStack(spacing: 8) {
                        SecureField("sk-…", text: $apiKey)
                            .textFieldStyle(.plain)
                            .font(Typeface.mono)
                            .foregroundStyle(Theme.ink)
                            .accessibilityLabel("API key")
                            .fieldStyle()
                        if app.llm.keySet {
                            Badge(text: "key set", variant: .primary)
                        }
                    }
                }

                HStack(spacing: 10) {
                    AprilButton(
                        variant: .primary,
                        size: .md,
                        title: saving ? "Saving…" : "Save provider",
                        isDisabled: !canSave
                    ) {
                        save()
                    }
                    if let saveNote, saveNote.hasPrefix("Could not") {
                        HStack(spacing: 5) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.system(size: 12, weight: .medium))
                            Text(saveNote)
                                .font(Typeface.micro)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .foregroundStyle(Theme.bodyText)
                        .transition(.opacity)
                    } else if dirty {
                        Text("Unsaved changes")
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                            .transition(.opacity)
                    } else if let saveNote {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.circle")
                                .font(.system(size: 12, weight: .medium))
                            Text(saveNote)
                                .font(Typeface.micro)
                        }
                        .foregroundStyle(Theme.bodyText)
                        .transition(.opacity)
                    }
                    Spacer()
                }
                .padding(.top, 2)
                .animation(Motion.enabled(Motion.fade, reduce: reduceMotion), value: saveNote)
                .animation(Motion.enabled(Motion.fade, reduce: reduceMotion), value: dirty)
            }

            Callout(
                icon: "lock",
                title: "Local only",
                detail: "The key travels only to 127.0.0.1 and is written to the runtime's .env. The app never displays it back.",
                fill: Theme.card
            )
        }
    }

    // MARK: Keyboard shortcuts

    private var shortcutsPage: some View {
        SettingsCard(title: "Keyboard shortcuts") {
            ForEach(Array(shortcutGroups.enumerated()), id: \.offset) { index, group in
                VStack(alignment: .leading, spacing: 6) {
                    MicroLabel(text: group.0)
                        .accessibilityAddTraits(.isHeader)

                    ForEach(Array(group.1.enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 10) {
                            Text(row.0)
                                .font(Typeface.ui)
                                .foregroundStyle(Theme.bodyText)
                            Spacer(minLength: 8)
                            Kbd(keys: row.1)
                        }
                        .frame(minHeight: 26)
                    }
                }

                if index < shortcutGroups.count - 1 {
                    Separator()
                }
            }
        }
    }

    // MARK: Memory & Persona

    private var memoryPage: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Passive learning")
                        .font(Typeface.uiMedium)
                        .foregroundStyle(Theme.ink)
                    Text("Learn from admitted turns in the background. Off by default.")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 8)
                Toggle(
                    "Passive learning",
                    isOn: Binding(
                        get: { app.passiveLearning },
                        set: { (value: Bool) in app.setPassiveLearning(value) }
                    )
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Theme.accent)
                .accessibilityLabel("Passive learning")
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)

            Separator()

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Card {
                        MemoryRail()
                    }
                    MemoryDetail()
                }
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(24)
                .purpleScrollBar()
            }
            .defaultScrollAnchor(.top)
            .scrollIndicators(.hidden)
        }
    }

    // MARK: Body

    private var bodyPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Card {
                    BodyRail()
                }
                BodyDetail()
            }
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(24)
            .purpleScrollBar()
        }
        .defaultScrollAnchor(.top)
        .scrollIndicators(.hidden)
        .task { await app.probeAllLimbs() }
    }

    // MARK: Skills

    private var skillsPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    skillPill(icon: "desktopcomputer", text: "This computer")
                    skillPill(text: "Skills \(app.skills.count)")
                    Spacer(minLength: 12)
                    searchField("Search skills", text: $skillQuery)
                }

                Text("Installed \(filteredSkills.count)")
                    .font(Typeface.uiMedium)
                    .foregroundStyle(Theme.ink)
                    .padding(.top, 4)

                VStack(spacing: 0) {
                    if filteredSkills.isEmpty {
                        Text(app.skills.isEmpty ? "No skills discovered" : "No skills match")
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity, minHeight: 64)
                    } else {
                        ForEach(Array(filteredSkills.enumerated()), id: \.element.id) { index, skill in
                            skillRow(skill)
                            if index < filteredSkills.count - 1 {
                                Separator(color: Theme.hairline.opacity(0.6))
                            }
                        }
                    }
                }
                .cardSurface(radius: Radius.lg, fill: Theme.card)
            }
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(24)
            .purpleScrollBar()
        }
        .defaultScrollAnchor(.top)
        .scrollIndicators(.hidden)
    }

    private func skillPill(icon: String? = nil, text: String) -> some View {
        HStack(spacing: 5) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(Typeface.micro)
                .foregroundStyle(Theme.bodyText)
        }
        .padding(.horizontal, 9)
        .frame(height: 28)
        .background(Capsule().fill(Theme.pill))
    }

    private func searchField(_ placeholder: String, text: Binding<String>) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(Theme.muted)
                .accessibilityHidden(true)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(Typeface.meta)
                .foregroundStyle(Theme.bodyText)
                .accessibilityLabel(placeholder)
        }
        .padding(.horizontal, 10)
        .frame(width: 240)
        .fieldStyle(height: 30)
    }

    private func skillRow(_ skill: SkillItem) -> some View {
        HStack(spacing: 12) {
            Button {
                skillDetails = skill
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(skill.enabled ? Theme.accent : Theme.muted)
                        .frame(width: 30, height: 30)
                        .background(
                            RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                                .fill(Theme.pill)
                        )
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(skill.name)
                            .font(Typeface.uiMedium)
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                        Text(skill.description)
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusRing().actionTarget()
            .help("Show description")

            Toggle(
                "",
                isOn: Binding(
                    get: { skill.enabled },
                    set: { app.setSkillEnabled(skill, $0) }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .tint(Theme.accent)
            .accessibilityLabel("Enable \(skill.name)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .opacity(skill.enabled ? 1 : 0.6)
    }

    // MARK: Plugins

    private var pluginsPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    skillPill(icon: "puzzlepiece.extension", text: "This computer")
                    skillPill(text: "Tools \(app.tools.count)")
                    Spacer(minLength: 12)
                    searchField("Search tools", text: $toolQuery)
                }

                if app.tools.isEmpty {
                    Text("No builtin tools reported")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .cardSurface(radius: Radius.lg, fill: Theme.card)
                } else if filteredToolGroups.isEmpty {
                    Text("No tools match")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .cardSurface(radius: Radius.lg, fill: Theme.card)
                } else {
                    ForEach(filteredToolGroups, id: \.0) { source, tools in
                        VStack(alignment: .leading, spacing: 8) {
                            Button {
                                if collapsedToolGroups.contains(source) {
                                    collapsedToolGroups.remove(source)
                                } else {
                                    collapsedToolGroups.insert(source)
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(
                                        systemName: toolGroupExpanded(source)
                                            ? "chevron.down"
                                            : "chevron.right"
                                    )
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Theme.muted)
                                    .frame(width: 12)
                                    .accessibilityHidden(true)
                                    Text(toolGroupTitle(source))
                                        .font(Typeface.uiMedium)
                                        .foregroundStyle(Theme.ink)
                                    Text("\(tools.count)")
                                        .font(Typeface.micro)
                                        .foregroundStyle(Theme.muted)
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .focusRing().actionTarget()
                            .accessibilityLabel("\(toolGroupTitle(source)), \(tools.count) tools")
                            .accessibilityValue(
                                toolGroupExpanded(source) ? "expanded" : "collapsed"
                            )

                            if toolGroupExpanded(source) {
                                VStack(spacing: 0) {
                                    ForEach(Array(tools.enumerated()), id: \.element.id) { index, tool in
                                        toolRow(tool)
                                        if index < tools.count - 1 {
                                            Separator(color: Theme.hairline.opacity(0.6))
                                        }
                                    }
                                }
                                .cardSurface(radius: Radius.lg, fill: Theme.card)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(24)
            .purpleScrollBar()
        }
        .defaultScrollAnchor(.top)
        .scrollIndicators(.hidden)
        .task { await app.refreshTools() }
    }

    private var filteredToolGroups: [(String, [ToolItem])] {
        let query = toolQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let matched = app.tools.filter {
            query.isEmpty
                || $0.name.localizedCaseInsensitiveContains(query)
                || $0.description.localizedCaseInsensitiveContains(query)
        }
        let grouped = Dictionary(grouping: matched, by: \.source)
        let order = ["builtin", "skills", "subagents", "mcp", "questions"]
        let keys = order.filter { grouped[$0] != nil }
            + grouped.keys.filter { !order.contains($0) }.sorted()
        return keys.map { ($0, grouped[$0] ?? []) }
    }

    private func toolGroupExpanded(_ source: String) -> Bool {
        !toolQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !collapsedToolGroups.contains(source)
    }

    private func toolGroupTitle(_ source: String) -> String {
        switch source {
        case "builtin": "Built-in tools"
        case "skills": "Skills"
        case "subagents": "Subagents"
        case "mcp": "MCP"
        case "questions": "Questions"
        default: source.capitalized
        }
    }

    private func toolGroupIcon(_ source: String) -> String {
        switch source {
        case "skills": "book.closed"
        case "subagents": "person.2"
        case "mcp": "server.rack"
        case "questions": "questionmark.bubble"
        default: "wrench.and.screwdriver"
        }
    }

    private func toolRow(_ tool: ToolItem) -> some View {
        HStack(spacing: 12) {
            Image(systemName: toolGroupIcon(tool.source))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(tool.enabled ? Theme.accent : Theme.muted)
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                        .fill(Theme.pill)
                )
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(tool.name)
                    .font(Typeface.uiMedium)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text(tool.description)
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Toggle(
                "",
                isOn: Binding(
                    get: { tool.enabled },
                    set: { app.setToolEnabled(tool, $0) }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .tint(Theme.accent)
            .accessibilityLabel("Enable \(tool.name)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .opacity(tool.enabled ? 1 : 0.6)
    }

    // MARK: MCP

    private var filteredMCPServers: [MCPServerItem] {
        let query = mcpQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return app.mcpServers }
        return app.mcpServers.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.url.localizedCaseInsensitiveContains(query)
                || $0.command.localizedCaseInsensitiveContains(query)
        }
    }

    private var mcpPage: some View {
        scrollingPage {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.muted)
                        TextField("Search MCP servers", text: $mcpQuery)
                            .textFieldStyle(.plain)
                            .font(Typeface.ui)
                            .accessibilityLabel("Search MCP servers")
                    }
                    .fieldStyle(height: 32)
                    .frame(maxWidth: 320)

                    Text("\(filteredMCPServers.count)")
                        .font(Typeface.meta)
                        .foregroundStyle(Theme.muted)

                    Spacer(minLength: 8)

                    AprilButton(
                        variant: .primary,
                        size: .sm,
                        title: "New",
                        systemImage: "plus",
                        isDisabled: !app.runtime.isLive
                    ) {
                        app.mcpAddOpen = true
                    }
                }

                if filteredMCPServers.isEmpty {
                    EmptyState(
                        icon: "server.rack",
                        title: app.mcpServers.isEmpty ? "No MCP servers" : "No matches",
                        detail: app.mcpServers.isEmpty
                            ? (app.runtime.isLive
                                ? "Add one to mount its tools."
                                : "Start the runtime to add servers.")
                            : "Try another name or URL."
                    )
                    .cardSurface(radius: Radius.md)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(filteredMCPServers.enumerated()), id: \.element.id) { index, server in
                            if index > 0 {
                                Separator()
                            }
                            mcpRow(server)
                        }
                    }
                    .cardSurface(radius: Radius.md)
                    .confirmationDialog(
                        "Delete “\(mcpDeleteTarget?.name ?? "")”?",
                        isPresented: Binding(
                            get: { mcpDeleteTarget != nil },
                            set: { if !$0 { mcpDeleteTarget = nil } }
                        )
                    ) {
                        Button("Delete server", role: .destructive) {
                            if let target = mcpDeleteTarget { delete(target) }
                            mcpDeleteTarget = nil
                        }
                        Button("Cancel", role: .cancel) { mcpDeleteTarget = nil }
                    } message: {
                        Text("Removes the registration; the server's tools stop being offered.")
                    }
                }
            }
        }
    }

    private func mcpRow(_ server: MCPServerItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Image(systemName: "server.rack")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.bodyText)
                    .frame(width: 34, height: 34)
                    .background(
                        RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                            .fill(Theme.canvas)
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(server.name)
                            .font(Typeface.uiMedium)
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                            .help(server.name)
                        Text(server.transport)
                            .font(Typeface.meta)
                            .foregroundStyle(Theme.muted)
                    }
                    Text(server.command.isEmpty ? server.url : server.command)
                        .font(Typeface.meta)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(server.command.isEmpty ? server.url : server.command)
                }

                Spacer(minLength: 8)

                Toggle(
                    "",
                    isOn: Binding(
                        get: { server.enabled },
                        set: { setMCP(server, enabled: $0) }
                    )
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Theme.accent)
                .accessibilityLabel("Enable \(server.name)")

                Menu {
                    Button("Test") { test(server) }
                    Button("Delete…", role: .destructive) { mcpDeleteTarget = server }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .focusRing()
                .accessibilityLabel("Actions for \(server.name)")
            }

            if let result = testResult[server.id] {
                Text(result)
                    .font(Typeface.meta)
                    .foregroundStyle(Theme.bodyText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 46)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .opacity(server.enabled ? 1 : 0.65)
    }

    private func setMCP(_ server: MCPServerItem, enabled: Bool) {
        Task {
            do {
                try await app.client.setMCPEnabled(id: server.id, enabled: enabled)
                app.mcpServers = try await app.client.fetchMCP()
            } catch {
                testResult[server.id] = error.localizedDescription
            }
        }
    }

    private func test(_ server: MCPServerItem) {
        Task {
            do {
                testResult[server.id] = try await app.client.testMCP(id: server.id)
            } catch {
                testResult[server.id] = error.localizedDescription
            }
        }
    }

    private func delete(_ server: MCPServerItem) {
        Task {
            do {
                try await app.client.deleteMCP(id: server.id)
                app.mcpServers = try await app.client.fetchMCP()
                testResult[server.id] = nil
            } catch {
                testResult[server.id] = error.localizedDescription
            }
        }
    }

    // MARK: Actions

    private func seed() {
        portText = String(app.client.port)
        baseURL = app.llm.baseURL
        model = app.llm.model
        provider = presetName(app.llm)
    }

    private func applyPreset(_ preset: String) {
        switch preset {
        case "openrouter": baseURL = "https://openrouter.ai/api/v1"
        case "ollama": baseURL = "http://localhost:11434/v1"
        case "openai": baseURL = "https://api.openai.com/v1"
        default: break
        }
    }

    private func presetName(_ settings: LLMSettings) -> String {
        if settings.baseURL.contains("openrouter.ai") { return "openrouter" }
        if settings.provider == "ollama" { return "ollama" }
        if settings.baseURL.contains("api.openai.com") { return "openai" }
        return "custom"
    }

    private func save() {
        saving = true
        saveNote = nil
        Task {
            let error = await app.saveLLM(
                provider: provider == "ollama" ? "ollama" : "openai",
                baseURL: baseURL,
                model: model,
                apiKey: apiKey
            )
            saving = false
            if let error {
                saveNote = error
            } else {
                saveNote = "Saved. The next message uses this model."
                apiKey = ""
                provider = presetName(app.llm)
                baseURL = app.llm.baseURL
                model = app.llm.model
            }
        }
    }
}

// MARK: - Skill description

private struct SkillDescriptionSheet: View {
    let skill: SkillItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(skill.name)
                    .font(Typeface.assistantHeading)
                    .foregroundStyle(Theme.ink)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(TactileButtonStyle())
                .focusRing().actionTarget()
                .accessibilityLabel("Close")
            }

            MicroLabel(text: "Description")
            Text(skill.description)
                .font(Typeface.ui)
                .foregroundStyle(Theme.bodyText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(width: 520)
        .background(GlassWindowBackground())
    }
}

// MARK: - Settings primitives

private struct SettingsCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        Card(radius: Radius.lg, fill: Theme.card) {
            CardHeader(title: title)
            Separator()
            CardContent(spacing: 14) {
                content()
            }
        }
    }
}

private struct SettingsField<Content: View>: View {
    let label: String
    var hint: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(Typeface.uiMedium)
                .foregroundStyle(Theme.ink)
            content()
            if let hint {
                Text(hint)
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct ProviderOption: Identifiable {
    let id: String
    let name: String
    let host: String
    let icon: String
}

private struct ProviderTile: View {
    let option: ProviderOption
    let selected: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: option.icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(selected ? Theme.accent : Theme.muted)
                    .frame(width: 30, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                            .fill(selected ? Theme.accentSoft : Theme.pill)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.name)
                        .font(Typeface.uiMedium)
                        .foregroundStyle(Theme.ink)
                    Text(option.host)
                        .font(Typeface.meta)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(selected ? Theme.accent : Theme.hairline)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .cardSurface(
                fill: selected
                    ? Theme.accentSoft
                    : (hovering ? Theme.hover : Theme.card),
                border: selected ? Theme.accent : Theme.hairline,
                lineWidth: selected ? 1.5 : 0.75
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileButtonStyle())
        .focusRing().actionTarget()
        .onHover { hovering = $0 }
        .animation(Motion.fade, value: hovering)
        .accessibilityLabel("\(option.name), \(option.host)")
        .accessibilityAddTraits(selected ? .isSelected : AccessibilityTraits())
    }
}
