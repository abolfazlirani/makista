import AppKit
import MakistaKit
import PadKit
import Observation
import ServiceManagement
import SwiftUI

/// The two settings of the Mac's Dock that Makista may touch, behind a protocol so tests never reach the real ones.
protocol DockPreferences: AnyObject, Sendable {
    /// Nil when the setting holds something Makista can't put back exactly, or is fixed by an administrator.
    func read(_ key: String) -> DockJournal.Value?
    /// `.absent` removes the setting. False when macOS didn't take it.
    func write(_ values: [String: DockJournal.Value]) -> Bool
    /// False when the running Dock still has its old settings.
    func restartDock() -> Bool
}

final class MacDockPreferences: DockPreferences {
    private var app: CFString { "com.apple.dock" as CFString }

    func read(_ key: String) -> DockJournal.Value? {
        CFPreferencesAppSynchronize(app)
        if CFPreferencesAppValueIsForced(key as CFString, app) { return nil }
        guard let value = CFPreferencesCopyValue(key as CFString, app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else { return .absent }
        return Self.value(value)
    }

    static func value(_ value: CFPropertyList) -> DockJournal.Value? {
        if CFGetTypeID(value) == CFBooleanGetTypeID() { return .bool((value as? Bool) ?? false) }
        if let number = value as? NSNumber { return CFNumberIsFloatType(number) ? .number(number.doubleValue) : .integer(number.int64Value) }
        return nil
    }

    func write(_ values: [String: DockJournal.Value]) -> Bool {
        for (key, value) in values where DockJournal.hidden.keys.contains(key) {
            CFPreferencesSetValue(key as CFString, Self.plain(value), app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        }
        return CFPreferencesSynchronize(app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    static func plain(_ value: DockJournal.Value) -> CFPropertyList? {
        switch value {
        case .absent: nil
        case .bool(let on): on as CFBoolean
        case .number(let n): n as CFNumber
        case .integer(let n): n as CFNumber
        }
    }

    func restartDock() -> Bool {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/killall")
        process.arguments = ["Dock"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run(); process.waitUntilExit()
            if process.terminationStatus == 0 { return true }
        } catch { NSLog("Makista couldn’t restart the Dock: \(error.localizedDescription)") }
        // Asked directly then. Where no Dock is running there is none to restart.
        return NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").allSatisfy { kill($0.processIdentifier, SIGTERM) == 0 || errno == ESRCH }
    }
}

/// Stands in for the Mac's settings in tests and in debug runs.
final class MemoryDockPreferences: DockPreferences, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: DockJournal.Value]
    private(set) var restarts = 0
    private(set) var log: [String] = []
    var refuses = false
    var restartFails = false
    var unreadable: Set<String> = []
    /// Called just before a change is taken, for tests that look at the order of things.
    var onWrite: (([String: DockJournal.Value]) -> Void)?
    init(_ values: [String: DockJournal.Value] = [:]) { self.values = values }

    var stored: [String: DockJournal.Value] { lock.withLock { values } }
    func read(_ key: String) -> DockJournal.Value? { lock.withLock { unreadable.contains(key) ? nil : values[key] ?? .absent } }
    func write(_ new: [String: DockJournal.Value]) -> Bool {
        onWrite?(new)
        return lock.withLock {
            log.append("write")
            if refuses { return false }
            for (key, value) in new { values[key] = value == .absent ? nil : value }
            return true
        }
    }
    func restartDock() -> Bool { lock.withLock { log.append("restart"); if !restartFails { restarts += 1 }; return !restartFails } }
    func note(_ text: String) { lock.withLock { log.append(text) } }
}

/// Hides the Mac's Dock and puts it back. The journal is on disk before anything is written, and stays there until
/// the Dock is back, so whoever finds it next can finish the job.
final class DockStandIn: Sendable {
    enum Problem: Error, Equatable { case unusualSettings, journalNotSaved, notWritten, notRestarted }
    struct Record: Codable, Equatable { var journal: DockJournal; var owner: Int32 }

    let preferences: DockPreferences
    let folder: URL
    var file: URL { folder.appending(path: "mac-dock.json") }
    private static let turn = NSLock()

    init(preferences: DockPreferences, folder: URL) { self.preferences = preferences; self.folder = folder }

    var hasJournal: Bool { FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) }

    func hide(owner: Int32) throws {
        try alone {
            var now: [String: DockJournal.Value] = [:]
            for key in DockJournal.hidden.keys {
                guard let value = preferences.read(key) else { throw Problem.unusualSettings }
                now[key] = value
            }
            func current(_ key: String) -> DockJournal.Value { now[key] ?? .absent }
            let existing = hasJournal ? (record() ?? Record(journal: Self.lost, owner: owner)).journal : nil
            var journal = DockJournal.begin(existing: existing, read: current)
            // Whatever the user set since an earlier run is what they want back.
            for (key, written) in journal.written where current(key) != written { journal.original[key] = current(key) }
            try save(Record(journal: journal, owner: owner))
            // Found hidden already: a run that died may not have got as far as restarting the Dock.
            guard journal.written.contains(where: { current($0.key) != $0.value }) else { try restart(); return }
            guard preferences.write(journal.written) else {
                if preferences.write(journal.restoring { preferences.read($0) ?? .absent }) { remove() }
                throw Problem.notWritten
            }
            try restart()
        }
    }

    /// True when there was something to put back. With an owner, only that process's journal counts.
    @discardableResult func restore(onlyIfOwnedBy owner: Int32? = nil) throws -> Bool {
        try alone {
            guard hasJournal else { return false }
            let record = record()
            if let owner, let record, record.owner != owner { return false }
            let changes = (record?.journal ?? Self.lost).restoring { preferences.read($0) ?? .absent }
            if !changes.isEmpty, !preferences.write(changes) { throw Problem.notWritten }
            // The journal goes last. If Makista dies here, the next look restarts the Dock again, which does no harm.
            try restart()
            remove()
            return true
        }
    }

    private func restart() throws { if !preferences.restartDock() { throw Problem.notRestarted } }

    /// Stands for a journal that can't be read: only the values Makista itself writes are taken out again.
    private static let lost = DockJournal(original: DockJournal.hidden.mapValues { _ in .absent })

    func record() -> Record? { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Record.self, from: $0) } }
    private func remove() { try? FileManager.default.removeItem(at: file) }

    /// On the disk itself, not just handed to macOS, before this returns.
    private func save(_ record: Record) throws {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(record), draft = folder.appending(path: "mac-dock.draft")
            try data.write(to: draft)
            let handle = try FileHandle(forWritingTo: draft)
            if fcntl(handle.fileDescriptor, F_FULLFSYNC) == -1 { try handle.synchronize() }
            try handle.close()
            guard rename(draft.path(percentEncoded: false), file.path(percentEncoded: false)) == 0, self.record() == record else { throw Problem.journalNotSaved }
            let directory = open(folder.path(percentEncoded: false), O_RDONLY)
            if directory >= 0 { fsync(directory); close(directory) }
        } catch { throw Problem.journalNotSaved }
    }

    /// One at a time, among Makista's threads and between Makista and its watcher.
    private func alone<T>(_ work: () throws -> T) throws -> T {
        Self.turn.lock()
        defer { Self.turn.unlock() }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let lock = open(folder.appending(path: "mac-dock.lock").path(percentEncoded: false), O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        if lock >= 0 { flock(lock, LOCK_EX) }
        defer { if lock >= 0 { flock(lock, LOCK_UN); close(lock) } }
        return try work()
    }
}

