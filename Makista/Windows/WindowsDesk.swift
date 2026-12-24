import AppKit
import ApplicationServices

/// A window of any app. Tests make up their own, without an element.
struct DeskWindow: Hashable, Identifiable, @unchecked Sendable {
    let id: UInt32
    var pid: pid_t = 0
    var bundleID: String?
    var app = ""
    var element: AXUIElement?
    static func == (a: DeskWindow, b: DeskWindow) -> Bool { a.id == b.id && a.pid == b.pid }
    func hash(into hasher: inout Hasher) { hasher.combine(id); hasher.combine(pid) }
}

/// The windows on the Mac, behind a protocol so that tests never reach real ones.
/// Every call may wait for another app, so none is made on the main thread or on an event tap's.
protocol WindowDesk: AnyObject, Sendable {
    var isAllowed: Bool { get }
    /// The window that has the keyboard. One of Makista's own counts too, so that it can be said that it stays put.
    func front() -> DeskWindow?
    func window(at point: CGPoint) -> DeskWindow?
    /// Ordinary windows on screen, front to back. With a bundle identifier, those of that app only.
    func windows(of bundleID: String?) -> [DeskWindow]
    func isRunning(_ bundleID: String) -> Bool
    func title(of window: DeskWindow) -> String
    func frame(of window: DeskWindow) -> CGRect?
    func isFullScreen(_ window: DeskWindow) -> Bool
    func setPosition(_ point: CGPoint, of window: DeskWindow)
    func setSize(_ size: CGSize, of window: DeskWindow)
    func raise(_ window: DeskWindow)
    /// Around a series of changes to a window. Each `begin` has its `end`.
    func begin(_ window: DeskWindow)
    func end(_ window: DeskWindow)
    func movePointer(to point: CGPoint)
}

/// The real windows, through the accessibility interface.
final class MacWindowDesk: WindowDesk, @unchecked Sendable {
    /// An app that hangs must not hold the others up for longer than this.
    private static let patience: Float = 0.5
    private typealias GetID = @convention(c) (AXUIElement, UnsafeMutablePointer<UInt32>) -> AXError
    private static let getID = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow").map { unsafeBitCast($0, to: GetID.self) }

    private let lock = NSLock()
    /// Apps whose special mode is off while their windows move, with how many moves are under way.
    private var quieted: [pid_t: (count: Int, wasOn: Bool)] = [:]

    var isAllowed: Bool { AXIsProcessTrusted() }

    // MARK: Reading

