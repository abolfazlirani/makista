import MakistaKit
import SwiftUI

/// The apps inside the Island, in the order a new user sees them.
enum IslandApp: String, Codable, CaseIterable, Identifiable {
    case home, nowPlaying
    #if !APPSTORE
    case lyrics
    #endif
    case timer, battery, upNext, shelf, clipboard, notes
    #if !APPSTORE
    case terminal, usage
    #endif
    case color, awake, mirror, downloads, devices, stats
    var id: Self { self }

    @MainActor var title: String {
        switch self {
        case .home: t("Home", "خانه")
        case .nowPlaying: t("Now Playing", "در حال پخش")
        #if !APPSTORE
        case .lyrics: t("Lyrics", "متن ترانه")
        #endif
        case .timer: t("Timer", "تایمر")
        case .battery: t("Battery", "باتری")
        case .upNext: t("Up Next", "رویدادها")
        case .shelf: t("Shelf", "قفسه")
        case .clipboard: t("Clipboard", "کلیپ‌بورد")
        case .notes: t("Notes", "یادداشت‌ها")
        #if !APPSTORE
        case .terminal: t("Terminal", "ترمینال")
        #endif
        #if !APPSTORE
        case .usage: t("AI Usage", "مصرف هوش مصنوعی")
        #endif
        case .color: t("Color Picker", "رنگ‌بردار")
        case .awake: t("Keep Awake", "بیدار نگه داشتن")
        case .mirror: t("Mirror", "آینه")
        case .downloads: t("Downloads", "دانلودها")
        case .devices: t("Devices", "دستگاه‌ها")
        case .stats: t("Stats", "وضعیت مک")
        }
    }
    var symbol: String {
        switch self {
        case .home: "house"
        case .nowPlaying: "play.circle"
        #if !APPSTORE
        case .lyrics: "quote.bubble"
        #endif
        case .timer: "timer"
        case .battery: "battery.75percent"
        case .upNext: "calendar"
        case .shelf: "tray.full"
        case .clipboard: "doc.on.clipboard"
        case .notes: "note.text"
        #if !APPSTORE
        case .terminal: "terminal"
        #endif
        #if !APPSTORE
        case .usage: "gauge.with.dots.needle.50percent"
        #endif
        case .color: "eyedropper"
        case .awake: "cup.and.saucer"
        case .mirror: "person.crop.square"
        case .downloads: "arrow.down.circle"
        case .devices: "headphones"
        case .stats: "chart.bar"
        }
    }
}

/// Short messages beside the pill when something on the Mac changes.
enum IslandSign: String, Codable, CaseIterable, Identifiable {
    case volume
    #if !APPSTORE
    case brightness
    #endif
    case capsLock, microphone, camera, connection, recorder, focus
    var id: Self { self }

    @MainActor var title: String {
        switch self {
        case .volume: t("Volume", "صدا")
        #if !APPSTORE
        case .brightness: t("Brightness", "روشنایی")
        #endif
        case .capsLock: t("Caps Lock", "کپس لاک")
        case .microphone: t("Microphone", "میکروفون")
        case .camera: t("Camera", "دوربین")
        case .connection: t("Connection", "اتصال")
        case .recorder: t("Screen recorder", "ضبط صفحه")
        case .focus: t("Focus", "تمرکز")
        }
    }
    @MainActor var about: String {
        switch self {
        case .volume: t("When the sound level changes. The Mac’s own display stays as it is.", "وقتی بلندی صدا عوض می‌شود. نمایشگر خود مک سر جایش می‌ماند.")
        #if !APPSTORE
        case .brightness: t("When you change the built-in display’s brightness.", "وقتی روشنایی نمایشگر خود مک را عوض می‌کنید.")
        #endif
        case .capsLock: t("When Caps Lock goes on or off.", "وقتی کپس لاک روشن یا خاموش می‌شود.")
        case .microphone: t("When an app starts or stops listening.", "وقتی برنامه‌ای گوش دادن را شروع یا تمام می‌کند.")
        case .camera: t("When a camera goes on or off.", "وقتی دوربینی روشن یا خاموش می‌شود.")
        case .connection: t("When the internet drops and when it comes back.", "وقتی اینترنت قطع می‌شود و وقتی برمی‌گردد.")
        case .recorder: t("While one of the recorders you list is open. Being open doesn’t always mean it is recording.",
                          "تا وقتی یکی از برنامه‌های ضبطِ فهرست شما باز است. باز بودن همیشه به معنی ضبط کردن نیست.")
        case .focus: t("When a Focus that has Makista’s filter starts or ends.", "وقتی حالت تمرکزی که فیلتر مکیستا را دارد شروع یا تمام می‌شود.")
        }
    }
    var symbol: String {
        switch self {
        case .volume: "speaker.wave.2.fill"
        #if !APPSTORE
        case .brightness: "sun.max.fill"
        #endif
        case .capsLock: "capslock.fill"
        case .microphone: "mic.fill"
        case .camera: "video.fill"
        case .connection: "wifi"
        case .recorder: "record.circle"
        case .focus: "moon.fill"
        }
    }
}

