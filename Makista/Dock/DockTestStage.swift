#if DEBUG
import AppKit
import SwiftUI

/// The real panels, but far outside the screen and with made-up windows, pointers and drags.
extension DockTest {
    private final class Drag: NSObject, NSDraggingInfo {
        let draggingPasteboard = NSPasteboard.withUniqueName()
        var draggingDestinationWindow: NSWindow? { nil }
        var draggingSourceOperationMask: NSDragOperation = [.copy, .move, .generic]
        var draggingLocation: NSPoint { .zero }
        var draggedImageLocation: NSPoint { .zero }
        var draggedImage: NSImage? { nil }
        var draggingSource: Any? { nil }
        var draggingSequenceNumber: Int { 1 }
        var draggingFormation = NSDraggingFormation.default
        var animatesToDestination = false
        var numberOfValidItemsForDrop = 1
        var springLoadingHighlight: NSSpringLoadingHighlight { .none }
        func slideDraggedImage(to screenPoint: NSPoint) {}
        func resetSpringLoading() {}
        func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
        @MainActor static func of(_ own: String) -> Drag {
            let drag = Drag(), item = NSPasteboardItem()
            item.setString(own, forType: DockHost.itemType)
            drag.draggingPasteboard.writeObjects([item])
            return drag
        }
        @MainActor static func of(_ files: [URL]) -> Drag { let drag = Drag(); drag.draggingPasteboard.writeObjects(files.map { $0 as NSURL }); return drag }
    }

