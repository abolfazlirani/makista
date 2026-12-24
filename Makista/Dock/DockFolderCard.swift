import AppKit
import QuickLookThumbnailing
import QuickLookUI
import SwiftUI

/// Reading and ordering a folder, apart from any view so it can be checked by itself.
enum DockFolderContents {
    enum Problem: Error, Equatable { case missing, notAllowed, unreadable(String) }
    struct Found: Equatable, Sendable { var items: [DownloadItem]; var free: Int64? }
    struct Day: Equatable, Identifiable { var id: Date; var items: [DownloadItem] }

    static func read(_ folder: URL, showsHidden: Bool) throws -> Found {
        guard let items = try? DownloadScan.items(in: folder, showsHidden: showsHidden) else {
            do { _ = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)); throw Problem.missing } catch let error as CocoaError {
                switch error.code {
                case .fileReadNoPermission: throw Problem.notAllowed
                case .fileNoSuchFile, .fileReadNoSuchFile: throw Problem.missing
                default: throw Problem.unreadable(error.localizedDescription)
                }
            }
        }
        // Finder's figure, which counts what macOS clears by itself; other disks give only the plain one.
        let v = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        let free = max(v?.volumeAvailableCapacityForImportantUsage ?? 0, Int64(v?.volumeAvailableCapacity ?? 0))
        return Found(items: items, free: free > 0 ? free : nil)
    }

    /// What is still on its way always comes first.
    static func sorted(_ items: [DownloadItem], by sort: DockFolderView.Sort) -> [DownloadItem] {
        func name(_ a: DownloadItem, _ b: DownloadItem) -> Bool { a.name.localizedStandardCompare(b.name) == .orderedAscending }
        return items.sorted { a, b in
            if a.isPartial != b.isPartial { return a.isPartial }
            switch sort {
            case .added: return a.added == b.added ? name(a, b) : a.added > b.added
            case .name: return name(a, b)
            case .kind: return a.kind == b.kind ? name(a, b) : a.kind.localizedStandardCompare(b.kind) == .orderedAscending
            case .size: return a.size == b.size ? name(a, b) : a.size > b.size
            }
        }
    }

    /// Newest day first; inside a day the chosen order holds.
    static func days(_ items: [DownloadItem], by sort: DockFolderView.Sort, _ calendar: Calendar) -> [Day] {
        Dictionary(grouping: items) { calendar.startOfDay(for: $0.added) }.map { Day(id: $0.key, items: sorted($0.value, by: sort)) }.sorted { $0.id > $1.id }
    }
}

@MainActor enum DockDates {
    static var calendar: Calendar {
        let language = Store.shared.settings.language
        var c = language.calendar
        c.locale = language.locale
        return c
    }
    private static func text(_ date: Date, _ style: Date.FormatStyle) -> String {
        var style = style.locale(Store.shared.settings.language.locale)
        style.calendar = calendar
        return date.formatted(style)
    }
    static func day(_ date: Date) -> String {
        let c = calendar
        if date <= Date(timeIntervalSince1970: 0) { return t("Date unknown", "تاریخ نامعلوم") }
        if c.isDateInToday(date) { return t("Today", "امروز") }
        if c.isDateInYesterday(date) { return t("Yesterday", "دیروز") }
        let sameYear = c.component(.year, from: date) == c.component(.year, from: .now)
        return text(date, sameYear ? .dateTime.weekday(.wide).day().month(.wide) : .dateTime.day().month(.wide).year())
    }
    static func time(_ date: Date) -> String { text(date, .dateTime.hour().minute()) }
}

/// What is in a folder of the Dock: open it, look at it, or drag it somewhere.
struct DockFolderCard: View {
    let item: DockItem
    let profile: UUID
    @State private var found: DockFolderContents.Found?
    @State private var problem: DockFolderContents.Problem?
    @State private var preview: DownloadItem?

    private var view: DockFolderView { item.folder }
    private struct Source: Equatable { var path: String, mayRead: Bool, hidden: Bool }

    var body: some View {
        Group {
            if let preview { DockPreviewPage(item: preview) { self.preview = nil } }
            else if let advice { advice }
            else if let found { list(found) }
            else { ProgressView().controlSize(.small).frame(width: 300, height: 120) }
        }
        .task(id: Source(path: item.path, mayRead: view.mayRead, hidden: view.showsHidden)) { await follow() }
    }

