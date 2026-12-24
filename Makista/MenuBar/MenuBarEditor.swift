import AppKit
import MakistaKit
import SwiftUI

/// Everything about one item: its click, how several readings share it, and each reading's own options.
struct MenuBarItemEditor: View {
    @Binding var settings: MenuBarSettings
    let id: UUID
    let show: (UUID?) -> Void

    var body: some View {
        if let i = settings.items.firstIndex(where: { $0.id == id }) {
            let item = settings.items[i], others = settings.items.filter { $0.id != id }
            VStack(alignment: .leading, spacing: 10) {
                if item.isCombined {
                    MenuBarRow(t("Name", "نام")) { TextField("", text: edit(\.name, item), prompt: Text(t("Such as My Mac", "مثلاً مک من"))).textFieldStyle(.roundedBorder).labelsHidden().fromLeadingEdge().frame(width: 190).accessibilityLabel(t("Name", "نام")) }
                    MenuBarRow(t("Shown", "نمایش")) { Picker("", selection: edit(\.join, item)) { ForEach(MenuBarJoin.allCases, id: \.self) { Text($0.title).tag($0) } }.labelsHidden().fixedSize().accessibilityLabel(t("Shown", "نمایش")) }
                    if item.join == .folded { MenuBarRow(t("Symbol", "نماد")) { MenuBarSymbolPicker(symbol: edit(\.symbol, item), usual: MenuBarItem.usualSymbol) } }
                    else {
                        MenuBarRow(t("Space between", "فاصلهٔ میان آن‌ها")) {
                            MenuBarStepper(title: t("Space between", "فاصلهٔ میان آن‌ها"), text: DockSlider.text(item.gap, .points), value: edit(\.gap, item), range: 0...30, step: 1)
                        }
                    }
                }
                MenuBarRow(t("A click", "کلیک")) {
                    Picker("", selection: Binding(get: { item.action }, set: { new in if new == .app, item.app.isEmpty { chooseApp() } else { change { $0.click = new } } })) {
                        Text(t("Opens the panel", "پنجره را باز می‌کند")).tag(MenuBarClick.panel)
                        if !item.isCombined, let act = item.parts.first?.kind.act { Text(act).tag(MenuBarClick.act) }
                        Text(t("Opens an app", "برنامه‌ای را باز می‌کند")).tag(MenuBarClick.app)
                        Text(t("Does nothing", "کاری نمی‌کند")).tag(MenuBarClick.nothing)
                    }
                    .labelsHidden().fixedSize().accessibilityLabel(t("A click", "کلیک"))
                }
                if item.action == .app {
                    MenuBarRow(t("App", "برنامه")) { Text(Self.appName(item.app)).foregroundStyle(.secondary).lineLimit(1); Button(t("Choose…", "انتخاب…")) { chooseApp() } }
                }
                ForEach(Array(item.parts.enumerated()), id: \.element.id) { n, part in
                    if item.isCombined {
                        Divider()
                        HStack(spacing: 8) {
                            Label(part.kind.title, systemImage: part.kind.symbol).font(.callout.weight(.semibold))
                            Spacer()
                            OrderButtons(index: n, count: item.parts.count) { to in change { if $0.parts.indices.contains(to) { $0.parts.swapAt(n, to) } } }
                            DockRowButton(symbol: "arrow.up.forward.square", label: t("Give it a place of its own", "جدا کردن از این گروه")) { settings.takeOut(part.id) }
                            DockRowButton(symbol: "minus.circle", label: t("Remove \(part.kind.title)", "حذف \(part.kind.title)")) { change { $0.parts.remove(at: n) } }
                        }
                    }
                    MenuBarPartEditor(part: Binding(get: { settings.items.flatMap(\.parts).first { $0.id == part.id } ?? part }, set: { new in settings.edit(part: part.id) { $0 = new } }))
                }
                Divider()
                HStack {
                    Menu(t("Combine With", "ترکیب با")) { ForEach(others) { other in Button(other.title) { settings.combine(id, into: other.id); show(other.id) } } }.fixedSize().disabled(others.isEmpty)
                    if item.isCombined { Button(t("Take Apart", "جدا کردن همه")) { settings.takeApart(id) } }
                }
            }
            .frame(maxWidth: 520)
        }
    }

