import AppKit
import MakistaKit
import Observation
import SwiftUI

/// Runs everything about arranging windows: shortcuts, dragging, the grid, layouts and the companion app.
@MainActor @Observable final class WindowsController {
    static let shared: WindowsController = {
        #if DEBUG
        // A test run never gets hold of real windows or the Mac's own settings.
        if Store.testFolder != nil { return WindowsController(desk: NoWindowDesk(), tiling: MemoryTilingPreferences(), isTest: true) }
        #endif
        return WindowsController(desk: MacWindowDesk(), tiling: MacTilingPreferences())
    }()

    var settings = WindowsSettings() { didSet { if settings != oldValue { changed(from: oldValue) } } }
    /// Where a change made here, such as a new layout, is kept.
    @ObservationIgnored var save: (WindowsSettings) -> Void = { _ in }

    /// Shortcuts macOS wouldn't give Makista.
    private(set) var refused: Set<KeyCombo> = []
    /// macOS refused the ear for clicks, so dragging does nothing.
    private(set) var isDeaf = false
    /// The Mac snaps windows at the edges by itself.
    private(set) var macSnaps = false
    private(set) var displays: [DeskDisplay] = []
    /// What was removed or saved again last, for "Put Back".
    private(set) var removed: Removed?
    enum Removed { case zone(WindowZone, Int, WindowEdges), layout(WindowLayout, Int), replaced(WindowLayout) }
    /// The user's whole settings that files replaced, the latest last. Kept apart, so that a later removal doesn't cost them.
    private(set) var replaced: [WindowsSettings] = []
    /// What had to go when those were put back, the latest last.
    private(set) var undone: [WindowsSettings] = []
    /// What the last file brought.
    @ObservationIgnored private var brought: WindowsSettings?

    let arranger: WindowArranger
    let dragger: WindowDragger
    let tiling: MacTiling
    private let desk: WindowDesk
    private let isTest: Bool
    @ObservationIgnored private let tap = WindowTap()
    @ObservationIgnored private let preview = WindowPreviewPanel()
    @ObservationIgnored private let message = WindowMessagePanel()
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    @ObservationIgnored private var fitting: Task<Void, Never>?
    @ObservationIgnored private var arriving: Task<Void, Never>?
    /// The displays layouts have been brought back for, and those that came since. Apart from `displays`, which is read afresh all the time.
    @ObservationIgnored private var settled: Set<String> = []
    @ObservationIgnored private var waiting: Set<String> = []
    @ObservationIgnored private let measure: @MainActor () -> [DeskDisplay]

    @ObservationIgnored private var gridPanel: WindowGridPanel?
    @ObservationIgnored let gridModel = WindowGridModel()
    @ObservationIgnored private var gridWindow: DeskWindow?
    @ObservationIgnored private var gridArea: WindowArea?
    #if DEBUG
    @ObservationIgnored var said: String?
    #endif

    init(desk: WindowDesk, tiling preferences: TilingPreferences, isTest: Bool = false, measure: @escaping @MainActor () -> [DeskDisplay] = WindowsController.connected) {
        self.desk = desk; self.isTest = isTest; self.measure = measure
        arranger = WindowArranger(desk: desk)
        dragger = WindowDragger(desk: desk, arranger: arranger)
        tiling = MacTiling(preferences: preferences, folder: Store.folder)
        let dragger = dragger, tap = tap
        tap.onSignal = { dragger.hear($0) }
        dragger.rule = { tap.rule($0, ours: $1) }
        dragger.show = { [weak self] show in DispatchQueue.main.async { MainActor.assumeIsolated { self?.present(show) } } }
        dragger.landed = { [weak self] report in DispatchQueue.main.async { MainActor.assumeIsolated { self?.say(report) } } }
        tap.onLost = { DispatchQueue.main.async { MainActor.assumeIsolated { Permission.shared.refresh() } } }
        readDisplays()
        macSnaps = self.tiling.snapsAtEdges
    }

    /// Changes the settings from here and has them kept.
    func edit(_ change: (inout WindowsSettings) -> Void) {
        var new = settings
        change(&new)
        guard new != settings else { return }
        settings = new
        save(new)
    }

    // MARK: Starting and stopping

