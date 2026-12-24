import MakistaKit
import SwiftUI

/// Redraws at a pace while on screen. A minute's pace follows the clock's own minutes; nil stands still.
struct Ticking<Content: View>: View {
    let every: Double?
    @ViewBuilder let content: (Date) -> Content

    var body: some View {
        if let every {
            if every >= 60 { TimelineView(.everyMinute) { _ in stack(.now) } }
            else { TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: every)) { stack(max($0.date, .now)) } }
        } else { stack(.now) }
    }
    /// Several views in a card sit as the card's own would. A timeline alone would center them.
    private func stack(_ now: Date) -> some View { VStack(alignment: .leading, spacing: 12) { content(now) } }
}

// MARK: - Clock

enum ClockWidget: DockWidget {
    static let id = "clock"
    static var title: String { t("Clock", "ساعت") }
    static let symbol = "clock"
    static let group = DockWidgetGroup.time
    static var options: [WidgetOption] {
        [.choice("style", t("Face", "صفحه"), [("digital", t("Digital", "دیجیتال")), ("analog", t("Analog", "عقربه‌ای"))]),
         .choice("city", t("City", "شهر"), [("", t("This Mac’s time", "زمان همین مک"))] + SunPlace.cities.map { ($0.id, $0.title) }),
         WidgetDates.clockOption(),
         .toggle("seconds", t("Seconds", "ثانیه"), false),
         .toggle("date", t("Date", "تاریخ"), true),
         WidgetDates.calendarOption(),
         .toggle("others", t("Date in the other calendars, in the card", "تاریخ تقویم‌های دیگر در کارت"), true)]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { ClockFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { ClockCard(widget: widget) }

    static func place(_ widget: PlacedWidget) -> SunPlace? { SunPlace.cities.first { $0.id == widget.value("city", "") } }
}

private struct ClockFace: View {
    let widget: PlacedWidget, height: CGFloat

    var body: some View {
        let place = ClockWidget.place(widget), zone = place?.timeZone ?? .current, seconds = widget.flag("seconds", false)
        let twelve = WidgetDates.usesTwelveHours(widget), calendar = WidgetDates.calendar(widget), shows = widget.flag("date", true)
        Ticking(every: seconds ? 1 : 60) { now in
            let time = WidgetDates.time(now, twelve: twelve, seconds: seconds, marker: widget.size == .wide, zone: zone)
            if widget.value("style", "digital") == "analog" {
                if widget.size == .wide {
                    WideFace(height: height, name: ClockWidget.title, title: time, detail: detail(now, place, calendar, shows, zone)) {
                        ClockDial(date: now, zone: zone, seconds: seconds).frame(width: height * 0.7, height: height * 0.7)
                    }
                } else {
                    SmallFace(height: height, name: ClockWidget.title, value: time) { ClockDial(date: now, zone: zone, seconds: seconds).padding(height * 0.1) }
                }
            } else if widget.size == .wide {
                VStack(spacing: height * 0.01) {
                    Text(time).font(.system(size: height * 0.42, weight: .semibold, design: .rounded)).monospacedDigit()
                    let under = detail(now, place, calendar, shows, zone)
                    if !under.isEmpty { Text(under).font(.system(size: height * 0.2, weight: .medium)).foregroundStyle(.secondary) }
                }
                .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, height * 0.14)
                .frame(width: height * FaceSize.wide, height: height)
                .contentShape(Rectangle()).inMakistaLanguage()
                .accessibilityElement(children: .combine).accessibilityLabel(ClockWidget.title)
            } else {
                SmallFace(height: height, name: ClockWidget.title, value: time) {
                    FaceStat(height: height, figure: time, caption: place?.title ?? (shows ? WidgetDates.text(now, "EEEd", calendar, zone: zone) : ""))
                }
            }
        }
    }

    private func detail(_ now: Date, _ place: SunPlace?, _ calendar: Calendar, _ shows: Bool, _ zone: TimeZone) -> String {
        let date = shows ? WidgetDates.text(now, place == nil ? "EEEEdMMMM" : "EEEd", calendar, zone: zone) : ""
        return [place?.title ?? "", date].filter { !$0.isEmpty }.joined(separator: t(", ", "، "))
    }
}

struct ClockDial: View {
    let date: Date, zone: TimeZone
    var seconds = false

    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2, c = CGPoint(x: size.width / 2, y: size.height / 2)
            func point(_ turn: Double, _ length: Double) -> CGPoint { CGPoint(x: c.x + sin(turn * 2 * .pi) * r * length, y: c.y - cos(turn * 2 * .pi) * r * length) }
            func hand(_ turn: Double, _ length: Double, _ width: Double, _ color: Color, tail: Double = 0) {
                context.stroke(Path { $0.move(to: point(turn, -tail)); $0.addLine(to: point(turn, length)) }, with: .color(color), style: StrokeStyle(lineWidth: r * width, lineCap: .round))
            }
            context.stroke(Path(ellipseIn: CGRect(x: c.x - r * 0.97, y: c.y - r * 0.97, width: r * 1.94, height: r * 1.94)), with: .color(.primary.opacity(0.2)), lineWidth: r * 0.06)
            for tick in 0..<12 {
                let turn = Double(tick) / 12, long = tick % 3 == 0
                context.stroke(Path { $0.move(to: point(turn, long ? 0.7 : 0.78)); $0.addLine(to: point(turn, 0.85)) }, with: .color(.primary.opacity(long ? 0.75 : 0.35)),
                               style: StrokeStyle(lineWidth: r * 0.05, lineCap: .round))
            }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
            let s = Double(parts.second ?? 0), m = Double(parts.minute ?? 0) + (seconds ? s / 60 : 0), h = Double((parts.hour ?? 0) % 12) + m / 60
            hand(h / 12, 0.45, 0.11, .primary)
            hand(m / 60, 0.7, 0.08, .primary)
            if seconds { hand(s / 60, 0.76, 0.035, .orange, tail: 0.15) }
            context.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.06, y: c.y - r * 0.06, width: r * 0.12, height: r * 0.12)), with: .color(seconds ? .orange : .primary))
        }
        .leftToRight().accessibilityHidden(true)
    }
}

