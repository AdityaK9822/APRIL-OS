import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Shared chrome

/// The page chrome every feature tab shares: a header over one scrolling
/// detail pane.
struct TabScaffold<Detail: View>: View {
    let title: String
    @ViewBuilder var detail: () -> Detail

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PageHeader(title: title)
                detail()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
            .purpleScrollBar()
        }
        .scrollIndicators(.hidden)
    }
}

/// A 220pt context rail inside the section content. The main sidebar is now
/// navigation + tasks, so each section carries its own source list.
struct SectionRail<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                content()
                    .padding(8)
                    .purpleScrollBar()
            }
            .scrollIndicators(.hidden)
            .frame(width: 220)
            .background(Theme.sidebar)

            Separator(axis: .vertical)
        }
    }
}

/// Page header + one scrolling detail, with the section rail on the leading
/// edge.
struct SectionScaffold<Rail: View, Detail: View>: View {
    let title: String
    @ViewBuilder var rail: () -> Rail
    @ViewBuilder var detail: () -> Detail

    var body: some View {
        HStack(spacing: 0) {
            SectionRail {
                rail()
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    PageHeader(title: title)
                    detail()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
                .purpleScrollBar()
            }
            .scrollIndicators(.hidden)
        }
    }
}

private struct PanelCard<Content: View>: View {
    let title: String
    var trailing: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        Card {
            CardHeader(title: title, trailing: trailing)
            CardContent(spacing: 12) {
                content()
            }
        }
    }
}

// MARK: - Body

struct DashboardView: View {
    var body: some View {
        TabScaffold(title: "Dashboard") {
            EmptyState(
                icon: "square.grid.2x2",
                title: "Nothing here yet",
                detail: "The body, learning and task surfaces have their own sections. This pane is reserved."
            )
        }
    }
}

/// The 3D section is a reserved space: a title over an empty pane.
struct ModelTabView: View {
    var body: some View {
        TabScaffold(title: AppSection.model.title) {
            EmptyState(
                icon: "cube",
                title: "Nothing here yet",
                detail: "This section is reserved for a 3D viewport. Nothing is wired behind it."
            )
        }
    }
}

struct BodyDetail: View {
    @Environment(AppState.self) private var app
    @State private var confirmRemove: ESP32DeviceNode?

    private var selectedDevice: ESP32DeviceNode? {
        app.devices.first { $0.id == app.bodyPane }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let device = selectedDevice {
                DetailHeader(
                    eyebrow: "Limb · \(device.kind)",
                    title: device.name
                )
                DeviceCard(device: device)
                connectionCard(device)
            } else {
                EmptyState(
                    icon: "cpu",
                    title: app.devices.isEmpty ? "No limbs yet" : "Select a limb",
                    detail: app.devices.isEmpty ? "Register a limb above." : nil
                )
            }

            runtimeEvents
        }
        .confirmationDialog(
            "Remove “\(confirmRemove?.name ?? "")”?",
            isPresented: Binding(
                get: { confirmRemove != nil },
                set: { if !$0 { confirmRemove = nil } }
            )
        ) {
            Button("Remove limb", role: .destructive) {
                if let device = confirmRemove { Task { await remove(device) } }
                confirmRemove = nil
            }
            Button("Cancel", role: .cancel) { confirmRemove = nil }
        } message: {
            Text("Deletes the registry entry. The limb's own hardware is untouched.")
        }
    }

    // MARK: Selected limb

    private func connectionCard(_ device: ESP32DeviceNode) -> some View {
        PanelCard(
            title: "Connection",
            trailing: device.source == "registry" ? "added here" : "from .env"
        ) {
            HStack(spacing: 8) {
                Text(device.checked ? (device.online ? "online" : "offline") : "not probed")
                    .font(Typeface.micro)
                    .foregroundStyle(device.online ? Theme.accent : Theme.muted)
                if let error = device.error, !error.isEmpty {
                    Text(error)
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                }
                Spacer()
                AprilButton(
                    variant: .outline,
                    size: .sm,
                    title: "Read now",
                    systemImage: "arrow.clockwise",
                    isDisabled: !app.runtime.isLive
                ) {
                    Task { await app.probeLimb(id: device.id) }
                }
                if device.removable {
                    AprilButton(
                        variant: .outline,
                        size: .sm,
                        title: "Remove",
                        systemImage: "trash",
                        isDisabled: !app.runtime.isLive
                    ) {
                        confirmRemove = device
                    }
                }
            }

            if !device.telemetry.isEmpty {
                Text(device.telemetry)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.bodyText)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                            .fill(Theme.pill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                            .strokeBorder(Theme.hairline, lineWidth: 0.75)
                    )
            }
        }
    }

    private func remove(_ device: ESP32DeviceNode) async {
        if let error = await app.removeLimb(id: device.id) {
            app.lastError = error
            return
        }
        if app.bodyPane == device.id { app.bodyPane = app.devices.first?.id }
    }

    private var runtimeEvents: some View {
        PanelCard(title: "Runtime events", trailing: "\(app.deviceEvents.count) recent") {
            if app.deviceEvents.isEmpty {
                Text("No telemetry events on the bus yet.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(app.deviceEvents.suffix(8).reversed())) { event in
                        HStack(alignment: .top, spacing: 8) {
                            Text(event.type)
                                .font(Typeface.metaMedium)
                                .foregroundStyle(event.type == "telemetry" ? Theme.accent : Theme.muted)
                                .frame(width: 62, alignment: .leading)
                            Text(event.message)
                                .font(Typeface.meta)
                                .foregroundStyle(Theme.bodyText)
                                .lineLimit(2)
                            Spacer()
                            Text(Self.time(event.date))
                                .font(Typeface.meta)
                                .foregroundStyle(Theme.muted)
                        }
                        .padding(.vertical, 6)
                        if event.id != app.deviceEvents.suffix(8).last?.id {
                            Separator(color: Theme.hairline.opacity(0.6))
                        }
                    }
                }
            }
        }
    }

    private static func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }
}

