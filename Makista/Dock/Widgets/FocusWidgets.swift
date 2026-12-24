import MakistaKit
import SwiftUI

// MARK: - Timer

enum TimerWidget: DockWidget {
    static let id = "timer"
    static var title: String { t("Timer", "تایمر") }
    static let symbol = "timer"
    static let group = DockWidgetGroup.focus
    static var options: [WidgetOption] {
        [.number("quick", t("A click starts (minutes)", "کلیک شروع می‌کند (دقیقه)"), 1...180, 5),
         .text("presets", t("Quick lengths, in minutes", "زمان‌های آماده، به دقیقه"), "1, 5, 10, 15, 25, 30, 45, 60"),
         .toggle("clickStarts", t("Start, pause and dismiss with a click", "شروع، توقف و بستن با کلیک"), true)]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { TimerFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { TimerCard(widget: widget) }

    /// Pomodoro's own timer has its own widget.
    static var timers: [RunningTimer] { SharedStore.shared.timers.filter { $0.id != PomodoroClock.shared.saved.timer } }
    /// One that rang comes first, then the one that ends soonest.
    static var shown: RunningTimer? {
        let now = Date.now
        return timers.first(where: \.hasRung) ?? timers.min { ($0.isPaused ? 1 : 0, $0.remaining(at: now)) < ($1.isPaused ? 1 : 0, $1.remaining(at: now)) }
    }
    static func click(_ widget: PlacedWidget) -> Bool {
        guard widget.flag("clickStarts", true) else { return false }
        if let shown { shown.hasRung ? remove(shown) : toggle(shown) } else { SharedStore.shared.startTimer(minutes: widget.number("quick", 5)) }
        return true
    }
    static func toggle(_ timer: RunningTimer) { change(timer) { $0.isPaused ? $0.resume() : $0.pause() } }
    static func remove(_ timer: RunningTimer) { SharedStore.shared.timers.removeAll { $0.id == timer.id } }
    static func change(_ timer: RunningTimer, _ change: (inout RunningTimer) -> Void) {
        if let i = SharedStore.shared.timers.firstIndex(where: { $0.id == timer.id }) { change(&SharedStore.shared.timers[i]) }
    }
    static func presets(_ widget: PlacedWidget) -> [Double] {
        let minutes = widget.value("presets", "1, 5, 10, 15, 25, 30, 45, 60").split(whereSeparator: { (Typed.commas + "; ").contains($0) }).compactMap { ConvertKind.parse(String($0), slashIsPoint: pick(false, true)) }.filter { (0.1...1440).contains($0) }
        return minutes.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
    static func minutes(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1)).locale(WidgetDates.language.locale)) }
}

private struct TimerFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let timer = TimerWidget.shown
        Ticking(every: timer.map { !$0.isPaused && !$0.hasRung } == true ? 1 : nil) { now in
            let quick = TimerWidget.minutes(widget.number("quick", 5))
            let figure = timer.map { $0.hasRung ? t("Done", "تمام") : WidgetDates.left($0.remaining(at: now)) }
            if widget.size == .wide {
                WideFace(height: height, name: TimerWidget.title, title: figure ?? t("\(quick) minutes", "\(quick) دقیقه"), detail: detail(timer), titleTint: timer?.hasRung == true ? .orange : nil) { ring(timer, now, center: nil) }
            } else {
                SmallFace(height: height, name: TimerWidget.title, value: figure ?? t("\(quick) minutes", "\(quick) دقیقه")) {
                    if timer == nil { FaceLabel(height: height, symbol: "timer", text: t("\(quick) min", "\(quick) دقیقه")) } else { ring(timer, now, center: figure) }
                }
            }
        }
    }

    private func ring(_ timer: RunningTimer?, _ now: Date, center: String?) -> some View {
        FaceRing(height: height, share: timer.map { $0.hasRung ? 1 : 1 - $0.progress(at: now) }, tint: timer?.isPaused == true ? .gray : .orange, diameter: center == nil ? 0.64 : 0.8) {
            if let center { RingText(height: height, text: center) }
            else { FaceSymbol(height: height, name: timer == nil ? "play.fill" : timer?.hasRung == true ? "bell.fill" : timer?.isPaused == true ? "pause.fill" : "timer", size: 0.22) }
        }
    }
    private func detail(_ timer: RunningTimer?) -> String {
        guard let timer else { return t("Click to start", "برای شروع کلیک کنید") }
        if timer.hasRung { return timer.label.isEmpty ? t("Click to dismiss", "برای بستن کلیک کنید") : timer.label }
        if timer.isPaused { return t("Paused", "متوقف") }
        return timer.label.isEmpty ? t("Timer", "تایمر") : timer.label
    }
}

