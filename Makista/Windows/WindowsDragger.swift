import CoreGraphics
import Foundation

/// What a drag shows on screen.
enum WindowDragShow: Equatable, Sendable {
    case nothing
    case place(CGRect, WindowTarget, display: String)
    /// The user's own zones on a display, and the one under the pointer.
    case zones([Zone], chosen: UUID?, display: String)
    struct Zone: Equatable, Sendable { var id: UUID; var frame: CGRect }
}

/// Watches a window being dragged and sends it to the place it is let go at. It also moves and resizes windows held
/// anywhere. All of it happens on its own queue, always for the newest position of the pointer only.
final class WindowDragger: @unchecked Sendable {
    private enum Phase {
        case idle
        /// A press that has not turned out to be anything yet.
        case pressed(CGPoint)
        /// Something is being dragged; whether it is a window shows in whether one moves.
        case watching(DeskWindow, CGRect, CGPoint, looks: Int)
        case ignored
        case moving(DeskWindow, CGRect)
        /// The first frame is what movement is counted from, `original` the one to go back to one day.
        case grabbing(DeskWindow, CGRect, CGPoint, corner: (right: Bool, bottom: Bool)?, hasMoved: Bool, original: CGRect)
    }
    private struct News { var point: CGPoint; var flags: UInt64; var isGrab: Bool }

    private let desk: WindowDesk
    private let arranger: WindowArranger
    private let queue = DispatchQueue(label: "app.makista.window-drag", qos: .userInteractive)
    private let lock = NSLock()
    private var news: News?
    private var isQueued = false

    private var phase = Phase.idle
    private var settings = WindowsSettings()
    private var displays: [DeskDisplay] = []
    private var lastPoint = CGPoint.zero
    private var shown = WindowDragShow.nothing
    private var goal: (WindowTarget, String)?

    var rule: @Sendable (Int, Bool) -> Void = { _, _ in }
    /// Called on this object's queue.
    var show: @Sendable (WindowDragShow) -> Void = { _ in }
    var landed: @Sendable (WindowReport) -> Void = { _ in }
    /// Between letting go and placing, so that the app has finished with the drag itself.
    var pause = 0.05

    init(desk: WindowDesk, arranger: WindowArranger) { self.desk = desk; self.arranger = arranger }

    func update(_ settings: WindowsSettings, _ displays: [DeskDisplay]) { queue.async { self.settings = settings; self.displays = displays } }
    func wait() { queue.sync {} }

    /// Never waits, so it may be called from the tap's thread.
    func hear(_ signal: WindowTap.Signal) {
        switch signal {
        case .down(let p): queue.async { self.lastPoint = p; self.phase = .pressed(p) }
        case .dragged(let p, let flags): push(News(point: p, flags: flags, isGrab: false))
        case .grabMoved(let p, let flags): push(News(point: p, flags: flags, isGrab: true))
        case .keys(let flags): queue.async { self.keysChanged(flags) }
        case .up(let p, let flags): queue.async { self.ended(p, flags) }
        case .grabEnded(let p, let flags, let moved): queue.async { if moved { self.ended(p, flags) } else { self.reset() } }
        case .grab(let turn, let p, let resizing): queue.async { self.grab(turn, p, resizing) }
        case .lost: queue.async { self.reset() }
        }
    }

    /// Positions that come faster than windows can follow replace one another.
    private func push(_ new: News) {
        let isFirst = lock.withLock { () -> Bool in
            news = new
            defer { isQueued = true }
            return !isQueued
        }
        guard isFirst else { return }
        queue.async { [self] in
            let next = lock.withLock { () -> News? in
                isQueued = false
                defer { news = nil }
                return news
            }
            guard let next else { return }
            if next.isGrab { grabMoved(next.point, next.flags) } else { dragged(next.point, next.flags) }
        }
    }

    private func reset() { phase = .idle; goal = nil; present(.nothing) }
    private func present(_ new: WindowDragShow) { if new != shown { shown = new; show(new) } }

    // MARK: Windows dragged by their title bar

    private func dragged(_ p: CGPoint, _ flags: UInt64) {
        lastPoint = p
        switch phase {
        case .idle, .ignored, .grabbing: break
        case .pressed(let start):
            guard hypot(p.x - start.x, p.y - start.y) > 5 else { return }
            guard desk.isAllowed, let window = desk.window(at: p), !settings.ignores(window.bundleID, dragging: true), !desk.isFullScreen(window),
                  let frame = desk.frame(of: window) else { phase = .ignored; return }
            phase = .watching(window, frame, p, looks: 0)
        case .watching(let window, let first, let start, let looks):
            guard let now = desk.frame(of: window) else { phase = .ignored; return }
            if WindowGeometry.isResize(from: first, to: now) { phase = .ignored; return }
            if abs(now.minX - first.minX) > 2 || abs(now.minY - first.minY) > 2 {
                phase = .moving(window, first)
                giveSizeBack(window, first, now, p)
                if case .moving(_, let original) = phase { aim(p, flags, window, original) }
            } else if looks > 12, hypot(p.x - start.x, p.y - start.y) > 60 {
                // The window stays where it is: text is being selected, or a file moved.
                phase = .ignored
            } else { phase = .watching(window, first, start, looks: looks + 1) }
        case .moving(let window, let first): aim(p, flags, window, first)
        }
    }