private struct DeviceCard: View {
    @Environment(AppState.self) private var app
    let device: ESP32DeviceNode

    var body: some View {
        Card {
            HStack(spacing: 6) {
                StatusDot(
                    color: device.online ? Theme.accent : Theme.muted,
                    size: 5
                )
                Text(device.checked ? (device.online ? "online" : "offline") : "not probed")
                    .font(Typeface.micro)
                    .foregroundStyle(device.online ? Theme.accent : Theme.muted)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Badge(
                    text: "risk \(device.risk)",
                    variant: device.risk == "high" ? .outline : .muted
                )
            }

            Text("\(device.kind) · \(device.address)")
                .font(Typeface.meta)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .truncationMode(.middle)

            CardContent(spacing: 10) {
                HStack(spacing: 12) {
                    ForEach(device.metrics) { metric in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(metric.label)
                                .font(Typeface.micro)
                                .foregroundStyle(Theme.muted)
                            Text(metric.value)
                                .font(Typeface.metaMedium)
                                .foregroundStyle(Theme.bodyText)
                        }
                    }
                    Spacer()
                }

                ChartContainer(
                    title: "Telemetry",
                    trailing: "recent samples",
                    height: 40
                ) {
                    Sparkline(values: device.sparkline, filled: true)
                }
            }

            CardFooter {
                Button("Bind to prompt") { app.attachDevice(device) }
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.accent)
                    .buttonStyle(.plain)
                    .focusRing().actionTarget()
                Spacer()
                Text("telemetry")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            }
        }
    }
}

