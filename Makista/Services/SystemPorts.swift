import AppKit
import Darwin
import Observation

/// Programs on this Mac that wait for connections, such as a web project being worked on. macOS shows only the user's own.
@MainActor @Observable final class SystemPorts: SystemReader {
    static let shared = SystemPorts()
    struct Server: Equatable, Identifiable, Sendable {
        var pid: pid_t
        var port: Int
        /// The program's file name, such as "node".
        var program: String
        /// The app it belongs to, when there is one.
        var app: String?
        /// Where it was started. Its last part is usually the project's name.
        var folder: URL?
        /// Other devices on the network can reach it too.
        var isOpenToNetwork: Bool
        /// Part of macOS, such as the AirPlay receiver.
        var isSystem: Bool
        var id: String { "\(pid):\(port)" }
        var project: String? { folder.flatMap { $0.path == "/" ? nil : $0.lastPathComponent } }
        var address: URL? { URL(string: "http://localhost:\(port)") }
    }
    /// Nil before the first reading.
    private(set) var all: [Server]?
    /// Without those the user ignores.
    var servers: [Server]? {
        let settings = SystemOptions.shared.settings
        return all?.filter { server in
            (settings.showSystemServers || !server.isSystem) &&
            !settings.ignoredPorts.contains(server.port) &&
            !settings.ignoredServerPrograms.contains { $0.caseInsensitiveCompare(server.program) == .orderedSame || $0.caseInsensitiveCompare(server.app ?? "") == .orderedSame }
        }
    }

    @ObservationIgnored private(set) lazy var watch = SystemWatch(pausesWithScreen: true, start: { [loop] in loop.start() }, stop: { [loop] in loop.stop() })
    @ObservationIgnored private lazy var loop = SystemLoop(every: { SystemOptions.shared.pace(SystemOptions.shared.settings.slowRefresh) },
                                                           read: Self.read) { [weak self] _, new in
        if let self, new != all { all = new }
    }
    private init() {}

    nonisolated static func programName(_ pid: pid_t) -> String? { path(pid).map { URL(fileURLWithPath: $0).lastPathComponent } }

    nonisolated private static func path(_ pid: pid_t) -> String? {
        var letters = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        return proc_pidpath(pid, &letters, UInt32(letters.count)) > 0 ? String(cString: letters) : nil
    }

    @Sendable nonisolated private static func read() -> [Server] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        guard count > 0 else { return [] }
        return pids.prefix(Int(count)).flatMap(servers(of:)).sorted { ($0.port, $0.pid) < ($1.port, $1.pid) }
    }

    nonisolated private static func servers(of pid: pid_t) -> [Server] {
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard pid > 0, size > 0 else { return [] }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var files = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / stride + 16)
        let filled = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &files, Int32(files.count * stride))
        guard filled > 0 else { return [] }
        // The same port often has one socket for IPv4 and one for IPv6.
        var ports: [Int: Bool] = [:]
        for file in files.prefix(Int(filled) / stride) where file.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var info = socket_fdinfo()
            let wanted = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, file.proc_fd, PROC_PIDFDSOCKETINFO, &info, wanted) == wanted,
                  info.psi.soi_kind == Int32(SOCKINFO_TCP) else { continue }
            let tcp = info.psi.soi_proto.pri_tcp
            guard tcp.tcpsi_state == Int32(TSI_S_LISTEN) else { continue }
            let port = Int(UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_lport).byteSwapped)
            guard port > 0 else { continue }
            let local: Bool
            if tcp.tcpsi_ini.insi_vflag & UInt8(INI_IPV4) != 0 {
                local = UInt32(bigEndian: tcp.tcpsi_ini.insi_laddr.ina_46.i46a_addr4.s_addr) >> 24 == 127
            } else {
                local = withUnsafeBytes(of: tcp.tcpsi_ini.insi_laddr.ina_6) { $0.dropLast().allSatisfy { $0 == 0 } && $0.last == 1 }
            }
            ports[port] = (ports[port] ?? false) || !local
        }
        guard !ports.isEmpty else { return [] }

        let program = path(pid)
        let app = program.flatMap { path in path.components(separatedBy: "/").first { $0.hasSuffix(".app") } }.map { String($0.dropLast(4)) }
        // The languages macOS brings along live in the same places, but what they run is the user's.
        let isSystem = program.map { path in
            (path.hasPrefix("/System/") || path.hasPrefix("/usr/libexec/")) && !["ruby", "perl", "python"].contains { path.lowercased().hasSuffix("/" + $0) }
        } ?? false
        var folders = proc_vnodepathinfo()
        let length = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        var folder: URL?
        if proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &folders, length) == length {
            let path = withUnsafeBytes(of: folders.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            // Only the text of the path is used. Looking inside could make macOS ask for permission.
            if !path.isEmpty { folder = URL(fileURLWithPath: path, isDirectory: true) }
        }
        return ports.map { Server(pid: pid, port: $0.key, program: program.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "\(pid)",
                                  app: app, folder: folder, isOpenToNetwork: $0.value, isSystem: isSystem) }
    }
}
