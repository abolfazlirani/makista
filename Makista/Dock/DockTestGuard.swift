#if DEBUG
import AppKit
import MakistaKit
import PadKit
import SwiftUI

/// Hiding and restoring the Mac's Dock, only ever with settings kept in memory.
extension DockTest {
    typealias Value = DockJournal.Value
    static let hiddenNow: [String: Value] = DockJournal.hidden

    static func folder(_ name: String) -> URL {
        let f = Store.folder.appending(path: "Guard-" + name, directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: f)
        return f
    }

    static func guarding() async {
        guard DockGuard.makeStandIn().preferences is MemoryDockPreferences, DockGuard.shared.standIn.preferences is MemoryDockPreferences else {
            check("tests can't reach the real Dock", false, "stopped here"); return
        }
        check("tests can't reach the real Dock", true)
        journal()
        await switching()
        await processes()
    }

    private static func problem(_ work: () throws -> Void) -> DockStandIn.Problem? { do { try work(); return nil } catch { return error as? DockStandIn.Problem } }

    private static func journal() {
        do {
            let mac = MemoryDockPreferences(), a = DockStandIn(preferences: mac, folder: folder("a"))
            var savedFirst = false
            mac.onWrite = { [weak mac] _ in savedFirst = a.record() != nil && mac?.stored.isEmpty == true }
            try a.hide(owner: 100)
            check("the journal is on disk before the first change", savedFirst)
            check("two settings, one restart", mac.stored == hiddenNow && mac.restarts == 1 && Set(mac.stored.keys) == ["autohide", "autohide-delay"], "\(mac.log)")
            mac.onWrite = nil
            check("missing settings are removed again", try a.restore() && mac.stored.isEmpty && mac.restarts == 2 && !a.hasJournal, "\(mac.stored)")
            check("nothing to restore twice", try !a.restore() && mac.restarts == 2)

            let own = MemoryDockPreferences(["autohide": .bool(true), "autohide-delay": .number(0.2)]), b = DockStandIn(preferences: own, folder: folder("b"))
            try b.hide(owner: 100); try b.restore()
            check("the user's own values come back", own.stored == ["autohide": .bool(true), "autohide-delay": .number(0.2)], "\(own.stored)")

            let whole = MemoryDockPreferences(["autohide": .integer(1), "autohide-delay": .integer(0)]), w = DockStandIn(preferences: whole, folder: folder("whole"))
            try w.hide(owner: 100); let hid = whole.stored == hiddenNow; try w.restore()
            check("whole numbers come back whole", hid && whole.stored == ["autohide": .integer(1), "autohide-delay": .integer(0)], "\(whole.stored)")
            // As the settings file holds them, which is how macOS keeps them.
            let sent: [Value] = [.integer(1), .integer(-7), .number(1000), .number(0), .number(0.2), .bool(true), .bool(false)]
            let file = try PropertyListSerialization.data(fromPropertyList: sent.compactMap(MacDockPreferences.plain), format: .binary, options: 0)
            let read = (try PropertyListSerialization.propertyList(from: file, format: nil) as? [CFPropertyList] ?? []).map(MacDockPreferences.value)
            check("each kind of value is read as it was written", read == sent && MacDockPreferences.plain(.absent) == nil, "\(read)")

            let stuck = MemoryDockPreferences(["autohide": .bool(false)]), s = DockStandIn(preferences: stuck, folder: folder("stuck"))
            try s.hide(owner: 100); stuck.restartFails = true
            let said = problem { try s.restore() }, waits = s.hasJournal
            stuck.restartFails = false; try s.restore()
            check("a Dock that doesn't restart keeps the journal for another try", said == .notRestarted && waits && !s.hasJournal && stuck.stored == ["autohide": .bool(false)] && stuck.restarts == 2, "\(String(describing: said)) \(stuck.log)")

            // Died after the journal, before the change.
            let early = MemoryDockPreferences(["autohide": .bool(false)]), c = DockStandIn(preferences: early, folder: folder("c"))
            try FileManager.default.createDirectory(at: c.folder, withIntermediateDirectories: true)
            let left = DockStandIn.Record(journal: DockJournal.begin(existing: nil) { early.read($0) ?? .absent }, owner: 100)
            try JSONEncoder().encode(left).write(to: c.file)
            try c.restore()
            check("a crash before the change leaves everything as it was", early.stored == ["autohide": .bool(false)] && !c.hasJournal)
            try JSONEncoder().encode(left).write(to: c.file)
            try c.hide(owner: 101); try c.restore()
            check("and hiding after it still knows the original", early.stored == ["autohide": .bool(false)], "\(early.stored)")

            let edited = MemoryDockPreferences(), d = DockStandIn(preferences: edited, folder: folder("d"))
            try d.hide(owner: 100)
            _ = edited.write(["autohide": .bool(false)])
            try d.restore()
            check("what the user changed meanwhile stays", edited.stored == ["autohide": .bool(false)], "\(edited.stored)")
            try d.hide(owner: 100); _ = edited.write(["autohide-delay": .number(0.5)])
            try DockStandIn(preferences: edited, folder: d.folder).hide(owner: 200)
            let hiddenAgain = edited.stored == hiddenNow
            try d.restore()
            check("also when Makista hides again after it", hiddenAgain && edited.stored == ["autohide": .bool(false), "autohide-delay": .number(0.5)], "\(edited.stored)")

            // Crash while hidden, then a new start before the old watcher acts.
            let twice = MemoryDockPreferences(["autohide": .bool(false)]), e = DockStandIn(preferences: twice, folder: folder("e"))
            try e.hide(owner: 100); try e.hide(owner: 200)
            check("the second launch keeps the true original", e.record()?.journal.original == ["autohide": .bool(false), "autohide-delay": .absent] && e.record()?.owner == 200)
            check("the first one's watcher leaves it alone", try !e.restore(onlyIfOwnedBy: 100) && twice.stored == hiddenNow && e.hasJournal)
            check("the second one's restores it", try e.restore(onlyIfOwnedBy: 200) && twice.stored == ["autohide": .bool(false)])

            let torn = MemoryDockPreferences(hiddenNow), f = DockStandIn(preferences: torn, folder: folder("f"))
            try FileManager.default.createDirectory(at: f.folder, withIntermediateDirectories: true)
            try Data("{half".utf8).write(to: f.file)
            try f.restore()
            check("an unreadable journal takes out only Makista's values", torn.stored.isEmpty && !f.hasJournal)
        } catch { check("hiding and restoring", false, "\(error)") }

        let managed = MemoryDockPreferences(); managed.unreadable = ["autohide"]
        let g = DockStandIn(preferences: managed, folder: folder("g"))
        check("managed settings are left alone", problem { try g.hide(owner: 1) } == .unusualSettings && managed.log.isEmpty && !g.hasJournal)
        let blocked = Store.folder.appending(path: "Guard-file")
        try? Data().write(to: blocked)
        let unsaved = MemoryDockPreferences(), h = DockStandIn(preferences: unsaved, folder: blocked.appending(path: "in"))
        check("no journal, no change", problem { try h.hide(owner: 1) } == .journalNotSaved && unsaved.log.isEmpty, "\(unsaved.log)")
        let refusing = MemoryDockPreferences(); refusing.refuses = true
        let i = DockStandIn(preferences: refusing, folder: folder("i"))
        let said = problem { try i.hide(owner: 1) }
        refusing.refuses = false
        check("a refused change is reported and tidied up", said == .notWritten && refusing.stored.isEmpty && refusing.restarts == 0 && (try? i.restore()) != nil && !i.hasJournal && refusing.stored.isEmpty, "\(String(describing: said)) \(refusing.log)")
    }

