import AppKit
import MakistaKit
#if !APPSTORE
import PadKit
#endif
import SwiftUI

enum DockGesture { case click, reveal, hold, menu }

/// The panel a bar lives in. It never takes the keyboard from the app in front.
final class DockPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(level: NSWindow.Level) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.level = level
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        // Command-H puts Makista's window away, not its Dock.
        canHide = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
    }

    static let dockLevel = NSWindow.Level(Int(CGWindowLevelForKey(.dockWindow)) + 1)
    static func behavior(overFullScreen: Bool) -> NSWindow.CollectionBehavior {
        overFullScreen ? [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle] : [.canJoinAllSpaces, .fullScreenNone, .stationary, .ignoresCycle]
    }
}

/// Takes the mouse for the whole bar, so clicks, holds, menus and drags don't compete with one another.
final class DockHost: NSView, NSDraggingSource {
    weak var stage: DockStage?
    private let hosting: NSHostingView<DockBarView>
    private var pressed: (tile: DockTile, at: NSPoint)?
    private var holding: Task<Void, Never>?
    private var isDone = false
    private var swiped: CGFloat = 0

    static let itemType = NSPasteboard.PasteboardType("app.makista.dock-item")

    init(view: DockBarView) {
        hosting = NSHostingView(rootView: view)
        super.init(frame: .zero)
        hosting.sizingOptions = []
        hosting.autoresizingMask = [.width, .height]
        addSubview(hosting)
        registerForDraggedTypes([.fileURL, Self.itemType])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    private func place(_ event: NSEvent) -> NSPoint { convert(event.locationInWindow, from: nil) }

    override func mouseEntered(with event: NSEvent) { stage?.pointerMoved(place(event)) }
    override func mouseMoved(with event: NSEvent) { stage?.pointerMoved(place(event)) }
    override func mouseExited(with event: NSEvent) { stage?.pointerMoved(nil) }

    override func mouseDown(with event: NSEvent) {
        guard let stage else { return }
        let point = place(event)
        guard !event.modifierFlags.contains(.control) else { stage.act(at: point, .menu); return }
        guard let tile = stage.model.tile(at: point, stage.model.layout()) else { DockCards.shared.close(); return }
        pressed = (tile, point)
        isDone = false
        holding = Task { [weak self] in
            try? await Task.sleep(for: .seconds(stage.model.behavior.holdDuration))
            guard !Task.isCancelled, let self, self.pressed != nil else { return }
            self.isDone = true
            stage.act(tile, .hold)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pressed, !isDone, let stage else { return }
        let point = place(event)
        guard hypot(point.x - pressed.at.x, point.y - pressed.at.y) > 5 else { return }
        holding?.cancel()
        isDone = true
        stage.beginDrag(pressed.tile, event, self)
    }

    override func mouseUp(with event: NSEvent) {
        holding?.cancel()
        guard let pressed, !isDone, let stage else { self.pressed = nil; return }
        self.pressed = nil
        guard stage.model.tile(at: place(event), stage.model.layout()) == pressed.tile else { return }
        stage.act(pressed.tile, event.modifierFlags.contains(.command) ? .reveal : .click, at: place(event))
    }

    override func rightMouseDown(with event: NSEvent) { holding?.cancel(); pressed = nil; stage?.act(at: place(event), .menu) }

    override func scrollWheel(with event: NSEvent) {
        // One page per swipe, whatever its length.
        if event.phase == .began || event.phase.isEmpty && event.momentumPhase.isEmpty { swiped = 0 }
        guard event.momentumPhase.isEmpty else { return }
        let before = swiped
        swiped += abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
        let limit: CGFloat = event.hasPreciseScrollingDeltas ? 30 : 0.5
        if abs(before) < limit, abs(swiped) >= limit { stage?.turnPage(swiped < 0 ? 1 : -1) }
    }

    // MARK: Dragging out

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        // Nothing leaves the Dock as a file: pulling an icon out only removes it from the Dock.
        context == .withinApplication ? [.move, .copy, .generic] : []
    }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        pressed = nil
        stage?.dragEnded(at: screenPoint, operation)
    }

