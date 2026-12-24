import CoreServices
import Foundation
import Network
import Observation

/// What a data source has to show. Views draw `problem` as an honest empty state.
enum DataState<Value: Equatable>: Equatable {
    case idle, loading, ready(Value), problem(DataProblem)
    var value: Value? { if case .ready(let v) = self { v } else { nil } }
    var problem: DataProblem? { if case .problem(let p) = self { p } else { nil } }
    /// Keeps what is on screen while newer data loads.
    mutating func beginLoading() { if value == nil { self = .loading } }
}

/// Why there is nothing to show, and what the user can do about it.
enum DataProblem: Error, Equatable, Hashable {
    case off, offline, timedOut, noAnswer, badAnswer, notFound
    case notConnected(String), notRunning(String), notAllowed(String), nothingPlaying
    case calendarNotAsked, calendarDenied, calendarUnavailable
    #if !APPSTORE
    case toolMissing(String), developerToolsMissing, notSignedIn, notARepository, socketMissing
    #endif
    case nothingChosen, folderMissing
    case badAddress, unexpectedStatus(Int), tryLater(Date)
    case tooLong, notJSON, notEncoded
    case failed(String)
}

extension DataProblem {
    @MainActor var title: String {
        switch self {
        case .off: t("Turned off", "خاموش است")
        case .offline: t("No internet connection", "اینترنت وصل نیست")
        case .timedOut: t("No answer in time", "به‌موقع پاسخی نرسید")
        case .noAnswer: t("No answer", "پاسخی نرسید")
        case .badAnswer: t("The answer couldn’t be read", "پاسخ خوانده نشد")
        case .notFound: t("Nothing found", "چیزی پیدا نشد")
        case .notConnected(let name): t("\(name) isn’t connected", "\(name) وصل نشده است")
        case .notRunning(let name): t("\(name) isn’t open", "\(name) باز نیست")
        case .notAllowed(let name): t("Makista isn’t allowed to use \(name)", "مکیستا اجازهٔ کار با \(name) را ندارد")
        case .nothingPlaying: t("Nothing is playing", "چیزی پخش نمی‌شود")
        case .calendarNotAsked: t("Your calendar isn’t connected", "تقویم وصل نشده است")
        case .calendarDenied: t("Makista isn’t allowed to read your calendar", "مکیستا اجازهٔ خواندن تقویم را ندارد")
        #if APPSTORE
        case .calendarUnavailable: t("The calendar isn’t available", "تقویم در دسترس نیست")
        #else
        case .calendarUnavailable: t("This copy of Makista can’t ask for the calendar", "این نسخهٔ مکیستا نمی‌تواند اجازهٔ تقویم بگیرد")
        #endif
        #if !APPSTORE
        case .toolMissing(let name): t("\(name) wasn’t found", "\(name) پیدا نشد")
        case .developerToolsMissing: t("Apple’s developer tools aren’t installed", "ابزارهای برنامه‌نویسی اپل نصب نیست")
        case .notSignedIn: t("GitHub’s tool isn’t signed in", "ابزار گیت‌هاب وارد حساب نشده است")
        #endif
        case .nothingChosen: t("Nothing chosen yet", "هنوز چیزی انتخاب نشده است")
        case .folderMissing: t("The folder is gone", "پوشه دیگر نیست")
        #if !APPSTORE
        case .notARepository: t("This folder isn’t a Git project", "این پوشه پروژهٔ گیت نیست")
        case .socketMissing: t("No container engine is running", "هیچ موتور کانتینری روشن نیست")
        #endif
        case .badAddress: t("The address isn’t valid", "نشانی درست نیست")
        case .unexpectedStatus(let code): t("Answered with code \(code)", "با کد \(number(code)) پاسخ داد")
        case .tryLater: t("Too many requests", "درخواست‌ها زیاد بوده است")
        case .tooLong: t("The text is too long", "متن بیش از حد بلند است")
        case .notJSON: t("This isn’t valid JSON", "این متن JSON درستی نیست")
        case .notEncoded: t("This text can’t be decoded", "این متن کدگشایی نمی‌شود")
        case .failed: t("Something went wrong", "مشکلی پیش آمد")
        }
    }

