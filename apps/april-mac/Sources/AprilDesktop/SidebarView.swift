import SwiftUI

struct SidebarView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var groups: [(String, [ChatSession])] {
        let order = ["Today", "Yesterday", "Previous 7 days", "Older"]
        var buckets: [String: [ChatSession]] = [:]
        for session in app.savedSessions where !session.pinned && !session.archived {
            buckets[groupName(session.date), default: []].append(session)
        }
        return order.compactMap { name in
            guard let rows = buckets[name], !rows.isEmpty else { return nil }
            return (name, rows.sorted { $0.date > $1.date })
        }
    }

    private var pinnedSessions: [ChatSession] {
        app.savedSessions
            .filter { $0.pinned && !$0.archived }
            .sorted { $0.date > $1.date }
    }

    private var archivedSessions: [ChatSession] {
        app.savedSessions
            .filter(\.archived)
            .sorted { $0.date > $1.date }
    }

    var body: some View {
        Sidebar(width: 240, showsHeader: false) {
            EmptyView()
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                header
                navList
                Separator()
                    .padding(.vertical, 8)
                taskListHeader
                ScrollView {
                    sessionList
                        .purpleScrollBar()
                }
                .frame(maxHeight: .infinity)
                .scrollIndicators(.hidden)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        } footer: {
            footer
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 4) {
            WindowControls()
            ChromeIconButton(system: "sidebar.left", help: "Toggle sidebar  ⌘\\", size: 26) {
                withAnimation(Motion.enabled(Motion.layout, reduce: reduceMotion)) {
                    app.sidebarVisible.toggle()
                }
            }
            Spacer(minLength: 2)
            LearningIndicator()
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(height: 44)
    }

    // MARK: Navigation

    private var navList: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(AppSection.allCases) { section in
                navRow(section)
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 2)
    }

    private func navRow(_ section: AppSection) -> some View {
        let selected = app.tab == section && !app.settingsOpen
        let disabled = section == .task && app.isStreaming
        return SourceRow(
            selected: selected,
            accessibilityValue: disabled ? "Unavailable while a turn runs" : ""
        ) {
            guard !disabled else { return }
            if section == .task {
                Task { await app.newTask() }
            } else {
                app.select(section)
            }
        } content: {
            HStack(spacing: 9) {
                Image(systemName: section.icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(selected ? Theme.accent : Theme.muted)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                Text(section.title)
                    .font(Typeface.ui)
                    .foregroundStyle(selected ? Theme.ink : Theme.bodyText)
                    .lineLimit(1)
                Spacer()
            }
            .frame(height: 30)
        }
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
        .help(disabled ? "Wait for this turn to finish" : "\(section.title)  ⌘\(section.shortcut)")
    }

    // MARK: Task list

    private var taskListHeader: some View {
        HStack(spacing: 6) {
            MicroLabel(text: "Task list")
            Spacer(minLength: 4)
            ChromeIconButton(
                system: "magnifyingglass",
                help: "Quick search  ⌘K",
                size: 26
            ) {
                app.paletteOpen = true
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 2)
    }

    private var sessionList: some View {
        LazyVStack(alignment: .leading, spacing: 1) {
            if !pinnedSessions.isEmpty {
                SidebarGroup(label: "Pinned") {
                    ForEach(pinnedSessions) { session in
                        SessionRow(session: session)
                    }
                }
            }

            ForEach(groups, id: \.0) { group in
                SidebarGroup(label: group.0) {
                    ForEach(group.1) { session in
                        SessionRow(session: session)
                    }
                }
            }

            if app.savedSessions.isEmpty {
                EmptyState(
                    icon: "bubble.left.and.bubble.right",
                    title: "No tasks yet",
                    detail: "Start one with \u{2318}N."
                )
            }

            if !archivedSessions.isEmpty {
                SidebarGroup(label: "Archived") {
                    ForEach(archivedSessions) { session in
                        SessionRow(session: session)
                    }
                }
            }
        }
        .padding(.bottom, 12)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Separator()

            WorkspaceMenu(height: 26)
                .padding(.horizontal, 8)
                .padding(.top, 8)

            HStack(spacing: 6) {
                LogoMark(size: 18)
                Text("APRIL")
                    .font(Typeface.uiMedium)
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                ChromeIconButton(system: app.themeMode.icon, help: "Switch appearance", size: 26) {
                    app.setTheme(app.themeMode == .light ? .dark : .light)
                }
                ChromeIconButton(system: "gearshape", help: "Settings", size: 26) {
                    app.openSettings()
                }
            }
            .padding(.horizontal, 8)
        }
        .padding(.bottom, 8)
    }

    private func groupName(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        if date > Date().addingTimeInterval(-7 * 86_400) { return "Previous 7 days" }
        return "Older"
    }
}

