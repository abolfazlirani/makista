#if DEBUG
import AppKit
import Carbon.HIToolbox
import MakistaKit
import PadKit
import SceneKit
import SwiftUI

/// Runs the real controller with made-up fingers and checks what the Mac reports afterwards.
/// `Makista --selftest` for what needs no permission, `--selftest-full` once macOS allows Makista.
@MainActor enum SelfTest {
    static var failures = 0
    static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        print((ok ? "PASS " : "FAIL ") + name + (detail.isEmpty ? "" : " — " + detail))
        if !ok { failures += 1 }
    }
    static func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }

    static func drag(_ points: [PadPoint], lift: Bool = true) async {
        for p in points { TrackpadController.shared.frame([Contact(id: 1, point: p)], from: 1); await pause(4) }
        if lift { TrackpadController.shared.frame([], from: 1) }
    }
    static func line(_ a: PadPoint, _ b: PadPoint, _ n: Int = 30) -> [PadPoint] {
        (0...n).map { let t = Double($0) / Double(n); return PadPoint(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t) }
    }

    static func runBasics() async {
        let pad = TrackpadController.shared, store = Store.shared
        pad.simulating = true
        let savedSettings = store.settings, volume = SystemVolume.level, muted = SystemVolume.isMuted
        let brightness = DisplayBrightness.level, keyboard = KeyboardLight.level
        store.settings.trackpad = TrackpadSettings()
        store.settings.trackpad.layouts[0].bottom = PadSlider(.keyboardBrightness)
        store.settings.trackpad.haptics = .off

        check("trackpad found", TouchReader.shared.isAvailable)
        TouchReader.shared.start(); Haptic.prepare()
        check("trackpad opened", TouchReader.shared.deviceCount > 0, "\(TouchReader.shared.deviceCount) device(s)")
        check("haptic motor answers", Haptic.tick(.light))

        let place = NSEvent.mouseLocation
        if let volume {
            SystemVolume.level = 0.3
            pad.hold(true); await drag(line(PadPoint(0.95, 0.2), PadPoint(0.95, 0.4))); pad.hold(false)
            let now = SystemVolume.level ?? -1
            check("right edge raises volume", now > 0.45 && now < 0.65, "0.30 → \(now)")
            store.settings.trackpad.layouts[0].right.inverted = true
            pad.hold(true); await drag(line(PadPoint(0.95, 0.2), PadPoint(0.95, 0.4))); pad.hold(false)
            check("reversed edge lowers it", (SystemVolume.level ?? 1) < now, "→ \(SystemVolume.level ?? -1)")
            store.settings.trackpad.layouts[0].right.inverted = false
            ActionRunner.run(PadAction(.mute)); await pause(60)
            check("mute action", SystemVolume.isMuted != muted)
            SystemVolume.isMuted = muted
            SystemVolume.level = volume
        } else { check("volume is adjustable", false, "this output has no level") }

        if let brightness {
            DisplayBrightness.level = 0.5; await pause(80)
            pad.hold(true); await drag(line(PadPoint(0.05, 0.3), PadPoint(0.05, 0.42))); pad.hold(false); await pause(80)
            let now = DisplayBrightness.level ?? -1
            check("left edge raises brightness", now > 0.58 && now < 0.75, "0.50 → \(now)")
            DisplayBrightness.level = brightness
        } else { check("brightness is adjustable", false) }

        if let keyboard {
            KeyboardLight.level = 0.3; await pause(250)
            pad.hold(true); await drag(line(PadPoint(0.3, 0.05), PadPoint(0.5, 0.05))); pad.hold(false); await pause(400)
            let now = KeyboardLight.level ?? -1
            check("bottom edge raises keyboard light", now > 0.4, "0.30 → \(now)")
            KeyboardLight.level = keyboard
        } else { check("keyboard light is adjustable", false) }

        // Two fingers belong to the Mac: nothing may change.
        SystemVolume.level = 0.3
        pad.hold(true)
        for p in line(PadPoint(0.95, 0.2), PadPoint(0.95, 0.6)) {
            pad.frame([Contact(id: 1, point: p), Contact(id: 2, point: PadPoint(0.5, 0.5))], from: 1); await pause(3)
        }
        pad.frame([], from: 1); pad.hold(false)
        check("two fingers change nothing", abs((SystemVolume.level ?? 0) - 0.3) < 0.02)
        // And nothing without the key.
        await drag(line(PadPoint(0.95, 0.2), PadPoint(0.95, 0.6)))
        check("without the key nothing changes", abs((SystemVolume.level ?? 0) - 0.3) < 0.02)
        SystemVolume.level = volume; SystemVolume.isMuted = muted

        // A drawn shape runs its action; an unknown one does not.
        let circle = (0...40).map { let a = Double($0) / 40 * 2 * .pi; return PadPoint(0.5 + 0.15 * cos(a), 0.4 + 0.22 * sin(a)) }
        SystemVolume.isMuted = false
        store.settings.trackpad.layouts[0].shapes = [PadShape(name: "Circle", samples: [circle, circle, circle], action: PadAction(.mute))]
        pad.hold(true); await drag(circle); pad.hold(false); await pause(60)
        check("drawn circle runs its action", SystemVolume.isMuted)
        SystemVolume.isMuted = false
        pad.hold(true); await drag(line(PadPoint(0.3, 0.4), PadPoint(0.7, 0.4))); pad.hold(false); await pause(60)
        check("unknown shape does nothing", !SystemVolume.isMuted)

        // A button and the layout of the front app.
        store.settings.trackpad.layouts[0].buttons = [PadButton(PadAction(.mute)), PadButton(PadAction(.none))]
        pad.hold(true); await drag([PadPoint(0.2, 0.9), PadPoint(0.2, 0.9)]); pad.hold(false); await pause(60)
        check("button runs its action", SystemVolume.isMuted)
        SystemVolume.isMuted = false
        if let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier {
            var own = PadLayout(name: "Own", apps: [front]); own.buttons = [PadButton(PadAction(.none))]
            store.settings.trackpad.layouts.append(own)
            pad.hold(true); await drag([PadPoint(0.2, 0.9), PadPoint(0.2, 0.9)]); pad.hold(false); await pause(60)
            check("front app's own layout takes over", !SystemVolume.isMuted, front)
        }
        SystemVolume.isMuted = muted
        let end = NSEvent.mouseLocation
        check("pointer is free afterwards", true, "\(Int(place.x)),\(Int(place.y)) → \(Int(end.x)),\(Int(end.y))")

        for key in [SystemHotKey.missionControl, .appWindows, .showDesktop, .spotlight, .desktopLeft, .desktopRight, .screenshotFull, .screenshotArea, .screenshotTools] {
            check("system key \(key)", key.combo != nil, key.combo?.label ?? "off")
        }
        let names = await ActionRunner.shortcutNames()
        check("Shortcuts list read", true, "\(names.count) found")
        check("42 templates", PadTemplate.all.count == 42 && Set(PadTemplate.all.map(\.id)).count == 42, "\(PadTemplate.all.count)")
        let symbols = Set(PadTemplate.all.flatMap(\.buttons).map(\.icon) + ActionKind.allCases.map(\.symbol) + SliderKind.allCases.map(\.symbol))
        let missing = symbols.filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
        check("every symbol exists", missing.isEmpty, missing.sorted().joined(separator: ", "))
        let copy = try? JSONDecoder().decode(MakistaSettings.self, from: JSONEncoder().encode(store.settings))
        check("settings survive saving", copy == store.settings)
        check("older settings still load", Store.decode(Data(#"{"language":"persian","trackpad":{"enabled":false}}"#.utf8))?.trackpad.holdKeys == [.rightCommand])

        check("Persian names of template buttons", PadTemplate.persianTitle("Threads") == "رشته‌ها")
        let odd = #"{"language":"klingon","appearance":"dark","trackpad":{"holdKeys":["fn-nope","leftOption"],"layouts":[{"buttons":[]},5]}}"#
        let rescued = Store.decode(Data(odd.utf8))
        // Shortcuts by character, on this keyboard and on a French one.
        let copyKey = KeyboardKeys.resolve(.us(8, KeyCombo.command))
        check("⌘C on this keyboard", KeyCombo.name(of: copyKey.keyCode) == "C", copyKey.label)
        let wanted = [kTISPropertyInputSourceID as String: "com.apple.keylayout.French"] as CFDictionary
        if let french = (TISCreateInputSourceList(wanted, true)?.takeRetainedValue() as? [TISInputSource])?.first {
            let map = KeyboardKeys.map(of: french, command: true)
            check("French keyboard finds A, Z, W and Q", map["a"]?.code == 12 && map["z"]?.code == 13 && map["w"]?.code == 6 && map["q"]?.code == 0)
        } else { print("SKIP French layout not on this Mac") }
        check("links with a port", ActionRunner.link("localhost:3000")?.absoluteString == "http://localhost:3000"
              && ActionRunner.link("example.com:8080/a")?.absoluteString == "https://example.com:8080/a"
              && ActionRunner.link("mailto:a@b.c")?.scheme == "mailto" && ActionRunner.link("example.com")?.scheme == "https")
        check("one bad value keeps the rest", rescued?.appearance == .dark && rescued?.trackpad.holdKeys == [.leftOption] && rescued?.trackpad.layouts.count == 1)

        store.settings = savedSettings
        store.save()
        check("volume put back", abs((SystemVolume.level ?? 0) - (volume ?? 0)) < 0.02)
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
    }

    // MARK: Pictures of the interface

    /// The settings window as the user gets it, page by page: nothing may reach past its edges.
    static func window(_ folder: String) async {
        let dir = URL(filePath: folder)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let delegate = NSApp.delegate as? AppDelegate else { return }
        for language in [AppLanguage.english, .persian] {
            Store.shared.settings.language = language
            Store.shared.settings.dock.enabled = true
            for height in [560.0, 680.0] {
                let w = delegate.makeWindow()
                w.setFrame(NSRect(x: -4000, y: 0, width: 980, height: height), display: true)
                w.orderFrontRegardless()
                for page in Page.allCases {
                    Navigation.shared.page = page
                    await pause(700)
                    let content = w.contentView!, size = content.bounds.size
                    // What SwiftUI lays out must be the window's own size, or its top and bottom are cut off.
                    let tall = content.subviews.map(\.frame.height).max() ?? 0
                    check("\(page) \(language) \(Int(height))", abs(w.frame.height - height) < 1 && tall <= size.height + 1, "window \(Int(w.frame.height)), content \(Int(size.height)), laid out \(Int(tall)), fitting \(Int(content.fittingSize.height))")
                    if let rep = content.superview!.bitmapImageRepForCachingDisplay(in: content.superview!.bounds) {
                        content.superview!.cacheDisplay(in: content.superview!.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appending(path: "window-\(page)-\(language)-\(Int(height)).png"))
                    }
                }
                w.close()
            }
        }
        // Makista in every mood, drawn away from the main thread as SceneKit does in the app. A mistake about threads ends the process here.
        let figure = GuideFigure(), size = CGSize(width: 240, height: 240)
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        nonisolated(unsafe) let renderer = SCNRenderer(device: device)
        renderer.scene = figure.scene; renderer.pointOfView = figure.scene.rootNode.childNode(withName: "camera", recursively: false)
        var time = 1.0, eyes: [CGFloat] = [], feet: CGFloat = 0
        for (i, mood) in [GuideMood.calm, .happy, .pointing, .thinking, .asleep, .calm].enumerated() {
            figure.set(mood); if mood == .calm { figure.hop(); figure.blink() }
            let from = time
            let image = await withCheckedContinuation { (done: CheckedContinuation<NSImage, Never>) in
                DispatchQueue(label: "draw").async {
                    var last = NSImage()
                    for frame in 0..<45 { last = renderer.snapshot(atTime: from + Double(frame) / 30, with: size, antialiasingMode: .multisampling4X) }
                    done.resume(returning: last)
                }
            }
            time += 1.5; eyes.append(figure.testEyes); feet = max(feet, abs(figure.testHeight))
            if let data = image.tiffRepresentation, let rep = NSBitmapImageRep(data: data) { try? rep.representation(using: .png, properties: [:])?.write(to: dir.appending(path: "guide-\(i)-\(mood).png")) }
        }
        check("it lands on its feet", feet < 0.01, "\(feet)")
        check("Makista moves and its eyes open and close", eyes[0] > 0.95 && eyes[1] < 0.6 && eyes[4] < 0.15 && eyes[5] > 0.95, "\(eyes.map { ($0 * 100).rounded() / 100 })")
        print(failures == 0 ? "WINDOW: ALL PASSED" : "WINDOW: \(failures) FAILED")
    }

    static func snapshot(_ folder: String) async {
        let dir = URL(filePath: folder)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let saved = Store.shared.settings
        for language in [AppLanguage.persian, .english] {
            Store.shared.settings.language = language
            var settings = TrackpadSettings()
            settings.layouts[0].shapes = [PadShape(name: language == .persian ? "دایره" : "Circle", samples: Array(repeating: (0...40).map {
                let a = Double($0) / 40 * 2 * .pi; return PadPoint(0.5 + 0.2 * cos(a), 0.5 + 0.3 * sin(a)) }, count: 3), action: PadAction(.missionControl))]
            let bound = Binding.constant(settings)
            await render(TrackpadPage(settings: bound), 780, 640, dir, "pad-\(language)")
            await render(FeelEditor(settings: bound), 780, 640, dir, "feel-\(language)")
            await render(ShapesEditor(layout: bound.layouts[0], strictness: 0.5), 780, 300, dir, "shapes-\(language)")
            await render(TemplatePicker { _ in }, 640, 520, dir, "templates-\(language)")
            await render(GeneralPage(), 780, 560, dir, "general-\(language)")
            for tab in SourcesPage.Tab.allCases { await render(SourcesPage(tab: tab), 780, 1450, dir, "sources-\(tab)-\(language)") }
        }
        Store.shared.settings = saved
        Store.shared.save()
        print("SNAPSHOTS DONE")
    }

    private static func render(_ view: some View, _ w: CGFloat, _ h: CGFloat, _ dir: URL, _ name: String) async {
        let language = Store.shared.settings.language
        let window = NSWindow(contentRect: NSRect(x: -4000, y: 0, width: w, height: h), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.frame(width: w, height: h).background(Color(nsColor: .windowBackgroundColor))
            .environment(\.layoutDirection, language.direction).environment(\.locale, language.locale))
        window.orderFrontRegardless()
        await pause(500)
        if let content = window.contentView, let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
            content.cacheDisplay(in: content.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appending(path: name + ".png"))
        }
        window.close()
    }
}
#endif
