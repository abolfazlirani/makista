import MakistaKit
import SwiftUI

/// A level that turns a reading to a warning color.
struct MenuBarMeasure {
    enum Unit { case percent, degrees, gigabytes, milliseconds, signal, days, minutes, count }
    var warn: Double, alarm: Double, range: ClosedRange<Double>, step = 1.0, unit: Unit
    /// Low is what to worry about, as with a battery.
    var isLowBad = false
    /// Off until the user asks for it.
    var isQuiet = false

    func level(_ value: Double, warn: Double?, alarm: Double?) -> MenuBarLevel {
        let first = warn ?? self.warn, second = alarm ?? self.alarm
        if isLowBad { return value <= second ? .alarm : value <= first ? .warn : .normal }
        return value >= second ? .alarm : value >= first ? .warn : .normal
    }
    @MainActor func text(_ value: Double) -> String {
        let n = value.formatted(.number.precision(.fractionLength(0...1)).locale(WidgetDates.language.locale))
        return switch unit {
        case .percent: percent(value / 100)
        case .degrees: SystemFormat.temperature(value)
        case .gigabytes: t("\(n) GB", "\(n) گیگابایت")
        case .milliseconds: t("\(n) ms", "\(n) میلی‌ثانیه")
        case .signal: "\u{200E}\(n) dBm"
        case .days: t("\(n) days", "\(n) روز")
        case .minutes: t("\(n) min", "\(n) دقیقه")
        case .count: n
        }
    }
}

enum MenuBarLevel: Int, Comparable { case normal, warn, alarm
    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

enum MenuBarGroup: CaseIterable { case mac, connection, time, focus, developer, tools
    @MainActor var title: String {
        switch self {
        case .mac: t("Your Mac", "مک")
        case .connection: t("Connections", "اتصال‌ها")
        case .time: DockWidgetGroup.time.title
        case .focus: t("Tasks and Focus", "کارها و تمرکز")
        case .developer: DockWidgetGroup.developer.title
        case .tools: t("Tools and Media", "ابزارها و رسانه")
        }
    }
    var kinds: [MenuBarKind] {
        switch self {
        case .mac: [.overview, .cpu, .memory, .gpu, .disk, .battery, .sensors, .uptime, .deviceBatteries, .eject]
        case .connection: [.network, .wifi, .vpn, .ping]
        case .time: [.date, .calendar, .worldClocks, .countdown, .sunMoon]
        case .focus: [.timers, .stopwatch, .todos, .reminders, .notes]
        case .developer: [.aiUsage, .git, .devServers, .docker]
        case .tools: [.keepAwake, .appearance, .nowPlaying, .shelf, .colors]
        }
    }
}

/// Everything that can sit in the menu bar.
enum MenuBarKind: String, Codable, CaseIterable, Identifiable {
    case overview, cpu, memory, disk, network, battery, gpu, sensors, aiUsage, git, devServers, docker, ping, vpn, wifi, uptime
    case calendar, worldClocks, timers, keepAwake, nowPlaying, notes, todos, countdown, stopwatch, shelf, colors, appearance
    case deviceBatteries, reminders, eject, sunMoon, date
    var id: Self { self }

