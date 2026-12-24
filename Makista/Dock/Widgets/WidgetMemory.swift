import AppKit
import MakistaKit
import Observation
import SwiftUI

/// One JSON file of the widgets' own, written shortly after a change and once more when Makista quits.
@MainActor final class WidgetFile<Value: Codable> {
    private let url: URL
    private var pending: Task<Void, Never>?
    private var latest: Value?

    init(_ name: String) {
        let folder = Store.folder.appending(path: "Widgets", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        url = folder.appending(path: name + ".json")
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.flush() }
        }
    }

    func load() -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let value = try? JSONDecoder().decode(Value.self, from: data) { return value }
        // Set aside, never overwritten.
        let name = url.deletingPathExtension().lastPathComponent + "-unreadable-\(Int(Date.now.timeIntervalSince1970)).json"
        try? FileManager.default.copyItem(at: url, to: url.deletingLastPathComponent().appending(path: name))
        return nil
    }

    func save(_ value: Value) {
        latest = value
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { self?.flush() }
        }
    }

    func flush() {
        pending?.cancel()
        guard let latest, let data = try? JSONEncoder().encode(latest) else { return }
        self.latest = nil
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path(percentEncoded: false))
    }
}

/// Small things the widgets remember between launches. What other parts of Makista also use is in `SharedStore`.
@MainActor @Observable final class WidgetMemory {
    static let shared = WidgetMemory()

    struct Saved: Codable, Equatable {
        /// By the id of the copy.
        var counters: [String: Double] = [:]
        /// `SunPlace.id` of the world clocks.
        var cities: [String] = []
        var emojis: [String] = []
        /// Units last chosen, by kind: from, then to.
        var units: [String: [String]] = [:]
        /// `ConvertKind` last used.
        var unitKind = ""
        /// Looked up in the dictionary, newest first.
        var words: [String] = []
        /// macOS already lets Makista switch the appearance.
        var canSwitchAppearance = false

        init() {}
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            counters = c.read(.counters, [:]); cities = c.read(.cities, []); emojis = c.read(.emojis, [])
            units = c.read(.units, [:]); unitKind = c.read(.unitKind, ""); words = c.read(.words, [])
            canSwitchAppearance = c.read(.canSwitchAppearance, false)
        }
    }
    var saved: Saved { didSet { if saved != oldValue { file.save(saved) } } }
    @ObservationIgnored private let file = WidgetFile<Saved>("widgets")

    private init() { saved = file.load() ?? Saved() }

    func lookedUp(_ word: String) {
        saved.words = Array(([word] + saved.words.filter { $0.caseInsensitiveCompare(word) != .orderedSame }).prefix(12))
    }

    func usedEmoji(_ emoji: String) {
        saved.emojis = Array(([emoji] + saved.emojis.filter { $0 != emoji }).prefix(24))
    }
}

/// The day a moment belongs to, as a key that sorts.
func dayKey(_ date: Date) -> String {
    let p = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
}

// MARK: Pomodoro

/// Focus and breaks in turn. The running part is one of the shared timers, so it rings once and lives through a restart.
@MainActor @Observable final class PomodoroClock {
    static let shared = PomodoroClock()

    enum Phase: String, Codable { case focus, short, long
        @MainActor var title: String {
            switch self {
            case .focus: t("Focus", "تمرکز")
            case .short: t("Short Break", "استراحت کوتاه")
            case .long: t("Long Break", "استراحت بلند")
            }
        }
        var symbol: String { switch self { case .focus: "target"; case .short: "cup.and.saucer.fill"; case .long: "figure.walk" } }
        var tint: Color { switch self { case .focus: .red; case .short: .green; case .long: .teal } }
    }
    /// Lengths in minutes.
    struct Plan: Codable, Equatable {
        var focus = 25.0, short = 5.0, long = 15.0, rounds = 4, startsNext = true
        func minutes(_ phase: Phase) -> Double { switch phase { case .focus: focus; case .short: short; case .long: long } }

