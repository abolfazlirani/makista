import Foundation
import Testing
@testable import MakistaKit
@testable import PadKit

@Suite struct SessionTests {
    func held(_ change: (inout PadLayout) -> Void = { _ in }) -> PadSession {
        var l = PadLayout(name: "")
        change(&l)
        var s = PadSession(layout: l)
        s.begin(layout: l)
        return s
    }
    func one(_ x: Double, _ y: Double, id: Int = 1) -> [Contact] { [Contact(id: id, point: PadPoint(x, y))] }

    @Test func nothingHappensWithoutTheKey() {
        var s = PadSession(layout: PadLayout(name: ""))
        #expect(s.frame(one(0.95, 0.5)).isEmpty)
        #expect(!s.blocksPointer && !s.blocksClicks)
    }

    @Test func fullSlideCoversTheRange() {
        var s = held(), sum = 0.0
        for i in 0...78 { for case .slide(.right, let d) in s.frame(one(0.95, Double(i) / 100)) { sum += d } }
        #expect(abs(sum - 1) < 0.02, "\(sum)")
        #expect(s.blocksPointer && s.blocksClicks)
        #expect(s.frame([]) == [.lifted(.right)])
        #expect(!s.blocksPointer)
    }

    @Test func speedAndReverse() {
        var s = held { $0.left.speed = 0.5; $0.left.inverted = true }, sum = 0.0
        for i in 0...78 { for case .slide(.left, let d) in s.frame(one(0.05, Double(i) / 100)) { sum += d } }
        #expect(abs(sum + 0.5) < 0.02, "\(sum)")
    }

    @Test func stepsCountBothWays() {
        var s = held { $0.right = PadSlider(.switchTabs, steps: 10) }
        var net = 0, total = 0
        for i in Array(0...78) + Array((0...78).reversed()) {
            for case .step(.right, let d) in s.frame(one(0.95, Double(i) / 100)) { net += d; total += 1 }
        }
        #expect(net == 0)
        #expect((18...20).contains(total), "\(total)")
    }

    @Test func buttonPressesOnLiftWhereTheFingerEnds() {
        var s = held()
        #expect(s.frame(one(0.1, 0.9)).contains(.hover(0)))
        #expect(s.blocksClicks)
        #expect(s.frame(one(0.5, 0.9)) == [.hover(1)])
        #expect(s.frame([]).first == .press(1))
        _ = s.frame(one(0.1, 0.9))
        #expect(s.frame(one(0.5, 0.4)) == [.hover(nil)])
        #expect(s.frame([]) == [.cancelled])
    }

    @Test func stillTapInTheMiddleIsTheMacs() {
        var s = held()
        _ = s.frame(one(0.5, 0.4)); _ = s.frame(one(0.505, 0.402))
        #expect(!s.blocksClicks)
        #expect(s.frame([]) == [.lifted(.draw)])
    }

    @Test func drawingEndsWithTheStroke() {
        var s = held()
        for i in 0...20 { _ = s.frame(one(0.3 + Double(i) * 0.02, 0.4)) }
        #expect(s.blocksClicks)
        guard case .strokeEnded(let p)? = s.frame([]).first else { Issue.record("no stroke"); return }
        #expect(p.count == 21)
    }

    @Test func secondFingerGivesTheTouchBack() {
        var s = held()
        _ = s.frame(one(0.95, 0.4))
        #expect(s.frame(one(0.95, 0.4) + one(0.5, 0.4, id: 2)) == [.cancelled])
        #expect(!s.blocksPointer && !s.blocksClicks)
        #expect(s.frame(one(0.95, 0.7)).isEmpty, "stays the Mac's until all fingers lift")
        #expect(s.frame([]).isEmpty)
        #expect(!s.frame(one(0.95, 0.4)).isEmpty)
    }

    @Test func lettingGoOfTheKeyStopsEverything() {
        var s = held()
        for i in 0...20 { _ = s.frame(one(0.3 + Double(i) * 0.02, 0.4)) }
        #expect(s.end() == [.cancelled])
        #expect(s.frame(one(0.6, 0.4)).isEmpty)
        #expect(!s.blocksPointer)
    }

    @Test func aFingerAlreadyDownStaysTheMacs() {
        var s = held()
        s.begin(layout: s.layout, touchInProgress: true)
        #expect(s.frame(one(0.5, 0.9)).isEmpty && !s.blocksPointer && !s.blocksClicks)
        #expect(s.frame([]).isEmpty)
        #expect(!s.frame(one(0.5, 0.9)).isEmpty)
    }

    @Test func partsTurnedOffStayTheMacs() {
        var s = held { $0.drawEnabled = false }
        #expect(s.frame(one(0.5, 0.4)).isEmpty)
        #expect(!s.blocksPointer)
    }
}