/// The small second process that puts the Dock back if Makista is killed or crashes.
enum DockWatcher {
    static let argument = "--dock-guard"
    static let ready = Data("ready\n".utf8)

    /// Call first thing in `main`. True when this process was the watcher and its work is done.
    static func runIfAsked(_ arguments: [String] = CommandLine.arguments, standIn: () -> DockStandIn = { DockGuard.makeStandIn() }) -> Bool {
        guard let i = arguments.firstIndex(of: argument) else { return false }
        guard arguments.count > i + 1, let pid = pid_t(arguments[i + 1]), pid > 1 else { return true }
        // Outlive whatever ends Makista.
        setsid()
        for s in [SIGINT, SIGHUP, SIGTERM, SIGPIPE] { signal(s, SIG_IGN) }
        wait(for: pid) { FileHandle.standardOutput.write(ready) }
        _ = try? standIn().restore(onlyIfOwnedBy: pid)
        return true
    }

    /// Returns once the process is gone. macOS wakes it then; until that moment it uses no processor time.
    static func wait(for pid: pid_t, whenWatching: () -> Void = {}) {
        let queue = kqueue()
        guard queue >= 0 else { whenWatching(); while kill(pid, 0) == 0 { sleep(1) }; return }
        defer { close(queue) }
        var event = kevent(ident: UInt(pid), filter: Int16(EVFILT_PROC), flags: UInt16(EV_ADD | EV_ONESHOT), fflags: NOTE_EXIT, data: 0, udata: nil)
        guard kevent(queue, &event, 1, nil, 0, nil) != -1 else { return } // already gone
        whenWatching()
        var seen = kevent()
        while true {
            let count = kevent(queue, nil, 0, &seen, 1, nil)
            if count > 0 || (count < 0 && errno != EINTR) { return }
        }
    }
}

