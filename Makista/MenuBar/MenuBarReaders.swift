import CoreLocation
import CoreWLAN
import EventKit
import IOKit
import MakistaKit
import Observation
import SwiftUI

// What only the menu bar shows. Everything else comes from the readers in Services.

// MARK: Response time

/// One echo request and its answer, over the kind of socket macOS lets every app use.
enum MenuBarEcho {
    enum Problem: Error, Equatable { case unknownHost, noAnswer, unreachable }

    static func host(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = text.contains("://") ? URL(string: text)?.host() ?? "" : text
        guard !name.isEmpty, name.count < 254, !name.hasPrefix("-"), name.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || ".-:_%[]".unicodeScalars.contains($0) }) else { return nil }
        return name.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
    }

    /// Milliseconds there and back. Waits, so never on the main thread.
    static func time(_ host: String, timeout: Double = 3) throws -> Double {
        var hints = addrinfo(), found: UnsafeMutablePointer<addrinfo>?
        hints.ai_socktype = SOCK_DGRAM
        guard getaddrinfo(host, nil, &hints, &found) == 0, let first = found else { throw Problem.unknownHost }
        defer { freeaddrinfo(first) }
        let isSix = first.pointee.ai_family == AF_INET6
        let handle = socket(first.pointee.ai_family, SOCK_DGRAM, isSix ? IPPROTO_ICMPV6 : IPPROTO_ICMP)
        guard handle >= 0 else { throw Problem.unreachable }
        defer { close(handle) }
        guard connect(handle, first.pointee.ai_addr, first.pointee.ai_addrlen) == 0 else { throw Problem.unreachable }
        let token = withUnsafeBytes(of: UInt64.random(in: 0 ... .max), Array.init)
        let request = packet(isSix: isSix, token: token), start = DispatchTime.now().uptimeNanoseconds
        guard send(handle, request, request.count, 0) == request.count else { throw Problem.unreachable }
        var answer = [UInt8](repeating: 0, count: 1500)
        while true {
            let passed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
            guard passed < timeout else { throw Problem.noAnswer }
            var poller = pollfd(fd: handle, events: Int16(POLLIN), revents: 0)
            guard poll(&poller, 1, Int32((timeout - passed) * 1000) + 1) > 0 else { throw Problem.noAnswer }
            let count = recv(handle, &answer, answer.count, 0)
            guard count > 0 else { throw Problem.unreachable }
            // Someone else's answer can arrive here too. Only ours carries the token.
            if isReply(answer[..<count], isSix: isSix, token: token) { return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6 }
        }
    }

    static func packet(isSix: Bool, token: [UInt8]) -> [UInt8] {
        var bytes: [UInt8] = [isSix ? 128 : 8, 0, 0, 0, 0x4D, 0x6B, 0, 1] + token
        // For IPv6 the system fills in the checksum.
        if !isSix { let sum = checksum(bytes); bytes[2] = UInt8(sum >> 8); bytes[3] = UInt8(sum & 0xFF) }
        return bytes
    }
    static func checksum(_ bytes: [UInt8]) -> UInt16 {
        var sum: UInt32 = 0
        for i in stride(from: 0, to: bytes.count, by: 2) { sum += UInt32(bytes[i]) << 8 | (i + 1 < bytes.count ? UInt32(bytes[i + 1]) : 0) }
        while sum >> 16 != 0 { sum = sum & 0xFFFF + sum >> 16 }
        return ~UInt16(truncatingIfNeeded: sum)
    }
    static func isReply(_ data: ArraySlice<UInt8>, isSix: Bool, token: [UInt8]) -> Bool {
        var data = data
        // An IPv4 answer comes with its address header in front.
        if !isSix, let first = data.first, first >> 4 == 4, data.count > 20 { data = data.dropFirst(Int(first & 0xF) * 4) }
        return data.first == (isSix ? 129 : 0) && data.dropFirst(8).starts(with: token)
    }
}

