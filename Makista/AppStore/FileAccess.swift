import AppKit

/// The sandbox opens a kept file only between "start" and "stop". Access starts when a file is first needed,
/// lasts while it is kept anywhere in Makista, and stops when it is removed or Makista quits.
final class FileAccess: @unchecked Sendable {
    static let shared = FileAccess()
    private let lock = NSLock()
    /// What is open, and which opening it was. The lock guards only this list and is never held while a disk is asked:
    /// one that doesn't answer would hold up everyone else, the main thread included.
    private var opened: [Data: (url: URL, turn: Int)] = [:]
    private var turns = 0
    /// Bookmarks being opened in the background, each only once at a time.
    private var asking: Set<Data> = []
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 16
        queue.qualityOfService = .utility
        return queue
    }()
    /// Called on the main thread with a bookmark macOS calls old and a fresh one for the same file.
    var renewed: (@MainActor (_ old: Data, _ new: Data) -> Void)?
    #if DEBUG
    /// Stands for a disk that takes its time: called where one is asked.
    var testDisk: (@Sendable (Data) -> Void)?
    #endif

    var count: Int { lock.withLock { opened.count } }

    /// Where the file is now, open for reading and writing. Nil when it is gone or its disk isn't connected.
    func open(_ bookmark: Data) -> URL? {
        let known = lock.withLock { opened[bookmark] }
        #if DEBUG
        testDisk?(bookmark)
        #endif
        if let known, (try? known.url.checkResourceIsReachable()) == true { return known.url }
        var isOld = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &isOld) else { return nil }
        guard url.startAccessingSecurityScopedResource() else { return url }
        // Someone else may have opened it meanwhile. Theirs stays, as it is already in use.
        let (kept, spare) = lock.withLock { () -> (URL, URL?) in
            let now = opened[bookmark]
            if let now, now.turn != known?.turn { return (now.url, url) }
            turns += 1
            opened[bookmark] = (url, turns)
            return (url, now?.url)
        }
        spare?.stopAccessingSecurityScopedResource()
        if isOld, let new = try? url.bookmarkData(options: .withSecurityScope) {
            DispatchQueue.main.async { MainActor.assumeIsolated { self.renewed?(bookmark, new) } }
        }
        return kept
    }

    /// Opens each by itself in the background, so that a slow disk holds up only its own files, and tells the main thread about each.
    func prepare(_ bookmarks: Set<Data>, then done: @escaping @MainActor (Data) -> Void) {
        for bookmark in bookmarks where lock.withLock({ asking.insert(bookmark).inserted }) {
            queue.addOperation { [self] in
                _ = open(bookmark)
                _ = lock.withLock { asking.remove(bookmark) }
                DispatchQueue.main.async { MainActor.assumeIsolated { done(bookmark) } }
            }
        }
    }

    /// Stops everything that isn't kept any more.
    func keepOnly(_ bookmarks: Set<Data>) {
        let gone = lock.withLock { () -> [URL] in
            let gone = opened.filter { !bookmarks.contains($0.key) }
            for bookmark in gone.keys { opened[bookmark] = nil }
            return gone.values.map(\.url)
        }
        gone.forEach { $0.stopAccessingSecurityScopedResource() }
    }

    func closeAll() { keepOnly([]) }
}

/// Knows every place where Makista keeps a file or folder of the user's: the bar, the photo frames, Downloads, the shelf and its results.
@MainActor enum KeptAccess {
    private static var following: Task<Void, Never>?

    static func start() {
        FileAccess.shared.renewed = replace
        Store.shared.observe { old, new in if old.dock != new.dock || old.island.resultsFolder != new.island.resultsFolder { follow() } }
        DataStore.shared.observe { old, new in if old.downloads.folder != new.downloads.folder { follow() } }
        watchShelf()
        // Makista may be up before a drive or a server is. What lies there could not be opened then and is tried again.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { follow() } }
        follow()
    }

    private static func watchShelf() {
        withObservationTracking { _ = SharedStore.shared.shelf } onChange: { DispatchQueue.main.async { MainActor.assumeIsolated { watchShelf(); follow() } } }
    }

    static var all: Set<Data> {
        let dock = Store.shared.settings.dock
        var found: [Data?] = (dock.items + dock.profiles.flatMap { $0.ownItems ?? [] }).map(\.bookmark)
        for widget in dock.profiles.flatMap(\.widgets) { found += widget.options.keys.filter { $0.hasSuffix(PlacedWidget.bookmarkEnding) }.map { widget.bookmark(String($0.dropLast(PlacedWidget.bookmarkEnding.count))) } }
        found.append(Store.shared.settings.island.resultsFolder?.bookmark)
        found.append(DataStore.shared.settings.downloads.folder?.bookmark)
        found += SharedStore.shared.shelf.map(\.bookmark)
        return Set(found.compactMap { $0 })
    }

    /// Opens what is new and closes what was removed. What was removed gets
    /// a few seconds, so that a copy under way or a "Put Back" isn't cut off.
    private static func follow() {
        following?.cancel()
        following = Task {
            // One that was removed while its disk made it wait is closed as well, by looking once more.
            FileAccess.shared.prepare(all) { if !all.contains($0) { follow() } }
            try? await Task.sleep(for: .seconds(12))
            guard !Task.isCancelled else { return }
            await DockTrash.waitUntilDone()
            FileAccess.shared.keepOnly(all)
        }
    }

    private static func replace(_ old: Data, _ new: Data) {
        func change(_ items: inout [DockItem]) { for i in items.indices where items[i].bookmark == old { items[i].bookmark = new } }
        var settings = Store.shared.settings
        change(&settings.dock.items)
        for i in settings.dock.profiles.indices {
            if var own = settings.dock.profiles[i].ownItems { change(&own); settings.dock.profiles[i].ownItems = own }
            for j in settings.dock.profiles[i].widgets.indices {
                for (key, value) in settings.dock.profiles[i].widgets[j].options where value == old.base64EncodedString() { settings.dock.profiles[i].widgets[j].options[key] = new.base64EncodedString() }
            }
        }
        if settings.island.resultsFolder?.bookmark == old { settings.island.resultsFolder?.bookmark = new }
        if settings != Store.shared.settings { Store.shared.settings = settings }
        if DataStore.shared.settings.downloads.folder?.bookmark == old { DataStore.shared.settings.downloads.folder?.bookmark = new }
        for i in SharedStore.shared.shelf.indices where SharedStore.shared.shelf[i].bookmark == old { SharedStore.shared.shelf[i].bookmark = new }
    }
}
