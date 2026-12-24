import AppKit
import MakistaKit

/// What happens to an item in the menu bar.
enum MenuBarTouch { case open, close, act, hold, menu, takenAway, moved }

/// One place in the menu bar. The checks use a made-up one, so no test puts anything on the screen.
@MainActor protocol MenuBarSlot: AnyObject {
    var touched: (MenuBarTouch) -> Void { get set }
    /// On the screen. Nil while macOS doesn't say.
    var frame: CGRect? { get }
    /// Whether a click opens a panel instead of doing something at once.
    var opensPanel: Bool { get set }
    var holdDuration: Double { get set }
    func draw(_ picture: MenuBarPicture, title: String, sentence: String, tip: String?)
    /// The panel closed for another reason than a click on the item.
    func panelClosed()
    func show(_ menu: NSMenu)
    func remove()
}

/// Where macOS remembers a status item's place, counted from the right end of the screen.
@MainActor enum MenuBarPositions {
    static func name(_ id: UUID) -> String { "MakistaMenuBar-\(id.uuidString)" }
    private static func key(_ name: String) -> String { "NSStatusItem Preferred Position \(name)" }
    static func read(_ id: UUID) -> Double? { UserDefaults.standard.object(forKey: key(name(id))) as? Double }
    static func write(_ id: UUID, _ value: Double?) { UserDefaults.standard.set(value, forKey: key(name(id))) }

    /// The same places handed out in a new order, so a changed order moves nobody else's items.
    /// `ids` run from the left end to the right; a place is farther left the larger it is.
    nonisolated static func dealt(_ ids: [UUID], _ known: [UUID: Double]) -> [UUID: Double] {
        let places = ids.compactMap { known[$0] }.sorted(by: >)
        // With two at one place nobody knows which comes first, so all start anew in their order.
        guard Set(places).count == places.count else { return [:] }
        var new = Dictionary(uniqueKeysWithValues: zip(ids.filter { known[$0] != nil }, places)), left: Double?
        for (i, id) in ids.enumerated() {
            // One that was never there goes between its neighbors. Before the first of them it needs no place, for that is where macOS puts it.
            if new[id] == nil, let left { new[id] = ids[i...].lazy.compactMap { new[$0] }.first.map { (left + $0) / 2 } ?? left - 1 }
            left = new[id]
        }
        return new
    }
    /// Whether items made with these places stand in the order of the list. Those without one go to the far end, so only the first ones may lack it.
    nonisolated static func areInOrder(_ places: [Double?], isMirrored: Bool) -> Bool {
        let rest = places.drop { $0 == nil }, known = rest.compactMap { $0 }, pairs = zip(known, known.dropFirst())
        guard known.count == rest.count else { return false }
        // Nothing says from which end macOS counts in a menu bar that runs from right to left.
        return pairs.allSatisfy { $0 > $1 } || isMirrored && pairs.allSatisfy { $0 < $1 }
    }
}

/// A real status item.
@MainActor final class MenuBarStatusSlot: NSObject, MenuBarSlot {
    var touched: (MenuBarTouch) -> Void = { _ in }
    var holdDuration = 0.6
    var opensPanel = true { didSet { if opensPanel != oldValue { listen() } } }
    private let id: UUID
    private let item: NSStatusItem
    private var seen: NSKeyValueObservation?
    private var mover: NSObjectProtocol?
    private var holding: Timer?
    private var isPressed = false
    private var held = false
    private var isLeaving = false