    @MainActor var title: String {
        switch self {
        case .overview: t("Overview", "نمای کلی")
        case .cpu: t("Processor", "پردازنده")
        case .memory: t("Memory", "حافظه")
        case .disk: t("Disk", "دیسک")
        case .gpu: t("Graphics", "گرافیک")
        case .sensors: t("Temperature", "دما")
        case .ping: t("Response Time", "زمان پاسخ")
        case .vpn: "VPN"
        case .wifi: t("Wi-Fi Signal", "سیگنال وای‌فای")
        case .uptime: t("Time Since Start", "مدت روشن بودن")
        case .calendar: t("Next Event", "رویداد بعدی")
        case .worldClocks: t("World Clocks", "ساعت شهرها")
        case .deviceBatteries: t("Accessory Batteries", "باتری لوازم جانبی")
        case .reminders: t("Reminders", "یادآورها")
        case .eject: t("Eject", "خارج کردن درایو")
        case .sunMoon: t("Sun and Moon", "خورشید و ماه")
        case .date: t("Date", "تاریخ")
        default: widget?.title ?? rawValue
        }
    }
    /// Fits over a figure.
    @MainActor var short: String {
        switch self {
        case .cpu: t("CPU", "پردازنده")
        case .memory: t("MEM", "حافظه")
        case .gpu: t("GPU", "گرافیک")
        case .disk: t("DISK", "دیسک")
        case .network: t("NET", "شبکه")
        case .battery: t("BATT", "باتری")
        case .sensors: t("TEMP", "دما")
        case .aiUsage: t("AI", "سقف AI")
        case .devServers: t("PORTS", "سرورها")
        case .docker: t("CONT", "کانتینر")
        case .ping: t("PING", "پاسخ")
        case .wifi: t("WI-FI", "وای‌فای")
        case .uptime: t("UP", "روشن از")
        case .calendar: t("NEXT", "بعدی")
        case .worldClocks: t("TIME", "ساعت")
        case .keepAwake: t("AWAKE", "بیدار")
        case .nowPlaying: t("MUSIC", "موسیقی")
        case .deviceBatteries: t("BATT", "لوازم")
        case .sunMoon: t("SUN", "خورشید")
        case .eject: t("EJECT", "درایوها")
        default: title.uppercased()
        }
    }
    @MainActor var symbol: String {
        switch self {
        case .overview: "chart.bar.xaxis"
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .disk: "internaldrive"
        case .gpu: "square.stack.3d.up"
        case .sensors: "thermometer.medium"
        case .ping: "dot.radiowaves.forward"
        case .vpn: "shield"
        case .wifi: "wifi"
        case .uptime: "power"
        case .worldClocks: "globe"
        case .deviceBatteries: "headphones"
        case .reminders: "list.bullet.circle"
        case .eject: "eject"
        case .sunMoon: "sunset"
        case .date: "calendar"
        case .calendar: "calendar.badge.clock"
        case .countdown: "flag"
        case .battery: "battery.100percent"
        default: widget?.symbol ?? "questionmark"
        }
    }

    /// The Dock widget whose card opens as the panel. The rest have cards of their own in MenuBarCards.swift.
    @MainActor var widget: (any DockWidget.Type)? {
        switch self {
        case .overview, .cpu, .gpu: ActivityWidget.self
        case .disk: StorageWidget.self
        case .network: NetworkWidget.self
        case .battery: BatteryWidget.self
        case .aiUsage: AIUsageWidget.self
        case .git: GitWidget.self
        case .devServers: DevServersWidget.self
        case .docker: ContainersWidget.self
        case .calendar: UpNextWidget.self
        case .worldClocks: ClockWidget.self
        case .timers: TimerWidget.self
        case .keepAwake: KeepAwakeWidget.self
        case .nowPlaying: NowPlayingWidget.self
        case .notes: NoteWidget.self
        case .todos: ToDoWidget.self
        case .countdown: CountdownWidget.self
        case .stopwatch: StopwatchWidget.self
        case .shelf: ShelfWidget.self
        case .colors: ColorPickerWidget.self
        case .appearance: AppearanceWidget.self
        default: nil
        }
    }
    /// The options of that card that also make sense here.
    private var borrowed: [String] {
        switch self {
        case .overview, .cpu, .gpu: ["cores", "heat"]
        case .disk: ["drives"]
        case .network: ["vpn"]
        case .battery: ["accessories"]
        case .aiUsage: ["tool", "window", "left", "quiet"]
        case .git: ["project"]
        case .devServers: ["network"]
        case .docker: ["filter", "stopped"]
        case .calendar: ["allDay", "tomorrow", "hours", "calendar"]
        case .worldClocks: ["hours", "calendar", "others"]
        case .timers: ["quick", "presets"]
        case .keepAwake: ["minutes", "display"]
        case .nowPlaying: ["lyrics", "sound"]
        case .notes: ["which", "size"]
        case .todos: ["showsDone", "new"]
        case .countdown: ["which", "unit", "calendar"]
        case .stopwatch: ["hundredths"]
        case .shelf: ["order"]
        case .colors: ["format", "copies"]
        default: []
        }
    }