/// The Body rail, used inside Settings → Agent capabilities → Body.
struct BodyRail: View {
    @Environment(AppState.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            limbsHeader

            ForEach(app.devices) { device in
                SourceRow(
                    selected: app.bodyPane == device.id,
                    accessibilityValue: statusText(device)
                ) {
                    app.bodyPane = device.id
                } content: {
                    HStack(spacing: 7) {
                        Image(systemName: statusSymbol(device))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(dotColor(device))
                            .frame(width: 9)
                            .accessibilityHidden(true)
                        Text(device.name)
                            .font(Typeface.meta)
                            .foregroundStyle(Theme.bodyText)
                            .lineLimit(1)
                        Spacer()
                        Text(device.source == "registry" ? "added" : device.source)
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                    }
                }
            }

            if app.devices.isEmpty {
                Text("No limbs registered")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
            }
        }
        .onAppear(perform: selectFirst)
        .onChange(of: app.devices.count) { _, _ in selectFirst() }
    }

    private var limbsHeader: some View {
        HStack(spacing: 6) {
            MicroLabel(text: "Limbs")
            Button {
                app.limbRegisterOpen = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(Theme.accent.opacity(0.12)))
                    .overlay(
                        Circle().strokeBorder(Theme.accent.opacity(0.35), lineWidth: 0.75)
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .focusRing()
            .actionTarget()
            .help("Register a limb")
            .accessibilityLabel("Register a limb")
            Spacer(minLength: 4)
            Text("\(app.devices.filter(\.online).count)/\(app.devices.count) online")
                .font(Typeface.micro)
                .foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 10)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    private func selectFirst() {
        if app.bodyPane == nil || !app.devices.contains(where: { $0.id == app.bodyPane }) {
            app.bodyPane = app.devices.first?.id
        }
    }

    private func dotColor(_ device: ESP32DeviceNode) -> Color {
        guard device.checked else { return Theme.muted.opacity(0.4) }
        return device.online ? Theme.accent : Theme.muted
    }

    /// Filled/hollow/dotted rather than a colour-only dot, so reachability
    /// survives a colour deficiency.
    private func statusSymbol(_ device: ESP32DeviceNode) -> String {
        guard device.checked else { return "circle.dotted" }
        return device.online ? "circle.fill" : "circle"
    }

    private func statusText(_ device: ESP32DeviceNode) -> String {
        guard device.checked else { return "not probed" }
        return device.online ? "online" : "offline"
    }
}

// MARK: - Learning

struct LearningTabView: View {
    @Environment(AppState.self) private var app
    @State private var sessionChoice: String?
    @State private var sessionNote: String?
    @State private var sending = false
    @State private var reflectionNote: String?
    @State private var reflectionRunning = false

    private var selectedLesson: LessonItem? {
        guard case .lesson(let id) = app.learningPane else { return nil }
        return app.lessons.first { $0.id == id }
    }

    var body: some View {
        SectionScaffold(title: "Learning") {
            LearningRail()
        } detail: {
            switch app.learningPane {
            case .chats, nil:
                sessionIntake
            case .data:
                LearnFromDataCard()
            case .reflections:
                reflectionIntake
            case .lesson:
                if let lesson = selectedLesson {
                    lessonDetail(lesson)
                } else {
                    EmptyState(
                        icon: "graduationcap",
                        title: "No lessons loaded"
                    )
                }
            }
            learnTargets
        }
    }

    private var sessionIntake: some View {
        VStack(alignment: .leading, spacing: 24) {
            DetailHeader(eyebrow: "Intake · chats", title: "Learn from chats")
            Card {
                if app.savedSessions.isEmpty {
                    EmptyState(
                        icon: "bubble.left.and.bubble.right",
                        title: "No recorded chats"
                    )
                } else {
                    // Every recorded chat is choosable; the list scrolls
                    // instead of a hard cap that hides real data.
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(Array(app.savedSessions)) { session in
                                Button {
                                    sessionChoice = sessionChoice == session.id ? nil : session.id
                                } label: {
                                    HStack(spacing: 9) {
                                        Image(systemName: sessionChoice == session.id ? "largecircle.fill.circle" : "circle")
                                            .font(.system(size: 13))
                                            .foregroundStyle(sessionChoice == session.id ? Theme.accent : Theme.muted)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(session.title)
                                                .font(Typeface.meta)
                                                .foregroundStyle(Theme.bodyText)
                                                .lineLimit(1)
                                            Text("\(session.messageCount) messages")
                                                .font(Typeface.micro)
                                                .foregroundStyle(Theme.muted)
                                        }
                                        Spacer()
                                        if session.pinned {
                                            Image(systemName: "pin.fill")
                                                .font(.system(size: 10, weight: .medium))
                                                .foregroundStyle(Theme.accent)
                                        }
                                    }
                                    .padding(.vertical, 8)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .focusRing().actionTarget()
                                .accessibilityAddTraits(sessionChoice == session.id ? .isSelected : [])
                                if session.id != app.savedSessions.last?.id {
                                    Separator(color: Theme.hairline.opacity(0.6))
                                }
                            }
                        }
                        .purpleScrollBar()
                    }
                    .scrollIndicators(.hidden)
                    .frame(maxHeight: 240)

                    HStack(spacing: 10) {
                        AprilButton(
                            variant: .primary,
                            size: .sm,
                            title: sending ? "Judging…" : "Send to learning",
                            isDisabled: sending || sessionChoice == nil || !app.runtime.isLive
                        ) {
                            Task { await sendSession() }
                        }
                        if let sessionNote {
                            Text(sessionNote)
                                .font(Typeface.micro)
                                .foregroundStyle(Theme.muted)
                                .lineLimit(2)
                        }
                    }
                }

                Toggle("Learn in the background", isOn: Binding(
                    get: { app.passiveLearning },
                    set: { app.setPassiveLearning($0) }
                ))
                .toggleStyle(.switch)
                .tint(Theme.accent)
                .disabled(!app.runtime.isLive)
                .opacity(app.runtime.isLive ? 1 : 0.5)
                .accessibilityLabel("Passive learning")
            }
        }
    }

    private func lessonDetail(_ lesson: LessonItem) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            DetailHeader(
                eyebrow: "Lesson · \(lesson.target)",
                title: lesson.cue,
                trailing: String(format: "%.2f", lesson.score)
            )
            Card {
                Text(lesson.evidence)
                    .font(Typeface.ui)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Separator(color: Theme.hairline.opacity(0.6))
                Text(lesson.action)
                    .font(Typeface.meta)
                    .foregroundStyle(Theme.bodyText)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
    }

    private var learnTargets: some View {
        PanelCard(title: "Learn targets", trailing: "APRIL_LEARN_TARGETS") {
            if app.learnTargets.isEmpty {
                EmptyState(
                    icon: "target",
                    title: "No learn targets"
                )
            } else {
                HStack(spacing: 6) {
                    ForEach(app.learnTargets, id: \.self) { target in
                        Badge(text: target, variant: .primary)
                    }
                }
            }
        }
    }

    private var reflectionIntake: some View {
        VStack(alignment: .leading, spacing: 24) {
            DetailHeader(eyebrow: "Intake · reflections", title: "Learn from reflections")
            Card {
                HStack(spacing: 10) {
                    AprilButton(
                        variant: .outline,
                        size: .sm,
                        title: reflectionRunning ? "Judging…" : "Send reflections",
                        isDisabled: reflectionRunning
                    ) {
                        Task { await sendReflections() }
                    }
                    if let reflectionNote {
                        Text(reflectionNote)
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(2)
                    }
                }
            }
        }
    }

    private func sendSession() async {
        guard let id = sessionChoice,
              let session = app.savedSessions.first(where: { $0.id == id }) else { return }
        sending = true
        defer { sending = false }
        sessionNote = nil
        sessionNote = await app.sendToLearning(session)
    }

    private func sendReflections() async {
        reflectionRunning = true
        defer { reflectionRunning = false }
        reflectionNote = await app.learnFromReflections()
    }
}