    private func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var out: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &out) == .success ? out : nil
    }
    private func element(_ from: AXUIElement, _ name: String) -> AXUIElement? {
        guard let v = value(from, name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement) // checked just above
    }
    private func application(_ pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, Self.patience)
        return app
    }

    private func made(_ element: AXUIElement, _ app: NSRunningApplication?, pid: pid_t) -> DeskWindow {
        AXUIElementSetMessagingTimeout(element, Self.patience)
        var id: UInt32 = 0
        if Self.getID?(element, &id) != .success || id == 0 { id = UInt32(truncatingIfNeeded: CFHash(element)) | 0x8000_0000 }
        return DeskWindow(id: id, pid: pid, bundleID: app?.bundleIdentifier, app: app?.localizedName ?? "", element: element)
    }

    // For Makista's own windows this interface answers, and changes them, on the thread that asks, and AppKit ends the
    // app when that isn't the main one. So nothing here ever gets hold of one.

    /// Windows and dialogs. Menus and palettes are neither.
    private func isMovable(_ window: AXUIElement) -> Bool {
        guard value(window, kAXRoleAttribute) as? String == kAXWindowRole else { return false }
        let kind = value(window, kAXSubroleAttribute) as? String
        return kind == nil || kind == kAXStandardWindowSubrole || kind == kAXDialogSubrole
    }

    func front() -> DeskWindow? {
        guard isAllowed, let running = NSWorkspace.shared.frontmostApplication else { return nil }
        // Without an element there is nothing to read or to change.
        if running.processIdentifier == getpid() { return DeskWindow(id: 0, pid: getpid(), bundleID: running.bundleIdentifier, app: running.localizedName ?? "") }
        let app = application(running.processIdentifier)
        var found = element(app, kAXFocusedWindowAttribute)
        // A sheet belongs to the window under it.
        if let sheet = found, value(sheet, kAXRoleAttribute) as? String == kAXSheetRole { found = element(sheet, kAXParentAttribute) }
        guard let window = [found, element(app, kAXMainWindowAttribute)].compactMap({ $0 }).first(where: isMovable) else { return nil }
        return made(window, running, pid: running.processIdentifier)
    }

    func window(at point: CGPoint) -> DeskWindow? {
        guard isAllowed else { return nil }
        let asked: AXUIElement
        switch Self.owner(at: point, Self.onScreen(), me: getpid(), taker: { Self.taker(at: point) }) {
        case .mine: return nil
        case .app(let pid): asked = application(pid)
        case .anyone: asked = AXUIElementCreateSystemWide()
        }
        AXUIElementSetMessagingTimeout(asked, Self.patience)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(asked, Float(point.x), Float(point.y), &hit) == .success, let hit else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(hit, &pid) == .success, pid != getpid() else { return nil }
        AXUIElementSetMessagingTimeout(hit, Self.patience)
        var window = value(hit, kAXRoleAttribute) as? String == kAXWindowRole ? hit : element(hit, kAXWindowAttribute)
        if let sheet = window, value(sheet, kAXRoleAttribute) as? String == kAXSheetRole { window = element(sheet, kAXParentAttribute) }
        guard let window, isMovable(window) else { return nil }
        guard AXUIElementGetPid(window, &pid) == .success, pid != getpid() else { return nil }
        return made(window, NSRunningApplication(processIdentifier: pid), pid: pid)
    }

    enum Owner: Equatable { case mine, app(pid_t), anyone }
    /// Whom to ask about a point. With a window of Makista's anywhere there, only the app whose window takes the click is asked, and never everyone.
    static func owner(at p: CGPoint, _ list: [[String: Any]], me: pid_t, taker: () -> Int) -> Owner {
        func pid(_ w: [String: Any]) -> pid_t? { (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value }
        let isNearMine = list.contains { w in
            guard pid(w) == me, let bounds = w[kCGWindowBounds as String] as? NSDictionary else { return false }
            return CGRect(dictionaryRepresentation: bounds)?.contains(p) == true
        }
        guard isNearMine else { return .anyone }
        let number = taker()
        guard let app = list.first(where: { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue == number }).flatMap(pid), app != me else { return .mine }
        return .app(app)
    }
    /// The window that gets a click here. Frames don't tell: the empty part of Makista's Dock and the corners of any window let clicks through.
    /// Only AppKit knows, so this waits for the main thread, which never waits for a drag.
    private static func taker(at p: CGPoint) -> Int {
        let there = CGPoint(x: p.x, y: CGDisplayBounds(CGMainDisplayID()).height - p.y)
        return DispatchQueue.main.sync { MainActor.assumeIsolated { NSWindow.windowNumber(at: there, belowWindowWithWindowNumber: 0) } }
    }
    /// Front to back. Numbers, owners and places only: a window's name is not asked for here.
    private static func onScreen() -> [[String: Any]] {
        CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    }

    func windows(of bundleID: String?) -> [DeskWindow] {
        guard isAllowed else { return [] }
        let apps = NSWorkspace.shared.runningApplications.filter { $0.processIdentifier != getpid() && $0.activationPolicy == .regular && !$0.isTerminated && !$0.isHidden && (bundleID == nil || $0.bundleIdentifier == bundleID) }
        var found: [DeskWindow] = []
        for app in apps {
            for window in value(application(app.processIdentifier), kAXWindowsAttribute) as? [AXUIElement] ?? [] {
                AXUIElementSetMessagingTimeout(window, Self.patience)
                guard value(window, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole, value(window, kAXMinimizedAttribute) as? Bool != true else { continue }
                let w = made(window, app, pid: app.processIdentifier)
                if !isFullScreen(w) { found.append(w) }
            }
        }
        var order: [UInt32: Int] = [:]
        for (i, w) in Self.onScreen().enumerated() { if let n = (w[kCGWindowNumber as String] as? NSNumber)?.uint32Value { order[n] = i } }
        return found.enumerated().sorted { (order[$0.element.id] ?? 100_000 + $0.offset) < (order[$1.element.id] ?? 100_000 + $1.offset) }.map(\.element)
    }

    func isRunning(_ bundleID: String) -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }
    func title(of window: DeskWindow) -> String { window.element.flatMap { value($0, kAXTitleAttribute) as? String } ?? "" }
    func isFullScreen(_ window: DeskWindow) -> Bool { window.element.flatMap { value($0, "AXFullScreen") as? Bool } ?? false }

    func frame(of window: DeskWindow) -> CGRect? {
        guard let element = window.element, let p = value(element, kAXPositionAttribute), let s = value(element, kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil } // checked just above
        return CGRect(origin: origin, size: size)
    }

    // MARK: Changing

    func setPosition(_ point: CGPoint, of window: DeskWindow) {
        var p = point
        if let element = window.element, let v = AXValueCreate(.cgPoint, &p) { AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, v) }
    }
    func setSize(_ size: CGSize, of window: DeskWindow) {
        var s = size
        if let element = window.element, let v = AXValueCreate(.cgSize, &s) { AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, v) }
    }
    func raise(_ window: DeskWindow) {
        guard let element = window.element else { return }
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(application(window.pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }

    /// Assistive tools can put an app in a mode in which it animates its own windows, and they then end up in the wrong place.
    /// It is off only while a window moves, so VoiceOver and the like get it back at once.
    private static let special = "AXEnhancedUserInterface"
    func begin(_ window: DeskWindow) {
        lock.lock(); defer { lock.unlock() }
        if let now = quieted[window.pid] { quieted[window.pid] = (now.count + 1, now.wasOn); return }
        let app = application(window.pid), wasOn = value(app, Self.special) as? Bool ?? false
        if wasOn { AXUIElementSetAttributeValue(app, Self.special as CFString, kCFBooleanFalse) }
        quieted[window.pid] = (1, wasOn)
    }
    func end(_ window: DeskWindow) {
        lock.lock(); defer { lock.unlock() }
        guard let now = quieted[window.pid] else { return }
        if now.count > 1 { quieted[window.pid] = (now.count - 1, now.wasOn); return }
        quieted[window.pid] = nil
        if now.wasOn { AXUIElementSetAttributeValue(application(window.pid), Self.special as CFString, kCFBooleanTrue) }
    }

    func movePointer(to point: CGPoint) { CGWarpMouseCursorPosition(point) }
}