    private func follow() async {
        found = nil; problem = nil
        guard view.mayRead else { return }
        guard let url = item.url else { problem = .missing; return }
        await read(url)
        let watcher = FolderWatcher([url], latency: 0.4) { Task { await read(url) } }
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(86_400)) }
        watcher?.stop()
    }

    private func read(_ url: URL) async {
        let hidden = view.showsHidden
        do { found = try await contents(url, hidden); problem = nil }
        catch { problem = error as? DockFolderContents.Problem ?? .unreadable(error.localizedDescription); found = nil }
    }

    private func contents(_ url: URL, _ hidden: Bool) async throws -> DockFolderContents.Found {
        do { return try await offMain { try DockFolderContents.read(url, showsHidden: hidden) } } catch {
            #if APPSTORE
            // Closed, although it was chosen once: its disk may have come only now. The bookmark opens it before anyone is asked to choose again.
            if error as? DockFolderContents.Problem == .notAllowed, let bookmark = item.bookmark {
                return try await offMain { try DockFolderContents.read(KeptFile.find(bookmark) ?? url, showsHidden: hidden) }
            }
            #endif
            throw error
        }
    }

    private func edit(_ change: @escaping (inout DockFolderView) -> Void) {
        DockController.shared.settings.editItems(of: profile) { items in if let i = items.firstIndex(where: { $0.id == item.id }) { change(&items[i].folder) } }
    }
    private func openInFinder() { DockCards.shared.close(); if let url = item.url { DockFar.go(to: url) } }

    #if APPSTORE
    private func chooseAgain() {
        DockCards.shared.close()
        let panel = DockController.itemPanel(apps: false)
        panel.canChooseFiles = false; panel.allowsMultipleSelection = false
        panel.prompt = t("Choose", "انتخاب")
        if let url = item.url { panel.directoryURL = url.deletingLastPathComponent() }
        guard panel.runModal() == .OK, let url = panel.url, let new = DockItem(url: url, chosen: true) else { return }
        DockController.shared.settings.editItems(of: profile) { items in
            guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
            items[i].path = new.path; items[i].name = new.name; items[i].bookmark = new.bookmark; items[i].folder.mayRead = new.folder.mayRead
        }
    }
    #endif

    /// Why there is no list, and what to do.
    private var advice: AnyView? {
        if item.url == nil || problem == .missing {
            return AnyView(DockCardNote(symbol: "questionmark.folder", title: t("“\(item.name)” isn’t there any more", "\u{200F}«\(item.name)» دیگر سر جایش نیست"),
                                        advice: t("It was moved, renamed or deleted. Remove it from the \(Bar.en) and add it from its new place.", "جابه‌جا، تغییرنام یا حذف شده است. آن را از \(Bar.fa) بردارید و از جای تازه‌اش اضافه کنید.")))
        }
        #if APPSTORE
        if !view.mayRead || problem == .notAllowed {
            return AnyView(DockCardNote(symbol: "folder.badge.questionmark", title: t("Choose “\(item.name)” once more", "«\(item.name)» را یک بار دیگر انتخاب کنید"),
                                        advice: t("macOS lets Makista open only the folders you choose yourself. Nothing in it is changed or sent anywhere.", "macOS فقط پوشه‌هایی را برای مکیستا باز می‌کند که خودتان انتخاب کرده باشید. چیزی در آن تغییر نمی‌کند و به جایی فرستاده نمی‌شود.")) {
                HStack {
                    Button(t("Open in Finder", "باز کردن در Finder"), action: openInFinder)
                    Button(t("Choose…", "انتخاب…"), action: chooseAgain).buttonStyle(.borderedProminent)
                }
            })
        }
        #else
        if !view.mayRead {
            return AnyView(DockCardNote(symbol: "folder.badge.questionmark", title: t("See what’s in “\(item.name)” here", "محتوای «\(item.name)» را همین‌جا ببینید"),
                                        advice: t("macOS may ask whether Makista can open this folder. Nothing in it is changed or sent anywhere.", "شاید macOS بپرسد که مکیستا اجازهٔ باز کردن این پوشه را دارد یا نه. چیزی در آن تغییر نمی‌کند و به جایی فرستاده نمی‌شود.")) {
                HStack {
                    Button(t("Open in Finder", "باز کردن در Finder"), action: openInFinder)
                    Button(t("Show Its Contents", "نمایش محتوا")) { edit { $0.mayRead = true } }.buttonStyle(.borderedProminent)
                }
            })
        }
        #endif
        switch problem {
        #if !APPSTORE
        case .notAllowed:
            return AnyView(DockCardNote(symbol: "lock", title: t("macOS doesn’t let Makista open this folder", "macOS به مکیستا اجازهٔ باز کردن این پوشه را نمی‌دهد"),
                                        advice: t("Turn Makista on for it in System Settings, Privacy & Security, Files & Folders.", "در تنظیمات سیستم، بخش Privacy & Security و سپس Files & Folders، مکیستا را برای آن روشن کنید.")) {
                Button(t("Open in Finder", "باز کردن در Finder"), action: openInFinder)
            })
        #endif
        case .unreadable(let why):
            return AnyView(DockCardNote(symbol: "exclamationmark.triangle", title: t("This folder couldn’t be read", "این پوشه خوانده نشد"), advice: why) {
                Button(t("Open in Finder", "باز کردن در Finder"), action: openInFinder)
            })
        default: return nil
        }
    }

    // MARK: The list

    private func list(_ found: DockFolderContents.Found) -> some View {
        let sorted = DockFolderContents.sorted(found.items, by: view.layout == .days ? .added : view.sort), shown = Array(sorted.prefix(view.limit)), more = sorted.count - shown.count
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).font(.headline).lineLimit(1).truncationMode(.middle)
                    Text(summary(found)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                Menu {
                    Picker(t("Sort By", "مرتب‌سازی"), selection: Binding(get: { view.sort }, set: { new in edit { $0.sort = new } })) {
                        ForEach(DockFolderView.Sort.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.pickerStyle(.inline)
                } label: { Image(systemName: "arrow.up.arrow.down") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(t("Sort By", "مرتب‌سازی")).help(t("Sort By", "مرتب‌سازی"))
                let other: DockFolderView.Layout = view.layout == .grid ? .days : .grid
                icon(other.symbol, other.title) { edit { $0.layout = other } }
                icon("arrow.up.forward.app", t("Open in Finder", "باز کردن در Finder"), openInFinder)
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)
            if shown.isEmpty {
                DockCardNote(symbol: "folder", title: t("This folder is empty", "این پوشه خالی است"), advice: t("Drop files on its icon in the \(Bar.en) to put them here.", "برای گذاشتن فایل در آن، فایل‌ها را روی آیکونش در \(Bar.fa) رها کنید.")).frame(maxWidth: .infinity)
            } else {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 0) {
                        if view.layout == .grid { grid(shown) } else { days(shown) }
                        if more > 0 {
                            Button(t("\(number(more)) more in Finder", "\(number(more)) مورد دیگر در Finder"), action: openInFinder).buttonStyle(.link).frame(maxWidth: .infinity).padding(.vertical, 8)
                        }
                    }
                    .padding(.horizontal, 10).padding(.bottom, 10)
                }
                .frame(height: height(shown, more: more > 0))
            }
        }
        .frame(width: view.layout == .grid ? 412 : 380)
    }

    private func icon(_ symbol: String, _ label: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: symbol) }.buttonStyle(.borderless).accessibilityLabel(label).help(label)
    }

    private func summary(_ found: DockFolderContents.Found) -> String {
        let n = found.items.count, count = t("\(number(n)) \(n == 1 ? "item" : "items")", "\(number(n)) مورد")
        guard view.showsFreeSpace, let free = found.free else { return count }
        return count + t(", ", "، ") + t("\(SystemFormat.storage(free)) free", "\(SystemFormat.storage(free)) خالی")
    }

    private static let cell: CGFloat = 98, row: CGFloat = 44, title: CGFloat = 28, tallest: CGFloat = 400
    private func height(_ items: [DownloadItem], more: Bool) -> CGFloat {
        let content = view.layout == .grid ? CGFloat((items.count + 3) / 4) * (Self.cell + 4)
            : CGFloat(items.count) * Self.row + CGFloat(DockFolderContents.days(items, by: view.sort, DockDates.calendar).count) * Self.title
        return min(content + 10 + (more ? 34 : 0), Self.tallest)
    }

    private func grid(_ items: [DownloadItem]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(95), spacing: 4), count: 4), spacing: 4) {
            ForEach(items) { DockFileCell(item: $0, isRow: false) { preview = $0 }.frame(height: Self.cell) }
        }
    }
    private func days(_ items: [DownloadItem]) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(DockFolderContents.days(items, by: view.sort, DockDates.calendar)) { day in
                Text(DockDates.day(day.id)).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 8)
                    .frame(height: Self.title, alignment: .bottomLeading).padding(.bottom, 0).accessibilityAddTraits(.isHeader)
                ForEach(day.items) { DockFileCell(item: $0, isRow: true) { preview = $0 }.frame(height: Self.row) }
            }
        }
    }
}