/// What can stay beside the pill while it goes on.
enum IslandLive: String, Codable, CaseIterable, Identifiable {
    case timer, event, download, media, device, charging
    var id: Self { self }

    @MainActor var title: String {
        switch self {
        case .timer: t("Timers", "تایمرها")
        case .event: t("Next event", "رویداد بعدی")
        case .download: t("Downloads", "دانلودها")
        case .media: t("Playing media", "پخش رسانه")
        case .device: t("Devices connecting", "وصل شدن دستگاه‌ها")
        case .charging: t("Charging and low battery", "شارژ و کمبود باتری")
        }
    }
    @MainActor var about: String {
        switch self {
        case .timer: t("A ring that fills as time passes, and a message at the end.", "حلقه‌ای که با گذشت زمان پر می‌شود، و پیامی در پایان.")
        case .event: t("From a few minutes before an event starts.", "از چند دقیقه پیش از شروع رویداد.")
        case .download: t("Progress, then a message when the file is ready.", "پیشرفت دانلود، و پیامی وقتی فایل آماده شد.")
        case .media: t("Artwork while a connected player is playing.", "تصویر آهنگ تا وقتی پخش‌کنندهٔ وصل‌شده در حال پخش است.")
        case .device: t("A message when headphones or a speaker connect.", "پیامی وقتی هدفون یا بلندگو وصل می‌شود.")
        case .charging: t("When you plug in or unplug, and when the battery is low.", "وقتی شارژر را وصل یا جدا می‌کنید و وقتی باتری کم است.")
        }
    }
    var symbol: String {
        switch self {
        case .timer: "timer"
        case .event: "calendar"
        case .download: "arrow.down.circle"
        case .media: "music.note"
        case .device: "headphones"
        case .charging: "bolt.fill"
        }
    }
    var app: IslandApp {
        switch self {
        case .timer: .timer
        case .event: .upNext
        case .download: .downloads
        case .media: .nowPlaying
        case .device: .devices
        case .charging: .battery
        }
    }
}