/// How long an address takes to answer. Asks only while something shows it.
@MainActor @Observable final class MenuBarPing {
    static let usualHost = "1.1.1.1"
    enum State: Equatable { case waiting, answered(Double), failed(MenuBarEcho.Problem), badAddress }
    let host: String
    private(set) var state = State.waiting
    private(set) var history = SystemHistory()
    /// Of the last sixty.
    private(set) var lost = 0
    @ObservationIgnored private var results: [Bool] = []
    @ObservationIgnored private let refresher = Refresher()
    @ObservationIgnored private var paces: [UUID: Double] = [:]
    private static var known: [String: MenuBarPing] = [:]

    private init(_ host: String) { self.host = host }
    static func of(_ part: MenuBarPart) -> MenuBarPing { of(part.value("host", usualHost)) }
    static func of(_ host: String) -> MenuBarPing {
        let host = host.trimmingCharacters(in: .whitespaces)
        if let known = known[host] { return known }
        let made = MenuBarPing(host)
        known[host] = made
        return made
    }

    func watch(every seconds: Double) async {
        let id = UUID()
        paces[id] = max(2, seconds)
        defer { paces[id] = nil }
        await refresher.watch(every: { SystemOptions.shared.pace(self.paces.values.min() ?? 30) }) { await self.read() }
    }
    func refresh() async { await refresher.now { await self.read() } }

    private func read() async {
        guard let name = MenuBarEcho.host(host) else { state = .badAddress; return }
        let result = await SystemWork.run { Result { try MenuBarEcho.time(name) } }
        switch result {
        case .success(let ms): state = .answered(ms); history.add(ms)
        case .failure(let error): state = .failed(error as? MenuBarEcho.Problem ?? .noAnswer)
        }
        results = (results + [(try? result.get()) != nil]).suffix(60)
        lost = results.count { !$0 }
    }
    static func text(_ problem: MenuBarEcho.Problem) -> String {
        switch problem {
        case .unknownHost: t("This address wasn’t found.", "این نشانی پیدا نشد.")
        case .noAnswer: t("No answer in time. Some servers never answer this kind of question.", "به‌موقع پاسخی نرسید. بعضی سرورها اصلاً به این نوع پرسش جواب نمی‌دهند.")
        case .unreachable: t("It can’t be reached from here now.", "الان از این‌جا در دسترس نیست.")
        }
    }
}

// MARK: Wi-Fi

/// How good the Wi-Fi signal is. The network's name needs the location permission, so it is never asked for.
@MainActor @Observable final class MenuBarWiFi: SystemReader {
    static let shared = MenuBarWiFi()
    struct Reading: Equatable, Sendable {
        var isOn = false
        /// dBm. Nil without a connection.
        var signal: Int?
        var noise: Int?
        /// Megabits a second.
        var rate = 0.0
        var channel: Int?
        /// 2, 5 or 6 GHz.
        var band: Int?
        /// 0...1, where −50 dBm and more is as good as it gets.
        var quality: Double { signal.map { Self.quality($0) } ?? 0 }
        static func quality(_ signal: Int) -> Double { min(1, max(0.05, (Double(signal) + 90) / 40)) }
    }
    /// Nil before the first reading. A Mac without Wi-Fi gives one that is off.
    private(set) var reading: Reading?
    @ObservationIgnored private(set) lazy var watch = SystemWatch(pausesWithScreen: true, start: { [loop] in loop.start() }, stop: { [loop] in loop.stop() })
    @ObservationIgnored private lazy var loop = SystemLoop(every: { SystemOptions.shared.pace(SystemOptions.shared.settings.slowRefresh) }, read: Self.read) { [weak self] _, new in
        if let self, new != reading { reading = new }
    }
    private init() {}