        init(focus: Double = 25, short: Double = 5, long: Double = 15, rounds: Int = 4, startsNext: Bool = true) {
            self.focus = focus; self.short = short; self.long = long; self.rounds = rounds; self.startsNext = startsNext
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            focus = c.read(.focus, focus); short = c.read(.short, short); long = c.read(.long, long)
            rounds = c.read(.rounds, rounds); startsNext = c.read(.startsNext, startsNext)
        }
    }
    struct Saved: Codable, Equatable {
        var phase = Phase.focus
        /// Focus rounds since the last long break.
        var rounds = 0
        var timer: UUID?
        var plan = Plan()
        /// Finished focus rounds, by day.
        var days: [String: Int] = [:]

        init() {}
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            phase = c.read(.phase, .focus); rounds = c.read(.rounds, 0); timer = c.read(.timer, nil); plan = c.read(.plan, Plan()); days = c.read(.days, [:])
        }
    }

    private(set) var saved: Saved { didSet { if saved != oldValue { file.save(saved) } } }
    @ObservationIgnored private let file = WidgetFile<Saved>("pomodoro")

    var timer: RunningTimer? { saved.timer.flatMap { id in SharedStore.shared.timers.first { $0.id == id } } }
    var today: Int { saved.days[dayKey(.now)] ?? 0 }

    private init() {
        saved = file.load() ?? Saved()
        // One that ended long ago, while the Mac slept, doesn't start the next part behind the user's back.
        SharedStore.shared.onRing.append { [weak self] in if $0.id == self?.saved.timer { self?.finish(startsNext: ($0.end?.timeIntervalSinceNow ?? 0) > -60) } }
        // It may have ended while Makista was closed.
        if let timer, timer.hasRung { finish(startsNext: false) }
    }

    func toggle(_ plan: Plan) {
        guard let id = saved.timer, let i = SharedStore.shared.timers.firstIndex(where: { $0.id == id }) else { start(plan); return }
        if SharedStore.shared.timers[i].isPaused { SharedStore.shared.timers[i].resume() } else { SharedStore.shared.timers[i].pause() }
    }

    private func start(_ plan: Plan) {
        saved.plan = plan
        let timer = RunningTimer(label: saved.phase.title, duration: plan.minutes(saved.phase) * 60)
        saved.timer = timer.id
        SharedStore.shared.timers.append(timer)
    }

    /// Goes to the next part without counting this one.
    func skip(_ plan: Plan) {
        let wasRunning = timer != nil
        drop()
        advance()
        if wasRunning { start(plan) }
    }

    /// Back to the first focus round. The day's count stays.
    func reset() { drop(); saved.phase = .focus; saved.rounds = 0 }

    private func finish(startsNext: Bool = true) {
        if saved.phase == .focus {
            saved.days[dayKey(.now), default: 0] += 1
            if saved.days.count > 60, let oldest = saved.days.keys.min() { saved.days[oldest] = nil }
        }
        drop()
        advance()
        if startsNext, saved.plan.startsNext { start(saved.plan) }
    }

    private func advance() {
        switch saved.phase {
        case .focus: saved.rounds += 1; saved.phase = saved.rounds >= max(1, saved.plan.rounds) ? .long : .short
        case .short: saved.phase = .focus
        case .long: saved.phase = .focus; saved.rounds = 0
        }
    }

    private func drop() {
        if let id = saved.timer { SharedStore.shared.timers.removeAll { $0.id == id } }
        saved.timer = nil
    }
}

// MARK: Time in apps

/// Makista's own count of how long each app was in front. Off until the user turns it on, kept on this Mac,
/// and driven by macOS's notices, so it costs nothing between two of them.
@MainActor @Observable final class FrontAppTime {
    static let shared = FrontAppTime()

    struct Saved: Codable, Equatable {
        var isOn = false
        var keepsDays = 30
        /// Seconds by day and bundle identifier.
        var days: [String: [String: Double]] = [:]

