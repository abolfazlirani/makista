import AppKit
import MakistaKit
import SwiftUI
import UniformTypeIdentifiers

/// The settings for arranging windows.
struct WindowsPage: View {
    @Binding var settings: WindowsSettings
    @State private var tab: Tab
    /// A zone or layout that is unfolded from the start.
    private let open: UUID?
    private let controller = WindowsController.shared

    enum Tab: CaseIterable { case places, dragging, sizes, layouts, more
        @MainActor var title: String {
            switch self {
            case .places: t("Shortcuts", "میان‌برها")
            case .dragging: t("Dragging", "کشیدن")
            case .sizes: t("Sizes", "اندازه‌ها")
            case .layouts: t("Layouts", "چیدمان‌ها")
            case .more: t("More", "بیشتر")
            }
        }
    }

    init(settings: Binding<WindowsSettings>, tab: Tab = .places, open: UUID? = nil) { _settings = settings; _tab = State(initialValue: tab); self.open = open }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Toggle(t("On", "روشن"), isOn: $settings.enabled).toggleStyle(.switch)
                Spacer(minLength: 0)
                Picker("", selection: $tab) { ForEach(Tab.allCases, id: \.self) { Text($0.title).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().fixedSize().accessibilityLabel(t("Section", "بخش"))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 6)
            if !settings.enabled {
                Text(t("Puts windows side by side with a shortcut or a drag to the edge of the screen. Nothing moves until you ask for it.",
                       "پنجره‌ها را با میان‌بر یا کشیدن به لبهٔ صفحه کنار هم می‌چیند. تا نخواهید هیچ پنجره‌ای جابه‌جا نمی‌شود."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24).padding(.top, 4)
            } else if !Permission.shared.granted {
                WindowPermissionBanner()
            } else if settings.edges.isOn, controller.macSnaps, !settings.surroundings.pausesMacTiling {
                WindowBanner(symbol: "macwindow.on.rectangle", text: t("The Mac snaps windows at the edges too, so both would answer to one drag.", "خود مک هم پنجره‌ها را به لبه‌ها می‌چسباند، پس هر دو به یک کشیدن جواب می‌دهند.")) {
                    Button(t("See the Choice", "دیدن گزینه")) { tab = .more }
                }
            }
            switch tab {
            case .places: WindowPlacesForm(settings: $settings, open: open)
            case .dragging: WindowDraggingForm(settings: $settings)
            case .sizes: WindowSizesForm(settings: $settings)
            case .layouts: WindowLayoutsForm(settings: $settings, open: open)
            case .more: WindowMoreForm(settings: $settings)
            }
        }
        .onAppear { controller.lookAtTiling() }
    }
}

extension WindowsSettings {
    /// A shortcut as something a row can change.
    subscript(command: WindowCommand) -> KeyCombo? { get { shortcuts[command.key] } set { shortcuts[command.key] = newValue } }
}

private struct WindowPutBack: View {
    @Binding var settings: WindowsSettings
    private let controller = WindowsController.shared
    enum Kind { case zone, layout, file, undone }
    let kind: Kind
    var body: some View {
        if let text { LabeledContent(text) { Button(t("Put Back", "برگرداندن"), action: putBack) } }
    }
    private func putBack() {
        switch kind {
        case .zone, .layout: controller.putBack(into: &settings)
        case .file: controller.putBackReplaced(into: &settings)
        case .undone: controller.putBackUndone(into: &settings)
        }
    }
    private var text: String? {
        func gone(_ name: String) -> String { t("“\(name)” was removed.", "\u{200F}«\(name)» حذف شد.") }
        if kind == .file { return controller.replaced.isEmpty ? nil : t("The file’s settings replaced yours.", "تنظیمات فایل جای تنظیمات شما را گرفت.") }
        if kind == .undone { return controller.undone.isEmpty ? nil : t("Your earlier settings replaced the file’s.", "تنظیمات قبلی شما جای تنظیمات فایل را گرفت.") }
        return switch (controller.removed, kind) {
        case (.zone(let z, _, _)?, .zone): gone(z.title)
        case (.layout(let l, _)?, .layout): gone(l.title)
        case (.replaced(let l)?, .layout): t("“\(l.title)” now has other windows than before.", "پنجره‌های «\(l.title)» با قبل فرق دارد.")
        default: nil
        }
    }
}

// MARK: Shortcuts

private struct WindowPlacesForm: View {
    @Binding var settings: WindowsSettings
    @State private var open: UUID?

    init(settings: Binding<WindowsSettings>, open: UUID?) { _settings = settings; _open = State(initialValue: open) }

