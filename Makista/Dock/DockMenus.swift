import AppKit
import SwiftUI

/// A menu whose items carry their own action.
final class DockMenu: NSMenu {
    private final class Act: NSObject {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
        @objc func go() { run() }
    }
    private var kept: [Act] = []

    @MainActor convenience init(_ name: String = "") {
        self.init(title: name)
        autoenablesItems = false
        userInterfaceLayoutDirection = Store.shared.settings.language.menuDirection
    }

    @discardableResult func add(_ title: String, _ symbol: String? = nil, on: Bool = false, enabled: Bool = true, _ run: @escaping () -> Void) -> NSMenuItem {
        let act = Act(run), item = NSMenuItem(title: title, action: #selector(Act.go), keyEquivalent: "")
        kept.append(act)
        item.target = act
        item.state = on ? .on : .off
        item.isEnabled = enabled
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        addItem(item)
        return item
    }
    func add(_ title: String, _ symbol: String? = nil, _ menu: DockMenu) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        item.submenu = menu
        addItem(item)
    }
    func line() { if !items.isEmpty, items.last?.isSeparatorItem == false { addItem(.separator()) } }

    /// The bar stays while the menu is open.
    @MainActor func show(on stage: DockStage, beside r: CGRect) {
        let point = switch stage.model.look.edge {
        case .bottom: NSPoint(x: r.minX, y: r.minY - size.height - 8)
        case .left: NSPoint(x: r.maxX + 10, y: r.midY - size.height / 2)
        case .right: NSPoint(x: r.minX - size.width - 10, y: r.midY - size.height / 2)
        }
        show(on: stage, at: point)
    }
    @MainActor func show(on stage: DockStage, at point: NSPoint) {
        DockCards.shared.close()
        stage.hold()
        popUp(positioning: nil, at: point, in: stage.host)
        stage.release()
    }
}

@MainActor enum DockMenus {
    private static var controller: DockController { .shared }