    @Sendable nonisolated private static func read() -> Reading {
        var reading = Reading()
        guard let radio = CWWiFiClient.shared().interface(), radio.powerOn() else { return reading }
        reading.isOn = true
        let signal = radio.rssiValue()
        // Zero is what it says without a connection.
        guard signal < 0 else { return reading }
        reading.signal = signal
        let noise = radio.noiseMeasurement()
        reading.noise = noise < 0 ? noise : nil
        reading.rate = radio.transmitRate()
        if let channel = radio.wlanChannel() {
            reading.channel = channel.channelNumber
            reading.band = switch channel.channelBand { case .band2GHz: 2; case .band5GHz: 5; case .band6GHz: 6; default: nil }
        }
        return reading
    }
}

// MARK: Fans

/// The fans' speeds, from the Mac's own controller. Apple offers no public call for them, and many Macs have none.
@MainActor @Observable final class MenuBarFans: SystemReader {
    static let shared = MenuBarFans()
    struct Fan: Equatable, Identifiable, Sendable { var id: Int, speed: Double, most: Double? }
    private(set) var fans: [Fan] = []
    @ObservationIgnored private(set) lazy var watch = SystemWatch(pausesWithScreen: true, start: { [loop] in loop.start() }, stop: { [loop] in loop.stop() })
    @ObservationIgnored private lazy var loop = SystemLoop(every: { SystemOptions.shared.pace(SystemOptions.shared.settings.slowRefresh) }, read: MenuBarChip.fans) { [weak self] _, new in
        if let self, new != fans { fans = new }
    }
    /// Looks once at the start, so that a Mac without fans isn't offered any.
    private init() { Task { let found = await SystemWork.run(MenuBarChip.fans); if fans.isEmpty { fans = found } } }
    static func title(_ id: Int) -> String { t("Fan \(number(id + 1))", "فن \(number(id + 1))") }
}

/// Reads values of the system management controller by their four letters. It never writes.
enum MenuBarChip {
    private static let connection: io_connect_t? = {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var port: io_connect_t = 0
        return IOServiceOpen(service, mach_task_self_, 0, &port) == KERN_SUCCESS ? port : nil
    }()
    private static let lock = NSLock()

    /// The question and the answer are both 80 bytes: the key at 0, the value's size and type at 28 and 32, the result at 40, the command at 42, the value from 48 on.
    private static func call(_ question: [UInt8]) -> [UInt8]? {
        guard let connection else { return nil }
        var answer = [UInt8](repeating: 0, count: 80), size = 80
        guard IOConnectCallStructMethod(connection, 2, question, 80, &answer, &size) == KERN_SUCCESS, answer[40] == 0 else { return nil }
        return answer
    }
    private static func put(_ value: UInt32, _ at: Int, _ bytes: inout [UInt8]) { withUnsafeBytes(of: value) { for i in 0..<4 { bytes[at + i] = $0[i] } } }
    private static func get(_ at: Int, _ bytes: [UInt8]) -> UInt32 { (0..<4).reduce(0) { $0 | UInt32(bytes[at + $1]) << (8 * UInt32($1)) } }

    static func value(_ key: String) -> Double? {
        guard key.utf8.count == 4 else { return nil }
        lock.lock(); defer { lock.unlock() }
        var question = [UInt8](repeating: 0, count: 80)
        put(key.utf8.reduce(0) { $0 << 8 | UInt32($1) }, 0, &question)
        question[42] = 9
        guard let about = call(question) else { return nil }
        let size = get(28, about), type = get(32, about)
        guard size > 0, size <= 32 else { return nil }
        put(size, 28, &question)
        question[42] = 5
        guard let answer = call(question) else { return nil }
        return decode(Array(answer[48..<48 + Int(size)]), type: String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: type >> $0) }, as: UTF8.self))
    }
    static func decode(_ bytes: [UInt8], type: String) -> Double? {
        let value: Double? = switch (type, bytes.count) {
        case ("flt ", 4): Double(Float(bitPattern: get(0, bytes)))
        case ("fpe2", 2): Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1])) / 4
        case ("sp78", 2): Double(Int16(bitPattern: UInt16(bytes[0]) << 8 | UInt16(bytes[1]))) / 256
        case ("ui8 ", 1): Double(bytes[0])
        case ("ui16", 2): Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
        default: nil
        }
        return value.flatMap { $0.isFinite ? $0 : nil }
    }
    @Sendable static func fans() -> [MenuBarFans.Fan] {
        guard let count = value("FNum"), count >= 1 else { return [] }
        return (0..<min(9, Int(count))).compactMap { i in value("F\(i)Ac").map { MenuBarFans.Fan(id: i, speed: max(0, $0), most: value("F\(i)Mx")) } }
    }
}

