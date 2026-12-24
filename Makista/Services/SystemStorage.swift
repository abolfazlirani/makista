import AppKit
import DiskArbitration
import Observation

/// Room on the startup disk.
@MainActor @Observable final class SystemStorage: SystemReader {
    static let shared = SystemStorage()
    struct Reading: Equatable, Sendable {
        var total: Int64
        /// Empty right now.
        var free: Int64
        /// Also counts what macOS clears by itself when room is needed. This is Finder's figure.
        var available: Int64
    }
    private(set) var reading: Reading?
    var free: Int64? { reading.map { SystemOptions.shared.settings.countPurgeableSpace ? $0.available : $0.free } }
    var usedShare: Double? {
        guard let reading, let free, reading.total > 0 else { return nil }
        return min(1, max(0, 1 - Double(free) / Double(reading.total)))
    }

    @ObservationIgnored private(set) lazy var watch = SystemWatch(pausesWithScreen: true, start: { [loop] in loop.start() }, stop: { [loop] in loop.stop() })
    @ObservationIgnored private lazy var loop = SystemLoop(every: { SystemOptions.shared.pace(SystemOptions.shared.settings.storageRefresh) },
                                                           read: Self.read) { [weak self] _, new in
        if let self, let new, new != reading { reading = new }
    }
    private init() {}

    @Sendable nonisolated private static func read() -> Reading? {
        var url = URL(fileURLWithPath: "/")
        url.removeAllCachedResourceValues()
        guard let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
              let total = v.volumeTotalCapacity, let free = v.volumeAvailableCapacity else { return nil }
        let available = v.volumeAvailableCapacityForImportantUsage ?? 0
        return Reading(total: Int64(total), free: Int64(free), available: max(available, Int64(free)))
    }
}

/// Drives, disk images and shared folders that can be ejected.
@MainActor @Observable final class SystemVolumes: SystemReader {
    static let shared = SystemVolumes()
    enum Kind: Sendable { case drive, image, network
        var symbol: String {
            switch self {
            case .drive: "externaldrive"
            case .image: "opticaldiscdrive"
            case .network: "externaldrive.connected.to.line.below"
            }
        }
    }
    struct Volume: Equatable, Identifiable, Sendable {
        var url: URL
        var name: String
        var kind: Kind
        var total: Int64, free: Int64
        var id: URL { url }
    }
    private(set) var volumes: [Volume] = []
    #if !APPSTORE
    /// Being ejected now.
    private(set) var ejecting: Set<URL> = []
    #endif

    @ObservationIgnored private(set) lazy var watch = SystemWatch(pausesWithScreen: false, start: { [weak self] in self?.start() }, stop: { [weak self] in self?.stop() })
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    private init() {}

