#if DEBUG && APPSTORE
import AppKit
import MakistaKit
import PDFKit
import SwiftUI

/// Checks and pictures of the App Store edition, run inside its sandbox and drawn far outside the screen.
/// `Makista --snapshot <folder>`; MK_STORE names the parts, such as "checks,pages,bar,cards,island,widgets,stage".
@MainActor enum StoreTest {
    static var failures = 0
    static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        print((ok ? "PASS " : "FAIL ") + name + (detail.isEmpty ? "" : " — " + detail)); fflush(stdout)
        if !ok { failures += 1 }
    }
    static func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }

    static func run(_ path: String) async {
        setlinebuf(stdout)
        let folder = URL(filePath: path, directoryHint: .isDirectory), env = ProcessInfo.processInfo.environment
        let parts = env["MK_STORE"]?.split(separator: ",").map(String.init) ?? ["checks", "pages", "bar", "cards", "island", "widgets", "stage"]
        // Only what the same app left behind in its container is asked for; the folder itself stays closed.
        if parts == ["reopen"] { reopen(); return }
        if parts == ["late"] { await late(); return }
        guard Store.folder.path.contains("MakistaTest") else { print("NOT A TEST FOLDER"); failures += 1; return }
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) } catch { check("the folder can be written", false, "\(error)"); return }
        for part in parts {
            switch part {
            case "checks": await checks(folder); await StoreChecks.run(folder)
            case "keep": keep(folder)
            case "pages": await pages(folder)
            case "bar": await bar(folder)
            case "cards": await cards(folder)
            case "island": for what in ["apps", "pills", "clipboard", "page"] { await IslandCheck.run(what, folder.appending(path: "island").path(percentEncoded: false)) }; failures += IslandCheck.failures
            case "widgets": await WidgetShots.run(folder.appending(path: "widgets").path(percentEncoded: false))
            case "stage": await StoreChecks.stage(folder)
            default: check("part \(part)", false)
            }
        }
        print(failures == 0 ? "STORE: ALL PASSED" : "STORE: \(failures) FAILED")
    }

    // MARK: Checks

    private static func checks(_ folder: URL) async {
        check("runs in a sandbox", ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil && NSHomeDirectory().contains("/Library/Containers/"))
        check("the user's home isn't open", (try? FileManager.default.contentsOfDirectory(atPath: KeptFile.home)) == nil && !KeptFile.home.contains("Containers"), KeptFile.home.isEmpty ? "" : "closed")
        check("ids of the widgets are single", Set(DockWidgets.all.map { $0.id }).count == DockWidgets.all.count, "\(DockWidgets.all.count) widgets")
        let ids = Set(DockWidgets.known.map { DockPreset.plain($0.id) }), lost = DockPreset.all.flatMap(\.widgets).filter { !$0.kinds.contains(where: ids.contains) }
        check("every set is complete", lost.isEmpty && DockPreset.all.count == 4, "\(lost.map(\.kinds))")

        // Readers, inside the sandbox.
        let readers: [any SystemReader] = [SystemBattery.shared, SystemAccessories.shared, SystemProcessor.shared, SystemMemory.shared, SystemGraphics.shared, SystemNetworkActivity.shared, SystemDiskActivity.shared,
                                           SystemStorage.shared, SystemVolumes.shared, SystemOutputs.shared, SystemMicrophone.shared, SystemCamera.shared, SystemConnection.shared, SystemVPN.shared, SystemHeat.shared]
        SystemOptions.shared.settings.refresh = 1
        readers.forEach { $0.begin() }
        await pause(3500)
        await SystemBattery.shared.loadHealth()
        check("battery", SystemBattery.shared.reading != nil || SystemBattery.shared.isMissing)
        check("battery health", SystemBattery.shared.isMissing || SystemBattery.shared.health?.capacity != nil)
        check("processor", SystemProcessor.shared.total != nil && !SystemProcessor.shared.cores.isEmpty, "\(SystemProcessor.shared.cores.count) cores")
        check("memory", (SystemMemory.shared.reading?.share ?? 0) > 0)
        check("graphics", SystemGraphics.shared.load != nil)
        check("network", SystemNetworkActivity.shared.speed != nil)
        check("disk", SystemDiskActivity.shared.speed != nil)
        check("storage", (SystemStorage.shared.free ?? 0) > 0)
        check("sound outputs", !SystemOutputs.shared.outputs.isEmpty, "\(SystemOutputs.shared.outputs.count)")
        print("NOTE  cameras in use: \(SystemCamera.shared.isInUse), microphone in use: \(SystemMicrophone.shared.isInUse)")
        check("connection", SystemConnection.shared.isOnline != nil)
        readers.forEach { $0.end() }

        check("a word is looked up", await WordLookup.definition("water") != nil)
        check("apps are found", DockItem(url: URL(filePath: "/System/Applications/Calendar.app"), chosen: false)?.bundleID == "com.apple.iCal")
        DockAppList.shared.start()
        check("open apps are seen", !DockAppList.shared.running.isEmpty)
        DockAppList.shared.stop()
        check("a Shortcut's address is whole", ShortcutsWidget.address("Tea & cake, 2")?.absoluteString.hasPrefix("shortcuts://run-shortcut?name=Tea%20%26%20cake,%202") == true, ShortcutsWidget.address("Tea & cake, 2")?.absoluteString ?? "nil")
        check("nor is an empty one asked for", ShortcutsWidget.address("") == nil)

        check("the bar stays in sight until told otherwise, and out of full-screen apps", DockSettings().behavior.hiding == .never && !DockSettings().behavior.overFullScreen)
        let old = try? JSONDecoder().decode(DockSettings.self, from: Data(#"{"behavior":{"hiding":"smart","showsTrash":true},"hidesMacDock":true,"enabled":true}"#.utf8))
        check("settings it doesn't know cost nothing", old?.enabled == true && old?.behavior.hiding == .never)

        language()
        await files(folder)
    }

    /// One language, whatever the Mac's own is; dates and figures by the Mac's region. Run it with `-AppleLanguages "(fa)" -AppleLocale fa` and with `-AppleLocale de_DE` too.
    private static func language() {
        func isPlain(_ s: String) -> Bool { s.unicodeScalars.allSatisfy { $0.value < 0x0250 || (0x2000...0x206F).contains($0.value) } }
        check("the app is in English only", Set(Bundle.main.localizations + Bundle.main.preferredLocalizations) == ["en"], "\(Bundle.main.localizations)")
        check("it is laid out from the left", NSApp.userInterfaceLayoutDirection == .leftToRight && Store.shared.settings.language.direction == .leftToRight)
        for value in ["system", "another"] {
            let old = Store.decode(Data(#"{"language":"\#(value)","showMenuBarIcon":false,"dock":{"enabled":true,"look":{"order":"\#(value)"}},"island":{"calendar":"\#(value)","enabled":true}}"#.utf8))
            check("settings with the language “\(value)” are read", old?.showMenuBarIcon == false && old?.dock.enabled == true && old?.island.enabled == true && old?.island.calendar == .automatic)
        }
        let day = Date(timeIntervalSince1970: 1_798_113_600), clock = PlacedWidget(kind: "clock"), own = WidgetDates.calendar(clock)
        let written = [WidgetDates.text(day, "EEEEdMMMMy", own), WidgetDates.text(day, "EEEEdMMMMy", WidgetDates.calendar(PlacedWidget(kind: "clock", options: ["calendar": "hijri"]))), IslandDates.long(day), IslandDates.time(day), IslandDates.weekday(day),
                       DockDates.day(day), number(1_234_567), percent(0.42), SystemFormat.duration(9000), SystemFormat.storage(12_345_678), WidgetDates.countdown(65.4, hundredths: true), CalculatorMath.format(1234.5, locale: WidgetDates.language.locale)]
        check("dates and figures are in English", written.allSatisfy(isPlain) && written[0].contains("December") && written[0].contains("2026"), written.joined(separator: " | "))
        for value in ["1.125", "0.125", "1234.5", "1125", "33.333", "-2.5"].compactMap({ Decimal(string: $0) }) {
            let text = CalculatorMath.entry(value, locale: WidgetDates.language.locale)
            check("a result can be used again: \(text)", (try? CalculatorMath.evaluate(text)) == value && abs((ConvertKind.parse(text, slashIsPoint: false) ?? 0) - NSDecimalNumber(decimal: value).doubleValue) < 1e-9)
        }
        for value in ["1.125", "12.375", "1234.5", "2.54", "-0.125"].compactMap({ Decimal(string: $0) }) {
            let text = Typed.copied(CalculatorMath.plain(value))
            check("a copied result is read back: \(text)", (try? CalculatorMath.evaluate(text)) == value && abs((ConvertKind.parse(text, slashIsPoint: false) ?? 0) - NSDecimalNumber(decimal: value).doubleValue) < 1e-9)
        }
        check("both marks are read", ConvertKind.parse("2.5", slashIsPoint: false) == 2.5 && ConvertKind.parse("2,5", slashIsPoint: false) == 2.5)
        check("cities stand in order", SunPlace.cities.map(\.english) == SunPlace.cities.map(\.english).sorted() && SunPlace.cities.count > 50, "\(SunPlace.cities.count)")
        check("emoji are found by name", EmojiList.search("red heart").contains { $0.text == "❤️" } || !EmojiList.search("heart").isEmpty)
    }

    /// The shelf's work and what is kept, with files in a folder that stands for one the user chose.
    private static func files(_ folder: URL) async {
        let place = folder.appending(path: "Kept", directoryHint: .isDirectory), results = folder.appending(path: "Results", directoryHint: .isDirectory), files = FileManager.default
        for f in [place, results] { try? files.removeItem(at: f); try? files.createDirectory(at: f, withIntermediateDirectories: true) }
        let made = IslandCheck.pictures(in: place), before = made.map { try? Data(contentsOf: $0) }
        check("pictures to work with", made.count == 3)
        let changed = try? IslandShelfWork.convert(made[0], to: .jpeg, quality: 0.8, folder: results)
        check("convert", changed.map { files.fileExists(atPath: $0.path(percentEncoded: false)) } == true)
        do { let cut = try await offMain { try IslandShelfWork.removeBackground(made[0], folder: results) }; check("background removed", files.fileExists(atPath: cut.path(percentEncoded: false))) }
        catch IslandShelfWork.Problem.noSubject { print("NOTE Vision found nothing in the drawing") } catch { check("background removed", false, "\(error)") }
        let pdf = try? IslandShelfWork.makePDF([made[0], made[1]], folder: results)
        check("PDF", pdf.flatMap { PDFDocument(url: $0.0) }?.pageCount == 2)
        do {
            let zip = try await IslandShelfWork.compress(made + [made[0]], name: "Archive", folder: results), again = try await IslandShelfWork.compress([made[0]], folder: results)
            let head = (try? Data(contentsOf: zip).prefix(2)) ?? Data()
            check("zip", zip.lastPathComponent == "Archive.zip" && again.lastPathComponent == "figure.zip" && head == Data("PK".utf8), zip.lastPathComponent)
        } catch { check("zip", false, "\(error)") }
        check("the originals are untouched", made.map { try? Data(contentsOf: $0) } == before)
        check("nothing lies around", (try? files.contentsOfDirectory(atPath: files.temporaryDirectory.path(percentEncoded: false)))?.contains { $0.hasPrefix("makista-zip-") } == false)

        // What is kept opens through its bookmark, and closes when it is removed.
        FileAccess.shared.closeAll()
        KeptAccess.start()
        Store.shared.settings.dock.add([place], to: Store.shared.settings.dock.current)
        SharedStore.shared.addToShelf(made)
        DataStore.shared.settings.downloads.folder = PickedFolder(place)
        var frame = PlacedWidget(kind: "photoFrame"); frame.options = ["folder": place.path(percentEncoded: false), "folder.bookmark": KeptFile.bookmark(place)?.base64EncodedString() ?? ""]
        Store.shared.settings.dock.editProfile(Store.shared.settings.dock.current) { $0.widgets.append(frame) }
        check("everything kept has a bookmark", Store.shared.settings.dock.items.last?.bookmark != nil && KeptAccess.all.count == 4 && frame.bookmark("folder") != nil, "\(KeptAccess.all.count)")
        await pause(800)
        check("and is opened", FileAccess.shared.count == KeptAccess.all.count, "\(FileAccess.shared.count) of \(KeptAccess.all.count)")
        let moved = folder.appending(path: "Kept elsewhere", directoryHint: .isDirectory)
        try? files.removeItem(at: moved); try? files.moveItem(at: place, to: moved)
        check("a folder that moved is found", Store.shared.settings.dock.items.last?.url?.lastPathComponent == "Kept elsewhere" && frame.folder("folder").contains("Kept elsewhere"), Store.shared.settings.dock.items.last?.url?.lastPathComponent ?? "nil")
        try? files.moveItem(at: moved, to: place)
        Store.shared.settings.dock.items = []; SharedStore.shared.shelf = []; DataStore.shared.settings.downloads.folder = nil
        Store.shared.settings.dock.editProfile(Store.shared.settings.dock.current) { $0.widgets = [] }
        await pause(13_500)
        check("what was removed is closed", KeptAccess.all.isEmpty && FileAccess.shared.count == 0, "\(FileAccess.shared.count) open")
    }

    /// `keep` writes a bookmark into the container; `reopen`, run from a copy without the test folder's permission, must open it again.
    private static var note: URL { URL(filePath: NSHomeDirectory(), directoryHint: .isDirectory).appending(path: "kept-for-test") }
    private static func keep(_ folder: URL) {
        let place = folder.appending(path: "Reopened", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        try? Data("hello".utf8).write(to: place.appending(path: "inside.txt"))
        let kept = KeptFile.bookmark(place)
        check("a bookmark is made", (try? kept?.write(to: note)) != nil && kept != nil)
        try? Data(place.path(percentEncoded: false).utf8).write(to: note.appendingPathExtension("path"))
    }
    private static func reopen() {
        let path = (try? String(contentsOf: note.appendingPathExtension("path"), encoding: .utf8)) ?? "", inside = path + "/inside.txt"
        check("the folder is closed at first", (try? Data(contentsOf: URL(filePath: inside))) == nil)
        let url = (try? Data(contentsOf: note)).flatMap(KeptFile.find)
        check("its bookmark opens it after a relaunch", url.flatMap { try? Data(contentsOf: $0.appending(path: "inside.txt")) } == Data("hello".utf8), url?.path ?? "nil")
        check("for writing too", url.map { (try? Data("x".utf8).write(to: $0.appending(path: "written.txt"))) != nil } == true)
        FileAccess.shared.closeAll()
        check("and it closes again", (try? Data(contentsOf: URL(filePath: inside))) == nil)
        for f in [note, note.appendingPathExtension("path")] { try? FileManager.default.removeItem(at: f) }
        print(failures == 0 ? "STORE: ALL PASSED" : "STORE: \(failures) FAILED")
    }

    /// Like `reopen`, for a folder on a disk that is connected only while this runs, as with a drive that comes after login.
    private static func late() async {
        let path = (try? String(contentsOf: note.appendingPathExtension("path"), encoding: .utf8)) ?? ""
        guard let kept = try? Data(contentsOf: note), !path.isEmpty else { check("something was kept", false); return }
        var item = DockItem(kind: .folder, path: path, name: "Reopened"); item.bookmark = kept; item.folder.mayRead = true
        KeptAccess.start()
        Store.shared.settings.dock.items = [item]
        await pause(700)
        check("the disk isn't there at first", FileAccess.shared.count == 0 && !FileManager.default.fileExists(atPath: path))
        print("CONNECT THE DISK NOW")
        for _ in 0..<150 where FileAccess.shared.count == 0 { await pause(200) }
        check("its folder is opened when it comes", FileAccess.shared.count == 1)
        let found = item.url.flatMap { try? DockFolderContents.read($0, showsHidden: false) }
        check("and can be read", found?.items.contains { $0.name == "inside.txt" } == true, "\(found?.items.count ?? -1)")
        FileAccess.shared.closeAll()
        print(failures == 0 ? "STORE: ALL PASSED" : "STORE: \(failures) FAILED")
    }

    // MARK: Pictures

    static func draw(_ view: some View, _ w: CGFloat, _ h: CGFloat, dark: Bool = false, wait: Int = 900, _ folder: URL, _ name: String) async {
        let language = Store.shared.settings.language
        let window = NSWindow(contentRect: NSRect(x: -9000, y: -9000, width: w, height: h), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: view.frame(width: w, height: h).environment(\.layoutDirection, language.direction).environment(\.locale, language.locale))
        host.sizingOptions = []
        window.contentView = host
        window.orderFrontRegardless()
        await pause(wait)
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: name + ".png"))
        }
        window.close()
    }

    /// The real window on every page, with the guide in its corner.
    private static func pages(_ folder: URL) async {
        guard let delegate = NSApp.delegate as? AppDelegate else { return }
        Store.shared.settings.dock.enabled = true
        Store.shared.settings.guide.hasToured = true
        let w = delegate.makeWindow()
        w.setFrame(NSRect(x: -4000, y: 0, width: 980, height: 680), display: true)
        w.orderFrontRegardless()
        for page in Page.allCases {
            Navigation.shared.page = page
            await pause(800)
            let content = w.contentView!, frame = content.superview!, tall = content.subviews.map(\.frame.height).max() ?? 0
            check("\(page) fits", tall <= content.bounds.height + 1)
            if let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) {
                frame.cacheDisplay(in: frame.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "window-\(page)-en.png"))
            }
        }
        w.close()
        for tab in DockPage.Tab.allCases { await draw(DockPage(settings: .constant(sample()), tab: tab).background(Color(nsColor: .windowBackgroundColor)), 760, 1500, folder, "bar-page-\(tab)-en") }
        for tab in SourcesPage.Tab.allCases { await draw(SourcesPage(tab: tab).background(Color(nsColor: .windowBackgroundColor)), 780, 1500, folder, "sources-\(tab)-en") }
    }

    static func sample() -> DockSettings {
        var s = DockSettings()
        s.hasImported = true; s.enabled = true
        s.items = ["Calendar", "Notes", "System Settings"].compactMap { DockItem(url: URL(filePath: "/System/Applications/\($0).app"), chosen: false) }
        s.behavior.showsRunning = false
        if var f = DockItem(url: URL(filePath: "/System/Applications/Utilities"), chosen: true) { f.name = "Utilities"; s.items.append(f) }
        s.profiles[0].widgets = [PlacedWidget(kind: "clock", options: ["style": "analog"]), PlacedWidget(kind: "progress", size: .wide), PlacedWidget(kind: "battery", size: .wide), PlacedWidget(kind: "note")]
        return s
    }

    struct BarView: View {
        let settings: DockSettings, size: CGSize
        var hovered: Int?
        @State private var model = DockModel()
        var body: some View {
            DockBarView(model: model).frame(width: size.width, height: size.height).environment(\.layoutDirection, .leftToRight)
                .onAppear {
                    model.settings = settings; model.profileID = settings.current; model.canvas = size
                    if let hovered { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { let l = model.layout(); if l.tiles.count > hovered { let r = model.tileRect(l.tiles[hovered], l); model.pointer = CGPoint(x: r.midX, y: r.midY) } } }
                }
        }
    }

    private static func bar(_ folder: URL) async {
        DockAppList.shared.start()
        let back = LinearGradient(colors: [.teal, .indigo.opacity(0.7), .orange.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing), size = CGSize(width: 1100, height: 150)
        var one = sample(); one.look.arrangement = .oneBar; one.look.hover = .magnify
        var side = sample(); side.look.edge = .left
        for dark in [false, true] {
            await draw(VStack(spacing: 6) { BarView(settings: sample(), size: size, hovered: 2).background(back); BarView(settings: one, size: size, hovered: 3).background(back); BarView(settings: side, size: CGSize(width: 1100, height: 620)).background(back) },
                       1100, 940, dark: dark, wait: 1500, folder, "bar-\(dark ? "dark" : "light")-en")
        }
        // The real stage, far outside the screen: it comes, goes and answers.
        let controller = DockController.shared
        controller.settings = sample()
        if let screen = NSScreen.screens.first {
            let stage = DockStage(display: "test", screen: screen)
            stage.testArea = CGRect(x: -9000, y: -9000, width: 1200, height: 800)
            stage.update(controller.settings, profile: controller.settings.current, screen: screen); stage.see(); await pause(300)
            check("the bar is shown", stage.presence.isShown && stage.panel.isVisible && stage.panel.frame.minX < -7000, "\(stage.panel.frame)")
            check("a menu names no missing part", !DockMenus.app(stage, item: controller.settings.items[0], app: nil).items.map(\.title).contains { ["Quit", "Hide"].contains($0) })
            controller.settings.behavior.hiding = .always
            stage.update(controller.settings, profile: controller.settings.current, screen: screen); stage.see(); await pause(700)
            check("it hides when told to", !stage.presence.isShown && !stage.panel.isVisible)
            stage.toggle(); await pause(200)
            check("the shortcut brings it back", stage.presence.isShown && stage.panel.isVisible)
            stage.close()
        }
        DockAppList.shared.stop()
    }

    private static func cards(_ folder: URL) async {
        let place = folder.appending(path: "Papers", directoryHint: .isDirectory)
        _ = IslandCheck.pictures(in: place)
        try? Data("Name,Amount\nTea,3\n".utf8).write(to: place.appending(path: "Budget.csv"))
        func card(_ v: some View) -> some View { v.fixedSize().modifier(DockCardGlass()).background(.regularMaterial, in: .rect(cornerRadius: 22)) }
        guard let item = DockItem(url: place, chosen: true) else { check("the folder can be kept", false); return }
        var days = item; days.folder.layout = .days
        var closed = item; closed.folder.mayRead = false
        var gone = item; gone.path = "/no/where"; gone.bookmark = nil
        await draw(HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 14) { card(DockFolderCard(item: item, profile: UUID())); card(DockFolderCard(item: closed, profile: UUID())) }
            VStack(spacing: 14) { card(DockFolderCard(item: days, profile: UUID())); card(DockFolderCard(item: gone, profile: UUID())) }
        }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Color(nsColor: .systemGray).opacity(0.3)), 900, 760, wait: 1800, folder, "cards-en")
    }
}
#endif
