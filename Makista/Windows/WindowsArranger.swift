import CoreGraphics
import Foundation

/// Carries out orders on windows, one after another and away from the main thread.
final class WindowArranger: @unchecked Sendable {
    /// What an order needs to know about the rest of the Mac, handed over by the main thread.
    struct Context: Equatable, Sendable {
        var settings = WindowsSettings()
        var displays: [DeskDisplay] = []
        /// Room kept for Makista's Dock and Stage Manager, by display.
        var reserved: [String: WindowInsets] = [:]
        var reducesMotion = false
        var glide: Double { settings.motion.glides && !(settings.motion.followsReduceMotion && reducesMotion) ? settings.motion.duration : 0 }
    }
    typealias Answer = @Sendable (WindowReport) -> Void

    let desk: WindowDesk
    let mover: WindowMover
    private let queue = DispatchQueue(label: "app.makista.windows", qos: .userInitiated)
    private var context = Context()
    private var memory: [UInt32: WindowMemory] = [:]
    private var recent: [UInt32] = []

    init(desk: WindowDesk) { self.desk = desk; mover = WindowMover(desk: desk) }

    func update(_ new: Context) { queue.async { self.context = new } }
    func forgetAll() { queue.async { self.memory = [:]; self.recent = [] } }
    /// Waits for every order and every window. For tests.
    func wait() { for _ in 0..<3 { queue.sync {}; mover.wait() }; queue.sync {} }

    // MARK: What others ask

    /// Where a window was before Makista placed it, if it still sits where it was placed.
    func earlier(of window: DeskWindow, now frame: CGRect) -> CGRect? {
        queue.sync {
            guard let m = memory[window.id], WindowGeometry.sameSize(m.last, frame), abs(m.last.minX - frame.minX) < 80, abs(m.last.minY - frame.minY) < 80,
                  !WindowGeometry.sameSize(m.original, frame) else { return nil }
            return m.original
        }
    }
    /// A window that was dragged off is a free one again.
    func forget(_ window: DeskWindow) { queue.async { self.memory[window.id] = nil } }

    /// Where a window that is being dragged would land if it were let go now. It takes what `perform` would take.
    func preview(_ target: WindowTarget, for window: DeskWindow, frame: CGRect, original: CGRect, on display: String) -> WindowPlan? {
        queue.sync { try? WindowPlanner.plan(target, frame: frame, memory: known(window, original), areas: rooms(for: window).areas, settings: context.settings, display: display).get() }
    }
    /// What is on record of a window. For one that has none, or was given its size back on the way, that is where the drag began.
    private func known(_ window: DeskWindow, _ original: CGRect?) -> WindowMemory? {
        memory[window.id] ?? original.map { WindowMemory(original: $0, last: .null, target: .none, display: "") }
    }
    /// The room on a display, for the user's own zones and the grid.
    func area(on display: String, for window: DeskWindow?) -> WindowArea? { queue.sync { rooms(for: window).areas.first { $0.id == display } } }

    /// The window in front and the display it is on, for the grid.
    func front(_ then: @escaping @Sendable (Result<(DeskWindow, String), WindowReport>) -> Void) {
        queue.async { [self] in
            switch usableFront() {
            case .failure(let why): then(.failure(why))
            case .success(let (window, frame)):
                guard let home = WindowGeometry.home(frame, rooms(for: window).areas) else { then(.failure(.noWindow)); return }
                then(.success((window, home.id)))
            }
        }
    }

    // MARK: Orders

    /// To the window in front.
    func perform(_ target: WindowTarget, then: @escaping Answer = { _ in }) {
        queue.async { [self] in
            switch usableFront() {
            case .failure(let why): then(why)
            case .success(let (window, frame)): place(target, window, frame, then: then)
            }
        }
    }
    /// To a window that was dragged or picked in the grid.
    func perform(_ target: WindowTarget, on window: DeskWindow, display: String, original: CGRect? = nil, then: @escaping Answer = { _ in }) {
        queue.async { [self] in
            guard let frame = desk.frame(of: window) else { then(.noWindow); return }
            place(target, window, frame, display: display, original: original, then: then)
        }
    }
    /// A part of a display that has no name, from the grid.
    func perform(unit: CGRect, on window: DeskWindow, display: String, then: @escaping Answer = { _ in }) {
        queue.async { [self] in
            let areas = rooms(for: window).areas
            guard let frame = desk.frame(of: window), let area = areas.first(where: { $0.id == display }) else { then(.noWindow); return }
            carryOut(WindowPlan(frame: area.frame(unit), area: area, target: .none, unit: unit), window, frame, areas, then: then)
        }
    }

