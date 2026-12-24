#if DEBUG && APPSTORE
import AppKit
import MakistaKit
import Security
import SwiftUI

/// Checks of what App Review looked at or would: rights, links, what is kept and what is asked. Part of `StoreTest`'s "checks" and "stage".
@MainActor enum StoreChecks {
    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") { StoreTest.check(name, ok, detail) }
    private static func pause(_ ms: Int) async { await StoreTest.pause(ms) }

    static func run(_ folder: URL) async {
        rules()
        firstImpression()
        await firstPicture(folder)
        await ring()
        recentApps()
        await files(folder)
        await shelf(folder)
        await cover(folder)
    }

    private static func rules() {
        func right(_ key: String) -> CFTypeRef? { SecTaskCreateFromSelf(nil).flatMap { SecTaskCopyValueForEntitlement($0, key as CFString, nil) } }
        check("Music may be asked, by the sandbox and by the hardened runtime", right("com.apple.security.scripting-targets") != nil && right("com.apple.security.automation.apple-events") as? Bool == true)
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        check("the version is no beta's", (Double(version.split(separator: ".").prefix(2).joined(separator: ".")) ?? 0) >= 1, version)
        check("servers are told the real version", WebAccess.request(StoreLinks.privacy).value(forHTTPHeaderField: "User-Agent") == "Makista/" + version)
        check("the policy and the support page are web pages", [StoreLinks.privacy, StoreLinks.support].allSatisfy { $0.scheme == "https" && $0.host()?.isEmpty == false })
        check("no widget bears the name of a feature of macOS", !DockWidgets.all.contains { $0.title == "Screen Time" })
        check("there are 14 Island apps and none for lyrics", IslandApp.allCases.count == 14 && !IslandApp.allCases.contains { $0.rawValue == "lyrics" }, "\(IslandApp.allCases.count)")
        check("a Shortcut leaves the front app in front", !ShortcutsWidget.quietly.activates)
    }

    private static func firstImpression() {
        var s = DockSettings(); s.fillFirst()
        let kinds = Set(DockWidgets.all.map { $0.id })
        check("the bar begins with widgets and no apps", s.items.isEmpty && s.profile(s.current).widgets.count >= 4 && s.profile(s.current).widgets.allSatisfy { kinds.contains($0.kind) })
        check("widgets come first, nothing bounces and open apps stay out", s.look.widgetSide == .before && !s.behavior.bounces && !s.behavior.showsRunning)
        let model = DockModel(); model.canvas = CGSize(width: 1200, height: 160); model.settings = s; model.profileID = s.current
        let tiles = model.layout().tiles
        check("the last thing in it invites to add apps", tiles.last == .invitation && !model.title(.invitation).isEmpty)
        let place = model.tileRect(.invitation, model.layout())
        check("the invitation can be clicked", model.tile(at: CGPoint(x: place.midX, y: place.midY), model.layout()) == .invitation && place.width > place.height, "\(place)")
        model.settings.items = [DockItem(url: URL(filePath: "/System/Applications/Calendar.app"), chosen: false)].compactMap { $0 }
        check("it leaves once there is an app", !model.layout().tiles.contains(.invitation) && model.layout().tiles.count == tiles.count)
        var own = DockSettings(); own.profiles[0].widgets = [PlacedWidget(kind: "moon")]; own.fillFirst()
        check("what the user chose before is left alone", own.profiles[0].widgets.map(\.kind) == ["moon"] && own.hasImported)
        check("Finder comes only with the open apps", DockTile.apps(items: [], running: [DockApp(bundleID: "com.apple.finder", path: "/F", name: "Finder", pid: 1)], recent: [], behavior: DockBehavior()).isEmpty)
    }