    private func change(_ body: (inout MenuBarItem) -> Void) { if let i = settings.items.firstIndex(where: { $0.id == id }) { body(&settings.items[i]) } }
    private func edit<T>(_ path: WritableKeyPath<MenuBarItem, T>, _ item: MenuBarItem) -> Binding<T> {
        Binding(get: { settings.items.first { $0.id == id }?[keyPath: path] ?? item[keyPath: path] }, set: { new in change { $0[keyPath: path] = new } })
    }
    private func chooseApp() {
        let panel = DockController.itemPanel(apps: true)
        panel.allowsMultipleSelection = false; panel.prompt = t("Choose", "انتخاب")
        guard panel.runModal() == .OK, let url = panel.urls.first else { return }
        change { $0.app = Bundle(url: url)?.bundleIdentifier ?? url.path(percentEncoded: false); $0.click = .app }
    }
    private static func appName(_ app: String) -> String {
        guard let url = app.hasPrefix("/") ? URL(filePath: app) : NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { return t("Not found on this Mac", "روی این مک پیدا نشد") }
        return FileManager.default.displayName(atPath: url.path(percentEncoded: false)).replacingOccurrences(of: ".app", with: "")
    }
}

private struct MenuBarRow<Control: View>: View {
    let title: String
    @ViewBuilder let control: Control
    init(_ title: String, @ViewBuilder _ control: () -> Control) { self.title = title; self.control = control() }
    var body: some View { HStack { Text(title).lineLimit(2).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 12); control } }
}

/// In a form a stepper would push its own label to the far side.
private struct MenuBarStepper: View {
    let title: String, text: String
    @Binding var value: Double
    let range: ClosedRange<Double>, step: Double
    var body: some View {
        HStack(spacing: 6) {
            Text(text).monospacedDigit().foregroundStyle(.secondary).accessibilityHidden(true)
            Stepper("", value: $value, in: range, step: step).labelsHidden().accessibilityLabel(title).accessibilityValue(text)
        }
        .fixedSize()
    }
}

/// The options of one reading.
private struct MenuBarPartEditor: View {
    @Binding var part: MenuBarPart
    @Bindable private var data = DataStore.shared
    @Bindable private var memory = WidgetMemory.shared