// MARK: Reminders

/// What is due today, from the Reminders app. macOS asks for access only when a button calls `connect()`.
@MainActor @Observable final class MenuBarReminders {
    static let shared = MenuBarReminders()
    enum Problem: Equatable { case notAsked, denied, unavailable }
    struct Entry: Equatable, Identifiable, Sendable { var id: String, title: String, due: Date?, hasTime: Bool, list: String, listID: String, color: String }
    struct Choice: Equatable, Identifiable, Sendable { var id: String, title: String, color: String }

    private(set) var entries: [Entry]?
    private(set) var lists: [Choice] = []
    private(set) var problem: Problem?
    private(set) var failure: String?
    /// Ticked in the panel a moment ago, so a slip can be taken back.
    private(set) var ticked: [Entry] = []
    @ObservationIgnored private var store: EKEventStore?
    @ObservationIgnored private let holder = WatchHolder()
    @ObservationIgnored private let refresher = Refresher()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    private init() {}

    private static var state: Problem? {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess: nil
        case .notDetermined: Bundle.main.object(forInfoDictionaryKey: "NSRemindersFullAccessUsageDescription") == nil ? .unavailable : .notAsked
        default: .denied
        }
    }

    /// Only from a button that says so.
    func connect() async {
        // Without its line in Info.plist macOS would end the app instead of asking.
        guard Self.state != .unavailable else { problem = .unavailable; return }
        if Self.state != nil { _ = try? await EKEventStore().requestFullAccessToReminders(); store = nil }
        await refresh()
    }

    func watch() async {
        await holder.hold(start: {
            for name in [Notification.Name.EKEventStoreChanged, .NSCalendarDayChanged, .NSSystemTimeZoneDidChange] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated { if MenuBarReminders.shared.holder.isHeld { Task { await MenuBarReminders.shared.refresh() } } }
                })
            }
            Task { await refresh() }
        }, stop: { observers.forEach(NotificationCenter.default.removeObserver); observers = [] })
    }
    func refresh() async { await refresher.now { await self.read() } }

    #if DEBUG
    /// Invented entries for a picture. The user's own are then never read.
    @ObservationIgnored private var isPretending = false
    func pretend(_ entries: [Entry], ticked: [Entry]) { isPretending = true; problem = nil; self.entries = entries; self.ticked = ticked; lists = [Choice(id: "a", title: "A", color: "#FF0000"), Choice(id: "b", title: "B", color: "#00FF00")] }
    #endif

    private func read() async {
        #if DEBUG
        if isPretending { return }
        #endif
        problem = Self.state
        guard problem == nil else { entries = nil; lists = []; return }
        let store = store ?? EKEventStore()
        self.store = store
        let calendars = store.calendars(for: .reminder)
        lists = calendars.map { Choice(id: $0.calendarIdentifier, title: $0.title, color: Self.hex($0.color)) }
        let end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now))
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: end, calendars: calendars)
        let found: [Entry] = await withCheckedContinuation { done in
            store.fetchReminders(matching: predicate) { done.resume(returning: ($0 ?? []).map(Self.plain)) }
        }
        entries = found.sorted { ($0.due ?? .distantFuture, $0.title) < ($1.due ?? .distantFuture, $1.title) }
    }
    nonisolated private static func plain(_ r: EKReminder) -> Entry {
        Entry(id: r.calendarItemIdentifier, title: r.title ?? "", due: r.dueDateComponents.flatMap { Calendar.current.date(from: $0) }, hasTime: r.dueDateComponents?.hour != nil,
              list: r.calendar?.title ?? "", listID: r.calendar?.calendarIdentifier ?? "", color: hex(r.calendar?.color))
    }
    nonisolated private static func hex(_ color: NSColor?) -> String {
        guard let c = color?.usingColorSpace(.sRGB) else { return "#8E8E93" }
        return SharedColor(red: c.redComponent, green: c.greenComponent, blue: c.blueComponent).hex
    }

    func tick(_ entry: Entry) { set(entry, done: true) }
    func untick(_ entry: Entry) { set(entry, done: false) }
    private func set(_ entry: Entry, done: Bool) {
        guard let store, let reminder = store.calendarItem(withIdentifier: entry.id) as? EKReminder else { failure = t("This reminder is gone.", "این یادآور دیگر نیست."); return }
        reminder.isCompleted = done
        do {
            try store.save(reminder, commit: true)
            failure = nil
            ticked.removeAll { $0.id == entry.id }
            if done { ticked.append(entry) }
        } catch { failure = error.localizedDescription }
        Task { await refresh() }
    }
    func forgetTicked() { if !ticked.isEmpty { ticked = [] } }

    /// Late ones and those of today, by what the user wants counted.
    static func shown(_ all: [Entry], _ part: MenuBarPart, _ now: Date) -> [Entry] {
        let hidden = Set(part.value("hidden", "").split(separator: "\n").map(String.init)), today = Calendar.current.startOfDay(for: now)
        return all.filter { !hidden.contains($0.listID) && (part.flag("overdue", true) || ($0.due ?? now) >= today) }
    }
    static func isLate(_ entry: Entry, _ now: Date) -> Bool {
        guard let due = entry.due else { return false }
        return entry.hasTime ? due < now : due < Calendar.current.startOfDay(for: now)
    }
}