    // MARK: Dropping in

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { stage?.dragMoved(sender, convert(sender.draggingLocation, from: nil)) ?? [] }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { stage?.dragMoved(sender, convert(sender.draggingLocation, from: nil)) ?? [] }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) { stage?.dragLeft() }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool { stage?.dropped(sender) ?? false }
}

/// A thin strip at the edge of the screen that notices the pointer, or a dragged file, while the bar is hidden.
final class DockSensor: NSView {
    var onTouch: () -> Void = {}
    var onLeave: () -> Void = {}
    init() {
        super.init(frame: .zero)
        registerForDraggedTypes([.fileURL])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    override func mouseEntered(with event: NSEvent) { onTouch() }
    override func mouseExited(with event: NSEvent) { onLeave() }
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { onTouch(); return [] }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) { onLeave() }
}

/// One display's bar: its panel, its place, and when it comes and goes.
@MainActor final class DockStage {
    let display: String
    private(set) var screen: NSScreen
    let model = DockModel()
    let panel = DockPanel(level: DockPanel.dockLevel)
    let host: DockHost
    private var isDragging = false
    private let strip = DockPanel(level: DockPanel.dockLevel)
    private let sensor = DockSensor()
    private(set) var presence = DockPresence()
    private var isFullScreen = false
    private var revealing: Task<Void, Never>?
    private var hiding: Task<Void, Never>?
    private var leaving: Task<Void, Never>?
    private var following: Task<Void, Never>?
    private var accepted: [String: Bool] = [:]
    /// What the source was last told would happen to its files. A drop does exactly that.
    private var promised: NSDragOperation = []

    init(display: String, screen: NSScreen) {
        self.display = display
        self.screen = screen
        var act: (DockTile, DockGesture) -> Void = { _, _ in }
        host = DockHost(view: DockBarView(model: model) { act($0, $1) })
        panel.contentView = host
        strip.contentView = sensor
        // Set outright, so the strip notices the pointer although nothing is drawn in it.
        strip.ignoresMouseEvents = false
        host.stage = self
        act = { [weak self] tile, gesture in self?.act(tile, gesture) }
        sensor.onTouch = { [weak self] in self?.reveal() }
        sensor.onLeave = { [weak self] in self?.revealing?.cancel() }
        model.isShown = false
        model.isMounted = false
    }

    func close() {
        [revealing, hiding, leaving, following].forEach { $0?.cancel() }
        DockCards.shared.close(on: self)
        model.isMounted = false
        panel.orderOut(nil); strip.orderOut(nil)
        panel.contentView = nil; strip.contentView = nil
    }

    // MARK: Place

    #if DEBUG
    /// Tests put the whole stage far outside the screen.
    var testArea: CGRect?
    var testStrip: DockPanel { strip }
    var area: CGRect { testArea ?? (isFullScreen ? screen.frame : screen.visibleFrame) }
    #else
    var area: CGRect { isFullScreen ? screen.frame : screen.visibleFrame }
    #endif

    func update(_ settings: DockSettings, profile: UUID, screen: NSScreen) {
        self.screen = screen
        if model.profileID != profile { model.page = 0 }
        if model.settings != settings { model.settings = settings }
        if model.profileID != profile { model.profileID = profile }
        let behavior = DockPanel.behavior(overFullScreen: settings.behavior.overFullScreen)
        for p in [panel, strip] where p.collectionBehavior != behavior { p.collectionBehavior = behavior }
        place()
        settle()
    }

