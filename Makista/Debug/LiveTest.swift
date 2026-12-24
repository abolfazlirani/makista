#if DEBUG
import AppKit
import MakistaKit
import PadKit

/// Checks what needs macOS's permission: the held pointer, blocked clicks and sent keys, in a window of its own.
/// Fingers are made up here; everything after them is real. `open -n Makista.app --args --livetest <log file>`
@MainActor enum LiveTest {
    static var failures = 0
    static var log = FileHandle.standardOutput
    static func say(_ text: String) { try? log.write(contentsOf: Data((text + "\n").utf8)) }
    static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        say((ok ? "PASS " : "FAIL ") + name + (detail.isEmpty ? "" : " — " + detail))
        if !ok { failures += 1 }
    }
    static func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }

    final class ClickView: NSView {
        var downs = 0
        override func mouseDown(with event: NSEvent) { downs += 1 }
        override func rightMouseDown(with event: NSEvent) { downs += 1 }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    private static var pointer: CGPoint { CGEvent(source: nil)?.location ?? .zero }
    static func post(_ type: CGEventType, _ at: CGPoint, _ button: CGMouseButton = .left) {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: at, mouseButton: button)?.post(tap: .cghidEventTap)
    }
    /// The hold key as the tap sees it.
    private static func key(_ code: CGKeyCode, _ flags: UInt64) {
        guard let e = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: code, keyDown: flags != 0) else { return }
        e.type = .flagsChanged
        e.flags = CGEventFlags(rawValue: flags)
        e.post(tap: .cgSessionEventTap)
    }
    private static let rightCommand: UInt64 = 0x100010, leftCommand: UInt64 = 0x100008

    static func run(log path: String) async {
        FileManager.default.createFile(atPath: path, contents: nil)
        if let handle = FileHandle(forWritingAtPath: path) { log = handle }
        let pad = TrackpadController.shared, store = Store.shared, start = pointer
        // Whatever goes wrong, this ends and the pointer is let go.
        Task { try? await Task.sleep(for: .seconds(75)); say("FAIL took too long"); pad.stop(); exit(2) }
        store.settings.trackpad = TrackpadSettings()
        store.settings.trackpad.haptics = .off
        pad.simulating = true
        await pause(300)
        check("macOS allows Makista", Permission.shared.granted)
        check("event tap runs", pad.isRunning)
        guard pad.isRunning else { return }

        if CommandLine.arguments.contains("--dock") {
            let volume = SystemVolume.level
            await dockAndIsland()
            if let volume { SystemVolume.level = volume }
            pad.stop(); CGWarpMouseCursorPosition(start)
            say(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
            return
        }

        // A window of our own takes the clicks and keys.
        NSApp.setActivationPolicy(.regular)
        let screen = NSScreen.screens[0].frame
        let window = NSWindow(contentRect: NSRect(x: screen.midX - 300, y: screen.midY - 200, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "Makista"
        window.level = .floating
        let clicks = ClickView(frame: NSRect(x: 0, y: 200, width: 600, height: 200))
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 200)), text = NSTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 200))
        text.allowsUndo = true; text.isAutomaticTextReplacementEnabled = false; text.isAutomaticQuoteSubstitutionEnabled = false
        scroll.documentView = text; scroll.hasVerticalScroller = true
        window.contentView?.addSubview(clicks); window.contentView?.addSubview(scroll)
        func front() async {
            window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); window.makeFirstResponder(text); await pause(350)
        }
        await front()
        check("test window is in front", NSApp.isActive && window.isKeyWindow)
        let target = CGPoint(x: screen.midX, y: screen.maxY - (screen.midY + 100)) // middle of the click area, measured from the top
        func finger(_ x: Double, _ y: Double) { pad.frame([Contact(id: 1, point: PadPoint(x, y))], from: 1) }
        func lift() { pad.frame([], from: 1) }
        func near(_ a: CGPoint, _ b: CGPoint) -> Bool { hypot(a.x - b.x, a.y - b.y) < 2 }

        let volume = SystemVolume.level, muted = SystemVolume.isMuted
        let onlyKeys = CommandLine.arguments.contains("--keys")
        if !onlyKeys {
        // The key
        post(.mouseMoved, target); await pause(80)
        check("pointer moves before the key", near(pointer, target))
        key(54, rightCommand); await pause(60)
        finger(0.95, 0.3); await pause(30)
        post(.mouseMoved, CGPoint(x: target.x + 120, y: target.y + 40)); await pause(80)
        check("pointer stays while a finger is on the pad", near(pointer, target), "\(pointer) for \(target)")
        for i in 1...12 { finger(0.95, 0.3 + Double(i) * 0.01); await pause(8) }
        let moved = SystemVolume.level
        check("right edge changes the volume through the real key", volume != nil && moved != volume, "\(volume ?? -1) → \(moved ?? -1)")
        check("the indicator is on screen", NSApp.windows.contains { $0 is NSPanel && $0.isVisible && $0.alphaValue > 0.9 && $0.frame.width > 20 })
        post(.leftMouseDown, target); post(.leftMouseUp, target); await pause(80)
        check("a press on an edge doesn’t click", clicks.downs == 0)
        lift(); await pause(20)
        post(.leftMouseDown, target); post(.leftMouseUp, target); await pause(80)
        check("tap to click’s late click is dropped", clicks.downs == 0)
        await pause(400)
        post(.leftMouseDown, target); post(.leftMouseUp, target); await pause(100)
        check("clicks pass again after the touch", clicks.downs == 1, "\(clicks.downs)")
        let there = CGPoint(x: target.x + 60, y: target.y)
        post(.mouseMoved, there); await pause(60)
        check("pointer moves again after the touch", near(pointer, there))
        pad.frame([Contact(id: 1, point: PadPoint(0.95, 0.3))], from: 1); await pause(15)
        pad.frame([Contact(id: 1, point: PadPoint(0.95, 0.3)), Contact(id: 2, point: PadPoint(0.6, 0.3))], from: 1); await pause(15)
        lift(); post(.rightMouseDown, there, .right); post(.rightMouseUp, there, .right); await pause(80)
        check("a two-finger click still gets through", clicks.downs == 2, "\(clicks.downs)")
        finger(0.95, 0.3); await pause(30)
        key(54, 0); await pause(60)
        post(.mouseMoved, target); await pause(60)
        check("letting go of the key frees the pointer mid-touch", near(pointer, target))
        lift(); await pause(400)
        key(54, rightCommand); await pause(50); finger(0.95, 0.3); await pause(1800)
        post(.mouseMoved, there); await pause(80)
        check("a silent trackpad lets the pointer go", near(pointer, there))
        lift(); key(54, 0); await pause(400)
        pad.simulating = false
        key(54, rightCommand); await pause(50); finger(0.95, 0.3); await pause(40)
        post(.mouseMoved, target); await pause(60)
        check("a key that isn’t really down is noticed", near(pointer, target))
        pad.simulating = true; key(54, 0); await pause(60)
        store.settings.trackpad.holdKeys = [.leftCommand, .rightCommand]; await pause(30)
        func freezes(_ code: CGKeyCode, _ flags: UInt64) async -> Bool {
            post(.mouseMoved, target); await pause(40)
            key(code, flags); await pause(50); finger(0.95, 0.3); await pause(30)
            post(.mouseMoved, there); await pause(60)
            let stayed = near(pointer, target)
            lift(); key(code, 0); await pause(60)
            return stayed
        }
        let one = await freezes(54, rightCommand), both = await freezes(54, rightCommand | leftCommand)
        store.settings.trackpad.anyHoldKey = true; await pause(30)
        let any = await freezes(55, leftCommand)
        check("two hold keys: together, or any one", !one && both && any, "one \(one), both \(both), any \(any)")
        store.settings.trackpad.holdKeys = [.rightCommand]
        SystemVolume.level = volume; SystemVolume.isMuted = muted

        // Text and editing keys, with the clipboard put back afterwards.
        await pause(400); await front()
        let board = NSPasteboard.general
        let saved = (board.pasteboardItems ?? []).map { old in
            let new = NSPasteboardItem()
            for type in old.types { if let data = old.data(forType: type) { new.setData(data, forType: type) } }
            return new
        }
        let sample = "Salam, سلام دنیا 😀 é"
        ActionRunner.run(PadAction(.typeText, value: sample)); await pause(400)
        check("typed text arrives whole", text.string == sample, text.string)
        ActionRunner.run(PadAction(.selectAll)); await pause(80)
        check("Select All", text.selectedRange().length == (sample as NSString).length)
        ActionRunner.run(PadAction(.copy)); await pause(120)
        check("Copy", board.string(forType: .string) == sample)
        ActionRunner.run(PadAction(.cut)); await pause(120)
        check("Cut", text.string.isEmpty)
        ActionRunner.run(PadAction(.paste)); await pause(120)
        check("Paste", text.string == sample)
        ActionRunner.run(PadAction(.undo)); await pause(120)
        check("Undo", text.string != sample)
        board.clearContents()
        if !saved.isEmpty { board.writeObjects(saved) }
        }

        // The keys other actions send, caught here so nothing closes.
        var caught: [(String, UInt16, NSEvent.ModifierFlags)] = []
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) {
            // Menus look at the letter the key gives with Command, which is Latin on a Persian keyboard too.
            caught.append(($0.characters(byApplyingModifiers: .command)?.lowercased() ?? "", $0.keyCode, $0.modifierFlags.intersection([.command, .shift, .option, .control]))); return nil
        }
        let expected: [(ActionKind, String, NSEvent.ModifierFlags)] = [
            (.newTab, "t", .command), (.closeTab, "w", .command), (.back, "[", .command), (.forward, "]", .command), (.reload, "r", .command),
            (.minimize, "m", .command), (.redo, "z", [.command, .shift])]
        for (kind, character, flags) in expected {
            caught = []; ActionRunner.run(PadAction(kind)); await pause(90)
            check("\(kind) sends its key", caught.count == 1 && caught[0].0 == character && caught[0].2 == flags, "\(caught.map { "\($0.0) \($0.1)" })")
        }
        caught = []; ActionRunner.run(.key(123, KeyCombo.option)); await pause(90)
        check("a recorded shortcut arrives", caught.first?.1 == 123 && caught.first?.2 == .option)
        store.settings.trackpad.layouts[0].left = PadSlider(.zoom, steps: 10)
        caught = []; key(54, rightCommand); await pause(50)
        for i in 0...20 { finger(0.05, 0.2 + Double(i) * 0.02); await pause(8) }
        lift(); key(54, 0); await pause(120)
        check("the zoom slider steps", caught.count >= 3 && caught.allSatisfy { $0.2 == .command && ($0.0 == "=" || $0.0 == "+") }, "\(caught.count) steps")
        if let monitor { NSEvent.removeMonitor(monitor) }

        text.string = (1...200).map(String.init).joined(separator: "\n"); text.scroll(.zero)
        store.settings.trackpad.layouts[0].left = PadSlider(.scroll)
        post(.mouseMoved, CGPoint(x: screen.midX, y: screen.maxY - (screen.midY - 100))); await pause(80)
        text.scrollToEndOfDocument(nil); await pause(100)
        let before = scroll.contentView.bounds.minY
        key(54, rightCommand); await pause(50)
        for i in 0...20 { finger(0.05, 0.2 + Double(i) * 0.02); await pause(8) }
        lift(); key(54, 0); await pause(200)
        check("the scroll slider scrolls", abs(scroll.contentView.bounds.minY - before) > 50, "\(Int(before)) → \(Int(scroll.contentView.bounds.minY))")

        if !onlyKeys {
        // Apps and macOS features, each put back.
        let me = NSRunningApplication.current.processIdentifier
        func frontID() -> pid_t? { NSWorkspace.shared.frontmostApplication?.processIdentifier }
        if RecentApps.shared.apps.count > 1 {
            let wanted = RecentApps.shared.apps[1]
            ActionRunner.run(PadAction(.lastApp)); await pause(500)
            check("Last App switches", frontID() == wanted.processIdentifier, NSWorkspace.shared.frontmostApplication?.localizedName ?? "")
            await front()
            store.settings.trackpad.layouts[0].left = PadSlider(.switchApps, steps: 8)
            let next = RecentApps.shared.apps[1]
            key(54, rightCommand); await pause(50)
            for i in 0...8 { finger(0.05, 0.2 + Double(i) * 0.0125); await pause(8) }
            lift(); key(54, 0); await pause(500)
            check("the app slider switches", frontID() == next.processIdentifier && frontID() != me, NSWorkspace.shared.frontmostApplication?.localizedName ?? "")
            await front()
        } else { say("SKIP only one app is open") }

        func windows() -> Set<String> {
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
            return Set(list.map { "\($0[kCGWindowOwnerName as String] ?? "")#\($0[kCGWindowNumber as String] ?? 0)#\(($0[kCGWindowBounds as String] as? [String: Double])?["X"] ?? 0)" })
        }
        for (kind, closing) in [(ActionKind.missionControl, ActionKind.missionControl), (.appWindows, .appWindows), (.showDesktop, .showDesktop), (.spotlight, .spotlight)] {
            let before = windows()
            let outcome = ActionRunner.run(PadAction(kind)); await pause(900)
            let changed = windows().subtracting(before)
            check("\(kind) opens", outcome == .done && !changed.isEmpty, Set(changed.map { String($0.split(separator: "#").first ?? "") }).sorted().joined(separator: ", "))
            ActionRunner.run(PadAction(closing)); await pause(900)
        }
        await front()
        let beforeShot = windows()
        ActionRunner.run(PadAction(.screenshotTools)); await pause(1200)
        let shot = windows().subtracting(beforeShot)
        check("screenshot tools open", shot.contains { $0.lowercased().contains("screen") }, Set(shot.map { String($0.split(separator: "#").first ?? "") }).sorted().joined(separator: ", "))
        KeySender.press(KeyCombo(53)); await pause(300)
        }

        window.close()
        pad.stop()
        CGWarpMouseCursorPosition(start)
        check("volume is as it was", abs((SystemVolume.level ?? 0) - (volume ?? 0)) < 0.02 && SystemVolume.isMuted == muted)
        say(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
    }
}
#endif