    var body: some View {
        Form {
            Section {
                WindowShortcutRow(trigger: .command(.grid), title: t("Open the grid", "باز کردن شبکه"), combo: $settings[.grid], settings: settings)
                count(t("Columns", "ستون‌ها"), $settings.grid.columns, WindowsSettings.columnRange)
                count(t("Rows", "ردیف‌ها"), $settings.grid.rows, WindowsSettings.rowRange)
                Toggle(t("Show the choice on the screen itself", "نمایش انتخاب روی خود صفحه"), isOn: $settings.grid.showsOnScreen)
                Toggle(t("Close it after placing", "بستن بعد از چیدن"), isOn: $settings.grid.closesAfterPick)
            } header: { Text(t("Grid", "شبکه")) } footer: {
                Text(t("A small map of the screen. Drag across its cells and the window in front takes that part.", "نقشهٔ کوچکی از صفحه. روی خانه‌هایش بکشید تا پنجرهٔ جلویی همان بخش را بگیرد."))
            }
            ForEach(WindowPlace.Group.allCases, id: \.self) { group in
                Section(group.title) {
                    ForEach(WindowPlace.allCases.filter { $0.group == group }) { place in
                        WindowShortcutRow(trigger: .command(.place(place)), glyph: WindowGlyph(place), combo: $settings[.place(place)], settings: settings)
                    }
                }
            }
            zones
            Section {
                Button(t("Back to the Usual Shortcuts", "برگشت به میان‌برهای معمول")) { settings.shortcuts = WindowCommand.usual }.disabled(settings.shortcuts == WindowCommand.usual)
                Button(t("Remove All Shortcuts", "حذف همهٔ میان‌برها")) { settings.shortcuts = [:] }.disabled(settings.shortcuts.isEmpty)
            }
        }
        .formStyle(.grouped)
    }

    private func count(_ title: String, _ value: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
        LabeledContent(title) {
            HStack { Text(number(value.wrappedValue)).monospacedDigit().foregroundStyle(.secondary); Stepper("", value: value, in: range).labelsHidden().accessibilityLabel(title).accessibilityValue(number(value.wrappedValue)) }
        }
    }

    private var zones: some View {
        Section {
            if settings.zones.isEmpty { WindowNote(t("No zones yet. Add one for a part of the screen that isn’t listed above.", "هنوز ناحیه‌ای نیست. برای بخشی از صفحه که بالا نیامده یکی اضافه کنید.")) }
            ForEach($settings.zones) { $zone in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        WindowGlyph(unit: zone.unit)
                        TextField(t("Name", "نام"), text: $zone.name, prompt: Text(t("Zone", "ناحیه"))).labelsHidden().textFieldStyle(.roundedBorder).fromLeadingEdge().frame(maxWidth: 190)
                        Spacer(minLength: 4)
                        WindowKeyRecorder(title: zone.title, combo: $zone.shortcut)
                        DockRowButton(symbol: "slider.horizontal.3", label: t("Change \(zone.title)", "تغییر \(zone.title)")) { withAnimation { open = open == zone.id ? nil : zone.id } }
                        DockRowButton(symbol: "minus.circle", label: t("Remove \(zone.title)", "حذف \(zone.title)")) { WindowsController.shared.remove(zone: zone.id, from: &settings) }
                    }
                    if let combo = zone.shortcut, let why = WindowsController.shared.problem(combo, for: .zone(zone.id), in: settings) { WindowNote(why, warns: true) }
                    if open == zone.id {
                        WindowZoneEditor(zone: $zone, others: settings.zones.filter { $0.id != zone.id })
                        WindowDisplayChoice(chosen: $zone.displays)
                    }
                }
            }
            WindowPutBack(settings: $settings, kind: .zone)
            Button(t("Add a Zone", "افزودن ناحیه")) {
                let new = WindowZone(name: WindowsController.freeName(t("Zone", "ناحیه"), settings.zones.map(\.name)), x: 0.25, width: 0.5)
                settings.zones.append(new)
                withAnimation { open = new.id }
            }
        } header: { Text(t("My Zones", "ناحیه‌های من")) } footer: {
            Text(settings.edges.zoneKey == .none ? t("Parts of the screen you draw yourself.", "بخش‌هایی از صفحه که خودتان می‌کشید.")
                 : t("Parts of the screen you draw yourself. Hold \(settings.edges.zoneKey.title) while dragging a window to see them.", "بخش‌هایی از صفحه که خودتان می‌کشید. برای دیدنشان هنگام کشیدن پنجره \(settings.edges.zoneKey.title) را نگه دارید."))
        }
    }
}

/// On which displays a zone counts. With one display and no choice made there is nothing to ask.
private struct WindowDisplayChoice: View {
    @Binding var chosen: [String]
    var body: some View {
        let here = WindowsController.shared.displays
        if here.count > 1 || !chosen.isEmpty {
            Toggle(t("On every display", "روی همهٔ نمایشگرها"), isOn: Binding(get: { chosen.isEmpty }, set: { chosen = $0 ? [] : here.map(\.id) }))
            if !chosen.isEmpty {
                ForEach(here) { d in Toggle(d.name, isOn: Binding(get: { chosen.contains(d.id) }, set: { on in chosen = on ? chosen + [d.id] : chosen.filter { $0 != d.id } })) }
                if !here.contains(where: { chosen.contains($0.id) }) { WindowNote(t("Its display isn’t connected now.", "نمایشگرش الان وصل نیست.")) }
            }
        }
    }
}

// MARK: Dragging

private struct WindowDraggingForm: View {
    @Binding var settings: WindowsSettings
    @State private var isPortrait = false

