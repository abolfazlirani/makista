import CoreGraphics
import Foundation

/// How an order ended. What the user can do something about is said on screen.
enum WindowReport: Error, Equatable, Sendable {
    case done
    case notAllowed, noWindow, fullScreen, ignoredApp, ownWindow
    case onlyOneDisplay, noDisplayThere, nothingToRestore, gone
    case companionNotChosen, companionClosed
    /// With the apps that aren't open, and those that are but have no window to be seen.
    case layout(placed: Int, closed: [String], unseen: [String])
}

/// What Makista knows about a window it has placed.
struct WindowMemory: Equatable, Sendable {
    /// The frame from before the first place.
    var original: CGRect
    /// The frame the window really took.
    var last: CGRect
    var target: WindowTarget
    /// How many times the same order has come.
    var step = 0
    var unit: CGRect?
    var display: String
}

struct WindowPlan: Equatable, Sendable {
    var frame: CGRect
    var area: WindowArea
    var target: WindowTarget
    var step = 0
    var unit: CGRect?
    var isRestore = false
}

/// Decides where a window goes. Sums only.
enum WindowPlanner {
    /// With `display` set, as after a drag, the window goes there and a repeat means nothing.
    static func plan(_ target: WindowTarget, frame: CGRect, memory: WindowMemory?, areas: [WindowArea], settings s: WindowsSettings, display: String? = nil) -> Result<WindowPlan, WindowReport> {
        guard let home = display.flatMap({ id in areas.first { $0.id == id } }) ?? WindowGeometry.home(frame, areas) else { return .failure(.noWindow) }
        let isInPlace = memory.map { WindowGeometry.near($0.last, frame) } ?? false
        let repeated = display == nil && isInPlace && memory?.target == target ? memory : nil
        func made(_ unit: CGRect, _ area: WindowArea? = nil, _ goal: WindowTarget? = nil, step: Int = 0) -> Result<WindowPlan, WindowReport> {
            let area = area ?? home
            return .success(WindowPlan(frame: area.frame(unit), area: area, target: goal ?? target, step: step, unit: unit))
        }
        func free(_ frame: CGRect, _ area: WindowArea? = nil) -> Result<WindowPlan, WindowReport> { .success(WindowPlan(frame: frame, area: area ?? home, target: target)) }

        let place: WindowPlace
        switch target {
        case .none: return .failure(.gone)
        case .zone(let id):
            guard let zone = s.zone(id) else { return .failure(.gone) }
            if zone.isOn(home.id) { return made(zone.unit) }
            // Dragged to a display the zone doesn't belong to, a window stays free. A shortcut finds the nearest one it does belong to.
            guard display == nil else { return .failure(.gone) }
            guard let there = WindowGeometry.home(frame, areas.filter { zone.isOn($0.id) }) else { return .failure(.noDisplayThere) }
            return made(zone.unit, there)
        case .place(let p): place = p
        }

        let room = home.inner
        switch place {
        case .restore:
            guard let memory else { return .failure(.nothingToRestore) }
            let area = WindowGeometry.home(memory.original, areas) ?? home
            return .success(WindowPlan(frame: WindowGeometry.fit(memory.original, in: area.full), area: area, target: target, isRestore: true))
        case .maximize:
            if let repeated, s.maximizeAgainRestores {
                return .success(WindowPlan(frame: WindowGeometry.fit(repeated.original, in: home.full), area: home, target: target, isRestore: true))
            }
            if s.gaps.whenMaximized { return made(CGRect(x: 0, y: 0, width: 1, height: 1)) }
            return .success(WindowPlan(frame: home.full, area: home, target: target, unit: CGRect(x: 0, y: 0, width: 1, height: 1)))
        case .almostMaximize:
            return free(WindowGeometry.centered(CGSize(width: (room.width * s.sizes.almostWidth).rounded(), height: (room.height * s.sizes.almostHeight).rounded()), in: room))
        case .maximizeHeight: return free(WindowGeometry.fit(CGRect(x: frame.minX, y: room.minY, width: frame.width, height: room.height), in: room))
        case .maximizeWidth: return free(WindowGeometry.fit(CGRect(x: room.minX, y: frame.minY, width: room.width, height: frame.height), in: room))
        case .larger, .smaller: return free(WindowGeometry.stepped(WindowGeometry.fit(frame, in: room), by: place == .larger ? s.sizes.step : -s.sizes.step, in: room, least: s.sizes.least))
        case .center: return free(WindowGeometry.centered(frame.size, in: room))
        case .moveLeft, .moveRight, .moveUp, .moveDown:
            let there = toSide(frame, place, room)
            guard WindowGeometry.near(there, frame), s.repeats == .displays || s.repeats == .both, let (side, arrival) = place.onward,
                  let next = WindowGeometry.neighbor(of: home, side, areas) else { return free(there) }
            return free(toSide(rehomed(frame, from: home, to: next), arrival, next.inner), next)
        case .nextDisplay, .previousDisplay:
            guard areas.count > 1 else { return .failure(.onlyOneDisplay) }
            let all = WindowGeometry.ordered(areas), i = all.firstIndex { $0.id == home.id } ?? 0
            let next = all[(i + (place == .nextDisplay ? 1 : all.count - 1)) % all.count]
            // A window in a place keeps its place. Its target stays too, so the next press goes on from there.
            if isInPlace, let memory, let unit = memory.unit, s.crossing == .share { return made(unit, next, memory.target, step: memory.step) }
            if s.crossing == .size { return free(rehomed(frame, from: home, to: next), next) }
            return free(WindowGeometry.expand(WindowGeometry.share(WindowGeometry.fit(frame, in: home.full), of: home.full), in: next.full), next)
        default:
            break
        }

        guard let unit = place.unit(portrait: home.isPortrait) else { return .failure(.gone) }
        guard let repeated else { return made(unit) }
        let step = repeated.step + 1
        if let row = place.row {
            guard s.walksRow, let i = row.firstIndex(of: place), let next = row[(i + step) % row.count].unit(portrait: home.isPortrait) else { return made(unit) }
            return made(next, step: step)
        }
        let sizes: [Double] = s.repeats == .sizes || s.repeats == .both ? [0.5] + s.shares.map(\.value) : [0.5]
        if step < sizes.count, let next = place.shared(sizes[step], s.cornerAxis, portrait: home.isPortrait) { return made(next, step: step) }
        if s.repeats == .displays || s.repeats == .both, let (side, arrival) = place.onward, let next = WindowGeometry.neighbor(of: home, side, areas),
           let landing = arrival.unit(portrait: next.isPortrait) { return made(landing, next, .place(arrival)) }
        // All sizes seen: round again.
        return made(unit)
    }