private struct ClockCard: View {
    let widget: PlacedWidget
    @Bindable private var memory = WidgetMemory.shared

    var body: some View {
        let zone = ClockWidget.place(widget)?.timeZone ?? .current, twelve = WidgetDates.usesTwelveHours(widget), calendar = WidgetDates.calendar(widget)
        let cities = memory.saved.cities.compactMap { id in SunPlace.cities.first { $0.id == id } }
        WidgetCard(title: ClockWidget.place(widget)?.title ?? ClockWidget.title, symbol: ClockWidget.symbol) {
            Ticking(every: 1) { now in
                HStack(spacing: 14) {
                    ClockDial(date: now, zone: zone, seconds: true).frame(width: 84, height: 84)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(WidgetDates.time(now, twelve: twelve, seconds: true, zone: zone)).font(.system(size: 26, weight: .semibold, design: .rounded)).monospacedDigit()
                        Text(WidgetDates.text(now, "EEEE", calendar, zone: zone)).font(.callout)
                        Text(WidgetDates.text(now, "dMMMMy", calendar, zone: zone)).font(.callout).foregroundStyle(.secondary)
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                }
                if widget.flag("others", true) {
                    VStack(spacing: 5) {
                        ForEach(others(than: calendar), id: \.1) { title, id in
                            CardLine(title: title, value: WidgetDates.text(now, "dMMMMy", Calendar(identifier: id), zone: zone))
                        }
                    }
                }
            }
            Divider()
            if cities.isEmpty {
                Text(t("Add cities to see their time here.", "شهرها را اضافه کنید تا ساعتشان این‌جا دیده شود.")).font(.callout).foregroundStyle(.secondary)
            } else {
                Ticking(every: 60) { now in
                    CardList(items: cities, limit: 5, rowHeight: 36) { place in
                        HStack {
                            RowText(title: place.title, detail: difference(place.timeZone, now, calendar))
                            Spacer()
                            Text(WidgetDates.time(now, twelve: twelve, zone: place.timeZone)).font(.title3).monospacedDigit()
                            IconButton(symbol: "minus.circle", label: t("Remove \(place.title)", "حذف \(place.title)")) { memory.saved.cities.removeAll { $0 == place.id } }
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        } accessory: {
            Menu {
                ForEach(SunPlace.cities.filter { !memory.saved.cities.contains($0.id) }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }) { place in
                    Button(place.title) { memory.saved.cities.append(place.id) }
                }
            } label: { Image(systemName: "plus") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(t("Add a City", "افزودن شهر")).help(t("Add a City", "افزودن شهر"))
        }
    }

    private func others(than own: Calendar) -> [(String, Calendar.Identifier)] {
        let shared: [(String, Calendar.Identifier)] = [(t("Gregorian", "میلادی"), .gregorian), (t("Hijri", "هجری قمری"), .islamicUmmAlQura)]
        #if APPSTORE
        let all = shared
        #else
        let all = (WidgetDates.language.isPersian ? [(t("Persian", "هجری شمسی"), .persian)] : []) + shared
        #endif
        return all.filter { $0.1 != own.identifier }
    }

    private func difference(_ zone: TimeZone, _ now: Date, _ calendar: Calendar) -> String {
        var there = Calendar(identifier: .gregorian), here = there
        there.timeZone = zone; here.timeZone = .current
        let day = (there.ordinality(of: .day, in: .era, for: now) ?? 0) - (here.ordinality(of: .day, in: .era, for: now) ?? 0)
        let name = day == 0 ? t("Today", "امروز") : day > 0 ? t("Tomorrow", "فردا") : t("Yesterday", "دیروز")
        let minutes = (zone.secondsFromGMT(for: now) - TimeZone.current.secondsFromGMT(for: now)) / 60
        guard minutes != 0 else { return name + t(", same time", "، هم‌زمان") }
        let length = SystemFormat.duration(Double(abs(minutes)) * 60)
        return minutes > 0 ? t("\(name), \(length) ahead", "\(name)، \(length) جلوتر") : t("\(name), \(length) behind", "\(name)، \(length) عقب‌تر")
    }
}

// MARK: - Up Next

enum UpNextWidget: DockWidget {
    static let id = "upNext"
    static var title: String { t("Up Next", "رویداد بعدی") }
    static let symbol = "calendar"
    static let group = DockWidgetGroup.time
    static var options: [WidgetOption] {
        [.choice("click", t("Click", "کلیک"), [("join", t("Join the call when it is time", "پیوستن به تماس، وقتی زمانش برسد")), ("open", t("Open in Calendar", "باز کردن در تقویم")), ("card", t("Open the card", "باز کردن کارت"))]),
         .number("joinBefore", t("Join from this many minutes before", "پیوستن از چند دقیقه قبل"), 1...60, 10),
         .toggle("allDay", t("All-day events in the card", "رویدادهای تمام‌روز در کارت"), true),
         .toggle("tomorrow", t("Tomorrow in the card", "فردا در کارت"), true),
         WidgetDates.clockOption(), WidgetDates.calendarOption()]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { UpNextFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { UpNextCard(widget: widget) }

    static func click(_ widget: PlacedWidget) -> Bool {
        guard let event = CalendarData.shared.state.value.flatMap({ CalendarData.next(in: $0, at: .now) }) else { return false }
        switch widget.value("click", "join") {
        case "join":
            guard canJoin(event, widget, .now) else { return false }
            CalendarData.shared.join(event)
        case "open": CalendarData.shared.open(event)
        default: return false
        }
        return true
    }
    static func canJoin(_ event: UpcomingEvent, _ widget: PlacedWidget, _ now: Date) -> Bool {
        event.joinLink != nil && event.end > now && event.start.timeIntervalSince(now) <= widget.number("joinBefore", 10) * 60
    }
    static func color(_ hex: String) -> Color { SharedColor(hex: hex)?.color ?? .accentColor }
    static func when(_ event: UpcomingEvent, _ now: Date) -> String {
        if event.isRunning(at: now) { return t("Now", "همین حالا") }
        let (figure, unit) = WidgetDates.ahead(event.start.timeIntervalSince(now))
        return t("in \(figure) \(unit)", "\(figure) \(unit) دیگر")
    }
}

extension SharedColor {
    init?(hex: String) {
        let text = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard text.count == 6, let value = Int(text, radix: 16) else { return nil }
        self.init(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }
}

private struct UpNextFace: View {
    let widget: PlacedWidget, height: CGFloat
    private let data = CalendarData.shared

    var body: some View {
        Ticking(every: 60) { now in
            let event = data.state.value.flatMap { CalendarData.next(in: $0, at: now) }
            if widget.size == .wide {
                WideFace(height: height, name: UpNextWidget.title, title: title(event), detail: detail(event, now)) {
                    if let event { Capsule().fill(UpNextWidget.color(event.color)).frame(width: height * 0.09, height: height * 0.62) }
                    else { FaceSymbol(height: height, name: symbol, tint: .secondary) }
                }
            } else {
                SmallFace(height: height, name: UpNextWidget.title, value: [title(event), detail(event, now)].joined(separator: ", ")) {
                    if let event {
                        let span = WidgetDates.ahead(event.start.timeIntervalSince(now)), running = event.isRunning(at: now)
                        FaceStat(height: height, figure: running ? t("Now", "الان") : span.figure, caption: running ? event.title : span.unit, tint: UpNextWidget.color(event.color))
                    } else {
                        FaceLabel(height: height, symbol: symbol, text: data.state.problem == nil ? t("Free", "آزاد") : t("Connect", "اتصال"))
                    }
                }
            }
        }
        .task { await data.watch() }
    }

    private var symbol: String { data.state.problem == nil ? "calendar" : "calendar.badge.exclamationmark" }
    private func title(_ event: UpcomingEvent?) -> String {
        if let event { return event.title.isEmpty ? t("No title", "بدون عنوان") : event.title }
        return data.state.value != nil ? t("Nothing next", "برنامه‌ای نیست") : t("Calendar", "تقویم")
    }
    private func detail(_ event: UpcomingEvent?, _ now: Date) -> String {
        guard let event else { return data.state.value != nil ? t("Today and tomorrow", "امروز و فردا") : data.state.problem != nil ? t("Not connected", "وصل نیست") : t("Loading…", "در حال بارگذاری…") }
        return WidgetDates.row([WidgetDates.time(event.start, twelve: WidgetDates.usesTwelveHours(widget)), UpNextWidget.when(event, now)])
    }
}

private struct UpNextCard: View {
    let widget: PlacedWidget
    private let data = CalendarData.shared

    var body: some View {
        WidgetCard(title: UpNextWidget.title, symbol: UpNextWidget.symbol, width: 320) {
            switch data.state {
            case .idle, .loading: CardLoading()
            case .problem(let problem):
                ProblemView(problem: problem, symbol: "calendar.badge.exclamationmark") {
                    if problem == .calendarNotAsked {
                        Button(t("Connect Calendar", "اتصال تقویم")) { Task { await data.connect() } }.buttonStyle(.borderedProminent)
                        Text(t("macOS will ask you to allow it.", "مک از شما اجازه می‌گیرد.")).font(.caption).foregroundStyle(.secondary)
                    } else if problem == .calendarDenied { SystemSettingsButton(page: "Calendars") }
                }
            case .ready(let events):
                Ticking(every: 60) { now in
                    let next = CalendarData.next(in: events, at: now)
                    if let next { highlight(next, now) }
                    day(t("Today", "امروز"), now, events, now, except: next)
                    if widget.flag("tomorrow", true), let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now) {
                        day(t("Tomorrow", "فردا"), tomorrow, events, now, except: next)
                    }
                }
            }
        }
        .task { await data.watch() }
    }

    private func highlight(_ event: UpcomingEvent, _ now: Date) -> some View {
        HStack(spacing: 10) {
            Capsule().fill(UpNextWidget.color(event.color)).frame(width: 4, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title.isEmpty ? t("No title", "بدون عنوان") : event.title).font(.headline).lineLimit(2)
                Text(WidgetDates.row([hours(event), UpNextWidget.when(event, now)])).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if event.joinLink != nil { Button(t("Join", "پیوستن")) { data.join(event) }.buttonStyle(.borderedProminent) }
        }
        .contentShape(Rectangle()).onTapGesture { data.open(event) }
    }

    @ViewBuilder private func day(_ title: String, _ date: Date, _ events: [UpcomingEvent], _ now: Date, except next: UpcomingEvent?) -> some View {
        let list = CalendarData.events(events, on: date).filter { $0.id != next?.id && ($0.isAllDay ? widget.flag("allDay", true) : $0.end > now) }
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption.weight(.semibold))
                Spacer()
                Text(WidgetDates.text(date, "EEEEdMMMM", WidgetDates.calendar(widget))).font(.caption)
            }
            .foregroundStyle(.secondary)
            if list.isEmpty {
                Text(next != nil && Calendar.current.isDate(date, inSameDayAs: now) ? t("Nothing else", "برنامهٔ دیگری نیست") : t("Nothing planned", "برنامه‌ای نیست")).font(.callout).foregroundStyle(.secondary)
            } else {
                CardList(items: list, limit: 4, rowHeight: 34) { event in
                    Button { data.open(event) } label: {
                        HStack(spacing: 8) {
                            Circle().fill(UpNextWidget.color(event.color)).frame(width: 7, height: 7)
                            Text(event.title.isEmpty ? t("No title", "بدون عنوان") : event.title).font(.callout).lineLimit(1)
                            Spacer(minLength: 6)
                            Text(event.isAllDay ? t("All day", "تمام‌روز") : hours(event)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func hours(_ event: UpcomingEvent) -> String {
        let twelve = WidgetDates.usesTwelveHours(widget)
        return "\(WidgetDates.time(event.start, twelve: twelve)) – \(WidgetDates.time(event.end, twelve: twelve))"
    }
}

// MARK: - Countdown

extension Countdown {
    private static func calendar(_ zone: TimeZone) -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = zone; return c }
    /// A day is kept as noon in UTC, so it stays the same day in every time zone.
    static func stored(_ day: Date, in zone: TimeZone = .current) -> Date {
        var parts = calendar(zone).dateComponents([.era, .year, .month, .day], from: day)
        parts.hour = 12
        return calendar(.gmt).date(from: parts) ?? day
    }
    /// The same day at noon in this zone. Dates added before days were kept that way are moments, and stay as they are.
    func day(in zone: TimeZone = .current) -> Date {
        guard abs(date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 86_400)) == 43_200 else { return date }
        var parts = Self.calendar(.gmt).dateComponents([.era, .year, .month, .day], from: date)
        parts.hour = 12
        return Self.calendar(zone).date(from: parts) ?? date
    }
}

enum CountdownWidget: DockWidget {
    static let id = "countdown"
    static var title: String { t("Countdown", "روزشمار") }
    static let symbol = "calendar.badge.clock"
    static let group = DockWidgetGroup.time
    static var options: [WidgetOption] {
        [.choice("which", t("Date", "تاریخ"), [("", t("The soonest", "نزدیک‌ترین"))] + SharedStore.shared.countdowns.map { ($0.id.uuidString, $0.title) }),
         .choice("unit", t("Count in", "شمارش به"), [("days", t("Days", "روز")), ("weeks", t("Weeks and days", "هفته و روز")), ("months", t("Months and days", "ماه و روز"))]),
         WidgetDates.calendarOption()]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { CountdownFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { CountdownCard(widget: widget) }

    static func days(to date: Date, _ now: Date, _ calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    }
    /// "3 weeks, 2 days", "Today", "5 days ago"
    static func text(_ date: Date, _ now: Date, _ widget: PlacedWidget) -> String {
        let calendar = WidgetDates.calendar(widget), days = days(to: date, now, calendar)
        if days == 0 { return t("Today", "امروز") }
        let (from, to) = days > 0 ? (now, date) : (date, now)
        var pieces: [String] = []
        let start = calendar.startOfDay(for: from), end = calendar.startOfDay(for: to)
        switch widget.value("unit", "days") {
        case "weeks":
            let all = abs(days)
            if all >= 7 { pieces.append(t("\(number(all / 7)) wk", "\(number(all / 7)) هفته")) }
            if all % 7 > 0 { pieces.append(dayWord(all % 7)) }
        case "months":
            let p = calendar.dateComponents([.month, .day], from: start, to: end)
            if let m = p.month, m > 0 { pieces.append(t("\(number(m)) mo", "\(number(m)) ماه")) }
            if let d = p.day, d > 0 { pieces.append(dayWord(d)) }
        default: pieces.append(dayWord(abs(days)))
        }
        let length = pieces.joined(separator: t(", ", " و "))
        return days > 0 ? length : t("\(length) ago", "\(length) پیش")
    }
    static func dayWord(_ n: Int) -> String { t(n == 1 ? "1 day" : "\(number(n)) days", "\(number(n)) روز") }

    static func shown(_ widget: PlacedWidget, _ now: Date) -> Countdown? {
        let all = SharedStore.shared.countdowns, id = widget.value("which", "")
        if let own = all.first(where: { $0.id.uuidString == id }) { return own }
        let today = Calendar.current.startOfDay(for: now)
        return all.filter { $0.day() >= today }.min { $0.day() < $1.day() } ?? all.max { $0.day() < $1.day() }
    }
}

private struct CountdownFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        Ticking(every: 60) { now in
            let shown = CountdownWidget.shown(widget, now)
            if widget.size == .wide {
                WideFace(height: height, name: CountdownWidget.title, title: shown.map { CountdownWidget.text($0.day(), now, widget) } ?? t("No dates yet", "هنوز تاریخی نیست"),
                         detail: shown?.title ?? t("Click to add one", "برای افزودن کلیک کنید")) { FaceSymbol(height: height, name: shown?.symbol ?? CountdownWidget.symbol, tint: .accentColor) }
            } else {
                SmallFace(height: height, name: CountdownWidget.title, value: shown.map { "\($0.title), \(CountdownWidget.text($0.day(), now, widget))" } ?? "") {
                    if let shown {
                        let days = CountdownWidget.days(to: shown.day(), now, WidgetDates.calendar(widget))
                        FaceStat(height: height, figure: days == 0 ? t("Today", "امروز") : number(abs(days)), caption: shown.title, tint: days < 0 ? .secondary : .accentColor)
                    } else { FaceLabel(height: height, symbol: CountdownWidget.symbol, text: t("Add", "افزودن")) }
                }
            }
        }
    }
}

private struct CountdownCard: View {
    let widget: PlacedWidget
    @Bindable private var store = SharedStore.shared
    @State private var adding = false
    @State private var title = ""
    @State private var date = Date.now.addingTimeInterval(7 * 86_400)
    @State private var symbol = "calendar"
    private static let symbols = ["calendar", "gift", "birthday.cake", "airplane", "graduationcap", "heart", "briefcase", "star", "house", "sun.max", "book", "flag"]

    var body: some View {
        let calendar = WidgetDates.calendar(widget)
        WidgetCard(title: CountdownWidget.title, symbol: CountdownWidget.symbol) {
            if adding || store.countdowns.isEmpty { form(calendar) }
            if !store.countdowns.isEmpty {
                Ticking(every: 60) { now in
                    CardList(items: store.countdowns.sorted { $0.day() < $1.day() }, limit: 5, rowHeight: 42) { item in
                        HStack(spacing: 9) {
                            Image(systemName: item.symbol).foregroundStyle(.tint).frame(width: 22)
                            RowText(title: item.title, detail: WidgetDates.text(item.day(), "EEEdMMMMy", calendar))
                            Spacer(minLength: 4)
                            Text(CountdownWidget.text(item.day(), now, widget)).font(.callout.weight(.medium)).monospacedDigit().lineLimit(1)
                            IconButton(symbol: "minus.circle", label: t("Delete \(item.title)", "حذف \(item.title)")) { store.countdowns.removeAll { $0.id == item.id } }.foregroundStyle(.secondary)
                        }
                    }
                }
            }
        } accessory: {
            if !store.countdowns.isEmpty { IconButton(symbol: adding ? "xmark" : "plus", label: adding ? t("Cancel", "لغو") : t("Add a Date", "افزودن تاریخ")) { adding.toggle() } }
        }
    }

    private func form(_ calendar: Calendar) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Menu {
                    ForEach(Self.symbols, id: \.self) { name in Button { symbol = name } label: { Image(systemName: name) } }
                } label: { Image(systemName: symbol) }.fixedSize().accessibilityLabel(t("Symbol", "نماد"))
                TextField(t("Name", "نام"), text: $title, prompt: Text(t("What are you waiting for?", "منتظر چه هستید؟"))).textFieldStyle(.roundedBorder).fromLeadingEdge().onSubmit(add)
            }
            HStack {
                DatePicker(t("Date", "تاریخ"), selection: $date, displayedComponents: .date).labelsHidden()
                    .environment(\.calendar, calendar).environment(\.locale, WidgetDates.language.locale)
                Spacer()
                Button(t("Add", "افزودن"), action: add).buttonStyle(.borderedProminent).disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Text(WidgetDates.text(date, "EEEEdMMMMy", calendar)).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func add() {
        let name = title.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        store.countdowns.append(Countdown(title: name, date: Countdown.stored(date), symbol: symbol))
        title = ""; adding = false
    }
}

// MARK: - Progress

enum ProgressWidget: DockWidget {
    static let id = "progress"
    static var title: String { t("Progress", "گذر زمان") }
    static let symbol = "chart.bar.fill"
    static let group = DockWidgetGroup.time
    enum Period: String, CaseIterable, Identifiable { case day, week, month, year
        var id: Self { self }
        @MainActor var title: String {
            switch self { case .day: t("Day", "روز"); case .week: t("Week", "هفته"); case .month: t("Month", "ماه"); case .year: t("Year", "سال") }
        }
        var tint: Color { switch self { case .day: .orange; case .week: .green; case .month: .blue; case .year: .purple } }
    }
    static var options: [WidgetOption] {
        [.choice("period", t("Show", "نمایش"), Period.allCases.map { ($0.rawValue, $0.title) }, initial: "year"),
         .toggle("left", t("Show what is left instead", "به‌جایش باقی‌مانده را نشان بده"), false),
         .number("dayStart", t("The day starts at (hour)", "شروع روز (ساعت)"), 0...23, 0),
         .number("dayEnd", t("The day ends at (hour)", "پایان روز (ساعت)"), 1...24, 24),
         .choice("weekStart", t("The week starts on", "شروع هفته"), [("auto", t("Same as the Mac", "مثل مک")), ("7", t("Saturday", "شنبه")), ("1", t("Sunday", "یکشنبه")), ("2", t("Monday", "دوشنبه"))]),
         WidgetDates.calendarOption()]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { ProgressFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { ProgressCard(widget: widget) }

    /// The passed share, and the text for what is left.
    static func measure(_ period: Period, _ now: Date, _ widget: PlacedWidget) -> (share: Double, left: String) {
        var calendar = WidgetDates.calendar(widget)
        if let day = Int(widget.value("weekStart", "auto")), (1...7).contains(day) { calendar.firstWeekday = day }
        var span: DateInterval?
        switch period {
        case .day:
            let start = calendar.startOfDay(for: now), from = widget.number("dayStart", 0), to = widget.number("dayEnd", 24)
            span = to > from ? DateInterval(start: start.addingTimeInterval(from * 3600), end: start.addingTimeInterval(to * 3600)) : calendar.dateInterval(of: .day, for: now)
        case .week: span = calendar.dateInterval(of: .weekOfYear, for: now)
        case .month: span = calendar.dateInterval(of: .month, for: now)
        case .year: span = calendar.dateInterval(of: .year, for: now)
        }
        guard let span, span.duration > 0 else { return (0, "") }
        let share = min(1, max(0, now.timeIntervalSince(span.start) / span.duration)), seconds = max(0, span.end.timeIntervalSince(now))
        let left = period == .day ? SystemFormat.duration(now < span.start ? span.duration : (seconds / 60).rounded(.up) * 60) : CountdownWidget.dayWord(Int((seconds / 86_400).rounded(.up)))
        return (share, share >= 1 ? t("Over", "تمام شد") : t("\(left) left", "\(left) مانده"))
    }
    static func name(_ period: Period, _ now: Date, _ widget: PlacedWidget) -> String {
        let calendar = WidgetDates.calendar(widget)
        switch period {
        case .day: return WidgetDates.text(now, "EEEE", calendar)
        case .week: return t("This Week", "این هفته")
        case .month: return WidgetDates.text(now, "LLLL", calendar)
        case .year: return WidgetDates.text(now, "y", calendar)
        }
    }
}

private struct ProgressFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let period = ProgressWidget.Period(rawValue: widget.value("period", "year")) ?? .year
        Ticking(every: 60) { now in
            let (share, left) = ProgressWidget.measure(period, now, widget), shown = widget.flag("left", false) ? 1 - share : share
            if widget.size == .wide {
                WideFace(height: height, name: ProgressWidget.title, title: ProgressWidget.name(period, now, widget), detail: left) {
                    FaceRing(height: height, share: shown, tint: period.tint, diameter: 0.68) { RingText(height: height * 0.88, text: percent(shown)) }
                }
            } else {
                SmallFace(height: height, name: ProgressWidget.title, value: "\(period.title), \(percent(shown))") {
                    FaceRing(height: height, share: shown, tint: period.tint) { RingText(height: height, text: percent(shown)) }
                }
            }
        }
    }
}

private struct ProgressCard: View {
    let widget: PlacedWidget
    var body: some View {
        WidgetCard(title: ProgressWidget.title, symbol: ProgressWidget.symbol) {
            Ticking(every: 60) { now in
                VStack(spacing: 14) {
                    ForEach(ProgressWidget.Period.allCases) { period in
                        let (share, left) = ProgressWidget.measure(period, now, widget)
                        VStack(spacing: 5) {
                            HStack {
                                Text(ProgressWidget.name(period, now, widget)).font(.callout.weight(.medium))
                                Spacer()
                                Text(percent(widget.flag("left", false) ? 1 - share : share)).font(.callout).monospacedDigit()
                            }
                            CardBar(share: widget.flag("left", false) ? 1 - share : share, tint: period.tint)
                            Text(left).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}

// MARK: - Moon

enum MoonWidget: DockWidget {
    static let id = "moon"
    static var title: String { t("Moon", "قرص ماه") }
    static let symbol = "moonphase.waxing.crescent"
    static let group = DockWidgetGroup.time
    static var options: [WidgetOption] {
        [.choice("half", t("Seen from", "دید از"), [("auto", t("Where this Mac is", "جایی که این مک هست")), ("north", t("Northern Hemisphere", "نیم‌کرهٔ شمالی")), ("south", t("Southern Hemisphere", "نیم‌کرهٔ جنوبی"))]),
         .toggle("sun", t("Sunrise and sunset in the card", "طلوع و غروب خورشید در کارت"), true),
         WidgetDates.clockOption(), WidgetDates.calendarOption()]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { MoonFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { MoonCard(widget: widget) }

    static var place: SunPlace? { DataStore.shared.settings.sunPlace ?? SunPlace.forZone() }
    static func isSouthern(_ widget: PlacedWidget) -> Bool {
        switch widget.value("half", "auto") { case "north": false; case "south": true; default: (place?.latitude ?? 1) < 0 }
    }
}

/// The moon's lit part, drawn for any day and not only the eight named phases.
struct MoonDisc: View {
    let day: MoonDay, southern: Bool
    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2, c = CGPoint(x: size.width / 2, y: size.height / 2)
            context.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(.gray.opacity(0.35)))
            // Waxing is lit on the right in the north, and on the left in the south.
            let side: CGFloat = (day.cycle < 0.5) != southern ? 1 : -1, bulge = CGFloat(2 * day.lit - 1) * r
            var path = Path()
            for i in 0...60 {
                let y = -r + 2 * r * CGFloat(i) / 60, x = sqrt(max(0, r * r - y * y)) * side
                if i == 0 { path.move(to: CGPoint(x: c.x + x, y: c.y + y)) } else { path.addLine(to: CGPoint(x: c.x + x, y: c.y + y)) }
            }
            for i in stride(from: 60, through: 0, by: -1) {
                let y = -r + 2 * r * CGFloat(i) / 60
                path.addLine(to: CGPoint(x: c.x - sqrt(max(0, 1 - y * y / (r * r))) * bulge * side, y: c.y + y))
            }
            path.closeSubpath()
            context.fill(path, with: .color(Color(.sRGB, red: 0.96, green: 0.93, blue: 0.82)))
            // Keeps a bright moon visible on a light Dock.
            context.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r).insetBy(dx: r * 0.02, dy: r * 0.02)), with: .color(.primary.opacity(0.22)), lineWidth: r * 0.04)
        }
        .leftToRight().accessibilityHidden(true)
    }
}

private struct MoonFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        Ticking(every: 60) { now in
            let day = MoonMath.day(now), southern = MoonWidget.isSouthern(widget)
            if widget.size == .wide {
                WideFace(height: height, name: MoonWidget.title, title: day.phase.title, detail: t("\(percent(day.lit)) lit", "\(percent(day.lit)) روشن")) {
                    MoonDisc(day: day, southern: southern).frame(width: height * 0.62, height: height * 0.62)
                }
            } else {
                SmallFace(height: height, name: MoonWidget.title, value: "\(day.phase.title), \(percent(day.lit))") { MoonDisc(day: day, southern: southern).padding(height * 0.16) }
            }
        }
    }
}

private struct MoonCard: View {
    let widget: PlacedWidget
    var body: some View {
        let calendar = WidgetDates.calendar(widget), twelve = WidgetDates.usesTwelveHours(widget)
        WidgetCard(title: MoonWidget.title, symbol: MoonWidget.symbol) {
            Ticking(every: 60) { now in
                let day = MoonMath.day(now)
                HStack(spacing: 14) {
                    MoonDisc(day: day, southern: MoonWidget.isSouthern(widget)).frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(day.phase.title).font(.title3.weight(.semibold))
                        Text(t("\(percent(day.lit)) lit", "\(percent(day.lit)) روشن")).foregroundStyle(.secondary)
                    }
                }
                VStack(spacing: 6) {
                    CardLine(title: t("Age", "سن ماه"), value: CountdownWidget.dayWord(Int(day.age)))
                    CardLine(title: t("Next full moon", "ماه کامل بعدی"), value: WidgetDates.text(day.nextFull, "EEEdMMMM", calendar))
                    CardLine(title: t("Next new moon", "ماه نو بعدی"), value: WidgetDates.text(day.nextNew, "EEEdMMMM", calendar))
                }
                if widget.flag("sun", true) {
                    Divider()
                    if let place = MoonWidget.place {
                        let sun = SunMath.day(now, latitude: place.latitude, longitude: place.longitude, zone: place.timeZone)
                        VStack(spacing: 6) {
                            CardLine(title: t("Sun in", "خورشید در"), value: place.title)
                            switch sun.kind {
                            case .alwaysUp: Text(t("The sun doesn’t set today.", "خورشید امروز غروب نمی‌کند.")).font(.callout)
                            case .alwaysDown: Text(t("The sun doesn’t rise today.", "خورشید امروز طلوع نمی‌کند.")).font(.callout)
                            case .normal:
                                if let rise = sun.sunrise { CardLine(title: t("Sunrise", "طلوع"), value: WidgetDates.time(rise, twelve: twelve, zone: place.timeZone)) }
                                if let set = sun.sunset { CardLine(title: t("Sunset", "غروب"), value: WidgetDates.time(set, twelve: twelve, zone: place.timeZone)) }
                            }
                        }
                    } else {
                        Text(t("Choose a city in Makista’s settings to see sunrise and sunset.", "برای دیدن طلوع و غروب، شهری را در تنظیمات مکیستا انتخاب کنید.")).font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
