import Foundation
import MakistaKit
import Observation
import PadKit

/// Another computer that Makista can wake, as the user described it.
struct WakeComputer: Codable, Hashable, Identifiable {
    /// How its packet travels. At home every device gets it; from outside the router has to pass it on.
    enum Reach: String, Codable, CaseIterable { case home, internet }
    /// What counts as an answer. Some VPN apps accept every connection themselves, so the first two wait for words only the computer can say.
    enum Proof: String, Codable, CaseIterable { case remoteDesktop, ssh, port
        var usualPort: Int { switch self { case .remoteDesktop: 3389; case .ssh: 22; case .port: 445 } }
    }
    enum Gap { case address, hardware, port }
    var id = UUID()
    var name = ""
    /// A name or an IP address.
    var address = ""
    var hardware = ""
    var reach = Reach.home
    var wakePort = 9
    var proof = Proof.remoteDesktop
    var port = 3389

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.read(.id, id); name = c.read(.name, name); address = c.read(.address, address); hardware = c.read(.hardware, hardware)
        reach = c.read(.reach, reach); wakePort = c.read(.wakePort, wakePort); proof = c.read(.proof, proof); port = c.read(.port, port)
    }

    var host: String { Wake.latin(address).trimmingCharacters(in: .whitespacesAndNewlines) }
    /// The first thing that keeps it from working.
    var gap: Gap? {
        if host.isEmpty || host.contains(where: \.isWhitespace) { return .address }
        if Wake.hardwareAddress(hardware) == nil { return .hardware }
        return (1...65_535).contains(wakePort) && (1...65_535).contains(port) ? nil : .port
    }
    var isComplete: Bool { gap == nil }
    /// Everything but the name. What was found out holds only for these.
    var details: WakeComputer { var d = self; d.name = ""; return d }
    @MainActor var title: String { name.isEmpty ? host.isEmpty ? t("New computer", "کامپیوتر تازه") : host : name }
}

/// The network part, without a window or a setting. Everything here waits, so it runs away from the main thread.
enum WakeNetwork {
    /// Lets macOS choose, which is the VPN when one is on. The other paths are the Mac's own Wi-Fi and Ethernet, by number.
    static let anyPath: UInt32 = 0