/// A file: click to open, drag it out, or look at it without opening.
private struct DockFileCell: View {
    let item: DownloadItem
    let isRow: Bool
    let look: (DownloadItem) -> Void
    @State private var isHovered = false

    private func open() { DockCards.shared.close(); NSWorkspace.shared.open(item.url) }
    private var detail: String {
        if item.isPartial { return item.progress.map(percent) ?? t("On its way", "در راه") }
        return t("", "\u{200F}") + [item.kind, item.isFolder ? "" : SystemFormat.storage(item.size), DockDates.time(item.added)].filter { !$0.isEmpty }.joined(separator: t(", ", "\u{200F}، "))
    }

    var body: some View {
        Button(action: open) {
            Group {
                if isRow {
                    HStack(spacing: 10) {
                        DockThumb(url: item.url, size: 32)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name).font(.callout).lineLimit(1).truncationMode(.middle)
                            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 28)
                    }
                    .padding(.horizontal, 8)
                } else {
                    VStack(spacing: 4) {
                        DockThumb(url: item.url, size: 52)
                        Text(item.name).font(.system(size: 11)).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.center).frame(height: 28, alignment: .top)
                    }
                    .padding(.horizontal, 4).padding(.top, 6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) { if item.isPartial, let share = item.progress { ProgressView(value: share).progressViewStyle(.linear).padding(.horizontal, 8) } }
            .background(.primary.opacity(isHovered ? 0.09 : 0), in: .rect(cornerRadius: 10)).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onDrag { NSItemProvider(object: item.url as NSURL) }
        .overlay(alignment: isRow ? .trailing : .topTrailing) {
            if isHovered, !item.isPartial {
                Button { look(item) } label: { Image(systemName: "eye").font(.system(size: 11)).frame(width: 22, height: 22).background(.regularMaterial, in: .circle) }
                    .buttonStyle(.plain).padding(isRow ? 8 : 4).accessibilityLabel(t("Preview", "پیش‌نمایش")).help(t("Preview", "پیش‌نمایش"))
            }
        }
        .onHover { isHovered = $0 }
        .accessibilityLabel(item.name + t(", ", "، ") + detail).accessibilityAction(named: t("Preview", "پیش‌نمایش")) { look(item) }
        .help(item.name)
        .contextMenu {
            Button(t("Open", "باز کردن"), action: open)
            if !item.isPartial { Button(t("Preview", "پیش‌نمایش")) { look(item) } }
            Button(t("Show in Finder", "نمایش در Finder")) { DockCards.shared.close(); NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
        }
    }
}

/// The file's own picture, made by macOS, with its icon until that is ready.
struct DockThumb: View {
    let url: URL
    let size: CGFloat
    @State private var image: NSImage?

