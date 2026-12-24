import Darwin
import Foundation
import IOKit
import Observation

/// The last readings, oldest first, for a graph.
struct SystemHistory: Equatable {
    private(set) var values: [Double] = []
    static let length = 60
    mutating func add(_ value: Double) {
        values.append(value)
        if values.count > Self.length { values.removeFirst(values.count - Self.length) }
    }
}

/// How busy the processor is.
@MainActor @Observable final class SystemProcessor: SystemReader {
    static let shared = SystemProcessor()
    enum CoreKind: Sendable { case efficiency, performance }

    /// 0...1 over all cores. Nil until the second reading.
    private(set) var total: Double?
    private(set) var cores: [Double] = []
    /// In the order of `cores`. Empty when this Mac does not say.
    let coreKinds: [CoreKind]
    private(set) var history = SystemHistory()

    @ObservationIgnored private(set) lazy var watch = SystemWatch(pausesWithScreen: true, start: { [loop] in loop.start() }, stop: { [loop] in loop.stop() })
    @ObservationIgnored private lazy var loop = SystemLoop(every: { SystemOptions.shared.pace(SystemOptions.shared.settings.refresh) }, needsTwo: true,
                                                           read: Self.ticks) { [weak self] in self?.take($0, $1) }

    private init() { coreKinds = Self.readKinds() }

    private func take(_ old: [[UInt32]]?, _ new: [[UInt32]]) {
        guard let old, old.count == new.count, !new.isEmpty else { return }
        var busy = 0.0, all = 0.0
        cores = zip(old, new).map { a, b in
            // The counters wrap at 32 bits.
            let d = (0..<Int(CPU_STATE_MAX)).map { Double(b[$0] &- a[$0]) }
            let sum = d.reduce(0, +), used = sum - d[Int(CPU_STATE_IDLE)]
            busy += used; all += sum
            return sum > 0 ? used / sum : 0
        }
        guard all > 0 else { return }
        total = busy / all
        history.add(busy / all)
    }

    /// Asking for the port each time would add a reference that nobody gives back.
    nonisolated fileprivate static let host = mach_host_self()

    @Sendable nonisolated private static func ticks() -> [[UInt32]] {
        var count: natural_t = 0, info: processor_info_array_t?, size: mach_msg_type_number_t = 0
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &count, &info, &size) == KERN_SUCCESS, let info else { return [] }
        defer { vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)), vm_size_t(Int(size) * MemoryLayout<integer_t>.stride)) }
        let states = Int(CPU_STATE_MAX)
        return (0..<Int(count)).map { core in (0..<states).map { UInt32(bitPattern: info[core * states + $0]) } }
    }

    private static func readKinds() -> [CoreKind] {
        let cpus = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        guard cpus != 0 else { return [] }
        defer { IOObjectRelease(cpus) }
        var found: [(Int, CoreKind)] = [], children: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(cpus, "IODeviceTree", &children) == KERN_SUCCESS else { return [] }
        SystemRegistry.each(children) { cpu in
            guard let id = SystemRegistry.value(cpu, "logical-cpu-id") as? Int,
                  let letter = (SystemRegistry.value(cpu, "cluster-type") as? Data)?.first else { return }
            found.append((id, letter == UInt8(ascii: "E") ? .efficiency : .performance))
        }
        return found.sorted { $0.0 < $1.0 }.map(\.1)
    }
}

/// Memory in use, counted as Activity Monitor counts it.
@MainActor @Observable final class SystemMemory: SystemReader {
    static let shared = SystemMemory()
    enum Pressure: Int, Sendable { case normal = 1, high = 2, critical = 4
        @MainActor var title: String {
            switch self {
            case .normal: t("Normal", "عادی")
            case .high: t("High", "زیاد")
            case .critical: t("Critical", "بحرانی")
            }
        }
    }
    struct Reading: Equatable, Sendable {
        var app: Int64 = 0, wired: Int64 = 0, compressed: Int64 = 0, cached: Int64 = 0
        var swapUsed: Int64 = 0
        /// Nil when macOS does not say.
        var pressure: Pressure?
        var total: Int64 = 0
        var used: Int64 { app + wired + compressed }
        var share: Double { total > 0 ? min(1, Double(used) / Double(total)) : 0 }
    }

    private(set) var reading: Reading?
    private(set) var history = SystemHistory()

    @ObservationIgnored private(set) lazy var watch = SystemWatch(pausesWithScreen: true, start: { [loop] in loop.start() }, stop: { [loop] in loop.stop() })
    @ObservationIgnored private lazy var loop = SystemLoop(every: { SystemOptions.shared.pace(SystemOptions.shared.settings.refresh) },
                                                           read: Self.read) { [weak self] _, new in
        guard let self, let new else { return }
        if new != reading { reading = new }
        history.add(new.share)
    }
    private init() {}