enum IslandOpening: String, Codable, CaseIterable { case hover, click, both
    var byHover: Bool { self != .click }
    var byClick: Bool { self != .hover }
}
enum IslandLook: String, Codable, CaseIterable { case black, glass }
enum IslandIdle: String, Codable, CaseIterable { case pill, hidden }
enum IslandMotion: String, Codable, CaseIterable { case springy, calm, none }
enum IslandDisplays: String, Codable, CaseIterable { case all, main, notch, chosen }
enum IslandSignStyle: String, Codable, CaseIterable { case beside, sentence }
enum IslandColorFormat: String, Codable, CaseIterable { case hex, rgb, hsl
    func text(_ color: SharedColor) -> String {
        switch self { case .hex: color.hex; case .rgb: color.rgb; case .hsl: color.hsl }
    }
    var title: String { rawValue.uppercased() }
}
#if APPSTORE
enum IslandCalendar: String, Codable, CaseIterable { case automatic, gregorian }
#else
enum IslandCalendar: String, Codable, CaseIterable { case automatic, persian, gregorian }
#endif
enum IslandStat: String, Codable, CaseIterable, Identifiable { case processor, memory, graphics, network, disk
    #if !APPSTORE
    case heat
    #endif
    var id: Self { self }
}
enum IslandHomePart: String, Codable, CaseIterable, Identifiable { case media, week, event, battery; var id: Self { self } }
enum IslandImageFormat: String, Codable, CaseIterable, Identifiable { case png, jpeg, heic, tiff
    var id: Self { self }
    var title: String { rawValue.uppercased() }
}
#if APPSTORE
enum IslandResults: String, Codable, CaseIterable { case makista, folder }
#else
enum IslandResults: String, Codable, CaseIterable { case makista, beside, folder }
#endif

struct IslandSignChoice: Codable, Equatable, Identifiable {
    var kind: IslandSign
    var isOn = true
    var seconds = 2.0
    var id: IslandSign { kind }
}

struct IslandLiveChoice: Codable, Equatable, Identifiable {
    var kind: IslandLive
    var isOn = true
    /// How long its messages stay.
    var seconds = 4.0
    var id: IslandLive { kind }
}

// Only an unknown kind makes one of these unreadable.
extension IslandSignChoice {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(kind: try c.decode(IslandSign.self, forKey: .kind))
        isOn = c.read(.isOn, isOn); seconds = c.read(.seconds, seconds)
    }
}
extension IslandLiveChoice {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(kind: try c.decode(IslandLive.self, forKey: .kind))
        isOn = c.read(.isOn, isOn); seconds = c.read(.seconds, seconds)
    }
}

struct IslandSettings: Codable, Equatable {
    var enabled = false

    // The pill
    var opening = IslandOpening.both
    var hoverDelay = 0.2
    var closeDelay = 0.5
    var look = IslandLook.black
    var idle = IslandIdle.pill
    /// Without a notch. With one, the notch gives the width.
    var pillWidth = 150.0
    /// Zero follows the menu bar.
    var pillHeight = 0.0
    var offset = 0.0
    /// Space between the pill and the top edge. Without a notch only.
    var gap = 0.0
    var motion = IslandMotion.springy
    var displays = IslandDisplays.all
    var chosenDisplays: [String] = []
    var besideFullScreen = true
    var haptics = Haptics.light

    // Open
    var width = 580.0
    var height = 250.0
    var corner = 24.0
    var staysWhileTyping = true

    // Apps
    var order = IslandApp.allCases
    var hidden: [IslandApp] = []
    var first = IslandApp.home
    /// Otherwise it opens on the app that was used last.
    var returnsToFirst = true
    var opensWhatIsLive = true
    var opensForFiles = true
    /// By the raw value of the app.
    var shortcuts: [String: KeyCombo] = [:]
    var openShortcut: KeyCombo?
    var pinShortcut: KeyCombo?
    var shortcutsTakeCursor = false

    // Signs and live activities
    var signs = IslandSign.allCases.map { IslandSignChoice(kind: $0) }
    var signStyle = IslandSignStyle.beside
    var keepsDots = true
    /// Makista comes out to tell the news: timers, downloads, events, devices, power and the connection.
    var showsMakista = true
    #if !APPSTORE
    var recorders = ["com.apple.screencaptureui", "com.obsproject.obs-studio", "com.loom.desktop", "com.wulkano.kap"]
    #else
    var recorders = ["com.apple.screencaptureui"]
    #endif
    /// In order of importance.
    var lives = IslandLive.allCases.map { IslandLiveChoice(kind: $0) }
    var showsSecondLive = true
    var showsMediaTitle = false
    #if !APPSTORE
    var showsLyricLine = false
    #endif
    var showsWholeCharge = false
    var lowBattery = 20.0
    var eventMinutes = 10