/// The Learning rail, hosted in the shared sidebar.
struct LearningRail: View {
    @Environment(AppState.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            SourceGroupLabel(text: "Intake")
            intakeRow(.chats, icon: "bubble.left.and.bubble.right", title: "Selected chats")
            intakeRow(.data, icon: "doc.badge.arrow.up", title: "Data → workflow")
            intakeRow(.reflections, icon: "lightbulb", title: "Reflections")

            SourceGroupHeader(text: "Lessons") {
                Text("\(app.lessons.count)")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            }

            ForEach(app.lessons) { lesson in
                SourceRow(selected: app.learningPane == .lesson(lesson.id)) {
                    app.learningPane = .lesson(lesson.id)
                } content: {
                    HStack(spacing: 8) {
                        Text(lesson.cue)
                            .font(Typeface.meta)
                            .foregroundStyle(Theme.bodyText)
                            .lineLimit(1)
                        Spacer()
                        Text(String(format: "%.2f", lesson.score))
                            .font(Typeface.meta)
                            .foregroundStyle(Theme.accent)
                    }
                }
            }
            if app.lessons.isEmpty { lessonsEmpty }
        }
        .onAppear {
            if case .lesson(let id) = app.learningPane,
               !app.lessons.contains(where: { $0.id == id }) {
                app.learningPane = .chats
            }
        }
    }

    private func intakeRow(_ value: LearningPane, icon: String, title: String) -> some View {
        SourceRow(selected: app.learningPane == value) {
            app.learningPane = value
        } content: {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundStyle(app.learningPane == value ? Theme.accent : Theme.muted)
                    .frame(width: 14)
                Text(title)
                    .font(Typeface.meta)
                    .foregroundStyle(Theme.bodyText)
                    .lineLimit(1)
                Spacer()
            }
        }
    }

    private var lessonsEmpty: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "graduationcap")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Theme.accent)
            Text("No lessons yet")
                .font(Typeface.metaMedium)
                .foregroundStyle(Theme.bodyText)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                .fill(Theme.pill)
        )
        .padding(.horizontal, 8)
        .padding(.top, 4)
    }
}

/// Channel 2 shared by Learning's data intake.
private struct LearnFromDataCard: View {
    @Environment(AppState.self) private var app
    @State private var dataInput = ""
    @State private var titleInput = ""
    @State private var submitting = false
    @State private var importing = false
    @State private var loadedFile: String?
    @State private var note: String?