    @Sendable nonisolated private static func read() -> Reading? {
        var s = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &s) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(SystemProcessor.host, HOST_VM_INFO64, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let page = Int64(getpagesize())
        var r = Reading()
        r.app = max(0, Int64(s.internal_page_count) - Int64(s.purgeable_count)) * page
        r.wired = Int64(s.wire_count) * page
        r.compressed = Int64(s.compressor_page_count) * page
        r.cached = (Int64(s.external_page_count) + Int64(s.purgeable_count)) * page
        r.total = Int64(ProcessInfo.processInfo.physicalMemory)
        #if APPSTORE
        r.pressure = SystemPressure.shared.now
        #else
        var level: Int32 = 0, width = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &width, nil, 0) == 0 { r.pressure = Pressure(rawValue: Int(level)) }
        #endif
        var swap = xsw_usage(), size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 { r.swapUsed = Int64(swap.xsu_used) }
        return r
    }
}

#if APPSTORE
/// What macOS says about memory by itself. It speaks up when memory gets short and when that is over, so until then all is well.
private final class SystemPressure: @unchecked Sendable {
    static let shared = SystemPressure()
    private let lock = NSLock(), source = DispatchSource.makeMemoryPressureSource(eventMask: .all, queue: .global(qos: .utility))
    private var level = SystemMemory.Pressure.normal
    var now: SystemMemory.Pressure { lock.withLock { level } }
    private init() {
        source.setEventHandler { [weak self] in
            guard let self else { return }
            let said = source.data
            lock.withLock { self.level = said.contains(.critical) ? .critical : said.contains(.warning) ? .high : .normal }
        }
        source.activate()
    }
}
#endif

/// How busy the graphics processor is.
@MainActor @Observable final class SystemGraphics: SystemReader {
    static let shared = SystemGraphics()
    /// 0...1, of the busiest one when there are several. Nil when macOS does not say.
    private(set) var load: Double?
    private(set) var history = SystemHistory()

    @ObservationIgnored private(set) lazy var watch = SystemWatch(pausesWithScreen: true, start: { [loop] in loop.start() }, stop: { [loop] in loop.stop() })
    @ObservationIgnored private lazy var loop = SystemLoop(every: { SystemOptions.shared.pace(SystemOptions.shared.settings.refresh) },
                                                           read: Self.read) { [weak self] _, new in
        guard let self else { return }
        if new != load { load = new }
        if let new { history.add(new) }
    }
    private init() {}

    @Sendable nonisolated private static func read() -> Double? {
        var highest: Double?
        SystemRegistry.each(matching: "IOAccelerator") { gpu in
            let figures = SystemRegistry.value(gpu, "PerformanceStatistics") as? [String: Any]
            guard let busy = (figures?["Device Utilization %"] as? NSNumber)?.doubleValue else { return }
            highest = max(highest ?? 0, min(1, max(0, busy / 100)))
        }
        return highest
    }
}

/// Bytes that passed since the reading before, per second.
struct SystemFlow: Equatable, Sendable { var incoming = 0.0, outgoing = 0.0 }

/// Speed of everything read from and written to real drives.
@MainActor @Observable final class SystemDiskActivity: SystemReader {
    static let shared = SystemDiskActivity()
    /// Incoming is reading, outgoing is writing. Nil until the second reading.
    private(set) var speed: SystemFlow?
    private(set) var readHistory = SystemHistory()
    private(set) var writeHistory = SystemHistory()

    @ObservationIgnored private(set) lazy var watch = SystemWatch(pausesWithScreen: true, start: { [loop] in loop.start() }, stop: { [loop] in loop.stop() })
    @ObservationIgnored private lazy var loop = SystemLoop(every: { SystemOptions.shared.pace(SystemOptions.shared.settings.refresh) }, needsTwo: true,
                                                           read: Self.read) { [weak self] old, new in
        guard let self, let flow = SystemCounters.flow(old, new) else { return }
        if flow != speed { speed = flow }
        readHistory.add(flow.incoming); writeHistory.add(flow.outgoing)
    }
    private init() {}

