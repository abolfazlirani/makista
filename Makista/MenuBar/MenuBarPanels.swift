import AppKit
import MakistaKit
import SwiftUI

/// The one panel that can be open under an item.
@MainActor @Observable final class MenuBarPanels {
    static let shared = MenuBarPanels()

    private(set) var item: UUID?
    private(set) var isShown = false
    /// Counts openings, so that each is laid out and measured anew.
    private(set) var opening = 0
    private(set) var natural = CGSize.zero
    private(set) var room = CGSize(width: 600, height: 600)
    @ObservationIgnored private(set) weak var controller: MenuBarController?
    @ObservationIgnored private var panel: DockCardPanel?
    @ObservationIgnored private var anchor = CGRect.zero
    @ObservationIgnored private var area = CGRect.zero
    @ObservationIgnored private var closed: () -> Void = {}
    @ObservationIgnored private var monitors: [Any] = []
    @ObservationIgnored private var keyboard: NSObjectProtocol?
    @ObservationIgnored private var leaving: Task<Void, Never>?

    static let pad: CGFloat = 16
    var size: CGSize { CGSize(width: min(natural.width, room.width), height: min(natural.height, room.height)) }

    func toggle(_ id: UUID, of controller: MenuBarController, under frame: CGRect?, closed: @escaping () -> Void) {
        if item == id, isShown, self.controller === controller { close(); return }
        open(id, of: controller, under: frame, closed: closed)
    }

    private func open(_ id: UUID, of controller: MenuBarController, under frame: CGRect?, closed: @escaping () -> Void) {
        #if DEBUG
        // Nothing a test does may appear on the screen.
        if Store.testFolder != nil { item = id; isShown = true; self.controller = controller; self.closed = closed; return }
        #endif
        leaving?.cancel(); leaving = nil
        if item != nil, item != id { self.closed() }
        // Without a place macOS tells of, the click itself says where the item is.
        let pointer = NSEvent.mouseLocation, frame = frame ?? CGRect(x: pointer.x, y: pointer.y, width: 1, height: 1)
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) } ?? NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        guard let screen else { closed(); return }
        area = screen.visibleFrame
        anchor = CGRect(x: frame.minX, y: min(frame.minY, area.maxY), width: frame.width, height: frame.height)
        room = CGSize(width: area.width - 16, height: max(160, anchor.minY - area.minY - 18))
        self.controller = controller; self.closed = closed
        natural = .zero; isShown = false
        item = id; opening += 1
        let panel = panel ?? make()
        self.panel = panel
        // Seen only once the content has said how large it is.
        panel.setFrame(Self.frame(room, under: anchor, in: area), display: true)
        panel.orderFrontRegardless()
        // The app in front stays in front, as under a menu, but Escape and Tab come here.
        panel.makeKey()
        listen()
    }

    func close(of controller: MenuBarController, item id: UUID? = nil) { if self.controller === controller, id == nil || id == item { close() } }

    func close() {
        guard item != nil, leaving == nil else { return }
        isShown = false
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        if let keyboard { NotificationCenter.default.removeObserver(keyboard) }
        keyboard = nil
        let closed = closed
        self.closed = {}
        #if DEBUG
        if Store.testFolder != nil { item = nil; closed(); return }
        #endif
        leaving = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let self else { return }
            leaving = nil; item = nil
            panel?.orderOut(nil)
        }
        closed()
    }

    func measured(_ new: CGSize) {
        guard new.width > 1, new.height > 1, item != nil, leaving == nil, panel != nil else { return }
        natural = CGSize(width: new.width.rounded(.up), height: new.height.rounded(.up))
        panel?.setFrame(Self.frame(size, under: anchor, in: area), display: true)
        if !isShown { isShown = true }
    }

    /// Under the item and centered on it, never past the screen's edge.
    nonisolated static func frame(_ size: CGSize, under anchor: CGRect, in area: CGRect) -> CGRect {
        let x = max(area.minX + 8, min(anchor.midX - size.width / 2, area.maxX - size.width - 8))
        return CGRect(x: x.rounded(), y: (anchor.minY - 6 - size.height).rounded(), width: size.width, height: size.height).insetBy(dx: -16, dy: -16)
    }

    private func make() -> DockCardPanel {
        let panel = DockCardPanel()
        panel.becomesKeyOnlyIfNeeded = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.onCancel = { [weak self] in self?.close() }
        let host = IslandHostingView(rootView: MenuBarPanelRoot(panels: self))
        host.sizingOptions = []
        panel.contentView = host
        return panel
    }

    private func listen() {
        guard monitors.isEmpty else { return }
        // A click on the item itself arrives as one of its own and closes the panel there.
        func outside() { if NSApp.modalWindow == nil, !anchor.insetBy(dx: -2, dy: -8).contains(NSEvent.mouseLocation) { close() } }
        // The mouse, unlike the keyboard, may be watched without a permission.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { _ in MainActor.assumeIsolated { outside() } }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { event in
            // Other panels are what this one opened, such as the color picker.
            MainActor.assumeIsolated { if let w = event.window, !(w is NSPanel) { outside() } }
            return event
        }) { monitors.append(m) }
        // A panel hears of Escape by itself only while a text field in it has the keyboard.
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            MainActor.assumeIsolated { if let self, let panel = self.panel, event.window === panel, self.closes(panel, event) { true } else { false } } ? nil : event
        }) { monitors.append(m) }
        keyboard = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            // Who has the keyboard next is known a moment later.
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.lostKeyboard() } }
        }
    }
    /// Closes the panel for Escape, unless that takes back a half-typed character first.
    private func closes(_ panel: NSWindow, _ event: NSEvent) -> Bool {
        guard event.keyCode == 53, (panel.firstResponder as? NSTextView)?.hasMarkedText() != true else { return false }
        close()
        return true
    }
    private func lostKeyboard() {
        guard let panel, keyboard != nil else { return }
        // As with the mouse, a click on the item closes the panel by itself.
        let isOnItem = NSEvent.pressedMouseButtons != 0 && anchor.insetBy(dx: -2, dy: -8).contains(NSEvent.mouseLocation)
        if NSApp.modalWindow == nil, !isOnItem, !Self.stays(panel, with: NSApp.keyWindow) { close() }
    }
    /// Whether the panel stays while this window has the keyboard: itself, or something it opened, such as a popover, a sheet or the color picker.
    static func stays(_ panel: NSWindow, with key: NSWindow?) -> Bool {
        guard let key else { return false }
        return key is NSPanel || key.parent === panel || key.sheetParent === panel
    }

    #if DEBUG
    func testPanel() -> DockCardPanel { make() }
    func testKey(_ panel: NSWindow, _ event: NSEvent) -> Bool { closes(panel, event) }
    #endif
}