    func start() {
        guard !isStarted else { return }
        isStarted = true
        if !isTest {
            Store.shared.observe { old, new in if old.dock != new.dock { WindowsController.shared.handOver() } }
            WindowHotKeys.shared.onChange = { WindowsController.shared.refused = WindowHotKeys.shared.refused }
            watchPermission()
        }
        apply()
    }

    /// Before the app quits. The Mac's own snapping is back when this returns.
    func stop() {
        isStarted = false
        takeDown()
        tiling.restore()
        arranger.mover.finish()
    }

    private func watchPermission() {
        withObservationTracking { _ = Permission.shared.status } onChange: {
            DispatchQueue.main.async { MainActor.assumeIsolated { WindowsController.shared.apply(); WindowsController.shared.watchPermission() } }
        }
    }

    private func changed(from old: WindowsSettings) {
        guard isStarted else { return }
        apply()
        guard isRunning else { return }
        let c = settings.companion
        if old.companion != c || old.surroundings != settings.surroundings && c.isActive {
            if c.isActive { fitSoon(0.35) } else if old.companion.isActive { fitting?.cancel(); arranger.releaseCompanion(old.companion.bundleID) }
            if old.companion.isActive, c.isActive, old.companion.bundleID != c.bundleID { arranger.releaseCompanion(old.companion.bundleID) }
        }
    }

    private var mayRun: Bool { isStarted && settings.enabled && (isTest || Permission.shared.granted) }

    private func apply() {
        defer { macSnaps = tiling.snapsAtEdges }
        guard mayRun else {
            if isRunning { takeDown() }
            // Also puts right what a run that was cut short left behind.
            tiling.restore()
            return
        }
        let isFresh = !isRunning
        isRunning = true
        listen()
        readDisplays()
        if isFresh { settled = Set(displays.map(\.id)); waiting = [] }
        handOver()
        if settings.edges.isOn, settings.surroundings.pausesMacTiling { if !tiling.isPaused || tiling.snapsAtEdges { tiling.pause() } } else { tiling.restore() }
        guard !isTest else { return }
        WindowHotKeys.shared.set(settings.allShortcuts.map { combo, trigger in (combo, { WindowsController.shared.run(trigger) }) })
        refused = WindowHotKeys.shared.refused
        isDeaf = !tap.start(tapOptions)
        if isFresh, settings.companion.isActive { fitSoon(1) }
    }

    private func takeDown() {
        isRunning = false
        tap.stop()
        closeGrid()
        preview.close()
        fitting?.cancel(); arriving?.cancel()
        if !isTest { WindowHotKeys.shared.set([]) }
        refused = []; isDeaf = false
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        arranger.forgetAll()
    }

    private var tapOptions: WindowTap.Options {
        // Exceptions are judged by the window under the pointer, once it is dragged: it need not be the app in front.
        WindowTap.Options(edges: settings.edges.isOn, grab: settings.grab.isOn ? settings.grab : nil)
    }

