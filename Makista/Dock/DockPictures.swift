#if DEBUG
import AppKit
import SwiftUI

/// Pictures of the Dock, drawn in windows far outside the screen.
@MainActor enum DockPictures {
    static func all(_ folder: URL) async {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let saved = Store.shared.settings
        for language in [AppLanguage.persian, .english] {
            Store.shared.settings.language = language
            for dark in [false, true] {
                let tag = "\(language)-\(dark ? "dark" : "light")"
                await draw(BarSheet(), 1100, 900, dark, folder, "bars-" + tag)
                await draw(SideSheet(), 1000, 700, dark, folder, "sides-" + tag)
                await draw(CardSheet(), 1300, 1700, dark, folder, "cards-" + tag)
            }
            for tab in DockPage.Tab.allCases { await draw(PageShot(tab: tab), 760, tab == .behavior ? 1800 : 1500, language == .english, folder, "page-\(tab)-\(language)") }
            let open = sample(), folder1 = open.items.last?.id, widget1 = open.profiles[0].widgets[0].id
            await draw(HStack(spacing: 0) {
                DockItemsList(settings: .constant(open), profile: open.current, open: folder1)
                DockWidgetsList(settings: .constant(open), profile: open.current, open: widget1)
            }, 1340, 900, false, folder, "open-\(language)")
            await draw(MacDockSheet(), 670, 960, false, folder, "mac-dock-\(language)")
            await draw(PageShot(tab: .look, enabled: false), 670, 640, false, folder, "page-first-\(language)")
        }
        Store.shared.settings = saved
    }

