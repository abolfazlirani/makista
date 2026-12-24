#if DEBUG
import Foundation
import AppKit
import MakistaKit

@MainActor enum WidgetChecks {
    static var failed = 0, passed = 0
    static func check(_ name: String, _ ok: Bool, _ detail: String = "") { if ok { passed += 1 } else { failed += 1; print("FAIL", name, detail) } }

    static func run() async {
        func calc(_ s: String, _ want: String) {
            let got = (try? CalculatorMath.evaluate(s)).map(CalculatorMath.plain) ?? "error"
            check("calc \(s)", got == want, "\(got) not \(want)")
        }
        func fails(_ s: String, _ p: CalculatorMath.Problem) {
            do { let v = try CalculatorMath.evaluate(s); check("calc \(s)", false, "gave \(v)") } catch { check("calc \(s)", error as? CalculatorMath.Problem == p, "\(error)") }
        }
        calc("1+2*3", "7"); calc("(1+2)*3", "9"); calc("10-4-3", "3"); calc("100/10/2", "5"); calc("0.1+0.2", "0.3"); calc("2*-3", "-6"); calc("-(2+3)", "-5"); calc("--4", "4")
        calc("200+10%", "220"); calc("200-10%", "180"); calc("200*10%", "20"); calc("50%", "0.5"); calc("100+5%*2", "100.1"); calc("200÷50%", "400"); calc("100+10%+10%", "121")
        calc("۱۲+۳", "15"); calc("۱٬۲۰۰٫۵ × ۲", "2401"); calc("٣+٤", "7"); calc("۲۰۰+۱۰٪", "220"); calc("1,200+1", "1201"); calc("۷ − ۱۰", "-3")
        calc("2(3+4)", "14"); calc("(1+2)(3+4)", "21"); calc("(2+3", "5"); calc("7=", "7"); calc("6 : 4", "1.5"); calc(".5+.5", "1"); calc("5.", "5")
        fails("", .unfinished); fails("2+", .unfinished); fails("*2", .unfinished); fails("1/0", .zeroDivision); fails("5/(3-3)", .zeroDivision); fails("()", .unfinished); fails("2)", .unfinished)
        fails("2+a", .unknown("a")); fails("1.2.3", .unknown("1.2.3")); fails("system(1)", .unknown("s")); fails(String(repeating: "(", count: 5000) + "1", .tooLarge); fails(String(repeating: "9", count: 100), .tooLarge)
        fails("9e9", .unknown("e"))
        let en = Locale(identifier: "en"), fa = Locale(identifier: "fa")
        check("format en", CalculatorMath.format(1234.5, locale: en) == "1,234.5", CalculatorMath.format(1234.5, locale: en))
        check("format fa", CalculatorMath.format(1234.5, locale: fa) == "۱٬۲۳۴٫۵", CalculatorMath.format(1234.5, locale: fa))
        for v in ["-1234.5", "0.000001", "987654321.125"] { for l in [en, fa] {
            let d = Decimal(string: v)!, text = CalculatorMath.format(d, locale: l)
            check("result reads back \(v)", (try? CalculatorMath.evaluate(text)) == d, text)
        } }
        for v in ["123456789012345678", "0.00000000012", "-5000000000000000.5"] { for l in [en, fa] {
            let d = Decimal(string: v)!, text = CalculatorMath.entry(d, locale: l)
            check("entry reads back \(v)", (try? CalculatorMath.evaluate(text)) == d, text)
        } }

        // Ids, options, symbols.
        let all = DockWidgets.all
        check("49 kinds", all.count == 49 && Set(all.map { $0.id }).count == 49, "\(all.count)")
        for language in [AppLanguage.english, .persian] {
            Store.shared.settings.language = language
            check("titles differ \(language)", Set(all.map { $0.title }).count == 49)
            for k in all {
                check("lookup \(k.id)", DockWidgets.kind(k.id)?.id == k.id)
                check("symbol \(k.id)", NSImage(systemSymbolName: k.symbol, accessibilityDescription: nil) != nil, k.symbol)
                let options = k.options
                check("options \(k.id)", !options.isEmpty && Set(options.map(\.id)).count == options.count, "\(options.count)")
                for o in options {
                    switch o.control {
                    case .choice(let c): check("choice \(k.id).\(o.id)", c.contains { $0.value == o.initial } && Set(c.map(\.value)).count == c.count)
                    case .number(let r, _): check("number \(k.id).\(o.id)", Double(o.initial).map(r.contains) == true)
                    default: break
                    }
                }
            }
        }
        check("symbols differ", Set(all.map { $0.symbol }).count == 49, "\(Dictionary(grouping: all, by: { $0.symbol }).filter { $1.count > 1 }.map { "\($0): \($1.map { $0.id })" })")
        check("unknown kind", DockWidgets.kind("nope") == nil)

        // Files from another version.
        func decode<T: Decodable>(_ t: T.Type, _ s: String) -> T? { try? JSONDecoder().decode(t, from: Data(s.utf8)) }
        let pomo = decode(PomodoroClock.Saved.self, #"{"phase":"nap","rounds":2,"plan":{"focus":50,"rounds":"x"},"days":{"2026-12-24":3}}"#)
        check("pomodoro file", pomo?.phase == .focus && pomo?.rounds == 2 && pomo?.plan.focus == 50 && pomo?.plan.rounds == 4 && pomo?.days.count == 1)
        check("app time file", decode(FrontAppTime.Saved.self, #"{"isOn":true,"keepsDays":"a"}"#).map { $0.isOn && $0.keepsDays == 30 } == true)
        check("memory file", decode(WidgetMemory.Saved.self, #"{"cities":["x"],"units":5}"#)?.cities == ["x"])

        // A stretch over midnight is cut in two.
        let cal = Calendar.current, midnight = cal.startOfDay(for: .now)
        let parts = FrontAppTime.split(from: midnight.addingTimeInterval(-600), to: midnight.addingTimeInterval(300))
        check("midnight", parts.count == 2 && parts[0].seconds == 600 && parts[1].seconds == 300)

        // Dictionary, on this Mac's own ones.
        if let d = await WordLookup.definition("apple") { let p = WordLookup.paragraphs(d); print("apple:", p.count, "paragraphs"); for l in p.prefix(6) { print("  |", l.prefix(110)) } } else { print("NOTE no dictionary answered") }
        check("nonsense word", await WordLookup.definition("qxzvkjw") == nil)
        check("direction", WordLookup.isLeftToRight("apple") && !WordLookup.isLeftToRight("سیب"))

        // Calendars by copy.
        let day = Date(timeIntervalSince1970: 1_766_577_600) // 24 December 2025, noon in UTC
        Store.shared.settings.language = .persian
        for c in ["persian", "gregorian", "hijri"] { print("fa", c, WidgetDates.text(day, "dMMMMy", WidgetDates.calendar(PlacedWidget(kind: "clock", options: ["calendar": c])))) }
        check("persian calendar", WidgetDates.text(day, "dMMMMy", WidgetDates.calendar(PlacedWidget(kind: "clock", options: ["calendar": "persian"]))).contains("دی"))
        check("the Mac's own calendar in Persian too", WidgetDates.calendar(PlacedWidget(kind: "clock")).identifier == Calendar.current.identifier)
        for f in ["EEEEdMMMM", "EEEd", "EEEdMMMMy", "LLLL", "y", "EEEEE", "EEEEdMMMMyHHmmss"] { print("fa", f, WidgetDates.text(day, f, WidgetDates.calendar(PlacedWidget(kind: "clock")))) }
        Store.shared.settings.language = .english
        for c in ["persian", "gregorian", "hijri"] { print("en", c, WidgetDates.text(day, "dMMMMy", WidgetDates.calendar(PlacedWidget(kind: "clock", options: ["calendar": c])))) }
        // Converter units exist and a secret is as long as asked.
        for k in ConvertKind.allCases { check("units \(k)", ConverterWidget.units(k).map { $0.from.id != $0.to.id } == true) }
        // Clicks that touch only Makista's own state, in the temporary folder.
        let shared = SharedStore.shared
        shared.timers = []; shared.stopwatch = .init()
        let timer = PlacedWidget(kind: "timer", options: ["quick": "7"])
        check("timer click starts", TimerWidget.click(timer) && shared.timers.count == 1 && abs((shared.timers.first?.remaining(at: .now) ?? 0) - 420) < 2)
        check("timer click pauses", TimerWidget.click(timer) && shared.timers.first?.isPaused == true)
        check("timer click off", !TimerWidget.click(PlacedWidget(kind: "timer", options: ["clickStarts": "false"])))
        check("stopwatch click", StopwatchWidget.click(PlacedWidget(kind: "stopwatch")) && shared.stopwatch.isRunning)
        let counter = PlacedWidget(kind: "counter", options: ["step": "5"]), other = PlacedWidget(kind: "counter")
        _ = CounterWidget.click(counter); _ = CounterWidget.click(counter); _ = CounterWidget.click(other)
        check("counters are apart", CounterWidget.count(counter) == 10 && CounterWidget.count(other) == 1)
        let pomodoro = PlacedWidget(kind: "pomodoro", options: ["focus": "50", "rounds": "2"]), clock = PomodoroClock.shared, plan = PomodoroWidget.plan(pomodoro)
        clock.reset()
        check("pomodoro starts", PomodoroWidget.click(pomodoro) && abs((clock.timer?.duration ?? 0) - 3000) < 1 && TimerWidget.timers.count == 1)
        clock.skip(plan); check("then a short break", clock.saved.phase == .short && clock.timer != nil)
        clock.skip(plan); clock.skip(plan); check("a long one after two rounds", clock.saved.phase == .long)
        clock.skip(plan); check("and focus again", clock.saved.phase == .focus && clock.saved.rounds == 0)
        clock.reset(); check("reset leaves no timer", clock.timer == nil && shared.timers.count == 1)
        var asked = ""
        DockProfileLink.shared.profiles = [.init(id: "a", name: "A", symbol: "house"), .init(id: "b", name: "B", symbol: "star")]; DockProfileLink.shared.current = "b"
        DockProfileLink.shared.select = { asked = $0 }
        check("profile click goes round", ProfileWidget.click(PlacedWidget(kind: "profile")) && asked == "a")
        for id in ["generator", "textTools", "qrCode", "dictionary", "converter", "shelf", "calculator", "devServers", "git", "mirror", "todo"] {
            check("\(id) opens its card", DockWidgets.kind(id)?.click(PlacedWidget(kind: id)) == false)
        }
        reviewed()
        await clipboard()
        await gitHub()
        print("CHECKS passed \(passed), failed \(failed)")
    }

    /// Faults found in review, none of which may come back.
    private static func reviewed() {
        let en = Locale(identifier: "en"), fa = Locale(identifier: "fa")
        func parse(_ s: String, _ want: Double?, persian: Bool = false) { let got = ConvertKind.parse(s, slashIsPoint: persian); check("parse \(s) \(persian)", got == want, "\(String(describing: got))") }
        parse("3/4", 0.75); parse("-3/4", -0.75); parse("3/4", 3.4, persian: true); parse("۳/۴", 3.4); parse("1/0", nil); parse("1/2/3", nil); parse("1/2/3", nil, persian: true); parse("1 1/2", nil); parse("3/", nil)
        parse("2,5", 2.5); parse("-0,125", -0.125); parse("1,200", 1200); parse("-1,200.5", -1200.5); parse("1,200,000", 1_200_000); parse("1,00,000", 100_000); parse("1.234,5", nil); parse("1,5e3", 1500); parse("۱٬۲۰۰٫۵", 1200.5); parse("۲،۵", 2.5); parse(",", nil)
        func sum(_ s: String, _ want: String) { let got = (try? CalculatorMath.evaluate(s)).map(CalculatorMath.plain) ?? "error"; check("sum \(s)", got == want, got) }
        sum("1,5*2", "3"); sum("1,200*2", "2400"); sum("1,00,000+1", "100001"); sum("0,125*8", "1"); sum("1.234,5", "error"); sum("3/4", "0.75")
        for l in [en, fa] {
            let ten = CalculatorMath.entry(10_000, locale: l)
            check("a digit after a long result", (try? CalculatorMath.evaluate(ten + "5")) == 100_005 && (try? CalculatorMath.evaluate(String(CalculatorMath.entry(1200, locale: l).dropLast()))) == 120, ten)
            let state = CalculatorState(); state.put((try? CalculatorMath.evaluate("100/3")) ?? 0, l)
            state.put((try? CalculatorMath.evaluate(state.text + "*3", exact: state.exact)) ?? 0, l)
            check("a third times three less 100 is nothing", (try? CalculatorMath.evaluate(state.text + "-100", exact: state.exact)) == 0, state.text)
            let third = try! CalculatorMath.evaluate("100/3"), shown = CalculatorMath.entry(third, locale: l), exact = (text: shown, value: third)
            func on(_ rest: String) -> String { (try? CalculatorMath.evaluate(shown + rest, exact: exact)).map { CalculatorMath.format($0, locale: en) } ?? "error" }
            check("exact result", on("*3") == "100" && on("") == "33.3333333333" && on("(3)") == "100", on("*3"))
            check("a digit after it starts afresh", on("9*3") == "100.0000000002", on("9*3"))
            let typed = try? CalculatorMath.evaluate(shown + "9", exact: exact)
            check("typed on", typed == Decimal(string: "33.33333333339"), "\(String(describing: typed))")
            check("edited inside", (try? CalculatorMath.evaluate(String(shown.dropLast()) + "*3", exact: exact)) == Decimal(string: "99.999999999"))
        }
        let small = try! CalculatorMath.evaluate("1/800000000")
        check("small result", CalculatorMath.format(small, locale: en) == "0.00000000125", CalculatorMath.format(small, locale: en))
        check("negative result goes on", (try? CalculatorMath.evaluate("-5+7", exact: (text: "-5", value: -5))) == 2)

        // A day stays the same day in every time zone.
        let zones = ["Asia/Kathmandu", "Europe/Berlin", "Pacific/Honolulu", "Pacific/Kiritimati", "America/Los_Angeles", "UTC"].compactMap(TimeZone.init(identifier:))
        func date(_ zone: TimeZone, _ hour: Int, _ minute: Int) -> Date { var c = Calendar(identifier: .gregorian); c.timeZone = zone; return c.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: hour, minute: minute))! }
        for from in zones { for (h, m) in [(0, 20), (12, 0), (23, 50)] {
            let kept = Countdown(title: "", date: Countdown.stored(date(from, h, m), in: from))
            for to in zones { check("day \(from.identifier) \(h) \(to.identifier)", kept.day(in: to) == date(to, 12, 0), "\(kept.day(in: to))") }
        } }
        let old = Date(timeIntervalSinceReferenceDate: 800_000_000.25)
        check("older countdowns stay", Countdown(title: "", date: old).day() == old)

        // Up Next always covers tomorrow.
        let noon = Date(timeIntervalSince1970: 1_766_577_600)
        for days in [0, 1, 2, 500] {
            let r = CalendarData.range(ahead: days, from: noon), covered = Calendar.current.dateComponents([.day], from: r.start, to: r.end).day
            check("range \(days)", covered == min(max(days, 1), 60) + 1 && r.start <= noon, "\(covered ?? 0)")
        }
        check("saved sources", DataSettings.decode(Data(#"{"calendars":{"lookAheadDays":2},"clipboard":{"isOn":true}}"#.utf8)).map { $0.calendars.lookAheadDays == 2 && $0.clipboard.isOn && !$0.clipboard.readsUnasked } == true)

        func ahead(_ minutes: Double) -> String { let a = WidgetDates.ahead(minutes * 60); return a.figure + " " + a.unit }
        for (m, want) in [(45.0, "45 min"), (59.5, "1:00 hr"), (89, "1:29 hr"), (91, "1:31 hr"), (-3, "0 min"), (47 * 60, "47:00 hr"), (71 * 60, "2 days")] { check("ahead \(m)", ahead(m) == want, ahead(m)) }

        typealias V = SystemVolumes
        check("room", V.room(blocks: 1000, available: 400, size: 4096) == (4_096_000, 1_638_400))
        check("no limit", V.room(blocks: .max, available: .max, size: 4096) == (0, 0) && V.room(blocks: 1 << 52, available: 1, size: 4096) == (0, 4096) && V.room(blocks: 1 << 51, available: 0, size: 4096) == (0, 0))
        check("over quota", V.room(blocks: 1000, available: UInt64(bitPattern: -5), size: 4096) == (4_096_000, 0))

        // Only the Mac's own missing connection is no news about a server.
        func problem(_ code: URLError.Code, _ online: Bool) -> DataProblem? { EndpointCheck.problem(URLError(code), isOnline: online) }
        check("mac offline", problem(.notConnectedToInternet, true) == nil && problem(.dataNotAllowed, true) == nil && problem(.networkConnectionLost, false) == nil)
        check("server down", problem(.networkConnectionLost, true) == .noAnswer && problem(.cannotConnectToHost, false) == .noAnswer && problem(.timedOut, true) == .timedOut)

        let song = PlayingTrack(player: .music, state: .playing, title: "", artist: "", album: "", duration: 200, position: 10, sampled: noon, trackID: "a")
        check("place as expected", song.moved(to: 15.4, at: noon.addingTimeInterval(5)) == nil && song.moved(to: 200, at: noon.addingTimeInterval(900)) == nil)
        check("place moved", song.moved(to: 90, at: noon.addingTimeInterval(5))?.position(at: noon.addingTimeInterval(7)) == 92)
    }

    /// On clipboards of its own, never the user's.
    private static func clipboard() async {
        let board = NSPasteboard.withUniqueName(), other = NSPasteboard.withUniqueName()
        WidgetClipboard.board = board; WidgetClipboard.secretLife = .milliseconds(300)
        defer { WidgetClipboard.board = .general; WidgetClipboard.secretLife = .seconds(60); board.releaseGlobally(); other.releaseGlobally() }
        WidgetClipboard.copy("secret-1", isSecret: true)
        check("secret copied and marked", board.string(forType: .string) == "secret-1" && board.types?.contains { $0.rawValue == "org.nspasteboard.ConcealedType" } == true)
        try? await Task.sleep(for: .milliseconds(700))
        check("secret gone after its time", board.string(forType: .string) == nil)
        WidgetClipboard.copy("secret-2", isSecret: true); WidgetClipboard.forgetSecret()
        check("secret gone at quit", board.string(forType: .string) == nil)
        WidgetClipboard.copy("secret-3", isSecret: true)
        board.clearContents(); board.setString("from elsewhere", forType: .string)
        WidgetClipboard.forgetSecret()
        check("a later copy stays", board.string(forType: .string) == "from elsewhere")
        WidgetClipboard.copy("secret-4", isSecret: true); WidgetClipboard.copy("plain")
        WidgetClipboard.forgetSecret(); try? await Task.sleep(for: .milliseconds(500))
        check("plain text stays", board.string(forType: .string) == "plain")

        guard #available(macOS 15.4, *) else { return }
        check("access", ClipboardData.blocked(.default, readsUnasked: false) == .needsFirstRead && ClipboardData.blocked(.default, readsUnasked: true) == nil
              && ClipboardData.blocked(.alwaysAllow, readsUnasked: false) == nil && ClipboardData.blocked(.ask, readsUnasked: true) == .needsAllowing && ClipboardData.blocked(.alwaysDeny, readsUnasked: true) == .refused)
        let data = ClipboardData(board: other)
        data.turnOn()
        check("history on", data.access == .working, "\(data.access), \(other.accessBehavior.rawValue)")
        other.clearContents(); other.setString("made up", forType: .string)
        try? await Task.sleep(for: .milliseconds(1300))
        check("history keeps a copy", data.items.first?.text == "made up", "\(data.items.count)")
        data.turnOff()
    }

    /// With a made-up `gh` that answers from a file. Nothing is sent.
    private static func gitHub() async {
        let folder = Store.folder.appending(path: "Fake", directoryHint: .isDirectory), tool = folder.appending(path: "gh"), data = GitHubData.shared
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func answer(_ total: Int?) {
            let script = total.map { #"echo '{"data":{"viewer":{"login":"a","contributionsCollection":{"contributionCalendar":{"totalContributions":\#($0),"weeks":[]}}}}}'"# } ?? "echo 'error connecting to api.github.com' >&2; exit 1"
            try? Data("#!/bin/sh\n\(script)\n".utf8).write(to: tool)
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path(percentEncoded: false))
        }
        // macOS takes a moment over a program it hasn't seen before.
        func wait(_ done: () -> Bool) async { for _ in 0..<60 where !done() { try? await Task.sleep(for: .milliseconds(100)) } }
        answer(nil)
        DataStore.shared.settings.gitHub.toolPath = tool.path(percentEncoded: false); DataStore.shared.settings.gitHub.isOn = true
        let watching = Task { await data.watch(.contributions) }
        await wait { data.contributions.problem == .offline }
        check("offline from the start", data.contributions.problem == .offline, "\(data.contributions)")
        answer(5); OnlineWatch.shared.take(true)
        await wait { data.contributions.value?.total == 5 }
        check("read once online", data.contributions.value?.total == 5, "\(data.contributions)")
        answer(nil); await data.refresh(.contributions)
        check("offline keeps what was there", data.contributions.value?.total == 5)
        answer(6); OnlineWatch.shared.take(true)
        await wait { data.contributions.value?.total == 6 }
        check("and reads again after it", data.contributions.value?.total == 6)
        watching.cancel()
        DataStore.shared.settings.gitHub = .init()
    }
}
#endif