// MARK: Location

/// Asks once where the Mac is, for sunrise and sunset, and only from a button that says so. It keeps the nearest tenth of a degree.
@MainActor @Observable final class MenuBarLocation: NSObject {
    static let shared = MenuBarLocation()
    enum State { case idle, asking, denied, failed }
    private(set) var state = State.idle
    @ObservationIgnored private var manager: CLLocationManager?
    /// macOS doesn't ask for an app without this text.
    static var canAsk: Bool { Bundle.main.object(forInfoDictionaryKey: "NSLocationUsageDescription") != nil }

    func use() {
        guard state != .asking else { return }
        let manager = CLLocationManager()
        self.manager = manager
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        state = .asking
        // Setting it also reports the permission, which starts the rest.
        manager.delegate = self
    }
    fileprivate func allowed(_ status: CLAuthorizationStatus) {
        guard state == .asking else { return }
        switch status {
        case .notDetermined: manager?.requestWhenInUseAuthorization()
        case .denied, .restricted: state = .denied; manager = nil
        default: manager?.requestLocation()
        }
    }
    fileprivate func take(_ latitude: Double, _ longitude: Double) { DataStore.shared.settings.sunPlace = Self.place(latitude, longitude); state = .idle; manager = nil }
    fileprivate func fail() { if state == .asking { state = .failed; manager = nil } }

    static func place(_ latitude: Double, _ longitude: Double, zone: TimeZone = .current) -> SunPlace {
        SunPlace(english: "My location", persian: "مکان من", latitude: (latitude * 10).rounded() / 10, longitude: (longitude * 10).rounded() / 10, zone: zone.identifier)
    }
}

extension MenuBarLocation: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { let status = manager.authorizationStatus; MainActor.assumeIsolated { allowed(status) } }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let place = locations.last?.coordinate else { return }
        MainActor.assumeIsolated { take(place.latitude, place.longitude) }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) { MainActor.assumeIsolated { fail() } }
}