    // Inside the apps
    var calendar = IslandCalendar.automatic
    var homeParts = IslandHomePart.allCases
    var timerPresets = [1, 3, 5, 10, 15, 25, 45, 60]
    var colorFormat = IslandColorFormat.hex
    var copiesPickedColor = true
    var mirrorFlips = true
    var mirrorCamera = ""
    var stats = IslandStat.allCases
    #if !APPSTORE
    var terminalFont = 12.0
    /// Empty uses the login shell of the account.
    var terminalShell = ""
    var terminalFolder = ""
    var terminalLines = 3000
    var terminalOptionIsMeta = false
    #endif
    var results = IslandResults.makista
    var resultsFolder: PickedFolder?
    var imageFormat = IslandImageFormat.png
    var imageQuality = 0.8
}

extension IslandSettings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        enabled = c.read(.enabled, enabled)
        opening = c.read(.opening, opening); hoverDelay = c.read(.hoverDelay, hoverDelay); closeDelay = c.read(.closeDelay, closeDelay)
        look = c.read(.look, look); idle = c.read(.idle, idle)
        pillWidth = c.read(.pillWidth, pillWidth); pillHeight = c.read(.pillHeight, pillHeight); offset = c.read(.offset, offset); gap = c.read(.gap, gap)
        motion = c.read(.motion, motion); displays = c.read(.displays, displays); chosenDisplays = c.readList(.chosenDisplays, chosenDisplays)
        besideFullScreen = c.read(.besideFullScreen, besideFullScreen); haptics = c.read(.haptics, haptics)
        width = c.read(.width, width); height = c.read(.height, height); corner = c.read(.corner, corner); staysWhileTyping = c.read(.staysWhileTyping, staysWhileTyping)
        order = c.readList(.order, order); hidden = c.readList(.hidden, hidden); first = c.read(.first, first)
        returnsToFirst = c.read(.returnsToFirst, returnsToFirst); opensWhatIsLive = c.read(.opensWhatIsLive, opensWhatIsLive); opensForFiles = c.read(.opensForFiles, opensForFiles)
        shortcuts = c.read(.shortcuts, [String: Lossy<KeyCombo>]()).compactMapValues(\.value); openShortcut = c.read(.openShortcut, openShortcut); pinShortcut = c.read(.pinShortcut, pinShortcut)
        shortcutsTakeCursor = c.read(.shortcutsTakeCursor, shortcutsTakeCursor)
        signs = c.readList(.signs, signs); signStyle = c.read(.signStyle, signStyle); keepsDots = c.read(.keepsDots, keepsDots); showsMakista = c.read(.showsMakista, showsMakista); recorders = c.readList(.recorders, recorders)
        lives = c.readList(.lives, lives); showsSecondLive = c.read(.showsSecondLive, showsSecondLive); showsMediaTitle = c.read(.showsMediaTitle, showsMediaTitle)
        #if !APPSTORE
        showsLyricLine = c.read(.showsLyricLine, showsLyricLine)
        #endif
        showsWholeCharge = c.read(.showsWholeCharge, showsWholeCharge)
        lowBattery = c.read(.lowBattery, lowBattery); eventMinutes = c.read(.eventMinutes, eventMinutes)
        calendar = c.read(.calendar, calendar); homeParts = c.readList(.homeParts, homeParts); timerPresets = c.readList(.timerPresets, timerPresets)
        colorFormat = c.read(.colorFormat, colorFormat); copiesPickedColor = c.read(.copiesPickedColor, copiesPickedColor)
        mirrorFlips = c.read(.mirrorFlips, mirrorFlips); mirrorCamera = c.read(.mirrorCamera, mirrorCamera); stats = c.readList(.stats, stats)
        #if !APPSTORE
        terminalFont = c.read(.terminalFont, terminalFont); terminalShell = c.read(.terminalShell, terminalShell); terminalFolder = c.read(.terminalFolder, terminalFolder)
        terminalLines = c.read(.terminalLines, terminalLines); terminalOptionIsMeta = c.read(.terminalOptionIsMeta, terminalOptionIsMeta)
        #endif
        results = c.read(.results, results); resultsFolder = c.read(.resultsFolder, resultsFolder)
        imageFormat = c.read(.imageFormat, imageFormat); imageQuality = c.read(.imageQuality, imageQuality)
        completeLists()
    }

    /// Adds what a newer version brought and drops doubles, so every list has each kind once.
    mutating func completeLists() {
        func once<T: Hashable>(_ list: [T]) -> [T] { var seen: Set<T> = []; return list.filter { seen.insert($0).inserted } }
        let known = Set(order)
        order = once(order) + IslandApp.allCases.filter { !known.contains($0) }
        hidden = once(hidden)
        var kinds: Set<IslandSign> = []
        signs = signs.filter { kinds.insert($0.kind).inserted }
        signs += IslandSign.allCases.filter { !kinds.contains($0) }.map { IslandSignChoice(kind: $0) }
        var liveKinds: Set<IslandLive> = []
        lives = lives.filter { liveKinds.insert($0.kind).inserted }
        lives += IslandLive.allCases.filter { !liveKinds.contains($0) }.map { IslandLiveChoice(kind: $0) }
    }

    /// The apps that are on, in order. Never empty.
    var apps: [IslandApp] { let on = order.filter { !hidden.contains($0) }; return on.isEmpty ? [.home] : on }
    var firstApp: IslandApp { apps.contains(first) ? first : apps[0] }
    func sign(_ kind: IslandSign) -> IslandSignChoice { signs.first { $0.kind == kind } ?? IslandSignChoice(kind: kind) }
    func live(_ kind: IslandLive) -> IslandLiveChoice { lives.first { $0.kind == kind } ?? IslandLiveChoice(kind: kind) }
}

