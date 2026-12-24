import AppKit
import MakistaKit
import SwiftUI

struct IslandHome: View {
    private var parts: Set<IslandHomePart> { Set(IslandController.shared.settings.homeParts) }
    var body: some View {
        let parts = parts
        if parts.isEmpty {
            IslandEmpty(symbol: "house", title: t("Nothing to show here", "این‌جا چیزی برای نمایش نیست"),
                        advice: t("Choose what Home shows in the Island’s settings.", "در تنظیمات جزیره انتخاب کنید خانه چه چیزهایی نشان بدهد."))
        } else {
            HStack(spacing: 10) {
                if parts.contains(.media) || parts.contains(.battery) {
                    VStack(spacing: 10) {
                        if parts.contains(.media) { IslandMiniPlayer().frame(maxWidth: .infinity, maxHeight: .infinity).islandCard() }
                        if parts.contains(.battery) { IslandMiniBattery().frame(maxWidth: .infinity, maxHeight: parts.contains(.media) ? nil : .infinity).islandCard() }
                    }
                }
                if parts.contains(.week) || parts.contains(.event) {
                    VStack(spacing: 10) {
                        if parts.contains(.week) { IslandWeek().frame(maxWidth: .infinity, maxHeight: parts.contains(.event) ? nil : .infinity).islandCard() }
                        if parts.contains(.event) { IslandNextEvent().frame(maxWidth: .infinity, maxHeight: .infinity).islandCard() }
                    }
                }
            }
        }
    }
}

struct IslandWeek: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            let calendar = IslandDates.calendar, today = calendar.startOfDay(for: context.date)
            let start = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
            VStack(alignment: .leading, spacing: 8) {
                Text(IslandDates.long(today)).font(.system(size: 13, weight: .semibold))
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { i in
                        let day = calendar.date(byAdding: .day, value: i, to: start) ?? start, isToday = calendar.isDate(day, inSameDayAs: today)
                        VStack(spacing: 4) {
                            Text(shortName(day, calendar)).font(.system(size: 10)).foregroundStyle(.secondary)
                            Text(IslandDates.day(day)).font(.system(size: 12, weight: isToday ? .bold : .regular)).monospacedDigit()
                                .foregroundStyle(isToday ? .white : .primary).frame(width: 24, height: 24).background(isToday ? Color.accentColor : .clear, in: .circle)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore).accessibilityLabel(IslandDates.long(day)).accessibilityAddTraits(isToday ? .isSelected : [])
                    }
                }
            }
        }
    }
    private func shortName(_ day: Date, _ calendar: Calendar) -> String {
        let names = calendar.veryShortStandaloneWeekdaySymbols, i = calendar.component(.weekday, from: day) - 1
        return names.indices.contains(i) ? names[i] : ""
    }
}

struct IslandNextEvent: View {
    private var data: CalendarData { .shared }
    var body: some View {
        Group {
            if let events = data.state.value {
                TimelineView(.everyMinute) { context in
                    if let event = CalendarData.next(in: events, at: context.date) { IslandEventRow(event: event, now: context.date) }
                    else { note(t("Nothing planned", "برنامه‌ای نیست"), t("No events today or in the days ahead.", "نه امروز رویدادی هست و نه در روزهای پیش رو.")) }
                }
            } else if let problem = data.state.problem {
                VStack(alignment: .leading, spacing: 6) {
                    note(problem.title, problem.advice)
                    if problem == .calendarNotAsked { Button(t("Connect Calendar…", "اتصال تقویم…")) { Task { await data.connect() } }.buttonStyle(IslandTextStyle()) }
                }
            } else { Color.clear }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task { await data.watch() }
    }
    private func note(_ title: String, _ advice: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 12, weight: .semibold))
            Text(islandLine(advice)).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(3).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct IslandMiniBattery: View {
    private var battery: SystemBattery { .shared }
    var body: some View {
        HStack(spacing: 8) {
            if let reading = battery.reading {
                Image(systemName: reading.state == .charging ? "battery.100percent.bolt" : IslandBattery.symbol(reading.charge)).foregroundStyle(IslandBattery.tint(reading))
                Text(percent(reading.charge)).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                Text(battery.statusText ?? "").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            } else { Text(battery.isMissing ? t("This Mac has no battery", "این مک باتری ندارد") : " ").font(.system(size: 12)).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }
        .watching(battery)
    }
}

struct IslandMiniPlayer: View {
    private var data: NowPlayingData { .shared }
    var body: some View {
        Group {
            if let track = data.state.value { IslandMiniTrack(track: track) } else { IslandPlayerProblem(isSmall: true) }
        }
        .task { await data.watch() }
    }
}

struct IslandMiniTrack: View {
    let track: PlayingTrack
    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                IslandArtwork(size: 56, corner: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                    Text(track.artist).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
            IslandTransport(track: track, size: 15)
        }
    }
}

/// Previous, play and next. Players keep these left to right in every language.
struct IslandTransport: View {
    let track: PlayingTrack
    var size: CGFloat = 20
    var body: some View {
        HStack(spacing: size) {
            Button { NowPlayingData.shared.previous() } label: { Image(systemName: "backward.fill").font(.system(size: size * 0.8)) }.accessibilityLabel(t("Previous", "قبلی"))
            Button { NowPlayingData.shared.playPause() } label: { Image(systemName: track.state == .playing ? "pause.fill" : "play.fill").font(.system(size: size * 1.2)) }
                .accessibilityLabel(track.state == .playing ? t("Pause", "مکث") : t("Play", "پخش"))
            Button { NowPlayingData.shared.next() } label: { Image(systemName: "forward.fill").font(.system(size: size * 0.8)) }.accessibilityLabel(t("Next", "بعدی"))
        }
        .buttonStyle(IslandIconStyle(size: size * 1.8)).environment(\.layoutDirection, .leftToRight)
    }
}

/// Why nothing is shown, with the one button that helps.
struct IslandPlayerProblem: View {
    var isSmall = false
    private var data: NowPlayingData { .shared }

