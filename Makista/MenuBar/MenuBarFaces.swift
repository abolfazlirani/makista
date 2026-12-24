import MakistaKit
import SwiftUI

/// What one part has to show right now, before anything is drawn.
struct MenuBarFace: Equatable {
    struct Bar: Equatable { var share: Double?, level = MenuBarLevel.normal }
    enum Picture: Equatable { case none, battery(Double, isCharging: Bool), color(SharedColor) }

    var symbol = ""
    /// How much of a symbol with several strokes is dark, such as Wi-Fi's.
    var fill: Double?
    var picture = Picture.none
    /// The figure, in one line or two.
    var lines: [String] = ["–"]
    /// As wide as the figure can get, so that nothing beside it moves.
    var widest: [String] = []
    var share: Double?
    var bars: [Bar] = []
    var graph: [Double] = []
    /// Drawn downward under the first one.
    var under: [Double]?
    /// The value at the graph's top. Nil fits the highest one.
    var top: Double?
    var level = MenuBarLevel.normal
    var isActive = true
    /// Read by VoiceOver and shown under the pointer.
    var sentence = ""
}

/// Turns what the readers know into what an item shows.
@MainActor enum MenuBarFaces {
    static func face(_ part: MenuBarPart, _ now: Date) -> MenuBarFace {
        var face = MenuBarFace()
        face.symbol = part.kind.symbol
        // In the measure's own unit, to compare with the warning levels.
        let value = fill(&face, part, now)
        let measure = part.kind.measure
        if let measure, part.doesWarn, let value { face.level = max(face.level, measure.level(value, warn: part.warnAt, alarm: part.alarmAt)) }
        if part.warns == false { face.level = .normal; for i in face.bars.indices { face.bars[i].level = .normal } }
        if !part.symbol.isEmpty { face.symbol = part.symbol; face.fill = nil; if case .battery = face.picture { face.picture = .none } }
        if face.bars.isEmpty, let share = face.share { face.bars = [.init(share: share, level: face.level)] }
        if face.sentence.isEmpty { face.sentence = face.lines.filter { $0 != "–" }.joined(separator: t(", ", "، ")) }
        if face.sentence.isEmpty { face.sentence = t("No figure yet", "هنوز عددی نیست") }
        return face
    }

    static func isShown(_ part: MenuBarPart, _ face: MenuBarFace) -> Bool {
        switch part.showing {
        case .always: true
        case .active: part.kind.active == nil || face.isActive
        case .warning: face.level > .normal
        }
    }

    /// Seconds until it looks different by time alone. Nil when only its reader changes it.
    static func pace(_ part: MenuBarPart) -> Double? {
        switch part.kind {
        case .timers: return TimerWidget.shown.map { !$0.isPaused && !$0.hasRung } == true ? 1 : nil
        case .stopwatch: return SharedStore.shared.stopwatch.isRunning ? 1 : nil
        case .keepAwake: return SharedStore.shared.awake?.end == nil ? nil : 60
        case .nowPlaying:
            let style = part.style ?? part.kind.style
            return style.hasRing && NowPlayingData.shared.state.value?.state == .playing ? 2 : nil
        case .calendar, .worldClocks, .date, .countdown, .uptime, .sunMoon, .aiUsage, .reminders: return 60
        default: return nil
        }
    }

    /// Seconds to its next change, when that is sooner than the next minute. A second there ends with its own, not with the wall clock's.
    static func wait(_ part: MenuBarPart, _ now: Date) -> Double? {
        guard let pace = pace(part), pace < 60 else { return nil }
        switch part.kind {
        case .stopwatch: return 1 - SharedStore.shared.stopwatch.elapsed(at: now).truncatingRemainder(dividingBy: 1)
        case .timers: return TimerWidget.shown.map { $0.remaining(at: now).truncatingRemainder(dividingBy: 1) }.map { $0 < 0.02 ? 1 : $0 }
        default: return pace
        }
    }

    // MARK: Figures