    private func usableFront() -> Result<(DeskWindow, CGRect), WindowReport> {
        guard desk.isAllowed else { return .failure(.notAllowed) }
        guard let window = desk.front() else { return .failure(.noWindow) }
        if window.pid == getpid() { return .failure(.ownWindow) }
        if context.settings.ignores(window.bundleID, dragging: false) { return .failure(.ignoredApp) }
        if desk.isFullScreen(window) { return .failure(.fullScreen) }
        guard let frame = desk.frame(of: window) else { return .failure(.noWindow) }
        return .success((window, frame))
    }

    private func place(_ target: WindowTarget, _ window: DeskWindow, _ seen: CGRect, display: String? = nil, original: CGRect? = nil, then: @escaping Answer) {
        // While a window is on its way, what counts is where it is going.
        let frame = mover.isMoving(window.id) ? memory[window.id]?.last ?? seen : seen
        let areas = rooms(for: window).areas
        switch WindowPlanner.plan(target, frame: frame, memory: known(window, original), areas: areas, settings: context.settings, display: display) {
        case .failure(let why): then(why)
        case .success(let plan): carryOut(plan, window, frame, areas, original: original, then: then)
        }
    }

    private func carryOut(_ plan: WindowPlan, _ window: DeskWindow, _ frame: CGRect, _ areas: [WindowArea], original: CGRect? = nil, pointer: Bool = true, then: @escaping Answer) {
        note(window.id, WindowPlanner.remember(plan, frame: frame, before: memory[window.id], areas: areas, original: original))
        if pointer, context.settings.pointerFollows, WindowGeometry.home(frame, areas)?.id != plan.area.id { desk.movePointer(to: CGPoint(x: plan.frame.midX, y: plan.frame.midY)) }
        let expected = memory[window.id]?.last
        mover.move(window, to: plan.frame, in: plan.area.full, duration: context.glide) { [weak self] got in
            guard let self else { return }
            queue.async {
                // What the window really took is what a later look is compared with.
                if let got, let expected, self.memory[window.id]?.last == expected { self.memory[window.id]?.last = got }
                then(.done)
            }
        }
    }

    private func note(_ id: UInt32, _ new: WindowMemory?) {
        memory[id] = new
        recent.removeAll { $0 == id }
        if new != nil { recent.append(id) }
        // Windows that are long gone don't pile up.
        while recent.count > 200 { memory[recent.removeFirst()] = nil }
    }

    // MARK: Rooms

    private func rooms(for window: DeskWindow?) -> (areas: [WindowArea], strip: CGRect?) {
        let s = context.settings
        // The companion itself may go anywhere.
        let mine = window?.bundleID == s.companion.bundleID && window != nil
        return WindowPlanner.areas(context.displays, reserved: context.reserved, gaps: s.gaps, companion: s.companion, on: s.companion.isActive && !mine ? companionHome()?.1.id : nil)
    }
    private func companionHome() -> (DeskWindow, DeskDisplay, CGRect)? {
        let plain = context.displays.map { WindowArea(display: $0, full: $0.visible, inner: $0.visible, gap: 0) }
        guard let window = desk.windows(of: context.settings.companion.bundleID).first, let frame = desk.frame(of: window), let home = WindowGeometry.home(frame, plain) else { return nil }
        return (window, home.display, frame)
    }

    // MARK: The companion app

