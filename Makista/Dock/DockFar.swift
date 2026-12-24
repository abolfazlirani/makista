import AppKit
import Observation

/// Things in the Dock that lie on a server. One that has gone away can keep whoever asks about a file waiting for minutes,
/// so the main thread only reads what was last seen here, and the asking is done elsewhere.
@MainActor @Observable final class DockFar {
    static let shared = DockFar()

    /// Whether each path was there, once its server has answered.
    private var seen: [String: Bool] = [:]
    /// Goes up when a disk comes or goes, so that views look again.
    private var disks = 0
    @ObservationIgnored private var asking: Set<String> = []

    /// Something nobody has answered for yet counts as being there.
    func exists(_ path: String) -> Bool {
        _ = disks
        guard Self.isFar(path) else { return FileManager.default.fileExists(atPath: path) }
        if let known = seen[path] { return known }
        look(path)
        return true
    }

    /// Asks once at a time, however often it is called.
    func look(_ path: String) {
        guard asking.insert(path).inserted else { return }
        Task { _ = await ask(path); asking.remove(path) }
    }

    /// Waits for a fresh answer and remembers it.
    func ask(_ path: String) async -> Bool {
        let (there, icon) = await withCheckedContinuation { done in
            Self.queue.addOperation {
                let there = Self.probe(path)
                done.resume(returning: (there, there ? Self.picture(path) : nil))
            }
        }
        DockIcons.keep(icon, for: path)
        seen[path] = there
        return there
    }
    /// Its own few threads, so that a server that doesn't answer holds up nothing else in Makista.
    nonisolated private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 4
        queue.qualityOfService = .utility
        return queue
    }()

    func refresh(disks changed: Bool = false) {
        if changed { disks += 1 }
        for path in seen.keys { if Self.isFar(path) { look(path) } else { seen[path] = nil } }
    }

    /// Opens something kept in the Dock or shows it in Finder. A server is waited for first, away from the main thread.
    static func go(to url: URL, reveals: Bool = false) {
        func now() { if reveals { NSWorkspace.shared.activateFileViewerSelecting([url]) } else { NSWorkspace.shared.open(url) } }
        let path = url.plainPath
        guard isFar(path) else { now(); return }
        Task {
            if await shared.ask(path) { now() } else { DockController.shared.say(gone(url.lastPathComponent)) }
        }
    }
    static func gone(_ name: String) -> String { t("“\(name)” isn’t there any more.", "\u{200F}«\(name)» دیگر سر جایش نیست.") }

    // MARK: Disks

    /// The disk a path lies on and whether it is a server's, from the list macOS keeps. No disk is asked anything.
    nonisolated static func disk(of path: String) -> (place: String, isFar: Bool) {
        #if DEBUG
        if let far = testFar, path.hasPrefix(far) { return (far, true) }
        #endif
        var list: UnsafeMutablePointer<statfs>?
        let count = Int(getmntinfo_r_np(&list, MNT_NOWAIT))
        defer { free(list) }
        var best = (place: "/", isFar: false)
        for i in 0..<max(0, count) {
            guard var disk = list?[i] else { break }
            let place = withUnsafeBytes(of: &disk.f_mntonname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            if place.count > best.place.count, path == place || path.hasPrefix(place + "/") { best = (place, disk.f_flags & UInt32(MNT_LOCAL) == 0) }
        }
        return best
    }
    nonisolated static func isFar(_ path: String) -> Bool { disk(of: path).isFar }

    /// Whether files can be moved into a folder by renaming them, which is never so between two disks.
    nonisolated static func share(_ urls: [URL], with folder: URL) -> Bool {
        let home = disk(of: folder.plainPath)
        var there = stat()
        guard home.isFar || stat(folder.plainPath, &there) == 0 else { return false }
        return urls.allSatisfy { url in
            let own = disk(of: url.plainPath)
            if home.isFar || own.isFar { return own.place == home.place }
            var here = stat()
            return lstat(url.plainPath, &here) == 0 && here.st_dev == there.st_dev
        }
    }

    nonisolated private static func probe(_ path: String) -> Bool {
        #if DEBUG
        if testFar != nil { Thread.sleep(forTimeInterval: 0.6) }
        #endif
        return FileManager.default.fileExists(atPath: path)
    }

    /// Drawn at once, as an icon otherwise goes back to its file when it is first shown.
    nonisolated private static func picture(_ path: String) -> NSImage? {
        var size = CGRect(x: 0, y: 0, width: 256, height: 256)
        return NSWorkspace.shared.icon(forFile: path).cgImage(forProposedRect: &size, context: nil, hints: nil).map { NSImage(cgImage: $0, size: size.size) }
    }

    #if DEBUG
    /// A folder that stands for a slow server.
    nonisolated(unsafe) static var testFar: String?
    #endif
}
