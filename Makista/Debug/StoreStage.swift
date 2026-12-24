#if DEBUG && APPSTORE
import AppKit
import MakistaKit
import ScreenCaptureKit
import SwiftUI

/// The app in use, set up for the App Store's pictures: `Makista --stage bar|island|card|shelf|settings`.
/// One plain backdrop covers the main screen, and above it stand the app's own panels and windows with made-up content.
/// Its files are in a temporary folder, it asks macOS for nothing, and it quits by itself after 12 seconds. See Docs/DEVELOPMENT.md.
@MainActor final class StoreStage {
    enum Scene: String, CaseIterable {
        case bar, island, card, shelf, settings
        var caption: String {
            switch self {
            case .bar: "Widgets and folders in one bar"
            case .island: "Several timers at once, at the top of the screen"
            case .card: "Every widget opens a card of its own"
            case .shelf: "Set files aside, then convert, zip or share them"
            case .settings: "A small guide shows you around"
            }
        }
        /// The panels at the top of the screen leave the lower part free, all others the upper.
        var captionIsBelow: Bool { self == .island || self == .shelf }
    }

    static let seconds = 12.0

    /// On the real screen. Only for whoever takes the pictures.
    static func run(_ name: String) async {
        // Ends it also if something here should hang.
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds + 2) { exit(3) }
        guard let scene = Scene(rawValue: name) else { print("Scenes: " + Scene.allCases.map(\.rawValue).joined(separator: ", ")); fflush(stdout); exit(2) }
        guard Store.folder.path.contains("MakistaTest"), let screen = NSScreen.screens.first else { print("NOT A TEST FOLDER"); fflush(stdout); exit(2) }
        let started = ContinuousClock.now, stage = StoreStage(scene, on: screen, level: .screenSaver)
        await stage.set()
        if let window = stage.windows.last, scene == .settings { NSApp.activate(ignoringOtherApps: true); window.makeKey() }
        print("READY \(name)"); fflush(stdout)
        if let i = CommandLine.arguments.firstIndex(of: "--save"), CommandLine.arguments.count > i + 1 {
            try? await Task.sleep(for: .milliseconds(1500))
            print(await stage.save(URL(filePath: CommandLine.arguments[i + 1])))
            stage.takeDown(); try? FileManager.default.removeItem(at: Store.folder); fflush(stdout); exit(0)
        }
        try? await Task.sleep(until: started + .seconds(seconds), clock: .continuous)
        stage.takeDown()
        try? FileManager.default.removeItem(at: Store.folder)
        exit(0)
    }

    let scene: Scene
    let area: CGRect
    private let screen: NSScreen, level: NSWindow.Level
    /// The backdrop first, then what stands above it.
    private(set) var windows: [NSWindow] = []
    private(set) var bar: DockStage?
    private var island: IslandPanel?
    private var titled: (window: NSWindow, frame: CGRect)?
    /// Where a window belongs. In the checks macOS pulls the one with a title bar back towards the screen, where it is invisible.
    func frame(_ window: NSWindow) -> CGRect { titled?.window === window ? titled?.frame ?? window.frame : window.frame }

    /// `area` is the whole screen. The checks give one far outside it.
    init(_ scene: Scene, on screen: NSScreen, area: CGRect? = nil, level: NSWindow.Level) {
        self.scene = scene; self.screen = screen; self.area = area ?? screen.frame; self.level = level
    }

    var captionArea: CGRect {
        let height = area.height * 0.2
        return CGRect(x: area.minX, y: scene.captionIsBelow ? area.minY + area.height * 0.12 : area.maxY - height, width: area.width, height: height)
    }

    func set() async {
        #if !ONE_LANGUAGE
        Store.shared.settings.language = .english
        #endif
        Store.shared.settings.appearance = scene == .settings ? .light : .dark
        NSApp.appearance = Store.shared.settings.appearance.nsAppearance
        seed()
        backdrop()
        switch scene {
        case .bar, .card: await setBar()
        case .island: setIsland(.timer, height: 210)
        case .shelf: SharedStore.shared.addToShelf(papers()); setIsland(.shelf, height: 240)
        case .settings: setSettings()
        }
        await pause(1200)
    }

    /// A picture of the scene as it stands on the screen, 2880 pixels wide. macOS lets an app take its own windows without asking.
    private func save(_ url: URL) async -> String {
        guard #available(macOS 14.4, *) else { return "NEEDS macOS 14.4" }
        do {
            let content = try await SCShareableContent.currentProcess
            guard let display = content.displays.first(where: { $0.frame.origin == .zero }) ?? content.displays.first else { return "NO DISPLAY" }
            let setup = SCStreamConfiguration()
            setup.width = 2880; setup.height = Int((2880 * display.frame.height / display.frame.width).rounded())
            setup.showsCursor = false; setup.captureResolution = .best; setup.colorSpaceName = CGColorSpace.sRGB
            let image = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, including: content.windows), configuration: setup)
            // The App Store takes no picture with an alpha channel.
            guard let flat = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return "NO CONTEXT" }
            flat.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            guard let out = flat.makeImage(), let png = NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:]) else { return "NO PICTURE" }
            try png.write(to: url)
            return "SAVED \(image.width)x\(image.height), \(content.windows.count) windows"
        } catch { return "FAILED \(error)" }
    }

    func takeDown() {
        DockCards.shared.close()
        bar?.close(); bar = nil
        if let island { IslandController.shared.close(now: true); IslandController.shared.check(with: nil); IslandController.shared.release(); island.leave() }
        island = nil
        Guide.shared.endTour()
        windows.forEach { $0.close() }; windows = []
    }

    private func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }

    private func show(_ window: NSWindow, above: Int = 1) {
        window.level = NSWindow.Level(level.rawValue + above)
        // The pointer changes nothing in the picture. A click ends at the backdrop and reaches no other app.
        window.ignoresMouseEvents = true
        window.orderFrontRegardless()
        windows.append(window)
    }

    private func backdrop() {
        let window = NSWindow(contentRect: area, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = level
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.animationBehavior = .none
        let band = captionArea, place = CGRect(x: 0, y: area.maxY - band.maxY, width: band.width, height: band.height)
        let host = NSHostingView(rootView: ZStack(alignment: .topLeading) {
            Color(red: 26 / 255, green: 102 / 255, blue: 68 / 255)
            Text(verbatim: scene.caption).font(.system(size: area.height * 0.05, weight: .bold, design: .rounded)).foregroundStyle(Color(red: 0.97, green: 0.93, blue: 0.84))
                .lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 40).frame(width: place.width, height: place.height).offset(y: place.minY)
        }.ignoresSafeArea())
        host.sizingOptions = []
        window.contentView = host
        window.setFrame(area, display: true)
        window.orderFrontRegardless()
        windows.append(window)
    }

    // MARK: The scenes

    /// The bar as anyone could set it up in Settings: widgets, two of the Mac's own apps and a folder.
    private func barSettings() -> DockSettings {
        var s = DockSettings()
        s.enabled = true; s.hasImported = true
        s.behavior.showsDots = false
        s.items = ["Notes", "Calendar"].compactMap { DockItem(url: URL(filePath: "/System/Applications/\($0).app"), chosen: false) }
        if var folder = papers().first.flatMap({ DockItem(url: $0.deletingLastPathComponent(), chosen: true) }) { folder.folder.showsFreeSpace = false; s.items.append(folder) }
        s.profiles[0].widgets = [PlacedWidget(kind: "clock", options: ["style": "analog"]), PlacedWidget(kind: "countdown", size: .wide), PlacedWidget(kind: "todo", size: .wide),
                                 PlacedWidget(kind: "timer"), PlacedWidget(kind: "colorPicker")]
        return s
    }

    private func setBar() async {
        var s = barSettings()
        // Glass has nothing to show on a plain backdrop.
        s.look.material = .solid
        s.look.iconSize = 84; s.look.radius = 30; s.look.edgeGap = 36; s.look.padding = 12
        DockController.shared.settings = s
        let stage = DockStage(display: "stage", screen: screen)
        stage.testArea = area
        stage.update(s, profile: s.current, screen: screen)
        stage.see()
        bar = stage
        show(stage.panel)
        // The widgets first have to say how wide they are.
        await pause(900)
        let tile: DockTile?, card: DockCards.Card?
        if scene == .bar {
            let folder = s.items.last { $0.kind == .folder }
            tile = folder.map(DockTile.item); card = folder.map { .folder($0.id) }
        } else {
            let widget = s.profiles[0].widgets.first { $0.kind == "todo" }
            tile = widget.map(DockTile.widget); card = widget.map { .widget($0.id) }
        }
        guard let tile, let card else { return }
        DockCards.shared.toggle(card, on: stage, beside: stage.model.tileRect(tile, stage.model.layout()))
        if let panel = DockCards.shared.testPanel { show(panel, above: 2) }
    }

    private func setIsland(_ app: IslandApp, height: Double) {
        let me = IslandController.shared
        var s = IslandSettings()
        s.enabled = true; s.width = 760; s.height = height; s.haptics = .off; s.motion = .none; s.first = app
        // Nothing listens for news of this Mac while the picture is taken: neither signs nor other activities.
        for i in s.signs.indices { s.signs[i].isOn = false }
        for i in s.lives.indices { s.lives[i].isOn = s.lives[i].kind == .timer }
        me.settings = s
        let id = screen.islandID ?? 0, panel = IslandPanel(display: id)
        var metrics = IslandMetrics(screen: screen, settings: s)
        if metrics.screen != area { metrics.screen = area; metrics.center = area.midX }
        panel.place.metrics = metrics
        panel.fit(IslandFace(), s, animated: false)
        me.check(with: panel)
        // Held open the way a sharing window holds it.
        me.hold()
        me.open(on: id, showing: app)
        island = panel
        show(panel)
    }

    private func setSettings() {
        guard let delegate = NSApp.delegate as? AppDelegate else { return }
        Store.shared.settings.dock = barSettings()
        Store.shared.settings.guide.hasToured = true
        Guide.shared.startTour()
        Navigation.shared.page = .dock
        let window = delegate.makeWindow(), room = area.height - captionArea.height
        let size = CGSize(width: min(1040, area.width - 80), height: min(700, room - 40))
        let frame = CGRect(x: area.midX - size.width / 2, y: area.minY + (room - size.height) / 2, width: size.width, height: size.height)
        window.setFrame(frame, display: true)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        show(window)
        titled = (window, frame)
    }

    // MARK: Made-up content

    private func seed() {
        let s = SharedStore.shared
        s.notes = [Note(text: "Garden ideas\nBasil by the window\nTomatoes in the sun")]
        s.todos = ["Water the plants", "Buy bread", "Call the library", "Return the ladder"].map { ToDo(text: $0) }
        s.todos[0].isDone = true
        s.countdowns = [Countdown(title: "Trip to Lisbon", date: .now.addingTimeInterval(19 * 86_400), symbol: "airplane")]
        // Each has been running for a while.
        func timer(_ name: String, _ minutes: Double, gone: Double) -> RunningTimer { RunningTimer(label: name, duration: minutes * 60, now: .now.addingTimeInterval(-gone * 60)) }
        var tea = timer("Tea", 4, gone: 1.5); tea.pause()
        s.timers = [timer("Reading", 25, gone: 8), tea, timer("Bread", 40, gone: 27), timer("A walk", 90, gone: 15), timer("Laundry", 60, gone: 38), timer("Call Sam", 15, gone: 4)]
        s.colors = ["#1A6644", "#F2A33A", "#F7EDD6", "#3478F6", "#AF52DE"].compactMap { SharedColor(hex: $0) }
        s.awake = nil; s.shelf = []
    }

    /// Eight drawings in a folder of their own, inside the temporary one.
    private func papers() -> [URL] {
        let place = Store.folder.appending(path: "Drawings", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        let looks: [(String, NSColor, NSColor, NSColor)] = [("Hills", .systemMint, .systemGreen, .white), ("Sea", .systemCyan, .systemBlue, .white),
                                                            ("Evening", .systemOrange, .systemPurple, .systemYellow), ("Leaf", .systemYellow, .systemGreen, .systemMint),
                                                            ("Harbor", .systemBlue, .systemIndigo, .systemYellow), ("Dunes", .systemYellow, .systemOrange, .white),
                                                            ("Winter", .systemGray, .systemCyan, .white), ("Berries", .systemPink, .systemPurple, .systemOrange)]
        return looks.map { name, sky, land, sun in
            let url = place.appending(path: name + ".png")
            if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) { return url }
            let image = NSImage(size: NSSize(width: 800, height: 600), flipped: false) { r in
                NSGradient(starting: sky, ending: .white)?.draw(in: r, angle: 90)
                sun.withAlphaComponent(0.9).setFill(); NSBezierPath(ovalIn: NSRect(x: 540, y: 380, width: 130, height: 130)).fill()
                for (i, y) in [250.0, 170, 90].enumerated() {
                    let hill = NSBezierPath(); hill.move(to: .zero); hill.line(to: NSPoint(x: 0, y: y))
                    hill.curve(to: NSPoint(x: 800, y: y - 30), controlPoint1: NSPoint(x: 220 + Double(i) * 60, y: y + 190), controlPoint2: NSPoint(x: 520 + Double(i) * 40, y: y - 150))
                    hill.line(to: NSPoint(x: 800, y: 0)); hill.close()
                    land.withAlphaComponent(0.35 + Double(i) * 0.25).setFill(); hill.fill()
                }
                return true
            }
            if let tiff = image.tiffRepresentation { try? NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])?.write(to: url) }
            return url
        }
    }
}
#endif
