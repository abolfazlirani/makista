import Foundation
import MakistaKit

public struct Contact: Hashable, Sendable {
    public var id: Int
    public var point: PadPoint
    public init(id: Int, point: PadPoint) { self.id = id; self.point = point }
}

public enum PadEffect: Hashable, Sendable {
    case touched(PadZone, PadPoint)
    /// Change of a continuous slider, as a share of its range.
    case slide(PadZone, Double)
    /// One step of a step slider: +1 up or right, -1 down or left.
    case step(PadZone, Int)
    case hover(Int?)
    case press(Int)
    case stroke([PadPoint])
    case strokeEnded([PadPoint])
    case lifted(PadZone)
    /// The touch turned out to be the Mac's: a second finger landed, or the key was let go.
    case cancelled
}

/// Turns fingers on the pad into effects while the key is held. Holds no system state, so it can be tested.
public struct PadSession: Sendable {
    public var layout: PadLayout
    public private(set) var isHeld = false
    private var state = State.idle

    private enum State: Sendable {
        case idle
        /// Left to the Mac until every finger is up.
        case ignored
        case slider(PadZone, id: Int, last: Double, start: Double, moving: Bool, carried: Double)
        case button(id: Int, index: Int?)
        case draw(id: Int, points: [PadPoint], moving: Bool)
    }

    static let slideThreshold = 0.012
    static let drawThreshold = 0.03

    public init(layout: PadLayout) { self.layout = layout }

    /// The pointer stays still while one finger is using the pad.
    public var blocksPointer: Bool {
        switch state {
        case .idle, .ignored: false
        default: isHeld
        }
    }

    /// Clicks are kept from the Mac on sliders and buttons and while drawing; a still tap in the middle passes.
    public var blocksClicks: Bool {
        switch state {
        case .slider, .button: isHeld
        case .draw(_, _, let moving): isHeld && moving
        case .idle, .ignored: false
        }
    }

    /// A finger that was already down keeps moving the pointer; the pad starts with the next touch.
    public mutating func begin(layout: PadLayout, touchInProgress: Bool = false) {
        self.layout = layout
        isHeld = true
        state = touchInProgress ? .ignored : .idle
    }

    public mutating func end() -> [PadEffect] {
        isHeld = false
        defer { state = .idle }
        switch state {
        case .idle, .ignored: return []
        case .slider(let zone, _, _, _, _, _): return [.lifted(zone)]
        case .button, .draw: return [.cancelled]
        }
    }

    /// Leaves the rest of this touch to the Mac.
    public mutating func giveBack() -> [PadEffect] {
        switch state {
        case .idle, .ignored: return []
        default: state = .ignored; return [.cancelled]
        }
    }

    public mutating func frame(_ contacts: [Contact]) -> [PadEffect] {
        guard isHeld else { return [] }
        guard let first = contacts.first else { return lift() }
        if contacts.count > 1 {
            defer { state = .ignored }
            switch state {
            case .idle, .ignored: return []
            default: return [.cancelled]
            }
        }
        switch state {
        case .ignored: return []
        case .idle: return land(first)
        case .slider(_, let id, _, _, _, _), .button(let id, _), .draw(let id, _, _):
            // A different finger without a gap: the first one ended.
            if id != first.id { return lift() + land(first) }
            return move(first.point)
        }
    }

    private mutating func land(_ c: Contact) -> [PadEffect] {
        guard let zone = layout.zone(at: c.point) else { state = .ignored; return [] }
        switch zone {
        case .left, .right, .bottom:
            let v = zone == .bottom ? c.point.x : c.point.y
            state = .slider(zone, id: c.id, last: v, start: v, moving: false, carried: 0)
        case .button(let i):
            state = .button(id: c.id, index: i)
            return [.touched(zone, c.point), .hover(i)]
        case .draw:
            state = .draw(id: c.id, points: [c.point], moving: false)
        }
        return [.touched(zone, c.point)]
    }

    private mutating func move(_ p: PadPoint) -> [PadEffect] {
        switch state {
        case .idle, .ignored:
            return []
        case .slider(let zone, let id, let last, let start, var moving, var carried):
            guard let slider = layout.slider(for: zone) else { return [] }
            let v = zone == .bottom ? p.x : p.y
            if !moving {
                guard abs(v - start) >= Self.slideThreshold else { return [] }
                moving = true
            }
            // A slide over the whole visible edge covers the whole range.
            let length = zone == .bottom ? 1 - side(layout.left, layout.leftSize) - side(layout.right, layout.rightSize)
                                         : 1 - (layout.showsButtons ? layout.topSize : 0)
            let delta = (v - last) / max(length, 0.2) * (slider.inverted ? -1 : 1)
            if slider.kind.isContinuous {
                state = .slider(zone, id: id, last: v, start: start, moving: true, carried: 0)
                return delta == 0 ? [] : [.slide(zone, delta * slider.speed)]
            }
            carried += delta * Double(max(slider.steps, 1))
            let whole = Int(carried.rounded(.towardZero))
            carried -= Double(whole)
            state = .slider(zone, id: id, last: v, start: start, moving: true, carried: carried)
            return Array(repeating: .step(zone, whole.signum()), count: abs(whole))
        case .button(let id, let index):
            var now: Int?
            if case .button(let i)? = layout.zone(at: p) { now = i }
            state = .button(id: id, index: now)
            return now == index ? [] : [.hover(now)]
        case .draw(let id, var points, var moving):
            if points.last!.distance(to: p) > 0.002 { points.append(p) }
            if !moving, points[0].distance(to: p) >= Self.drawThreshold { moving = true }
            state = .draw(id: id, points: points, moving: moving)
            return moving ? [.stroke(points)] : []
        }
    }

    private func side(_ s: PadSlider, _ size: Double) -> Double { s.kind == .off ? 0 : size }

    private mutating func lift() -> [PadEffect] {
        defer { state = .idle }
        switch state {
        case .idle, .ignored: return []
        case .slider(let zone, _, _, _, _, _): return [.lifted(zone)]
        case .button(_, let index):
            guard let index else { return [.cancelled] }
            return [.press(index), .lifted(.button(index))]
        case .draw(_, let points, let moving): return moving ? [.strokeEnded(points)] : [.lifted(.draw)]
        }
    }
}
