import AppKit
import Observation
import SwiftUI

/// Where the Island sits on one display.
struct IslandMetrics: Equatable {
    var screen = CGRect.zero
    /// Width of the notch, when the display has one.
    var notch: CGFloat?
    var pillHeight: CGFloat = 26
    var center: CGFloat = 0
    var gap: CGFloat = 0
    /// Of the open Island, without the room around it for the shadow.
    var open = CGSize(width: 580, height: 330)
    /// Room around the open Island for its shadow.
    static let margin: CGFloat = 18
    /// The curve that joins the pill to the top edge.
    static let flare: CGFloat = 6
    static let tabs: CGFloat = 38

    init() {}
    init(screen: NSScreen, settings: IslandSettings) {
        self.screen = screen.frame
        center = screen.frame.midX
        let top = screen.safeAreaInsets.top
        var bar = screen.frame.maxY - screen.visibleFrame.maxY
        // The menu bar may be set to hide.
        if bar < 20 || bar > 60 { bar = 26 }
        if top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            notch = screen.frame.width - left.width - right.width
            center = (left.maxX + right.minX) / 2
            pillHeight = top
        } else {
            pillHeight = settings.pillHeight > 0 ? settings.pillHeight : bar
            center += settings.offset
            gap = settings.gap
        }
        size(settings)
    }
    /// For the preview in Settings.
    init(preview width: CGFloat, settings: IslandSettings) {
        screen = CGRect(x: 0, y: 0, width: width, height: 400)
        center = width / 2
        pillHeight = settings.pillHeight > 0 ? settings.pillHeight : 26
        gap = settings.gap
        size(settings)
    }
    private mutating func size(_ settings: IslandSettings) {
        open = CGSize(width: min(max(settings.width, (notch ?? 0) + 200), screen.width - 40),
                      height: min(max(pillHeight, 26) + settings.height + Self.tabs, screen.height * 0.8))
        let half = open.width / 2 + Self.margin
        center = min(max(center, screen.minX + half), screen.maxX - half)
    }

    /// Joined to the top edge, or a capsule of its own below it.
    var isAttached: Bool { gap == 0 }

    private func frame(_ size: CGSize) -> CGRect { CGRect(x: (center - size.width / 2).rounded(), y: screen.maxY - size.height, width: size.width, height: size.height) }
    var openFrame: CGRect { frame(CGSize(width: open.width + Self.margin * 2, height: open.height + gap + Self.margin)) }
    func closedFrame(_ size: IslandSize) -> CGRect { frame(CGSize(width: size.total.width + Self.flare * 2, height: size.total.height + gap)) }
}

/// What the view of one display draws.
@MainActor @Observable final class IslandPlace {
    let display: CGDirectDisplayID
    var metrics = IslandMetrics()
    var isOpen = false
    var face = IslandFace()
    var size = IslandSize()
    /// In Settings nothing may start a camera or a shell.
    var isPreview = false
    init(display: CGDirectDisplayID) { self.display = display }
}

/// A panel that never makes Makista the active app, and takes the keyboard only for a field the user clicks.
final class IslandPanel: NSPanel {
    let place: IslandPlace
    private var allowsKeys = false
    private var shrinking: Task<Void, Never>?

    init(display: CGDirectDisplayID) {
        place = IslandPlace(display: display)
        super.init(contentRect: CGRect(x: 0, y: 0, width: 200, height: 30), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        // “Hide Makista” is meant for its windows. The Island belongs to the screen.
        canHide = false
        isReleasedWhenClosed = false
        isMovable = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        title = "Makista Island"
        contentView = IslandHost(place: place)
    }

    override var canBecomeKey: Bool { allowsKeys }
    override var canBecomeMain: Bool { false }
    // macOS would push the panel below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// Views besides text fields that want what is typed.
    private static func takesKeys(_ view: NSResponder) -> Bool {
        #if APPSTORE
        false
        #else
        view is IslandTerminalView
        #endif
    }

    /// The view that would take typing at a point, if any.
    static func field(at point: CGPoint, in window: NSWindow) -> NSView? {
        var view = window.contentView?.hitTest(point)
        while let now = view {
            if now is NSTextField && (now as? NSTextField)?.isEditable == true || (now as? NSTextView)?.isEditable == true || takesKeys(now) { return now }
            view = now.superview
        }
        return nil
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, Self.field(at: event.locationInWindow, in: self) != nil { takeKeys() }
        super.sendEvent(event)
    }

    func takeKeys() { allowsKeys = true; makeKey() }
    var isTyping: Bool { firstResponder is NSTextView || firstResponder.map(Self.takesKeys) == true }

    override func resignKey() {
        super.resignKey()
        allowsKeys = false
        makeFirstResponder(nil)
        IslandController.shared.closeSoon()
    }
    override func cancelOperation(_ sender: Any?) { IslandController.shared.close() }
    /// The menu bar still shows another app, so Quit, Close and Hide are not meant for Makista. They only close the Island.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // By key, so they work with every keyboard language.
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command,
              let key = event.characters(byApplyingModifiers: .command)?.lowercased(), ["q", "w", "h"].contains(key) else { return super.performKeyEquivalent(with: event) }
        IslandController.shared.close()
        return true
    }