/// The switch "hide the Mac's Dock", with everything that has to happen around it.
@MainActor @Observable final class DockGuard {
    static let shared = DockGuard(standIn: makeStandIn())
    enum State: Equatable { case off, working, hidden, failed(String) }
    private(set) var state = State.off
    /// True while there are settings of the Mac's Dock to put back.
    private(set) var hasJournal: Bool
    /// After a power cut nothing of Makista is left running, so it has to start by itself to look after the Dock again.
    private(set) var opensAtLogin = true

    @ObservationIgnored let standIn: DockStandIn
    /// Says whether Makista opens at login. With true it first asks macOS for it.
    @ObservationIgnored private let login: (@Sendable (_ asks: Bool) -> Bool)
    @ObservationIgnored private let startWatcher: (@Sendable () async -> Process?)
    @ObservationIgnored private var watcher: Process?
    @ObservationIgnored private var signals: [DispatchSourceSignal] = []
    @ObservationIgnored private var wanted = false
    @ObservationIgnored private var job: Task<Void, Never>?

    #if DEBUG
    var testWatcher: Process? { watcher }
    nonisolated static var isTest: Bool { CommandLine.arguments.contains { ["--selftest", "--livetest", "--snapshot", "--docktest"].contains($0) } }
    #endif

    /// Debug runs that only test or draw get settings in memory, so they can't reach the real Dock.
    nonisolated static func makeStandIn() -> DockStandIn {
        #if DEBUG
        if let folder = Store.testFolder { return DockStandIn(preferences: MemoryDockPreferences(), folder: folder) }
        #endif
        return DockStandIn(preferences: MacDockPreferences(), folder: URL.applicationSupportDirectory.appending(path: "Makista", directoryHint: .isDirectory))
    }

    /// Never registers anything in a test, whoever forgets to pass a stand-in.
    nonisolated static func openAtLogin(_ asks: Bool) -> Bool {
        #if DEBUG
        if isTest { return true }
        #endif
        let me = SMAppService.mainApp
        // Turned off under Login Items, only the user can turn it on again.
        if asks, me.status != .enabled, me.status != .requiresApproval {
            do { try me.register() } catch { NSLog("Makista can’t open at login: \(error.localizedDescription)") }
        }
        return me.status == .enabled
    }

    init(standIn: DockStandIn, startWatcher: @escaping @Sendable () async -> Process? = { await DockGuard.launchWatcher() },
         login: @escaping @Sendable (_ asks: Bool) -> Bool = { DockGuard.openAtLogin($0) }) {
        self.standIn = standIn
        self.login = login
        self.startWatcher = startWatcher
        hasJournal = standIn.hasJournal
    }

    /// Brings the Mac's Dock to what the settings ask for. Also the first thing at launch, which finishes what a crash left.
    func set(hidden: Bool) {
        guard hidden != wanted || (!hidden && standIn.hasJournal && state != .working) else { return }
        wanted = hidden
        let before = job
        job = Task {
            await before?.value
            guard wanted == hidden else { return }
            if hidden { await hide() } else if !belongsToAnotherMakista { await putBack() }
        }
    }

