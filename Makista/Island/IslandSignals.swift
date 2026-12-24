import AppKit
import CoreAudio
import AudioToolbox
import MakistaKit
import Observation

/// Listens for what the signs and live activities show. macOS sends the notices; only Caps Lock has to be looked at,
/// and only when Makista has no permission that would make macOS tell.
@MainActor final class IslandSignals {
    private let model: IslandModel
    private var settings = IslandSettings()
    private var isRunning = false
    private var started = Date.distantPast
    private var ends: [() -> Void] = []
    private var tasks: [Task<Void, Never>] = []
    private var dueTimer: Timer?
    private var hasRingHook = false
    private var lowShown = false
    private var knownOutputs: Set<String>?

    init(model: IslandModel) { self.model = model }

    func start(_ new: IslandSettings) {
        // Only these fields decide what is listened to; anything else must not restart the listeners.
        if isRunning, new.signs == settings.signs, new.lives == settings.lives, new.recorders == settings.recorders,
           Self.followsSameLine(new, settings), new.eventMinutes == settings.eventMinutes { settings = new; return }
        stop()
        settings = new
        isRunning = true
        started = .now
        for sign in new.signs where sign.isOn { listen(sign.kind) }
        for live in new.lives where live.isOn { listen(live.kind) }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        ends.forEach { $0() }; ends = []
        tasks.forEach { $0.cancel() }; tasks = []
        dueTimer?.invalidate(); dueTimer = nil
        knownOutputs = nil
        model.recorders = []
        #if !APPSTORE
        model.lyricLine = nil
        #endif
        model.clearNotices()
    }

    #if APPSTORE
    private static func followsSameLine(_ a: IslandSettings, _ b: IslandSettings) -> Bool { true }
    #else
    private static func followsSameLine(_ a: IslandSettings, _ b: IslandSettings) -> Bool { a.showsLyricLine == b.showsLyricLine }
    #endif

    private var toldEvent: String?
    /// What was already going on when the Island started isn't news.
    private var isSettling: Bool { Date.now.timeIntervalSince(started) < 1.5 }

    private func read(_ reader: any SystemReader) { reader.begin(); ends.append { reader.end() } }
    private func watch<T: Equatable>(_ read: @escaping @MainActor () -> T, _ changed: @escaping @MainActor (T, T) -> Void) {
        let watcher = IslandWatcher(read, changed)
        ends.append { watcher.stop() }
    }
    private func say(_ sign: IslandSign, _ symbol: String, _ tint: IslandTint = .plain, short: String = "", level: Double? = nil, _ sentence: String, app: IslandApp? = nil, speech: IslandSpeech? = nil) {
        guard isRunning, !isSettling else { return }
        model.show(IslandNotice(source: .sign(sign), symbol: symbol, tint: tint, short: short, level: level, sentence: sentence, app: app, seconds: time(settings.sign(sign).seconds, speech), speech: speech))
    }
    private func say(_ live: IslandLive, _ symbol: String, _ tint: IslandTint = .plain, short: String = "", _ sentence: String, speech: IslandSpeech? = nil) {
        guard isRunning, !isSettling else { return }
        model.show(IslandNotice(source: .live(live), symbol: symbol, tint: tint, short: short, sentence: sentence, app: live.app, seconds: time(settings.live(live).seconds, speech), speech: speech))
    }
    /// A sentence takes longer to read than a sign.
    private func time(_ seconds: Double, _ speech: IslandSpeech?) -> Double { speech != nil && settings.showsMakista ? max(seconds, 6) : seconds }

    // MARK: Signs

