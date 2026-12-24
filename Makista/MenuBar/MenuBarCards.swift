import AppKit
import MakistaKit
import SwiftUI

/// What opens under a reading: the card of the Dock's widget where there is one, and one of its own otherwise.
struct MenuBarCard: View {
    let part: MenuBarPart
    var body: some View {
        switch part.kind {
        case .memory: MenuBarMemoryCard()
        case .sensors: MenuBarHeatCard()
        case .ping: MenuBarPingCard(part: part)
        case .vpn: MenuBarVPNCard()
        case .wifi: MenuBarWiFiCard()
        case .uptime: MenuBarUptimeCard()
        case .deviceBatteries: MenuBarDevicesCard(part: part)
        case .reminders: MenuBarRemindersCard(part: part)
        case .eject: MenuBarEjectCard(part: part)
        case .sunMoon: MenuBarSunCard(part: part)
        case .date: MenuBarDateCard(part: part)
        default: if let widget = part.kind.widget { Self.card(widget, part.placed) }
        }
    }
    private static func card<W: DockWidget>(_ kind: W.Type, _ widget: PlacedWidget) -> AnyView { AnyView(kind.card(widget)) }
}

private struct MenuBarNote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}

private extension View {
    func graphBox() -> some View { background(.primary.opacity(0.05)).clipShape(RoundedRectangle(cornerRadius: 6)) }
}

// MARK: Memory

private struct MenuBarMemoryCard: View {
    private let memory = SystemMemory.shared
    var body: some View {
        WidgetCard(title: MenuBarKind.memory.title, symbol: MenuBarKind.memory.symbol) {
            if let r = memory.reading {
                VStack(alignment: .leading, spacing: 6) {
                    Text(t("\(SystemFormat.memory(r.used)) in use", "\(SystemFormat.memory(r.used)) پر است")).font(.title2.weight(.semibold))
                    stripes(r)
                    Text(t("of \(SystemFormat.memory(r.total))", "از \(SystemFormat.memory(r.total))")).font(.callout).foregroundStyle(.secondary)
                }
                HistoryGraph(values: memory.history.values, top: 1, tint: .green).frame(height: 40).graphBox()
                VStack(spacing: 6) {
                    if let p = r.pressure { CardLine(title: t("Pressure", "فشار"), value: p.title, tint: p == .normal ? nil : p == .high ? .orange : .red) }
                    line(.green, t("Apps", "برنامه‌ها"), r.app); line(.orange, t("macOS itself", "خود مک"), r.wired); line(.purple, t("Compressed", "فشرده‌شده"), r.compressed)
                    line(.gray, t("Kept ready, can be cleared", "نگه‌داشته‌شده، قابل آزادسازی"), r.cached)
                    CardLine(title: t("Moved to the disk", "منتقل‌شده به دیسک"), value: SystemFormat.memory(r.swapUsed))
                }
            } else { CardLoading() }
        }
        .watching(memory)
    }
    private func stripes(_ r: SystemMemory.Reading) -> some View {
        GeometryReader { g in
            HStack(spacing: 1) {
                ForEach([(Color.green, r.app), (.orange, r.wired), (.purple, r.compressed)], id: \.0) { color, bytes in color.frame(width: r.total > 0 ? max(0, g.size.width * Double(bytes) / Double(r.total)) : 0) }
                Color.primary.opacity(0.1)
            }
        }
        .frame(height: 8).clipShape(Capsule()).accessibilityHidden(true)
    }
    private func line(_ color: Color, _ title: String, _ bytes: Int64) -> some View {
        HStack(spacing: 7) { Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true); CardLine(title: title, value: SystemFormat.memory(bytes)) }
    }
}

// MARK: Temperature

