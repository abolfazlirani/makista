import AppKit
import Carbon.HIToolbox
import MakistaKit
import Observation
import SwiftUI

/// Runs Makista's Dock: one bar per chosen display, the shortcuts, the profiles and the stand-in for the Mac's Dock.
@MainActor @Observable final class DockController {
    static let shared = DockController()

    /// Until `connect` is called the settings live here and are not saved.
    private var own = DockSettings()
    @ObservationIgnored private var source: (get: () -> DockSettings, set: (DockSettings) -> Void)?
    var settings: DockSettings {
        get { source?.get() ?? own }
        set {
            guard newValue != settings else { return }
            if let source { source.set(newValue) } else { own = newValue }
            changed()
        }
    }

    #if !APPSTORE
    /// Badges on app icons, by app path.
    private(set) var badges: [String: String] = [:]
    #endif
    /// Shortcuts another app already holds.
    private(set) var taken: Set<KeyCombo> = []
    /// What was removed last, for "Put Back".
    private(set) var removed: (name: String, profile: UUID, item: DockItem?, widget: PlacedWidget?, index: Int)?
    @ObservationIgnored private(set) var isAsleep = false
    @ObservationIgnored var openSettings: () -> Void = { NSApp.sendAction(#selector(AppDelegate.showWindow), to: NSApp.delegate, from: nil) }

    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var applied: DockSettings?
    @ObservationIgnored private var isNew = false
    /// True while the Dock is on but every bar has made way for a window or hides by choice.
    private(set) var isOutOfSight = false
    @ObservationIgnored private var stages: [String: DockStage] = [:]
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    #if !APPSTORE
    @ObservationIgnored private var clicks: Any?
    #endif
    @ObservationIgnored private var picked: UUID?
    #if !APPSTORE
    @ObservationIgnored private var scanning: Task<Void, Never>?
    @ObservationIgnored private var looking: Task<Void, Never>?
    @ObservationIgnored private var badging: Task<Void, Never>?
    #endif
    #if !APPSTORE
    @ObservationIgnored private let message = PadOverlay()
    #else
    @ObservationIgnored private let message = DockMessage()
    #endif

    private init() { DockAppList.shared.onFront.append { _ in DockController.shared.frontChanged() } }

    /// Once at launch, before `start`: where the settings are kept.
    func connect(get: @escaping () -> DockSettings, set: @escaping (DockSettings) -> Void) {
        source = (get, set)
        Store.shared.observe { old, new in
            DockController.shared.changed()
            if old.language != new.language { DockController.shared.stages.values.forEach { $0.place() } }
        }
    }

    func start() {
        isStarted = true
        applied = nil
        changed()
    }

    /// Before the app quits. The Mac's Dock is back when this returns.
    func stop() {
        isStarted = false
        takeDown()
        #if !APPSTORE
        DockGuard.shared.restoreBeforeQuitting()
        #endif
    }

    private func changed() {
        guard isStarted, settings != applied else { return }
        // Just switched on, not merely started with Makista.
        if let applied, !applied.enabled, settings.enabled { isNew = true }
        applied = settings
        let s = settings
        #if !APPSTORE
        DockGuard.shared.set(hidden: s.enabled && s.hidesMacDock)
        #else
        DockAppList.shared.keepRecent(s.behavior.showsRecent)
        // Also while it is off, so that Settings shows and changes what it will begin with.
        if !s.hasImported { settings.fillFirst(); return } // comes back here with the widgets
        #endif
        guard s.enabled else { takeDown(); return }
        #if !APPSTORE
        if !s.hasImported { settings.importMacDock(); return } // comes back here with the apps
        #endif
        DockAppList.shared.start()
        listen()
        DockHotKeys.shared.set(shortcuts(s))
        taken = DockHotKeys.shared.refused
        arrange()
        look()
        #if !APPSTORE
        badge()
        #endif
        if isNew { isNew = false; introduce() }
    }

    /// Shows the bar for a while even where a window would have it hide.
    func introduce() { stages.values.forEach { $0.introduce() } }

    private func takeDown() {
        DockCards.shared.close()
        stages.values.forEach { $0.close() }
        stages = [:]
        isOutOfSight = false
        DockHotKeys.shared.set([])
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        #if !APPSTORE
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = nil
        [scanning, looking, badging].forEach { $0?.cancel() }
        scanning = nil; looking = nil; badging = nil
        badges = [:]
        #endif
        DockAppList.shared.stop()
        DockIcons.clear()
    }

    // MARK: Displays

    static func identifier(of screen: NSScreen) -> String {
        guard let id = (screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value,
              let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return screen.localizedName }
        return CFUUIDCreateString(nil, uuid) as String
    }

    /// Falls back to the main display, so a Dock is never lost with a monitor that was unplugged.
    static func chosen(_ behavior: DockBehavior, among displays: [String]) -> [String] {
        switch behavior.displays {
        case .main: return Array(displays.prefix(1))
        case .all: return displays
        case .chosen:
            let here = displays.filter(behavior.chosenDisplays.contains)
            return here.isEmpty ? Array(displays.prefix(1)) : here
        }
    }

    private func arrange() {
        let screens = Dictionary(NSScreen.screens.map { (Self.identifier(of: $0), $0) }) { a, _ in a }
        let wanted = Self.chosen(settings.behavior, among: NSScreen.screens.map(Self.identifier))
        for (id, stage) in stages where !wanted.contains(id) { stage.close(); stages[id] = nil }
        for id in wanted {
            guard let screen = screens[id] else { continue }
            let stage = stages[id] ?? DockStage(display: id, screen: screen)
            stages[id] = stage
            stage.update(settings, profile: resolved(id), screen: screen)
        }
        tellWidget()
    }

    /// What the Profile widget shows and switches.
    private func tellWidget() {
        let link = DockProfileLink.shared
        let list = settings.profiles.map { DockProfileLink.Profile(id: $0.id.uuidString, name: $0.displayName, symbol: $0.symbol) }
        let now = (NSScreen.screens.first.flatMap { stages[Self.identifier(of: $0)] } ?? stages.values.first)?.model.profileID.uuidString
        if link.profiles != list { link.profiles = list }
        if link.current != now { link.current = now }
        link.select = { id in if let id = UUID(uuidString: id) { DockController.shared.pick(id) } }
        link.openSettings = { DockController.shared.openSettings() }
    }

    // MARK: Profiles

    private func resolved(_ display: String) -> UUID { settings.resolve(display: display, front: DockAppList.shared.frontBundleID, picked: picked) }

    /// Puts a Dock on screen and remembers it.
    func pick(_ id: UUID) {
        picked = id
        if settings.current != id { settings.current = id } else { arrange() }
    }

    func pickNext(on stage: DockStage? = nil) {
        let list = settings.profiles
        guard list.count > 1 else { return }
        let now = stage?.model.profileID ?? stages.values.first?.model.profileID ?? settings.current
        let i = list.firstIndex { $0.id == now } ?? 0
        pick(list[(i + 1) % list.count].id)
    }

    private func frontChanged() {
        guard isStarted, settings.enabled else { return }
        // Makista's own windows don't count as the front app, or opening its settings would switch the Dock.
        if DockAppList.shared.frontBundleID != Bundle.main.bundleIdentifier { picked = nil }
        for (id, stage) in stages {
            let profile = resolved(id)
            if stage.model.profileID != profile { stage.update(settings, profile: profile, screen: stage.screen) }
        }
        tellWidget()
        look()
    }

    // MARK: Shortcuts

    private func shortcuts(_ s: DockSettings) -> [(KeyCombo, () -> Void)] {
        var out: [(KeyCombo, () -> Void)] = []
        if let k = s.behavior.toggleShortcut { out.append((k, { DockController.shared.stages.values.forEach { $0.toggle() } })) }
        if let k = s.behavior.nextProfileShortcut { out.append((k, { DockController.shared.pickNext() })) }
        for p in s.profiles { if let k = p.shortcut { out.append((k, { DockController.shared.pick(p.id) })) } }
        return out
    }

    // MARK: What macOS tells

    private func listen() {
        #if !APPSTORE
        let wantsClicks = settings.behavior.hiding == .smart
        if wantsClicks, clicks == nil {
            // Windows move and close with the mouse, so letting it go is the moment to look again.
            clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { _ in MainActor.assumeIsolated { DockController.shared.look() } }
        } else if !wantsClicks, let monitor = clicks { NSEvent.removeMonitor(monitor); clicks = nil }
        #endif
        guard observers.isEmpty else { return }
        func on(_ center: NotificationCenter, _ name: Notification.Name, _ act: @escaping @MainActor () -> Void) {
            observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { act() } }))
        }
        let work = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didHideApplicationNotification,
                     NSWorkspace.didUnhideApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] { on(work, name) { DockController.shared.look() } }
        on(work, NSWorkspace.activeSpaceDidChangeNotification) { DockCards.shared.close() }
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] { on(work, name) { DockFar.shared.refresh(disks: true) } }
        on(work, NSWorkspace.screensDidSleepNotification) { DockController.shared.sleep(true) }
        on(work, NSWorkspace.screensDidWakeNotification) { DockController.shared.sleep(false) }
        on(.default, NSApplication.didChangeScreenParametersNotification) {
            guard DockController.shared.isStarted, DockController.shared.settings.enabled else { return }
            DockController.shared.arrange(); DockController.shared.look()
        }
    }

    private func sleep(_ on: Bool) {
        isAsleep = on
        if on { DockCards.shared.close() }
        stages.values.forEach { $0.settle() }
        if !on { look() }
        #if !APPSTORE
        badge()
        #endif
    }

    #if APPSTORE
    private func look() { stages.values.forEach { $0.see() } }
    #else
    /// Looks at which windows are where, now and once more after the usual animations.
    func look() {
        guard looking == nil else { return }
        looking = Task {
            for wait in [30, 400] {
                try? await Task.sleep(for: .milliseconds(wait))
                guard !Task.isCancelled else { return }
                await scan()
            }
            looking = nil
        }
    }

    private func scan() async {
        guard !isAsleep, !stages.isEmpty, let windows = try? await offMain({ DockHidingRule.scan() }), !Task.isCancelled else { return }
        stages.values.forEach { $0.see(windows) }
    }
    #endif

    /// Windows moved from the keyboard send no notice, so while a bar that hides by itself is shown, it looks every two seconds.
    func watchWindows() {
        let gone = !stages.isEmpty && !stages.values.contains { $0.presence.isShown }
        if gone != isOutOfSight { isOutOfSight = gone }
        #if !APPSTORE
        let needed = !isAsleep && settings.behavior.hiding == .smart && stages.values.contains { $0.presence.isShown }
        if needed, scanning == nil {
            scanning = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2), tolerance: .seconds(0.5))
                    guard !Task.isCancelled else { return }
                    await scan()
                }
            }
        } else if !needed { scanning?.cancel(); scanning = nil }
        #endif
    }

    #if !APPSTORE
    private func badge() {
        let needed = settings.enabled && isStarted && settings.behavior.showsBadges && !isAsleep
        guard needed else { badging?.cancel(); badging = nil; badges = [:]; return }
        guard badging == nil else { return }
        badging = Task {
            while !Task.isCancelled {
                // Nobody sees the badges of a hidden bar.
                if stages.values.contains(where: { $0.presence.isShown }) {
                    let new = await DockAccess.badges()
                    guard !Task.isCancelled else { return }
                    if new != badges { badges = new }
                }
                try? await Task.sleep(for: .seconds(4), tolerance: .seconds(1))
            }
        }
    }
    #endif

    // MARK: Changing what is in the Dock

    @discardableResult func add(_ urls: [URL], to profile: UUID, at index: Int? = nil) -> Bool { settings.add(urls, to: profile, at: index) }

    static func itemPanel(apps: Bool) -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = !apps
        panel.canChooseFiles = true
        if apps { panel.allowedContentTypes = [.application]; panel.directoryURL = URL(filePath: "/Applications") }
        panel.prompt = t("Add", "افزودن")
        NSApp.activate(ignoringOtherApps: true)
        return panel
    }

    /// Only from a menu or button that says it adds something.
    func chooseItems(apps: Bool, for profile: UUID) {
        let panel = Self.itemPanel(apps: apps)
        if panel.runModal() == .OK { add(panel.urls, to: profile) }
    }

    func addWidget(_ kind: any DockWidget.Type, to profile: UUID) {
        settings.editProfile(profile) { $0.widgets.append(PlacedWidget(kind: kind.id, size: kind.sizes.first ?? .small)) }
    }

    func remove(_ id: String, from profile: UUID) {
        let words = DockModel()
        if let i = settings.items(of: profile).firstIndex(where: { $0.id.uuidString == id }) {
            let item = settings.items(of: profile)[i]
            removed = (item.kind == .separator ? t("Separator", "جداکننده") : item.name, profile, item, nil, i)
            settings.editItems(of: profile) { $0.removeAll { $0.id.uuidString == id } }
        } else if let i = settings.profile(profile).widgets.firstIndex(where: { $0.id.uuidString == id }) {
            let widget = settings.profile(profile).widgets[i]
            removed = (words.title(.widget(widget)), profile, nil, widget, i)
            settings.editProfile(profile) { $0.widgets.removeAll { $0.id.uuidString == id } }
        }
    }

    func putBack() {
        guard let r = removed else { return }
        removed = nil
        if let item = r.item { settings.editItems(of: r.profile) { $0.insert(item, at: min(r.index, $0.count)) } }
        if let widget = r.widget { settings.editProfile(r.profile) { $0.widgets.insert(widget, at: min(r.index, $0.widgets.count)) } }
    }

    /// A short line on screen, for what went wrong or can't be done.
    func say(_ text: String) {
        #if APPSTORE
        message.show(text)
        #else
        #if DEBUG
        if DockGuard.isTest { said = text; return }
        #endif
        message.show(.message(symbol: "info.circle", text: text, good: false), place: .bottom, scale: 1, for: .seconds(3))
        #endif
    }
    #if DEBUG
    @ObservationIgnored var said: String?
    #endif
}