    static func toSide(_ r: CGRect, _ place: WindowPlace, _ room: CGRect) -> CGRect {
        var r = WindowGeometry.fit(r, in: room)
        switch place {
        case .moveLeft: r.origin.x = room.minX
        case .moveRight: r.origin.x = room.maxX - r.width
        case .moveUp: r.origin.y = room.minY
        case .moveDown: r.origin.y = room.maxY - r.height
        default: break
        }
        return r
    }

    /// The same size at the corresponding spot of another display.
    static func rehomed(_ r: CGRect, from a: WindowArea, to b: WindowArea) -> CGRect {
        let share = WindowGeometry.share(CGRect(x: r.midX, y: r.midY, width: 0, height: 0), of: a.full)
        let size = CGSize(width: min(r.width, b.full.width), height: min(r.height, b.full.height))
        return WindowGeometry.fit(CGRect(x: (b.full.minX + share.minX * b.full.width - size.width / 2).rounded(), y: (b.full.minY + share.minY * b.full.height - size.height / 2).rounded(),
                                         width: size.width, height: size.height), in: b.full)
    }

    /// What to remember once a plan is under way. A window that still has the size Makista gave it keeps its earlier size on record.
    /// `original` is where a drag began. It counts for windows without a record, and for those that have their own size anyway and were only moved.
    static func remember(_ plan: WindowPlan, frame: CGRect, before memory: WindowMemory?, areas: [WindowArea], original: CGRect? = nil) -> WindowMemory? {
        if plan.isRestore { return nil }
        let kept = memory.flatMap { WindowGeometry.sameSize($0.last, frame) && (original == nil || !WindowGeometry.sameSize($0.original, frame)) ? $0.original : nil }
        var first = kept ?? original ?? frame
        // After a change of display, restoring brings back the size, not the display.
        if let from = WindowGeometry.home(first, areas), from.id != plan.area.id { first = rehomed(first, from: from, to: plan.area) }
        return WindowMemory(original: first, last: plan.frame, target: plan.target, step: plan.step, unit: plan.unit, display: plan.area.id)
    }

    // MARK: Rooms

    /// The room on each display, and the strip the companion app has on the one it lives on.
    static func areas(_ displays: [DeskDisplay], reserved: [String: WindowInsets], gaps: WindowGaps, companion: WindowCompanion, on companionDisplay: String?) -> (areas: [WindowArea], strip: CGRect?) {
        var strip: CGRect?
        let areas = displays.map { display -> WindowArea in
            let plain = gaps.mainDisplayOnly && !display.isMain
            var full = (reserved[display.id] ?? WindowInsets()).inset(display.visible)
            let gap = plain ? 0 : gaps.between
            var inner = plain ? full : gaps.margins.inset(full)
            if companion.isActive, display.id == companionDisplay {
                let width = min(companion.width, (inner.width * 0.6).rounded())
                let taken = companion.side == .left ? CGRect(x: inner.minX, y: inner.minY, width: width, height: inner.height) : CGRect(x: inner.maxX - width, y: inner.minY, width: width, height: inner.height)
                strip = taken
                func cut(_ r: CGRect) -> CGRect {
                    companion.side == .left ? CGRect(x: taken.maxX + gap, y: r.minY, width: max(1, r.maxX - taken.maxX - gap), height: r.height)
                        : CGRect(x: r.minX, y: r.minY, width: max(1, taken.minX - gap - r.minX), height: r.height)
                }
                full = cut(full); inner = cut(inner)
            }
            return WindowArea(display: display, full: full, inner: inner, gap: gap)
        }
        return (areas, strip)
    }

    /// Which window sits in which seat. The same title first, then the order from front to back. Each window has one seat.
    static func match(_ seats: [WindowSeat], _ windows: [(bundleID: String?, title: String)], byTitle: Bool) -> [Int: Int] {
        var out: [Int: Int] = [:], free = Set(windows.indices)
        if byTitle {
            for (s, seat) in seats.enumerated() where !seat.title.isEmpty {
                if let w = windows.indices.first(where: { free.contains($0) && windows[$0].bundleID == seat.bundleID && windows[$0].title == seat.title }) { out[s] = w; free.remove(w) }
            }
        }
        for (s, seat) in seats.enumerated() where out[s] == nil {
            if let w = windows.indices.first(where: { free.contains($0) && windows[$0].bundleID == seat.bundleID }) { out[s] = w; free.remove(w) }
        }
        return out
    }
}