    var body: some View {
        let kind = part.kind
        VStack(alignment: .leading, spacing: 10) {
            MenuBarRow(t("Looks like", "شکل")) {
                Picker("", selection: Binding(get: { part.style ?? kind.style }, set: { part.style = $0 == kind.style ? nil : $0 })) { ForEach(kind.styles) { Text($0.title).tag($0) } }.labelsHidden().fixedSize().accessibilityLabel(t("Looks like", "شکل"))
            }
            if (part.style ?? kind.style).hasSymbol { MenuBarRow(t("Symbol", "نماد")) { MenuBarSymbolPicker(symbol: $part.symbol, usual: kind.symbol) } }
            ForEach(kind.options.filter { !kind.isIdle($0.id, part) }) { MenuBarOptionRow(option: $0, part: $part) }
            special
            MenuBarRow(t("In the menu bar", "در نوار منو")) {
                Picker("", selection: Binding(get: { part.showing }, set: { part.show($0) })) {
                    Text(t("Always", "همیشه")).tag(MenuBarShows.always)
                    if let active = kind.active { Text(active).tag(MenuBarShows.active) }
                    if kind.measure != nil { Text(t("Only past a warning level", "فقط بعد از حد هشدار")).tag(MenuBarShows.warning) }
                }
                .labelsHidden().fixedSize().accessibilityLabel(t("In the menu bar", "در نوار منو"))
            }
            MenuBarRow(t("In color", "رنگی")) { DockPicker("", $part.paint) { $0.title }.labelsHidden().fixedSize().accessibilityLabel(t("In color", "رنگی")) }
            if part.paint == .always {
                MenuBarRow(t("Color", "رنگ")) {
                    if part.tint != nil { Button(t("Usual", "معمول")) { part.tint = nil }.controlSize(.small) }
                    ColorPicker("", selection: Binding(get: { Color(part.tint ?? kind.tint) }, set: { if let new = SharedColor($0) { part.tint = new } }), supportsOpacity: false).labelsHidden().accessibilityLabel(t("Color", "رنگ"))
                }
            }
            if let measure = kind.measure { levels(measure) }
            if let sources = kind.sources {
                HStack { Text(sources).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 8); Button(t("Open Sources", "باز کردن منابع")) { Navigation.shared.page = .sources }.controlSize(.small) }
            }
        }
    }

    @ViewBuilder private func levels(_ measure: MenuBarMeasure) -> some View {
        let warns = part.doesWarn
        MenuBarRow(t("Warn", "هشدار بده")) { Toggle("", isOn: Binding(get: { warns }, set: { part.warn($0) })).toggleStyle(.switch).controlSize(.small).labelsHidden().accessibilityLabel(t("Warn", "هشدار بده")) }
        if warns {
            level(measure.isLowBad ? t("Warning at or below", "هشدار از این به پایین") : t("Warning from", "هشدار از"), part.warnAt ?? measure.warn, measure) { new in
                part.warnAt = new
                // The serious level never comes before the first.
                let second = part.alarmAt ?? measure.alarm
                if measure.isLowBad ? second > new : second < new { part.alarmAt = new }
            }
            level(measure.isLowBad ? t("Serious at or below", "هشدار جدی از این به پایین") : t("Serious from", "هشدار جدی از"), part.alarmAt ?? measure.alarm, measure) { new in
                part.alarmAt = new
                let first = part.warnAt ?? measure.warn
                if measure.isLowBad ? first < new : first > new { part.warnAt = new }
            }
        }
    }
    private func level(_ title: String, _ value: Double, _ measure: MenuBarMeasure, _ set: @escaping (Double) -> Void) -> some View {
        MenuBarRow(title) { MenuBarStepper(title: title, text: measure.text(value), value: Binding(get: { value }, set: { set(min(max($0, measure.range.lowerBound), measure.range.upperBound)) }), range: measure.range, step: measure.step) }
    }

    @ViewBuilder private var special: some View {
        switch part.kind {
        case .overview:
            if part.doesWarn, let memory = MenuBarKind.memory.measure, let disk = MenuBarKind.disk.measure {
                Text(t("The levels below are for the processor and graphics. Memory warns from \(memory.text(memory.warn)), and the disk once \(disk.text(disk.warn)) or less is free.", "حدهای پایین برای پردازنده و گرافیک است. حافظه از \(memory.text(memory.warn)) هشدار می‌دهد و دیسک وقتی \(disk.text(disk.warn)) یا کمتر خالی باشد.")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        case .worldClocks:
            let chosen = memory.saved.cities.compactMap { id in SunPlace.cities.first { $0.id == id } }
            MenuBarRow(t("Cities, shared with the Dock’s clock", "شهرها، مشترک با ساعت داک")) {
                Menu(t("Add a City", "افزودن شهر")) {
                    ForEach(SunPlace.cities.filter { !memory.saved.cities.contains($0.id) }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }) { place in Button(place.title) { memory.saved.cities.append(place.id) } }
                }.fixedSize()
            }
            ForEach(Array(chosen.enumerated()), id: \.element.id) { i, city in
                HStack {
                    Text(city.title).foregroundStyle(.secondary); Spacer()
                    OrderButtons(index: i, count: chosen.count) { to in
                        guard chosen.indices.contains(to), let a = memory.saved.cities.firstIndex(of: city.id), let b = memory.saved.cities.firstIndex(of: chosen[to].id) else { return }
                        memory.saved.cities.swapAt(a, b)
                    }
                    DockRowButton(symbol: "minus.circle", label: t("Remove \(city.title)", "حذف \(city.title)")) { memory.saved.cities.removeAll { $0 == city.id } }
                }
                .padding(.leading, 14)
            }
        case .sunMoon: MenuBarRow(t("Place", "مکان")) { Picker("", selection: $data.settings.sunPlace) { MenuBarPlaceChoices() }.labelsHidden().frame(maxWidth: 200).accessibilityLabel(t("Place", "مکان")) }
        case .appearance:
            if !part.value("schedule", "").isEmpty, !memory.saved.canSwitchAppearance {
                Label(t("It begins once macOS lets Makista switch. Choose Light or Dark in its panel, and macOS asks.", "وقتی شروع می‌شود که مک به مکیستا اجازهٔ تغییر بدهد. در پنجره‌اش روشن یا تیره را انتخاب کنید تا مک بپرسد."), systemImage: "info.circle").font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            } else if part.value("schedule", "") == "sun", MoonWidget.place == nil {
                Label(t("Choose a place under Sources, so sunrise is known.", "برای دانستن زمان طلوع، در «منابع» مکانی انتخاب کنید."), systemImage: "info.circle").font(.caption).foregroundStyle(.orange)
            }
        case .reminders: Text(t("Connect Reminders and choose the lists in its panel.", "یادآورها را در پنجره‌اش وصل کنید و فهرست‌ها را همان‌جا انتخاب کنید.")).font(.caption).foregroundStyle(.secondary)
        case .shelf where part.expiryDays > 0: Text(t("Only the shelf forgets them. The files stay where they are.", "فقط از قفسه برداشته می‌شوند. خود فایل‌ها سر جایشان می‌مانند.")).font(.caption).foregroundStyle(.secondary)
        case .ping: Text(t("It sends one small packet to this address each time, while the item is shown.", "تا وقتی این مورد دیده می‌شود، هر بار یک بستهٔ کوچک به این نشانی می‌فرستد.")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        default: EmptyView()
        }
    }
}

struct MenuBarOptionRow: View {
    let option: WidgetOption
    @Binding var part: MenuBarPart

    private var value: Binding<String> { Binding(get: { part.options[option.id] ?? option.initial }, set: { part.options[option.id] = $0 == option.initial ? nil : $0 }) }

    var body: some View {
        MenuBarRow(option.title) {
            switch option.control {
            case .toggle:
                Toggle("", isOn: Binding(get: { value.wrappedValue == "true" }, set: { value.wrappedValue = $0 ? "true" : "false" })).toggleStyle(.switch).controlSize(.small).labelsHidden().accessibilityLabel(option.title)
            case .text: MenuBarTextField(title: option.title, isLatin: option.id == "host", usual: option.initial, value: value)
            case .number(let range, let step):
                let figure = Binding<Double>(get: { Double(value.wrappedValue) ?? range.lowerBound }, set: { if $0.isFinite { value.wrappedValue = Self.plain(min(max($0, range.lowerBound), range.upperBound)) } })
                HStack(spacing: 4) {
                    TextField("", value: figure, format: .number.precision(.fractionLength(0...2)).locale(WidgetDates.language.locale)).textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).labelsHidden().leftToRight().frame(width: 64).accessibilityLabel(option.title)
                    Stepper("", value: figure, in: range, step: step).labelsHidden().accessibilityLabel(option.title)
                }
            case .choice(let choices):
                Picker("", selection: value) {
                    ForEach(choices, id: \.value) { Text($0.title).tag($0.value) }
                    // What is gone, such as a drive that was taken out, still shows as chosen.
                    if !choices.contains(where: { $0.value == value.wrappedValue }) { Text(Self.unlisted(option, part)).tag(value.wrappedValue) }
                }
                .labelsHidden().fixedSize().accessibilityLabel(option.title)
            case .folder: EmptyView()
            }
        }
    }
    /// What to call a saved value that is not among the choices.
    static func unlisted(_ option: WidgetOption, _ part: MenuBarPart) -> String { option.id == "expiry" ? MenuBarKind.expiryTitle(part.expiryDays) : t("Not there now", "الان در دسترس نیست") }
    private static func plain(_ v: Double) -> String { v == v.rounded() && abs(v) < 1e15 ? String(Int(v)) : String(v) }
}