    private func listen(_ sign: IslandSign) {
        switch sign {
        case .volume:
            IslandVolumeListener.shared.start { [weak self] in self?.volumeChanged() }
            ends.append { IslandVolumeListener.shared.stop() }
        #if !APPSTORE
        case .brightness:
            IslandBrightnessListener.shared.start { [weak self] level in
                self?.say(.brightness, level < 0.35 ? "sun.min.fill" : "sun.max.fill", level: level, t("Brightness \(percent(level))", "روشنایی \(percent(level))"))
            }
            ends.append { IslandBrightnessListener.shared.stop() }
        #endif
        case .capsLock:
            let caps = SystemCapsLock.shared
            #if APPSTORE
            read(caps)
            #else
            if Permission.shared.granted, let key = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: { _ in MainActor.assumeIsolated { caps.refresh() } }) {
                caps.refresh()
                let own = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { caps.refresh(); return $0 }
                ends.append { NSEvent.removeMonitor(key); if let own { NSEvent.removeMonitor(own) } }
            } else { read(caps) }
            #endif
            watch({ caps.isOn }) { [weak self] _, on in
                self?.say(.capsLock, on ? "capslock.fill" : "capslock", on ? .green : .plain, short: on ? t("On", "روشن") : t("Off", "خاموش"),
                          on ? t("Caps Lock is on", "کپس لاک روشن است") : t("Caps Lock is off", "کپس لاک خاموش است"))
            }
        case .microphone:
            let microphone = SystemMicrophone.shared
            read(microphone)
            watch({ microphone.isInUse }) { [weak self] _, on in
                let app = microphone.apps.first
                self?.say(.microphone, on ? "mic.fill" : "mic.slash", on ? .orange : .plain, short: on ? app ?? t("On", "روشن") : t("Off", "خاموش"),
                          on ? app.map { t("\($0) is using the microphone", "\($0) از میکروفون استفاده می‌کند") } ?? t("The microphone is on", "میکروفون روشن است")
                             : t("The microphone is off", "میکروفون خاموش شد"))
            }
        case .camera:
            let camera = SystemCamera.shared
            read(camera)
            watch({ camera.isInUse }) { [weak self] _, on in
                self?.say(.camera, on ? "video.fill" : "video.slash", on ? .green : .plain, short: on ? t("On", "روشن") : t("Off", "خاموش"),
                          on ? t("The camera is on", "دوربین روشن است") : t("The camera is off", "دوربین خاموش شد"))
            }
        case .connection:
            let connection = SystemConnection.shared
            read(connection)
            // A short drop while Wi-Fi changes over isn't worth a message, so it waits a moment and looks again.
            var told: Bool?
            var waiting: Task<Void, Never>?
            watch({ connection.isOnline }) { [weak self] old, _ in
                if told == nil { told = old ?? connection.isOnline }
                waiting?.cancel()
                waiting = Task {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled, let online = connection.isOnline, online != told else { return }
                    told = online
                    let link = connection.link
                    self?.say(.connection, online ? link?.symbol ?? "network" : "wifi.slash", online ? .green : .red, short: online ? t("Online", "وصل شد") : t("Offline", "قطع شد"),
                              online ? link.map { t("Back online: \($0.title)", "اینترنت برگشت: \($0.title)") } ?? t("Back online", "اینترنت برگشت") : t("The internet connection dropped", "اینترنت قطع شد"),
                              speech: online ? IslandSpeech(words: t("We’re back online!", "اینترنت برگشت!")) : IslandSpeech(words: t("The internet is gone. I’ll tell you when it’s back.", "اینترنت رفت. هر وقت برگردد خبرت می‌کنم."), mood: .thinking))
                }
            }
            ends.append { waiting?.cancel() }
        case .recorder:
            // Includes background apps such as macOS's own recorder, which the launch notices leave out.
            let observation = NSWorkspace.shared.observe(\.runningApplications, options: [.initial]) { [weak self] _, _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.lookForRecorders() } }
            }
            ends.append { observation.invalidate() }
        case .focus:
            let model = model
            model.focusName = IslandFocus.current
            IslandFocus.changed = { [weak self] old, new in
                model.focusName = new
                let name = new ?? old ?? ""
                self?.say(.focus, new == nil ? "moon" : "moon.fill", new == nil ? .plain : .purple, short: name.isEmpty ? (new == nil ? t("Off", "خاموش") : t("On", "روشن")) : name,
                          new == nil ? (name.isEmpty ? t("Focus ended", "تمرکز تمام شد") : t("\(name) ended", "\(name) تمام شد"))
                                     : (name.isEmpty ? t("Focus is on", "تمرکز روشن است") : t("\(name) is on", "\(name) روشن است")))
            }
            ends.append { IslandFocus.changed = nil; model.focusName = nil }
        }
    }

    private func volumeChanged() {
        let muted = SystemVolume.isMuted
        guard let level = SystemVolume.level else { return }
        let symbol = muted || level == 0 ? "speaker.slash.fill" : level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        say(.volume, symbol, level: muted ? 0 : level, muted ? t("Sound is off", "صدا قطع است") : t("Volume \(percent(level))", "صدا \(percent(level))"))
    }

    private func lookForRecorders() {
        guard isRunning else { return }
        let names = NSWorkspace.shared.runningApplications.filter { app in app.bundleIdentifier.map(settings.recorders.contains) ?? false }
            .map { $0.localizedName ?? $0.bundleIdentifier ?? "" }
        let old = model.recorders
        guard names != old else { return }
        model.recorders = names
        if let new = names.first(where: { !old.contains($0) }) {
            say(.recorder, "record.circle", .red, short: t("Open", "باز شد"), t("\(new) is open and can record the screen", "\(new) باز است و می‌تواند صفحه را ضبط کند"))
        }
    }

    // MARK: Live activities

    private func listen(_ live: IslandLive) {
        switch live {
        case .timer:
            guard !hasRingHook else { return }
            hasRingHook = true
            SharedStore.shared.onRing.append { [weak self] timer in
                guard let self, self.settings.live(.timer).isOn else { return }
                let name = timer.label.isEmpty ? IslandDates.clock(timer.duration) : timer.label
                self.say(.timer, "bell.fill", .orange, short: t("Time’s up", "وقت تمام"), t("\(name): time’s up", "\(name): وقت تمام شد"),
                         speech: IslandSpeech(words: timer.label.isEmpty ? t("Ding! \(name) is up.", "دینگ! \(name) تمام شد.") : t("Ding! Time for “\(IslandSpeech.name(timer.label))”.", "دینگ! وقت «\(IslandSpeech.name(timer.label))» است.")))
            }
        case .event:
            tasks.append(Task { await CalendarData.shared.watch() })
            watch({ CalendarData.shared.state.value ?? [] }) { [weak self] _, _ in self?.scheduleEvents() }
            // The timer stands still while the Mac sleeps.
            let center = NSWorkspace.shared.notificationCenter
            let wake = center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.scheduleEvents() } }
            ends.append { center.removeObserver(wake) }
            scheduleEvents()
        case .download:
            // Without a chosen folder there is nothing to watch; choosing one starts it.
            var task: Task<Void, Never>?
            let begin: @MainActor (Bool) -> Void = { chosen in
                task?.cancel()
                task = chosen ? Task { await DownloadsData.shared.watch() } : nil
            }
            begin(DataStore.shared.settings.downloads.folder != nil)
            watch({ DataStore.shared.settings.downloads.folder != nil }) { _, chosen in begin(chosen) }
            ends.append { task?.cancel() }
            watch({ DownloadsData.shared.finished }) { [weak self] old, new in
                guard let item = new.first, !old.contains(where: { $0.id == item.id }) else { return }
                self?.say(.download, "checkmark.circle.fill", .green, short: t("Done", "تمام شد"), t("\(item.name) is ready", "\(item.name) آماده است"),
                          speech: IslandSpeech(words: t("“\(IslandSpeech.name(item.name))” has arrived!", "«\(IslandSpeech.name(item.name))» رسید!")))
            }
        case .media:
            tasks.append(Task { await NowPlayingData.shared.watch() })
            #if !APPSTORE
            if settings.showsLyricLine { followLyrics() }
            #endif
        case .device:
            let outputs = SystemOutputs.shared
            read(outputs)
            watch({ outputs.outputs }) { [weak self] _, new in
                guard let self else { return }
                let ids = Set(new.map(\.id)), known = self.knownOutputs
                self.knownOutputs = ids
                guard let known, let added = new.first(where: { !known.contains($0.id) }) else { return }
                self.say(.device, added.symbol, .blue, short: t("Connected", "وصل شد"), t("\(added.name) connected", "\(added.name) وصل شد"),
                         speech: IslandSpeech(words: t("Hello, \(IslandSpeech.name(added.name))! It’s connected.", "سلام به \(IslandSpeech.name(added.name))! وصل شد.")))
            }
        case .charging:
            let battery = SystemBattery.shared
            read(battery)
            watch({ battery.reading }) { [weak self] old, new in self?.batteryChanged(old, new) }
        }
    }

    private func batteryChanged(_ old: SystemBattery.Reading?, _ new: SystemBattery.Reading?) {
        guard let new else { return }
        let wasPlugged = old.map { $0.state != .onBattery }, plugged = new.state != .onBattery
        if plugged || new.charge * 100 > settings.lowBattery + 2 { lowShown = false }
        if let wasPlugged, wasPlugged != plugged {
            let left = SystemBattery.shared.statusText ?? ""
            say(.charging, plugged ? "bolt.fill" : "battery.75percent", plugged ? .green : .plain, short: percent(new.charge),
                plugged ? t("Plugged in, \(percent(new.charge)). \(left)", "به برق وصل شد، \(percent(new.charge)). \(left)") : t("On battery, \(percent(new.charge))", "روی باتری، \(percent(new.charge))"),
                speech: plugged ? IslandSpeech(words: t("Mmm, power! We’re at \(percent(new.charge)).", "به‌به، برق! الان \(percent(new.charge)) داریم.")) : nil)
        } else if !plugged, !lowShown, new.charge * 100 <= settings.lowBattery {
            lowShown = !isSettling
            say(.charging, "battery.25percent", .red, short: percent(new.charge), t("The battery is low: \(percent(new.charge))", "باتری کم است: \(percent(new.charge))"),
                speech: IslandSpeech(words: t("I’m getting sleepy… only \(percent(new.charge)) left. Shall we plug in?", "دارد خوابم می‌برد… فقط \(percent(new.charge)) مانده. به برق بزنیم؟"), mood: .thinking))
        }
    }

    /// Once for each event, when its time comes near.
    private func tellEvent() {
        guard settings.showsMakista, settings.live(.event).isOn,
              let event = IslandModel.soon(CalendarData.shared.state.value ?? [], at: .now, minutes: settings.eventMinutes), toldEvent != event.id else { return }
        let minutes = Int((event.start.timeIntervalSinceNow / 60).rounded(.up)), name = IslandSpeech.name(event.title)
        guard minutes > 0, isRunning, !isSettling else { return }
        toldEvent = event.id
        say(.event, "calendar", .orange, short: IslandDates.minutes(minutes), t("\(event.title) starts in \(IslandDates.minutes(minutes))", "\(event.title) تا \(IslandDates.minutes(minutes)) دیگر شروع می‌شود"),
            speech: IslandSpeech(words: t("“\(name)” starts in \(IslandDates.minutes(minutes)).", "«\(name)» تا \(IslandDates.minutes(minutes)) دیگر شروع می‌شود."), mood: .pointing))
    }

    private func scheduleEvents() {
        dueTimer?.invalidate()
        model.now = .now
        tellEvent()
        guard let next = IslandModel.nextChange(CalendarData.shared.state.value ?? [], after: .now, minutes: settings.eventMinutes) else { return }
        let timer = Timer(fire: next.addingTimeInterval(0.2), interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.scheduleEvents() } }
        RunLoop.main.add(timer, forMode: .common)
        dueTimer = timer
    }

    #if !APPSTORE
    /// Moves to the next line exactly when it is sung, and rests while the song is paused.
    private func followLyrics() {
        var waiting: Task<Void, Never>?
        func follow() {
            waiting?.cancel()
            model.lyricLine = nil
            guard let track = NowPlayingData.shared.state.value, track.state == .playing else { return }
            LyricsData.shared.load(title: track.title, artist: track.artist, album: track.album, duration: track.duration)
            guard let lyrics = LyricsData.shared.state.value, !lyrics.lines.isEmpty else { return }
            waiting = Task { [model] in
                while !Task.isCancelled {
                    let place = track.position(at: .now) + DataStore.shared.settings.lyrics.lead, index = lyrics.current(at: place)
                    let text = index.map { lyrics.lines[$0].text } ?? ""
                    model.lyricLine = text.isEmpty ? nil : text
                    guard let next = lyrics.lines.dropFirst((index ?? -1) + 1).first(where: { $0.time > place }) else { return }
                    try? await Task.sleep(for: .seconds(max(0.05, next.time - place)))
                }
            }
        }
        struct Key: Equatable { var track: PlayingTrack?; var lyrics: Lyrics?; var isOn: Bool; var turns: Int }
        watch({ Key(track: NowPlayingData.shared.state.value, lyrics: LyricsData.shared.state.value, isOn: DataStore.shared.settings.lyrics.isOn, turns: OnlineWatch.shared.turns) }) { _, _ in follow() }
        ends.append { waiting?.cancel() }
        follow()
    }
    #endif
}

