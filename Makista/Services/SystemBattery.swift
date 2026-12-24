import Foundation
import IOKit.ps
import Observation

/// The Mac's own battery. Follows macOS's notices and has no timer.
@MainActor @Observable final class SystemBattery: SystemReader {
    static let shared = SystemBattery()
    enum State: Sendable { case onBattery, charging, full, pluggedIn }
    struct Reading: Equatable, Sendable {
        /// 0...1
        var charge: Double
        var state: State
        /// Minutes to empty or to full. Nil while macOS is still working it out.
        var minutesLeft: Int?
        var cycles: Int?
        var adapterWatts: Int?
        /// Watts going into the battery, or out of it when below zero.
        var watts: Double?
        var lowPowerMode: Bool
    }
    struct Health: Equatable, Sendable {
        /// 0...1 of the capacity when new.
        var capacity: Double?
        var needsService: Bool?
        @MainActor var title: String? {
            needsService.map { $0 ? t("Service recommended", "نیاز به تعمیر") : t("Normal", "عادی") }
        }
    }

    /// Nil before the first reading and on a Mac without a battery; `isMissing` tells them apart.
    private(set) var reading: Reading?
    private(set) var isMissing = false
    /// Filled by `loadHealth()`.
    private(set) var health: Health?

    @ObservationIgnored private(set) lazy var watch = SystemWatch(pausesWithScreen: false, start: { [weak self] in self?.start() }, stop: { [weak self] in self?.stop() })
    @ObservationIgnored private var source: CFRunLoopSource?
    @ObservationIgnored private var powerMode: NSObjectProtocol?
    @ObservationIgnored private var healthDate: Date?
    private init() {}

    private func start() {
        source = IOPSNotificationCreateRunLoopSource({ _ in MainActor.assumeIsolated { SystemBattery.shared.refresh() } }, nil)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        powerMode = NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { SystemBattery.shared.refresh() }
        }
        refresh()
    }
    private func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        source = nil
        if let powerMode { NotificationCenter.default.removeObserver(powerMode) }
        powerMode = nil
    }

    func refresh() {
        Task {
            let new = await SystemWork.run(Self.read)
            if new != reading { reading = new }
            if isMissing != (new == nil) { isMissing = new == nil }
        }
    }

    /// "2 hr, 10 min left", "Charging", …
    var statusText: String? {
        guard let reading else { return nil }
        let time = reading.minutesLeft.map { SystemFormat.duration(Double($0) * 60) }
        switch reading.state {
        case .full: return t("Full", "پر")
        case .pluggedIn: return t("Plugged in, not charging", "وصل به برق، بدون شارژ")
        case .charging: return time.map { t("\($0) to full", "\($0) تا پر شدن") } ?? t("Charging", "در حال شارژ")
        case .onBattery: return time.map { t("\($0) left", "\($0) مانده") } ?? t("Working out the time left", "در حال محاسبهٔ زمان باقی‌مانده")
        }
    }

    @Sendable nonisolated private static func read() -> Reading? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        let sources = list.compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
        guard let own = sources.first(where: { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType && $0[kIOPSIsPresentKey] as? Bool != false }),
              let now = own[kIOPSCurrentCapacityKey] as? Int, let most = own[kIOPSMaxCapacityKey] as? Int, most > 0 else { return nil }
        let plugged = own[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        let state: State = !plugged ? .onBattery
            : own[kIOPSIsChargedKey] as? Bool == true ? .full
            : own[kIOPSIsChargingKey] as? Bool == true ? .charging : .pluggedIn
        let minutes = state == .charging ? own[kIOPSTimeToFullChargeKey] as? Int : state == .onBattery ? own[kIOPSTimeToEmptyKey] as? Int : nil
        var reading = Reading(charge: min(1, Double(now) / Double(most)), state: state, minutesLeft: minutes.flatMap { $0 > 0 ? $0 : nil },
                              lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled)
        SystemRegistry.each(matching: "AppleSmartBattery") { battery in
            func number(_ key: String) -> NSNumber? { SystemRegistry.value(battery, key) as? NSNumber }
            reading.cycles = number("CycleCount")?.intValue
            if let volts = number("Voltage")?.doubleValue, let amps = number("Amperage")?.int64Value {
                reading.watts = volts * Double(amps) / 1_000_000
            }
            if plugged, let adapter = SystemRegistry.value(battery, "AdapterDetails") as? [String: Any] {
                reading.adapterWatts = (adapter["Watts"] as? NSNumber)?.intValue
            }
        }
        return reading
    }

    /// Health changes over months, so it is asked for when a card opens and kept for some hours.
    func loadHealth() async {
        if let healthDate, Date.now.timeIntervalSince(healthDate) < 6 * 3600, health != nil { return }
        let new = await SystemWork.run(Self.readHealth)
        health = new
        healthDate = .now
    }

    /// The figure in System Settings is worked out by macOS and only its own report has it.
    @Sendable nonisolated private static func readHealth() -> Health {
        var health = Health()
        #if !APPSTORE
        let report = Process(), pipe = Pipe()
        report.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        report.arguments = ["-json", "-timeout", "10", "SPPowerDataType"]
        report.standardOutput = pipe
        report.standardError = FileHandle.nullDevice
        if (try? report.run()) != nil {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            report.waitUntilExit()
            let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            for part in root?["SPPowerDataType"] as? [[String: Any]] ?? [] {
                guard let info = part["sppower_battery_health_info"] as? [String: Any] else { continue }
                if let text = info["sppower_battery_health_maximum_capacity"] as? String,
                   let value = Double(text.filter(\.isNumber)), value > 0 { health.capacity = min(1, value / 100) }
                if let word = info["sppower_battery_health"] as? String { health.needsService = !["Good", "Normal"].contains(word) }
            }
        }
        #endif
        if health.capacity == nil {
            SystemRegistry.each(matching: "AppleSmartBattery") { battery in
                let data = SystemRegistry.value(battery, "BatteryData") as? [String: Any]
                func number(_ key: String) -> Double? { ((data?[key] ?? SystemRegistry.value(battery, key)) as? NSNumber)?.doubleValue }
                if let now = number("NominalChargeCapacity"), let new = number("DesignCapacity"), new > 0, now > 0 { health.capacity = min(1, now / new) }
            }
        }
        return health
    }
}

