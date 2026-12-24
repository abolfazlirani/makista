import AppKit
import EventKit
import Observation

struct UpcomingEvent: Equatable, Sendable, Identifiable {
    /// A repeating event has one identifier, so the start is part of it.
    var id: String
    var itemID: String
    var title: String
    var start: Date
    var end: Date
    var isAllDay: Bool
    var calendar: String
    var calendarID: String
    /// "#RRGGBB"
    var color: String
    var location: String
    var joinLink: URL?
    func isRunning(at now: Date) -> Bool { start <= now && now < end }
}

struct CalendarChoice: Equatable, Identifiable, Sendable { var id: String; var title: String; var account: String; var color: String }

enum CallLink {
    /// Services whose links open a call. A host matches itself and what is under it, never a lookalike.
    private static let services: [(host: String, paths: [String])] = [
        ("zoom.us", ["/j/", "/s/", "/my/", "/w/", "/wc/"]), ("zoomgov.com", ["/j/", "/s/", "/my/"]), ("meet.google.com", ["/"]),
        ("teams.microsoft.com", ["/l/meetup-join", "/meet/"]), ("teams.live.com", ["/meet/"]), ("webex.com", ["/meet/", "/join/", "/wbxmjs/", "/webappng/", "/j.php"]),
        ("facetime.apple.com", ["/join"]), ("whereby.com", ["/"]), ("meet.jit.si", ["/"]), ("app.slack.com", ["/huddle/"]), ("discord.gg", ["/"]),
        ("discord.com", ["/invite/", "/channels/"]), ("meet.goto.com", ["/"]), ("gotomeeting.com", ["/join/"]), ("chime.aws", ["/"]),
        ("call.whatsapp.com", ["/"]), ("app.gather.town", ["/"]), ("around.co", ["/r/"]), ("riverside.fm", ["/studio/"]),
    ]

    static func isCall(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host()?.lowercased() else { return false }
        let path = url.path(percentEncoded: true).lowercased()
        return services.contains { service in
            (host == service.host || host.hasSuffix("." + service.host)) && path.count > 1 && service.paths.contains { path.hasPrefix($0) || $0 == "/j.php" && path.hasSuffix($0) }
        }
    }

    /// Looks at the event's own link first, then the place, then the notes.
    static func find(url: URL?, location: String?, notes: String?) -> URL? {
        if let url, isCall(url) { return url }
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in [url?.absoluteString, location, notes].compactMap({ $0 }) where !text.isEmpty {
            for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                if let link = match.url, let call = isCall(link) ? link : unwrapped(link) { return call }
            }
        }
        return nil
    }

    /// Mail systems wrap links in a checking service; the real one is in its query.
    private static func unwrapped(_ link: URL) -> URL? {
        guard let host = link.host()?.lowercased(), host.hasSuffix(".safelinks.protection.outlook.com") || host == "www.google.com" else { return nil }
        let items = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems
        guard let inner = items?.first(where: { $0.name == "url" || $0.name == "q" })?.value, let url = URL(string: inner), isCall(url) else { return nil }
        return url
    }
}

/// The next events of the Mac's calendars. macOS asks for access only when a button calls `connect()`.
@MainActor @Observable final class CalendarData {
    static let shared = CalendarData()

    private(set) var state = DataState<[UpcomingEvent]>.idle
    private(set) var calendars: [CalendarChoice] = []

    @ObservationIgnored private var store: EKEventStore?
    @ObservationIgnored private let holder = WatchHolder()
    @ObservationIgnored private let refresher = Refresher()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private init() {
        DataStore.shared.observe { old, new in if old.calendars != new.calendars { CalendarData.shared.changed() } }
    }

