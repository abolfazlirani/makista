import MakistaKit
import SwiftUI

// MARK: - Battery

enum BatteryWidget: DockWidget {
    static let id = "battery"
    static var title: String { t("Battery", "باتری") }
    static let symbol = "battery.75percent"
    static let group = DockWidgetGroup.mac
    static var options: [WidgetOption] {
        [.choice("figure", t("Small face shows", "حالت کوچک نشان دهد"), [("percent", t("Charge", "شارژ")), ("time", t("Time left", "زمان باقی‌مانده"))]),
         .number("low", t("Red below (percent)", "قرمز زیر (درصد)"), 1...80, 20), .toggle("accessories", t("Accessories in the card", "لوازم جانبی در کارت"), true)]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { BatteryFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { BatteryCard(widget: widget) }
    static func tint(_ reading: SystemBattery.Reading, _ widget: PlacedWidget) -> Color {
        reading.state != .onBattery ? .green : reading.charge * 100 < widget.number("low", 20) ? .red : reading.lowPowerMode ? .yellow : .green
    }
}

private struct BatteryFace: View {
    let widget: PlacedWidget, height: CGFloat
    private let battery = SystemBattery.shared
    var body: some View {
        let reading = battery.reading, plugged = reading.map { $0.state != .onBattery } ?? false, tint = reading.map { BatteryWidget.tint($0, widget) } ?? .gray
        Group {
            if widget.size == .wide {
                WideFace(height: height, name: BatteryWidget.title, title: reading.map { percent($0.charge) } ?? (battery.isMissing ? t("No battery", "بدون باتری") : "–"), detail: battery.statusText ?? "") {
                    FaceRing(height: height, share: reading?.charge, tint: tint, diameter: 0.64) { FaceSymbol(height: height, name: plugged ? "bolt.fill" : "laptopcomputer", size: 0.2) }
                }
            } else {
                SmallFace(height: height, name: BatteryWidget.title, value: [reading.map { percent($0.charge) }, battery.statusText].compactMap { $0 }.joined(separator: ", ")) {
                    if battery.isMissing { FaceSymbol(height: height, name: "powerplug") }
                    else {
                        FaceRing(height: height, share: reading?.charge, tint: tint, diameter: 0.8) {
                            VStack(spacing: 0) {
                                if plugged { Image(systemName: "bolt.fill").font(.system(size: height * 0.13)).foregroundStyle(tint) }
                                RingText(height: height, text: figure(reading))
                            }
                        }
                    }
                }
            }
        }
        .watching(battery)
    }
    private func figure(_ reading: SystemBattery.Reading?) -> String {
        guard let reading else { return "–" }
        if widget.value("figure", "percent") == "time", let minutes = reading.minutesLeft { return "\(WidgetDates.digits(minutes / 60)):\(WidgetDates.digits(minutes % 60, 2))" }
        return percent(reading.charge)
    }
}

private struct BatteryCard: View {
    let widget: PlacedWidget
    private let battery = SystemBattery.shared, accessories = SystemAccessories.shared, heat = SystemHeat.shared

    var body: some View {
        WidgetCard(title: BatteryWidget.title, symbol: BatteryWidget.symbol) {
            if let reading = battery.reading {
                HStack(spacing: 14) {
                    FaceRing(height: 76, share: reading.charge, tint: BatteryWidget.tint(reading, widget), diameter: 0.92) { Text(percent(reading.charge)).font(.title3.weight(.semibold)).monospacedDigit().minimumScaleFactor(0.7).lineLimit(1) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(battery.statusText ?? "").font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                        if let watts = reading.watts, abs(watts) >= 0.1 {
                            let text = abs(watts).formatted(.number.precision(.fractionLength(0...1)).locale(WidgetDates.language.locale))
                            Text(watts > 0 ? t("Charging with \(text) W", "شارژ با \(text) وات") : t("Using \(text) W", "مصرف \(text) وات")).font(.callout).foregroundStyle(.secondary)
                        }
                        if reading.lowPowerMode { Label(t("Low Power Mode", "حالت کم‌مصرف"), systemImage: "leaf.fill").font(.caption).foregroundStyle(.secondary) }
                    }
                }
                VStack(spacing: 6) {
                    CardLine(title: t("Maximum capacity", "بیشترین ظرفیت"), value: battery.health == nil ? t("Reading…", "در حال خواندن…") : battery.health?.capacity.map(percent) ?? unknown)
                    #if !APPSTORE
                    CardLine(title: t("Condition", "وضعیت"), value: battery.health == nil ? t("Reading…", "در حال خواندن…") : battery.health?.title ?? unknown, tint: battery.health?.needsService == true ? .orange : nil)
                    #endif
                    CardLine(title: t("Cycles", "دفعات شارژ کامل"), value: reading.cycles.map(number) ?? unknown)
                    #if !APPSTORE
                    CardLine(title: t("Temperature", "دما"), value: temperature)
                    #endif
                    if let watts = reading.adapterWatts { CardLine(title: t("Power adapter", "شارژر"), value: t("\(number(watts)) W", "\(number(watts)) وات")) }
                }
            } else if battery.isMissing {
                CardEmpty(symbol: "powerplug", title: t("This Mac has no battery", "این مک باتری ندارد"), advice: t("Batteries of accessories show up here when macOS shares them.", "باتری لوازم جانبی، اگر مک آن را در اختیار بگذارد، این‌جا دیده می‌شود."))
            } else { CardLoading() }
            if widget.flag("accessories", true) {
                Divider()
                if accessories.accessories.isEmpty {
                    Text(t("No accessory is reporting its battery.", "هیچ وسیله‌ای شارژ باتری‌اش را گزارش نمی‌کند.")).font(.callout).foregroundStyle(.secondary)
                } else {
                    CardList(items: accessories.accessories, limit: 4, rowHeight: 30) { item in
                        HStack {
                            Image(systemName: item.symbol).frame(width: 22)
                            Text(item.name).lineLimit(1)
                            Spacer()
                            if item.isCharging == true { Image(systemName: "bolt.fill").foregroundStyle(.green).accessibilityLabel(t("Charging", "در حال شارژ")) }
                            Text(percent(item.charge)).monospacedDigit().foregroundStyle(item.charge * 100 < widget.number("low", 20) ? .red : .primary)
                        }
                        .font(.callout)
                    }
                }
            }
        }
        .watching(battery, accessories, heat).task { await battery.loadHealth() }
    }

    private var unknown: String { t("Not reported", "گزارش نشده") }
    #if !APPSTORE
    private var temperature: String {
        switch heat.figure(.battery) {
        case nil: t("Reading…", "در حال خواندن…")
        case .celsius(let value): SystemFormat.temperature(value)
        case .resting: t("Not measured now", "الان اندازه‌گیری نمی‌شود")
        case .missing: unknown
        }
    }
    #endif
}

// MARK: - Sound

enum SoundWidget: DockWidget {
    static let id = "sound"
    static var title: String { t("Sound", "صدا") }
    static let symbol = "speaker.wave.2"
    static let group = DockWidgetGroup.mac
    static var options: [WidgetOption] {
        [.choice("click", t("Click", "کلیک"), [("mute", t("Mute or unmute", "قطع و وصل صدا")), ("output", t("Next output", "خروجی بعدی")), ("card", t("Open the card", "باز کردن کارت"))])]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { SoundFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { SoundCard() }
    static func click(_ widget: PlacedWidget) -> Bool {
        switch widget.value("click", "mute") {
        case "mute": SystemVolume.isMuted.toggle(); SoundLevel.shared.read()
        case "output":
            let all = SystemOutputs.shared.outputs
            guard all.count > 1, let i = all.firstIndex(where: { $0.id == SystemOutputs.shared.currentID }) else { return false }
            Task { await SystemOutputs.shared.select(all[(i + 1) % all.count]) }
        default: return false
        }
        return true
    }
}

/// The face's copy of the level, so a click shows at once.
@MainActor @Observable final class SoundLevel {
    static let shared = SoundLevel()
    private(set) var level = SystemVolume.level
    private(set) var isMuted = SystemVolume.isMuted
    func read() {
        let level = SystemVolume.level, muted = SystemVolume.isMuted
        if level != self.level { self.level = level }
        if muted != isMuted { isMuted = muted }
    }
    func watch() async { while !Task.isCancelled { read(); try? await Task.sleep(for: .seconds(1), tolerance: .milliseconds(300)) } }
}

private struct SoundFace: View {
    let widget: PlacedWidget, height: CGFloat
    private let sound = SoundLevel.shared, outputs = SystemOutputs.shared
    var body: some View {
        let level = sound.level, muted = sound.isMuted
        let symbol = muted || level == 0 ? "speaker.slash.fill" : (level ?? 1) < 0.34 ? "speaker.wave.1.fill" : (level ?? 1) < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        let text = muted ? t("Muted", "بی‌صدا") : level.map(percent) ?? t("No level", "بدون تنظیم")
        Group {
            if widget.size == .wide {
                WideFace(height: height, name: SoundWidget.title, title: text, detail: outputs.current?.name ?? "") {
                    FaceRing(height: height, share: muted ? 0 : level, tint: .accentColor, diameter: 0.64) { FaceSymbol(height: height, name: symbol, tint: muted ? .secondary : nil, size: 0.2) }
                }
            } else {
                SmallFace(height: height, name: SoundWidget.title, value: text) { FaceLabel(height: height, symbol: symbol, text: text, tint: muted ? .secondary : .accentColor) }
            }
        }
        .watching(outputs).task { await sound.watch() }
    }
}

private struct SoundCard: View {
    private let outputs = SystemOutputs.shared
    var body: some View {
        WidgetCard(title: SoundWidget.title, symbol: SoundWidget.symbol) {
            VolumeSlider()
            Divider()
            if outputs.outputs.isEmpty {
                CardEmpty(symbol: "speaker.slash", title: t("No output found", "خروجی صدایی پیدا نشد"), advice: t("Connect speakers or headphones.", "بلندگو یا هدفون وصل کنید."))
            } else {
                CardList(items: outputs.outputs, limit: 6, rowHeight: 32) { output in
                    Button { Task { await outputs.select(output) } } label: {
                        HStack(spacing: 8) {
                            Image(systemName: output.symbol).frame(width: 22)
                            Text(output.name).lineLimit(1)
                            Spacer()
                            if output.id == outputs.currentID { Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                        .font(.callout).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(output.id == outputs.currentID ? .isSelected : [])
                }
            }
        }
        .watching(outputs)
    }
}

// MARK: - Keep Awake

enum KeepAwakeWidget: DockWidget {
    static let id = "keepAwake"
    static var title: String { t("Keep Awake", "بیدار ماندن") }
    static let symbol = "cup.and.saucer"
    static let group = DockWidgetGroup.mac
    static let lengths: [Double] = [0, 15, 30, 60, 120, 300, 480]
    static func name(_ minutes: Double) -> String { minutes == 0 ? t("Until turned off or Makista quits", "تا وقتی خاموشش کنم یا مکیستا بسته شود") : SystemFormat.duration(minutes * 60) }
    static var options: [WidgetOption] {
        [.choice("minutes", t("A click keeps the Mac awake for", "کلیک، مک را بیدار نگه می‌دارد"), lengths.map { (String(Int($0)), name($0)) }),
         .toggle("display", t("Keep the display on too", "صفحه هم روشن بماند"), true)]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { KeepAwakeFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { KeepAwakeCard(widget: widget) }
    static func start(_ minutes: Double, display: Bool) {
        SharedStore.shared.awake = AwakeSession(keepsDisplayOn: display, end: minutes > 0 ? .now.addingTimeInterval(minutes * 60) : nil)
    }
    static func click(_ widget: PlacedWidget) -> Bool {
        if SharedStore.shared.awake != nil { SharedStore.shared.awake = nil } else { start(widget.number("minutes", 0), display: widget.flag("display", true)) }
        return true
    }
}

private struct KeepAwakeFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let session = SharedStore.shared.awake
        Ticking(every: session?.end == nil ? nil : 60) { now in
            let left = session?.end.map { WidgetDates.ahead($0.timeIntervalSince(now)) }
            let detail = session == nil ? t("The Mac may sleep", "مک می‌تواند بخوابد") : left.map { t("\($0.figure) \($0.unit) left", "\($0.figure) \($0.unit) مانده") } ?? t("Until turned off or Makista quits", "تا وقتی خاموشش کنم یا مکیستا بسته شود")
            if widget.size == .wide {
                WideFace(height: height, name: KeepAwakeWidget.title, title: session == nil ? KeepAwakeWidget.title : t("Awake", "بیدار"), detail: detail) {
                    FaceSymbol(height: height, name: session == nil ? "cup.and.saucer" : "cup.and.saucer.fill", tint: session == nil ? nil : .orange)
                }
            } else {
                SmallFace(height: height, name: KeepAwakeWidget.title, value: session == nil ? t("Off", "خاموش") : detail) {
                    if let left { FaceLabel(height: height, symbol: "cup.and.saucer.fill", text: "\(left.figure) \(left.unit)", tint: .orange) }
                    else { FaceSymbol(height: height, name: session == nil ? "cup.and.saucer" : "cup.and.saucer.fill", tint: session == nil ? nil : .orange) }
                }
            }
        }
    }
}

private struct KeepAwakeCard: View {
    let widget: PlacedWidget
    @State private var display: Bool?
    var body: some View {
        let session = SharedStore.shared.awake, keepsDisplay = Binding(get: { session?.keepsDisplayOn ?? display ?? widget.flag("display", true) }, set: { on in
            display = on
            if let session { SharedStore.shared.awake = AwakeSession(keepsDisplayOn: on, end: session.end) }
        })
        WidgetCard(title: KeepAwakeWidget.title, symbol: KeepAwakeWidget.symbol) {
            if let session {
                Ticking(every: 1) { now in
                    VStack(spacing: 2) {
                        Text(session.end.map { WidgetDates.left($0.timeIntervalSince(now)) } ?? t("On", "روشن")).font(.system(size: 32, weight: .semibold, design: .rounded)).monospacedDigit()
                        Text(session.end == nil ? t("Until you turn it off", "تا وقتی خاموشش کنید") : t("until the Mac may sleep again", "تا مک دوباره بتواند بخوابد")).font(.callout).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
                Button { SharedStore.shared.awake = nil } label: { Text(t("Let It Sleep", "بگذار بخوابد")).frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent).controlSize(.large)
            }
            Toggle(t("Keep the display on too", "صفحه هم روشن بماند"), isOn: keepsDisplay).toggleStyle(.switch).controlSize(.small).font(.callout)
            Text(session == nil ? t("Keep the Mac awake for", "مک را بیدار نگه دار") : t("Change to", "تغییر به")).font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) {
                ForEach(KeepAwakeWidget.lengths.filter { $0 > 0 }, id: \.self) { minutes in
                    Button { KeepAwakeWidget.start(minutes, display: keepsDisplay.wrappedValue) } label: { Text(KeepAwakeWidget.name(minutes)).lineLimit(1).frame(maxWidth: .infinity) }
                }
            }
            Button { KeepAwakeWidget.start(0, display: keepsDisplay.wrappedValue) } label: { Text(KeepAwakeWidget.name(0)).frame(maxWidth: .infinity) }
            Text(t("Closing the lid still puts a MacBook to sleep.", "با بستن در مک‌بوک، باز هم به خواب می‌رود.")).font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Activity

enum ActivityWidget: DockWidget {
    #if APPSTORE
    private static var heatOption: WidgetOption { .toggle("heat", t("Heat in the card", "گرما در کارت"), true) }
    #else
    private static var heatOption: WidgetOption { .toggle("heat", t("Temperatures in the card", "دما در کارت"), true) }
    #endif
    static let id = "activity"
    static var title: String { t("Activity", "فعالیت مک") }
    static let symbol = "cpu"
    static let group = DockWidgetGroup.mac
    enum Metric: String, CaseIterable { case processor, memory, graphics
        @MainActor var title: String { switch self { case .processor: t("CPU", "پردازنده"); case .memory: t("Memory", "حافظه"); case .graphics: t("GPU", "گرافیک") } }
        var tint: Color { switch self { case .processor: .blue; case .memory: .green; case .graphics: .purple } }
    }
    static var options: [WidgetOption] {
        [.choice("metric", t("Small face shows", "حالت کوچک نشان دهد"), Metric.allCases.map { ($0.rawValue, $0.title) }), .toggle("graph", t("Graph in the small face", "نمودار در حالت کوچک"), false),
         .toggle("cores", t("Every core in the card", "همهٔ هسته‌ها در کارت"), true), heatOption]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { ActivityFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { ActivityCard(widget: widget) }
    static func share(_ metric: Metric) -> Double? {
        switch metric { case .processor: SystemProcessor.shared.total; case .memory: SystemMemory.shared.reading?.share; case .graphics: SystemGraphics.shared.load }
    }
    static func history(_ metric: Metric) -> [Double] {
        switch metric { case .processor: SystemProcessor.shared.history.values; case .memory: SystemMemory.shared.history.values; case .graphics: SystemGraphics.shared.history.values }
    }
    static func reader(_ metric: Metric) -> any SystemReader { switch metric { case .processor: SystemProcessor.shared; case .memory: SystemMemory.shared; case .graphics: SystemGraphics.shared } }
}

private struct ActivityFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        if widget.size == .wide {
            HStack(spacing: height * 0.12) {
                ForEach(ActivityWidget.Metric.allCases, id: \.self) { metric in
                    let share = ActivityWidget.share(metric)
                    VStack(spacing: height * 0.03) {
                        FaceRing(height: height, share: share, tint: metric.tint, diameter: 0.56) { RingText(height: height * 0.78, text: share.map { number(Int(($0 * 100).rounded())) } ?? "–") }
                        Text(metric.title).font(.system(size: height * 0.17, weight: .medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, height * 0.12).frame(width: height * FaceSize.wide, height: height).contentShape(Rectangle()).inMakistaLanguage()
            .accessibilityElement(children: .ignore).accessibilityLabel(ActivityWidget.title)
            .accessibilityValue(ActivityWidget.Metric.allCases.map { "\($0.title) \(ActivityWidget.share($0).map(percent) ?? "")" }.joined(separator: ", "))
            .watching(SystemProcessor.shared, SystemMemory.shared, SystemGraphics.shared)
        } else {
            let metric = ActivityWidget.Metric(rawValue: widget.value("metric", "processor")) ?? .processor, share = ActivityWidget.share(metric)
            SmallFace(height: height, name: metric.title, value: share.map(percent) ?? "") {
                if widget.flag("graph", false) {
                    VStack(spacing: height * 0.02) {
                        HistoryGraph(values: ActivityWidget.history(metric), top: 1, tint: metric.tint).frame(height: height * 0.42)
                        RingText(height: height, text: share.map(percent) ?? "–")
                    }
                    .padding(height * 0.12)
                } else {
                    FaceRing(height: height, share: share, tint: metric.tint, diameter: 0.8) {
                        VStack(spacing: -height * 0.01) {
                            RingText(height: height, text: share.map { number(Int(($0 * 100).rounded())) } ?? "–")
                            Text(metric.title).font(.system(size: height * 0.11, weight: .medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.5)
                        }
                    }
                }
            }
            .id(metric).watching(ActivityWidget.reader(metric))
        }
    }
}

private struct ActivityCard: View {
    let widget: PlacedWidget
    private let processor = SystemProcessor.shared, memory = SystemMemory.shared, graphics = SystemGraphics.shared, network = SystemNetworkActivity.shared, heat = SystemHeat.shared
    private var reading: String { t("Reading…", "در حال خواندن…") }

    var body: some View {
        WidgetCard(title: ActivityWidget.title, symbol: ActivityWidget.symbol, width: 320) {
            block(ActivityWidget.Metric.processor.title, processor.total.map(percent) ?? reading, processor.history.values, .blue)
            if widget.flag("cores", true), !processor.cores.isEmpty { cores }
            block(ActivityWidget.Metric.memory.title, memory.reading.map { t("\(SystemFormat.memory($0.used)) of \(SystemFormat.memory($0.total))", "\(SystemFormat.memory($0.used)) از \(SystemFormat.memory($0.total))") } ?? reading, memory.history.values, .green)
            if let pressure = memory.reading?.pressure {
                CardLine(title: t("Memory pressure", "فشار حافظه"), value: pressure.title, tint: pressure == .normal ? nil : pressure == .high ? .orange : .red)
            }
            block(ActivityWidget.Metric.graphics.title, graphics.load.map(percent) ?? t("Not reported", "گزارش نشده"), graphics.history.values, .purple)
            HStack {
                Label(network.speed.map { SystemFormat.networkSpeed($0.incoming) } ?? reading, systemImage: "arrow.down").frame(maxWidth: .infinity, alignment: .leading).accessibilityLabel(t("Download", "دریافت"))
                Label(network.speed.map { SystemFormat.networkSpeed($0.outgoing) } ?? reading, systemImage: "arrow.up").frame(maxWidth: .infinity, alignment: .leading).accessibilityLabel(t("Upload", "ارسال"))
            }
            .font(.callout).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            if widget.flag("heat", true) {
                Divider()
                VStack(spacing: 6) {
                    CardLine(title: t("Heat", "گرما"), value: SystemHeat.stateTitle(heat.state), tint: heat.state == .nominal ? nil : .orange)
                    #if !APPSTORE
                    ForEach([SystemHeat.Part.processor, .graphics], id: \.self) { part in
                        if case .celsius(let value) = heat.figure(part) { CardLine(title: part.title, value: SystemFormat.temperature(value)) }
                    }
                    #endif
                }
            }
        }
        .watching(processor, memory, graphics, network, heat)
    }

    private func block(_ title: String, _ value: String, _ history: [Double], _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            CardLine(title: title, value: value)
            HistoryGraph(values: history, top: 1, tint: tint).frame(height: 34).background(.primary.opacity(0.05)).clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    private var cores: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(processor.cores.indices, id: \.self) { i in
                    let efficient = processor.coreKinds.indices.contains(i) && processor.coreKinds[i] == .efficiency
                    GeometryReader { g in
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 3).fill(.primary.opacity(0.08))
                            RoundedRectangle(cornerRadius: 3).fill(efficient ? Color.teal : .blue).frame(height: max(2, g.size.height * min(1, processor.cores[i])))
                        }
                    }
                    .accessibilityElement().accessibilityLabel(t("Core \(number(i + 1))", "هستهٔ \(number(i + 1))")).accessibilityValue(percent(processor.cores[i]))
                }
            }
            .frame(height: 34)
            if processor.coreKinds.contains(.efficiency) {
                HStack(spacing: 12) {
                    legend(.teal, t("Efficiency cores", "هسته‌های کم‌مصرف")); legend(.blue, t("Performance cores", "هسته‌های پرتوان"))
                }
                .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .animation(.easeOut(duration: 0.3), value: processor.cores)
    }
    private func legend(_ color: Color, _ text: String) -> some View { HStack(spacing: 4) { Circle().fill(color).frame(width: 6, height: 6); Text(text) } }
}

// MARK: - Network

enum NetworkWidget: DockWidget {
    static let id = "network"
    static var title: String { t("Network", "شبکه") }
    static let symbol = "arrow.up.arrow.down"
    static let group = DockWidgetGroup.mac
    static var options: [WidgetOption] {
        [.toggle("graph", t("Graph in the wide face", "نمودار در حالت پهن"), true), .toggle("vpn", t("VPN in the card", "VPN در کارت"), true)]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { NetworkFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { NetworkCard(widget: widget) }
}

private struct NetworkFace: View {
    let widget: PlacedWidget, height: CGFloat
    private let network = SystemNetworkActivity.shared, connection = SystemConnection.shared
    var body: some View {
        let offline = connection.isOnline == false
        Group {
            if widget.size == .wide {
                HStack(spacing: height * 0.12) {
                    VStack(alignment: .leading, spacing: height * 0.05) { line("arrow.down", network.speed?.incoming, .blue, 0.23); line("arrow.up", network.speed?.outgoing, .pink, 0.23) }.frame(maxWidth: .infinity, alignment: .leading)
                    if widget.flag("graph", true) {
                        ZStack { HistoryGraph(values: network.downHistory.values, tint: .blue); HistoryGraph(values: network.upHistory.values, top: network.downHistory.values.max(), tint: .pink) }.frame(width: height * 0.9, height: height * 0.6)
                    }
                }
                .padding(.horizontal, height * 0.16).frame(width: height * FaceSize.wide, height: height)
            } else {
                Group {
                    if offline { FaceLabel(height: height, symbol: "wifi.slash", text: t("Offline", "آفلاین"), tint: .secondary) }
                    else { VStack(alignment: .leading, spacing: height * 0.05) { line("arrow.down", network.speed?.incoming, .blue, 0.17); line("arrow.up", network.speed?.outgoing, .pink, 0.17) }.padding(.horizontal, height * 0.07) }
                }
                .frame(width: height, height: height)
            }
        }
        .contentShape(Rectangle()).inMakistaLanguage()
        .accessibilityElement(children: .ignore).accessibilityLabel(NetworkWidget.title)
        .accessibilityValue(offline ? t("Offline", "آفلاین") : network.speed.map { t("Down \(SystemFormat.networkSpeed($0.incoming)), up \(SystemFormat.networkSpeed($0.outgoing))", "دریافت \(SystemFormat.networkSpeed($0.incoming))، ارسال \(SystemFormat.networkSpeed($0.outgoing))") } ?? "")
        .watching(network, connection)
    }
    /// Persian spells units out, so on a face "per second" goes without saying.
    private func short(_ speed: Double) -> String { pick(SystemFormat.networkSpeed(speed), SystemFormat.networkSpeed(speed).replacingOccurrences(of: " در ثانیه", with: "")) }
    private func line(_ symbol: String, _ speed: Double?, _ tint: Color, _ size: CGFloat) -> some View {
        HStack(spacing: height * 0.05) {
            Image(systemName: symbol).font(.system(size: height * size * 0.8, weight: .bold)).foregroundStyle(tint)
            Text(speed.map(short) ?? "–").font(.system(size: height * size, weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
        }
    }
}

private struct NetworkCard: View {
    let widget: PlacedWidget
    private let network = SystemNetworkActivity.shared, connection = SystemConnection.shared, vpn = SystemVPN.shared
    var body: some View {
        WidgetCard(title: NetworkWidget.title, symbol: NetworkWidget.symbol) {
            HStack(spacing: 8) {
                Image(systemName: connection.isOnline == false ? "wifi.slash" : connection.link?.symbol ?? "network").foregroundStyle(connection.isOnline == true ? .green : .secondary)
                Text(connection.isOnline == nil ? t("Checking…", "در حال بررسی…") : connection.isOnline == false ? t("Not connected", "وصل نیست") : t("Online, \(connection.link?.title ?? "")", "آنلاین، \(connection.link?.title ?? "")")).font(.headline)
            }
            if connection.isCostly { Label(t("This connection may cost money.", "این اتصال شاید هزینه داشته باشد."), systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.secondary) }
            if connection.isLowData { Label(t("Low Data Mode is on.", "حالت مصرف کم داده روشن است."), systemImage: "leaf").font(.caption).foregroundStyle(.secondary) }
            graph(t("Download", "دریافت"), network.speed?.incoming, network.downHistory.values, .blue)
            graph(t("Upload", "ارسال"), network.speed?.outgoing, network.upHistory.values, .pink)
            Text(t("The last minute or so, over all connections", "حدود یک دقیقهٔ گذشته، از همهٔ اتصال‌ها")).font(.caption).foregroundStyle(.secondary)
            if widget.flag("vpn", true) {
                Divider()
                CardLine(title: "VPN", value: vpn.isConnected ? vpn.tunnels.map { $0.name ?? $0.id }.joined(separator: t(", ", "، ")) : t("Not connected", "وصل نیست"), tint: vpn.isConnected ? .green : nil)
            }
        }
        .watching(network, connection, vpn)
    }
    private func graph(_ title: String, _ speed: Double?, _ history: [Double], _ tint: Color) -> some View {
        VStack(spacing: 4) {
            CardLine(title: title, value: speed.map { SystemFormat.networkSpeed($0) } ?? t("Reading…", "در حال خواندن…"))
            HistoryGraph(values: history, tint: tint).frame(height: 40).background(.primary.opacity(0.05)).clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }
}

// MARK: - Mic and Camera

enum MicCameraWidget: DockWidget {
    static let id = "micCamera"
    static var title: String { t("Mic and Camera", "میکروفون و دوربین") }
    static let symbol = "mic"
    static let group = DockWidgetGroup.mac
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { MicCameraFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { MicCameraCard() }
    static var options: [WidgetOption] {
        [.choice("show", t("Watch", "نظارت بر"), [("both", t("Microphone and camera", "میکروفون و دوربین")), ("mic", t("Microphone only", "فقط میکروفون")), ("camera", t("Camera only", "فقط دوربین"))])]
    }
}

private struct MicCameraFace: View {
    let widget: PlacedWidget, height: CGFloat
    private let mic = SystemMicrophone.shared, camera = SystemCamera.shared
    var body: some View {
        let show = widget.value("show", "both"), micOn = mic.isInUse && show != "camera", cameraOn = camera.isInUse && show != "mic"
        let state = micOn && cameraOn ? t("Both in use", "هر دو روشن") : micOn ? t("Mic in use", "میکروفون روشن") : cameraOn ? t("Camera in use", "دوربین روشن") : t("Not in use", "خاموش")
        Group {
            if widget.size == .wide {
                WideFace(height: height, name: MicCameraWidget.title, title: state, detail: micOn ? mic.apps.first ?? "" : cameraOn ? camera.cameras.first ?? "" : "") { symbols(show, micOn, cameraOn, 0.27) }
            } else { SmallFace(height: height, name: MicCameraWidget.title, value: state) { symbols(show, micOn, cameraOn, 0.3) } }
        }
        .watching(mic, camera)
    }
    private func symbols(_ show: String, _ micOn: Bool, _ cameraOn: Bool, _ size: Double) -> some View {
        HStack(spacing: height * 0.04) {
            if show != "camera" { FaceSymbol(height: height, name: micOn ? "mic.fill" : "mic", tint: micOn ? .orange : .secondary, size: show == "both" ? size : 0.42) }
            if show != "mic" { FaceSymbol(height: height, name: cameraOn ? "video.fill" : "video", tint: cameraOn ? .green : .secondary, size: show == "both" ? size : 0.42) }
        }
    }
}

private struct MicCameraCard: View {
    private let mic = SystemMicrophone.shared, camera = SystemCamera.shared
    var body: some View {
        WidgetCard(title: MicCameraWidget.title, symbol: MicCameraWidget.symbol) {
            row("mic", t("Microphone", "میکروفون"), mic.isInUse, mic.apps, .orange)
            row("video", t("Camera", "دوربین"), camera.isInUse, camera.cameras, .green)
            Text(t("macOS names the apps that listen, but not the app that uses the camera.", "مک نام برنامه‌هایی را که گوش می‌دهند می‌گوید، ولی نمی‌گوید کدام برنامه از دوربین استفاده می‌کند.")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(t("Microphone Access…", "دسترسی میکروفون…")) { PrivacyPage.open("Microphone") }
                Button(t("Camera Access…", "دسترسی دوربین…")) { PrivacyPage.open("Camera") }
            }
            .controlSize(.small)
        }
        .watching(mic, camera)
    }
    private func row(_ symbol: String, _ title: String, _ on: Bool, _ names: [String], _ tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: on ? symbol + ".fill" : symbol).font(.title2).foregroundStyle(on ? tint : .secondary).frame(width: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout.weight(.medium))
                Text(on ? names.isEmpty ? t("In use", "در حال استفاده") : names.joined(separator: t(", ", "، ")) : t("Not in use", "استفاده نمی‌شود")).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
