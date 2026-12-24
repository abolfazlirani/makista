import ApplicationServices
import Foundation
import os
import PadKit

/// Watches the hold key and keeps the pointer and clicks still while the pad is in use.
/// It runs on its own thread, so a busy window never slows the pointer.
final class EventTap: @unchecked Sendable {
    /// Marks events Makista sends itself.
    static let ownEvent: Int64 = 0x4D414B49

    struct State {
        var wanted: UInt64 = 0
        /// One of the wanted keys is enough.
        var anyKey = false
        var held = false
        var frozen = false
        var anchor = CGPoint.zero
        var blockClicks = false
        var blockClicksUntil: TimeInterval = 0
        var swallowedDown = false
        /// When the pad last heard from the fingers.
        var lastFrame: TimeInterval = 0
    }
    /// With no word from the fingers for this long, the pointer is free again whatever the rest of the app is doing.
    private static let longestSilence = 1.5

    let state = OSAllocatedUnfairLock(initialState: State())
    @MainActor var onHold: ((Bool) -> Void)?
    /// A key was typed while the hold key is down: it is being used as an ordinary modifier.
    @MainActor var onTyping: (() -> Void)?
    /// A press went to the Mac, so the touch that made it does too.
    @MainActor var onClickPassed: (() -> Void)?

    private var tap: CFMachPort?
    private var loop: CFRunLoop?
    var isRunning: Bool { tap != nil }

    /// False when macOS refuses the tap.
    func start() -> Bool {
        guard tap == nil else { return true }
        let types: [CGEventType] = [.flagsChanged, .keyDown, .mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged,
                                    .rightMouseDown, .rightMouseUp, .rightMouseDragged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
                                           callback: { _, type, event, me in
            Unmanaged<EventTap>.fromOpaque(me!).takeUnretainedValue().handle(type, event)
        }, userInfo: me) else { return false }
        tap = port
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [self] in
            loop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(loop, CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "Makista trackpad"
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
        tap = nil
        loop = nil
        release()
        state.withLock { $0.held = false; $0.swallowedDown = false }
    }

    func freeze() {
        let place = CGEvent(source: nil)?.location ?? .zero
        let isNew = state.withLock { s in
            if s.frozen { return false }
            s.frozen = true; s.anchor = place; s.lastFrame = ProcessInfo.processInfo.systemUptime
            return true
        }
        if isNew { CGAssociateMouseAndMouseCursorPosition(0) }
    }

    /// Gives the pointer back. Safe to call at any time.
    func release() {
        state.withLock { $0.frozen = false; $0.blockClicks = false }
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            state.withLock { $0.held = false; $0.swallowedDown = false; $0.blockClicksUntil = 0 }
            release()
            // Without the permission a filtering tap would only get in the way of every click.
            if AXIsProcessTrusted(), let tap { CGEvent.tapEnable(tap: tap, enable: true) } else {
                DispatchQueue.main.async { MainActor.assumeIsolated { Permission.shared.refresh() } }
            }
            tell { $0.onHold?(false) }
            return pass
        }
        if event.getIntegerValueField(.eventSourceUserData) == Self.ownEvent { return pass }
        let now = ProcessInfo.processInfo.systemUptime
        if state.withLock({ ($0.frozen || $0.blockClicks) && now - $0.lastFrame > Self.longestSilence }) { release() }

        switch type {
        case .flagsChanged:
            let down = event.flags.rawValue & HoldKey.allMasks, uptime = now
            let change = state.withLock { s -> Bool? in
                let now = down != 0 && (down == s.wanted || s.anyKey && down & ~s.wanted == 0)
                guard now != s.held else { return nil }
                s.held = now
                if !now, s.blockClicks { s.blockClicksUntil = uptime + 0.35 }
                return now
            }
            if change == false { release() } // here rather than on the main thread, which may be busy
            if let change { tell { $0.onHold?(change) } }
            return pass
        case .keyDown:
            if state.withLock({ $0.held }) { tell { $0.onTyping?() } }
            return pass
        case .mouseMoved:
            return keepStill(event) ? nil : pass
        case .leftMouseDown, .rightMouseDown:
            let (swallow, held) = state.withLock { s in
                s.swallowedDown = s.blockClicks || now < s.blockClicksUntil
                return (s.swallowedDown, s.held)
            }
            if !swallow, held { tell { $0.onClickPassed?() } }
            return swallow ? nil : pass
        case .leftMouseUp, .rightMouseUp:
            let swallow = state.withLock { s in defer { s.swallowedDown = false }; return s.swallowedDown }
            return swallow ? nil : pass
        case .leftMouseDragged, .rightMouseDragged:
            if state.withLock({ $0.swallowedDown }) { _ = keepStill(event); return nil }
            return pass
        default:
            return pass
        }
    }

    /// Drops a move while the pointer is held, and puts the pointer back if macOS moved it anyway.
    private func keepStill(_ event: CGEvent) -> Bool {
        let s = state.withLock { $0 }
        guard s.frozen else { return false }
        if hypot(event.location.x - s.anchor.x, event.location.y - s.anchor.y) > 0.5 { CGWarpMouseCursorPosition(s.anchor) }
        return true
    }

    private func tell(_ body: @escaping @MainActor (EventTap) -> Void) {
        DispatchQueue.main.async { MainActor.assumeIsolated { body(self) } }
    }
}
