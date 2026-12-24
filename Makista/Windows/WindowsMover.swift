import CoreGraphics
import Foundation

/// Carries windows to their places. Each window has a queue of its own, so a slow app holds up only itself,
/// and a newer order for the same window ends the older one.
final class WindowMover: @unchecked Sendable {
    let desk: WindowDesk
    private let lock = NSLock()
    private struct Track { let queue: DispatchQueue; var turn = 0, waiting = 0; var held: CGRect?; var isHeldQueued = false }
    private var tracks: [UInt32: Track] = [:]
    private let group = DispatchGroup()

    init(desk: WindowDesk) { self.desk = desk }

    func isMoving(_ id: UInt32) -> Bool { lock.withLock { (tracks[id]?.waiting ?? 0) > 0 } }
    /// Until everything has arrived. For tests.
    func wait() { group.wait() }
    /// Before quitting: windows that are nearly there may arrive, but nothing waits for an app that hangs.
    func finish() { _ = group.wait(timeout: .now() + 0.8) }

    private func enter(_ id: UInt32, newTurn: Bool) -> (DispatchQueue, Int) {
        lock.withLock {
            var track = tracks[id] ?? Track(queue: DispatchQueue(label: "app.makista.window.\(id)", qos: .userInteractive))
            if newTurn { track.turn += 1; track.held = nil }
            track.waiting += 1
            tracks[id] = track
            return (track.queue, track.turn)
        }
    }
    private func leave(_ id: UInt32) {
        lock.withLock {
            tracks[id]?.waiting -= 1
            if tracks[id]?.waiting == 0 { tracks[id] = nil }
        }
    }
    private func isCurrent(_ id: UInt32, _ turn: Int) -> Bool { lock.withLock { tracks[id]?.turn == turn } }

    /// `duration` 0 jumps. `done` gets the frame the window really took, or nil when a newer order came first.
    func move(_ window: DeskWindow, to target: CGRect, in room: CGRect, duration: Double, done: @escaping @Sendable (CGRect?) -> Void) {
        let (queue, turn) = enter(window.id, newTurn: true)
        group.enter()
        queue.async { [self] in
            defer { leave(window.id); group.leave() }
            guard isCurrent(window.id, turn), let start = desk.frame(of: window) else { done(nil); return }
            desk.begin(window)
            defer { desk.end(window) }
            if duration > 0, !WindowGeometry.near(start, target, 1), !glide(window, from: start, to: target, duration, turn) { done(nil); return }
            guard isCurrent(window.id, turn) else { done(nil); return }
            done(settle(window, target, room))
        }
    }

    /// False when a newer order came first.
    private func glide(_ window: DeskWindow, from a: CGRect, to b: CGRect, _ duration: Double, _ turn: Int) -> Bool {
        let began = ProcessInfo.processInfo.systemUptime
        var last = a, interval = 1.0 / 60, slow = 0, quick = 0
        while isCurrent(window.id, turn) {
            let now = ProcessInfo.processInfo.systemUptime, t = (now - began) / duration
            guard t < 1 else { return true }
            let next = WindowGeometry.between(a, b, WindowGeometry.glide(t))
            if next.size != last.size { desk.setSize(next.size, of: window) }
            if next.origin != last.origin { desk.setPosition(next.origin, of: window) }
            last = next
            let took = ProcessInfo.processInfo.systemUptime - now
            // An app this slow would only stutter. It goes straight to the end.
            if took > 0.12 { return true }
            if took > interval * 0.9 { slow += 1; quick = 0 } else if took < interval * 0.3 { quick += 1; slow = 0 }
            if slow >= 3 { interval = min(interval * 2, 1.0 / 15); slow = 0 }
            if quick >= 8 { interval = max(interval / 2, 1.0 / 60); quick = 0 }
            if took < interval { Thread.sleep(forTimeInterval: interval - took) }
        }
        return false
    }

    /// Size, place, size: macOS holds a size back that doesn't fit where the window still is. Then a look at what came of it.
    private func settle(_ window: DeskWindow, _ target: CGRect, _ room: CGRect) -> CGRect? {
        desk.setSize(target.size, of: window)
        desk.setPosition(target.origin, of: window)
        desk.setSize(target.size, of: window)
        guard var got = desk.frame(of: window) else { return nil }
        if WindowGeometry.near(got, target, 1) { return got }
        // Some apps have a least size or grow in whole lines.
        let wanted = WindowGeometry.settled(got.size, wanted: target, in: room)
        if !WindowGeometry.near(got, wanted, 1) {
            desk.setPosition(wanted.origin, of: window)
            got = desk.frame(of: window) ?? wanted
        }
        return got
    }

    // MARK: Held by the pointer

    /// Follows the pointer: only the newest frame counts, however slowly the app keeps up.
    /// With a corner the window changes its size there, and the opposite corner stays where it is.
    func follow(_ window: DeskWindow, to frame: CGRect, corner: (right: Bool, bottom: Bool)?) {
        let isNew = lock.withLock { () -> Bool in
            guard var track = tracks[window.id] else { return true }
            track.held = frame
            defer { track.isHeldQueued = true; tracks[window.id] = track }
            return !track.isHeldQueued
        }
        guard isNew else { return }
        let (queue, _) = enter(window.id, newTurn: false)
        lock.withLock { tracks[window.id]?.held = frame; tracks[window.id]?.isHeldQueued = true }
        group.enter()
        queue.async { [self] in
            defer { leave(window.id); group.leave() }
            while let next = lock.withLock({ () -> CGRect? in
                defer { tracks[window.id]?.held = nil }
                if tracks[window.id]?.held == nil { tracks[window.id]?.isHeldQueued = false }
                return tracks[window.id]?.held
            }) {
                var origin = next.origin
                if let corner {
                    desk.setSize(next.size, of: window)
                    // An app with a least size, or one that grows in whole lines, takes another size than it was given.
                    if !(corner.right && corner.bottom), let got = desk.frame(of: window)?.size {
                        if !corner.right { origin.x = next.maxX - got.width }
                        if !corner.bottom { origin.y = next.maxY - got.height }
                    }
                }
                desk.setPosition(origin, of: window)
            }
        }
    }
}