    /// A second copy that starts while the first still hides the Dock must not take that away from it.
    private var belongsToAnotherMakista: Bool {
        guard let owner = standIn.record()?.owner, owner != getpid(), let id = Bundle.main.bundleIdentifier else { return false }
        return NSRunningApplication(processIdentifier: owner)?.bundleIdentifier == id
    }

    /// Waits for what `set` began.
    func settle() async { await job?.value }

    /// The button. Works whatever the switch says.
    func putBackNow() async {
        wanted = false
        await job?.value
        await putBack()
    }

    /// The user can change it in System Settings at any time, and macOS doesn't say so.
    func lookAtLogin(asks: Bool = false) async {
        let login = login
        opensAtLogin = await Self.inBackground { login(asks) }
    }

    private func hide() async {
        state = .working
        await lookAtLogin(asks: true)
        guard opensAtLogin else {
            await refuse(t("The Mac’s Dock isn’t hidden, because Makista isn’t allowed to open at login. Turn Makista on under Login Items in System Settings, then turn this switch off and on again.",
                           "داک مک پنهان نشد، چون مکیستا اجازه ندارد هنگام ورود به مک اجرا شود. در تنظیمات سیستم، بخش Login Items، مکیستا را روشن کنید و بعد این گزینه را یک بار خاموش و روشن کنید."))
            return
        }
        // No watcher, no hiding: the Dock must come back even if Makista is killed.
        guard let process = await startWatcher() else {
            await refuse(t("The Mac’s Dock isn’t hidden, because the helper that brings it back didn’t start.",
                           "داک مک پنهان نشد، چون برنامهٔ کمکی که آن را برمی‌گرداند اجرا نشد."))
            return
        }
        watcher = process
        follow(process)
        catchSignals()
        let standIn = standIn, me = getpid()
        let problem = await Self.inBackground { () -> DockStandIn.Problem? in
            do { try standIn.hide(owner: me); return nil } catch { return error as? DockStandIn.Problem ?? .notWritten }
        }
        hasJournal = standIn.hasJournal
        if let problem { await refuse(Self.text(problem)); return }
        state = .hidden
        // It may have ended while the settings were being written.
        if watcher == nil { replaceWatcher() }
    }

    /// Hiding failed. Whatever is hidden already, by this run or an earlier one, comes back, as nothing would look after it.
    private func refuse(_ why: String) async {
        wanted = false
        if !belongsToAnotherMakista { await putBack() }
        if case .failed = state { return }
        stopWatching()
        state = .failed(why)
    }

    private func putBack() async {
        guard standIn.hasJournal else { hasJournal = false; stopWatching(); state = .off; return }
        state = .working
        let standIn = standIn
        let problem = await Self.inBackground { () -> DockStandIn.Problem? in
            do { try standIn.restore(); return nil } catch { return error as? DockStandIn.Problem ?? .notWritten }
        }
        hasJournal = standIn.hasJournal
        if problem == nil { stopWatching() }
        state = problem.map { .failed(Self.text($0)) } ?? .off
    }

    /// Before the app quits. Waits, as there is no later.
    func restoreBeforeQuitting() {
        wanted = false
        // Also what an earlier run left hidden, if this one didn't get to it.
        if standIn.hasJournal, !belongsToAnotherMakista { _ = try? standIn.restore() }
        hasJournal = standIn.hasJournal
        // If that didn't work, or a change is still under way, the watcher finishes it once Makista is gone.
        if !hasJournal, state != .working { stopWatching(); state = .off }
    }

    private static func text(_ problem: DockStandIn.Problem) -> String {
        switch problem {
        case .unusualSettings: t("The Mac’s Dock isn’t hidden. Its settings are managed, or hold something Makista couldn’t put back exactly.",
                                 "داک مک پنهان نشد. تنظیمات آن را مدیر سیستم تعیین کرده یا مقداری دارد که مکیستا نمی‌تواند عیناً برگرداند.")
        case .journalNotSaved: t("The Mac’s Dock isn’t hidden, because its current settings couldn’t be saved first.",
                                 "داک مک پنهان نشد، چون تنظیمات فعلی آن پیش از تغییر ذخیره نشد.")
        case .notRestarted: t("The Mac’s Dock didn’t restart, so the change doesn’t show yet. Try again.", "داک مک دوباره راه نیفتاد و تغییر هنوز دیده نمی‌شود. دوباره امتحان کنید.")
        case .notWritten: t("macOS didn’t accept the change to its Dock. Try again.", "macOS تغییر داک را نپذیرفت. دوباره امتحان کنید.")
        }
    }

