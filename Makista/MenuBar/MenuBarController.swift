import AppKit
import MakistaKit
import Observation
import SwiftUI

/// Keeps what one reading needs running. Readers count their watchers, so holding one twice reads once.
@MainActor final class MenuBarHold {
    let part: MenuBarPart
    private var readers: [any SystemReader]
    private var work: Task<Void, Never>?
    /// Sources that run as long as a task does don't know when nobody can see the screen.
    private var watch: SystemWatch?

    init(_ part: MenuBarPart) {
        self.part = part
        readers = part.kind.readers(part)
        readers.forEach { $0.begin() }
        guard let source = part.kind.watch(part) else { return }
        watch = SystemWatch(pausesWithScreen: true, start: { [weak self] in self?.work = Task { await source() } }, stop: { [weak self] in self?.work?.cancel(); self?.work = nil })
        watch?.begin()
    }
    func end() {
        readers.forEach { $0.end() }
        readers = []
        watch?.end(); watch = nil
    }
}

extension View {
    /// Keeps the readings of these parts coming while the view is on screen.
    func holding(_ parts: [MenuBarPart]) -> some View {
        task(id: parts) {
            let holds = parts.map(MenuBarHold.init)
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(86_400)) }
            holds.forEach { $0.end() }
        }
    }
}

/// What the controller asks the Mac for. The checks put their own answers here.
@MainActor struct MenuBarWorld {
    var slot: (UUID) -> any MenuBarSlot = { MenuBarStatusSlot(id: $0) }
    var place: (UUID) -> Double? = MenuBarPositions.read
    var setPlace: (UUID, Double?) -> Void = MenuBarPositions.write
    /// The display an item is on, or the first, and the height its top is at.
    var screen: (CGRect?) -> MenuBarScreen = { MenuBarScreen.now(holding: $0) }
    var top: (CGRect?) -> Double = { MenuBarScreen.top(holding: $0) }
    var leftmost: @Sendable (Double, Double) -> Double? = { MenuBarScreen.leftmost(from: $0, to: $1) }
    var isDark: () -> Bool = { MacAppearance.shared.isDark }
    var setDark: (Bool) -> Void = { MacAppearance.shared.set(dark: $0) }
    var canSetDark: () -> Bool = { WidgetMemory.shared.saved.canSwitchAppearance }
    var now: () -> Date = { .now }
    var openApp: (URL) -> Void = { NSWorkspace.shared.openApplication(at: $0, configuration: NSWorkspace.OpenConfiguration()) }
}

/// Puts the chosen readings and tools into the menu bar and keeps them up to date.
@MainActor @Observable final class MenuBarController {
    static let shared = MenuBarController()
    /// The one behind the items that didn't fit.
    static let more = UUID(uuid: (0x4D, 0x4B, 0x4D, 0x42, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 9, 9))

    private final class Live {
        var slot: (any MenuBarSlot)?
        var picture = MenuBarPicture()
        var title = "", sentence = "", tip: String?
        var drawn: MenuBarPicture?, said = ""
        var holds: [UUID: MenuBarHold] = [:]
        /// Something it shows is being watched for a change.
        var isArmed = false
        var pace: Double?
        var width: Double { Double(picture.width + MenuBarStatusSlot.padding) }
    }

    var settings = MenuBarSettings() { didSet { if settings != oldValue, isRunning { changed(from: oldValue) } } }
    @ObservationIgnored var save: (MenuBarSettings) -> Void = { _ in }
    @ObservationIgnored var openSettings: () -> Void = {}
    /// On, with something to show, but without room.
    private(set) var waiting: [UUID] = []
    private(set) var room = MenuBarRoom()
    /// The item whose options the settings page should open.
    var asked: UUID?

