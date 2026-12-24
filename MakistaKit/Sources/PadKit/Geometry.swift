import Foundation
import MakistaKit

/// A point on the pad. Both axes run 0...1; the origin is the bottom-left corner.
public struct PadPoint: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }

    public func distance(to other: PadPoint) -> Double {
        ((x - other.x) * (x - other.x) + (y - other.y) * (y - other.y)).squareRoot()
    }
}

public enum PadZone: Hashable, Sendable {
    case left, right, bottom
    case button(Int)
    case draw
}