// MARK: Volume and brightness

/// Told by Core Audio when the level, the mute switch or the output itself changes.
@MainActor final class IslandVolumeListener {
    static let shared = IslandVolumeListener()
    private var changed: (() -> Void)?
    private var device = AudioObjectID(0)
    private var last: (level: Double, muted: Bool)?
    private static let watched = [(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput), (kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)]

    func start(_ changed: @escaping () -> Void) {
        self.changed = changed
        var a = Self.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListener(AudioObjectID(kAudioObjectSystemObject), &a, islandVolumeChanged, nil)
        follow()
    }
    func stop() {
        changed = nil
        var a = Self.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectRemovePropertyListener(AudioObjectID(kAudioObjectSystemObject), &a, islandVolumeChanged, nil)
        leave()
        device = 0
    }
    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private func leave() {
        guard device != 0 else { return }
        for (selector, scope) in Self.watched { var a = Self.address(selector, scope); AudioObjectRemovePropertyListener(device, &a, islandVolumeChanged, nil) }
    }
    private func follow() {
        let now = AudioObjectID(SystemAudioObject.system.number(kAudioHardwarePropertyDefaultOutputDevice) ?? 0)
        guard now != device else { return }
        leave()
        device = now
        // Another output has another level. That is not a change the user made.
        last = SystemVolume.level.map { ($0, SystemVolume.isMuted) }
        guard now != 0 else { return }
        for (selector, scope) in Self.watched { var a = Self.address(selector, scope); AudioObjectAddPropertyListener(now, &a, islandVolumeChanged, nil) }
    }
    fileprivate func look() {
        guard changed != nil else { return }
        follow()
        guard let level = SystemVolume.level else { return }
        let muted = SystemVolume.isMuted
        if let last, abs(last.level - level) < 0.002, last.muted == muted { return }
        last = (level, muted)
        changed?()
    }
}
private func islandVolumeChanged(_: AudioObjectID, _: UInt32, _: UnsafePointer<AudioObjectPropertyAddress>, _: UnsafeMutableRawPointer?) -> OSStatus {
    DispatchQueue.main.async { IslandVolumeListener.shared.look() }
    return noErr
}

extension NSScreen {
    var islandID: CGDirectDisplayID? { (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value }
    /// Stays the same when the display is unplugged and comes back.
    var islandUUID: String? {
        guard let islandID, let uuid = CGDisplayCreateUUIDFromDisplayID(islandID)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }
}