    static func ownPaths() -> [UInt32] {
        var first: UnsafeMutablePointer<ifaddrs>?, found: [UInt32] = []
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        for one in sequence(first: first, next: { $0?.pointee.ifa_next }) {
            guard let one = one?.pointee, let address = one.ifa_addr, String(cString: one.ifa_name).hasPrefix("en"), Int32(one.ifa_flags) & (IFF_UP | IFF_RUNNING) == IFF_UP | IFF_RUNNING else { continue }
            let isReal: Bool
            switch Int32(address.pointee.sa_family) {
            // 169.254 and fe80 are what a port gives itself when nobody answers it.
            case AF_INET: isReal = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) >> 16 != 0xA9FE }
            case AF_INET6: isReal = address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { withUnsafeBytes(of: $0.pointee.sin6_addr) { !($0[0] == 0xFE && $0[1] & 0xC0 == 0x80) } }
            default: continue
            }
            let index = if_nametoindex(one.ifa_name)
            if isReal, index != 0, !found.contains(index) { found.append(index) }
        }
        return found
    }

    /// A bare connection proves something only where no VPN can accept it in the computer's place.
    static func pathsToAsk(_ proof: WakeComputer.Proof, own: [UInt32], isThisMac: Bool) -> [UInt32] {
        if isThisMac { return [anyPath] }
        return proof == .port ? own : own + [anyPath]
    }

    struct Parcel: Equatable { var host: String, path: UInt32, toAll: Bool }
    /// Where the packet goes: at home to every device as well, because a sleeping computer has no address of its own.
    static func parcels(_ computer: WakeComputer, own: [UInt32]) -> [Parcel] {
        (computer.reach == .home ? own.map { Parcel(host: "255.255.255.255", path: $0, toAll: true) } : []) + (own + [anyPath]).map { Parcel(host: computer.host, path: $0, toAll: false) }
    }

    struct Place { var family: Int32, bytes: [UInt8]
        var isThisMac: Bool { family == AF_INET ? bytes.count > 4 && bytes[4] == 127 : bytes.count >= 24 && bytes[8..<23].allSatisfy { $0 == 0 } && bytes[23] == 1 }
    }
    static func places(_ host: String, _ port: Int, _ type: Int32) -> [Place] {
        var hints = addrinfo(), list: UnsafeMutablePointer<addrinfo>?
        hints.ai_socktype = type; hints.ai_family = AF_UNSPEC
        guard getaddrinfo(host, String(port), &hints, &list) == 0 else { return [] }
        defer { freeaddrinfo(list) }
        return sequence(first: list, next: { $0?.pointee.ai_next }).compactMap { one in
            guard let one = one?.pointee, let address = one.ai_addr else { return nil }
            return Place(family: one.ai_family, bytes: Array(UnsafeRawBufferPointer(start: address, count: Int(one.ai_addrlen))))
        }
    }

    private static func open(_ place: Place, _ type: Int32, _ path: UInt32) -> Int32? {
        let s = socket(place.family, type, 0)
        guard s >= 0 else { return nil }
        var on: Int32 = 1, index = path
        setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
        _ = fcntl(s, F_SETFD, FD_CLOEXEC)
        if path != anyPath {
            let done = place.family == AF_INET6 ? setsockopt(s, IPPROTO_IPV6, IPV6_BOUND_IF, &index, 4) : setsockopt(s, IPPROTO_IP, IP_BOUND_IF, &index, 4)
            if done != 0 { close(s); return nil }
        }
        return s
    }
    private static func with<T>(_ place: Place, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
        place.bytes.withUnsafeBytes { body($0.baseAddress!.assumingMemoryBound(to: sockaddr.self), socklen_t(place.bytes.count)) }
    }

    enum Posted: Equatable { case sent, blocked, failed }
    /// Sends the packet over every path, because nothing ever says that one was lost.
    static func send(_ computer: WakeComputer, own: [UInt32] = ownPaths()) -> Posted {
        guard let address = Wake.hardwareAddress(computer.hardware) else { return .failed }
        let packet = Wake.packet(address)
        var sent = false, refused = false
        for parcel in parcels(computer, own: own) {
            for place in places(parcel.host, computer.wakePort, SOCK_DGRAM) {
                guard let s = open(place, SOCK_DGRAM, parcel.path) else { continue }
                defer { close(s) }
                var on: Int32 = 1
                if parcel.toAll { setsockopt(s, SOL_SOCKET, SO_BROADCAST, &on, 4) }
                let isOut = with(place, { sendto(s, packet, packet.count, 0, $0, $1) }) == packet.count
                // macOS answers so when the Mac may not reach its local network. To a single silent device it says the same, so only the one to all counts.
                if !isOut, parcel.toAll, errno == EHOSTUNREACH || errno == EPERM || errno == EACCES { refused = true }
                // What only the VPN took never reaches a computer at home.
                if isOut, computer.reach == .internet || parcel.path != anyPath || own.isEmpty || place.isThisMac { sent = true }
            }
        }
        return refused ? .blocked : sent ? .sent : .failed
    }

    /// Ends the waiting of others.
    final class Halt: @unchecked Sendable {
        private let lock = NSLock()
        private var isSet = false
        var isOn: Bool { lock.withLock { isSet } }
        func callAsFunction() { lock.withLock { isSet = true } }
    }

    /// Whether the computer itself answers, over any path. The first yes is the answer; nobody waits for the slower paths.
    static func isAwake(_ computer: WakeComputer, within seconds: Double = 2.5) async -> Bool {
        let halt = Halt()
        return await withTaskCancellationHandler {
            let answers = AsyncStream<Bool> { stream in
                queue.async {
                    let places = Array(places(computer.host, computer.port, SOCK_STREAM).prefix(4)), group = DispatchGroup(), own = ownPaths()
                    for place in places {
                        for path in pathsToAsk(computer.proof, own: own, isThisMac: place.isThisMac) {
                            queue.async(group: group) { if ask(place, path, computer.proof, seconds, halt) { stream.yield(true) } }
                        }
                    }
                    group.notify(queue: queue) { stream.finish() }
                }
            }
            for await answer in answers { halt(); return answer }
            return false
        } onCancel: { halt() }
    }

    private static let queue = DispatchQueue(label: "app.makista.wake", qos: .userInitiated, attributes: .concurrent)
    static func away<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { c in queue.async { c.resume(returning: work()) } }
    }

    private static func ask(_ place: Place, _ path: UInt32, _ proof: WakeComputer.Proof, _ seconds: Double, _ halt: Halt) -> Bool {
        guard !halt.isOn, let s = open(place, SOCK_STREAM, path) else { return false }
        defer { close(s) }
        let end = DispatchTime.now().uptimeNanoseconds + UInt64(seconds * 1e9)
        /// Waits until the socket can be read or written. False when the time is over or nobody needs the answer any more.
        func wait(_ events: Int32) -> Bool {
            while !halt.isOn {
                let now = DispatchTime.now().uptimeNanoseconds
                guard now < end else { return false }
                var p = pollfd(fd: s, events: Int16(events), revents: 0)
                let got = poll(&p, 1, min(100, Int32((end - now) / 1_000_000) + 1))
                if got > 0 { return true }
                if got < 0, errno != EINTR { return false }
            }
            return false
        }
        _ = fcntl(s, F_SETFL, fcntl(s, F_GETFL) | O_NONBLOCK)
        if with(place, { connect(s, $0, $1) }) != 0 {
            guard errno == EINPROGRESS, wait(POLLOUT) else { return false }
            var problem: Int32 = 0, size = socklen_t(4)
            guard getsockopt(s, SOL_SOCKET, SO_ERROR, &problem, &size) == 0, problem == 0 else { return false }
        }
        if proof == .port { return true }
        if proof == .remoteDesktop {
            let question = Wake.remoteDesktopQuestion
            guard Darwin.send(s, question, question.count, 0) == question.count else { return false }
        }
        var answer: [UInt8] = [], part = [UInt8](repeating: 0, count: 256)
        while answer.count < 4096, wait(POLLIN) {
            let n = recv(s, &part, part.count, 0)
            if n < 0, errno == EAGAIN || errno == EINTR { continue }
            guard n > 0 else { return false }
            answer += part[0..<n]
            if let known = proof == .ssh ? Wake.isSSH(answer) : Wake.isRemoteDesktop(answer) { return known }
        }
        return false
    }
}

