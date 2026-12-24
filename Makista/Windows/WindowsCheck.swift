#if DEBUG
import AppKit
import MakistaKit
import PadKit
import SwiftUI

/// Made-up windows. Nothing here reaches a real one.
final class PaperDesk: WindowDesk, @unchecked Sendable {
    struct Paper { var frame: CGRect; var bundleID: String; var title = ""; var least = CGSize(width: 50, height: 50); var step = 1.0; var isFullScreen = false; var pid: pid_t = 1 }
    private let lock = NSLock()
    private var papers: [UInt32: Paper] = [:]
    /// Front to back.
    private var order: [UInt32] = []
    private var quiet = 0
    private(set) var writes = 0
    private(set) var pointer: CGPoint?
    private(set) var raised: [UInt32] = []
    /// Seconds each change takes, as with an app that is slow to answer.
    var delay = 0.0
    var allowed = true
    /// Apps that are open without a window to be seen.
    var windowless: Set<String> = []

    var isAllowed: Bool { allowed }
    var isQuiet: Bool { lock.withLock { quiet == 0 } }
    @discardableResult func add(_ frame: CGRect, _ bundleID: String = "test.one", title: String = "", least: CGSize = CGSize(width: 50, height: 50), step: Double = 1) -> DeskWindow {
        lock.withLock {
            let id = UInt32(papers.count + 1)
            papers[id] = Paper(frame: frame, bundleID: bundleID, title: title, least: least, step: step)
            order.insert(id, at: 0)
            return window(id)
        }
    }
    private func window(_ id: UInt32) -> DeskWindow { DeskWindow(id: id, pid: papers[id]?.pid ?? 1, bundleID: papers[id]?.bundleID, app: papers[id]?.bundleID ?? "") }
    func change(_ w: DeskWindow, _ body: (inout Paper) -> Void) { lock.withLock { if var p = papers[w.id] { body(&p); papers[w.id] = p } } }
    func bringFront(_ w: DeskWindow) { lock.withLock { order.removeAll { $0 == w.id }; order.insert(w.id, at: 0) } }

    func front() -> DeskWindow? { lock.withLock { order.first.map(window) } }
    func window(at p: CGPoint) -> DeskWindow? { lock.withLock { order.first { papers[$0]?.frame.contains(p) ?? false }.map(window) } }
    func windows(of bundleID: String?) -> [DeskWindow] { lock.withLock { order.filter { papers[$0]?.isFullScreen == false && (bundleID == nil || papers[$0]?.bundleID == bundleID) }.map(window) } }
    func isRunning(_ bundleID: String) -> Bool { windowless.contains(bundleID) || !windows(of: bundleID).isEmpty }
    func title(of w: DeskWindow) -> String { lock.withLock { papers[w.id]?.title ?? "" } }
    func frame(of w: DeskWindow) -> CGRect? { lock.withLock { papers[w.id]?.frame } }
    func isFullScreen(_ w: DeskWindow) -> Bool { lock.withLock { papers[w.id]?.isFullScreen ?? false } }
    func setPosition(_ point: CGPoint, of w: DeskWindow) { if delay > 0 { Thread.sleep(forTimeInterval: delay) }; lock.withLock { writes += 1 }; change(w) { $0.frame.origin = point } }
    func setSize(_ size: CGSize, of w: DeskWindow) {
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }
        lock.withLock { writes += 1 }
        change(w) { p in p.frame.size = CGSize(width: max(p.least.width, (size.width / p.step).rounded(.down) * p.step), height: max(p.least.height, (size.height / p.step).rounded(.down) * p.step)) }
    }
    func raise(_ w: DeskWindow) { lock.withLock { raised.append(w.id) }; bringFront(w) }
    func begin(_ w: DeskWindow) { lock.withLock { quiet += 1 } }
    func end(_ w: DeskWindow) { lock.withLock { quiet -= 1 } }
    func movePointer(to p: CGPoint) { lock.withLock { pointer = p } }
}