    @MainActor var advice: String {
        switch self {
        case .off: t("Turn it on in Makista’s settings.", "آن را در تنظیمات مکیستا روشن کنید.")
        case .offline: t("It refreshes once the Mac is online again.", "وقتی مک دوباره آنلاین شود تازه می‌شود.")
        case .timedOut, .noAnswer, .badAnswer: t("Try again in a moment.", "کمی بعد دوباره امتحان کنید.")
        case .notFound: t("Try something else.", "مورد دیگری را امتحان کنید.")
        case .notConnected(let name): t("Open \(name) and click Connect, then allow Makista to control it.", "\(name) را باز کنید، روی «اتصال» بزنید و اجازه دهید مکیستا \(name) را کنترل کند.")
        case .notRunning(let name): t("Open \(name), then try again.", "\(name) را باز کنید و دوباره امتحان کنید.")
        case .notAllowed(let name): t("In System Settings, open Privacy & Security, then Automation, and turn on \(name) under Makista.",
                                      "در تنظیمات سیستم، به Privacy & Security و سپس Automation بروید و \(name) را زیر Makista روشن کنید.")
        case .nothingPlaying: t("Play something and it shows up here.", "چیزی پخش کنید تا این‌جا دیده شود.")
        case .calendarNotAsked: t("Click Connect Calendar, then allow Makista.", "روی «اتصال تقویم» بزنید و به مکیستا اجازه دهید.")
        case .calendarDenied: t("In System Settings, open Privacy & Security, then Calendars, and give Makista full access.",
                                "در تنظیمات سیستم، به Privacy & Security و سپس Calendars بروید و به Makista دسترسی کامل بدهید.")
        #if APPSTORE
        case .calendarUnavailable: t("Restart the Mac, then try again.", "مک را دوباره راه‌اندازی کنید و باز امتحان کنید.")
        #else
        case .calendarUnavailable: t("Install the newest version of Makista.", "تازه‌ترین نسخهٔ مکیستا را نصب کنید.")
        #endif
        #if !APPSTORE
        case .toolMissing(let name): t("Install \(name), or choose where it is in Makista’s settings.", "\(name) را نصب کنید یا جای آن را در تنظیمات مکیستا مشخص کنید.")
        case .developerToolsMissing: t("Install Xcode, or run xcode-select --install in Terminal.", "Xcode را نصب کنید یا در ترمینال دستور xcode-select --install را اجرا کنید.")
        case .notSignedIn: t("Run gh auth login in Terminal.", "در ترمینال دستور gh auth login را اجرا کنید.")
        #endif
        case .nothingChosen: t("Add one in Makista’s settings.", "در تنظیمات مکیستا یکی اضافه کنید.")
        case .folderMissing: t("Choose it again in Makista’s settings.", "در تنظیمات مکیستا دوباره انتخابش کنید.")
        #if !APPSTORE
        case .notARepository: t("Choose a folder that contains a Git project.", "پوشه‌ای را انتخاب کنید که پروژهٔ گیت داشته باشد.")
        case .socketMissing: t("Start Docker, OrbStack or Colima, or set the socket in Makista’s settings.",
                               "Docker، OrbStack یا Colima را اجرا کنید یا مسیر سوکت را در تنظیمات مکیستا بنویسید.")
        #endif
        case .badAddress: t("It should start with http:// or https://.", "باید با ‎http://‎ یا ‎https://‎ شروع شود.")
        case .unexpectedStatus: t("Check the address, or change the expected code.", "نشانی را بررسی کنید یا کد مورد انتظار را تغییر دهید.")
        case .tryLater(let date):
            t("It tries again after \(clock(date)).", "بعد از ساعت \(clock(date)) دوباره امتحان می‌شود.")
        case .tooLong: t("Use a shorter text.", "متن کوتاه‌تری وارد کنید.")
        case .notJSON: t("Look for a missing quote, comma or bracket.", "دنبال گیومه، ویرگول یا کروشهٔ جاافتاده بگردید.")
        case .notEncoded: t("Check that you copied all of it.", "مطمئن شوید همهٔ متن را کپی کرده‌اید.")
        case .failed(let reason): reason
        }
    }