    @ObservationIgnored private let world: MenuBarWorld
    @ObservationIgnored private(set) var isRunning = false
    @ObservationIgnored private var lives: [UUID: Live] = [:]
    @ObservationIgnored private var stale: Set<UUID> = []
    @ObservationIgnored private var refreshing: Task<Void, Never>?
    @ObservationIgnored private var clock: Timer?
    @ObservationIgnored private var clockRuns = false
    @ObservationIgnored private var minute = 0
    @ObservationIgnored private var looking: Task<Void, Never>?
    /// The look to come is because of news from outside.
    @ObservationIgnored private var hasNews = false
    @ObservationIgnored private var adopting: Task<Void, Never>?
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    /// How far the items may reach, measured once the menu bar has settled.
    @ObservationIgnored private var free: Double?
    @ObservationIgnored private var isAdopting = false
    @ObservationIgnored private var wasPlugged: Bool?
    /// After how many days the shelf forgets, and since when that has been the choice.
    @ObservationIgnored private var expiry: (days: Int, since: Date)?
    @ObservationIgnored private var memory = MenuBarMemory()
    @ObservationIgnored private lazy var file = WidgetFile<MenuBarMemory>("menu-bar")
    @ObservationIgnored private lazy var clockWatch = SystemWatch(pausesWithScreen: true, start: { [weak self] in self?.startClock() }, stop: { [weak self] in self?.stopClock() })

    init(world: MenuBarWorld? = nil) { self.world = world ?? MenuBarWorld() }

    // MARK: On and off

    func start() {
        guard !isRunning else { return }
        isRunning = true
        memory = file.load() ?? MenuBarMemory()
        if settings.enabled { wake() }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        sleep()
        file.flush()
    }

