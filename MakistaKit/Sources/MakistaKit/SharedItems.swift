import Foundation

// What the user wrote must outlive versions: only what an item is useless without has to be there.

public struct Countdown: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var title: String
    public var date: Date
    public var symbol: String
    public init(title: String, date: Date, symbol: String = "calendar") { self.title = title; self.date = date; self.symbol = symbol }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.read(.id, UUID())
        title = c.read(.title, "")
        date = try c.decode(Date.self, forKey: .date)
        symbol = c.read(.symbol, "calendar")
    }
}

public struct Note: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var text: String
    public var modified: Date
    public init(text: String = "", modified: Date = .now) { self.text = text; self.modified = modified }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.read(.id, UUID())
        text = try c.decode(String.self, forKey: .text)
        modified = c.read(.modified, .now)
    }
}

public struct ToDo: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var text: String
    public var isDone = false
    public init(text: String) { self.text = text }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.read(.id, UUID())
        text = try c.decode(String.self, forKey: .text)
        isDone = c.read(.isDone, false)
    }
}

/// Items taken out of a list, with their places, so the last removal can be undone.
public struct Removed<Item: Identifiable> {
    private var batches: [[(place: Int, item: Item)]] = []
    public init() {}
    public var isEmpty: Bool { batches.isEmpty }

    public mutating func take(_ ids: Set<Item.ID>, from list: inout [Item]) {
        let gone = list.enumerated().filter { ids.contains($0.element.id) }.map { (place: $0.offset, item: $0.element) }
        guard !gone.isEmpty else { return }
        batches.append(gone)
        list.removeAll { ids.contains($0.id) }
    }
    /// Puts back what was taken last and returns its ids.
    @discardableResult public mutating func putBack(into list: inout [Item]) -> [Item.ID] {
        guard let last = batches.popLast() else { return [] }
        for (place, item) in last { list.insert(item, at: min(place, list.count)) }
        return last.map(\.item.id)
    }
}

/// A timer kept as its end time, so it stays right through sleep and restarts.
public struct RunningTimer: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var label: String
    public private(set) var duration: TimeInterval
    public private(set) var end: Date?
    public private(set) var pausedRemainder: TimeInterval?
    public var hasRung = false

    public init(label: String = "", duration: TimeInterval, now: Date = .now) {
        self.label = label
        self.duration = duration
        end = now.addingTimeInterval(duration)
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.read(.id, UUID())
        label = c.read(.label, "")
        duration = try c.decode(TimeInterval.self, forKey: .duration)
        end = c.read(.end, nil)
        pausedRemainder = c.read(.pausedRemainder, nil)
        hasRung = c.read(.hasRung, false)
        // With neither, it would ring at once for no reason.
        if end == nil, pausedRemainder == nil { throw DecodingError.dataCorruptedError(forKey: .end, in: c, debugDescription: "No end") }
    }

    public var isPaused: Bool { pausedRemainder != nil }
    public func remaining(at now: Date) -> TimeInterval { pausedRemainder ?? max(0, end?.timeIntervalSince(now) ?? 0) }
    public func progress(at now: Date) -> Double { duration > 0 ? 1 - remaining(at: now) / duration : 1 }
    public func isFinished(at now: Date) -> Bool { !isPaused && remaining(at: now) <= 0 }

    public mutating func pause(now: Date = .now) {
        guard !isPaused, !isFinished(at: now) else { return }
        pausedRemainder = remaining(at: now)
        end = nil
    }
    public mutating func resume(now: Date = .now) {
        guard let left = pausedRemainder else { return }
        end = now.addingTimeInterval(left)
        pausedRemainder = nil
    }
    public mutating func add(_ seconds: TimeInterval, now: Date = .now) {
        let left = max(0, remaining(at: now) + seconds)
        duration = max(duration + seconds, left)
        if isPaused { pausedRemainder = left } else { end = now.addingTimeInterval(left); hasRung = false }
    }
}

public struct Stopwatch: Codable, Hashable, Sendable {
    public private(set) var started: Date?
    public private(set) var accumulated: TimeInterval = 0
    public private(set) var laps: [TimeInterval] = []
    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        started = c.read(.started, nil)
        accumulated = c.read(.accumulated, 0)
        laps = c.readList(.laps, [])
    }

    public var isRunning: Bool { started != nil }
    public func elapsed(at now: Date) -> TimeInterval { accumulated + (started.map { now.timeIntervalSince($0) } ?? 0) }
    public mutating func toggle(now: Date = .now) {
        if isRunning { accumulated = elapsed(at: now); started = nil } else { started = now }
    }
    public mutating func lap(now: Date = .now) { if isRunning { laps.append(elapsed(at: now)) } }
    public mutating func reset() { self = Stopwatch() }
}

/// A Keep Awake session. No end means until it is turned off.
public struct AwakeSession: Codable, Hashable, Sendable {
    public var keepsDisplayOn: Bool
    public var end: Date?
    public init(keepsDisplayOn: Bool = true, end: Date? = nil) { self.keepsDisplayOn = keepsDisplayOn; self.end = end }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        keepsDisplayOn = c.read(.keepsDisplayOn, true)
        end = try c.decodeIfPresent(Date.self, forKey: .end)
    }
    public func isActive(at now: Date) -> Bool { end.map { $0 > now } ?? true }
}

public struct SharedColor: Codable, Hashable, Sendable {
    public var red: Double, green: Double, blue: Double
    public init(red: Double, green: Double, blue: Double) { self.red = red; self.green = green; self.blue = blue }

    private var bytes: (Int, Int, Int) {
        func b(_ v: Double) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return (b(red), b(green), b(blue))
    }
    public var hex: String { let (r, g, b) = bytes; return String(format: "#%02X%02X%02X", r, g, b) }
    public var rgb: String { let (r, g, b) = bytes; return "rgb(\(r), \(g), \(b))" }
    public var hsl: String {
        let hi = max(red, green, blue), lo = min(red, green, blue), d = hi - lo, l = (hi + lo) / 2
        var h = 0.0
        if d > 0 {
            if hi == red { h = ((green - blue) / d).truncatingRemainder(dividingBy: 6) }
            else if hi == green { h = (blue - red) / d + 2 }
            else { h = (red - green) / d + 4 }
            h *= 60
            if h < 0 { h += 360 }
        }
        let s = d == 0 ? 0 : d / (1 - abs(2 * l - 1))
        return "hsl(\(Int(h.rounded())), \(Int((s * 100).rounded()))%, \(Int((l * 100).rounded()))%)"
    }
}