    @MainActor private func clock(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(Store.shared.settings.language.locale))
    }

    static func from(_ error: Error) -> DataProblem {
        if let problem = error as? DataProblem { return problem }
        guard let error = error as? URLError else { return .failed(error.localizedDescription) }
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: return .offline
        case .timedOut: return .timedOut
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed: return .noAnswer
        case .badURL, .unsupportedURL: return .badAddress
        default: return .failed(error.localizedDescription)
        }
    }
}

/// Tells when the Mac has a connection again. Follows macOS's notices and sends nothing.
@MainActor @Observable final class OnlineWatch {
    static let shared = OnlineWatch()
    /// True until macOS says otherwise.
    private(set) var isOnline = true
    /// Goes up at every notice of a working connection, so a view can try again.
    private(set) var turns = 0
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var observers: [() -> Void] = []

    private init() {
        monitor.pathUpdateHandler = { path in MainActor.assumeIsolated { OnlineWatch.shared.take(path.status == .satisfied) } }
        monitor.start(queue: .main)
    }
    func observe(_ again: @escaping () -> Void) { observers.append(again) }

    /// Not only when it was offline before: after sleep the first notice may already be a good one.
    func take(_ online: Bool) {
        if online != isOnline { isOnline = online }
        guard online else { return }
        turns += 1
        observers.forEach { $0() }
    }
}

/// Runs a source's work only while a view holds it, and once for all the views that do.
/// In a view: `.task { await EndpointData.shared.watch() }`.
@MainActor final class Refresher {
    private(set) var watchers = 0
    private var last: Date?
    private var running: Task<Void, Never>?
    private var again = false

    func watch(every seconds: @escaping () -> TimeInterval, _ work: @escaping () async -> Void) async {
        watchers += 1
        defer { watchers -= 1 }
        while !Task.isCancelled {
            let wait = last.map { $0.timeIntervalSinceNow + seconds() } ?? 0
            if wait <= 0 { await now(work) } else { try? await Task.sleep(for: .seconds(min(wait, 3600)), tolerance: .seconds(min(wait, 3600) * 0.1)) }
        }
    }

    /// A call made while work is under way runs it once more, so a change is never missed.
    func now(_ work: @escaping () async -> Void) async {
        if let running { again = true; await running.value; return }
        let task = Task {
            repeat { again = false; await work() } while again
            last = .now
            running = nil
        }
        running = task
        await task.value
    }

    func nowIfWatched(_ work: @escaping () async -> Void) {
        last = nil
        if watchers > 0 { Task { await now(work) } }
    }
}

/// Starts something for the first view that needs it and stops it after the last one leaves.
@MainActor final class WatchHolder {
    private(set) var count = 0
    var isHeld: Bool { count > 0 }

    func hold(start: () -> Void, stop: () -> Void) async {
        count += 1
        if count == 1 { start() }
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(86_400)) }
        count -= 1
        if count == 0 { stop() }
    }
}

/// Tells when something in a folder changes. macOS sends the notices; nothing is polled.
@MainActor final class FolderWatcher {
    private final class Box { let action: @MainActor () -> Void; init(_ a: @escaping @MainActor () -> Void) { action = a } }
    private var stream: FSEventStreamRef?

    init?(_ folders: [URL], latency: TimeInterval = 0.5, _ action: @escaping @MainActor () -> Void) {
        let paths = folders.map { $0.path(percentEncoded: false) } as CFArray
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passRetained(Box(action)).toOpaque(), retain: nil,
                                           release: { if let p = $0 { Unmanaged<Box>.fromOpaque(p).release() } }, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            let box = Unmanaged<Box>.fromOpaque(info).takeUnretainedValue()
            MainActor.assumeIsolated { box.action() }
        }
        guard !folders.isEmpty, let made = FSEventStreamCreate(nil, callback, &context, paths, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                                                               latency, FSEventStreamCreateFlags(kFSEventStreamCreateFlagNoDefer)) else { return nil }
        FSEventStreamSetDispatchQueue(made, .main)
        guard FSEventStreamStart(made) else { FSEventStreamInvalidate(made); FSEventStreamRelease(made); return nil }
        stream = made
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream)
        self.stream = nil
    }
}

/// Work that waits on files or sockets, kept off the main thread.
func offMain<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { done in
        DispatchQueue.global(qos: .utility).async { done.resume(with: Result { try work() }) }
    }
}
