import AppKit
import AVFoundation
import MakistaKit
import SwiftUI

struct IslandClipboard: View {
    @State private var search = ""
    @State private var copied: UUID?
    private let data: ClipboardData
    @MainActor init(data: ClipboardData? = nil) { self.data = data ?? .shared }

    var body: some View {
        if !DataStore.shared.settings.clipboard.isOn {
            IslandEmpty(symbol: "doc.on.clipboard", title: t("Clipboard history is off", "تاریخچهٔ کلیپ‌بورد خاموش است"),
                        advice: t("When it is on, what you copy is kept in memory until Makista quits. Passwords and private items are skipped. macOS may ask whether Makista can read what other apps copy.",
                                  "وقتی روشن باشد، چیزهایی که کپی می‌کنید تا بسته شدن مکیستا در حافظه می‌مانند. رمزها و موارد خصوصی کنار گذاشته می‌شوند. شاید macOS بپرسد که مکیستا اجازهٔ خواندن کپی‌های برنامه‌های دیگر را دارد یا نه.")) {
                Button(t("Turn On", "روشن کردن")) { data.turnOn() }.buttonStyle(IslandTextStyle(isMain: true))
            }
        } else {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    TextField(t("Search", "جست‌وجو"), text: $search).islandField().islandCursor()
                    Button { data.isPaused.toggle() } label: { Image(systemName: data.isPaused ? "play.fill" : "pause.fill") }
                        .help(data.isPaused ? t("Go on keeping copies", "ادامهٔ نگه‌داری کپی‌ها") : t("Pause", "مکث")).accessibilityLabel(data.isPaused ? t("Go on keeping copies", "ادامهٔ نگه‌داری کپی‌ها") : t("Pause", "مکث"))
                    Button { data.clear() } label: { Image(systemName: "trash") }.disabled(!data.items.contains { !$0.isPinned })
                        .help(t("Clear all but the pinned ones", "پاک کردن همه جز سنجاق‌شده‌ها")).accessibilityLabel(t("Clear all but the pinned ones", "پاک کردن همه جز سنجاق‌شده‌ها"))
                }
                .buttonStyle(IslandIconStyle())
                list
            }
        }
    }

    @ViewBuilder private var list: some View {
        let found = data.search(search), items = found.filter(\.isPinned) + found.filter { !$0.isPinned }
        if data.isPaused { IslandEmpty(symbol: "pause.circle", title: t("Paused", "مکث شده"), advice: t("New copies aren’t kept until you go on.", "تا ادامه ندهید، کپی‌های تازه نگه داشته نمی‌شوند.")) }
        else if data.access == .needsFirstRead {
            IslandEmpty(symbol: "hand.raised", title: t("One step is left", "یک قدم مانده است"), advice: data.access.text) {
                Button(t("Continue", "ادامه")) { data.readOnce() }.buttonStyle(IslandTextStyle(isMain: true))
            }
        }
        else if data.access != .working, data.items.isEmpty { IslandEmpty(symbol: "lock", title: t("macOS is holding this back", "macOS جلوی این را گرفته است"), advice: data.access.text) }
        else if items.isEmpty {
            IslandEmpty(symbol: "doc.on.clipboard", title: search.isEmpty ? t("Nothing copied yet", "هنوز چیزی کپی نشده") : t("Nothing found", "چیزی پیدا نشد"), advice: search.isEmpty ? data.access.text : t("Try another word.", "کلمهٔ دیگری را امتحان کنید."))
        } else {
            ScrollView { LazyVStack(spacing: 4) { ForEach(items) { row($0) } } }
        }
    }

    private func row(_ item: ClipboardItem) -> some View {
        HStack(spacing: 9) {
            icon(item).frame(width: 34, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(text(item)).font(.system(size: 12)).lineLimit(1).truncationMode(.tail)
                Text(copied == item.id ? t("Copied", "کپی شد") : IslandDates.time(item.date)).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button { data.togglePin(item) } label: { Image(systemName: item.isPinned ? "pin.fill" : "pin") }.accessibilityLabel(item.isPinned ? t("Unpin", "برداشتن سنجاق") : t("Pin", "سنجاق کردن"))
            Button { data.remove(item) } label: { Image(systemName: "xmark") }.accessibilityLabel(t("Remove", "حذف"))
        }
        .buttonStyle(IslandIconStyle()).islandCard(5).contentShape(Rectangle())
        .onTapGesture { data.copy(item); copied = item.id }
        .accessibilityElement(children: .contain).accessibilityAction(named: t("Copy", "کپی")) { data.copy(item) }
    }
    private func text(_ item: ClipboardItem) -> String {
        if case .image(_, let width, let height) = item.content { return t("Picture, \(number(width)) × \(number(height))", "تصویر، \(number(width)) × \(number(height))") }
        return item.text.split(whereSeparator: \.isNewline).first { !$0.allSatisfy(\.isWhitespace) }.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
    }
    @ViewBuilder private func icon(_ item: ClipboardItem) -> some View {
        switch item.content {
        case .image(let data, _, _): if let image = NSImage(data: data) { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill).frame(width: 34, height: 26).clipShape(.rect(cornerRadius: 4)) }
        case .link: Image(systemName: "link").foregroundStyle(.secondary)
        case .files: Image(systemName: "doc").foregroundStyle(.secondary)
        case .text: Image(systemName: "text.alignleft").foregroundStyle(.secondary)
        }
    }
}

