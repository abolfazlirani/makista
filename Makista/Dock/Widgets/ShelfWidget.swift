import QuickLook
import SwiftUI

// MARK: - Shelf

/// The files put aside for later, the same ones as on the Island. The files stay where they are.
enum ShelfWidget: DockWidget {
    static let id = "shelf"
    static var title: String { t("Shelf", "قفسه") }
    static let symbol = "tray.full"
    static let group = DockWidgetGroup.tools
    static var options: [WidgetOption] {
        [.choice("order", t("Order", "ترتیب"), [("new", t("Newest first", "تازه‌ترین در بالا")), ("name", t("By name", "بر اساس نام"))]), .toggle("picture", t("Show the newest file on the face", "نمایش تازه‌ترین فایل روی ابزارک"), true)]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { ShelfFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { ShelfCard(widget: widget) }
}

private struct ShelfFace: View {
    let widget: PlacedWidget, height: CGFloat
    @State private var isTarget = false
    var body: some View {
        let items = SharedStore.shared.shelf, newest = items.max { $0.added < $1.added }, picture = widget.flag("picture", true) ? newest : nil
        Group {
            if widget.size == .wide {
                WideFace(height: height, name: ShelfWidget.title, title: picture?.name ?? ShelfWidget.title,
                         detail: items.isEmpty ? t("Drop files here", "فایل‌ها را این‌جا بیندازید") : t("\(number(items.count)) on the shelf", "\(number(items.count)) مورد در قفسه")) { leading(picture, items.count, height * 0.6) }
            } else {
                SmallFace(height: height, name: ShelfWidget.title, value: number(items.count)) {
                    leading(picture, items.count, height * 0.64).overlay(alignment: .topTrailing) {
                        if items.count > 1 {
                            Text(number(items.count)).font(.system(size: height * 0.19, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(.white)
                                .padding(.horizontal, height * 0.07).frame(minWidth: height * 0.28, minHeight: height * 0.28).background(Color.accentColor, in: Capsule()).offset(x: height * 0.1, y: -height * 0.08)
                        }
                    }
                }
            }
        }
        .overlay { if isTarget { RoundedRectangle(cornerRadius: height * 0.2, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 2) } }
        .shelfDrop($isTarget)
    }
    @ViewBuilder private func leading(_ item: SharedStore.ShelfItem?, _ count: Int, _ side: CGFloat) -> some View {
        if let item { ShelfPicture(item: item).frame(width: side, height: side) }
        else { FaceSymbol(height: height, name: count == 0 ? "tray.and.arrow.down" : ShelfWidget.symbol, tint: .cyan) }
    }
}

/// Finds the file away from the main thread, because it may be on a slow drive.
private struct ShelfPicture: View {
    let item: SharedStore.ShelfItem
    @State private var url: URL?
    var body: some View {
        IslandThumbnail(url: url).shadow(color: .black.opacity(0.4), radius: 0.7).accessibilityHidden(true).task(id: item.id) { url = await ShelfFiles.find(item) }
    }
}

private enum ShelfFiles {
    static func find(_ item: SharedStore.ShelfItem) async -> URL? {
        let bookmark = item.bookmark
        return await Task.detached {
            guard let url = KeptFile.find(bookmark), (try? url.checkResourceIsReachable()) == true else { return nil }
            return url
        }.value
    }
}

private struct ShelfCard: View {
    let widget: PlacedWidget
    @State private var isTarget = false
    /// Nil until looked for.
    @State private var files: [UUID: URL?] = [:]
    @State private var looked: URL?
    @State private var message: String?
    @State private var asksToClear = false

    var body: some View {
        let store = SharedStore.shared
        let items = widget.value("order", "new") == "name" ? store.shelf.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } : store.shelf.sorted { $0.added > $1.added }
        let found = items.compactMap { files[$0.id] ?? nil }
        WidgetCard(title: ShelfWidget.title, symbol: ShelfWidget.symbol, width: 330) {
            #if APPSTORE
            if let problem = store.shelfProblem { Text(verbatim: problem).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            #endif
            if items.isEmpty {
                CardEmpty(symbol: "tray.and.arrow.down", title: t("The shelf is empty", "قفسه خالی است"), advice: t("Drop files here to keep them at hand. They stay where they are, and you can drag them out again.", "فایل‌ها را این‌جا بیندازید تا دم دست باشند. از جایشان تکان نمی‌خورند و می‌توانید دوباره بیرون بکشیدشان.")) {
                    Button(t("Choose Files…", "انتخاب فایل…"), action: choose)
                }
            } else {
                CardList(items: items, limit: 6, rowHeight: 42, row: row)
                HStack {
                    Button { airDrop(found) } label: { Label(t("AirDrop", "ایردراپ"), systemImage: "dot.radiowaves.left.and.right") }
                    ShareLink(items: found) { Label(t("Share", "هم‌رسانی"), systemImage: "square.and.arrow.up") }
                    Spacer()
                    Button(t("Clear", "خالی کردن")) { if items.count > 1 { asksToClear = true } else { store.shelf = [] } }.help(t("Takes everything off the shelf. The files stay.", "همه را از قفسه برمی‌دارد. خود فایل‌ها می‌مانند."))
                }
                .controlSize(.small).disabled(found.isEmpty && !items.isEmpty && files.count < items.count)
                .confirmationDialog(t("Take all \(number(items.count)) items off the shelf?", "هر \(number(items.count)) مورد از قفسه برداشته شود؟"), isPresented: $asksToClear) {
                    Button(t("Clear the Shelf", "خالی کردن قفسه"), role: .destructive) { store.shelf = [] }
                } message: { Text(t("The files stay where they are.", "خود فایل‌ها سر جایشان می‌مانند.")) }
                if let message { Text(message).font(.caption).foregroundStyle(.orange) }
            }
        } accessory: { if !items.isEmpty { IconButton(symbol: "plus", label: t("Choose Files…", "انتخاب فایل…"), action: choose) } }
        .overlay { if isTarget { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 2).padding(4) } }
        .shelfDrop($isTarget)
        .quickLookPreview($looked, in: found)
        .task(id: items.map(\.id)) { for item in items where files[item.id] == nil { files[item.id] = .some(await ShelfFiles.find(item)) } }
    }

    private func row(_ item: SharedStore.ShelfItem) -> some View {
        let known = files[item.id], url = known ?? nil, isMissing = known != nil && url == nil
        return HStack(spacing: 8) {
            Button { if let url { NSWorkspace.shared.open(url) } } label: {
                HStack(spacing: 8) {
                    IslandThumbnail(url: url).shadow(color: .black.opacity(0.4), radius: 0.7).frame(width: 30, height: 30).opacity(known == nil ? 0 : 1).accessibilityHidden(true)
                    RowText(title: item.name, detail: isMissing ? t("The file is gone, or its drive isn’t connected", "فایل دیگر نیست یا دیسکش وصل نیست") : WidgetDates.ago(item.added)).frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(url == nil).help(t("Open", "باز کردن")).islandDrag(url)
            if let url {
                IconButton(symbol: "eye", label: t("Quick Look", "نگاه سریع")) { looked = url }.foregroundStyle(.secondary)
                IconButton(symbol: "folder", label: t("Show in Finder", "نمایش در Finder")) { NSWorkspace.shared.activateFileViewerSelecting([url]) }.foregroundStyle(.secondary)
            }
            IconButton(symbol: "minus.circle", label: t("Take Off the Shelf", "برداشتن از قفسه")) { SharedStore.shared.shelf.removeAll { $0.id == item.id } }.foregroundStyle(.secondary)
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = t("Put on the Shelf", "گذاشتن در قفسه")
        NSApp.activate()
        panel.begin { if $0 == .OK { SharedStore.shared.addToShelf(panel.urls) } }
    }
    private func airDrop(_ urls: [URL]) {
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else { message = t("AirDrop isn’t available at the moment.", "ایردراپ الان در دسترس نیست."); return }
        message = nil
        NSApp.activate()
        service.perform(withItems: urls)
    }
}

#if APPSTORE
private extension View {
    func shelfDrop(_ isTarget: Binding<Bool>) -> some View { overlay { ShelfDrop(isTarget: isTarget) } }
}

/// Takes files the way the bar and the Island do. The addresses on the pasteboard itself are what carries the sandbox's leave to open them.
private struct ShelfDrop: NSViewRepresentable {
    @Binding var isTarget: Bool
    func makeNSView(context: Context) -> ShelfDropView { ShelfDropView() }
    func updateNSView(_ view: ShelfDropView, context: Context) { view.hover = { isTarget = $0 } }
}

final class ShelfDropView: NSView {
    var hover: (Bool) -> Void = { _ in }
    init() { super.init(frame: .zero); registerForDraggedTypes([.fileURL]) }
    required init?(coder: NSCoder) { nil }
    /// Clicks go to the card below; drags find a view by what it takes.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    static func files(_ board: NSPasteboard) -> [URL] { board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [] }
    /// True when at least one of them is on the shelf now.
    static func take(_ board: NSPasteboard) -> Bool {
        let files = files(board)
        return SharedStore.shared.addToShelf(files).count < files.count
    }
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        // Files that started on the shelf are leaving it.
        guard sender.draggingSource == nil, !Self.files(sender.draggingPasteboard).isEmpty else { return [] }
        hover(true)
        return .copy
    }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) { hover(false) }
    override func draggingEnded(_ sender: any NSDraggingInfo) { hover(false) }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool { Self.take(sender.draggingPasteboard) }
}
#else
private extension View {
    func shelfDrop(_ isTarget: Binding<Bool>) -> some View {
        dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            SharedStore.shared.addToShelf(files)
            return !files.isEmpty
        } isTargeted: { isTarget.wrappedValue = $0 }
    }
}
#endif