    init(id: UUID) {
        self.id = id
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        item.autosaveName = MenuBarPositions.name(id)
        item.behavior = .removalAllowed
        // Dragged out once and turned on again, macOS would still keep it hidden.
        item.isVisible = true
        seen = item.observe(\.isVisible) { [weak self] item, _ in
            let gone = !item.isVisible
            DispatchQueue.main.async { MainActor.assumeIsolated { if let self, gone, !self.isLeaving { self.touched(.takenAway) } } }
        }
        if let window = item.button?.window {
            mover = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.touched(.moved) }
            }
        }
        listen()
    }

    var frame: CGRect? {
        guard let window = item.button?.window, window.frame.width > 1 else { return nil }
        return window.frame
    }

    private func listen() {
        guard let button = item.button else { return }
        button.target = self
        button.action = #selector(pressed)
        if #available(macOS 27, *) {
            item.expandedInterfaceDelegate = opensPanel ? self : nil
            // macOS tells of the click itself then. The right button still comes this way.
            button.sendAction(on: opensPanel ? [.rightMouseUp] : [.leftMouseDown, .leftMouseUp, .rightMouseUp])
        } else {
            button.sendAction(on: opensPanel ? [.leftMouseDown, .rightMouseUp] : [.leftMouseDown, .leftMouseUp, .rightMouseUp])
        }
    }

    @objc private func pressed() {
        guard let event = NSApp.currentEvent else { touched(opensPanel ? .open : .act); return }
        if event.type == .rightMouseUp || event.type == .leftMouseDown && event.modifierFlags.contains(.control) { touched(.menu); return }
        if opensPanel { touched(.open); return }
        switch event.type {
        case .leftMouseDown:
            if event.modifierFlags.contains(.option) { held = true; isPressed = true; touched(.open); return }
            isPressed = true; held = false
            holding?.invalidate()
            let timer = Timer(timeInterval: holdDuration, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.heldLong() } }
            // Also while the button follows the mouse.
            RunLoop.main.add(timer, forMode: .common)
            holding = timer
        case .leftMouseUp:
            holding?.invalidate(); holding = nil
            defer { isPressed = false; held = false }
            if !held { touched(.act) }
        // From the keyboard or VoiceOver.
        default: touched(.act)
        }
    }
    private func heldLong() {
        holding = nil
        guard isPressed else { return }
        held = true
        // Should macOS not have told of the release, it was a click.
        if NSEvent.pressedMouseButtons & 1 == 1 { touched(.hold) } else { isPressed = false; touched(.act) }
    }

    func draw(_ picture: MenuBarPicture, title: String, sentence: String, tip: String?) {
        guard let button = item.button else { return }
        button.image = picture.image()
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleNone
        let wanted = picture.width + Self.padding
        if abs(item.length - wanted) > 0.5 { item.length = wanted }
        if button.toolTip != tip { button.toolTip = tip }
        say(button, title, sentence)
    }
    /// Room around the picture inside the item.
    nonisolated static let padding: CGFloat = 8

    func say(_ button: NSStatusBarButton, _ title: String, _ sentence: String) {
        button.setAccessibilityLabel(title)
        button.setAccessibilityValue(sentence)
        let act = touched
        button.setAccessibilityCustomActions(opensPanel ? [] : [NSAccessibilityCustomAction(name: t("Open the panel", "باز کردن پنجره")) { MainActor.assumeIsolated { act(.open) }; return true }])
    }

    func panelClosed() { if #available(macOS 27, *) { item.expandedInterfaceSession?.cancel() } }

    func show(_ menu: NSMenu) {
        guard let button = item.button else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.isFlipped ? button.bounds.maxY + 6 : -6), in: button)
    }

    func remove() {
        isLeaving = true
        holding?.invalidate()
        seen?.invalidate(); seen = nil
        if let mover { NotificationCenter.default.removeObserver(mover) }
        // Taking an item out makes macOS forget its place, and it would come back somewhere else.
        let place = MenuBarPositions.read(id)
        NSStatusBar.system.removeStatusItem(item)
        if let place { MenuBarPositions.write(id, place) }
    }
}

@available(macOS 27, *)
extension MenuBarStatusSlot: @MainActor NSStatusItemExpandedInterfaceDelegate {
    func statusItem(_ statusItem: NSStatusItem, didBegin expandedInterfaceSession: NSStatusItemExpandedInterfaceSession) { touched(.open) }
    func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) { touched(.close) }
}