    private func start() {
        refresh()
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { SystemVolumes.shared.refresh() }
            })
        }
    }
    private func stop() {
        for o in observers { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        observers = []
    }

    func refresh() { Task { await refresh(measuring: nil) } }
    /// Also asks the drive at `path` itself how much is free on it now.
    func refresh(measuring path: String?) async {
        let found = await SystemWork.run { Self.read(measuring: path) }
        if found != volumes { volumes = found }
    }

    /// Asks macOS's list and never the volume, so a lost server cannot hang it.
    func isMounted(_ url: URL) async -> Bool {
        await SystemWork.run {
            var list: UnsafeMutablePointer<statfs>?
            let count = getmntinfo_r_np(&list, MNT_NOWAIT)
            guard count > 0, let list else { return true }
            defer { free(list) }
            return (0..<Int(count)).contains { URL(fileURLWithPath: Self.text(list[$0].f_mntonname), isDirectory: true) == url }
        }
    }

    #if !APPSTORE
    /// Ejects a volume and everything else on the same drive. Returns nil when it worked, or what to tell the user.
    func eject(_ volume: Volume) async -> String? {
        guard ejecting.insert(volume.url).inserted else { return nil }
        defer { ejecting.remove(volume.url); refresh() }
        do {
            try await Self.unmount(volume.url)
            return nil
        } catch {
            let pid = ((error as NSError).userInfo[NSFileManagerUnmountDissentingProcessIdentifierErrorKey] as? NSNumber)?.int32Value
            if let pid, let app = NSRunningApplication(processIdentifier: pid)?.localizedName ?? SystemPorts.programName(pid) {
                return t("“\(volume.name)” is in use by \(app). Close its files there and try again.",
                         "«\(volume.name)» را \(app) استفاده می‌کند. فایل‌هایش را آنجا ببندید و دوباره امتحان کنید.")
            }
            return t("“\(volume.name)” could not be ejected. Close its files and try again.",
                     "«\(volume.name)» خارج نشد. فایل‌هایش را ببندید و دوباره امتحان کنید.")
        }
    }
    #endif

    /// Before macOS begins, it asks the volume itself on the calling thread. A lost server doesn't answer, so that is never the main one.
    nonisolated private static func unmount(_ url: URL) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                FileManager.default.unmountVolume(at: url, options: [.allPartitionsAndEjectDisk, .withoutUI]) { error in
                    if let error { done.resume(throwing: error) } else { done.resume() }
                }
            }
        }
    }

    /// Uses only what the system already knows, so a sleeping drive stays asleep and a lost server cannot hang it.
    @Sendable nonisolated private static func read(measuring measured: String?) -> [Volume] {
        var list: UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&list, MNT_NOWAIT)
        guard count > 0, let list else { return [] }
        defer { free(list) }
        let session = DASessionCreate(kCFAllocatorDefault)
        return (0..<Int(count)).compactMap { i -> Volume? in
            var mount = list[i]
            let flags = Int32(bitPattern: mount.f_flags)
            guard flags & (MNT_DONTBROWSE | MNT_ROOTFS | MNT_SNAPSHOT) == 0 else { return nil }
            let path = text(mount.f_mntonname), url = URL(fileURLWithPath: path, isDirectory: true)
            if url.path(percentEncoded: false) == measured { mount = Self.measured(mount, at: path) }
            let room = room(blocks: mount.f_blocks, available: mount.f_bavail, size: mount.f_bsize)
            var volume = Volume(url: url, name: url.lastPathComponent, kind: .network, total: room.total, free: room.free)
            guard flags & MNT_LOCAL != 0 else { return volume }
            guard let session, let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, session, text(mount.f_mntfromname)),
                  let about = DADiskCopyDescription(disk) as? [CFString: Any] else { return nil }
            func flag(_ key: CFString) -> Bool? { (about[key] as? NSNumber)?.boolValue }
            let image = about[kDADiskDescriptionDeviceProtocolKey] as? String == "Virtual Interface"
            // An external drive often says it is not ejectable, though Finder ejects it.
            guard image || flag(kDADiskDescriptionMediaEjectableKey) == true || flag(kDADiskDescriptionMediaRemovableKey) == true
                    || flag(kDADiskDescriptionDeviceInternalKey) == false else { return nil }
            volume.kind = image ? .image : .drive
            if let name = about[kDADiskDescriptionVolumeNameKey] as? String, !name.isEmpty { volume.name = name }
            return volume
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The free space macOS has in its list stays as it was until somebody asks the drive. A server is never asked: a lost one would not answer.
    nonisolated static func measured(_ mount: statfs, at path: String) -> statfs {
        var fresh = statfs()
        guard Int32(bitPattern: mount.f_flags) & MNT_LOCAL != 0, statfs(path, &fresh) == 0, text(fresh.f_mntonname) == path else { return mount }
        return fresh
    }

    /// Zero for what can't be true: some servers report no limit as a huge size, and a share over its quota as less than nothing free.
    nonisolated static func room(blocks: UInt64, available: UInt64, size: UInt32) -> (total: Int64, free: Int64) {
        func bytes(_ count: UInt64) -> Int64 {
            let (bytes, tooLarge) = count.multipliedReportingOverflow(by: UInt64(size))
            return tooLarge ? 0 : Int64(exactly: bytes) ?? 0
        }
        return (bytes(blocks), available > blocks ? 0 : bytes(available))
    }

    nonisolated private static func text<T>(_ field: T) -> String {
        withUnsafeBytes(of: field) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
