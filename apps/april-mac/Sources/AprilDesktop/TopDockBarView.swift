import AppKit
import SwiftUI

/// The utilities that used to live in the 52pt dock, now a quiet row inside
/// the content sheet's top bar: browser, body telemetry, live logs.
struct PanelUtilities: View {
    @Environment(AppState.self) private var app
    @State private var bodyOpen = false

    var body: some View {
        HStack(spacing: 2) {
            if !app.sidebarVisible && !app.settingsOpen {
                ChromeIconButton(
                    system: "sidebar.left",
                    help: "Show sidebar  ⌘\\",
                    size: 28
                ) {
                    app.sidebarVisible = true
                }
            }

            ChromeIconButton(
                system: "globe",
                help: "APRIL browser",
                size: 28
            ) {
                app.openBrowserWindow()
            }

            ChromeIconButton(
                system: "sensor.tag.radiowaves.forward",
                help: "Body telemetry",
                active: bodyOpen,
                size: 28
            ) {
                bodyOpen.toggle()
            }
            .popover(isPresented: $bodyOpen, arrowEdge: .bottom) {
                BodyTelemetryPopover()
            }

            ChromeIconButton(
                system: "info.circle",
                help: "Live logs  ⌘I",
                active: app.logsOpen,
                size: 28
            ) {
                app.logsOpen.toggle()
            }
        }
    }
}

/// The dock's learning indicator: four ring segments for the engine stages,
/// filled by the live `status: learn` events. Click opens Learning. It replaces
/// the old back/forward arrows; the ring is the progress, the tooltip is the
/// detail, and the brain glyph is the shortcut.
struct LearningIndicator: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        if let activity = app.learningActivity, activity.active {
            Button {
                app.select(.learning)
            } label: {
                HStack(spacing: 6) {
                    ZStack {
                        Circle()
                            .stroke(Theme.hairline, lineWidth: 1)
                        CirclingProgress(reduceMotion: reduceMotion)
                            .frame(width: 16, height: 16)
                        Image(systemName: "brain.head.profile")
                            .font(.system(size: 8, weight: .medium))
                            .foregroundStyle(Theme.accent)
                    }
                    .frame(width: 16, height: 16)

                    ProgressCapsule(percent: activity.percent)
                        .frame(width: 40, height: 4)

                    Text("\(activity.percent)%")
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(Theme.bodyText)
                        .frame(width: 30, alignment: .trailing)
                }
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(Capsule().fill(hovering ? Theme.hover : Theme.pill))
                .contentShape(Capsule())
            }
            .buttonStyle(TactileButtonStyle())
            .focusRing()
            .onHover { hovering = $0 }
            .animation(Motion.fade, value: hovering)
            .animation(Motion.enabled(Motion.fade, reduce: reduceMotion), value: activity.percent)
            .help(tooltip(activity))
            .accessibilityLabel("Learning")
            .accessibilityValue(accessibilityValue(activity))
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
        }
    }

    private func tooltip(_ activity: LearningActivity) -> String {
        var text = "Learning \(activity.target.capitalized) · \(activity.stage?.title ?? "Judging") · \(activity.percent)%"
        if activity.total > 1 {
            text += " · candidate \(min(activity.step + 1, activity.total))/\(activity.total)"
        }
        return text
    }

    private func accessibilityValue(_ activity: LearningActivity) -> String {
        var text = "\(activity.percent) percent, \(activity.stage?.title ?? "judging") \(activity.target)"
        if activity.total > 1 {
            text += ", candidate \(min(activity.step + 1, activity.total)) of \(activity.total)"
        }
        return text
    }
}

private struct ProgressCapsule: View {
    let percent: Int

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.hairline)
                Capsule()
                    .fill(Theme.accent)
                    .frame(width: proxy.size.width * CGFloat(min(max(percent, 0), 100)) / 100)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct CirclingProgress: NSViewRepresentable {
    var reduceMotion: Bool

    func makeNSView(context: Context) -> SpinnerView { SpinnerView() }

    func updateNSView(_ nsView: SpinnerView, context: Context) {
        nsView.animate = !reduceMotion
    }
}

