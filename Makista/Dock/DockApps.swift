import AppKit
import ApplicationServices
import Observation
import UniformTypeIdentifiers

extension URL {
    /// The path without a slash at its end, so two spellings of one place are equal.
    var plainPath: String { let p = path(percentEncoded: false); return p.count > 1 && p.hasSuffix("/") ? String(p.dropLast()) : p }
}

/// An app as the Dock shows it, running or not.
struct DockApp: Hashable, Identifiable {
    var bundleID: String?
    var path: String
    var name: String
    var pid: pid_t?
    var id: String { bundleID ?? path }
    func matches(_ item: DockItem) -> Bool {
        guard item.kind == .app else { return false }
        if let bundleID, let other = item.bundleID { return bundleID == other }
        return path == item.path
    }
    var running: NSRunningApplication? { pid.flatMap { NSRunningApplication(processIdentifier: $0) } }
}

/// Which apps are open, which is in front and which were used last. macOS tells; nothing is polled.
@MainActor @Observable final class DockAppList {
    static let shared = DockAppList()
    private(set) var running: [DockApp] = []
    private(set) var front: pid_t?
    /// Apps on their way up, by bundle identifier or path.
    private(set) var launching: Set<String> = []
    /// Closed apps, last used first.
    private(set) var recent: [DockApp] = []

    @ObservationIgnored var onFront: [(String?) -> Void] = []
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var file: URL { Store.folder.appending(path: "dock-recent-apps.json") }
    private struct Saved: Codable { var bundleID: String?; var path: String; var name: String }

    var frontBundleID: String? { front.flatMap { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier } }
    func isRunning(_ app: DockItem) -> DockApp? { running.first { $0.matches(app) } }

    func start() {
        guard observers.isEmpty else { return }
        #if APPSTORE
        let mayRemember = keepsRecent
        #else
        let mayRemember = true
        #endif
        if mayRemember, let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([Saved].self, from: data) {
            recent = saved.map { DockApp(bundleID: $0.bundleID, path: $0.path, name: $0.name) }
        }
        let center = NSWorkspace.shared.notificationCenter
        func on(_ name: Notification.Name, _ act: @escaping @MainActor (NSRunningApplication?) -> Void) {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated { act(app) }
            })
        }
        on(NSWorkspace.willLaunchApplicationNotification) { [weak self] app in if let app { self?.began(app) } }
        on(NSWorkspace.didLaunchApplicationNotification) { [weak self] app in
            if let app { self?.launching.remove(Self.key(app)) }
            self?.refresh()
        }
        on(NSWorkspace.didTerminateApplicationNotification) { [weak self] app in
            if let app { self?.launching.remove(Self.key(app)); self?.remember(app) }
            self?.refresh()
        }
        on(NSWorkspace.didActivateApplicationNotification) { [weak self] app in
            guard let self else { return }
            front = app?.processIdentifier
            refresh()
            for act in onFront { act(app?.bundleIdentifier) }
        }
        front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        refresh()
    }

    func stop() {
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []; launching = []
    }

    private static func key(_ app: NSRunningApplication) -> String { app.bundleIdentifier ?? app.bundleURL?.plainPath ?? "" }

    private func began(_ app: NSRunningApplication) {
        let key = Self.key(app)
        guard !key.isEmpty else { return }
        launching.insert(key)
        // Some apps never say that they are up.
        Task { [weak self] in try? await Task.sleep(for: .seconds(15)); self?.launching.remove(key) }
    }

    private func refresh() {
        let now = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }.compactMap(Self.app)
        // The order they were opened in, so nothing jumps around.
        let known = running.filter { old in now.contains { $0.pid == old.pid } }
        let next = known + now.filter { new in !known.contains { $0.pid == new.pid } }
        if next != running { running = next }
    }

    private static func app(_ app: NSRunningApplication) -> DockApp? {
        guard let url = app.bundleURL ?? app.executableURL else { return nil }
        return DockApp(bundleID: app.bundleIdentifier, path: url.plainPath, name: app.localizedName ?? url.deletingPathExtension().lastPathComponent, pid: app.processIdentifier)
    }

    #if APPSTORE
    /// Which apps were used is written down only while the bar is to show them.
    @ObservationIgnored private var keepsRecent = false
    /// Follows the switch in Settings. Turned off, or off at launch, what was written before is removed.
    func keepRecent(_ on: Bool) {
        keepsRecent = on
        guard !on else { return }
        if !recent.isEmpty { recent = [] }
        try? FileManager.default.removeItem(at: file)
    }
    #if DEBUG
    func testRemember(_ app: NSRunningApplication) { remember(app) }
    #endif
    #endif

    private func remember(_ gone: NSRunningApplication) {
        #if APPSTORE
        guard keepsRecent else { return }
        #endif
        guard gone.activationPolicy == .regular, var app = Self.app(gone), app.bundleID != Bundle.main.bundleIdentifier else { return }
        app.pid = nil
        recent.removeAll { $0.id == app.id }
        recent.insert(app, at: 0)
        recent = Array(recent.prefix(10))
        saveRecent()
    }
    func forgetRecent() { recent = []; saveRecent() }
    private func saveRecent() {
        try? JSONEncoder().encode(recent.map { Saved(bundleID: $0.bundleID, path: $0.path, name: $0.name) }).write(to: file, options: .atomic)
    }

    // MARK: Acting on apps

    /// Opens or comes back to an app the way the Mac's Dock does, new window included when it has none.
    static func open(_ url: URL, with files: [URL] = []) {
        let how = NSWorkspace.OpenConfiguration()
        how.activates = true
        let failed: @Sendable (NSRunningApplication?, Error?) -> Void = { _, error in
            guard let error else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { DockController.shared.say(error.localizedDescription) } }
        }
        if files.isEmpty { NSWorkspace.shared.openApplication(at: url, configuration: how, completionHandler: failed) }
        else { NSWorkspace.shared.open(files, withApplicationAt: url, configuration: how, completionHandler: failed) }
    }
}