/// Wakes the computers the user added and waits until they answer. It asks nothing by itself: only when the menu opens, or a button is pressed.
@MainActor @Observable final class WakeData {
    static let shared = WakeData()
    enum State: Equatable { case unknown, asking, awake, silent, waking }
    enum Outcome: Equatable { case already, woke, silent, notSent, blocked, stopped }

    /// Packets go out this often, for this long. A computer that wakes needs a while before its network is back, so the asking goes on.
    struct Pace: Sendable { var resend = 20.0, sending = 60.0, asking = 3.0, whole = 120.0
        /// A network that is just coming back, or a question from macOS still open, gets this long.
        var patience = 15.0
    }

    private struct Known { var state: State, details: WakeComputer, ticket = UUID() }
    private struct Job { var details: WakeComputer, task: Task<Outcome, Never> }
    private var known: [UUID: Known] = [:]
    private var jobs: [UUID: Job] = [:]
    /// Called on every change, also while a menu is open.
    @ObservationIgnored var onChange: (@MainActor (UUID) -> Void)?

    private init() {
        // What was found out, and a waking in progress, belong to the details they began with.
        DataStore.shared.observe { old, new in
            guard old.computers != new.computers else { return }
            for before in old.computers where new.computers.first(where: { $0.id == before.id })?.details != before.details { WakeData.shared.stop(before.id) }
        }
    }

    func state(_ computer: WakeComputer) -> State { known[computer.id].flatMap { $0.details == computer.details ? $0.state : nil } ?? .unknown }
    func isWaking(_ id: UUID) -> Bool { jobs[id] != nil }
    private func set(_ state: State, _ computer: WakeComputer) { known[computer.id] = Known(state: state, details: computer.details); onChange?(computer.id) }

    /// Asks once.
    func look(at computer: WakeComputer) async {
        guard computer.isComplete, !isWaking(computer.id), state(computer) != .asking else { return }
        set(.asking, computer)
        let ticket = known[computer.id]?.ticket, awake = await WakeNetwork.isAwake(computer)
        // Something newer may have begun in the meantime.
        if known[computer.id]?.ticket == ticket { set(awake ? .awake : .silent, computer) }
    }

    func wake(_ computer: WakeComputer, pace: Pace = Pace()) async -> Outcome {
        guard computer.isComplete else { return .notSent }
        if let running = jobs[computer.id] { return await running.task.value }
        let task = Task { await Self.run(computer, pace) }
        jobs[computer.id] = Job(details: computer.details, task: task)
        set(.waking, computer)
        let outcome = await task.value
        // Stopped by hand: the line has moved on already, and may even belong to a new try.
        guard !task.isCancelled else { return .stopped }
        jobs[computer.id] = nil
        set(outcome == .already || outcome == .woke ? .awake : outcome == .silent ? .silent : .unknown, computer)
        return outcome
    }
    /// Takes effect at once; what still waits for the network ends unseen.
    func stop(_ id: UUID) {
        jobs.removeValue(forKey: id)?.task.cancel()
        known[id] = nil
        onChange?(id)
    }

    private nonisolated static func run(_ computer: WakeComputer, _ pace: Pace) async -> Outcome {
        if await WakeNetwork.isAwake(computer) { return .already }
        // This clock stands still while the Mac itself sleeps.
        let clock = SuspendingClock(), start = clock.now
        func passed() -> Double { let d = (clock.now - start).components; return Double(d.seconds) + Double(d.attoseconds) / 1e18 }
        var next = 0.0, last = WakeNetwork.Posted.failed, hasSent = false
        while !Task.isCancelled, passed() < pace.whole {
            if next < pace.sending, passed() >= next {
                // Three, since one alone is easily lost.
                for _ in 0..<3 where !Task.isCancelled {
                    last = await WakeNetwork.away { WakeNetwork.send(computer) }
                    guard last == .sent else { break }
                    hasSent = true
                    try? await Task.sleep(for: .milliseconds(200))
                }
                if hasSent { next = passed() + pace.resend } else if passed() > pace.patience { return last == .blocked ? .blocked : .notSent }
            }
            if await WakeNetwork.isAwake(computer) { return .woke }
            try? await Task.sleep(for: .seconds(pace.asking))
        }
        if Task.isCancelled { return .stopped }
        return await WakeNetwork.isAwake(computer) ? .woke : .silent
    }
}
