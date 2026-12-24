import AppKit
import SwiftUI

/// The window of a card. Clicking about in it leaves the keyboard with the app in front; only a text field takes it.
final class DockCardPanel: NSPanel {
    var onCancel: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onCancel() }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = NSWindow.Level(DockPanel.dockLevel.rawValue + 1)
        becomesKeyOnlyIfNeeded = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        // Command-H puts Makista's window away, not its Dock.
        canHide = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }
}

/// The one card that can be open: a widget's, its options, a folder's, the Trash's or the widgets waiting in the stack.
@MainActor @Observable final class DockCards {
    static let shared = DockCards()
    enum Card: Hashable { case widget(UUID), options(UUID), folder(UUID), stack
        #if !APPSTORE
        case trash
        #endif
    }

    private(set) var card: Card?
    private(set) var isShown = false
    /// Counts openings, so that each one is laid out and measured anew, even the same card again.
    private(set) var opening = 0
    /// What the content asks for, and what the screen has.
    private(set) var natural = CGSize.zero
    private(set) var room = CGSize(width: 600, height: 600)
    private(set) var edge = DockEdge.bottom
    /// Kept until the card has faded away.
    private(set) var model: DockModel?
    @ObservationIgnored private(set) weak var stage: DockStage?
    @ObservationIgnored private var panel: DockCardPanel?
    @ObservationIgnored private var anchor = CGRect.zero
    @ObservationIgnored private var bar = CGRect.zero
    @ObservationIgnored private var monitors: [Any] = []
    @ObservationIgnored private var leaving: Task<Void, Never>?

    /// Room around the card for its shadow.
    static let pad: CGFloat = 16
    static let gap: CGFloat = 10
    var size: CGSize { CGSize(width: min(natural.width, room.width), height: min(natural.height, room.height)) }

    func toggle(_ new: Card, on stage: DockStage, beside r: CGRect) {
        if card == new, isShown, self.stage === stage { close(); return }
        open(new, on: stage, beside: r)
    }

    /// Another card in the same place, such as a widget out of the stack.
    func turn(to new: Card) {
        guard card != nil, card != new else { return }
        card = new
    }

    private func open(_ new: Card, on stage: DockStage, beside r: CGRect) {
        leaving?.cancel(); leaving = nil
        if self.stage !== stage { self.stage?.release(); stage.hold(); self.stage = stage }
        let model = stage.model
        self.model = model
        anchor = stage.onScreen(r)
        bar = stage.onScreen(model.barRect(model.layout(withDrop: false, pointer: false)))
        edge = model.look.edge
        room = Self.room(edge, bar: bar, in: stage.area)
        natural = .zero; isShown = false
        card = new; opening += 1
        let panel = panel ?? make()
        self.panel = panel
        // Seen only once the content has said how large it is.
        panel.setFrame(Self.frame(CGSize(width: room.width, height: room.height), edge, anchor: anchor, bar: bar, in: stage.area), display: true)
        panel.orderFrontRegardless()
        listen()
    }

    func close(on stage: DockStage) { if self.stage === stage { close() } }

    func close() {
        guard card != nil, leaving == nil else { return }
        isShown = false
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        stage?.release()
        stage = nil
        leaving = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled, let self else { return }
            leaving = nil
            card = nil; model = nil
            panel?.orderOut(nil)
        }
    }

    func measured(_ new: CGSize) {
        guard new.width > 1, new.height > 1, card != nil, leaving == nil, let stage else { return }
        // Whole points keep text sharp.
        natural = CGSize(width: new.width.rounded(.up), height: new.height.rounded(.up))
        panel?.setFrame(Self.frame(size, edge, anchor: anchor, bar: bar, in: stage.area), display: true)
        if !isShown { isShown = true }
    }

    #if DEBUG
    var testPanel: DockCardPanel? { panel }
    #endif

    private func make() -> DockCardPanel {
        let panel = DockCardPanel()
        panel.onCancel = { [weak self] in self?.close() }
        let host = NSHostingView(rootView: DockCardRoot(cards: self))
        host.sizingOptions = []
        panel.contentView = host
        return panel
    }

    private func listen() {
        guard monitors.isEmpty else { return }
        #if DEBUG
        // Someone working on the Mac meanwhile would close the cards a test looks at.
        if ["--docktest", "--snapshot", "--stage"].contains(where: CommandLine.arguments.contains) { return }
        #endif
        // The mouse, unlike the keyboard, may be watched without a permission.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { _ in
            MainActor.assumeIsolated { if NSApp.modalWindow == nil { DockCards.shared.close() } }
        }) { monitors.append(m) }
        // Panels are the bar, the card itself, and what a card opens, such as the color picker.
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { event in
            MainActor.assumeIsolated { if let w = event.window, !(w is NSPanel) { DockCards.shared.close() } }
            return event
        }) { monitors.append(m) }
    }

    // MARK: Place

    static func room(_ edge: DockEdge, bar: CGRect, in area: CGRect) -> CGSize {
        let high = area.height - 16, wide = area.width - 16
        return switch edge {
        case .bottom: CGSize(width: wide, height: max(120, area.maxY - bar.maxY - gap - 8))
        case .left: CGSize(width: max(200, area.maxX - bar.maxX - gap - 8), height: high)
        case .right: CGSize(width: max(200, bar.minX - area.minX - gap - 8), height: high)
        }
    }

    /// The window for a card of this size: beside the bar, level with its icon, never past the screen's edge.
    static func frame(_ size: CGSize, _ edge: DockEdge, anchor: CGRect, bar: CGRect, in area: CGRect) -> CGRect {
        func held(_ v: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat { max(low, min(v, high)) }
        let x = switch edge {
        case .bottom: held(anchor.midX - size.width / 2, area.minX + 8, area.maxX - size.width - 8)
        case .left: bar.maxX + gap
        case .right: bar.minX - gap - size.width
        }
        let y = edge == .bottom ? bar.maxY + gap : held(anchor.midY - size.height / 2, area.minY + 8, area.maxY - size.height - 8)
        return CGRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height).insetBy(dx: -pad, dy: -pad)
    }
}