/// Stores the text once it is finished, so no half-typed address is asked for.
private struct MenuBarTextField: View {
    let title: String, isLatin: Bool, usual: String
    @Binding var value: String
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        Group {
            let field = TextField("", text: $text, prompt: Text(verbatim: usual)).textFieldStyle(.roundedBorder).labelsHidden().frame(width: 180).accessibilityLabel(title).focused($focused)
            if isLatin { field.leftToRight() } else { field.fromLeadingEdge() }
        }
        .onAppear { text = value }.onChange(of: value) { if !focused { text = value } }.onChange(of: focused) { if !focused { store() } }.onSubmit(store).onDisappear(perform: store)
    }
    private func store() { let clean = text.trimmingCharacters(in: .whitespaces), new = clean.isEmpty ? usual : clean; if new != value { value = new } }
}

/// A few symbols that suit the menu bar, and any other by its name.
struct MenuBarSymbolPicker: View {
    @Binding var symbol: String
    let usual: String
    @State private var isOpen = false
    @State private var name = ""
    static let choices = ["cpu", "memorychip", "internaldrive", "gauge.with.dots.needle.67percent", "speedometer", "chart.bar.xaxis", "waveform.path.ecg", "thermometer.medium", "fan", "bolt.fill", "battery.100percent", "powerplug",
                          "wifi", "network", "globe", "antenna.radiowaves.left.and.right", "shield", "lock", "clock", "calendar", "timer", "stopwatch", "bell", "flag", "star", "heart", "moon.stars", "sun.max", "cup.and.saucer", "music.note",
                          "note.text", "checklist", "tray", "paintpalette", "eyedropper", "hammer", "terminal", "shippingbox", "leaf", "sparkles", "square.grid.2x2", "circle.grid.2x2", "ellipsis.circle", "laptopcomputer", "headphones", "house", "briefcase", "airplane"]
    var body: some View {
        Button { isOpen = true } label: { Image(systemName: symbol.isEmpty ? usual : symbol).frame(width: 26) }
            .accessibilityLabel(t("Choose a symbol", "انتخاب نماد"))
            .popover(isPresented: $isOpen) { grid.inMakistaLanguage() }
    }
    var grid: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 4), count: 8), spacing: 4) {
                ForEach(Self.choices, id: \.self) { s in
                    Button { symbol = s == usual ? "" : s; isOpen = false } label: {
                        Image(systemName: s).frame(width: 30, height: 26).background(.primary.opacity((symbol.isEmpty ? usual : symbol) == s ? 0.16 : 0), in: .rect(cornerRadius: 7)).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityLabel(s.replacingOccurrences(of: ".", with: " "))
                }
            }
            HStack {
                TextField(t("Name in SF Symbols", "نام در SF Symbols"), text: $name, prompt: Text(verbatim: "star.circle")).labelsHidden().textFieldStyle(.roundedBorder).leftToRight().onSubmit(take)
                Button(t("Use", "استفاده"), action: take).disabled(!isKnown)
                Button(t("Usual", "معمول")) { symbol = ""; isOpen = false }.disabled(symbol.isEmpty || symbol == usual)
            }
        }
        .padding(12).frame(width: 292)
    }
    private var isKnown: Bool { !name.isEmpty && NSImage(systemSymbolName: name.trimmingCharacters(in: .whitespaces), accessibilityDescription: nil) != nil }
    private func take() { if isKnown { symbol = name.trimmingCharacters(in: .whitespaces); isOpen = false } }
}