    // MARK: The switch

    private final class Count: @unchecked Sendable { private let lock = NSLock(); private var n = 0; func next() -> Int { lock.withLock { n += 1; return n } }; var value: Int { lock.withLock { n } } }
    nonisolated static func helper() -> Process? {
        let p = Process()
        p.executableURL = URL(filePath: "/bin/sleep"); p.arguments = ["40"]
        return (try? p.run()) == nil ? nil : p
    }
    private static func until(_ seconds: Double, _ done: () -> Bool) async -> Bool {
        let end = Date.now.addingTimeInterval(seconds)
        while !done() { if Date.now > end { return false }; await SelfTest.pause(20) }
        return true
    }

    private static func switching() async {
        let mac = MemoryDockPreferences(), started = Count(), limit = 2
        let g = DockGuard(standIn: DockStandIn(preferences: mac, folder: folder("switch"))) { started.next() <= limit ? helper() : nil }
        g.set(hidden: true); await g.settle()
        check("the switch hides the Dock", g.state == .hidden && mac.stored == hiddenNow && g.hasJournal, "\(g.state)")
        g.set(hidden: true); await g.settle()
        check("and does it once", mac.restarts == 1 && started.value == 1)
        g.testWatcher?.terminate()
        check("a watcher that died is replaced", await until(3) { started.value == 2 && g.testWatcher?.isRunning == true } && g.state == .hidden && mac.stored == hiddenNow)
        g.testWatcher?.terminate()
        let back = await until(4) { if case .failed = g.state { true } else { false } }
        check("without any watcher the Dock comes back", back && mac.stored.isEmpty && !g.hasJournal, "\(g.state)")

        let off = MemoryDockPreferences(), h = DockGuard(standIn: DockStandIn(preferences: off, folder: folder("off"))) { helper() }
        h.set(hidden: true); h.set(hidden: false); h.set(hidden: true); h.set(hidden: false); await h.settle()
        check("quick changes of mind end where they should", h.state == .off && off.stored.isEmpty && !h.hasJournal && h.testWatcher == nil, "\(h.state)")
        h.set(hidden: true); await h.settle(); await h.putBackNow()
        check("the Restore button works", h.state == .off && off.stored.isEmpty && !h.hasJournal)
        h.set(hidden: true); await h.settle(); h.restoreBeforeQuitting()
        check("quitting restores before it returns", off.stored.isEmpty && !h.hasJournal && h.testWatcher == nil)

        let none = MemoryDockPreferences(), k = DockGuard(standIn: DockStandIn(preferences: none, folder: folder("none"))) { nil }
        k.set(hidden: true); await k.settle()
        check("no watcher, no hiding", none.log.isEmpty && !k.hasJournal && k.state != .hidden)

        // What a crash left is put right at the next launch although the switch is off.
        let left = MemoryDockPreferences(), place = folder("left")
        try? DockStandIn(preferences: left, folder: place).hide(owner: 999_999)
        let next = DockGuard(standIn: DockStandIn(preferences: left, folder: place)) { helper() }
        next.set(hidden: false); await next.settle()
        check("the next launch finishes the job", left.stored.isEmpty && !next.hasJournal)
        await failing()
        await login()
    }

