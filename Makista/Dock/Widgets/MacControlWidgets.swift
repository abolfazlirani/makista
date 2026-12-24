import ImageIO
import MakistaKit
import SwiftUI

// MARK: - Storage

enum StorageWidget: DockWidget {
    static let id = "storage"
    static var title: String { t("Storage", "فضای ذخیره") }
    static let symbol = "internaldrive"
    static let group = DockWidgetGroup.mac
    static var options: [WidgetOption] {
        [.choice("figure", t("Small face shows", "حالت کوچک نشان دهد"), [("used", t("Share in use", "درصد پرشده")), ("free", t("Free space", "فضای خالی"))]),
         .number("low", t("Red when less is free (GB)", "قرمز وقتی کمتر خالی باشد (گیگابایت)"), 1...500, 15), .toggle("drives", t("Drives in the card", "درایوها در کارت"), true)]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { StorageFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { StorageCard(widget: widget) }
    static func tint(_ widget: PlacedWidget) -> Color { (SystemStorage.shared.free ?? .max) < Int64(widget.number("low", 15) * 1e9) ? .red : .accentColor }
}

private struct StorageFace: View {
    let widget: PlacedWidget, height: CGFloat
    private let storage = SystemStorage.shared
    var body: some View {
        let used = storage.usedShare, free = storage.free.map(SystemFormat.storage), tint = StorageWidget.tint(widget)
        Group {
            if widget.size == .wide {
                WideFace(height: height, name: StorageWidget.title, title: free.map { t("\($0) free", "\($0) خالی") } ?? "–", detail: used.map { t("\(percent($0)) used", "\(percent($0)) پر") } ?? "") {
                    FaceRing(height: height, share: used, tint: tint, diameter: 0.64) { FaceSymbol(height: height, name: "internaldrive", size: 0.2) }
                }
            } else {
                SmallFace(height: height, name: StorageWidget.title, value: free.map { t("\($0) free", "\($0) خالی") } ?? "") {
                    if widget.value("figure", "used") == "free", let free {
                        let parts = free.split(separator: " ", maxSplits: 1).map(String.init)
                        FaceStat(height: height, figure: parts.first ?? free, caption: parts.count > 1 ? parts[1] : "", tint: tint == .red ? .red : nil)
                    } else { FaceRing(height: height, share: used, tint: tint, diameter: 0.8) { RingText(height: height, text: used.map(percent) ?? "–") } }
                }
            }
        }
        .watching(storage)
    }
}

private struct StorageCard: View {
    let widget: PlacedWidget
    private let storage = SystemStorage.shared, volumes = SystemVolumes.shared
    @State private var message: String?

    var body: some View {
        WidgetCard(title: StorageWidget.title, symbol: StorageWidget.symbol) {
            if let reading = storage.reading, let free = storage.free, let used = storage.usedShare {
                VStack(alignment: .leading, spacing: 6) {
                    Text(t("\(SystemFormat.storage(free)) free", "\(SystemFormat.storage(free)) خالی")).font(.title2.weight(.semibold))
                    CardBar(share: used, tint: StorageWidget.tint(widget))
                    Text(t("\(SystemFormat.storage(reading.total - free)) of \(SystemFormat.storage(reading.total)) used", "\(SystemFormat.storage(reading.total - free)) از \(SystemFormat.storage(reading.total)) پر شده")).font(.callout).foregroundStyle(.secondary)
                    let clearable = reading.available - reading.free
                    if clearable > 100_000_000, SystemOptions.shared.settings.countPurgeableSpace {
                        Text(t("macOS can clear \(SystemFormat.storage(clearable)) of the free space when it is needed.", "مک هر وقت لازم شود \(SystemFormat.storage(clearable)) از فضای خالی را خودش آزاد می‌کند.")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else { CardLoading() }
            if widget.flag("drives", true) {
                Divider()
                if volumes.volumes.isEmpty { Text(t("No other drives are connected.", "درایو دیگری وصل نیست.")).font(.callout).foregroundStyle(.secondary) }
                else {
                    CardList(items: volumes.volumes, limit: 4) { volume in
                        HStack(spacing: 8) {
                            Image(systemName: volume.kind.symbol).frame(width: 22)
                            RowText(title: volume.name, detail: volume.total > 0 ? t("\(SystemFormat.storage(volume.free)) free", "\(SystemFormat.storage(volume.free)) خالی") : "")
                            Spacer(minLength: 4)
                            IconButton(symbol: "folder", label: t("Show in Finder", "نمایش در Finder")) { NSWorkspace.shared.open(volume.url) }
                            #if !APPSTORE
                            if volumes.ejecting.contains(volume.url) { ProgressView().controlSize(.small) }
                            else { IconButton(symbol: "eject.fill", label: t("Eject \(volume.name)", "خارج کردن \(volume.name)")) { message = nil; Task { message = await volumes.eject(volume) } } }
                            #endif
                        }
                    }
                }
                if let message { Text(message).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .watching(storage, volumes)
    }
}

/// Large buttons, two in a row.
struct Tile: Identifiable { var id: String, symbol: String, title: String, isOn = false, action: @MainActor () -> Void }

struct TileGrid: View {
    let items: [Tile]
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) {
            ForEach(items) { item in
                Button(action: item.action) {
                    VStack(spacing: 6) {
                        Image(systemName: item.symbol).font(.title2).frame(height: 24)
                        Text(item.title).font(.callout).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(item.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    .frame(maxWidth: .infinity, minHeight: 62).background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous)).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Desktop Icons

/// Hides the icons behind a picture of the wallpaper. Finder's settings stay as they are, and the icons are back when this ends or Makista quits.
@MainActor @Observable final class DesktopCover {
    static let shared = DesktopCover()
    private(set) var isOn = false
    /// The wallpaper couldn't be read, so a plain color is shown.
    private(set) var isPlain = false
    private var windows: [NSWindow] = []
    private var look = "wallpaper"
    #if APPSTORE
    /// A picture the user chose for this, since macOS opens no other wallpaper of theirs to Makista.
    private var picture: Data?
    #endif
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var drawing: Task<Void, Never>?

    func toggle(_ look: String) { if isOn { hide() } else { show(look) } }
    #if APPSTORE
    func toggle(_ look: String, picture: Data?) { self.picture = picture; toggle(look) }
    func show(_ look: String, picture: Data?) { self.picture = picture; show(look) }
    /// The picture as a desktop shows it, read away from the main thread.
    static func picture(_ bookmark: Data, size: CGFloat) async -> CGImage? { try? await offMain { KeptFile.find(bookmark).flatMap { read($0, size) } } }
    #endif

    func show(_ look: String) {
        self.look = look
        isOn = true
        if observers.isEmpty {
            let workspace = NSWorkspace.shared.notificationCenter
            for (center, name) in [(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification), (workspace, NSWorkspace.activeSpaceDidChangeNotification)] {
                observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { DesktopCover.shared.draw() } }))
            }
        }
        draw()
    }

    func hide() {
        isOn = false; isPlain = false
        drawing?.cancel()
        observers.forEach { $0.0.removeObserver($0.1) }; observers = []
        windows.forEach { $0.close() }; windows = []
    }

    private func draw() {
        drawing?.cancel()
        let screens = NSScreen.screens
        while windows.count > screens.count { windows.removeLast().close() }
        while windows.count < screens.count { windows.append(Self.window()) }
        drawing = Task {
            var plain = false
            for (screen, window) in zip(screens, windows) {
                window.setFrame(screen.frame, display: false)
                window.backgroundColor = look == "black" ? .black : look == "gray" ? .darkGray : .windowBackgroundColor
                if look == "wallpaper" {
                    var image = await Self.wallpaper(screen)
                    #if APPSTORE
                    if image == nil, let picture { image = await Self.picture(picture, size: Self.size(screen)) }
                    #endif
                    guard !Task.isCancelled else { return }
                    if image == nil { plain = true }
                    let scaling = NSWorkspace.shared.desktopImageOptions(for: screen)?[.imageScaling] as? NSNumber
                    window.contentView?.layer?.contents = image
                    window.contentView?.layer?.contentsGravity = scaling?.uintValue == NSImageScaling.scaleAxesIndependently.rawValue ? .resize : scaling?.uintValue == NSImageScaling.scaleNone.rawValue ? .center : .resizeAspectFill
                } else { window.contentView?.layer?.contents = nil }
                window.orderFrontRegardless()
            }
            isPlain = plain
        }
    }

    private static func window() -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.hasShadow = false; window.animationBehavior = .none
        window.contentView?.wantsLayer = true
        window.contentView?.layer?.masksToBounds = true
        return window
    }

    /// Nil for a moving wallpaper, and for one in a folder that macOS would ask about.
    static func wallpaper(_ screen: NSScreen) async -> CGImage? {
        guard let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        let path = url.path(percentEncoded: false), home = KeptFile.home
        guard !["Desktop", "Documents", "Downloads"].contains(where: { path.hasPrefix("\(home)/\($0)/") }) else { return nil }
        let size = size(screen)
        return try? await offMain { read(url, size) }
    }
    private static func size(_ screen: NSScreen) -> CGFloat { max(screen.frame.width, screen.frame.height) * screen.backingScaleFactor }
    nonisolated private static func read(_ url: URL, _ size: CGFloat) -> CGImage? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: size] as CFDictionary
        return CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options) }
    }
}

enum DesktopIconsWidget: DockWidget {
    static let id = "desktopIcons"
    static var title: String { t("Desktop Icons", "آیکون‌های دسکتاپ") }
    static let symbol = "square.grid.3x3"
    static let group = DockWidgetGroup.mac
    static var looks: [(value: String, title: String)] { [("wallpaper", t("The wallpaper", "تصویر زمینه")), ("gray", t("Gray", "خاکستری")), ("black", t("Black", "سیاه"))] }
    static var options: [WidgetOption] { [.choice("look", t("Cover the icons with", "آیکون‌ها پوشیده شوند با"), looks)] }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { DesktopIconsFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { DesktopIconsCard(widget: widget) }
    #if APPSTORE
    static func click(_ widget: PlacedWidget) -> Bool { DesktopCover.shared.toggle(widget.value("look", "wallpaper"), picture: widget.bookmark("picture")); return true }
    #else
    static func click(_ widget: PlacedWidget) -> Bool { DesktopCover.shared.toggle(widget.value("look", "wallpaper")); return true }
    #endif
}

private struct DesktopIconsFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let hidden = DesktopCover.shared.isOn, state = hidden ? t("Hidden", "پنهان") : t("Showing", "دیده می‌شوند")
        if widget.size == .wide { WideFace(height: height, name: DesktopIconsWidget.title, title: DesktopIconsWidget.title, detail: state) { symbol(hidden) } }
        else { SmallFace(height: height, name: DesktopIconsWidget.title, value: state) { symbol(hidden) } }
    }
    private func symbol(_ hidden: Bool) -> some View { FaceSymbol(height: height, name: hidden ? "eye.slash" : "square.grid.3x3.fill", tint: hidden ? .secondary : .accentColor, size: 0.38) }
}

private struct DesktopIconsCard: View {
    let widget: PlacedWidget
    @State private var look: String?
    #if APPSTORE
    @Environment(\.setWidgetOption) private var setOption
    @State private var picture: Data?

    private func show(_ look: String) { DesktopCover.shared.show(look, picture: picture ?? widget.bookmark("picture")) }

    @ViewBuilder private var note: some View {
        let hasPicture = (picture ?? widget.bookmark("picture")) != nil
        if DesktopCover.shared.isPlain || hasPicture {
            if DesktopCover.shared.isPlain {
                Text(verbatim: "macOS opens only pictures you choose yourself, so a plain color covers the icons. Choose your wallpaper’s picture to see it here.")
                    .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Button(hasPicture ? "Choose Another Picture…" : "Choose the Picture…", action: choose).controlSize(.small)
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.prompt = "Use This Picture"
        if let screen = NSScreen.main { panel.directoryURL = NSWorkspace.shared.desktopImageURL(for: screen)?.deletingLastPathComponent() }
        NSApp.activate()
        panel.begin { answer in
            guard answer == .OK, let url = panel.url, let kept = KeptFile.bookmark(url) else { return }
            picture = kept
            setOption?("picture", url.path(percentEncoded: false))
            setOption?("picture" + PlacedWidget.bookmarkEnding, kept.base64EncodedString())
            if DesktopCover.shared.isOn { show(look ?? widget.value("look", "wallpaper")) }
        }
    }
    #else
    private func show(_ look: String) { DesktopCover.shared.show(look) }

    @ViewBuilder private var note: some View {
        if DesktopCover.shared.isPlain {
            Text(t("This wallpaper can’t be copied, as with moving ones, so a plain color covers the icons.", "از این تصویر زمینه نمی‌شود نسخه گرفت، مثل زمینه‌های متحرک؛ پس یک رنگ ساده آیکون‌ها را می‌پوشاند.")).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        }
    }
    #endif

    var body: some View {
        let cover = DesktopCover.shared, chosen = look ?? widget.value("look", "wallpaper")
        WidgetCard(title: DesktopIconsWidget.title, symbol: DesktopIconsWidget.symbol) {
            Toggle(t("Hide the icons", "آیکون‌ها پنهان شوند"), isOn: Binding(get: { cover.isOn }, set: { $0 ? show(chosen) : cover.hide() })).toggleStyle(.switch)
            Picker(t("Cover with", "پوشیده با"), selection: Binding(get: { chosen }, set: { look = $0; if cover.isOn { show($0) } })) {
                ForEach(DesktopIconsWidget.looks, id: \.value) { Text($0.title).tag($0.value) }
            }
            note
            Text(t("Makista lays a picture over the icons and changes nothing in Finder. While it is there, the desktop itself can’t be clicked. The icons are back when you turn this off or quit Makista.",
                   "مکیستا تصویری روی آیکون‌ها می‌گذارد و چیزی را در Finder تغییر نمی‌دهد. تا وقتی هست، روی خود دسکتاپ نمی‌شود کلیک کرد. با خاموش کردن این یا بستن مکیستا، آیکون‌ها برمی‌گردند."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Profile

/// The Dock's profiles, as the Dock tells them. The Dock fills this in; the widget only shows it and asks for a change.
@MainActor @Observable final class DockProfileLink {
    static let shared = DockProfileLink()
    struct Profile: Identifiable, Equatable { var id: String, name: String, symbol: String }
    var profiles: [Profile] = []
    var current: String?
    @ObservationIgnored var select: ((String) -> Void)?
    @ObservationIgnored var openSettings: (() -> Void)?
    var shown: Profile? { profiles.first { $0.id == current } }
    func next() {
        guard profiles.count > 1 else { return }
        let i = profiles.firstIndex { $0.id == current } ?? -1
        select?(profiles[(i + 1) % profiles.count].id)
    }
}

enum ProfileWidget: DockWidget {
    static let id = "profile"
    static var title: String { t("Profile", "نمایه") }
    static let symbol = "person.crop.rectangle.stack"
    static let group = DockWidgetGroup.mac
    static var options: [WidgetOption] { [.choice("click", t("Click", "کلیک"), [("next", t("Next profile", "نمایهٔ بعدی")), ("card", t("Open the card", "باز کردن کارت"))])] }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { ProfileFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { ProfileCard() }
    static func click(_ widget: PlacedWidget) -> Bool {
        guard widget.value("click", "next") == "next", DockProfileLink.shared.profiles.count > 1 else { return false }
        DockProfileLink.shared.next()
        return true
    }
}

private struct ProfileFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let link = DockProfileLink.shared, shown = link.shown, name = shown?.name ?? ProfileWidget.title
        if widget.size == .wide {
            WideFace(height: height, name: ProfileWidget.title, title: name, detail: link.profiles.count > 1 ? t("\(number(link.profiles.count)) profiles", "\(number(link.profiles.count)) نمایه") : t("Only one profile", "تنها یک نمایه")) { FaceSymbol(height: height, name: shown?.symbol ?? ProfileWidget.symbol) }
        } else { SmallFace(height: height, name: ProfileWidget.title, value: name) { FaceLabel(height: height, symbol: shown?.symbol ?? ProfileWidget.symbol, text: name) } }
    }
}

private struct ProfileCard: View {
    var body: some View {
        let link = DockProfileLink.shared
        WidgetCard(title: ProfileWidget.title, symbol: ProfileWidget.symbol) {
            if link.profiles.count > 1 {
                CardList(items: link.profiles, limit: 9, rowHeight: 32) { profile in
                    Button { link.select?(profile.id) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: profile.symbol).frame(width: 22)
                            Text(profile.name).lineLimit(1)
                            Spacer()
                            if profile.id == link.current { Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                        .font(.callout).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(profile.id == link.current ? .isSelected : [])
                }
            } else {
                CardEmpty(symbol: ProfileWidget.symbol, title: t("Only one profile", "تنها یک نمایه"), advice: t("A profile is a \(Bar.en) with its own widgets. Add another in Makista’s \(Bar.en) settings to switch between them here.", "نمایه، \(Bar.fa)ی با ابزارک‌های خودش است. در تنظیمات \(Bar.fa) مکیستا یکی دیگر اضافه کنید تا این‌جا بینشان جابه‌جا شوید."))
            }
            if let open = link.openSettings { Button(t("\(Bar.en) Settings…", "تنظیمات \(Bar.fa)…"), action: open).controlSize(.small) }
        }
    }
}