/// Glass around the content, which scrolls when the screen is too low for it.
private struct MenuBarPanelRoot: View {
    let panels: MenuBarPanels
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let size = panels.size, language = Store.shared.settings.language, fits = panels.natural.height <= panels.room.height + 1
        ZStack(alignment: .top) {
            Color.clear
            if let item = panels.item, let controller = panels.controller {
                ScrollView(.vertical) {
                    MenuBarPanelContent(item: item, controller: controller).fixedSize()
                        .environment(\.layoutDirection, language.direction)
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { panels.measured($0) }
                        .id(panels.opening)
                }
                .scrollDisabled(fits).scrollIndicators(fits ? .hidden : .automatic)
                .frame(width: max(size.width, 1), height: max(size.height, 1))
                .modifier(DockCardGlass())
                .scaleEffect(panels.isShown || reduceMotion ? 1 : 0.94, anchor: .top)
                .opacity(panels.isShown ? 1 : 0)
                .animation(panels.isShown ? .spring(response: 0.24, dampingFraction: 0.85) : .easeOut(duration: 0.12), value: panels.isShown)
                .padding(MenuBarPanels.pad)
            }
        }
        .environment(\.layoutDirection, .leftToRight).environment(\.locale, language.locale)
    }
}

/// An item's own card, a combined item's readings, or the items that had no room.
struct MenuBarPanelContent: View {
    let item: UUID
    let controller: MenuBarController
    @State private var chosen: UUID?

    init(item: UUID, controller: MenuBarController, chosen: UUID? = nil) { self.item = item; self.controller = controller; _chosen = State(initialValue: chosen) }

    var body: some View {
        if item == MenuBarController.more { gathered } else if let found = controller.settings.items.first(where: { $0.id == item }) { content(found) }
    }

