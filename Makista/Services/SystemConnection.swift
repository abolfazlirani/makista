import Foundation
import Network
import Observation
import SystemConfiguration

/// Whether the Mac is online, and how. Follows macOS's notices and sends nothing.
@MainActor @Observable final class SystemConnection: SystemReader {
    static let shared = SystemConnection()
    enum Link: Sendable { case wifi, cable, phone, other
        @MainActor var title: String {
            switch self {
            case .wifi: t("Wi-Fi", "وای‌فای")
            case .cable: t("Cable", "کابل")
            case .phone: t("Mobile data", "دادهٔ همراه")
            case .other: t("Other", "دیگر")
            }
        }
        var symbol: String {
            switch self {
            case .wifi: "wifi"
            case .cable: "cable.connector"
            case .phone: "antenna.radiowaves.left.and.right"
            case .other: "network"
            }
        }
    }
    /// Nil until macOS answers, which takes a moment.
    private(set) var isOnline: Bool?
    private(set) var link: Link?
    /// A phone's hotspot or another connection that may cost money.
    private(set) var isCostly = false
    /// Low Data Mode.
    private(set) var isLowData = false

    @ObservationIgnored private(set) lazy var watch = SystemWatch(pausesWithScreen: false, start: { [weak self] in self?.start() }, stop: { [weak self] in
        self?.monitor?.cancel()
        self?.monitor = nil
    })
    @ObservationIgnored private var monitor: NWPathMonitor?
    private init() {}

    private func start() {
        // A cancelled monitor cannot start again.
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in MainActor.assumeIsolated { SystemConnection.shared.take(path) } }
        monitor.start(queue: .main)
        self.monitor = monitor
    }

    private func take(_ path: NWPath) {
        guard monitor != nil else { return }
        let online = path.status == .satisfied
        // Under a VPN the path is "other" and lists the real interface next to it.
        let kinds = path.availableInterfaces.map(\.type)
        let new: Link? = !online ? nil
            : path.usesInterfaceType(.wifi) ? .wifi : path.usesInterfaceType(.wiredEthernet) ? .cable : path.usesInterfaceType(.cellular) ? .phone
            : kinds.contains(.wifi) ? .wifi : kinds.contains(.wiredEthernet) ? .cable : .other
        if online != isOnline { isOnline = online }
        if new != link { link = new }
        if path.isExpensive != isCostly { isCostly = path.isExpensive }
        if path.isConstrained != isLowData { isLowData = path.isConstrained }
    }
}

/// VPN connections. Follows macOS's notices and has no timer.
@MainActor @Observable final class SystemVPN: SystemReader {
    static let shared = SystemVPN()
    struct Tunnel: Equatable, Identifiable, Sendable {
        /// The interface, such as "utun4".
        var id: String
        /// The name in System Settings, when it has one.
        var name: String?
    }
    /// All that carry an address, with the ignored ones, so Settings can list them.
    private(set) var all: [Tunnel] = []
    var tunnels: [Tunnel] { all.filter { !SystemOptions.shared.settings.ignoredTunnels.contains($0.id) } }
    var isConnected: Bool { !tunnels.isEmpty }

    @ObservationIgnored private(set) lazy var watch = SystemWatch(pausesWithScreen: false, start: { [weak self] in self?.start() }, stop: { [weak self] in
        if let store = self?.store { SCDynamicStoreSetDispatchQueue(store, nil) }
        self?.store = nil
    })
    @ObservationIgnored private var store: SCDynamicStore?
    private init() {}

    private func start() {
        store = SCDynamicStoreCreate(nil, "Makista" as CFString, { _, _, _ in MainActor.assumeIsolated { SystemVPN.shared.refresh() } }, nil)
        if let store {
            SCDynamicStoreSetNotificationKeys(store, nil, ["State:/Network/Interface/[^/]+/IPv[46]", "State:/Network/Service/[^/]+/IPv[46]"] as CFArray)
            SCDynamicStoreSetDispatchQueue(store, .main)
        }
        refresh()
    }

    func refresh() {
        Task {
            let new = await SystemWork.run(Self.read)
            if new != all { all = new }
        }
    }

    @Sendable nonisolated private static func read() -> [Tunnel] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        var found: Set<String> = []
        for item in sequence(first: first, next: { $0?.pointee.ifa_next }) {
            guard let entry = item?.pointee, let address = entry.ifa_addr, entry.ifa_flags & UInt32(IFF_UP) != 0 else { continue }
            let name = String(cString: entry.ifa_name)
            guard ["utun", "ipsec", "ppp", "tun", "tap"].contains(where: name.hasPrefix) else { continue }
            switch Int32(address.pointee.sa_family) {
            case AF_INET: found.insert(name)
            case AF_INET6:
                // macOS keeps tunnels of its own, to an iPhone for example. They only have private addresses.
                let start = UnsafeRawPointer(address).loadUnaligned(fromByteOffset: MemoryLayout<sockaddr_in6>.offset(of: \.sin6_addr) ?? 8, as: UInt8.self)
                if start & 0xE0 == 0x20 { found.insert(name) }
            default: break
            }
        }
        guard !found.isEmpty else { return [] }
        let names = serviceNames()
        return found.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { Tunnel(id: $0, name: names[$0]) }
    }

    /// Names of the network services, by interface.
    nonisolated private static func serviceNames() -> [String: String] {
        guard let store = SCDynamicStoreCreate(nil, "Makista" as CFString, nil, nil),
              let states = SCDynamicStoreCopyMultiple(store, nil, ["State:/Network/Service/[^/]+/IPv[46]"] as CFArray) as? [String: [String: Any]] else { return [:] }
        return states.reduce(into: [:]) { names, item in
            let parts = item.key.split(separator: "/")
            guard parts.count == 5, let interface = item.value["InterfaceName"] as? String,
                  let service = SCDynamicStoreCopyValue(store, "Setup:/Network/Service/\(parts[3])" as CFString) as? [String: Any],
                  let name = service["UserDefinedName"] as? String else { return }
            names[interface] = name
        }
    }
}