    var body: some View {
        let problem = data.state.problem
        let title = problem?.title ?? t("Looking for players…", "در جست‌وجوی پخش‌کننده‌ها…")
        let players = MusicPlayer.allCases.filter { player in
            guard player.isInstalled, !DataStore.shared.settings.players.connected.contains(player) else { return false }
            if case .notConnected? = problem { return true }
            return false
        }
        let closed = !players.isEmpty && players.allSatisfy { $0.process == nil }
        let advice = players.isEmpty ? problem?.advice ?? "" : closed
            ? t("Open the player first, then connect it here.", "اول پخش‌کننده را باز کنید، بعد این‌جا وصلش کنید.")
            : t("macOS will ask once whether Makista may control it.", "macOS یک بار می‌پرسد که مکیستا اجازهٔ کنترل آن را دارد یا نه.")
        if isSmall {
            VStack(alignment: .leading, spacing: 5) {
                Label(title, systemImage: "music.note").font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(islandLine(advice)).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).lineLimit(3)
                buttons(players)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else { IslandEmpty(symbol: "music.note", title: title, advice: advice) { buttons(players) } }
    }

    private func buttons(_ players: [MusicPlayer]) -> some View {
        HStack(spacing: 6) {
            ForEach(players) { player in
                if player.process != nil {
                    Button(t("Connect \(player.title)…", "وصل کردن \(player.title)…")) { Task { await data.connect(player) } }.buttonStyle(IslandTextStyle(isMain: !isSmall))
                } else {
                    Button(t("Open \(player.title)", "باز کردن \(player.title)")) { if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.bundleID) { NSWorkspace.shared.open(app) } }.buttonStyle(IslandTextStyle())
                }
            }
        }
    }
}

struct IslandNowPlaying: View {
    private var data: NowPlayingData { .shared }
    var body: some View {
        Group { if let track = data.state.value { IslandPlayer(track: track) } else { IslandPlayerProblem() } }
            .task { await data.watch() }
    }
}

struct IslandPlayer: View {
    let track: PlayingTrack
    private var data: NowPlayingData { .shared }
    private var outputs: SystemOutputs { .shared }