#if !APPSTORE
struct IslandUsage: View {
    private var data: AIUsageData { .shared }

    var body: some View {
        let shown = data.shown.filter { data.tools[$0] != .notInstalled }
        Group {
            if data.tools.isEmpty { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity) }
            else if shown.isEmpty {
                IslandEmpty(symbol: "gauge.with.dots.needle.50percent", title: t("No coding tools found", "ابزار برنامه‌نویسی پیدا نشد"), advice: t("Limits of Claude Code and Codex show up here once you use them on this Mac.", "وقتی روی این مک از Claude Code یا Codex استفاده کنید، سقف مصرفشان این‌جا می‌آید."))
            } else {
                TimelineView(.everyMinute) { context in
                    ScrollView { LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 8, alignment: .top)], alignment: .leading, spacing: 8) { ForEach(shown) { card($0, context.date) } } }
                }
            }
        }
        .task { await data.watch() }
    }

    private func card(_ tool: CodingTool, _ now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(verbatim: tool.name).font(.system(size: 13, weight: .semibold))
                Spacer()
                if case .ready(let usage) = data.tools[tool] { Text(t("At \(IslandDates.time(usage.measured))", "ساعت \(IslandDates.time(usage.measured))")).font(.system(size: 10)).foregroundStyle(.secondary) }
            }
            if case .ready(let usage) = data.tools[tool] {
                ForEach(usage.windows) { window in
                    VStack(spacing: 3) {
                        HStack {
                            Text(window.title)
                            Spacer()
                            Text(window.used(at: now).map { t("\(percent($0 / 100)) used", "\(percent($0 / 100)) مصرف شده") } ?? t("Started again", "از نو شروع شد")).monospacedDigit()
                        }.font(.system(size: 11))
                        IslandBar(value: (window.used(at: now) ?? 0) / 100, tint: data.isHigh(window, at: now) ? .orange : .accentColor).frame(height: 6)
                        if let resets = window.resets, resets > now {
                            Text(t("Starts again in \(SystemFormat.duration(resets.timeIntervalSince(now)))", "\(SystemFormat.duration(resets.timeIntervalSince(now))) دیگر از نو شروع می‌شود")).font(.system(size: 10)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            } else { Text(islandLine(data.tools[tool]?.text(tool) ?? "")).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).islandCard()
    }
}
#endif

struct IslandColors: View {
    @State private var chosen: SharedColor?
    @State private var copied: String?
    @State private var sampler: NSColorSampler?
    private var store: SharedStore { .shared }
    private var controller: IslandController { .shared }

    var body: some View {
        let color = chosen ?? store.colors.first
        VStack(spacing: 12) {
            if let color {
                HStack(spacing: 16) {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(color)).overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.primary.opacity(0.2)))
                        .frame(width: 110).accessibilityLabel(color.hex)
                    VStack(spacing: 6) {
                        ForEach(IslandColorFormat.allCases, id: \.self) { format in
                            let text = format.text(color)
                            Button { copy(text) } label: {
                                HStack {
                                    Text(verbatim: format.title).foregroundStyle(.secondary).frame(width: 36, alignment: .leading)
                                    Text(verbatim: text).font(.system(size: 13, design: .monospaced)).environment(\.layoutDirection, .leftToRight)
                                    Spacer()
                                    Image(systemName: copied == text ? "checkmark" : "doc.on.doc").foregroundStyle(.secondary)
                                }.font(.system(size: 12)).padding(.horizontal, 10).frame(height: 30).background(.primary.opacity(0.08), in: .rect(cornerRadius: 8, style: .continuous)).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).accessibilityLabel(t("Copy \(format.title)", "کپی \(format.title)")).accessibilityValue(text)
                        }
                    }
                }
                .frame(height: 104)
                HStack(spacing: 7) {
                    Button { pick() } label: { Label(t("Pick a Color", "برداشتن رنگ"), systemImage: "eyedropper") }.buttonStyle(IslandTextStyle(isMain: true))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(store.colors, id: \.self) { item in
                                Button { chosen = item } label: { Circle().fill(Color(item)).overlay(Circle().strokeBorder(.primary.opacity(item == color ? 0.9 : 0.2), lineWidth: item == color ? 2 : 1)).frame(width: 24, height: 24) }
                                    .buttonStyle(.plain).help(item.hex).accessibilityLabel(item.hex)
                                    .contextMenu { Button(t("Remove", "حذف")) { store.colors.removeAll { $0 == item } } }
                            }
                        }.padding(2)
                    }
                }
            } else {
                IslandEmpty(symbol: "eyedropper", title: t("No colors yet", "هنوز رنگی نیست"), advice: t("Pick any point on the screen. Your last colors stay here.", "هر نقطه از صفحه را بردارید. رنگ‌های آخر شما همین‌جا می‌مانند.")) {
                    Button(t("Pick a Color", "برداشتن رنگ")) { pick() }.buttonStyle(IslandTextStyle(isMain: true))
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func pick() {
        let sampler = NSColorSampler()
        self.sampler = sampler
        controller.hold()
        sampler.show { picked in
            MainActor.assumeIsolated {
                self.sampler = nil
                controller.release()
                guard let c = picked?.usingColorSpace(.sRGB) else { return }
                let color = SharedColor(red: c.redComponent, green: c.greenComponent, blue: c.blueComponent)
                store.addColor(color)
                chosen = color
                if controller.settings.copiesPickedColor { copy(controller.settings.colorFormat.text(color)) }
            }
        }
    }
    private func copy(_ text: String) {
        WidgetClipboard.copy(text)
        copied = text
    }
}

struct IslandDownloads: View {
    private var data: DownloadsData { .shared }

    var body: some View {
        Group {
            if let items = data.state.value {
                VStack(spacing: 8) {
                    HStack {
                        Text(DataStore.shared.settings.downloads.folder?.name ?? "").font(.system(size: 11)).foregroundStyle(.secondary)
                        Spacer()
                        Button(t("Open Folder", "باز کردن پوشه")) { if let folder = DataStore.shared.settings.downloads.folder { NSWorkspace.shared.open(folder.url) } }.buttonStyle(IslandTextStyle())
                    }
                    if items.isEmpty, data.inProgress.isEmpty { IslandEmpty(symbol: "arrow.down.circle", title: t("Nothing here yet", "هنوز چیزی نیست"), advice: t("New downloads show up as they arrive.", "دانلودهای تازه همین که برسند این‌جا می‌آیند.")) }
                    else { ScrollView { LazyVStack(spacing: 4) { ForEach(data.inProgress) { row($0) }; ForEach(items) { row($0) } } } }
                }
            } else if data.state.problem == .nothingChosen {
                IslandEmpty(symbol: "arrow.down.circle", title: t("No folder chosen", "پوشه‌ای انتخاب نشده"), advice: t("Choose the folder your browser saves to. Makista looks only at that one.", "پوشه‌ای را که مرورگر در آن ذخیره می‌کند انتخاب کنید. مکیستا فقط همان را می‌بیند.")) { choose }
            } else if let problem = data.state.problem { IslandEmpty(symbol: "exclamationmark.triangle", title: problem.title, advice: problem.advice) { choose } }
            else { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .task { await data.watch() }
    }
    private var choose: some View { Button(t("Choose Folder…", "انتخاب پوشه…")) { IslandController.shared.close(); data.chooseFolder() }.buttonStyle(IslandTextStyle(isMain: true)) }

    private func row(_ item: DownloadItem) -> some View {
        HStack(spacing: 9) {
            Image(systemName: item.progress != nil || item.isPartial ? "arrow.down.circle" : item.isFolder ? "folder" : "doc").foregroundStyle(item.isPartial ? .blue : .secondary).frame(width: 20)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: item.name).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                if let progress = item.progress { IslandBar(value: progress, tint: .blue).frame(height: 4) }
                else { Text(islandLine([item.isFolder ? "" : SystemFormat.storage(item.size), item.kind].filter { !$0.isEmpty }.joined(separator: t(", ", "، ")))).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 0)
            if let progress = item.progress { Text(percent(progress)).font(.system(size: 11)).monospacedDigit() }
            else if !item.isPartial {
                Button { SharedStore.shared.addToShelf([item.url]) } label: { Image(systemName: "tray.and.arrow.down") }.help(t("Put on the Shelf", "گذاشتن در قفسه")).accessibilityLabel(t("Put on the Shelf", "گذاشتن در قفسه"))
                Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: { Image(systemName: "magnifyingglass") }.help(t("Show in Finder", "نمایش در Finder")).accessibilityLabel(t("Show in Finder", "نمایش در Finder"))
            }
        }
        .buttonStyle(IslandIconStyle(size: 24)).islandCard(6)
        .contentShape(Rectangle()).onTapGesture(count: 2) { if !item.isPartial { NSWorkspace.shared.open(item.url) } }
        .islandDrag(item.isPartial ? nil : item.url)
    }
}

extension View {
    @ViewBuilder func islandDrag(_ url: URL?) -> some View {
        if let url { onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() } } else { self }
    }
}

struct IslandDevices: View {
    private var accessories: SystemAccessories { .shared }
    private var outputs: SystemOutputs { .shared }
    #if APPSTORE
    /// Headphones aren't named: macOS keeps their batteries in a list without a public call.
    private static let noBattery = "No accessory reports a battery at the moment. Connect a wireless keyboard, mouse or trackpad to see it here."
    #else
    private static var noBattery: String { t("No accessory reports a battery at the moment. Connect a keyboard, mouse or headphones to see it here.", "الان هیچ دستگاهی میزان باتری‌اش را نمی‌گوید. صفحه‌کلید، ماوس یا هدفونی وصل کنید تا این‌جا بیاید.") }
    #endif

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                header(t("Batteries", "باتری‌ها"))
                if accessories.accessories.isEmpty {
                    Text(Self.noBattery)
                        .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).islandCard()
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 8)], spacing: 8) {
                        ForEach(accessories.accessories) { item in
                            HStack(spacing: 10) {
                                Image(systemName: item.symbol).font(.system(size: 18)).frame(width: 28).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(verbatim: item.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                    IslandBar(value: item.charge, tint: item.charge * 100 <= IslandController.shared.settings.lowBattery ? .red : .green).frame(height: 5)
                                }
                                if item.isCharging == true { Image(systemName: "bolt.fill").foregroundStyle(.green).accessibilityLabel(t("Charging", "در حال شارژ")) }
                                Text(percent(item.charge)).font(.system(size: 12)).monospacedDigit()
                            }
                            .islandCard().accessibilityElement(children: .combine)
                        }
                    }
                }
                header(t("Sound output", "خروجی صدا"))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 8)], spacing: 8) {
                    ForEach(outputs.outputs) { item in
                        Button { Task { await outputs.select(item) } } label: {
                            HStack(spacing: 10) {
                                Image(systemName: item.symbol).frame(width: 28)
                                Text(verbatim: item.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                Spacer(minLength: 0)
                                if item.id == outputs.currentID { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }.islandCard().contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(item.id == outputs.currentID ? .isSelected : [])
                    }
                }
            }
            .padding(.bottom, 6)
        }
        .watching(accessories, outputs)
    }
    private func header(_ text: String) -> some View { Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader) }
}