private struct SessionRow: View {
    @Environment(AppState.self) private var app
    let session: ChatSession
    @State private var hovering = false
    @State private var renaming = false
    @State private var confirmDelete = false
    @State private var draftTitle = ""

    private var isActive: Bool { app.activeSessionID == session.id }
    private var isArchived: Bool { session.archived }
    /// The menu only shows on hover, when pinned, or while active — the slot is
    /// always laid out so the row never reflows when it appears.
    private var showsActions: Bool { hovering || session.pinned || isActive }

    var body: some View {
        SidebarItem(isActive: isActive) {
            HStack(spacing: 4) {
                Button {
                    Task { await app.restoreSession(session) }
                } label: {
                    HStack(spacing: 6) {
                        if app.unread.contains(session.id) {
                            Circle()
                                .fill(Theme.accent)
                                .frame(width: 6, height: 6)
                                .accessibilityHidden(true)
                        }
                        if session.pinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(Theme.muted)
                                .accessibilityHidden(true)
                        }
                        Text(session.title)
                            .font(Typeface.ui)
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                            .help(session.title)
                        Spacer(minLength: 4)
                        Text(Self.age(session.date))
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusRing().actionTarget()
                .accessibilityAddTraits(isActive ? .isSelected : [])

                if showsActions {
                    Menu {
                        menuItems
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
                    .accessibilityLabel("Task actions")
                    .help("Task actions")
                } else {
                    // A hidden menu stays out of the key loop and the AX tree:
                    // an invisible control must not be focusable (2.4.7).
                    Color.clear.frame(width: 22, height: 22)
                }
            }
            .padding(.leading, 8)
            .padding(.trailing, 4)
            .padding(.vertical, 6)
        }
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(Motion.fade, value: hovering)
        .animation(Motion.fade, value: isActive)
        .contextMenu { menuItems }
        .alert("Rename task", isPresented: $renaming) {
            TextField("Title", text: $draftTitle)
            Button("Save") { Task { await app.rename(session, to: draftTitle) } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete “\(session.title)”?", isPresented: $confirmDelete) {
            Button("Delete task", role: .destructive) { Task { await app.deleteSession(session) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removes the transcript from the runtime database. Learned memory is kept.")
        }
    }

    @ViewBuilder private var menuItems: some View {
        Button("Mark as unread") { app.markUnread(session) }
        Button("Send to learning") { Task { await app.sendToLearning(session) } }
        Button(session.pinned ? "Unpin" : "Pin") { Task { await app.togglePin(session) } }
        Button("Rename…") {
            draftTitle = session.title
            renaming = true
        }
        Divider()
        Button(isArchived ? "Unarchive" : "Archive") {
            Task { await app.setArchived(session, !isArchived) }
        }
        Button("Delete…", role: .destructive) { confirmDelete = true }
        Divider()
        Button("Copy task ID") { app.copy(session.id) }
    }

    /// Compact, locale-shaped age: a time today, then days, then a short date.
    private static func age(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        let days = calendar.dateComponents([.day], from: date, to: Date()).day ?? 0
        if days == 1 { return "1d" }
        if days < 7 { return "\(days)d" }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}