    /// A placed window that is dragged off gets the size it had before.
    private func giveSizeBack(_ window: DeskWindow, _ first: CGRect, _ now: CGRect, _ p: CGPoint) {
        guard settings.restoresOnDragAway, let earlier = arranger.earlier(of: window, now: first) else { return }
        arranger.forget(window)
        let next = WindowGeometry.undocked(now, size: earlier.size, pointer: p)
        desk.setSize(next.size, of: window)
        if abs(next.minX - now.minX) > 1 { desk.setPosition(next.origin, of: window) }
        phase = .moving(window, earlier)
    }

    // MARK: Aiming

    private func keysChanged(_ flags: UInt64) {
        switch phase {
        case .moving(let window, let first): aim(lastPoint, flags, window, first)
        case .grabbing(let window, let first, let start, let corner, let hasMoved, let original):
            if corner == nil, hasMoved, settings.grab.snaps { aim(lastPoint, flags, window, original, now: grabbed(first, start, lastPoint, nil)) }
        default: break
        }
    }

    /// `original` is the frame to go back to one day. Where the window is `now` counts for orders that keep part of its size or place.
    private func aim(_ p: CGPoint, _ flags: UInt64, _ window: DeskWindow, _ original: CGRect, now: CGRect? = nil) {
        goal = nil
        let edges = settings.edges
        // Keys that hold the window itself can't mean anything else at the same time.
        var free = flags
        if case .grabbing = phase { free &= ~settings.grab.modifiers }
        guard edges.isOn, !edges.skipKey.isHeld(free), let display = displays.first(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(p) }) else { present(.nothing); return }
        if edges.zoneKey.isHeld(free), let area = arranger.area(on: display.id, for: window) {
            let zones = settings.zones.filter { $0.isOn(display.id) }.map { WindowDragShow.Zone(id: $0.id, frame: area.frame($0.unit)) }
            if !zones.isEmpty {
                // Where zones overlap, the smaller one is the one meant.
                let chosen = zones.filter { $0.frame.contains(p) }.min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
                goal = chosen.map { (.zone($0.id), display.id) }
                present(.zones(zones, chosen: chosen?.id, display: display.id))
                return
            }
        }
        guard edges.neededKey == .none || edges.neededKey.isHeld(free),
              let (at, spot) = WindowGeometry.spot(at: p, displays, depth: edges.depth, corner: edges.corner, betweenDisplays: edges.betweenDisplays) else { present(.nothing); return }
        let target = edges.target(spot, portrait: at.isPortrait)
        guard target != .none, let frame = now ?? desk.frame(of: window), let plan = arranger.preview(target, for: window, frame: frame, original: original, on: at.id) else { present(.nothing); return }
        goal = (target, at.id)
        // Some orders lead to another display than the one the pointer is on.
        present(.place(plan.frame, target, display: plan.area.id))
    }

    private func ended(_ p: CGPoint, _ flags: UInt64) {
        // The last movement may still be on its way.
        lock.withLock { news = nil }
        var held: (DeskWindow, CGRect)?
        switch phase {
        case .moving(let window, let first):
            aim(p, flags, window, first)
            held = (window, first)
        case .grabbing(let window, let first, let start, let corner, let hasMoved, let original):
            guard hasMoved else { break }
            let now = grabbed(first, start, p, corner)
            arranger.mover.follow(window, to: now, corner: corner)
            if corner == nil, settings.grab.snaps { aim(p, flags, window, original, now: now) }
            held = (window, original)
        default: break
        }
        let hit = goal
        reset()
        guard let hit, let held else { return }
        let landed = landed
        queue.asyncAfter(deadline: .now() + pause) { [arranger] in
            arranger.perform(hit.0, on: held.0, display: hit.1, original: held.1, then: landed)
        }
    }

    // MARK: Windows held anywhere

    private func grab(_ turn: Int, _ p: CGPoint, _ resizing: Bool) {
        reset()
        guard desk.isAllowed, let window = desk.window(at: p), !settings.ignores(window.bundleID, dragging: true), !desk.isFullScreen(window),
              let frame = desk.frame(of: window) else { rule(turn, false); return }
        rule(turn, true)
        lastPoint = p
        var corner: (right: Bool, bottom: Bool)?
        if resizing { corner = settings.grab.corner == .bottomRight ? (right: true, bottom: true) : (right: p.x >= frame.midX, bottom: p.y >= frame.midY) }
        phase = .grabbing(window, frame, p, corner: corner, hasMoved: false, original: frame)
    }

    private func grabMoved(_ p: CGPoint, _ flags: UInt64) {
        guard case .grabbing(let window, var first, let start, let corner, let hasMoved, var original) = phase else { return }
        lastPoint = p
        var changesSize = corner != nil
        if !hasMoved {
            if settings.grab.raises { desk.raise(window) }
            if corner == nil, settings.restoresOnDragAway, let earlier = arranger.earlier(of: window, now: first) {
                first = WindowGeometry.undocked(first, size: earlier.size, pointer: start)
                original = earlier
                changesSize = true
                arranger.forget(window)
            }
            phase = .grabbing(window, first, start, corner: corner, hasMoved: true, original: original)
        }
        // The size goes out by itself, as a newer position would otherwise replace it before it is set.
        if changesSize, corner == nil { desk.setSize(first.size, of: window) }
        let now = grabbed(first, start, p, corner)
        arranger.mover.follow(window, to: now, corner: corner)
        if corner == nil, settings.grab.snaps { aim(p, flags, window, original, now: now) }
    }
    private func grabbed(_ first: CGRect, _ start: CGPoint, _ p: CGPoint, _ corner: (right: Bool, bottom: Bool)?) -> CGRect {
        WindowGeometry.grabbed(first, by: CGSize(width: p.x - start.x, height: p.y - start.y), resizing: corner)
    }
}
