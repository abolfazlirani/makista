import AppKit
import Observation
import SwiftUI

/// Something that reads the Mac only while a view is watching it.
@MainActor protocol SystemReader: AnyObject {
    var watch: SystemWatch { get }
}

extension SystemReader {
    /// Every `begin()` needs one `end()`. Views should use `.watching(_:)`, which pairs them.
    func begin() { watch.begin() }
    func end() { watch.end() }
}

extension View {
    /// Keeps these readers running while the view is on screen.
    func watching(_ readers: any SystemReader...) -> some View {
        task {
            for reader in readers { reader.begin() }
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(86_400)) }
            for reader in readers { reader.end() }
        }
    }
}

/// Counts watchers, and runs `start` for the first and `stop` after the last.
@MainActor final class SystemWatch {
    private(set) var watchers = 0
    private(set) var isRunning = false
    private let pausesWithScreen: Bool
    private let start: () -> Void
    private let stop: () -> Void

    /// `pausesWithScreen` is for readers with a timer: they rest while nobody can see the screen.
    init(pausesWithScreen: Bool, start: @escaping () -> Void, stop: @escaping () -> Void) {
        self.pausesWithScreen = pausesWithScreen
        self.start = start
        self.stop = stop
        if pausesWithScreen { SystemPause.shared.add(self) }
    }

    func begin() { watchers += 1; update() }
    func end() { watchers = max(0, watchers - 1); update() }

    fileprivate func update() {
        let wanted = watchers > 0 && !(pausesWithScreen && SystemPause.shared.isPaused)
        guard wanted != isRunning else { return }
        isRunning = wanted
        if wanted { start() } else { stop() }
    }
}

/// Reads on a background thread at an interval, and hands over each reading with the one before it.
@MainActor final class SystemLoop<Reading: Sendable> {
    private var task: Task<Void, Never>?
    private let interval: () -> Double
    private let needsTwo: Bool
    private let read: @Sendable () -> Reading
    private let publish: (_ previous: Reading?, _ current: Reading) -> Void

    /// `needsTwo` is for rates: the second reading then follows quickly, so a figure appears at once.
    init(every interval: @escaping () -> Double, needsTwo: Bool = false, read: @escaping @Sendable () -> Reading,
         publish: @escaping (_ previous: Reading?, _ current: Reading) -> Void) {
        self.interval = interval
        self.needsTwo = needsTwo
        self.read = read
        self.publish = publish
    }

    func start() {
        task?.cancel()
        task = Task { [interval, needsTwo, read, publish] in
            // Kept here, so the first figure after a pause is never a difference over the whole pause.
            var previous: Reading?
            while !Task.isCancelled {
                let current = await SystemWork.run(read)
                guard !Task.isCancelled else { return }
                publish(previous, current)
                let wait = previous == nil && needsTwo ? 0.6 : max(0.25, interval())
                previous = current
                try? await Task.sleep(for: .seconds(wait), tolerance: .seconds(wait * 0.1))
            }
        }
    }

    func stop() { task?.cancel(); task = nil }
}

/// Work that may take a while, kept off the main thread and out of Swift's own small thread pool.
enum SystemWork {
    static func run<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .utility).async { done.resume(returning: work()) }
        }
    }
}

/// True while the Mac sleeps, the display is off, the screen is locked or another user is active.
@MainActor final class SystemPause {
    static let shared = SystemPause()
    private enum Reason { case sleep, display, lock, otherUser }
    private var reasons: Set<Reason> = []
    private var watches: [() -> SystemWatch?] = []
    var isPaused: Bool { !reasons.isEmpty }

    fileprivate func add(_ watch: SystemWatch) {
        // Some come and go, such as those of the menu bar's items.
        watches.removeAll { $0() == nil }
        watches.append { [weak watch] in watch }
    }

    private init() {
        let workspace = NSWorkspace.shared.notificationCenter
        listen(workspace, NSWorkspace.willSleepNotification) { $0.insert(.sleep) }
        listen(workspace, NSWorkspace.didWakeNotification) { $0.remove(.sleep) }
        listen(workspace, NSWorkspace.screensDidSleepNotification) { $0.insert(.display) }
        listen(workspace, NSWorkspace.screensDidWakeNotification) { $0.remove(.display); $0.remove(.sleep) }
        listen(workspace, NSWorkspace.sessionDidResignActiveNotification) { $0.insert(.otherUser) }
        listen(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { $0.remove(.otherUser) }
        #if !APPSTORE
        // Apple does not document these two, so nothing else depends on them.
        listen(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked")) { $0.insert(.lock) }
        listen(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsUnlocked")) { $0.remove(.lock) }
        #endif
    }

    private func listen(_ center: NotificationCenter, _ name: Notification.Name, _ change: @escaping (inout Set<Reason>) -> Void) {
        center.addObserver(forName: name, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let pause = SystemPause.shared
                change(&pause.reasons)
                for watch in pause.watches { watch()?.update() }
            }
        }
    }
}