struct IslandStats: View {
    private var parts: [IslandStat] { IslandStat.allCases.filter(IslandController.shared.settings.stats.contains) }
    var body: some View {
        if parts.isEmpty { IslandEmpty(symbol: "chart.bar", title: t("Nothing to show here", "این‌جا چیزی برای نمایش نیست"), advice: t("Choose what Stats shows in the Island’s settings.", "در تنظیمات جزیره انتخاب کنید چه چیزهایی دیده شود.")) }
        else {
            GeometryReader { g in
                let columns = parts.count == 1 ? 1 : parts.count <= 4 ? 2 : 3, rows = (parts.count + columns - 1) / columns
                let height = max(66, (g.size.height - CGFloat(rows - 1) * 8) / CGFloat(rows) - 18)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
                    ForEach(parts) { part in
                        figure(part).frame(maxWidth: .infinity, alignment: .topLeading).frame(height: height, alignment: .topLeading).islandCard(9)
                    }
                }
            }
        }
    }
    @ViewBuilder private func figure(_ part: IslandStat) -> some View {
        switch part {
        case .processor: IslandProcessor()
        case .memory: IslandMemory()
        case .graphics: IslandGraphics()
        case .network: IslandFlow(kind: .network)
        case .disk: IslandFlow(kind: .disk)
        #if !APPSTORE
        case .heat: IslandHeat()
        #endif
        }
    }
}