    /// Plain-text formats plus PDF and RTF; unknown text files still decode.
    private static let importTypes: [UTType] = {
        var types: [UTType] = [.plainText, .pdf, .rtf, .json, .commaSeparatedText, .xml, .html]
        for ext in ["md", "markdown", "yaml", "yml", "log", "toml"] {
            if let type = UTType(filenameExtension: ext), !types.contains(type) {
                types.append(type)
            }
        }
        return types
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            DetailHeader(eyebrow: "Intake · data", title: "Learn from data")
            Card {
                HStack(spacing: 10) {
                    Button("Choose file…") { importing = true }
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.accent)
                        .buttonStyle(.plain)
                        .focusRing().actionTarget()
                        .accessibilityLabel("Choose a document to learn from")
                    Text("Markdown, text, CSV, JSON, PDF, RTF")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                    Spacer()
                    if let loadedFile {
                        Text(loadedFile)
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.bodyText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                TextField("Workflow title (optional)", text: $titleInput)
                    .textFieldStyle(.plain)
                    .font(Typeface.ui)
                    .foregroundStyle(Theme.ink)
                    .accessibilityLabel("Workflow title")
                    .fieldStyle()

                HStack(spacing: 10) {
                    AprilButton(
                        variant: .primary,
                        size: .sm,
                        title: submitting ? "Authoring…" : "Send to learning",
                        isDisabled: submitting
                            || dataInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ) {
                        Task { await submit() }
                    }
                    if let note {
                        Text(note)
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(2)
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $importing,
            allowedContentTypes: Self.importTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                load(url)
            case .failure(let error):
                note = error.localizedDescription
            }
        }
    }

    private func submit() async {
        submitting = true
        defer { submitting = false }
        note = await app.learnWorkflow(from: dataInput, title: titleInput)
        if note == nil {
            dataInput = ""
            titleInput = ""
            loadedFile = nil
        }
    }

    private func load(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            dataInput = try Self.extractText(from: url)
            if titleInput.trimmingCharacters(in: .whitespaces).isEmpty {
                titleInput = url.deletingPathExtension().lastPathComponent
            }
            loadedFile = url.lastPathComponent
            note = nil
        } catch {
            note = error.localizedDescription
        }
    }

    private static func extractText(from url: URL) throws -> String {
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" {
            guard let document = PDFDocument(url: url) else {
                throw readError("Could not open \(url.lastPathComponent) as a PDF.")
            }
            let text = (0..<document.pageCount)
                .compactMap { document.page(at: $0)?.string }
                .joined(separator: "\n")
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw readError("\(url.lastPathComponent) has no extractable text.")
            }
            return text
        }
        if ext == "rtf" || ext == "rtfd" {
            if let attributed = try? NSAttributedString(
                url: url,
                options: [:],
                documentAttributes: nil
            ) {
                return attributed.string
            }
        }
        if let text = try? String(contentsOf: url, encoding: .utf8) {
            return text
        }
        if let text = try? String(contentsOf: url, encoding: .isoLatin1) {
            return text
        }
        throw readError("Could not read \(url.lastPathComponent) as text.")
    }

    private static func readError(_ message: String) -> NSError {
        NSError(domain: "APRIL", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

// MARK: - Memory & Persona

struct MemoryDetail: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let traits: [(String, WritableKeyPath<OceanVector, Int>)] = [
        ("Openness", \.openness),
        ("Conscientiousness", \.conscientiousness),
        ("Extraversion", \.extraversion),
        ("Agreeableness", \.agreeableness),
        ("Neuroticism", \.neuroticism)
    ]

    var body: some View {
        switch app.memoryPane {
        case .profile, nil:
            oceanKernel
        case .pattern(let id):
            if let pattern = app.patterns.first(where: { $0.id == id }) {
                patternDetail(pattern)
            } else {
                oceanKernel
            }
        }
    }

    private var oceanKernel: some View {
        VStack(alignment: .leading, spacing: 24) {
            DetailHeader(
                eyebrow: "Persona",
                title: "OCEAN kernel",
                trailing: "temperature \(String(format: "%.2f", app.ocean.temperature))"
            )
            Card {
                HStack(spacing: 8) {
                    Menu {
                        ForEach(app.profiles) { profile in
                            Button(profile.name) { app.ocean = profile.ocean }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text("Profile: \(app.profiles.first(where: { $0.ocean == app.ocean })?.name ?? "Custom")")
                                .font(Typeface.micro)
                                .foregroundStyle(Theme.bodyText)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.muted)
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 28)
                        .background(Capsule().fill(Theme.pill))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    Spacer()
                }

                ChartContainer(
                    title: "Profile",
                    description: "0–100 per trait",
                    height: 128
                ) {
                    BarChart(data: traits.map { trait in
                        ChartDatum(label: trait.0, value: Double(app.ocean[keyPath: trait.1]))
                    })
                }
            }
        }
    }

    private func patternDetail(_ pattern: MemoryPattern) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            DetailHeader(
                eyebrow: "Pattern · \(pattern.status)",
                title: pattern.pattern,
                trailing: "×\(pattern.occurrences)"
            )
            Card {
                Text(pattern.tools.joined(separator: " → "))
                    .font(Typeface.meta)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                if app.runtime.isLive {
                    HStack(spacing: 12) {
                        Button("Approve") { set(pattern, "approved") }
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.accent)
                            .buttonStyle(.plain)
                            .focusRing().actionTarget()
                        Button("Reject") { set(pattern, "rejected") }
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                            .buttonStyle(.plain)
                            .focusRing().actionTarget()
                        Button("Candidate") { set(pattern, "candidate") }
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                            .buttonStyle(.plain)
                            .focusRing().actionTarget()
                    }
                }
            }
        }
        .animation(Motion.enabled(Motion.fade, reduce: reduceMotion), value: pattern.status)
    }

    private func set(_ pattern: MemoryPattern, _ status: String) {
        if let index = app.patterns.firstIndex(where: { $0.id == pattern.id }) {
            app.patterns[index].status = status
        }
        if app.runtime.isLive {
            Task {
                try? await app.client.setPatternStatus(id: pattern.id, status: status)
            }
        }
    }
}

/// The Memory rail, hosted in the shared sidebar.
struct MemoryRail: View {
    @Environment(AppState.self) private var app
    @State private var query = ""

    private var filteredPatterns: [MemoryPattern] {
        guard !query.isEmpty else { return app.patterns }
        return app.patterns.filter {
            $0.pattern.localizedCaseInsensitiveContains(query)
                || $0.tools.joined(separator: " ").localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            SourceGroupLabel(text: "Persona")
            SourceRow(selected: app.memoryPane == .profile) {
                app.memoryPane = .profile
            } content: {
                HStack(spacing: 7) {
                    Image(systemName: "person.crop.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 14)
                    Text("Persona profile")
                        .font(Typeface.meta)
                        .foregroundStyle(Theme.bodyText)
                        .lineLimit(1)
                    Spacer()
                }
            }

            SourceGroupHeader(text: "Patterns") {
                Text("\(app.patterns.count)")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
                TextField("Filter patterns", text: $query)
                    .textFieldStyle(.plain)
                    .font(Typeface.meta)
                    .foregroundStyle(Theme.bodyText)
                    .accessibilityLabel("Filter patterns")
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 28)
            .fieldStyle()
            .padding(.bottom, 4)

            ForEach(filteredPatterns) { pattern in
                SourceRow(selected: app.memoryPane == .pattern(pattern.id)) {
                    app.memoryPane = .pattern(pattern.id)
                } content: {
                    HStack(spacing: 7) {
                        Text(pattern.pattern)
                            .font(Typeface.meta)
                            .foregroundStyle(Theme.bodyText)
                            .lineLimit(1)
                        Spacer()
                        Text("×\(pattern.occurrences)")
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                    }
                }
            }
            if filteredPatterns.isEmpty {
                Text(app.patterns.isEmpty ? "No patterns recorded" : "No match")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }
        }
        .onAppear {
            if case .pattern(let id) = app.memoryPane,
               !app.patterns.contains(where: { $0.id == id }) {
                app.memoryPane = .profile
            }
        }
    }
}

// MARK: - Code

struct CodeTabView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var selectedName: String {
        app.codePane.split(separator: "/").last.map(String.init) ?? app.codePane
    }