    var body: some View {
        Form {
            if settings.enabled, WindowsController.shared.isDeaf { WindowNote(t("macOS didn’t let Makista notice drags. Switching this page off and on tries again.", "مک اجازه نداد مکیستا متوجه کشیدن‌ها شود. با خاموش و روشن کردن این صفحه دوباره امتحان می‌شود."), warns: true) }
            Section {
                Toggle(t("Snap windows at the edges", "چسباندن پنجره‌ها به لبه‌ها"), isOn: $settings.edges.isOn)
                if settings.edges.isOn { WindowEdgeMap(settings: $settings, isPortrait: $isPortrait).padding(.vertical, 6) }
            } header: { Text(t("Edges and Corners", "لبه‌ها و گوشه‌ها")) } footer: {
                Text(t("Drag a window by its title bar until the pointer is at an edge or a corner, then let go.", "پنجره را از نوار عنوانش بکشید تا نشانگر به لبه یا گوشهٔ صفحه برسد، بعد رها کنید."))
            }
            if settings.edges.isOn {
                Section(t("While Dragging", "هنگام کشیدن")) {
                    keys(t("Hold to drag without snapping", "نگه دارید تا نچسبد"), $settings.edges.skipKey)
                    keys(t("Snap only while holding", "فقط با نگه داشتن این کلید بچسبد"), $settings.edges.neededKey)
                    keys(t("Hold to see my zones", "نگه دارید تا ناحیه‌ها دیده شوند"), $settings.edges.zoneKey)
                    if clash { WindowNote(t("One key can’t mean two things here. Choose different ones.", "یک کلید این‌جا نمی‌تواند دو معنا داشته باشد. کلیدهای متفاوتی انتخاب کنید."), warns: true) }
                    DockSlider(title: t("How close to the edge", "نزدیکی به لبه"), value: $settings.edges.depth, range: WindowsSettings.depths)
                    DockSlider(title: t("Length of the corners", "طول گوشه‌ها"), value: $settings.edges.corner, range: WindowsSettings.corners, step: 5)
                    Toggle(t("Also at edges between two displays", "در مرز میان دو نمایشگر هم"), isOn: $settings.edges.betweenDisplays)
                    Toggle(t("Tap on the trackpad when a place is reached", "ضربهٔ ترک‌پد هنگام رسیدن به هر جا"), isOn: $settings.edges.haptics)
                    Toggle(t("Give a window its earlier size back when it is dragged off", "برگشت اندازهٔ قبلی وقتی پنجره از جایش کشیده شود"), isOn: $settings.restoresOnDragAway)
                }
                look
            }
            hold
        }
        .formStyle(.grouped)
    }

    private var clash: Bool {
        let used = [settings.edges.skipKey, settings.edges.neededKey, settings.edges.zoneKey].filter { $0 != .none }
        return Set(used).count < used.count
    }
    private func keys(_ title: String, _ key: Binding<WindowDragKey>) -> some View {
        Picker(title, selection: key) { ForEach(WindowDragKey.allCases, id: \.self) { Text($0.title).tag($0) } }
    }

    private var look: some View {
        Section(t("Preview", "پیش‌نمایش")) {
            Toggle(t("Show where the window will land", "نمایش جایی که پنجره می‌رود"), isOn: $settings.preview.isOn)
            if settings.preview.isOn {
                WindowPreviewSample(look: settings.preview)
                Toggle(t("With the name of the place", "با نام آن‌جا"), isOn: $settings.preview.showsName)
                DockSlider(title: t("Strength of the color", "پررنگی"), value: $settings.preview.opacity, range: WindowsSettings.opacities, step: 0.01, unit: .share)
                DockSlider(title: t("Round corners", "گردی گوشه‌ها"), value: $settings.preview.radius, range: WindowsSettings.radii)
                Toggle(t("A color of my own", "رنگ دلخواه"), isOn: Binding(get: { settings.preview.tint != nil }, set: { settings.preview.tint = $0 ? SharedColor(red: 0.2, green: 0.6, blue: 0.55) : nil }))
                if let tint = settings.preview.tint {
                    ColorPicker(t("Color", "رنگ"), selection: Binding(get: { tint.paint }, set: { new in
                        if let c = NSColor(new).usingColorSpace(.sRGB) { settings.preview.tint = SharedColor(red: c.redComponent, green: c.greenComponent, blue: c.blueComponent) }
                    }), supportsOpacity: false)
                }
            }
        }
    }