    // MARK: Look

    /// The usual style, which also comes first in the list.
    var style: MenuBarStyle {
        switch self {
        case .overview: .bars
        case .cpu, .gpu: .graphFigure
        case .memory, .aiUsage: .ringFigure
        case .network, .calendar, .worldClocks, .date: .figure
        case .vpn, .wifi, .keepAwake, .notes, .shelf, .colors, .appearance, .eject, .stopwatch, .timers: self == .stopwatch || self == .timers ? .symbolFigure : .symbol
        default: .symbolFigure
        }
    }
    var styles: [MenuBarStyle] {
        let graph = [.cpu, .memory, .gpu, .disk, .network, .ping].contains(self)
        let ring = [.cpu, .memory, .gpu, .disk, .battery, .aiUsage, .timers, .keepAwake, .nowPlaying, .todos, .wifi, .deviceBatteries].contains(self)
        let bars = ring && self != .nowPlaying && self != .keepAwake || self == .overview
        return MenuBarStyle.allCases.filter { style in
            if self == .overview, style == .nameFigure { return false }
            return (!style.hasGraph || graph) && (!style.hasRing || ring) && (!style.hasBars || bars) && (style != .nameFigure || self != .date)
        }
    }

    var measure: MenuBarMeasure? {
        switch self {
        case .overview, .cpu, .gpu: .init(warn: 80, alarm: 95, range: 10...100, step: 5, unit: .percent)
        case .memory: .init(warn: 85, alarm: 95, range: 10...100, step: 5, unit: .percent)
        case .disk: .init(warn: 20, alarm: 5, range: 1...500, unit: .gigabytes, isLowBad: true)
        case .battery, .deviceBatteries: .init(warn: 20, alarm: 10, range: 1...80, unit: .percent, isLowBad: true)
        case .sensors: .init(warn: 85, alarm: 95, range: 30...110, unit: .degrees)
        case .aiUsage: .init(warn: 80, alarm: 95, range: 10...100, step: 5, unit: .percent)
        case .ping: .init(warn: 150, alarm: 400, range: 10...2000, step: 10, unit: .milliseconds)
        case .wifi: .init(warn: -70, alarm: -80, range: -95 ... -40, unit: .signal, isLowBad: true)
        case .uptime: .init(warn: 14, alarm: 30, range: 1...365, unit: .days, isQuiet: true)
        case .calendar: .init(warn: 10, alarm: 2, range: 0...120, unit: .minutes, isLowBad: true)
        case .countdown: .init(warn: 7, alarm: 1, range: 0...365, unit: .days, isLowBad: true, isQuiet: true)
        case .todos: .init(warn: 10, alarm: 20, range: 1...200, unit: .count, isQuiet: true)
        default: nil
        }
    }

    /// What "only when there is something" means for it. Nil when there always is.
    @MainActor var active: String? {
        switch self {
        case .battery: t("When it isn’t full", "وقتی پر نیست")
        case .aiUsage: t("When there is a figure", "وقتی عددی هست")
        case .git: t("When something has changed", "وقتی چیزی تغییر کرده")
        case .devServers, .docker: t("When one is running", "وقتی یکی در حال اجراست")
        case .vpn, .wifi: t("When connected", "وقتی وصل است")
        case .calendar: t("When an event is coming", "وقتی رویدادی در پیش است")
        case .timers, .stopwatch, .keepAwake: t("While it runs", "وقتی در حال کار است")
        case .nowPlaying: t("While something plays", "وقتی چیزی پخش می‌شود")
        case .notes, .shelf, .countdown: t("When it isn’t empty", "وقتی خالی نیست")
        case .todos: t("When a task is open", "وقتی کار بازی هست")
        case .deviceBatteries: t("When one reports", "وقتی یکی گزارش می‌دهد")
        case .reminders: t("When one is due", "وقتی یکی سررسید است")
        case .eject: t("When a drive is connected", "وقتی درایوی وصل است")
        case .network: t("When something is moving", "وقتی چیزی رد و بدل می‌شود")
        default: nil
        }
    }
    var usuallyShows: MenuBarShows { self == .eject ? .active : .always }

