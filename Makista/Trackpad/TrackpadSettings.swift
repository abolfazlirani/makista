import CoreGraphics
import MakistaKit
import PadKit

enum HoldKey: String, Codable, CaseIterable, Identifiable {
    case leftCommand, rightCommand, leftOption, rightOption, leftControl, rightControl, leftShift, rightShift, function
    var id: Self { self }

    /// The bit that tells left from right in a CGEvent's flags.
    var mask: UInt64 {
        switch self {
        case .leftControl: 0x1
        case .leftShift: 0x2
        case .rightShift: 0x4
        case .leftCommand: 0x8
        case .rightCommand: 0x10
        case .leftOption: 0x20
        case .rightOption: 0x40
        case .rightControl: 0x2000
        case .function: 0x800000
        }
    }
    /// The physical key.
    var keyCode: CGKeyCode {
        switch self {
        case .leftCommand: 55
        case .rightCommand: 54
        case .leftShift: 56
        case .rightShift: 60
        case .leftOption: 58
        case .rightOption: 61
        case .leftControl: 59
        case .rightControl: 62
        case .function: 63
        }
    }
    static var allMasks: UInt64 { allCases.reduce(0) { $0 | $1.mask } }
}

enum PadDisplay: String, Codable, CaseIterable, Identifiable { case indicator, fullPad, nothing; var id: Self { self } }
enum PadDisplayPlace: String, Codable, CaseIterable, Identifiable { case bottom, top, pointer; var id: Self { self } }
struct TrackpadSettings: Codable, Equatable {
    var enabled = true
    /// Held together, or any one of them when `anyHoldKey` is set.
    var holdKeys: Set<HoldKey> = [.rightCommand]
    var anyHoldKey = false
    /// Seconds the key must be down before the pad takes over.
    var holdDelay = 0.0
    var display = PadDisplay.indicator
    var displayPlace = PadDisplayPlace.bottom
    /// 0.7...1.6
    var displayScale = 1.0
    var haptics = Haptics.light
    /// 0 forgiving ... 1 strict
    var strictness = 0.5
    var layouts = [PadLayout(name: "")]
}

extension TrackpadSettings {
    var usesTrackPosition: Bool { layouts.contains { [$0.left, $0.right, $0.bottom].contains { $0.kind == .trackPosition } } }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        enabled = c.read(.enabled, enabled)
        holdKeys = Set(c.readList(.holdKeys, Array(holdKeys)))
        if holdKeys.isEmpty { holdKeys = [.rightCommand] }
        anyHoldKey = c.read(.anyHoldKey, anyHoldKey)
        holdDelay = c.read(.holdDelay, holdDelay)
        display = c.read(.display, display)
        displayPlace = c.read(.displayPlace, displayPlace)
        displayScale = c.read(.displayScale, displayScale)
        haptics = c.read(.haptics, haptics)
        strictness = c.read(.strictness, strictness)
        layouts = c.readList(.layouts, layouts)
        if !layouts.contains(where: \.apps.isEmpty) { layouts.insert(PadLayout(name: ""), at: 0) }
    }
}