    // MARK: The watcher

    /// Starts Makista's own program as the watcher and waits for its word that it is watching.
    nonisolated static func launchWatcher() async -> Process? {
        guard let program = Bundle.main.executableURL else { return nil }
        var arguments = [DockWatcher.argument, String(getpid())]
        #if DEBUG
        if isTest { arguments.append("--docktest") }
        #endif
        return await launchWatcher(program, arguments)
    }

    nonisolated static func launchWatcher(_ program: URL, _ arguments: [String]) async -> Process? {
        await inBackground {
            let process = Process(), out = Pipe()
            process.executableURL = program
            process.arguments = arguments
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = out
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return nil }
            var waiting = pollfd(fd: out.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
            if poll(&waiting, 1, 4000) > 0, out.fileHandleForReading.availableData == DockWatcher.ready { return process }
            // It is the process just started here, so it may be ended.
            process.terminate()
            return nil
        }
    }

    private func follow(_ process: Process) {
        process.terminationHandler = { [weak self] _ in DispatchQueue.main.async { MainActor.assumeIsolated { self?.watcherEnded(process) } } }
        if !process.isRunning { watcherEnded(process) }
    }

    private func watcherEnded(_ process: Process) {
        guard process === watcher else { return }
        watcher = nil
        replaceWatcher()
    }

    private func replaceWatcher() {
        guard wanted, state == .hidden else { return }
        Task {
            if let next = await startWatcher() {
                guard wanted, watcher == nil else { next.terminate(); return }
                watcher = next
                follow(next)
            } else {
                await putBackNow()
                state = .failed(t("The Mac’s Dock was brought back, because the helper that looks after it stopped.",
                                  "داک مک برگردانده شد، چون برنامهٔ کمکی که مراقب آن بود متوقف شد."))
            }
        }
    }

    private func stopWatching() {
        let process = watcher
        watcher = nil
        // It ignores the polite signals so that it outlives Makista.
        if let process, process.isRunning { kill(process.processIdentifier, SIGKILL) }
        signals.forEach { $0.cancel() }
        if !signals.isEmpty { for s in Self.caught { signal(s, SIG_DFL) } }
        signals = []
    }

    // MARK: Signals

    private static let caught = [SIGTERM, SIGINT, SIGHUP]

    /// These would end Makista without a word, so the Dock is put back first, on a thread of its own.
    private func catchSignals() {
        guard signals.isEmpty else { return }
        let standIn = standIn, queue = DispatchQueue(label: "makista.dock.signals", qos: .userInitiated)
        for s in Self.caught {
            signal(s, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: s, queue: queue)
            source.setEventHandler {
                _ = try? standIn.restore()
                // From the run loop, not the main queue: Makista may wait for a copy to end, and that wait needs the queue.
                RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { NSApp.terminate(nil) } }
                CFRunLoopWakeUp(CFRunLoopGetMain())
                queue.asyncAfter(deadline: .now() + 3) { exit(0) }
            }
            source.resume()
            signals.append(source)
        }
    }

    nonisolated private static func inBackground<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { done in DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: work()) } }
    }
}

/// On top of the Dock's page: two Docks at once are rarely what anyone wants, and the switch itself lies far down.
struct MacDockNotice: View {
    @Binding var settings: DockSettings
    private let guardian = DockGuard.shared

