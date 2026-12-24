import Foundation
import MakistaKit

/// Compares one-stroke drawings with recorded samples.
///
/// Strokes are resampled to evenly spaced points, centred and scaled by their longer side, so size and
/// position don't matter while proportions, direction and tilt do. A closed stroke may start anywhere.
/// A match needs three things at once: points that lie close, the same direction of travel, and like corners.
/// It prefers no answer to a wrong one.
public struct ShapeRecognizer: Sendable {
    public struct Match: Sendable, Equatable {
        public let id: UUID
        /// 0...1, higher is closer.
        public let score: Double
    }

    /// 0 is forgiving, 1 is strict.
    public var strictness: Double
    static let count = 64

    public init(strictness: Double = 0.5) { self.strictness = strictness }

    /// Largest average gap between two strokes still taken as the same shape.
    var limit: Double { 0.13 - 0.04 * min(max(strictness, 0), 1) }
    /// How well the direction of travel must agree along the stroke, 1 being the same everywhere.
    var directionLimit: Double { 0.89 + 0.06 * min(max(strictness, 0), 1) }
    /// How much the corners may differ, in radians: what separates a square from a circle.
    var cornerLimit: Double { 0.46 - 0.16 * min(max(strictness, 0), 1) }
    /// How much nearer the best shape must be than the runner-up.
    var margin: Double { 0.015 + 0.03 * min(max(strictness, 0), 1) }

    public func match(_ stroke: [PadPoint], in shapes: [PadShape], aspect: Double = 1.6) -> Match? {
        guard let candidate = Self.normalize(stroke, aspect: aspect) else { return nil }
        let ranked = shapes.filter(\.isReady).compactMap { shape -> (UUID, Double)? in
            let fits = shape.samples.compactMap { Self.normalize($0, aspect: aspect) }.map { Self.fit(candidate, $0) }
            // A sample that runs another way along the stroke is a different shape, however near it lies.
            return fits.filter { $0.direction >= directionLimit && $0.corners <= cornerLimit }.map(\.gap).min().map { (shape.id, $0) }
        }.sorted { $0.1 < $1.1 }
        guard let best = ranked.first, best.1 <= limit else { return nil }
        if ranked.count > 1, ranked[1].1 - best.1 < margin { return nil }
        return Match(id: best.0, score: max(0, 1 - best.1 / 0.4))
    }

    /// The recorded shape a new sample would be confused with.
    public func conflict(for stroke: [PadPoint], in shapes: [PadShape], excluding id: UUID, aspect: Double = 1.6) -> PadShape? {
        guard let candidate = Self.normalize(stroke, aspect: aspect) else { return nil }
        return shapes.first { shape in
            shape.id != id && shape.samples.contains { sample in
                Self.normalize(sample, aspect: aspect).map {
                    let fit = Self.fit(candidate, $0)
                    return fit.gap < limit && fit.direction >= directionLimit - 0.02 && fit.corners <= cornerLimit + 0.05
                } ?? false
            }
        }
    }

    /// True when a sample looks like the ones already recorded for the same shape.
    public func agrees(_ stroke: [PadPoint], with samples: [[PadPoint]], aspect: Double = 1.6) -> Bool {
        guard let candidate = Self.normalize(stroke, aspect: aspect) else { return false }
        let fits = samples.compactMap { Self.normalize($0, aspect: aspect) }.map { Self.fit(candidate, $0) }
        return fits.isEmpty || fits.contains { $0.gap <= limit * 1.25 && $0.direction >= directionLimit - 0.04 && $0.corners <= cornerLimit + 0.1 }
    }

    public static func isUsable(_ stroke: [PadPoint]) -> Bool { normalize(stroke, aspect: 1.6) != nil }

    static func normalize(_ stroke: [PadPoint], aspect: Double) -> [PadPoint]? {
        let points = stroke.map { PadPoint($0.x * aspect, $0.y) }
        let total = length(points)
        guard points.count >= 4, total > 0.15 else { return nil }
        var r = resample(points, total: total)
        let xs = r.map(\.x), ys = r.map(\.y)
        let side = max(xs.max()! - xs.min()!, ys.max()! - ys.min()!)
        guard side > 0.05 else { return nil }
        let cx = xs.reduce(0, +) / Double(r.count), cy = ys.reduce(0, +) / Double(r.count)
        r = r.map { PadPoint(($0.x - cx) / side, ($0.y - cy) / side) }
        return r
    }

