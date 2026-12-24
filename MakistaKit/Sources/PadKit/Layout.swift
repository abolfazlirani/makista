import Foundation
import MakistaKit

public struct PadSlider: Codable, Hashable, Sendable {
    public var kind: SliderKind
    /// Share of the full range covered by one full slide, 0.25...3.
    public var speed: Double
    public var inverted: Bool
    /// Steps along a full slide for the step sliders.
    public var steps: Int
    public var increase: PadAction
    public var decrease: PadAction

    public init(_ kind: SliderKind, speed: Double = 1, inverted: Bool = false, steps: Int = 10,
                increase: PadAction = PadAction(.none), decrease: PadAction = PadAction(.none)) {
        self.kind = kind
        self.speed = speed
        self.inverted = inverted
        self.steps = steps
        self.increase = increase
        self.decrease = decrease
    }
}

public struct PadButton: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var action: PadAction
    /// Empty means the action's own name.
    public var title: String
    /// Empty means the action's own symbol.
    public var symbol: String
    /// Relative width.
    public var width: Double

    public init(_ action: PadAction, title: String = "", symbol: String = "", width: Double = 1, id: UUID = UUID()) {
        self.id = id
        self.action = action
        self.title = title
        self.symbol = symbol
        self.width = width
    }
}

public struct PadShape: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var samples: [[PadPoint]]
    public var action: PadAction

    public static let samplesNeeded = 3
    public var isReady: Bool { samples.count >= Self.samplesNeeded }

    public init(name: String, samples: [[PadPoint]] = [], action: PadAction = PadAction(.none), id: UUID = UUID()) {
        self.id = id
        self.name = name
        self.samples = samples
        self.action = action
    }
}

public struct PadLayout: Codable, Hashable, Identifiable, Sendable {
    public static let maxButtons = 8

    public var id: UUID
    public var name: String
    /// Bundle identifiers of the apps it serves; empty for the layout used everywhere else.
    public var apps: [String]
    public var left: PadSlider
    public var right: PadSlider
    public var bottom: PadSlider
    public var buttons: [PadButton]
    public var buttonsEnabled: Bool
    public var drawEnabled: Bool
    public var shapes: [PadShape]
    /// Share of the pad's width or height taken by each edge.
    public var leftSize: Double
    public var rightSize: Double
    public var topSize: Double
    public var bottomSize: Double

    public init(name: String, apps: [String] = [],
                left: PadSlider = PadSlider(.brightness), right: PadSlider = PadSlider(.volume),
                bottom: PadSlider = PadSlider(.off), buttons: [PadButton] = PadLayout.defaultButtons,
                buttonsEnabled: Bool = true, drawEnabled: Bool = true, shapes: [PadShape] = [],
                leftSize: Double = 0.12, rightSize: Double = 0.12, topSize: Double = 0.22, bottomSize: Double = 0.16,
                id: UUID = UUID()) {
        self.id = id
        self.name = name
        self.apps = apps
        self.left = left
        self.right = right
        self.bottom = bottom
        self.buttons = buttons
        self.buttonsEnabled = buttonsEnabled
        self.drawEnabled = drawEnabled
        self.shapes = shapes
        self.leftSize = leftSize
        self.rightSize = rightSize
        self.topSize = topSize
        self.bottomSize = bottomSize
    }

    public static var defaultButtons: [PadButton] {
        [PadButton(PadAction(.previousTrack)), PadButton(PadAction(.playPause)), PadButton(PadAction(.nextTrack))]
    }

    public var showsButtons: Bool { buttonsEnabled && !buttons.isEmpty }

    /// Where each button ends along the top edge, 0...1.
    public var buttonEnds: [Double] {
        let total = buttons.reduce(0) { $0 + max($1.width, 0.1) }
        guard total > 0 else { return [] }
        var sum = 0.0
        return buttons.map { sum += max($0.width, 0.1); return sum / total }
    }

    /// The part of the pad under a point, or nil where the pad leaves the trackpad to the Mac.
    public func zone(at p: PadPoint) -> PadZone? {
        if showsButtons, p.y >= 1 - topSize {
            let index = buttonEnds.firstIndex { p.x <= $0 } ?? buttons.count - 1
            return .button(index)
        }
        if left.kind != .off, p.x <= leftSize { return .left }
        if right.kind != .off, p.x >= 1 - rightSize { return .right }
        if bottom.kind != .off, p.y <= bottomSize { return .bottom }
        return drawEnabled ? .draw : nil
    }

