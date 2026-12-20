import AppKit
import SwiftUI

/// The APRIL-owned window that mirrors the Playwright page. The Python side
/// streams JPEG frames and accepts forwarded input; this is a viewer, not a
/// second browser.
@MainActor
final class BrowserWindowController {
    private var window: NSWindow?

    func show(app: AppState) {
        if window == nil {
            let root = BrowserWindowView(close: { [weak self] in self?.hide() })
                .environment(app)
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1200, height: 850),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.title = "APRIL Browser"
            window.contentView = NSHostingView(rootView: root)
            window.isReleasedWhenClosed = false
            window.minSize = NSSize(width: 720, height: 480)
            window.center()
            self.window = window
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func hide() {
        window?.orderOut(nil)
    }
}

enum BrowserInput: Sendable {
    case mouse(String, Double, Double, Double)
    case text(String)
    case key(String)
}

struct BrowserWindowView: View {
    @Environment(AppState.self) private var app
    let close: () -> Void

    @State private var status = BrowserStatus()
    @State private var frame: NSImage?
    @State private var frameID = 0
    @State private var urlText = ""

    var body: some View {
        VStack(spacing: 0) {
            header
            Separator()
            BrowserCanvas(
                image: frame,
                pageSize: CGSize(width: status.width, height: status.height)
            ) { input in
                Task { await send(input) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
            footer
        }
        .background(Theme.canvas)
        .task {
            try? await app.client.browserPrewarm()
            await poll()
        }
        .onChange(of: status.url) { _, value in
            if !value.isEmpty { urlText = value }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                Task { try? await app.client.browserBack() }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusRing().actionTarget()
            .accessibilityLabel("Back")
            .disabled(!status.open)

            Button {
                Task { try? await app.client.browserReload() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusRing().actionTarget()
            .accessibilityLabel("Reload")
            .disabled(!status.open)

            TextField("https://…", text: $urlText)
                .textFieldStyle(.plain)
                .fieldStyle()
                .onSubmit(navigate)
                .accessibilityLabel("Address")

            if !status.available {
                Text("runtime unavailable")
                    .font(Typeface.micro)
                    .foregroundStyle(Theme.muted)
            }

            Button("Close") { close() }
                .controlSize(.large)
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(status.open ? Theme.accent : Theme.muted)
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
            Text(status.open ? "APRIL is driving" : "No page open")
                .font(Typeface.micro)
                .foregroundStyle(Theme.muted)
            Spacer(minLength: 12)
            Text(status.lastAction)
                .font(Typeface.micro)
                .foregroundStyle(Theme.bodyText)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 14)
        .frame(height: 30)
        .overlay(alignment: .top) { Separator() }
    }

    private func navigate() {
        let value = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        let url = value.contains("://") ? value : "https://\(value)"
        urlText = url
        Task { try? await app.client.browserNavigate(url) }
    }

    private func send(_ input: BrowserInput) async {
        switch input {
        case let .mouse(event, x, y, deltaY):
            try? await app.client.browserMouse(event: event, x: x, y: y, deltaY: deltaY)
        case let .text(text):
            try? await app.client.browserText(text)
        case let .key(key):
            try? await app.client.browserKey(key)
        }
    }

    private func poll() async {
        var tick = 0
        while !Task.isCancelled {
            if tick % 20 == 0, let next = try? await app.client.fetchBrowserStatus() {
                status = next
            }
            if let result = try? await app.client.fetchBrowserFrame(after: frameID),
               let data = result.data,
               let image = NSImage(data: data) {
                frame = image
                frameID = result.id
            }
            tick += 1
            try? await Task.sleep(for: .milliseconds(50))
        }
    }
}

struct BrowserCanvas: NSViewRepresentable {
    let image: NSImage?
    let pageSize: CGSize
    let onInput: (BrowserInput) -> Void

    func makeNSView(context: Context) -> BrowserCanvasView {
        let view = BrowserCanvasView()
        view.onInput = onInput
        return view
    }

    func updateNSView(_ view: BrowserCanvasView, context: Context) {
        view.onInput = onInput
        view.pageSize = pageSize
        view.image = image
    }
}

final class BrowserCanvasView: NSView {
    var onInput: ((BrowserInput) -> Void)?
    var pageSize = CGSize(width: 1200, height: 780)
    var image: NSImage? {
        didSet { needsDisplay = true }
    }

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.window?.makeFirstResponder(self)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        bounds.fill()
        guard let image else { return }
        image.draw(in: imageRect, from: .zero, operation: .copy, fraction: 1)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = pagePoint(event.locationInWindow)
        onInput?(.mouse("click", point.x, point.y, 0))
    }

    override func scrollWheel(with event: NSEvent) {
        let point = pagePoint(event.locationInWindow)
        onInput?(.mouse("wheel", point.x, point.y, Double(event.scrollingDeltaY)))
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) || flags.contains(.control) || flags.contains(.option) {
            super.keyDown(with: event)
            return
        }
        if let key = Self.specialKey(event) {
            onInput?(.key(key))
            return
        }
        if let characters = event.characters, !characters.isEmpty {
            onInput?(.text(characters))
            return
        }
        super.keyDown(with: event)
    }

    private var imageRect: CGRect {
        guard let image, image.size.width > 0, image.size.height > 0 else {
            return .zero
        }
        let scale = min(
            bounds.width / image.size.width,
            bounds.height / image.size.height
        )
        let size = CGSize(
            width: image.size.width * scale,
            height: image.size.height * scale
        )
        return CGRect(
            x: (bounds.width - size.width) / 2,
            y: (bounds.height - size.height) / 2,
            width: size.width,
            height: size.height
        )
    }

    /// View point → page CSS pixel. The view is unflipped, so y runs upward.
    private func pagePoint(_ windowPoint: NSPoint) -> (x: Double, y: Double) {
        let local = convert(windowPoint, from: nil)
        let rect = imageRect
        guard rect.width > 0, rect.height > 0 else { return (0, 0) }
        let x = (local.x - rect.minX) / rect.width * pageSize.width
        let y = (rect.maxY - local.y) / rect.height * pageSize.height
        return (
            max(0, min(pageSize.width, x)),
            max(0, min(pageSize.height, y))
        )
    }

    private static func specialKey(_ event: NSEvent) -> String? {
        switch event.keyCode {
        case 36, 76: return "Enter"
        case 48: return "Tab"
        case 53: return "Escape"
        case 51: return "Backspace"
        case 117: return "Delete"
        case 123: return "ArrowLeft"
        case 124: return "ArrowRight"
        case 125: return "ArrowDown"
        case 126: return "ArrowUp"
        case 115: return "Home"
        case 119: return "End"
        case 116: return "PageUp"
        case 121: return "PageDown"
        default: return nil
        }
    }
}
