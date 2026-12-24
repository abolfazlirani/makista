import AppKit
import MakistaKit
import Observation
import SwiftUI

enum IslandTint: Equatable { case plain, green, orange, red, blue, yellow, purple
    var color: Color {
        switch self {
        case .plain: .primary
        case .green: .green
        case .orange: .orange
        case .red: .red
        case .blue: .blue
        case .yellow: .yellow
        case .purple: .purple
        }
    }
}

/// Makista's own words for a piece of news.
struct IslandSpeech: Equatable {
    var words: String
    var mood = GuideMood.happy
    /// A name inside a sentence, short enough to leave room for the rest.
    static func name(_ text: String) -> String { text.count > 34 ? text.prefix(20) + "…" + text.suffix(12) : text }
}

/// A message that shows beside the pill for a moment.
struct IslandNotice: Equatable {
    enum Source: Hashable { case sign(IslandSign), live(IslandLive) }
    var source: Source
    var symbol: String
    var tint = IslandTint.plain
    /// Fits beside the pill.
    var short = ""
    /// 0...1, drawn as a bar.
    var level: Double?
    /// The whole message, for the line under the pill and for VoiceOver.
    var sentence: String
    var app: IslandApp?
    var seconds = 2.0
    var speech: IslandSpeech?
}

/// Something that goes on for a while.
enum IslandOngoing: Equatable {
    case timer(RunningTimer), event(UpcomingEvent), download(DownloadItem), media(PlayingTrack), charging(Double)
    var kind: IslandLive {
        switch self {
        case .timer: .timer
        case .event: .event
        case .download: .download
        case .media: .media
        case .charging: .charging
        }
    }
}

struct IslandDot: Equatable, Identifiable { var sign: IslandSign; var tint: IslandTint; var id: IslandSign { sign } }

/// What the closed pill shows. The controller sizes the panel from it, so it is worked out in one place.
struct IslandFace: Equatable {
    var notice: IslandNotice?
    var main: IslandOngoing?
    var second: IslandOngoing?
    var dots: [IslandDot] = []
    var showsMediaTitle = false
    /// A line under the pill.
    var line: String?
    /// Makista comes down under the pill to say it.
    var speech: IslandSpeech?

    var isQuiet: Bool { notice == nil && main == nil && dots.isEmpty }
    var app: IslandApp? { notice?.app ?? main?.kind.app }
}

/// What the Island is doing at the moment. None of it is saved.
@MainActor @Observable final class IslandModel {
    var openOn: CGDirectDisplayID?
    var app = IslandApp.home
    var pinned = false
    private(set) var notice: IslandNotice?
    /// Moves on when something that depends on the time changes, such as an event coming near.
    var now = Date.now
    /// Panels and menus that keep the Island open while they are up.
    var holds = 0
    var focusName: String?
    var recorders: [String] = []
    #if !APPSTORE
    /// The line being sung, when it is shown under the pill.
    var lyricLine: String?
    #endif
    /// Set by a shortcut that should put the cursor in the app's field.
    var wantsCursor = false
    /// Shows any app, also one that is turned off, after its shortcut or a drop.
    var guest: IslandApp?

    @ObservationIgnored private var waiting: [IslandNotice] = []
    @ObservationIgnored private var ending: Task<Void, Never>?