    var body: some View {
        if guardian.state != .hidden {
            HStack(spacing: 10) {
                Image(systemName: "dock.rectangle").foregroundStyle(.tint).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    if case .failed(let why) = guardian.state { Text(why).foregroundStyle(.orange) }
                    else { Text(t("The Mac’s own Dock is showing too.", "داک خود مک هم دیده می‌شود.")) }
                    Text(t("Hiding it restarts it once and has Makista open at login. It comes back when you turn this off or quit Makista.",
                           "با پنهان شدن، یک بار دوباره راه می‌افتد و مکیستا هنگام ورود به مک هم اجرا می‌شود. با خاموش کردن همین گزینه یا خروج از مکیستا برمی‌گردد."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .font(.callout).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(t("Hide the Mac’s Dock", "پنهان کردن داک مک")) {
                    // After a refusal the switch is still on, so it is turned off first to be asked again.
                    if settings.hidesMacDock { settings.hidesMacDock = false }
                    settings.hidesMacDock = true
                }
                .buttonStyle(.borderedProminent).disabled(guardian.state == .working)
            }
            .padding(.horizontal, 24).padding(.top, 10)
        }
    }
}

struct MacDockSection: View {
    @Binding var settings: DockSettings
    private let guardian: DockGuard
    init(settings: Binding<DockSettings>, guardian: DockGuard? = nil) { _settings = settings; self.guardian = guardian ?? .shared }

    var body: some View {
        Section {
            Toggle(t("Hide the Mac’s Dock", "پنهان کردن داک مک"), isOn: $settings.hidesMacDock)
                .task { await guardian.lookAtLogin() }
                // Back from System Settings, perhaps with another answer.
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await guardian.lookAtLogin() } }
            Text(t("Turning this on also makes Makista open at login. After a power cut nothing else would bring the Mac’s Dock back.",
                   "با روشن کردن این گزینه، مکیستا هنگام ورود به مک هم خودش اجرا می‌شود. اگر برق برود، چیز دیگری نیست که داک مک را برگرداند."))
                .font(.callout).foregroundStyle(.secondary)
            switch guardian.state {
            case .off: EmptyView()
            case .working: Label(t("Working…", "در حال انجام…"), systemImage: "hourglass").foregroundStyle(.secondary)
            case .hidden: Label(t("The Mac’s Dock is hidden.", "داک مک پنهان است."), systemImage: "checkmark.circle").foregroundStyle(.secondary)
            case .failed(let text): Label(text, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            if !guardian.opensAtLogin { login }
            if settings.hidesMacDock, !settings.enabled {
                Text(t("Takes effect while Makista’s Dock is on.", "وقتی داک مکیستا روشن باشد اجرا می‌شود.")).foregroundStyle(.secondary)
            }
            LabeledContent {
                Button(t("Restore My Dock", "برگرداندن داک من")) {
                    settings.hidesMacDock = false
                    Task { await guardian.putBackNow() }
                }
                .disabled(!guardian.hasJournal || guardian.state == .working)
            } label: {
                Text(guardian.hasJournal ? t("Your Dock’s own settings are saved.", "تنظیمات خود داک ذخیره شده است.")
                                         : t("Nothing to restore. The Mac’s Dock is as you left it.", "چیزی برای برگرداندن نیست. داک مک همان است که بود."))
            }
        } header: { Text(t("The Mac’s Own Dock", "داک خود مک")) } footer: {
            Text(t("Makista changes two Dock settings and restarts the Dock once, so the screen blinks. Both go back when you turn this off or quit Makista, and also if Makista crashes. Windows you zoom may reach under Makista’s Dock.",
                   "مکیستا دو تنظیم داک را تغییر می‌دهد و یک بار آن را دوباره راه می‌اندازد، برای همین صفحه یک لحظه چشمک می‌زند. با خاموش کردن این گزینه، خروج از مکیستا یا حتی بسته‌شدن ناگهانی آن، هر دو تنظیم برمی‌گردند. پنجره‌هایی که بزرگ می‌کنید ممکن است زیر داک مکیستا بروند."))
        }
    }

    @ViewBuilder private var login: some View {
        if guardian.state == .hidden {
            LabeledContent {
                Button(t("Open at Login Again", "دوباره هنگام ورود اجرا شود")) {
                    Task { await guardian.lookAtLogin(asks: true); if !guardian.opensAtLogin { SMAppService.openSystemSettingsLoginItems() } }
                }
            } label: {
                Label(t("Makista no longer opens at login. After a power cut the Mac’s Dock would stay hidden until you open Makista yourself.",
                        "مکیستا دیگر هنگام ورود به مک اجرا نمی‌شود. اگر برق برود، داک مک تا وقتی خودتان مکیستا را باز کنید پنهان می‌ماند."), systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
        } else if case .failed = guardian.state {
            Button(t("Open Login Items", "باز کردن Login Items")) { SMAppService.openSystemSettingsLoginItems() }
        }
    }
}
