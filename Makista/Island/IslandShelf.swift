import AppKit
import QuickLookThumbnailing
import QuickLookUI
import SwiftUI

struct IslandShelf: View {
    @State private var selected: Set<UUID> = []
    @State private var isWorking = false
    @State private var message: String?
    /// Where each file is, or nil when it is missing. One that isn't in here is still being looked for.
    @State private var files: [UUID: URL?] = [:]
    private var store: SharedStore { .shared }
    private var controller: IslandController { .shared }

    @State private var round = 0

    var body: some View {
        #if APPSTORE
        VStack(spacing: 6) {
            if let problem = store.shelfProblem { Text(verbatim: problem).font(.system(size: 11)).foregroundStyle(.orange).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading) }
            list
        }
        #else
        list
        #endif
    }

    @ViewBuilder private var list: some View {
        if store.shelf.isEmpty {
            IslandEmpty(symbol: "tray.and.arrow.down", title: t("The shelf is empty", "قفسه خالی است"),
                        advice: t("Drag files onto the Island. They stay where they are; the shelf only remembers them.", "فایل‌ها را روی جزیره بکشید. از جایشان تکان نمی‌خورند؛ قفسه فقط آن‌ها را به یاد می‌سپارد.")) { undo }
        } else {
            VStack(spacing: 8) {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 6)], spacing: 6) { ForEach(store.shelf) { tile($0) } }
                }
                if let message { Text(islandLine(message)).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading) }
                tools
            }
            // A disk that comes or goes changes what can be found.
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in files = files.filter { $0.value != nil }; round += 1 }
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in files = [:]; round += 1 }
            .task(id: [String(round)] + store.shelf.map(\.id.uuidString)) {
                // All at once, so a slow drive holds up only its own files.
                await withTaskGroup(of: (UUID, URL?).self) { group in
                    for item in store.shelf where files[item.id] == nil { group.addTask { (item.id, await item.find()) } }
                    for await (id, url) in group { files[id] = .some(url) }
                }
            }
        }
    }
    /// Shown for a few seconds after something was taken off.
    @ViewBuilder private var undo: some View {
        if !store.clearedShelf.isEmpty { Button(t("Put Back", "برگرداندن به قفسه")) { store.restoreShelf() }.buttonStyle(IslandTextStyle()) }
    }

    private var items: [SharedStore.ShelfItem] { selected.isEmpty ? store.shelf : store.shelf.filter { selected.contains($0.id) } }
    private var urls: [URL] { items.compactMap { files[$0.id] ?? nil } }
    private var missing: [String] { items.filter { (files[$0.id] ?? nil) == nil }.map(\.name) }

    private func tile(_ item: SharedStore.ShelfItem) -> some View {
        let known = files[item.id], url = known ?? nil, isOn = selected.contains(item.id)
        return VStack(spacing: 4) {
            IslandThumbnail(url: url).frame(width: 52, height: 52).opacity(known == nil ? 0 : 1)
            Text(verbatim: item.name).font(.system(size: 10)).lineLimit(1).truncationMode(.middle)
            if known != nil, url == nil { Text(t("Missing", "پیدا نشد")).font(.system(size: 9)).foregroundStyle(.red) }
        }
        .padding(6).frame(maxWidth: .infinity)
        .background(isOn ? Color.accentColor.opacity(0.45) : .primary.opacity(0.06), in: .rect(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { if let url { NSWorkspace.shared.open(url) } }
        .simultaneousGesture(TapGesture().onEnded { if isOn { selected.remove(item.id) } else { selected.insert(item.id) } })
        .islandDrag(url)
        .contextMenu {
            if let url {
                Button(t("Open", "باز کردن")) { NSWorkspace.shared.open(url) }
                Button(t("Show in Finder", "نمایش در Finder")) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
            Button(t("Take Off the Shelf", "برداشتن از قفسه")) { remove([item.id]) }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(item.name).accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }

    private var tools: some View {
        let urls = urls, pictures = urls.filter(IslandShelfWork.isPicture), settings = controller.settings
        return HStack(spacing: 4) {
            Group {
                Button { IslandQuickLook.shared.show(urls) } label: { Image(systemName: "eye") }.help(t("Quick Look", "نگاه سریع")).accessibilityLabel(t("Quick Look", "نگاه سریع"))
                Button { IslandSharing.shared.airDrop(urls) { message = t("AirDrop isn’t available at the moment.", "ایردراپ الان در دسترس نیست.") } } label: { Image(systemName: "dot.radiowaves.left.and.right") }
                    .help(t("AirDrop", "ایردراپ")).accessibilityLabel(t("AirDrop", "ایردراپ"))
                IslandShareButton(urls: urls).frame(width: 26, height: 26)
                Menu {
                    Section(t("Convert pictures to", "تبدیل تصویرها به")) {
                        ForEach(IslandImageFormat.allCases) { format in
                            Button { convert(pictures, format) } label: { Text(verbatim: format.title) }
                        }
                    }
                    .disabled(pictures.isEmpty)
                    Button(t("Remove Background", "حذف پس‌زمینه")) { cutOut(pictures) }.disabled(pictures.isEmpty)
                    Divider()
                    Button(t("Make a PDF", "ساختن PDF")) { makePDF(urls) }.disabled(!urls.contains { IslandShelfWork.isPicture($0) || IslandShelfWork.isPDF($0) })
                    Button(t("Compress", "فشرده کردن")) { compress(urls) }
                    #if !APPSTORE
                    if settings.results != .beside { Divider(); Button(t("Open the Results Folder", "باز کردن پوشهٔ نتیجه‌ها")) { openResults() } }
                    #else
                    Divider()
                    Button(t("Open the Results Folder", "باز کردن پوشهٔ نتیجه‌ها")) { openResults() }
                    #endif
                } label: { Image(systemName: "wand.and.stars") }
                    .menuStyle(.button).menuIndicator(.hidden).fixedSize().help(t("Make something from these", "ساختن از این‌ها")).accessibilityLabel(t("Make something from these", "ساختن از این‌ها"))
            }
            .disabled(urls.isEmpty || isWorking)
            if isWorking { ProgressView().controlSize(.small).padding(.horizontal, 6) }
            Spacer()
            undo
            Text(selected.isEmpty ? t("All \(number(store.shelf.count))", "همه، \(number(store.shelf.count))") : t("\(number(items.count)) selected", "\(number(items.count)) انتخاب شده")).font(.system(size: 11)).foregroundStyle(.secondary)
            Button { remove(Set(items.map(\.id))) } label: { Image(systemName: "xmark.circle") }
                .help(t("Take these off the shelf", "برداشتن این‌ها از قفسه")).accessibilityLabel(t("Take these off the shelf", "برداشتن این‌ها از قفسه"))
        }
        .buttonStyle(IslandIconStyle())
    }

    private func remove(_ ids: Set<UUID>) { store.takeOffShelf(ids); selected.subtract(ids) }

    // MARK: Work

    private func run(_ urls: [URL], _ work: @escaping @Sendable (URL, URL) async throws -> URL) {
        each(urls.map { [$0] }) { (try await work($0[0], $1), []) }
    }
    /// One problem doesn't stop the rest. `work` also names the files it had to leave out, and those in `missing` are added.
    private func each(_ groups: [[URL]], missing: [String] = [], _ work: @escaping @Sendable ([URL], URL) async throws -> (URL, [String])) {
        isWorking = true
        message = nil
        Task {
            var made: [URL] = [], left = missing
            for group in groups {
                do {
                    let folder = try folder(for: group[0])
                    let (url, skipped) = try await work(group, folder)
                    made.append(url)
                    left += skipped
                } catch { message = IslandShelfWork.text(error) }
            }
            if message == nil, !left.isEmpty { message = IslandShelfWork.leftOut(left) }
            let before = Set(store.shelf.map(\.id))
            store.addToShelf(made)
            selected = Set(store.shelf.map(\.id)).subtracting(before)
            isWorking = false
        }
    }
    private func convert(_ urls: [URL], _ format: IslandImageFormat) {
        let quality = controller.settings.imageQuality
        run(urls) { url, folder in try await offMain { try IslandShelfWork.convert(url, to: format, quality: quality, folder: folder) } }
    }
    private func cutOut(_ urls: [URL]) { run(urls) { url, folder in try await offMain { try IslandShelfWork.removeBackground(url, folder: folder) } } }
    private func makePDF(_ urls: [URL]) { let name = t("Pages", "صفحه‌ها"); each([urls], missing: missing) { urls, folder in try await offMain { try IslandShelfWork.makePDF(urls, name: name, folder: folder) } } }
    private func compress(_ urls: [URL]) { let name = t("Archive", "بایگانی"); each([urls], missing: missing) { urls, folder in (try await IslandShelfWork.compress(urls, name: name, folder: folder), []) } }

    static var ownFolder: URL { Store.folder.appending(path: "Shelf Results", directoryHint: .isDirectory) }
    private func folder(for original: URL) throws -> URL {
        let settings = controller.settings
        switch settings.results {
        #if !APPSTORE
        case .beside: return original.deletingLastPathComponent()
        #endif
        case .folder: if let folder = settings.resultsFolder, folder.exists { return folder.url }
        case .makista: break
        }
        try FileManager.default.createDirectory(at: Self.ownFolder, withIntermediateDirectories: true)
        return Self.ownFolder
    }
    private func openResults() {
        if let first = urls.first, let folder = try? folder(for: first) { NSWorkspace.shared.open(folder) }
    }
}

struct IslandThumbnail: View {
    let url: URL?
    @State private var image: NSImage?
    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fit) }
            else if let url { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))).resizable() }
            else { Image(systemName: "questionmark.folder").font(.system(size: 24)).foregroundStyle(.secondary) }
        }
        .task(id: url) {
            guard let url else { return }
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 104, height: 104), scale: 2, representationTypes: .thumbnail)
            image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
        }
    }
}