        init() {}
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            isOn = c.read(.isOn, false); keepsDays = c.read(.keepsDays, 30); days = c.read(.days, [:])
        }
    }
    private(set) var saved: Saved { didSet { if saved != oldValue { file.save(saved) } } }
    /// The app being counted now, and since when.
    private(set) var current: (app: String, since: Date)?
    @ObservationIgnored private let file = WidgetFile<Saved>("app-time")
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    @ObservationIgnored private var hidden: Set<String> = []

    private init() {
        saved = file.load() ?? Saved()
        if saved.isOn { begin() }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { FrontAppTime.shared.settle(); FrontAppTime.shared.file.flush() }
        }
    }

    var isOn: Bool {
        get { saved.isOn }
        set {
            guard newValue != saved.isOn else { return }
            if !newValue { settle(); current = nil; stop() }
            saved.isOn = newValue
            if newValue { begin() }
        }
    }
    var keepsDays: Int { get { saved.keepsDays } set { saved.keepsDays = newValue; trim() } }
    func forgetAll() { saved.days = [:]; if let app = current?.app { current = (app, .now) } }

    /// Seconds by app on a day, with what is still running.
    func day(_ date: Date, now: Date) -> [String: Double] {
        let key = dayKey(date)
        var all = saved.days[key] ?? [:]
        if let current { for (day, seconds) in Self.split(from: current.since, to: now) where day == key { all[current.app, default: 0] += seconds } }
        return all
    }

    private func begin() {
        let workspace = NSWorkspace.shared.notificationCenter
        func listen(_ center: NotificationCenter, _ name: Notification.Name, _ act: @escaping @MainActor (FrontAppTime) -> Void) {
            observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { act(FrontAppTime.shared) } }))
        }
        listen(workspace, NSWorkspace.didActivateApplicationNotification) { $0.follow() }
        var pauses = [
            (NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification, workspace, "sleep"),
            (NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification, workspace, "display"),
            (NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification, workspace, "user"),
        ]
        #if !APPSTORE
        pauses.append((Notification.Name("com.apple.screenIsLocked"), Notification.Name("com.apple.screenIsUnlocked"), DistributedNotificationCenter.default() as NotificationCenter, "lock"))
        #endif
        for (off, on, center, reason) in pauses {
            listen(center, off) { $0.hidden.insert(reason); $0.follow() }
            listen(center, on) { $0.hidden.remove(reason); $0.follow() }
        }
        follow()
    }

    private func stop() { observers.forEach { $0.0.removeObserver($0.1) }; observers = []; hidden = [] }

    private func follow() {
        settle()
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        current = hidden.isEmpty && front != "com.apple.loginwindow" ? front.map { ($0, .now) } : nil
    }

    /// Moves the running stretch into the saved days.
    private func settle() {
        guard let (app, since) = current else { return }
        let now = Date.now
        for (day, seconds) in Self.split(from: since, to: now) { saved.days[day, default: [:]][app, default: 0] += seconds }
        current = (app, now)
        trim()
    }

    private func trim() {
        let oldest = dayKey(.now.addingTimeInterval(-Double(max(1, saved.keepsDays) - 1) * 86_400))
        if saved.days.keys.contains(where: { $0 < oldest }) { saved.days = saved.days.filter { $0.key >= oldest } }
    }

    /// Cuts a stretch at each midnight.
    static func split(from start: Date, to end: Date) -> [(day: String, seconds: Double)] {
        var parts: [(String, Double)] = [], from = start
        while from < end, parts.count < 400 {
            let next = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: from)) ?? end
            parts.append((dayKey(from), min(next, end).timeIntervalSince(from)))
            from = next
        }
        return parts
    }

    private static var names: [String: String] = [:]
    static func name(_ bundle: String) -> String {
        if let known = names[bundle] { return known }
        let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle).map { FileManager.default.displayName(atPath: $0.path(percentEncoded: false)) } ?? bundle
        names[bundle] = name.hasSuffix(".app") ? String(name.dropLast(4)) : name
        return names[bundle] ?? bundle
    }
    static func icon(_ bundle: String) -> NSImage? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle).map { NSWorkspace.shared.icon(forFile: $0.path(percentEncoded: false)) }
    }
}