    // MARK: Clicks

    /// What a click can do at once, without a panel.
    @MainActor var act: String? {
        switch self {
        case .keepAwake: t("Keep awake, or let it sleep", "بیدار نگه داشتن یا رها کردن")
        case .appearance: t("Switch between Light and Dark", "جابه‌جایی میان روشن و تیره")
        case .stopwatch: t("Start and pause", "شروع و توقف")
        case .colors: t("Pick a color", "برداشتن رنگ")
        case .timers: t("Start, pause and dismiss", "شروع، توقف و بستن")
        case .nowPlaying: t("Play or pause", "پخش یا توقف")
        case .ping, .aiUsage, .docker: t("Read again now", "خواندن دوباره")
        default: nil
        }
    }
    var actsAtOnce: Bool { [.keepAwake, .appearance, .stopwatch, .colors].contains(self) }

    /// False when it can't, so the panel opens and says why.
    @MainActor func perform(_ part: MenuBarPart) -> Bool {
        switch self {
        case .ping: Task { await MenuBarPing.of(part).refresh() }; return true
        case .aiUsage: Task { await AIUsageData.shared.refresh() }; return true
        case .docker: Task { await ContainerData.shared.refresh() }; return true
        default:
            guard act != nil, let widget else { return false }
            return widget.click(part.placed)
        }
    }

    // MARK: Options