/// Icons, kept so that a moving pointer never waits for one.
@MainActor enum DockIcons {
    private static var kept: [String: NSImage] = [:]
    static func clear() { kept = [:] }

    static func icon(_ path: String) -> NSImage {
        if let icon = kept[path] { return icon }
        if DockFar.isFar(path) {
            // Reading the answer is what has the view drawn again when it comes.
            if DockFar.shared.exists(path) { DockFar.shared.look(path) }
            return plain(path)
        }
        #if APPSTORE
        // Safari's usual place is a link, and in a sandbox its icon would carry a link's arrow.
        let icon = special(path) ?? NSWorkspace.shared.icon(forFile: URL(filePath: path).resolvingSymlinksInPath().path(percentEncoded: false))
        #else
        let icon = special(path) ?? NSWorkspace.shared.icon(forFile: path)
        #endif
        kept[path] = icon
        return icon
    }

    /// What a server's item looks like, read away from the main thread.
    static func keep(_ icon: NSImage?, for path: String) { kept[path] = icon ?? plain(path) }
    static func plain(_ path: String, isFolder: Bool = false) -> NSImage {
        NSWorkspace.shared.icon(for: isFolder ? .folder : UTType(filenameExtension: (path as NSString).pathExtension) ?? .data)
    }

    static func icon(_ item: DockItem) -> NSImage {
        guard let url = item.url else { return NSWorkspace.shared.icon(for: item.kind == .app ? .application : item.kind == .folder ? .folder : .data) }
        // A folder's own icon lies inside it, and Makista doesn't look inside before it may.
        if item.kind == .folder, !item.folder.mayRead { return special(item.path) ?? NSWorkspace.shared.icon(for: .folder) }
        if item.kind == .folder, kept[url.plainPath] == nil, DockFar.isFar(url.plainPath) { _ = icon(url.plainPath); return plain(url.plainPath, isFolder: true) }
        return icon(url.plainPath)
    }