    static func share(_ value: Double, _ part: MenuBarPart) -> String {
        guard part.flag("decimals", false) else { return percent(value) }
        return value.formatted(.percent.precision(.fractionLength(1)).locale(WidgetDates.language.locale))
    }
    static func widestShare(_ part: MenuBarPart) -> [String] { [share(part.flag("decimals", false) ? 0.888 : 1, part)] }
    /// Persian spells units out, so "per second" goes without saying in the menu bar.
    static func speed(_ bytes: Double, disk: Bool = false) -> String {
        let text = disk ? SystemFormat.diskSpeed(bytes) : SystemFormat.networkSpeed(bytes)
        return text.replacingOccurrences(of: " در ثانیه", with: "")
    }
    static func cut(_ text: String, _ length: Double) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines), length = max(1, Int(length))
        return text.count <= length ? text : text.prefix(length - 1).trimmingCharacters(in: .whitespaces) + "…"
    }
    private static func arrow(_ up: Bool, _ text: String) -> String { (WidgetDates.language.isPersian ? "\u{200F}" : "") + (up ? "↑ " : "↓ ") + text }

    /// Fills in the face and returns the value the warning levels are about.
    private static func fill(_ face: inout MenuBarFace, _ part: MenuBarPart, _ now: Date) -> Double? {
        switch part.kind {
        case .overview:
            var texts: [String] = [], spoken: [String] = []
            for (key, usual) in [("first", "cpu"), ("second", "memory"), ("third", "disk")] {
                guard let kind = MenuBarKind(rawValue: part.value(key, usual)) else { continue }
                let share: Double? = switch kind {
                case .cpu: SystemProcessor.shared.total
                case .memory: SystemMemory.shared.reading?.share
                case .disk: SystemStorage.shared.usedShare
                case .gpu: SystemGraphics.shared.load
                case .battery: SystemBattery.shared.reading?.charge
                default: nil
                }
                face.bars.append(.init(share: share, level: overviewLevel(kind, share, free: SystemStorage.shared.free, part)))
                texts.append(share.map(percent) ?? "–")
                spoken.append("\(kind.title) \(share.map(percent) ?? "–")")
            }
            face.lines = [texts.joined(separator: "  ")]
            face.widest = [texts.map { _ in percent(1) }.joined(separator: "  ")]
            face.sentence = spoken.joined(separator: t(", ", "، "))
            face.level = face.bars.map(\.level).max() ?? .normal
            return nil
        case .cpu:
            let reader = SystemProcessor.shared
            var load = reader.total
            let wanted: SystemProcessor.CoreKind? = switch part.value("load", "total") { case "performance": .performance; case "efficiency": .efficiency; default: nil }
            if let wanted, reader.cores.count == reader.coreKinds.count {
                let some = zip(reader.cores, reader.coreKinds).filter { $0.1 == wanted }.map(\.0)
                if !some.isEmpty { load = some.reduce(0, +) / Double(some.count) }
            }
            take(&face, load, part, reader.history.values)
            if part.flag("each", true), (part.style ?? part.kind.style).hasBars { face.bars = reader.cores.map { .init(share: $0) } }
            return load.map { $0 * 100 }
        case .gpu:
            take(&face, SystemGraphics.shared.load, part, SystemGraphics.shared.history.values)
            return SystemGraphics.shared.load.map { $0 * 100 }
        case .memory:
            let reading = SystemMemory.shared.reading
            take(&face, reading?.share, part, SystemMemory.shared.history.values)
            guard let reading else { return nil }
            switch part.value("metric", "share") {
            case "used": face.lines = [SystemFormat.memory(reading.used)]; face.widest = [SystemFormat.memory(Int64(88.8 * 1_073_741_824))]; face.sentence = t("\(SystemFormat.memory(reading.used)) of \(SystemFormat.memory(reading.total)) in use", "\(SystemFormat.memory(reading.used)) از \(SystemFormat.memory(reading.total)) پر است")
            case "free": face.lines = [SystemFormat.memory(max(0, reading.total - reading.used))]; face.widest = [SystemFormat.memory(Int64(88.8 * 1_073_741_824))]; face.sentence = t("\(face.lines[0]) left", "\(face.lines[0]) مانده")
            case "pressure":
                guard let pressure = reading.pressure else { face.lines = ["–"]; return nil }
                face.lines = [pressure.title]; face.widest = [SystemMemory.Pressure.critical.title]; face.sentence = t("Pressure: \(pressure.title)", "فشار: \(pressure.title)")
                // macOS gives its own verdict here, so the percent levels don't count.
                if part.warns != false { face.level = pressure == .normal ? .normal : pressure == .high ? .warn : .alarm }
                return nil
            default: break
            }
            return reading.share * 100
        case .disk: return disk(&face, part)
        case .network:
            let reader = SystemNetworkActivity.shared, name = part.value("interface", ""), metric = part.value("metric", "both")
            let flow = name.isEmpty ? reader.speed : reader.speed == nil ? nil : reader.interfaces[name] ?? SystemFlow()
            let down = flow.map { speed($0.incoming) }, up = flow.map { speed($0.outgoing) }, widest = speed(888_800_000 / (SystemOptions.shared.settings.networkInBits ? 8 : 1))
            face.lines = metric == "both" ? [arrow(true, up ?? "–"), arrow(false, down ?? "–")] : metric == "up" ? [arrow(true, up ?? "–")] : [arrow(false, down ?? "–")]
            face.widest = face.lines.map { _ in arrow(true, widest) }
            let past = name.isEmpty ? .init(down: reader.downHistory, up: reader.upHistory) : reader.histories[name] ?? .init()
            face.graph = metric == "up" ? past.up.values : past.down.values
            face.under = metric == "both" ? past.up.values : nil
            face.isActive = flow.map { $0.incoming + $0.outgoing > 1000 } ?? false
            if let down, let up { face.sentence = t("Down \(down), up \(up)", "دریافت \(down)، ارسال \(up)") } else { face.sentence = "" }
            return nil
        case .battery:
            let reader = SystemBattery.shared
            guard let reading = reader.reading else {
                face.isActive = false
                if reader.isMissing { face.symbol = "powerplug"; face.sentence = t("This Mac has no battery", "این مک باتری ندارد") }
                return nil
            }
            let plugged = reading.state != .onBattery
            face.picture = .battery(reading.charge, isCharging: plugged)
            face.share = reading.charge
            let time = reading.minutesLeft.map { "\(WidgetDates.digits($0 / 60)):\(WidgetDates.digits($0 % 60, 2))" }
            switch part.value("metric", "percent") {
            case "time": face.lines = [time ?? percent(reading.charge)]; face.widest = [percent(1)]
            case "both": face.lines = [percent(reading.charge), time].compactMap { $0 }; face.widest = [percent(1), "88:88"]
            case "watts": face.lines = [reading.watts.map { w in let n = abs(w).formatted(.number.precision(.fractionLength(1)).locale(WidgetDates.language.locale)); return t("\(n) W", "\(n) وات") } ?? "–"]; face.widest = [t("88.8 W", "۸۸٫۸ وات")]
            default: face.lines = [percent(reading.charge)]; face.widest = [percent(1)]
            }
            face.sentence = [percent(reading.charge), reader.statusText].compactMap { $0 }.joined(separator: t(", ", "، "))
            face.isActive = reading.state != .full
            return plugged ? nil : reading.charge * 100
        case .sensors:
            let choice = part.value("sensor", "processor")
            if choice.hasPrefix("fan") {
                let fan = MenuBarFans.shared.fans.first { "fan\($0.id)" == choice }
                face.symbol = "fan"
                face.lines = [fan.map { number(Int($0.speed.rounded())) } ?? "–"]; face.widest = [number(8888)]
                face.sentence = fan.map { t("\(MenuBarFans.title($0.id)): \(face.lines[0]) turns a minute", "\(MenuBarFans.title($0.id)): \(face.lines[0]) دور در دقیقه") } ?? ""
                return nil
            }
            let place = SystemHeat.Part(rawValue: choice) ?? .processor, celsius = SystemHeat.shared.celsius(place)
            let whole = celsius.map(SystemFormat.temperature)
            face.lines = [whole.map { part.flag("unit", false) ? $0 : String($0.dropLast()) } ?? "–"]
            face.widest = [part.flag("unit", false) ? SystemFormat.temperature(100) : String(SystemFormat.temperature(100).dropLast())]
            face.sentence = whole.map { "\(place.title) \($0)" } ?? t("\(place.title) isn’t measured now", "\(place.title) الان اندازه‌گیری نمی‌شود")
            return celsius
        case .aiUsage:
            let shown = AIUsageWidget.shown(part.placed, now)
            face.isActive = shown != nil
            guard let shown else { face.sentence = t("No limits to show", "سقفی برای نمایش نیست"); return nil }
            let share = (part.flag("left", false) ? 100 - shown.used : shown.used) / 100
            face.share = share; face.lines = [percent(share)]; face.widest = [percent(1)]
            face.sentence = "\(shown.tool.name), \(shown.window.title): \(percent(share))" + (shown.window.resets.map { t(", ", "، ") + AIUsageWidget.resets($0, now) } ?? "")
            return shown.used
        case .git:
            guard let project = GitWidget.shown(part.placed) else { face.isActive = false; face.sentence = t("No project yet", "هنوز پروژه‌ای نیست"); return nil }
            guard let status = project.state.value else { face.isActive = false; face.sentence = [project.folder.name, project.state.problem?.title].compactMap { $0 }.joined(separator: ": "); return nil }
            let changes = GitWidget.changes(status), branch = cut(status.branch ?? status.commit.map { String($0.prefix(7)) } ?? "–", part.number("length", 14))
            face.isActive = !status.isClean || status.ahead + status.behind > 0
            let marks = [changes > 0 ? "•" + number(changes) : "", status.ahead > 0 ? "↑" + number(status.ahead) : "", status.behind > 0 ? "↓" + number(status.behind) : ""].filter { !$0.isEmpty }.joined(separator: " ")
            switch part.value("text", "both") {
            case "branch": face.lines = [branch]
            case "changes": face.lines = [number(changes)]
            default: face.lines = [marks.isEmpty ? branch : "\u{200E}\(branch) \(marks)"]
            }
            if status.conflicts > 0 { face.level = .alarm }
            face.sentence = "\(project.folder.name)، \(status.branch ?? ""): \(GitWidget.summary(status))"
            if !WidgetDates.language.isPersian { face.sentence = face.sentence.replacingOccurrences(of: "،", with: ",") }
            return nil
        case .devServers:
            guard let servers = SystemPorts.shared.servers else { face.isActive = false; return nil }
            face.isActive = !servers.isEmpty
            face.lines = [part.value("text", "count") == "port" ? servers.first.map { "\u{200E}:" + DevServersWidget.port($0) } ?? number(0) : number(servers.count)]
            face.sentence = servers.isEmpty ? t("No servers", "سروری نیست") : servers.prefix(4).map { "\(DevServersWidget.name($0)) \(DevServersWidget.port($0))" }.joined(separator: t(", ", "، "))
            return nil
        case .docker:
            guard let list = ContainerData.shared.state.value else { face.isActive = false; face.sentence = ContainerData.shared.state.problem?.title ?? ""; return nil }
            let running = ContainersWidget.shown(part.placed, list).count(where: \.isRunning)
            face.isActive = running > 0; face.lines = [number(running)]; face.sentence = t("\(number(running)) running", "\(number(running)) در حال اجرا")
            return nil
        case .ping:
            let ping = MenuBarPing.of(part)
            face.graph = ping.history.values
            face.widest = [t("888 ms", "۸۸۸ م‌ث")]
            switch ping.state {
            case .answered(let ms):
                let n = number(Int(ms.rounded()))
                face.lines = [t("\(n) ms", "\(n) م‌ث")]; face.sentence = "\(ping.host): \(EndpointsWidget.speed(ms))"
                return ms
            case .failed(let problem): face.symbol = "exclamationmark.triangle"; if part.warns != false { face.level = .alarm }; face.sentence = "\(ping.host): \(MenuBarPing.text(problem))"
            case .badAddress: face.symbol = "questionmark.circle"; face.sentence = t("The address isn’t valid", "نشانی درست نیست")
            case .waiting: break
            }
            return nil
        case .vpn:
            let vpn = SystemVPN.shared, names = vpn.tunnels.map { $0.name ?? $0.id }.joined(separator: t(", ", "، "))
            if part.symbol.isEmpty { face.symbol = vpn.isConnected ? "shield.fill" : "shield" }
            face.isActive = vpn.isConnected
            let state = vpn.isConnected ? t("On", "روشن") : t("Off", "خاموش")
            face.lines = [vpn.isConnected && part.value("text", "name") == "name" ? cut(names, 14) : state]
            face.sentence = vpn.isConnected ? names : t("Not connected", "وصل نیست")
            return nil
        case .wifi:
            guard let reading = MenuBarWiFi.shared.reading else { face.isActive = false; return nil }
            guard reading.isOn, let signal = reading.signal else {
                face.symbol = "wifi.slash"; face.isActive = false; face.sentence = reading.isOn ? t("Not connected", "وصل نیست") : t("Wi-Fi is off", "وای‌فای خاموش است")
                return nil
            }
            face.fill = reading.quality; face.share = reading.quality
            let rate = number(Int(reading.rate.rounded()))
            switch part.value("metric", "quality") {
            case "signal": face.lines = ["\u{200E}\(number(signal))"]; face.widest = ["\u{200E}\(number(-88))"]
            case "rate": face.lines = [t("\(rate) Mbps", "\(rate) مگابیت")]; face.widest = [t("8,888 Mbps", "۸٬۸۸۸ مگابیت")]
            default: face.lines = [percent(reading.quality)]; face.widest = [percent(1)]
            }
            face.sentence = t("Quality \(percent(reading.quality)), \(signal) dBm", "کیفیت \(percent(reading.quality))، \u{200E}\(number(signal)) dBm\u{200F}")
            return Double(signal)
        case .uptime:
            let seconds = part.value("count", "start") == "awake" ? SystemUptime.awake : SystemUptime.sinceStart, minutes = Int(seconds / 60)
            let days = number(minutes / 1440), hours = number(minutes / 60 % 24)
            face.lines = switch part.value("format", "two") {
            case "days": [CountdownWidget.dayWord(minutes / 1440)]
            case "clock": ["\(WidgetDates.digits(minutes / 60)):\(WidgetDates.digits(minutes % 60, 2))"]
            default: minutes >= 1440 ? [t("\(days)d \(hours)h", "\(days) روز و \(hours) ساعت")] : [t("\(hours)h \(number(minutes % 60))m", "\(hours) ساعت و \(number(minutes % 60)) دقیقه")]
            }
            face.sentence = SystemFormat.duration(seconds)
            return seconds / 86_400
        case .deviceBatteries: return devices(&face, part)
        case .eject:
            let drives = drives(part)
            face.isActive = !drives.isEmpty; face.lines = [number(drives.count)]
            face.sentence = drives.isEmpty ? t("Nothing to eject", "چیزی برای خارج کردن نیست") : drives.map(\.name).joined(separator: t(", ", "، "))
            return nil
        default: return personal(&face, part, now)
        }
    }

    /// Each bar warns when the item of its own kind would. The overview's own levels are for the processor and graphics. A full battery is good news, so it never warns here.
    static func overviewLevel(_ kind: MenuBarKind, _ share: Double?, free: Int64?, _ part: MenuBarPart) -> MenuBarLevel {
        guard let share, let measure = kind.measure else { return .normal }
        return switch kind {
        case .cpu, .gpu: measure.level(share * 100, warn: part.warnAt, alarm: part.alarmAt)
        case .memory: measure.level(share * 100, warn: nil, alarm: nil)
        case .disk: free.map { measure.level(Double($0) / 1e9, warn: nil, alarm: nil) } ?? .normal
        default: .normal
        }
    }

    private static func take(_ face: inout MenuBarFace, _ share: Double?, _ part: MenuBarPart, _ history: [Double]) {
        face.share = share; face.graph = history; face.top = 1
        face.lines = [share.map { Self.share($0, part) } ?? "–"]; face.widest = widestShare(part)
    }

    static func drives(_ part: MenuBarPart) -> [SystemVolumes.Volume] {
        let ignored = part.value("ignored", "").split(whereSeparator: { ",،;\n".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return SystemVolumes.shared.volumes.filter { volume in !ignored.contains { $0.caseInsensitiveCompare(volume.name) == .orderedSame } }
    }

    private static func disk(_ face: inout MenuBarFace, _ part: MenuBarPart) -> Double? {
        let activity = SystemDiskActivity.shared, metric = part.value("metric", "free")
        face.graph = activity.readHistory.values; face.under = activity.writeHistory.values
        if metric == "speed" {
            let read = activity.speed.map { speed($0.incoming, disk: true) }, write = activity.speed.map { speed($0.outgoing, disk: true) }
            face.lines = [arrow(true, write ?? "–"), arrow(false, read ?? "–")]
            face.widest = face.lines.map { _ in arrow(true, speed(888_800_000, disk: true)) }
            if let read, let write { face.sentence = t("Reading \(read), writing \(write)", "خواندن \(read)، نوشتن \(write)") }
            return nil
        }
        var free = SystemStorage.shared.free, used = SystemStorage.shared.usedShare
        let path = part.value("volume", "")
        if !path.isEmpty {
            let volume = SystemVolumes.shared.volumes.first { $0.url.path(percentEncoded: false) == path }
            free = volume?.free; used = volume.flatMap { $0.total > 0 ? 1 - Double($0.free) / Double($0.total) : nil }
            if volume == nil { face.sentence = t("This disk isn’t connected", "این دیسک وصل نیست") }
        }
        face.share = used
        if metric == "used" { face.lines = [used.map(percent) ?? "–"]; face.widest = [percent(1)] }
        else { face.lines = [free.map(SystemFormat.storage) ?? "–"]; face.widest = [SystemFormat.storage(888_800_000_000)] }
        if let free, let used { face.sentence = t("\(SystemFormat.storage(free)) free, \(percent(used)) used", "\(SystemFormat.storage(free)) خالی، \(percent(used)) پر") }
        return free.map { Double($0) / 1e9 }
    }

    private static func devices(_ face: inout MenuBarFace, _ part: MenuBarPart) -> Double? {
        var all = SystemAccessories.shared.accessories
        if part.flag("mac", false), let own = SystemBattery.shared.reading { all.append(.init(id: "mac", name: t("This Mac", "همین مک"), charge: own.charge, isCharging: own.state != .onBattery, symbol: "laptopcomputer")) }
        all.sort { $0.charge < $1.charge }
        guard let lowest = all.first else { face.isActive = false; face.sentence = t("No accessory is reporting its battery.", "هیچ وسیله‌ای شارژ باتری‌اش را گزارش نمی‌کند."); return nil }
        if part.value("which", "lowest") == "all" {
            face.lines = [all.map { percent($0.charge) }.joined(separator: "  ")]
            face.bars = all.map { .init(share: $0.charge) }
        } else { face.lines = [percent(lowest.charge)]; face.widest = [percent(1)]; if part.symbol.isEmpty { face.symbol = lowest.symbol } }
        face.share = lowest.charge
        face.sentence = all.map { "\($0.name) \(percent($0.charge))" }.joined(separator: t(", ", "، "))
        return lowest.isCharging == true ? nil : lowest.charge * 100
    }

    // MARK: Time, tasks and tools

    private static func personal(_ face: inout MenuBarFace, _ part: MenuBarPart, _ now: Date) -> Double? {
        let store = SharedStore.shared, length = part.number("length", 18)
        switch part.kind {
        case .calendar:
            let data = CalendarData.shared
            guard let events = data.state.value else { face.isActive = false; face.lines = data.state.problem == nil ? ["–"] : [t("Connect", "اتصال")]; face.sentence = data.state.problem?.title ?? ""; return nil }
            guard let event = CalendarData.next(in: events, at: now), event.start.timeIntervalSince(now) <= part.number("within", 24) * 3600 else {
                face.isActive = false; face.lines = [t("Free", "آزاد")]; face.sentence = t("Nothing next", "برنامه‌ای نیست"); return nil
            }
            let name = event.title.isEmpty ? t("No title", "بدون عنوان") : event.title, short = cut(name, length)
            let when = UpNextWidget.when(event, now), time = WidgetDates.time(event.start, twelve: WidgetDates.usesTwelveHours(part.placed))
            face.lines = switch part.value("text", "until") {
            case "time": [WidgetDates.row([short, time])]
            case "name": [short]
            case "left": [when]
            default: [WidgetDates.row([short, when])]
            }
            face.sentence = WidgetDates.row([name, time, when])
            return event.start > now ? event.start.timeIntervalSince(now) / 60 : nil
        case .worldClocks:
            let cities = WidgetMemory.shared.saved.cities.compactMap { id in SunPlace.cities.first { $0.id == id } }.prefix(Int(part.number("count", 1)))
            let twelve = WidgetDates.usesTwelveHours(part.placed)
            func time(_ zone: TimeZone) -> String { WidgetDates.time(now, twelve: twelve, marker: false, zone: zone) }
            if cities.isEmpty { face.lines = [time(.current)]; face.sentence = t("No city yet. Choose cities in its panel.", "هنوز شهری نیست. شهرها را در پنجره‌اش انتخاب کنید."); return nil }
            let names = part.value("names", "short")
            face.lines = [cities.map { city in names == "none" ? time(city.timeZone) : "\(names == "short" ? cut(city.title, 4).replacingOccurrences(of: "…", with: "") : city.title) \(time(city.timeZone))" }.joined(separator: "  ")]
            face.sentence = cities.map { "\($0.title) \(time($0.timeZone))" }.joined(separator: t(", ", "، "))
            return nil
        case .date:
            face.lines = [MenuBarDates.text(now, part)]
            face.sentence = WidgetDates.text(now, "EEEEdMMMMy", WidgetDates.calendar(part.placed))
            return nil
        case .countdown:
            guard let next = CountdownWidget.shown(part.placed, now) else { face.isActive = false; face.sentence = t("No dates yet", "هنوز تاریخی نیست"); return nil }
            let left = CountdownWidget.text(next.day(), now, part.placed)
            if part.symbol.isEmpty { face.symbol = next.symbol }
            face.lines = [part.flag("name", false) ? WidgetDates.row([cut(next.title, part.number("length", 14)), left]) : left]
            face.sentence = "\(next.title): \(left)"
            let days = CountdownWidget.days(to: next.day(), now, WidgetDates.calendar(part.placed))
            return days >= 0 ? Double(days) : nil
        case .sunMoon:
            let place = MoonWidget.place, moon = MoonMath.day(now)
            if part.value("text", "sun") == "moon" {
                if part.symbol.isEmpty { face.symbol = moon.phase.symbol(southern: MoonWidget.isSouthern(part.placed)) }
                face.lines = [percent(moon.lit)]; face.widest = [percent(1)]; face.sentence = "\(moon.phase.title), \(percent(moon.lit))"
                return nil
            }
            guard let place else { face.sentence = t("Choose a city", "شهری را انتخاب کنید"); return nil }
            guard let next = SunMath.next(after: now, latitude: place.latitude, longitude: place.longitude, zone: place.timeZone) else { face.sentence = t("The sun neither rises nor sets this week", "این هفته خورشید نه طلوع می‌کند و نه غروب"); return nil }
            let time = WidgetDates.time(next.date, twelve: WidgetDates.usesTwelveHours(part.placed), marker: false, zone: place.timeZone)
            if part.symbol.isEmpty { face.symbol = next.isSunrise ? "sunrise" : "sunset" }
            if part.value("text", "sun") == "light" {
                let left = WidgetDates.ahead(next.date.timeIntervalSince(now))
                face.lines = ["\(left.figure) \(left.unit)"]
            } else { face.lines = [time]; face.widest = ["88:88"] }
            face.sentence = next.isSunrise ? t("Sunrise at \(time) in \(place.english)", "طلوع ساعت \(time) در \(place.persian)") : t("Sunset at \(time) in \(place.english)", "غروب ساعت \(time) در \(place.persian)")
            return nil
        case .timers:
            guard let timer = TimerWidget.shown else { face.isActive = false; face.lines = [""]; face.sentence = t("No timer is running", "تایمری در کار نیست"); return nil }
            let left = timer.hasRung ? t("Done", "تمام") : WidgetDates.left(timer.remaining(at: now))
            if part.symbol.isEmpty { face.symbol = timer.hasRung ? "bell.fill" : timer.isPaused ? "pause.fill" : "timer" }
            face.lines = [part.flag("label", false) && !timer.label.isEmpty ? "\(cut(timer.label, 14)) \(left)" : left]
            if !part.flag("label", false), !timer.hasRung { face.widest = [timer.duration >= 3600 ? "8:88:88" : "88:88"] }
            face.share = 1 - timer.progress(at: now)
            if timer.hasRung { face.level = .warn }
            face.sentence = [timer.label, timer.hasRung ? t("Time’s up", "زمان تمام شد") : left].filter { !$0.isEmpty }.joined(separator: t(", ", "، "))
            return nil
        case .stopwatch:
            let watch = store.stopwatch, elapsed = watch.elapsed(at: now)
            face.isActive = elapsed > 0
            face.lines = [elapsed > 0 ? WidgetDates.countdown(elapsed) : ""]
            if elapsed > 0 { face.widest = [elapsed >= 3600 ? "8:88:88" : "88:88"] }
            face.sentence = watch.isRunning ? t("Running, \(face.lines[0])", "در حال شمارش، \(face.lines[0])") : elapsed > 0 ? t("Paused, \(face.lines[0])", "متوقف، \(face.lines[0])") : t("Not started", "شروع نشده")
            return nil
        case .keepAwake:
            let session = store.awake
            if part.symbol.isEmpty { face.symbol = session == nil ? "cup.and.saucer" : "cup.and.saucer.fill" }
            face.isActive = session != nil
            guard let session else { face.lines = [t("Off", "خاموش")]; face.sentence = t("The Mac may sleep", "مک می‌تواند بخوابد"); return nil }
            if let end = session.end { let left = WidgetDates.ahead(end.timeIntervalSince(now)); face.lines = ["\(left.figure) \(left.unit)"] } else { face.lines = [t("On", "روشن")] }
            face.share = session.end.map { min(1, max(0, $0.timeIntervalSince(now) / max(60, part.number("minutes", 0) * 60))) } ?? 1
            face.sentence = t("Awake, \(face.lines[0])", "بیدار، \(face.lines[0])")
            return nil
        case .nowPlaying:
            guard let track = NowPlayingData.shared.state.value else {
                face.isActive = false; face.lines = [""]; face.sentence = NowPlayingData.shared.state.problem?.title ?? t("Nothing is playing", "چیزی پخش نمی‌شود"); return nil
            }
            face.isActive = track.state == .playing
            if part.symbol.isEmpty { face.symbol = track.state == .playing ? "music.note" : "pause.fill" }
            let title = track.title.isEmpty ? track.player.title : track.title
            let whole = switch part.value("text", "both") { case "title": title; case "artist": track.artist.isEmpty ? title : track.artist; default: [title, track.artist].filter { !$0.isEmpty }.joined(separator: " – ") }
            face.lines = [cut(whole, part.number("length", 24))]
            if let duration = track.duration, duration > 0 { face.share = track.position(at: now) / duration }
            face.sentence = [title, track.artist, track.state == .playing ? "" : t("paused", "متوقف")].filter { !$0.isEmpty }.joined(separator: t(", ", "، "))
            return nil
        case .notes:
            let first = NoteWidget.shown(part.placed).flatMap { NoteWidget.lines($0).first }
            face.isActive = first != nil; face.lines = [first.map { cut($0, length) } ?? ""]
            face.sentence = first.map { cut($0, 80) } ?? t("No note yet", "هنوز یادداشتی نیست")
            return nil
        case .todos:
            let all = store.todos, open = all.filter { !$0.isDone }
            face.isActive = !open.isEmpty
            face.lines = [part.value("text", "count") == "first" ? open.first.map { cut($0.text, length) } ?? "" : number(open.count)]
            if !all.isEmpty { face.share = Double(all.count - open.count) / Double(all.count) }
            face.sentence = open.isEmpty ? t("Nothing to do", "کاری نمانده") : t("\(number(open.count)) open", "\(number(open.count)) کار باز")
            return Double(open.count)
        case .shelf:
            face.isActive = !store.shelf.isEmpty; face.lines = [number(store.shelf.count)]
            if part.symbol.isEmpty { face.symbol = store.shelf.isEmpty ? "tray" : "tray.full" }
            face.sentence = store.shelf.isEmpty ? t("The shelf is empty", "قفسه خالی است") : t("\(number(store.shelf.count)) on the shelf", "\(number(store.shelf.count)) مورد در قفسه")
            return nil
        case .colors:
            let last = store.colors.first
            face.lines = [last.map { "\u{200E}" + ColorPickerWidget.text($0, part.value("format", "hex") == "swift" ? "hex" : part.value("format", "hex")) } ?? ""]
            if let last, (part.style ?? part.kind.style) != .symbol, part.symbol.isEmpty { face.picture = .color(last) }
            face.sentence = last.map { t("Last color \($0.hex)", "آخرین رنگ \($0.hex)") } ?? t("Pick a color from the screen", "برداشتن رنگ از صفحه")
            return nil
        case .appearance:
            let dark = MacAppearance.shared.isDark
            if part.symbol.isEmpty { face.symbol = dark ? "moon.fill" : "sun.max.fill" }
            face.lines = [dark ? t("Dark", "تیره") : t("Light", "روشن")]; face.sentence = face.lines[0]
            return nil
        case .reminders:
            let data = MenuBarReminders.shared
            guard let all = data.entries else { face.isActive = false; face.lines = [""]; face.sentence = data.problem == nil ? "" : t("Reminders aren’t connected", "یادآورها وصل نشده‌اند"); return nil }
            let due = MenuBarReminders.shown(all, part, now), late = due.count { MenuBarReminders.isLate($0, now) }
            face.isActive = !due.isEmpty; face.lines = [number(due.count)]
            if late > 0 { face.level = .warn }
            face.sentence = due.isEmpty ? t("Nothing due today", "امروز سررسیدی نیست") : t("\(number(due.count)) due", "\(number(due.count)) سررسید") + (late > 0 ? t(", \(number(late)) late", "، \(number(late)) دیرشده") : "")
            return nil
        default: return nil
        }
    }
}

/// Dates as the date item writes them.
@MainActor enum MenuBarDates {
    static let formats = ["EEEd", "EEEdMMM", "dMMM", "EEEEd", "EEEEdMMMM", "d", "EEE"]

    static func text(_ date: Date, _ part: MenuBarPart) -> String {
        let calendar = calendar(part)
        var pieces = [WidgetDates.text(date, part.value("format", "EEEdMMM"), calendar)]
        if part.flag("week", false) { let week = number(calendar.component(.weekOfYear, from: date)); pieces.append(t("W\(week)", "هفتهٔ \(week)")) }
        if part.flag("time", false) { pieces.append(WidgetDates.time(date, twelve: WidgetDates.usesTwelveHours(part.placed))) }
        return pieces.count == 1 ? pieces[0] : pieces.joined(separator: "  ")
    }
    static func example(_ format: String) -> String { WidgetDates.text(.now, format, WidgetDates.calendar(PlacedWidget(kind: "clock"))) }
    static func calendar(_ part: MenuBarPart, mac: Calendar = .current) -> Calendar {
        var calendar = WidgetDates.calendar(part.placed)
        let day = Int(part.value("weekStart", "auto")).flatMap { (1...7).contains($0) ? $0 : nil }
        calendar.firstWeekday = day ?? mac.firstWeekday
        // The language brings its own rule for which week is the first. The region's counts, and with Monday chosen the international one.
        if calendar.identifier == .gregorian { calendar.minimumDaysInFirstWeek = day == 2 ? 4 : mac.minimumDaysInFirstWeek }
        return calendar
    }

    struct Day: Equatable, Identifiable { var date: Date, number: Int, isInMonth: Bool; var id: Date { date } }
    /// Whole weeks that cover the month `date` is in, each with its number.
    static func month(_ date: Date, _ calendar: Calendar) -> [(week: Int, days: [Day])] {
        guard let month = calendar.dateInterval(of: .month, for: date), let first = calendar.dateInterval(of: .weekOfYear, for: month.start)?.start else { return [] }
        var weeks: [(Int, [Day])] = [], start = first
        while start < month.end, weeks.count < 7 {
            let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }.map { Day(date: $0, number: calendar.component(.day, from: $0), isInMonth: month.contains($0) && $0 < month.end) }
            weeks.append((calendar.component(.weekOfYear, from: start), days))
            guard let next = calendar.date(byAdding: .day, value: 7, to: start) else { break }
            start = next
        }
        return weeks
    }
}