    private var hold: some View {
        Section {
            Toggle(t("Move windows from anywhere inside them", "جابه‌جایی پنجره از هر جای آن"), isOn: $settings.grab.isOn)
            if settings.grab.isOn {
                LabeledContent(t("While holding", "با نگه داشتن")) {
                    HStack(spacing: 4) {
                        ForEach(WindowGrab.keys, id: \.self) { key in
                            Toggle(isOn: held(key)) { Text(verbatim: Self.symbol(key)).frame(minWidth: 16) }.toggleStyle(.button)
                                .disabled(settings.grab.modifiers & ~key & ~KeyCombo.shift == 0).accessibilityLabel(Self.name(key))
                        }
                    }
                    .environment(\.layoutDirection, .leftToRight)
                }
                DockPicker(t("Resize", "تغییر اندازه"), $settings.grab.resize) { $0.title }
                if settings.grab.resize == .withShift, settings.grab.modifiers & KeyCombo.shift != 0 { WindowNote(t("⇧ already moves windows, so it can’t resize them as well.", "⇧ همین حالا برای جابه‌جایی است و نمی‌تواند اندازه را هم عوض کند."), warns: true) }
                if settings.grab.resize != .off { DockPicker(t("It pulls", "کدام گوشه کشیده شود"), $settings.grab.corner) { $0.title } }
                Toggle(t("Bring the window to the front", "آوردن پنجره به جلو"), isOn: $settings.grab.raises)
                if settings.edges.isOn { Toggle(t("Snap at the edges here too", "چسبیدن به لبه‌ها در این حالت هم"), isOn: $settings.grab.snaps) }
            }
        } header: { Text(t("Hold Anywhere", "گرفتن از هر جا")) } footer: {
            Text(t("A click with these keys that doesn’t become a drag still reaches the app.", "کلیک با این کلیدها، اگر به کشیدن نرسد، همچنان به خود برنامه می‌رسد."))
        }
    }
    private func held(_ key: UInt64) -> Binding<Bool> {
        Binding(get: { settings.grab.modifiers & key != 0 }, set: { settings.grab.modifiers = $0 ? settings.grab.modifiers | key : settings.grab.modifiers & ~key })
    }
    static func symbol(_ key: UInt64) -> String { switch key { case KeyCombo.control: "⌃"; case KeyCombo.option: "⌥"; case KeyCombo.shift: "⇧"; case KeyCombo.command: "⌘"; default: "fn" } }
    static func name(_ key: UInt64) -> String { switch key { case KeyCombo.control: "Control"; case KeyCombo.option: "Option"; case KeyCombo.shift: "Shift"; case KeyCombo.command: "Command"; default: "Fn" } }
}