    private func listen() {
        guard observers.isEmpty else { return }
        func on(_ center: NotificationCenter, _ name: Notification.Name, _ act: @escaping @MainActor (WindowsController, String?) -> Void) {
            observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                MainActor.assumeIsolated { if let self { act(self, id) } }
            }))
        }
        let work = NSWorkspace.shared.notificationCenter
        on(.default, NSApplication.didChangeScreenParametersNotification) { me, _ in me.displaysChanged() }
        on(work, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification) { me, _ in me.handOver() }
        on(work, NSWorkspace.didActivateApplicationNotification) { me, _ in me.readDisplays(); me.handOver() }
        on(work, NSWorkspace.sessionDidResignActiveNotification) { me, _ in me.tap.letGo() }
        on(DistributedNotificationCenter.default(), .init("com.apple.screenIsLocked")) { me, _ in me.tap.letGo() }
        on(work, NSWorkspace.didLaunchApplicationNotification) { me, id in
            let c = me.settings.companion
            // Its window comes a moment after the app.
            if c.isActive, c.keepsFitting, id == c.bundleID { me.fitSoon(1.5) }
        }
        on(work, NSWorkspace.didTerminateApplicationNotification) { me, id in
            let c = me.settings.companion
            if c.isActive, c.keepsFitting, let id, id == c.bundleID { me.arranger.releaseCompanion(id) }
        }
    }

    // MARK: Displays

    private static var mainHeight: Double { NSScreen.screens.first.map { Double($0.frame.height) } ?? 0 }

    static func connected() -> [DeskDisplay] {
        let height = mainHeight
        return NSScreen.screens.enumerated().map { i, screen in
            DeskDisplay(id: DockController.identifier(of: screen), name: screen.localizedName, frame: WindowGeometry.flip(screen.frame, height),
                        visible: WindowGeometry.flip(screen.visibleFrame, height), isMain: i == 0)
        }
    }
    private func readDisplays() {
        let now = measure()
        if now != displays { displays = now }
    }

    /// Gives the queues everything they need, so that they never have to ask the main thread.
    private func handOver() {
        guard isRunning else { return }
        let dock = Store.shared.settings.dock, stage = settings.surroundings.stageRoom && tiling.showsStage ? settings.surroundings.stageWidth : 0
        let shown = DockController.chosen(dock.behavior, among: displays.map(\.id))
        var reserved: [String: WindowInsets] = [:]
        for display in displays {
            reserved[display.id] = Self.reserved(display, dock: dock, hasDock: shown.contains(display.id), room: settings.surroundings.dockRoom, stage: stage)
        }
        arranger.update(.init(settings: settings, displays: displays, reserved: reserved, reducesMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion))
        dragger.update(settings, displays)
    }

    /// The room kept free for Makista's Dock and for Stage Manager's strip, which stands across from a Dock on the left.
    static func reserved(_ display: DeskDisplay, dock: DockSettings, hasDock: Bool, room: WindowSurroundings.DockRoom, stage: Double) -> WindowInsets {
        var insets = WindowInsets()
        var isLeft = display.visible.minX > display.frame.minX + 4
        let counts = switch room { case .whenShown: dock.behavior.hiding == .never; case .always: true; case .never: false }
        if dock.enabled, hasDock, counts {
            let depth = dock.look.edgeGap + dock.look.iconSize + dock.look.padding * 2 + (dock.look.labels == .always && !dock.look.edge.isSide ? 14 : 0)
            switch dock.look.edge { case .bottom: insets.bottom = depth; case .left: insets.left = depth; isLeft = true; case .right: insets.right = depth }
        }
        if stage > 0 { if isLeft { insets.right += stage } else { insets.left += stage } }
        return insets
    }

    /// macOS tells of one display several times over: as it comes, takes its place and gets its menu bar.
    func displaysChanged() {
        readDisplays()
        handOver()
        let now = Set(displays.map(\.id))
        waiting = waiting.union(now.subtracting(settled)).intersection(now)
        settled = now
        arriving?.cancel()
        // macOS moves windows about itself for a moment after a display comes.
        arriving = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let self else { return }
            let arrived = waiting
            waiting = []
            for l in settings.layouts where l.returnsWithDisplay && l.seats.contains(where: { arrived.contains($0.display) }) { arranger.apply(l) }
            if settings.companion.isActive, settings.companion.keepsFitting { arranger.fitCompanion() }
        }
    }

    private func fitSoon(_ delay: Double) {
        fitting?.cancel()
        fitting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.arranger.fitCompanion()
        }
    }

    // MARK: Orders

    func run(_ trigger: WindowTrigger) {
        // Stage Manager and the Mac's Dock come and go without a word.
        if isRunning { readDisplays(); handOver() }
        switch trigger {
        case .command(.place(let place)): arrange(.place(place))
        case .command(.grid): gridPanel == nil ? openGrid() : closeGrid()
        case .command(.companion): toggleCompanion()
        case .command(.refit): arranger.fitCompanion(then: answer())
        case .zone(let id): arrange(.zone(id))
        case .layout(let id): apply(layout: id)
        }
    }
    func arrange(_ target: WindowTarget) { arranger.perform(target, then: answer()) }

    func toggleCompanion() {
        guard !settings.companion.bundleID.isEmpty else { say(.companionNotChosen); return }
        edit { $0.companion.isOn.toggle() }
        if settings.companion.isOn, !desk.isRunning(settings.companion.bundleID) { say(.companionClosed) }
    }

    private func answer() -> WindowArranger.Answer {
        { [weak self] report in DispatchQueue.main.async { MainActor.assumeIsolated { self?.say(report) } } }
    }
    private func say(_ report: WindowReport) {
        guard let text = report.text else { return }
        #if DEBUG
        if isTest { said = text; return }
        #endif
        let isGood = if case .layout(_, let closed, let unseen) = report { closed.isEmpty && unseen.isEmpty } else { false }
        message.show(text, isGood: isGood)
    }

    // MARK: Layouts

    func apply(layout id: UUID) {
        guard let layout = settings.layouts.first(where: { $0.id == id }) else { return }
        arranger.apply(layout, then: answer())
    }

    /// Notes down where the windows are now, as a new layout or in place of an older one's.
    func capture(display: String?, into id: UUID? = nil, then: @escaping @MainActor (WindowReport) -> Void) {
        arranger.capture(display: display) { [weak self] result in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self else { return }
                switch result {
                case .failure(let why): then(why)
                case .success(let seats):
                    self.edit { s in
                        if let id, let i = s.layouts.firstIndex(where: { $0.id == id }) {
                            self.removed = .replaced(s.layouts[i])
                            s.layouts[i].seats = seats; s.layouts[i].display = display
                        } else { s.layouts.append(WindowLayout(name: Self.freeName(t("Layout", "چیدمان"), s.layouts.map(\.name)), seats: seats, display: display)) }
                    }
                    then(.done)
                }
            } }
        }
    }
    static func freeName(_ base: String, _ taken: [String]) -> String {
        taken.contains(base) ? (2...999).lazy.map { "\(base) \(number($0))" }.first { !taken.contains($0) } ?? base : base
    }

    // MARK: Taking back a removal or a replacement

    /// A file's settings instead of the user's.
    func replace(_ s: inout WindowsSettings, with new: WindowsSettings) {
        // An earlier file's settings that are still as they came aren't the user's own, so there is nothing to keep.
        let isUntouched = !replaced.isEmpty && brought?.withSwitches(of: s) == s
        if !isUntouched { replaced.append(s) }
        undone = []
        brought = new
        exchange(&s, new)
    }
    /// The settings from before a file come back. The file's are kept, so this can be taken back too.
    func putBackReplaced(into s: inout WindowsSettings) {
        guard let old = replaced.popLast() else { return }
        undone.append(s)
        exchange(&s, old.withSwitches(of: s))
    }
    func putBackUndone(into s: inout WindowsSettings) {
        guard let new = undone.popLast() else { return }
        replaced.append(s)
        exchange(&s, new.withSwitches(of: s))
    }
    private func exchange(_ s: inout WindowsSettings, _ new: WindowsSettings) {
        // It was removed from the settings that go.
        removed = nil
        s = new
    }

    func remove(zone id: UUID, from s: inout WindowsSettings) {
        guard let i = s.zones.firstIndex(where: { $0.id == id }) else { return }
        removed = .zone(s.zones[i], i, s.edges)
        s.removeZone(id)
    }
    func remove(layout id: UUID, from s: inout WindowsSettings) {
        guard let i = s.layouts.firstIndex(where: { $0.id == id }) else { return }
        removed = .layout(s.layouts[i], i)
        s.layouts.remove(at: i)
    }
    func putBack(into s: inout WindowsSettings) {
        switch removed {
        case .zone(let zone, let i, let edges)?:
            s.zones.insert(zone, at: min(i, s.zones.count))
            // Only the edges that pointed at it, as others may have been changed since.
            for (spot, target) in edges.landscape where target == .zone(zone.id) { s.edges.landscape[spot] = target }
            for (spot, target) in edges.portrait where target == .zone(zone.id) { s.edges.portrait[spot] = target }
        case .layout(let layout, let i)?: s.layouts.insert(layout, at: min(i, s.layouts.count))
        case .replaced(let old)?: if let i = s.layouts.firstIndex(where: { $0.id == old.id }) { s.layouts[i].seats = old.seats; s.layouts[i].display = old.display }
        case nil: break
        }
        removed = nil
    }

    // MARK: Shortcuts

    /// Why a shortcut won't work, if so.
    func problem(_ combo: KeyCombo, for trigger: WindowTrigger, in s: WindowsSettings) -> String? {
        let key = KeyboardKeys.resolve(combo)
        guard DockHotKeys.isUsable(key) else { return t("Add ⌘, ⌥ or ⌃, so the key still types in other apps.", "⌘، ⌥ یا ⌃ را هم بگیرید تا این کلید در برنامه‌های دیگر همچنان کار کند.") }
        func same(_ other: KeyCombo?) -> Bool {
            guard let other else { return false }
            let o = KeyboardKeys.resolve(other), mask = WindowGrab.allKeys & ~KeyCombo.function
            return o.keyCode == key.keyCode && o.modifiers & mask == key.modifiers & mask
        }
        if let other = s.allShortcuts.first(where: { $0.1 != trigger && same($0.0) }) {
            let name = other.1.title(s)
            return t("Also used for “\(name)”.", "برای «\(name)» هم گذاشته شده است.")
        }
        let dock = Store.shared.settings.dock, island = Store.shared.settings.island
        if dock.enabled, ([dock.behavior.toggleShortcut, dock.behavior.nextProfileShortcut] + dock.profiles.map(\.shortcut)).contains(where: same) { return t("Also used by Makista’s Dock.", "در داک مکیستا هم استفاده شده است.") }
        if island.enabled, (Array(island.shortcuts.values) + [island.openShortcut, island.pinShortcut].compactMap { $0 }).contains(where: { same($0) }) { return t("Also used by the Island.", "در جزیره هم استفاده شده است.") }
        let system: [SystemHotKey] = [.missionControl, .appWindows, .showDesktop, .spotlight, .desktopLeft, .desktopRight, .screenshotFull, .screenshotArea, .screenshotTools]
        if system.contains(where: { same($0.combo) }) { return t("macOS uses this shortcut itself.", "خود مک از این میان‌بر استفاده می‌کند.") }
        return refused.contains(combo) ? t("macOS didn’t give Makista this shortcut. Choose another.", "مک این میان‌بر را به مکیستا نداد. یکی دیگر انتخاب کنید.") : nil
    }

    // MARK: The Mac's own snapping

    func lookAtTiling() { let now = tiling.snapsAtEdges; if now != macSnaps { macSnaps = now } }

    // MARK: Showing

    private func present(_ show: WindowDragShow) {
        guard isRunning, !isTest else { return }
        guard settings.preview.isOn else { tick(show); return }
        switch show {
        case .nothing: preview.hide()
        case .place(let frame, let target, let id):
            guard let display = displays.first(where: { $0.id == id }) else { return }
            draw([.init(id: "place", frame: frame, name: target.title(settings, portrait: display.isPortrait), isChosen: true)], display)
        case .zones(let zones, let chosen, let id):
            guard let display = displays.first(where: { $0.id == id }) else { return }
            draw(zones.map { .init(id: $0.id.uuidString, frame: $0.frame, name: settings.zone($0.id)?.title ?? "", isChosen: $0.id == chosen) }, display)
        }
        tick(show)
    }
    private func draw(_ boxes: [WindowPreviewModel.Box], _ display: DeskDisplay) {
        let calm = settings.motion.followsReduceMotion && NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        preview.show(boxes, on: display, mainHeight: Self.mainHeight, look: settings.preview, moves: settings.motion.glides && !calm)
    }
    private func tick(_ show: WindowDragShow) {
        guard settings.edges.haptics else { return }
        switch show {
        case .place, .zones(_, chosen: .some, _): NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        default: break
        }
    }

    // MARK: The grid

    func openGrid() {
        arranger.front { [weak self] found in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self, self.isRunning else { return }
                switch found {
                case .failure(let why): self.say(why)
                case .success(let (window, display)): self.showGrid(window, display)
                }
            } }
        }
    }

    private func showGrid(_ window: DeskWindow, _ id: String) {
        guard let display = displays.first(where: { $0.id == id }) else { return }
        gridWindow = window
        let old = gridModel.choice
        // An upright screen has more rows than columns.
        let (columns, rows) = display.isPortrait ? (settings.grid.rows, settings.grid.columns) : (settings.grid.columns, settings.grid.rows)
        if old.columns != columns || old.rows != rows || gridPanel == nil { gridModel.choice = WindowGridChoice(columns: columns, rows: rows) }
        gridModel.display = display
        gridModel.app = window.app
        gridModel.canSwitchDisplay = displays.count > 1
        let panel = gridPanel ?? makeGrid()
        gridPanel = panel
        placeGrid(panel, display)
        if !isTest { panel.orderFrontRegardless(); panel.makeKey() }
        followGrid()
        readGridArea()
    }

    private func makeGrid() -> WindowGridPanel {
        let panel = WindowGridPanel()
        let view = WindowGridView(model: gridModel, pick: { [weak self] in self?.pickGrid() }, nextDisplay: { [weak self] in self?.gridToNextDisplay() }, close: { [weak self] in self?.closeGrid() })
        let language = Store.shared.settings.language
        panel.contentView = NSHostingView(rootView: view.padding(16).environment(\.layoutDirection, language.direction).environment(\.locale, language.locale))
        panel.onKey = { [weak self] event in
            guard let self, let key = WindowGridKey(code: event.keyCode, shift: event.modifierFlags.contains(.shift)) else { return false }
            self.press(key)
            return true
        }
        panel.onLeave = { [weak self] in DispatchQueue.main.async { MainActor.assumeIsolated { self?.closeGrid() } } }
        return panel
    }
    private func placeGrid(_ panel: NSPanel, _ display: DeskDisplay) {
        panel.contentView?.layoutSubtreeIfNeeded()
        let size = panel.contentView?.fittingSize ?? CGSize(width: 450, height: 360), room = WindowGeometry.flip(display.visible, Self.mainHeight)
        panel.setFrame(CGRect(x: room.midX - size.width / 2, y: room.midY - size.height / 2, width: size.width, height: size.height), display: true)
    }

    func press(_ key: WindowGridKey) {
        switch key {
        case .move(let x, let y): gridModel.choice.move(x, y)
        case .stretch(let x, let y): gridModel.choice.stretch(x, y)
        case .pick: pickGrid()
        case .nextDisplay: gridToNextDisplay()
        case .close: closeGrid()
        }
    }

    func pickGrid() {
        guard let window = gridWindow, let display = gridModel.display else { return }
        let unit = gridModel.choice.unit
        // A block that is one of the named places lands exactly as that place does.
        if let place = WindowPlace.matching(unit, portrait: display.isPortrait) { arranger.perform(.place(place), on: window, display: display.id, then: answer()) }
        else { arranger.perform(unit: unit, on: window, display: display.id, then: answer()) }
        if settings.grid.closesAfterPick { closeGrid() }
    }
    private func gridToNextDisplay() {
        guard displays.count > 1, let window = gridWindow, let now = gridModel.display else { return }
        let i = displays.firstIndex { $0.id == now.id } ?? 0
        preview.hide()
        gridArea = nil
        showGrid(window, displays[(i + 1) % displays.count].id)
    }
    func closeGrid() {
        guard let panel = gridPanel else { return }
        gridPanel = nil; gridWindow = nil; gridArea = nil
        panel.onLeave = {}
        panel.close()
        preview.hide()
    }

    /// The preview on the screen itself follows the choice in the grid.
    private func followGrid() {
        guard gridPanel != nil else { return }
        withObservationTracking { _ = gridModel.choice } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.drawGrid(); self?.followGrid() } }
        }
    }
    private func readGridArea() {
        guard let display = gridModel.display, let window = gridWindow else { return }
        let arranger = arranger
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let area = arranger.area(on: display.id, for: window)
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self, self.gridModel.display?.id == display.id else { return }
                self.gridArea = area
                self.drawGrid()
            } }
        }
    }
    private func drawGrid() {
        guard gridPanel != nil, !isTest, settings.grid.showsOnScreen, let area = gridArea else { return }
        draw([.init(id: "grid", frame: area.frame(gridModel.choice.unit), name: "", isChosen: true)], area.display)
    }

    // MARK: The menu

    /// "Arrange Window" for the menu bar menu, or nil while it is off.
    func menuItem() -> NSMenuItem? {
        guard settings.enabled, settings.surroundings.showsInMenu else { return nil }
        let menu = NSMenu()
        menu.userInterfaceLayoutDirection = Store.shared.settings.language.isPersian ? .rightToLeft : .leftToRight
        func add(_ title: String, _ trigger: WindowTrigger, _ image: NSImage?, _ combo: KeyCombo?, to menu: NSMenu) {
            let item = NSMenuItem(title: title, action: #selector(WindowMenuTarget.choose), keyEquivalent: "")
            item.target = WindowMenuTarget.shared
            item.representedObject = WindowMenuTarget.Box(trigger)
            item.image = image
            if let combo, let key = Self.menuKey(combo) { item.keyEquivalent = key.0; item.keyEquivalentModifierMask = key.1 }
            menu.addItem(item)
        }
        func add(_ command: WindowCommand, to menu: NSMenu, _ image: NSImage? = nil) { add(WindowTrigger.command(command).title(settings), .command(command), image, settings.shortcut(command), to: menu) }
        if !(isTest || Permission.shared.granted) {
            let item = NSMenuItem(title: t("Makista isn’t allowed to move windows yet…", "مکیستا هنوز اجازهٔ جابه‌جایی پنجره‌ها را ندارد…"), action: #selector(WindowMenuTarget.openPermission), keyEquivalent: "")
            item.target = WindowMenuTarget.shared
            menu.addItem(item)
        } else {
            for group in WindowPlace.Group.allCases {
                let holder = NSMenuItem(title: group.title, action: nil, keyEquivalent: ""), sub = NSMenu()
                sub.userInterfaceLayoutDirection = menu.userInterfaceLayoutDirection
                for place in WindowPlace.allCases where place.group == group { add(.place(place), to: sub, Self.picture(place)) }
                holder.submenu = sub
                menu.addItem(holder)
            }
            if !settings.zones.isEmpty {
                menu.addItem(.separator())
                for zone in settings.zones { add(zone.title, .zone(zone.id), Self.picture(WindowGlyph(unit: zone.unit, width: 20)), zone.shortcut, to: menu) }
            }
            if !settings.layouts.isEmpty {
                menu.addItem(.separator())
                for layout in settings.layouts { add(layout.title, .layout(layout.id), NSImage(systemSymbolName: "macwindow.on.rectangle", accessibilityDescription: nil), layout.shortcut, to: menu) }
            }
            menu.addItem(.separator())
            add(.grid, to: menu)
            if !settings.companion.bundleID.isEmpty {
                add(.companion, to: menu)
                menu.items.last?.state = settings.companion.isOn ? .on : .off
                if settings.companion.isOn { add(.refit, to: menu) }
            }
        }
        let holder = NSMenuItem(title: t("Arrange Window", "چیدن پنجره"), action: nil, keyEquivalent: "")
        holder.submenu = menu
        return holder
    }

    @ObservationIgnored private static var pictures: [WindowPlace: NSImage] = [:]
    private static func picture(_ place: WindowPlace) -> NSImage? {
        if let kept = pictures[place] { return kept }
        let made = picture(WindowGlyph(place, width: 20))
        pictures[place] = made
        return made
    }
    private static func picture(_ glyph: WindowGlyph) -> NSImage? {
        let renderer = ImageRenderer(content: glyph.tint(.black).foregroundStyle(.black))
        renderer.scale = 2
        let image = renderer.nsImage
        image?.isTemplate = true
        return image
    }

    /// Shows the shortcut beside a menu item.
    static func menuKey(_ combo: KeyCombo) -> (String, NSEvent.ModifierFlags)? {
        var flags: NSEvent.ModifierFlags = []
        if combo.modifiers & KeyCombo.command != 0 { flags.insert(.command) }
        if combo.modifiers & KeyCombo.option != 0 { flags.insert(.option) }
        if combo.modifiers & KeyCombo.control != 0 { flags.insert(.control) }
        if combo.modifiers & KeyCombo.shift != 0 { flags.insert(.shift) }
        let special: [UInt16: Int] = [123: NSLeftArrowFunctionKey, 124: NSRightArrowFunctionKey, 125: NSDownArrowFunctionKey, 126: NSUpArrowFunctionKey, 36: 13, 49: 32, 51: 8, 48: 9, 53: 27]
        if let code = special[combo.keyCode], let scalar = Unicode.Scalar(code) { return (String(Character(scalar)), flags) }
        let name = combo.character ?? KeyCombo.name(of: combo.keyCode).lowercased()
        return name.count == 1 ? (name, flags) : nil
    }
}

@MainActor final class WindowMenuTarget: NSObject {
    static let shared = WindowMenuTarget()
    final class Box { let trigger: WindowTrigger; init(_ trigger: WindowTrigger) { self.trigger = trigger } }
    @objc func choose(_ item: NSMenuItem) { if let box = item.representedObject as? Box { WindowsController.shared.run(box.trigger) } }
    @objc func openPermission() { Permission.shared.openSettings() }
}