private struct IslandFigure<Below: View>: View {
    let name: String
    let value: String
    @ViewBuilder var below: Below
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(value).font(.system(size: 14, weight: .semibold)).monospacedDigit().lineLimit(1)
            }
            below.frame(maxHeight: .infinity)
        }
        .accessibilityElement(children: .combine)
    }
}

struct IslandGraph: View {
    let values: [Double]
    var top: Double?
    var tint: Color = .accentColor
    var body: some View {
        Canvas { context, size in
            guard values.count > 1 else { return }
            let most = max(top ?? values.max() ?? 1, 0.000_1), step = size.width / CGFloat(SystemHistory.length - 1), start = size.width - step * CGFloat(values.count - 1)
            var line = Path()
            for (i, value) in values.enumerated() {
                let p = CGPoint(x: start + CGFloat(i) * step, y: size.height - 1 - (size.height - 2) * min(1, value / most))
                if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
            }
            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height)); area.addLine(to: CGPoint(x: start, y: size.height)); area.closeSubpath()
            context.fill(area, with: .color(tint.opacity(0.2)))
            context.stroke(line, with: .color(tint), lineWidth: 1.5)
        }
        .environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
    }
}

private struct IslandProcessor: View {
    private var data: SystemProcessor { .shared }
    var body: some View {
        IslandFigure(name: t("Processor", "پردازنده"), value: data.total.map { percent($0) } ?? "—") {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(data.cores.enumerated()), id: \.offset) { i, load in
                    GeometryReader { g in
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 2).fill(.primary.opacity(0.12))
                            RoundedRectangle(cornerRadius: 2).fill(data.coreKinds.indices.contains(i) && data.coreKinds[i] == .efficiency ? Color.teal : .accentColor).frame(height: max(2, g.size.height * load))
                        }
                    }
                }
            }.environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
        }.watching(data)
    }
}
private struct IslandMemory: View {
    private var data: SystemMemory { .shared }
    var body: some View {
        IslandFigure(name: t("Memory", "حافظه"), value: data.reading.map { percent($0.share) } ?? "—") {
            VStack(alignment: .leading, spacing: 4) {
                IslandGraph(values: data.history.values, top: 1, tint: data.reading?.pressure == .critical ? .red : data.reading?.pressure == .high ? .yellow : .green)
                if let reading = data.reading { Text(t("\(SystemFormat.memory(reading.used)) of \(SystemFormat.memory(reading.total))", "\(SystemFormat.memory(reading.used)) از \(SystemFormat.memory(reading.total))")).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1) }
            }
        }.watching(data)
    }
}
private struct IslandGraphics: View {
    private var data: SystemGraphics { .shared }
    var body: some View { IslandFigure(name: t("Graphics", "گرافیک"), value: data.load.map { percent($0) } ?? "—") { IslandGraph(values: data.history.values, top: 1, tint: .purple) }.watching(data) }
}
private struct IslandFlow: View {
    enum Kind { case network, disk }
    let kind: Kind
    var body: some View {
        if kind == .network {
            let data = SystemNetworkActivity.shared
            flow(t("Network", "شبکه"), data.speed.map { (SystemFormat.networkSpeed($0.incoming), SystemFormat.networkSpeed($0.outgoing)) }, "arrow.down", "arrow.up", data.downHistory.values, .blue).watching(data)
        } else {
            let data = SystemDiskActivity.shared
            flow(t("Disk", "دیسک"), data.speed.map { (SystemFormat.diskSpeed($0.incoming), SystemFormat.diskSpeed($0.outgoing)) }, "book", "pencil", data.readHistory.values, .orange).watching(data)
        }
    }
    private func flow(_ name: String, _ speed: (String, String)?, _ first: String, _ second: String, _ values: [Double], _ tint: Color) -> some View {
        IslandFigure(name: name, value: speed == nil ? "—" : "") {
            VStack(alignment: .leading, spacing: 3) {
                if let speed {
                    Label(speed.0, systemImage: first).lineLimit(1).minimumScaleFactor(0.8)
                    Label(speed.1, systemImage: second).lineLimit(1).minimumScaleFactor(0.8)
                }
                IslandGraph(values: values, tint: tint)
            }.font(.system(size: 11)).monospacedDigit().labelStyle(IslandTightLabel())
        }
    }
}
private struct IslandTightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 5) { configuration.icon.font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary).frame(width: 11); configuration.title } }
}
#if !APPSTORE
private struct IslandHeat: View {
    private var data: SystemHeat { .shared }
    var body: some View {
        IslandFigure(name: t("Temperature", "دما"), value: "") {
            VStack(alignment: .leading, spacing: 4) {
                ForEach([SystemHeat.Part.processor, .graphics, .battery]) { part in
                    HStack { Text(part.title).foregroundStyle(.secondary); Spacer(minLength: 2); Text(text(part)).monospacedDigit() }.font(.system(size: 11)).lineLimit(1)
                }
            }
        }.watching(data)
    }
    private func text(_ part: SystemHeat.Part) -> String {
        switch data.figure(part) {
        case .celsius(let value): SystemFormat.temperature(value)
        case .resting: t("Resting", "در استراحت")
        case .missing: t("No sensor", "بدون حسگر")
        case nil: "—"
        }
    }
}
#endif