    private static func failed(_ g: DockGuard) -> String? { if case .failed(let why) = g.state { why } else { nil } }

    /// What an earlier run hid comes back even if this one can't hide.
    private static func failing() async {
        for (name, blocked) in [("no helper", false), ("no journal", true)] {
            let mac = MemoryDockPreferences(["autohide": .bool(false)]), place = folder("again-" + name)
            try? DockStandIn(preferences: mac, folder: place).hide(owner: 999_999)
            if blocked { try? FileManager.default.createDirectory(at: place.appending(path: "mac-dock.draft"), withIntermediateDirectories: true) }
            let g = DockGuard(standIn: DockStandIn(preferences: mac, folder: place)) { blocked ? helper() : nil }
            g.set(hidden: true); await g.settle()
            check("hidden by an earlier run, brought back with \(name)", failed(g) != nil && mac.stored == ["autohide": .bool(false)] && !g.hasJournal && g.testWatcher == nil, "\(g.state) \(mac.stored)")
        }
        let old = MemoryDockPreferences(), place = folder("quit")
        try? DockStandIn(preferences: old, folder: place).hide(owner: 999_999)
        let q = DockGuard(standIn: DockStandIn(preferences: old, folder: place)) { nil }
        q.restoreBeforeQuitting()
        check("quitting restores also what an earlier run left", old.stored.isEmpty && !q.hasJournal)

        let slow = MemoryDockPreferences(), started = Count(), first = Kept()
        slow.onWrite = { _ in if let p = first.process { kill(p.processIdentifier, SIGKILL); p.waitUntilExit(); Thread.sleep(forTimeInterval: 0.2) } }
        let g = DockGuard(standIn: DockStandIn(preferences: slow, folder: folder("ends"))) { let p = helper(); if started.next() == 1 { first.process = p }; return p }
        g.set(hidden: true); await g.settle()
        check("a watcher that ends while the Dock is being hidden is replaced", await until(3) { started.value == 2 && g.testWatcher?.isRunning == true } && g.state == .hidden, "\(started.value) \(g.state)")
        slow.onWrite = nil
        slow.restartFails = true; await g.putBackNow()
        let kept = failed(g) != nil && g.hasJournal
        slow.restartFails = false; await g.putBackNow()
        check("Restore can be pressed again when the Dock didn't restart", kept && g.state == .off && !g.hasJournal && slow.stored.isEmpty)
    }
    private final class Kept: @unchecked Sendable { var process: Process? }
    /// Stands for Login Items; nothing here ever registers Makista.
    final class Items: @unchecked Sendable {
        var isOn: Bool, allows: Bool
        private(set) var asked = 0
        init(isOn: Bool, allows: Bool) { self.isOn = isOn; self.allows = allows }
        func answer(_ asks: Bool) -> Bool { if asks { asked += 1; if allows { isOn = true } }; return isOn }
    }

