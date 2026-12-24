import AppKit
import Observation

enum MusicPlayer: String, Codable, CaseIterable, Identifiable, Sendable {
    #if APPSTORE
    case music
    var bundleID: String { "com.apple.Music" }
    /// What the player itself posts when its song or state changes.
    var notice: Notification.Name { Notification.Name("com.apple.Music.playerInfo") }
    var lengthScale: Double { 1 }
    var suite: String { "hook" }
    #else
    case music, spotify
    var bundleID: String { self == .music ? "com.apple.Music" : "com.spotify.client" }
    /// What the player itself posts when its song or state changes.
    var notice: Notification.Name { Notification.Name(self == .music ? "com.apple.Music.playerInfo" : "com.spotify.client.PlaybackStateChanged") }
    /// Spotify gives lengths in milliseconds.
    var lengthScale: Double { self == .music ? 1 : 1000 }
    var suite: String { self == .music ? "hook" : "spfy" }
    #endif
    var id: Self { self }
    var isInstalled: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil }
    var process: pid_t? { NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first { !$0.isTerminated }?.processIdentifier }
    /// Product names stay as they are in both languages.
    #if APPSTORE
    @MainActor var title: String { "Music" }
    #else
    @MainActor var title: String { self == .music ? "Music" : "Spotify" }
    #endif
}

struct PlayingTrack: Equatable, Sendable {
    enum State: Equatable, Sendable { case playing, paused, stopped }
    var player: MusicPlayer
    var state: State
    var title: String
    var artist: String
    var album: String
    /// Nil for radio and other endless streams.
    var duration: Double?
    /// Where it was at `sampled`. Use `position(at:)`, which moves on by itself.
    var position: Double
    var sampled: Date
    var trackID: String

    func position(at now: Date) -> Double {
        let value = position + (state == .playing ? max(0, now.timeIntervalSince(sampled)) : 0)
        return duration.map { min(value, $0) } ?? value
    }
    /// The same track at the place the player gives, or nil when that is where it should be by now.
    func moved(to place: Double, at now: Date) -> PlayingTrack? {
        guard abs(place - position(at: now)) > 1 else { return nil }
        var track = self
        track.position = max(0, place); track.sampled = now
        return track
    }
}

/// Apple events built by hand, because AppleScript itself may only run on the main thread.
enum PlayerEvents {
    static func code(_ text: String) -> FourCharCode { text.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }

    static func property(_ name: String, of container: NSAppleEventDescriptor = .null()) -> NSAppleEventDescriptor? {
        specifier(want: "prop", form: "prop", data: NSAppleEventDescriptor(typeCode: code(name)), of: container)
    }
    static func element(_ kind: String, _ index: Int32, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        specifier(want: kind, form: "indx", data: NSAppleEventDescriptor(int32: index), of: container)
    }
    private static func specifier(want: String, form: String, data: NSAppleEventDescriptor, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(NSAppleEventDescriptor(typeCode: code(want)), forKeyword: code("want"))
        record.setDescriptor(NSAppleEventDescriptor(enumCode: code(form)), forKeyword: code("form"))
        record.setDescriptor(data, forKeyword: code("seld"))
        record.setDescriptor(container, forKeyword: code("from"))
        return record.coerce(toDescriptorType: code("obj "))
    }

