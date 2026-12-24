import AppKit
import Carbon.HIToolbox
import MakistaKit
import Observation
import SwiftUI

/// Puts an Island on each chosen display, opens and closes it, and keeps it the size of what it shows.
@MainActor @Observable final class IslandController {
    static let shared = IslandController()

    /// The app keeps this equal to the saved settings.
    var settings = IslandSettings() { didSet { if settings != oldValue { settingsChanged(from: oldValue) } } }
    let model = IslandModel()
    private(set) var isRunning = false
    /// Shortcuts macOS would not register, usually because another app has them.
    private(set) var refusedShortcuts: Set<String> = []

    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var panels: [CGDirectDisplayID: IslandPanel] = [:]
    @ObservationIgnored private var faceWatcher: IslandWatcher<IslandFace>?
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    @ObservationIgnored private var opening: Task<Void, Never>?
    @ObservationIgnored private var closing: Task<Void, Never>?
    @ObservationIgnored private var clicks: Any?
    @ObservationIgnored private var isInMenu = false
    @ObservationIgnored private(set) lazy var signals = IslandSignals(model: model)

    private init() {}

    /// Call once at launch. The Island appears only while it is on in the settings.
    func start() { isStarted = true; update() }
    func stop() { isStarted = false; update() }

    private func update() {
        let wanted = isStarted && settings.enabled
        guard wanted != isRunning else { return }
        isRunning = wanted
        if wanted { begin() } else { finish() }
    }

    private func begin() {
        model.app = settings.firstApp
        listen(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification) { $0.placePanels() }
        listen(NotificationCenter.default, NSMenu.didBeginTrackingNotification) { $0.isInMenu = true }
        listen(NotificationCenter.default, NSMenu.didEndTrackingNotification) { $0.isInMenu = false; $0.closeSoon() }
        placePanels()
        signals.start(settings)
        faceWatcher = IslandWatcher({ [weak self] in self.map { $0.model.face($0.settings) } ?? IslandFace() }) { [weak self] old, new in self?.faceChanged(old, new) }
        registerShortcuts()
        Task { await IslandFocus.refresh() }
    }

    private func finish() {
        close(now: true)
        observers.forEach { $0.0.removeObserver($0.1) }; observers = []
        faceWatcher?.stop(); faceWatcher = nil
        signals.stop()
        IslandHotKeys.shared.clear()
        panels.values.forEach { $0.leave() }; panels = [:]
        #if !APPSTORE
        IslandTerminalSession.shared.end()
        #endif
    }

