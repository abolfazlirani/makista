#if DEBUG
import AppKit
import EventKit
import MakistaKit
import SwiftUI

/// A made-up place in a made-up menu bar.
@MainActor final class PaperSlot: MenuBarSlot {
    /// From the left end to the right, as macOS keeps them: a new one goes to the left unless its place is known.
    static var bar: [PaperSlot] = []
    static var places: [UUID: Double] = [:]
    static var barWidth = 1600.0, made = 0
    static var others = 300.0
    /// Whether macOS saves where a new one landed. It doesn't always.
    static var saves = true
    /// Really draws each picture, to learn what that costs.
    static var draws = false
    static func reset() { bar = []; places = [:]; made = 0; others = 300; saves = true }
    let id: UUID
    var touched: (MenuBarTouch) -> Void = { _ in }
    var opensPanel = true, holdDuration = 0.6
    private(set) var picture = MenuBarPicture(), title = "", sentence = "", draws = 0, closings = 0
    init(id: UUID) {
        self.id = id
        Self.made += 1
        if let place = Self.places[id] { let i = Self.bar.firstIndex { (Self.places[$0.id] ?? .infinity) < place } ?? Self.bar.count; Self.bar.insert(self, at: i) }
        else { if Self.saves { Self.places[id] = (Self.places.values.max() ?? 0) + 40 }; Self.bar.insert(self, at: 0) }
    }
    var frame: CGRect? {
        guard let i = Self.bar.firstIndex(where: { $0 === self }) else { return nil }
        let right = Self.bar[(i + 1)...].reduce(Self.others) { $0 + Double($1.picture.width) + 8 }
        return CGRect(x: Self.barWidth - right - picture.width - 8, y: 970, width: picture.width + 8, height: 30)
    }
    func draw(_ picture: MenuBarPicture, title: String, sentence: String, tip: String?) { self.picture = picture; self.title = title; self.sentence = sentence; draws += 1; if Self.draws { _ = picture.image().cgImage(forProposedRect: nil, context: nil, hints: nil) } }
    func panelClosed() { closings += 1 }
    func show(_ menu: NSMenu) {}
    func remove() { Self.bar.removeAll { $0 === self } }
}