    static func isClosed(_ p: [PadPoint]) -> Bool { p.first!.distance(to: p.last!) < 0.3 }

    struct Fit: Sendable {
        /// Average distance between matching points.
        var gap: Double
        /// Average agreement of the direction of travel, -1...1.
        var direction: Double
        /// Average difference between their sharpest turns, in radians.
        var corners: Double
    }

    static func fit(_ a: [PadPoint], _ b: [PadPoint]) -> Fit {
        func gap(_ shift: Int) -> Double {
            var sum = 0.0
            for i in 0..<count { sum += a[(i + shift) % count].distance(to: b[i]) }
            return sum / Double(count)
        }
        let closed = isClosed(a) && isClosed(b)
        // Try every eighth starting point, then look closely around the best.
        func best(_ shifts: [Int]) -> (shift: Int, gap: Double) {
            shifts.map { ($0, gap($0)) }.min { $0.1 < $1.1 }!
        }
        var start = (shift: 0, gap: 0.0)
        if closed {
            let rough = best(Array(stride(from: 0, to: count, by: 8))).shift
            start = best((-4...4).map { (rough + $0 + count) % count })
        } else {
            start.gap = gap(0)
        }
        let shift = start.shift
        let da = directions(a, closed: closed), db = directions(b, closed: closed)
        // A corner may come a point or two earlier or later, so the best of a few neighbours counts.
        func agreement(_ x: [PadPoint], _ y: [PadPoint], _ offset: Int) -> Double {
            var sum = 0.0
            for i in x.indices {
                var best = -1.0
                for slip in -2...2 {
                    var j = i + offset + slip
                    if closed { j = (j + 2 * y.count) % y.count } else if !y.indices.contains(j) { continue }
                    best = max(best, x[i].x * y[j].x + x[i].y * y[j].y)
                }
                sum += best
            }
            return sum / Double(x.count)
        }
        return Fit(gap: start.gap, direction: min(agreement(da, db, -shift), agreement(db, da, shift)),
                   corners: cornerGap(a, b))
    }

    /// Compares the sharpest turns of two strokes, wherever along the stroke they come.
    static func cornerGap(_ a: [PadPoint], _ b: [PadPoint]) -> Double {
        let x = turns(a), y = turns(b), m = min(12, x.count, y.count)
        return (0..<m).reduce(0) { $0 + abs(x[$1] - y[$1]) } / Double(m)
    }

    /// How sharply the stroke turns at each point, sharpest first.
    static func turns(_ p: [PadPoint]) -> [Double] {
        let closed = isClosed(p), n = p.count, reach = 4
        return p.indices.compactMap { i in
            if !closed, i < reach || i >= n - reach { return nil }
            let a = p[(i - reach + n) % n], b = p[i], c = p[(i + reach) % n]
            let before = atan2(b.y - a.y, b.x - a.x), after = atan2(c.y - b.y, c.x - b.x)
            return abs(atan2(sin(after - before), cos(after - before)))
        }.sorted(by: >)
    }

    /// Unit vectors along the stroke, taken over a few points so a shaky hand doesn't count as a turn.
    static func directions(_ p: [PadPoint], closed: Bool) -> [PadPoint] {
        let reach = 3
        return p.indices.map { i in
            let a = closed ? p[(i - reach + p.count) % p.count] : p[max(i - reach, 0)]
            let b = closed ? p[(i + reach) % p.count] : p[min(i + reach, p.count - 1)]
            let d = max(a.distance(to: b), 1e-9)
            return PadPoint((b.x - a.x) / d, (b.y - a.y) / d)
        }
    }

    static func length(_ p: [PadPoint]) -> Double {
        zip(p, p.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
    }

    static func resample(_ p: [PadPoint], total: Double) -> [PadPoint] {
        let step = total / Double(count - 1)
        var out = [p[0]], previous = p[0], carried = 0.0, i = 1
        while i < p.count, out.count < count {
            let d = previous.distance(to: p[i])
            if d > 0, carried + d >= step {
                let t = (step - carried) / d
                let q = PadPoint(previous.x + t * (p[i].x - previous.x), previous.y + t * (p[i].y - previous.y))
                out.append(q)
                previous = q
                carried = 0
            } else {
                carried += d
                previous = p[i]
                i += 1
            }
        }
        while out.count < count { out.append(p[p.count - 1]) }
        return out
    }
}