    /// How the bar looks the first time, at the bottom and at the side.
    private static func firstPicture(_ folder: URL) async {
        var s = DockSettings(); s.fillFirst()
        var side = s; side.look.edge = .left
        let back = LinearGradient(colors: [.teal, .indigo.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)
        await StoreTest.draw(VStack(spacing: 6) {
            StoreTest.BarView(settings: s, size: CGSize(width: 900, height: 130), hovered: 5).background(back)
            StoreTest.BarView(settings: side, size: CGSize(width: 900, height: 480)).background(back)
        }, 900, 620, wait: 1500, folder, "first-bar")
    }

    /// A quarter of the time gone colors the upper right, also where the page runs from right to left.
    private static func ring() async {
        let timer = RunningTimer(label: "", duration: 4000, now: .now.addingTimeInterval(-1000))
        guard let rep = await IslandCheck.render(IslandTimerRing(timer: timer, width: 20).environment(\.layoutDirection, .rightToLeft), 100, 100) else { check("a ring to look at", false); return }
        let step = CGFloat(rep.pixelsWide) / 100
        /// How orange a point is, counted from the top left.
        func warmth(_ x: CGFloat, _ y: CGFloat) -> CGFloat { rep.colorAt(x: Int(x * step), y: Int(y * step))?.usingColorSpace(.sRGB).map { $0.redComponent - $0.blueComponent } ?? 0 }
        let near = 50 + 40 * CGFloat(0.5).squareRoot(), far = 100 - near
        check("a timer’s ring starts at the top in every language", warmth(near, far) > 0.4 && [warmth(near, near), warmth(far, near), warmth(far, far)].allSatisfy { $0 < 0.2 },
              "\([warmth(near, far), warmth(near, near), warmth(far, near), warmth(far, far)].map { ($0 * 100).rounded() / 100 })")
    }

    private static func recentApps() {
        let list = DockAppList.shared, file = Store.folder.appending(path: "dock-recent-apps.json")
        func isThere() -> Bool { FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else { print("NOTE Finder isn't open"); return }
        list.keepRecent(false); list.testRemember(app)
        check("no app is written down while recent apps are off", list.recent.isEmpty && !isThere())
        list.keepRecent(true); list.testRemember(app)
        check("one is while they are on", list.recent.count == 1 && isThere())
        list.keepRecent(false)
        check("turning them off removes the list", list.recent.isEmpty && !isThere())
    }

    // MARK: Kept files

    private static func files(_ folder: URL) async {
        let place = folder.appending(path: "Late", directoryHint: .isDirectory), manager = FileManager.default, access = FileAccess.shared
        try? manager.removeItem(at: place)
        try? manager.createDirectory(at: place, withIntermediateDirectories: true)
        guard let item = DockItem(url: place, chosen: true), let kept = item.bookmark else { check("a folder to keep", false); return }
        access.closeAll()
        check("a kept folder is opened by its bookmark, not only seen", item.url != nil && access.count == 1, "\(access.count) open")

        // A disk that comes after Makista: gone when it is first looked for, there when macOS tells of a disk.
        access.closeAll()
        try? manager.removeItem(at: place)
        KeptAccess.start()
        Store.shared.settings.dock.items = [item]
        await pause(600)
        let before = access.count
        try? manager.createDirectory(at: place, withIntermediateDirectories: true)
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didMountNotification, object: nil)
        for _ in 0..<20 where access.count == before { await pause(100) }
        check("what came with a disk later is opened", before == 0 && access.count > 0, "\(before), then \(access.count)")

        // A server that doesn't answer holds up only its own files.
        let other = folder.appending(path: "Near", directoryHint: .isDirectory)
        try? manager.createDirectory(at: other, withIntermediateDirectories: true)
        guard let near = KeptFile.bookmark(other) else { check("a second folder", false); return }
        let gate = DispatchSemaphore(value: 0)
        access.closeAll()
        access.testDisk = { if $0 == kept { gate.wait() } }
        var told: Set<Data> = []
        access.prepare([kept]) { told.insert($0) }
        await pause(100)
        // Away from the main thread, so that the old fault shows as a failed check and not as a run that never ends.
        var isOpen = false
        Task { isOpen = await Task.detached { FileAccess.shared.open(near) != nil }.value }
        for _ in 0..<20 where !isOpen { await pause(50) }
        check("a disk that doesn’t answer holds up no other file", isOpen && told.isEmpty)
        gate.signal()
        for _ in 0..<20 where told.isEmpty { await pause(50) }
        access.testDisk = nil
        check("and its own files open when it does", told == [kept] && access.count == 2, "\(access.count)")
        Store.shared.settings.dock.items = []
        access.closeAll()
    }

    private static func shelf(_ folder: URL) async {
        let store = SharedStore.shared, good = folder.appending(path: "Good.txt"), gone = folder.appending(path: "Gone.txt")
        try? Data("x".utf8).write(to: good); try? FileManager.default.removeItem(at: gone)
        store.shelf = []
        check("a file that can’t be kept is named", store.addToShelf([good, gone]) == ["Gone.txt"] && store.shelf.count == 1 && store.shelfProblem?.contains("“Gone.txt”") == true, store.shelfProblem ?? "nil")
        // A pasteboard of our own; the user's is never read.
        let board = NSPasteboard(name: NSPasteboard.Name("app.makista.store.check.\(getpid())"))
        func drop(_ urls: [URL]) -> Bool { board.clearContents(); board.writeObjects(urls as [NSURL]); return ShelfDropView.take(board) }
        store.shelf = []
        check("a drop that adds nothing isn’t taken for one that worked", !drop([gone]) && store.shelf.isEmpty && store.shelfProblem != nil)
        check("one that adds something is, and the message goes", drop([good]) && store.shelf.count == 1 && store.shelfProblem == nil)
        board.releaseGlobally()
        let view = ShelfDropView()
        check("clicks go through to the card", view.hitTest(.zero) == nil && view.registeredDraggedTypes.contains(.fileURL))
        store.shelf = []
    }

    private static func cover(_ folder: URL) async {
        let picture = folder.appending(path: "Wallpaper.png")
        let image = NSImage(size: NSSize(width: 64, height: 40), flipped: false) { NSColor.systemTeal.setFill(); $0.fill(); return true }
        if let tiff = image.tiffRepresentation { try? NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])?.write(to: picture) }
        var widget = PlacedWidget(kind: "desktopIcons")
        widget.options = ["picture": picture.path(percentEncoded: false), "picture" + PlacedWidget.bookmarkEnding: KeptFile.bookmark(picture)?.base64EncodedString() ?? ""]
        let made: CGImage? = if let kept = widget.bookmark("picture") { await DesktopCover.picture(kept, size: 64) } else { nil }
        check("the picture chosen for the desktop is found and read", made?.width == 64)
        Store.shared.settings.dock.editProfile(Store.shared.settings.dock.current) { $0.widgets = [widget] }
        check("and its access is kept", widget.bookmark("picture").map(KeptAccess.all.contains) == true)
        Store.shared.settings.dock.editProfile(Store.shared.settings.dock.current) { $0.widgets = [] }
        FileAccess.shared.closeAll()
    }

    // MARK: The stage for the listing's pictures

    /// Every scene far outside the screen, with a rough picture of each: glass, shadows and Makista itself are drawn only on a real screen.
    static func stage(_ folder: URL) async {
        guard let screen = NSScreen.screens.first else { return }
        let saved = Store.shared.settings
        for scene in StoreStage.Scene.allCases {
            let area = CGRect(x: -9000, y: 0, width: 1440, height: 900), stage = StoreStage(scene, on: screen, area: area, level: .normal)
            await stage.set()
            let above = stage.windows.dropFirst(), name = scene.rawValue
            check("\(name): one backdrop, and the app above it", stage.windows.first?.frame == area && !above.isEmpty && above.allSatisfy { $0.isVisible && $0.level > stage.windows[0].level })
            // Panels are larger than what they draw; only the settings window is all there.
            check("\(name): inside the picture", above.allSatisfy { area.insetBy(dx: -20, dy: -20).contains(stage.frame($0)) }, "\(above.map(stage.frame))")
            check("\(name): the caption stands free", above.allSatisfy { $0 is DockPanel || !stage.frame($0).intersects(stage.captionArea.insetBy(dx: 0, dy: stage.captionArea.height * 0.3)) }, "\(stage.captionArea) \(above.map(stage.frame))")
            check("\(name): unseen here", above.allSatisfy { $0.alphaValue == 0 || $0.frame.maxX < screen.frame.minX })
            check("\(name): takes no clicks", above.allSatisfy(\.ignoresMouseEvents) && stage.windows.first?.ignoresMouseEvents == false)
            let apps = DockController.shared.settings.items.filter { $0.kind == .app }
            check("\(name): two app icons at most, and Apple’s", apps.count <= 2 && apps.allSatisfy { $0.bundleID?.hasPrefix("com.apple.") == true } && !DockController.shared.settings.behavior.showsRunning)
            switch scene {
            case .bar, .card:
                let cards = DockCards.shared, isRight = if case .folder? = cards.card { scene == .bar } else if case .widget? = cards.card { scene == .card } else { false }
                check("\(name): its card is open", isRight && cards.isShown && cards.size.height > 60, "\(cards.size)")
            case .island, .shelf:
                let model = IslandController.shared.model
                check("\(name): the Island is open", model.openOn != nil && model.app == (scene == .island ? .timer : .shelf) && SharedStore.shared.shelf.count == (scene == .shelf ? 8 : 0))
            case .settings: check("\(name): Makista speaks", Guide.shared.line != nil && Navigation.shared.page == .dock)
            }
            check("\(name): nothing of this Mac is read", DataStore.shared.settings.players.connected.isEmpty && !DataStore.shared.settings.clipboard.isOn && !FrontAppTime.shared.isOn)
            picture(stage, folder.appending(path: "stage-\(name).png"))
            stage.takeDown()
            await pause(300)
        }
        SharedStore.shared.shelf = []; SharedStore.shared.timers = []
        DockController.shared.settings = DockSettings()
        Store.shared.settings = saved
    }

    private static func picture(_ stage: StoreStage, _ url: URL) {
        let size = stage.area.size
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        for window in stage.windows {
            guard let view = window.contentView?.superview ?? window.contentView, let part = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: part)
            part.draw(in: stage.frame(window).offsetBy(dx: -stage.area.minX, dy: -stage.area.minY), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
        }
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
