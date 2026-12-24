import Darwin
import Foundation
import Observation

/// Temperatures inside the Mac. Apple offers no public call for them, so a future macOS may show none.
@MainActor @Observable final class SystemHeat: SystemReader {
    static let shared = SystemHeat()
    #if !APPSTORE
    enum Part: String, Codable, CaseIterable, Identifiable, Sendable { case processor, graphics, battery, storage
        var id: Self { self }
        @MainActor var title: String {
            switch self {
            case .processor: t("Processor", "پردازنده")
            case .graphics: t("Graphics", "گرافیک")
            case .battery: t("Battery", "باتری")
            case .storage: t("Storage", "حافظهٔ داخلی")
            }
        }
    }
    struct Sensor: Equatable, Identifiable, Sendable {
        /// The maker's own name for it.
        var id: String
        var celsius: Double
    }
    enum Figure: Equatable { case celsius(Double)
        /// The part has sensors, but is switched off to save power and measures nothing now.
        case resting
        case missing
    }

    /// Only sensors with a believable value. Nil before the first reading, empty when this Mac gives none.
    private(set) var sensors: [Sensor]?
    #endif
    /// macOS's own verdict on the heat, which every Mac has.
    private(set) var state = ProcessInfo.processInfo.thermalState

    #if !APPSTORE
    /// Names of every sensor, also those without a value now.
    private(set) var names: Set<String> = []

    /// Nil before the first reading.
    func figure(_ part: Part) -> Figure? {
        guard let sensors else { return nil }
        let wanted = Self.sensorNames(of: part, in: names)
        let values = sensors.filter { wanted.contains($0.id) }.map(\.celsius)
        guard let highest = values.max() else { return wanted.isEmpty ? .missing : .resting }
        return .celsius(SystemOptions.shared.settings.heatFigure == .highest ? highest : values.reduce(0, +) / Double(values.count))
    }
    /// Nil when there is no value now, for whatever reason.
    func celsius(_ part: Part) -> Double? {
        if case .celsius(let value) = figure(part) { value } else { nil }
    }
    #endif

    static func stateTitle(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: t("Normal", "عادی")
        case .fair: t("Warm", "گرم")
        case .serious: t("Hot", "داغ")
        case .critical: t("Too hot", "بیش از حد داغ")
        @unknown default: t("Unknown", "نامشخص")
        }
    }

    @ObservationIgnored private(set) lazy var watch = SystemWatch(pausesWithScreen: true, start: { [loop] in loop.start() }, stop: { [loop] in loop.stop() })
    #if APPSTORE
    @ObservationIgnored private lazy var loop = SystemLoop(every: { SystemOptions.shared.pace(SystemOptions.shared.settings.slowRefresh) },
                                                           read: { ProcessInfo.processInfo.thermalState }) { [weak self] _, new in
        if let self, new != state { state = new }
    }
    #else
    @ObservationIgnored private lazy var loop = SystemLoop(every: { SystemOptions.shared.pace(SystemOptions.shared.settings.slowRefresh) },
                                                           read: SystemHeatSensors.read) { [weak self] _, new in
        guard let self else { return }
        if new.names != names { names = new.names }
        if new.sensors != sensors { sensors = new.sensors }
        let now = ProcessInfo.processInfo.thermalState
        if now != state { state = now }
    }
    #endif
    private init() {}

    #if !APPSTORE
    private static func sensorNames(of part: Part, in names: Set<String>) -> Set<String> {
        switch part {
        case .processor:
            // Later chips do not name their cores' sensors, only the chip's.
            let cores = names.filter { $0.hasPrefix("pACC") || $0.hasPrefix("eACC") }
            return cores.isEmpty ? names.filter { $0.hasPrefix("PMU tdie") } : cores
        case .graphics: return names.filter { $0.hasPrefix("GPU") }
        case .battery: return names.filter { $0.hasPrefix("gas gauge") }
        case .storage: return names.filter { $0.hasPrefix("NAND") }
        }
    }
    #endif
}

#if !APPSTORE
/// How long the Mac has been on.
enum SystemUptime {
    /// Seconds since it started, with the time asleep.
    static var sinceStart: Double { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9 }
    /// Seconds awake since it started.
    static var awake: Double { ProcessInfo.processInfo.systemUptime }
}
#endif