    static var isAllowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    private static var problem: DataProblem? {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: nil
        case .notDetermined: .calendarNotAsked
        default: .calendarDenied
        }
    }

    /// Only from a button that says so.
    func connect() async {
        // Without this line in Info.plist macOS refuses without asking.
        guard Bundle.main.object(forInfoDictionaryKey: "NSCalendarsFullAccessUsageDescription") != nil else { state = .problem(.calendarUnavailable); return }
        if EKEventStore.authorizationStatus(for: .event) != .fullAccess {
            let asking = EKEventStore()
            _ = try? await asking.requestFullAccessToEvents()
            store = nil
        }
        await refresh()
    }

    func watch() async {
        await holder.hold(start: {
            for name in [Notification.Name.EKEventStoreChanged, .NSCalendarDayChanged, .NSSystemTimeZoneDidChange] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated { CalendarData.shared.changed() }
                })
            }
            changed()
        }, stop: {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
        })
    }

    private func changed() { if holder.isHeld { Task { await refresh() } } }

    func refresh() async { await refresher.now { await self.read() } }

    private func read() async {
        if let problem = Self.problem { state = .problem(problem); calendars = []; return }
        let store = store ?? EKEventStore()
        self.store = store
        state.beginLoading()
        let choice = DataStore.shared.settings.calendars
        let result = try? await offMain { () -> ([UpcomingEvent], [CalendarChoice]) in
            let calendars = store.calendars(for: .event)
            let (today, end) = Self.range(ahead: choice.lookAheadDays, from: .now)
            let shown = calendars.filter { !choice.hidden.contains($0.calendarIdentifier) }
            let list = calendars.map { CalendarChoice(id: $0.calendarIdentifier, title: $0.title, account: $0.source?.title ?? "", color: Self.hex($0.color)) }
            guard !shown.isEmpty else { return ([], list) }
            let events = store.events(matching: store.predicateForEvents(withStart: today, end: end, calendars: shown))
            return (events.filter { event in
                event.status != .canceled && (choice.showsAllDay || !event.isAllDay)
                    && !(choice.hidesDeclined && event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } == true)
            }.map(Self.plain).sorted { ($0.start, $0.end) < ($1.start, $1.end) }, list)
        }
        calendars = result?.1 ?? []
        state = .ready(result?.0 ?? [])
    }

    /// Today and as many days after it as chosen, at least tomorrow.
    nonisolated static func range(ahead days: Int, from now: Date, calendar: Calendar = .current) -> (start: Date, end: Date) {
        let today = calendar.startOfDay(for: now), days = min(max(days, 1), 60) + 1
        return (today, calendar.date(byAdding: .day, value: days, to: today) ?? today.addingTimeInterval(Double(days) * 86_400))
    }

    nonisolated private static func hex(_ color: NSColor?) -> String {
        guard let c = color?.usingColorSpace(.sRGB) else { return "#8E8E93" }
        func byte(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
    }

    nonisolated private static func plain(_ e: EKEvent) -> UpcomingEvent {
        UpcomingEvent(id: "\(e.calendarItemIdentifier)-\(e.startDate.timeIntervalSince1970)", itemID: e.calendarItemIdentifier, title: e.title ?? "", start: e.startDate, end: e.endDate,
                      isAllDay: e.isAllDay, calendar: e.calendar?.title ?? "", calendarID: e.calendar?.calendarIdentifier ?? "", color: hex(e.calendar?.color),
                      location: e.location ?? "", joinLink: CallLink.find(url: e.url, location: e.location, notes: e.notes))
    }

    // MARK: Picking events out of the list

    /// The timed event that is running or comes next.
    nonisolated static func next(in events: [UpcomingEvent], at now: Date) -> UpcomingEvent? {
        let timed = events.filter { !$0.isAllDay && $0.end > now }
        // Something about to start matters more than something that has been running for a while.
        if let soon = timed.first(where: { $0.start > now && $0.start.timeIntervalSince(now) <= 600 }) { return soon }
        return timed.first
    }

    nonisolated static func events(_ events: [UpcomingEvent], on day: Date, calendar: Calendar = .current) -> [UpcomingEvent] {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        return events.filter { $0.start < end && ($0.end > start || $0.start >= start) }
    }

    func open(_ event: UpcomingEvent) {
        #if !APPSTORE
        // Apple doesn't document this address, so the App Store edition only opens Calendar.
        let id = event.itemID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
        if let url = URL(string: "ical://ekevent/\(id)?method=show&options=more"), NSWorkspace.shared.open(url) { return }
        #endif
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") { NSWorkspace.shared.open(app) }
    }

    func join(_ event: UpcomingEvent) { if let link = event.joinLink { NSWorkspace.shared.open(link) } }
}