    /// Fits the panel to the screen's edge. Its empty part lets clicks through to what is below.
    func place() {
        let area = area, look = model.look
        model.canvas = look.edge.isSide ? CGSize(width: model.canvas.width, height: area.height) : CGSize(width: area.width, height: model.canvas.height)
        let depth = min(model.depth, look.edge.isSide ? area.width : area.height).rounded(.up)
        let frame = switch look.edge {
        case .bottom: CGRect(x: area.minX, y: area.minY, width: area.width, height: depth)
        case .left: CGRect(x: area.minX, y: area.minY, width: depth, height: area.height)
        case .right: CGRect(x: area.maxX - depth, y: area.minY, width: depth, height: area.height)
        }
        model.canvas = frame.size
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        // At the screen's own edge the pointer stops by itself. Beside the Mac's Dock it doesn't, and a hair's breadth would be missed.
        let isAtEdge = switch look.edge { case .bottom: area.minY <= screen.frame.minY; case .left: area.minX <= screen.frame.minX; case .right: area.maxX >= screen.frame.maxX }
        let t = isAtEdge ? model.behavior.revealThickness : max(model.behavior.revealThickness, 10), corner: CGFloat = 24
        // The corners stay free for the Mac's hot corners.
        let edge = switch look.edge {
        case .bottom: CGRect(x: area.minX + corner, y: area.minY, width: area.width - corner * 2, height: t)
        case .left: CGRect(x: area.minX, y: area.minY + corner, width: t, height: area.height - corner * 2)
        case .right: CGRect(x: area.maxX - t, y: area.minY + corner, width: t, height: area.height - corner * 2)
        }
        strip.setFrame(edge, display: false)
    }

    func onScreen(_ r: CGRect) -> CGRect { panel.convertToScreen(host.convert(r, to: nil)) }