    private var dirty: Bool { app.codeDirty.contains(app.codePane) }

    var body: some View {
        HStack(spacing: 0) {
            SectionRail {
                CodeRail()
            }

            VStack(spacing: 0) {
                PageHeader(title: "Code")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.top, 16)
                    .padding(.bottom, 10)

                if app.workspacePath.isEmpty {
                    ScrollView {
                        connectState
                            .padding(24)
                            .purpleScrollBar()
                    }
                    .scrollIndicators(.hidden)
                } else if app.files.isEmpty {
                    EmptyState(icon: "folder", title: "This folder is empty")
                        .frame(maxHeight: .infinity)
                } else {
                    workspace
                }
            }
        }
    }

    private var workspace: some View {
        VStack(spacing: 0) {
            toolbar

            if app.codePane.isEmpty {
                EmptyState(icon: "doc.text", title: "Open a file from the Workspace rail")
                    .frame(maxHeight: .infinity)
            } else {
                editor
                if app.codeAssistantOpen {
                    CodeAssistantPanel()
                        .frame(height: 300)
                        .transition(.move(edge: .bottom))
                }
                statusBar
            }
        }
        .task(id: "\(app.workspacePath)|\(app.codePane)") {
            await app.loadCode(app.codePane)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 6) {
            Text(app.codePane)
                .font(Typeface.meta)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .truncationMode(.middle)
                .accessibilityLabel(app.codePane.isEmpty ? "No file open" : "Open file: \(app.codePane)")

            if dirty {
                Text("Unsaved")
                    .font(Typeface.overline)
                    .foregroundStyle(Theme.accent)
            }

            Spacer(minLength: 8)

            ChromeIconButton(system: "doc.badge.plus", help: "New file (⇧⌘N)", size: 28) {
                app.beginCodePrompt(.newFile)
            }

            if dirty {
                ChromeIconButton(system: "square.and.arrow.down", help: "Save (⌘S)", size: 28) {
                    app.saveCode()
                }
            }

            ChromeIconButton(
                system: "sparkles",
                help: "Code assistant (⌥⌘I)",
                active: app.codeAssistantOpen,
                size: 28
            ) {
                toggleAssistant()
            }
            .accessibilityValue(app.codeAssistantOpen ? "open" : "closed")
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(height: 38)
    }

    private var editor: some View {
        let path = app.codePane
        let readOnly = AppState.isCodeSentinel(app.codeText(path))
        return CodeEditor(
            text: Binding(
                get: { app.codeText(path) },
                set: { app.editCode(path, text: $0) }
            ),
            selection: Binding(
                get: { app.codeSelection },
                set: { app.codeSelection = $0 }
            ),
            label: "Code editor, \(selectedName)",
            fontSize: app.codeFontSize,
            editable: !readOnly,
            onSave: { app.saveCode() }
        )
        .background(Theme.card)
        .overlay(alignment: .top) {
            if readOnly {
                Text("This file is not text; it opens read-only.")
                    .font(Typeface.ui)
                    .foregroundStyle(Theme.bodyText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Theme.pill)
            }
        }
    }

    private var statusBar: some View {
        HStack(spacing: 10) {
            Text(app.codeNotice ?? app.codePane)
                .font(Typeface.micro)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            if app.codeAssistantBusy {
                Text("Assistant…")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.accent)
            }
            if dirty {
                Text("⌘S to save")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 26)
        .background(Theme.pill.opacity(0.4))
        .overlay(alignment: .top) { Separator() }
        .accessibilityElement(children: .combine)
    }

    private func toggleAssistant() {
        withAnimation(Motion.enabled(Motion.overlay, reduce: reduceMotion)) {
            app.codeAssistantOpen.toggle()
        }
    }

    /// Nothing mounted and nothing to fall back on: the way in.
    private var connectState: some View {
        VStack(alignment: .leading, spacing: 16) {
            EmptyState(
                icon: "folder",
                title: "No workspace mounted",
                detail: "Open a folder to browse and edit it in place."
            )

            if !app.recentWorkspaces.isEmpty {
                Card(padding: 12, spacing: 8) {
                    CardHeader(title: "Recent workspaces")
                    CardContent(spacing: 1) {
                        ForEach(app.recentWorkspaces, id: \.self) { path in
                            SourceRow(selected: false) {
                                app.mountWorkspace(path)
                            } content: {
                                HStack(spacing: 7) {
                                    Image(systemName: "folder")
                                        .font(.system(size: 12))
                                        .foregroundStyle(Theme.muted)
                                    Text((path as NSString).lastPathComponent)
                                        .font(Typeface.ui)
                                        .foregroundStyle(Theme.bodyText)
                                        .lineLimit(1)
                                    Spacer()
                                    Text((path as NSString).deletingLastPathComponent)
                                        .font(Typeface.micro)
                                        .foregroundStyle(Theme.muted)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }
                        }
                    }
                }
            }

            AprilButton(variant: .secondary, title: "Open Folder…", systemImage: "folder.badge.plus") {
                app.pickWorkspace()
            }

            if let notice = app.workspaceNotice {
                Text(notice)
                    .font(Typeface.ui)
                    .foregroundStyle(Theme.ink)
            }
        }
        .frame(maxWidth: 420, alignment: .leading)
    }

}

/// The docked editor assistant. Non-modal: it never traps focus, Escape closes
/// it, and every reply keeps its own apply actions.
struct CodeAssistantPanel: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var prompt = ""
    @FocusState private var promptFocused: Bool

    private var contextLabel: String {
        let name = app.codePane.split(separator: "/").last.map(String.init) ?? "no file"
        return app.selectedCode().isEmpty ? "\(name) · whole file" : "\(name) · selection"
    }

    var body: some View {
        VStack(spacing: 0) {
            Separator()
            header
            transcript
            composer
        }
        .background(Theme.card)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Code assistant")
        .onExitCommand(perform: close)
        .task { promptFocused = true }
    }

    private var header: some View {
        HStack(spacing: 7) {
            Image(systemName: "sparkles")
                .font(.system(size: 13))
                .foregroundStyle(Theme.accent)
                .accessibilityHidden(true)
            MicroLabel(text: "Code assistant")
            Text(contextLabel)
                .font(Typeface.micro)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 6)
            if !app.codeAssistant.isEmpty {
                Button("Clear") {
                    app.codeAssistant.removeAll()
                    app.codeAssistantError = nil
                }
                .font(Typeface.micro)
                .foregroundStyle(Theme.accent)
                .buttonStyle(.plain)
                .focusRing().actionTarget()
                .accessibilityLabel("Clear assistant conversation")
            }
            ChromeIconButton(system: "xmark", help: "Close code assistant", size: 24, action: close)
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(height: 38)
    }

    private var transcript: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if app.codeAssistant.isEmpty {
                    Text("Ask for a change, an explanation, or a fix. The open file and any selected text go with the question.")
                        .font(Typeface.ui)
                        .foregroundStyle(Theme.muted)
                }
                ForEach(app.codeAssistant) { message in
                    CodeAssistantMessage(message: message)
                }
                if app.codeAssistantBusy {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Thinking…")
                            .font(Typeface.ui)
                            .foregroundStyle(Theme.muted)
                    }
                    .accessibilityLabel("Assistant is thinking")
                }
                if let error = app.codeAssistantError {
                    Text(error)
                        .font(Typeface.ui)
                        .foregroundStyle(Theme.ink)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .purpleScrollBar()
        }
        .scrollIndicators(.hidden)
    }

    private var composer: some View {
        HStack(spacing: 8) {
            TextField("Ask about this code…", text: $prompt)
                .textFieldStyle(.plain)
                .font(Typeface.ui)
                .focused($promptFocused)
                .onSubmit(send)
                .accessibilityLabel("Ask the code assistant")
                .fieldStyle()
            AprilButton(
                variant: .primary,
                size: .xs,
                title: "Send",
                isDisabled: prompt.trimmingCharacters(in: .whitespaces).isEmpty || app.codeAssistantBusy
            ) {
                send()
            }
            .keyboardShortcut(.return, modifiers: .command)
        }
        .padding(12)
        .overlay(alignment: .top) { Separator() }
    }

    private func send() {
        let question = prompt
        guard !question.trimmingCharacters(in: .whitespaces).isEmpty, !app.codeAssistantBusy else { return }
        prompt = ""
        Task { await app.askCode(question) }
    }

    private func close() {
        withAnimation(Motion.enabled(Motion.overlay, reduce: reduceMotion)) {
            app.codeAssistantOpen = false
        }
    }
}