    @discardableResult
    static func send(_ suite: String, _ event: String, to process: pid_t, object: NSAppleEventDescriptor? = nil, data: NSAppleEventDescriptor? = nil) throws -> NSAppleEventDescriptor? {
        let message = NSAppleEventDescriptor(eventClass: code(suite), eventID: code(event), targetDescriptor: NSAppleEventDescriptor(processIdentifier: process),
                                             returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        if let object { message.setParam(object, forKeyword: code("----")) }
        if let data { message.setParam(data, forKeyword: code("data")) }
        let reply = try message.sendEvent(options: [.waitForReply, .neverInteract], timeout: 3)
        if let number = reply.paramDescriptor(forKeyword: code("errn"))?.int32Value, number != 0 { throw NSError(domain: NSOSStatusErrorDomain, code: Int(number)) }
        return reply.paramDescriptor(forKeyword: code("----"))
    }

    static func get(_ object: NSAppleEventDescriptor?, from process: pid_t) throws -> NSAppleEventDescriptor? {
        guard let object else { return nil }
        return try send("core", "getd", to: process, object: object)
    }
    static func set(_ object: NSAppleEventDescriptor?, to value: NSAppleEventDescriptor, in process: pid_t) throws {
        guard let object else { return }
        try send("core", "setd", to: process, object: object, data: value)
    }

    /// Whether macOS lets Makista control the player. Only `ask` shows the system's question, and the player must be open.
    static func permission(_ player: MusicPlayer, ask: Bool) -> OSStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: player.bundleID)
        guard let address = target.aeDesc else { return OSStatus(procNotFound) }
        #if APPSTORE
        // Only what Music's own list of access groups allows is asked for: reading, and the playback buttons.
        return AEDeterminePermissionToAutomateTarget(address, code("core"), code("getd"), ask)
        #else
        return AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, ask)
        #endif
    }

    static func read(_ player: MusicPlayer, _ process: pid_t) throws -> PlayingTrack? {
        let state: PlayingTrack.State
        switch try get(property("pPlS"), from: process)?.enumCodeValue {
        case code("kPSP"), code("kPSF"), code("kPSR"): state = .playing
        case code("kPSp"): state = .paused
        default: return nil
        }
        let track = property("pTrk")
        // A stream may leave out some of these, so each is asked for on its own.
        func text(_ name: String) -> String { track.flatMap { try? get(property(name, of: $0), from: process)?.stringValue } ?? "" }
        let length = track.flatMap { try? get(property("pDur", of: $0), from: process)?.doubleValue }.map { $0 / player.lengthScale }
        let title = text("pnam"), position = (try? get(property("pPos"), from: process)?.doubleValue) ?? 0, sampled = Date.now
        let artist = text("pArt"), album = text("pAlb"), id = text(player == .music ? "pPIS" : "ID  ")
        return PlayingTrack(player: player, state: state, title: title, artist: artist, album: album, duration: length.flatMap { $0 > 0 ? $0 : nil },
                            position: max(0, position), sampled: sampled, trackID: id.isEmpty ? [title, artist, album].joined(separator: "\u{1F}") : id)
    }

    static func artwork(_ process: pid_t) -> Data? {
        guard let track = property("pTrk"), let art = element("cArt", 1, of: track) else { return nil }
        for name in ["pRaw", "pPCT"] {
            if let data = try? get(property(name, of: art), from: process)?.data, data.count > 64 { return data }
        }
        return nil
    }
    #if !APPSTORE
    static func artworkAddress(_ process: pid_t) -> URL? {
        guard let track = property("pTrk"), let text = try? get(property("aUrl", of: track), from: process)?.stringValue else { return nil }
        return URL(string: text)
    }
    #endif
}

/// What the music players are playing. Nothing is asked of a player until the user connects it.
@MainActor @Observable final class NowPlayingData {
    static let shared = NowPlayingData()
    enum Connection: Equatable { case notInstalled, notConnected, notRunning, denied, connected }

    /// `problem(.nothingPlaying)` when connected players are quiet.
    private(set) var state = DataState<PlayingTrack>.idle
    private(set) var artwork: NSImage?
    private(set) var connections: [MusicPlayer: Connection] = [:]

    @ObservationIgnored private let holder = WatchHolder()
    @ObservationIgnored private let queue = DispatchQueue(label: "app.makista.players", qos: .userInitiated)
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    @ObservationIgnored private var placeTimer: Timer?
    @ObservationIgnored private var tracks: [MusicPlayer: PlayingTrack] = [:]
    @ObservationIgnored private var artworkID = ""
    @ObservationIgnored private var artworkTask: Task<Void, Never>?
    @ObservationIgnored private let refresher = Refresher()

    private init() {
        DataStore.shared.observe { old, new in if old.players != new.players { NowPlayingData.shared.changed() } }
    }

    private var chosen: [MusicPlayer] { DataStore.shared.settings.players.connected }

    /// In a view: `.task { await NowPlayingData.shared.watch() }`.
    func watch() async { await holder.hold(start: start, stop: stop) }