/// Glass around a card, which scrolls when the screen is too low for it.
struct DockCardRoot: View {
    let cards: DockCards
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let size = cards.size, edge = cards.edge, language = Store.shared.settings.language
        let side: Alignment = switch edge { case .bottom: .bottom; case .left: .leading; case .right: .trailing }
        ZStack(alignment: side) {
            Color.clear
            if let card = cards.card {
                ScrollView(.vertical) {
                    Group { if let model = cards.model { DockCardContent(card: card, model: model) } }
                        .id(card).fixedSize()
                        .environment(\.layoutDirection, language.direction)
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { cards.measured($0) }
                        // After the measuring, which otherwise remembers the last size and says nothing.
                        .id(cards.opening)
                }
                .scrollDisabled(cards.natural.height <= cards.room.height + 1)
                .scrollIndicators(cards.natural.height <= cards.room.height + 1 ? .hidden : .automatic)
                .frame(width: max(size.width, 1), height: max(size.height, 1))
                .modifier(DockCardGlass())
                .scaleEffect(cards.isShown || reduceMotion ? 1 : 0.9, anchor: edge == .bottom ? .bottom : edge == .left ? .leading : .trailing)
                .opacity(cards.isShown ? 1 : 0)
                .animation(cards.isShown ? .spring(response: 0.26, dampingFraction: 0.8) : .easeOut(duration: 0.13), value: cards.isShown)
                .padding(DockCards.pad)
            }
        }
        // Left and right are the screen's here; each card gets its own direction above.
        .environment(\.layoutDirection, .leftToRight)
        .environment(\.locale, language.locale)
    }
}

struct DockCardGlass: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        content.clipShape(shape)
            .background { Color.clear.glass(22).background(shape.fill(.black.opacity(0.05))) }
    }
}

// MARK: What a card holds

struct DockCardContent: View {
    #if APPSTORE
    private static var unknown: String { t("Remove it with a right-click.", "با کلیک راست برش دارید.") }
    #else
    private static var unknown: String { t("This copy of Makista doesn’t have it. Remove it with a right-click.", "این نسخهٔ مکیستا آن را ندارد. با کلیک راست برش دارید.") }
    #endif
    let card: DockCards.Card
    let model: DockModel

    var body: some View {
        switch card {
        case .widget(let id):
            if let widget = widget(id), let kind = DockWidgets.kind(widget.kind) {
                Self.card(kind, widget).environment(\.setWidgetOption) { key, value in edit(id) { $0.options[key] = value } }
            } else { DockCardNote(symbol: "questionmark.square.dashed", title: t("Unknown widget", "ابزارک ناشناخته"), advice: Self.unknown) }
        case .options(let id):
            if let widget = widget(id), let kind = DockWidgets.kind(widget.kind) {
                VStack(alignment: .leading, spacing: 12) {
                    Label(kind.title, systemImage: kind.symbol).font(.headline)
                    WidgetOptionsEditor(widget: Binding(get: { self.widget(id) ?? widget }, set: { new in edit(id) { $0 = new } }))
                }
                .padding(16).frame(width: 340)
            }
        case .folder(let id):
            if let item = model.settings.items(of: model.profileID).first(where: { $0.id == id }) { DockFolderCard(item: item, profile: model.profileID) }
        case .stack: DockStackCard(model: model)
        #if !APPSTORE
        case .trash: DockTrashCard()
        #endif
        }
    }

    private func widget(_ id: UUID) -> PlacedWidget? { model.profile.widgets.first { $0.id == id } }
    private func edit(_ id: UUID, _ change: @escaping (inout PlacedWidget) -> Void) {
        DockController.shared.settings.editProfile(model.profileID) { p in if let i = p.widgets.firstIndex(where: { $0.id == id }) { change(&p.widgets[i]) } }
    }
    private static func card<W: DockWidget>(_ kind: W.Type, _ widget: PlacedWidget) -> AnyView { AnyView(kind.card(widget)) }
}

