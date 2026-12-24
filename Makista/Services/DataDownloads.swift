import AppKit
import Observation
import UniformTypeIdentifiers

struct DownloadItem: Equatable, Sendable, Identifiable {
    var url: URL
    var name: String
    var size: Int64
    var added: Date
    var kind: String
    var isFolder: Bool
    var isPartial: Bool
    /// 0...1 when the browser says how much is still to come.
    var progress: Double?
    var id: String { url.path(percentEncoded: false) }
}

enum DownloadScan {
    /// Names browsers and download tools give to files that aren't finished.
    static let partialEndings: Set<String> = ["crdownload", "download", "part", "opdownload", "partial", "aria2", "!ut", "ytdl"]

    static func isPartial(_ url: URL) -> Bool { partialEndings.contains(url.pathExtension.lowercased()) }

    /// Newest first.
    static func items(in folder: URL, showsHidden: Bool = false) throws -> [DownloadItem] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .addedToDirectoryDateKey, .creationDateKey, .isDirectoryKey, .localizedTypeDescriptionKey, .isPackageKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: showsHidden ? [] : .skipsHiddenFiles) else { throw DataProblem.folderMissing }
        return urls.compactMap { url in
            guard let v = try? url.resourceValues(forKeys: keys) else { return nil }
            let partial = isPartial(url), folderLike = v.isDirectory ?? false
            let safari = partial && folderLike ? safariProgress(url) : nil
            return DownloadItem(url: url, name: partial ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent, size: safari?.done ?? Int64(v.fileSize ?? 0),
                                added: v.addedToDirectoryDate ?? v.creationDate ?? .distantPast, kind: v.localizedTypeDescription ?? "",
                                isFolder: folderLike && !(v.isPackage ?? false) && !partial, isPartial: partial, progress: safari?.share)
        }.sorted { ($0.added, $0.name) > ($1.added, $1.name) }
    }

    /// Safari keeps a small note of its progress inside the unfinished download.
    static func safariProgress(_ package: URL) -> (done: Int64, share: Double?)? {
        guard let data = try? Data(contentsOf: package.appending(path: "Info.plist")),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let done = (plist["DownloadEntryProgressBytesSoFar"] as? NSNumber)?.int64Value else { return nil }
        let total = (plist["DownloadEntryProgressTotalToLoad"] as? NSNumber)?.int64Value ?? 0
        return (done, total > 0 ? min(1, Double(done) / Double(total)) : nil)
    }
}

/// Works out what finished between two looks at the folder.
struct DownloadTracker {
    private var sizes: [String: Int64]?
    private var growing: Set<String> = []

    /// A file has finished once it has its real name and its size held still between two looks.
    /// `unsettled` asks for one more look soon.
    mutating func update(_ items: [DownloadItem]) -> (finished: [DownloadItem], growing: Set<String>, unsettled: Bool) {
        let whole = items.filter { !$0.isPartial }
        let new = Dictionary(whole.map { ($0.id, $0.size) }) { a, _ in a }
        // What was already there on the first look isn't news.
        guard let old = sizes else { sizes = new; return ([], [], false) }
        var finished: [DownloadItem] = [], still: Set<String> = []
        for item in whole {
            guard let before = old[item.id] else { still.insert(item.id); continue }
            if growing.contains(item.id) { if before == item.size { finished.append(item) } else { still.insert(item.id) } }
        }
        sizes = new
        growing = still
        return (finished, still, !still.isEmpty)
    }
}

/// The folder the user picked for downloads: what is new, what is on its way and what just finished.
@MainActor @Observable final class DownloadsData {
    static let shared = DownloadsData()
    /// Newest first, finished files only.
    private(set) var state = DataState<[DownloadItem]>.idle
    private(set) var inProgress: [DownloadItem] = []
    /// Newest first; since Makista began watching.
    private(set) var finished: [DownloadItem] = []

    /// Called for each download that finishes while something watches.
    @ObservationIgnored var onFinish: [(DownloadItem) -> Void] = []
    @ObservationIgnored private let holder = WatchHolder()
    @ObservationIgnored private var watcher: FolderWatcher?
    @ObservationIgnored private var tracker = DownloadTracker()
    @ObservationIgnored private var subscriber: Any?
    @ObservationIgnored private var published: [ObjectIdentifier: Progress] = [:]
    @ObservationIgnored private var observations: [ObjectIdentifier: NSKeyValueObservation] = [:]
    @ObservationIgnored private var lastProgress = Date.distantPast
    @ObservationIgnored private var settle: Task<Void, Never>?
    @ObservationIgnored private let refresher = Refresher()