    private func listen(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping @MainActor (IslandController) -> Void) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { action(IslandController.shared) } }))
    }

    private func settingsChanged(from old: IslandSettings) {
        #if !APPSTORE
        // The running shell takes it at once, also while the Island is closed.
        if old.terminalLines != settings.terminalLines { IslandTerminalSession.shared.setHistoryLimit(settings.terminalLines) }
        #endif
        update()
        guard isRunning, old.enabled else { return }
        signals.start(settings)
        if !settings.apps.contains(model.app), model.guest != model.app { model.app = settings.firstApp }
        if old.shortcuts != settings.shortcuts || old.openShortcut != settings.openShortcut || old.pinShortcut != settings.pinShortcut || old.hidden != settings.hidden { registerShortcuts() }
        placePanels()
    }

    // MARK: Displays

    private func placePanels() {
        let screens = Self.chosen(NSScreen.screens, settings)
        var kept: [CGDirectDisplayID: IslandPanel] = [:]
        for screen in screens {
            guard let id = screen.islandID else { continue }
            let panel = panels[id] ?? IslandPanel(display: id)
            kept[id] = panel
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, settings.besideFullScreen ? .fullScreenAuxiliary : .fullScreenNone]
            panel.place.metrics = IslandMetrics(screen: screen, settings: settings)
            panel.fit(model.face(settings), settings, animated: false)
            if panel.place.isOpen { panel.setFrame(panel.place.metrics.openFrame, display: true) }
            panel.orderFrontRegardless()
        }
        for id in panels.keys where kept[id] == nil { displayLeft(id) }
        panels = kept
    }
    private func displayLeft(_ id: CGDirectDisplayID) {
        // Closing also lets go of the pin, which would otherwise wait for the next display.
        if model.openOn == id { close(now: true) }
        panels[id]?.leave()
    }

    static func chosen(_ screens: [NSScreen], _ settings: IslandSettings) -> [NSScreen] {
        switch settings.displays {
        case .all: return screens
        case .main: return Array(screens.prefix(1))
        case .notch:
            let notched = screens.filter { $0.safeAreaInsets.top > 0 }
            return notched.isEmpty ? Array(screens.prefix(1)) : notched
        case .chosen:
            let picked = screens.filter { $0.islandUUID.map(settings.chosenDisplays.contains) ?? false }
            // With the chosen display unplugged the Island would be nowhere, so it moves to the main one.
            return picked.isEmpty ? Array(screens.prefix(1)) : picked
        }
    }

    private func faceChanged(_ old: IslandFace, _ new: IslandFace) {
        for panel in panels.values { panel.fit(new, settings, animated: true) }
        if let notice = new.notice, notice != old.notice {
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: notice.sentence, .priority: NSAccessibilityPriorityLevel.low.rawValue])
        }
    }

    // MARK: Opening and closing

    func open(on display: CGDirectDisplayID, showing app: IslandApp? = nil) {
        guard isRunning, let panel = panels[display] else { return }
        opening?.cancel(); closing?.cancel()
        let isNew = model.openOn != display
        if isNew, let other = model.openOn { panels[other]?.shrink(settings) }
        model.guest = app.flatMap { settings.apps.contains($0) ? nil : $0 }
        if let app { model.app = app } else if isNew { model.app = model.landing(settings) }
        guard isNew else { return }
        model.openOn = display
        panel.grow(settings)
        if case .live(.timer)? = model.notice?.source { model.dismiss(.live(.timer)) }
        Haptic.tick(settings.haptics)
        if clicks == nil {
            clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in
                MainActor.assumeIsolated { let me = IslandController.shared; if !me.model.pinned, me.model.holds == 0 { me.close() } }
            }
        }
    }

    func close(now: Bool = false) {
        opening?.cancel(); closing?.cancel()
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = nil
        model.pinned = false
        model.wantsCursor = false
        guard let display = model.openOn else { return }
        model.openOn = nil
        model.guest = nil
        panels[display]?.shrink(settings, now: now)
    }

    func toggle() {
        if model.openOn != nil { close() } else if let display = pointerDisplay { open(on: display) }
    }

    /// From a shortcut: opens on that app, or closes when it is already showing.
    func toggle(_ app: IslandApp) {
        if model.openOn != nil, model.app == app { close(); return }
        guard let display = model.openOn ?? pointerDisplay else { return }
        model.wantsCursor = settings.shortcutsTakeCursor
        open(on: display, showing: app)
        guard settings.shortcutsTakeCursor else { return }
        panels[display]?.takeKeys()
        // An app without a field leaves the wish unanswered; it must not reach the next one.
        Task { try? await Task.sleep(for: .milliseconds(500)); model.wantsCursor = false }
    }

    func togglePin() {
        if model.openOn == nil, let display = pointerDisplay { open(on: display) }
        model.pinned.toggle()
        if !model.pinned { closeSoon() }
    }

    private var pointerDisplay: CGDirectDisplayID? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(mouse) }?.islandID.flatMap { panels[$0] != nil ? $0 : nil } ?? panels.keys.min()
    }

    func pointerEntered(_ display: CGDirectDisplayID) {
        closing?.cancel()
        guard model.openOn != display, settings.opening.byHover else { return }
        opening?.cancel()
        opening = Task {
            try? await Task.sleep(for: .seconds(settings.hoverDelay))
            // A pressed button means something is being dragged past.
            guard !Task.isCancelled, NSEvent.pressedMouseButtons == 0 else { return }
            open(on: display)
        }
    }

    func pointerLeft(_ display: CGDirectDisplayID) {
        opening?.cancel()
        if model.openOn == display { closeSoon() }
    }

    func pillClicked(_ display: CGDirectDisplayID) { if settings.opening.byClick { open(on: display) } }

    /// Closes after the delay, unless the pointer is back or something still needs the Island.
    func closeSoon() {
        guard let display = model.openOn, let panel = panels[display], !model.pinned else { return }
        closing?.cancel()
        closing = Task {
            var wait = max(0.05, settings.closeDelay)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled, !model.pinned, model.openOn == display else { return }
                if panel.place.metrics.openFrame.contains(NSEvent.mouseLocation) || model.holds > 0 || isInMenu { return }
                if settings.staysWhileTyping, panel.isKeyWindow, panel.isTyping { return }
                // Something is being dragged out. This look is repeated only until the button is up.
                if NSEvent.pressedMouseButtons == 0 { close(); return }
                wait = 0.2
            }
        }
    }

    /// Keeps the Island open while a panel of macOS, such as sharing, is up.
    func hold() { model.holds += 1; closing?.cancel() }
    func release() { model.holds = max(0, model.holds - 1); if model.holds == 0 { closeSoon() } }

    // MARK: Files dragged over the pill

    func filesEntered(_ display: CGDirectDisplayID) -> Bool {
        guard settings.opensForFiles || model.openOn == display else { return false }
        closing?.cancel()
        open(on: display, showing: .shelf)
        return true
    }
    func filesLeft(_ display: CGDirectDisplayID) { closeSoon() }
    func filesDropped(_ urls: [URL], on display: CGDirectDisplayID) { SharedStore.shared.addToShelf(urls); closeSoon() }

    // MARK: Shortcuts

    private func registerShortcuts() {
        var wanted: [(String, KeyCombo, () -> Void)] = []
        if let combo = settings.openShortcut { wanted.append(("open", combo, { IslandController.shared.toggle() })) }
        if let combo = settings.pinShortcut { wanted.append(("pin", combo, { IslandController.shared.togglePin() })) }
        for app in settings.apps { if let combo = settings.shortcuts[app.rawValue] { wanted.append((app.rawValue, combo, { IslandController.shared.toggle(app) })) } }
        refusedShortcuts = IslandHotKeys.shared.register(wanted)
    }

    #if DEBUG
    /// Drives one panel that lies outside every display, so opening and closing can be checked without showing anything.
    func check(with panel: IslandPanel?) {
        panels = panel.map { [$0.place.display: $0] } ?? [:]
        isRunning = panel != nil
    }
    func checkUnplugged(_ id: CGDirectDisplayID) { displayLeft(id) }
    #endif

    func openSettings() { close(); Navigation.shared.page = .island; (NSApp.delegate as? AppDelegate)?.showWindow() }
}