    #if APPSTORE
    static func app(_ stage: DockStage, item: DockItem?, app: DockApp?) -> DockMenu {
        let menu = DockMenu(), profile = stage.model.profileID, url = app?.running?.bundleURL ?? item?.url ?? app.map { URL(filePath: $0.path) }
        let locked = controller.settings.behavior.isLocked
        if let url {
            menu.add(t("Open", "باز کردن"), "arrow.up.forward.app") { DockAppList.open(url) }
            menu.add(t("Show in Finder", "نمایش در Finder"), "folder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
        menu.line()
        if let item { menu.add(t("Remove from \(Bar.en)", "برداشتن از \(Bar.fa)"), "minus.circle", enabled: !locked) { controller.remove(item.id.uuidString, from: profile) } }
        else if let url { menu.add(t("Keep in \(Bar.en)", "ماندن در \(Bar.fa)"), "pin", enabled: !locked) { controller.add([url], to: profile, at: pinIndex(profile)) } }
        if item == nil, app?.pid == nil { menu.add(t("Forget Recent Apps", "پاک کردن برنامه‌های اخیر"), "clock.arrow.circlepath") { DockAppList.shared.forgetRecent() } }
        return menu
    }
    #else
    static func app(_ stage: DockStage, item: DockItem?, app: DockApp?, windows: [DockWindowRef]) -> DockMenu {
        let menu = DockMenu(), profile = stage.model.profileID, running = app?.running, url = running?.bundleURL ?? item?.url ?? app.map { URL(filePath: $0.path) }
        if let running {
            for window in windows {
                let title = window.title.isEmpty ? t("Untitled window", "پنجرهٔ بی‌نام") : window.title
                menu.add(title.count > 60 ? title.prefix(58) + "…" : title, window.isMinimized ? "minus.rectangle" : "macwindow") { DockAccess.show(window, of: running) }
            }
            menu.line()
        }
        if running == nil, let url { menu.add(t("Open", "باز کردن"), "arrow.up.forward.app") { DockAppList.open(url) } }
        if let running {
            if running.isHidden { menu.add(t("Show", "نمایش"), "eye") { if let url { DockAppList.open(url) } } }
            else { menu.add(t("Hide", "پنهان کردن"), "eye.slash") { running.hide() } }
        }
        if let url { menu.add(t("Show in Finder", "نمایش در Finder"), "folder") { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
        menu.line()
        let locked = controller.settings.behavior.isLocked
        if let item { menu.add(t("Remove from \(Bar.en)", "برداشتن از \(Bar.fa)"), "minus.circle", enabled: !locked) { controller.remove(item.id.uuidString, from: profile) } }
        else if let url { menu.add(t("Keep in \(Bar.en)", "ماندن در \(Bar.fa)"), "pin", enabled: !locked) { controller.add([url], to: profile, at: pinIndex(profile)) } }
        if item == nil, app?.pid == nil { menu.add(t("Forget Recent Apps", "پاک کردن برنامه‌های اخیر"), "clock.arrow.circlepath") { DockAppList.shared.forgetRecent() } }
        if let running {
            menu.line()
            menu.add(t("Quit", "بستن برنامه"), "xmark") { running.terminate() }
            let force = menu.add(t("Force Quit", "بستن اجباری"), "xmark.octagon") { running.forceTerminate() }
            force.isAlternate = true
            force.keyEquivalentModifierMask = .option
        }
        return menu
    }
    #endif

    /// After the last app, before the folders.
    private static func pinIndex(_ profile: UUID) -> Int { (controller.settings.items(of: profile).lastIndex { $0.kind == .app } ?? -1) + 1 }

    static func separator(_ stage: DockStage, _ item: DockItem) -> DockMenu {
        let menu = DockMenu(), profile = stage.model.profileID
        menu.add(t("Remove Separator", "برداشتن جداکننده"), "minus.circle", enabled: !controller.settings.behavior.isLocked) { controller.remove(item.id.uuidString, from: profile) }
        return menu
    }

    static func place(_ stage: DockStage, _ item: DockItem) -> DockMenu {
        let menu = DockMenu(), profile = stage.model.profileID
        func edit(_ change: @escaping (inout DockFolderView) -> Void) {
            controller.settings.editItems(of: profile) { items in if let i = items.firstIndex(where: { $0.id == item.id }) { change(&items[i].folder) } }
        }
        if let url = item.url {
            menu.add(t("Open", "باز کردن"), "arrow.up.forward.app") { DockFar.go(to: url) }
            menu.add(t("Show in Finder", "نمایش در Finder"), "folder") { DockFar.go(to: url, reveals: true) }
        }
        if item.kind == .folder {
            menu.line()
            let view = DockMenu(), sort = DockMenu()
            for l in DockFolderView.Layout.allCases { view.add(l.title, l.symbol, on: item.folder.layout == l) { edit { $0.layout = l } } }
            for s in DockFolderView.Sort.allCases { sort.add(s.title, on: item.folder.sort == s) { edit { $0.sort = s } } }
            menu.add(t("View As", "نوع نمایش"), "square.grid.2x2", view)
            menu.add(t("Sort By", "مرتب‌سازی"), "arrow.up.arrow.down", sort)
        }
        menu.line()
        menu.add(t("Remove from \(Bar.en)", "برداشتن از \(Bar.fa)"), "minus.circle", enabled: !controller.settings.behavior.isLocked) { controller.remove(item.id.uuidString, from: profile) }
        return menu
    }

    #if !APPSTORE
    static func trash(_ stage: DockStage) -> DockMenu {
        let menu = DockMenu(), full = DockIcons.trashIsFull()
        menu.add(t("Open", "باز کردن"), "arrow.up.forward.app") { DockTrash.open() }
        menu.add(t("Empty Trash…", "خالی کردن سطل زباله…"), "trash.slash", enabled: full != false) { DockTrash.askToEmpty() }
        return menu
    }
    #endif

    static func widget(_ stage: DockStage, _ widget: PlacedWidget) -> DockMenu {
        let menu = DockMenu(), profile = stage.model.profileID, locked = controller.settings.behavior.isLocked, kind = DockWidgets.kind(widget.kind)
        func edit(_ change: @escaping (inout DockProfile, Int) -> Void) {
            controller.settings.editProfile(profile) { p in if let i = p.widgets.firstIndex(where: { $0.id == widget.id }) { change(&p, i) } }
        }
        func open(_ card: DockCards.Card) {
            let tile = DockTile.widget(widget)
            DockCards.shared.toggle(card, on: stage, beside: stage.model.tileRect(tile, stage.model.layout()))
        }
        if let kind {
            menu.add(t("Open", "باز کردن"), kind.symbol) { open(.widget(widget.id)) }
            if !kind.options.isEmpty { menu.add(t("Options…", "گزینه‌ها…"), "slider.horizontal.3") { open(.options(widget.id)) } }
            if kind.sizes.count > 1 {
                menu.line()
                for size in kind.sizes { menu.add(size.title, on: widget.size == size) { edit { p, i in p.widgets[i].size = size } } }
            }
            menu.line()
            menu.add(t("Duplicate", "ساختن یک کپی"), "plus.square.on.square", enabled: !locked) { edit { p, i in var copy = p.widgets[i]; copy.id = UUID(); p.widgets.insert(copy, at: i + 1) } }
        }
        menu.add(t("Remove from \(Bar.en)", "برداشتن از \(Bar.fa)"), "minus.circle", enabled: !locked) { controller.remove(widget.id.uuidString, from: profile) }
        return menu
    }

    static func profiles(_ stage: DockStage) -> DockMenu {
        let menu = DockMenu()
        for p in controller.settings.profiles { menu.add(p.displayName, p.symbol, on: p.id == stage.model.profileID) { controller.pick(p.id) } }
        return menu
    }

    /// The menu of the bar's empty parts.
    static func bar(_ stage: DockStage) -> DockMenu {
        let menu = DockMenu(), profile = stage.model.profileID, settings = controller.settings, locked = settings.behavior.isLocked
        menu.add(t("Add App…", "افزودن برنامه…"), "plus.app", enabled: !locked) { controller.chooseItems(apps: true, for: profile) }
        menu.add(t("Add Folder or File…", "افزودن پوشه یا فایل…"), "folder.badge.plus", enabled: !locked) { controller.chooseItems(apps: false, for: profile) }
        menu.add(t("Add Separator", "افزودن جداکننده"), "square.split.2x1", enabled: !locked) { controller.settings.editItems(of: profile) { $0.append(.separator()) } }
        if !locked, !DockWidgets.all.isEmpty {
            let groups = DockMenu()
            for group in DockWidgetGroup.allCases {
                let kinds = DockWidgets.all.filter { $0.group == group }, list = DockMenu()
                for kind in kinds { list.add(kind.title, kind.symbol) { controller.addWidget(kind, to: profile) } }
                if !kinds.isEmpty { groups.add(group.title, nil, list) }
            }
            menu.add(t("Add Widget", "افزودن ابزارک"), "square.grid.2x2", groups)
        }
        if let gone = controller.removed { menu.add(t("Put Back “\(gone.name)”", "برگرداندن «\(gone.name)»"), "arrow.uturn.backward") { controller.putBack() } }
        menu.line()
        let edges = DockMenu(), hiding = DockMenu()
        for e in DockEdge.allCases { edges.add(e.title, e.symbol, on: settings.look.edge == e) { controller.settings.look.edge = e } }
        for h in DockHiding.allCases { hiding.add(h.title, on: settings.behavior.hiding == h) { controller.settings.behavior.hiding = h } }
        menu.add(t("Place", "جا"), "rectangle.bottomthird.inset.filled", edges)
        menu.add(t("Hiding", "پنهان شدن"), "eye.slash", hiding)
        if settings.profiles.count > 1 { menu.add(t("Profiles", "نمایه‌ها"), "rectangle.stack", profiles(stage)) }
        menu.line()
        menu.add(t("Lock Layout", "قفل کردن چیدمان"), "lock", on: locked) { controller.settings.behavior.isLocked.toggle() }
        menu.add(t("\(Bar.en) Settings…", "تنظیمات \(Bar.fa)…"), "gearshape") { controller.openSettings() }
        menu.add(t("Turn Makista’s \(Bar.en) Off", "خاموش کردن \(Bar.fa) مکیستا"), "power") { controller.settings.enabled = false }
        return menu
    }
}

// MARK: Names of the choices

@MainActor extension DockEdge {
    var title: String { switch self { case .bottom: t("Bottom", "پایین"); case .left: t("Left", "چپ"); case .right: t("Right", "راست") } }
    var symbol: String { switch self { case .bottom: "rectangle.bottomthird.inset.filled"; case .left: "rectangle.leftthird.inset.filled"; case .right: "rectangle.rightthird.inset.filled" } }
}
@MainActor extension DockHiding {
    var title: String {
        switch self {
        #if !APPSTORE
        case .smart: t("When a window needs the space", "وقتی پنجره‌ای جا لازم دارد")
        #endif
        case .always: t("Always hide", "همیشه پنهان")
        case .never: t("Never hide", "همیشه پیدا")
        }
    }
}
@MainActor extension DockFolderView.Layout {
    var title: String { self == .grid ? t("Grid", "شبکه‌ای") : t("List by Day", "فهرست روزبه‌روز") }
    var symbol: String { self == .grid ? "square.grid.2x2" : "list.bullet" }
}
@MainActor extension DockFolderView.Sort {
    var title: String { switch self { case .added: t("Date Added", "تاریخ اضافه‌شدن"); case .name: t("Name", "نام"); case .kind: t("Kind", "نوع"); case .size: t("Size", "حجم") } }
}
@MainActor extension WidgetSize { var title: String { self == .small ? t("Small", "کوچک") : t("Wide", "پهن") } }
