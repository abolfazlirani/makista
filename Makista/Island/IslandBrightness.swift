import AppKit

/// Told by macOS when the built-in display's brightness changes. Apple offers no public call for it.
@MainActor final class IslandBrightnessListener {
    static let shared = IslandBrightnessListener()
    private typealias Register = @convention(c) (CGDirectDisplayID, UnsafeRawPointer?, CFNotificationCallback) -> Int32
    private typealias Unregister = @convention(c) (CGDirectDisplayID, UnsafeRawPointer?) -> Int32
    private static let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private var changed: ((Double) -> Void)?
    private var display: CGDirectDisplayID?
    private var isWaiting = false
    private var screens: NSObjectProtocol?
    /// The last levels, to tell a key press from the slow drift of the light sensor.
    private var base: (level: Double, time: Date)?

    func start(_ changed: @escaping (Double) -> Void) {
        self.changed = changed
        // With the lid closed there is no built-in display; it comes when the lid opens.
        if screens == nil {
            screens = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { let me = IslandBrightnessListener.shared; me.follow(me.builtIn) }
            }
        }
        base = DisplayBrightness.level.map { ($0, .now) }
        follow(builtIn)
    }
    private var builtIn: CGDirectDisplayID? { NSScreen.screens.compactMap(\.islandID).first { CGDisplayIsBuiltin($0) != 0 } }
    /// Listens to this display, or to none.
    func follow(_ screen: CGDirectDisplayID?) {
        if display != screen { leave() }
        guard display == nil, let screen, let symbol = dlsym(Self.library, "DisplayServicesRegisterForBrightnessChangeNotifications") else { return }
        let result = unsafeBitCast(symbol, to: Register.self)(screen, UnsafeRawPointer(bitPattern: UInt(screen)), islandBrightnessChanged)
        guard result == 0 else { return }
        display = screen
        base = DisplayBrightness.level.map { ($0, .now) }
    }
    func stop() {
        changed = nil
        if let screens { NotificationCenter.default.removeObserver(screens) }
        screens = nil
        leave()
    }
    private func leave() {
        guard let screen = display, let symbol = dlsym(Self.library, "DisplayServicesUnregisterForBrightnessChangeNotifications") else { return }
        _ = unsafeBitCast(symbol, to: Unregister.self)(screen, UnsafeRawPointer(bitPattern: UInt(screen)))
        display = nil
    }
    var isListening: Bool { display != nil }

    /// Many come for one key press, so they are gathered.
    fileprivate func look() {
        guard changed != nil, !isWaiting else { return }
        isWaiting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { MainActor.assumeIsolated { self.isWaiting = false; self.take(DisplayBrightness.level, at: .now) } }
    }
    private func take(_ level: Double?, at now: Date) {
        guard let level else { return }
        guard let base, now.timeIntervalSince(base.time) < 0.7 else {
            // First notice after a rest: remember it and see how fast it goes on.
            let before = base?.level ?? level
            base = (level, now)
            if abs(before - level) >= 0.04 { changed?(level) }
            return
        }
        if abs(level - base.level) >= 0.03 { self.base = (level, now); changed?(level) }
    }
}
private func islandBrightnessChanged(_: CFNotificationCenter?, _: UnsafeMutableRawPointer?, _: CFNotificationName?, _: UnsafeRawPointer?, _: CFDictionary?) {
    DispatchQueue.main.async { IslandBrightnessListener.shared.look() }
}