private struct TimerCard: View {
    let widget: PlacedWidget
    @State private var label = ""
    @State private var custom = 20.0

    var body: some View {
        let timers = TimerWidget.timers
        WidgetCard(title: TimerWidget.title, symbol: TimerWidget.symbol) {
            if !timers.isEmpty {
                Ticking(every: timers.contains { !$0.isPaused && !$0.hasRung } ? 1 : nil) { now in
                    CardList(items: timers, limit: 3, rowHeight: 54) { row($0, now) }
                }
                Divider()
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(TimerWidget.presets(widget), id: \.self) { minutes in
                    Button { start(minutes) } label: {
                        VStack(spacing: 0) {
                            Text(TimerWidget.minutes(minutes)).font(.headline).monospacedDigit()
                            Text(t("min", "دقیقه")).font(.caption2).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 34)
                    }
                }
            }
            HStack {
                TextField(t("Name", "نام"), text: $label, prompt: Text(t("Name, if you like", "نام، اگر خواستید"))).textFieldStyle(.roundedBorder).fromLeadingEdge()
                Stepper(value: $custom, in: 1...1440, step: 1) { Text(t("\(TimerWidget.minutes(custom)) min", "\(TimerWidget.minutes(custom)) دقیقه")).monospacedDigit().font(.callout) }.fixedSize()
                IconButton(symbol: "play.circle.fill", label: t("Start", "شروع")) { start(custom) }.font(.title2)
            }
        }
    }

    private func start(_ minutes: Double) {
        SharedStore.shared.startTimer(minutes: minutes, label: label.trimmingCharacters(in: .whitespaces))
        label = ""
    }

    private func row(_ timer: RunningTimer, _ now: Date) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(timer.hasRung ? t("Time’s up", "زمان تمام شد") : WidgetDates.left(timer.remaining(at: now))).font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(timer.hasRung ? .orange : .primary)
                Text(timer.label.isEmpty ? t("\(TimerWidget.minutes((timer.duration / 60 * 10).rounded() / 10)) minutes", "\(TimerWidget.minutes((timer.duration / 60 * 10).rounded() / 10)) دقیقه") : timer.label)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button(t("+1 min", "\u{2066}+۱\u{2069} دقیقه")) { TimerWidget.change(timer) { $0.add(60) } }.controlSize(.small)
            if !timer.hasRung { IconButton(symbol: timer.isPaused ? "play.fill" : "pause.fill", label: timer.isPaused ? t("Resume", "ادامه") : t("Pause", "توقف")) { TimerWidget.toggle(timer) } }
            IconButton(symbol: "xmark", label: timer.hasRung ? t("Dismiss", "بستن") : t("Cancel", "لغو")) { TimerWidget.remove(timer) }
        }
    }
}

// MARK: - Stopwatch

enum StopwatchWidget: DockWidget {
    static let id = "stopwatch"
    static var title: String { t("Stopwatch", "کرنومتر") }
    static let symbol = "stopwatch"
    static let group = DockWidgetGroup.focus
    static var options: [WidgetOption] {
        [.toggle("clickStarts", t("Start and pause with a click", "شروع و توقف با کلیک"), true),
         .toggle("hundredths", t("Hundredths of a second in the card", "صدم ثانیه در کارت"), true)]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { StopwatchFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { StopwatchCard(widget: widget) }
    static func click(_ widget: PlacedWidget) -> Bool {
        guard widget.flag("clickStarts", true) else { return false }
        SharedStore.shared.stopwatch.toggle()
        return true
    }
}

private struct StopwatchFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let watch = SharedStore.shared.stopwatch
        Ticking(every: watch.isRunning ? 1 : nil) { now in
            let elapsed = watch.elapsed(at: now), text = WidgetDates.countdown(elapsed)
            let state = watch.isRunning ? t("Running", "در حال شمارش") : elapsed > 0 ? t("Paused", "متوقف") : t("Click to start", "برای شروع کلیک کنید")
            if widget.size == .wide {
                WideFace(height: height, name: StopwatchWidget.title, title: text, detail: state) { FaceSymbol(height: height, name: "stopwatch", tint: watch.isRunning ? .green : nil) }
            } else {
                SmallFace(height: height, name: StopwatchWidget.title, value: "\(text), \(state)") {
                    if elapsed > 0 { FaceStat(height: height * 0.9, figure: text, caption: watch.isRunning ? t("Running", "در حال شمارش") : t("Paused", "متوقف"), tint: watch.isRunning ? .green : nil) }
                    else { FaceSymbol(height: height, name: "stopwatch") }
                }
            }
        }
    }
}

private struct StopwatchCard: View {
    let widget: PlacedWidget
    @Bindable private var store = SharedStore.shared
    private struct Lap: Identifiable { var id: Int, length: Double, total: Double }