/// Checks the menu bar module without putting anything in the menu bar, and draws it off the screen.
/// `Makista --snapshot <folder> --menubar logic|cost|faces|panels|page`
@MainActor enum MenuBarCheck {
    static var failures = 0
    static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        print((ok ? "PASS " : "FAIL ") + name + (ok ? "" : " — " + detail())); fflush(stdout)
        if !ok { failures += 1 }
    }
    static func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }

    static func run(_ part: String, _ folder: String) async {
        Task { try? await Task.sleep(for: .seconds(150)); print("FAIL took too long"); fflush(stdout); exit(2) }
        let dir = URL(filePath: folder)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard Store.testFolder != nil else { check("runs in a folder of its own", false); return }
        switch part {
        case "logic":
            Store.shared.settings.language = .english
            settingsHold(); kinds(); levels(); lists(); rooms(); order(); daylight(); month(); weeks(); echo(); chip(); pictures(); faces(); escape()
            await controller(); await places(saved: true); await places(saved: false); await unseen(); await drives(); await ejects()
        case "cost": await cost()
        case "faces": await drawFaces(dir)
        case "panels": await drawPanels(dir)
        default: await drawPages(dir)
        }
        print("DONE, \(failures) failed")
    }

    // MARK: Settings

    private static func decode(_ text: String) -> MenuBarSettings? { try? JSONDecoder().decode(MenuBarSettings.self, from: Data(text.utf8)) }

    private static func settingsHold() {
        let fresh = MenuBarSettings()
        check("off at first, with three items", !fresh.enabled && fresh.items.flatMap(\.parts).map(\.kind) == [.overview, .cpu, .memory])
        check("nothing saved gives the usual", decode("{}") == fresh)
        var s = fresh
        s.enabled = true; s.textSize = 13.5; s.overflow = .leaveOut; s.warnColor = SharedColor(red: 0, green: 1, blue: 0)
        for kind in MenuBarKind.allCases { s.add(kind) }
        s.items[0].parts.append(MenuBarPart(kind: .cpu)); s.items[0].join = .stack; s.items[0].name = "Mine"; s.items[0].click = .app; s.items[0].app = "com.example"
        s.items[1].parts[0].options = ["metric": "free"]; s.items[1].parts[0].warnAt = 40; s.items[1].parts[0].paint = .always; s.items[1].parts[0].tint = s.warnColor; s.items[1].parts[0].shows = .warning
        let back = (try? JSONEncoder().encode(s)).flatMap { try? JSONDecoder().decode(MenuBarSettings.self, from: $0) }
        check("everything survives saving", back == s)
        let odd = decode(#"{"enabled":true,"textSize":900,"limit":-4,"holdDuration":"x","items":[{"parts":[{"kind":"cpu","style":"nope","warnAt":"high"},{"kind":"later"}]},{"parts":[{"kind":"later"}]},7,{"parts":[]},{"isOn":false,"parts":[{"kind":"network","style":"ring"}]}]}"#)
        check("bad values cost only themselves", odd?.enabled == true && odd?.textSize == 15 && odd?.limit == 0.1 && odd?.holdDuration == 0.6 && odd?.items.count == 2 && odd?.items[0].parts.count == 1 && odd?.items[0].parts[0].style == nil, "\(String(describing: odd?.items))")
        check("a style the reading can’t have is dropped", odd?.items.last?.parts[0].style == nil && odd?.items.last?.isOn == false)
        let id = UUID().uuidString, twins = decode("{\"items\":[{\"id\":\"\(id)\",\"parts\":[{\"id\":\"\(id)\",\"kind\":\"cpu\"}]},{\"id\":\"\(id)\",\"parts\":[{\"kind\":\"cpu\"}]}]}")
        let ids = twins.map { $0.items.map(\.id) + $0.items.flatMap(\.parts).map(\.id) } ?? []
        check("no two share an id", ids.count == 4 && Set(ids).count == 4)
        check("an emptied list stays empty", decode(#"{"items":[]}"#)?.items.isEmpty == true)
    }

    private static func kinds() {
        check("33 kinds, each in one group", MenuBarKind.allCases.count == 33 && MenuBarGroup.allCases.flatMap(\.kinds).count == 33 && Set(MenuBarGroup.allCases.flatMap(\.kinds)).count == 33)
        for language in [AppLanguage.english, .persian] {
            Store.shared.settings.language = language
            for kind in MenuBarKind.allCases {
                let part = MenuBarPart(kind: kind), options = kind.options
                var wrong: [String] = []
                if !kind.styles.contains(kind.style) { wrong.append("style") }
                if NSImage(systemSymbolName: kind.symbol, accessibilityDescription: nil) == nil { wrong.append("symbol \(kind.symbol)") }
                if Set(options.map(\.id)).count != options.count { wrong.append("options twice") }
                if kind.title.isEmpty || kind.title == kind.rawValue || kind.short.count > 12 { wrong.append("name \(kind.short)") }
                if language == .persian, kind != .vpn, !kind.title.unicodeScalars.contains(where: { (0x0600...0x06FF).contains($0.value) }) { wrong.append("not Persian: \(kind.title)") }
                for option in options { if case .choice(let choices) = option.control, !choices.contains(where: { $0.value == option.initial }) { wrong.append("\(option.id) starts with nothing") } }
                if let m = kind.measure, !m.range.contains(m.warn) || !m.range.contains(m.alarm) || (m.isLowBad ? m.alarm > m.warn : m.alarm < m.warn) { wrong.append("levels") }
                if kind.widget == nil, ![.memory, .sensors, .ping, .vpn, .wifi, .uptime, .deviceBatteries, .reminders, .eject, .sunMoon, .date].contains(kind) { wrong.append("no card") }
                if kind.actsAtOnce, kind.act == nil { wrong.append("no act") }
                if MenuBarFaces.face(part, .now).sentence.isEmpty { wrong.append("says nothing") }
                check("\(kind) \(language)", wrong.isEmpty, wrong.joined(separator: ", "))
            }
        }
        Store.shared.settings.language = .english
        let missing = MenuBarSymbolPicker.choices.filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
        check("every offered symbol exists", missing.isEmpty && Set(MenuBarSymbolPicker.choices).count == MenuBarSymbolPicker.choices.count, missing.joined(separator: ", "))
    }

    private static func levels() {
        let high = MenuBarKind.cpu.measure, low = MenuBarKind.battery.measure, wifi = MenuBarKind.wifi.measure
        check("high is bad for a processor", high?.level(79, warn: nil, alarm: nil) == .normal && high?.level(80, warn: nil, alarm: nil) == .warn && high?.level(96, warn: nil, alarm: nil) == .alarm)
        check("low is bad for a battery", low?.level(50, warn: nil, alarm: nil) == .normal && low?.level(15, warn: nil, alarm: nil) == .warn && low?.level(4, warn: nil, alarm: nil) == .alarm)
        var overview = MenuBarPart(kind: .overview); overview.warnAt = 70
        func bar(_ kind: MenuBarKind, _ share: Double, _ free: Int64? = nil) -> MenuBarLevel { MenuBarFaces.overviewLevel(kind, share, free: free, overview) }
        check("the overview judges memory and the disk as their own items do", bar(.memory, 0.82) == .normal && bar(.memory, 0.86) == .warn && bar(.disk, 0.82, 44_000_000_000) == .normal && bar(.disk, 0.5, 4_000_000_000) == .alarm)
        check("and the processor by its own levels", bar(.cpu, 0.72) == .warn && bar(.gpu, 0.69) == .normal && bar(.battery, 1) == .normal)
        check("own levels count", high?.level(50, warn: 40, alarm: 60) == .warn && wifi?.level(-85, warn: nil, alarm: nil) == .alarm)
    }

    private static func lists() {
        var s = MenuBarSettings()
        let ids = s.items.map(\.id), parts = s.items.flatMap(\.parts).map(\.id)
        s.combine(ids[0], into: ids[1])
        check("combining keeps the order", s.items.map(\.id) == [ids[1], ids[2]] && s.items[0].parts.map(\.id) == [parts[0], parts[1]])
        s.combine(ids[2], into: ids[1])
        check("also from the other side", s.items.count == 1 && s.items[0].parts.map(\.id) == parts)
        check("a combined item opens its panel", s.items[0].action == .panel)
        let out = s.takeOut(parts[1])
        check("one can leave", s.items.count == 2 && s.items[0].id == out && s.items[1].parts.map(\.id) == [parts[0], parts[2]])
        s.takeApart(ids[1])
        check("all can leave", s.items.count == 3 && !s.items.contains(where: \.isCombined) && Set(s.items.flatMap(\.parts).map(\.id)) == Set(parts) && Set(s.items.map(\.id)).count == 3)
        s.combine(ids[1], into: ids[1])
        check("not with itself", s.items.count == 3)
        var tool = MenuBarItem(.stopwatch)
        check("a stopwatch acts at once, a processor doesn’t", tool.action == .act && MenuBarItem(.cpu).action == .panel)
        tool.click = .app
        check("no app chosen opens the panel", tool.action == .panel)
        var cpu = MenuBarItem(.cpu); cpu.click = .act
        check("nothing to do opens the panel", cpu.action == .panel)
    }

    // MARK: Room and order

    private static func rooms() {
        var s = MenuBarSettings(); s.limit = 0.5; s.menuRoom = 0.4
        let plain = MenuBarScreen(start: 0, width: 1000), notch = MenuBarScreen(start: 0, width: 1000, notchEnd: 600)
        check("the share is the most", MenuBarRoom.of(plain, s, free: nil).most == 500)
        check("a notch leaves only its right side", MenuBarRoom.of(notch, s, free: nil).most == 400 && MenuBarRoom.of(notch, s, free: nil).hasNotch)
        check("free room counts", MenuBarRoom.free(plain, s, own: 200, leftmost: 500) == 300 && MenuBarRoom.of(plain, s, free: 300).most == 300)
        check("past the border there is less", MenuBarRoom.free(plain, s, own: 200, leftmost: 350) == 150)
        check("unknown without items, and in a mirrored bar", MenuBarRoom.free(plain, s, own: 0, leftmost: 500) == nil && MenuBarRoom.free(MenuBarScreen(isMirrored: true), s, own: 200, leftmost: 500) == nil)
        check("never below nothing", MenuBarRoom.of(plain, s, free: -90).most == 0)
        let ids = (0..<4).map { _ in UUID() }, widths = zip(ids, [50.0, 60, 70, 80]).map { (id: $0, width: $1) }
        let all = MenuBarRoom.plan(widths, most: 260, more: 30, shown: [])
        check("all fit", all.shown.count == 4 && all.waiting.isEmpty)
        let some = MenuBarRoom.plan(widths, most: 240, more: 30, shown: [])
        check("the far end waits, with room for the symbol", some.shown == Set(ids[1...].filter { $0 != ids[1] }) || some.shown == Set(ids[1...]) , "\(some.shown.count)")
        let sum = widths.filter { some.shown.contains($0.id) }.reduce(0) { $0 + $1.width }
        check("never more than allowed", sum + 30 <= 240 && some.shown.contains(ids[3]))
        let out = MenuBarRoom.plan(widths, most: 262, more: nil, shown: Set(ids[1...]))
        check("it comes back only with room to spare", out.waiting == [ids[0]] && MenuBarRoom.plan(widths, most: 275, more: nil, shown: Set(ids[1...])).waiting.isEmpty)
        check("nothing without room", MenuBarRoom.plan(widths, most: 0, more: 30, shown: Set(ids)).shown.isEmpty)
        let holds = MenuBarScreen(start: 0, width: 1000)
        check("a place off the bar isn’t believed", !holds.holds(CGRect(x: 0, y: -22, width: 40, height: 22), top: 900) && holds.holds(CGRect(x: 700, y: 870, width: 40, height: 30), top: 900))
        let panel = MenuBarPanels.frame(CGSize(width: 300, height: 200), under: CGRect(x: 980, y: 870, width: 30, height: 30), in: CGRect(x: 0, y: 0, width: 1000, height: 870))
        check("a panel stays on the screen", panel.insetBy(dx: 16, dy: 16) == CGRect(x: 692, y: 664, width: 300, height: 200), "\(panel)")
    }

    private static func order() {
        let ids = (0..<3).map { _ in UUID() }
        check("places are dealt in the new order", MenuBarPositions.dealt([ids[2], ids[0], ids[1]], [ids[0]: 300, ids[1]: 200, ids[2]: 100]) == [ids[2]: 300, ids[0]: 200, ids[1]: 100])
        check("one that is new goes between its neighbors", MenuBarPositions.dealt(ids, [ids[0]: 300, ids[2]: 200]) == [ids[0]: 300, ids[1]: 250, ids[2]: 200] && MenuBarPositions.dealt(ids, [ids[0]: 300, ids[1]: 200]) == [ids[0]: 300, ids[1]: 200, ids[2]: 199])
        check("or to the far end, where macOS puts it", MenuBarPositions.dealt(ids, [ids[1]: 300, ids[2]: 200]) == [ids[1]: 300, ids[2]: 200])
        check("with two at one place all start anew", MenuBarPositions.dealt(ids, [ids[0]: 300, ids[1]: 300]).isEmpty && MenuBarPositions.dealt(ids, [:]).isEmpty)
        check("places out of order are noticed", MenuBarPositions.areInOrder([nil, nil, 30, 20], isMirrored: false) && !MenuBarPositions.areInOrder([30, nil, 20], isMirrored: false) && !MenuBarPositions.areInOrder([20, 30, 10], isMirrored: false) && MenuBarPositions.areInOrder([10, 20, 30], isMirrored: true) && !MenuBarPositions.areInOrder([10, 30, 20], isMirrored: true))
        var items = ids.map { MenuBarItem(id: $0, [MenuBarPart(kind: .cpu)]) }
        items.insert(MenuBarItem(.eject), at: 1)
        let frames = [ids[0]: CGRect(x: 90, y: 0, width: 9, height: 9), ids[1]: CGRect(x: 10, y: 0, width: 9, height: 9), ids[2]: CGRect(x: 50, y: 0, width: 9, height: 9)]
        check("the list follows a drag", MenuBarController.ordered(items, frames)?.map(\.id) == [ids[1], items[1].id, ids[2], ids[0]])
        check("and not when nothing moved", MenuBarController.ordered(MenuBarController.ordered(items, frames) ?? [], frames) == nil)
        check("mirrored it is the other way", MenuBarController.ordered(items, frames, isMirrored: true)?.map(\.id) == [ids[0], items[1].id, ids[2], ids[1]])
    }

    // MARK: Time

    private static func daylight() {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Europe/Istanbul") ?? .gmt
        func at(_ hour: Int, _ minute: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: hour, minute: minute)) ?? .now }
        var part = MenuBarPart(kind: .appearance)
        check("no schedule, no change", MenuBarDaylight.last(part, at(12), place: nil) == nil)
        part.options = ["schedule": "hours"]
        let noon = MenuBarDaylight.last(part, at(12), place: nil, calendar: calendar), night = MenuBarDaylight.last(part, at(3), place: nil, calendar: calendar)
        check("light since seven at noon", noon?.dark == false && noon?.since == at(7))
        check("dark since last evening at three", night?.dark == true && night?.since == at(19).addingTimeInterval(-86_400))
        part.options = ["schedule": "sun"]
        let istanbul = SunPlace.cities.first { $0.id == "IstanbulEurope/Istanbul" }
        let day = MenuBarDaylight.last(part, at(12), place: istanbul), evening = MenuBarDaylight.last(part, at(18), place: istanbul)
        check("by the sun of Istanbul", istanbul != nil && day?.dark == false && evening?.dark == true && abs(day?.since.timeIntervalSince(at(8, 25)) ?? 9e9) < 300 && abs(evening?.since.timeIntervalSince(at(17, 39)) ?? 9e9) < 300, "\(String(describing: day)) \(String(describing: evening))")
        check("not without a place", MenuBarDaylight.last(part, at(12), place: nil) == nil)
        part.options = ["schedule": "hours", "lightAt": "8", "darkAt": "8"]
        check("not when both hours are the same", MenuBarDaylight.last(part, at(12), place: nil) == nil)
    }

    private static func month() {
        var part = MenuBarPart(kind: .date); part.options = ["calendar": "persian", "weekStart": "2"]
        let calendar = MenuBarDates.calendar(part), date = Date(timeIntervalSince1970: 1_798_070_400)
        let weeks = MenuBarDates.month(date, calendar), days = weeks.flatMap(\.days).filter(\.isInMonth)
        check("a Persian month whole", days.map(\.number) == Array(1...30) && weeks.allSatisfy { $0.days.count == 7 && calendar.component(.weekday, from: $0.days[0].date) == 2 }, "\(days.map(\.number)) \(weeks.map { $0.days.count })")
        part.options = ["calendar": "gregorian", "weekStart": "2", "week": "true", "format": "EEEdMMM"]
        let g = MenuBarDates.month(date, MenuBarDates.calendar(part))
        check("a Gregorian month from Monday", g.flatMap(\.days).filter(\.isInMonth).count == 31 && MenuBarDates.calendar(part).component(.weekday, from: g[0].days[0].date) == 2)
        check("week number and date", MenuBarDates.text(date, part).contains("W") && MenuBarDates.text(date, part).contains("24"), MenuBarDates.text(date, part))
    }

    /// Around New Year the regions count weeks differently, whatever language Makista speaks.
    private static func weeks() {
        var german = Calendar(identifier: .gregorian), american = german
        german.locale = Locale(identifier: "de_DE"); american.locale = Locale(identifier: "en_US")
        func week(_ start: String, _ mac: Calendar) -> Int {
            var part = MenuBarPart(kind: .date); part.options = ["calendar": "gregorian", "weekStart": start]
            let calendar = MenuBarDates.calendar(part, mac: mac)
            return calendar.date(from: DateComponents(year: 2027, month: 3, day: 10, hour: 12)).map { calendar.component(.weekOfYear, from: $0) } ?? 0
        }
        check("10 March 2027 is in week 10 in Germany", week("auto", german) == 10, "\(week("auto", german))")
        check("in week 11 in America, and 10 from Monday", week("auto", american) == 11 && week("2", american) == 10, "\(week("auto", american)) \(week("2", american))")
    }

    // MARK: Readers

    private static func echo() {
        check("addresses", MenuBarEcho.host(" https://example.com:80/a ") == "example.com" && MenuBarEcho.host("1.1.1.1") == "1.1.1.1" && MenuBarEcho.host("[::1]") == "::1" && MenuBarEcho.host("a b") == nil && MenuBarEcho.host("-x") == nil && MenuBarEcho.host("") == nil)
        let token: [UInt8] = [1, 2, 3, 4, 5, 6, 7, 8], packet = MenuBarEcho.packet(isSix: false, token: token)
        check("a packet sums to nothing", MenuBarEcho.checksum(packet) == 0 && packet.count == 16)
        var reply = packet; reply[0] = 0
        check("only our answer counts", MenuBarEcho.isReply(reply[...], isSix: false, token: token) && !MenuBarEcho.isReply(packet[...], isSix: false, token: token) && !MenuBarEcho.isReply(reply[...], isSix: false, token: [9]) && MenuBarEcho.isReply(([0x45] + [UInt8](repeating: 0, count: 19) + reply)[...], isSix: false, token: token) && !MenuBarEcho.isReply([][...], isSix: false, token: token))
        for host in ["127.0.0.1", "::1"] {
            let time = Result { try MenuBarEcho.time(host, timeout: 1) }
            check("this Mac answers at \(host)", ((try? time.get()) ?? -1) > 0, "\(time)")
        }
    }

    private static func chip() {
        check("values of the controller", MenuBarChip.decode([0, 0, 0x80, 0x3F], type: "flt ") == 1 && MenuBarChip.decode([0x12, 0x34], type: "fpe2") == 1165 && MenuBarChip.decode([0xFF, 0x80], type: "sp78") == -0.5 && MenuBarChip.decode([7], type: "ui8 ") == 7 && MenuBarChip.decode([7], type: "what") == nil && MenuBarChip.decode([0, 0, 0x80, 0x7F], type: "flt ") == nil)
        check("a wrong key is no value", MenuBarChip.value("x") == nil && MenuBarChip.value("ZZZZ") == nil)
        print("NOTE fans on this Mac: \(MenuBarChip.fans().count)")
    }

    // MARK: Drawing

    private static func made(_ part: MenuBarPart, _ change: (inout MenuBarFace) -> Void) -> MenuBarPicture.Entry { var face = MenuBarFace(); face.symbol = part.kind.symbol; change(&face); return (part, face) }

    private static func pictures() {
        var s = MenuBarSettings(), part = MenuBarPart(kind: .cpu); part.style = .symbolFigure
        let item = MenuBarItem([part])
        func one(_ text: String, _ level: MenuBarLevel = .normal, _ p: MenuBarPart? = nil) -> MenuBarPicture { MenuBarPicture.of(item, [made(p ?? part) { $0.lines = [text]; $0.widest = ["100%"]; $0.level = level }], s) }
        check("the width stays", one("7%").width == one("64%").width && one("7%").width == one("100%").width)
        s.steadyWidth = false
        check("or follows the figure", one("7%").width < one("100%").width)
        check("plain without a warning", one("7%").isPlain && one("7%").image().isTemplate)
        check("colored with one", !one("97%", .alarm).isPlain && !one("97%", .alarm).image().isTemplate)
        var never = part; never.paint = .never
        check("never means never", one("97%", .alarm, never).isPlain)
        var always = part; always.paint = .always
        check("always means always", !one("7%", .normal, always).isPlain)
        check("the same face draws nothing new", one("7%") == one("7%") && one("7%") != one("8%"))
        part.symbol = "no.such.symbol"
        check("a symbol macOS doesn’t have", MenuBarPicture.of(MenuBarItem([part]), [made(part) { $0.symbol = "no.such.symbol" }], s).width > 8)
        var empty = MenuBarPart(kind: .timers); empty.style = .figure
        check("there is always something to click", MenuBarPicture.of(MenuBarItem([empty]), [made(empty) { $0.lines = [""] }], s).width > 8)
        check("nothing shown, no item", MenuBarPicture.of(item, [], s).pieces.isEmpty)
        var both = MenuBarItem([part, always]); both.gap = 9
        let entries = [made(part) { $0.lines = ["1%"] }, made(always) { $0.lines = ["2%"]; $0.level = .warn }]
        let row = MenuBarPicture.of(both, entries, s); both.join = .stack
        let stack = MenuBarPicture.of(both, entries, s); both.join = .folded
        let folded = MenuBarPicture.of(both, entries, s)
        check("side by side, in two lines, and folded", row.pieces.count == 4 && row.pieces[2].gap == 9 && stack.pieces.count == 1 && folded.pieces.count == 1 && stack.width < row.width && !folded.isPlain)
        let ghost = SharedColor(red: 0.2, green: 0.4, blue: 0.6)
        check("colors come back whole", SharedColor(Color(ghost))?.hex == ghost.hex)
    }

    private static func faces() {
        let store = SharedStore.shared, now = Date.now
        func face(_ kind: MenuBarKind, _ options: [String: String] = [:], at: Date? = nil) -> MenuBarFace { var p = MenuBarPart(kind: kind); p.options = options; return MenuBarFaces.face(p, at ?? now) }
        store.stopwatch = Stopwatch()
        check("a stopwatch at rest shows only its symbol", face(.stopwatch).lines == [""] && !face(.stopwatch).isActive)
        store.stopwatch.toggle(now: now.addingTimeInterval(-65))
        check("and counts", face(.stopwatch).lines == ["1:05"] && face(.stopwatch).isActive && MenuBarFaces.pace(MenuBarPart(kind: .stopwatch)) == 1, "\(face(.stopwatch).lines)")
        store.stopwatch = Stopwatch()
        check("then nothing ticks", MenuBarFaces.pace(MenuBarPart(kind: .stopwatch)) == nil)
        store.timers = [RunningTimer(label: "Tea", duration: 300, now: now)]
        check("a timer", face(.timers).lines == ["5:00"] && face(.timers, ["label": "true"]).lines == ["Tea 5:00"], "\(face(.timers).lines)")
        store.timers = []
        store.todos = ["one", "two", "three"].map { ToDo(text: $0) }; store.todos[0].isDone = true
        check("open tasks", face(.todos).lines == ["2"] && face(.todos, ["text": "first"]).lines == ["two"] && abs((face(.todos).share ?? 0) - 1 / 3) < 0.01)
        store.todos = []
        check("no open task, not active", !face(.todos).isActive)
        store.notes = [Note(text: "\n  A long first line of a note \nsecond")]
        check("a note is cut", face(.notes, ["length": "8"]).lines == ["A long…"], "\(face(.notes, ["length": "8"]).lines)")
        store.countdowns = [Countdown(title: "Trip", date: now.addingTimeInterval(3 * 86_400 + 60))]
        check("days to go", face(.countdown).lines.first?.contains("3") == true, "\(face(.countdown).lines)")
        store.colors = [SharedColor(hex: "#3478F6")].compactMap { $0 }
        check("the last color", face(.colors).lines == ["\u{200E}#3478F6"] )
        store.notes = []; store.countdowns = []; store.colors = []
        var quiet = MenuBarPart(kind: .uptime); quiet.warnAt = 0
        check("a quiet level is asked for first", MenuBarFaces.face(quiet, now).level == .normal)
        quiet.warns = true; quiet.alarmAt = 10_000
        check("and then warns", MenuBarFaces.face(quiet, now).level == .warn && { quiet.shows = .warning; return MenuBarFaces.isShown(quiet, MenuBarFaces.face(quiet, now)) }())
        quiet.warns = nil
        check("without warnings it can't wait for one", quiet.showing == .always && MenuBarFaces.isShown(quiet, MenuBarFaces.face(quiet, now)))
        quiet.shows = nil; quiet.show(.warning)
        check("waiting for a warning turns them on", quiet.warns == true && quiet.showing == .warning)
        quiet.warn(false)
        check("and without them it is there again", quiet.warns == nil && quiet.shows == nil)
        if case .choice(let choices)? = MenuBarKind.shelf.options.first(where: { $0.id == "expiry" })?.control { check("days are chosen, not counted up to", choices.map(\.value) == ["0", "1", "3", "7", "14", "30", "90"]) } else { check("days are chosen, not counted up to", false) }
        // Earlier versions took any number.
        let titles = ["2.5", "1", "0.5", "-3", "1e300", "x"].map { days -> String in var part = MenuBarPart(kind: .shelf); part.options = ["expiry": days]; return part.kind.options.first { $0.id == "expiry" }.map { MenuBarOptionRow.unlisted($0, part) } ?? "" }
        check("a fraction of a day saved earlier isn't called never", titles == ["3 days", "1 day", "Never", "Never", MenuBarKind.expiryTitle(36_500), "Never"], "\(titles)")
        let flows = ["en0": SystemFlow(incoming: 5, outgoing: 1), "en7": SystemFlow(incoming: 900, outgoing: 2)]
        let once = SystemNetworkActivity.adding(flows, to: [:]), twice = SystemNetworkActivity.adding(["en0": SystemFlow(incoming: 6, outgoing: 3)], to: once)
        check("each connection has its own past, while it is there", once["en7"]?.down.values == [900] && twice["en0"]?.down.values == [5, 6] && twice["en0"]?.up.values == [1, 3] && twice["en7"] == nil)
        let entry = { (days: Double, hasTime: Bool) in MenuBarReminders.Entry(id: "\(days)", title: "x", due: now.addingTimeInterval(days * 86_400), hasTime: hasTime, list: "L", listID: "l", color: "#FF0000") }
        var part = MenuBarPart(kind: .reminders)
        check("late reminders", MenuBarReminders.isLate(entry(-2, false), now) && !MenuBarReminders.isLate(entry(0, false), now) && MenuBarReminders.isLate(entry(-0.0001, true), now))
        let some = [entry(-2, false), entry(0, false)]
        part.options = ["overdue": "false"]; let today = MenuBarReminders.shown(some, part, now).count
        part.options = ["hidden": "l"]
        check("without late ones, without a list", today == 1 && MenuBarReminders.shown(some, part, now).isEmpty)
        check("a place is kept roughly", MenuBarLocation.place(41.0082, 28.9784).latitude == 41.0)
    }

    /// The panel's own window, which never comes on the screen here.
    private static func escape() {
        let c = MenuBarController(world: paper()), panels = MenuBarPanels.shared, panel = panels.testPanel()
        c.settings.items = [MenuBarItem(.timers)]
        c.test(c.settings.items[0].id, .open)
        check("the panel takes the keyboard without a click in a field", panels.item != nil && !panel.becomesKeyOnlyIfNeeded && panel.canBecomeKey && panel.styleMask.contains(.nonactivatingPanel))
        func press(_ text: String, _ code: UInt16) -> Bool { NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code).map { panels.testKey(panel, $0) } ?? false }
        check("another key stays with the panel", !press("a", 0) && panels.item != nil)
        check("Escape closes it", press("\u{1B}", 53) && panels.item == nil)
        let other = NSWindow(), sheet = NSPanel()
        check("so does another window, but not what the panel opened", !MenuBarPanels.stays(panel, with: nil) && !MenuBarPanels.stays(panel, with: other) && MenuBarPanels.stays(panel, with: sheet) && MenuBarPanels.stays(panel, with: panel))
    }

    // MARK: The controller

    private static var ahead = 0.0
    private static func paper() -> MenuBarWorld {
        var world = MenuBarWorld()
        world.slot = { PaperSlot(id: $0) }; world.place = { PaperSlot.places[$0] }; world.setPlace = { PaperSlot.places[$0] = $1 }
        world.screen = { _ in MenuBarScreen(start: 0, width: PaperSlot.barWidth) }; world.top = { _ in 1000 }; world.leftmost = { _, _ in nil }
        world.now = { .now.addingTimeInterval(ahead) }
        return world
    }

    private static func controller() async {
        PaperSlot.reset()
        let store = SharedStore.shared
        store.stopwatch = Stopwatch()
        var world = paper()
        var dark = false, sets = 0, allowed = false, opened: [URL] = []
        world.isDark = { dark }; world.setDark = { dark = $0; sets += 1 }; world.canSetDark = { allowed }; world.openApp = { opened.append($0) }
        let c = MenuBarController(world: world)
        var saved: MenuBarSettings?
        c.save = { saved = $0 }
        var s = MenuBarSettings(); s.items = [MenuBarItem(.stopwatch), MenuBarItem(.memory), MenuBarItem(.cpu)]
        let ids = s.items.map(\.id)
        c.settings = s; c.start()
        check("off means nothing there", PaperSlot.bar.isEmpty && SystemMemory.shared.watch.watchers == 0)
        c.settings.enabled = true
        check("on puts them up in order", PaperSlot.bar.map(\.id) == ids, "\(PaperSlot.bar.count)")
        check("readers run only for what is shown", SystemMemory.shared.watch.watchers == 1 && SystemProcessor.shared.watch.watchers == 1 && SystemGraphics.shared.watch.watchers == 0)
        await pause(1600)
        let memory = PaperSlot.bar.first { $0.id == ids[1] }
        check("figures arrive", memory?.sentence.contains("%") == true, memory?.sentence ?? "")
        let before = PaperSlot.bar.first { $0.id == ids[0] }?.draws
        await pause(2500)
        check("what doesn’t change isn’t drawn again", PaperSlot.bar.first { $0.id == ids[0] }?.draws == before)

        c.test(ids[0], .act)
        check("a click starts the stopwatch", store.stopwatch.isRunning)
        await pause(2300)
        check("and it counts", PaperSlot.bar.first { $0.id == ids[0] }.map { $0.draws - (before ?? 0) >= 2 && $0.sentence.contains("0:02") } == true, PaperSlot.bar.first { $0.id == ids[0] }?.sentence ?? "")
        c.test(ids[0], .hold)
        check("holding resets it", !store.stopwatch.isRunning && store.stopwatch.elapsed(at: .now) == 0)
        c.test(ids[1], .open)
        check("a click opens the panel", MenuBarPanels.shared.item == ids[1])
        c.test(ids[1], .open)
        check("and closes it, and macOS hears of it", MenuBarPanels.shared.item == nil && PaperSlot.bar.first { $0.id == ids[1] }?.closings == 1)

        // Another order.
        let places = Set(PaperSlot.places.values)
        c.settings.items.swapAt(0, 2)
        check("a new order moves only ours", PaperSlot.bar.map(\.id) == [ids[2], ids[1], ids[0]] && Set(PaperSlot.places.values) == places, "\(PaperSlot.places)")
        c.settings.items.swapAt(0, 2)

        // Dragged off, and on again.
        c.test(ids[1], .takenAway)
        check("dragged off turns it off", saved?.items[1].isOn == false && PaperSlot.bar.map(\.id) == [ids[0], ids[2]] && SystemMemory.shared.watch.watchers == 0)
        c.settings.items[1].isOn = true
        check("on again in its old place", PaperSlot.bar.map(\.id) == ids)

        // Shown only while it runs.
        c.settings.items[0].parts[0].shows = .active
        check("hidden while nothing runs", !PaperSlot.bar.contains { $0.id == ids[0] })
        store.stopwatch.toggle(); await pause(200)
        check("there while it runs, in its place", PaperSlot.bar.map(\.id) == ids)
        store.stopwatch.reset(); await pause(200)
        check("and gone again", PaperSlot.bar.count == 2)

        // Too much for the bar.
        for kind in [MenuBarKind.gpu, .battery, .network, .date, .disk, .uptime, .worldClocks] { c.settings.add(kind) }
        c.settings.limit = 0.2
        func own() -> Double { PaperSlot.bar.reduce(0) { $0 + Double($1.picture.width) + 8 } }
        check("never past the limit", own() <= 320 && !c.waiting.isEmpty && PaperSlot.bar.first?.id == MenuBarController.more, "\(own()) \(c.waiting.count)")
        check("those that wait read nothing", c.waiting.allSatisfy { c.testHolds($0) == 0 })
        c.settings.overflow = .leaveOut
        check("or left out without a symbol", !PaperSlot.bar.contains { $0.id == MenuBarController.more } && !c.waiting.isEmpty)
        c.settings.limit = 0.8; c.settings.overflow = .gather
        check("with room all come", c.waiting.isEmpty && PaperSlot.bar.map(\.id) == c.settings.items.map(\.id).filter { $0 != ids[0] }, "\(c.waiting.count)")
        // Another app's items grow and push ours toward the menus.
        PaperSlot.others = 1600 - 640 - own() + 90
        c.test(ids[1], .moved); await pause(1500)
        let left = PaperSlot.bar.compactMap { $0.frame?.minX }.min() ?? 0
        check("ours give way", left >= 640 - 1 && !c.waiting.isEmpty, "\(left), \(c.waiting.count) waiting")
        let count = PaperSlot.made
        c.test(ids[1], .moved); await pause(1500)
        check("and then it is quiet", PaperSlot.made == count)
        PaperSlot.others = 100; c.test(ids[1], .moved); await pause(1500)
        check("and come back", c.waiting.isEmpty, "\(c.waiting.count)")

        // No room at all, and no symbol either.
        c.settings.overflow = .leaveOut; PaperSlot.others = 1500
        c.test(ids[1], .moved); await pause(1500)
        let none = PaperSlot.bar.isEmpty, tries = PaperSlot.made
        c.test(ids[1], .moved); await pause(1500)
        check("without any room they stay away", none && PaperSlot.bar.isEmpty && PaperSlot.made == tries, "\(PaperSlot.bar.count), \(PaperSlot.made - tries)")
        PaperSlot.others = 100
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        // A new minute begins meanwhile.
        await pause(300); ahead += 60; c.testTick(); await pause(2000)
        check("until another app’s item leaves", c.waiting.isEmpty, "\(c.waiting.count)")
        c.settings.overflow = .gather

        // Clicks of other kinds.
        c.settings.items[0].click = .app; c.settings.items[0].app = "com.apple.finder"
        c.act(c.settings.items[0])
        check("a click can open an app", opened.first?.lastPathComponent == "Finder.app")
        c.settings.items[0].click = .nothing
        c.act(c.settings.items[0])
        check("or do nothing", opened.count == 1 && MenuBarPanels.shared.item == nil)
        c.settings.combineAll()
        check("one combined item for all", PaperSlot.bar.count == 1 && PaperSlot.bar[0].opensPanel)

        // By day and night.
        c.settings.items = [MenuBarItem(.appearance)]
        c.settings.items[0].parts[0].options = ["schedule": "hours", "lightAt": "0", "darkAt": "1"]
        c.testRefresh()
        check("no switch before macOS allows it", sets == 0)
        allowed = true; dark = false; c.testRefresh()
        let hour = Calendar.current.component(.hour, from: .now)
        check("the schedule sets the appearance once", dark == (hour >= 1) && sets == (hour >= 1 ? 1 : 0), "\(sets)")
        dark.toggle(); let now = sets; c.testRefresh()
        check("a switch by hand holds until the next", sets == now)

        // The shelf forgets.
        store.shelf = [("old", 40.0), ("later", 9), ("new", 0)].map { .init(name: $0.0, bookmark: Data(), added: .now.addingTimeInterval(-$0.1 * 86_400)) }
        c.settings.add(.shelf)
        c.testTick(); ahead += 61; c.testTick()
        check("the shelf keeps by default", store.shelf.count == 3)
        for days in 1...30 { c.settings.items[0].parts[0].options["expiry"] = "\(days)"; c.testTick(); ahead += 1 }
        check("nothing leaves while the days are being chosen", store.shelf.count == 3, "\(store.shelf.map(\.name))")
        ahead += 61; c.testTick()
        check("and then only what is older", store.shelf.map(\.name) == ["later", "new"], "\(store.shelf.map(\.name))")
        // The page says three days for this one, so three it is.
        store.shelf = [("older", 3.5), ("newer", 2.7)].map { .init(name: $0.0, bookmark: Data(), added: .now.addingTimeInterval(ahead - $0.1 * 86_400)) }
        c.settings.items[0].parts[0].options["expiry"] = "2.5"; c.testTick(); ahead += 61; c.testTick()
        check("a fraction of a day counts as the page says", store.shelf.map(\.name) == ["newer"], "\(store.shelf.map(\.name))")
        store.shelf = []; ahead = 0

        c.settings.enabled = false
        check("off again leaves nothing behind", PaperSlot.bar.isEmpty && SystemProcessor.shared.watch.watchers == 0 && SystemBattery.shared.watch.watchers == 0 && SystemStorage.shared.watch.watchers == 0 && SystemNetworkActivity.shared.watch.watchers == 0)
        c.stop()
    }

    /// The bar follows the list, also for an item that wasn't there before.
    private static func places(saved: Bool) async {
        PaperSlot.reset(); PaperSlot.saves = saved
        func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") { Self.check(name + (saved ? "" : ", with no place saved"), ok, detail()) }
        let store = SharedStore.shared, c = MenuBarController(world: paper())
        store.timers = []; store.stopwatch = Stopwatch()
        var timer = MenuBarItem(.timers); timer.parts[0].shows = .active
        c.settings.items = [MenuBarItem(.memory), timer, MenuBarItem(.cpu), MenuBarItem(.date)]
        c.settings.limit = 0.8; c.settings.enabled = true; c.start()
        func isRight() -> Bool { PaperSlot.bar.map(\.id) == c.testShown }
        func said() -> String { PaperSlot.bar.map { slot in "\(c.settings.items.firstIndex { $0.id == slot.id } ?? -1)" }.joined(separator: " ") }
        check("one waits for its moment", PaperSlot.bar.count == 3 && isRight(), said())
        let right = PaperSlot.bar.suffix(2).map(ObjectIdentifier.init)
        store.timers = [RunningTimer(label: "Tea", duration: 300)]; await pause(200)
        check("the first time it comes, it comes between its neighbors", PaperSlot.bar.count == 4 && isRight(), said())
        if !saved { check("those to its right stay", PaperSlot.bar.suffix(2).map(ObjectIdentifier.init) == right) }
        c.settings.items[2].isOn = false; c.settings.items[2].isOn = true
        check("off and on again, one is back where it was", PaperSlot.bar.count == 4 && isRight(), said())
        store.timers = []; await pause(200)
        c.settings.items.append(c.settings.items.remove(at: 1))
        store.timers = [RunningTimer(label: "Tea", duration: 300)]; await pause(200)
        check("moved while it was away, it comes back in the new place", PaperSlot.bar.count == 4 && isRight(), said())
        var copy = c.settings.items[2]; copy.id = UUID(); copy.parts[0].id = UUID()
        c.settings.items.insert(copy, at: 2)
        check("a copy stands beside its original", PaperSlot.bar.count == 5 && isRight(), said())
        c.settings.combine(c.settings.items[1].id, into: c.settings.items[3].id)
        let joined = c.settings.items.first(where: \.isCombined)
        if let part = joined?.parts.last { c.settings.takeOut(part.id) }
        check("one taken out of a group stands beside it", joined != nil && PaperSlot.bar.count == 5 && isRight(), said())
        let made = PaperSlot.made
        c.settings.add(.uptime)
        check("one added at the far end moves nobody", PaperSlot.made == made + 1 && isRight(), said())
        c.settings.limit = 0.2
        c.settings.items.swapAt(c.settings.items.count - 1, c.settings.items.count - 2)
        check("the symbol for the rest stays outermost", !c.waiting.isEmpty && PaperSlot.bar.first?.id == MenuBarController.more && PaperSlot.bar.dropFirst().map(\.id) == c.testShown, said())
        store.timers = []
        c.settings.enabled = false; c.stop()
    }

    /// What goes on without being seen, and what has to rest then.
    private static func unseen() async {
        PaperSlot.reset()
        var world = paper()
        // Too small for anything.
        world.screen = { _ in MenuBarScreen(start: 0, width: 200) }
        let c = MenuBarController(world: world)
        var awake = MenuBarItem(.keepAwake); awake.parts[0].options["power"] = "true"
        c.settings.items = [awake] + [MenuBarKind.date, .uptime, .memory, .cpu, .calendar].map { MenuBarItem($0) }
        c.settings.limit = 0.1; c.settings.enabled = true; c.start()
        check("without room it still hears of the plug", c.waiting.contains(awake.id) && PaperSlot.bar.allSatisfy { $0.id == MenuBarController.more } && SystemBattery.shared.watch.watchers == 1, "\(c.waiting.count) waiting, \(SystemBattery.shared.watch.watchers)")
        c.settings.enabled = false; c.stop()
        check("and off it doesn't", SystemBattery.shared.watch.watchers == 0)

        let part = sample(.ping), ping = MenuBarPing.of(part), hold = MenuBarHold(part), center = NSWorkspace.shared.notificationCenter
        await pause(700)
        let asked = ping.history.values.count
        // Only this copy of Makista hears of it. The display stays on.
        center.post(name: NSWorkspace.screensDidSleepNotification, object: nil); await pause(4500)
        let dark = ping.history.values.count
        center.post(name: NSWorkspace.screensDidWakeNotification, object: nil); await pause(3000)
        check("no packets while the display is off", asked >= 1 && dark == asked && ping.history.values.count > dark, "\(asked), \(dark), \(ping.history.values.count)")
        hold.end()

        SystemNetworkActivity.shared.begin(); await pause(1500)
        var network = MenuBarPart(kind: .network); network.options["interface"] = "none"
        let all = MenuBarFaces.face(MenuBarPart(kind: .network), .now), one = MenuBarFaces.face(network, .now)
        check("the graph belongs to the chosen connection", !all.graph.isEmpty && one.graph.isEmpty && one.under == [], "\(all.graph.count), \(one.graph.count)")
        SystemNetworkActivity.shared.end()
    }

    private static func drives() async {
        let folder = FileManager.default.temporaryDirectory
        let root = await SystemVolumes.shared.isMounted(URL(filePath: "/", directoryHint: .isDirectory)), plain = await SystemVolumes.shared.isMounted(folder)
        check("macOS's list says what is mounted, a folder alone doesn't", root && !plain)
        // As macOS's list has it before anybody asks the drive.
        let place = "/System/Volumes/Data"
        var known = statfs(); known.f_bavail = 1; known.f_flags = UInt32(MNT_LOCAL)
        check("a drive is asked how much is free", SystemVolumes.measured(known, at: place).f_bavail > 1)
        known.f_flags = 0
        check("a server never is", SystemVolumes.measured(known, at: place).f_bavail == 1)
        var disk = MenuBarPart(kind: .disk)
        let startup = disk.kind.watch(disk) == nil
        disk.options["volume"] = "/Volumes/Backup/"
        check("only a chosen drive is followed", startup && disk.kind.watch(disk) != nil)
    }

    /// macOS asks the volume before it ejects it, and a lost server never answers. Nothing is ejected here: a stand-in takes macOS's place.
    private static func ejects() async {
        guard let method = class_getInstanceMethod(FileManager.self, #selector(FileManager.unmountVolume(at:options:completionHandler:))) else { check("macOS can eject", false); return }
        nonisolated(unsafe) var calls: [(path: String, isMain: Bool, options: UInt)] = []
        let stand: @convention(block) (FileManager, NSURL, UInt, @escaping @convention(block) (NSError?) -> Void) -> Void = { _, url, options, done in
            calls.append((url.path ?? "", Thread.isMainThread, options))
            done(calls.count == 1 ? nil : NSError(domain: NSCocoaErrorDomain, code: NSFileManagerUnmountBusyError))
        }
        let real = method_setImplementation(method, imp_implementationWithBlock(stand))
        defer { method_setImplementation(method, real) }
        let volume = SystemVolumes.Volume(url: URL(filePath: "/Volumes/Made up", directoryHint: .isDirectory), name: "Made up", kind: .network, total: 0, free: 0)
        let first = await SystemVolumes.shared.eject(volume), second = await SystemVolumes.shared.eject(volume)
        let wanted = FileManager.UnmountOptions([.allPartitionsAndEjectDisk, .withoutUI]).rawValue
        check("ejecting never holds up the main thread", calls.count == 2 && calls.allSatisfy { !$0.isMain && $0.path == "/Volumes/Made up" && $0.options == wanted }, "\(calls)")
        check("and still says how it went", first == nil && second?.contains("Made up") == true && SystemVolumes.shared.ejecting.isEmpty, "\(first ?? "nil"), \(second ?? "nil")")
    }

    /// What the usual three items, and then twelve, ask of the processor, drawing included.
    private static func cost() async {
        PaperSlot.reset(); PaperSlot.draws = true; PaperSlot.barWidth = 5000
        var world = MenuBarWorld()
        world.slot = { PaperSlot(id: $0) }; world.place = { PaperSlot.places[$0] }; world.setPlace = { PaperSlot.places[$0] = $1 }
        world.screen = { _ in MenuBarScreen(start: 0, width: 5000) }; world.top = { _ in 1000 }; world.leftmost = { _, _ in nil }
        let c = MenuBarController(world: world)
        c.settings.enabled = true; c.start()
        func used() -> Double { var r = rusage(); getrusage(RUSAGE_SELF, &r); return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6 }
        await pause(3000)
        func drawn() -> Int { PaperSlot.bar.reduce(0) { $0 + $1.draws } }
        var from = used(), count = drawn(); await pause(20_000); let three = (used() - from) / 20, first = drawn() - count
        for kind in [MenuBarKind.gpu, .network, .disk, .battery, .sensors, .wifi, .date, .stopwatch, .uptime] { c.settings.add(kind) }
        SharedStore.shared.stopwatch.toggle()
        await pause(3000)
        from = used(); count = drawn(); await pause(20_000); let twelve = (used() - from) / 20, second = drawn() - count
        print(String(format: "NOTE three items %.2f%% of a core, twelve with a running stopwatch %.2f%%; drawn %d and %d times in 20 seconds each", three * 100, twelve * 100, first, second))
        check("figures kept coming", first >= 10 && second > first, "\(first), \(second)")
        check("the usual three stay under one percent", three < 0.01, "\(three)")
        c.stop()
    }

    // MARK: Pictures

    /// Invented contents, in the temporary folder only.
    private static func seed() -> Bool {
        guard Store.folder.path.contains("MakistaTest") else { check("a test folder", false); return false }
        let s = SharedStore.shared, folder = Store.folder.appending(path: "Sample", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        s.notes = [Note(text: "خرید هفته\nنان و پنیر")]; s.todos = ["Send the invoice", "رزرو بلیت قطار"].map { ToDo(text: $0) }
        s.countdowns = [Countdown(title: "سفر تابستان", date: .now.addingTimeInterval(86 * 86_400), symbol: "gift")]
        s.timers = [RunningTimer(label: "Tea", duration: 260)]; s.stopwatch = Stopwatch(); s.stopwatch.toggle(now: .now.addingTimeInterval(-754))
        s.colors = ["#3478F6", "#FF9500", "#34C759"].compactMap { SharedColor(hex: $0) }
        WidgetMemory.shared.saved.cities = SunPlace.cities.filter { ["Tokyo", "London"].contains($0.english) }.map(\.id)
        let file = folder.appending(path: "Report.txt")
        try? Data("Hello".utf8).write(to: file); s.addToShelf([file])
        DataStore.shared.settings.usage.codexFolder = folder.appending(path: "none").path
        return true
    }
    /// Never the user's own calendar or reminders, even if this copy may read them.
    private static var kindsToDraw: [MenuBarKind] {
        MenuBarKind.allCases.filter { !($0 == .calendar && EKEventStore.authorizationStatus(for: .event) == .fullAccess) && !($0 == .reminders && EKEventStore.authorizationStatus(for: .reminder) == .fullAccess) }
    }
    private static func sample(_ kind: MenuBarKind) -> MenuBarPart {
        var part = MenuBarPart(kind: kind)
        // Nothing leaves this Mac.
        if kind == .ping { part.options = ["host": "127.0.0.1", "every": "2"] }
        return part
    }

    private static func drawFaces(_ dir: URL) async {
        guard seed() else { return }
        for (language, isLight) in [(AppLanguage.persian, false), (.english, true)] {
            Store.shared.settings.language = language
            let settings = MenuBarSettings()
            let sheet = VStack(alignment: .leading, spacing: 5) {
                ForEach(kindsToDraw) { kind in
                    HStack(spacing: 16) {
                        Text(kind.title).font(.caption).frame(width: 120, alignment: .leading)
                        ForEach(kind.styles) { style in
                            let part: MenuBarPart = { var p = sample(kind); p.style = style; if style == .symbolGraph || style == .ring || style == .bars { p.paint = .always }; return p }()
                            MenuBarLivePicture(item: MenuBarItem([part]), settings: settings)
                        }
                    }
                }
                Divider()
                ForEach(MenuBarJoin.allCases, id: \.self) { join in
                    let item: MenuBarItem = { var i = MenuBarItem([.cpu, .memory, .battery, .network].map(sample)); i.join = join; return i }()
                    HStack(spacing: 16) { Text(join.title).font(.caption).frame(width: 120, alignment: .leading); MenuBarLivePicture(item: item, settings: settings) }
                }
                HStack(spacing: 16) {
                    Text(t("Full graphs", "نمودار پر")).font(.caption).frame(width: 120, alignment: .leading)
                    let wave = (0..<60).map { 0.5 + 0.45 * sin(Double($0) / 5) * cos(Double($0) / 17) }
                    ForEach([MenuBarKind.cpu, .network, .ping]) { kind in
                        let part: MenuBarPart = { var p = sample(kind); p.style = .graph; if kind == .cpu { p.paint = .always }; return p }()
                        MenuBarPictureView(picture: MenuBarPicture.of(MenuBarItem([part]), [made(part) { $0.graph = wave; $0.top = 1; if kind == .network { $0.under = wave.reversed() } }], settings)).fixedSize()
                    }
                }
                HStack(spacing: 16) {
                    Text(t("Warnings", "هشدارها")).font(.caption).frame(width: 120, alignment: .leading)
                    ForEach([MenuBarStyle.symbolFigure, .nameFigure, .graphFigure, .ringFigure, .barsFigure]) { style in
                        let part: MenuBarPart = { var p = sample(.memory); p.style = style; p.warnAt = 1; p.alarmAt = style == .ringFigure ? 2 : 100; return p }()
                        MenuBarLivePicture(item: MenuBarItem([part]), settings: settings)
                    }
                }
            }
            await render(sheet.padding(16).background(Color(nsColor: .windowBackgroundColor)), dir, "faces-\(language)", light: isLight, wait: 5)
        }
    }

    private static func card(_ item: MenuBarItem, _ controller: MenuBarController, chosen: UUID? = nil) -> some View {
        MenuBarPanelContent(item: item.id, controller: controller, chosen: chosen).fixedSize().background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 22, style: .continuous))
    }

    private static func drawPanels(_ dir: URL) async {
        guard seed() else { return }
        for (language, isLight) in [(AppLanguage.persian, false), (.english, true)] {
            Store.shared.settings.language = language
            let c = MenuBarController(world: MenuBarWorld())
            var s = MenuBarSettings()
            s.items = kindsToDraw.map { MenuBarItem([sample($0)]) }
            var joined = MenuBarItem([.cpu, .memory, .ping].map(sample)); joined.name = t("My Mac", "مک من")
            s.items.append(joined)
            c.settings = s
            let halves = stride(from: 0, to: s.items.count, by: 12).map { Array(s.items[$0..<min($0 + 12, s.items.count)]) }
            for (n, some) in halves.enumerated() {
                let sheet = HStack(alignment: .top, spacing: 12) { ForEach(0..<4, id: \.self) { column in VStack(spacing: 12) { ForEach(Array(some.enumerated()).filter { $0.offset % 4 == column }, id: \.element.id) { card($0.element, c) } } } }
                await render(sheet.padding(12).background(Color(nsColor: .systemGray).opacity(0.35)), dir, "panels\(n + 1)-\(language)", light: isLight, wait: 4)
            }
            let entries = [("Pay the rent", -2.0, false, "#FF9500"), ("زنگ به دندان‌پزشک", 0.0, false, "#34C759"), ("Water the plants on the balcony before it gets dark", 0.0, true, "#0A84FF")]
                .map { MenuBarReminders.Entry(id: $0.0, title: $0.0, due: Date.now.addingTimeInterval($0.1 * 86_400 + 600), hasTime: $0.2, list: t("Home", "خانه"), listID: "a", color: $0.3) }
            MenuBarReminders.shared.pretend(Array(entries), ticked: [.init(id: "t", title: "Buy bread", due: nil, hasTime: false, list: "", listID: "a", color: "#FF9500")])
            let reminders = MenuBarItem(.reminders), clocks = MenuBarItem(.worldClocks)
            c.settings.items += [reminders, clocks]
            c.testWaiting([clocks.id, joined.id, s.items[2].id])
            let more = HStack(alignment: .top, spacing: 12) { card(reminders, c); card(MenuBarItem(id: MenuBarController.more, [sample(.cpu)]), c); card(MenuBarItem(id: MenuBarController.more, [sample(.cpu)]), c, chosen: clocks.id) }
            await render(more.padding(12).background(Color(nsColor: .systemGray).opacity(0.35)), dir, "panels4-\(language)", light: isLight, wait: 3)
        }
    }

    private static func drawPages(_ dir: URL) async {
        guard seed() else { return }
        for language in [AppLanguage.persian, .english] {
            Store.shared.settings.language = language
            let box = MenuBarCheckBox()
            box.settings.add(.network); box.settings.add(.date); box.settings.add(.stopwatch)
            var joined = MenuBarItem([.disk, .battery].map(sample)); joined.name = t("My Mac", "مک من")
            box.settings.items.insert(joined, at: 0)
            for tab in MenuBarPage.Tab.allCases { await window(MenuBarCheckPage(box: box, tab: tab, open: nil), dir, "page-\(tab)-\(language)", 560) }
            await window(MenuBarCheckPage(box: box, tab: .items, open: box.settings.items.last?.id), dir, "page-options-\(language)", 1100)
            await window(MenuBarCheckPage(box: box, tab: .items, open: joined.id), dir, "page-combined-\(language)", 1500)
            for (kind, options) in [(MenuBarKind.appearance, ["schedule": "sun"]), (.worldClocks, [:]), (.ping, ["host": "127.0.0.1"]), (.sunMoon, [:]), (.overview, [:]), (.shelf, ["expiry": "5"])] as [(MenuBarKind, [String: String])] {
                var item = MenuBarItem(kind); item.parts[0].options = options
                let one = MenuBarCheckBox(); one.settings.items = [item]
                await window(MenuBarCheckPage(box: one, tab: .items, open: item.id), dir, "page-\(kind)-\(language)", 700)
            }
            await render(MenuBarSymbolPicker(symbol: .constant("cpu"), usual: "cpu").grid.background(Color(nsColor: .windowBackgroundColor)), dir, "symbols-\(language)", light: false, wait: 0.5)
        }
    }

    /// As in the settings window: beside a list, in a window this high. Nothing may ask for more.
    private static func window(_ view: some View, _ dir: URL, _ name: String, _ height: CGFloat) async {
        let language = Store.shared.settings.language
        let host = NSHostingController(rootView: NavigationSplitView { List { Text(verbatim: "Makista") }.navigationSplitViewColumnWidth(215) } detail: { view.frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top) }
            .environment(\.layoutDirection, language.direction).environment(\.locale, language.locale))
        host.sizingOptions = []
        let w = NSWindow(contentRect: NSRect(x: -9000, y: 0, width: 980, height: height), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentViewController = host
        w.setFrame(NSRect(x: -9000, y: 0, width: 980, height: height), display: true)
        w.orderFrontRegardless()
        await pause(1800)
        if let content = w.contentView {
            let tall = content.subviews.map(\.frame.height).max() ?? 0
            check("\(name) fits", abs(w.frame.height - height) < 1 && tall <= content.bounds.height + 1, "window \(w.frame.height), laid out \(tall)")
            save(content.superview ?? content, dir, name)
        }
        w.close()
    }

    private static func render(_ view: some View, _ dir: URL, _ name: String, light: Bool, wait: Double) async {
        let host = NSHostingView(rootView: view.fixedSize().inMakistaLanguage())
        let w = NSWindow(contentRect: NSRect(x: -9000, y: 0, width: 1500, height: 1200), styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
        w.contentView = host
        w.orderFrontRegardless()
        await pause(Int(wait * 1000))
        w.setContentSize(host.fittingSize); host.layoutSubtreeIfNeeded()
        await pause(400)
        save(host, dir, name)
        check("\(name) drawn", host.bounds.width > 100 && host.bounds.height > 50)
        w.close()
    }
    private static func save(_ view: NSView, _ dir: URL, _ name: String) {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appending(path: name + ".png"))
    }
}

@MainActor @Observable private final class MenuBarCheckBox { var settings = MenuBarSettings() }
private struct MenuBarCheckPage: View {
    @Bindable var box: MenuBarCheckBox
    let tab: MenuBarPage.Tab, open: UUID?
    @State private var controller = MenuBarController(world: MenuBarWorld())
    var body: some View { MenuBarPage(settings: $box.settings, tab: tab, open: open, controller: controller) }
}

private extension MenuBarSettings {
    mutating func combineAll() { while items.count > 1 { combine(items[0].id, into: items[1].id) } }
}
#endif
