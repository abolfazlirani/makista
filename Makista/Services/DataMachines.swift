import Foundation
import Observation

// MARK: Containers

struct ContainerInfo: Equatable, Sendable, Identifiable {
    var id: String
    var name: String
    var image: String
    var isRunning: Bool
    /// The engine's own word: running, exited, paused…
    var state: String
    /// The engine's own English line, such as "Up 3 hours".
    var status: String
    /// Ports open on this Mac.
    var ports: [Int]
}

struct ContainerList: Equatable, Sendable {
    var engine: String
    var containers: [ContainerInfo]
    var running: Int { containers.count(where: \.isRunning) }
}

enum ContainerEngine {
    static func sockets(home: String = NSHomeDirectory()) -> [(name: String, path: String)] {
        [("Docker", home + "/.docker/run/docker.sock"), ("OrbStack", home + "/.orbstack/run/docker.sock"), ("Colima", home + "/.colima/default/docker.sock"),
         ("Rancher Desktop", home + "/.rd/docker.sock"), ("Docker", "/var/run/docker.sock")]
    }

    static func list(chosen: String) throws -> ContainerList {
        let own = (chosen as NSString).expandingTildeInPath
        let places = chosen.isEmpty ? sockets() : [((own as NSString).lastPathComponent, own)]
        // A socket file can stay behind after its engine stops, so the next one gets a try.
        for place in places where FileManager.default.fileExists(atPath: place.path) {
            guard let answer = try? get("/containers/json?all=1", socket: place.path) else { continue }
            guard answer.status == 200 else { throw DataProblem.unexpectedStatus(answer.status) }
            return ContainerList(engine: place.name, containers: try parse(answer.body))
        }
        throw DataProblem.socketMissing
    }

    static func parse(_ data: Data) throws -> [ContainerInfo] {
        struct Port: Decodable { var PublicPort: Int? }
        struct Item: Decodable { var Id: String; var Names: [String]?; var Image: String?; var State: String?; var Status: String?; var Ports: [Port]? }
        guard let items = try? JSONDecoder().decode([Item].self, from: data) else { throw DataProblem.badAnswer }
        return items.map { item in
            let name = item.Names?.first.map { $0.hasPrefix("/") ? String($0.dropFirst()) : $0 } ?? String(item.Id.prefix(12))
            return ContainerInfo(id: item.Id, name: name, image: item.Image ?? "", isRunning: item.State == "running", state: item.State ?? "", status: item.Status ?? "",
                             ports: Array(Set((item.Ports ?? []).compactMap(\.PublicPort))).sorted())
        }.sorted { ($0.isRunning ? 0 : 1, $0.name) < ($1.isRunning ? 0 : 1, $1.name) }
    }