    /// The bar's own place when shown, in the measure macOS uses for window lists.
    var barForWindows: CGRect {
        let r = onScreen(model.barRect(model.layout(withDrop: false, pointer: false)))
        return Self.flipped(r)
    }
    static func flipped(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - r.maxY, width: r.width, height: r.height)
    }

    // MARK: Coming and going

    #if APPSTORE
    func see() { presence.isUnwanted = model.behavior.hiding == .always; settle() }
    #else
    func see(_ windows: [DockSeenWindow]) {
        let full = DockHidingRule.isFullScreen(Self.flipped(screen.frame), windows, own: getpid(), notch: screen.safeAreaInsets.top)
        if full != isFullScreen { isFullScreen = full; place() }
        presence.isUnwanted = switch model.behavior.hiding {
        case .always: true
        case .never: full
        case .smart: full || DockHidingRule.isCovered(barForWindows, by: windows, own: getpid())
        }
        settle()
    }
    #endif

    func hold() { presence.holds += 1; settle() }
    func release() { presence.holds = max(0, presence.holds - 1); if presence.holds == 0 { leave() }; settle() }

    /// The shortcut: brings a hidden bar up and sends it away again.
    func toggle() {
        revealing?.cancel(); leaving?.cancel()
        presence.isRevealed = !presence.isShown
        settle()
    }

    func introduce() {
        revealing?.cancel(); leaving?.cancel()
        presence.isRevealed = true
        settle()
        leave(after: 8)
    }

    private func reveal() {
        revealing?.cancel()
        leaving?.cancel()
        revealing = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .seconds(model.behavior.revealDelay))
            guard !Task.isCancelled else { return }
            presence.isRevealed = true
            settle()
            // Someone may turn back before reaching the bar.
            leave(after: max(1, model.behavior.hideDelay))
        }
    }

    private func leave(after delay: Double? = nil) {
        leaving?.cancel()
        leaving = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .seconds(delay ?? model.behavior.hideDelay))
            guard !Task.isCancelled, !presence.hasPointer, presence.holds == 0 else { return }
            presence.isRevealed = false
            settle()
        }
    }

    func settle() {
        guard panel.contentView != nil else { return }
        let show = presence.isShown && !DockController.shared.isAsleep
        if show {
            hiding?.cancel(); hiding = nil
            if !model.isMounted { model.isMounted = true; DockFar.shared.refresh() }
            if !panel.isVisible { panel.orderFrontRegardless() }
            if strip.isVisible { strip.orderOut(nil) }
            // One turn later, so the bar slides in from where it was hidden.
            if !model.isShown { DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { if let self, self.presence.isShown { self.model.isShown = true } } } }
        } else {
            if model.isShown { model.isShown = false }
            if !strip.isVisible, !DockController.shared.isAsleep { strip.orderFrontRegardless() }
            guard hiding == nil, panel.isVisible || model.isMounted else { return }
            hiding = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled, let self else { return }
                hiding = nil
                guard !presence.isShown || DockController.shared.isAsleep else { return }
                model.isMounted = false
                panel.orderOut(nil)
            }
        }
        DockController.shared.watchWindows()
    }

    // MARK: Pointer

    func pointerMoved(_ point: NSPoint?) {
        let l = model.layout()
        guard model.isShown, let point, model.contains(point, l) else {
            guard presence.hasPointer else { return }
            model.pointer = nil
            presence.hasPointer = false
            following?.cancel()
            leave()
            return
        }
        model.pointer = point
        guard !presence.hasPointer else { return }
        presence.hasPointer = true
        leaving?.cancel()
        // Empty parts of the panel report nothing, so while the pointer is here its going is checked for.
        following = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(150))
                guard let self, !Task.isCancelled else { return }
                let mouse = NSEvent.mouseLocation
                let here = host.convert(panel.convertPoint(fromScreen: mouse), from: nil)
                if !model.contains(here, model.layout()) { pointerMoved(nil); return }
            }
        }
    }

    // MARK: Clicks

    func act(at point: NSPoint, _ gesture: DockGesture) {
        if let tile = model.tile(at: point, model.layout()) { act(tile, gesture, at: point) } else if gesture == .menu { DockMenus.bar(self).show(on: self, at: point) }
    }

    func act(_ tile: DockTile, _ gesture: DockGesture, at point: NSPoint? = nil) {
        let anchor = model.tileRect(tile, model.layout())
        DockFar.shared.refresh()
        #if APPSTORE
        func appMenu(_ item: DockItem?, _ app: DockApp?) { DockMenus.app(self, item: item, app: app).show(on: self, beside: anchor) }
        func placeMenu(_ item: DockItem) { DockMenus.place(self, item).show(on: self, beside: anchor) }
        #else
        func menu(_ make: @escaping ([DockWindowRef]) -> DockMenu, app: DockApp? = nil) {
            Task {
                var windows: [DockWindowRef] = []
                if let pid = app?.pid, model.behavior.listsWindows { windows = await DockAccess.windows(of: pid) }
                make(windows).show(on: self, beside: anchor)
            }
        }
        func appMenu(_ item: DockItem?, _ app: DockApp?) { menu({ DockMenus.app(self, item: item, app: app, windows: $0) }, app: app) }
        func placeMenu(_ item: DockItem) { menu { _ in DockMenus.place(self, item) } }
        #endif
        let reveals = gesture == .reveal
        switch tile {
        case .item(let item) where item.kind == .app:
            let running = DockAppList.shared.isRunning(item)
            if gesture == .menu || gesture == .hold { appMenu(item, running) }
            else { clickApp(running, item.url ?? URL(filePath: item.path), reveals: reveals) }
        case .running(let app), .recent(let app):
            if gesture == .menu || gesture == .hold { appMenu(nil, app) }
            else { clickApp(app.pid == nil ? nil : app, URL(filePath: app.path), reveals: reveals) }
        case .item(let item) where item.kind == .separator:
            if gesture == .menu { DockMenus.separator(self, item).show(on: self, beside: anchor) }
        case .item(let item):
            if gesture == .menu || gesture == .hold { placeMenu(item); return }
            // What a server last said may be old, so it is asked again before anything is called gone.
            let isFar = DockFar.isFar(item.path)
            guard let url = item.url ?? (isFar ? URL(filePath: item.path) : nil) else { DockController.shared.say(DockFar.gone(item.name)); return }
            guard !reveals, item.kind == .folder, item.folder.click == .card else { DockFar.go(to: url, reveals: reveals); return }
            if !isFar { DockCards.shared.toggle(.folder(item.id), on: self, beside: anchor); return }
            Task {
                if await DockFar.shared.ask(item.path) { DockCards.shared.toggle(.folder(item.id), on: self, beside: anchor) }
                else { DockController.shared.say(DockFar.gone(item.name)) }
            }
        #if !APPSTORE
        case .trash:
            if gesture == .menu { DockMenus.trash(self).show(on: self, beside: anchor) }
            else if gesture == .hold { DockCards.shared.toggle(.trash, on: self, beside: anchor) }
            else { DockTrash.open() }
        #endif
        case .widget(let widget):
            if gesture == .menu { DockMenus.widget(self, widget).show(on: self, beside: anchor); return }
            if gesture != .hold, let kind = DockWidgets.kind(widget.kind), kind.click(widget) { return }
            DockCards.shared.toggle(.widget(widget.id), on: self, beside: anchor)
        case .pager:
            let count = max(1, model.layout().pages.count)
            guard let point else { model.page = (model.layout().page + 1) % count; return }
            let share = model.look.edge.isSide ? (point.x - anchor.minX) / max(1, anchor.width) : (point.y - anchor.minY) / max(1, anchor.height)
            // The dots sit together in the middle, 10 points apart.
            let length = model.look.edge.isSide ? anchor.width : anchor.height, first = (length - CGFloat(count) * 10) / 2
            let chosen = Int(((share * length - first) / 10).rounded(.down))
            model.page = (0..<count).contains(chosen) && chosen != model.layout().page ? chosen : (model.layout().page + 1) % count
        case .more: DockCards.shared.toggle(.stack, on: self, beside: anchor)
        case .profiles: DockMenus.profiles(self).show(on: self, beside: anchor)
        case .divider: if gesture == .menu { DockMenus.bar(self).show(on: self, beside: anchor) }
        #if APPSTORE
        case .invitation: DockMenus.bar(self).show(on: self, beside: anchor)
        #endif
        case .gap: break
        }
    }

    private func clickApp(_ app: DockApp?, _ url: URL?, reveals: Bool) {
        DockCards.shared.close()
        guard let url = app?.running?.bundleURL ?? url else { return }
        Task {
            let isThere = DockFar.isFar(url.plainPath) ? await DockFar.shared.ask(url.plainPath) : DockFar.shared.exists(url.plainPath)
            if isThere { openApp(app, url, reveals: reveals) } else { DockController.shared.say(t("This app isn’t on the Mac any more.", "این برنامه دیگر روی مک نیست.")) }
        }
    }

    private func openApp(_ app: DockApp?, _ url: URL, reveals: Bool) {
        if reveals { DockFar.go(to: url, reveals: true); return }
        #if APPSTORE
        DockAppList.open(url)
        #else
        // An app in front without a window, such as Finder after a click on the desktop, is asked for one as on the Mac.
        guard let running = app?.running, running.processIdentifier == DockAppList.shared.front, !running.isHidden,
              DockHidingRule.hasWindow(running.processIdentifier, DockHidingRule.scan()) else { DockAppList.open(url); return }
        switch model.behavior.activeClick {
        case .hide: running.hide()
        case .windows: if case .failed(let why) = ActionRunner.run(PadAction(.appWindows)) { DockController.shared.say(why) }
        case .nothing: break
        }
        #endif
    }

    func turnPage(_ step: Int) {
        let l = model.layout()
        guard model.behavior.overflow == .pages, l.pages.count > 1 else { return }
        model.page = min(max(l.page + step, 0), l.pages.count - 1)
    }

    // MARK: Dragging

    func beginDrag(_ tile: DockTile, _ event: NSEvent, _ view: DockHost) {
        guard !model.behavior.isLocked else { return }
        let item = NSPasteboardItem(), image: NSImage
        let rect = model.tileRect(tile, model.layout())
        switch tile {
        case .item(let i):
            image = i.kind == .separator ? NSImage(size: rect.size) : DockIcons.icon(i)
            if let url = i.url { item.setString(url.absoluteString, forType: .fileURL) }
        case .running(let a), .recent(let a):
            image = DockIcons.icon(a.path)
            item.setString(URL(filePath: a.path).absoluteString, forType: .fileURL)
        case .widget(let w):
            image = NSImage(systemSymbolName: DockWidgets.kind(w.kind)?.symbol ?? "square", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 24, weight: .regular)) ?? NSImage()
        default: return
        }
        item.setString(tile.id, forType: DockHost.itemType)
        let dragging = NSDraggingItem(pasteboardWriter: item)
        var frame = rect
        if case .widget = tile { frame = CGRect(x: rect.midX - image.size.width / 2, y: rect.midY - image.size.height / 2, width: image.size.width, height: image.size.height) }
        dragging.setDraggingFrame(frame, contents: image)
        DockCards.shared.close()
        hold()
        isDragging = true
        model.pointer = nil
        let session = view.beginDraggingSession(with: [dragging], event: event, source: view)
        session.animatesToStartingPositionsOnCancelOrFail = false
    }

    private func own(_ info: NSDraggingInfo) -> String? { info.draggingPasteboard.string(forType: DockHost.itemType) }
    private func files(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    func dragMoved(_ info: NSDraggingInfo, _ point: NSPoint) -> NSDragOperation {
        let layout = model.layout(withDrop: false, pointer: false), inside = model.contains(point, layout)
        if let id = own(info) {
            guard inside, !model.behavior.isLocked else { model.drop = nil; return [] }
            if model.dragged != id { model.dragged = id }
            model.drop = model.profile.widgets.contains { $0.id.uuidString == id } ? .widget(model.widgetIndex(at: point)) : .item(model.itemIndex(at: point))
            return .move
        }
        guard inside else { model.drop = nil; return [] }
        presence.isRevealed = true
        let urls = files(info)
        guard !urls.isEmpty else { return [] }
        if let tile = model.tile(at: point, layout), let place = layout.arranged.places[tile.id] {
            // The middle of an icon takes the file; its edges make room beside it.
            let off = abs(model.along(point) - DockModel.margin - place.center) / max(1, place.length)
            if off < 0.34 || model.behavior.isLocked {
                if isTrash(tile) || isFolder(tile) {
                    // Never beside it instead: whoever aims at a folder doesn't mean to keep the file in the Dock.
                    promised = takes(tile, urls) ? Self.operation(info.draggingSourceOperationMask, toTrash: isTrash(tile), copying: NSEvent.modifierFlags.contains(.option), sameDisk: isOnDisk(of: tile, urls)) : []
                    model.drop = promised.isEmpty ? nil : .onto(tile.id)
                    return promised
                }
                if takes(tile, urls) { model.drop = .onto(tile.id); return .generic }
            }
        }
        guard !model.behavior.isLocked else { model.drop = nil; return [] }
        model.drop = .item(model.itemIndex(at: point))
        return info.draggingSourceOperationMask.contains(.generic) ? .generic : .copy
    }

    /// What may be done of what the source allows. Between disks files are only copied, and that is also what the source hears.
    static func operation(_ mask: NSDragOperation, toTrash: Bool, copying: Bool, sameDisk: Bool) -> NSDragOperation {
        // With Command held only .generic is left of the mask, and it means a move.
        let move: NSDragOperation = mask.contains(.move) ? .move : mask.contains(.generic) ? .generic : []
        if toTrash { return mask.contains(.delete) ? .delete : move }
        if !copying, sameDisk, !move.isEmpty { return move }
        return mask.contains(.copy) ? .copy : []
    }

    /// Looked up once per drag and folder.
    private func isOnDisk(of tile: DockTile, _ urls: [URL]) -> Bool {
        guard case .item(let i) = tile, let folder = place(i) else { return false }
        let key = "disk-" + tile.id
        if let known = accepted[key] { return known }
        let answer = DockFar.share(urls, with: folder)
        accepted[key] = answer
        return answer
    }

    #if APPSTORE
    private func isTrash(_ tile: DockTile) -> Bool { false }
    #else
    private func isTrash(_ tile: DockTile) -> Bool { tile == .trash }
    #endif
    private func isFolder(_ tile: DockTile) -> Bool { if case .item(let i) = tile { i.kind == .folder } else { false } }

    /// Where a kept item lies. On a server it counts as there; the copy itself says so if it isn't.
    private func place(_ item: DockItem) -> URL? { item.url ?? (DockFar.isFar(item.path) ? URL(filePath: item.path) : nil) }

    private func takes(_ tile: DockTile, _ urls: [URL]) -> Bool {
        let key = tile.id + urls.map(\.path).joined(separator: "|")
        if let known = accepted[key] { return known }
        let app: URL? = switch tile { case .item(let i) where i.kind == .app: i.url; case .running(let a), .recent(let a): URL(filePath: a.path); default: nil }
        let answer: Bool
        if isTrash(tile) { answer = true }
        else if case .item(let i) = tile, i.kind == .folder { answer = place(i) != nil }
        else if let app {
            answer = !urls.contains { $0.pathExtension.lowercased() == "app" }
                && urls.allSatisfy { file in NSWorkspace.shared.urlsForApplications(toOpen: file).contains { $0.plainPath == app.plainPath } }
        } else { answer = false }
        accepted[key] = answer
        return answer
    }

    func dragLeft() { model.drop = nil; accepted = [:]; if !isDragging { model.dragged = nil }; if presence.holds == 0 { leave() } }

    func dropped(_ info: NSDraggingInfo) -> Bool {
        let drop = model.drop, id = own(info), urls = files(info)
        model.drop = nil; accepted = [:]
        defer { model.dragged = nil; leave() }
        let profile = model.profileID, controller = DockController.shared
        switch drop {
        case .widget(let index)?:
            guard let id else { return false }
            controller.settings.editProfile(profile) { p in
                guard let from = p.widgets.firstIndex(where: { $0.id.uuidString == id }) else { return }
                let widget = p.widgets.remove(at: from)
                p.widgets.insert(widget, at: min(max(index, 0), p.widgets.count))
            }
            return true
        case .item(let index)?:
            if let id, let from = controller.settings.items(of: profile).firstIndex(where: { $0.id.uuidString == id }) {
                controller.settings.editItems(of: profile) { items in let item = items.remove(at: from); items.insert(item, at: min(max(index, 0), items.count)) }
                return true
            }
            return controller.add(urls, to: profile, at: index)
        case .onto(let target)?:
            guard let tile = model.layout(withDrop: false, pointer: false).tile(target) else { return false }
            #if !APPSTORE
            if tile == .trash { DockTrash.take(urls); return true }
            #endif
            if case .item(let i) = tile, i.kind == .folder, let folder = place(i) { DockTrash.move(urls, into: folder, copying: promised == .copy); return true }
            let app: URL? = switch tile { case .item(let i): i.url; case .running(let a), .recent(let a): URL(filePath: a.path); default: nil }
            guard let app else { return false }
            DockAppList.open(app, with: urls)
            return true
        case nil: return false
        }
    }

    /// Letting go well away from the bar takes a thing out of the Dock, as on the Mac.
    func dragEnded(at point: NSPoint, _ operation: NSDragOperation) {
        let id = model.dragged
        model.dragged = nil; model.drop = nil
        isDragging = false
        release()
        guard operation.isEmpty, let id, !model.behavior.isLocked else { return }
        let bar = onScreen(model.barRect(model.layout(withDrop: false, pointer: false)))
        guard !bar.insetBy(dx: -70, dy: -70).contains(point) else { return }
        DockController.shared.remove(id, from: model.profileID)
    }
}