    @Sendable nonisolated private static func read() -> SystemCounters {
        var counters = SystemCounters()
        SystemRegistry.each(matching: "IOBlockStorageDriver") { drive in
            // A disk image's traffic also reaches the drive it is stored on, so it would count twice.
            let link = IORegistryEntrySearchCFProperty(drive, kIOServicePlane, "Protocol Characteristics" as CFString, nil,
                                                       IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) as? [String: Any]
            guard link?["Physical Interconnect"] as? String != "Virtual Interface",
                  let figures = SystemRegistry.value(drive, "Statistics") as? [String: Any] else { return }
            var id: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(drive, &id)
            counters.values[String(id)] = .init(incoming: (figures["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0,
                                                outgoing: (figures["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0)
        }
        return counters
    }
}

/// Speed of the network, over Wi-Fi, cable and phone.
@MainActor @Observable final class SystemNetworkActivity: SystemReader {
    static let shared = SystemNetworkActivity()
    /// Nil until the second reading.
    private(set) var speed: SystemFlow?
    /// By interface, such as "en0".
    private(set) var interfaces: [String: SystemFlow] = [:]
    struct Histories: Equatable { var down = SystemHistory(), up = SystemHistory() }
    /// By interface too, for as long as it is there.
    private(set) var histories: [String: Histories] = [:]
    private(set) var downHistory = SystemHistory()
    private(set) var upHistory = SystemHistory()

    @ObservationIgnored private(set) lazy var watch = SystemWatch(pausesWithScreen: true, start: { [loop] in loop.start() }, stop: { [loop] in loop.stop() })
    @ObservationIgnored private lazy var loop = SystemLoop(every: { SystemOptions.shared.pace(SystemOptions.shared.settings.refresh) }, needsTwo: true,
                                                           read: Self.read) { [weak self] old, new in
        guard let self, let flow = SystemCounters.flow(old, new) else { return }
        if flow != speed { speed = flow }
        let each = SystemCounters.flows(old, new)
        if each != interfaces { interfaces = each }
        histories = Self.adding(each, to: histories)
        downHistory.add(flow.incoming); upHistory.add(flow.outgoing)
    }
    private init() {}

    nonisolated static func adding(_ flows: [String: SystemFlow], to histories: [String: Histories]) -> [String: Histories] {
        flows.reduce(into: [:]) { result, item in
            var history = histories[item.key] ?? Histories()
            history.down.add(item.value.incoming); history.up.add(item.value.outgoing)
            result[item.key] = history
        }
    }

    @Sendable nonisolated private static func read() -> SystemCounters {
        var counters = SystemCounters()
        var request: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0], size = 0
        guard sysctl(&request, 6, nil, &size, nil, 0) == 0, size > 0 else { return counters }
        // The list can grow between the two calls.
        size += 4096
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&request, 6, &bytes, &size, nil, 0) == 0 else { return counters }
        bytes.withUnsafeBytes { all in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= size {
                let length = Int(all.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                guard length > 0 else { return }
                defer { offset += length }
                guard all[offset + 3] == UInt8(RTM_IFINFO2), offset + MemoryLayout<if_msghdr2>.size <= size else { continue }
                let message = all.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                var letters = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                guard if_indextoname(UInt32(message.ifm_index), &letters) != nil else { continue }
                let name = String(cString: letters)
                // Tunnels and bridges carry traffic that a real interface counts as well.
                guard name.hasPrefix("en") || name.hasPrefix("pdp_ip") || name.hasPrefix("ppp") else { continue }
                counters.values[name] = .init(incoming: message.ifm_data.ifi_ibytes, outgoing: message.ifm_data.ifi_obytes)
            }
        }
        return counters
    }
}

/// Running totals, each under the thing it belongs to, so one that comes or goes makes no spike.
struct SystemCounters: Sendable {
    struct Pair: Sendable { var incoming: UInt64, outgoing: UInt64 }
    var time = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)
    var values: [String: Pair] = [:]

    static func flows(_ old: Self?, _ new: Self) -> [String: SystemFlow] {
        guard let old, new.time > old.time else { return [:] }
        let seconds = Double(new.time - old.time) / 1e9
        return new.values.reduce(into: [:]) { result, item in
            guard let before = old.values[item.key] else { return }
            result[item.key] = SystemFlow(incoming: Double(item.value.incoming >= before.incoming ? item.value.incoming - before.incoming : 0) / seconds,
                                          outgoing: Double(item.value.outgoing >= before.outgoing ? item.value.outgoing - before.outgoing : 0) / seconds)
        }
    }

    /// Nil when there is nothing to compare yet.
    static func flow(_ old: Self?, _ new: Self) -> SystemFlow? {
        guard old != nil else { return nil }
        return flows(old, new).values.reduce(into: SystemFlow()) { $0.incoming += $1.incoming; $0.outgoing += $1.outgoing }
    }
}

/// Reading of the I/O registry.
enum SystemRegistry {
    static func each(matching name: String, _ body: (io_registry_entry_t) -> Void) {
        var found: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(name), &found) == KERN_SUCCESS else { return }
        each(found, body)
    }

    /// Also gives the iterator back.
    static func each(_ iterator: io_iterator_t, _ body: (io_registry_entry_t) -> Void) {
        defer { IOObjectRelease(iterator) }
        while case let entry = IOIteratorNext(iterator), entry != 0 { body(entry); IOObjectRelease(entry) }
    }

    static func value(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}
