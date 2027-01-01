#if DEBUG && !APPSTORE
import AppKit
import MakistaKit
import PadKit
import SwiftUI

/// Waking a computer, tried against a made-up one on this Mac: `Makista --snapshot DIR --wake`. Nothing leaves the Mac.
@MainActor enum WakeCheck {
    static var failures = 0
    static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        if !ok { failures += 1 }
        print(ok ? "PASS" : "FAIL", name, ok ? "" : "— " + detail())
    }

    /// Sleeps until its packet comes, then answers on a TCP port in the way it is told to.
    final class Pretend: @unchecked Sendable {
        enum Way { case remoteDesktop, ssh, web, hangsUp, saysNothing }
        private let lock = NSLock(), way: Way, delay: Double
        private var heard: [[UInt8]] = [], sockets: [Int32] = [], isOver = false
        let udp: Int, tcp: Int
        private let reserved: Int32
        var packets: [[UInt8]] { lock.withLock { heard } }

        init(_ way: Way, awake: Bool, delay: Double = 0.5) {
            self.way = way; self.delay = delay
            (reserved, tcp) = Self.bound(SOCK_STREAM)
            let (u, port) = Self.bound(SOCK_DGRAM)
            udp = port; sockets = [u, reserved]
            if awake { serve() }
            Thread.detachNewThread { [self] in
                var buffer = [UInt8](repeating: 0, count: 300), isUp = awake
                while true {
                    let n = recv(u, &buffer, buffer.count, 0)
                    guard n > 0, !lock.withLock({ isOver }) else { return }
                    lock.withLock { heard.append(Array(buffer[0..<n])) }
                    if !isUp { isUp = true; Thread.detachNewThread { [self] in Thread.sleep(forTimeInterval: delay); serve() } }
                }
            }
        }
        private static func bound(_ type: Int32) -> (Int32, Int) {
            let s = socket(AF_INET, type, 0)
            var a = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size)
            a.sin_family = UInt8(AF_INET); a.sin_addr.s_addr = inet_addr("127.0.0.1")
            _ = withUnsafeMutablePointer(to: &a) { p in p.withMemoryRebound(to: sockaddr.self, capacity: 1) { q in bind(s, q, size); return getsockname(s, q, &size) } }
            return (s, Int(UInt16(bigEndian: a.sin_port)))
        }
        private func serve() {
            guard !lock.withLock({ isOver }) else { return }
            listen(reserved, 8)
            Thread.detachNewThread { [self] in
                while true {
                    let c = accept(reserved, nil, nil)
                    guard c >= 0 else { return }
                    var on: Int32 = 1; setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
                    var buffer = [UInt8](repeating: 0, count: 300)
                    switch way {
                    case .remoteDesktop:
                        let n = recv(c, &buffer, 300, 0)
                        // In two pieces, as a network may deliver it.
                        if n == Wake.remoteDesktopQuestion.count { _ = send(c, [3, 0, 0], 3, 0); usleep(60_000); _ = send(c, [19, 14, 0xD0, 0, 0, 0x12, 0x34, 0, 2, 0x2F, 8, 0, 8, 0, 0, 0] as [UInt8], 16, 0) }
                    case .ssh: _ = send(c, "SSH-2.0-pretend\r\n", 17, 0)
                    case .web: _ = send(c, "HTTP/1.1 400 Bad Request\r\n", 26, 0)
                    case .hangsUp: break
                    case .saysNothing: usleep(4_000_000)
                    }
                    close(c)
                }
            }
        }
        func end() { lock.withLock { isOver = true }; for s in sockets { shutdown(s, SHUT_RDWR); close(s) } }
    }

    static func computer(_ p: Pretend, _ proof: WakeComputer.Proof = .remoteDesktop) -> WakeComputer {
        var c = WakeComputer(); c.name = "Studio"; c.address = "127.0.0.1"; c.hardware = "02:00:5E:10:0A:BC"; c.reach = .internet; c.wakePort = p.udp; c.port = p.tcp; c.proof = proof
        return c
    }

    static func run(_ folder: String) async {
        setlinebuf(stdout)
        guard Store.folder.path.contains("MakistaTest") else { print("NOT A TEST FOLDER"); failures += 1; return }
        let dir = URL(filePath: folder), data = WakeData.shared, quick = WakeData.Pace(resend: 1, sending: 2, asking: 0.2, whole: 4, patience: 1)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        // What counts as an answer.
        for (way, proof, expected) in [(Pretend.Way.remoteDesktop, WakeComputer.Proof.remoteDesktop, true), (.ssh, .ssh, true), (.web, .remoteDesktop, false), (.web, .ssh, false), (.hangsUp, .remoteDesktop, false),
                                       (.saysNothing, .remoteDesktop, false), (.remoteDesktop, .ssh, false), (.hangsUp, .port, true)] {
            let p = Pretend(way, awake: true), got = await WakeNetwork.isAwake(computer(p, proof), within: 1)
            check("\(way) asked for \(proof)", got == expected); p.end()
        }

        // Already on: nothing is sent.
        var p = Pretend(.remoteDesktop, awake: true), c = computer(p)
        check("already on", await data.wake(c, pace: quick) == .already && p.packets.isEmpty && data.state(c) == .awake); p.end()

        // Asleep, then awake.
        p = Pretend(.remoteDesktop, awake: false); c = computer(p)
        DataStore.shared.settings.computers = [c]
        await data.look(at: c)
        check("asleep at first", data.state(c) == .silent)
        let waking = Task { await data.wake(c, pace: quick) }
        try? await Task.sleep(for: .milliseconds(300))
        check("waking meanwhile", data.isWaking(c.id))
        for language in AppLanguage.written {
            AppLanguage.use(language)
            let items = WakeMenu.shared.menuItems()
            check("its line says so", items.count == 1 && items[0].title.contains("Studio") && items[0].title.contains(pick("Stop", "توقف")), items.map(\.title).joined(separator: "|"))
        }
        let second = await data.wake(c, pace: quick), first = await waking.value
        check("it woke, for both who asked", first == .woke && second == .woke, "\(first) \(second)")
        check("with whole packets", !p.packets.isEmpty && p.packets.allSatisfy { $0 == Wake.packet([2, 0, 0x5E, 0x10, 0x0A, 0xBC]) }, "\(p.packets.count)")
        check("and is on", data.state(c) == .awake && !data.isWaking(c.id)); p.end()

        // Never answers, and stopped by hand.
        p = Pretend(.hangsUp, awake: false); c = computer(p)
        check("no answer is no success", await data.wake(c, pace: quick) == .silent && data.state(c) == .silent)
        check("sent again and again, then no more", p.packets.count >= 6 && p.packets.count <= 18, "\(p.packets.count)")
        let stopped = Task { await data.wake(c, pace: .init()) }
        try? await Task.sleep(for: .milliseconds(700)); data.stop(c.id)
        let begun = ContinuousClock.now, outcome = await stopped.value
        check("stopped soon", outcome == .stopped && ContinuousClock.now - begun < .seconds(4) && !data.isWaking(c.id), "\(outcome)"); p.end()

        // A path that takes the connection and then says nothing doesn't hold up the one that answers, and an edit ends what runs.
        p = Pretend(.remoteDesktop, awake: false); c = computer(p); DataStore.shared.settings.computers = [c]
        let edited = Task { await data.wake(c, pace: .init()) }
        try? await Task.sleep(for: .milliseconds(500))
        DataStore.shared.settings.computers[0].name = "Office"
        check("a new name changes nothing", data.isWaking(c.id))
        DataStore.shared.settings.computers[0].address = "localhost"
        check("a new address ends it at once", !data.isWaking(c.id) && data.state(DataStore.shared.settings.computers[0]) == .unknown)
        check("and its answer is dropped", await edited.value == .stopped && data.state(c) == .unknown); p.end()

        // Which way things go, without sending any of it.
        c.reach = .home
        check("at home to every device", WakeNetwork.parcels(c, own: [4, 7]) == [.init(host: "255.255.255.255", path: 4, toAll: true), .init(host: "255.255.255.255", path: 7, toAll: true)] + [4, 7, 0].map { .init(host: c.host, path: $0, toAll: false) })
        c.reach = .internet
        check("from outside only to its address", WakeNetwork.parcels(c, own: [4]) == [4, 0].map { .init(host: c.host, path: $0, toAll: false) })
        check("words are asked for everywhere", WakeNetwork.pathsToAsk(.remoteDesktop, own: [4], isThisMac: false) == [4, 0] && WakeNetwork.pathsToAsk(.ssh, own: [], isThisMac: false) == [0])
        check("a bare connection never through a VPN", WakeNetwork.pathsToAsk(.port, own: [4], isThisMac: false) == [4] && WakeNetwork.pathsToAsk(.port, own: [], isThisMac: false).isEmpty)
        check("nothing to send over", WakeNetwork.send({ var x = WakeComputer(); x.address = "127.0.0.1"; x.hardware = "no"; return x }()) == .failed)

        // Details that can't work.
        for change in [{ $0.address = "" }, { $0.hardware = "12:34" }, { $0.port = 0 }, { $0.wakePort = 70_000 }, { $0.address = "two words" }] as [(inout WakeComputer) -> Void] {
            var bad = computer(p); change(&bad)
            check("incomplete", !bad.isComplete); check("sends nothing", await data.wake(bad, pace: quick) == .notSent)
        }
        DataStore.shared.settings.computers = [WakeComputer()]
        check("no line for an unfinished one", WakeMenu.shared.menuItems().isEmpty)

        // Settings.
        check("settings from before", DataSettings.decode(Data(#"{"endpoints":[]}"#.utf8))?.computers == [])
        check("a computer with gaps", DataSettings.decode(Data(#"{"computers":[{"name":"A","proof":"new kind"}]}"#.utf8))?.computers.first.map { $0.name == "A" && $0.proof == .remoteDesktop && $0.wakePort == 9 } == true)
        var all = DataSettings(); all.computers = [computer(p, .ssh)]
        check("there and back", (try? JSONEncoder().encode(all)).flatMap(DataSettings.decode) == all)

        for language in AppLanguage.written {
            AppLanguage.use(language)
            for o in [WakeData.Outcome.already, .woke, .silent, .notSent, .stopped] { check("words", WakeMenu.words(o, "Studio").contains("Studio")) }
            check("where to allow it", WakeMenu.words(.blocked, "").contains("Local Network"))
            let host = NSHostingView(rootView: Form { WakeComputerRow(computer: .constant(computer(p)), opens: true) {} }.formStyle(.grouped).frame(width: 640, height: 480).environment(\.layoutDirection, language.direction).environment(\.locale, language.locale))
            let window = NSWindow(contentRect: NSRect(x: -9000, y: 0, width: 640, height: 480), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false; window.contentView = host; window.orderFrontRegardless()
            try? await Task.sleep(for: .milliseconds(600))
            check("the open row is drawn", host.fittingSize.height > 250, "\(host.fittingSize)")
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) { host.cacheDisplay(in: host.bounds, to: rep); try? rep.representation(using: .png, properties: [:])?.write(to: dir.appending(path: "computer-\(language).png")) }
            window.close()
        }
        print("DONE, \(failures) failed")
    }
}
#endif