/// Checks the window module with made-up windows and draws its pages and panels off the screen.
/// `Makista --snapshot <folder> --windows logic|page|panels`
@MainActor enum WindowsCheck {
    static var failures = 0
    static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        print((ok ? "PASS " : "FAIL ") + name + (ok ? "" : " — " + detail())); fflush(stdout)
        if !ok { failures += 1 }
    }
    static func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }

    static func run(_ part: String, _ folder: String) async {
        Task { try? await Task.sleep(for: .seconds(100)); print("FAIL took too long"); fflush(stdout); exit(2) }
        let dir = URL(filePath: folder)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard Store.testFolder != nil else { check("runs in a folder of its own", false); return }
        switch part {
        case "logic":
            Store.shared.settings.language = .english
            settingsHold(); geometry(); plans(); files(); edgesHold(); gate(); grid(); tilingComesBack()
            arranging(); companion(); layouts(); dragging(); ownWindows(); recording(); messages(); await controller(); await displaysCome()
        case "page": await pages(dir)
        default: await panels(dir)
        }
        print("DONE, \(failures) failed")
    }

    // MARK: Made-up displays

    nonisolated static let main = DeskDisplay(id: "A", name: "Main", frame: CGRect(x: 0, y: 0, width: 1600, height: 1000), visible: CGRect(x: 0, y: 30, width: 1600, height: 900), isMain: true)
    nonisolated static let side = DeskDisplay(id: "B", name: "Side", frame: CGRect(x: 1600, y: 0, width: 1200, height: 800), visible: CGRect(x: 1600, y: 30, width: 1200, height: 770))
    nonisolated static let tall = DeskDisplay(id: "C", name: "Tall", frame: CGRect(x: -900, y: 0, width: 900, height: 1600), visible: CGRect(x: -900, y: 30, width: 900, height: 1570))
    static func rooms(_ displays: [DeskDisplay], _ s: WindowsSettings = WindowsSettings()) -> [WindowArea] {
        WindowPlanner.areas(displays, reserved: [:], gaps: s.gaps, companion: s.companion, on: nil).areas
    }
    static func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
    private static func quick(_ change: (inout WindowsSettings) -> Void = { _ in }) -> WindowsSettings {
        var s = WindowsSettings(); s.enabled = true; s.motion.glides = false; change(&s); return s
    }
    private static func same(_ name: String, _ got: CGRect?, _ want: CGRect) { check(name, got.map { WindowGeometry.near($0, want, 0.5) } ?? false, "\(got.map { "\($0)" } ?? "nil"), wanted \(want)") }

    // MARK: Settings

    private static func settingsHold() {
        var s = WindowsSettings()
        check("off until switched on", !s.enabled && !s.grab.isOn && !s.surroundings.pausesMacTiling)
        check("42 orders", WindowPlace.allCases.count == 42)
        check("no two usual shortcuts are the same", Set(s.shortcuts.values.map { "\($0.keyCode)-\($0.modifiers)" }).count == s.shortcuts.count, "\(s.shortcuts.count)")
        let zone = WindowZone(name: "Wide", x: 0.1, y: 0, width: 0.8, height: 1)
        s.enabled = true; s.shortcuts["leftHalf"] = nil; s.shortcuts["center"] = KeyCombo(3, KeyCombo.command)
        s.zones = [zone]; s.edges.landscape["top"] = .zone(zone.id); s.edges.portrait["left"] = WindowTarget.none
        s.layouts = [WindowLayout(name: "Work", seats: [WindowSeat(bundleID: "a.b", app: "B", title: "x")], display: "A")]
        s.exceptions = [WindowException(bundleID: "c.d", name: "D")]; s.companion.bundleID = "e.f"; s.shares = [.quarter]; s.gaps.margins.left = 12
        let copy = (try? JSONEncoder().encode(s)).flatMap { try? JSONDecoder().decode(WindowsSettings.self, from: $0) }
        check("settings survive saving", copy == s)
        check("a removed shortcut stays removed", copy?.shortcut(.place(.leftHalf)) == nil && copy?.shortcut(.place(.rightHalf)) != nil)
        func read(_ text: String) -> WindowsSettings? { try? JSONDecoder().decode(WindowsSettings.self, from: Data(text.utf8)) }
        check("an empty file gives the usual settings", read("{}") == WindowsSettings())
        let odd = read(#"{"enabled":true,"repeats":"dance","shortcuts":{"leftHalf":5,"center":{"keyCode":3,"modifiers":1048576}},"zones":[4,{"width":9,"x":-3}],"edges":{"depth":9999,"landscape":{"left":"zzz","top":"maximize"}},"layouts":[{"seats":[{"app":"no id"},{"bundleID":"a"}]}],"grab":{"modifiers":0},"grid":{"columns":900,"rows":-1},"shares":["third","third","half"],"exceptions":[{"name":"x"}]}"#)
        check("bad values cost only themselves", odd?.enabled == true && odd?.repeats == .sizes && odd?.shortcuts.count == 1 && odd?.zones.count == 1 && odd?.edges.depth == 40
              && odd?.edges.landscape.count == 1 && odd?.layouts.first?.seats.count == 1 && odd?.grid.columns == 12 && odd?.grid.rows == 3 && odd?.shares == [.third] && odd?.exceptions.isEmpty == true)
        check("a grab always has a key", odd?.grab.modifiers == WindowGrab().modifiers)
        check("a zone stays on the screen", odd?.zones.first.map { rect(0, 0, 1, 1).contains($0.unit) } == true)
        s.removeZone(zone.id)
        check("a removed zone leaves no edge pointing at it", s.edges.landscape["top"] == WindowTarget.none)
        check("every symbol exists", WindowPlace.allCases.compactMap(\.symbol).allSatisfy { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil })
        for language in [AppLanguage.english, .persian] {
            Store.shared.settings.language = language
            for portrait in [false, true] { check("every order has its own name, \(language), portrait \(portrait)", Set(WindowPlace.allCases.map { $0.title(portrait: portrait) }).count == 42) }
        }
        Store.shared.settings.language = .english
    }

    // MARK: Sums

    private static func geometry() {
        // The figures measured on the development Mac.
        same("left half where macOS puts it", WindowGeometry.flip(rect(0, 82, 840, 938), 1050), rect(0, 30, 840, 938))
        check("flipping twice changes nothing", WindowGeometry.flip(WindowGeometry.flip(rect(5, 7, 11, 13), 900), 900) == rect(5, 7, 11, 13))
        for display in [main, tall] {
            for place in WindowPlace.allCases { if let u = place.unit(portrait: display.isPortrait) { check("\(place) lies on the screen, \(display.name)", rect(-0.0001, -0.0001, 1.0002, 1.0002).contains(u)) } }
            for row in [WindowPlace.firstThird, .firstFourth, .topLeftSixth].compactMap(\.row) + [[.leftHalf, .rightHalf], [.topHalf, .bottomHalf], [.topLeft, .topRight, .bottomLeft, .bottomRight]] {
                let units = row.compactMap { $0.unit(portrait: display.isPortrait) }
                let sum = units.reduce(0) { $0 + $1.width * $1.height }
                let apart = units.enumerated().allSatisfy { i, a in units[(i + 1)...].allSatisfy { let x = a.intersection($0); return x.isNull || x.width * x.height < 1e-9 } }
                check("\(row[0]) and its neighbours fill \(display.name) without overlap", abs(sum - 1) < 1e-9 && apart, "\(sum)")
            }
        }
        var s = WindowsSettings()
        s.gaps.between = 10; s.gaps.margins = WindowInsets(top: 5, left: 6, bottom: 7, right: 8)
        let room = rooms([main], s)[0]
        let l = room.frame(rect(0, 0, 0.5, 1)), r = room.frame(rect(0.5, 0, 0.5, 1))
        check("neighbours are one gap apart", r.minX - l.maxX == 10, "\(r.minX - l.maxX)")
        check("margins on all sides", l.minX == 6 && l.minY == 35 && r.maxX == 1592 && l.maxY == 923, "\(l) \(r)")
        let thirds = (0..<3).map { room.frame(rect(Double($0) / 3, 0, 1.0 / 3, 1)) }
        check("thirds are whole points and one gap apart", thirds.allSatisfy { $0.minX == $0.minX.rounded() } && abs(thirds[1].minX - thirds[0].maxX - 10) <= 1 && abs(thirds[2].minX - thirds[1].maxX - 10) <= 1)
        let full = rect(0, 0, 1000, 800)
        same("a stubborn window stays on its side", WindowGeometry.settled(CGSize(width: 600, height: 800), wanted: rect(500, 0, 500, 800), in: full), rect(400, 0, 600, 800))
        same("in the middle it stays in the middle", WindowGeometry.settled(CGSize(width: 500, height: 800), wanted: rect(300, 0, 400, 800), in: full), rect(250, 0, 500, 800))
        same("larger grows on free sides", WindowGeometry.stepped(rect(0, 100, 400, 300), by: 30, in: full, least: 0.25), rect(0, 70, 430, 360))
        same("smaller keeps to the edge", WindowGeometry.stepped(rect(0, 100, 400, 300), by: -30, in: full, least: 0.25), rect(0, 130, 370, 240))
        same("a full window shrinks on all sides", WindowGeometry.stepped(full, by: -30, in: full, least: 0.25), rect(30, 30, 940, 740))
        same("as tall as the room stays as tall", WindowGeometry.stepped(rect(300, 0, 400, 800), by: -30, in: full, least: 0.25), rect(330, 0, 340, 800))
        var small = rect(300, 200, 400, 300)
        for _ in 0..<40 { small = WindowGeometry.stepped(small, by: -30, in: full, least: 0.25) }
        check("smaller stops in time", small.width >= 249 && small.height >= 199, "\(small)")
        for _ in 0..<80 { small = WindowGeometry.stepped(small, by: 30, in: full, least: 0.25) }
        check("larger stops at the screen", small == full, "\(small)")
        check("the glide starts, ends and never goes back", WindowGeometry.glide(0) == 0 && WindowGeometry.glide(1) == 1 && (1...100).allSatisfy { WindowGeometry.glide(Double($0) / 100) >= WindowGeometry.glide(Double($0 - 1) / 100) && WindowGeometry.glide(Double($0) / 100) <= 1 })
        same("holding a corner leaves the opposite one", WindowGeometry.grabbed(rect(100, 100, 400, 300), by: CGSize(width: -50, height: 20), resizing: (right: false, bottom: true)), rect(50, 100, 450, 320))
        same("a held window has a least size", WindowGeometry.grabbed(rect(100, 100, 400, 300), by: CGSize(width: 900, height: 0), resizing: (right: false, bottom: true)), rect(380, 100, 120, 300))
        check("a pulled side is a resize", WindowGeometry.isResize(from: rect(0, 0, 100, 100), to: rect(0, 0, 130, 100)) && WindowGeometry.isResize(from: rect(0, 0, 100, 100), to: rect(-20, 0, 120, 100)))
        check("a moved window is not, even when it changes size", !WindowGeometry.isResize(from: rect(0, 0, 100, 100), to: rect(30, 0, 100, 100)) && !WindowGeometry.isResize(from: rect(0, 0, 100, 100), to: rect(30, 20, 180, 140)))
        let back = WindowGeometry.undocked(rect(0, 0, 1000, 800), size: CGSize(width: 400, height: 300), pointer: CGPoint(x: 900, y: 10))
        check("a window dragged off stays under the pointer", back.contains(CGPoint(x: 900, y: 10)), "\(back)")
    }

    // MARK: Decisions

    private static func plan(_ target: WindowTarget, _ frame: CGRect, _ memory: WindowMemory?, _ areas: [WindowArea], _ s: WindowsSettings) -> WindowPlan? { try? WindowPlanner.plan(target, frame: frame, memory: memory, areas: areas, settings: s).get() }
    /// Presses the same or other keys in turn and says where the window is after each.
    private static func press(_ places: [WindowPlace], from start: CGRect, _ displays: [DeskDisplay], _ s: WindowsSettings) -> [CGRect] {
        var frame = start, memory: WindowMemory?
        let areas = rooms(displays, s)
        return places.map { p in
            if let next = plan(.place(p), frame, memory, areas, s) { memory = WindowPlanner.remember(next, frame: frame, before: memory, areas: areas); frame = next.frame }
            return frame
        }
    }

    private static func plans() {
        let start = rect(200, 200, 500, 400)
        var s = WindowsSettings()
        let widths = press([.leftHalf, .leftHalf, .leftHalf, .leftHalf], from: start, [main], s).map(\.width)
        check("left half goes through its sizes and round again", widths == [800, 1067, 533, 800], "\(widths)")
        s.shares = [.quarter, .threeQuarters]
        check("sizes follow the user's order", press([.rightHalf, .rightHalf, .rightHalf], from: start, [main], s).map(\.width) == [800, 400, 1200])
        s = WindowsSettings(); s.cornerAxis = .both
        let corner = press([.bottomRight, .bottomRight], from: start, [main], s)
        same("corners can change in both directions", corner[1], rect(533, 330, 1067, 600))
        s = WindowsSettings(); s.repeats = .displays
        let along = press([.leftHalf, .leftHalf, .leftHalf, .leftHalf], from: rect(1700, 100, 500, 400), [main, side], s)
        same("carried on to the display beside it", along[1], rect(800, 30, 800, 900))
        same("and across that one", along[2], rect(0, 30, 800, 900))
        same("the last display is the end", along[3], along[2])
        s.repeats = .both
        let both = press([.rightHalf, .rightHalf, .rightHalf, .rightHalf], from: start, [main, side], s)
        same("sizes first, then the next display", both[3], rect(1600, 30, 600, 770))
        s.repeats = .nothing
        check("or nothing at all", Set(press([.leftHalf, .leftHalf, .leftHalf], from: start, [main, side], s).map(\.width)) == [800])
        s = WindowsSettings()
        check("thirds stay unless asked to walk", press([.firstThird, .firstThird], from: start, [main], s).map(\.minX) == [0, 0])
        s.walksRow = true
        check("thirds walk along", press([.centerThird, .centerThird, .centerThird, .centerThird], from: start, [main], s).map(\.minX) == [533, 1067, 0, 533])
        s = WindowsSettings()
        let fill = press([.leftHalf, .maximize, .maximize], from: start, [main], s)
        same("filling twice brings the earlier size back", fill[2], start)
        same("back to before the first place", press([.leftHalf, .topRight, .larger, .restore], from: start, [main], s)[3], start)
        check("nothing to go back to", { if case .failure(.nothingToRestore) = WindowPlanner.plan(.place(.restore), frame: start, memory: nil, areas: rooms([main]), settings: s) { true } else { false } }())
        check("no other display", { if case .failure(.onlyOneDisplay) = WindowPlanner.plan(.place(.nextDisplay), frame: start, memory: nil, areas: rooms([main]), settings: s) { true } else { false } }())
        let over = press([.leftHalf, .nextDisplay, .leftHalf, .restore], from: start, [main, side], s)
        same("a placed window keeps its place on the next display", over[1], rect(1600, 30, 600, 770))
        same("and its next press goes on from there", over[2], rect(1600, 30, 800, 770))
        check("its earlier size comes back on that display", over[3].size == start.size && side.frame.contains(over[3]), "\(over[3])")
        s.crossing = .size
        check("or keeps its size", press([.nextDisplay], from: start, [main, side], s)[0].size == start.size)
        s = WindowsSettings()
        same("a free window keeps its share", press([.nextDisplay], from: rect(800, 480, 800, 450), [main, side], s)[0], rect(2200, 415, 600, 385))
        same("upright screens split top to bottom", press([.firstThird], from: rect(-800, 100, 300, 300), [main, tall], s)[0], rect(-900, 30, 900, 523))
        same("to the right edge at its size", press([.moveRight], from: start, [main], s)[0], rect(1100, 200, 500, 400))
        s.repeats = .displays
        same("then on to the next display", press([.moveRight, .moveRight], from: start, [main, side], s)[1], rect(1600, 147, 500, 400))
        s = WindowsSettings(); s.gaps.margins = WindowInsets(top: 20, left: 20, bottom: 20, right: 20); s.gaps.whenMaximized = false
        same("filling can ignore the margins", press([.maximize], from: start, [main], s)[0], main.visible)
        s.gaps.whenMaximized = true
        same("or keep them", press([.maximize], from: start, [main], s)[0], rect(20, 50, 1560, 860))
        s.gaps.mainDisplayOnly = true
        same("margins only on the main display", press([.maximize], from: rect(1700, 100, 300, 300), [main, side], s)[0], side.visible)
        same("nearly fills", press([.almostMaximize], from: start, [main], WindowsSettings())[0], rect(80, 75, 1440, 810))
        let zone0 = WindowZone(name: "Z", x: 0.25, y: 0, width: 0.5, height: 1)
        s = WindowsSettings(); s.zones = [zone0]
        same("a zone of one's own", plan(.zone(zone0.id), start, nil, rooms([main]), s)?.frame, rect(400, 30, 800, 900))
        s.zones = [WindowZone(name: "Side only", displays: ["B"])]
        let away = WindowTarget.zone(s.zones[0].id)
        func zone(_ displays: [DeskDisplay], on display: String? = nil) -> Result<WindowPlan, WindowReport> { WindowPlanner.plan(away, frame: start, memory: nil, areas: rooms(displays), settings: s, display: display) }
        same("a zone of another display is found there", try? zone([main, side]).get().frame, rect(1600, 30, 600, 770))
        check("without that display it says so", { if case .failure(.noDisplayThere) = zone([main, tall]) { true } else { false } }())
        check("and a drag to an edge elsewhere shows nothing", { if case .failure(.gone) = zone([main, side], on: "A") { true } else { false } }())
        s.zones = [zone0]
        check("a zone that is gone moves nothing", plan(.zone(UUID()), start, nil, rooms([main]), s) == nil)
        for place in WindowPlace.allCases where place != .restore {
            for displays in [[main], [main, side, tall]] {
                guard let p = plan(.place(place), start, nil, rooms(displays), WindowsSettings()) else { if displays.count > 1 { check("\(place) answers", false) }; continue }
                if !p.area.full.insetBy(dx: -1, dy: -1).contains(p.frame) { check("\(place) stays on screen", false, "\(p.frame)") }
            }
        }
    }

    private static func files() {
        var s = WindowsSettings(); s.zones = [WindowZone(name: "Z")]; s.surroundings.pausesMacTiling = true; s.enabled = true; s.grab.isOn = true
        let data = (try? WindowsFile.write(s)) ?? Data()
        let back = WindowsFile.read(data, over: WindowsSettings())
        check("a file brings everything but the switches that touch this Mac", back?.zones == s.zones && back?.enabled == false && back?.surroundings.pausesMacTiling == false && back?.grab.isOn == false)
        check("other files are refused", WindowsFile.read(Data("{}".utf8), over: s) == nil && WindowsFile.read(Data("hello".utf8), over: s) == nil)
        check("so is one that names no setting", [#"{"makistaWindows":{}}"#, #"{"makistaWindows":{"colour":1}}"#, #"{"makistaWindows":[1]}"#].allSatisfy { WindowsFile.read(Data($0.utf8), over: s) == nil })
        check("a part of the settings is enough", WindowsFile.read(Data(#"{"makistaWindows":{"walksRow":true}}"#.utf8), over: WindowsSettings())?.walksRow == true)
        check("the question counts what is here and what comes", WindowsFile.question(s, WindowsSettings()).contains("Yours: zones 1, layouts 0") && WindowsFile.question(s, WindowsSettings()).contains("file: zones 0"), WindowsFile.question(s, WindowsSettings()))
        let u = WindowZoneEditor.unit(from: CGPoint(x: 230, y: 110), to: CGPoint(x: 90, y: 5), in: CGSize(width: 240, height: 160))
        check("a zone drawn from right to left", u == rect(9.0 / 24, 0, 14.0 / 24, 11.0 / 16), "\(u)")
    }

    private static func edgesHold() {
        let all = [main, side]
        func spot(_ x: Double, _ y: Double, between: Bool = true) -> String { WindowGeometry.spot(at: CGPoint(x: x, y: y), all, depth: 10, corner: 90, betweenDisplays: between).map { $0.0.id + "-" + $0.1.rawValue } ?? "-" }
        let cases: [(Double, Double, String)] = [(3, 500, "A-left"), (3, 40, "A-topLeft"), (50, 3, "A-topLeft"), (800, 2, "A-top"), (800, 998, "A-bottom"), (3, 990, "A-bottomLeft"), (800, 500, "-"), (1592, 500, "-"), (1599, 500, "A-right"), (1601, 500, "B-left"), (2795, 400, "B-right"), (2795, 790, "B-bottomRight")]
        for (x, y, want) in cases { check("pointer at \(Int(x)),\(Int(y))", spot(x, y) == want, "\(spot(x, y)), wanted \(want)") }
        check("edges between displays can be left out", spot(1599, 500, between: false) == "-")
        let dock = { () -> DockSettings in var d = DockSettings(); d.enabled = true; d.behavior.hiding = .never; return d }()
        let depth = dock.look.edgeGap + dock.look.iconSize + dock.look.padding * 2
        check("room for Makista's Dock", WindowsController.reserved(main, dock: dock, hasDock: true, room: .whenShown, stage: 0).bottom == depth)
        var hides = dock; hides.behavior.hiding = .smart
        check("none for one that hides", WindowsController.reserved(main, dock: hides, hasDock: true, room: .whenShown, stage: 0) == WindowInsets() && WindowsController.reserved(main, dock: hides, hasDock: true, room: .always, stage: 0).bottom == depth)
        var left = dock; left.look.edge = .left
        let staged = WindowsController.reserved(main, dock: left, hasDock: true, room: .whenShown, stage: 190)
        check("Stage Manager stands across from a Dock on the left", staged.left == depth && staged.right == 190 && WindowsController.reserved(main, dock: DockSettings(), hasDock: true, room: .whenShown, stage: 190).left == 190)
    }

    private static func gate() {
        var g = WindowGrabGate()
        let a = CGPoint(x: 100, y: 100), far = CGPoint(x: 140, y: 100)
        check("a plain click goes through", g.down(.left, at: a, wanted: false) == .pass && g.dragged(.left, to: far) == .pass && g.up(.left) == .pass)
        check("a held click that doesn't move is given back", g.down(.left, at: a, wanted: true) == .swallow && g.dragged(.left, to: CGPoint(x: 101, y: 101)) == .swallow && g.up(.left) == .replay && g.up(.left) == .pass)
        _ = g.down(.left, at: a, wanted: true); g.rule(g.turn, ours: true)
        check("a held drag is kept to the end", g.dragged(.left, to: far) == .swallow && g.isDragging && g.up(.left) == .swallow && g.held == nil)
        _ = g.down(.left, at: a, wanted: true); let turn = g.turn; g.rule(turn, ours: false)
        check("a drag on another app's window is given back whole", g.dragged(.left, to: far) == .replay && g.dragged(.left, to: far) == .pass && g.up(.left) == .pass)
        _ = g.down(.right, at: a, wanted: true); g.rule(turn, ours: false)
        check("an old answer doesn't count", g.dragged(.right, to: far) == .swallow && g.down(.left, at: a, wanted: true) == .pass && g.up(.left) == .pass && g.up(.right) == .swallow)
        _ = g.down(.left, at: a, wanted: true); g.reset()
        check("letting go in the middle frees every later click", g.dragged(.left, to: far) == .pass && g.up(.left) == .pass)
        _ = g.down(.left, at: a, wanted: true); g.rule(g.turn, ours: true); _ = g.dragged(.left, to: far)
        check("after a release that never came, the next click is whole", g.down(.left, at: a, wanted: false) == .pass && g.held == nil && g.dragged(.left, to: far) == .pass && g.up(.left) == .pass)
        _ = g.down(.left, at: a, wanted: true)
        check("and may be held in its turn", g.down(.left, at: a, wanted: true) == .swallow && g.dragged(.left, to: far) == .swallow && g.up(.left) == .swallow)
        var o = WindowTap.Options(edges: true, grab: WindowGrab())
        let keys = KeyCombo.control | KeyCombo.option
        check("only exactly the chosen keys hold a window", WindowTap.isGrab(.left, keys | 0x21, o) == (true, false) && !WindowTap.isGrab(.left, keys | KeyCombo.command, o).0 && !WindowTap.isGrab(.left, 0, o).0 && WindowTap.isGrab(.right, keys, o) == (true, true))
        o.grab?.resize = .withShift
        check("resizing with Shift", WindowTap.isGrab(.left, keys | KeyCombo.shift, o) == (true, true) && !WindowTap.isGrab(.right, keys, o).0)
        // The tap's own code, with events that are made here and never sent.
        final class Heard: @unchecked Sendable { var all: [String] = []; var back = 0 }
        let heard = Heard(), tap = WindowTap()
        tap.giveBack = { _, _ in heard.back += 1 }
        tap.onSignal = { s in let name = switch s { case .down: "down"; case .dragged: "dragged"; case .up: "up"; case .keys: "keys"; case .grab(let turn, _, let r): r ? "resize\(turn)" : "grab\(turn)"; case .grabMoved: "moved"; case .grabEnded(_, _, let m): m ? "ended" : "click"; case .lost: "lost" }; heard.all.append(name) }
        let both = WindowTap.Options(edges: true, grab: WindowGrab())
        func send(_ type: CGEventType, _ p: CGPoint, _ flags: UInt64 = 0, _ options: WindowTap.Options? = nil) -> Bool { tap.pretend(options ?? both, type, p, flags, button: type.rawValue == 3 || type.rawValue == 4 || type.rawValue == 7 ? .right : .left) }
        let plain = [send(.leftMouseDown, a), send(.leftMouseDragged, far), send(.leftMouseUp, far)]
        check("the tap lets plain drags through and tells of them", plain == [true, true, true] && heard.all == ["down", "dragged", "up"], "\(heard.all)")
        heard.all = []
        let click = [send(.leftMouseDown, a, keys), send(.leftMouseUp, a, keys)]
        check("a click with the keys reaches the app whole", click == [false, true] && heard.back == 1 && heard.all == ["grab1", "click"], "\(heard.all) \(click)")
        heard.all = []; heard.back = 0
        let hold = [send(.leftMouseDown, a, keys), send(.leftMouseDragged, far, keys), send(.leftMouseUp, far, 0)]
        check("a held window's clicks stay with Makista, keys let go or not", hold == [false, false, false] && heard.back == 0 && heard.all == ["grab2", "moved", "ended"], "\(heard.all) \(hold)")
        heard.all = []
        let right = [send(.rightMouseDown, a, keys), send(.rightMouseDragged, far, keys), send(.rightMouseUp, far, keys)]
        check("the right button resizes", right == [false, false, false] && heard.all == ["resize3", "moved", "ended"], "\(heard.all)")
        heard.all = []
        _ = send(.leftMouseDown, a, keys); tap.rule(4, ours: false)
        let given = [send(.leftMouseDragged, far, keys), send(.leftMouseDragged, a, keys), send(.leftMouseUp, a, keys)]
        check("a drag that isn't Makista's is handed on with its press", given == [true, true, true] && heard.back == 1 && heard.all == ["grab4"], "\(heard.all) \(given)")
        heard.all = []
        let listening = WindowTap.Options(edges: true, grab: nil)
        check("while only the edges are on, nothing is ever held back", [send(.leftMouseDown, a, keys, listening), send(.leftMouseDragged, far, keys, listening), send(.leftMouseUp, far, keys, listening)] == [true, true, true] && heard.all == ["down", "dragged", "up"], "\(heard.all)")
        heard.all = []; heard.back = 0
        _ = send(.leftMouseDown, a, keys); _ = send(.leftMouseDragged, far, keys)
        let later = [send(.leftMouseDown, a), send(.leftMouseDragged, far), send(.leftMouseUp, far)]
        check("a lost release costs no later click", later == [true, true, true] && heard.back == 0 && heard.all.suffix(4) == ["lost", "down", "dragged", "up"], "\(heard.all) \(later)")
        heard.all = []
        _ = send(.leftMouseDown, a, keys); _ = send(.leftMouseDragged, far, keys); tap.letGo()
        check("a locked screen ends a held drag", heard.all.last == "lost" && send(.leftMouseUp, far, keys), "\(heard.all)")
    }

    private static func grid() {
        var g = WindowGridChoice(columns: 6, rows: 4)
        check("the grid begins at the left half", WindowPlace.matching(g.unit, portrait: false) == .leftHalf)
        g.move(9, 0); check("it moves up to the edge", WindowPlace.matching(g.unit, portrait: false) == .rightHalf)
        g.stretch(0, -2); check("and stretches", WindowPlace.matching(g.unit, portrait: false) == .topRight, "\(g.unit)")
        g.from = (2, 0); g.to = (3, 3); check("a block that is a third has its name", WindowPlace.matching(g.unit, portrait: false) == .centerThird)
        g.from = (1, 1); g.to = (1, 1); check("other blocks have none", WindowPlace.matching(g.unit, portrait: false) == nil)
        g.stretch(-5, -5); check("the corner may cross over", g.x == 0...1 && g.y == 0...1)
        let c = WindowGridChoice.cell(at: CGPoint(x: 400, y: -4), in: CGSize(width: 380, height: 200), columns: 6, rows: 4)
        check("a drag past the edge stays in", c == (5, 0))
        check("keys", WindowGridKey(code: 123, shift: true) == .stretch(-1, 0) && WindowGridKey(code: 125, shift: false) == .move(0, 1) && WindowGridKey(code: 36, shift: false) == .pick && WindowGridKey(code: 0, shift: false) == nil)
    }

    private static func tilingComesBack() {
        let folder = Store.folder.appending(path: "tiling", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: folder); try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let before: [String: DockJournal.Value] = [MacTiling.keys[1]: .bool(true), "GloballyEnabled": .integer(1)]
        let memory = MemoryTilingPreferences(before)
        let tiling = MacTiling(preferences: memory, folder: folder)
        check("an absent setting counts as on", tiling.snapsAtEdges)
        check("pausing", tiling.pause() && tiling.isPaused && !tiling.snapsAtEdges)
        check("pausing again keeps the true values", MacTiling(preferences: memory, folder: folder).pause())
        check("putting back, what was absent included", MacTiling(preferences: memory, folder: folder).restore() && memory.values == before && !tiling.isPaused, "\(memory.values)")
        tiling.pause(); memory.values[MacTiling.keys[1]] = .bool(true); tiling.restore()
        check("the user's later change stays", memory.values[MacTiling.keys[1]] == .bool(true) && memory.values[MacTiling.keys[0]] == nil)
        memory.values = before; memory.refuses = true
        check("a refused change is reported", !tiling.pause() && memory.values == before)
        memory.refuses = false; tiling.restore(); tiling.pause()
        try? Data("broken".utf8).write(to: folder.appending(path: "mac-tiling.json"))
        check("a damaged note still ends the pause", tiling.restore() && tiling.snapsAtEdges && !tiling.isPaused)
        check("without a note nothing is touched", { memory.values = [MacTiling.keys[0]: .bool(false)]; tiling.restore(); return memory.values == [MacTiling.keys[0]: .bool(false)] }())
        check("Stage Manager is noticed", MacTiling(preferences: MemoryTilingPreferences(["GloballyEnabled": .integer(1), "AutoHide": .integer(0)]), folder: folder).showsStage && !tiling.showsStage)
    }

    // MARK: Made-up windows

    private static func desk(_ s: WindowsSettings, _ displays: [DeskDisplay] = [main], reserved: [String: WindowInsets] = [:]) -> (PaperDesk, WindowArranger) {
        let desk = PaperDesk(), arranger = WindowArranger(desk: desk)
        arranger.update(.init(settings: s, displays: displays, reserved: reserved))
        return (desk, arranger)
    }
    final class Heard: @unchecked Sendable { private let lock = NSLock(); private var all: [WindowReport] = []; func add(_ r: WindowReport) { lock.withLock { all.append(r) } }; var last: WindowReport? { lock.withLock { all.last } } }

    private static func arranging() {
        let start = rect(200, 200, 500, 400)
        var (desk, arranger) = desk(quick())
        let heard = Heard()
        arranger.perform(.place(.center)) { heard.add($0) }; arranger.wait()
        check("without a window it says so", heard.last == .noWindow)
        let w = desk.add(start)
        arranger.perform(.place(.leftHalf)) { heard.add($0) }; arranger.wait()
        same("a window goes to its place", desk.frame(of: w), rect(0, 30, 800, 900)); check("and reports", heard.last == .done)
        arranger.perform(.place(.leftHalf)); arranger.wait()
        same("again: two thirds", desk.frame(of: w), rect(0, 30, 1067, 900))
        arranger.perform(.place(.restore)); arranger.wait()
        same("and back", desk.frame(of: w), start)
        arranger.perform(.place(.rightHalf)); arranger.wait(); desk.change(w) { $0.frame = rect(10, 60, 300, 300) }
        arranger.perform(.place(.topHalf)); arranger.wait(); arranger.perform(.place(.restore)); arranger.wait()
        same("a window changed by hand meanwhile keeps that size on record", desk.frame(of: w), rect(10, 60, 300, 300))
        desk.change(w) { $0.isFullScreen = true }
        arranger.perform(.place(.leftHalf)) { heard.add($0) }; arranger.wait()
        check("a full-screen window is left alone", heard.last == .fullScreen && desk.frame(of: w) == rect(10, 60, 300, 300))
        desk.change(w) { $0.isFullScreen = false }; desk.allowed = false
        arranger.perform(.place(.leftHalf)) { heard.add($0) }; arranger.wait()
        check("without the permission nothing happens", heard.last == .notAllowed)

        desk.allowed = true; desk.change(w) { $0.pid = getpid() }
        let writes = desk.writes, was = desk.frame(of: w)
        arranger.perform(.place(.leftHalf)) { heard.add($0) }; arranger.wait()
        check("Makista's own window stays put, and that is said", heard.last == .ownWindow && desk.writes == writes && desk.frame(of: w) == was && WindowReport.ownWindow.text != nil)

        (desk, arranger) = self.desk(quick { $0.exceptions = [WindowException(bundleID: "test.no", name: "No")] })
        let no = desk.add(start, "test.no")
        arranger.perform(.place(.leftHalf)) { heard.add($0) }; arranger.wait()
        check("an exception is left alone", heard.last == .ignoredApp && desk.frame(of: no) == start)
        let big = desk.add(start, least: CGSize(width: 1000, height: 100))
        arranger.perform(.place(.rightHalf)); arranger.wait()
        same("a window with a least size keeps to the edge", desk.frame(of: big), rect(600, 30, 1000, 900))
        arranger.perform(.place(.rightHalf)); arranger.wait()
        same("and its repeat is still noticed", desk.frame(of: big), rect(533, 30, 1067, 900))
        let lines = desk.add(start, step: 17)
        arranger.perform(.place(.bottomRight)); arranger.wait()
        let f = desk.frame(of: lines) ?? .zero
        check("a window that grows in lines sits in the corner", f.maxX >= 1599 && f.maxY == 930, "\(f)")

        // Gliding.
        (desk, arranger) = self.desk({ var s = quick(); s.motion.glides = true; s.motion.duration = 0.2; return s }())
        let g = desk.add(start)
        arranger.perform(.place(.leftHalf)); arranger.wait()
        same("a glide ends exactly", desk.frame(of: g), rect(0, 30, 800, 900))
        check("in many steps", desk.writes > 12, "\(desk.writes)"); check("and leaves the app's mode as it was", desk.isQuiet)
        let before = desk.writes
        arranger.perform(.place(.rightHalf)); Thread.sleep(forTimeInterval: 0.05)
        arranger.perform(.place(.topHalf)); arranger.wait()
        same("a newer order wins over one under way", desk.frame(of: g), rect(0, 30, 1600, 450))
        arranger.perform(.place(.restore)); arranger.wait()
        same("and the first size is still known", desk.frame(of: g), start)
        check("no order writes without end", desk.writes - before < 200 && desk.isQuiet)
        // Twice in quick succession counts as a repeat, although the window has not arrived.
        arranger.perform(.place(.leftHalf)); Thread.sleep(forTimeInterval: 0.03); arranger.perform(.place(.leftHalf)); arranger.wait()
        same("two quick presses give the second size", desk.frame(of: g), rect(0, 30, 1067, 900))
        desk.delay = 0.07
        let slow = desk.writes, began = Date.now
        arranger.perform(.place(.rightHalf)); arranger.wait()
        same("a slow app arrives too", desk.frame(of: g), rect(800, 30, 800, 900))
        check("in few steps and little time", desk.writes - slow < 12 && Date.now.timeIntervalSince(began) < 1.2, "\(desk.writes - slow) in \(Date.now.timeIntervalSince(began))")

        (desk, arranger) = self.desk(quick { $0.pointerFollows = true }, [main, side])
        desk.add(start)
        arranger.perform(.place(.leftHalf)); arranger.wait(); check("the pointer stays on the same display", desk.pointer == nil)
        arranger.perform(.place(.nextDisplay)); arranger.wait(); check("and follows to another", desk.pointer.map(side.frame.contains) == true)
    }

    private static func companion() {
        var s = quick { $0.companion = WindowCompanion(isOn: true, bundleID: "test.todo", name: "Todo", side: .right, width: 400) }
        let (desk, arranger) = desk(s, [main, side])
        let heard = Heard()
        let other = desk.add(rect(100, 100, 600, 500)), half = desk.add(rect(0, 100, 300, 300)), wide = desk.add(rect(900, 100, 700, 500)), far = desk.add(rect(1700, 100, 900, 500))
        desk.bringFront(half); arranger.perform(.place(.rightHalf)); arranger.wait()
        same("without its app the strip is not kept free", desk.frame(of: half), rect(800, 30, 800, 900))
        arranger.fitCompanion { heard.add($0) }; arranger.wait(); check("and that is said", heard.last == .companionClosed)
        let todo = desk.add(rect(300, 300, 500, 500), "test.todo")
        arranger.fitCompanion { heard.add($0) }; arranger.wait()
        same("the companion has its strip", desk.frame(of: todo), rect(1200, 30, 400, 900))
        same("a placed window shares the rest", desk.frame(of: half), rect(600, 30, 600, 900))
        same("a free window makes way", desk.frame(of: wide), rect(500, 100, 700, 500))
        check("others stay where they are", desk.frame(of: other) == rect(100, 100, 600, 500) && desk.frame(of: far) == rect(1700, 100, 900, 500))
        desk.bringFront(other); arranger.perform(.place(.maximize)); arranger.wait()
        same("filling the screen leaves the strip", desk.frame(of: other), rect(0, 30, 1200, 900))
        s.companion.isOn = false
        arranger.update(.init(settings: s, displays: [main, side])); arranger.releaseCompanion("test.todo"); arranger.wait()
        same("switched off, the companion gets its size back", desk.frame(of: todo), rect(300, 300, 500, 500))
        same("and the others the whole screen", desk.frame(of: other), rect(0, 30, 1600, 900)); same("halves too", desk.frame(of: half), rect(800, 30, 800, 900))
        s.companion.isOn = true; s.gaps.between = 10
        let both = WindowPlanner.areas([main], reserved: [:], gaps: s.gaps, companion: s.companion, on: "A")
        check("a gap lies between strip and windows", both.strip.map { $0.minX - both.areas[0].frame(rect(0, 0, 1, 1)).maxX } == 10)
    }

    private static func layouts() {
        let (desk, arranger) = desk(quick(), [main, side])
        let a = desk.add(rect(0, 30, 800, 900), "test.a", title: "One"), a2 = desk.add(rect(800, 30, 800, 450), "test.a", title: "Two"), b = desk.add(rect(1600, 30, 600, 770), "test.b", title: "B")
        final class Box: @unchecked Sendable { var seats: [WindowSeat] = [] }
        let box = Box()
        arranger.capture(display: nil) { if case .success(let s) = $0 { box.seats = s } }; arranger.wait()
        check("every window has a seat", box.seats.count == 3 && Set(box.seats.map(\.display)) == ["A", "B"])
        var layout = WindowLayout(name: "L", seats: box.seats)
        let was = [a, a2, b].map { desk.frame(of: $0) }
        for (w, f) in [(a, rect(500, 500, 200, 200)), (a2, rect(10, 40, 100, 100)), (b, rect(5, 50, 90, 90))] { desk.change(w) { $0.frame = f } }
        desk.bringFront(a)
        let heard = Heard()
        arranger.apply(layout) { heard.add($0) }; arranger.wait()
        check("all windows are back, matched by title", [a, a2, b].map { desk.frame(of: $0) } == was, "\([a, a2, b].map { desk.frame(of: $0) })"); check("and counted", heard.last == .layout(placed: 3, closed: [], unseen: []))
        desk.bringFront(a); arranger.perform(.place(.restore)); arranger.wait()
        same("one of them can go back to before the layout", desk.frame(of: a), rect(500, 500, 200, 200))
        layout.seats += [WindowSeat(bundleID: "test.gone", app: "Gone"), WindowSeat(bundleID: "test.hidden", app: "Hidden"), WindowSeat(bundleID: "test.hidden", app: "Hidden")]
        desk.windowless = ["test.hidden"]
        arranger.update(.init(settings: quick(), displays: [side]))
        arranger.apply(layout) { heard.add($0) }; arranger.wait()
        check("an app that isn't open is named, not opened, and one without a window is told apart", heard.last == .layout(placed: 3, closed: ["Gone"], unseen: ["Hidden"]))
        same("on another display the shares hold", desk.frame(of: a), rect(1600, 30, 600, 770))
        // Exceptions.
        let spared = quick { $0.exceptions = [WindowException(bundleID: "test.a", name: "A")] }, stays = [a, a2].map { desk.frame(of: $0) }
        arranger.update(.init(settings: spared, displays: [main, side])); layout.seats.append(WindowSeat(bundleID: "test.a", app: "A3"))
        desk.change(b) { $0.frame = rect(5, 50, 90, 90) }
        arranger.apply(layout) { heard.add($0) }; arranger.wait()
        check("a layout leaves the windows of excepted apps alone and doesn't miss them", [a, a2].map { desk.frame(of: $0) } == stays && desk.frame(of: b) == was[2] && heard.last == .layout(placed: 1, closed: ["Gone"], unseen: ["Hidden"]), "\(String(describing: heard.last))")
        arranger.capture(display: nil) { if case .success(let s) = $0 { box.seats = s } }; arranger.wait()
        check("nor are they saved", box.seats.map(\.bundleID) == ["test.b"])
        arranger.apply(WindowLayout(seats: [WindowSeat(bundleID: "test.a", app: "A")])) { heard.add($0) }; arranger.wait()
        check("a layout of exceptions only says so", heard.last == .ignoredApp)
        let match = WindowPlanner.match([WindowSeat(bundleID: "x", title: "2"), WindowSeat(bundleID: "x", title: "1"), WindowSeat(bundleID: "x", title: "9")], [("x", "1"), ("y", "2"), ("x", "2")], byTitle: true)
        check("titles first, one window per seat", match == [0: 2, 1: 0], "\(match)")
        check("by order without titles", WindowPlanner.match([WindowSeat(bundleID: "x", title: "2"), WindowSeat(bundleID: "x", title: "1")], [("x", "1"), ("x", "2")], byTitle: false) == [0: 0, 1: 1])
    }

    private static func dragging() {
        let start = rect(200, 200, 500, 400)
        final class Shown: @unchecked Sendable { private let lock = NSLock(); private var all: [WindowDragShow] = []; func add(_ s: WindowDragShow) { lock.withLock { all.append(s) } }; var list: [WindowDragShow] { lock.withLock { all } } }
        func make(_ s: WindowsSettings, _ displays: [DeskDisplay] = [main]) -> (PaperDesk, WindowArranger, WindowDragger, Shown) {
            let (d, a) = desk(s, displays), g = WindowDragger(desk: d, arranger: a), shown = Shown()
            g.pause = 0; g.update(s, displays); g.show = { shown.add($0) }
            return (d, a, g, shown)
        }
        /// Drags the way the Mac does: the app moves its window, then the pointer's place is told.
        func drag(_ d: PaperDesk, _ g: WindowDragger, _ w: DeskWindow?, from a: CGPoint, to b: CGPoint, flags: UInt64 = 0, up: Bool = true) {
            g.hear(.down(a)); g.wait()
            for i in 1...12 {
                let p = CGPoint(x: a.x + (b.x - a.x) * Double(i) / 12, y: a.y + (b.y - a.y) * Double(i) / 12)
                if let w { d.change(w) { $0.frame.origin.x += (b.x - a.x) / 12; $0.frame.origin.y += (b.y - a.y) / 12 } }
                g.hear(.dragged(p, flags)); g.wait()
            }
            if up { g.hear(.up(b, flags)); g.wait(); Thread.sleep(forTimeInterval: 0.03); g.wait() }
        }
        let bar = CGPoint(x: 300, y: 210)
        var (d, a, g, shown) = make(quick())
        let w = d.add(start)
        drag(d, g, w, from: bar, to: CGPoint(x: 2, y: 500)); a.wait()
        same("let go at the left edge", d.frame(of: w), rect(0, 30, 800, 900))
        check("the preview showed it and left", shown.list.contains(.place(rect(0, 30, 800, 900), .place(.leftHalf), display: "A")) && shown.list.last == .nothing)
        drag(d, g, w, from: CGPoint(x: 400, y: 40), to: CGPoint(x: 700, y: 400)); a.wait()
        check("dragged off, it has its size back under the pointer", d.frame(of: w)?.size == start.size && d.frame(of: w)?.contains(CGPoint(x: 700, y: 401)) == true, "\(d.frame(of: w) ?? .zero)")
        a.perform(.place(.maximize)); a.wait(); a.perform(.place(.restore)); a.wait()
        check("and that is its size from then on", d.frame(of: w)?.size == start.size)
        drag(d, g, w, from: CGPoint(x: d.frame(of: w)!.minX + 50, y: d.frame(of: w)!.minY + 5), to: CGPoint(x: 800, y: 1)); a.wait()
        same("let go at the top", d.frame(of: w), main.visible)
        a.perform(.place(.restore)); a.wait(); check("a snapped window remembers its size from before the drag", d.frame(of: w)?.size == start.size)

        (d, a, g, shown) = make(quick())
        let still = d.add(start)
        drag(d, g, nil, from: bar, to: CGPoint(x: 2, y: 500)); a.wait()
        check("a drag inside a window that stays put does nothing", d.frame(of: still) == start && shown.list.isEmpty)
        g.hear(.down(CGPoint(x: 699, y: 400))); g.wait()
        for i in 1...12 { d.change(still) { $0.frame.size.width += 10 }; g.hear(.dragged(CGPoint(x: 690 + Double(i) * 5, y: 400), 0)); g.wait() }
        g.hear(.up(CGPoint(x: 1599, y: 400), 0)); g.wait(); a.wait()
        check("neither does pulling a side", shown.list.isEmpty && d.frame(of: still)?.minX == 200)
        d.change(still) { $0.frame = start }
        drag(d, g, still, from: bar, to: CGPoint(x: 2, y: 500), flags: KeyCombo.command); a.wait()
        check("the skip key keeps a window free", d.frame(of: still)?.size == start.size && shown.list.isEmpty)
        d.change(still) { $0.frame = start }
        drag(d, g, still, from: bar, to: CGPoint(x: 2, y: 500), up: false); g.hear(.keys(KeyCombo.command)); g.wait()
        check("pressed on the way, it takes the preview away", shown.list.last == .nothing); g.hear(.lost); g.wait()

        let zones = [WindowZone(name: "Big", x: 0, y: 0, width: 1, height: 1), WindowZone(name: "Small", x: 0.5, y: 0, width: 0.25, height: 1), WindowZone(name: "Elsewhere", displays: ["B"])]
        (d, a, g, shown) = make(quick { $0.zones = zones })
        let z = d.add(start)
        drag(d, g, z, from: bar, to: CGPoint(x: 900, y: 500), flags: KeyCombo.shift); a.wait()
        same("into the smaller of two zones", d.frame(of: z), rect(800, 30, 400, 900))
        check("only this display's zones are shown", shown.list.contains { if case .zones(let all, let chosen, _) = $0 { all.count == 2 && chosen == zones[1].id } else { false } })
        (d, a, g, shown) = make(quick { $0.edges.neededKey = .option })
        let need = d.add(start)
        drag(d, g, need, from: bar, to: CGPoint(x: 2, y: 500)); a.wait(); check("with a key asked for, a plain drag stays plain", d.frame(of: need)?.size == start.size)
        d.change(need) { $0.frame = start }; drag(d, g, need, from: bar, to: CGPoint(x: 2, y: 500), flags: KeyCombo.option); a.wait()
        same("and one with the key snaps", d.frame(of: need), rect(0, 30, 800, 900))
        (d, a, g, shown) = make(quick { $0.exceptions = [WindowException(bundleID: "test.no", name: "No", shortcuts: false, dragging: true)] })
        let no = d.add(start, "test.no")
        drag(d, g, no, from: bar, to: CGPoint(x: 2, y: 500)); a.wait(); check("an exception to dragging is left alone", d.frame(of: no)?.size == start.size && shown.list.isEmpty)
        a.perform(.place(.leftHalf)); a.wait(); same("while its shortcuts still work", d.frame(of: no), rect(0, 30, 800, 900))
        (d, a, g, shown) = make(quick(), [main, tall])
        let up = d.add(start)
        drag(d, g, up, from: bar, to: CGPoint(x: -400, y: 1)); a.wait(); same("upright screens have edges of their own", d.frame(of: up), rect(-900, 30, 900, 785))

        // Orders whose answer depends on the window.
        for (order, own) in [(WindowPlace.maximizeHeight, rect(550, 30, 500, 900)), (.larger, .null), (.moveDown, .null), (.center, .null)] {
            (d, a, g, shown) = make(quick { $0.edges.landscape["bottom"] = .place(order) })
            let tallest = d.add(start)
            drag(d, g, tallest, from: bar, to: CGPoint(x: 650, y: 999)); a.wait()
            let seen = shown.list.compactMap { if case .place(let f, _, _) = $0 { f } else { nil } }.last
            check("\(order) lands where the preview said", seen != nil && seen == d.frame(of: tallest), "\(seen ?? .zero) and \(d.frame(of: tallest) ?? .zero)")
            if !own.isNull { same("which is where it was let go", d.frame(of: tallest), own) }
        }
        for keeps in [true, false] {
            (d, a, g, shown) = make(quick { $0.edges.landscape["bottom"] = .place(.restore); $0.restoresOnDragAway = keeps })
            let earlier = d.add(start)
            a.perform(.place(.leftHalf)); a.wait()
            drag(d, g, earlier, from: CGPoint(x: 400, y: 40), to: CGPoint(x: 800, y: 999)); a.wait()
            same("an edge for the earlier size gives it back, size back on the way \(keeps)", d.frame(of: earlier), start)
            check("and shows it", shown.list.contains(.place(start, .place(.restore), display: "A")), "\(shown.list)")
        }
        for keeps in [true, false] {
            (d, a, g, shown) = make(quick { $0.edges.landscape["bottom"] = .place(.rightHalf); $0.restoresOnDragAway = keeps })
            let placed = d.add(start)
            a.perform(.place(.leftHalf)); a.wait()
            drag(d, g, placed, from: CGPoint(x: 400, y: 40), to: CGPoint(x: 800, y: 999)); a.wait()
            same("dragged from one place to another, size back on the way \(keeps)", d.frame(of: placed), rect(800, 30, 800, 900))
            a.perform(.place(.restore)); a.wait()
            same("it still finds back to where it was before the first, \(keeps)", d.frame(of: placed), start)
        }
        // Orders that lead away from the display whose edge they belong to.
        for (order, from, to) in [(WindowPlace.restore, rect(1800, 200, 500, 400), CGPoint(x: 800, y: 999)), (.nextDisplay, start, CGPoint(x: 800, y: 999))] {
            (d, a, g, shown) = make(quick { $0.edges.landscape["bottom"] = .place(order) }, [main, side])
            let far = d.add(from)
            drag(d, g, far, from: CGPoint(x: from.minX + 100, y: from.minY + 10), to: to); a.wait()
            let seen = shown.list.compactMap { if case .place(let f, _, let id) = $0 { (f, id) } else { nil } }.last
            check("\(order) is shown on the display it leads to", seen.map { $0.1 == "B" && side.frame.contains($0.0) && $0.0 == d.frame(of: far) } == true, "\(seen.map { "\($0)" } ?? "nil") and \(d.frame(of: far) ?? .zero)")
        }

        // Held anywhere.
        final class Ruled: @unchecked Sendable { var all: [Int: Bool] = [:] }
        let ruled = Ruled()
        (d, a, g, shown) = make(quick { $0.grab.isOn = true; $0.exceptions = [WindowException(bundleID: "test.no", name: "No")] })
        g.rule = { ruled.all[$0] = $1 }
        let under = d.add(start), over = d.add(rect(1000, 500, 300, 300), "test.no")
        let mods = WindowGrab().modifiers
        g.hear(.grab(turn: 1, CGPoint(x: 400, y: 400), resizing: false)); g.wait()
        check("a free window is Makista's to hold", ruled.all[1] == true && d.raised.isEmpty)
        for i in 1...10 { g.hear(.grabMoved(CGPoint(x: 400 + Double(i) * 10, y: 400 + Double(i) * 5), mods)) }
        g.hear(.grabEnded(CGPoint(x: 500, y: 450), mods, moved: true)); g.wait(); a.wait()
        same("it follows the pointer", d.frame(of: under), rect(300, 250, 500, 400)); check("and comes to the front once", d.raised == [under.id])
        g.hear(.grab(turn: 2, CGPoint(x: 1100, y: 600), resizing: false)); g.wait(); check("an exception is not", ruled.all[2] == false && d.frame(of: over) == rect(1000, 500, 300, 300))
        g.hear(.grab(turn: 3, CGPoint(x: 320, y: 270), resizing: true)); g.hear(.grabMoved(CGPoint(x: 300, y: 240), mods)); g.hear(.grabEnded(CGPoint(x: 290, y: 230), mods, moved: true)); g.wait(); a.wait()
        same("resizing pulls the nearest corner", d.frame(of: under), rect(270, 210, 530, 440))
        for (n, corner, at, want) in [(20, "top left", CGPoint(x: 280, y: 220), rect(400, 350, 400, 300)), (21, "bottom left", CGPoint(x: 280, y: 640), rect(400, 210, 400, 300)), (22, "bottom right", CGPoint(x: 790, y: 640), rect(270, 210, 400, 300))] {
            d.change(under) { $0.frame = rect(270, 210, 530, 440); $0.least = CGSize(width: 400, height: 300) }
            let to = CGPoint(x: at.x + (corner.hasSuffix("left") ? 350 : -350), y: at.y + (corner.hasPrefix("top") ? 300 : -300))
            g.hear(.grab(turn: n, at, resizing: true)); g.wait(); g.hear(.grabMoved(to, mods)); g.wait(); a.wait()
            same("at its least size a window doesn't slide away, \(corner)", d.frame(of: under), want)
            g.hear(.grabEnded(to, mods, moved: true)); g.wait(); a.wait()
            same("nor when let go, \(corner)", d.frame(of: under), want)
        }
        d.change(under) { $0.frame = rect(270, 210, 530, 440); $0.least = CGSize(width: 50, height: 50); $0.step = 17 }
        g.hear(.grab(turn: 23, CGPoint(x: 280, y: 220), resizing: true)); g.wait(); g.hear(.grabMoved(CGPoint(x: 301, y: 243), mods)); g.wait(); a.wait()
        check("one that grows in lines keeps its far corner", d.frame(of: under).map { $0.maxX == 800 && $0.maxY == 650 && $0.width.truncatingRemainder(dividingBy: 17) == 0 } == true, "\(d.frame(of: under) ?? .zero)")
        g.hear(.lost); g.wait(); d.change(under) { $0.frame = rect(270, 210, 530, 440); $0.step = 1 }
        g.hear(.grab(turn: 4, CGPoint(x: 400, y: 400), resizing: false)); g.hear(.grabMoved(CGPoint(x: 900, y: 400), mods)); g.hear(.grabEnded(CGPoint(x: 1599, y: 400), mods, moved: true)); g.wait(); Thread.sleep(forTimeInterval: 0.03); g.wait(); a.wait()
        same("a held window snaps too", d.frame(of: under), rect(800, 30, 800, 900))
        g.hear(.grab(turn: 5, CGPoint(x: 900, y: 400), resizing: false)); g.hear(.grabMoved(CGPoint(x: 700, y: 500), mods)); g.wait(); a.wait()
        check("held and pulled off, it has its size back", d.frame(of: under)?.size == CGSize(width: 530, height: 440), "\(d.frame(of: under) ?? .zero)")
        g.hear(.lost); g.hear(.grabMoved(CGPoint(x: 100, y: 100), mods)); g.wait(); a.wait()
        check("after losing the pointer nothing moves any more", d.frame(of: under)?.contains(CGPoint(x: 700, y: 500)) == true)
        // The same edge for the earlier size as above, now with windows held anywhere.
        let before = rect(700, 300, 600, 400)
        for (order, keeps) in [(WindowPlace.restore, true), (.restore, false), (.rightHalf, true), (.rightHalf, false)] {
            let (d, a, g, shown) = make(quick { $0.grab.isOn = true; $0.edges.landscape["bottom"] = .place(order); $0.restoresOnDragAway = keeps })
            let w = d.add(before)
            a.perform(.place(.leftHalf)); a.wait()
            g.hear(.grab(turn: 1, CGPoint(x: 400, y: 400), resizing: false)); g.wait()
            for y in [500.0, 700, 999] { g.hear(.grabMoved(CGPoint(x: 800, y: y), mods)); g.wait(); a.wait() }
            g.hear(.keys(mods)); g.wait()
            let seen = shown.list.last
            g.hear(.grabEnded(CGPoint(x: 800, y: 999), mods, moved: true)); g.wait(); Thread.sleep(forTimeInterval: 0.03); g.wait(); a.wait()
            if order == .restore { check("held, the earlier size is shown where it was, size back on the way \(keeps)", seen == .place(before, .place(.restore), display: "A"), "\(seen.map { "\($0)" } ?? "nil")") }
            else { a.perform(.place(.restore)); a.wait() }
            same("held and let go at \(order), a window finds back to where it was, \(keeps)", d.frame(of: w), before)
        }
        do {
            // Centered and then moved by hand, a window has its own size. Where it was held is its newest place.
            let (d, a, g, _) = make(quick { $0.grab.isOn = true })
            let w = d.add(start), newer = rect(900, 400, 500, 400)
            a.perform(.place(.center)); a.wait(); d.change(w) { $0.frame = newer }
            g.hear(.grab(turn: 1, CGPoint(x: 1000, y: 500), resizing: false)); g.hear(.grabMoved(CGPoint(x: 500, y: 500), mods)); g.hear(.grabEnded(CGPoint(x: 1, y: 500), mods, moved: true)); g.wait(); Thread.sleep(forTimeInterval: 0.03); g.wait(); a.wait()
            same("one that was only moved snaps", d.frame(of: w), rect(0, 30, 800, 900))
            a.perform(.place(.restore)); a.wait()
            same("and goes back to where it was held", d.frame(of: w), newer)
        }
        let quietDesk = d
        let clock = Date.now; quietDesk.delay = 0.01
        g.hear(.grab(turn: 6, CGPoint(x: 700, y: 500), resizing: false)); for i in 0..<2000 { g.hear(.grabMoved(CGPoint(x: 700 + Double(i % 50), y: 500), mods)) }
        g.hear(.grabEnded(CGPoint(x: 720, y: 520), mods, moved: true)); g.wait(); a.wait()
        check("a flood of movement leaves no queue behind", Date.now.timeIntervalSince(clock) < 1, "\(Date.now.timeIntervalSince(clock)) s")
    }

    /// The controller itself, with paper windows on the Mac's real displays, which it only measures.
    private static func controller() async {
        let desk = PaperDesk(), memory = MemoryTilingPreferences(), c = WindowsController(desk: desk, tiling: memory, isTest: true)
        var kept: WindowsSettings?
        c.save = { kept = $0 }
        c.settings.surroundings.pausesMacTiling = true
        c.start()
        check("switched off, it leaves the Mac alone", memory.values.isEmpty && c.macSnaps)
        c.settings = quick { $0.surroundings.pausesMacTiling = true; $0.companion.bundleID = "test.todo" }
        check("switched on, the Mac's snapping pauses", memory.values.count == 3 && !c.macSnaps)
        guard let display = c.displays.first(where: \.isMain) else { print("SKIP no display"); return }
        let w = desk.add(CGRect(x: display.visible.minX + 60, y: display.visible.minY + 60, width: 400, height: 300))
        c.run(.command(.place(.maximize))); await pause(60); c.arranger.wait()
        same("a shortcut reaches the window", desk.frame(of: w), display.visible)
        c.run(.command(.place(.nextDisplay))); await pause(60); c.arranger.wait(); await pause(30)
        if c.displays.count == 1 { check("what can't be done is said", c.said == WindowReport.onlyOneDisplay.text, c.said ?? "nil") }
        c.openGrid(); c.arranger.wait(); await pause(80)
        check("the grid opens for the window in front", c.gridModel.app == "test.one")
        c.press(.move(9, 0)); c.press(.pick); await pause(60); c.arranger.wait()
        let half = desk.frame(of: w) ?? .zero
        check("and places it", abs(half.minX - display.visible.midX) <= 1 && abs(half.maxX - display.visible.maxX) <= 1, "\(half)")
        c.capture(display: nil) { _ in }; await pause(60)
        check("a layout is saved", kept?.layouts.count == 1 && c.settings.layouts.first?.seats.count == 1)
        // One display's layout saved again, with another window meanwhile.
        c.capture(display: display.id) { _ in }; await pause(60)
        guard let one = c.settings.layouts.last else { check("a layout for one display", false); return }
        check("a layout for one display says which", one.display == display.id && c.settings.layouts.first?.display == nil && kept?.layouts.last?.display == display.id)
        desk.change(w) { $0.title = "Later" }
        c.capture(display: one.display, into: one.id) { _ in }; await pause(60)
        check("saving again keeps to its display", c.settings.layouts.last?.seats.map(\.title) == ["Later"] && c.settings.layouts.last?.display == display.id && c.settings.layouts.count == 2)
        c.edit { c.putBack(into: &$0) }
        check("and the windows from before can be put back", c.settings.layouts.last == one && c.removed == nil)
        c.capture(display: "not connected", into: one.id) { _ in }; await pause(60)
        check("without its display nothing is replaced", c.settings.layouts.last == one && c.removed == nil)
        c.edit { $0.layouts.removeLast() }
        // A file that replaces everything.
        let mine = c.settings
        c.edit { c.replace(&$0, with: WindowsSettings().withSwitches(of: $0)) }
        check("a file replaces the settings but not the switches", c.settings.layouts.isEmpty && c.settings.enabled && c.settings.surroundings.pausesMacTiling)
        c.edit { c.putBack(into: &$0) }
        // What goes from the file's settings leaves one's own alone.
        let extra = WindowZone(name: "Extra"); c.edit { $0.zones = [extra] }
        c.edit { c.remove(zone: extra.id, from: &$0) }; let files = c.settings
        c.edit { c.putBackReplaced(into: &$0) }
        check("and all of them can be put back, even after a removal", c.settings == mine && c.removed == nil && c.replaced.isEmpty && c.undone == [files])
        c.edit { c.putBackUndone(into: &$0) }
        check("which can be taken back as well", c.settings == files && c.replaced == [mine] && c.undone.isEmpty)
        c.edit { c.putBackReplaced(into: &$0) }
        c.capture(display: display.id, into: mine.layouts[0].id) { _ in }; await pause(60)
        check("saving a layout again doesn't cost them either", c.undone == [files] && c.removed != nil)
        c.edit { c.putBack(into: &$0) }
        var s = mine
        // The wrong file, twice, then the right one. A switch in between is no change to what the file brought.
        func bring(_ name: String) { var new = WindowsSettings(); new.zones = [WindowZone(name: name)]; c.replace(&s, with: new.withSwitches(of: s)) }
        bring("Wrong"); s.grab.isOn.toggle(); bring("Wrong"); bring("Right"); s.grab.isOn.toggle()
        let right = s
        c.putBackReplaced(into: &s)
        check("after several files one step leads back to one's own settings", s == mine && c.replaced.isEmpty && c.undone == [right])
        // Changes to a file's settings are the user's own too.
        bring("Wrong"); s.zones.append(extra); let changed = s
        bring("Right"); let last = s
        c.putBackReplaced(into: &s); let once = s
        c.putBackReplaced(into: &s)
        check("with changes in between, those come back first and one's own settings after them", once == changed && s == mine && c.undone == [last, changed])
        c.putBackUndone(into: &s); c.putBackUndone(into: &s)
        check("and the way forward is open as well", s == last && c.replaced == [mine, changed] && c.undone.isEmpty)
        s = mine; let id = s.layouts[0].id; c.remove(layout: id, from: &s); c.putBack(into: &s)
        check("and its removal can be taken back", s.layouts.map(\.id) == [id])
        let zone = WindowZone(name: "Z"); s.zones = [zone]; s.edges.landscape["top"] = .zone(zone.id); let full = s
        c.remove(zone: zone.id, from: &s); check("a zone too, with its edge", s.zones.isEmpty && { c.putBack(into: &s); return s == full }())
        c.toggleCompanion(); check("the companion is switched, and its absence said", kept?.companion.isOn == true && c.said == WindowReport.companionClosed.text)
        check("a clash of shortcuts is named", c.problem(KeyCombo(123, KeyCombo.control | KeyCombo.option), for: .command(.place(.center)), in: c.settings)?.contains("Left Half") == true)
        check("the usual shortcuts have none", c.settings.allShortcuts.allSatisfy { c.problem($0.0, for: $0.1, in: c.settings) == nil }, c.settings.allShortcuts.compactMap { c.problem($0.0, for: $0.1, in: c.settings) }.joined(separator: " "))
        check("a plain letter is refused", c.problem(KeyCombo(0, 0), for: .command(.grid), in: c.settings) != nil)
        let menu = c.menuItem()?.submenu
        check("the menu lists everything", menu.map { m in m.items.compactMap(\.submenu).reduce(0) { $0 + $1.items.count } } == 42 && menu?.items.contains { $0.title == "Layout" } == true)
        c.settings.edges.isOn = false
        check("with the edges off, the Mac's snapping is back", memory.values.isEmpty)
        c.settings.edges.isOn = true; c.stop()
        check("and after quitting too", memory.values.isEmpty && !c.tiling.isPaused)
        c.closeGrid()
    }

    /// Whom the desk asks about a point. Made-up lists; no real window is looked at.
    private static func ownWindows() {
        let p = CGPoint(x: 500, y: 500), here = rect(400, 400, 300, 300), away = rect(0, 0, 100, 100)
        // Numbered from front to back, from 1.
        func owner(_ list: [(pid: Int, layer: Int, r: CGRect)], taker: Int = 0) -> MacWindowDesk.Owner {
            MacWindowDesk.owner(at: p, list.enumerated().map { [kCGWindowNumber as String: $0 + 1, kCGWindowOwnerPID as String: $1.pid, kCGWindowLayer as String: $1.layer, kCGWindowBounds as String: $1.r.dictionaryRepresentation] }, me: 7, taker: { taker })
        }
        check("away from Makista's windows everyone is asked", owner([(7, 0, away), (8, 0, here)], taker: 2) == .anyone && owner([]) == .anyone)
        check("Makista's own window never is", owner([(8, 0, away), (7, 0, here), (8, 0, here)], taker: 2) == .mine)
        check("nor a panel of its own that takes the click, with another app beneath", owner([(7, 25, here), (8, 0, here)], taker: 1) == .mine)
        check("where a panel lets the click through, the app that gets it is asked", owner([(7, 25, here), (8, 0, here)], taker: 2) == .app(8) && owner([(7, 25, here), (9, 3, here), (8, 0, here)], taker: 2) == .app(9))
        check("with Makista's window beneath another app's, only that app is asked", owner([(8, 0, here), (7, 0, here)], taker: 1) == .app(8))
        check("and beside its rounded corner no one is", owner([(8, 0, here), (7, 0, here)], taker: 2) == .mine)
        check("a click that no listed window gets is left alone", owner([(7, 25, here)], taker: 99) == .mine)
        check("odd lists do no harm", MacWindowDesk.owner(at: p, [[:], [kCGWindowBounds as String: "x"], [kCGWindowOwnerPID as String: 7]], me: 7, taker: { 0 }) == .anyone)
    }

    private static func recording() {
        for name in [NSApplication.didResignActiveNotification, NSWindow.didResignKeyNotification, NSWindow.willCloseNotification] {
            let recording = WindowKeyRecording()
            recording.start { _ in }
            let rested = recording.isOn && WindowHotKeys.shared.isPaused
            // To this app's own listeners only.
            NotificationCenter.default.post(name: name, object: nil)
            check("a recording ends, and the shortcuts are back, on \(name.rawValue)", rested && !recording.isOn && !WindowHotKeys.shared.isPaused)
        }
    }

    private static func messages() {
        let report = WindowReport.layout(placed: 3, closed: ["Notes", "Safari"], unseen: ["Final Cut Pro", "Visual Studio Code"])
        check("open apps aren't called closed", report.text == "3 in place. Not open: Notes, Safari. No window in view: Final Cut Pro, Visual Studio Code.", report.text ?? "nil")
        check("one window is one", WindowReport.layout(placed: 1, closed: [], unseen: []).text == "1 window in place")
        for language in [AppLanguage.english, .persian] {
            Store.shared.settings.language = language
            let short = WindowMessagePanel.host(WindowReport.noWindow.text ?? "", isGood: false).1, long = WindowMessagePanel.host(report.text ?? "", isGood: false).1
            for text in [WindowReport.ownWindow.text ?? "", report.text ?? ""] {
                // Laid out, never shown.
                let (host, size) = WindowMessagePanel.host(text, isGood: false), panel = WindowPreviewPanel.make(.statusBar)
                panel.contentView = host.view
                panel.setFrame(CGRect(origin: CGPoint(x: -9000, y: 0), size: size), display: false)
                panel.updateConstraintsIfNeeded(); panel.layoutIfNeeded()
                check("and its panel stays that large, \(language)", abs(panel.frame.width - size.width) < 1.5 && abs(panel.frame.height - size.height) < 1.5, "\(panel.frame.size), wanted \(size)")
                panel.close()
            }
            check("a message is as large as its words, \(language)", short.width < 330 && long.width <= 460 && long.width > short.width && long.height > short.height + 10, "\(short) \(long)")
        }
        Store.shared.settings.language = .english
    }

    /// A display that comes, told of three times, with other things going on in between.
    private static func displaysCome() async {
        final class Plugged { var list = [WindowsCheck.main] }
        let plugged = Plugged(), desk = PaperDesk()
        let c = WindowsController(desk: desk, tiling: MemoryTilingPreferences(), isTest: true, measure: { plugged.list })
        let w = desk.add(rect(100, 100, 300, 300), "test.a"), home = rect(1600, 30, 600, 770)
        c.settings = quick { $0.edges.isOn = false; $0.layouts = [WindowLayout(name: "Desk", seats: [WindowSeat(bundleID: "test.a", app: "A", width: 0.5, display: "B")], returnsWithDisplay: true)] }
        c.start()
        c.displaysChanged(); await pause(1700); c.arranger.wait()
        same("a display that was there all along brings nothing back", desk.frame(of: w), rect(100, 100, 300, 300))
        plugged.list = [main, side]
        c.run(.layout(UUID())) // reads the displays, as every shortcut does
        c.displaysChanged(); await pause(300); c.displaysChanged(); await pause(300); c.displaysChanged()
        check("it waits until the display has settled", desk.frame(of: w) == rect(100, 100, 300, 300))
        await pause(1800); c.arranger.wait()
        same("a layout comes back with its display, however often macOS tells of it", desk.frame(of: w), home)
        desk.change(w) { $0.frame = rect(100, 100, 300, 300) }
        c.displaysChanged(); await pause(1700); c.arranger.wait()
        same("once only", desk.frame(of: w), rect(100, 100, 300, 300))
        plugged.list = [main]; c.displaysChanged(); plugged.list = [main, side]; c.displaysChanged(); await pause(1700); c.arranger.wait()
        same("and again after it was away", desk.frame(of: w), home)
        c.stop()
    }

    // MARK: Pictures

    static func render(_ view: some View, _ w: CGFloat, _ h: CGFloat, dark: Bool = false, _ dir: URL, _ name: String, wait: Int = 500) async {
        let language = Store.shared.settings.language
        let window = NSWindow(contentRect: NSRect(x: -9000, y: 0, width: w, height: h), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: view.frame(width: w, height: h).background(Color(nsColor: .windowBackgroundColor)).environment(\.layoutDirection, language.direction).environment(\.locale, language.locale))
        host.sizingOptions = []
        window.contentView = host
        window.orderFrontRegardless()
        await pause(wait)
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appending(path: name + ".png"))
        } else { check("picture \(name)", false) }
        window.contentView = nil
        window.close()
    }

    private static func sample(_ persian: Bool) -> WindowsSettings {
        var s = WindowsSettings()
        s.enabled = false
        s.zones = [WindowZone(name: persian ? "نوشتن" : "Writing", x: 0.2, y: 0, width: 0.6, height: 1, shortcut: KeyCombo(18, KeyCombo.control | KeyCombo.option)), WindowZone(name: "", x: 0.8, y: 0, width: 0.2, height: 0.5, shortcut: KeyCombo(123, KeyCombo.control | KeyCombo.option))]
        s.edges.landscape["bottom"] = .zone(s.zones[0].id); s.edges.landscape["bottomLeft"] = WindowTarget.none
        s.grab.isOn = true; s.preview.tint = SharedColor(red: 0.2, green: 0.6, blue: 0.55)
        s.gaps.between = 24; s.gaps.margins = WindowInsets(top: 20, left: 40, bottom: 20, right: 20)
        s.layouts = [WindowLayout(name: persian ? "کار روزانه" : "Daily work", shortcut: KeyCombo(18, KeyCombo.control | KeyCombo.option | KeyCombo.command), seats: [
            WindowSeat(bundleID: "com.apple.Safari", app: "Safari", title: persian ? "صفحهٔ آزمایشی" : "A made-up page", width: 0.6, display: "A", displayName: "Main"),
            WindowSeat(bundleID: "com.apple.Notes", app: "Notes", x: 0.6, width: 0.4, height: 0.5, display: "A", displayName: "Main"),
            WindowSeat(bundleID: "test.gone", app: "Gone", title: "", display: "B", displayName: "Side")])]
        s.layouts.append(WindowLayout(name: persian ? "نمایشگر بیرونی" : "Monitor", seats: [WindowSeat(bundleID: "com.apple.Safari", app: "Safari", display: "B", displayName: "Studio Display")], display: "B"))
        s.companion.bundleID = "com.apple.reminders"; s.companion.name = "Reminders"
        s.exceptions = [WindowException(bundleID: "com.apple.Terminal", name: "Terminal", dragging: false)]
        return s
    }

    private static func pages(_ dir: URL) async {
        for language in [AppLanguage.english, .persian] {
            Store.shared.settings.language = language
            let persian = language == .persian, s = sample(persian)
            for tab in WindowsPage.Tab.allCases {
                let height: CGFloat = switch tab { case .places: 2900; case .dragging: 1900; case .sizes: 1500; case .layouts: 900; case .more: 1000 }
                await render(WindowsPage(settings: .constant(s), tab: tab), 780, height, dark: persian, dir, "page-\(tab)-\(language)", wait: 800)
            }
            var on = s; on.enabled = true
            await render(WindowsPage(settings: .constant(s), tab: .layouts, open: s.layouts[0].id), 780, 1100, dir, "page-layout-open-\(language)")
            await render(WindowsPage(settings: .constant(s), tab: .layouts, open: s.layouts[1].id), 780, 1100, dir, "page-layout-one-display-\(language)")
            await render(WindowsPage(settings: .constant(s), tab: .places, open: s.zones[0].id), 780, 3500, dir, "page-zone-open-\(language)", wait: 800)
            await render(WindowPermissionBanner().padding(.vertical, 20), 700, 170, dir, "permission-\(language)")
            await render(WindowsPage(settings: .constant(on), tab: .layouts), 670, 560, dir, "page-small-\(language)")
            await render(WindowsPage(settings: .constant(WindowsSettings()), tab: .layouts), 780, 700, dir, "page-empty-\(language)")
            await render(WindowZoneEditor(zone: .constant(s.zones[0]), others: [s.zones[1]]).padding(20), 600, 520, dir, "zone-\(language)")
            await render(WindowEdgeMap(settings: .constant(s), isPortrait: .constant(true)).padding(20), 600, 320, dir, "map-upright-\(language)")
            // What is offered after a file came in and replaced everything.
            // With a change in between and one step back, both ways are open.
            var new = s; let c = WindowsController.shared
            c.replace(&new, with: s); new.zones = []; c.replace(&new, with: s); c.putBackReplaced(into: &new)
            await render(WindowsPage(settings: .constant(s), tab: .more), 780, 1100, dir, "page-after-import-\(language)")
            print(WindowsFile.question(s, WindowsSettings()))
        }
    }

    private static func panels(_ dir: URL) async {
        for language in [AppLanguage.english, .persian] {
            Store.shared.settings.language = language
            let desktop = LinearGradient(colors: [.indigo, .teal], startPoint: .topLeading, endPoint: .bottomTrailing)
            for (name, display, columns, rows) in [("wide", main, 6, 4), ("upright", tall, 8, 12)] {
                let model = WindowGridModel()
                model.choice = WindowGridChoice(columns: columns, rows: rows); model.display = display; model.app = "Safari"; model.canSwitchDisplay = name == "upright"
                await render(ZStack { desktop; WindowGridView(model: model, pick: {}, nextDisplay: {}, close: {}) }, 480, 470, dark: name == "upright", dir, "grid-\(name)-\(language)")
            }
            let report = WindowReport.layout(placed: 3, closed: ["Notes", "Safari"], unseen: ["Final Cut Pro", "Visual Studio Code"])
            await render(ZStack { desktop; VStack { WindowMessageView(text: report.text ?? "", isGood: false).frame(maxWidth: 460); WindowMessageView(text: WindowReport.layout(placed: 3, closed: [], unseen: []).text ?? "", isGood: true); WindowMessageView(text: WindowReport.ownWindow.text ?? "", isGood: false) } }, 520, 260, dir, "message-\(language)")
            let preview = WindowPreviewModel()
            preview.boxes = [.init(id: "1", frame: CGRect(x: 0, y: 0, width: 400, height: 400), name: WindowPlace.leftHalf.title(), isChosen: true)]
            await render(ZStack { desktop; WindowPreviewView(model: preview) }, 800, 400, dir, "preview-place-\(language)")
            preview.boxes = [.init(id: "1", frame: CGRect(x: 0, y: 0, width: 260, height: 400), name: language == .persian ? "پیام‌ها" : "Messages", isChosen: false), .init(id: "2", frame: CGRect(x: 270, y: 0, width: 530, height: 400), name: language == .persian ? "نوشتن" : "Writing", isChosen: true)]
            await render(ZStack { desktop; WindowPreviewView(model: preview) }, 800, 400, dark: true, dir, "preview-zones-\(language)")
        }
    }
}
#endif
