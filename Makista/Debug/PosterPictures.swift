#if DEBUG && !APPSTORE
import MakistaKit
import SwiftUI

/// The app's own parts, sharp and on a clear ground, for the posters in the README: `Makista --snapshot DIR --posters`.
/// The contents are made up and everything is drawn far outside the screen.
@MainActor enum PosterPictures {
    static func run(_ folder: String) async {
        guard Store.folder.path.contains("MakistaTest") else { print("NOT A TEST FOLDER"); return }
        let dir = URL(filePath: folder)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for language in AppLanguage.written {
            AppLanguage.use(language)
            let tag = pick("en", "fa"), s = SharedStore.shared
            s.notes = [Note(text: pick("Ideas for the talk\nStart with the short demo\nKeep the slides plain\nLeave ten minutes for questions", "ایده‌های سخنرانی\nاول نمایش کوتاه\nاسلایدها ساده باشد\nده دقیقه برای پرسش‌ها")), Note(text: pick("Bread, cheese, tea", "نان، پنیر، چای")), Note(text: pick("Book for the train", "کتاب برای قطار"))]
            s.todos = [pick("Water the plants", "آب دادن گلدان‌ها"), pick("Book the train", "رزرو بلیت قطار")].map { ToDo(text: $0) }
            s.colors = ["#E9702A", "#1B6645", "#F8E3C0", "#3478F6"].compactMap { SharedColor(hex: $0) }
            for (name, kinds) in [("dock", ["clock", "timer", "activity"]), ("dock-small", ["clock", "timer"])] {
                seedTimers(); await draw(Bar(kinds: kinds), 1180, 170, dir, "\(name)-\(tag)", dark: true)
            }
            if let timer = DockWidgets.all.first(where: { $0.id == "timer" }) {
                seedTimers(2)
                await draw(card(timer), 340, 380, dir, "timer-\(tag)", dark: true)
            }
            for app in [IslandApp.timer, .notes, .color] { seedTimers(); await island(app, dir, "island-\(app)-\(tag)") }
        }
        print("DONE")
    }

    /// Fresh before every picture, so that all pictures show the same times.
    private static func seedTimers(_ count: Int = 4) {
        SharedStore.shared.timers = Array([RunningTimer(label: pick("Tea", "چای"), duration: 260), RunningTimer(label: pick("Bread", "نان"), duration: 1500), RunningTimer(label: pick("Reading", "مطالعه"), duration: 2700), RunningTimer(label: pick("A walk", "پیاده‌روی"), duration: 3900)].prefix(count))
    }
    private static func card<W: DockWidget>(_ kind: W.Type) -> some View {
        WidgetShots.plate(WidgetShots.card(kind, PlacedWidget(kind: kind.id, size: .wide)), 20)
    }

    private struct Bar: View {
        let kinds: [String]
        @State private var model = DockModel()
        var body: some View {
            DockBarView(model: model).frame(width: 1180, height: 170).environment(\.layoutDirection, .leftToRight).onAppear {
                var s = DockPictures.sample()
                s.items.removeAll { $0.name == "Gone" }
                s.profiles[0].widgets = kinds.map { PlacedWidget(kind: $0, size: .wide) }
                s.look.arrangement = .oneBar; s.look.material = .solid; s.look.hover = .magnify; s.look.magnified = 84
                model.settings = s; model.canvas = CGSize(width: 1180, height: 170)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { let l = model.layout(); if l.tiles.count > 3 { let r = model.tileRect(l.tiles[3], l); model.pointer = CGPoint(x: r.midX, y: r.midY) } }
            }
        }
    }

    private static func island(_ app: IslandApp, _ dir: URL, _ name: String) async {
        IslandController.shared.settings = IslandSettings()
        IslandController.shared.model.app = app
        let place = IslandPlace(display: 0)
        place.metrics = IslandMetrics(preview: 640, settings: IslandSettings())
        place.isOpen = true
        await draw(IslandRoot(place: place).frame(maxHeight: .infinity, alignment: .top), 640, place.metrics.open.height + 20, dir, name, dark: true)
    }

    private static func draw(_ view: some View, _ w: CGFloat, _ h: CGFloat, _ dir: URL, _ name: String, dark: Bool) async {
        let language = Store.shared.settings.language
        let window = NSWindow(contentRect: NSRect(x: -9000, y: 0, width: w, height: h), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.isOpaque = false; window.backgroundColor = .clear
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: view.frame(width: w, height: h).environment(\.layoutDirection, language.direction).environment(\.locale, language.locale))
        host.sizingOptions = []
        window.contentView = host
        window.orderFrontRegardless()
        await SelfTest.pause(2200)
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appending(path: name + ".png"))
            print(name, rep.pixelsWide, rep.pixelsHigh)
        }
        window.contentView = nil; window.close()
    }
}
#endif