private struct CodeAssistantMessage: View {
    @Environment(AppState.self) private var app
    let message: CodeMessage

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(message.role == .user ? "You" : "Assistant")
                .font(Typeface.overline)
                .foregroundStyle(message.role == .user ? Theme.muted : Theme.accent)

            if message.role == .assistant {
                MarkdownView(text: message.text, measure: nil)
            } else {
                Text(message.text)
                    .font(Typeface.ui)
                    .foregroundStyle(Theme.bodyText)
                    .textSelection(.enabled)
            }

            if message.role == .assistant {
                HStack(spacing: 12) {
                    applyButton("Copy") { app.copy(message.text) }
                    applyButton("Insert") { app.applyCode(message.text, replaceSelection: false) }
                    applyButton("Replace selection") { app.applyCode(message.text, replaceSelection: true) }
                        .disabled(app.codeSelection.length == 0)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(message.role == .user ? "You asked" : "Assistant replied")
    }

    private func applyButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(Typeface.micro)
            .foregroundStyle(Theme.accent)
            .buttonStyle(.plain)
            .focusRing()
            .actionTarget()
    }
}

/// The editable code surface. `NSTextView` gives undo, selection and IME for
/// free; Command-S is intercepted here so saving works from the keyboard even
/// when the toolbar button is gone.
private struct CodeEditor: NSViewRepresentable {
    @Binding var text: String
    @Binding var selection: NSRange
    var label: String
    var fontSize: Double
    var editable: Bool
    var onSave: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = false
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false