    static func draw(_ view: some View, _ w: CGFloat, _ h: CGFloat, _ dark: Bool, _ folder: URL, _ name: String) async {
        // DOCK_ONLY=page-look draws only pictures with that in their name; DOCK_WAIT is how long each gets, in ms.
        let wish = ProcessInfo.processInfo.environment
        if let only = wish["DOCK_ONLY"], !name.contains(only) { return }
        let language = Store.shared.settings.language
        let window = NSWindow(contentRect: NSRect(x: -9000, y: -9000, width: w, height: h), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = NSHostingView(rootView: view.frame(width: w, height: h).background(Color(nsColor: .windowBackgroundColor))
            .environment(\.layoutDirection, language.direction).environment(\.locale, language.locale))
        window.orderFrontRegardless()
        await SelfTest.pause(wish["DOCK_WAIT"].flatMap { Int($0) } ?? (name.hasPrefix("page") ? 1000 : 700))
        if let content = window.contentView, let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
            content.cacheDisplay(in: content.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: name + ".png"))
        }
        window.close()
    }

    static func sample() -> DockSettings {
        var s = DockSettings()
        s.hasImported = true
        let apps = ["/System/Applications/Mail.app", "/System/Applications/Calendar.app", "/System/Applications/Music.app", "/System/Applications/Notes.app", "/System/Applications/System Settings.app"]
        s.items = ([URL(filePath: "/System/Library/CoreServices/Finder.app")] + apps.map { URL(filePath: $0) }).compactMap { DockItem(url: $0, chosen: false) }
        s.items.append(contentsOf: [DockItem(kind: .app, bundleID: "gone.app", path: "/Gone.app", name: "Gone")])
        if var f = DockItem(url: URL(filePath: "/Applications"), chosen: true) { f.name = "Applications"; s.items.append(f) }
        let kinds = DockWidgets.known.map(\.id)
        s.profiles[0].widgets = [PlacedWidget(kind: kinds.first ?? "clock"), PlacedWidget(kind: kinds.first ?? "clock", size: .wide), PlacedWidget(kind: kinds.last ?? "note")]
        s.behavior.showsRunning = false
        return s
    }

    private struct Bar: View {
        let title: String, size: CGSize
        var point: Bool = false
        let change: (inout DockSettings) -> Void
        @State private var model = DockModel()
        var body: some View {
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [.teal, .indigo.opacity(0.7), .orange.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)
                DockBarView(model: model)
                Text(verbatim: title).font(.caption2).padding(4)
            }
            .frame(width: size.width, height: size.height).clipped().environment(\.layoutDirection, .leftToRight)
            .onAppear {
                var s = DockPictures.sample(); change(&s)
                model.settings = s; model.canvas = size
                if point { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { let l = model.layout(); if l.tiles.count > 3 { let r = model.tileRect(l.tiles[3], l); model.pointer = CGPoint(x: r.midX, y: r.midY) } } }
            }
        }
    }

    private struct BarSheet: View {
        var body: some View {
            let size = CGSize(width: 1100, height: 146)
            VStack(spacing: 4) {
                Bar(title: "apart, lift, hovered", size: size, point: true) { _ in }
                Bar(title: "one bar, magnify, hovered", size: size, point: true) { $0.look.arrangement = .oneBar; $0.look.hover = .magnify; $0.look.magnified = 84 }
                Bar(title: "names always, frosted, tinted", size: size) { $0.look.labels = .always; $0.look.material = .frosted; $0.look.tint = .init(red: 0.2, green: 0.5, blue: 0.9) }
                Bar(title: "solid, widgets first, small", size: size) { $0.look.material = .solid; $0.look.widgetSide = .before; $0.look.iconSize = 24; $0.look.radius = 10 }
                Bar(title: "too many: pages", size: size) { s in s.look.iconSize = 64; s.profiles[0].widgets = (0..<9).map { _ in PlacedWidget(kind: s.profiles[0].widgets[0].kind, size: .wide) } }
                Bar(title: "too many: stack", size: size) { s in s.behavior.overflow = .stack; s.look.arrangement = .oneBar; s.profiles[0].widgets = (0..<14).map { _ in PlacedWidget(kind: s.profiles[0].widgets[0].kind, size: .wide) } }
            }
        }
    }

    private struct SideSheet: View {
        var body: some View {
            let size = CGSize(width: 247, height: 700)
            HStack(spacing: 4) {
                Bar(title: "left, lift", size: size, point: true) { $0.look.edge = .left }
                Bar(title: "right, magnify", size: size, point: true) { $0.look.edge = .right; $0.look.hover = .magnify; $0.look.arrangement = .oneBar }
                Bar(title: "left, names", size: size) { $0.look.edge = .left; $0.look.labels = .always }
                Bar(title: "right, names only", size: size, point: true) { $0.look.edge = .right; $0.look.hover = .name; $0.look.iconSize = 36 }
            }
        }
    }

    private struct CardSheet: View {
        @State private var model = DockModel()
        private let folder = DockTest.sampleFolder()
        private func item(_ change: (inout DockItem) -> Void) -> DockItem {
            var i = DockItem(url: folder, chosen: true) ?? DockItem(kind: .folder)
            change(&i); return i
        }
        private func card(_ v: some View) -> some View { v.fixedSize().modifier(DockCardGlass()).background(.regularMaterial, in: .rect(cornerRadius: 22)) }
        private func content(_ c: DockCards.Card) -> some View { DockCardContent(card: c, model: model) }
        var body: some View {
            let id = model.settings.profile(model.profileID).widgets
            DockFlow(spacing: 12) {
                card(DockFolderCard(item: item { _ in }, profile: UUID()))
                card(DockFolderCard(item: item { $0.folder.layout = .days }, profile: UUID()))
                card(DockPreviewPage(item: DownloadItem(url: folder.appending(path: "notes.md"), name: "notes.md", size: 900, added: .now, kind: "", isFolder: false, isPartial: false)) {})
                card(DockFolderCard(item: item { $0.folder.limit = 3; $0.folder.showsFreeSpace = false }, profile: UUID()))
                card(DockFolderCard(item: item { $0.folder.mayRead = false }, profile: UUID()))
                card(DockFolderCard(item: item { $0.path = "/no/where" }, profile: UUID()))
                card(content(.trash))
                if id.count > 2 { card(content(.widget(id[0].id))); card(content(.options(id[0].id))) }
                card(content(.stack))
            }
            .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .onAppear {
                var s = DockPictures.sample(); s.behavior.overflow = .stack
                s.profiles[0].widgets += (0..<10).map { _ in PlacedWidget(kind: s.profiles[0].widgets[0].kind, size: .wide) }
                model.settings = s; model.canvas = CGSize(width: 1100, height: 200)
            }
        }
    }

    /// The Mac's Dock hidden, hidden without Makista opening at login, and refused for that reason.
    private struct MacDockSheet: View {
        @State private var guards: [DockGuard] = []
        var body: some View {
            Form { ForEach(guards.indices, id: \.self) { MacDockSection(settings: .constant({ var s = DockSettings(); s.enabled = true; s.hidesMacDock = true; return s }()), guardian: guards[$0]) } }
                .formStyle(.grouped)
                .task {
                    for (i, (before, after)) in [(true, true), (true, false), (false, false)].enumerated() {
                        let items = DockTest.Items(isOn: before, allows: false)
                        let g = DockGuard(standIn: DockStandIn(preferences: MemoryDockPreferences(), folder: DockTest.folder("shot\(i)")), startWatcher: { DockTest.helper() }, login: { items.answer($0) })
                        g.set(hidden: true); await g.settle()
                        items.isOn = after; await g.lookAtLogin()
                        guards.append(g)
                    }
                }
        }
    }

    private struct PageShot: View {
        let tab: DockPage.Tab
        var enabled = true
        @State private var settings = DockSettings()
        var body: some View {
            DockPage(settings: $settings, tab: tab).onAppear {
                if !enabled { return }
                var s = DockPictures.sample()
                s.enabled = true
                s.look.tint = .init(red: 0.2, green: 0.5, blue: 0.9); s.look.hover = .magnify
                s.behavior.displays = .chosen; s.behavior.showsRecent = true
                s.behavior.toggleShortcut = .init(0)
                s.addProfile(DockProfile(name: t("Work", "کار"), symbol: "briefcase", ownItems: [], frontApps: ["com.apple.mail"]))
                settings = s
            }
        }
    }
}
#endif
