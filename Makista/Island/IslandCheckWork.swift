#if DEBUG
import AppKit
import ImageIO
import MakistaKit
import PDFKit

extension IslandCheck {
    // MARK: The terminal's parser

    /// What programs really send, written out by hand, and what the grid has to look like afterwards.
    static func checkScreen() {
        func screen(_ text: String, _ columns: Int = 20, _ rows: Int = 5) -> IslandTerminalScreen { var s = IslandTerminalScreen(columns: columns, rows: rows); s.feed(Array(text.utf8)); return s }
        func row(_ s: IslandTerminalScreen, _ i: Int) -> String { IslandTerminalScreen.text(s.lines[i]) }
        let e = "\u{1B}["
        var s = screen("one\r\ntwo\r\n")
        check("lines", row(s, 0) == "one" && row(s, 1) == "two" && s.cursor.row == 2 && s.cursor.column == 0)
        s = screen("\(e)1;31mred\(e)0m \(e)38;5;208mo\(e)38;2;1;2;3mt\(e)38:2::4:5:6mc\(e)48;5;17;4mb")
        let c = s.lines[0].cells
        check("colours", c[0].style.ink == .indexed(1) && c[0].style.bold && c[3].style == .init() && c[4].style.ink == .indexed(208) && c[5].style.ink == .rgb(1, 2, 3) && c[6].style.ink == .rgb(4, 5, 6) && c[7].style.paper == .indexed(17) && c[7].style.underline)
        s = screen("\(e)97;101mx\(e)39;49my\(e)7mz\(e)27mw")
        check("bright colours and inverse", s.lines[0].cells[0].style.ink == .indexed(15) && s.lines[0].cells[0].style.paper == .indexed(9) && s.lines[0].cells[1].style == .init() && s.lines[0].cells[2].style.inverse && !s.lines[0].cells[3].style.inverse)
        s = screen("abcdef\(e)3D\(e)KX\(e)2;5HY\(e)AZ\(e)GQ")
        check("cursor moves and erase", row(s, 0) == "QbcX Z" && row(s, 1) == "    Y", "\(row(s, 0))|\(row(s, 1))")
        s = screen("aaaa\r\nbbbb\r\ncccc\(e)2;3H\(e)1J")
        check("erase upwards", row(s, 0) == "" && row(s, 1) == "   b" && row(s, 2) == "cccc")
        s = screen("aaaa\r\nbbbb\r\ncccc\(e)2;3H\(e)J")
        check("erase downwards", row(s, 0) == "aaaa" && row(s, 1) == "bb" && row(s, 2) == "")
        s = screen("1\r\n2\r\n3\r\n4\r\n5\r\n6\r\n7")
        check("scrolling keeps history", s.history.map(IslandTerminalScreen.text) == ["1", "2"] && row(s, 4) == "7" && s.pushed == 2)
        s = screen("1\r\n2\r\n3\r\n4\r\n5\(e)2;4r\(e)4;1H\n")
        check("a scroll region moves only itself", (0..<5).map { row(s, $0) } == ["1", "3", "4", "", "5"] && s.history.isEmpty, "\((0..<5).map { row(s, $0) })")
        s = screen("1\r\n2\r\n3\(e)1;1H\u{1B}M\(e)3;1H\(e)L")
        check("reverse line feed and insert line", (0..<5).map { row(s, $0) } == ["", "1", "", "2", "3"], "\((0..<5).map { row(s, $0) })")
        s = screen("abcdef\(e)1;2H\(e)2P\(e)1;3H\(e)2@")
        check("delete and insert characters", row(s, 0) == "ad  ef", row(s, 0))
        s = screen("0123456789abc", 10, 3)
        check("wrapping", row(s, 0) == "0123456789" && s.lines[0].wraps && row(s, 1) == "abc")
        s = screen("0123456789\r\nx", 10, 3)
        check("a full line doesn’t wrap twice", row(s, 1) == "x" && !s.lines[0].wraps)
        s = screen("shell\(e)?1049h\(e)HVIM\(e)?25l")
        check("full-screen programs get their own screen", s.isAlternate && row(s, 0) == "VIM" && !s.isCursorVisible)
        s.feed(Array("\(e)?25h\(e)?1049l$".utf8))
        check("and give the old one back", !s.isAlternate && row(s, 0) == "shell$" && s.isCursorVisible, row(s, 0))
        s = screen("سلام 日本 e\u{301} 👍!")
        check("Persian, wide letters, marks and emoji", row(s, 0) == "سلام 日本 e\u{301} 👍!" && s.lines[0].cells[5].isWide && s.cursor.column == 15, "\(row(s, 0)) \(s.cursor.column)")
        s = IslandTerminalScreen(columns: 20, rows: 2)
        for byte in "سلام".utf8 { s.feed([byte]) }
        check("letters cut between two reads", row(s, 0) == "سلام")
        s = screen("a\u{1B}]0;My title\u{07}b\u{1B}]52;c;c2VjcmV0\u{1B}\\c\u{1B}Pq#0;1;2\u{1B}\\d")
        check("titles are read, clipboard requests and pictures dropped", s.title == "My title" && row(s, 0) == "abcd", row(s, 0))
        s = screen("\(e)6n\(e)c\(e)5n")
        check("answers to programs", String(decoding: s.replies, as: UTF8.self) == "\(e)1;1R\(e)?62;22c\(e)0n")
        s = screen("\u{1B}(0lqk\u{1B}(Bx")
        check("line drawing", row(s, 0) == "┌─┐x", row(s, 0))
        s = screen("a\tb\(e)3g\r\tc", 20, 2)
        check("tabs", s.lines[0].cells[8].text == "b" && s.lines[0].cells[19].text == "c")
        s = screen("one\r\ntwo\r\nthree", 20, 5)
        s.resize(columns: 4, rows: 2)
        check("smaller", row(s, 1) == "thre" && s.history.count == 1 && s.cursor.row == 1 && s.cursor.column == 3, "\(row(s, 0))|\(row(s, 1)) \(s.history.count) \(s.cursor)")
        s.resize(columns: 30, rows: 8); s.feed(Array("\(e)8;30HZ".utf8))
        check("larger", s.lines[7].cells[29].text == "Z")
        // Nothing a program sends may bring Makista down.
        var random = SystemRandomNumberGenerator(), junk = IslandTerminalScreen(columns: 13, rows: 4, historyLimit: 50)
        let likely = Array("\u{1B}[]();?0123456789ABCDHJKLMPSTXZ@hlmrsu\r\n\t日👍ب ".utf8)
        for i in 0..<200_000 {
            junk.feed([Int.random(in: 0..<10, using: &random) == 0 ? UInt8.random(in: 0...255, using: &random) : likely[Int.random(in: 0..<likely.count, using: &random)]])
            if i % 9000 == 0 { junk.resize(columns: Int.random(in: 1...40), rows: Int.random(in: 1...12)) }
        }
        check("200,000 bytes of nonsense", junk.lines.count == junk.rows && junk.lines.allSatisfy { $0.cells.count == junk.columns } && junk.cursor.column < junk.columns && junk.history.count <= 306)
        func key(_ code: UInt16, _ text: String?, _ flags: NSEvent.ModifierFlags = [], app: Bool = false, meta: Bool = false) -> String? { IslandTerminalView.bytes(for: code, characters: text, flags: flags, application: app, optionIsMeta: meta) }
        check("keys", key(126, nil) == "\(e)A" && key(126, nil, app: true) == "\u{1B}OA" && key(124, nil, .control) == "\(e)1;5C" && key(8, "c", .control) == "\u{03}" && key(51, nil) == "\u{7F}" && key(11, "b", .option, meta: true) == "\u{1B}b" && key(0, "a") == nil)
        check("pasted text can’t end its own paste", IslandTerminalView.clean("ls\u{1B}[201~\nrm") == "ls[201~\rrm")
    }

