#if DEBUG
import AppKit
import MakistaKit

/// Makista's Dock and Island on the real screen, with real clicks and keys but settings of the test's own.
/// The Mac's Dock is never hidden here. `open -n Makista.app --args --livetest <log file> --dock`
@MainActor extension LiveTest {
    private static func views<T: NSView>(_ type: T.Type, in view: NSView?) -> [T] {
        guard let view else { return [] }
        return ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) }
    }
    /// From AppKit's screen coordinates, which start at the bottom, to those of events, which start at the top.
    private static func event(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: NSScreen.screens[0].frame.maxY - p.y) }
    private static func click(_ p: CGPoint, hold: Int = 40) async {
        post(.mouseMoved, event(p)); await pause(120)
        post(.leftMouseDown, event(p)); await pause(hold)
        post(.leftMouseUp, event(p)); await pause(120)
    }
    private static func front() -> String { NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "" }

    static func dockAndIsland() async {
        let before = NSWorkspace.shared.frontmostApplication, name = front(), screen = NSScreen.screens[0]
        // The Dock hides beside a full-screen app, and whoever uses one shouldn't be interrupted.
        guard !DockHidingRule.isFullScreen(DockStage.flipped(screen.frame), DockHidingRule.scan(), own: getpid()) else {
            say("NOT RUN a full-screen app is in front"); failures += 1; return
        }
        let store = Store.shared, dock = DockController.shared, cards = DockCards.shared
        dock.connect(get: { store.settings.dock }, set: { store.settings.dock = $0 })
        var s = DockSettings()
        s.enabled = true; s.hidesMacDock = false; s.behavior.hiding = .never
        store.settings.dock = s
        dock.start()
        await pause(1200)
        guard let panel = NSApp.windows.compactMap({ $0 as? DockPanel }).first(where: \.isVisible), let host = views(DockHost.self, in: panel.contentView).first, let stage = host.stage else {
            check("the Dock is on screen", false); return
        }
        let l = stage.model.layout(), bar = stage.onScreen(stage.model.barRect(l))
        check("the Dock is on screen, clear of the Mac's own", screen.visibleFrame.insetBy(dx: -1, dy: -1).contains(bar) && panel.occlusionState.contains(.visible), "\(bar)")
        check("the Mac's Dock list was read", store.settings.dock.hasImported && l.tiles.count > 3, "\(l.tiles.count) tiles")
        check("showing it leaves the front app alone", front() == name, front())
        check("the Mac's Dock is untouched", !DockGuard.shared.hasJournal && DockGuard.shared.state == .off)

        // A real press and hold, and typing in the card, while another app stays in front.
        store.settings.dock.profiles[0].widgets = [PlacedWidget(kind: "todo", size: .wide), PlacedWidget(kind: "clock")].filter { DockWidgets.kind($0.kind) != nil }
        if store.settings.dock.profiles[0].widgets.count < 2, let todo = DockWidgets.all.first(where: { $0.id.lowercased().contains("do") }) { store.settings.dock.profiles[0].widgets.insert(PlacedWidget(kind: todo.id, size: .wide), at: 0) }
        await pause(800)
        func rect(_ tile: DockTile) -> CGRect { stage.onScreen(stage.model.tileRect(tile, stage.model.layout())) }
        let widgets = stage.model.layout().tiles.filter { if case .widget = $0 { true } else { false } }
        if let todo = widgets.first {
            let r = rect(todo)
            await click(CGPoint(x: r.midX, y: r.midY), hold: Int(stage.model.behavior.holdDuration * 1000) + 250)
            await pause(700)
            check("press and hold opens the card", cards.isShown && cards.testPanel?.isVisible == true, "\(cards.size)")
            check("opening a card leaves the front app alone", front() == name, front())
            if let card = cards.testPanel, let field = views(NSTextField.self, in: card.contentView).first(where: \.isEditable) {
                let f = card.convertToScreen(field.convert(field.bounds, to: nil))
                await click(CGPoint(x: f.midX, y: f.midY)); await pause(200)
                KeySender.type("خرید نان"); await pause(300); KeySender.press(KeyCombo(36)); await pause(400)
                check("typing in a card works and is kept", SharedStore.shared.todos.contains { $0.text == "خرید نان" }, "\(SharedStore.shared.todos.map(\.text))")
                check("typing in a card leaves the front app alone", front() == name, front())
            } else { check("the card has its field", false) }
            post(.leftMouseDown, event(CGPoint(x: screen.frame.midX, y: screen.frame.midY + 150))); post(.leftMouseUp, event(CGPoint(x: screen.frame.midX, y: screen.frame.midY + 150)))
            await pause(500)
            check("a click elsewhere closes the card", cards.card == nil)
        } else { check("the widget is in the bar", false) }

        // A window of our own under the bar shows where clicks end up.
        let under = NSWindow(contentRect: CGRect(x: screen.frame.minX, y: screen.visibleFrame.minY, width: screen.frame.width, height: 260), styleMask: [.borderless], backing: .buffered, defer: false)
        under.isReleasedWhenClosed = false; under.backgroundColor = .darkGray
        let ground = ClickView(frame: .zero); under.contentView = ground
        under.orderFrontRegardless(); panel.orderFrontRegardless(); await pause(300)
        let now = stage.model.layout(), shape = stage.onScreen(stage.model.barRect(now))
        await click(CGPoint(x: shape.minX + 4, y: shape.midY))
        check("a click on empty glass stays with the Dock", ground.downs == 0, "\(ground.downs)")
        if shape.minX - screen.frame.minX > 40 {
            await click(CGPoint(x: shape.minX - 24, y: shape.midY))
            check("a click beside the Dock reaches the window below", ground.downs == 1, "\(ground.downs)")
        } else { say("SKIP the bar fills the screen's width") }
        await click(CGPoint(x: shape.midX, y: min(shape.maxY + 60, under.frame.maxY - 5)))
        check("a click above the Dock reaches the window below", ground.downs >= 2 || shape.minX - screen.frame.minX <= 40 && ground.downs == 1, "\(ground.downs)")
        under.close()

        if let finder = now.tiles.first(where: { switch $0 { case .item(let i): i.path.hasSuffix("Finder.app"); case .running(let a): a.bundleID == "com.apple.finder"; default: false } }) {
            let r = rect(finder); await click(CGPoint(x: r.midX, y: r.midY)); await pause(700)
            check("a click opens an app", front() == "com.apple.finder", front())
        } else { say("SKIP Finder isn't in the bar") }
        before?.activate(); await pause(400)
        store.settings.dock.enabled = false; await pause(500)
        check("turned off, the Dock is gone", !NSApp.windows.contains { $0 is DockPanel && $0.isVisible })

        // The Island
        let island = IslandController.shared
        var i = IslandSettings(); i.enabled = true; i.haptics = .off; i.hoverDelay = 0.2; i.closeDelay = 0.3
        island.settings = i; island.start(); await pause(900)
        guard let pill = NSApp.windows.compactMap({ $0 as? IslandPanel }).first(where: \.isVisible) else { check("the Island is on screen", false); return }
        let small = pill.frame, stay = front()
        check("the Island is a small pill at the top", small.width < 420 && small.height < 60 && abs(small.maxY - screen.frame.maxY) < 2 && abs(small.midX - screen.frame.midX) < 3, "\(small)")
        post(.mouseMoved, event(CGPoint(x: small.midX - 60, y: small.minY - 200))); await pause(150)
        post(.mouseMoved, event(CGPoint(x: small.midX, y: small.midY))); await pause(60)
        post(.mouseMoved, event(CGPoint(x: small.midX + 2, y: small.midY))); await pause(1000)
        check("resting the pointer on it opens it", island.model.openOn != nil && pill.frame.height > 150, "\(pill.frame)")
        check("opening it leaves the front app alone", front() == stay, front())
        post(.mouseMoved, event(CGPoint(x: small.midX - 60, y: screen.frame.midY - 150))); await pause(1300)
        check("moving away closes it", island.model.openOn == nil && pill.frame.height < 60, "\(pill.frame)")

        if let volume = SystemVolume.level {
            SystemVolume.level = volume > 0.5 ? volume - 0.08 : volume + 0.08; await pause(500)
            check("a volume change shows a sign", island.model.notice != nil, "\(island.model.notice?.sentence ?? "none")")
            SystemVolume.level = volume; await pause(2500)
        }
        SharedStore.shared.onRing.forEach { $0(RunningTimer(label: "Tea", duration: 60)) }
        await pause(900)
        check("Makista comes down with the news", island.model.notice?.speech?.words.contains("Tea") == true && pill.frame.height > 90 && pill.frame.width >= 250, "\(pill.frame.size) \(island.model.notice?.speech?.words ?? "")")
        check("the news leaves the front app alone", front() == stay, front())
        await pause(6500)
        check("and goes up again", island.model.notice == nil && pill.frame.height < 60, "\(pill.frame.size)")

        func write(_ app: IslandApp) async -> NSView? {
            island.toggle(app); if island.model.pinned == false { island.togglePin() }
            await pause(900)
            return pill.contentView
        }
        SharedStore.shared.notes = [Note(text: "")]
        if let view = views(NSTextView.self, in: await write(.notes)).first(where: \.isEditable) {
            let f = pill.convertToScreen(view.convert(view.visibleRect, to: nil))
            await click(CGPoint(x: f.midX, y: f.maxY - 12)); KeySender.type("یادداشت آزمایشی"); await pause(600)
            check("typing a note in the Island works", SharedStore.shared.notes.contains { $0.text.contains("یادداشت آزمایشی") }, "\(SharedStore.shared.notes.map(\.text))")
            check("typing in the Island leaves the front app alone", front() == stay, front())
        } else { check("the note's text field is there", false) }
        island.close(now: true); await pause(400)
        let terminal = IslandTerminalSession.shared
        _ = await write(.terminal)
        check("no shell runs before Start is pressed", terminal.view == nil)
        terminal.start(); await pause(1800)
        if let view = terminal.view {
            let f = pill.convertToScreen(view.convert(view.bounds, to: nil))
            await click(CGPoint(x: f.midX, y: f.midY)); KeySender.type("echo makista-$((40+2))\n"); await pause(800)
            KeySender.type("echo key-$((50+3))"); await pause(200); KeySender.press(KeyCombo(36)); await pause(900)
            let shown = terminal.screen.lines.map { $0.cells.map(\.text).joined() }
            check("the terminal runs a command", shown.contains { $0.hasPrefix("makista-42") } && shown.contains { $0.hasPrefix("key-53") }, "\(shown.filter { !$0.allSatisfy(\.isWhitespace) }.suffix(3))")
        } else { check("the terminal opens", false, "\(terminal.state)") }
        island.stop(); await pause(900)
        check("stopped, the Island and its shell are gone", !NSApp.windows.contains { $0 is IslandPanel && $0.isVisible } && !shellsLeft(), "")
        if front() != name { before?.activate() }
    }

    /// Children of this process that are shells.
    private static func shellsLeft() -> Bool {
        let p = Process(), out = Pipe()
        p.executableURL = URL(filePath: "/usr/bin/pgrep"); p.arguments = ["-P", String(getpid()), "zsh|bash|fish"]; p.standardOutput = out
        try? p.run(); p.waitUntilExit()
        return p.terminationStatus == 0
    }
}
#endif
