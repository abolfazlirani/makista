import SwiftUI

@main enum Main {
    @MainActor static func main() {
        #if !APPSTORE
        // Started as the helper that brings the Mac's Dock back, this process does only that.
        if DockWatcher.runIfAsked() { return }
        #endif
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private var window: NSWindow?
    private var statusItem: NSStatusItem?
    /// Settings are read, and may be saved, only from here on.
    private var hasBegun = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        #if !APPSTORE
        if arguments.contains("--selftest") {
            Task { await SelfTest.runBasics(); fflush(stdout); exit(SelfTest.failures == 0 ? 0 : 1) }
            return
        }
        if arguments.contains("--docktest"), arguments.contains("--snapshot") {
            if arguments.contains("--as-makista") { Task { await DockTest.pretend() }; return }
            Task {
                await DockTest.run(arguments.firstIndex(of: "--snapshot").flatMap { arguments.count > $0 + 1 ? arguments[$0 + 1] : nil })
                fflush(stdout); exit(DockTest.failures == 0 ? 0 : 1)
            }
            return
        }
        #endif
        #if APPSTORE
        if let i = arguments.firstIndex(of: "--stage") { Task { await StoreStage.run(arguments.count > i + 1 ? arguments[i + 1] : "") }; return }
        #endif
        if let i = arguments.firstIndex(of: "--snapshot"), arguments.count > i + 1 {
            #if APPSTORE
            Task { await StoreTest.run(arguments[i + 1]); fflush(stdout); exit(StoreTest.failures == 0 ? 0 : 1) }
            #else
            if let j = arguments.firstIndex(of: "--island"), arguments.count > j + 1 {
                Task { await IslandCheck.run(arguments[j + 1], arguments[i + 1]); fflush(stdout); exit(IslandCheck.failures == 0 ? 0 : 1) }
                return
            }
            if let j = arguments.firstIndex(of: "--windows"), arguments.count > j + 1 {
                Task { await WindowsCheck.run(arguments[j + 1], arguments[i + 1]); fflush(stdout); exit(WindowsCheck.failures == 0 ? 0 : 1) }
                return
            }
            if let j = arguments.firstIndex(of: "--menubar"), arguments.count > j + 1 {
                Task { await MenuBarCheck.run(arguments[j + 1], arguments[i + 1]); fflush(stdout); exit(MenuBarCheck.failures == 0 ? 0 : 1) }
                return
            }
            if arguments.contains("--window") {
                Task { await SelfTest.window(arguments[i + 1]); fflush(stdout); exit(SelfTest.failures == 0 ? 0 : 1) }
                return
            }
            if arguments.contains("--widgets") {
                Task { await WidgetShots.run(arguments[i + 1]); fflush(stdout); exit(0) }
                return
            }
            if arguments.contains("--wake") {
                Task { await WakeCheck.run(arguments[i + 1]); fflush(stdout); exit(WakeCheck.failures == 0 ? 0 : 1) }
                return
            }
            if arguments.contains("--posters") {
                Task { await PosterPictures.run(arguments[i + 1]); fflush(stdout); exit(0) }
                return
            }
            Task { await SelfTest.snapshot(arguments[i + 1]); fflush(stdout); exit(0) }
            #endif
            return
        }
        #endif
        let event = NSAppleEventManager.shared().currentAppleEvent
        let isLogin = event?.eventID == kAEOpenApplication && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        #if DEBUG && !APPSTORE
        if arguments.contains("--livetest") { begin(showingWindow: false); return }
        #endif
        Task {
            // Two copies would draw two Docks and overwrite each other's settings. The one just opened stays.
            guard await otherCopiesEnded() else { exit(0) }
            begin(showingWindow: !isLogin)
        }
    }