/// Says why a card is empty and what to do about it.
struct DockCardNote<Actions: View>: View {
    let symbol: String, title: String, advice: String
    @ViewBuilder let actions: Actions
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 28, weight: .light)).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(title).font(.callout.weight(.semibold))
            if !advice.isEmpty { Text(advice).font(.callout).foregroundStyle(.secondary) }
            actions.padding(.top, 2)
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(width: 260).padding(20)
    }
}
extension DockCardNote where Actions == EmptyView {
    init(symbol: String, title: String, advice: String) { self.init(symbol: symbol, title: title, advice: advice) { EmptyView() } }
}

/// Widgets that found no room in the bar.
struct DockStackCard: View {
    let model: DockModel
    private let height: CGFloat = 52

    var body: some View {
        let waiting = model.layout(withDrop: false, pointer: false).waiting
        if waiting.isEmpty {
            DockCardNote(symbol: "square.stack.3d.up", title: t("Everything fits", "همه جا شده‌اند"), advice: t("Widgets that don’t fit in the \(Bar.en) wait here.", "ابزارک‌هایی که در \(Bar.fa) جا نشوند این‌جا می‌مانند."))
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text(t("More widgets", "ابزارک‌های بیشتر")).font(.headline)
                DockFlow(spacing: 10) {
                    ForEach(waiting) { widget in
                        if let kind = DockWidgets.kind(widget.kind) {
                            Button { if !kind.click(widget) { DockCards.shared.turn(to: .widget(widget.id)) } } label: {
                                DockFace.face(kind, widget, height).fixedSize().padding(8)
                                    .background(.primary.opacity(0.07), in: .rect(cornerRadius: 14)).contentShape(.rect(cornerRadius: 14))
                            }
                            .buttonStyle(.plain).accessibilityLabel(kind.title)
                            .contextMenu {
                                Button(t("Open", "باز کردن")) { DockCards.shared.turn(to: .widget(widget.id)) }
                                if !kind.options.isEmpty { Button(t("Options…", "گزینه‌ها…")) { DockCards.shared.turn(to: .options(widget.id)) } }
                                Button(t("Bring into the \(Bar.en)", "آوردن به \(Bar.fa)")) { bring(widget) }
                                Divider()
                                Button(t("Remove from \(Bar.en)", "برداشتن از \(Bar.fa)")) { DockController.shared.remove(widget.id.uuidString, from: model.profileID) }
                            }
                        }
                    }
                }
                .frame(width: 360, alignment: .leading)
            }
            .padding(16)
        }
    }

    private func bring(_ widget: PlacedWidget) {
        DockController.shared.settings.editProfile(model.profileID) { p in
            guard let i = p.widgets.firstIndex(where: { $0.id == widget.id }) else { return }
            p.widgets.insert(p.widgets.remove(at: i), at: 0)
        }
    }
}

/// Lines up views one after another and begins a new line when one is full.
struct DockFlow: Layout {
    var spacing: CGFloat = 8

    private func rows(_ width: CGFloat, _ sizes: [CGSize]) -> (places: [CGPoint], size: CGSize) {
        var places: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for size in sizes {
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            places.append(CGPoint(x: x, y: y))
            x += size.width + spacing; line = max(line, size.height); widest = max(widest, x - spacing)
        }
        return (places, CGSize(width: widest, height: y + line))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        rows(proposal.width ?? .infinity, subviews.map { $0.sizeThatFits(.unspecified) }).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }, found = rows(bounds.width, sizes).places
        for (i, view) in subviews.enumerated() {
            view.place(at: CGPoint(x: bounds.minX + found[i].x, y: bounds.minY + found[i].y), proposal: ProposedViewSize(sizes[i]))
        }
    }
}

#if !APPSTORE
/// macOS keeps what is in the Trash from other apps, so this says only whether there is something.
struct DockTrashCard: View {
    @State private var isFull = DockIcons.trashIsFull()
    var body: some View {
        DockCardNote(symbol: isFull == true ? "trash.fill" : "trash",
                     title: isFull == nil ? t("Trash", "سطل زباله") : isFull == true ? t("There are items in the Trash", "در سطل زباله چیزی هست") : t("The Trash is empty", "سطل زباله خالی است"),
                     advice: isFull == false ? t("Drop files on its icon to throw them away.", "برای دور انداختن فایل‌ها، آن‌ها را روی آیکونش رها کنید.")
                                             : t("Open it in Finder to see them or put them back.", "برای دیدن یا برگرداندن آن‌ها، سطل را در Finder باز کنید.")) {
            HStack {
                Button(t("Open in Finder", "باز کردن در Finder")) { DockCards.shared.close(); DockTrash.open() }
                if isFull != false { Button(t("Empty Trash…", "خالی کردن سطل زباله…"), role: .destructive) { DockCards.shared.close(); DockTrash.askToEmpty() } }
            }
        }
        .task {
            while !Task.isCancelled { isFull = DockIcons.trashIsFull(); try? await Task.sleep(for: .seconds(3), tolerance: .seconds(1)) }
        }
    }
}
#endif