    @MainActor var options: [WidgetOption] {
        let decimals = WidgetOption.toggle("decimals", t("One decimal place", "یک رقم اعشار"), false)
        let figures: [(value: String, title: String)] = [("cpu", MenuBarKind.cpu.title), ("memory", MenuBarKind.memory.title), ("disk", MenuBarKind.disk.title), ("gpu", MenuBarKind.gpu.title), ("battery", MenuBarKind.battery.title), ("", t("Nothing", "هیچ"))]
        let own: [WidgetOption] = switch self {
        case .overview: [.choice("first", t("First", "اول"), figures), .choice("second", t("Second", "دوم"), figures, initial: "memory"), .choice("third", t("Third", "سوم"), figures, initial: "disk")]
        case .cpu:
            [SystemProcessor.shared.coreKinds.isEmpty ? nil : .choice("load", t("Load of", "بار"), [("total", t("All cores", "همهٔ هسته‌ها")), ("performance", t("Performance cores", "هسته‌های پرتوان")), ("efficiency", t("Efficiency cores", "هسته‌های کم‌مصرف"))]),
             .toggle("each", t("A bar for every core", "یک ستون برای هر هسته"), true), decimals].compactMap { $0 }
        case .memory: [.choice("metric", t("Shows", "نشان دهد"), [("share", t("Share in use", "درصد پرشده")), ("used", t("Memory in use", "حافظهٔ پرشده")), ("free", t("Memory left", "حافظهٔ باقی‌مانده")), ("pressure", t("Memory pressure", "فشار حافظه"))]), decimals]
        case .gpu: [decimals]
        case .disk:
            [.choice("metric", t("Shows", "نشان دهد"), [("free", t("Free space", "فضای خالی")), ("used", t("Share in use", "درصد پرشده")), ("speed", t("Reading and writing", "خواندن و نوشتن"))]),
             .choice("volume", t("Disk", "دیسک"), [("", t("Startup disk", "دیسک اصلی"))] + SystemVolumes.shared.volumes.filter { $0.total > 0 }.map { ($0.url.path(percentEncoded: false), $0.name) })]
        case .network:
            [.choice("metric", t("Shows", "نشان دهد"), [("both", t("Download and upload", "دریافت و ارسال")), ("down", t("Download", "دریافت")), ("up", t("Upload", "ارسال"))]),
             .choice("interface", t("Connection", "اتصال"), [("", t("All of them", "همه"))] + SystemNetworkActivity.shared.interfaces.keys.sorted().map { ($0, $0) })]
        case .battery: [.choice("metric", t("Shows", "نشان دهد"), [("percent", t("Charge", "شارژ")), ("time", t("Time left", "زمان باقی‌مانده")), ("both", t("Charge and time left", "شارژ و زمان باقی‌مانده")), ("watts", t("Power in or out", "توان ورودی یا خروجی"))])]
        case .sensors:
            [.choice("sensor", t("Shows", "نشان دهد"), SystemHeat.Part.allCases.map { ($0.rawValue, $0.title) } + MenuBarFans.shared.fans.map { ("fan\($0.id)", MenuBarFans.title($0.id)) }),
             .toggle("unit", t("Say whether it is °C or °F", "نمایش C یا F"), false)]
        case .git: [.choice("text", t("Shows", "نشان دهد"), [("both", t("Branch and changes", "شاخه و تغییرها")), ("branch", t("Branch", "شاخه")), ("changes", t("Number of changes", "تعداد تغییرها"))]), .number("length", t("Letters of the branch at most", "بیشترین حرف نام شاخه"), 4...40, 14)]
        case .devServers: [.choice("text", t("Shows", "نشان دهد"), [("count", t("How many", "تعداد")), ("port", t("The first one’s port", "پورت اولی"))])]
        case .ping: [.text("host", t("Address", "نشانی"), MenuBarPing.usualHost), .number("every", t("Ask every (seconds)", "پرسیدن هر (ثانیه)"), 2...600, 30)]
        case .vpn: [.choice("text", t("Text", "متن"), [("name", t("Its name", "نام آن")), ("state", t("On or off", "روشن یا خاموش"))])]
        case .wifi: [.choice("metric", t("Shows", "نشان دهد"), [("quality", t("Quality", "کیفیت")), ("signal", t("Strength in dBm", "قدرت به dBm")), ("rate", t("Speed of the link", "سرعت اتصال"))])]
        case .uptime:
            [.choice("count", t("Count", "شمارش"), [("start", t("Since the Mac started", "از روشن شدن مک")), ("awake", t("Only while awake", "فقط زمان بیداری"))]),
             .choice("format", t("Shows", "نشان دهد"), [("two", t("Days and hours", "روز و ساعت")), ("days", t("Days", "روز")), ("clock", t("Hours and minutes", "ساعت و دقیقه"))])]
        case .calendar:
            [.choice("text", t("Shows", "نشان دهد"), [("until", t("Name and time to go", "نام و زمان مانده")), ("time", t("Name and start", "نام و ساعت شروع")), ("name", t("Name", "نام")), ("left", t("Time to go", "زمان مانده"))]),
             .number("length", t("Letters of the name at most", "بیشترین حرف نام"), 4...60, 18), .number("within", t("Only events within (hours)", "فقط رویدادهای تا (ساعت) دیگر"), 1...48, 24)]
        case .worldClocks: [.number("count", t("Cities in the menu bar", "تعداد شهر در نوار منو"), 1...4, 1), .choice("names", t("City names", "نام شهرها"), [("short", t("Short", "کوتاه")), ("full", t("Whole", "کامل")), ("none", t("None", "بدون نام"))])]
        case .timers: [.toggle("label", t("The timer’s name", "نام تایمر"), false)]
        case .keepAwake: [.toggle("power", t("Stop when the Mac runs on battery", "پایان، وقتی مک با باتری کار می‌کند"), false)]
        case .nowPlaying: [.choice("text", t("Shows", "نشان دهد"), [("both", t("Song and artist", "آهنگ و خواننده")), ("title", t("Song", "آهنگ")), ("artist", t("Artist", "خواننده"))]), .number("length", t("Letters at most", "بیشترین حرف"), 6...80, 24)]
        case .notes: [.number("length", t("Letters at most", "بیشترین حرف"), 4...60, 18)]
        case .todos: [.choice("text", t("Shows", "نشان دهد"), [("count", t("How many are open", "تعداد کارهای باز")), ("first", t("The first task", "اولین کار"))]), .number("length", t("Letters at most", "بیشترین حرف"), 4...60, 18)]
        case .countdown: [.toggle("name", t("The date’s name", "نام آن تاریخ"), false), .number("length", t("Letters at most", "بیشترین حرف"), 4...40, 14)]
        case .stopwatch: [.choice("hold", t("Press and hold", "نگه داشتن"), [("reset", t("Starts from zero", "از صفر شروع می‌کند")), ("panel", t("Opens the panel", "پنجره را باز می‌کند"))])]
        case .shelf: [.choice("expiry", t("Take files off after", "برداشتن فایل‌ها پس از"), Self.expiries.map { (String($0), Self.expiryTitle($0)) })]
        case .appearance:
            [.choice("schedule", t("Switch by itself", "تغییر خودکار"), [("", t("No", "نه")), ("sun", t("At sunrise and sunset", "با طلوع و غروب")), ("hours", t("At hours I choose", "در ساعت‌هایی که انتخاب می‌کنم"))]),
             .number("lightAt", t("Light from (hour)", "روشن از (ساعت)"), 0...23, 7), .number("darkAt", t("Dark from (hour)", "تیره از (ساعت)"), 0...23, 19)]
        case .deviceBatteries: [.choice("which", t("Shows", "نشان دهد"), [("lowest", t("The lowest", "کم‌ترین")), ("all", t("All of them", "همه"))]), .toggle("mac", t("Count the Mac’s own battery too", "باتری خود مک هم حساب شود"), false)]
        case .reminders: [.toggle("overdue", t("Count overdue ones too", "دیرشده‌ها هم حساب شوند"), true)]
        case .eject: [.text("ignored", t("Leave out drives named", "درایوهایی که حساب نشوند"))]
        case .sunMoon: [.choice("text", t("Shows", "نشان دهد"), [("sun", t("Next sunrise or sunset", "طلوع یا غروب بعدی")), ("moon", t("The moon", "ماه")), ("light", t("Daylight left", "روشنایی باقی‌مانده"))]), WidgetDates.clockOption(), MoonWidget.options.first { $0.id == "half" }].compactMap { $0 }
        case .date:
            [.choice("format", t("Shows", "نشان دهد"), MenuBarDates.formats.map { ($0, MenuBarDates.example($0)) }), .toggle("week", t("Week number", "شمارهٔ هفته"), false), .toggle("time", t("Time too", "ساعت هم باشد"), false),
             WidgetDates.clockOption(), WidgetDates.calendarOption(), .choice("weekStart", t("The week starts on", "شروع هفته"), [("auto", t("Same as the Mac", "مثل مک")), ("7", t("Saturday", "شنبه")), ("1", t("Sunday", "یکشنبه")), ("2", t("Monday", "دوشنبه"))])]
        default: []
        }
        let ids = borrowed
        return own + (widget?.options.filter { option in ids.contains(option.id) && !own.contains { $0.id == option.id } } ?? [])
    }
    /// Days a file may stay on the shelf. Choices and no stepper, which would pass every smaller number on its way.
    static let expiries = [0, 1, 3, 7, 14, 30, 90]
    @MainActor static func expiryTitle(_ days: Int) -> String { days > 0 ? CountdownWidget.dayWord(days) : t("Never", "هیچ‌وقت") }
    /// Options that do nothing with the others as they are.
    @MainActor func isIdle(_ option: String, _ part: MenuBarPart) -> Bool {
        let style = part.style ?? self.style
        switch (self, option) {
        case (.cpu, "each"): return !style.hasBars
        case (.cpu, "decimals"), (.gpu, "decimals"): return !style.hasFigure
        case (.memory, "decimals"): return !style.hasFigure || ["used", "free", "pressure"].contains(part.value("metric", "share"))
        case (.disk, "volume"): return part.value("metric", "free") == "speed"
        case (.appearance, "lightAt"), (.appearance, "darkAt"): return part.value("schedule", "") != "hours"
        case (.git, "length"): return part.value("text", "both") == "changes"
        case (.calendar, "length"): return part.value("text", "until") == "left"
        case (.todos, "length"): return part.value("text", "count") != "first"
        case (.countdown, "length"): return !part.flag("name", false)
        case (.sunMoon, "half"): return part.value("text", "sun") != "moon"
        case (.date, "hours"): return !part.flag("time", false)
        default: return false
        }
    }