    var body: some View {
        HStack(spacing: 20) {
            ZStack {
                if let art = data.artwork { Image(nsImage: art).resizable().frame(width: 150, height: 150).blur(radius: 34).opacity(0.55).accessibilityHidden(true) }
                IslandArtwork(size: 150, corner: 14)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(track.title).font(.system(size: 17, weight: .semibold)).lineLimit(2)
                Text([track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " — ")).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                IslandScrubber(track: track)
                HStack {
                    Text(track.player.title).font(.system(size: 11)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    IslandTransport(track: track)
                    output.frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 14)
        }
        .watching(outputs)
    }

    private var output: some View {
        Menu {
            ForEach(outputs.outputs) { item in
                Button { Task { await outputs.select(item) } } label: { Label(item.name, systemImage: item.id == outputs.currentID ? "checkmark" : item.symbol) }
            }
        } label: { Image(systemName: outputs.current?.symbol ?? "hifispeaker") }
        .menuStyle(.button).buttonStyle(IslandIconStyle()).menuIndicator(.hidden).fixedSize()
        .help(t("Where the sound comes out", "صدا از کجا پخش شود")).accessibilityLabel(t("Sound output", "خروجی صدا"))
    }
}

/// Time runs left to right on players in every language.
struct IslandScrubber: View {
    let track: PlayingTrack
    @State private var dragged: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: track.state == .playing ? 1 : 3600)) { context in
            let place = dragged ?? track.position(at: context.date)
            VStack(spacing: 4) {
                if let duration = track.duration {
                    GeometryReader { g in
                        IslandBar(value: place / duration).frame(height: 5).frame(maxHeight: .infinity).contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 0).onChanged { dragged = duration * min(max($0.location.x / g.size.width, 0), 1) }
                                .onEnded { _ in if let dragged { NowPlayingData.shared.seek(to: dragged) }; dragged = nil })
                    }
                    .frame(height: 14)
                    HStack {
                        Text(IslandDates.clock(place.rounded(.down)))
                        Spacer()
                        Text(verbatim: "−" + IslandDates.clock(duration - place.rounded(.down)))
                    }
                    .font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
                } else { Text(t("Live", "زنده")).font(.system(size: 11)).foregroundStyle(.secondary) }
            }
            .accessibilityElement(children: .ignore).accessibilityLabel(t("Position", "جای پخش")).accessibilityValue(IslandDates.clock(place))
            .accessibilityAdjustableAction { direction in NowPlayingData.shared.seek(to: place + (direction == .increment ? 10 : -10)) }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

#if !APPSTORE
struct IslandLyrics: View {
    private var player: NowPlayingData { .shared }
    private var data: LyricsData { .shared }
    private var store: DataStore { .shared }

    var body: some View {
        Group {
            if !store.settings.lyrics.isOn {
                IslandEmpty(symbol: "quote.bubble", title: t("Lyrics are off", "متن ترانه خاموش است"),
                            advice: t("To find the words, Makista sends the song’s title, artist, album and length to lrclib.net, a free library. Nothing else is sent.",
                                      "برای پیدا کردن متن، مکیستا نام آهنگ، خواننده، آلبوم و مدت آن را به کتابخانهٔ رایگان lrclib.net می‌فرستد. چیز دیگری فرستاده نمی‌شود.")) {
                    Button(t("Turn On Lyrics", "روشن کردن متن ترانه")) { store.settings.lyrics.isOn = true }.buttonStyle(IslandTextStyle(isMain: true))
                }
            } else if let track = player.state.value {
                words(track)
                    .task(id: [track.trackID, String(OnlineWatch.shared.turns)]) { load(track) }
            } else { IslandPlayerProblem() }
        }
        .task { await player.watch() }
    }

    private func load(_ track: PlayingTrack) { data.load(title: track.title, artist: track.artist, album: track.album, duration: track.duration) }

    @ViewBuilder private func words(_ track: PlayingTrack) -> some View {
        switch data.state {
        case .ready(let lyrics):
            if lyrics.isInstrumental { IslandEmpty(symbol: "pianokeys", title: t("No words in this one", "این قطعه بی‌کلام است"), advice: track.title) }
            else if lyrics.lines.isEmpty { ScrollView { Text(lyrics.plain).font(.system(size: 14)).lineSpacing(5).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 8) } }
            else { IslandLyricLines(track: track, lyrics: lyrics, lead: store.settings.lyrics.lead) }
        case .problem(let problem):
            IslandEmpty(symbol: "quote.bubble", title: problem == .notFound ? t("No words found for this song", "متنی برای این آهنگ پیدا نشد") : problem.title, advice: problem == .notFound ? track.title : problem.advice)
        default: ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct IslandLyricLines: View {
    let track: PlayingTrack
    let lyrics: Lyrics
    let lead: Double

    var body: some View {
        // Drawn again only when a line begins.
        let starts = track.state == .playing ? lyrics.lines.map { track.sampled.addingTimeInterval($0.time - track.position - lead) }.filter { $0 > .now } : []
        TimelineView(.explicit([.now] + starts)) { context in
            let current = lyrics.current(at: track.position(at: context.date) + lead + 0.01)
            ScrollViewReader { reader in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 9) {
                        ForEach(lyrics.lines) { line in
                            Button { NowPlayingData.shared.seek(to: line.time) } label: {
                                Text(line.text.isEmpty ? "♪" : line.text).font(.system(size: line.id == current ? 18 : 15, weight: line.id == current ? .bold : .medium))
                                    .foregroundStyle(.primary.opacity(line.id == current ? 1 : 0.4)).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.plain).id(line.id)
                        }
                    }
                    .padding(.vertical, 90)
                }
                .onAppear { if let current { reader.scrollTo(current, anchor: .center) } }
                .onChange(of: current) { _, line in if let line { withAnimation(.easeInOut(duration: 0.3)) { reader.scrollTo(line, anchor: .center) } } }
            }
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.2), .init(color: .black, location: 0.8), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
    }
}
#endif