// MARK: Mirror

/// The camera runs only while the Mirror is open. Nothing is saved.
struct IslandMirror: View {
    #if APPSTORE
    /// Neutral, as App Review asks: the question itself is macOS's, right after the click.
    private static let ask = "Use the Camera"
    private static var missing: String { t("Restart the Mac, then try again.", "مک را دوباره راه‌اندازی کنید و باز امتحان کنید.") }
    #else
    private static var ask: String { t("Allow Camera…", "اجازهٔ دوربین…") }
    private static var missing: String { t("This copy of Makista was built without camera access.", "این نسخهٔ مکیستا بدون دسترسی به دوربین ساخته شده است.") }
    #endif
    @State private var status = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var camera = IslandCamera()
    private var settings: IslandSettings { IslandController.shared.settings }

    var body: some View {
        if Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") == nil {
            // Asking without this line would make macOS end the app.
            IslandEmpty(symbol: "video.slash", title: t("The camera isn’t available", "دوربین در دسترس نیست"), advice: Self.missing)
        } else {
            switch status {
            case .authorized: picture
            case .notDetermined:
                IslandEmpty(symbol: "person.crop.square", title: t("Use the camera as a mirror", "دوربین به‌جای آینه"), advice: t("macOS will ask once. The camera is on only while the Mirror is open, and nothing is recorded.", "macOS یک بار می‌پرسد. دوربین فقط تا وقتی آینه باز است روشن می‌ماند و چیزی ضبط نمی‌شود.")) {
                    Button(Self.ask) {
                        IslandController.shared.hold()
                        Task { _ = await AVCaptureDevice.requestAccess(for: .video); status = AVCaptureDevice.authorizationStatus(for: .video); IslandController.shared.release() }
                    }.buttonStyle(IslandTextStyle(isMain: true))
                }
            default:
                IslandEmpty(symbol: "video.slash", title: t("Makista isn’t allowed to use the camera", "مکیستا اجازهٔ استفاده از دوربین را ندارد"), advice: t("Allow it in System Settings, under Privacy & Security, Camera.", "در تنظیمات سیستم، بخش Privacy & Security و بعد Camera اجازه بدهید.")) {
                    Button(t("Open System Settings", "باز کردن تنظیمات سیستم")) { if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") { NSWorkspace.shared.open(url) } }.buttonStyle(IslandTextStyle())
                }
            }
        }
    }

