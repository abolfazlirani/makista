import Darwin
import Foundation

/// The private sensor calls, found by name so that Makista still starts if Apple removes them.
enum SystemHeatSensors {
    private typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
    private typealias Match = @convention(c) (CFTypeRef, CFDictionary) -> Int32
    private typealias Services = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
    private typealias Property = @convention(c) (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
    private typealias Event = @convention(c) (CFTypeRef, Int64, Int32, Int64) -> Unmanaged<CFTypeRef>?
    private typealias Float = @convention(c) (CFTypeRef, Int32) -> Double

    private static func find<T>(_ name: String, _ type: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
    }
    private static let services = find("IOHIDEventSystemClientCopyServices", Services.self)
    private static let property = find("IOHIDServiceClientCopyProperty", Property.self)
    private static let event = find("IOHIDServiceClientCopyEvent", Event.self)
    private static let float = find("IOHIDEventGetFloatValue", Float.self)
    /// Opening it is the slow part, so it stays open.
    private static let client: CFTypeRef? = {
        guard let create = find("IOHIDEventSystemClientCreate", Create.self), let match = find("IOHIDEventSystemClientSetMatching", Match.self),
              let client = create(kCFAllocatorDefault)?.takeRetainedValue() else { return nil }
        _ = match(client, ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 5] as CFDictionary)
        return client
    }()
    private static let lock = NSLock()

    @Sendable static func read() -> (names: Set<String>, sensors: [SystemHeat.Sensor]) {
        lock.lock()
        defer { lock.unlock() }
        guard let client, let services, let property, let event, let float,
              let all = services(client)?.takeRetainedValue() as? [CFTypeRef] else { return ([], []) }
        let temperature: Int64 = 15
        var sums: [String: (Double, Int)] = [:], names: Set<String> = []
        for service in all {
            guard let name = property(service, "Product" as CFString)?.takeRetainedValue() as? String else { continue }
            names.insert(name)
            guard let reading = event(service, temperature, 0, 0)?.takeRetainedValue() else { continue }
            let celsius = float(reading, Int32(temperature << 16))
            // Unused sensors answer below zero or with exactly 30.
            guard celsius.isFinite, celsius > 0, celsius < 150, celsius != 30 else { continue }
            let (sum, count) = sums[name] ?? (0, 0)
            sums[name] = (sum + celsius, count + 1)
        }
        let sensors = sums.map { SystemHeat.Sensor(id: $0.key, celsius: ($0.value.0 / Double($0.value.1) * 10).rounded() / 10) }
            .sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
        return (names, sensors)
    }
}