    /// Where the rest of its settings are, shared with the Dock and the Island.
    @MainActor var sources: String? {
        switch self {
        case .devServers, .vpn, .docker, .git, .aiUsage, .calendar, .nowPlaying, .network, .sensors: t("More of this is under Sources, shared with the Dock and the Island.", "بقیهٔ تنظیماتش در «منابع» است و با داک و جزیره مشترک است.")
        default: nil
        }
    }

    // MARK: Reading

    /// What has to run while this is on screen. Readers count their watchers, so one shown twice still reads once.
    @MainActor func readers(_ part: MenuBarPart) -> [any SystemReader] {
        let style = part.style ?? self.style
        switch self {
        case .overview: return ["first", "second", "third"].enumerated().compactMap { i, key in
            switch part.value(key, ["cpu", "memory", "disk"][i]) {
            case "cpu": SystemProcessor.shared
            case "memory": SystemMemory.shared
            case "disk": SystemStorage.shared
            case "gpu": SystemGraphics.shared
            case "battery": SystemBattery.shared
            default: nil
            }
        }
        case .cpu: return [SystemProcessor.shared]
        case .memory: return [SystemMemory.shared]
        case .gpu: return [SystemGraphics.shared]
        case .disk:
            let speed = part.value("metric", "free") == "speed"
            return (speed ? [] : [SystemStorage.shared, SystemVolumes.shared]) + (speed || style.hasGraph ? [SystemDiskActivity.shared] : [])
        case .network: return [SystemNetworkActivity.shared]
        case .battery: return [SystemBattery.shared]
        case .sensors: return [part.value("sensor", "processor").hasPrefix("fan") ? MenuBarFans.shared : SystemHeat.shared]
        case .devServers: return [SystemPorts.shared]
        case .vpn: return [SystemVPN.shared]
        case .wifi: return [MenuBarWiFi.shared]
        case .deviceBatteries: return [SystemAccessories.shared] + (part.flag("mac", false) ? [SystemBattery.shared] : [])
        case .eject: return [SystemVolumes.shared]
        case .keepAwake: return part.stopsOnBattery ? [SystemBattery.shared] : []
        default: return []
        }
    }
    /// The same for sources that run as long as a task does.
    @MainActor func watch(_ part: MenuBarPart) -> (@MainActor () async -> Void)? {
        switch self {
        case .aiUsage: { await AIUsageData.shared.watch() }
        case .git: { await GitData.shared.watch() }
        case .docker: { await ContainerData.shared.watch() }
        case .ping: { await MenuBarPing.of(part).watch(every: part.number("every", 30)) }
        case .calendar: { await CalendarData.shared.watch() }
        case .nowPlaying: { await NowPlayingData.shared.watch() }
        case .reminders: { await MenuBarReminders.shared.watch() }
        case .disk: Self.follow(part)
        default: nil
        }
    }
    /// macOS tells when a drive comes or goes, but not when it fills up.
    @MainActor private static func follow(_ part: MenuBarPart) -> (@MainActor () async -> Void)? {
        let path = part.value("volume", "")
        guard !path.isEmpty, part.value("metric", "free") != "speed" else { return nil }
        return {
            while !Task.isCancelled {
                await SystemVolumes.shared.refresh(measuring: path)
                let wait = SystemOptions.shared.pace(SystemOptions.shared.settings.storageRefresh)
                try? await Task.sleep(for: .seconds(wait), tolerance: .seconds(wait * 0.1))
            }
        }
    }
}