    private func wake() {
        let workspace = NSWorkspace.shared.notificationCenter
        for (center, name) in [(workspace, NSWorkspace.didLaunchApplicationNotification), (workspace, NSWorkspace.didTerminateApplicationNotification), (.default, NSApplication.didChangeScreenParametersNotification)] {
            observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.lookAround(after: 1.5, isNews: true) } }))
        }
        refresh(all: true)
        clockWatch.begin()
        lookAround(after: 1)
    }

    private func sleep() {
        for (center, observer) in observers { center.removeObserver(observer) }
        observers = []
        if clockWatch.watchers > 0 { clockWatch.end() }
        refreshing?.cancel(); refreshing = nil
        looking?.cancel(); hasNews = false; adopting?.cancel()
        MenuBarPanels.shared.close(of: self)
        for live in lives.values { live.slot?.remove(); live.holds.values.forEach { $0.end() } }
        lives = [:]; stale = []; free = nil; wasPlugged = nil; expiry = nil
        if !waiting.isEmpty { waiting = [] }
        room = MenuBarRoom()
    }

    /// A change made from the menu bar itself, which the settings have to learn of.
    func change(_ edit: (inout MenuBarSettings) -> Void) {
        var new = settings
        edit(&new)
        guard new != settings else { return }
        settings = new
        save(new)
    }

    private func changed(from old: MenuBarSettings) {
        if settings.enabled != old.enabled { settings.enabled ? wake() : sleep(); return }
        guard settings.enabled else { return }
        let present = Set(settings.items.filter(\.isOn).map(\.id))
        for id in Array(lives.keys) where id != Self.more && !present.contains(id) { drop(id) }
        // The places stay the same; who has which of them changes.
        func placed(_ s: MenuBarSettings) -> [UUID] { s.items.map(\.id).filter { lives[$0]?.slot != nil } }
        if !isAdopting, placed(settings) != placed(old) { deal(placed(settings)) }
        if settings.menuRoom != old.menuRoom { free = nil; lookAround(after: 0.3) }
        lives.values.forEach { $0.isArmed = false }
        refresh(all: true)
    }

    private func drop(_ id: UUID) {
        guard let live = lives.removeValue(forKey: id) else { return }
        live.slot?.remove()
        live.holds.values.forEach { $0.end() }
        stale.remove(id)
    }

    private func deal(_ ids: [UUID]) {
        let known = ids.reduce(into: [UUID: Double]()) { $0[$1] = world.place($1) }
        // Starting anew is right whichever way the menu bar runs.
        let new = world.screen(ids.lazy.compactMap { self.lives[$0]?.slot?.frame }.first).isMirrored ? [:] : MenuBarPositions.dealt(ids, known)
        for id in ids { lives[id]?.slot?.remove(); lives[id]?.slot = nil; lives[id]?.drawn = nil }
        for id in ids { world.setPlace(id, new[id]) }
    }

    // MARK: Keeping up

    private func mark(_ id: UUID) {
        stale.insert(id)
        guard refreshing == nil, isRunning, settings.enabled else { return }
        // Readers report within moments of each other. One drawing serves them all.
        refreshing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled, let self else { return }
            refreshing = nil
            refresh(all: false)
        }
    }

    /// Reads the faces anew, decides what fits, and draws what looks different.
    private func refresh(all: Bool) {
        guard isRunning, settings.enabled else { return }
        let now = world.now(), items = settings.items.filter(\.isOn)
        for item in items where all || stale.contains(item.id) || lives[item.id] == nil { look(at: item, now) }
        stale = []
        chores(now)

        let wanted = items.filter { lives[$0.id].map { !$0.picture.pieces.isEmpty } == true }
        for id in lives.keys where id != Self.more && lives[id]?.slot != nil && !wanted.contains(where: { $0.id == id }) { lives[id]?.slot?.remove(); lives[id]?.slot = nil; lives[id]?.drawn = nil }
        let shown = Set(wanted.map(\.id).filter { lives[$0]?.slot != nil })
        let screen = world.screen(shown.lazy.compactMap { self.lives[$0]?.slot?.frame }.first)
        var found = MenuBarRoom.of(screen, settings, free: free)
        let plan = MenuBarRoom.plan(wanted.map { ($0.id, lives[$0.id]?.width ?? 0) }, most: found.most, more: settings.overflow == .gather ? 32 : nil, shown: shown)
        // Those that leave go first, so the bar is never fuller than it has to be.
        for id in plan.waiting where lives[id]?.slot != nil { MenuBarPanels.shared.close(of: self, item: id); lives[id]?.slot?.remove(); lives[id]?.slot = nil; lives[id]?.drawn = nil }
        // One that is new here, or was moved in the list while it was away, has no place yet or a wrong one.
        let line = (settings.overflow == .gather && !plan.waiting.isEmpty ? [Self.more] : []) + wanted.map(\.id).filter(plan.shown.contains)
        if let new = line.lastIndex(where: { lives[$0]?.slot == nil }) {
            if !MenuBarPositions.areInOrder(line.map(world.place), isMirrored: screen.isMirrored) { deal(line) }
            // macOS doesn't always save a place. One that stands without it would end up on the wrong side of the new one, so all up to there are put up again.
            else if line[..<new].contains(where: { lives[$0]?.slot != nil && world.place($0) == nil }) { deal(Array(line[...new])) }
        }
        // macOS puts a new item at the left end, so the one beside the clock comes first.
        for item in wanted.reversed() where plan.shown.contains(item.id) { show(item) }
        gather(plan.waiting)
        for item in items { hold(item, isShown: plan.shown.contains(item.id)) }
        found.used = plan.shown.reduce(0) { $0 + (lives[$1]?.width ?? 0) }
        if found != room { room = found }
        if plan.waiting != waiting { waiting = plan.waiting }
    }

    private func look(at item: MenuBarItem, _ now: Date) {
        let live = lives[item.id] ?? Live()
        lives[item.id] = live
        var entries: [MenuBarPicture.Entry] = []
        func read() {
            entries = item.parts.map { ($0, MenuBarFaces.face($0, now)) }
            // Not on any face, but the option to stop on battery needs to hear of it.
            if item.parts.contains(where: \.stopsOnBattery) { _ = SystemBattery.shared.reading?.state }
        }
        if live.isArmed { read() } else {
            live.isArmed = true
            withObservationTracking(read) { [weak self, weak live] in
                DispatchQueue.main.async { MainActor.assumeIsolated { live?.isArmed = false; self?.mark(item.id) } }
            }
        }
        let shown = entries.filter { MenuBarFaces.isShown($0.part, $0.face) }
        live.picture = MenuBarPicture.of(item, shown, settings)
        live.title = item.title
        live.sentence = shown.count == 1 && !item.isCombined ? shown[0].face.sentence : shown.map { "\($0.part.kind.title): \($0.face.sentence)" }.joined(separator: t(", ", "، "))
        live.tip = !settings.tooltips ? nil : item.isCombined ? "\(live.title)\n" + shown.map { "\($0.part.kind.title): \($0.face.sentence)" }.joined(separator: "\n") : "\(live.title)\n\(live.sentence)"
        live.pace = item.parts.compactMap(MenuBarFaces.pace).min()
    }

    private func show(_ item: MenuBarItem) {
        guard let live = lives[item.id] else { return }
        let slot = live.slot ?? make(item.id)
        live.slot = slot
        slot.holdDuration = settings.holdDuration
        slot.opensPanel = item.action == .panel
        draw(live, slot)
    }
    private func draw(_ live: Live, _ slot: any MenuBarSlot) {
        let said = "\(live.title)|\(live.sentence)|\(live.tip ?? "")"
        guard live.drawn != live.picture || live.said != said else { return }
        live.drawn = live.picture; live.said = said
        slot.draw(live.picture, title: live.title, sentence: live.sentence, tip: live.tip)
    }
    private func make(_ id: UUID) -> any MenuBarSlot {
        let slot = world.slot(id)
        slot.touched = { [weak self] in self?.touched(id, $0) }
        return slot
    }

    private func gather(_ waiting: [UUID]) {
        guard settings.overflow == .gather, !waiting.isEmpty else { MenuBarPanels.shared.close(of: self, item: Self.more); drop(Self.more); return }
        let live = lives[Self.more] ?? Live()
        lives[Self.more] = live
        live.picture = MenuBarPicture.of(MenuBarItem(id: Self.more, [MenuBarPart(kind: .overview)]), [(Self.morePart, Self.moreFace)], settings)
        live.title = t("More items", "موردهای بیشتر"); live.sentence = t("\(number(waiting.count)) had no room", "\(number(waiting.count)) مورد جا نشد")
        live.tip = settings.tooltips ? "\(live.title)\n\(live.sentence)" : nil
        let slot = live.slot ?? make(Self.more)
        live.slot = slot
        slot.opensPanel = true
        draw(live, slot)
    }
    private static var morePart: MenuBarPart { var part = MenuBarPart(kind: .overview); part.style = .symbol; part.paint = .never; return part }
    private static var moreFace: MenuBarFace { var face = MenuBarFace(); face.symbol = "ellipsis.circle"; return face }

    /// Reads for what is on the bar, for what comes and goes by what it reads, and for what has something to do either way.
    private func hold(_ item: MenuBarItem, isShown: Bool) {
        guard let live = lives[item.id] else { return }
        let wanted = item.parts.filter { part in isShown || part.showing != .always || part.stopsOnBattery }
        var new: [UUID: MenuBarHold] = [:]
        // The new ones begin before the old ones end, so a reader both need doesn't start over.
        for part in wanted {
            if let old = live.holds[part.id], old.part.kind == part.kind, old.part.options == part.options, old.part.style == part.style { new[part.id] = old } else { new[part.id] = MenuBarHold(part) }
        }
        let old = live.holds
        live.holds = new
        for (id, hold) in old where new[id] !== hold { hold.end() }
    }

    /// Looks again at how much room there is. `isNews` is for when other items may have come or gone, or the display changed.
    private func lookAround(after seconds: Double, isNews: Bool = false) {
        // The minute's own look must not take the place of one that is waiting for the other items to settle.
        guard isNews || !hasNews else { return }
        hasNews = isNews
        looking?.cancel()
        looking = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, settings.enabled else { return }
            let slots = lives.values.filter { $0.slot != nil }, frames = slots.compactMap { $0.slot?.frame }
            let screen = world.screen(frames.first), top = world.top(frames.first), leftmost = world.leftmost, own = slots.reduce(0) { $0 + $1.width }
            let others = await SystemWork.run { leftmost(screen.start, screen.end) }
            guard !Task.isCancelled else { return }
            hasNews = false
            let mine = frames.filter { screen.holds($0, top: top) }.map { Double($0.minX) }.min()
            // With nothing on the bar there is nothing to measure by. Until something changes there, the last answer holds, or the items would come and go every minute.
            if own == 0, free != nil, !isNews { return }
            free = MenuBarRoom.free(screen, settings, own: own, leftmost: [mine, others].compactMap { $0 }.min())
            refresh(all: false)
        }
    }

    // MARK: Time

    private func startClock() { clockRuns = true; minute = 0; tick() }
    private func stopClock() { clockRuns = false; clock?.invalidate(); clock = nil }

    private func tick() {
        let this = Int(world.now().timeIntervalSinceReferenceDate / 60), isNew = this != minute
        minute = this
        for (id, live) in lives { if let pace = live.pace, isNew || pace < 60 { stale.insert(id) } }
        if isNew || !stale.isEmpty { refresh(all: false) }
        if isNew { lookAround(after: 0.1) }
        tidyShelf(world.now())
        plan()
    }
    /// Sets the clock for the next time something looks different by itself.
    private func plan() {
        clock?.invalidate(); clock = nil
        guard clockRuns else { return }
        let now = world.now(), minute = 60 - now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60)
        let sooner = settings.items.filter { lives[$0.id] != nil }.flatMap(\.parts).compactMap { MenuBarFaces.wait($0, now) }.min()
        let pace = min(60, max(0.5, lives.values.compactMap(\.pace).min() ?? 60))
        lastPace = pace
        let timer = Timer(timeInterval: max(0.05, min(minute, sooner ?? 60)) + 0.02, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        timer.tolerance = pace >= 60 ? 0.5 : 0.03
        // Also while a menu is open.
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }
    @ObservationIgnored private var lastPace = 60.0

    /// What some items do on their own.
    private func chores(_ now: Date) {
        // A timer that begins needs a tick sooner than the one that is set.
        if min(60, max(0.5, lives.values.compactMap(\.pace).min() ?? 60)) < lastPace { plan() }
        let parts = settings.items.filter(\.isOn).flatMap(\.parts)
        // Only the moment the plug is pulled ends it, so it can still be turned on while on battery.
        if parts.contains(where: \.stopsOnBattery), let reading = SystemBattery.shared.reading {
            let plugged = reading.state != .onBattery
            if wasPlugged == true, !plugged, SharedStore.shared.awake != nil { SharedStore.shared.awake = nil }
            wasPlugged = plugged
        } else { wasPlugged = nil }
        if let part = parts.first(where: { $0.kind == .appearance && !$0.value("schedule", "").isEmpty }), world.canSetDark(), let last = MenuBarDaylight.last(part, now, place: MoonWidget.place) {
            let schedule = [part.value("schedule", ""), part.value("lightAt", "7"), part.value("darkAt", "19")].joined(separator: "|")
            if schedule != memory.schedule || last.since > (memory.since ?? .distantPast) {
                memory.schedule = schedule; memory.since = last.since
                file.save(memory)
                if world.isDark() != last.dark { world.setDark(last.dark) }
            }
        }
    }

    /// Never at once after a change in the settings: whoever tries the choices must not lose files on the way.
    private func tidyShelf(_ now: Date) {
        let parts = settings.items.filter(\.isOn).flatMap(\.parts)
        guard let days = parts.filter({ $0.kind == .shelf }).map(\.expiryDays).filter({ $0 > 0 }).min() else { expiry = nil; return }
        guard let expiry, expiry.days == days else { expiry = (days, now); return }
        guard now.timeIntervalSince(expiry.since) >= 60 else { return }
        let old = SharedStore.shared.shelf.filter { $0.added < now.addingTimeInterval(-Double(days) * 86_400) }.map(\.id)
        if !old.isEmpty { SharedStore.shared.takeOffShelf(Set(old)) }
    }

    // MARK: Clicks

    private func touched(_ id: UUID, _ touch: MenuBarTouch) {
        let panels = MenuBarPanels.shared
        guard id != Self.more else {
            switch touch {
            case .open, .act, .hold: open(id)
            case .close: panels.close(of: self, item: id)
            case .takenAway: change { $0.overflow = .leaveOut }
            case .menu, .moved: break
            }
            return
        }
        guard let item = settings.items.first(where: { $0.id == id }) else { return }
        switch touch {
        case .open: open(id)
        case .close: panels.close(of: self, item: id)
        case .act: act(item)
        case .hold:
            if item.parts.count == 1, item.parts[0].kind == .stopwatch, item.parts[0].value("hold", "reset") == "reset" { SharedStore.shared.stopwatch.reset() } else { open(id) }
        case .menu: lives[id]?.slot?.show(menu(item))
        case .takenAway: change { s in if let i = s.items.firstIndex(where: { $0.id == id }) { s.items[i].isOn = false } }
        case .moved:
            lookAround(after: 1)
            // Only the user drags with ⌘. Everything else that moves is macOS making room.
            if NSEvent.modifierFlags.contains(.command) { adoptOrder() }
        }
    }

    private func open(_ id: UUID) {
        MenuBarPanels.shared.toggle(id, of: self, under: lives[id]?.slot?.frame) { [weak self] in self?.lives[id]?.slot?.panelClosed() }
    }

    func act(_ item: MenuBarItem) {
        switch item.action {
        case .act: if let part = item.parts.first, !part.kind.perform(part) { open(item.id) }
        case .app:
            let url = item.app.hasPrefix("/") ? URL(filePath: item.app) : NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.app)
            if let url { world.openApp(url) } else { open(item.id) }
        case .panel: open(item.id)
        case .nothing: break
        }
    }

    private func menu(_ item: MenuBarItem) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.userInterfaceLayoutDirection = Store.shared.settings.language.isPersian ? .rightToLeft : .leftToRight
        let head = NSMenuItem(title: item.title, action: nil, keyEquivalent: "")
        head.isEnabled = false
        menu.addItem(head)
        menu.addItem(MenuBarMenuItem(t("Open the Panel", "باز کردن پنجره")) { [weak self] in self?.open(item.id) })
        if item.parts.count == 1, let part = item.parts.first, let act = part.kind.act { menu.addItem(MenuBarMenuItem(act) { [weak self] in if !part.kind.perform(part) { self?.open(item.id) } }) }
        menu.addItem(.separator())
        menu.addItem(MenuBarMenuItem(t("Options…", "گزینه‌ها…")) { [weak self] in self?.asked = item.id; self?.openSettings() })
        menu.addItem(MenuBarMenuItem(t("Take Out of the Menu Bar", "برداشتن از نوار منو")) { [weak self] in self?.touched(item.id, .takenAway) })
        return menu
    }

    /// After a drag with ⌘ the list in the settings follows the menu bar.
    private func adoptOrder() {
        adopting?.cancel()
        adopting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.6))
            guard !Task.isCancelled, let self else { return }
            let frames = lives.compactMapValues { $0.slot?.frame }.filter { $0.key != Self.more }
            guard let new = Self.ordered(settings.items, frames, isMirrored: world.screen(frames.first?.value).isMirrored) else { return }
            isAdopting = true
            change { $0.items = new }
            isAdopting = false
        }
    }

    /// The items sorted as they stand on the bar. The ones without a place there stay where they are in the list. Nil when nothing changes.
    static func ordered(_ items: [MenuBarItem], _ frames: [UUID: CGRect], isMirrored: Bool = false) -> [MenuBarItem]? {
        let standing = items.filter { frames[$0.id] != nil }, starts = standing.compactMap { frames[$0.id]?.minX }
        guard standing.count > 1, Set(starts).count == starts.count else { return nil }
        let across = standing.sorted { (frames[$0.id]?.minX ?? 0) < (frames[$1.id]?.minX ?? 0) }
        var sorted = (isMirrored ? across.reversed() : across).makeIterator()
        let new = items.map { frames[$0.id] == nil ? $0 : sorted.next() ?? $0 }
        return new.map(\.id) == items.map(\.id) ? nil : new
    }

    #if DEBUG
    func test(_ id: UUID, _ touch: MenuBarTouch) { touched(id, touch) }
    func testWaiting(_ ids: [UUID]) { waiting = ids }
    func testRefresh() { refresh(all: true) }
    func testTick() { tick() }
    func testPicture(_ id: UUID) -> MenuBarPicture? { lives[id]?.picture }
    func testHolds(_ id: UUID) -> Int { lives[id]?.holds.count ?? 0 }
    var testShown: [UUID] { settings.items.map(\.id).filter { lives[$0]?.slot != nil } }
    #endif
}

private final class MenuBarMenuItem: NSMenuItem {
    private let run: @MainActor () -> Void
    init(_ title: String, _ run: @escaping @MainActor () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(go), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError("Never read from a file") }
    @objc private func go() { MainActor.assumeIsolated { run() } }
}
