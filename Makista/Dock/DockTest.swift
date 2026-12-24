#if DEBUG
import AppKit
import MakistaKit
import SwiftUI

/// Checks the Dock without touching the Mac: `Makista --docktest --snapshot <folder>`.
/// `--snapshot` keeps every file in a temporary folder and the Mac's Dock settings in memory.
@MainActor enum DockTest {
    static var failures = 0
    static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        let d = ok ? "" : detail()
        print((ok ? "PASS " : "FAIL ") + name + (d.isEmpty ? "" : " — " + d))
        if !ok { failures += 1 }
    }

    static func run(_ folder: String?) async {
        if let folder, ProcessInfo.processInfo.environment["DOCK_ONLY"] != nil { await DockPictures.all(URL(filePath: folder)); return }
        settings(); layout(); hiding(); editing(); profiles(); cards(); folders()
        await transferring()
        await guarding()
        await staging(folder.map { URL(filePath: $0) })
        if let folder { await DockPictures.all(URL(filePath: folder)) }
        print(failures == 0 ? "DOCK: ALL PASSED" : "DOCK: \(failures) FAILED")
    }

    // MARK: Settings

    private static func settings() {
        check("off by default, Mac's Dock untouched", !DockSettings().enabled && !DockSettings().hidesMacDock)
        var full = DockSettings()
        full.look.edge = .left; full.look.tint = SharedColor(red: 0.1, green: 0.2, blue: 0.3)
        full.behavior.chosenDisplays = ["A"]; full.behavior.toggleShortcut = KeyCombo(2, KeyCombo.command)
        full.items = [DockItem(kind: .app, bundleID: "a.b", path: "/x.app", name: "X"), .separator()]
        full.profiles[0].widgets = [PlacedWidget(kind: "clock", size: .wide, options: ["seconds": "true"])]
        full.addProfile(DockProfile(name: "Two", ownItems: [], frontApps: ["a.b"]))
        let data = (try? JSONEncoder().encode(full)) ?? Data()
        check("settings survive saving", (try? JSONDecoder().decode(DockSettings.self, from: data)) == full)
        func read(_ text: String) -> DockSettings? { try? JSONDecoder().decode(DockSettings.self, from: Data(text.utf8)) }
        check("an empty file gives the defaults", read("{}") == DockSettings())
        let odd = read(#"{"enabled":true,"look":{"edge":"ceiling","iconSize":900,"radius":"big","material":"solid"},"behavior":{"hiding":"never","recentCount":-4},"items":[{"kind":"spaceship"},{"kind":"app","path":"/a.app"},7],"profiles":[{"name":"P","widgets":[{"nope":1}]},3],"future":{"x":1}}"#)
        check("unknown and damaged values cost only themselves", odd?.enabled == true && odd?.look.edge == .bottom && odd?.look.iconSize == 128 && odd?.look.radius == 20 && odd?.look.material == .solid
              && odd?.behavior.hiding == .never && odd?.behavior.recentCount == 1 && odd?.items.count == 1 && odd?.profiles.count == 1 && odd?.profiles.first?.name == "P", "\(String(describing: odd))")
        check("ten saved profiles become nine", read("{\"profiles\":[" + (0..<10).map { "{\"name\":\"\($0)\"}" }.joined(separator: ",") + "]}")?.profiles.count == 9)

        let tiles: [[String: Any]] = [
            ["tile-type": "file-tile", "tile-data": ["bundle-identifier": "com.apple.finder", "file-label": "Finder", "file-data": ["_CFURLString": "file:///System/Library/CoreServices/Finder.app/", "_CFURLStringType": 15]]],
            ["tile-type": "spacer-tile"], ["tile-type": "directory-tile", "tile-data": ["file-label": "Apps", "file-data": ["_CFURLString": "file:///Applications/", "_CFURLStringType": 15]]],
            ["tile-type": "file-tile", "tile-data": ["file-data": ["_CFURLString": "file:///gone/Nothing.app/", "_CFURLStringType": 15]]], ["odd": 1]]
        let found = MacDockList.parse(tiles)
        check("the Mac's Dock list is read", found.map(\.kind) == [.app, .separator, .folder] && found.first?.bundleID == "com.apple.finder" && found.last?.folder.mayRead == false, "\(found)")
        var s = DockSettings(); s.importMacDock(found); let once = s.items.filter { $0.kind != .separator }.count; s.importMacDock(found)
        check("a second import adds no app twice", s.items.filter { $0.kind != .separator }.count == once && s.hasImported)

        let known: [(id: String, sizes: [WidgetSize])] = [("clock", [.small, .wide]), ("devServers", [.small]), ("git", [.small]), ("battery", [.small, .wide])]
        let kept = PlacedWidget(kind: "clock", options: ["seconds": "true"]), own = PlacedWidget(kind: "battery", options: ["x": "1"]), plain = PlacedWidget(kind: "battery")
        let made = DockPreset.all.first { $0.id == "workshop" }?.apply(to: [own, kept, plain], known: known) ?? []
        check("a set keeps what was set up", made.map(\.kind) == ["git", "devServers", "battery", "clock"] && made.contains(kept) && made.contains(own) && made.first?.size == .small, "\(made.map(\.kind))")
        check("five sets", DockPreset.all.count == 5 && Set(DockPreset.all.map(\.id)).count == 5)
        let ids = Set(DockWidgets.known.map { DockPreset.plain($0.id) }), lost = DockPreset.all.flatMap(\.widgets).filter { !$0.kinds.contains(where: ids.contains) }.map { $0.kinds.joined(separator: "/") }
        if !lost.isEmpty { print("NOTE  widgets the sets ask for that this copy lacks: \(Set(lost).sorted().joined(separator: ", "))") }
        let symbols = DockPreset.all.map(\.symbol) + DockProfilesForm.symbols + DockEdge.allCases.map(\.symbol) + DockFolderView.Layout.allCases.map(\.symbol) + DockWidgets.all.map { $0.symbol }
            + ["square.stack.3d.up", "eye", "eye.slash", "chevron.backward", "folder.badge.questionmark", "questionmark.folder", "lock", "trash.fill", "trash.slash", "dock.rectangle", "arrow.up.forward.app", "slider.horizontal.3",
               "minus.circle", "pin", "clock.arrow.circlepath", "xmark.octagon", "minus.rectangle", "macwindow", "plus.app", "folder.badge.plus", "square.split.2x1", "arrow.uturn.backward", "rectangle.stack", "power",
               "gearshape", "plus.square.on.square", "arrow.up.arrow.down", "questionmark.square.dashed", "questionmark.circle.fill", "hourglass", "checkmark.circle", "exclamationmark.triangle", "xmark.circle.fill", "xmark"]
        let missing = symbols.filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
        check("every symbol exists", missing.isEmpty, missing.joined(separator: ", "))
    }

    // MARK: Layout

    static func model(_ change: (inout DockSettings) -> Void = { _ in }) -> DockModel {
        let m = DockModel()
        m.settings.items = (0..<6).map { DockItem(kind: .app, bundleID: "t.\($0)", path: "/T\($0).app", name: "T\($0)") }
        m.settings.profiles[0].widgets = (0..<4).map { _ in PlacedWidget(kind: "clock") }
        m.settings.behavior.showsRunning = false; m.settings.hasImported = true; m.settings.look.order = .leftToRight
        m.canvas = CGSize(width: 1680, height: 200)
        change(&m.settings)
        return m
    }

    private static func layout() {
        let slots = [DockSlot(id: "a", kind: .icon, length: 50, plate: 0), DockSlot(id: "b", kind: .icon, length: 50, plate: 0), DockSlot(id: "w", kind: .fixed, length: 80, plate: 1)]
        var m = DockLayout.Measures(spacing: 10, padding: 5, plateGap: 20, available: 500)
        let rest = DockLayout.arrange(slots, m)
        check("lengths add up", DockLayout.length(slots, m) == 230 && rest.extent.length == 230 + 0 && rest.extent.start == 135, "\(rest.extent)")
        check("two pieces of glass with a gap", rest.plates[0]?.length == 120 && rest.plates[1]?.start == 135 + 140 && rest.plates[1]?.length == 90, "\(rest.plates)")
        m.magnified = 100
        for x in stride(from: rest.extent.start, through: rest.extent.start + rest.extent.length, by: 7) {
            let g = DockLayout.arrange(slots, m, pointer: x)
            let under = rest.places.first { x > $0.value.start && x < $0.value.start + $0.value.length }?.key
            if let under, let p = g.places[under], !(x >= p.start - 0.5 && x <= p.start + p.length + 0.5) { check("the icon under the pointer stays there", false, "\(x) \(under) \(p)"); break }
            if g.extent.start < 0 || g.extent.start + g.extent.length > 500 { check("growth stays on screen", false, "\(g.extent)"); break }
        }
        if let a = rest.places["a"] { check("right under the pointer it is largest", abs((DockLayout.arrange(slots, m, pointer: a.center).places["a"]?.length ?? 0) - 100) < 0.01) }
        var tight = m; tight.available = 260
        let packed = DockLayout.arrange(slots, tight, pointer: 60)
        check("on a full bar icons grow only as far as there is room", packed.extent.start >= 0 && packed.extent.length <= 260.01 && packed.extent.length > 259, "\(packed.extent)")
        check("pages split where the room ends", DockLayout.pages([50, 50, 50, 200, 10], room: 110, between: 10) == [0..<2, 2..<3, 3..<4, 4..<5])

        for size in [16.0, 48, 128] {
            for count in [0, 4, 30] {
                for edge in DockEdge.allCases {
                    for shape in DockArrangement.allCases {
                        for overflow in DockOverflow.allCases {
                            let m = model { s in
                                s.look.iconSize = size; s.look.edge = edge; s.look.arrangement = shape; s.behavior.overflow = overflow
                                s.items = (0..<14).map { DockItem(kind: .app, bundleID: "t.\($0)", path: "/T\($0).app", name: "T") }
                                s.profiles[0].widgets = (0..<count).map { _ in PlacedWidget(kind: "clock", size: .wide) }
                            }
                            m.canvas = edge.isSide ? CGSize(width: 500, height: 900) : CGSize(width: 1440, height: 400)
                            let l = m.layout(), screen = CGRect(origin: .zero, size: m.canvas), name = "\(Int(size)) \(count) \(edge) \(shape) \(overflow)"
                            if !screen.contains(m.barRect(l)) { check("bar fits: " + name, false, "\(m.barRect(l))") }
                            let rects = l.tiles.map { m.tileRect($0, l) }
                            for (i, a) in rects.enumerated() { for b in rects.dropFirst(i + 1) where a.insetBy(dx: 0.5, dy: 0.5).intersects(b.insetBy(dx: 0.5, dy: 0.5)) { check("no overlap: " + name, false, "\(a) \(b)") } }
                            let covered = l.pages.reduce(0) { $0 + $1.count }
                            if covered != count { check("every widget has a page: " + name, false, "\(l.pages)") }
                        }
                    }
                }
            }
        }
        check("108 bars fit, without overlaps, and lose no widget", failures == 0)
        let ltr = model { $0.look.order = .leftToRight }, rtl = model { $0.look.order = .rightToLeft }
        rtl.settings.items = ltr.settings.items; rtl.settings.profiles = ltr.settings.profiles
        let a = ltr.layout(), b = rtl.layout(), first = a.tiles[0]
        check("right to left mirrors the bar", abs(ltr.tileRect(first, a).minX + rtl.tileRect(first, b).maxX - 1680) < 0.01)
        check("each point finds its own icon", [ltr, rtl].allSatisfy { m in let l = m.layout(); return l.tiles.allSatisfy { t in let r = m.tileRect(t, l); return m.title(t).isEmpty || m.tile(at: CGPoint(x: r.midX, y: r.midY), l) == t } })
    }

    // MARK: Hiding

    private static func hiding() {
        let bar = CGRect(x: 400, y: 980, width: 800, height: 66), screen = CGRect(x: 0, y: 0, width: 1680, height: 1050)
        func w(_ r: CGRect, _ owner: pid_t = 9, _ name: String = "App", _ layer: Int = 0, _ alpha: Double = 1) -> DockSeenWindow { DockSeenWindow(owner: owner, ownerName: name, layer: layer, alpha: alpha, bounds: r) }
        let low = CGRect(x: 300, y: 300, width: 900, height: 720)
        check("a window over the bar hides it", DockHidingRule.isCovered(bar, by: [w(low)], own: 1))
        check("one that only touches doesn't", !DockHidingRule.isCovered(bar, by: [w(CGRect(x: 300, y: 300, width: 900, height: 681))], own: 1))
        check("Makista, the Dock, menus and unseen windows don't", !DockHidingRule.isCovered(bar, by: [w(low, 1), w(low, 9, "Dock"), w(low, 9, "App", 25), w(low, 9, "App", 0, 0), w(CGRect(x: 500, y: 1000, width: 40, height: 40))], own: 1))
        check("full screen is noticed, zoomed isn't", DockHidingRule.isFullScreen(screen, [w(screen)], own: 1) && !DockHidingRule.isFullScreen(screen, [w(CGRect(x: 0, y: 30, width: 1680, height: 1020))], own: 1))
        let below = CGRect(x: 0, y: 32, width: 1680, height: 1018), menuBar = w(CGRect(x: 0, y: 0, width: 1680, height: 32), 2, "Window Server", 24)
        check("beside a notch, only without the menu bar", DockHidingRule.isFullScreen(screen, [w(below)], own: 1, notch: 32) && !DockHidingRule.isFullScreen(screen, [w(below), menuBar], own: 1, notch: 32))
        check("an app has a window only when one can be seen", DockHidingRule.hasWindow(9, [w(low)]) && !DockHidingRule.hasWindow(9, [w(low, 8), w(low, 9, "App", 25), w(low, 9, "App", 0, 0), w(CGRect(x: 0, y: 0, width: 20, height: 20))]))
        var p = DockPresence(); var ok = p.isShown
        p.isUnwanted = true; ok = ok && !p.isShown
        p.isRevealed = true; ok = ok && p.isShown; p.isRevealed = false
        p.hasPointer = true; ok = ok && p.isShown; p.hasPointer = false
        p.holds = 1; ok = ok && p.isShown; p.holds = 0
        check("shown while wanted, called, pointed at or in use", ok && !p.isShown)
        var b = DockBehavior(); b.displays = .chosen; b.chosenDisplays = ["B"]
        let here = DockController.chosen(b, among: ["A", "B"]), gone = DockController.chosen(b, among: ["A"]); b.displays = .all
        check("chosen displays, with the main one to fall back on", here == ["B"] && gone == ["A"] && DockController.chosen(b, among: ["A", "B"]) == ["A", "B"])
    }

    // MARK: Editing

    private static func editing() {
        let m = model(), l = m.layout(), items = m.settings.items, widgets = m.profile.widgets
        func middle(_ id: UUID) -> CGPoint { let r = l.tile(id.uuidString).map { m.tileRect($0, l) } ?? .zero; return CGPoint(x: r.midX, y: r.midY) }
        m.dragged = items[0].id.uuidString
        let closed = m.layout(), third = m.tileRect(closed.tile(items[3].id.uuidString) ?? .gap, closed), at = CGPoint(x: third.midX + 20, y: third.midY)
        check("a dragged icon lands where it is let go", m.itemIndex(at: at) == 3, "\(m.itemIndex(at: at))")
        m.drop = .item(3)
        let gap = m.layout(), hole = m.tileRect(.gap, gap)
        check("a gap opens there, under the pointer", gap.tiles.firstIndex(of: .gap) == 3 && !gap.tiles.contains { $0.id == items[0].id.uuidString } && hole.insetBy(dx: -5, dy: 0).contains(at), "\(hole) \(at)")
        m.drop = nil; m.dragged = widgets[3].id.uuidString
        check("widgets too", m.widgetIndex(at: CGPoint(x: middle(widgets[0].id).x - 5, y: middle(widgets[0].id).y)) == 0)
        m.dragged = nil

        var s = DockSettings()
        let finder = URL(filePath: "/System/Library/CoreServices/Finder.app"), folder = URL(filePath: "/Applications"), usr = URL(filePath: "/usr")
        s.add([finder, folder, usr], to: s.current)
        s.add([finder], to: s.current, at: 3)
        check("adding what is there moves it", s.items.map(\.path) == ["/Applications", "/usr", finder.path] && s.items[0].folder.mayRead, "\(s.items.map(\.path))")
        check("nothing that doesn't exist is added", !s.add([URL(filePath: "/no/such/thing")], to: s.current))
        let desk = DockApp(bundleID: "com.apple.finder", path: "/System/Library/CoreServices/Finder.app", name: "Finder", pid: 9)
        var noRunning = DockBehavior(); noRunning.showsRunning = false
        check("Finder comes first by itself", DockTile.apps(items: [items[0]], running: [DockApp(bundleID: "z", path: "/Z.app", name: "Z", pid: 6), desk], recent: [], behavior: DockBehavior()).first == .running(desk)
              && DockTile.apps(items: [items[0]], running: [desk], recent: [], behavior: noRunning).first == .running(desk))
        let apps = DockTile.apps(items: [items[0], DockItem(kind: .folder, path: "/usr", name: "usr")], running: [DockApp(bundleID: "t.0", path: "/T0.app", name: "T0", pid: 5), DockApp(bundleID: "z", path: "/Z.app", name: "Z", pid: 6), DockApp(bundleID: "z", path: "/Z.app", name: "Z", pid: 7)],
                                 recent: [DockApp(bundleID: "z", path: "/Z.app", name: "Z"), DockApp(bundleID: "y", path: "/Y.app", name: "Y")], behavior: { var b = DockBehavior(); b.showsRecent = true; return b }())
        check("open apps once, recent ones only when closed, folders by the Trash", apps.map(\.id).filter { !$0.hasPrefix("line") } == [items[0].id.uuidString, "run-6", "old-y", apps[apps.count - 2].id, "trash"], "\(apps.map(\.id))")
        let c = DockController.shared
        c.settings = s
        let id = s.items[1].id
        c.remove(id.uuidString, from: s.current); let without = c.settings.items.count
        c.putBack()
        check("Put Back returns it to its place", without == 2 && c.settings.items == s.items)
        c.settings = DockSettings()
    }

    private static func profiles() {
        var s = DockSettings()
        let one = s.current, two = DockProfile(name: "Work", frontApps: ["x.code"]), three = DockProfile(name: "TV", displays: ["D2"])
        s.addProfile(two); s.addProfile(three)
        check("last pick is the usual one", s.resolve(display: "D1", front: "other", picked: nil) == one)
        check("a display has its own", s.resolve(display: "D2", front: nil, picked: nil) == three.id)
        check("the front app wins over the display", s.resolve(display: "D2", front: "x.code", picked: nil) == two.id)
        check("a fresh pick wins over both", s.resolve(display: "D2", front: "x.code", picked: one) == one)
        check("a pick that is gone is ignored", s.resolve(display: "D1", front: nil, picked: UUID()) == one)
        while s.addProfile(DockProfile()) {}
        check("nine at most", s.profiles.count == 9)
        s.items = [.separator()]
        s.editProfile(two.id) { $0.ownItems = [] }
        s.editItems(of: two.id) { $0.append(.separator()) }; s.editItems(of: two.id) { $0.append(.separator()) }
        check("own apps stay apart from the shared", s.items.count == 1 && s.items(of: two.id).count == 2 && s.items(of: one).count == 1)
        s.deleteProfile(one)
        check("deleting the one in use picks another", s.profiles.count == 8 && s.current == two.id)
        for p in s.profiles { s.deleteProfile(p.id) }
        check("the last one stays", s.profiles.count == 1)
        let copy = two.duplicate(named: "B")
        check("a copy doesn't share what brings it up", copy.id != two.id && copy.frontApps.isEmpty && copy.shortcut == nil)
        check("plain letters are no shortcut", !DockHotKeys.isUsable(KeyCombo(0)) && !DockHotKeys.isUsable(KeyCombo(0, KeyCombo.shift)) && DockHotKeys.isUsable(KeyCombo(0, KeyCombo.option)) && DockHotKeys.isUsable(KeyCombo(122)))
    }

    // MARK: Cards and folders

    private static func cards() {
        let area = CGRect(x: 0, y: 0, width: 1680, height: 1020), size = CGSize(width: 400, height: 300), p = DockCards.pad
        let bar = CGRect(x: 300, y: 6, width: 1000, height: 66)
        for x in [310.0, 800, 1290] {
            let f = DockCards.frame(size, .bottom, anchor: CGRect(x: x, y: 15, width: 48, height: 48), bar: bar, in: area).insetBy(dx: p, dy: p)
            check("a card at \(Int(x)) sits above the bar, on screen", f.minY == bar.maxY + DockCards.gap && f.minX >= 8 && f.maxX <= 1672 && f.size == size, "\(f)")
        }
        let corner = DockCards.frame(size, .bottom, anchor: CGRect(x: 1650, y: 15, width: 20, height: 48), bar: bar, in: area).insetBy(dx: p, dy: p)
        check("in the corner it moves in", corner.maxX == 1672)
        let side = CGRect(x: 1608, y: 200, width: 66, height: 700)
        let right = DockCards.frame(size, .right, anchor: CGRect(x: 1617, y: 210, width: 48, height: 48), bar: side, in: area).insetBy(dx: p, dy: p)
        check("beside a bar on the right", right.maxX == side.minX - DockCards.gap && right.minY >= 8, "\(right)")
        check("no taller than the screen", DockCards.room(.bottom, bar: bar, in: area).height == 1020 - 72 - 18)
    }

    static func sampleFolder() -> URL {
        let dir = Store.folder.appending(path: "Sample", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir.appending(path: "Letters"), withIntermediateDirectories: true)
        for (name, bytes) in [("Budget 2026.csv", 1200), ("گزارش سفر.txt", 48), ("notes.md", 900), (".secret", 10), ("Setup.zip.crdownload", 5000), ("A name that is much too long to fit in one line of anything.txt", 30)] {
            FileManager.default.createFile(atPath: dir.appending(path: name).path(percentEncoded: false), contents: Data(repeating: 65, count: bytes))
        }
        return dir
    }

    private static func folders() {
        let dir = sampleFolder()
        do {
            let all = try DockFolderContents.read(dir, showsHidden: false)
            check("a folder is read", all.items.count == 6 && all.free != nil, "\(all.items.map(\.name))")
            check("hidden files on request", try DockFolderContents.read(dir, showsHidden: true).items.count == 7)
            let size = DockFolderContents.sorted(all.items, by: .size)
            check("unfinished first, then the largest", size[0].isPartial && size[1].name.hasPrefix("Budget") && size[2].name == "notes.md", "\(size.map(\.name))")
        } catch { check("a folder is read", false, "\(error)") }
        do { _ = try DockFolderContents.read(URL(filePath: "/no/such"), showsHidden: false); check("a missing folder is said to be missing", false) }
        catch { check("a missing folder is said to be missing", error as? DockFolderContents.Problem == .missing, "\(error)") }
        let shut = dir.appending(path: "Shut", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: shut, withIntermediateDirectories: true, attributes: [.posixPermissions: 0])
        do { _ = try DockFolderContents.read(shut, showsHidden: false); check("a closed folder is said to be closed", false) }
        catch { check("a closed folder is said to be closed", error as? DockFolderContents.Problem == .notAllowed, "\(error)") }
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: shut.path(percentEncoded: false))
        func item(_ name: String, _ ago: Double) -> DownloadItem { DownloadItem(url: dir.appending(path: name), name: name, size: 1, added: .now.addingTimeInterval(-ago), kind: "", isFolder: false, isPartial: false) }
        let days = DockFolderContents.days([item("b", 1), item("a", 2), item("c", 86_400 * 3)], by: .name, DockDates.calendar)
        check("by day, newest first", days.count >= 2 && days.last?.items.map(\.name) == ["c"] && days.first?.id ?? .distantPast > days.last?.id ?? .now)
        check("a taken name gets a number", DockTrash.free("notes.md", in: dir).lastPathComponent == "notes 2.md" && DockTrash.free("Letters", in: dir).lastPathComponent == "Letters 2")
        try? FileManager.default.createSymbolicLink(atPath: dir.plainPath + "/lost.txt", withDestinationPath: "/no/where")
        check("so does the name of a link that leads nowhere", DockTrash.free("lost.txt", in: dir).lastPathComponent == "lost 2.txt")
    }

    /// Copies as between two disks, and what lies on a server.
    static func transferring() async {
        let from = sampleFolder(), to = Store.folder.appending(path: "Target", directoryHint: .isDirectory), files = FileManager.default
        try? files.removeItem(at: to)
        try? files.createDirectory(at: to, withIntermediateDirectories: true)
        func names() -> [String] { ((try? files.contentsOfDirectory(atPath: to.plainPath)) ?? []).sorted() }
        var locked = from.appending(path: "notes.md"), lock = URLResourceValues()
        lock.isUserImmutable = true; try? locked.setResourceValues(lock)
        DockTrash.move([locked, from.appending(path: "Budget 2026.csv")], into: to, copying: true)
        let busy = DockTrash.isBusy && DockTrash.isFilling(to.plainPath) && !DockTrash.isFilling(from.plainPath)
        await DockTrash.waitUntilDone()
        check("a copy is waited for and leaves only whole files", busy && !DockTrash.isBusy && names() == ["Budget 2026.csv", "notes.md"] && files.fileExists(atPath: from.plainPath + "/Budget 2026.csv"), "\(names())")
        for f in [locked, to.appending(path: "notes.md")] {
            var f = f
            if (try? URL(filePath: f.plainPath).resourceValues(forKeys: [.isUserImmutableKey]))?.isUserImmutable != true { check("a locked file stays locked", false, f.lastPathComponent) }
            lock.isUserImmutable = false; try? f.setResourceValues(lock)
        }

        // One file in it can't be read, so the copy ends half way.
        let half = from.appending(path: "Half", directoryHint: .isDirectory)
        try? files.createDirectory(at: half, withIntermediateDirectories: true)
        for n in ["a", "b", "c"] { files.createFile(atPath: half.plainPath + "/" + n, contents: Data([1]), attributes: n == "b" ? [.posixPermissions: 0] : nil) }
        DockController.shared.said = nil
        DockTrash.move([half], into: to, copying: true); await DockTrash.waitUntilDone()
        check("a copy that fails leaves nothing behind and says so", names() == ["Budget 2026.csv", "notes.md"] && DockController.shared.said != nil, "\(names())")
        DockTrash.move([from], into: from, copying: true); await DockTrash.waitUntilDone()
        check("a folder isn't put into itself", !files.fileExists(atPath: from.plainPath + "/Sample"))

        let all: NSDragOperation = [.copy, .move, .generic, .delete]
        func op(_ mask: NSDragOperation, trash: Bool = false, copying: Bool = false, same: Bool = true) -> NSDragOperation { DockStage.operation(mask, toTrash: trash, copying: copying, sameDisk: same) }
        check("a drop is a move only on one disk and where the source allows it", op(all) == .move && op(all, same: false) == .copy && op(all, copying: true) == .copy && op(.copy) == .copy && op(.generic) == .generic && op(.generic, same: false) == [] && op(.move, same: false) == [])
        check("the Trash takes nothing that may only be copied", op(all, trash: true) == .delete && op([.move, .copy], trash: true) == .move && op(.copy, trash: true) == [])

        check("one disk is told from another", DockFar.share([from], with: to) && !DockFar.share([URL(filePath: "/System/Volumes/VM")], with: to) && !DockFar.share([URL(filePath: "/no/such")], with: to))
        check("this Mac's own disk is no server", !DockFar.isFar(from.plainPath) && !DockFar.isFar("/Applications") && DockFar.disk(of: "/dev/null").place == "/dev")
        let quick = ContinuousClock.now
        for _ in 0..<1000 { _ = DockFar.isFar(from.plainPath) }
        let each = ContinuousClock.now - quick
        check("asking which disk it is costs next to nothing", each < .milliseconds(200), "\(each) for 1000")

        // A folder that stands for a server which takes 0.6 seconds to answer anything.
        DockFar.testFar = to.plainPath
        defer { DockFar.testFar = nil }
        let here = DockItem(kind: .folder, path: to.plainPath, name: "Target"), gone = DockItem(kind: .file, path: to.plainPath + "/gone.txt", name: "gone"), file = DockItem(kind: .file, path: to.plainPath + "/notes.md", name: "notes")
        let start = ContinuousClock.now
        let first = [here, gone, file].allSatisfy { $0.url != nil }
        _ = DockIcons.icon(file)
        let took = ContinuousClock.now - start
        check("nobody waits for a slow server", first && took < .milliseconds(500), "\(took)")
        await SelfTest.pause(1500)
        check("what it answers counts from then on", here.url != nil && file.url != nil && gone.url == nil)
        try? files.removeItem(at: to.appending(path: "notes.md"))
        DockFar.shared.refresh(); let still = file.url != nil
        // A busy Mac may need longer than the server itself.
        for _ in 0..<16 where file.url != nil { await SelfTest.pause(500) }
        check("and it is asked again", still && file.url == nil)
        check("between a server and this Mac files are copied", !DockFar.share([from], with: to) && DockFar.share([to.appending(path: "x")], with: to))
    }
}
#endif