/// The preview as it will look, over a stand-in for a desktop.
private struct WindowPreviewSample: View {
    let look: WindowPreviewLook
    @State private var model = WindowPreviewModel()
    var body: some View {
        WindowPreviewView(model: model)
            .frame(width: 300, height: 150)
            .background(LinearGradient(colors: [.indigo.opacity(0.7), .teal.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(.rect(cornerRadius: 10)).frame(maxWidth: .infinity)
            .onChange(of: look, initial: true) {
                model.look = look
                model.boxes = [.init(id: "sample", frame: CGRect(x: 150, y: 8, width: 142, height: 134), name: WindowPlace.rightHalf.title(), isChosen: true)]
            }
    }
}

// MARK: Sizes

private struct WindowSizesForm: View {
    @Binding var settings: WindowsSettings

    var body: some View {
        Form {
            Section(t("The Same Shortcut Again", "زدن دوبارهٔ همان میان‌بر")) {
                DockPicker(t("On halves and corners it", "برای نیمه‌ها و گوشه‌ها"), $settings.repeats) { $0.title }
                if settings.repeats == .sizes || settings.repeats == .both {
                    LabeledContent(t("After a half comes", "بعد از نیمه")) {
                        if settings.shares.isEmpty { Text(t("nothing else", "چیز دیگری نیست")).foregroundStyle(.secondary) }
                        else { Text(settings.shares.map(\.title).joined(separator: t(", then ", "، بعد "))).multilineTextAlignment(.trailing) }
                    }
                    ForEach(WindowShare.allCases, id: \.self) { share in
                        HStack {
                            Toggle(share.title, isOn: Binding(get: { settings.shares.contains(share) }, set: { on in if on { settings.shares.append(share) } else { settings.shares.removeAll { $0 == share } } }))
                                .toggleStyle(.checkbox)
                            Spacer()
                            if let i = settings.shares.firstIndex(of: share), settings.shares.count > 1 {
                                DockRowButton(symbol: "chevron.up", label: t("\(share.title) earlier", "\(share.title) زودتر")) { settings.shares.swapAt(i, i - 1) }.disabled(i == 0)
                                DockRowButton(symbol: "chevron.down", label: t("\(share.title) later", "\(share.title) دیرتر")) { settings.shares.swapAt(i, i + 1) }.disabled(i + 1 >= settings.shares.count)
                            }
                        }
                    }
                    DockPicker(t("In corners it changes", "در گوشه‌ها عوض می‌شود"), $settings.cornerAxis) { $0.title }
                }
                Toggle(t("Thirds, quarters and sixths go on to the one beside them", "یک‌سوم‌ها، یک‌چهارم‌ها و یک‌ششم‌ها به کناری می‌روند"), isOn: $settings.walksRow)
                Toggle(t("Fill the Screen brings the earlier size back", "\u{200F}«پر کردن صفحه» اندازهٔ قبلی را برمی‌گرداند"), isOn: $settings.maximizeAgainRestores)
            }
            Section(t("Space Around Windows", "فضای دور پنجره‌ها")) {
                WindowGapSample(gaps: settings.gaps)
                DockSlider(title: t("Between windows", "بین پنجره‌ها"), value: $settings.gaps.between, range: WindowsSettings.gapRange)
                DockSlider(title: t("At the top", "بالا"), value: $settings.gaps.margins.top, range: WindowsSettings.marginRange)
                DockSlider(title: t("At the bottom", "پایین"), value: $settings.gaps.margins.bottom, range: WindowsSettings.marginRange)
                DockSlider(title: t("On the left", "چپ"), value: $settings.gaps.margins.left, range: WindowsSettings.marginRange)
                DockSlider(title: t("On the right", "راست"), value: $settings.gaps.margins.right, range: WindowsSettings.marginRange)
                Toggle(t("Also when a window fills the screen", "وقتی پنجره صفحه را پر می‌کند هم"), isOn: $settings.gaps.whenMaximized)
                Toggle(t("On the main display only", "فقط روی نمایشگر اصلی"), isOn: $settings.gaps.mainDisplayOnly)
            }
            Section(t("Measures", "مقدارها")) {
                DockSlider(title: t("Nearly full: width", "تقریباً پر: عرض"), value: $settings.sizes.almostWidth, range: WindowsSettings.almostRange, step: 0.01, unit: .share)
                DockSlider(title: t("Nearly full: height", "تقریباً پر: ارتفاع"), value: $settings.sizes.almostHeight, range: WindowsSettings.almostRange, step: 0.01, unit: .share)
                DockSlider(title: t("Larger and Smaller, on each side", "بزرگ‌تر و کوچک‌تر، در هر طرف"), value: $settings.sizes.step, range: WindowsSettings.steps, step: 5)
                DockSlider(title: t("Never smaller than", "کوچک‌تر نشود از"), value: $settings.sizes.least, range: WindowsSettings.leasts, step: 0.01, unit: .share)
            }
            Section(t("Movement", "حرکت")) {
                Toggle(t("Windows glide to their place", "پنجره‌ها نرم سر جایشان بروند"), isOn: $settings.motion.glides)
                if settings.motion.glides {
                    DockSlider(title: t("How long it takes", "مدت حرکت"), value: $settings.motion.duration, range: WindowsSettings.durations, step: 0.05, unit: .seconds)
                    Toggle(t("Not while the Mac reduces motion", "وقتی مک حرکت‌ها را کم کرده، نه"), isOn: $settings.motion.followsReduceMotion)
                }
            }
            Section(t("Between Displays", "بین نمایشگرها")) {
                DockPicker(t("On another display a window", "پنجره روی نمایشگر دیگر"), $settings.crossing) { $0.title }
                Toggle(t("The pointer goes along", "نشانگر هم همراهش برود"), isOn: $settings.pointerFollows)
            }
        }
        .formStyle(.grouped)
    }
}

/// Two halves on a small screen, with the space around them to scale.
private struct WindowGapSample: View {
    let gaps: WindowGaps
    var body: some View {
        let size = CGSize(width: 288, height: 180), scale = 0.2
        let display = DeskDisplay(id: "", name: "", frame: CGRect(origin: .zero, size: CGSize(width: size.width / scale, height: size.height / scale)), visible: CGRect(origin: .zero, size: CGSize(width: size.width / scale, height: size.height / scale)), isMain: true)
        let area = WindowPlanner.areas([display], reserved: [:], gaps: gaps, companion: WindowCompanion(), on: nil).areas.first
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8).fill(.primary.opacity(0.07))
            if let area {
                ForEach([WindowPlace.leftHalf, .topRight, .bottomRight]) { place in
                    let f = area.frame(place.unit(portrait: false) ?? .zero)
                    RoundedRectangle(cornerRadius: 3).fill(.tint.opacity(0.5)).frame(width: max(1, f.width * scale), height: max(1, f.height * scale)).offset(x: f.minX * scale, y: f.minY * scale)
                }
            }
        }
        .frame(width: size.width, height: size.height).clipShape(.rect(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.secondary.opacity(0.4)))
        .environment(\.layoutDirection, .leftToRight).frame(maxWidth: .infinity).accessibilityHidden(true)
    }
}

// MARK: Layouts and the companion

private struct WindowLayoutsForm: View {
    @Binding var settings: WindowsSettings
    @State private var open: UUID?
    @State private var said: String?
    private let controller = WindowsController.shared

    init(settings: Binding<WindowsSettings>, open: UUID?) { _settings = settings; _open = State(initialValue: open) }

    private var mayAct: Bool { settings.enabled && Permission.shared.granted }

    var body: some View {
        Form {
            Section {
                if settings.layouts.isEmpty { WindowNote(t("No layouts yet. Arrange your windows the way you like them, then save.", "هنوز چیدمانی نیست. پنجره‌ها را همان‌طور که دوست دارید بچینید و ذخیره کنید.")) }
                ForEach($settings.layouts) { $layout in row($layout) }
                WindowPutBack(settings: $settings, kind: .layout)
                HStack {
                    if controller.displays.count > 1 {
                        Menu(t("Save the Windows Now", "ذخیرهٔ چیدمان الان")) {
                            Button(t("On All Displays", "روی همهٔ نمایشگرها")) { save(nil) }
                            ForEach(controller.displays) { d in Button(d.name) { save(d.id) } }
                        }.fixedSize()
                    } else { Button(t("Save the Windows Now", "ذخیرهٔ چیدمان الان")) { save(nil) } }
                    if let said { WindowNote(said) }
                }
                .disabled(!mayAct)
                if !mayAct { WindowNote(settings.enabled ? t("This needs the permission above.", "به مجوز بالای صفحه نیاز دارد.") : t("Turn this page on first.", "اول این صفحه را روشن کنید.")) }
            } header: { Text(t("Saved Layouts", "چیدمان‌های ذخیره‌شده")) } footer: {
                Text(t("Makista notes each window’s app, title, place and display, on this Mac only. Apps that aren’t open are skipped, never opened.", "مکیستا برنامه، عنوان، جا و نمایشگر هر پنجره را فقط روی همین مک یادداشت می‌کند. از برنامه‌های بسته می‌گذرد و بازشان نمی‌کند."))
            }
            companion
        }
        .formStyle(.grouped)
    }

