import SwiftUI

// MARK: - Endpoints

enum EndpointsWidget: DockWidget {
    static let id = "endpoints"
    static var title: String { t("Endpoints", "نشانی‌ها") }
    static let symbol = "waveform.path.ecg"
    static let group = DockWidgetGroup.developer
    static var options: [WidgetOption] {
        [.choice("which", t("Show", "نمایش"), [("", t("All of them", "همه"))] + DataStore.shared.settings.endpoints.map { ($0.id.uuidString, name($0)) }),
         .choice("click", t("Click", "کلیک"), [("card", t("Open the card", "باز کردن کارت")), ("check", t("Check now", "بررسی همین حالا"))])]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { EndpointsFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { EndpointsCard(widget: widget) }
    static func click(_ widget: PlacedWidget) -> Bool {
        guard widget.value("click", "card") == "check", !shown(widget).isEmpty else { return false }
        Task { await EndpointData.shared.refresh() }
        return true
    }
    static func name(_ endpoint: Endpoint) -> String { endpoint.name.isEmpty ? EndpointCheck.url(endpoint.address)?.host() ?? endpoint.address : endpoint.name }
    static func shown(_ widget: PlacedWidget) -> [Endpoint] {
        let all = DataStore.shared.settings.endpoints
        return all.first { $0.id.uuidString == widget.value("which", "") }.map { [$0] } ?? all
    }
    static func speed(_ milliseconds: Double) -> String { let n = number(Int(milliseconds.rounded())); return t("\(n) ms", "\(n) میلی‌ثانیه") }
}

private struct EndpointsFace: View {
    let widget: PlacedWidget, height: CGFloat
    private let data = EndpointData.shared
    var body: some View {
        let shown = EndpointsWidget.shown(widget), checks = shown.filter { !data.offline.contains($0.id) }.compactMap { data.reports[$0.id]?.last }, down = checks.count { !$0.isUp }
        // Without a connection nothing is known about a server, good or bad.
        let isOffline = down == 0 && shown.contains { data.offline.contains($0.id) }
        let tint: Color = checks.isEmpty || isOffline ? .secondary : down > 0 ? .red : .green
        let state = shown.isEmpty ? t("None added", "چیزی اضافه نشده") : isOffline ? t("Mac offline", "مک آفلاین است") : checks.isEmpty ? t("Checking…", "در حال بررسی…") : down == 0 ? t("All up", "همه برقرار") : t("\(number(down)) down", "\(number(down)) قطع")
        Group {
            if widget.size == .wide {
                WideFace(height: height, name: EndpointsWidget.title, title: shown.count == 1 ? EndpointsWidget.name(shown[0]) : state, detail: shown.count == 1 ? checks.first.map { $0.isUp ? EndpointsWidget.speed($0.milliseconds) : t("Down", "قطع") } ?? state : shown.isEmpty ? t("Click to add one", "برای افزودن کلیک کنید") : t("\(number(shown.count)) addresses", "\(number(shown.count)) نشانی")) {
                    FaceSymbol(height: height, name: EndpointsWidget.symbol, tint: tint)
                }
            } else { SmallFace(height: height, name: EndpointsWidget.title, value: state) { FaceLabel(height: height, symbol: down > 0 ? "exclamationmark.triangle.fill" : isOffline ? "wifi.slash" : EndpointsWidget.symbol, text: shown.isEmpty ? t("Add", "افزودن") : isOffline ? t("Offline", "آفلاین") : checks.isEmpty ? "–" : down > 0 ? number(down) : t("Up", "برقرار"), tint: tint) } }
        }
        .task { await data.watch() }
    }
}

private struct EndpointsCard: View {
    let widget: PlacedWidget
    private let data = EndpointData.shared
    @State private var address = ""
    @State private var invalid = false
    var body: some View {
        let shown = EndpointsWidget.shown(widget)
        WidgetCard(title: EndpointsWidget.title, symbol: EndpointsWidget.symbol, width: 330) {
            if shown.isEmpty { CardEmpty(symbol: EndpointsWidget.symbol, title: t("No addresses yet", "هنوز نشانی‌ای نیست"), advice: t("Add one and Makista checks whether it answers while this widget is on screen.", "یکی اضافه کنید تا مکیستا، وقتی این ابزارک دیده می‌شود، بررسی کند که پاسخ می‌دهد یا نه.")) }
            Ticking(every: shown.isEmpty ? nil : 60) { now in
                CardList(items: shown, limit: 5, rowHeight: 48) { endpoint in
                    let isOffline = data.offline.contains(endpoint.id), report = data.reports[endpoint.id], last = isOffline ? nil : report?.last
                    HStack(spacing: 8) {
                        Circle().fill(last == nil ? .gray : last?.isUp == true ? .green : .red).frame(width: 8, height: 8).accessibilityHidden(true)
                        RowText(title: EndpointsWidget.name(endpoint), detail: isOffline ? DataProblem.offline.title : detail(report, now))
                        Spacer(minLength: 4)
                        if let last, last.isUp { Text(EndpointsWidget.speed(last.milliseconds)).font(.caption).monospacedDigit().foregroundStyle(.secondary) }
                        IconButton(symbol: "minus.circle", label: t("Remove", "حذف")) { DataStore.shared.settings.endpoints.removeAll { $0.id == endpoint.id } }.foregroundStyle(.secondary)
                    }
                }
            }
            HStack {
                TextField(t("Address", "نشانی"), text: $address, prompt: Text(verbatim: "https://example.com")).textFieldStyle(.roundedBorder).leftToRight().onSubmit(add).onChange(of: address) { invalid = false }
                IconButton(symbol: "plus.circle.fill", label: t("Add", "افزودن"), action: add).font(.title3).disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if invalid { Text(DataProblem.badAddress.advice).font(.caption).foregroundStyle(.orange) }
        } accessory: {
            if !shown.isEmpty { IconButton(symbol: "arrow.clockwise", label: t("Check Now", "بررسی همین حالا")) { Task { await data.refresh() } } }
        }
        .task { await data.watch() }
    }
    private func detail(_ report: EndpointReport?, _ now: Date) -> String {
        guard let last = report?.last else { return t("Not checked yet", "هنوز بررسی نشده") }
        let since = report?.since.map { t("for \(SystemFormat.duration(max(60, now.timeIntervalSince($0))))", "از \(SystemFormat.duration(max(60, now.timeIntervalSince($0)))) پیش") } ?? ""
        return last.isUp ? t("Up \(since)", "برقرار \(since)") : (last.problem?.title ?? t("Down", "قطع")) + " " + since
    }
    private func add() {
        let text = address.trimmingCharacters(in: .whitespaces)
        guard EndpointCheck.url(text) != nil else { invalid = true; return }
        var new = Endpoint(); new.address = text
        DataStore.shared.settings.endpoints.append(new)
        address = ""
    }
}

// MARK: - Timestamp

enum TimestampWidget: DockWidget {
    static let id = "timestamp"
    static var title: String { t("Timestamp", "مُهر زمان") }
    static let symbol = "number"
    static let group = DockWidgetGroup.developer
    static var options: [WidgetOption] {
        [.choice("unit", t("Count in", "شمارش به"), [("s", t("Seconds", "ثانیه")), ("ms", t("Milliseconds", "میلی‌ثانیه"))]),
         .choice("zone", t("Time zone", "منطقهٔ زمانی"), [("local", t("This Mac’s", "همین مک")), ("utc", "UTC")]),
         .toggle("clickCopies", t("Copy the current one with a click", "کپی زمان فعلی با کلیک"), true), WidgetDates.calendarOption()]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { TimestampFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { TimestampCard(widget: widget) }
    static func click(_ widget: PlacedWidget) -> Bool {
        guard widget.flag("clickCopies", true) else { return false }
        WidgetClipboard.copy(text(.now, widget))
        copied = .now
        return true
    }
    static func text(_ date: Date, _ widget: PlacedWidget) -> String { String(Int64((date.timeIntervalSince1970 * (widget.value("unit", "s") == "ms" ? 1000 : 1)).rounded(.down))) }
    static func zone(_ widget: PlacedWidget) -> TimeZone { widget.value("zone", "local") == "utc" ? .gmt : .current }
    static func iso(_ date: Date, _ zone: TimeZone) -> String { date.formatted(Date.ISO8601FormatStyle(timeZone: zone)) }

    /// Seconds, milliseconds, microseconds and nanoseconds are told apart by their size; ISO 8601 dates are read too.
    static func read(_ text: String) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let value = ConvertKind.parse(trimmed, slashIsPoint: false), !trimmed.dropFirst().contains("-") {
            let size = abs(value), scale = size >= 1e17 ? 1e9 : size >= 1e14 ? 1e6 : size >= 1e11 ? 1e3 : 1
            return Date(timeIntervalSince1970: value / scale)
        }
        return (try? Date(trimmed, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) ?? (try? Date(trimmed, strategy: .iso8601)) ?? (try? Date(trimmed, strategy: Date.ISO8601FormatStyle().year().month().day()))
    }
    @MainActor private static var copied: Date { get { CopiedFlash.shared.date } set { CopiedFlash.shared.date = newValue } }
}

/// Lets a face say "Copied" for a moment after a click.
@MainActor @Observable final class CopiedFlash {
    static let shared = CopiedFlash()
    var date = Date.distantPast
}

private struct TimestampFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        Ticking(every: 1) { now in
            let text = TimestampWidget.text(now, widget), copied = now.timeIntervalSince(CopiedFlash.shared.date) < 1.5
            if widget.size == .wide {
                WideFace(height: height, name: TimestampWidget.title, title: String(text.prefix(10)), detail: copied ? t("Copied", "کپی شد") : t("Click to copy", "برای کپی کلیک کنید")) { FaceSymbol(height: height, name: copied ? "checkmark" : "number", tint: copied ? .green : nil) }
            } else {
                SmallFace(height: height, name: TimestampWidget.title, value: text) {
                    if copied { FaceSymbol(height: height, name: "checkmark", tint: .green) }
                    else {
                        VStack(spacing: height * 0.02) {
                            Text(verbatim: String(text.prefix(5))); Text(verbatim: String(text.dropFirst(5).prefix(5)))
                        }
                        .font(.system(size: height * 0.26, weight: .semibold, design: .monospaced))
                    }
                }
            }
        }
    }
}

private struct TimestampCard: View {
    let widget: PlacedWidget
    @State private var text = ""
    @State private var picked = Date.now
    var body: some View {
        let zone = TimestampWidget.zone(widget), calendar = WidgetDates.calendar(widget)
        WidgetCard(title: TimestampWidget.title, symbol: TimestampWidget.symbol, width: 320) {
            Ticking(every: 1) { now in
                VStack(spacing: 6) {
                    code(t("Now", "اکنون"), TimestampWidget.text(now, widget)); code("ISO 8601", TimestampWidget.iso(now, zone))
                }
            }
            Divider()
            TextField(t("Read a timestamp", "خواندن مُهر زمان"), text: $text, prompt: Text(verbatim: "1766500000")).textFieldStyle(.roundedBorder).leftToRight()
            if let date = TimestampWidget.read(text) {
                Text(WidgetDates.text(date, "EEEEdMMMMyHHmmss", calendar, zone: zone)).font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                code("ISO 8601", TimestampWidget.iso(date, zone))
            } else {
                Text(text.trimmingCharacters(in: .whitespaces).isEmpty ? t("Type a number or an ISO date to see when it is.", "عدد یا تاریخ ISO بنویسید تا زمانش را ببینید.") : t("This isn’t a timestamp.", "این مُهر زمان نیست.")).font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            DatePicker(t("Date", "تاریخ"), selection: $picked).environment(\.calendar, calendar).environment(\.timeZone, zone).font(.callout)
            code(t("Its timestamp", "مُهر زمانش"), TimestampWidget.text(picked, widget))
        }
    }
    private func code(_ title: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 6)
            Text(verbatim: value).font(.callout.monospaced()).lineLimit(1).minimumScaleFactor(0.7).textSelection(.enabled).leftToRight()
            CopyButton(text: value).buttonStyle(.borderless)
        }
        .font(.callout)
    }
}