/// Compositor-only spinner: Core Animation rotates the arc, so the dock redraws
/// nothing per frame (the old SwiftUI pulse cost ~40% CPU through AppKit's
/// window drag-region pass).
private final class SpinnerView: NSView {
    private let arc = CAShapeLayer()
    var animate = false {
        didSet {
            if oldValue != animate { updateAnimation() }
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(arc)
        arc.fillColor = NSColor.clear.cgColor
        arc.lineWidth = 1.8
        arc.lineCap = .round
        arc.strokeStart = 0
        arc.strokeEnd = 0.24
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        arc.frame = bounds
        arc.path = CGPath(ellipseIn: bounds.insetBy(dx: 1.2, dy: 1.2), transform: nil)
        arc.strokeColor = Theme.accentNSColor.cgColor
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateAnimation()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        arc.strokeColor = Theme.accentNSColor.cgColor
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func updateAnimation() {
        arc.removeAnimation(forKey: "spin")
        guard animate else { return }
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0
        spin.toValue = Double.pi * 2
        spin.duration = 1.2
        spin.repeatCount = .infinity
        spin.isRemovedOnCompletion = false
        arc.add(spin, forKey: "spin")
    }
}

/// Window controls drawn into the dock: 14pt, vertically centred in the 52pt
/// bar. Native titlebar buttons are hidden in `WindowProbeView`.
struct WindowControls: View {
    @Environment(\.controlActiveState) private var activeState
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 2) {
            dot(0xFF5F57, symbol: "xmark", label: "Close") {
                WindowRef.shared.window?.performClose(nil)
            }
            dot(0xFEBC2E, symbol: "minus", label: "Minimize") {
                WindowRef.shared.window?.miniaturize(nil)
            }
            dot(0x28C840, symbol: "arrow.up.left.and.arrow.down.right", label: "Zoom or full screen") {
                guard let window = WindowRef.shared.window else { return }
                if NSEvent.modifierFlags.contains(.option) {
                    window.zoom(nil)
                } else {
                    window.toggleFullScreen(nil)
                }
            }
        }
        .opacity(activeState == .inactive ? 0.5 : 1)
        .onHover { hovering = $0 }
        .animation(Motion.fade, value: hovering)
        .animation(Motion.fade, value: activeState)
    }

    private func dot(_ hex: UInt32, symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Circle().fill(Color(hex: hex))
                if hovering {
                    Image(systemName: symbol)
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Color.black.opacity(0.55))
                }
            }
            .overlay(Circle().strokeBorder(Color.black.opacity(0.10), lineWidth: 1))
            .frame(width: 14, height: 14)
            .frame(width: 24, height: 24)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusRing()
        .accessibilityLabel(label)
        .help(label)
    }
}

// MARK: - Body telemetry popover

/// The body at a glance, opened from the dock's telemetry button: limb
/// switcher, link trend, last probed metrics, and risk. Reads the same
/// `devices` and `bodyPane` the Body settings page uses, so picking a limb here also
/// selects it there.
struct BodyTelemetryPopover: View {
    @Environment(AppState.self) private var app

    private var selected: ESP32DeviceNode? {
        app.devices.first { $0.id == app.bodyPane } ?? app.devices.first
    }