private struct MenuBarHeatCard: View {
    private let heat = SystemHeat.shared, fans = MenuBarFans.shared
    @State private var all = false
    var body: some View {
        WidgetCard(title: MenuBarKind.sensors.title, symbol: MenuBarKind.sensors.symbol) {
            VStack(spacing: 6) {
                CardLine(title: t("In macOS’s words", "به گفتهٔ خود مک"), value: SystemHeat.stateTitle(heat.state), tint: heat.state == .nominal ? nil : .orange)
                ForEach(SystemHeat.Part.allCases) { part in
                    switch heat.figure(part) {
                    case nil: CardLine(title: part.title, value: t("Reading…", "در حال خواندن…"))
                    case .celsius(let value): CardLine(title: part.title, value: SystemFormat.temperature(value))
                    case .resting: CardLine(title: part.title, value: t("At rest", "در حال استراحت"))
                    case .missing: EmptyView()
                    }
                }
                ForEach(fans.fans) { fan in CardLine(title: MenuBarFans.title(fan.id), value: t("\(number(Int(fan.speed.rounded()))) rpm", "\(number(Int(fan.speed.rounded()))) دور در دقیقه")) }
            }
            if heat.sensors?.isEmpty == true { MenuBarNote(t("This Mac doesn’t share its sensors.", "این مک حسگرهایش را در اختیار نمی‌گذارد.")) }
            if let sensors = heat.sensors, !sensors.isEmpty {
                Button { all.toggle() } label: { Label(t("Every sensor (\(number(sensors.count)))", "همهٔ حسگرها (\(number(sensors.count)))"), systemImage: all ? "chevron.up" : "chevron.down").font(.callout) }.buttonStyle(.borderless)
                if all {
                    CardList(items: sensors, limit: 7, rowHeight: 24) { sensor in
                        HStack { Text(verbatim: "\u{2066}\(sensor.id)\u{2069}").lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary); Spacer(minLength: 8); Text(SystemFormat.temperature(sensor.celsius)).monospacedDigit() }.font(.caption)
                    }
                }
            }
        }
        .watching(heat, fans)
    }
}

// MARK: Response time

