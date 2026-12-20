import AppKit
import SwiftUI

/// A trackless purple scroll thumb over the enclosing `NSScrollView`.
/// Apply inside the scroll content: `ScrollView { content.purpleScrollBar() }`.
///
/// The thumb is a layer-backed bar (compositor moves it, so it tracks the
/// content sub-pixel smoothly), its length is the visible fraction of the
/// content, it fades in while scrolling and out when still, and it has no
/// track, gutter or native scroller behind it. `axis` picks the edge.
struct PurpleScrollBar: NSViewRepresentable {
    var axis: Axis = .vertical

    func makeNSView(context: Context) -> Installer { Installer(axis: axis) }

    func updateNSView(_ nsView: Installer, context: Context) {
        nsView.axis = axis
        nsView.install()
    }

    /// For AppKit-owned scroll views (the code editor) that a SwiftUI modifier
    /// cannot reach.
    @MainActor
    static func attach(to scroll: NSScrollView, axis: Axis = .vertical) {
        suppressNativeScrollers(scroll)
        // SwiftUI reconfigures its scroll view on updates; without this the
        // thumb would stop tracking the content.
        if !scroll.contentView.postsBoundsChangedNotifications {
            scroll.contentView.postsBoundsChangedNotifications = true
        }
        if let existing = scroll.subviews.compactMap({ $0 as? Thumb }).first {
            existing.refresh()
            return
        }
        let thumb = Thumb(scroll: scroll, axis: axis)
        scroll.addSubview(thumb)
        thumb.refresh()
        Task { @MainActor in thumb.refresh() }
    }

    /// `.scrollIndicators(.hidden)` does not always reach the AppKit scroller
    /// (macOS "Show scroll bars: Always" keeps a legacy track), so the native
    /// scroller is switched off where the thumb lands.
    @MainActor
    static func suppressNativeScrollers(_ scroll: NSScrollView) {
        if scroll.hasVerticalScroller { scroll.hasVerticalScroller = false }
        if scroll.hasHorizontalScroller { scroll.hasHorizontalScroller = false }
        if scroll.scrollerStyle != .overlay { scroll.scrollerStyle = .overlay }
    }

    @MainActor
    final class Installer: NSView {
        var axis: Axis

        init(axis: Axis) {
            self.axis = axis
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            Task { @MainActor [weak self] in self?.install() }
        }

        override func layout() {
            super.layout()
            install()
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func install() {
            guard let scroll = enclosingScrollView else { return }
            PurpleScrollBar.attach(to: scroll, axis: axis)
        }
    }
}

@MainActor
private final class Thumb: NSView {
    private weak var scroll: NSScrollView?
    private let axis: Axis
    private var dragging = false
    private var lastDrag: CGFloat = 0
    private var shown = false
    private var hideTask: Task<Void, Never>?

    private let thickness: CGFloat = 4
    private let edgeInset: CGFloat = 3