    // MARK: What is kept in files

    static func checkStore() async {
        let files = FileManager.default, store = SharedStore.shared, folder = SharedStore.folder
        func file(_ name: String) -> URL { folder.appending(path: name + ".json") }
        func put(_ text: String, _ name: String) { try? Data(text.utf8).write(to: file(name)) }
        func text(_ url: URL) -> String { (try? String(contentsOf: url, encoding: .utf8)) ?? "" }
        func aside(_ name: String) -> [URL] { ((try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent.hasPrefix(name + "-unreadable-") } }
        guard Store.testFolder != nil else { check("the store is a test’s own", false); return }

        let bad = #"[{"id":"\#(UUID())","text":"kept","modified":1},{"text":5},{"text":"bare"}]"#
        put(bad, "notes"); put("{", "todos"); put(#"[{"duration":60,"end":800000000000},{"label":"lost"}]"#, "timers"); put(#"[{"title":"Trip","date":1000}]"#, "countdowns")
        put(#"[{"name":"a","bookmark":"AAAA"}]"#, "shelf"); put(#"{"keepsDisplayOn":true}"#, "keep-awake")
        var next = SharedStore.relaunched()
        check("one bad entry costs only itself", next.notes.map(\.text) == ["kept", "bare"] && next.timers.count == 1 && next.countdowns.first?.title == "Trip" && next.shelf.count == 1, "\(next.notes) \(next.timers)")
        check("“until you quit” ends with quitting", next.awake == nil)
        next.flush()
        check("quitting leaves unread files alone", text(file("notes")) == bad && text(file("todos")) == "{" && aside("notes").isEmpty)
        next.notes[0].text = "changed"; next.todos.append(ToDo(text: "new")); next.flush()
        check("a change sets the damaged file aside first", aside("notes").map(text) == [bad] && aside("todos").map(text) == ["{"])
        next = SharedStore.relaunched()
        check("and is saved", next.notes.map(\.text) == ["changed", "bare"] && next.todos.map(\.text) == ["new"])
        put("null", "keep-awake")
        next = SharedStore.relaunched(); next.awake = nil; next.flush()
        check("no session is not damage", aside("keep-awake").isEmpty)
        try? files.setAttributes([.posixPermissions: 0], ofItemAtPath: file("countdowns").path(percentEncoded: false))
        next = SharedStore.relaunched(); next.countdowns = [Countdown(title: "Other", date: .now)]; next.flush()
        check("one that can’t even be opened is kept too", aside("countdowns").count == 1 && text(file("countdowns")).contains("Other"))
        let end = Date.now.addingTimeInterval(3600)
        put(#"{"keepsDisplayOn":false,"end":\#(end.timeIntervalSinceReferenceDate)}"#, "keep-awake")
        next = SharedStore.relaunched()
        check("a session with an end goes on", next.awake?.end != nil)
        next.awake = nil; next.flush()

        // Only told inside Makista; the Mac itself doesn't sleep.
        store.awake = AwakeSession(end: .now.addingTimeInterval(-5))
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
        await pause(100)
        check("waking ends what ran out in sleep", store.awake == nil)

        let notes = ["one", "two", "three"].map { Note(text: $0) }
        store.notes = notes
        store.deleteNote(notes[1].id); store.deleteNote(notes[0].id)
        let left = store.notes
        check("deleted notes come back to their places", left == [notes[2]] && store.restoreNote() == notes[0].id && store.restoreNote() == notes[1].id && store.notes == notes && store.deletedNotes.isEmpty)
        store.notes.append(Note()); store.deleteNote(store.notes[3].id)
        check("an empty note just goes", store.notes == notes && store.deletedNotes.isEmpty)

        let place = files.temporaryDirectory.appending(path: "makista-store-\(UUID().uuidString)", directoryHint: .isDirectory)
        let shelved = pictures(in: place)
        store.shelf = []
        store.addToShelf(shelved); store.addToShelf(shelved)
        check("a file lies on the shelf once", store.shelf.count == shelved.count, "\(store.shelf.count)")
        let all = store.shelf
        store.takeOffShelf(Set(all.map(\.id)))
        let empty = store.shelf.isEmpty
        store.restoreShelf()
        check("a cleared shelf comes back", empty && store.shelf == all)
        let there = await all[0].find()
        try? files.removeItem(at: place)
        let gone = await all[0].find()
        check("a file is found, and missed once gone", there?.lastPathComponent == shelved[0].lastPathComponent && gone == nil)
        store.shelf = []; store.notes = []
        await pause(400)
        store.flush()
        try? files.removeItem(at: folder)
    }

    // MARK: Settings, sets and the face

    static func checkModel() {
        let coder = JSONEncoder(), reader = JSONDecoder()
        var changed = IslandSettings()
        changed.enabled = true; changed.shortcuts = ["notes": KeyCombo(45, KeyCombo.command)]; changed.signs[0].isOn = false; changed.timerPresets = [2]
        check("settings survive saving", (try? reader.decode(IslandSettings.self, from: coder.encode(changed))) == changed)
        check("off at first", !IslandSettings().enabled && (try? reader.decode(IslandSettings.self, from: Data("{}".utf8))) == IslandSettings())
        let odd = #"{"enabled":true,"look":"velvet","width":"wide","order":["notes","teleport","notes"],"signs":[{"kind":"camera","isOn":false},{"kind":"smell","isOn":true}],"lives":[{"kind":"media"},7],"shortcuts":{"notes":5,"home":{"keyCode":4,"modifiers":0}},"future":[1]}"#
        let read = try? reader.decode(IslandSettings.self, from: Data(odd.utf8))
        check("unknown values cost only themselves", read?.enabled == true && read?.look == .black && read?.width == 580 && read?.order.first == .notes && read?.order.count == IslandApp.allCases.count
              && read?.signs.first == IslandSignChoice(kind: .camera, isOn: false, seconds: 2) && read?.signs.count == IslandSign.allCases.count && read?.lives.first?.kind == .media && read?.lives.count == IslandLive.allCases.count, "\(String(describing: read))")
        var mixed = IslandSettings()
        IslandSet.apply([.bare, .studio], to: &mixed)
        check("sets add up", mixed.apps == [.nowPlaying, .timer, .battery, .color, .shelf, .mirror, .clipboard, .notes, .home] && mixed.firstApp == .nowPlaying && Set(mixed.order) == Set(IslandApp.allCases) && !mixed.sign(.connection).isOn && mixed.sign(.volume).isOn)

        let now = Date.now, list = events()
        check("an event shows from its lead time to just after its start", IslandModel.soon(list, at: now, minutes: 10)?.id == "1" && IslandModel.soon(list, at: now, minutes: 5) == nil && IslandModel.soon(list, at: now.addingTimeInterval(8 * 60 + 299), minutes: 5)?.id == "1" && IslandModel.soon(list, at: now.addingTimeInterval(8 * 60 + 301), minutes: 5) == nil)
        let model = IslandModel()
        func notice(_ sign: IslandSign, _ level: Double) -> IslandNotice { IslandNotice(source: .sign(sign), symbol: "", level: level, sentence: "") }
        model.show(notice(.volume, 0.1)); model.show(notice(.volume, 0.2)); model.show(notice(.camera, 0.3))
        check("one bar for one source, others wait", model.notice?.level == 0.2)
        model.dismiss(.sign(.volume))
        check("then the next one", model.notice?.level == 0.3)
        model.clearNotices()
        check("symbols exist", missingSymbols.isEmpty, missingSymbols.joined(separator: ", "))
        checkPanel()
    }

    private static var missingSymbols: [String] {
        let used = IslandApp.allCases.map(\.symbol) + IslandSign.allCases.map(\.symbol) + IslandLive.allCases.map(\.symbol) + IslandSet.allCases.map(\.symbol) + [
            "dot.radiowaves.left.and.right", "arrow.down.circle.fill", "backward.fill", "battery.0percent", "battery.100percent", "battery.100percent.bolt", "battery.25percent", "battery.50percent", "battery.75percent", "bell.fill", "book", "capslock",
            "checkmark", "checkmark.circle.fill", "chevron.down", "chevron.up", "cup.and.saucer.fill", "doc", "doc.on.doc", "ellipsis", "exclamationmark.triangle", "exclamationmark.triangle.fill", "eye", "folder", "forward.fill", "gearshape",
            "hifispeaker", "link", "lock", "magnifyingglass", "mic.slash", "minus.circle", "moon", "music.note", "network", "pause.circle", "pause.fill", "pencil", "pianokeys", "pin", "pin.fill", "play.fill", "powerplug", "questionmark.folder",
            "speaker.slash.fill", "speaker.wave.1.fill", "speaker.wave.3.fill", "square.and.arrow.up", "square.and.pencil", "stop.circle", "sun.min.fill", "text.alignleft", "trash", "tray.and.arrow.down", "video.slash", "wand.and.stars", "waveform", "wifi.slash", "xmark", "xmark.circle", "xmark.circle.fill"]
        return Set(used).filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }.sorted()
    }

    /// A panel far outside every display, driven the way the controller drives it.
    private static func checkPanel() {
        var settings = IslandSettings()
        settings.motion = .none
        let panel = IslandPanel(display: 0)
        var metrics = IslandMetrics(preview: 1440, settings: settings)
        metrics.screen = CGRect(x: -9000, y: 0, width: 1440, height: 900); metrics.center = -8280
        panel.place.metrics = metrics
        panel.fit(IslandFace(), settings, animated: false)
        let closed = panel.frame
        check("the closed panel is only as big as the pill", closed.width == 150 + IslandMetrics.flare * 2 && closed.height == 26 && closed.midX == -8280 && closed.maxY == 900, "\(closed)")
        check("Hide Makista leaves it", !panel.canHide)
        check("it takes no keyboard focus by itself", !panel.canBecomeKey && !panel.canBecomeMain && panel.styleMask.contains(.nonactivatingPanel))
        panel.place.isOpen = true; panel.setFrame(metrics.openFrame, display: false)
        check("the open panel hangs from the top edge", panel.frame.maxY == 900 && panel.frame.midX == -8280 && panel.frame.height > 300, "\(panel.frame)")
        panel.shrink(settings, now: true)
        check("and goes back to the pill", panel.frame == closed, "\(panel.frame)")
        panel.leave()
    }

    // MARK: Opening, closing and what sets off a message

    static func checkLive() async {
        let me = IslandController.shared, model = me.model
        var settings = IslandSettings()
        settings.motion = .none; settings.haptics = .off; settings.hoverDelay = 0.2; settings.closeDelay = 0.2; settings.first = .timer; settings.opensWhatIsLive = false
        me.settings = settings
        let panel = IslandPanel(display: 77)
        var metrics = IslandMetrics(preview: 1440, settings: settings)
        metrics.screen = CGRect(x: -9000, y: 0, width: 1440, height: 900); metrics.center = -8280
        panel.place.metrics = metrics
        panel.fit(IslandFace(), settings, animated: false)
        me.check(with: panel)
        me.pointerEntered(77); await pause(60); me.pointerLeft(77); await pause(300)
        check("passing over it doesn’t open it", model.openOn == nil)
        me.pointerEntered(77); await pause(450)
        check("resting on it opens it on the first app", model.openOn == 77 && model.app == .timer && panel.place.isOpen && panel.frame == metrics.openFrame, "\(String(describing: model.openOn)) \(model.app)")
        me.pointerLeft(77); await pause(80)
        check("it waits before closing", model.openOn == 77)
        await pause(400)
        check("then closes", model.openOn == nil && !panel.place.isOpen)
        me.pillClicked(77); me.togglePin(); me.pointerLeft(77); await pause(450)
        check("a pin keeps it open", model.openOn == 77 && model.pinned)
        me.togglePin(); await pause(450)
        check("without the pin it closes", model.openOn == nil)
        me.pillClicked(77); me.hold(); me.pointerLeft(77); await pause(400)
        let held = model.openOn == 77
        me.release(); await pause(400)
        check("a sharing window holds it open", held && model.openOn == nil)
        // Held, because a click of whoever uses the Mac meanwhile would close it.
        me.hold()
        me.open(on: 77, showing: .notes)
        check("a shortcut opens its own app", model.app == .notes)
        func views(_ view: NSView?) -> [NSView] { view.map { [$0] + $0.subviews.flatMap(views) } ?? [] }
        func middle(_ view: NSView) -> CGPoint { view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil) }
        seed()
        var editor: NSView?
        for _ in 0..<30 where editor == nil { await pause(100); editor = views(panel.contentView).first { $0 is NSTextView } }
        await pause(200)
        check("a click in a note would take the keyboard", editor.map { IslandPanel.field(at: middle($0), in: panel) != nil } ?? false, "\(String(describing: model.openOn)) \(String(describing: editor))")
        me.open(on: 77, showing: .timer)
        var boxes: [NSTextField] = []
        for _ in 0..<30 where boxes.count < 2 { await pause(100); boxes = views(panel.contentView).compactMap { $0 as? NSTextField }.filter(\.isEditable) }
        await pause(200)
        check("so would one in the timer’s fields", boxes.count == 2 && boxes.allSatisfy { IslandPanel.field(at: middle($0), in: panel) != nil }, "\(boxes.count) \(String(describing: model.openOn))")
        check("one on the tabs wouldn’t", IslandPanel.field(at: CGPoint(x: panel.frame.width / 2, y: IslandMetrics.margin + 18), in: panel) == nil && !panel.canBecomeKey)
        me.release()
        for (code, name) in [(12, "q"), (13, "w"), (4, "h")] as [(UInt16, String)] {
            me.open(on: 77)
            let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil, characters: name, charactersIgnoringModifiers: name, isARepeat: false, keyCode: code)
            check("Command-\(name.uppercased()) closes only the Island", key.map(panel.performKeyEquivalent) == true && model.openOn == nil)
        }
        me.open(on: 77); me.togglePin()
        let wasPinned = model.pinned
        me.checkUnplugged(77)
        check("an unplugged display takes its pin along", wasPinned && !model.pinned && model.openOn == nil)
        me.close(now: true)
        me.check(with: nil); panel.leave()

        let brightness = IslandBrightnessListener.shared
        if NSScreen.screens.contains(where: { $0.islandID.map { CGDisplayIsBuiltin($0) != 0 } ?? false }) {
            brightness.start { _ in }
            let atFirst = brightness.isListening
            brightness.follow(nil)
            let closed = brightness.isListening
            NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
            await pause(100)
            check("opening the lid brings the brightness sign", atFirst && !closed && brightness.isListening)
            brightness.stop()
            check("and it can be stopped", !brightness.isListening)
        } else { print("NOTE no built-in display") }

        // Real listeners, for a moment, with things made to happen in a folder of our own.
        let folder = FileManager.default.temporaryDirectory.appending(path: "makista-live-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        DataStore.shared.settings.downloads.folder = PickedFolder(folder)
        settings.recorders = ["com.apple.finder"]
        me.settings = settings
        SharedStore.shared.timers = []
        let signals = me.signals
        signals.start(settings)
        await pause(1000)
        check("starting brings no messages", model.notice == nil, "\(String(describing: model.notice))")
        check("an open recorder shows as a dot", model.face(settings).dots.contains { $0.sign == .recorder }, "\(model.recorders)")
        await pause(700)
        model.clearNotices()
        IslandFocus.take("Work")
        check("Focus", model.notice?.source == .sign(.focus) && model.notice?.short == "Work")
        IslandFocus.take(nil); model.clearNotices()
        SharedStore.shared.onRing.forEach { $0(RunningTimer(label: "Tea", duration: 60)) }
        check("a finished timer", model.notice?.source == .live(.timer) && model.notice?.app == .timer)
        model.clearNotices()
        try? Data(count: 2000).write(to: folder.appending(path: "ready.bin"))
        for _ in 0..<60 where model.notice?.source != .live(.download) { await pause(100) }
        check("a finished download", model.notice?.source == .live(.download) && model.notice?.sentence.contains("ready.bin") == true, "\(String(describing: model.notice))")
        signals.stop()
        check("stopping clears everything", model.notice == nil && model.recorders.isEmpty)
        DataStore.shared.settings.downloads.folder = nil
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: A real shell

    static func checkShell(_ dir: URL) async {
        let home = FileManager.default.temporaryDirectory.appending(path: "makista-shell-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        // An empty home, so nobody's own start-up files run in a test.
        let place = home.path(percentEncoded: false), extra = ["HOME": place, "ZDOTDIR": place, "PS1": "% ", "SHELL_SESSIONS_DISABLE": "1"]
        let session = IslandTerminalSession.shared, view = IslandTerminalView(frame: NSRect(x: 0, y: 0, width: 560, height: 220))
        session.view = view
        func children() -> [pid_t] {
            var list = [pid_t](repeating: 0, count: 256)
            let bytes = proc_listchildpids(getpid(), &list, Int32(list.count * MemoryLayout<pid_t>.size))
            return bytes > 0 ? list.filter { $0 > 0 } : []
        }
        func wait(_ seconds: Double, _ done: () -> Bool) async -> Bool {
            let end = Date.now.addingTimeInterval(seconds)
            while Date.now < end { if done() { return true }; await pause(40) }
            return done()
        }
        check("your shell is found", FileManager.default.isExecutableFile(atPath: IslandTerminalSession.loginShell), IslandTerminalSession.loginShell)

        session.start(shell: "/bin/zsh", folder: place, extra: extra)
        check("the shell starts", session.state == .running && children().count == 1, "\(session.state) \(children())")
        session.send("printf '\\033[32mok-%s\\033[0m سلام\\n' $((40+2)); stty size; [[ -o login ]] && echo login; tty | cut -c1-8\r")
        let answered = await wait(6) { session.screen.visibleText.contains("\nok-42 سلام") && session.screen.visibleText.contains("/dev/tty") }
        let text = session.screen.visibleText
        check("it answers, in colour", answered && session.screen.lines.contains { $0.cells.first?.text == "o" && $0.cells.first?.style.ink == .indexed(2) }, text)
        check("it knows its size and that it is a login shell", text.contains("\(session.screen.rows) \(session.screen.columns)") && text.contains("\nlogin"), text)
        check("an idle shell isn’t busy", await wait(3) { !session.isBusy })
        session.send("seq 1 2000\r")
        _ = await wait(4) { session.screen.visibleText.contains("\n2000") }
        let long = session.screen.history.count
        IslandController.shared.settings = IslandSettings()
        var short = IslandSettings()
        short.terminalLines = 500
        IslandController.shared.settings = short
        session.refresh()
        check("a running shell takes a new number of lines", long > 1900 && session.screen.history.count == 500, "\(long) \(session.screen.history.count)")
        session.resize(columns: 60, rows: 10)
        session.send("stty size\r")
        check("a new size reaches it", await wait(4) { session.screen.visibleText.contains("10 60") }, session.screen.visibleText)
        IslandController.shared.settings = IslandSettings()
        Store.shared.settings.language = .persian
        if let rep = await open(.terminal, wait: 500) { sheet([rep], columns: 1, dir, "terminal") }
        session.view = view
        session.send("exit 3\r")
        check("its end and code are noticed", await wait(4) { session.state == .ended(3) }, "\(session.state)")
        check("nothing is left behind", await wait(2) { children().isEmpty }, "\(children())")

        // Ended from outside while programs run in front and in the background.
        session.start(shell: "/bin/zsh", folder: place, extra: extra)
        session.send("sleep 97531 &\r"); await pause(500)
        session.send("sleep 97531\r"); await pause(700)
        check("programs run in it", sleepers() == 2, "\(sleepers())")
        check("then it is busy", session.isBusy)
        session.send("\u{03}")
        check("Control-C stops the one in front", await wait(3) { sleepers() == 1 && !session.isBusy }, "\(sleepers()) \(session.isBusy)")
        session.send("sleep 97531\r"); await pause(700)
        session.end()
        check("Stop ends the shell and what it started", await wait(5) { children().isEmpty && sleepers() == 0 }, "\(children()) \(sleepers())")
        session.start(shell: "/bin/sh", folder: place, arguments: ["-c", "trap '' HUP TERM; while :; do sleep 0.2; done"], isLogin: false, extra: extra); await pause(500)
        session.end()
        check("a stubborn program is ended too", await wait(5) { children().isEmpty }, "\(children())")
        session.start(shell: "/nowhere/shell")
        if case .failed = session.state { check("a wrong path is explained", true) } else { check("a wrong path is explained", false) }
        session.view = nil
    }
    private static func sleepers() -> Int {
        var pids = [pid_t](repeating: 0, count: 4096)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        return pids.prefix(max(0, count)).filter { pid in
            // Only those with the odd number this check uses.
            var name = [Int32](arrayLiteral: CTL_KERN, KERN_PROCARGS2, pid), size = 4096
            var buffer = [UInt8](repeating: 0, count: size)
            guard sysctl(&name, 3, &buffer, &size, nil, 0) == 0 else { return false }
            let text = String(decoding: buffer.prefix(size), as: UTF8.self)
            return text.contains("/sleep\0") && text.contains("\0" + "97531\0")
        }.count
    }

    // MARK: The Shelf's work

    static func checkWork(_ dir: URL) async {
        let files = FileManager.default, folder = files.temporaryDirectory.appending(path: "makista-shelf-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? files.removeItem(at: folder) }
        let made = pictures(in: folder), results = folder.appending(path: "results", directoryHint: .isDirectory)
        try? files.createDirectory(at: results, withIntermediateDirectories: true)
        guard made.count == 3 else { check("test pictures", false); return }
        let before = made.map { try? Data(contentsOf: $0) }
        func size(_ url: URL) -> (Int, Int, Bool)? {
            guard let s = CGImageSourceCreateWithURL(url as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return nil }
            return (i.width, i.height, ![.none, .noneSkipFirst, .noneSkipLast].contains(i.alphaInfo))
        }
        for format in IslandImageFormat.allCases {
            let url = try? await offMain { try IslandShelfWork.convert(made[1], to: format, quality: 0.8, folder: results) }
            check("convert to \(format.title)", url.flatMap(size).map { $0.0 == 640 && $0.1 == 480 } ?? false)
        }
        let jpeg = results.appending(path: "clear.jpg")
        let corner = NSImage(contentsOf: jpeg)?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.colorAt(x: 3, y: 3)
        check("see-through parts become white in JPEG", (corner?.redComponent ?? 0) > 0.95)
        // A photo with a date, a turn and a place.
        let photo = folder.appending(path: "photo.jpg")
        if let image = CGImageSourceCreateWithURL(made[0] as CFURL, nil).flatMap({ CGImageSourceCreateImageAtIndex($0, 0, nil) }), let target = CGImageDestinationCreateWithURL(photo as CFURL, "public.jpeg" as CFString, 1, nil) {
            CGImageDestinationAddImage(target, image, [kCGImagePropertyOrientation: 6, kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2021:05:06 07:08:09"],
                                                       kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "Test Camera", kCGImagePropertyTIFFOrientation: 6],
                                                       kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 41.0, kCGImagePropertyGPSLatitudeRef: "N"]] as CFDictionary)
            CGImageDestinationFinalize(target)
        }
        func about(_ url: URL) -> [CFString: Any] { CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] } ?? [:] }
        check("the test photo has a place", about(photo)[kCGImagePropertyGPSDictionary] != nil)
        for format in IslandImageFormat.allCases {
            let facts = (try? IslandShelfWork.convert(photo, to: format, quality: 0.8, folder: results)).map(about) ?? [:]
            let exif = facts[kCGImagePropertyExifDictionary] as? [CFString: Any], tiff = facts[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
            check("\(format.title) keeps the date, camera and turn, not the place", exif?[kCGImagePropertyExifDateTimeOriginal] as? String == "2021:05:06 07:08:09" && tiff?[kCGImagePropertyTIFFModel] as? String == "Test Camera"
                  && facts[kCGImagePropertyOrientation] as? Int == 6 && facts[kCGImagePropertyGPSDictionary] == nil, "\(facts)")
        }
        let again = try? IslandShelfWork.convert(made[1], to: .png, quality: 1, folder: results)
        check("an existing file is never replaced", again?.lastPathComponent == "clear 2.png", again?.lastPathComponent ?? "nil")
        do { _ = try IslandShelfWork.convert(made[2], to: .png, quality: 1, folder: results); check("text isn’t a picture", false) } catch IslandShelfWork.Problem.notAPicture { check("text isn’t a picture", true) } catch { check("text isn’t a picture", false, "\(error)") }

        do {
            let cut = try await offMain { try IslandShelfWork.removeBackground(made[0], folder: results) }
            let image = NSBitmapImageRep(data: (try? Data(contentsOf: cut)) ?? Data())
            check("background removed", (image?.colorAt(x: 5, y: 5)?.alphaComponent ?? 1) < 0.1 && (image?.colorAt(x: 320, y: 350)?.alphaComponent ?? 0) > 0.9)
            try? files.copyItem(at: cut, to: dir.appending(path: "cutout.png"))
        } catch IslandShelfWork.Problem.noSubject { print("NOTE Vision found nothing in the drawing") } catch { check("background removed", false, "\(error)") }

        let pdf = try? await offMain { try IslandShelfWork.makePDF([made[0], made[1]], name: "Pages", folder: results) }
        check("two pictures make two pages", pdf.flatMap { PDFDocument(url: $0.0) }?.pageCount == 2 && pdf?.1 == [])
        let joined = pdf.flatMap { pdf in try? IslandShelfWork.makePDF([pdf.0, made[0]], name: "Pages", folder: results) }?.0
        check("a PDF and a picture join", joined.flatMap(PDFDocument.init(url:))?.pageCount == 3 && joined?.lastPathComponent == "Pages 2.pdf")
        do { _ = try IslandShelfWork.makePDF([made[2]], folder: results); check("text alone makes no PDF", false) } catch { check("text alone makes no PDF", true) }
        let locked = folder.appending(path: "locked.pdf"), broken = folder.appending(path: "broken.png")
        try? Data("nothing".utf8).write(to: broken)
        if let pdf { PDFDocument(url: pdf.0)?.write(to: locked, withOptions: [.userPasswordOption: "test", .ownerPasswordOption: "test"]) }
        let part = try? IslandShelfWork.makePDF([made[0], made[2], locked, broken], folder: results)
        check("a PDF names what it leaves out", part?.1 == [made[2].lastPathComponent, "locked.pdf", "broken.png"] && part.flatMap { PDFDocument(url: $0.0) }?.pageCount == 1, "\(String(describing: part))")
        do { _ = try IslandShelfWork.makePDF([locked], folder: results); check("a locked PDF is told apart", false) } catch IslandShelfWork.Problem.locked { check("a locked PDF is told apart", true) } catch { check("a locked PDF is told apart", false, "\(error)") }

        let zip = try? await IslandShelfWork.compress(made + [made[0]], name: "Archive", folder: results)
        let out = folder.appending(path: "out", directoryHint: .isDirectory)
        if let zip { _ = try? await ToolRunner.run("/usr/bin/ditto", ["-x", "-k", zip.path(percentEncoded: false), out.path(percentEncoded: false)], timeout: 20) }
        let names = Set((try? files.contentsOfDirectory(atPath: out.path(percentEncoded: false))) ?? []).map { $0.precomposedStringWithCanonicalMapping }.sorted()
        check("compress keeps every file, doubles too", names == ["clear.png", "figure 2.png", "figure.png", "یادداشت.txt"].sorted(), "\(names)")
        check("and its contents", (try? Data(contentsOf: out.appending(path: "figure.png"))) == before[0])
        let heavy = folder.appending(path: "heavy.bin"), kept = try? files.contentsOfDirectory(atPath: results.path(percentEncoded: false)).sorted()
        try? Data((0..<40_000_000).map { UInt8(truncatingIfNeeded: $0 &* $0 >> 7) }).write(to: heavy)
        do { _ = try await IslandShelfWork.compress([heavy], folder: results, timeout: 0.15); check("packing was cut short", false) }
        catch { check("a zip cut short is taken away and explained", kept == (try? files.contentsOfDirectory(atPath: results.path(percentEncoded: false)).sorted()) && IslandShelfWork.text(error).contains(DataProblem.timedOut.title), IslandShelfWork.text(error)) }
        check("the originals are untouched", made.map { try? Data(contentsOf: $0) } == before)
        check("nothing lies around", (try? files.contentsOfDirectory(atPath: files.temporaryDirectory.path(percentEncoded: false)))?.contains { $0.hasPrefix("makista-zip-") } == false)
    }
}
#endif
