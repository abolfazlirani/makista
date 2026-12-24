import Foundation
import Testing
@testable import MakistaKit
@testable import PadKit

struct Noise { // deterministic, so a failure repeats
    var s: UInt64
    mutating func next(_ a: Double) -> Double {
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return (Double(s >> 33) / Double(1 << 31) - 0.5) * 2 * a
    }
}

func path(_ corners: [(Double, Double)], seed: UInt64, jitter: Double = 0.012, scale: Double = 1, dx: Double = 0, dy: Double = 0) -> [PadPoint] {
    var n = Noise(s: seed), out: [PadPoint] = []
    let c = corners.map { (0.5 + ($0.0 - 0.5) * scale + dx + n.next(jitter), 0.5 + ($0.1 - 0.5) * scale + dy + n.next(jitter)) }
    for (a, b) in zip(c, c.dropFirst()) {
        for i in 0..<12 {
            let t = Double(i) / 12
            out.append(PadPoint(a.0 + (b.0 - a.0) * t + n.next(jitter / 3), a.1 + (b.1 - a.1) * t + n.next(jitter / 3)))
        }
    }
    out.append(PadPoint(c.last!.0, c.last!.1))
    return wobble(out, seed: seed)
}
/// Slow bends, the way a hand deforms a shape.
func wobble(_ p: [PadPoint], seed: UInt64, by a: Double = 0.012) -> [PadPoint] {
    var n = Noise(s: seed &* 7)
    let waves = (0..<4).map { _ in (n.next(a), n.next(a), n.next(.pi), n.next(.pi)) }
    return p.enumerated().map { i, q in
        let t = Double(i) / Double(p.count)
        var x = q.x, y = q.y
        for (k, w) in waves.enumerated() {
            x += w.0 * sin(Double(k + 1) * .pi * t + w.2)
            y += w.1 * sin(Double(k + 1) * .pi * t + w.3)
        }
        return PadPoint(x, y)
    }
}
func circle(start: Double = 0, clockwise: Bool = false) -> [(Double, Double)] {
    (0...24).map { let a = start + (clockwise ? -1 : 1) * Double($0) / 24 * 2 * .pi; return (0.5 + 0.17 * cos(a), 0.5 + 0.27 * sin(a)) }
}
let tick: [(Double, Double)] = [(0.35, 0.5), (0.45, 0.35), (0.65, 0.7)]
let zed: [(Double, Double)] = [(0.35, 0.7), (0.65, 0.7), (0.35, 0.3), (0.65, 0.3)]
let up: [(Double, Double)] = [(0.5, 0.25), (0.5, 0.75)]
let square: [(Double, Double)] = [(0.35, 0.3), (0.35, 0.7), (0.6, 0.7), (0.6, 0.3), (0.35, 0.3)]

func shape(_ name: String, _ c: [(Double, Double)]) -> PadShape {
    PadShape(name: name, samples: (1...3).map { path(c, seed: UInt64($0) * 77) }, action: PadAction(.missionControl))
}

@Suite struct RecognizerTests {
    let shapes = [shape("circle", circle()), shape("tick", tick), shape("z", zed), shape("up", up)]
    let r = ShapeRecognizer()

    @Test func findsEachShapeAtOtherSizesAndPlaces() {
        for (i, c) in [circle(), tick, zed, up].enumerated() {
            var hits = 0
            for seed in 1...100 {
                let s = path(c, seed: UInt64(seed) * 991, scale: 0.7 + Double(seed % 5) * 0.12, dx: 0.05, dy: -0.04)
                if r.match(s, in: shapes)?.id == shapes[i].id { hits += 1 }
            }
            #expect(hits >= 94, "\(shapes[i].name): \(hits)/100")
        }
    }

    @Test func circleMayStartAnywhere() {
        for k in 0..<8 {
            #expect(r.match(path(circle(start: Double(k) * .pi / 4), seed: 5), in: shapes)?.id == shapes[0].id)
        }
    }

