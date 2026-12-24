import AppKit
import IOKit.pwr_mgt
import MakistaKit
import Observation

/// Notes, timers and the rest, shared by every part of Makista and kept in one file per kind.
/// Only this store rings timers and keeps the Mac awake, so nothing happens twice.
@MainActor @Observable final class SharedStore {
    static let shared = SharedStore()

    struct ShelfItem: Codable, Hashable, Identifiable {
        var id = UUID()
        var name: String
        var bookmark: Data
        var added = Date.now
        /// Asks the disk, which may be slow. Views use `find()`.
        var url: URL? {
            KeptFile.find(bookmark)
        }
        /// Where the file was when it was put here, read from the bookmark alone.
        var path: String? { URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: bookmark)?.path }
        /// Looks for the file away from the main thread. Nil when it is gone or its drive isn't connected.
        func find() async -> URL? {
            try? await offMain { url.flatMap { (try? $0.checkResourceIsReachable()) == true ? $0 : nil } }
        }
    }

    var shelf: [ShelfItem] { didSet { save(shelf, "shelf") } }
    var notes: [Note] { didSet { save(notes, "notes") } }
    var todos: [ToDo] { didSet { save(todos, "todos") } }
    var countdowns: [Countdown] { didSet { save(countdowns, "countdowns") } }
    var timers: [RunningTimer] { didSet { save(timers, "timers"); scheduleRing() } }
    var stopwatch: Stopwatch { didSet { save(stopwatch, "stopwatch") } }
    var awake: AwakeSession? { didSet { save(awake, "keep-awake"); applyAwake() } }
    var colors: [SharedColor] { didSet { save(colors, "recent-colors") } }

    /// Called when a timer ends, after its sound.
    @ObservationIgnored var onRing: [(RunningTimer) -> Void] = []
    @ObservationIgnored private var ring: Timer?
    @ObservationIgnored private var awakeEnd: Timer?
    @ObservationIgnored private var assertion: IOPMAssertionID = 0
    @ObservationIgnored private var pending: [String: Task<Void, Never>] = [:]
    /// Writes each kind that changed since it was last saved.
    @ObservationIgnored private var unsaved: [String: () -> Void] = [:]
    /// Files that could not be read whole. They are set aside before anything is written in their place.
    @ObservationIgnored private var damaged: Set<String> = []

    /// Deleted a moment ago. Whatever shows notes or the shelf can offer to bring them back.
    private(set) var deletedNotes = Removed<Note>()
    private(set) var clearedShelf = Removed<ShelfItem>()
    @ObservationIgnored private var forgetting: Task<Void, Never>?

    static let folder = Store.folder.appending(path: "Shared", directoryHint: .isDirectory)

    private init() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var damaged: Set<String> = []
        shelf = Self.list("shelf", &damaged)
        notes = Self.list("notes", &damaged)
        todos = Self.list("todos", &damaged)
        countdowns = Self.list("countdowns", &damaged)
        timers = Self.list("timers", &damaged)
        stopwatch = Self.load(Stopwatch.self, "stopwatch", &damaged) ?? Stopwatch()
        awake = Self.load(AwakeSession?.self, "keep-awake", &damaged) ?? nil
        colors = Self.list("recent-colors", &damaged)
        self.damaged = damaged
        // One without an end was promised to last only until Makista quits.
        if let session = awake, session.end == nil || !session.isActive(at: .now) { awake = nil }
        scheduleRing()
        applyAwake()
        for (center, name) in [(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification), (NotificationCenter.default, .NSSystemClockDidChange)] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { SharedStore.shared.catchUp() } }
        }
    }
    #if DEBUG
    /// Reads the files again, the way the next launch does.
    static func relaunched() -> SharedStore { SharedStore() }
    #endif

    /// Timers stand still while the Mac sleeps, so what ended meanwhile is dealt with on waking.
    private func catchUp() {
        ringDue()
        if let session = awake, !session.isActive(at: .now) { awake = nil } else { applyAwake() }
    }

    func startTimer(minutes: Double, label: String = "") { timers.append(RunningTimer(label: label, duration: minutes * 60)) }

    func addColor(_ color: SharedColor) {
        colors.removeAll { $0.hex == color.hex }
        colors.insert(color, at: 0)
        if colors.count > 24 { colors.removeLast(colors.count - 24) }
    }

    #if APPSTORE
    /// Why something that was just dropped isn't on the shelf. Nil once a drop went well.
    private(set) var shelfProblem: String?
    #endif

    /// Returns the names of those macOS didn't let Makista remember.
    @discardableResult func addToShelf(_ urls: [URL]) -> [String] {
        var lost: [String] = []
        #if APPSTORE
        defer { shelfProblem = lost.isEmpty ? nil : "macOS didn’t let Makista keep \(lost.map { "“\($0)”" }.formatted(.list(type: .and).locale(Locale(identifier: "en")))). Add it with Choose Files… in the Shelf widget." }
        #endif
        for url in urls {
            guard let data = KeptFile.bookmark(url) else { lost.append(url.lastPathComponent); continue }
            let new = ShelfItem(name: url.lastPathComponent, bookmark: data)
            // Paths come first, so no other item's drive is asked. The same path can hold another file by now.
            if !shelf.contains(where: { $0.path == new.path && $0.url == new.url }) { shelf.append(new) }
        }
        return lost
    }

    // MARK: Undo

    /// An empty note goes for good; there is nothing in it to miss.
    func deleteNote(_ id: UUID) {
        guard let note = notes.first(where: { $0.id == id }) else { return }
        if note.text.allSatisfy(\.isWhitespace) { notes.removeAll { $0.id == id }; return }
        deletedNotes.take([id], from: &notes)
        forgetLater()
    }
    /// Brings back the note deleted last and returns its id.
    @discardableResult func restoreNote() -> UUID? { deletedNotes.putBack(into: &notes).first }

    func takeOffShelf(_ ids: Set<UUID>) { clearedShelf.take(ids, from: &shelf); forgetLater() }
    func restoreShelf() { clearedShelf.putBack(into: &shelf) }

    private func forgetLater() {
        forgetting?.cancel()
        forgetting = Task {
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return }
            deletedNotes = Removed(); clearedShelf = Removed()
        }
    }

    // MARK: Timers

    private func scheduleRing() {
        ring?.invalidate()
        let now = Date.now
        guard let next = timers.filter({ !$0.isPaused && !$0.hasRung }).map({ $0.remaining(at: now) }).min() else { return }
        ring = after(max(0.05, next)) { $0.ringDue() }
    }
    /// Also fires while a menu or a file panel is open.
    private func after(_ seconds: TimeInterval, _ action: @escaping @MainActor (SharedStore) -> Void) -> Timer {
        let timer = Timer(timeInterval: seconds, repeats: false) { _ in MainActor.assumeIsolated { action(SharedStore.shared) } }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    private func ringDue() {
        let now = Date.now
        var rung: [RunningTimer] = []
        for i in timers.indices where !timers[i].hasRung && timers[i].isFinished(at: now) { timers[i].hasRung = true; rung.append(timers[i]) }
        if rung.isEmpty { scheduleRing(); return }
        NSSound(named: "Glass")?.play()
        for timer in rung { onRing.forEach { $0(timer) } }
    }

    // MARK: Keep Awake

    private func applyAwake() {
        if assertion != 0 { IOPMAssertionRelease(assertion); assertion = 0 }
        awakeEnd?.invalidate()
        guard let session = awake, session.isActive(at: .now) else { return }
        let kind = session.keepsDisplayOn ? kIOPMAssertionTypePreventUserIdleDisplaySleep : kIOPMAssertionTypePreventUserIdleSystemSleep
        IOPMAssertionCreateWithName(kind as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Makista Keep Awake" as CFString, &assertion)
        if let end = session.end { awakeEnd = after(max(0.1, end.timeIntervalSinceNow)) { $0.awake = nil } }
    }

    // MARK: Files

    private static func file(_ name: String) -> URL { folder.appending(path: name + ".json") }

    /// Nil when there is no file, and also when it can't be read, which is noted in `damaged`.
    private static func load<T: Decodable>(_ type: T.Type, _ name: String, _ damaged: inout Set<String>) -> T? {
        guard FileManager.default.fileExists(atPath: file(name).path(percentEncoded: false)) else { return nil }
        do { return try JSONDecoder().decode(T.self, from: Data(contentsOf: file(name))) } catch { damaged.insert(name); return nil }
    }
    /// The readable items; one bad entry costs only itself.
    private static func list<T: Decodable>(_ name: String, _ damaged: inout Set<String>) -> [T] {
        let all = load([Lossy<T>].self, name, &damaged) ?? [], whole = all.compactMap(\.value)
        if whole.count < all.count { damaged.insert(name) }
        return whole
    }

    private func save<T: Encodable & Sendable>(_ value: T, _ name: String) {
        pending[name]?.cancel()
        unsaved[name] = { [unowned self] in write(value, name) }
        pending[name] = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            unsaved[name]?()
        }
    }

    private func write<T: Encodable>(_ value: T, _ name: String) {
        let url = Self.file(name)
        guard let data = try? JSONEncoder().encode(value) else { return }
        if damaged.contains(name), FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
            let stamp = Int(Date.now.timeIntervalSince1970)
            guard (try? FileManager.default.moveItem(at: url, to: Self.folder.appending(path: "\(name)-unreadable-\(stamp).json"))) != nil else { return }
        }
        damaged.remove(name)
        guard (try? data.write(to: url, options: .atomic)) != nil else { return }
        unsaved[name] = nil
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path(percentEncoded: false))
    }

    /// Writes what has changed at once, before the app quits. A file nothing was changed in stays as it is.
    func flush() {
        pending.values.forEach { $0.cancel() }
        for write in Array(unsaved.values) { write() }
    }
}

extension SharedStore.ShelfItem {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: c.read(.id, UUID()), name: c.read(.name, ""), bookmark: try c.decode(Data.self, forKey: .bookmark), added: c.read(.added, .now))
    }
}