private struct MenuBarPingCard: View {
    let part: MenuBarPart
    @Environment(\.setWidgetOption) private var setOption
    @State private var host = ""
    @State private var isAsking = false
    var body: some View {
        let ping = MenuBarPing.of(part)
        WidgetCard(title: MenuBarKind.ping.title, symbol: MenuBarKind.ping.symbol) {
            HStack(alignment: .firstTextBaseline) {
                switch ping.state {
                case .answered(let ms): Text(EndpointsWidget.speed(ms)).font(.title2.weight(.semibold)).monospacedDigit()
                case .failed: Text(t("No answer", "بدون پاسخ")).font(.title3.weight(.semibold)).foregroundStyle(.red)
                case .badAddress: Text(t("The address isn’t valid", "نشانی درست نیست")).font(.title3.weight(.semibold)).foregroundStyle(.orange)
                case .waiting: Text(t("Asking…", "در حال پرسیدن…")).font(.title3).foregroundStyle(.secondary)
                }
                Spacer()
                Text(verbatim: "\u{2066}\(ping.host)\u{2069}").font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            if case .failed(let problem) = ping.state { MenuBarNote(MenuBarPing.text(problem)) }
            HistoryGraph(values: ping.history.values, tint: .teal).frame(height: 44).graphBox()
            let values = ping.history.values
            if let low = values.min(), let high = values.max() {
                VStack(spacing: 6) {
                    CardLine(title: t("Fastest", "سریع‌ترین"), value: EndpointsWidget.speed(low)); CardLine(title: t("Average", "میانگین"), value: EndpointsWidget.speed(values.reduce(0, +) / Double(values.count)))
                    CardLine(title: t("Slowest", "کندترین"), value: EndpointsWidget.speed(high)); CardLine(title: t("Unanswered", "بی‌پاسخ"), value: number(ping.lost), tint: ping.lost > 0 ? .orange : nil)
                }
            }
            if let setOption {
                HStack {
                    TextField(t("Address", "نشانی"), text: $host, prompt: Text(verbatim: MenuBarPing.usualHost)).labelsHidden().textFieldStyle(.roundedBorder).leftToRight()
                        .onSubmit { if MenuBarEcho.host(host) != nil { setOption("host", host.trimmingCharacters(in: .whitespaces)) } }
                    Button(t("Ask", "بپرس")) { if MenuBarEcho.host(host) != nil { setOption("host", host.trimmingCharacters(in: .whitespaces)) } }.disabled(MenuBarEcho.host(host) == nil || host == ping.host)
                }
            }
        } accessory: {
            if isAsking { ProgressView().controlSize(.small) }
            else { IconButton(symbol: "arrow.clockwise", label: t("Ask again now", "پرسیدن دوباره")) { isAsking = true; Task { await ping.refresh(); isAsking = false } } }
        }
        .holding([part]).onAppear { host = ping.host }
    }
}

// MARK: Connections

private struct MenuBarVPNCard: View {
    private let vpn = SystemVPN.shared
    var body: some View {
        WidgetCard(title: MenuBarKind.vpn.title, symbol: vpn.isConnected ? "shield.fill" : "shield") {
            if vpn.tunnels.isEmpty {
                CardEmpty(symbol: "shield.slash", title: t("Not connected", "وصل نیست"), advice: t("When a VPN connects, it shows up here.", "وقتی یک VPN وصل شود، این‌جا دیده می‌شود."))
            } else {
                CardList(items: vpn.tunnels, limit: 5) { tunnel in
                    HStack(spacing: 9) {
                        Image(systemName: "shield.fill").foregroundStyle(.green)
                        RowText(title: tunnel.name ?? t("VPN", "VPN"), detail: "\u{2066}\(tunnel.id)\u{2069}")
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .watching(vpn)
    }
}

private struct MenuBarWiFiCard: View {
    private let wifi = MenuBarWiFi.shared
    var body: some View {
        WidgetCard(title: MenuBarKind.wifi.title, symbol: MenuBarKind.wifi.symbol) {
            if let r = wifi.reading {
                if let signal = r.signal {
                    HStack(spacing: 14) {
                        Image(systemName: "wifi", variableValue: r.quality).font(.system(size: 34, weight: .medium)).foregroundStyle(tint(r.quality)).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(word(r.quality)).font(.title3.weight(.semibold))
                            Text(percent(r.quality)).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    VStack(spacing: 6) {
                        CardLine(title: t("Strength", "قدرت"), value: dbm(signal))
                        if let noise = r.noise { CardLine(title: t("Noise", "نویز"), value: dbm(noise)) }
                        if r.rate > 0 { CardLine(title: t("Speed of the link", "سرعت اتصال"), value: t("\(number(Int(r.rate.rounded()))) Mbps", "\(number(Int(r.rate.rounded()))) مگابیت در ثانیه")) }
                        if let channel = r.channel { CardLine(title: t("Channel", "کانال"), value: number(channel)) }
                        if let band = r.band { CardLine(title: t("Band", "باند"), value: t("\(number(band)) GHz", "\(number(band)) گیگاهرتز")) }
                    }
                } else {
                    CardEmpty(symbol: "wifi.slash", title: r.isOn ? t("Not connected", "وصل نیست") : t("Wi-Fi is off", "وای‌فای خاموش است"), advice: "")
                }
                MenuBarNote(t("macOS gives a network’s name only to apps that know where you are, so it isn’t asked for.", "مک نام شبکه را فقط به برنامه‌هایی می‌دهد که مکان شما را بدانند؛ پس پرسیده نمی‌شود."))
            } else { CardLoading() }
        }
        .watching(wifi)
    }
    private func dbm(_ value: Int) -> String { "\u{2066}\(number(value)) dBm\u{2069}" }
    private func word(_ q: Double) -> String { q >= 0.75 ? t("Very good", "خیلی خوب") : q >= 0.5 ? t("Good", "خوب") : q >= 0.25 ? t("Weak", "ضعیف") : t("Very weak", "خیلی ضعیف") }
    private func tint(_ q: Double) -> Color { q >= 0.5 ? .green : q >= 0.25 ? .orange : .red }
}

// MARK: The Mac

private struct MenuBarUptimeCard: View {
    var body: some View {
        WidgetCard(title: MenuBarKind.uptime.title, symbol: MenuBarKind.uptime.symbol) {
            Ticking(every: 60) { now in
                let since = SystemUptime.sinceStart, awake = min(since, SystemUptime.awake), began = now.addingTimeInterval(-since)
                Text(SystemFormat.duration(since)).font(.title2.weight(.semibold))
                CardBar(share: since > 0 ? awake / since : 0)
                VStack(spacing: 6) {
                    CardLine(title: t("Awake", "بیدار"), value: SystemFormat.duration(awake)); CardLine(title: t("Asleep", "در خواب"), value: SystemFormat.duration(since - awake))
                    CardLine(title: t("Started", "روشن شده"), value: "\(WidgetDates.text(began, "EEEdMMMM", WidgetDates.calendar(PlacedWidget(kind: "clock"))))\(t(", ", "، "))\(WidgetDates.time(began, twelve: WidgetDates.usesTwelveHours(PlacedWidget(kind: "clock"))))")
                }
            }
        }
    }
}

private struct MenuBarDevicesCard: View {
    let part: MenuBarPart
    private let accessories = SystemAccessories.shared, battery = SystemBattery.shared
    var body: some View {
        let low = (part.warnAt ?? 20) / 100, all = accessories.accessories.sorted { $0.charge < $1.charge }
        WidgetCard(title: MenuBarKind.deviceBatteries.title, symbol: MenuBarKind.deviceBatteries.symbol) {
            if all.isEmpty {
                CardEmpty(symbol: "headphones", title: t("Nothing is reporting", "گزارشی نرسیده"), advice: t("Batteries of a mouse, keyboard or headphones show up when macOS shares them.", "باتری ماوس، کیبورد یا هدفون، اگر مک آن را در اختیار بگذارد، این‌جا دیده می‌شود."))
            } else {
                CardList(items: all, limit: 6, rowHeight: 46) { item in row(item.name, item.symbol, item.charge, item.isCharging == true, low) }
            }
            if part.flag("mac", false), let own = battery.reading { Divider(); row(t("This Mac", "همین مک"), "laptopcomputer", own.charge, own.state != .onBattery, low) }
        }
        .watching(accessories, battery)
    }
    private func row(_ name: String, _ symbol: String, _ charge: Double, _ isCharging: Bool, _ low: Double) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).frame(width: 24)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(name).lineLimit(1); Spacer(minLength: 6)
                    if isCharging { Image(systemName: "bolt.fill").foregroundStyle(.green).accessibilityLabel(t("Charging", "در حال شارژ")) }
                    Text(percent(charge)).monospacedDigit()
                }
                .font(.callout)
                CardBar(share: charge, tint: charge <= low && !isCharging ? .red : .green)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct MenuBarEjectCard: View {
    let part: MenuBarPart
    private let volumes = SystemVolumes.shared
    @State private var message: String?
    var body: some View {
        let drives = MenuBarFaces.drives(part)
        WidgetCard(title: MenuBarKind.eject.title, symbol: MenuBarKind.eject.symbol) {
            if drives.isEmpty {
                CardEmpty(symbol: "eject", title: t("Nothing to eject", "چیزی برای خارج کردن نیست"), advice: t("Drives, disk images and shared folders show up here.", "درایوها، دیسک‌های مجازی و پوشه‌های اشتراکی این‌جا دیده می‌شوند."))
            } else {
                CardList(items: drives, limit: 5) { volume in
                    HStack(spacing: 8) {
                        Image(systemName: volume.kind.symbol).frame(width: 22)
                        RowText(title: volume.name, detail: volume.total > 0 ? t("\(SystemFormat.storage(volume.free)) free", "\(SystemFormat.storage(volume.free)) خالی") : "")
                        Spacer(minLength: 4)
                        IconButton(symbol: "folder", label: t("Show in Finder", "نمایش در Finder")) { NSWorkspace.shared.open(volume.url) }
                        if volumes.ejecting.contains(volume.url) { ProgressView().controlSize(.small) }
                        else { IconButton(symbol: "eject.fill", label: t("Eject \(volume.name)", "خارج کردن \(volume.name)")) { eject([volume]) } }
                    }
                }
                if drives.count > 1 { Button { eject(drives) } label: { Text(t("Eject All", "خارج کردن همه")).frame(maxWidth: .infinity) }.disabled(!volumes.ejecting.isEmpty) }
            }
            if let message { Text(message).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
        }
        .watching(volumes)
    }
    private func eject(_ drives: [SystemVolumes.Volume]) {
        message = nil
        Task {
            var problems: [String] = []
            for drive in drives {
                // One drive can hold several volumes, and the first takes the others along.
                guard await volumes.isMounted(drive.url) else { continue }
                if let problem = await volumes.eject(drive) { problems.append(problem) }
            }
            message = problems.isEmpty ? nil : problems.joined(separator: "\n")
        }
    }
}

// MARK: Reminders

private struct MenuBarRemindersCard: View {
    let part: MenuBarPart
    private let data = MenuBarReminders.shared
    @Environment(\.setWidgetOption) private var setOption
    var body: some View {
        WidgetCard(title: MenuBarKind.reminders.title, symbol: MenuBarKind.reminders.symbol) {
            switch data.problem {
            case .notAsked:
                CardEmpty(symbol: "list.bullet.circle", title: t("Reminders aren’t connected", "یادآورها وصل نشده‌اند"), advice: t("macOS will ask whether Makista may read them. They stay on this Mac.", "مک می‌پرسد آیا مکیستا اجازهٔ خواندنشان را دارد. یادآورها روی همین مک می‌مانند.")) {
                    Button(t("Connect Reminders", "اتصال یادآورها")) { Task { await data.connect() } }
                }
            case .denied:
                CardEmpty(symbol: "hand.raised", title: t("Reminders may not be read", "اجازهٔ خواندن یادآورها نیست"), advice: t("In System Settings, open Privacy & Security, then Reminders, and turn Makista on.", "در تنظیمات سیستم، به Privacy & Security و سپس Reminders بروید و مکیستا را روشن کنید.")) { SystemSettingsButton(page: "Reminders") }
            case .unavailable:
                CardEmpty(symbol: "exclamationmark.circle", title: t("This copy can’t ask for Reminders", "این نسخه نمی‌تواند اجازهٔ یادآورها را بگیرد"), advice: t("Install the newest version of Makista.", "تازه‌ترین نسخهٔ مکیستا را نصب کنید."))
            case nil:
                if let all = data.entries {
                    let now = Date.now, due = MenuBarReminders.shown(all, part, now)
                    if due.isEmpty { CardEmpty(symbol: "checkmark.circle", title: t("Nothing due today", "امروز سررسیدی نیست"), advice: "") }
                    else {
                        CardList(items: due, limit: 7) { entry in
                            HStack(spacing: 9) {
                                IconButton(symbol: "circle", label: t("Tick off \(entry.title)", "انجام شد: \(entry.title)")) { data.tick(entry) }.foregroundStyle(Color(islandHex: entry.color))
                                RowText(title: entry.title.isEmpty ? t("No title", "بدون عنوان") : entry.title, detail: detail(entry, now))
                            }
                        }
                    }
                } else { CardLoading() }
                ForEach(data.ticked.suffix(3)) { entry in
                    HStack { Label(entry.title, systemImage: "checkmark.circle.fill").font(.callout).foregroundStyle(.secondary).lineLimit(1); Spacer(); Button(t("Undo", "واگرد")) { data.untick(entry) }.controlSize(.small) }
                }
                if let failure = data.failure { Text(failure).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            }
        } accessory: {
            if data.problem == nil, data.lists.count > 1, let setOption {
                Menu {
                    let hidden = Set(part.value("hidden", "").split(separator: "\n").map(String.init))
                    ForEach(data.lists) { list in
                        Toggle(list.title, isOn: Binding(get: { !hidden.contains(list.id) }, set: { on in setOption("hidden", (on ? hidden.subtracting([list.id]) : hidden.union([list.id])).sorted().joined(separator: "\n")) }))
                    }
                } label: { Image(systemName: "line.3.horizontal.decrease.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(t("Lists", "فهرست‌ها")).help(t("Lists", "فهرست‌ها"))
            }
        }
        .task { await data.watch() }.onDisappear { data.forgetTicked() }
    }
    private func detail(_ entry: MenuBarReminders.Entry, _ now: Date) -> String {
        let clock = PlacedWidget(kind: "clock"), late = MenuBarReminders.isLate(entry, now)
        let when = entry.due.map { due in late ? t("Late, \(WidgetDates.text(due, "dMMMM", WidgetDates.calendar(clock)))", "دیرشده، \(WidgetDates.text(due, "dMMMM", WidgetDates.calendar(clock)))") : entry.hasTime ? WidgetDates.time(due, twelve: WidgetDates.usesTwelveHours(clock)) : t("Today", "امروز") } ?? ""
        return WidgetDates.row([when, entry.list])
    }
}

// MARK: Sun and moon

private struct MenuBarSunCard: View {
    let part: MenuBarPart
    @Bindable private var data = DataStore.shared
    private let location = MenuBarLocation.shared
    var body: some View {
        let twelve = WidgetDates.usesTwelveHours(part.placed), calendar = WidgetDates.calendar(part.placed)
        WidgetCard(title: MenuBarKind.sunMoon.title, symbol: MenuBarKind.sunMoon.symbol) {
            Ticking(every: 60) { now in
                if let place = MoonWidget.place {
                    let sun = SunMath.day(now, latitude: place.latitude, longitude: place.longitude, zone: place.timeZone)
                    let time: (Date?) -> String = { date in date.map { WidgetDates.time($0, twelve: twelve, zone: place.timeZone) } ?? "–" }
                    Text(place.title).font(.callout.weight(.medium)).foregroundStyle(.secondary)
                    if sun.kind == .normal, let rise = sun.sunrise, let set = sun.sunset {
                        SunArc(share: now.timeIntervalSince(rise) / max(1, set.timeIntervalSince(rise))).frame(height: 74)
                        HStack {
                            Label(time(rise), systemImage: "sunrise.fill").accessibilityLabel(t("Sunrise", "طلوع")).accessibilityValue(time(rise)); Spacer()
                            Label(time(set), systemImage: "sunset.fill").accessibilityLabel(t("Sunset", "غروب")).accessibilityValue(time(set))
                        }
                        // The day runs from left to right in the drawing, so its ends do too.
                        .font(.callout.weight(.medium)).monospacedDigit().leftToRight()
                        VStack(spacing: 6) {
                            CardLine(title: t("Daylight", "طول روز"), value: SystemFormat.duration(sun.dayLength))
                            CardLine(title: t("First light", "سپیده"), value: time(sun.dawn)); CardLine(title: t("Last light", "پایان روشنایی"), value: time(sun.dusk))
                        }
                    } else { Text(sun.kind == .alwaysUp ? t("The sun doesn’t set today.", "خورشید امروز غروب نمی‌کند.") : t("The sun doesn’t rise today.", "خورشید امروز طلوع نمی‌کند.")).font(.callout) }
                } else { MenuBarNote(t("No city of this Mac’s time zone is known. Choose one below.", "شهری در منطقهٔ زمانی این مک شناخته نشد. از پایین یکی را انتخاب کنید.")) }
                Divider()
                let moon = MoonMath.day(now)
                HStack(spacing: 12) {
                    MoonDisc(day: moon, southern: MoonWidget.isSouthern(part.placed)).frame(width: 46, height: 46)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(moon.phase.title).font(.callout.weight(.semibold))
                        Text(t("\(percent(moon.lit)) lit", "\(percent(moon.lit)) روشن")).font(.callout).foregroundStyle(.secondary)
                    }
                }
                VStack(spacing: 6) {
                    CardLine(title: t("Next full moon", "ماه کامل بعدی"), value: WidgetDates.text(moon.nextFull, "EEEdMMMM", calendar))
                    CardLine(title: t("Next new moon", "ماه نو بعدی"), value: WidgetDates.text(moon.nextNew, "EEEdMMMM", calendar))
                }
            }
            Divider()
            HStack {
                Picker(t("Place", "مکان"), selection: $data.settings.sunPlace) { MenuBarPlaceChoices() }.labelsHidden().accessibilityLabel(t("Place", "مکان"))
                if location.state == .asking { ProgressView().controlSize(.small) }
                else if MenuBarLocation.canAsk { IconButton(symbol: "location", label: t("Use where this Mac is. macOS asks first.", "استفاده از مکان این مک. مک اول می‌پرسد.")) { location.use() } }
            }
            if location.state == .denied { MenuBarNote(t("Makista may not know where this Mac is. You can choose a city instead.", "مکیستا اجازهٔ دانستن مکان این مک را ندارد. می‌توانید به‌جایش شهری انتخاب کنید.")) }
            if location.state == .failed { MenuBarNote(t("The place wasn’t found. Try again, or choose a city.", "مکان پیدا نشد. دوباره امتحان کنید یا شهری انتخاب کنید.")) }
        }
    }
}

/// The time zone's own city, the cities, and a place found by location.
struct MenuBarPlaceChoices: View {
    var body: some View {
        Text(t("By time zone", "از روی منطقهٔ زمانی")).tag(SunPlace?.none)
        if let own = DataStore.shared.settings.sunPlace, !SunPlace.cities.contains(own) { Text(own.title).tag(SunPlace?.some(own)) }
        ForEach(SunPlace.cities.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }) { Text($0.title).tag(SunPlace?.some($0)) }
    }
}

/// The sun's way over the day, and where on it the sun is.
private struct SunArc: View {
    let share: Double
    var body: some View {
        Canvas { context, size in
            let floor = size.height - 12, wide = size.width - 24
            func point(_ s: Double) -> CGPoint { CGPoint(x: 12 + wide * s, y: floor - sin(max(0, min(1, s)) * .pi) * (floor - 10)) }
            let way = Path { p in for i in 0...60 { let q = point(Double(i) / 60); if i == 0 { p.move(to: q) } else { p.addLine(to: q) } } }
            context.stroke(way, with: .color(.primary.opacity(0.18)), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 5]))
            context.stroke(Path { $0.move(to: CGPoint(x: 0, y: floor)); $0.addLine(to: CGPoint(x: size.width, y: floor)) }, with: .color(.primary.opacity(0.25)), lineWidth: 1)
            guard share > 0, share < 1 else { return }
            context.stroke(way.trimmedPath(from: 0, to: share), with: .color(.orange), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            let sun = point(share)
            context.fill(Path(ellipseIn: CGRect(x: sun.x - 7, y: sun.y - 7, width: 14, height: 14)), with: .color(.yellow))
            context.stroke(Path(ellipseIn: CGRect(x: sun.x - 7, y: sun.y - 7, width: 14, height: 14)), with: .color(.orange), lineWidth: 1.5)
        }
        .leftToRight().accessibilityHidden(true)
    }
}

// MARK: Date

private struct MenuBarDateCard: View {
    let part: MenuBarPart
    @State private var offset = 0
    var body: some View {
        let calendar = MenuBarDates.calendar(part), weekNumbers = part.flag("week", false)
        WidgetCard(title: MenuBarKind.date.title, symbol: MenuBarKind.date.symbol) {
            Ticking(every: 60) { now in
                let shown = calendar.date(byAdding: .month, value: offset, to: calendar.dateInterval(of: .month, for: now)?.start ?? now) ?? now, weeks = MenuBarDates.month(shown, calendar)
                HStack {
                    Text(WidgetDates.text(shown, "MMMMy", calendar)).font(.title3.weight(.semibold))
                    Spacer()
                    if offset != 0 { Button(t("Today", "امروز")) { offset = 0 }.controlSize(.small) }
                    IconButton(symbol: "chevron.backward", label: t("Previous Month", "ماه قبل")) { offset -= 1 }
                    IconButton(symbol: "chevron.forward", label: t("Next Month", "ماه بعد")) { offset += 1 }
                }
                Grid(horizontalSpacing: 0, verticalSpacing: 3) {
                    GridRow {
                        if weekNumbers { Text(t("Wk", "هفته")).foregroundStyle(.tertiary) }
                        ForEach(weeks.first?.days ?? []) { day in Text(letter(day.date, calendar)).foregroundStyle(.secondary).frame(maxWidth: .infinity) }
                    }
                    .font(.caption2.weight(.medium))
                    ForEach(weeks, id: \.days.first?.date) { week in
                        GridRow {
                            if weekNumbers { Text(number(week.week)).font(.caption2).foregroundStyle(.tertiary) }
                            ForEach(week.days) { day in
                                let today = calendar.isDate(day.date, inSameDayAs: now)
                                Text(number(day.number)).font(.callout.weight(today ? .bold : .regular)).monospacedDigit()
                                    .foregroundStyle(today ? AnyShapeStyle(.white) : isDayOff(day.date) ? AnyShapeStyle(.red) : AnyShapeStyle(.primary)).opacity(day.isInMonth ? 1 : 0.3)
                                    .frame(maxWidth: .infinity, minHeight: 25).background { if today { Circle().fill(.tint).frame(width: 25, height: 25) } }
                                    .accessibilityLabel(WidgetDates.text(day.date, "EEEEdMMMM", calendar)).accessibilityAddTraits(today ? .isSelected : [])
                            }
                        }
                    }
                }
                Divider()
                VStack(spacing: 5) {
                    ForEach([(t("Persian", "هجری شمسی"), Calendar.Identifier.persian), (t("Gregorian", "میلادی"), .gregorian), (t("Hijri", "هجری قمری"), .islamicUmmAlQura)].filter { $0.1 != calendar.identifier && ($0.1 != .persian || WidgetDates.language.isPersian) }, id: \.1) { title, id in
                        CardLine(title: title, value: WidgetDates.text(now, "dMMMMy", Calendar(identifier: id)))
                    }
                }
            }
        }
    }
    /// The Mac's region knows which days are free there.
    private func isDayOff(_ date: Date) -> Bool { Calendar.current.isDateInWeekend(date) }
    private func letter(_ date: Date, _ calendar: Calendar) -> String { WidgetDates.text(date, WidgetDates.language.isPersian ? "EEEEE" : "EEE", calendar) }
}
