import SwiftUI

/// Docked right sidebar: the runtime bus for the open chat, with a separate App
/// view for events that belong to no chat. Collapsed by default; the dock's
/// info button and ⌘I toggle it. Chat content never lands here — the transcript
/// owns it.
struct LiveLogSidebar: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var scope: LogScope = .chat
    /// nil is the All chip.
    @State private var category: LogCategory?
    @State private var expanded: Set<UUID> = []

    var body: some View {
        Sidebar(edge: .trailing, width: 300) {
            VStack(spacing: 0) {
                HStack(spacing: 7) {
                    StatusDot(
                        color: app.runtime.isLive ? Theme.accent : Theme.muted,
                        size: 5
                    )
                    MicroLabel(text: "Live log")
                    Spacer()
                    Text("\(entries.count)")
                        .font(Typeface.meta)
                        .foregroundStyle(Theme.muted)
                    ChromeIconButton(system: "xmark", help: "Hide live logs", size: 24) {
                        withAnimation(Motion.enabled(Motion.layout, reduce: reduceMotion)) {
                            app.logsOpen = false
                        }
                    }
                }
                .padding(.leading, 14)
                .padding(.trailing, 8)
                .frame(height: 42)

                Tabs(
                    selection: $scope,
                    options: [(.chat, "This chat"), (.app, "App")]
                )
                .padding(.horizontal, 10)
                .padding(.bottom, 8)

                if !entries.isEmpty {
                    chips
                }
            }
        } content: {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if groups.isEmpty {
                            EmptyState(
                                icon: "list.bullet.rectangle",
                                title: entries.isEmpty
                                    ? (scope == .chat
                                        ? "No events for this chat yet"
                                        : "No app events yet")
                                    : "Nothing here yet",
                                detail: app.runtime.isLive
                                    ? (scope == .chat
                                        ? "This chat's runtime events land here as they happen."
                                        : "Events outside a chat — intake, startup — land here.")
                                    : "Demo events. Connect the FastAPI front door for the real bus."
                            )
                        }
                        ForEach(groups) { group in
                            groupRow(group)
                                .id(group.events[group.events.count - 1].id)
                        }
                    }
                    .padding(12)
                    .purpleScrollBar()
                }
                .scrollIndicators(.hidden)
                .onAppear {
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(80))
                        scrollToEnd(proxy)
                    }
                }
                .onChange(of: entries.count) { _, _ in scrollToEnd(proxy) }
                .onChange(of: entries.last?.id) { _, _ in scrollToEnd(proxy) }
                .onChange(of: category) { _, _ in scrollToEnd(proxy) }
                .onChange(of: scope) { _, _ in
                    category = nil
                    expanded = []
                    scrollToEnd(proxy)
                }
                .onChange(of: app.sessionID) { _, _ in
                    // One chat's log is not another's: land on the chat view.
                    scope = .chat
                    category = nil
                    expanded = []
                }
            }
        } footer: {
            VStack(spacing: 0) {
                Separator()
                HStack(spacing: 10) {
                    Text(app.sessionID)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text("\(app.usage.total) tok")
                    Text(String(format: "$%.4f", app.usage.cost))
                }
                .font(Typeface.meta)
                .foregroundStyle(Theme.muted)
                .padding(.horizontal, 12)
                .frame(height: 30)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Live logs")
    }

    /// The selected view's rows: the open chat's bucket or the App bucket.
    private var entries: [RunEvent] {
        scope == .chat ? app.logs : app.appLogs
    }

    // MARK: Categories

    private var chips: some View {
        let present = LogCategory.allCases.filter { category in
            entries.contains { $0.category == category }
        }
        return ScrollView(.horizontal) {
            HStack(spacing: 4) {
                chip(nil, label: "All", count: entries.count)
                ForEach(present) { value in
                    chip(
                        value,
                        label: value.label,
                        count: entries.filter { $0.category == value }.count
                    )
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
        }
        .scrollIndicators(.hidden)
    }

    private func chip(_ value: LogCategory?, label: String, count: Int) -> some View {
        let selected = category == value
        return Button {
            withAnimation(Motion.enabled(Motion.fade, reduce: reduceMotion)) {
                category = value
            }
        } label: {
            HStack(spacing: 4) {
                Text(label)
                Text("\(count)")
                    .foregroundStyle(Theme.muted)
            }
            .font(Typeface.overline)
            .foregroundStyle(selected ? Theme.accent : Theme.bodyText)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(Capsule().fill(selected ? Theme.accentSoft : .clear))
            .overlay(
                Capsule().strokeBorder(
                    selected ? Theme.accent.opacity(0.3) : Theme.hairline,
                    lineWidth: 0.5
                )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusRing()
        .actionTarget()
        .accessibilityLabel("\(label), \(count) entries")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(label)
    }

    // MARK: Rows

    struct LogGroup: Identifiable {
        var events: [RunEvent]
        var id: UUID { events[0].id }
        var count: Int { events.count }
    }

    private var visibleLogs: [RunEvent] {
        guard let category else { return entries }
        return entries.filter { $0.category == category }
    }

    private var groups: [LogGroup] { Self.folded(visibleLogs) }

    /// Folds consecutive rows that mean the same thing: same event type and
    /// subject (status value, tool name, device, log source). Errors never fold.
    static func folded(_ events: [RunEvent]) -> [LogGroup] {
        var result: [LogGroup] = []
        for event in events {
            if var last = result.last,
               last.events[0].type == event.type,
               last.events[0].subject == event.subject,
               event.category != .errors {
                last.events.append(event)
                result[result.count - 1] = last
            } else {
                result.append(LogGroup(events: [event]))
            }
        }
        return result
    }

    @ViewBuilder
    private func groupRow(_ group: LogGroup) -> some View {
        let latest = group.events[group.events.count - 1]
        let foldable = group.count > 1
        VStack(alignment: .leading, spacing: 6) {
            if foldable {
                Button {
                    withAnimation(Motion.enabled(Motion.fade, reduce: reduceMotion)) {
                        if expanded.contains(group.id) {
                            expanded.remove(group.id)
                        } else {
                            expanded.insert(group.id)
                        }
                    }
                } label: {
                    header(latest, group: group)
                }
                .buttonStyle(.plain)
                .focusRing()
                .accessibilityLabel("\(latest.category.label), \(group.count) similar entries")
                .accessibilityHint(expanded.contains(group.id) ? "Collapse" : "Show all")
            } else {
                header(latest, group: group)
            }

            Text(latest.message)
                .font(Typeface.micro)
                .foregroundStyle(Theme.bodyText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            if foldable && expanded.contains(group.id) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(group.events) { event in
                        HStack(alignment: .top, spacing: 6) {
                            Text(Self.clock(event.date))
                                .font(Typeface.meta)
                                .foregroundStyle(Theme.muted)
                                .fixedSize()
                            Text(event.message)
                                .font(Typeface.micro)
                                .foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(.leading, 10)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(Theme.hairline)
                        .frame(width: 0.5)
                }
            }
        }
    }

    private func header(_ event: RunEvent, group: LogGroup) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(Self.clock(event.date))
                .font(Typeface.meta)
                .foregroundStyle(Theme.muted)
                .fixedSize()
            Text(event.category.label)
                .font(Typeface.overline)
                .foregroundStyle(tint(event.category))
            Spacer(minLength: 4)
            if group.count > 1 {
                Text("×\(group.count)")
                    .font(Typeface.meta)
                    .foregroundStyle(Theme.muted)
                Image(systemName: expanded.contains(group.id) ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.muted)
            }
        }
        .contentShape(Rectangle())
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        guard let group = groups.last, let event = group.events.last else { return }
        withAnimation(Motion.enabled(Motion.fade, reduce: reduceMotion)) {
            proxy.scrollTo(event.id, anchor: .bottom)
        }
    }

    /// 24-hour clock, monospaced: a log wants `23:59:06`, not an AM/PM suffix.
    private static func clock(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        return String(
            format: "%02d:%02d:%02d",
            parts.hour ?? 0,
            parts.minute ?? 0,
            parts.second ?? 0
        )
    }

    private func tint(_ category: LogCategory) -> Color {
        switch category {
        case .tools, .learning: Theme.accent
        case .errors: Theme.ink
        case .runtime, .body, .system: Theme.muted
        }
    }
}