    /// The same source replaces its own message, so turning the volume moves one bar. Others take turns.
    func show(_ new: IslandNotice) {
        if notice == nil || notice?.source == new.source { start(new) }
        else if let i = waiting.firstIndex(where: { $0.source == new.source }) { waiting[i] = new }
        else { waiting.append(new); if waiting.count > 4 { waiting.removeFirst() } }
    }
    private func start(_ new: IslandNotice) {
        notice = new
        ending?.cancel()
        // With others waiting, nobody has to wait long.
        ending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0.5, new.seconds)))
            guard !Task.isCancelled, let self else { return }
            if self.waiting.isEmpty { self.notice = nil } else { self.start(self.waiting.removeFirst()) }
        }
    }
    func clearNotices() { ending?.cancel(); waiting = []; notice = nil }
    func dismiss(_ source: IslandNotice.Source) {
        waiting.removeAll { $0.source == source }
        if notice?.source == source { ending?.cancel(); if waiting.isEmpty { notice = nil } else { start(waiting.removeFirst()) } }
    }

    // MARK: Working out the face

    func ongoing(_ settings: IslandSettings) -> [IslandOngoing] {
        settings.lives.filter(\.isOn).compactMap { choice in
            switch choice.kind {
            case .timer:
                // The one that ends first; paused ones wait behind.
                let timers = SharedStore.shared.timers.filter { !$0.hasRung }
                let next = timers.filter { !$0.isPaused }.min { $0.remaining(at: now) < $1.remaining(at: now) } ?? timers.first
                return next.map { .timer($0) }
            case .event:
                guard let event = Self.soon(CalendarData.shared.state.value ?? [], at: now, minutes: settings.eventMinutes) else { return nil }
                return .event(event)
            case .download: return DownloadsData.shared.inProgress.first.map { .download($0) }
            case .media:
                guard let track = NowPlayingData.shared.state.value, track.state == .playing else { return nil }
                return .media(track)
            case .device: return nil
            case .charging:
                guard settings.showsWholeCharge, let battery = SystemBattery.shared.reading, battery.state == .charging else { return nil }
                return .charging(battery.charge)
            }
        }
    }

    /// From some minutes before the start to five minutes after it.
    nonisolated static func soon(_ events: [UpcomingEvent], at now: Date, minutes: Int) -> UpcomingEvent? {
        events.filter { !$0.isAllDay }.first { now >= $0.start.addingTimeInterval(-Double(minutes) * 60) && now < min($0.end, $0.start.addingTimeInterval(300)) }
    }
    /// When `soon` gives another answer than now.
    nonisolated static func nextChange(_ events: [UpcomingEvent], after now: Date, minutes: Int) -> Date? {
        events.filter { !$0.isAllDay }.flatMap { [$0.start.addingTimeInterval(-Double(minutes) * 60), min($0.end, $0.start.addingTimeInterval(300))] }.filter { $0 > now }.min()
    }

    func dots(_ settings: IslandSettings) -> [IslandDot] {
        guard settings.keepsDots else { return [] }
        var dots: [IslandDot] = []
        if settings.sign(.recorder).isOn, !recorders.isEmpty { dots.append(IslandDot(sign: .recorder, tint: .red)) }
        if settings.sign(.microphone).isOn, SystemMicrophone.shared.isInUse { dots.append(IslandDot(sign: .microphone, tint: .orange)) }
        if settings.sign(.camera).isOn, SystemCamera.shared.isInUse { dots.append(IslandDot(sign: .camera, tint: .green)) }
        return dots
    }

    func face(_ settings: IslandSettings) -> IslandFace {
        let all = ongoing(settings)
        var face = IslandFace(notice: notice, main: all.first, second: settings.showsSecondLive ? all.dropFirst().first : nil, dots: dots(settings), showsMediaTitle: settings.showsMediaTitle)
        if settings.showsMakista, let speech = notice?.speech { face.speech = speech }
        else if let notice { if settings.signStyle == .sentence { face.line = notice.sentence } }
        #if !APPSTORE
        if notice == nil, settings.showsLyricLine, case .media? = face.main { face.line = lyricLine }
        #endif
        return face
    }

    /// Where a click on the pill leads.
    func landing(_ settings: IslandSettings) -> IslandApp {
        if settings.opensWhatIsLive, let live = face(settings).app, settings.apps.contains(live) { return live }
        return settings.returnsToFirst || !settings.apps.contains(app) ? settings.firstApp : app
    }
}

/// Calls back when what `read` returns changes. It reads only `@Observable` things, so nothing is polled.
@MainActor final class IslandWatcher<Value: Equatable> {
    private let read: @MainActor () -> Value
    private let changed: @MainActor (_ old: Value, _ new: Value) -> Void
    private var last: Value?
    private var isActive = true

    init(_ read: @escaping @MainActor () -> Value, _ changed: @escaping @MainActor (_ old: Value, _ new: Value) -> Void) {
        self.read = read
        self.changed = changed
        last = track()
    }
    private func track() -> Value {
        withObservationTracking(read) { [weak self] in Task { @MainActor in self?.look() } }
    }
    private func look() {
        guard isActive else { return }
        let new = track()
        guard let old = last, old != new else { return }
        last = new
        changed(old, new)
    }
    func stop() { isActive = false }
}

// MARK: Sizes

/// How big the closed pill is, from what it shows.
struct IslandSize: Equatable {
    /// Room on each side of the notch, or of the middle.
    var side: CGFloat = 0
    var width: CGFloat = 0
    var height: CGFloat = 0
    var line: CGFloat = 0
    var total: CGSize { CGSize(width: width, height: height + line) }

    static let font = NSFont.systemFont(ofSize: 12, weight: .medium)
    static func text(_ text: String, _ font: NSFont = font) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: font]).width) }

    @MainActor static func of(_ face: IslandFace, notch: CGFloat?, settings: IslandSettings, height: CGFloat) -> IslandSize {
        var size = IslandSize(height: height)
        var lead: CGFloat = 0, trail: CGFloat = 0
        if let notice = face.notice {
            lead = 18
            trail = notice.level != nil ? 96 : min(150, text(notice.short))
        } else if let main = face.main {
            lead = 20
            trail = switch main {
            case .timer(let timer): text(timer.duration >= 3600 ? IslandDates.clock(35_999) : IslandDates.clock(599 * 6))
            case .event: text(IslandDates.minutes(88))
            case .download(let item): item.progress == nil ? 18 : text(percent(1))
            case .media(let track): face.showsMediaTitle ? min(120, text(track.title)) : 18
            case .charging: text(percent(1))
            }
            if face.second != nil { trail += 22 }
        }
        if !face.dots.isEmpty { lead += CGFloat(face.dots.count) * 10 + (lead > 0 ? 4 : 0) }
        size.side = lead == 0 && trail == 0 ? 0 : max(lead, trail) + 18
        if let notch { size.width = notch + size.side * 2 } else { size.width = max(settings.pillWidth, size.side * 2 + 12) }
        if let speech = face.speech {
            size.line = 70
            // As wide as its words need in two lines, beside the figure.
            size.width = max(size.width, min(400, max(250, text(speech.words) / 1.7 + 118)))
        } else if let line = face.line, !line.isEmpty {
            size.line = 22
            size.width = max(size.width, min(420, text(line) + 36))
        }
        return size
    }
}
