#if DEBUG
import AVFoundation
import EventKit
import MakistaKit
import SwiftUI

/// Pictures of every face and card, drawn in a window that is never on a display. This copy only.
@MainActor enum WidgetShots {
    static var dir = URL(filePath: "/")
    static let env = ProcessInfo.processInfo.environment

    static func run(_ folder: String) async {
        setlinebuf(stdout)
        dir = URL(filePath: folder)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard Store.folder.path.contains("MakistaTest") else { print("NOT A TEST FOLDER"); return }
        #if !APPSTORE
        if env["MK_WIDGETS"] == "check" { await WidgetChecks.run(); return }
        #endif
        // Never the user's own camera or calendar, even if this copy may use them.
        var skip: Set<String> = []
        if AVCaptureDevice.authorizationStatus(for: .video) == .authorized { skip.insert("mirror") }
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess { skip.insert("upNext") }
        if !skip.isEmpty { print("SKIPPED", skip) }
        let seeded = env["MK_SEED"] == "1"
        var options: [String: [String: String]] = [:]
        if seeded { options = await seed() } else {
            #if !APPSTORE
            DataStore.shared.settings.usage.codexFolder = Store.folder.appending(path: "none").path
            #endif
        }
        let only = env["MK_ONLY"]?.split(separator: ",").map(String.init)
        let kinds = DockWidgets.all.filter { !skip.contains($0.id) && only?.contains($0.id) != false }
        func placed(_ k: any DockWidget.Type, _ size: WidgetSize) -> PlacedWidget { PlacedWidget(id: ids[k.id] ?? UUID(), kind: k.id, size: size, options: options[k.id] ?? [:]) }
        for language in AppLanguage.written.reversed() {
            AppLanguage.use(language)
            let tag = "\(seeded ? "full" : "empty")-\(pick("english", "persian"))"
            if env["MK_FACES"] != "0" {
                await render(Sheet(columns: 3, items: kinds.map { k in AnyView(HStack(spacing: 8) {
                    Text(k.title).font(.caption).frame(width: 90, alignment: .leading)
                    ForEach([60.0, 26], id: \.self) { h in
                        ForEach(k.sizes, id: \.self) { s in plate(face(k, placed(k, s), h), h * 0.24) }
                    }
                }.frame(width: 470, alignment: .leading)) }), "faces-\(tag)", wait: 3)
            }
            let size = 13
            for start in stride(from: 0, to: kinds.count, by: size) {
                await render(Sheet(columns: 5, items: kinds[start..<min(start + size, kinds.count)].map { k in AnyView(plate(card(k, placed(k, .wide)), 20)) }), "cards\(start / size + 1)-\(tag)", wait: 2.5)
            }
        }
        print("DONE")
    }
    static let ids: [String: UUID] = Dictionary(uniqueKeysWithValues: DockWidgets.all.map { ($0.id, UUID()) })
    static func face<W: DockWidget>(_ k: W.Type, _ w: PlacedWidget, _ h: CGFloat) -> AnyView { AnyView(k.face(w, height: h)) }
    static func card<W: DockWidget>(_ k: W.Type, _ w: PlacedWidget) -> AnyView { AnyView(k.card(w)) }
    static func plate(_ v: some View, _ r: CGFloat) -> some View { v.fixedSize().background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: r, style: .continuous)).clipShape(.rect(cornerRadius: r, style: .continuous)) }

    struct Sheet: View {
        let columns: Int, items: [AnyView]
        var body: some View {
            HStack(alignment: .top, spacing: 12) {
                ForEach(0..<columns, id: \.self) { c in
                    VStack(spacing: 10) { ForEach(Array(items.enumerated()).filter { $0.offset % columns == c }, id: \.offset) { $0.element } }
                }
            }.padding(12).background(Color(nsColor: .systemGray).opacity(0.35))
        }
    }

    static func render(_ view: some View, _ name: String, wait: Double) async {
        let language = Store.shared.settings.language
        let host = NSHostingView(rootView: view.fixedSize().environment(\.layoutDirection, language.direction).environment(\.locale, language.locale))
        let window = NSWindow(contentRect: NSRect(x: -9000, y: 0, width: 1700, height: 1200), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        if env["MK_LIGHT"] == "1" { window.appearance = NSAppearance(named: .aqua) }
        window.contentView = host
        window.orderFrontRegardless()
        try? await Task.sleep(for: .seconds(wait))
        let size = host.fittingSize
        window.setContentSize(size); host.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(500))
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appending(path: name + ".png"))
            print(name, rep.pixelsWide, rep.pixelsHigh)
        }
        window.close()
    }

    /// Puts text into the fields of this off-screen window by calling them, without any input event.
    static func type(in root: NSView, _ window: NSWindow) {
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        let texts = [pick("Type a word", "واژه را"): "granite", "1766500000": "1766500000", pick("Search, such as", "جستجو، مثلاً"): pick("heart", "قلب")]
        for field in all(root).compactMap({ $0 as? NSTextField }) where field.isEditable {
            let hint = field.placeholderAttributedString?.string ?? field.placeholderString ?? ""
            guard let text = texts.first(where: { hint.contains($0.key) })?.value else { continue }
            window.makeFirstResponder(field)
            (field.currentEditor() as? NSTextView)?.insertText(text, replacementRange: NSRange(location: 0, length: 0))
            field.currentEditor()?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        }
        for view in all(root).compactMap({ $0 as? NSTextView }) where !view.isFieldEditor && view.isEditable && view.string.isEmpty {
            window.makeFirstResponder(view); view.insertText("  one   line \n  another line  ", replacementRange: NSRange(location: 0, length: 0)); break
        }
        window.makeFirstResponder(nil)
    }

    /// Invented contents, in the temporary folder only.
    static func seed() async -> [String: [String: String]] {
        let s = SharedStore.shared, folder = Store.folder.appending(path: "Sample", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #if APPSTORE
        let extra = ["This week’s shopping\nBread and cheese\nCoffee", "Book the train", "Spring"]
        #else
        let extra = ["خرید هفته\nنان و پنیر\nقهوه", "رزرو بلیت قطار", "سفر تابستان"]
        #endif
        s.notes = [Note(text: "Ideas for the talk\nStart with the short demo\nKeep the slides plain", modified: .now.addingTimeInterval(-400)), Note(text: extra[0], modified: .now.addingTimeInterval(-90))]
        s.todos = ["Send the invoice", extra[1], "Water the plants, and check whether the balcony ones need new soil this month"].map { ToDo(text: $0) }
        s.todos[0].isDone = true
        s.countdowns = [Countdown(title: extra[2], date: .now.addingTimeInterval(86 * 86_400), symbol: "gift"), Countdown(title: "Trip to Lisbon", date: .now.addingTimeInterval(19 * 86_400), symbol: "airplane")]
        s.timers = [RunningTimer(label: "Tea", duration: 260), RunningTimer(duration: 4000)]
        s.stopwatch = Stopwatch(); s.stopwatch.toggle(); s.stopwatch.lap()
        s.colors = [("#3478F6"), "#FF9500", "#34C759", "#AF52DE", "#1C1C1E", "#FFD60A"].compactMap { SharedColor(hex: $0) }
        s.awake = nil
        let mem = WidgetMemory.shared
        mem.saved.cities = ["Istanbul", "London", "Tokyo", "Los Angeles"].compactMap { name in SunPlace.cities.first { $0.english == name }?.id }
        mem.saved.emojis = ["🎉", "❤️", "👍", "☕️", "🌙"]; mem.saved.words = ["serendipity", "apple", "granite"]
        if let id = ids["counter"] { mem.saved.counters[id.uuidString] = 37 }
        var pictures: [URL] = []
        for (i, c) in [NSColor.systemTeal, .systemOrange, .systemPurple].enumerated() {
            let image = NSImage(size: NSSize(width: 600, height: 400), flipped: false) { r in NSGradient(starting: c, ending: .white)?.draw(in: r, angle: 60); return true }
            let url = folder.appending(path: "Picture \(i + 1).png")
            if let tiff = image.tiffRepresentation { try? NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])?.write(to: url) }
            pictures.append(url)
        }
        let text = folder.appending(path: "A rather long file name for the shelf.txt")
        try? Data("Hello".utf8).write(to: text)
        s.shelf = []; s.addToShelf(pictures + [text])
        #if !APPSTORE
        // A Codex session in the shape the tool writes.
        let codex = folder.appending(path: "codex/sessions/2026/12/24", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: codex, withIntermediateDirectories: true)
        let now = Date.now.timeIntervalSince1970, stamp = Date.now.formatted(.iso8601)
        let line = #"{"timestamp":"\#(stamp)","type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":42.0,"window_minutes":300,"resets_at":\#(Int(now) + 7200)},"secondary":{"used_percent":86.0,"window_minutes":10080,"resets_at":\#(Int(now) + 300_000)}}}}"# + "\n"
        try? Data(line.utf8).write(to: codex.appending(path: "rollout-2026-12-24T10-00-00-sample.jsonl"))
        DataStore.shared.settings.usage.codexFolder = folder.appending(path: "codex").path
        let repo = folder.appending(path: "sample-project", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        try? Data("a\n".utf8).write(to: repo.appending(path: "readme.txt"))
        for a in [["init", "-b", "main"], ["add", "."], ["-c", "user.name=Sample", "-c", "user.email=s@example.com", "commit", "-m", "First"]] { _ = try? await ToolRunner.run("/usr/bin/git", ["-C", repo.path] + a, timeout: 10) }
        try? Data("b\n".utf8).write(to: repo.appending(path: "readme.txt")); try? Data("c\n".utf8).write(to: repo.appending(path: "new.txt"))
        DataStore.shared.settings.git.folders = [PickedFolder(repo)]
        #endif
        // Port 9 on this Mac answers nobody, so this one is down.
        DataStore.shared.settings.endpoints = [Endpoint(name: "Local API", address: "http://127.0.0.1:9/health")]
        FrontAppTime.shared.isOn = true
        let calc = CalculatorState.of(PlacedWidget(id: ids["calculator"] ?? UUID(), kind: "calculator"))
        calc.last = 1234.5; calc.text = "1,200 + 34.5"; calc.history = [(id: 1, sum: "1,200 + 34.5", result: 1234.5)]
        return ["photoFrame": ["folder": folder.path], "qrCode": ["text": "https://example.com/hello"], "counter": ["name": "Glasses of water", "goal": "50"], "clock": ["style": "analog", "seconds": "true"], "screenTime": ["limit": "2"]]
    }
}
#endif