/// Ready-made choices of apps and signs. Several can be put together.
enum IslandSet: String, CaseIterable, Identifiable {
    case everyDay
    #if !APPSTORE
    case code
    #endif
    case studio, study, bare
    var id: Self { self }

    @MainActor var title: String {
        switch self {
        case .everyDay: t("Round the Day", "از صبح تا شب")
        #if !APPSTORE
        case .code: t("Code Bench", "میز برنامه‌نویس")
        #endif
        case .studio: t("Sketch Room", "اتاق طراحی")
        case .study: t("Study Hours", "ساعت درس")
        case .bare: t("Bare Bones", "جمع‌وجور")
        }
    }
    @MainActor var about: String {
        switch self {
        case .everyDay: t("Music, plans, files and the battery.", "موسیقی، برنامهٔ روز، فایل‌ها و باتری.")
        #if !APPSTORE
        case .code: t("A shell, the Mac’s load and your tools’ limits.", "ترمینال، وضعیت مک و سقف مصرف ابزارها.")
        #endif
        case .studio: t("Colors, reference files and a mirror.", "رنگ‌ها، فایل‌های مرجع و آینه.")
        case .study: t("Classes, timers and notes, with the Mac kept awake.", "کلاس‌ها، تایمر و یادداشت، با مکی که خوابش نمی‌برد.")
        case .bare: t("Music, a timer and the battery. Nothing else.", "موسیقی، تایمر و باتری. همین.")
        }
    }
    var symbol: String {
        switch self {
        case .everyDay: "sun.horizon"
        #if !APPSTORE
        case .code: "chevron.left.forwardslash.chevron.right"
        #endif
        case .studio: "paintpalette"
        case .study: "graduationcap"
        case .bare: "leaf"
        }
    }
    /// The first one is what the Island opens on.
    var apps: [IslandApp] {
        switch self {
        #if APPSTORE
        case .everyDay: [.home, .nowPlaying, .upNext, .timer, .shelf, .downloads, .battery, .devices]
        #else
        case .everyDay: [.home, .nowPlaying, .lyrics, .upNext, .timer, .shelf, .downloads, .battery, .devices]
        case .code: [.terminal, .stats, .usage, .clipboard, .notes, .color, .shelf, .awake, .nowPlaying, .timer, .downloads, .home]
        #endif
        case .studio: [.color, .shelf, .mirror, .clipboard, .notes, .nowPlaying, .home]
        case .study: [.upNext, .timer, .notes, .awake, .nowPlaying, .battery, .home]
        case .bare: [.nowPlaying, .timer, .battery]
        }
    }
    var signs: Set<IslandSign> {
        #if !APPSTORE
        let always: Set<IslandSign> = [.volume, .brightness, .microphone, .camera, .focus]
        #else
        let always: Set<IslandSign> = [.volume, .microphone, .camera, .focus]
        #endif
        return switch self {
        case .everyDay: always.union([.connection, .capsLock])
        #if !APPSTORE
        case .code: always.union([.recorder])
        #endif
        default: always
        }
    }