    private func save(_ display: String?, into id: UUID? = nil) {
        controller.capture(display: display, into: id) { report in said = report == .done ? t("Saved.", "ذخیره شد.") : report.text }
    }

    private func row(_ layout: Binding<WindowLayout>) -> some View {
        let l = layout.wrappedValue, i = settings.layouts.firstIndex { $0.id == l.id } ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                WindowLayoutGlyph(seats: l.seats)
                VStack(alignment: .leading, spacing: 2) {
                    TextField(t("Name", "نام"), text: layout.name, prompt: Text(t("Layout", "چیدمان"))).labelsHidden().textFieldStyle(.roundedBorder).fromLeadingEdge().frame(maxWidth: 190)
                    Text(l.seats.count == 1 ? t("1 window", "۱ پنجره") : t("\(number(l.seats.count)) windows", "\(number(l.seats.count)) پنجره")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Button(t("Arrange", "بچین")) { controller.apply(layout: l.id) }.disabled(!mayAct).accessibilityLabel(t("Arrange \(l.title)", "چیدن \(l.title)"))
                DockRowButton(symbol: "slider.horizontal.3", label: t("Change \(l.title)", "تغییر \(l.title)")) { withAnimation { open = open == l.id ? nil : l.id } }
                DockRowButton(symbol: "minus.circle", label: t("Remove \(l.title)", "حذف \(l.title)")) { controller.remove(layout: l.id, from: &settings) }
            }
            if open == l.id {
                WindowShortcutRow(trigger: .layout(l.id), title: t("Shortcut", "میان‌بر"), combo: layout.shortcut, settings: settings)
                Toggle(t("Come back when its display is connected", "با وصل شدن نمایشگرش برگردد"), isOn: layout.returnsWithDisplay)
                Toggle(t("Tell an app’s windows apart by their titles", "پنجره‌های یک برنامه از روی عنوان شناخته شوند"), isOn: layout.matchesTitles)
                ForEach(l.seats) { seat in
                    HStack(spacing: 8) {
                        WindowAppIcon(bundleID: seat.bundleID)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(seat.app).lineLimit(1)
                            Text(seat.title.isEmpty ? seat.displayName : "\(seat.title) · \(seat.displayName)").font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer(minLength: 4)
                        WindowGlyph(unit: seat.unit.intersection(CGRect(x: 0, y: 0, width: 1, height: 1)).isNull ? .zero : seat.unit.intersection(CGRect(x: 0, y: 0, width: 1, height: 1)))
                        DockRowButton(symbol: "minus.circle", label: t("Leave out \(seat.app)", "کنار گذاشتن \(seat.app)")) { layout.wrappedValue.seats.removeAll { $0.id == seat.id } }
                    }
                }
                let isAway = l.display.map { id in !controller.displays.contains { $0.id == id } } ?? false
                if let id = l.display {
                    let name = controller.displays.first { $0.id == id }?.name ?? l.seats.first { $0.display == id }?.displayName ?? t("no longer known", "نامعلوم")
                    WindowNote(isAway ? t("Saved for the display “\(name)” only. Connect it to save the windows again.", "فقط برای نمایشگر «\(name)» ذخیره شده است. برای ذخیرهٔ دوباره آن را وصل کنید.") : t("Saved for the display “\(name)” only.", "فقط برای نمایشگر «\(name)» ذخیره شده است."))
                }
                HStack {
                    Button(t("Save the Windows Here Again", "ذخیرهٔ دوباره در همین چیدمان")) { save(l.display, into: l.id) }.disabled(!mayAct || isAway)
                    Button(t("Duplicate", "ساختن یک کپی")) {
                        var copy = l; copy.id = UUID(); copy.shortcut = nil; copy.name = WindowsController.freeName(l.title, settings.layouts.map(\.name))
                        settings.layouts.insert(copy, at: min(i + 1, settings.layouts.count))
                    }
                    Spacer()
                    if settings.layouts.count > 1 {
                        DockRowButton(symbol: "chevron.up", label: t("Move \(l.title) up", "انتقال \(l.title) به بالا")) { settings.layouts.swapAt(i, i - 1) }.disabled(i == 0)
                        DockRowButton(symbol: "chevron.down", label: t("Move \(l.title) down", "انتقال \(l.title) به پایین")) { settings.layouts.swapAt(i, i + 1) }.disabled(i + 1 >= settings.layouts.count)
                    }
                }
            }
        }
    }