    private static func login() async {
        check("tests can't register a login item", DockGuard.openAtLogin(true) && DockGuard.isTest)
        let shut = Items(isOn: false, allows: false), mac = MemoryDockPreferences(), started = Count()
        let g = DockGuard(standIn: DockStandIn(preferences: mac, folder: folder("login")), startWatcher: { _ = started.next(); return helper() }, login: { shut.answer($0) })
        g.set(hidden: true); await g.settle()
        check("not allowed at login, not hidden, and Login Items is named", failed(g)?.contains("Login Items") == true && !g.opensAtLogin && shut.asked == 1 && mac.log.isEmpty && !g.hasJournal && started.value == 0, "\(g.state) \(mac.log)")

        let open = Items(isOn: false, allows: true), early = MemoryDockPreferences(), h = DockGuard(standIn: DockStandIn(preferences: early, folder: folder("login2")), startWatcher: { helper() }, login: { open.answer($0) })
        let before = Count()
        early.onWrite = { _ in if open.isOn { _ = before.next() } }
        h.set(hidden: true); await h.settle()
        check("hiding turns login opening on before the first change", h.state == .hidden && open.asked == 1 && before.value == 1 && h.opensAtLogin)
        open.isOn = false; await h.lookAtLogin()
        check("login opening turned off later is noticed, not undone", !h.opensAtLogin && h.state == .hidden && open.asked == 1)
        early.onWrite = nil; await h.putBackNow()
    }

    // MARK: Real processes, with settings in memory

    /// Stands for a running Makista that has hidden the Dock: `--docktest --snapshot - --as-makista`.
    static func pretend() async {
        let g = DockGuard.shared
        guard g.standIn.preferences is MemoryDockPreferences else { exit(9) }
        g.set(hidden: true); await g.settle()
        print(g.state == .hidden ? "hidden" : "failed"); fflush(stdout)
    }

    private static func processes() async {
        guard let program = Bundle.main.executableURL else { check("own program found", false); return }
        let shared = DockGuard.makeStandIn()
        try? FileManager.default.removeItem(at: shared.file)

        guard let fake = helper(), let watcher = await DockGuard.launchWatcher(program, [DockWatcher.argument, String(fake.processIdentifier), "--docktest", "--snapshot"]) else {
            check("the watcher starts and says so", false); return
        }
        try? shared.hide(owner: fake.processIdentifier)
        await SelfTest.pause(200)
        check("the watcher waits while Makista runs", watcher.isRunning && shared.hasJournal)
        for s in [SIGTERM, SIGINT, SIGHUP] { kill(watcher.processIdentifier, s) }
        await SelfTest.pause(150)
        check("polite signals don't end it", watcher.isRunning)
        kill(fake.processIdentifier, SIGKILL)
        check("when Makista is killed it restores and leaves", await until(4) { !watcher.isRunning && !shared.hasJournal })

        for (s, name) in [(SIGTERM, "SIGTERM"), (SIGINT, "SIGINT"), (SIGHUP, "SIGHUP"), (SIGKILL, "SIGKILL")] {
            let p = Process(), out = Pipe()
            p.executableURL = program
            p.arguments = ["--docktest", "--snapshot", "-", "--as-makista"]
            p.standardOutput = out; p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { check(name, false, "didn't start"); continue }
            let ready = await Task.detached { () -> Bool in
                var wait = pollfd(fd: out.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
                return poll(&wait, 1, 8000) > 0 && String(decoding: out.fileHandleForReading.availableData, as: UTF8.self).contains("hidden")
            }.value
            let had = shared.hasJournal
            kill(p.processIdentifier, s)
            let done = await until(5) { !p.isRunning && !shared.hasJournal }
            check("after \(name) the Dock is back", ready && had && done, "hidden \(ready), journal \(had), restored \(done)")
            if p.isRunning { kill(p.processIdentifier, SIGKILL) }
        }
    }
}
#endif