    @ViewBuilder private func content(_ item: MenuBarItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if item.isCombined {
                let current = item.parts.first { $0.id == chosen } ?? item.parts.first
                VStack(alignment: .leading, spacing: 8) {
                    Text(item.title).font(.headline).lineLimit(1).accessibilityAddTraits(.isHeader)
                    MenuBarParts(parts: item.parts, settings: controller.settings, chosen: current?.id) { chosen = $0 }
                }
                .padding([.horizontal, .top], 14).padding(.bottom, 2).frame(minWidth: 300, maxWidth: .infinity)
                if let current { Divider().padding(.horizontal, 14).padding(.top, 8); card(current) }
            } else if let part = item.parts.first { card(part) }
            HStack {
                Spacer()
                IconButton(symbol: "slider.horizontal.3", label: t("Options", "گزینه‌ها")) { controller.asked = item.id; MenuBarPanels.shared.close(); controller.openSettings() }.foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12).padding(.bottom, 8).padding(.top, -8)
        }
        .inMakistaLanguage()
    }

    private func card(_ part: MenuBarPart) -> some View {
        MenuBarCard(part: part).id(part.id).environment(\.setWidgetOption) { key, value in controller.change { $0.edit(part: part.id) { $0.options[key] = value } } }
    }

    @ViewBuilder private var gathered: some View {
        let items = controller.waiting.compactMap { id in controller.settings.items.first { $0.id == id } }
        if let chosen, let item = items.first(where: { $0.id == chosen }) {
            VStack(alignment: .leading, spacing: 0) {
                Button { self.chosen = nil } label: { Label(t("More items", "موردهای بیشتر"), systemImage: "chevron.backward").font(.callout) }.buttonStyle(.borderless).padding([.horizontal, .top], 14)
                AnyView(content(item))
            }
        } else if items.isEmpty {
            CardEmpty(symbol: "menubar.rectangle", title: t("Everything fits", "همه جا شده‌اند"), advice: "").padding(16).frame(width: 280).inMakistaLanguage()
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text(t("More items", "موردهای بیشتر")).font(.headline).accessibilityAddTraits(.isHeader)
                ForEach(items) { item in MenuBarItemRow(item: item, settings: controller.settings) { if item.action == .panel { chosen = item.id } else { controller.act(item) } } }
                Text(t("These had no room in the menu bar.", "این‌ها در نوار منو جا نشدند.")).font(.caption).foregroundStyle(.secondary)
            }
            .padding(16).frame(width: 300).inMakistaLanguage()
        }
    }
}

/// An item as a button, with its picture as the menu bar would show it.
struct MenuBarItemRow: View {
    let item: MenuBarItem, settings: MenuBarSettings
    let open: () -> Void
    var body: some View {
        Button(action: open) {
            // A combined item may need the whole width for itself.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { Text(item.title).font(.callout).lineLimit(1).fixedSize(); Spacer(minLength: 8); MenuBarLivePicture(item: item, settings: settings) }
                VStack(alignment: .leading, spacing: 2) { Text(item.title).font(.callout).lineLimit(1); MenuBarLivePicture(item: item, settings: settings).frame(maxWidth: 260, alignment: .leading).clipped() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 5).background(.primary.opacity(0.06), in: .rect(cornerRadius: 9)).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// The readings of a combined item. A click shows the card of one.
private struct MenuBarParts: View {
    let parts: [MenuBarPart], settings: MenuBarSettings, chosen: UUID?
    let choose: (UUID) -> Void
    var body: some View {
        VStack(spacing: 4) {
            ForEach(parts) { part in
                Button { choose(part.id) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: part.symbol.isEmpty ? part.kind.symbol : part.symbol).frame(width: 20).foregroundStyle(.secondary)
                        Text(part.kind.title).font(.callout).lineLimit(1)
                        Spacer(minLength: 8)
                        MenuBarLivePicture(item: MenuBarItem(id: part.id, [Self.plain(part)]), settings: settings)
                    }
                    .padding(.horizontal, 9).padding(.vertical, 2).background(.primary.opacity(part.id == chosen ? 0.12 : 0.04), in: .rect(cornerRadius: 8)).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityAddTraits(part.id == chosen ? .isSelected : [])
            }
        }
    }
    /// Its symbol already stands at the start of the row.
    private static func plain(_ part: MenuBarPart) -> MenuBarPart {
        var part = part
        switch part.style ?? part.kind.style {
        case .symbolFigure, .nameFigure: part.style = .figure
        case .symbolGraph: part.style = part.kind.styles.contains(.graphFigure) ? .graphFigure : .graph
        default: break
        }
        return part
    }
}

/// An item's picture that keeps itself up to date while it is on screen.
struct MenuBarLivePicture: View {
    let item: MenuBarItem, settings: MenuBarSettings
    var body: some View {
        // Paused outside a window on the screen, as every timeline is.
        TimelineView(.periodic(from: .now, by: max(1, item.parts.compactMap(MenuBarFaces.pace).min() ?? 60))) { _ in
            let entries = item.parts.map { ($0, MenuBarFaces.face($0, .now)) }
            MenuBarPictureView(picture: MenuBarPicture.of(item, entries, settings)).fixedSize()
                .accessibilityElement().accessibilityLabel(entries.map(\.1.sentence).joined(separator: t(", ", "، ")))
        }
        .holding(item.parts)
    }
}