        let textView = EditorTextView()
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        textView.textColor = .labelColor
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 14, height: 12)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.string = text
        textView.isEditable = editable
        textView.setAccessibilityLabel(label)
        textView.setAccessibilityHelp("Command-S saves. Edits stay unsaved until you save.")
        textView.onSave = onSave
        textView.delegate = context.coordinator

        scroll.documentView = textView
        PurpleScrollBar.attach(to: scroll)
        context.coordinator.textView = textView
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? EditorTextView else { return }
        context.coordinator.parent = self
        textView.onSave = onSave
        textView.isEditable = editable
        textView.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        textView.setAccessibilityLabel(label)
        guard textView.string != text else { return }
        let restore = selection
        textView.string = text
        let length = (text as NSString).length
        guard restore.location != NSNotFound, restore.location <= length else {
            textView.setSelectedRange(NSRange(location: length, length: 0))
            return
        }
        textView.setSelectedRange(
            NSRange(location: restore.location, length: min(restore.length, length - restore.location))
        )
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CodeEditor
        weak var textView: NSTextView?

        init(_ parent: CodeEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.selection = textView.selectedRange()
        }
    }
}

private final class EditorTextView: NSTextView {
    var onSave: (() -> Void)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "s" {
            onSave?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// The Code rail, hosted in the shared sidebar.
struct CodeRail: View {
    @Environment(AppState.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            SourceGroupHeader(text: "Workspace") {
                if app.workspacePath.isEmpty {
                    connectButton
                } else {
                    workspaceMenu
                }
            }
            if !app.workspaceLabel.isEmpty {
                Text(app.workspaceLabel)
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 6)
                    .help(app.workspacePath)
            }
            ForEach(app.files) { file in
                FileNodeView(file: file, selected: app.codePane)
            }
            if app.files.isEmpty {
                Text("No files mounted")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }
        }
    }

    private var connectButton: some View {
        Button {
            app.pickWorkspace()
        } label: {
            Image(systemName: "folder.badge.plus")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Theme.accent)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Theme.accent.opacity(0.12)))
                .overlay(
                    Circle().strokeBorder(Theme.accent.opacity(0.35), lineWidth: 0.75)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusRing()
        .actionTarget()
        .help("Open a workspace folder")
        .accessibilityLabel("Open a workspace folder")
    }

    private var workspaceMenu: some View {
        Menu {
            Button("New File…") { app.beginCodePrompt(.newFile) }
            Button("New Folder…") { app.beginCodePrompt(.newFolder) }
            Button("Paste") { app.pasteCode() }
                .disabled(app.fileClipboard == nil)
            Divider()
            WorkspaceCommands()
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.muted)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Workspace actions")
        .accessibilityLabel("Workspace actions")
    }
}

private struct FileNodeView: View {
    @Environment(AppState.self) private var app
    let file: WorkspaceFile
    let selected: String
    @State private var open = true

    private var dirty: Bool { app.codeDirty.contains(file.path) }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            SourceRow(
                selected: !file.isDirectory && selected == file.path,
                accessibilityValue: file.isDirectory
                    ? (open ? "folder, expanded" : "folder, collapsed")
                    : (dirty ? "file, unsaved changes" : "file")
            ) {
                if file.isDirectory {
                    open.toggle()
                    app.codeFolder = file.path
                } else {
                    app.codePane = file.path
                    app.codeFolder = (file.path as NSString).deletingLastPathComponent
                    app.codeSelection = NSRange(location: 0, length: 0)
                }
            } content: {
                HStack(spacing: 5) {
                    if file.isDirectory {
                        Image(systemName: open ? "chevron.down" : "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.muted)
                            .frame(width: 9)
                        Image(systemName: "folder")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.muted)
                    } else {
                        Spacer().frame(width: 9)
                        Image(systemName: "doc.text")
                            .font(.system(size: 13))
                            .foregroundStyle(selected == file.path ? Theme.accent : Theme.muted)
                    }
                    Text(file.name)
                        .font(Typeface.meta)
                        .foregroundStyle(selected == file.path ? Theme.ink : Theme.bodyText)
                        .lineLimit(1)
                    Spacer()
                    if dirty {
                        Circle()
                            .fill(Theme.accent)
                            .frame(width: 5, height: 5)
                            .accessibilityHidden(true)
                    }
                }
            }
            .contextMenu { contextMenu }

            if file.isDirectory, open {
                ForEach(file.children) { child in
                    FileNodeView(file: child, selected: selected)
                        .padding(.leading, 11)
                }
            }
        }
    }

    @ViewBuilder
    private var contextMenu: some View {
        if file.isDirectory {
            Button("New File…") { app.beginCodePrompt(.newFile, in: file.path) }
            Button("New Folder…") { app.beginCodePrompt(.newFolder, in: file.path) }
            Button("Paste Into Folder") {
                app.codeFolder = file.path
                app.pasteCode()
            }
            .disabled(app.fileClipboard == nil)
            Divider()
        }
        Button("Cut") { app.cutCode(file.path) }
        Button("Copy") { app.copyCode(file.path) }
        Button("Rename…") { app.beginCodePrompt(.rename, target: file.path) }
        Divider()
        Button("Move to Trash", role: .destructive) { app.codeDeleteTarget = file.path }
    }
}