    public func slider(for zone: PadZone) -> PadSlider? {
        switch zone {
        case .left: left
        case .right: right
        case .bottom: bottom
        default: nil
        }
    }
}

public extension PadLayout {
    func serves(_ bundleID: String) -> Bool { apps.contains { Self.isSameApp($0, bundleID) } }

    /// Some apps carry their version in the identifier, such as com.adobe.PremierePro.25.
    static func isSameApp(_ entry: String, _ bundleID: String) -> Bool {
        if entry == bundleID { return true }
        guard bundleID.hasPrefix(entry + ".") else { return false }
        let rest = bundleID.dropFirst(entry.count + 1)
        let digits = rest.hasPrefix("CC") ? rest.dropFirst(2) : rest
        return !digits.isEmpty && digits.allSatisfy { $0.isNumber || $0 == "." }
    }
}

extension Comparable {
    func clamped(_ range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}

public extension Array where Element == PadLayout {
    /// The layout made for an app, else the one for everything.
    func layout(for bundleID: String?) -> PadLayout? {
        if let bundleID, let own = first(where: { $0.apps.contains(bundleID) }) ?? first(where: { $0.serves(bundleID) }) { return own }
        return first { $0.apps.isEmpty }
    }
}

extension PadSlider {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(c.read(.kind, .off), speed: c.read(.speed, 1).clamped(0.25...3), inverted: c.read(.inverted, false), steps: c.read(.steps, 10).clamped(1...60),
                  increase: c.read(.increase, PadAction(.none)), decrease: c.read(.decrease, PadAction(.none)))
    }
}

extension PadButton {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(c.read(.action, PadAction(.none)), title: c.read(.title, ""), symbol: c.read(.symbol, ""),
                  width: c.read(.width, 1).clamped(0.5...3), id: c.read(.id, UUID()))
    }
}

extension PadShape {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: c.read(.name, ""), samples: c.readList(.samples, []), action: c.read(.action, PadAction(.none)), id: c.read(.id, UUID()))
    }
}

extension PadLayout {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard c.contains(.left) || c.contains(.buttons) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "not a layout"))
        }
        let base = PadLayout(name: "")
        self.init(name: c.read(.name, ""), apps: c.readList(.apps, []), left: c.read(.left, base.left), right: c.read(.right, base.right),
                  bottom: c.read(.bottom, base.bottom), buttons: Array(c.readList(.buttons, base.buttons).prefix(Self.maxButtons)),
                  buttonsEnabled: c.read(.buttonsEnabled, true), drawEnabled: c.read(.drawEnabled, true), shapes: c.readList(.shapes, []),
                  leftSize: c.read(.leftSize, base.leftSize).clamped(0.06...0.25), rightSize: c.read(.rightSize, base.rightSize).clamped(0.06...0.25),
                  topSize: c.read(.topSize, base.topSize).clamped(0.12...0.4), bottomSize: c.read(.bottomSize, base.bottomSize).clamped(0.08...0.3), id: c.read(.id, UUID()))
    }

    /// The same layout with its opening, typing and Shortcut actions emptied.
    public var withoutReachingActions: PadLayout {
        func safe(_ a: PadAction) -> PadAction { Self.reaching.contains(a.kind) ? PadAction(.none) : a }
        var l = self
        for i in l.buttons.indices { l.buttons[i].action = safe(l.buttons[i].action) }
        for i in l.shapes.indices { l.shapes[i].action = safe(l.shapes[i].action) }
        for edge in [\PadLayout.left, \.right, \.bottom] {
            l[keyPath: edge].increase = safe(l[keyPath: edge].increase)
            l[keyPath: edge].decrease = safe(l[keyPath: edge].decrease)
        }
        return l
    }
    private static let reaching: Set<ActionKind> = [.open, .link, .typeText, .runShortcut]

    /// Actions that reach outside the pad. A layout from someone else is checked for these before it is used.
    public var reachingActions: [PadAction] {
        let sliders = [left, right, bottom].flatMap { [$0.increase, $0.decrease] }
        return (buttons.map(\.action) + shapes.map(\.action) + sliders)
            .filter { Self.reaching.contains($0.kind) && !$0.value.isEmpty }
    }
}