    /// Turns on what the chosen sets have between them and turns the rest off. Nothing else changes.
    static func apply(_ sets: [IslandSet], to settings: inout IslandSettings) {
        guard let lead = sets.first else { return }
        var apps: [IslandApp] = []
        for app in sets.flatMap(\.apps) where !apps.contains(app) { apps.append(app) }
        let signs = sets.reduce(into: Set<IslandSign>()) { $0.formUnion($1.signs) }
        settings.order = apps + settings.order.filter { !apps.contains($0) }
        settings.hidden = settings.order.filter { !apps.contains($0) }
        settings.first = lead.apps[0]
        for i in settings.signs.indices { settings.signs[i].isOn = signs.contains(settings.signs[i].kind) }
    }
}

/// Dates written the way the user reads them.
@MainActor enum IslandDates {
    static var calendar: Calendar {
        let language = Store.shared.settings.language
        var calendar: Calendar
        switch IslandController.shared.settings.calendar {
        case .automatic: calendar = language.calendar
        #if !APPSTORE
        case .persian: calendar = Calendar(identifier: .persian)
        #endif
        case .gregorian: calendar = Calendar(identifier: .gregorian)
        }
        calendar.locale = language.locale
        calendar.timeZone = .current
        calendar.firstWeekday = Calendar.current.firstWeekday
        return calendar
    }
    private static func style(_ base: Date.FormatStyle) -> Date.FormatStyle {
        var style = base.locale(calendar.locale ?? .current)
        style.calendar = calendar
        return style
    }
    static func weekday(_ date: Date) -> String { date.formatted(style(Date.FormatStyle().weekday(.short))) }
    static func day(_ date: Date) -> String { date.formatted(style(Date.FormatStyle().day())) }
    static func long(_ date: Date) -> String {
        #if APPSTORE
        return date.formatted(style(Date.FormatStyle().weekday(.wide).month(.wide).day()))
        #else
        let weekday = date.formatted(style(Date.FormatStyle().weekday(.wide))), month = date.formatted(style(Date.FormatStyle().month(.wide)))
        // Foundation puts the month first for a Persian calendar in English, and the other way round nowhere.
        return pick("\(weekday), \(month) \(day(date))", "\(weekday) \(day(date)) \(month)")
        #endif
    }
    static func time(_ date: Date) -> String {
        date.formatted(style(Date.FormatStyle(date: .omitted, time: .shortened)))
    }
    /// "4:05" or "1:02:03".
    static func clock(_ seconds: Double) -> String {
        let s = Int(max(0, seconds.isFinite ? seconds : 0).rounded(.up))
        let pattern: Duration.TimeFormatStyle.Pattern = s >= 3600 ? .hourMinuteSecond : .minuteSecond
        return Duration.seconds(s).formatted(.time(pattern: pattern).locale(Store.shared.settings.language.locale))
    }
    static func minutes(_ minutes: Int) -> String { t("\(number(minutes)) min", "\(number(minutes)) دقیقه") }
}