    var body: some View {
        Image(nsImage: image ?? (DockFar.isFar(url.plainPath) ? DockIcons.plain(url.plainPath, isFolder: url.hasDirectoryPath) : NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false)))).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            .clipShape(.rect(cornerRadius: image == nil ? 0 : 4)).frame(width: size, height: size).accessibilityHidden(true)
            .task(id: url) {
                let ask = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: size, height: size), scale: 2, representationTypes: .thumbnail)
                if let made = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: ask) { image = made.nsImage }
            }
    }
}

/// A file shown inside the card, so no other window takes the keyboard.
struct DockPreviewPage: View {
    let item: DownloadItem
    let back: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button(action: back) { Image(systemName: "chevron.backward") }.buttonStyle(.borderless).accessibilityLabel(t("Back", "بازگشت")).help(t("Back", "بازگشت"))
                Text(item.name).font(.headline).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                Button(t("Open", "باز کردن")) { DockCards.shared.close(); NSWorkspace.shared.open(item.url) }
            }
            .padding(14)
            DockQuickLook(url: item.url).frame(height: 380)
        }
        .frame(width: 460)
    }
}

private struct DockQuickLook: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> NSView {
        guard let view = QLPreviewView(frame: .zero, style: .compact) else { return NSView() }
        view.shouldCloseWithWindow = false
        view.previewItem = url as NSURL
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
    static func dismantleNSView(_ view: NSView, coordinator: ()) { (view as? QLPreviewView)?.close() }
}