    private var picture: some View {
        ZStack {
            if camera.isMissing { IslandEmpty(symbol: "video.slash", title: t("No camera found", "دوربینی پیدا نشد"), advice: t("Connect a camera and open the Mirror again.", "دوربینی وصل کنید و آینه را دوباره باز کنید.")) }
            else { IslandCameraPicture(session: camera.session, flips: settings.mirrorFlips).clipShape(.rect(cornerRadius: 14, style: .continuous)).accessibilityLabel(t("Camera picture", "تصویر دوربین")) }
        }
        .task(id: settings.mirrorCamera) { await camera.run(settings.mirrorCamera) }
    }
}

@MainActor @Observable final class IslandCamera {
    private(set) var isMissing = false
    @ObservationIgnored let session = AVCaptureSession()
    @ObservationIgnored private let queue = DispatchQueue(label: "app.makista.mirror")

    static var devices: [AVCaptureDevice] { AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera], mediaType: .video, position: .unspecified).devices }

    /// Runs until the view goes away.
    func run(_ wanted: String) async {
        let device = Self.devices.first { $0.uniqueID == wanted } ?? AVCaptureDevice.default(for: .video)
        guard let device, let input = try? AVCaptureDeviceInput(device: device) else { isMissing = true; return }
        isMissing = false
        let box = Box(session: session, input: input)
        queue.async {
            box.session.beginConfiguration()
            box.session.inputs.forEach(box.session.removeInput)
            if box.session.canAddInput(box.input) { box.session.addInput(box.input) }
            box.session.commitConfiguration()
            box.session.startRunning()
        }
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(86_400)) }
        queue.async { box.session.stopRunning(); box.session.inputs.forEach(box.session.removeInput) }
    }
    private struct Box: @unchecked Sendable { let session: AVCaptureSession; let input: AVCaptureDeviceInput }
}

struct IslandCameraPicture: NSViewRepresentable {
    let session: AVCaptureSession
    let flips: Bool
    func makeNSView(context: Context) -> NSView {
        let view = NSView(), layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        view.layer = layer
        view.wantsLayer = true
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {
        guard let connection = (view.layer as? AVCaptureVideoPreviewLayer)?.connection, connection.isVideoMirroringSupported else { return }
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = flips
    }
}