    private func start() {
        for player in MusicPlayer.allCases {
            let center = DistributedNotificationCenter.default()
            observers.append((center, center.addObserver(forName: player.notice, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { if NowPlayingData.shared.chosen.contains(player) { NowPlayingData.shared.changed() } }
            }))
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didLaunchApplicationNotification] {
            observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { note in
                let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                MainActor.assumeIsolated { if MusicPlayer.allCases.contains(where: { $0.bundleID == id }) { NowPlayingData.shared.changed() } }
            }))
        }
        // Time asleep isn't time played.
        observers.append((center, center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { NowPlayingData.shared.changed() } }))
        // Music says nothing when the user moves within a song.
        let timer = Timer(timeInterval: 5, repeats: true) { _ in MainActor.assumeIsolated { NowPlayingData.shared.followPlace() } }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        placeTimer = timer
        changed()
    }

    private func stop() {
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        placeTimer?.invalidate(); placeTimer = nil
    }

    /// Asks the player for the place alone, and only while a song plays.
    private func followPlace() {
        guard let track = state.value, track.state == .playing, track.duration != nil, let process = track.player.process else { return }
        Task {
            let found = await onQueue { () -> (place: Double, time: Date)? in
                guard PlayerEvents.permission(track.player, ask: false) == noErr,
                      let place = try? PlayerEvents.get(PlayerEvents.property("pPos"), from: process)?.doubleValue else { return nil }
                return (place, .now)
            }
            // If the state changed meanwhile, that is newer than this answer.
            guard let found, state.value == track, tracks[track.player] == track, let moved = track.moved(to: found.place, at: found.time) else { return }
            tracks[track.player] = moved
            state = .ready(moved)
        }
    }

    private func changed() { if holder.isHeld { Task { await refresh() } } }

    private func onQueue<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { done in queue.async { done.resume(returning: work()) } }
    }

    /// Only from a button: macOS then asks whether Makista may control the player.
    func connect(_ player: MusicPlayer) async {
        guard player.isInstalled else { connections[player] = .notInstalled; return }
        guard player.process != nil else { connections[player] = .notRunning; return }
        let answer = await onQueue { PlayerEvents.permission(player, ask: true) }
        connections[player] = Self.connection(answer)
        guard answer == noErr else { return }
        if !chosen.contains(player) { DataStore.shared.settings.players.connected.append(player) }
        await refresh()
    }

    func disconnect(_ player: MusicPlayer) {
        DataStore.shared.settings.players.connected.removeAll { $0 == player }
        connections[player] = .notConnected
    }

    nonisolated static func connection(_ status: OSStatus) -> Connection {
        switch Int(status) {
        case Int(noErr): .connected
        case errAEEventNotPermitted: .denied
        case Int(procNotFound): .notRunning
        default: .notConnected
        }
    }

    func refresh() async { await refresher.now { await self.read() } }

    private func read() async {
        for player in MusicPlayer.allCases {
            guard player.isInstalled else { connections[player] = .notInstalled; tracks[player] = nil; continue }
            guard chosen.contains(player) else { connections[player] = .notConnected; tracks[player] = nil; continue }
            guard let process = player.process else { connections[player] = .notRunning; tracks[player] = nil; continue }
            let (status, track) = await onQueue { () -> (OSStatus, PlayingTrack?) in
                // Checked without asking, so a permission taken back never brings up a question here.
                let status = PlayerEvents.permission(player, ask: false)
                return (status, status == noErr ? try? PlayerEvents.read(player, process) : nil)
            }
            connections[player] = Self.connection(status)
            tracks[player] = track
        }
        show()
    }

    private func show() {
        let order = [DataStore.shared.settings.players.preferred] + MusicPlayer.allCases
        let all = order.compactMap { tracks[$0] }
        if let best = all.first(where: { $0.state == .playing }) ?? all.first {
            state = .ready(best)
            loadArtwork(best)
            return
        }
        artworkTask?.cancel(); artwork = nil; artworkID = ""
        if chosen.isEmpty { state = .problem(.notConnected(DataStore.shared.settings.players.preferred.title)); return }
        if let denied = chosen.first(where: { connections[$0] == .denied }) { state = .problem(.notAllowed(denied.title)); return }
        // The permission was reset since, so the user has to connect again.
        if let lost = chosen.first(where: { connections[$0] == .notConnected }) { state = .problem(.notConnected(lost.title)); return }
        if let closed = chosen.first, chosen.allSatisfy({ connections[$0] == .notRunning || connections[$0] == .notInstalled }) { state = .problem(.notRunning(closed.title)); return }
        state = .problem(.nothingPlaying)
    }

    private func loadArtwork(_ track: PlayingTrack) {
        let id = track.player.rawValue + track.trackID
        guard id != artworkID else { return }
        artworkID = id
        artwork = nil
        artworkTask?.cancel()
        guard let process = track.player.process else { return }
        #if !APPSTORE
        let mayLoad = DataStore.shared.settings.players.loadsSpotifyArtwork
        #endif
        artworkTask = Task {
            // Just after a song changes its artwork can be missing for a moment, so it is asked for twice.
            for wait in [0.0, 1.5] {
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled else { return }
                var data: Data?
                if track.player == .music { data = await onQueue { PlayerEvents.artwork(process) } }
                #if !APPSTORE
                if track.player != .music, mayLoad, let url = await onQueue({ PlayerEvents.artworkAddress(process) }), url.scheme == "https" {
                    data = try? await WebAccess.session().data(for: WebAccess.request(url)).0
                }
                #endif
                guard !Task.isCancelled, artworkID == id else { return }
                if let data, let image = NSImage(data: data) { artwork = image; return }
            }
        }
    }

    // MARK: Controls

    func playPause() { command { try PlayerEvents.send($0.suite, "PlPs", to: $1) } }
    func next() { command { try PlayerEvents.send($0.suite, "Next", to: $1) } }
    func previous() { command { try PlayerEvents.send($0.suite, "Prev", to: $1) } }

    func seek(to seconds: Double) {
        guard var track = state.value else { return }
        let place = min(max(0, seconds), track.duration ?? .greatestFiniteMagnitude)
        track.position = place
        track.sampled = .now
        state = .ready(track)
        command { try PlayerEvents.set(PlayerEvents.property("pPos"), to: NSAppleEventDescriptor(double: place), in: $1) }
    }

    private func command(_ work: @escaping @Sendable (MusicPlayer, pid_t) throws -> Void) {
        guard let player = state.value?.player ?? chosen.first(where: { connections[$0] == .connected }), let process = player.process else { return }
        Task {
            await onQueue { if PlayerEvents.permission(player, ask: false) == noErr { try? work(player, process) } }
            await refresh()
        }
    }
}
