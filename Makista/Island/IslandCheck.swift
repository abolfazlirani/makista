#if DEBUG
import AppKit
import MakistaKit
import SwiftUI

/// Draws every part of the Island into pictures, off the screen, with made-up content that exists only here.
/// `Makista --snapshot <folder> --island apps|clipboard|pills|page|store|work|shell`
@MainActor enum IslandCheck {
    static var failures = 0
    static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        print((ok ? "PASS " : "FAIL ") + name + (detail.isEmpty || ok ? "" : " — " + detail)); fflush(stdout)
        if !ok { failures += 1 }
    }
    static func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }

    static func run(_ part: String, _ folder: String) async {
        #if !APPSTORE
        Task { try? await Task.sleep(for: .seconds(55)); print("FAIL took too long"); fflush(stdout); exit(2) }
        #endif
        let dir = URL(filePath: folder)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // The test folder outlives a run. With the clipboard history left on there, the next run would watch the user's own clipboard.
        DataStore.shared.settings = DataSettings()
        switch part {
        case "home": print(URL.homeDirectory.path, NSHomeDirectory(), URL.temporaryDirectory.path, Store.folder.path)
        #if !APPSTORE
        case "store": await checkStore()
        case "work": await checkWork(dir)
        case "shell": checkScreen(); checkModel(); await checkLive(); await checkShell(dir)
        #endif
        default:
            // The AI Usage tab reads tools' files in the home folder. A test must never read the user's.
            // Set CFFIXED_USER_HOME to an empty folder.
            guard let real = getpwuid(getuid())?.pointee.pw_dir.map({ String(cString: $0) }), URL.homeDirectory.path != real, NSHomeDirectory() != real else { check("runs in a home of its own", false); return }
            for language in AppLanguage.written {
                AppLanguage.use(language)
                switch part {
                case "apps": await apps(dir, language)
                case "clipboard": await clipboard(dir, language)
                case "pills": await pills(dir, language)
                default: await page(dir, language)
                }
            }
        }
        DataStore.shared.settings = DataSettings()
        DataStore.shared.flush()
        print("DONE, \(failures) failed")
    }

    // MARK: Pictures

    static func render(_ view: some View, _ w: CGFloat, _ h: CGFloat, wait: Int = 350) async -> NSBitmapImageRep? {
        let language = Store.shared.settings.language
        let window = NSWindow(contentRect: NSRect(x: -9000, y: 0, width: w, height: h), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = NSHostingView(rootView: view.frame(width: w, height: h).background(Color(nsColor: .windowBackgroundColor))
            .environment(\.layoutDirection, language.direction).environment(\.locale, language.locale))
        content.sizingOptions = []
        window.contentView = content
        window.orderFrontRegardless()
        await pause(wait)
        let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds)
        if let rep { content.cacheDisplay(in: content.bounds, to: rep) }
        window.contentView = nil
        window.close()
        return rep
    }
    /// Several pictures on one sheet.
    static func sheet(_ reps: [NSBitmapImageRep], columns: Int, _ dir: URL, _ name: String) {
        guard let first = reps.first else { return }
        let w = first.size.width + 8, h = (reps.map(\.size.height).max() ?? 0) + 8, rows = (reps.count + columns - 1) / columns
        guard let sheet = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w) * columns, pixelsHigh: Int(h) * rows, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: sheet) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        for (i, rep) in reps.enumerated() { rep.draw(in: NSRect(x: CGFloat(i % columns) * w, y: CGFloat(rows - 1 - i / columns) * h, width: rep.size.width, height: rep.size.height)) }
        NSGraphicsContext.restoreGraphicsState()
        try? sheet.representation(using: .png, properties: [:])?.write(to: dir.appending(path: name + ".png"))
    }

    /// The open Island on `app`, exactly as its panel draws it, or with `content` in the place of the app.
    static func open(_ app: IslandApp, _ settings: IslandSettings = IslandSettings(), content: AnyView? = nil, wait: Int = 350) async -> NSBitmapImageRep? {
        IslandController.shared.settings = settings
        IslandController.shared.model.app = app
        let place = IslandPlace(display: 0)
        place.metrics = IslandMetrics(preview: 640, settings: settings)
        place.isOpen = true
        let size = place.metrics.open
        return await render(ZStack(alignment: .top) {
            LinearGradient(colors: [.indigo, .teal], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let content {
                content.padding(.horizontal, 16).padding(.top, 34).padding(.bottom, 44).frame(width: size.width, height: size.height).font(.system(size: 13)).background(.black).environment(\.colorScheme, .dark)
            } else { IslandRoot(place: place) }
        }, 640, size.height + 20, wait: wait)
    }

    static func seed() {
        let store = SharedStore.shared
        store.notes = [Note(text: pick("Shopping\nBread and cheese\nTea", "فهرست خرید\nنان و پنیر\nچای")), Note(text: pick("Idea for the next chapter", "ایده برای فصل بعد"))]
        store.colors = [(0.9, 0.3, 0.2), (0.2, 0.5, 0.9), (0.95, 0.8, 0.3), (0.1, 0.1, 0.1)].map { SharedColor(red: $0.0, green: $0.1, blue: $0.2) }
        var paused = RunningTimer(label: pick("Tea", "چای"), duration: 240)
        paused.pause()
        store.timers = [RunningTimer(label: "", duration: 1500), paused]
    }
    static func track() -> PlayingTrack {
        PlayingTrack(player: .music, state: .playing, title: pick("Test Song", "آهنگ آزمایشی"), artist: pick("Test Artist", "خوانندهٔ آزمایشی"), album: pick("Test Album", "آلبوم"), duration: 245, position: 83, sampled: .now, trackID: "1")
    }
    static func events() -> [UpcomingEvent] {
        func event(_ id: String, _ title: String, _ start: Double, _ length: Double, _ color: String, link: Bool = false, allDay: Bool = false) -> UpcomingEvent {
            UpcomingEvent(id: id, itemID: id, title: title, start: .now.addingTimeInterval(start * 60), end: .now.addingTimeInterval((start + length) * 60), isAllDay: allDay, calendar: "Test", calendarID: "1", color: color, location: pick("Room 2", "اتاق دو"), joinLink: link ? URL(string: "https://meet.jit.si/test") : nil)
        }
        return [event("1", pick("Weekly meeting", "جلسهٔ هفتگی"), 8, 30, "#34C759", link: true), event("2", pick("Lunch", "ناهار"), 95, 60, "#FF9500"), event("3", pick("Class", "کلاس"), 1700, 90, "#0A84FF")]
    }

    private static func apps(_ dir: URL, _ language: AppLanguage) async {
        guard !DataStore.shared.settings.clipboard.isOn else { check("the clipboard history is off", false); return }
        SharedStore.shared.notes = []; SharedStore.shared.colors = []; SharedStore.shared.timers = []; SharedStore.shared.shelf = []; SharedStore.shared.awake = nil
        var empty: [NSBitmapImageRep] = []
        for app in IslandApp.allCases { if let rep = await open(app, wait: app == .stats ? 2300 : 300) { empty.append(rep) } }
        for (i, start) in stride(from: 0, to: empty.count, by: 6).enumerated() { sheet(Array(empty[start..<min(start + 6, empty.count)]), columns: 2, dir, "apps-\(i)-\(pick("english", "persian"))") }

        seed()
        var full: [NSBitmapImageRep] = []
        func add(_ rep: NSBitmapImageRep?) { if let rep { full.append(rep) } }
        for app in [IslandApp.timer, .notes, .color] { add(await open(app)) }
        SharedStore.shared.deleteNote(SharedStore.shared.notes[0].id)
        add(await open(.notes))
        SharedStore.shared.restoreNote()
        let files = pictures(in: dir.appending(path: "files"))
        SharedStore.shared.addToShelf(files)
        add(await open(.shelf, wait: 900))
        SharedStore.shared.takeOffShelf([SharedStore.shared.shelf[1].id])
        add(await open(.shelf, wait: 900))
        SharedStore.shared.restoreShelf()
        SharedStore.shared.shelf = []
        add(await open(.nowPlaying, content: AnyView(IslandPlayer(track: track()))))
        add(await open(.upNext, content: AnyView(IslandAgenda(events: events(), now: .now))))
        sheet(full, columns: 2, dir, "full-0-\(pick("english", "persian"))")
        full = []
        #if !APPSTORE
        let lines = (0..<9).map { LyricLine(id: $0, time: Double($0) * 20 + 3, text: pick("Made-up line number \($0 + 1)", "سطر آزمایشی شمارهٔ \(number($0 + 1))")) }
        add(await open(.lyrics, content: AnyView(IslandLyricLines(track: track(), lyrics: Lyrics(lines: lines), lead: 0))))
        #endif
        add(await open(.home, content: AnyView(HStack(spacing: 10) { IslandMiniTrack(track: track()).islandCard(); IslandEventRow(event: events()[0], now: .now).islandCard() })))
        DataStore.shared.settings.downloads.folder = PickedFolder(dir.appending(path: "files"))
        add(await open(.downloads, wait: 700))
        DataStore.shared.settings.downloads.folder = nil
        var glass = IslandSettings()
        glass.look = .glass; glass.gap = 6; glass.width = 500; glass.height = 200
        add(await open(.battery, glass))
        sheet(full, columns: 2, dir, "full-1-\(pick("english", "persian"))")
    }

    /// Uses a clipboard of its own, never the user's.
    private static func clipboard(_ dir: URL, _ language: AppLanguage) async {
        let board = NSPasteboard(name: NSPasteboard.Name("app.makista.island.check")), data = ClipboardData(board: board)
        DataStore.shared.settings.clipboard.isOn = true
        for text in ["https://example.com/page", pick("A made-up piece of text", "یک متن آزمایشی"), "let x = 1"] {
            board.clearContents(); board.setString(text, forType: .string); await pause(1300)
        }
        check("the clipboard list filled", data.items.count == 3, "\(data.items.count), \(data.access)")
        if let first = data.items.last { data.togglePin(first) }
        if let rep = await open(.clipboard, content: AnyView(IslandClipboard(data: data))) { sheet([rep], columns: 1, dir, "clipboard-\(pick("english", "persian"))") }
        DataStore.shared.settings.clipboard.isOn = false
        board.releaseGlobally()
    }

    private static func pills(_ dir: URL, _ language: AppLanguage) async {
        var settings = IslandSettings()
        var faces: [(String, IslandFace, IslandSettings, CGFloat?)] = []
        func add(_ name: String, _ face: IslandFace, notch: CGFloat? = nil) { faces.append((name, face, settings, notch)) }
        let timer = RunningTimer(label: "", duration: 1500), event = events()[0], song = track()
        let download = DownloadItem(url: URL(filePath: "/tmp/x"), name: "x.zip", size: 1, added: .now, kind: "", isFolder: false, isPartial: true, progress: 0.42)
        add("quiet", IslandFace()); add("quiet, notch", IslandFace(), notch: 180)
        add("timer + media", IslandFace(main: .timer(timer), second: .media(song)))
        add("timer, notch", IslandFace(main: .timer(timer), dots: [IslandDot(sign: .camera, tint: .green)]), notch: 180)
        add("event", IslandFace(main: .event(event))); add("download", IslandFace(main: .download(download)))
        add("media", IslandFace(main: .media(song))); add("media, title", IslandFace(main: .media(song), showsMediaTitle: true, line: pick("A made-up line", "سطر آزمایشی")))
        add("charging", IslandFace(main: .charging(0.64), dots: [IslandDot(sign: .microphone, tint: .orange), IslandDot(sign: .recorder, tint: .red)]))
        for sign in IslandSign.allCases {
            IslandExample.shared.show(sign, settings)
            guard let notice = IslandExample.shared.notice else { check("example for \(sign)", false); continue }
            add("\(sign)", IslandFace(notice: notice))
            if sign == .volume || sign == .camera { add("\(sign), sentence", IslandFace(notice: notice, line: notice.sentence)) }
        }
        for words in [pick("Ding! Time for “Tea”.", "دینگ! وقت «چای» است."), pick("I’m getting sleepy… only 18% left. Shall we plug in?", "دارد خوابم می‌برد… فقط ۱۸٪ مانده. به برق بزنیم؟"),
                      pick("“Quarterly report f…al version.pdf” has arrived!", "«گزارش نهایی سه‌ماهه…نسخهٔ آخر.pdf» رسید!")] {
            for notch in [nil, 180.0] as [CGFloat?] {
                let face = IslandFace(notice: IslandNotice(source: .live(.timer), symbol: "bell.fill", tint: .orange, short: pick("Time’s up", "وقت تمام"), sentence: words), speech: IslandSpeech(words: words))
                add("Makista", face, notch: notch)
                let size = IslandSize.of(face, notch: notch, settings: settings, height: 28)
                check("room for Makista", size.line == 70 && size.width >= 250 && size.width <= max(400, (notch ?? 0) + 200), "\(size.width)")
            }
        }
        settings.look = .glass; settings.gap = 5
        add("glass", IslandFace(main: .timer(timer)))
        let view = VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(faces.enumerated()), id: \.offset) { _, item in
                let size = IslandSize.of(item.1, notch: item.3, settings: item.2, height: 28)
                HStack(spacing: 20) {
                    Text(verbatim: item.0).font(.system(size: 11)).frame(width: 130)
                    IslandPill(face: item.1, size: size, height: 28).frame(width: size.total.width, height: size.total.height)
                        .background { IslandShape(corner: item.2.gap > 0 ? 14 : 12, isAttached: item.2.gap == 0).fill(.black) }.environment(\.colorScheme, .dark)
                }
                .frame(height: max(56, size.total.height + 8), alignment: .top)
            }
        }
        if let rep = await render(view.padding(10), 640, CGFloat(faces.count) * 56 + 20 + 6 * 52) { sheet([rep], columns: 1, dir, "pills-\(pick("english", "persian"))") }
    }

    private static func page(_ dir: URL, _ language: AppLanguage) async {
        seed()
        for tab in IslandPage.Tab.allCases {
            let height: CGFloat = switch tab { case .pill: 1250; case .apps: 2150; case .signs: 2250; case .options: 1950 }
            if let rep = await render(IslandPage(settings: .constant(IslandSettings()), tab: tab), 780, height, wait: 700) { sheet([rep], columns: 1, dir, "page-\(tab)-\(pick("english", "persian"))") }
        }
        if let rep = await render(IslandPreview(settings: IslandSettings(), isOpen: true), 780, 330, wait: 700) { sheet([rep], columns: 1, dir, "preview-open-\(pick("english", "persian"))") }
    }

    /// Pictures made here: a dark figure on a plain ground, a see-through one, and a text file.
    static func pictures(in folder: URL) -> [URL] {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func draw(_ name: String, clear: Bool) -> URL? {
            guard let c = CGContext(data: nil, width: 640, height: 480, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            if !clear { c.setFillColor(CGColor(red: 0.75, green: 0.87, blue: 0.95, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 640, height: 480)) }
            c.setFillColor(CGColor(red: 0.8, green: 0.25, blue: 0.1, alpha: 1)); c.fillEllipse(in: CGRect(x: 220, y: 230, width: 200, height: 200))
            c.fill(CGRect(x: 180, y: 40, width: 280, height: 210))
            c.setFillColor(CGColor(gray: 0.1, alpha: 1)); c.fillEllipse(in: CGRect(x: 265, y: 330, width: 30, height: 30)); c.fillEllipse(in: CGRect(x: 345, y: 330, width: 30, height: 30))
            let url = folder.appending(path: name)
            guard let image = c.makeImage(), let target = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(target, image, nil)
            return CGImageDestinationFinalize(target) ? url : nil
        }
        #if APPSTORE
        let text = folder.appending(path: "Note.txt")
        #else
        let text = folder.appending(path: "یادداشت.txt")
        #endif
        try? Data(pick("Hello", "سلام").utf8).write(to: text)
        return [draw("figure.png", clear: false), draw("clear.png", clear: true), text].compactMap { $0 }
    }
}
#endif
