import Foundation
import Testing
@testable import MakistaKit
@testable import PadKit

@Suite struct DecodingTests {
    @Test func missingAndUnknownValuesCostOnlyThemselves() throws {
        let json = #"{"name":"Mine","left":{"kind":"warp"},"buttons":[{"action":{"kind":"copy"}},{"action":{"kind":"teleport"}},7],"shapes":[{"name":"S","samples":[[{"x":0,"y":1}]]}]}"#
        let l = try JSONDecoder().decode(PadLayout.self, from: Data(json.utf8))
        #expect(l.name == "Mine" && l.left.kind == .off && l.right.kind == .volume)
        #expect(l.buttons.map(\.action.kind) == [.copy, .none])
        #expect(l.shapes.first?.samples == [[PadPoint(0, 1)]])
    }

    @Test func otherFilesAreNotLayouts() {
        #expect(throws: (any Error).self) { try JSONDecoder().decode(PadLayout.self, from: Data(#"{"a":1}"#.utf8)) }
    }

    @Test func importedLayoutsTellWhatTheyReach() {
        var l = PadLayout(name: "")
        #expect(l.reachingActions.isEmpty)
        l.buttons.append(PadButton(PadAction(.typeText, value: "hi")))
        l.bottom = PadSlider(.custom, increase: PadAction(.link, value: "example.com"))
        #expect(l.reachingActions.count == 2)
        #expect(l.withoutReachingActions.reachingActions.isEmpty && l.withoutReachingActions.buttons.count == l.buttons.count)
    }

    @Test func absurdNumbersAreHeldInRange() throws {
        let json = #"{"left":{"kind":"scroll","speed":1e12,"steps":1000000000000},"buttons":[{"action":{"kind":"copy"},"width":1e300}],"topSize":-4}"#
        let l = try JSONDecoder().decode(PadLayout.self, from: Data(json.utf8))
        #expect(l.left.speed == 3 && l.left.steps == 60 && l.buttons[0].width == 3 && l.topSize == 0.12)
    }

    @Test func versionedIdentifiersFindTheirLayout() {
        let all = [PadLayout(name: ""), PadLayout(name: "P", apps: ["com.adobe.PremierePro"])]
        #expect(all.layout(for: "com.adobe.PremierePro.25")?.name == "P")
        #expect(all.layout(for: "com.adobe.PremierePro.helper")?.name == "")
        #expect(all.layout(for: "com.adobe.PremierePro")?.name == "P")
    }

    @Test func shortcutsAreKnownByTheirCharacter() {
        let wanted: [(UInt16, String)] = [(0, "a"), (6, "z"), (9, "v"), (11, "b"), (17, "t"), (24, "="), (27, "-"), (30, "]"), (33, "["), (35, "p"),
                                          (37, "l"), (40, "k"), (42, "\\"), (43, ","), (44, "/"), (45, "n"), (46, "m"), (47, "."), (50, "`")]
        for (code, character) in wanted { #expect(KeyCombo.us(code).character == character) }
        #expect(KeyCombo.us(36).character == nil && KeyCombo.us(49).character == nil && KeyCombo.us(123).character == nil)
    }
}