    var body: some View {
        let watch = store.stopwatch, fine = widget.flag("hundredths", true)
        WidgetCard(title: StopwatchWidget.title, symbol: StopwatchWidget.symbol) {
            Ticking(every: watch.isRunning ? (fine ? 0.05 : 1) : nil) { now in
                Text(WidgetDates.countdown(watch.elapsed(at: now), hundredths: fine)).font(.system(size: 40, weight: .semibold, design: .rounded)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity)
            }
            HStack {
                Button { store.stopwatch.toggle() } label: { Text(watch.isRunning ? t("Pause", "توقف") : watch.elapsed(at: .now) > 0 ? t("Resume", "ادامه") : t("Start", "شروع")).frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                Button { store.stopwatch.lap() } label: { Text(t("Lap", "دور")).frame(maxWidth: .infinity) }.disabled(!watch.isRunning)
                Button { store.stopwatch.reset() } label: { Text(t("Reset", "از نو")).frame(maxWidth: .infinity) }.disabled(watch == Stopwatch())
            }
            .controlSize(.large)
            if !watch.laps.isEmpty {
                let laps = watch.laps.enumerated().map { Lap(id: $0 + 1, length: $1 - ($0 > 0 ? watch.laps[$0 - 1] : 0), total: $1) }
                CardList(items: laps.reversed(), limit: 5, rowHeight: 28) { lap in
                    HStack {
                        Text(t("Lap \(number(lap.id))", "دور \(number(lap.id))"))
                        Spacer()
                        Text(WidgetDates.countdown(lap.length, hundredths: fine)).monospacedDigit()
                        Text(WidgetDates.countdown(lap.total, hundredths: fine)).monospacedDigit().foregroundStyle(.secondary).frame(width: 84, alignment: .trailing)
                    }
                    .font(.callout)
                }
                CopyButton(text: laps.map { "\($0.id)\t\(WidgetDates.countdown($0.length, hundredths: true))\t\(WidgetDates.countdown($0.total, hundredths: true))" }.joined(separator: "\n"), label: t("Copy Laps", "کپی دورها")).controlSize(.small)
            }
        }
    }
}

// MARK: - Pomodoro

enum PomodoroWidget: DockWidget {
    static let id = "pomodoro"
    static var title: String { t("Pomodoro", "پومودورو") }
    static let symbol = "target"
    static let group = DockWidgetGroup.focus
    static var options: [WidgetOption] {
        [.number("focus", t("Focus (minutes)", "تمرکز (دقیقه)"), 1...180, 25), .number("short", t("Short break (minutes)", "استراحت کوتاه (دقیقه)"), 1...60, 5),
         .number("long", t("Long break (minutes)", "استراحت بلند (دقیقه)"), 1...120, 15), .number("rounds", t("Rounds before a long break", "دور تا استراحت بلند"), 1...10, 4),
         .number("goal", t("Daily goal, in rounds", "هدف روزانه، به دور"), 1...30, 8),
         .toggle("startsNext", t("Start the next part by itself", "بخش بعدی خودش شروع شود"), true),
         .toggle("clickStarts", t("Start and pause with a click", "شروع و توقف با کلیک"), true)]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { PomodoroFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { PomodoroCard(widget: widget) }
    static func click(_ widget: PlacedWidget) -> Bool {
        guard widget.flag("clickStarts", true) else { return false }
        PomodoroClock.shared.toggle(plan(widget))
        return true
    }
    static func plan(_ w: PlacedWidget) -> PomodoroClock.Plan {
        .init(focus: w.number("focus", 25), short: w.number("short", 5), long: w.number("long", 15), rounds: Int(w.number("rounds", 4)), startsNext: w.flag("startsNext", true))
    }
}

private struct PomodoroFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let clock = PomodoroClock.shared, timer = clock.timer, phase = clock.saved.phase
        Ticking(every: timer.map { !$0.isPaused } == true ? 1 : nil) { now in
            let text = timer.map { WidgetDates.left($0.remaining(at: now)) } ?? WidgetDates.left(PomodoroWidget.plan(widget).minutes(phase) * 60)
            if widget.size == .wide {
                WideFace(height: height, name: PomodoroWidget.title, title: text, detail: timer?.isPaused == true ? t("Paused", "متوقف") : phase.title) {
                    ring(timer, now, phase, 0.66) { FaceSymbol(height: height, name: phase.symbol, tint: phase.tint, size: 0.24) }
                }
            } else {
                SmallFace(height: height, name: PomodoroWidget.title, value: "\(phase.title), \(text)") { ring(timer, now, phase, 0.8) { RingText(height: height, text: text) } }
            }
        }
    }
    private func ring<C: View>(_ timer: RunningTimer?, _ now: Date, _ phase: PomodoroClock.Phase, _ diameter: Double, @ViewBuilder _ center: () -> C) -> some View {
        FaceRing(height: height, share: timer?.progress(at: now), tint: timer?.isPaused == true ? .gray : phase.tint, diameter: diameter, center: center)
    }
}

private struct PomodoroCard: View {
    let widget: PlacedWidget
    var body: some View {
        let clock = PomodoroClock.shared, timer = clock.timer, phase = clock.saved.phase, plan = PomodoroWidget.plan(widget), goal = Int(widget.number("goal", 8))
        WidgetCard(title: PomodoroWidget.title, symbol: PomodoroWidget.symbol, width: 280) {
            Ticking(every: timer.map { !$0.isPaused } == true ? 1 : nil) { now in
                FaceRing(height: 170, share: timer?.progress(at: now), tint: timer?.isPaused == true ? .gray : phase.tint, diameter: 0.9) {
                    VStack(spacing: 2) {
                        Image(systemName: phase.symbol).foregroundStyle(phase.tint)
                        Text(timer.map { WidgetDates.left($0.remaining(at: now)) } ?? WidgetDates.left(plan.minutes(phase) * 60)).font(.system(size: 32, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                        Text(phase.title).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            HStack {
                Button { clock.toggle(plan) } label: { Text(timer == nil ? t("Start", "شروع") : timer?.isPaused == true ? t("Resume", "ادامه") : t("Pause", "توقف")).frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                Button { clock.skip(plan) } label: { Text(t("Skip", "رد کردن")).frame(maxWidth: .infinity) }
                Button { clock.reset() } label: { Text(t("Reset", "از نو")).frame(maxWidth: .infinity) }.disabled(timer == nil && clock.saved.rounds == 0 && phase == .focus)
            }
            .controlSize(.large)
            VStack(spacing: 6) {
                CardLine(title: t("Today", "امروز"), value: t("\(number(clock.today)) of \(number(goal))", "\(number(clock.today)) از \(number(goal))"))
                CardBar(share: Double(clock.today) / Double(max(1, goal)), tint: clock.today >= goal ? .green : .red)
                CardLine(title: t("Until the long break", "تا استراحت بلند"), value: t("\(number(max(0, plan.rounds - clock.saved.rounds))) rounds", "\(number(max(0, plan.rounds - clock.saved.rounds))) دور"))
            }
        }
    }
}

// MARK: - To-Do

enum ToDoWidget: DockWidget {
    static let id = "todo"
    static var title: String { t("To-Do", "کارها") }
    static let symbol = "checklist"
    static let group = DockWidgetGroup.focus
    static var options: [WidgetOption] {
        [.toggle("showsDone", t("Show finished tasks", "نمایش کارهای انجام‌شده"), true),
         .choice("new", t("New tasks go", "کار تازه برود"), [("bottom", t("To the bottom", "به پایین")), ("top", t("To the top", "به بالا"))])]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { ToDoFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { ToDoCard(widget: widget) }
}

private struct ToDoFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let all = SharedStore.shared.todos, open = all.filter { !$0.isDone }
        let empty = all.isEmpty ? t("No tasks", "کاری نیست") : t("All done", "همه انجام شد")
        if widget.size == .wide {
            WideFace(height: height, name: ToDoWidget.title, title: open.first?.text ?? empty,
                     detail: open.isEmpty ? t("Click to add one", "برای افزودن کلیک کنید") : t("\(number(open.count)) open", "\(number(open.count)) کار باز")) {
                FaceSymbol(height: height, name: open.isEmpty ? "checkmark.circle" : "checklist", tint: open.isEmpty ? .green : .accentColor)
            }
        } else {
            SmallFace(height: height, name: ToDoWidget.title, value: open.isEmpty ? empty : number(open.count)) {
                if open.isEmpty { FaceSymbol(height: height, name: all.isEmpty ? "checklist" : "checkmark.circle", tint: all.isEmpty ? nil : .green) }
                else { FaceStat(height: height, figure: number(open.count), caption: t("to do", "کار")) }
            }
        }
    }
}

private struct ToDoCard: View {
    let widget: PlacedWidget
    @Bindable private var store = SharedStore.shared
    @State private var text = ""

    var body: some View {
        let shown = store.todos.filter { !$0.isDone } + (widget.flag("showsDone", true) ? store.todos.filter(\.isDone) : [])
        WidgetCard(title: ToDoWidget.title, symbol: ToDoWidget.symbol) {
            HStack {
                TextField(t("New task", "کار تازه"), text: $text, prompt: Text(t("What needs doing?", "چه کاری باید انجام شود؟"))).textFieldStyle(.roundedBorder).fromLeadingEdge().onSubmit(add)
                IconButton(symbol: "plus.circle.fill", label: t("Add", "افزودن"), action: add).font(.title3).disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if shown.isEmpty {
                CardEmpty(symbol: "checkmark.circle", title: store.todos.isEmpty ? t("No tasks yet", "هنوز کاری نیست") : t("All done", "همه انجام شد"), advice: t("Write one above and press Return.", "یکی را بالا بنویسید و Return را بزنید."))
            } else {
                CardList(items: shown, limit: 7, rowHeight: 32) { item in
                    HStack(spacing: 8) {
                        Button { toggle(item) } label: {
                            HStack(spacing: 8) {
                                Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle").foregroundStyle(item.isDone ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                                Text(item.text).strikethrough(item.isDone).foregroundStyle(item.isDone ? .secondary : .primary).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel(item.text).accessibilityValue(item.isDone ? t("Done", "انجام شد") : t("Open", "باز"))
                        IconButton(symbol: "minus.circle", label: t("Delete", "حذف")) { store.todos.removeAll { $0.id == item.id } }.foregroundStyle(.tertiary)
                    }
                    .font(.callout)
                }
            }
            if store.todos.contains(where: \.isDone) { Button(t("Remove Finished Tasks", "حذف کارهای انجام‌شده")) { store.todos.removeAll(where: \.isDone) }.controlSize(.small) }
        }
    }

    private func add() {
        let new = text.trimmingCharacters(in: .whitespaces)
        guard !new.isEmpty else { return }
        if widget.value("new", "bottom") == "top" { store.todos.insert(ToDo(text: new), at: 0) } else { store.todos.append(ToDo(text: new)) }
        text = ""
    }
    private func toggle(_ item: ToDo) { if let i = store.todos.firstIndex(where: { $0.id == item.id }) { store.todos[i].isDone.toggle() } }
}

// MARK: - Counter

enum CounterWidget: DockWidget {
    static let id = "counter"
    static var title: String { t("Counter", "شمارنده") }
    static let symbol = "plus.circle"
    static let group = DockWidgetGroup.focus
    static var options: [WidgetOption] {
        [.text("name", t("What it counts", "چه چیزی را می‌شمارد")), .number("step", t("Each click adds", "هر کلیک اضافه می‌کند"), 1...1000, 1),
         .number("goal", t("Goal, or 0 for none", "هدف، یا ۰ برای هیچ"), 0...100_000, 0), .toggle("clickAdds", t("Count with a click", "شمردن با کلیک"), true)]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { CounterFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { CounterCard(widget: widget) }
    static func click(_ widget: PlacedWidget) -> Bool {
        guard widget.flag("clickAdds", true) else { return false }
        add(widget, 1)
        return true
    }
    /// Each copy has its own count.
    static func count(_ widget: PlacedWidget) -> Int { Int(WidgetMemory.shared.saved.counters[widget.id.uuidString] ?? 0) }
    static func add(_ widget: PlacedWidget, _ times: Double) { WidgetMemory.shared.saved.counters[widget.id.uuidString, default: 0] += widget.number("step", 1) * times }
    static func name(_ widget: PlacedWidget) -> String { let name = widget.value("name", ""); return name.isEmpty ? title : name }
}

private struct CounterFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let count = CounterWidget.count(widget), goal = Int(widget.number("goal", 0)), share = goal > 0 ? Double(count) / Double(goal) : nil
        if widget.size == .wide {
            WideFace(height: height, name: CounterWidget.title, title: goal > 0 ? t("\(number(count)) of \(number(goal))", "\(number(count)) از \(number(goal))") : number(count), detail: CounterWidget.name(widget)) {
                if let share { FaceRing(height: height, share: share, tint: share >= 1 ? .green : .accentColor, diameter: 0.64) { FaceSymbol(height: height, name: share >= 1 ? "checkmark" : "plus", size: 0.22) } }
                else { FaceSymbol(height: height, name: "plus.circle", tint: .accentColor) }
            }
        } else {
            SmallFace(height: height, name: CounterWidget.name(widget), value: number(count)) {
                if let share { FaceRing(height: height, share: share, tint: share >= 1 ? .green : .accentColor) { RingText(height: height, text: number(count)) } }
                else { FaceStat(height: height, figure: number(count), caption: CounterWidget.name(widget)) }
            }
        }
    }
}

private struct CounterCard: View {
    let widget: PlacedWidget
    var body: some View {
        let count = CounterWidget.count(widget), goal = Int(widget.number("goal", 0))
        WidgetCard(title: CounterWidget.name(widget), symbol: CounterWidget.symbol, width: 260) {
            HStack {
                round("minus", t("Subtract", "کم کردن")) { CounterWidget.add(widget, -1) }
                Text(number(count)).font(.system(size: 44, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.4).frame(maxWidth: .infinity)
                    .contentTransition(.numericText(value: Double(count))).animation(.snappy, value: count)
                round("plus", t("Add", "اضافه کردن")) { CounterWidget.add(widget, 1) }
            }
            if goal > 0 {
                CardBar(share: Double(count) / Double(goal), tint: count >= goal ? .green : .accentColor)
                CardLine(title: t("Goal", "هدف"), value: number(goal))
            }
            Button(t("Reset to Zero", "صفر کردن")) { WidgetMemory.shared.saved.counters[widget.id.uuidString] = 0 }.disabled(count == 0).frame(maxWidth: .infinity)
        }
    }
    private func round(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.title2.weight(.semibold)).frame(width: 40, height: 40) }.buttonStyle(.bordered).buttonBorderShape(.circle).accessibilityLabel(label)
    }
}

// MARK: - Breathe

@MainActor @Observable final class BreathingSession {
    static let shared = BreathingSession()
    private(set) var started: Date?
    private(set) var pattern = BreathePattern.box
    private(set) var minutes = 1.0
    private var ending: Task<Void, Never>?

    func start(_ pattern: BreathePattern, minutes: Double) {
        self.pattern = pattern; self.minutes = minutes
        started = .now
        ending?.cancel()
        // Whole breaths only, so it never stops in the middle of one.
        let length = (minutes * 60 / pattern.length).rounded(.up) * pattern.length
        ending = Task { try? await Task.sleep(for: .seconds(length)); if !Task.isCancelled { started = nil } }
    }
    func stop() { ending?.cancel(); started = nil }
}

enum BreathePattern: String, CaseIterable, Identifiable { case box, relax, calm
    var id: Self { self }
    /// Seconds to breathe in, hold, breathe out and hold.
    var steps: [Double] { switch self { case .box: [4, 4, 4, 4]; case .relax: [4, 7, 8, 0]; case .calm: [4, 0, 6, 0] } }
    var length: Double { steps.reduce(0, +) }
    @MainActor var title: String { switch self { case .box: t("Box", "مربعی"); case .relax: t("Relax", "رهایی"); case .calm: t("Calm", "آرام") } }
    @MainActor var detail: String { steps.filter { $0 > 0 }.map { number(Int($0)) }.joined(separator: "-") }

    /// Which part it is, how open the lungs are (0...1), and the seconds left in the part.
    @MainActor func moment(_ seconds: Double) -> (text: String, open: Double, left: Double) {
        var at = seconds.truncatingRemainder(dividingBy: length)
        for (i, step) in steps.enumerated() where step > 0 {
            if at < step {
                let share = at / step, eased = share * share * (3 - 2 * share)
                switch i {
                case 0: return (t("Breathe in", "دم"), eased, step - at)
                case 2: return (t("Breathe out", "بازدم"), 1 - eased, step - at)
                default: return (t("Hold", "نگه دارید"), i == 1 ? 1 : 0, step - at)
                }
            }
            at -= step
        }
        return (t("Breathe in", "دم"), 0, steps[0])
    }
}

enum BreatheWidget: DockWidget {
    static let id = "breathe"
    static var title: String { t("Breathe", "نفس") }
    static let symbol = "wind"
    static let group = DockWidgetGroup.focus
    static var options: [WidgetOption] {
        [.choice("pattern", t("Pattern", "الگو"), BreathePattern.allCases.map { ($0.rawValue, "\($0.title) (\($0.detail))") }),
         .number("minutes", t("Length (minutes)", "مدت (دقیقه)"), 1...30, 1),
         .toggle("clickStarts", t("Start and stop with a click", "شروع و پایان با کلیک"), true)]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { BreatheFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { BreatheCard(widget: widget) }
    static func pattern(_ widget: PlacedWidget) -> BreathePattern { BreathePattern(rawValue: widget.value("pattern", "box")) ?? .box }
    static func click(_ widget: PlacedWidget) -> Bool {
        guard widget.flag("clickStarts", true) else { return false }
        let session = BreathingSession.shared
        if session.started == nil { session.start(pattern(widget), minutes: widget.number("minutes", 1)) } else { session.stop() }
        return true
    }
}

private struct BreatheBubble: View {
    let open: Double, size: CGFloat
    var body: some View {
        ZStack {
            Circle().fill(.teal.opacity(0.18))
            Circle().fill(.teal.opacity(0.3)).scaleEffect(0.45 + 0.5 * open)
            Circle().fill(.teal.opacity(0.75)).scaleEffect(0.3 + 0.4 * open)
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }
}

private struct BreatheFace: View {
    let widget: PlacedWidget, height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        let session = BreathingSession.shared
        Ticking(every: session.started == nil ? nil : still ? 1 : 1 / 20) { now in
            let moment = session.started.map { session.pattern.moment(max(0, now.timeIntervalSince($0))) }
            if widget.size == .wide {
                WideFace(height: height, name: BreatheWidget.title, title: moment?.text ?? BreatheWidget.title,
                         detail: moment.map { number(Int($0.left.rounded(.up))) } ?? "\(BreatheWidget.pattern(widget).title) · \(t("\(number(Int(widget.number("minutes", 1)))) min", "\(number(Int(widget.number("minutes", 1)))) دقیقه"))") {
                    BreatheBubble(open: moment?.open ?? 0.5, size: height * 0.64)
                }
            } else {
                SmallFace(height: height, name: BreatheWidget.title, value: moment?.text ?? "") {
                    if let moment { BreatheBubble(open: moment.open, size: height * 0.76) } else { FaceSymbol(height: height, name: "wind", tint: .teal) }
                }
            }
        }
    }
}

private struct BreatheCard: View {
    let widget: PlacedWidget
    @State private var pattern: BreathePattern?
    @State private var minutes: Double?
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let session = BreathingSession.shared, chosen = pattern ?? BreatheWidget.pattern(widget), length = minutes ?? widget.number("minutes", 1)
        let lengths = Array(Set([1, 3, 5, length])).sorted()
        WidgetCard(title: BreatheWidget.title, symbol: BreatheWidget.symbol, width: 280) {
            Ticking(every: session.started == nil ? nil : still ? 1 : 1 / 30) { now in
                let moment = session.started.map { session.pattern.moment(max(0, now.timeIntervalSince($0))) }
                ZStack {
                    BreatheBubble(open: moment?.open ?? 0.4, size: 170)
                    if let moment {
                        VStack(spacing: 0) {
                            Text(moment.text).font(.headline)
                            Text(number(Int(moment.left.rounded(.up)))).font(.title2.weight(.semibold)).monospacedDigit()
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            Picker(t("Pattern", "الگو"), selection: Binding(get: { chosen }, set: { pattern = $0 })) {
                ForEach(BreathePattern.allCases) { Text($0.title).tag($0) }
            }
            .wideSegments().disabled(session.started != nil)
            Picker(t("Length", "مدت"), selection: Binding(get: { length }, set: { minutes = $0 })) {
                ForEach(lengths, id: \.self) { Text(t("\(number(Int($0))) min", "\(number(Int($0))) دقیقه")).tag($0) }
            }
            .wideSegments().disabled(session.started != nil)
            Button { if session.started == nil { session.start(chosen, minutes: length) } else { session.stop() } } label: {
                Text(session.started == nil ? t("Start", "شروع") : t("Stop", "پایان")).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
        }
    }
}

// MARK: - Screen Time

enum ScreenTimeWidget: DockWidget {
    static let id = "screenTime"
    #if APPSTORE
    /// Not the name of macOS's own feature, which this one has nothing to do with.
    static let title = "Time in Apps"
    #else
    static var title: String { t("Screen Time", "زمان استفاده") }
    #endif
    static let symbol = "hourglass"
    static let group = DockWidgetGroup.focus
    static var options: [WidgetOption] {
        [.number("apps", t("Apps in the card", "تعداد برنامه‌ها در کارت"), 3...20, 6), .toggle("week", t("The last seven days in the card", "هفت روز گذشته در کارت"), true),
         .number("limit", t("Daily limit in hours, or 0 for none", "سقف روزانه به ساعت، یا ۰ برای هیچ"), 0...24, step: 0.5, 0)]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { ScreenTimeFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { ScreenTimeCard(widget: widget) }
}

private struct ScreenTimeFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let counter = FrontAppTime.shared
        Ticking(every: counter.isOn ? 60 : nil) { now in
            let day = counter.day(now, now: now), total = day.values.reduce(0, +), limit = widget.number("limit", 0) * 3600, over = limit > 0 && total >= limit
            let top = day.max { $0.value < $1.value }?.key
            if widget.size == .wide {
                WideFace(height: height, name: ScreenTimeWidget.title, title: counter.isOn ? SystemFormat.duration(max(60, total)) : ScreenTimeWidget.title,
                         detail: counter.isOn ? top.map(FrontAppTime.name) ?? t("Today", "امروز") : t("Off. Click to turn on", "خاموش؛ برای روشن کردن کلیک کنید"), titleTint: over ? .red : nil) {
                    if let icon = counter.isOn ? top.flatMap(FrontAppTime.icon) : nil { Image(nsImage: icon).resizable().scaledToFit() } else { FaceSymbol(height: height, name: ScreenTimeWidget.symbol, tint: .indigo) }
                }
            } else {
                SmallFace(height: height, name: ScreenTimeWidget.title, value: counter.isOn ? SystemFormat.duration(total) : t("Off", "خاموش")) {
                    if counter.isOn, limit > 0 {
                        FaceRing(height: height, share: total / limit, tint: over ? .red : .indigo) { RingText(height: height, text: WidgetDates.span(total).figure) }
                    } else if counter.isOn {
                        FaceStat(height: height, figure: total < 3600 ? number(Int(total / 60)) : "\(WidgetDates.digits(Int(total) / 3600)):\(WidgetDates.digits(Int(total) / 60 % 60, 2))", caption: total < 3600 ? t("min", "دقیقه") : t("hours", "ساعت"))
                    } else { FaceLabel(height: height, symbol: ScreenTimeWidget.symbol, text: t("Off", "خاموش"), tint: .indigo) }
                }
            }
        }
    }
}

private struct ScreenTimeCard: View {
    let widget: PlacedWidget
    @State private var asksToForget = false
    private struct Use: Identifiable { var id: String, seconds: Double }

    var body: some View {
        let counter = FrontAppTime.shared
        WidgetCard(title: ScreenTimeWidget.title, symbol: ScreenTimeWidget.symbol) {
            if counter.isOn {
                Ticking(every: 60) { now in
                    let day = counter.day(now, now: now), total = day.values.reduce(0, +)
                    let uses = day.map { Use(id: $0.key, seconds: $0.value) }.filter { $0.seconds >= 1 }.sorted { $0.seconds > $1.seconds }.prefix(Int(widget.number("apps", 6)))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(t("Today", "امروز")).font(.caption).foregroundStyle(.secondary)
                        Text(SystemFormat.duration(total)).font(.system(size: 28, weight: .semibold, design: .rounded)).monospacedDigit()
                    }
                    if widget.flag("week", true) { week(now) }
                    CardList(items: Array(uses), limit: 6, rowHeight: 34) { use in
                        HStack(spacing: 8) {
                            if let icon = FrontAppTime.icon(use.id) { Image(nsImage: icon).resizable().frame(width: 22, height: 22) } else { Image(systemName: "app.dashed").frame(width: 22) }
                            Text(FrontAppTime.name(use.id)).font(.callout).lineLimit(1)
                            Spacer(minLength: 6)
                            Text(SystemFormat.duration(use.seconds)).font(.callout).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
                Text(t("Makista’s own count of the app in front while the screen is on and unlocked. It may differ from macOS’s Screen Time.", "شمارش خود مکیستا از برنامهٔ جلویی، وقتی صفحه روشن و باز است. شاید با Screen Time مک فرق کند."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                CardEmpty(symbol: "hourglass", title: t("Counting is off", "شمارش خاموش است"),
                          advice: t("Makista can count how long each app is in front. The count starts now, stays on this Mac, and is separate from macOS’s Screen Time.", "مکیستا می‌تواند بشمارد هر برنامه چقدر جلو بوده است. شمارش از همین حالا شروع می‌شود، روی همین مک می‌ماند و از Screen Time مک جداست.")) {
                    Button(t("Start Counting", "شروع شمارش")) { counter.isOn = true }.buttonStyle(.borderedProminent)
                }
            }
        } accessory: {
            if counter.isOn {
                Menu {
                    Picker(t("Keep for", "نگه داشتن"), selection: Binding(get: { counter.keepsDays }, set: { counter.keepsDays = $0 })) {
                        ForEach([7, 30, 90, 365], id: \.self) { Text(CountdownWidget.dayWord($0)).tag($0) }
                    }
                    Button(t("Erase the Count…", "پاک کردن شمارش…"), role: .destructive) { asksToForget = true }
                    Button(t("Turn Off", "خاموش کردن")) { counter.isOn = false }
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(t("More", "بیشتر"))
            }
        }
        .confirmationDialog(t("Erase the whole count?", "همهٔ شمارش پاک شود؟"), isPresented: $asksToForget) {
            Button(t("Erase", "پاک کردن"), role: .destructive) { counter.forgetAll() }
        } message: { Text(t("This can’t be undone.", "این کار برگشت‌پذیر نیست.")) }
    }

    private func week(_ now: Date) -> some View {
        let days = (0..<7).reversed().map { now.addingTimeInterval(-Double($0) * 86_400) }
        let totals = days.map { FrontAppTime.shared.day($0, now: now).values.reduce(0, +) }, most = max(totals.max() ?? 1, 1)
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(days.indices, id: \.self) { i in
                VStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 3).fill(i == 6 ? Color.indigo : .indigo.opacity(0.4)).frame(height: max(3, 46 * totals[i] / most))
                    Text(WidgetDates.text(days[i], "EEEEE", .current)).font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore).accessibilityLabel(WidgetDates.text(days[i], "EEEE", .current)).accessibilityValue(SystemFormat.duration(totals[i]))
            }
        }
        .frame(height: 66, alignment: .bottom)
    }
}
