import ApplicationServices
import Foundation
import os

/// Decides, click by click, what goes to the apps and what Makista keeps for moving a window from anywhere.
/// A click that turns out not to be Makista's is handed on whole.
struct WindowGrabGate {
    enum Button { case left, right }
    enum Verdict { case pending, ours, notOurs }
    enum Step: Equatable {
        case pass, swallow
        /// The press that was kept back goes out first, then this event.
        case replay
    }
    /// How far the pointer may go before a press is a drag.
    static let slack = 4.0

    private(set) var held: Button?
    private(set) var turn = 0
    private var verdict = Verdict.pending
    private var moved = false
    private var start = CGPoint.zero

    var isDragging: Bool { held != nil && moved }

    mutating func down(_ button: Button, at p: CGPoint, wanted: Bool) -> Step {
        // A press while another button is held belongs to no one's gesture.
        // The same button can't go down twice, so the release of the earlier press never came: that one is over.
        if held == button { reset() }
        guard held == nil, wanted else { return .pass }
        held = button; verdict = .pending; moved = false; start = p; turn += 1
        return .swallow
    }
    mutating func dragged(_ button: Button, to p: CGPoint) -> Step {
        guard held == button else { return .pass }
        if !moved, hypot(p.x - start.x, p.y - start.y) < Self.slack { return .swallow }
        moved = true
        if verdict == .notOurs { held = nil; return .replay }
        return .swallow
    }
    mutating func up(_ button: Button) -> Step {
        guard held == button else { return .pass }
        held = nil
        return !moved || verdict == .notOurs ? .replay : .swallow
    }
    mutating func rule(_ turn: Int, ours: Bool) { if turn == self.turn { verdict = ours ? .ours : .notOurs } }
    mutating func reset() { held = nil; moved = false; verdict = .pending }
}

/// Hears of clicks, drags and the keys held with them. Typing is never asked for.
///
/// It has its own thread and does nothing there but decide and pass word on, so no app and no busy window can slow the
/// pointer. While only the edges are in use it listens without being able to hold anything back. It joins at the end of
/// the line: what the trackpad's own tap keeps never reaches it.
final class WindowTap: @unchecked Sendable {
    enum Signal: Sendable {
        case down(CGPoint), dragged(CGPoint, UInt64), up(CGPoint, UInt64), keys(UInt64)
        case grab(turn: Int, CGPoint, resizing: Bool), grabMoved(CGPoint, UInt64), grabEnded(CGPoint, UInt64, moved: Bool)
        /// macOS stopped the tap in the middle of something.
        case lost
    }
    struct Options: Equatable, Sendable {
        var edges = false
        var grab: WindowGrab?
        var isNeeded: Bool { edges || grab != nil }
    }
    private struct State { var options = Options(); var gate = WindowGrabGate(); var pressed: CGEvent?; var isDown = false }

    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    /// Called on the tap's thread, so it must return at once.
    var onSignal: @Sendable (Signal) -> Void = { _ in }
    var onLost: @Sendable () -> Void = {}
    /// Hands a press that was kept back to the apps after all.
    var giveBack: (CGEvent, CGEventTapProxy) -> Void = { $0.tapPostEvent($1) }

    private var tap: CFMachPort?
    private var loop: CFRunLoop?
    private var canHoldBack = false
    var isRunning: Bool { tap != nil }