    private var companion: some View {
        Section {
            LabeledContent(t("App", "برنامه")) {
                HStack(spacing: 8) {
                    if !settings.companion.bundleID.isEmpty { WindowAppIcon(bundleID: settings.companion.bundleID); Text(settings.companion.name) }
                    WindowAppMenu(title: settings.companion.bundleID.isEmpty ? t("Choose…", "انتخاب…") : t("Change…", "تغییر…"), taken: [settings.companion.bundleID]) { id, name in settings.companion.bundleID = id; settings.companion.name = name }
                    if !settings.companion.bundleID.isEmpty { DockRowButton(symbol: "minus.circle", label: t("Remove the companion", "حذف همراه")) { settings.companion.bundleID = ""; settings.companion.name = ""; settings.companion.isOn = false } }
                }
            }
            Toggle(t("Keep its strip free", "نوارش آزاد بماند"), isOn: $settings.companion.isOn).disabled(settings.companion.bundleID.isEmpty)
            DockPicker(t("Side", "سمت"), $settings.companion.side) { $0.title }
            DockSlider(title: t("Width", "عرض"), value: $settings.companion.width, range: WindowsSettings.companionWidths, step: 10)
            Toggle(t("Fit again when the app opens or a display changes", "با باز شدن برنامه یا تغییر نمایشگر دوباره جا بده"), isOn: $settings.companion.keepsFitting)
            WindowShortcutRow(trigger: .command(.companion), title: t("Shortcut to switch it", "میان‌بر روشن و خاموش"), combo: $settings[.companion], settings: settings)
            WindowShortcutRow(trigger: .command(.refit), title: t("Shortcut to fit the windows again", "میان‌بر جا دادن دوبارهٔ پنجره‌ها"), combo: $settings[.refit], settings: settings)
        } header: { Text(t("Companion", "همراه")) } footer: {
            Text(t("An app you always want in sight, such as your tasks, keeps one side of its screen. Other windows share the rest.", "برنامه‌ای که همیشه باید جلوی چشم باشد، مثل فهرست کارها، یک طرف صفحه را نگه می‌دارد و بقیهٔ پنجره‌ها باقی صفحه را تقسیم می‌کنند."))
        }
    }
}

// MARK: More

private struct WindowMoreForm: View {
    @Binding var settings: WindowsSettings
    @State private var said: (text: String, warns: Bool)?
    @State private var asksReset = false
    /// What a file holds, until the user says that it may replace what is here.
    @State private var incoming: WindowsSettings?
    private let controller = WindowsController.shared