    /// Asks an older copy to quit and waits, before any setting is read: it saves its own as it goes.
    /// False when it stays, for instance because the user chose not to quit it.
    private func otherCopiesEnded() async -> Bool {
        guard let id = Bundle.main.bundleIdentifier else { return true }
        var others = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0.processIdentifier != getpid() }
        #if DEBUG
        // Builds being tested share the identifier but touch neither the settings nor the Dock.
        others.removeAll { $0.bundleURL?.path(percentEncoded: false).hasPrefix("/private/tmp/") == true }
        #endif
        others.forEach { $0.terminate() }
        for _ in 0..<100 where others.contains(where: { !$0.isTerminated }) { try? await Task.sleep(for: .milliseconds(100)) }
        guard let left = others.first(where: { !$0.isTerminated }) else { return true }
        left.activate()
        return false
    }

    private func begin(showingWindow: Bool) {
        hasBegun = true
        applyGeneral()
        SystemOptions.shared.settings = Store.shared.settings.system
        // Clipboard history starts with Makista, not with the first widget that shows it.
        if DataStore.shared.settings.clipboard.isOn { _ = ClipboardData.shared }
        Store.shared.observe { [weak self] old, new in
            if old.system != new.system { SystemOptions.shared.settings = new.system }
            if old.island != new.island { IslandController.shared.settings = new.island }
            #if !APPSTORE
            if old.windows != new.windows { WindowsController.shared.settings = new.windows }
            if old.menuBar != new.menuBar { MenuBarController.shared.settings = new.menuBar }
            #endif
            if old.appearance != new.appearance || old.showMenuBarIcon != new.showMenuBarIcon || old.language != new.language {
                self?.applyGeneral()
            }
        }
        #if APPSTORE
        KeptAccess.start()
        #else
        TrackpadController.shared.start()
        #endif
        #if DEBUG && !APPSTORE
        let arguments = ProcessInfo.processInfo.arguments
        if let i = arguments.firstIndex(of: "--livetest"), arguments.count > i + 1 {
            Task { await LiveTest.run(log: arguments[i + 1]); exit(LiveTest.failures == 0 ? 0 : 1) }
            return
        }
        #endif
        startModules()
        if showingWindow { showWindow() }
    }

    private func startModules() {
        let dock = DockController.shared
        dock.connect(get: { Store.shared.settings.dock }, set: { Store.shared.settings.dock = $0 })
        dock.openSettings = { [weak self] in Navigation.shared.page = .dock; self?.showWindow() }
        // Even while Makista's Dock is off: this also brings back the Mac's Dock if an earlier run was cut short.
        dock.start()
        DockWidgets.start()
        IslandController.shared.settings = Store.shared.settings.island
        IslandController.shared.start()
        #if !APPSTORE
        // Even while it is off: this also gives the Mac its own window tiling back if an earlier run was cut short.
        let windows = WindowsController.shared
        windows.settings = Store.shared.settings.windows
        windows.save = { Store.shared.settings.windows = $0 }
        windows.start()
        let menuBar = MenuBarController.shared
        menuBar.settings = Store.shared.settings.menuBar
        menuBar.save = { Store.shared.settings.menuBar = $0 }
        menuBar.openSettings = { [weak self] in Navigation.shared.page = .menuBar; self?.showWindow() }
        menuBar.start()
        #endif
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard hasBegun else { return .terminateNow }
        #if !APPSTORE
        // Logging out, restarting and shutting down aren't held up by a question.
        let isLeaving = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) != nil
        if !isLeaving, IslandTerminalSession.shared.isBusy {
            let alert = NSAlert()
            alert.messageText = t("A program is still running in the Island’s terminal.", "برنامه‌ای هنوز در ترمینال جزیره در حال اجراست.")
            alert.informativeText = t("Quitting Makista ends it.", "با خروج از مکیستا، آن هم بسته می‌شود.")
            alert.addButton(withTitle: t("Cancel", "انصراف"))
            alert.addButton(withTitle: t("Quit", "خروج")).hasDestructiveAction = true
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn { return .terminateCancel }
        }
        #endif
        guard DockTrash.isBusy else { return .terminateNow }
        // A file is on its way to another disk. Makista leaves once it has arrived whole, with everything saved in case it is made to go sooner.
        save()
        Task { await DockTrash.waitUntilDone(); NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard hasBegun else { return }
        WidgetClipboard.forgetSecret()
        DockController.shared.stop()
        IslandController.shared.stop()
        #if !APPSTORE
        WindowsController.shared.stop()
        MenuBarController.shared.stop()
        TrackpadController.shared.stop()
        #endif
        save()
        #if APPSTORE
        FileAccess.shared.closeAll()
        #endif
    }

    private func save() {
        Store.shared.save()
        SharedStore.shared.flush()
        DataStore.shared.flush()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if hasBegun { showWindow() }
        return false
    }

    private func applyGeneral() {
        let settings = Store.shared.settings
        NSApp.appearance = settings.appearance.nsAppearance
        NSApp.mainMenu = makeMainMenu()
        window?.title = t("Makista", "مکیستا")
        if settings.showMenuBarIcon, statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = GuideFigure.silhouette(18)
            item.button?.setAccessibilityLabel(t("Makista", "مکیستا"))
            let menu = NSMenu()
            menu.delegate = self
            item.menu = menu
            statusItem = item
        } else if !settings.showMenuBarIcon, let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.userInterfaceLayoutDirection = Store.shared.settings.language.menuDirection
        #if !APPSTORE
        let pad = NSMenuItem(title: t("Trackpad", "ترک‌پد"), action: #selector(toggleTrackpad), keyEquivalent: "")
        pad.target = self
        pad.state = Store.shared.settings.trackpad.enabled ? .on : .off
        menu.addItem(pad)
        #endif
        let dock = NSMenuItem(title: t("\(Bar.en)", "\(Bar.fa)"), action: #selector(toggleDock), keyEquivalent: "")
        dock.target = self
        dock.state = Store.shared.settings.dock.enabled ? .on : .off
        menu.addItem(dock)
        let island = NSMenuItem(title: t("Island", "جزیره"), action: #selector(toggleIsland), keyEquivalent: "")
        island.target = self
        island.state = Store.shared.settings.island.enabled ? .on : .off
        menu.addItem(island)
        #if !APPSTORE
        let menuBar = NSMenuItem(title: t("Menu Bar Items", "موردهای نوار منو"), action: #selector(toggleMenuBar), keyEquivalent: "")
        menuBar.target = self
        menuBar.state = Store.shared.settings.menuBar.enabled ? .on : .off
        menu.addItem(menuBar)
        if let windows = WindowsController.shared.menuItem() { menu.addItem(.separator()); menu.addItem(windows) }
        let computers = WakeMenu.shared.menuItems()
        if !computers.isEmpty { menu.addItem(.separator()); computers.forEach(menu.addItem) }
        #endif
        menu.addItem(.separator())
        let open = NSMenuItem(title: t("Settings…", "تنظیمات…"), action: #selector(showWindow), keyEquivalent: ",")
        open.target = self
        menu.addItem(open)
        menu.addItem(NSMenuItem(title: t("Quit Makista", "خروج از مکیستا"), action: #selector(NSApplication.terminate), keyEquivalent: "q"))
    }

    #if !APPSTORE
    func menuWillOpen(_ menu: NSMenu) { WakeMenu.shared.menuWillOpen() }
    #endif

    @objc private func toggleDock() { Store.shared.settings.dock.enabled.toggle() }
    #if !APPSTORE
    @objc private func toggleMenuBar() { Store.shared.settings.menuBar.enabled.toggle() }
    #endif
    @objc private func toggleIsland() { Store.shared.settings.island.enabled.toggle() }
    #if !APPSTORE
    @objc private func toggleTrackpad() { Store.shared.settings.trackpad.enabled.toggle() }
    #endif

    func makeWindow() -> NSWindow {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 680),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.title = t("Makista", "مکیستا")
        w.contentMinSize = NSSize(width: 860, height: 560)
        // Pages scroll. Left to itself the window would grow to show the longest of them whole, past the screen's edge.
        let content = NSHostingController(rootView: RootView())
        content.sizingOptions = []
        w.contentViewController = content
        w.setContentSize(NSSize(width: 980, height: 680))
        w.delegate = self
        #if DEBUG
        // macOS brings a window that lies wholly outside the screen back onto it. A test's is there without being seen or clicked.
        if CommandLine.arguments.contains("--snapshot") { w.alphaValue = 0; w.ignoresMouseEvents = true }
        #endif
        return w
    }

    @objc func showWindow() {
        if window == nil {
            let w = makeWindow()
            w.center()
            w.setFrameAutosaveName("MakistaMain")
            window = w
        }
        if let w = window, let room = (w.screen ?? NSScreen.main)?.visibleFrame, w.frame.height > room.height || w.frame.width > room.width {
            let size = CGSize(width: min(w.frame.width, room.width), height: min(w.frame.height, 720, room.height))
            w.setFrame(CGRect(x: max(room.minX, min(w.frame.minX, room.maxX - size.width)), y: room.midY - size.height / 2, width: size.width, height: size.height), display: true)
        }
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) { NSApp.setActivationPolicy(.accessory) }

    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let holder = NSMenuItem(), menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            holder.submenu = menu
            main.addItem(holder)
        }
        add("Makista", [
            NSMenuItem(title: t("Hide Makista", "پنهان کردن مکیستا"), action: #selector(NSApplication.hide), keyEquivalent: "h"),
            NSMenuItem(title: t("Quit Makista", "خروج از مکیستا"), action: #selector(NSApplication.terminate), keyEquivalent: "q"),
        ])
        add(t("Edit", "ویرایش"), [
            NSMenuItem(title: t("Undo", "واگرد"), action: Selector(("undo:")), keyEquivalent: "z"),
            NSMenuItem(title: t("Redo", "ازنو"), action: Selector(("redo:")), keyEquivalent: "Z"),
            NSMenuItem(title: t("Cut", "برش"), action: #selector(NSText.cut), keyEquivalent: "x"),
            NSMenuItem(title: t("Copy", "کپی"), action: #selector(NSText.copy(_:)), keyEquivalent: "c"),
            NSMenuItem(title: t("Paste", "چسباندن"), action: #selector(NSText.paste), keyEquivalent: "v"),
            NSMenuItem(title: t("Select All", "انتخاب همه"), action: #selector(NSText.selectAll), keyEquivalent: "a"),
        ])
        add(t("Window", "پنجره"), [
            NSMenuItem(title: t("Close", "بستن"), action: #selector(NSWindow.performClose), keyEquivalent: "w"),
            NSMenuItem(title: t("Minimize", "کوچک کردن"), action: #selector(NSWindow.performMiniaturize), keyEquivalent: "m"),
        ])
        return main
    }
}