/// Shortcuts that work in every app. macOS's own service for them needs no permission.
@MainActor final class IslandHotKeys {
    static let shared = IslandHotKeys()
    private var keys: [EventHotKeyRef] = []
    private var actions: [UInt32: () -> Void] = [:]
    private var handler: EventHandlerRef?
    private static let signature = OSType(0x4D4B4953) // MKIS

    /// Returns the names of those macOS refused.
    func register(_ wanted: [(name: String, combo: KeyCombo, action: () -> Void)]) -> Set<String> {
        clear()
        var refused: Set<String> = []
        for (i, item) in wanted.enumerated() {
            let combo = KeyboardKeys.resolve(item.combo)
            guard let modifiers = Self.carbon(combo) else { refused.insert(item.name); continue }
            install()
            var key: EventHotKeyRef?
            let id = UInt32(i + 1)
            let status = RegisterEventHotKey(UInt32(combo.keyCode), modifiers, EventHotKeyID(signature: Self.signature, id: id), GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &key)
            if status == noErr, let key { keys.append(key); actions[id] = item.action } else { refused.insert(item.name) }
        }
        return refused
    }
    func clear() { keys.forEach { UnregisterEventHotKey($0) }; keys = []; actions = [:] }

    /// Nil for a plain letter, which would then be lost to every other app.
    static func carbon(_ combo: KeyCombo) -> UInt32? {
        var modifiers = 0
        if combo.modifiers & KeyCombo.command != 0 { modifiers |= cmdKey }
        if combo.modifiers & KeyCombo.option != 0 { modifiers |= optionKey }
        if combo.modifiers & KeyCombo.control != 0 { modifiers |= controlKey }
        let strong = modifiers != 0
        if combo.modifiers & KeyCombo.shift != 0 { modifiers |= shiftKey }
        return strong || combo.isFunctionKey && !combo.isArrow ? UInt32(modifiers) : nil
    }

    private func install() {
        guard handler == nil else { return }
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == OSType(0x4D4B4953) else { return OSStatus(eventNotHandledErr) }
            MainActor.assumeIsolated { IslandHotKeys.shared.actions[id.id]?() }
            return noErr
        }, 1, &kind, nil, &handler)
    }
}