    static func staging(_ pictures: URL?) async {
        guard let screen = NSScreen.screens.first else { print("SKIP  no display"); return }
        let controller = DockController.shared, cards = DockCards.shared, wasActive = NSApp.isActive
        var s = DockPictures.sample()
        s.look.order = .leftToRight; s.behavior.hideDelay = 0.15
        s.items.append(contentsOf: [DockItem(url: sampleFolder(), chosen: true)].compactMap { $0 })
        controller.settings = s
        let stage = DockStage(display: "test", screen: screen)
        stage.testArea = CGRect(x: -9000, y: -9000, width: 1400, height: 800)
        func refresh() { stage.update(controller.settings, profile: controller.settings.current, screen: screen) }
        refresh()
        await SelfTest.pause(400)
        check("the panel lies along the edge", stage.panel.isVisible && stage.panel.frame.minX == -9000 && stage.panel.frame.minY == -9000 && stage.panel.frame.width == 1400 && stage.model.isShown, "\(stage.panel.frame)")
        check("it can't take the keyboard", !stage.panel.canBecomeKey && !stage.panel.canBecomeMain && stage.panel.styleMask.contains(.nonactivatingPanel))
        check("it joins full-screen apps", stage.panel.collectionBehavior.contains([.canJoinAllSpaces, .fullScreenAuxiliary]))

        let cover = DockSeenWindow(owner: 1, ownerName: "App", layer: 0, alpha: 1, bounds: stage.barForWindows.insetBy(dx: -50, dy: -200))
        stage.see([cover]); await SelfTest.pause(700)
        check("a window in its place sends it away, and nothing is drawn then", !stage.panel.isVisible && !stage.model.isMounted && stage.testStrip.isVisible)
        stage.toggle(); await SelfTest.pause(200)
        check("the shortcut calls it back", stage.panel.isVisible && stage.model.isShown && !stage.testStrip.isVisible)
        stage.toggle(); await SelfTest.pause(700)
        check("and sends it away", !stage.panel.isVisible)
        stage.see([]); await SelfTest.pause(200)
        check("with room again it returns by itself", stage.panel.isVisible && stage.model.isShown)

        stage.see([cover]); await SelfTest.pause(600)
        stage.introduce(); await SelfTest.pause(200)
        check("switched on under a window, it shows itself first", stage.panel.isVisible && stage.model.isShown && stage.presence.isUnwanted)
        stage.see([]); await SelfTest.pause(100)

        let l = stage.model.layout(), tiles = l.tiles
        guard let widget = tiles.first(where: { if case .widget = $0 { true } else { false } }),
              let folder = tiles.last(where: { if case .item(let i) = $0 { i.kind == .folder } else { false } }) else { check("sample tiles", false); return }
        stage.act(widget, .hold); await SelfTest.pause(900)
        let bar = stage.onScreen(stage.model.barRect(l)), card = cards.testPanel
        let place = card?.frame.insetBy(dx: DockCards.pad, dy: DockCards.pad) ?? .zero
        check("press and hold opens the widget's card above the bar", cards.isShown && card?.isVisible == true && place.width > 60 && place.height > 30 && abs(place.minY - bar.maxY - DockCards.gap) <= 1 && cards.size == place.size, "\(place) \(cards.natural)")
        stage.see([cover]); await SelfTest.pause(600)
        check("the bar waits for an open card", stage.panel.isVisible && stage.presence.holds == 1)
        if let pictures, let view = card?.contentView { shoot(view, pictures.appending(path: "live-widget.png")) }
        stage.act(widget, .hold); await SelfTest.pause(900)
        check("a second time closes it and lets the bar go", cards.card == nil && card?.isVisible == false && stage.presence.holds == 0 && !stage.panel.isVisible)
        stage.see([]); await SelfTest.pause(100)
        stage.act(folder, .click); await SelfTest.pause(1500)
        check("a click opens the folder's card", cards.isShown && cards.size.width == 412 && cards.size.height > 150, "\(cards.size)")
        if let pictures, let view = card?.contentView { shoot(view, pictures.appending(path: "live-folder.png")) }
        stage.act(folder, .click); await SelfTest.pause(40)
        let closing = !cards.isShown
        stage.act(folder, .click); await SelfTest.pause(600)
        check("the same card opens again while it is still fading away", closing && cards.isShown && cards.size.width == 412 && stage.presence.holds == 1, "\(cards.size)")
        let other = DockStage(display: "other", screen: screen)
        other.testArea = CGRect(x: -9000, y: -7000, width: 1400, height: 800)
        other.update(controller.settings, profile: controller.settings.current, screen: screen); await SelfTest.pause(300)
        other.act(folder, .click); await SelfTest.pause(600)
        check("and on another display", cards.isShown && cards.stage === other && cards.size.width == 412 && (card?.frame.minY ?? -9000) > -7100 && stage.presence.holds == 0, "\(cards.size) \(card?.frame ?? .zero)")
        stage.act(folder, .click); await SelfTest.pause(600)
        check("and back", cards.isShown && cards.stage === stage)
        other.close()
        check("Command-H leaves the bar and its cards", !stage.panel.canHide && card?.canHide == false)
        stage.act(.trash, .hold); await SelfTest.pause(500)
        check("another card takes its place", cards.card == .trash && cards.isShown && stage.presence.holds == 1, "\(cards.size)")
        stage.close(); await SelfTest.pause(400)
        check("a bar that goes takes its card along", cards.card == nil && !stage.panel.isVisible)

        // A fresh stage for pointers and drags.
        let two = DockStage(display: "two", screen: screen)
        two.testArea = CGRect(x: -9000, y: -9000, width: 1400, height: 800)
        func again() { two.update(controller.settings, profile: controller.settings.current, screen: screen) }
        again(); await SelfTest.pause(300)
        func middle(_ i: Int, _ off: CGFloat = 0) -> NSPoint { let l = two.model.layout(withDrop: false, pointer: false), r = two.model.tileRect(l.tiles[i], l); return NSPoint(x: r.midX + off, y: r.midY) }
        two.pointerMoved(middle(1))
        check("the pointer is noticed", two.presence.hasPointer && two.model.pointer != nil)
        await SelfTest.pause(400)
        check("and its leaving too, though nobody reports it", !two.presence.hasPointer && two.model.pointer == nil)

        let first = controller.settings.items[0], drag = Drag.of(first.id.uuidString), to = middle(3, 10)
        let answer = two.dragMoved(drag, to)
        let landed = two.dropped(drag); again()
        check("dragging an app moves it", answer == .move && landed && controller.settings.items.firstIndex { $0.id == first.id } == 3, "\(controller.settings.items.map(\.name))")
        let count = controller.settings.items.count
        let new = Drag.of([URL(filePath: "/usr")])
        _ = two.dragMoved(new, middle(1, 27)); let added = two.dropped(new); again()
        check("dropping a folder between icons adds it there", added && controller.settings.items.count == count + 1 && controller.settings.items.firstIndex { $0.path == "/usr" } == 2, "\(controller.settings.items.map(\.name))")
        controller.settings.behavior.isLocked = true; again()
        let locked = Drag.of(first.id.uuidString)
        check("a locked layout stays", two.dragMoved(locked, middle(0)) == [] && !two.dropped(locked))
        controller.settings.behavior.isLocked = false; again()

        // As it comes from the Mac's Dock: Makista was never told that it may look inside.
        controller.settings.editItems(of: controller.settings.current) { items in for i in items.indices { items[i].folder.mayRead = false } }; again()
        let sample = sampleFolder(), kept = controller.settings.items.count, extra = Store.folder.appending(path: "notes.md")
        try? Data("x".utf8).write(to: extra)
        let layout = two.model.layout(withDrop: false, pointer: false)
        if let i = layout.tiles.firstIndex(where: { if case .item(let x) = $0 { x.path == sample.plainPath } else { false } }) {
            let file = Drag.of([extra]), say = two.dragMoved(file, middle(i))
            _ = two.dropped(file); await DockTrash.waitUntilDone()
            check("a file dropped on a folder goes in, under a free name", say == .move && controller.settings.items.count == kept && FileManager.default.fileExists(atPath: sample.plainPath + "/notes 2.md") && !FileManager.default.fileExists(atPath: extra.plainPath))
            try? Data("x".utf8).write(to: extra)
            let copied = Drag.of([extra]); copied.draggingSourceOperationMask = .copy
            let told = two.dragMoved(copied, middle(i)); _ = two.dropped(copied); await DockTrash.waitUntilDone()
            check("from a source that only allows copies it is copied", told == .copy && FileManager.default.fileExists(atPath: sample.plainPath + "/notes 3.md") && FileManager.default.fileExists(atPath: extra.plainPath))
            copied.draggingSourceOperationMask = .link
            let refused = two.dragMoved(copied, middle(i))
            check("what can't go into the folder isn't kept beside it", refused == [] && two.model.drop == nil && !two.dropped(copied) && controller.settings.items.count == kept)
            copied.draggingSourceOperationMask = .copy
            if let bin = layout.tiles.firstIndex(of: .trash) { check("nor does the Trash take it", two.dragMoved(copied, middle(bin)) == [] && !two.dropped(copied) && FileManager.default.fileExists(atPath: extra.plainPath)) }
            [file, copied].forEach { $0.draggingPasteboard.releaseGlobally() }
        } else { check("sample folder in the bar", false) }
        [drag, new, locked].forEach { $0.draggingPasteboard.releaseGlobally() }

        // Menus are built and their items run, but never shown.
        func run(_ menu: DockMenu, _ title: String) -> Bool {
            guard let i = menu.items.firstIndex(where: { $0.title == title }), menu.items[i].isEnabled else { return false }
            menu.performActionForItem(at: i); again(); return true
        }
        let before = controller.settings, copied = before.profiles[0].widgets[0]
        check("a widget's menu duplicates it", run(DockMenus.widget(two, copied), t("Duplicate", "ساختن یک کپی")) && controller.settings.profiles[0].widgets.count == before.profiles[0].widgets.count + 1
              && Set(controller.settings.profiles[0].widgets.map(\.id)).count == controller.settings.profiles[0].widgets.count)
        check("an app's menu removes it and the bar's puts it back", run(DockMenus.app(two, item: before.items[0], app: nil, windows: []), t("Remove from Dock", "برداشتن از داک")) && controller.settings.items.count == before.items.count - 1
              && run(DockMenus.bar(two), t("Put Back “\(before.items[0].name)”", "برگرداندن «\(before.items[0].name)»")) && controller.settings.items == before.items)
        check("locking also locks the menus", run(DockMenus.bar(two), t("Lock Layout", "قفل کردن چیدمان")) && !run(DockMenus.bar(two), t("Add Separator", "افزودن جداکننده")))
        let menus = [DockMenus.bar(two), DockMenus.trash(two), DockMenus.profiles(two), DockMenus.place(two, DockItem(url: sample, chosen: true) ?? before.items[0]), DockMenus.widget(two, copied)]
        check("every menu item has a name", menus.allSatisfy { m in !m.items.isEmpty && m.items.allSatisfy { $0.isSeparatorItem || !$0.title.isEmpty } && m.items.last?.isSeparatorItem == false })
        two.close()
        check("Makista never came to the front", NSApp.isActive == wasActive)
        controller.settings = DockSettings()
    }

    private static func shoot(_ view: NSView, _ to: URL) {
        try? FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: to)
    }
}
#endif