    /// The Mac's own pictures for the usual folders, read from macOS rather than from the folders.
    private static func special(_ path: String) -> NSImage? {
        let home = KeptFile.home
        let names = ["Downloads": "DownloadsFolder", "Desktop": "DesktopFolderIcon", "Documents": "DocumentsFolderIcon", "Pictures": "PicturesFolderIcon",
                     "Music": "MusicFolderIcon", "Movies": "MovieFolderIcon", "Library": "LibraryFolderIcon", "Public": "PublicFolderIcon"]
        let name: String? = path == home ? "HomeFolderIcon" : path == "/Applications" ? "ApplicationsFolderIcon"
            : path.hasPrefix(home + "/") ? names[String(path.dropFirst(home.count + 1))] : nil
        return name.flatMap { NSImage(contentsOfFile: "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/\($0).icns") }
    }

    #if !APPSTORE
    /// Whether the Trash holds anything. Only its entry in the disk's directory is read, never what is inside.
    nonisolated static func trashIsFull() -> Bool? {
        var info = stat()
        let trash = NSHomeDirectory() + "/.Trash"
        guard lstat(trash, &info) == 0 else { return nil }
        var note = stat()
        return Int(info.st_nlink) - 2 - (lstat(trash + "/.DS_Store", &note) == 0 ? 1 : 0) > 0
    }
    #endif
}

// MARK: Tiles

/// Everything that can sit in the bar.
enum DockTile: Hashable, Identifiable {
    case item(DockItem), running(DockApp), recent(DockApp), divider(String), widget(PlacedWidget), pager, more, profiles, gap
    #if !APPSTORE
    case trash
    #else
    /// Stands where the apps go until there are some, and offers to add them.
    case invitation
    #endif

    var id: String {
        switch self {
        case .item(let i): i.id.uuidString
        case .running(let a): "run-" + (a.pid.map(String.init) ?? a.id)
        case .recent(let a): "old-" + a.id
        case .divider(let name): "line-" + name
        #if !APPSTORE
        case .trash: "trash"
        #else
        case .invitation: "invitation"
        #endif
        case .widget(let w): w.id.uuidString
        case .pager: "pager"
        case .more: "more"
        case .profiles: "profiles"
        case .gap: "gap"
        }
    }

    /// The app side of the bar. Folders and files at the end of the user's list stay beside the Trash, after the open apps.
    static func apps(items: [DockItem], running: [DockApp], recent: [DockApp], behavior: DockBehavior) -> [DockTile] {
        let split = (items.lastIndex { $0.kind == .app } ?? -1) + 1
        let head = items[..<split], tail = items[split...]
        // One icon per app, however many copies of it are open.
        var seen: Set<String> = []
        // Finder is always open and comes first, as in the Mac's Dock, unless the user has put it somewhere.
        #if APPSTORE
        // Here only as one of the open apps, when those are shown at all: the bar stands beside the Mac's Dock, which has Finder already.
        let finder = behavior.showsRunning ? running.first { app in app.bundleID == "com.apple.finder" && !items.contains { app.matches($0) } } : nil
        #else
        let finder = running.first { app in app.bundleID == "com.apple.finder" && !items.contains { app.matches($0) } }
        #endif
        if let finder { seen.insert(finder.id) }
        let others = behavior.showsRunning ? running.filter { app in !items.contains { app.matches($0) } && seen.insert(app.id).inserted } : []
        let old = behavior.showsRecent ? recent.filter { app in !items.contains { app.matches($0) } && !running.contains { $0.id == app.id } }.prefix(behavior.recentCount) : []
        var groups: [[DockTile]] = [(finder.map { [DockTile.running($0)] } ?? []) + head.map(DockTile.item), others.map(DockTile.running) + old.map(DockTile.recent)]
        #if !APPSTORE
        groups.append(tail.map(DockTile.item) + (behavior.showsTrash ? [.trash] : []))
        #else
        groups.append(tail.map(DockTile.item))
        #endif
        var out: [DockTile] = []
        for (i, group) in groups.enumerated() where !group.isEmpty {
            // The user's own separator does the job where there is one.
            func isLine(_ t: DockTile?) -> Bool { if case .item(let x)? = t { x.kind == .separator } else { false } }
            if behavior.autoSeparators, !out.isEmpty, !isLine(out.last), !isLine(group.first) { out.append(.divider(String(i))) }
            out += group
        }
        return out
    }
}