/// Files put in the Trash or in a folder. Nothing here deletes or replaces anything.
@MainActor enum DockTrash {
    #if !APPSTORE
    static func open() { NSWorkspace.shared.open(URL(filePath: NSHomeDirectory() + "/.Trash", directoryHint: .isDirectory)) }

    static func take(_ urls: [URL]) {
        NSWorkspace.shared.recycle(urls) { _, error in
            guard let error else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { DockController.shared.say(error.localizedDescription) } }
        }
    }

    /// Emptying goes through Finder, which knows every disk's Trash. macOS asks once whether Makista may tell it to.
    static func askToEmpty() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = t("Empty the Trash for good?", "سطل زباله برای همیشه خالی شود؟")
        alert.informativeText = t("Everything in it is deleted and can’t be brought back. The first time, macOS asks whether Makista may control Finder.",
                                  "همهٔ محتوای آن حذف می‌شود و دیگر برنمی‌گردد. بار اول macOS می‌پرسد که مکیستا اجازهٔ کنترل Finder را دارد یا نه.")
        alert.addButton(withTitle: t("Cancel", "انصراف"))
        let empty = alert.addButton(withTitle: t("Empty Trash", "خالی کردن سطل"))
        empty.hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        Task {
            // A fixed line; nothing the user typed or named goes into it.
            let out = try? await ToolRunner.run("/usr/bin/osascript", ["-e", "tell application id \"com.apple.finder\" to empty the trash"], timeout: 300)
            guard let out, out.status == 0 else {
                // Finder calls an already empty Trash an error.
                if out?.errors.contains("-128") == true || DockIcons.trashIsFull() == false { return }
                DockController.shared.say(out?.errors.contains("-1743") == true
                    ? t("Allow Makista to control Finder under Privacy & Security, Automation.", "در Privacy & Security، بخش Automation، اجازهٔ کنترل Finder را به مکیستا بدهید.")
                    : t("Finder couldn’t empty the Trash.", "Finder نتوانست سطل زباله را خالی کند."))
                return
            }
        }
    }
    #endif

    /// The transfers under way and the folders they go to.
    @MainActor @Observable final class Transfers { fileprivate(set) var running: [UUID: (folder: String, task: Task<Void, Never>)] = [:] }
    private static let transfers = Transfers()
    /// True while files are on their way into a folder. Quitting then would cut them off.
    static var isBusy: Bool { !transfers.running.isEmpty }
    static func isFilling(_ folder: String) -> Bool { transfers.running.values.contains { $0.folder == folder } }
    static func waitUntilDone() async { while let next = transfers.running.values.first { await next.task.value } }

    /// Moves on the same disk and copies between disks, as Finder does. A name already taken gets a number.
    static func move(_ urls: [URL], into folder: URL, copying: Bool) {
        let id = UUID()
        transfers.running[id] = (folder.plainPath, Task {
            do {
                try await offMain {
                    for url in urls where url.deletingLastPathComponent().plainPath != folder.plainPath || copying {
                        // A folder doesn't go into itself.
                        if (folder.plainPath + "/").hasPrefix(url.plainPath + "/") { continue }
                        if copying || !DockFar.share([url], with: folder) { try copy(url, into: folder) } else { try name(url, url.lastPathComponent, in: folder) }
                    }
                }
            } catch { DockController.shared.say(error.localizedDescription) }
            transfers.running[id] = nil
        })
    }

    /// Under a hidden name until it is whole, so that what bears the real name is never half a file.
    nonisolated static func copy(_ url: URL, into folder: URL) throws {
        var partial = folder.appending(path: ".makista-\(UUID().uuidString).partial")
        // A locked file can't be renamed, nor removed.
        func lock(_ on: Bool, _ file: inout URL) throws { var v = URLResourceValues(); v.isUserImmutable = on; try file.setResourceValues(v) }
        let isLocked = (try? url.resourceValues(forKeys: [.isUserImmutableKey]))?.isUserImmutable == true
        do {
            try FileManager.default.copyItem(at: url, to: partial)
            if isLocked { try lock(false, &partial) }
            var target = try name(partial, url.lastPathComponent, in: folder)
            if isLocked { try? lock(true, &target) }
        } catch {
            if isLocked { try? lock(false, &partial) }
            try? FileManager.default.removeItem(at: partial)
            throw error
        }
    }

    /// Puts a file under this name, or the next free one if it was taken meanwhile. Nothing is replaced.
    @discardableResult nonisolated private static func name(_ file: URL, _ wanted: String, in folder: URL) throws -> URL {
        var tries = 0
        while true {
            let target = free(wanted, in: folder)
            do { try FileManager.default.moveItem(at: file, to: target); return target } catch CocoaError.fileWriteFileExists where tries < 9 { tries += 1 }
        }
    }

    nonisolated static func free(_ name: String, in folder: URL) -> URL {
        let base = (name as NSString).deletingPathExtension, ending = (name as NSString).pathExtension
        var target = folder.appending(path: name), n = 2, info = stat()
        // A link that leads nowhere takes a name too.
        while lstat(target.path(percentEncoded: false), &info) == 0 {
            target = folder.appending(path: "\(base) \(n)" + (ending.isEmpty ? "" : ".\(ending)")); n += 1
        }
        return target
    }
}