    var body: some View {
        Form {
            Section {
                if settings.exceptions.isEmpty { WindowNote(t("No exceptions. Makista arranges the windows of every app.", "استثنایی نیست. مکیستا پنجرهٔ همهٔ برنامه‌ها را می‌چیند.")) }
                ForEach($settings.exceptions) { $e in
                    HStack(spacing: 10) {
                        WindowAppIcon(bundleID: e.bundleID)
                        Text(e.name).lineLimit(1)
                        Spacer(minLength: 8)
                        Toggle(t("Not by shortcut", "نه با میان‌بر"), isOn: $e.shortcuts).toggleStyle(.checkbox).accessibilityLabel(t("Shortcuts leave \(e.name) alone", "میان‌برها به \(e.name) کاری ندارند"))
                        Toggle(t("Not by dragging", "نه با کشیدن"), isOn: $e.dragging).toggleStyle(.checkbox).accessibilityLabel(t("Dragging leaves \(e.name) alone", "کشیدن به \(e.name) کاری ندارد"))
                        DockRowButton(symbol: "minus.circle", label: t("Remove \(e.name)", "حذف \(e.name)")) { settings.exceptions.removeAll { $0.bundleID == e.bundleID } }
                    }
                }
                WindowAppMenu(title: t("Add an App", "افزودن برنامه"), taken: Set(settings.exceptions.map(\.bundleID))) { id, name in settings.exceptions.append(WindowException(bundleID: id, name: name)) }
            } header: { Text(t("Exceptions", "استثناها")) } footer: { Text(t("Makista doesn’t move the windows of these apps in the ways that are ticked.", "مکیستا پنجره‌های این برنامه‌ها را به روش‌هایی که تیک خورده جابه‌جا نمی‌کند.")) }
            Section {
                Toggle(t("Pause the Mac’s own snapping while Makista’s is on", "توقف چسباندن خود مک تا وقتی چسباندن مکیستا روشن است"), isOn: $settings.surroundings.pausesMacTiling)
                WindowNote(settings.surroundings.pausesMacTiling
                           ? t("Your own values are kept and put back when you turn this off or quit Makista.", "مقدارهای خودتان نگه داشته شده و با خاموش کردن این گزینه یا خروج از مکیستا برمی‌گردند.")
                           : t("This changes three settings of macOS under Desktop & Dock: snapping at the edges, at the menu bar, and with ⌥. They are put back when you turn it off or quit Makista.", "این کار سه تنظیم مک در بخش Desktop & Dock را عوض می‌کند: چسباندن به لبه‌ها، به نوار منو، و با ⌥. با خاموش کردن آن یا خروج از مکیستا برمی‌گردند."))
                if settings.enabled, settings.surroundings.pausesMacTiling, settings.edges.isOn, Permission.shared.granted, controller.macSnaps { WindowNote(t("The Mac’s snapping is still on. macOS didn’t take the change.", "چسباندن خود مک هنوز روشن است. مک این تغییر را نپذیرفت."), warns: true) }
            } header: { Text(t("The Mac’s Own Snapping", "چسباندن خود مک")) }
            Section(t("Keep Free", "جای آزاد")) {
                DockPicker(t("Room for Makista’s Dock", "جا برای داک مکیستا"), $settings.surroundings.dockRoom) { $0.title }
                Toggle(t("Room for Stage Manager’s strip", "جا برای نوار Stage Manager"), isOn: $settings.surroundings.stageRoom)
                if settings.surroundings.stageRoom { DockSlider(title: t("Width of the strip", "عرض نوار"), value: $settings.surroundings.stageWidth, range: WindowsSettings.stageWidths, step: 5) }
            }
            Section(t("Menu Bar", "نوار منو")) { Toggle(t("“Arrange Window” in Makista’s menu", "\u{200F}«چیدن پنجره» در منوی مکیستا"), isOn: $settings.surroundings.showsInMenu) }
            Section {
                HStack {
                    Button(t("Export…", "گرفتن خروجی…")) { export() }
                    Button(t("Import…", "وارد کردن…")) { bringIn() }
                    Spacer()
                    Button(t("Reset Everything…", "بازنشانی همه…")) { asksReset = true }
                }
                if let said { WindowNote(said.text, warns: said.warns) }
                WindowPutBack(settings: $settings, kind: .file)
                WindowPutBack(settings: $settings, kind: .undone)
            } header: { Text(t("These Settings as a File", "این تنظیمات در یک فایل")) } footer: { Text(t("Saved layouts go along, with the titles of their windows.", "چیدمان‌های ذخیره‌شده هم همراهشان می‌روند، با عنوان پنجره‌هایشان.")) }
        }
        .formStyle(.grouped)
        .confirmationDialog(t("Go back to the usual settings for windows?", "تنظیمات پنجره‌ها به حالت معمول برگردد؟"), isPresented: $asksReset) {
            Button(t("Reset", "بازنشانی"), role: .destructive) { let on = settings.enabled; settings = WindowsSettings(); settings.enabled = on }
            Button(t("Cancel", "انصراف"), role: .cancel) {}
        } message: { Text(t("Your zones, layouts, exceptions and shortcuts are removed.", "ناحیه‌ها، چیدمان‌ها، استثناها و میان‌برهای شما حذف می‌شوند.")) }
        .confirmationDialog(t("Replace your settings for windows with the file’s?", "تنظیمات این فایل جای تنظیمات پنجره‌های شما را بگیرد؟"), isPresented: Binding(get: { incoming != nil }, set: { if !$0 { incoming = nil } }), presenting: incoming) { new in
            Button(t("Replace", "جایگزین کن"), role: .destructive) { said = nil; controller.replace(&settings, with: new.withSwitches(of: settings)) }
            Button(t("Cancel", "انصراف"), role: .cancel) {}
        } message: { Text(WindowsFile.question(settings, $0)) }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Makista Windows.json"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try WindowsFile.write(settings).write(to: url, options: .atomic); said = (t("Exported.", "خروجی گرفته شد."), false) } catch { said = (error.localizedDescription, true) }
    }
    private func bringIn() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.prompt = t("Import", "وارد کردن")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url), let new = WindowsFile.read(data, over: settings) else { said = (t("This file doesn’t hold Makista’s window settings.", "این فایل تنظیمات پنجره‌های مکیستا نیست."), true); return }
        said = nil
        incoming = new
    }
}

/// The settings as a file the user can keep or take to another Mac.
enum WindowsFile {
    private struct Holder: Codable { var makistaWindows: WindowsSettings }
    static func write(_ s: WindowsSettings) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(Holder(makistaWindows: s))
    }
    /// Reading forgives a lot, so a file has to hold at least one setting by its name. Otherwise it would count as the usual settings.
    static func read(_ data: Data, over now: WindowsSettings) -> WindowsSettings? {
        func names(_ data: Data?) -> Set<String> {
            let file = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            return Set((file?["makistaWindows"] as? [String: Any] ?? [:]).keys)
        }
        guard !names(data).isDisjoint(with: names(try? write(WindowsSettings()))), let new = try? JSONDecoder().decode(Holder.self, from: data).makistaWindows else { return nil }
        return new.withSwitches(of: now)
    }
    /// What the user has and what would come instead.
    @MainActor static func question(_ now: WindowsSettings, _ new: WindowsSettings) -> String {
        func count(_ s: WindowsSettings) -> String {
            let (zones, layouts, exceptions, shortcuts) = (number(s.zones.count), number(s.layouts.count), number(s.exceptions.count), number(s.allShortcuts.count))
            return t("zones \(zones), layouts \(layouts), exceptions \(exceptions), shortcuts \(shortcuts)", "\(zones) ناحیه، \(layouts) چیدمان، \(exceptions) استثنا و \(shortcuts) میان‌بر")
        }
        return t("Yours: \(count(now)). In the file: \(count(new)). Afterwards you can still put yours back.", "الان: \(count(now)). در فایل: \(count(new)). بعد از آن هم می‌توانید تنظیمات خودتان را برگردانید.")
    }
}