    /// One read-only request over the engine's own socket on this Mac.
    static func get(_ path: String, socket: String, timeout: Int = 5) throws -> (status: Int, body: Data) {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(socket.utf8), room = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count < room else { throw DataProblem.badAddress }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        let handle = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard handle >= 0 else { throw DataProblem.noAnswer }
        defer { close(handle) }
        var limit = timeval(tv_sec: timeout, tv_usec: 0), quiet: Int32 = 1
        setsockopt(handle, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(handle, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(handle, SOL_SOCKET, SO_NOSIGPIPE, &quiet, socklen_t(MemoryLayout<Int32>.size))
        let joined = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(handle, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        guard joined == 0 else { throw DataProblem.noAnswer }

        // HTTP 1.0 makes the engine close the connection at the end instead of keeping it open.
        let request = Array("GET \(path) HTTP/1.0\r\nHost: localhost\r\nAccept: application/json\r\n\r\n".utf8)
        guard send(handle, request, request.count, 0) == request.count else { throw DataProblem.noAnswer }
        var all = Data(), buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let n = recv(handle, &buffer, buffer.count, 0)
            if n == 0 { break }
            guard n > 0 else { throw errno == EAGAIN ? DataProblem.timedOut : DataProblem.noAnswer }
            all.append(contentsOf: buffer[..<n])
            guard all.count < 32_000_000 else { throw DataProblem.badAnswer }
        }
        guard let answer = split(all) else { throw DataProblem.badAnswer }
        return answer
    }

    static func split(_ data: Data) -> (status: Int, body: Data)? {
        guard let gap = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = String(decoding: data[..<gap.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let first = head[0].split(separator: " ")
        guard first.count > 1, first[0].hasPrefix("HTTP/"), let status = Int(first[1]) else { return nil }
        var body = Data(data[gap.upperBound...])
        if head.contains(where: { $0.lowercased().hasPrefix("transfer-encoding:") && $0.lowercased().contains("chunked") }) {
            guard let joined = unchunk(body) else { return nil }
            body = joined
        }
        return (status, body)
    }

    private static func unchunk(_ data: Data) -> Data? {
        var out = Data(), rest = data[...]
        let newLine = Data("\r\n".utf8)
        while let end = rest.range(of: newLine) {
            guard let size = Int(String(decoding: rest[..<end.lowerBound], as: UTF8.self).split(separator: ";").first ?? "", radix: 16), size >= 0 else { return nil }
            if size == 0 { return out }
            guard rest.distance(from: end.upperBound, to: rest.endIndex) >= size + 2 else { return nil }
            out += rest[end.upperBound..<end.upperBound + size]
            rest = rest[(end.upperBound + size + 2)...]
        }
        return nil
    }
}

/// Docker, OrbStack or Colima containers, read from the engine's socket on this Mac.
@MainActor @Observable final class ContainerData {
    static let shared = ContainerData()
    private(set) var state = DataState<ContainerList>.idle
    @ObservationIgnored private let refresher = Refresher()

    private init() {
        DataStore.shared.observe { old, new in if old.containers != new.containers { ContainerData.shared.refresher.nowIfWatched { await ContainerData.shared.read() } } }
    }
    func watch() async { await refresher.watch(every: { max(2, DataStore.shared.settings.containers.interval) }) { await self.read() } }
    func refresh() async { await refresher.now { await self.read() } }

    private func read() async {
        let choice = DataStore.shared.settings.containers
        state.beginLoading()
        do {
            var list = try await offMain { try ContainerEngine.list(chosen: choice.socket) }
            if !choice.showsStopped { list.containers.removeAll { !$0.isRunning } }
            state = .ready(list)
        } catch { state = .problem(.from(error)) }
    }
}

// MARK: Simulators

struct SimulatorInfo: Equatable, Sendable, Identifiable {
    var id: String
    var name: String
    /// "iOS 27.3"
    var system: String
    var isRunning: Bool
    var isBusy: Bool
}

enum SimulatorList {
    static func parse(_ data: Data) throws -> [SimulatorInfo] {
        struct Device: Decodable { var udid: String; var name: String; var state: String; var isAvailable: Bool? }
        struct Answer: Decodable { var devices: [String: [Device]] }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { throw DataProblem.badAnswer }
        return answer.devices.flatMap { runtime, devices in
            devices.filter { $0.isAvailable ?? true }.map {
                SimulatorInfo(id: $0.udid, name: $0.name, system: system(runtime), isRunning: $0.state == "Booted", isBusy: $0.state != "Booted" && $0.state != "Shutdown")
            }
        }.sorted { a, b in
            if a.isRunning != b.isRunning { return a.isRunning }
            if a.system != b.system { return a.system.localizedStandardCompare(b.system) == .orderedDescending }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    /// "com.apple.CoreSimulator.SimRuntime.iOS-27-3" becomes "iOS 27.3".
    static func system(_ runtime: String) -> String {
        let parts = (runtime.split(separator: ".").last ?? "").split(separator: "-")
        guard let name = parts.first else { return runtime }
        return parts.count > 1 ? name + " " + parts.dropFirst().joined(separator: ".") : String(name)
    }
}

@MainActor @Observable final class SimulatorData {
    static let shared = SimulatorData()
    private(set) var state = DataState<[SimulatorInfo]>.idle
    /// Why the last start or stop didn't work.
    private(set) var actionProblem: DataProblem?
    @ObservationIgnored private let refresher = Refresher()

    private init() {
        DataStore.shared.observe { old, new in if old.simulators != new.simulators { SimulatorData.shared.refresher.nowIfWatched { await SimulatorData.shared.read() } } }
    }
    func watch() async { await refresher.watch(every: { max(5, DataStore.shared.settings.simulators.interval) }) { await self.read() } }
    func refresh() async { await refresher.now { await self.read() } }

    func start(_ simulator: SimulatorInfo) async { await act(["boot", simulator.id]) }
    func stop(_ simulator: SimulatorInfo) async { await act(["shutdown", simulator.id]) }

    private func act(_ arguments: [String]) async {
        actionProblem = nil
        do { _ = try await Self.simctl(arguments, timeout: 90) } catch { actionProblem = .from(error) }
        await refresh()
    }

    private func read() async {
        state.beginLoading()
        do {
            let all = try SimulatorList.parse(await Self.simctl(["list", "devices", "available", "--json"], timeout: 30))
            state = .ready(DataStore.shared.settings.simulators.onlyRunning ? all.filter(\.isRunning) : all)
        } catch { state = .problem(.from(error)) }
    }

    private static func simctl(_ arguments: [String], timeout: TimeInterval) async throws -> Data {
        guard await ToolRunner.hasDeveloperTools() else { throw DataProblem.developerToolsMissing }
        let out = try await ToolRunner.run("/usr/bin/xcrun", ["simctl"] + arguments, timeout: timeout)
        if out.status == 0 { return out.data }
        // The smaller command-line tools come without simulators.
        throw out.errors.contains("unable to find utility") ? DataProblem.toolMissing("Xcode") : .failed(out.errors.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