/// Batteries of keyboards, mice, trackpads and headphones, as far as macOS shares them without Bluetooth permission.
/// The App Store edition has only the first three: headphones are in a list that has no public call.
@MainActor @Observable final class SystemAccessories: SystemReader {
    static let shared = SystemAccessories()
    struct Accessory: Equatable, Identifiable, Sendable {
        var id: String
        var name: String
        /// 0...1
        var charge: Double
        var isCharging: Bool?
        var symbol: String
    }
    private(set) var accessories: [Accessory] = []

    @ObservationIgnored private(set) lazy var watch = SystemWatch(pausesWithScreen: true, start: { [loop] in loop.start() }, stop: { [loop] in loop.stop() })
    @ObservationIgnored private lazy var loop = SystemLoop(every: { 60 }, read: Self.read) { [weak self] _, new in
        if let self, new != accessories { accessories = new }
    }
    private init() {}

    #if !APPSTORE
    private typealias CopySources = @convention(c) (Int32) -> Unmanaged<CFTypeRef>?
    /// macOS's own list, the one behind `pmset -g accps`. It has no public call.
    nonisolated private static let copySources = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "IOPSCopyPowerSourcesByType")
        .map { unsafeBitCast($0, to: CopySources.self) }
    #endif

    @Sendable nonisolated private static func read() -> [Accessory] {
        var found: [Accessory] = []
        #if !APPSTORE
        if let info = copySources?(0)?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            for source in list {
                guard let about = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                      about[kIOPSTypeKey] as? String != kIOPSInternalBatteryType, about[kIOPSIsPresentKey] as? Bool != false,
                      let name = about[kIOPSNameKey] as? String,
                      let now = about[kIOPSCurrentCapacityKey] as? Int, let most = about[kIOPSMaxCapacityKey] as? Int, most > 0 else { continue }
                let kind = about["Accessory Category"] as? String ?? ""
                found.append(Accessory(id: "source-\((about[kIOPSPowerSourceIDKey] as? NSNumber)?.stringValue ?? name)", name: name,
                                       charge: min(1, Double(now) / Double(most)), isCharging: about[kIOPSIsChargingKey] as? Bool,
                                       symbol: symbol(for: "\(kind) \(name)")))
            }
        }
        #endif
        SystemRegistry.each(matching: "AppleDeviceManagementHIDEventService") { device in
            guard let charge = (SystemRegistry.value(device, "BatteryPercent") as? NSNumber)?.doubleValue, charge > 0,
                  SystemRegistry.value(device, "Built-In") as? Bool != true,
                  let name = SystemRegistry.value(device, "Product") as? String, !found.contains(where: { $0.name == name }) else { return }
            var id: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(device, &id)
            found.append(Accessory(id: "device-\(id)", name: name, charge: min(1, charge / 100), isCharging: nil, symbol: symbol(for: name)))
        }
        return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    nonisolated private static func symbol(for name: String) -> String {
        let name = name.lowercased()
        for (word, symbol) in [("keyboard", "keyboard"), ("mouse", "magicmouse"), ("trackpad", "rectangle.and.hand.point.up.left"),
                               ("airpods max", "airpods.max"), ("airpods pro", "airpods.pro"), ("airpods", "airpods"),
                               ("head", "headphones"), ("beats", "beats.headphones"), ("controller", "gamecontroller"), ("ups", "powerplug")]
            where name.contains(word) { return symbol }
        return "battery.100percent"
    }
}
