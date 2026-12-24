import AppKit
import MakistaKit
import SwiftUI

struct IslandTimers: View {
    @State private var minutes = ""
    @State private var label = ""
    private var store: SharedStore { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Closer together before the last one is cut off, as longer words would have it.
            ViewThatFits(in: .horizontal) {
                lengths(6)
                lengths(4, IslandTextStyle(padding: 7))
                ScrollView(.horizontal, showsIndicators: false) { lengths(6) }
            }
            HStack(spacing: 8) {
                TextField(t("Minutes", "دقیقه"), text: $minutes).islandField().islandCursor().frame(width: 84).onSubmit(startOwn)
                TextField(t("Name (optional)", "نام (اختیاری)"), text: $label).islandField().onSubmit(startOwn)
                Button(t("Start", "شروع"), action: startOwn).buttonStyle(IslandTextStyle(isMain: true)).disabled(own == nil)
            }
            if store.timers.isEmpty {
                IslandEmpty(symbol: "timer", title: t("No timers", "تایمری نیست"), advice: t("Pick a length above. You can run several at once.", "از بالا یک مدت انتخاب کنید. می‌توانید چند تایمر را هم‌زمان اجرا کنید."))
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 8)], spacing: 8) { ForEach(store.timers) { row($0) } }
                }
            }
        }
        .padding(.top, 4)
    }

    private func lengths(_ spacing: CGFloat, _ style: IslandTextStyle = IslandTextStyle()) -> some View {
        HStack(spacing: spacing) {
            ForEach(IslandController.shared.settings.timerPresets, id: \.self) { preset in
                Button(IslandDates.minutes(preset)) { start(Double(preset)) }.buttonStyle(style).fixedSize()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Accepts Persian digits as well.
    private var own: Double? { Self.minutes(minutes) }
    static func minutes(_ text: String) -> Double? {
        let plain = text.trimmingCharacters(in: .whitespaces).map { c -> String in c == "," || Typed.points.contains(c) ? "." : c.wholeNumberValue.map(String.init) ?? String(c) }.joined()
        guard let value = Double(plain), value.isFinite, value > 0, value <= 1440 else { return nil }
        return value
    }
    private func startOwn() { if let own { start(own); minutes = "" } }
    private func start(_ minutes: Double) { store.startTimer(minutes: minutes, label: label.trimmingCharacters(in: .whitespaces)); label = "" }

    private func change(_ timer: RunningTimer, _ body: (inout RunningTimer) -> Void) {
        if let i = store.timers.firstIndex(where: { $0.id == timer.id }) { body(&store.timers[i]) }
    }

    private func row(_ timer: RunningTimer) -> some View {
        HStack(spacing: 10) {
            IslandTimerRing(timer: timer, width: 4).frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                if timer.hasRung { Text(t("Time’s up", "وقت تمام")).font(.system(size: 15, weight: .semibold)).foregroundStyle(.orange) }
                else { IslandTimerText(timer: timer).font(.system(size: 17, weight: .semibold)).monospacedDigit() }
                Text(timer.label.isEmpty ? SystemFormat.duration(timer.duration) : timer.label).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                if !timer.hasRung {
                    Button { change(timer) { if $0.isPaused { $0.resume() } else { $0.pause() } } } label: { Image(systemName: timer.isPaused ? "play.fill" : "pause.fill") }
                        .accessibilityLabel(timer.isPaused ? t("Resume", "ادامه") : t("Pause", "مکث"))
                }
                Button { change(timer) { $0.add(60) } } label: { Text(verbatim: "+" + number(1)).font(.system(size: 12, weight: .semibold)).monospacedDigit() }
                    .help(t("One more minute", "یک دقیقه بیشتر")).accessibilityLabel(t("One more minute", "یک دقیقه بیشتر"))
                Button { store.timers.removeAll { $0.id == timer.id } } label: { Image(systemName: "xmark") }.accessibilityLabel(t("Remove", "حذف"))
            }
            .buttonStyle(IslandIconStyle())
        }
        .islandCard(8)
    }
}

struct IslandBattery: View {
    private var battery: SystemBattery { .shared }

    static func symbol(_ charge: Double) -> String { charge > 0.87 ? "battery.100percent" : charge > 0.62 ? "battery.75percent" : charge > 0.37 ? "battery.50percent" : charge > 0.12 ? "battery.25percent" : "battery.0percent" }
    @MainActor static func tint(_ reading: SystemBattery.Reading) -> Color {
        reading.state != .onBattery ? .green : reading.charge * 100 <= IslandController.shared.settings.lowBattery ? .red : reading.lowPowerMode ? .yellow : .primary
    }

    var body: some View {
        Group {
            if let reading = battery.reading {
                HStack(spacing: 22) {
                    ZStack {
                        // From the top and clockwise in every language; right to left would mirror the quarter turn.
                        ZStack {
                            Circle().stroke(.primary.opacity(0.15), lineWidth: 10)
                            Circle().trim(from: 0, to: reading.charge).stroke(Self.tint(reading), style: StrokeStyle(lineWidth: 10, lineCap: .round)).rotationEffect(.degrees(-90))
                        }
                        .environment(\.layoutDirection, .leftToRight)
                        VStack(spacing: 2) {
                            Text(percent(reading.charge)).font(.system(size: 25, weight: .semibold)).monospacedDigit()
                            if reading.state == .charging { Image(systemName: "bolt.fill").foregroundStyle(.green).accessibilityHidden(true) }
                        }
                    }
                    .frame(width: 128, height: 128).accessibilityElement(children: .combine)
                    VStack(alignment: .leading, spacing: 9) {
                        Text(battery.statusText ?? "").font(.system(size: 15, weight: .semibold))
                        if let watts = reading.adapterWatts { row(t("Charger", "شارژر"), t("\(number(watts)) W", "\(number(watts)) وات")) }
                        row(t("Capacity", "ظرفیت"), battery.health?.capacity.map { percent($0) } ?? "—")
                        #if !APPSTORE
                        row(t("Condition", "سلامت"), battery.health?.title ?? "—")
                        #endif
                        if let cycles = reading.cycles { row(t("Charge cycles", "چرخه‌های شارژ"), number(cycles)) }
                        row(t("Low Power Mode", "حالت کم‌مصرف"), reading.lowPowerMode ? t("On", "روشن") : t("Off", "خاموش"))
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 12)
            } else if battery.isMissing {
                IslandEmpty(symbol: "powerplug", title: t("This Mac has no battery", "این مک باتری ندارد"), advice: t("Batteries of your accessories are under Devices.", "باتری لوازم جانبی شما در بخش دستگاه‌هاست."))
            } else { ProgressView().controlSize(.small) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .watching(battery)
        .task { await battery.loadHealth() }
    }
    private func row(_ name: String, _ value: String) -> some View {
        HStack { Text(name).foregroundStyle(.secondary); Spacer(); Text(value).monospacedDigit() }.font(.system(size: 12)).accessibilityElement(children: .combine)
    }
}

struct IslandEventRow: View {
    let event: UpcomingEvent
    let now: Date
    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            RoundedRectangle(cornerRadius: 2).fill(Color(islandHex: event.color)).frame(width: 4).frame(maxHeight: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title.isEmpty ? t("Untitled event", "رویداد بی‌نام") : event.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(when).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                if !event.location.isEmpty, event.joinLink == nil { Text(event.location).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 0)
            if event.joinLink != nil { Button(t("Join", "پیوستن")) { CalendarData.shared.join(event) }.buttonStyle(IslandTextStyle(isMain: event.isRunning(at: now) || event.start.timeIntervalSince(now) < 900)) }
        }
        .contentShape(Rectangle()).onTapGesture { CalendarData.shared.open(event) }
        .accessibilityElement(children: .contain)
    }
    private var when: String {
        if event.isAllDay { return t("All day", "تمام روز") }
        let calendar = IslandDates.calendar, times = "\(IslandDates.time(event.start)) – \(IslandDates.time(event.end))"
        if event.isRunning(at: now) { return t("Now, until \(IslandDates.time(event.end))", "الان، تا \(IslandDates.time(event.end))") }
        let minutes = Int((event.start.timeIntervalSince(now) / 60).rounded(.up))
        if minutes > 0, minutes <= 60 { return t("In \(IslandDates.minutes(minutes)), \(times)", "\(IslandDates.minutes(minutes)) دیگر، \(times)") }
        return calendar.isDate(event.start, inSameDayAs: now) ? times : "\(IslandDates.long(event.start))\(t(", ", "، "))\(times)"
    }
}

struct IslandUpNext: View {
    private var data: CalendarData { .shared }

    var body: some View {
        Group {
            if let events = data.state.value {
                TimelineView(.everyMinute) { context in IslandAgenda(events: events.filter { $0.end > context.date }, now: context.date) }
            } else if let problem = data.state.problem {
                IslandEmpty(symbol: "calendar", title: problem.title, advice: problem.advice) {
                    if problem == .calendarNotAsked { Button(t("Connect Calendar…", "اتصال تقویم…")) { Task { await data.connect() } }.buttonStyle(IslandTextStyle(isMain: true)) }
                    if problem == .calendarDenied {
                        Button(t("Open System Settings", "باز کردن تنظیمات سیستم")) { if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(url) } }.buttonStyle(IslandTextStyle())
                    }
                }
            } else { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .task { await data.watch() }
    }
}

struct IslandAgenda: View {
    let events: [UpcomingEvent]
    let now: Date
    var body: some View {
        if events.isEmpty {
            IslandEmpty(symbol: "calendar", title: t("Nothing planned", "برنامه‌ای نیست"),
                        advice: t("Events of today and the days ahead that you chose show up here.", "رویدادهای امروز و روزهای پیش رو که انتخاب کرده‌اید این‌جا می‌آیند."))
        } else {
            let calendar = IslandDates.calendar, today = calendar.startOfDay(for: now)
            let days = Dictionary(grouping: events) { max(today, calendar.startOfDay(for: $0.start)) }.sorted { $0.key < $1.key }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(days, id: \.key) { day, events in
                        Text(day == today ? t("Today", "امروز") : calendar.isDateInTomorrow(day) ? t("Tomorrow", "فردا") : IslandDates.long(day))
                            .font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 2).accessibilityAddTraits(.isHeader)
                        ForEach(events) { IslandEventRow(event: $0, now: now).islandCard(8) }
                    }
                }
                .padding(.bottom, 6)
            }
        }
    }
}

struct IslandNotes: View {
    @State private var chosen: UUID?
    private var store: SharedStore { .shared }
    private var index: Int? { store.notes.firstIndex { $0.id == chosen } ?? store.notes.indices.first }

    var body: some View {
        if store.notes.isEmpty {
            IslandEmpty(symbol: "note.text", title: t("No notes yet", "هنوز یادداشتی نیست"), advice: t("Notes are kept on this Mac and saved while you type.", "یادداشت‌ها روی همین مک می‌مانند و هنگام نوشتن ذخیره می‌شوند.")) {
                Button(t("New Note", "یادداشت تازه"), action: add).buttonStyle(IslandTextStyle(isMain: true))
                undo
            }
        } else {
            let shownID = index.map { store.notes[$0].id }
            HStack(spacing: 10) {
                VStack(spacing: 6) {
                    ScrollView {
                        VStack(spacing: 3) {
                            ForEach(store.notes) { note in
                                Button { chosen = note.id } label: {
                                    Text(title(note)).font(.system(size: 12)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8).frame(height: 26)
                                        .background(.primary.opacity(shownID == note.id ? 0.16 : 0), in: .rect(cornerRadius: 7, style: .continuous)).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).accessibilityAddTraits(shownID == note.id ? .isSelected : [])
                                .contextMenu { Button(t("Delete Note", "حذف یادداشت"), role: .destructive) { store.deleteNote(note.id) } }
                            }
                        }
                    }
                    undo
                    HStack(spacing: 2) {
                        Button(action: add) { Image(systemName: "square.and.pencil") }.help(t("New note", "یادداشت تازه")).accessibilityLabel(t("New note", "یادداشت تازه"))
                        Spacer()
                        Button { if let shownID { store.deleteNote(shownID) } } label: { Image(systemName: "trash") }.help(t("Delete this note", "حذف این یادداشت")).accessibilityLabel(t("Delete this note", "حذف این یادداشت"))
                    }
                    .buttonStyle(IslandIconStyle())
                }
                .frame(width: 150)
                if let shownID {
                    TextEditor(text: Binding(get: { store.notes.first { $0.id == shownID }?.text ?? "" }, set: { text in
                        guard let i = store.notes.firstIndex(where: { $0.id == shownID }), store.notes[i].text != text else { return }
                        store.notes[i].text = text
                        store.notes[i].modified = .now
                    }))
                    .font(.system(size: 13)).scrollContentBackground(.hidden).padding(6).background(.primary.opacity(0.08), in: .rect(cornerRadius: 12, style: .continuous))
                    .islandCursor().id(shownID).accessibilityLabel(t("Note", "یادداشت"))
                }
            }
        }
    }
    /// Shown for a few seconds after a note was deleted.
    @ViewBuilder private var undo: some View {
        if !store.deletedNotes.isEmpty { Button(t("Undo Delete", "برگرداندن یادداشت")) { chosen = store.restoreNote() ?? chosen }.buttonStyle(IslandTextStyle()) }
    }
    private func add() { let note = Note(); store.notes.insert(note, at: 0); chosen = note.id }
    private func title(_ note: Note) -> String {
        note.text.split(whereSeparator: \.isNewline).first { !$0.allSatisfy(\.isWhitespace) }.map(String.init) ?? t("Empty note", "یادداشت خالی")
    }
}

struct IslandAwake: View {
    @State private var keepsDisplayOn = true
    private var store: SharedStore { .shared }
    private let lengths = [15, 30, 60, 120, 300, 480]

    var body: some View {
        VStack(spacing: 14) {
            if let session = store.awake {
                HStack(spacing: 12) {
                    Image(systemName: "cup.and.saucer.fill").font(.system(size: 26)).foregroundStyle(.orange).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.keepsDisplayOn ? t("The Mac and its display stay awake", "مک و نمایشگرش بیدار می‌مانند") : t("The Mac stays awake; the display may turn off", "مک بیدار می‌ماند؛ نمایشگر ممکن است خاموش شود")).font(.system(size: 14, weight: .semibold))
                        if let end = session.end {
                            TimelineView(.everyMinute) { context in
                                Text(t("Until \(IslandDates.time(end)), \(SystemFormat.duration(end.timeIntervalSince(context.date))) from now", "تا ساعت \(IslandDates.time(end))، \(SystemFormat.duration(end.timeIntervalSince(context.date))) دیگر"))
                            }.font(.system(size: 12)).foregroundStyle(.secondary)
                        } else { Text(t("Until you turn it off or quit Makista", "تا وقتی خاموشش کنید یا مکیستا را ببندید")).font(.system(size: 12)).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    Button(t("Let It Sleep", "بگذار بخوابد")) { store.awake = nil }.buttonStyle(IslandTextStyle(isMain: true))
                }
                .islandCard(12)
            } else {
                Text(t("Keep this Mac from going to sleep", "نگذار این مک بخوابد")).font(.system(size: 14, weight: .semibold))
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                ForEach(lengths, id: \.self) { minutes in
                    Button(SystemFormat.duration(Double(minutes) * 60)) { start(minutes) }.buttonStyle(IslandWideStyle())
                }
                Button(t("Until I stop it", "تا خاموشش کنم")) { start(nil) }.buttonStyle(IslandWideStyle())
            }
            Toggle(t("Keep the display on too", "نمایشگر هم روشن بماند"), isOn: Binding(get: { store.awake?.keepsDisplayOn ?? keepsDisplayOn }, set: { on in
                keepsDisplayOn = on
                if var session = store.awake { session.keepsDisplayOn = on; store.awake = session }
            }))
            .toggleStyle(IslandSwitchStyle())
        }
        .frame(maxWidth: 460).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func start(_ minutes: Int?) {
        store.awake = AwakeSession(keepsDisplayOn: store.awake?.keepsDisplayOn ?? keepsDisplayOn, end: minutes.map { Date.now.addingTimeInterval(Double($0) * 60) })
    }
}

/// Fills its column of a grid.
struct IslandWideStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .medium)).frame(maxWidth: .infinity, minHeight: 30)
            .background(.primary.opacity(configuration.isPressed ? 0.28 : 0.12), in: .rect(cornerRadius: 9, style: .continuous)).contentShape(Rectangle())
    }
}