    /// False when macOS refuses the tap.
    func start(_ options: Options) -> Bool {
        state.withLockUnchecked { $0.options = options }
        guard options.isNeeded else { stop(); return true }
        let holds = options.grab != nil
        if tap != nil, holds == canHoldBack { return true }
        stop()
        state.withLockUnchecked { $0.options = options }
        var types: [CGEventType] = [.flagsChanged, .leftMouseDown, .leftMouseUp, .leftMouseDragged]
        if holds { types += [.rightMouseDown, .rightMouseUp, .rightMouseDragged] }
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: holds ? .defaultTap : .listenOnly, eventsOfInterest: mask,
                                           callback: { proxy, type, event, me in
            guard let me else { return Unmanaged.passUnretained(event) }
            return Unmanaged<WindowTap>.fromOpaque(me).takeUnretainedValue().handle(proxy, type, event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        tap = port
        canHoldBack = holds
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [self] in
            loop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(loop, CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "Makista windows"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return true
    }

    func stop() {
        guard let port = tap else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        CFMachPortInvalidate(port)
        if let loop { CFRunLoopStop(loop) }
        tap = nil; loop = nil
        letGo()
    }

    /// Whether the window under a press may be moved. Says nothing about any later press.
    func rule(_ turn: Int, ours: Bool) { state.withLockUnchecked { $0.gate.rule(turn, ours: ours) } }

    /// Also for when the screen locks or another user takes over: the release goes there and never comes here.
    func letGo() {
        let wasBusy = state.withLockUnchecked { s in
            defer { s.gate.reset(); s.pressed = nil; s.isDown = false }
            return s.isDown || s.gate.held != nil
        }
        if wasBusy { onSignal(.lost) }
    }

    private func handle(_ proxy: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            letGo()
            // Without the permission a filtering tap would only get in the way of every click.
            if AXIsProcessTrusted(), let tap { CGEvent.tapEnable(tap: tap, enable: true) } else { onLost() }
            return pass
        }
        if event.getIntegerValueField(.eventSourceUserData) == EventTap.ownEvent { return pass }
        let place = event.location, flags = event.flags.rawValue
        switch type {
        case .flagsChanged:
            if state.withLockUnchecked({ $0.isDown || $0.gate.isDragging }) { onSignal(.keys(flags)) }
        case .leftMouseDown, .rightMouseDown:
            let button: WindowGrabGate.Button = type == .leftMouseDown ? .left : .right
            let (step, turn, resizing, wasLost) = state.withLockUnchecked { s -> (WindowGrabGate.Step, Int, Bool, Bool) in
                let (wanted, resizing) = Self.isGrab(button, flags, s.options), wasLost = s.gate.held == button
                if wasLost { s.pressed = nil }
                let step = s.gate.down(button, at: place, wanted: wanted && canHoldBack)
                if step == .swallow { s.pressed = event.copy() } else if button == .left { s.isDown = s.options.edges }
                return (step, s.gate.turn, resizing, wasLost)
            }
            if wasLost { onSignal(.lost) }
            if step == .swallow { onSignal(.grab(turn: turn, place, resizing: resizing)); return nil }
            if button == .left, state.withLockUnchecked({ $0.isDown }) { onSignal(.down(place)) }
        case .leftMouseDragged, .rightMouseDragged:
            let button: WindowGrabGate.Button = type == .leftMouseDragged ? .left : .right
            let (step, pressed, dragging) = state.withLockUnchecked { s -> (WindowGrabGate.Step, CGEvent?, Bool) in
                let step = s.gate.dragged(button, to: place)
                defer { if step == .replay { s.pressed = nil } }
                return (step, step == .replay ? s.pressed : nil, s.gate.isDragging)
            }
            if step == .swallow { if dragging { onSignal(.grabMoved(place, flags)) }; return nil }
            if let pressed { giveBack(pressed, proxy) }
            if button == .left, step == .pass, state.withLockUnchecked({ $0.isDown }) { onSignal(.dragged(place, flags)) }
        case .leftMouseUp, .rightMouseUp:
            let button: WindowGrabGate.Button = type == .leftMouseUp ? .left : .right
            let (step, pressed, wasDown, moved) = state.withLockUnchecked { s -> (WindowGrabGate.Step, CGEvent?, Bool, Bool) in
                let moved = s.gate.isDragging, step = s.gate.up(button), wasDown = s.isDown
                if button == .left, step == .pass { s.isDown = false }
                defer { if step != .pass { s.pressed = nil } }
                return (step, step == .replay ? s.pressed : nil, wasDown, moved)
            }
            if step != .pass { onSignal(.grabEnded(place, flags, moved: moved && step == .swallow)) }
            if step == .swallow { return nil }
            if let pressed { giveBack(pressed, proxy) }
            if button == .left, step == .pass, wasDown { onSignal(.up(place, flags)) }
        default: break
        }
        return pass
    }

    #if DEBUG
    /// Runs an event through the tap's own code without a tap. True when the apps would get it.
    func pretend(_ options: Options, _ type: CGEventType, _ p: CGPoint, _ flags: UInt64, button: CGMouseButton = .left) -> Bool {
        state.withLockUnchecked { $0.options = options }
        canHoldBack = options.grab != nil
        guard let nowhere = OpaquePointer(bitPattern: 1), let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: button) else { return true }
        event.flags = CGEventFlags(rawValue: flags)
        return handle(nowhere, type, event) != nil
    }
    #endif

    /// Whether a press with these keys is meant for the window as a whole, and whether it resizes.
    static func isGrab(_ button: WindowGrabGate.Button, _ flags: UInt64, _ options: Options) -> (Bool, resizing: Bool) {
        guard let grab = options.grab else { return (false, false) }
        // macOS marks some keys and mice with bits of their own; only the five modifier keys count.
        let keys = flags & WindowGrab.allKeys
        switch button {
        case .left:
            if keys == grab.modifiers { return (true, false) }
            return (grab.resize == .withShift && grab.modifiers & KeyShift == 0 && keys == grab.modifiers | KeyShift, true)
        case .right: return (grab.resize == .rightButton && keys == grab.modifiers, true)
        }
    }
    private static let KeyShift: UInt64 = CGEventFlags.maskShift.rawValue
}