    private var live: Bool { selected?.online == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    StatusDot(color: live ? Theme.accent : Theme.muted)
                    MicroLabel(text: "Body telemetry")
                        .lineLimit(1)
                        .fixedSize()
                    if let device = selected {
                        Text("· \(device.name)")
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.bodyText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(device.address)
                    }
                }
                Spacer(minLength: 8)
                if app.devices.count > 1 {
                    chips
                }
            }

            if let device = selected {
                modules(device)
            } else {
                idle
            }
        }
        .padding(12)
        .frame(width: 620)
        .accessibilityElement(children: .contain)
    }

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(app.devices) { device in
                    chip(device)
                }
            }
            .padding(.horizontal, 1)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: 300)
    }

    private func chip(_ device: ESP32DeviceNode) -> some View {
        let active = device.id == selected?.id
        return Button { app.bodyPane = device.id } label: {
            HStack(spacing: 5) {
                Image(systemName: device.online ? "circle.fill" : "circle")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(active ? Theme.accent : Theme.muted)
                    .accessibilityHidden(true)
                Text(device.name)
                    .font(Typeface.micro)
                    .foregroundStyle(active ? Theme.ink : Theme.muted)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(Capsule().fill(active ? Theme.accentSoft : Theme.pill))
            .overlay(Capsule().strokeBorder(active ? Theme.accent : Theme.hairline, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(TactileButtonStyle(radius: 12))
        .focusRing()
        .accessibilityLabel(device.name)
        .accessibilityValue(device.online ? "online" : (device.checked ? "offline" : "unprobed"))
    }

    private func modules(_ device: ESP32DeviceNode) -> some View {
        HStack(alignment: .top, spacing: 8) {
            DockCard(
                title: "Link",
                badge: device.online ? "online" : (device.checked ? "offline" : "unprobed")
            ) {
                HStack(spacing: 8) {
                    if device.sparkline.count > 1 {
                        Sparkline(values: device.sparkline, filled: true)
                            .frame(height: 30)
                    } else {
                        Text("No samples yet")
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    AprilButton(
                        variant: .outline,
                        size: .xs,
                        title: "Probe",
                        isDisabled: !app.runtime.isLive
                    ) {
                        Task { await app.probeLimb(id: device.id) }
                    }
                }
            }

            DockCard(
                title: "Metrics",
                badge: device.checked ? "\(device.metrics.count) readings" : "unread"
            ) {
                if device.metrics.isEmpty {
                    Text("No metrics yet")
                        .font(Typeface.micro)
                        .foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(spacing: 6) {
                        ForEach(device.metrics.prefix(3)) { metric in
                            DockStat(label: metric.label, value: metric.value)
                        }
                    }
                }
            }

            DockCard(title: "Status", badge: "risk \(device.risk)") {
                VStack(alignment: .leading, spacing: 3) {
                    statusLine("Kind", device.kind)
                    statusLine("Transport", device.address.hasPrefix("http") ? "http" : "serial")
                    statusLine("Source", device.source)
                    if let error = device.error {
                        Text(error)
                            .font(Typeface.micro)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                    }
                }
            }
        }
        .frame(minHeight: 96)
    }

    private func statusLine(_ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            MicroLabel(text: label)
                .frame(width: 82, alignment: .leading)
            Text(value)
                .font(Typeface.metaMedium)
                .foregroundStyle(Theme.bodyText)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    private var idle: some View {
        HStack(spacing: 12) {
            Image(systemName: "sensor.tag.radiowaves.forward")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Theme.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("No limb registered")
                    .font(Typeface.uiMedium)
                    .foregroundStyle(Theme.ink)
                Text("Add one in Settings → Body and it appears here.")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            }
            Spacer()
            Text("Standby")
                .font(Typeface.overline)
                .foregroundStyle(Theme.muted)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(Capsule().fill(Theme.pill))
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .frame(height: 96)
    }
}

/// A popover card: uppercase label, one reading on the right, content below.
private struct DockCard<Content: View>: View {
    let title: String
    let badge: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                MicroLabel(text: title)
                Spacer(minLength: 4)
                Text(badge)
                    .font(Typeface.metaMedium)
                    .foregroundStyle(Theme.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 0)
            content
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .cardSurface(radius: Radius.sm)
    }
}

private struct DockStat: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            MicroLabel(text: label)
                .lineLimit(1)
            Text(value)
                .font(Typeface.metaMedium)
                .foregroundStyle(Theme.bodyText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                .fill(Theme.pill)
        )
    }
}