    init(scroll: NSScrollView, axis: Axis) {
        self.axis = axis
        self.scroll = scroll
        super.init(frame: .zero)
        setAccessibilityElement(false)
        wantsLayer = true
        layer?.cornerRadius = thickness / 2
        alphaValue = 0
        updateColor()

        scroll.contentView.postsBoundsChangedNotifications = true
        scroll.contentView.postsFrameChangedNotifications = true
        scroll.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(scrolled),
            name: NSView.boundsDidChangeNotification,
            object: scroll.contentView
        )
        for object: NSView in [scroll, scroll.contentView, scroll.documentView].compactMap({ $0 }) {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(refresh),
                name: NSView.frameDidChangeNotification,
                object: object
            )
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        layer?.cornerRadius = thickness / 2
        updateColor()
    }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Hidden means untouchable, like the system overlay scrollers.
        guard shown else { return nil }
        // The point arrives in the superview's coordinates; only the bar itself
        // (plus 2pt) takes clicks, so the rest keeps scrolling the content.
        let local = convert(point, from: superview)
        return bounds.insetBy(dx: -2, dy: -2).contains(local) ? self : nil
    }

    /// The content moved: place the bar and keep it on screen for a moment.
    @objc private func scrolled() {
        refresh()
        show()
    }

    private func show() {
        hideTask?.cancel()
        if !shown {
            shown = true
            fade(to: 1)
        }
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(0.9))
            guard let self, !Task.isCancelled, !self.dragging else { return }
            self.shown = false
            self.fade(to: 0)
        }
    }

    private func fade(to alpha: CGFloat) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.44
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = alpha
        }
    }

    private func hideImmediately() {
        isHidden = true
        shown = false
        hideTask?.cancel()
        layer?.removeAllAnimations()
        alphaValue = 0
    }

    /// Positions the bar: visible fraction of the content, at the current offset.
    @objc func refresh() {
        guard let scroll, let document = scroll.documentView else {
            hideImmediately()
            return
        }
        let clip = scroll.contentView
        let vertical = axis == .vertical
        let viewport = vertical ? clip.bounds.height : clip.bounds.width
        let content = vertical ? document.bounds.height : document.bounds.width
        let offset = vertical ? clip.bounds.origin.y : clip.bounds.origin.x
        let maxOffset = max(0, content - viewport)
        guard maxOffset > 1, viewport > 0 else {
            hideImmediately()
            return
        }

        let length = max(28, viewport * viewport / max(content, 1))
        let progress = min(max(offset / maxOffset, 0), 1)
        let travel = max(0, viewport - length)
        let target: NSRect
        if vertical {
            target = NSRect(
                x: max(0, scroll.bounds.maxX - thickness - edgeInset),
                y: scroll.isFlipped
                    ? clip.frame.minY + 2 + progress * travel
                    : clip.frame.maxY - 2 - length - progress * travel,
                width: thickness,
                height: length
            )
        } else {
            target = NSRect(
                x: clip.frame.minX + 2 + progress * travel,
                y: scroll.isFlipped
                    ? clip.frame.maxY - thickness - edgeInset
                    : clip.frame.minY + edgeInset,
                width: length,
                height: thickness
            )
        }
        if isHidden { isHidden = false }
        guard target != frame else { return }
        frame = target
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColor()
    }

    private func updateColor() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = Theme.accentNSColor
                .withAlphaComponent(dragging ? 1 : 0.8)
                .cgColor
        }
    }

    override func mouseDown(with event: NSEvent) {
        dragging = true
        lastDrag = dragValue(event)
        hideTask?.cancel()
        updateColor()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let scroll, let document = scroll.documentView, let container = superview else { return }
        let clip = scroll.contentView
        let vertical = axis == .vertical
        let viewport = vertical ? clip.bounds.height : clip.bounds.width
        let content = vertical ? document.bounds.height : document.bounds.width
        let maxOffset = max(0, content - viewport)
        guard maxOffset > 0 else { return }

        let value = dragValue(event)
        let delta = vertical && !container.isFlipped ? lastDrag - value : value - lastDrag
        lastDrag = value
        let travel = max(1, viewport - (vertical ? bounds.height : bounds.width))
        let origin = vertical ? clip.bounds.origin.y : clip.bounds.origin.x
        let next = min(max(0, origin + delta * (maxOffset / travel)), maxOffset)
        clip.scroll(
            to: vertical
                ? NSPoint(x: clip.bounds.origin.x, y: next)
                : NSPoint(x: next, y: clip.bounds.origin.y)
        )
        scroll.reflectScrolledClipView(clip)
        refresh()
    }

    override func mouseUp(with event: NSEvent) {
        dragging = false
        updateColor()
        show()
    }

    override func scrollWheel(with event: NSEvent) {
        scroll?.scrollWheel(with: event)
    }

    private func dragValue(_ event: NSEvent) -> CGFloat {
        let point = superview?.convert(event.locationInWindow, from: nil)
            ?? event.locationInWindow
        return axis == .vertical ? point.y : point.x
    }
}

extension View {
    /// Adds the purple thumb for the enclosing `ScrollView` edge.
    func purpleScrollBar(axis: Axis = .vertical) -> some View {
        background(PurpleScrollBar(axis: axis))
    }
}