/// macOS's own preview panel, shown for the shelf's files.
@MainActor final class IslandQuickLook: NSObject, @preconcurrency QLPreviewPanelDataSource {
    static let shared = IslandQuickLook()
    private var urls: [URL] = []

    func show(_ urls: [URL]) {
        guard !urls.isEmpty, let panel = QLPreviewPanel.shared() else { return }
        self.urls = urls
        IslandController.shared.close()
        NSApp.activate()
        panel.dataSource = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { urls.count }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! { urls.indices.contains(index) ? urls[index] as NSURL : nil }
}

/// Keeps the Island open while macOS's sharing list or AirDrop window is up.
@MainActor final class IslandSharing: NSObject, @preconcurrency NSSharingServicePickerDelegate {
    static let shared = IslandSharing()
    private var service: NSSharingService?

    func airDrop(_ urls: [URL], unavailable: () -> Void) {
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else { unavailable(); return }
        self.service = service
        IslandController.shared.close()
        NSApp.activate()
        service.perform(withItems: urls)
    }
    func share(_ urls: [URL], from view: NSView) {
        guard !urls.isEmpty else { return }
        let picker = NSSharingServicePicker(items: urls)
        picker.delegate = self
        IslandController.shared.hold()
        picker.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }
    func sharingServicePicker(_ picker: NSSharingServicePicker, didChoose service: NSSharingService?) { IslandController.shared.release() }
}

struct IslandShareButton: View {
    let urls: [URL]
    @State private var anchor = Anchor()
    final class Anchor { weak var view: NSView? }

    var body: some View {
        Button { if let view = anchor.view { IslandSharing.shared.share(urls, from: view) } } label: { Image(systemName: "square.and.arrow.up") }
            .background(Finder(anchor: anchor)).help(t("Share", "هم‌رسانی")).accessibilityLabel(t("Share", "هم‌رسانی"))
    }
    private struct Finder: NSViewRepresentable {
        let anchor: Anchor
        func makeNSView(context: Context) -> NSView { let view = NSView(); anchor.view = view; return view }
        func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
    }
}