    // MARK: Size

    private static func animation(_ settings: IslandSettings, opening: Bool) -> Animation? {
        if settings.motion == .none { return nil }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return .easeOut(duration: 0.12) }
        return settings.motion == .calm ? .easeInOut(duration: 0.22) : opening ? .spring(response: 0.34, dampingFraction: 0.78) : .spring(response: 0.3, dampingFraction: 0.9)
    }
    private static func change(_ animation: Animation?, _ body: () -> Void) {
        if let animation { withAnimation(animation, body) } else { var quiet = Transaction(); quiet.disablesAnimations = true; withTransaction(quiet, body) }
    }

    /// The panel grows before the drawing does and shrinks after it, so it never covers more of the menu bar than it draws on.
    func fit(_ face: IslandFace, _ settings: IslandSettings, animated: Bool) {
        let size = IslandSize.of(face, notch: place.metrics.notch, settings: settings, height: place.metrics.pillHeight)
        guard size != place.size || face != place.face || !animated else { return }
        let old = place.metrics.closedFrame(place.size), new = place.metrics.closedFrame(size)
        if !place.isOpen { shrinking?.cancel(); setFrame(animated ? old.union(new) : new, display: true) }
        Self.change(animated ? Self.animation(settings, opening: false) : nil) { place.face = face; place.size = size }
        if !place.isOpen, animated { settle() }
    }

    func grow(_ settings: IslandSettings) {
        shrinking?.cancel()
        setFrame(place.metrics.openFrame, display: true)
        orderFrontRegardless()
        Self.change(Self.animation(settings, opening: true)) { place.isOpen = true }
    }
    func shrink(_ settings: IslandSettings, now: Bool = false) {
        if isKeyWindow { makeFirstResponder(nil); allowsKeys = false; orderOut(nil); orderFrontRegardless() }
        Self.change(now ? nil : Self.animation(settings, opening: false)) { place.isOpen = false }
        settle(now: now)
    }
    private func settle(now: Bool = false) {
        shrinking?.cancel()
        if now { setFrame(place.metrics.closedFrame(place.size), display: true); return }
        shrinking = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(420))
            guard !Task.isCancelled, let self, !place.isOpen else { return }
            setFrame(place.metrics.closedFrame(place.size), display: true)
        }
    }
    func leave() { shrinking?.cancel(); orderOut(nil); contentView = nil }
}

/// Follows the pointer and takes dropped files. Everything drawn is SwiftUI inside it.
private final class IslandHost: NSView {
    private let place: IslandPlace
    private var urls: [URL] = []

    init(place: IslandPlace) {
        self.place = place
        super.init(frame: .zero)
        let view = IslandHostingView(rootView: IslandRoot(place: place))
        view.sizingOptions = []
        view.frame = bounds
        view.autoresizingMask = [.width, .height]
        addSubview(view)
        registerForDraggedTypes([.fileURL])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }

    override func mouseEntered(with event: NSEvent) { IslandController.shared.pointerEntered(place.display) }
    override func mouseExited(with event: NSEvent) { IslandController.shared.pointerLeft(place.display) }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        // Files that started on the shelf are leaving it.
        guard sender.draggingSource == nil else { return [] }
        urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return !urls.isEmpty && IslandController.shared.filesEntered(place.display) ? .copy : []
    }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { urls.isEmpty || !place.isOpen ? [] : .copy }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) { urls = []; IslandController.shared.filesLeft(place.display) }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard !urls.isEmpty else { return false }
        IslandController.shared.filesDropped(urls, on: place.display)
        urls = []
        return true
    }
}

final class IslandHostingView<Content: View>: NSHostingView<Content> {
    // The panel is never the active window, and the first click has to count.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var needsPanelToBecomeKey: Bool { false }
    override var safeAreaInsets: NSEdgeInsets { NSEdgeInsets() }
}