    @Test func refusesWhatItDoesNotKnow() {
        let strangers: [[(Double, Double)]] = [
            [(0.5, 0.75), (0.5, 0.25)], [(0.3, 0.5), (0.7, 0.5)], [(0.65, 0.7), (0.45, 0.35), (0.35, 0.5)],
            [(0.35, 0.3), (0.5, 0.7), (0.65, 0.3)], [(0.35, 0.7), (0.35, 0.3), (0.65, 0.3)],
        ]
        for (i, c) in strangers.enumerated() {
            for seed in 1...50 { #expect(r.match(path(c, seed: UInt64(seed) * 13), in: shapes) == nil, "stranger \(i)") }
        }
    }

    @Test func refusesScribbles() {
        var n = Noise(s: 9), wrong = 0
        for _ in 0..<300 {
            let c = (0..<7).map { _ in (0.5 + n.next(0.25), 0.5 + n.next(0.3)) }
            if r.match(path(c, seed: 3), in: shapes) != nil { wrong += 1 }
        }
        #expect(wrong <= 3, "\(wrong)/300 scribbles matched")
    }

    /// Untaught shapes that resemble taught ones: a triangle or square against a circle, a U against a V.
    @Test func tellsNearMissesApart() {
        let v: [(Double, Double)] = [(0.35, 0.7), (0.5, 0.3), (0.65, 0.7)]
        let u: [(Double, Double)] = [(0.35, 0.7), (0.35, 0.4), (0.42, 0.31), (0.5, 0.29), (0.58, 0.31), (0.65, 0.4), (0.65, 0.7)]
        let triangle: [(Double, Double)] = [(0.5, 0.75), (0.66, 0.28), (0.34, 0.28), (0.5, 0.75)]
        let taught = shapes + [shape("v", v)]
        for (name, c) in [("triangle", triangle), ("triangle, circle's way", triangle.reversed()), ("square", square),
                          ("square, circle's way", square.reversed()), ("u", u)] {
            var wrong = 0
            for seed in 1...100 where r.match(path(c, seed: UInt64(seed) * 31), in: taught) != nil { wrong += 1 }
            #expect(wrong <= 5, "\(name) matched \(wrong)/100")
        }
        var hits = 0
        for seed in 1...100 where r.match(path(v, seed: UInt64(seed) * 17), in: taught)?.id == taught[4].id { hits += 1 }
        #expect(hits >= 95, "v \(hits)/100")
    }

    /// Shapes must stay apart at every strictness the user can choose.
    @Test(arguments: [0.0, 0.25, 0.75, 1.0]) func holdsAtEveryStrictness(_ strictness: Double) {
        let r = ShapeRecognizer(strictness: strictness)
        var right = 0, wrong = 0
        for (i, c) in [circle(), tick, zed, up].enumerated() {
            for seed in 1...25 {
                let m = r.match(path(c, seed: UInt64(seed) * 403), in: shapes)
                if m?.id == shapes[i].id { right += 1 } else if m != nil { wrong += 1 }
            }
        }
        #expect(wrong == 0)
        #expect(right >= (strictness > 0.9 ? 85 : 95), "\(right)/100 at \(strictness)")
    }

    @Test func warnsAboutLookalikes() {
        #expect(r.conflict(for: path(circle(), seed: 8), in: shapes, excluding: UUID())?.name == "circle")
        #expect(r.conflict(for: path(circle(), seed: 8), in: shapes, excluding: shapes[0].id) == nil)
        #expect(r.conflict(for: path([(0.3, 0.5), (0.7, 0.5)], seed: 8), in: shapes, excluding: UUID()) == nil)
    }

    @Test func ignoresTapsAndUnreadyShapes() {
        #expect(r.match(Array(repeating: PadPoint(0.5, 0.5), count: 10), in: shapes) == nil)
        var half = shapes[1]; half.samples.removeLast()
        #expect(r.match(path(tick, seed: 4), in: [half]) == nil)
    }
}

@Suite struct LayoutTests {
    @Test func zones() {
        var l = PadLayout(name: "All")
        #expect(l.zone(at: PadPoint(0.05, 0.5)) == .left)
        #expect(l.zone(at: PadPoint(0.95, 0.5)) == .right)
        #expect(l.zone(at: PadPoint(0.5, 0.02)) == .draw)
        #expect(l.zone(at: PadPoint(0.1, 0.95)) == .button(0))
        #expect(l.zone(at: PadPoint(0.5, 0.95)) == .button(1))
        #expect(l.zone(at: PadPoint(1, 1)) == .button(2))
        l.bottom = PadSlider(.zoom)
        #expect(l.zone(at: PadPoint(0.5, 0.02)) == .bottom)
        l.left.kind = .off; l.drawEnabled = false; l.buttonsEnabled = false
        #expect(l.zone(at: PadPoint(0.05, 0.5)) == nil)
        #expect(l.zone(at: PadPoint(0.5, 0.95)) == nil)
    }

    @Test func buttonWidths() {
        var l = PadLayout(name: "All")
        l.buttons[1].width = 2
        #expect(l.buttonEnds == [0.25, 0.75, 1])
        l.buttons = []
        #expect(l.zone(at: PadPoint(0.5, 0.95)) == .draw)
    }

    @Test func appLayoutWins() throws {
        let all = [PadLayout(name: "All"), PadLayout(name: "Safari", apps: ["com.apple.Safari"])]
        #expect(all.layout(for: "com.apple.Safari")?.name == "Safari")
        #expect(all.layout(for: "com.apple.mail")?.name == "All")
        #expect(all.layout(for: nil)?.name == "All")
        let back = try JSONDecoder().decode([PadLayout].self, from: JSONEncoder().encode(all))
        #expect(back == all)
    }
}