/// Shortcuts that work in every app. macOS delivers them; no key is watched and no permission is needed.
@MainActor final class DockHotKeys {
    static let shared = DockHotKeys()
    private static let mark: OSType = 0x4D6B446B // "MkDk"
    private var keys: [EventHotKeyRef] = []
    private var actions: [UInt32: () -> Void] = [:]
    private var combos: [KeyCombo] = []
    private var handler: EventHandlerRef?
    private(set) var refused: Set<KeyCombo> = []

    /// A plain letter would be lost to every other app.
    static func isUsable(_ k: KeyCombo) -> Bool { k.modifiers & (KeyCombo.command | KeyCombo.option | KeyCombo.control) != 0 || (k.isFunctionKey && !k.isArrow) }

    static func carbon(_ modifiers: UInt64) -> UInt32 {
        var m = 0
        if modifiers & KeyCombo.command != 0 { m |= cmdKey }
        if modifiers & KeyCombo.shift != 0 { m |= shiftKey }
        if modifiers & KeyCombo.option != 0 { m |= optionKey }
        if modifiers & KeyCombo.control != 0 { m |= controlKey }
        return UInt32(m)
    }

    func set(_ wanted: [(KeyCombo, () -> Void)]) {
        // The same keys again need no new registration, only the newer actions.
        if wanted.map(\.0) != combos || wanted.isEmpty {
            keys.forEach { UnregisterEventHotKey($0) }
            keys = []; refused = []
            combos = wanted.map(\.0)
            if !wanted.isEmpty { install() }
            for (i, (combo, _)) in wanted.enumerated() {
                let key = KeyboardKeys.resolve(combo)
                var made: EventHotKeyRef?
                let id = EventHotKeyID(signature: Self.mark, id: UInt32(i + 1))
                if Self.isUsable(key), RegisterEventHotKey(UInt32(key.keyCode), Self.carbon(key.modifiers), id, GetEventDispatcherTarget(), 0, &made) == noErr, let made { keys.append(made) }
                else { refused.insert(combo) }
            }
        }
        actions = Dictionary(uniqueKeysWithValues: wanted.enumerated().map { (UInt32($0.offset + 1), $0.element.1) })
    }

    private func install() {
        guard handler == nil else { return }
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == DockHotKeys.mark else { return OSStatus(eventNotHandledErr) }
            let number = id.id
            return MainActor.assumeIsolated {
                guard let act = DockHotKeys.shared.actions[number] else { return OSStatus(eventNotHandledErr) }
                act()
                return noErr
            }
        }, 1, &kind, nil, &handler)
    }
}