    private init() {
        DataStore.shared.observe { old, new in
            guard old.downloads != new.downloads else { return }
            let me = DownloadsData.shared
            if old.downloads.folder != new.downloads.folder { me.finished = []; me.tracker = DownloadTracker(); if me.holder.isHeld { me.stop(); me.start() } }
            else if me.holder.isHeld { Task { await me.refresh() } }
        }
    }

    /// Only from a button. Choosing the folder in the panel is what lets Makista read it.
    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = t("Watch", "زیر نظر بگیر")
        panel.message = t("Choose the folder your downloads go to.", "پوشه‌ای را انتخاب کنید که دانلودها در آن ذخیره می‌شوند.")
        panel.directoryURL = .downloadsDirectory
        NSApp.activate()
        if panel.runModal() == .OK, let url = panel.url { DataStore.shared.settings.downloads.folder = PickedFolder(url) }
    }

    func watch() async { await holder.hold(start: start, stop: stop) }

    private func start() {
        guard let folder = DataStore.shared.settings.downloads.folder else { state = .problem(.nothingChosen); return }
        let url = folder.url
        tracker = DownloadTracker()
        watcher = FolderWatcher([url], latency: 0.3) { DownloadsData.shared.look() }
        // Safari, Chrome and others tell macOS how far each download is.
        subscriber = Progress.addSubscriber(forFileURL: url) { progress in
            MainActor.assumeIsolated { DownloadsData.shared.follow(progress) }
            return { MainActor.assumeIsolated { DownloadsData.shared.unfollow(progress) } }
        }
        look()
    }

    private func stop() {
        watcher?.stop(); watcher = nil
        if let subscriber { Progress.removeSubscriber(subscriber) }
        subscriber = nil
        settle?.cancel()
        published = [:]; observations = [:]
        inProgress = []
    }

    private func follow(_ progress: Progress) {
        let id = ObjectIdentifier(progress)
        published[id] = progress
        observations[id] = progress.observe(\.fractionCompleted) { _, _ in DispatchQueue.main.async { DownloadsData.shared.progressed() } }
        look()
    }
    private func unfollow(_ progress: Progress) { published[ObjectIdentifier(progress)] = nil; observations[ObjectIdentifier(progress)] = nil; look() }

    /// Several times a second is more than an eye needs.
    private func progressed() {
        guard Date.now.timeIntervalSince(lastProgress) > 0.25 else { return }
        lastProgress = .now
        inProgress = withPublished(inProgress)
    }

    private func withPublished(_ items: [DownloadItem]) -> [DownloadItem] {
        guard !published.isEmpty else { return items }
        func bare(_ path: String) -> String { DownloadScan.partialEndings.contains((path as NSString).pathExtension.lowercased()) ? (path as NSString).deletingPathExtension : path }
        // What comes from another app has its address only in the details, not in `fileURL`.
        func file(_ progress: Progress) -> URL? { progress.userInfo[.fileURLKey] as? URL ?? progress.fileURL }
        return items.map { item in
            guard let progress = published.values.first(where: { file($0).map { bare($0.resolvingSymlinksInPath().path(percentEncoded: false)) == bare(item.url.resolvingSymlinksInPath().path(percentEncoded: false)) } ?? false }),
                  !progress.isIndeterminate else { return item }
            var item = item
            item.progress = min(max(progress.fractionCompleted, 0), 1)
            if progress.completedUnitCount > 0 { item.size = progress.completedUnitCount }
            return item
        }
    }

    private func look() { if holder.isHeld { Task { await refresh() } } }
    func refresh() async { await refresher.now { await self.read() } }

    private func read() async {
        let choice = DataStore.shared.settings.downloads
        guard let folder = choice.folder else { state = .problem(.nothingChosen); inProgress = []; return }
        state.beginLoading()
        do {
            let items = try await offMain { try DownloadScan.items(in: folder.url, showsHidden: choice.showsHidden) }
            guard DataStore.shared.settings.downloads.folder == choice.folder else { return }
            let news = tracker.update(items)
            state = .ready(Array(items.filter { !$0.isPartial }.prefix(max(1, choice.limit))))
            inProgress = withPublished(items.filter { $0.isPartial || news.growing.contains($0.id) })
            finished = Array((news.finished + finished.filter { old in items.contains { $0.id == old.id } && !news.finished.contains { $0.id == old.id } }).prefix(max(1, choice.limit)))
            for item in news.finished { onFinish.forEach { $0(item) } }
            settle?.cancel()
            if news.unsettled { settle = Task { try? await Task.sleep(for: .seconds(1.2)); if !Task.isCancelled { look() } } }
        } catch { state = .problem(.from(error)); inProgress = [] }
    }
}