    /// Gives the companion its strip and the other windows on its display the rest.
    func fitCompanion(then: @escaping Answer = { _ in }) {
        queue.async { [self] in
            guard desk.isAllowed else { then(.notAllowed); return }
            guard !context.settings.companion.bundleID.isEmpty else { then(.companionNotChosen); return }
            guard context.settings.companion.isOn, let (companion, display, frame) = companionHome() else { then(.companionClosed); return }
            let s = context.settings
            let (areas, strip) = WindowPlanner.areas(context.displays, reserved: context.reserved, gaps: s.gaps, companion: s.companion, on: display.id)
            guard let strip, let area = areas.first(where: { $0.id == display.id }) else { then(.companionClosed); return }
            let whole = WindowArea(display: display, full: strip, inner: strip, gap: 0)
            let others = desk.windows(of: nil).filter { $0.bundleID != s.companion.bundleID && !s.ignores($0.bundleID, dragging: false) }
            if !desk.isFullScreen(companion), !WindowGeometry.near(frame, strip) { carryOut(WindowPlan(frame: strip, area: whole, target: .none), companion, frame, areas, pointer: false) { _ in } }
            for window in others { refit(window, area, areas) }
            then(.done)
        }
    }
    /// The strip is free again: the companion gets its size back and placed windows spread out.
    func releaseCompanion(_ bundleID: String) {
        queue.async { [self] in
            guard desk.isAllowed else { return }
            let areas = rooms(for: nil).areas
            for window in desk.windows(of: nil) {
                guard let frame = desk.frame(of: window), let home = WindowGeometry.home(frame, areas) else { continue }
                if window.bundleID == bundleID {
                    if let m = memory[window.id], m.target == .none, m.unit == nil, WindowGeometry.near(m.last, frame) { place(.place(.restore), window, frame) { _ in } }
                } else if !context.settings.ignores(window.bundleID, dragging: false) { refit(window, home, areas) }
            }
        }
    }
    private func refit(_ window: DeskWindow, _ area: WindowArea, _ areas: [WindowArea]) {
        guard let frame = desk.frame(of: window), WindowGeometry.home(frame, areas)?.id == area.id else { return }
        if let m = memory[window.id], WindowGeometry.near(m.last, frame), let unit = m.unit {
            let goal = area.frame(unit)
            guard !WindowGeometry.near(goal, frame) else { return }
            carryOut(WindowPlan(frame: goal, area: area, target: m.target, step: m.step, unit: unit), window, frame, areas, original: m.original, pointer: false) { _ in }
        } else if frame.minX < area.full.minX - 3 && frame.maxX > area.full.minX || frame.maxX > area.full.maxX + 3 && frame.minX < area.full.maxX {
            carryOut(WindowPlan(frame: WindowGeometry.fit(frame, in: area.inner), area: area, target: .none), window, frame, areas, pointer: false) { _ in }
        }
    }

    // MARK: Layouts

    /// Every ordinary window with its place, on one display or on all of them.
    func capture(display: String?, then: @escaping @Sendable (Result<[WindowSeat], WindowReport>) -> Void) {
        queue.async { [self] in
            guard desk.isAllowed else { then(.failure(.notAllowed)); return }
            let areas = plainRooms()
            let seats = desk.windows(of: nil).compactMap { window -> WindowSeat? in
                guard let id = window.bundleID, !context.settings.ignores(id, dragging: false), let frame = desk.frame(of: window), let home = WindowGeometry.home(frame, areas), display == nil || home.id == display else { return nil }
                var seat = WindowSeat(bundleID: id, app: window.app, title: desk.title(of: window), display: home.id, displayName: home.display.name)
                seat.unit = WindowGeometry.share(frame, of: home.full)
                return seat
            }
            then(seats.isEmpty ? .failure(.noWindow) : .success(seats))
        }
    }

    func apply(_ layout: WindowLayout, then: @escaping Answer = { _ in }) {
        queue.async { [self] in
            guard desk.isAllowed else { then(.notAllowed); return }
            // Apps may have become exceptions since the layout was saved.
            let seats = layout.seats.filter { !context.settings.ignores($0.bundleID, dragging: false) }
            guard !seats.isEmpty || layout.seats.isEmpty else { then(.ignoredApp); return }
            let areas = plainRooms(), wanted = Set(seats.map(\.bundleID))
            let windows = wanted.sorted().flatMap { desk.windows(of: $0) }
            let match = WindowPlanner.match(seats, windows.map { ($0.bundleID, layout.matchesTitles ? desk.title(of: $0) : "") }, byTitle: layout.matchesTitles)
            var placed = 0
            for (s, seat) in seats.enumerated() {
                guard let w = match[s], let frame = desk.frame(of: windows[w]), let area = areas.first(where: { $0.id == seat.display }) ?? areas.first(where: \.display.isMain) ?? areas.first else { continue }
                let goal = WindowGeometry.expand(seat.unit, in: area.full)
                placed += 1
                carryOut(WindowPlan(frame: goal, area: area, target: .none), windows[w], frame, areas, pointer: false) { _ in }
            }
            var closed: [String] = [], unseen: [String] = []
            for seat in seats where !windows.contains(where: { $0.bundleID == seat.bundleID }) && !closed.contains(seat.app) && !unseen.contains(seat.app) {
                if desk.isRunning(seat.bundleID) { unseen.append(seat.app) } else { closed.append(seat.app) }
            }
            then(.layout(placed: placed, closed: closed, unseen: unseen))
        }
    }
    private func plainRooms() -> [WindowArea] {
        WindowPlanner.areas(context.displays, reserved: context.reserved, gaps: WindowGaps(), companion: WindowCompanion(), on: nil).areas
    }
}
