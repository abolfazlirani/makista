import MakistaKit
import PadKit
import SwiftUI
import UniformTypeIdentifiers

struct TrackpadPage: View {
    @Binding var settings: TrackpadSettings
    @State private var tab = Tab.pad
    @State private var layoutID: UUID?

    enum Tab: CaseIterable { case pad, shapes, feel }

    private var index: Int { settings.layouts.firstIndex { $0.id == layoutID } ?? 0 }

    var body: some View {
        VStack(spacing: 0) {
            if !Permission.shared.granted {
                PermissionRow().padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.orange.opacity(0.1), in: .rect(cornerRadius: 12)).padding([.horizontal, .top], 20)
            }
            HStack {
                Toggle(t("On", "روشن"), isOn: $settings.enabled).toggleStyle(.switch)
                Spacer()
                Picker("", selection: $tab) {
                    Text(t("Pad", "پد")).tag(Tab.pad)
                    Text(t("Shapes", "شکل‌ها")).tag(Tab.shapes)
                    Text(t("Key and Feel", "کلید و حس")).tag(Tab.feel)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                if tab != .feel { LayoutMenu(settings: $settings, layoutID: $layoutID) }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            if settings.layouts.indices.contains(index) {
                switch tab {
                case .pad: PadEditor(layout: $settings.layouts[index]).id(settings.layouts[index].id)
                case .shapes: ShapesEditor(layout: $settings.layouts[index], strictness: settings.strictness).id(settings.layouts[index].id)
                case .feel: FeelEditor(settings: $settings)
                }
            }
        }
    }
}

extension PadLayout {
    @MainActor var displayName: String { apps.isEmpty && name.isEmpty ? t("Everything", "همه‌جا") : name }
}

/// Shows what an imported layout would replace, and everything in it that reaches beyond the pad, in full.
struct ImportSheet: View {
    let layout: PadLayout
    let replaces: Bool
    let use: (PadLayout) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let actions = layout.reachingActions
        VStack(alignment: .leading, spacing: 12) {
            Text(t("Use this layout for \(layout.displayName)?", "این چیدمان برای \(layout.displayName) استفاده شود؟")).font(.headline)
            if replaces {
                Text(t("Your present buttons, sliders and shapes there will be replaced.", "دکمه‌ها، اسلایدرها و شکل‌های فعلی شما در آن جایگزین می‌شوند."))
            }
            if !actions.isEmpty {
                Text(t("It opens, runs or types these for you:", "این‌ها را به‌جای شما باز، اجرا یا تایپ می‌کند:"))
                List(Array(actions.enumerated()), id: \.offset) { _, action in
                    VStack(alignment: .leading, spacing: 2) {
                        Label(action.kind.title, systemImage: action.kind.symbol).font(.caption).foregroundStyle(.secondary)
                        Text(verbatim: action.value).font(.body.monospaced()).textSelection(.enabled)
                            .environment(\.layoutDirection, .leftToRight)
                    }
                }
                .frame(height: 220)
            }
            HStack {
                Button(t("Cancel", "انصراف"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if !actions.isEmpty { Button(t("Use Without These", "استفاده بدون این‌ها")) { use(layout.withoutReachingActions); dismiss() } }
                Button(replaces ? t("Replace", "جایگزینی") : t("Add", "افزودن")) { use(layout); dismiss() }
            }
        }
        .padding(20).frame(width: 460)
    }
}

struct LayoutMenu: View {
    @Binding var settings: TrackpadSettings
    @Binding var layoutID: UUID?
    @State private var choosingApp = false
    @State private var importing = false
    @State private var exporting = false
    @State private var showingTemplates = false
    @State private var confirmingDelete = false
    @State private var pendingImport: PadLayout?
    @State private var problem: String?

    private var current: PadLayout { settings.layouts.first { $0.id == layoutID } ?? settings.layouts[0] }

    var body: some View {
        HStack(spacing: 8) {
            Picker(t("Layout", "چیدمان"), selection: Binding(get: { current.id }, set: { layoutID = $0 })) {
                ForEach(settings.layouts) { Text($0.displayName).tag($0.id) }
            }
            .fixedSize()
            Menu {
                Button(t("Layout for an App…", "چیدمان برای یک برنامه…")) { choosingApp = true }
                Button(t("Templates…", "قالب‌ها…")) { showingTemplates = true }
                Divider()
                Button(t("Import…", "وارد کردن…")) { importing = true }
                Button(t("Export This Layout…", "خروجی از این چیدمان…")) { exporting = true }
                if !current.apps.isEmpty {
                    Divider()
                    Button(t("Delete This Layout…", "حذف این چیدمان…"), role: .destructive) { confirmingDelete = true }
                }
            } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.borderlessButton).fixedSize()
            .accessibilityLabel(t("Layout options", "گزینه‌های چیدمان"))
        }
        .fileImporter(isPresented: $choosingApp, allowedContentTypes: [.application]) { result in
            guard case .success(let url) = result else { return }
            guard let id = Bundle(url: url)?.bundleIdentifier else {
                problem = t("This app has no identifier, so it can’t have its own layout.", "این برنامه شناسه ندارد و نمی‌تواند چیدمان خودش را داشته باشد."); return
            }
            if let old = settings.layouts.first(where: { $0.serves(id) }) { layoutID = old.id; return }
            var layout = PadTemplate.forApp(id)?.make() ?? copy(of: settings.layouts[0])
            layout.name = FileManager.default.displayName(atPath: url.path(percentEncoded: false)).replacing(".app", with: "")
            // A template knows the app's other identifiers too, such as those of its next versions.
            if layout.apps.isEmpty || !layout.serves(id) { layout.apps = [id] }
            add(layout)
        }
        .background {
            Color.clear.fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                guard case .success(let url) = result else { return }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url), let layout = try? JSONDecoder().decode(PadLayout.self, from: data) else {
                    problem = t("This file isn’t a Makista layout.", "این فایل چیدمان مکیستا نیست."); return
                }
                let fresh = copy(of: layout)
                if twin(of: fresh) == nil, fresh.reachingActions.isEmpty { add(fresh) } else { pendingImport = fresh }
            }
        }
        .fileExporter(isPresented: $exporting, document: LayoutFile(layout: current), contentType: .json,
                      defaultFilename: current.displayName) { if case .failure(let e) = $0 { problem = e.localizedDescription } }
        .sheet(isPresented: $showingTemplates) {
            TemplatePicker { template in
                var made = template.make()
                if let i = settings.layouts.firstIndex(where: { made.apps.isEmpty ? $0.id == current.id : !Set($0.apps).isDisjoint(with: made.apps) }) {
                    made.id = settings.layouts[i].id
                    made.name = settings.layouts[i].name; made.apps = settings.layouts[i].apps + made.apps.filter { !settings.layouts[i].apps.contains($0) }
                    if made.shapes.isEmpty { made.shapes = settings.layouts[i].shapes }
                    settings.layouts[i] = made; layoutID = made.id
                } else { add(made) }
            }
        }
        .sheet(item: $pendingImport) { fresh in
            ImportSheet(layout: fresh, replaces: twin(of: fresh) != nil, use: use)
        }
        .confirmationDialog(t("Delete the layout for \(current.displayName)?", "چیدمان \(current.displayName) حذف شود؟"), isPresented: $confirmingDelete) {
            Button(t("Delete", "حذف"), role: .destructive) {
                let id = current.id
                layoutID = nil
                settings.layouts.removeAll { $0.id == id }
            }
        }
        .alert(problem ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {}
    }

    private func use(_ layout: PadLayout) {
        guard let i = twin(of: layout) else { add(layout); return }
        var new = layout
        new.id = settings.layouts[i].id
        settings.layouts[i] = new; layoutID = new.id
    }

    private func twin(of layout: PadLayout) -> Int? {
        settings.layouts.firstIndex { $0.apps.isEmpty ? layout.apps.isEmpty : !Set($0.apps).isDisjoint(with: layout.apps) }
    }

    private func add(_ layout: PadLayout) { settings.layouts.append(layout); layoutID = layout.id }

    /// A copy with its own identities, so two layouts never share a button or a shape.
    private func copy(of layout: PadLayout) -> PadLayout {
        var new = layout
        new.id = UUID()
        new.buttons = layout.buttons.map { var b = $0; b.id = UUID(); return b }
        new.shapes = layout.shapes.map { var s = $0; s.id = UUID(); return s }
        return new
    }
}

struct LayoutFile: FileDocument {
    static let readableContentTypes = [UTType.json]
    var layout: PadLayout
    init(layout: PadLayout) { self.layout = layout }
    init(configuration: ReadConfiguration) throws {
        layout = try JSONDecoder().decode(PadLayout.self, from: configuration.file.regularFileContents ?? Data())
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try JSONEncoder().encode(layout))
    }
}

struct TemplatePicker: View {
    let choose: (PadTemplate) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(t("Templates", "قالب‌ها")).font(.title2.bold())
                Spacer()
                TextField(t("Search", "جست‌وجو"), text: $search).textFieldStyle(.roundedBorder).frame(width: 180)
                Button(t("Done", "بستن")) { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding()
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    section(t("Everyday", "کارهای روزمره"), PadTemplate.all.filter(\.apps.isEmpty))
                    section(t("For an App", "برای یک برنامه"), PadTemplate.all.filter { !$0.apps.isEmpty })
                }.padding()
            }
            Divider()
            Text(t("A template replaces the buttons and sliders of its layout. Your shapes stay.",
                   "قالب جای دکمه‌ها و اسلایدرهای همان چیدمان می‌نشیند. شکل‌های شما می‌مانند."))
                .font(.callout).foregroundStyle(.secondary).padding(10)
        }
        .frame(width: 640, height: 520)
    }

    @ViewBuilder private func section(_ title: String, _ items: [PadTemplate]) -> some View {
        let shown = items.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }
        if !shown.isEmpty {
            Text(title).font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
                ForEach(shown) { template in
                    Button { choose(template); dismiss() } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            PadDiagram(layout: template.make()).allowsHitTesting(false)
                            Text(template.title).font(.callout.weight(.medium))
                        }
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}

struct PadEditor: View {
    @Binding var layout: PadLayout
    @State private var zone: PadZone = .right

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 12) {
                PadDiagram(layout: layout, selected: zone, onSelect: { zone = $0 })
                Text(t("Click a part to change it.", "روی هر بخش بزنید تا تغییرش دهید.")).font(.callout).foregroundStyle(.secondary)
            }
            .padding(20).frame(maxWidth: .infinity)
            Form { inspector }.formStyle(.grouped).frame(width: 330)
        }
    }

    @ViewBuilder private var inspector: some View {
        switch zone {
        case .left: slider(t("Left Edge", "لبهٔ چپ"), $layout.left, size: $layout.leftSize, 0.06...0.25)
        case .right: slider(t("Right Edge", "لبهٔ راست"), $layout.right, size: $layout.rightSize, 0.06...0.25)
        case .bottom: slider(t("Bottom Edge", "لبهٔ پایین"), $layout.bottom, size: $layout.bottomSize, 0.08...0.3)
        case .button(let i): buttons(min(i, max(layout.buttons.count - 1, 0)))
        case .draw:
            Section(t("Draw Pad", "ناحیهٔ رسم")) {
                Toggle(t("Draw shapes in the middle", "رسم شکل در وسط"), isOn: $layout.drawEnabled)
                Text(t("Record shapes in the Shapes tab.", "شکل‌ها را در زبانهٔ «شکل‌ها» ضبط کنید.")).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func slider(_ title: String, _ s: Binding<PadSlider>, size: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        Section(title) {
            Picker(t("Controls", "کنترل"), selection: s.kind) {
                ForEach(SliderKind.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            if s.wrappedValue.kind != .off {
                if s.wrappedValue.kind.isContinuous {
                    LabeledSlider(title: t("Speed", "سرعت"), value: s.speed, range: 0.25...3)
                } else {
                    Stepper(value: s.steps, in: 3...30) {
                        LabeledContent(t("Steps in one slide", "گام در هر کشیدن")) { Text(number(s.wrappedValue.steps)) }
                    }
                }
                Toggle(t("Reverse direction", "جهت برعکس"), isOn: s.inverted)
                LabeledSlider(title: t("Width", "پهنا"), value: size, range: range)
            }
        }
        if s.wrappedValue.kind == .custom {
            Section { ActionEditor(title: zone == .bottom ? t("Slide right", "کشیدن به راست") : t("Slide up", "کشیدن به بالا"), action: s.increase) }
            Section { ActionEditor(title: zone == .bottom ? t("Slide left", "کشیدن به چپ") : t("Slide down", "کشیدن به پایین"), action: s.decrease) }
        }
    }

    @ViewBuilder private func buttons(_ i: Int) -> some View {
        Section(t("Buttons", "دکمه‌ها")) {
            Toggle(t("Show buttons along the top", "دکمه‌ها در لبهٔ بالا"), isOn: $layout.buttonsEnabled)
            if layout.buttonsEnabled {
                Stepper {
                    LabeledContent(t("How many", "تعداد")) { Text(number(layout.buttons.count)) }
                } onIncrement: {
                    if layout.buttons.count < PadLayout.maxButtons {
                        layout.buttons.append(PadButton(PadAction(.none))); zone = .button(layout.buttons.count - 1)
                    }
                } onDecrement: {
                    if layout.buttons.count > 1 { layout.buttons.removeLast(); zone = .button(min(i, layout.buttons.count - 1)) }
                }
                LabeledSlider(title: t("Height", "بلندی"), value: $layout.topSize, range: 0.12...0.4)
            }
        }
        if layout.buttonsEnabled, layout.buttons.indices.contains(i) {
            Section(t("Button \(number(i + 1))", "دکمهٔ \(number(i + 1))")) {
                let button = button(layout.buttons[i].id)
                Group {
                    ActionEditor(title: t("Does", "کار"), action: Binding(get: { button.wrappedValue.action }, set: { new in
                        // A new job drops the look that came with the old one.
                        if new.kind != button.wrappedValue.action.kind {
                            button.wrappedValue.symbol = ""
                            if PadTemplate.persianTitle(button.wrappedValue.title) != nil { button.wrappedValue.title = "" }
                        }
                        button.wrappedValue.action = new
                    }))
                    TextField(t("Name", "نام"), text: Binding(
                        get: { button.wrappedValue.title.isEmpty ? "" : button.wrappedValue.label },
                        set: { if $0 != button.wrappedValue.label { button.wrappedValue.title = $0 } }
                    ), prompt: Text(button.wrappedValue.action.label))
                    LabeledSlider(title: t("Width", "پهنا"), value: button.width, range: 0.5...3)
                }
                .id(layout.buttons[i].id) // a new button gets new controls, never the last one's half-finished edit
                HStack {
                    Button(t("Move Left", "به چپ")) { move(i, -1) }.disabled(i == 0)
                    Button(t("Move Right", "به راست")) { move(i, 1) }.disabled(i == layout.buttons.count - 1)
                    Spacer()
                    Button(t("Remove", "حذف"), role: .destructive) {
                        layout.buttons.remove(at: i); zone = .button(min(i, layout.buttons.count - 1))
                    }.disabled(layout.buttons.count < 2)
                }
            }
        }
    }

    /// Finds the button by identity, so a control that outlives it writes nowhere.
    private func button(_ id: UUID) -> Binding<PadButton> {
        Binding(get: { layout.buttons.first { $0.id == id } ?? PadButton(PadAction(.none)) },
                set: { new in if let i = layout.buttons.firstIndex(where: { $0.id == id }) { layout.buttons[i] = new } })
    }

    private func move(_ i: Int, _ by: Int) { layout.buttons.swapAt(i, i + by); zone = .button(i + by) }
}

struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var body: some View {
        LabeledContent(title) {
            HStack {
                Slider(value: $value, in: range).labelsHidden().accessibilityLabel(title)
                Text(percent(value)).monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
            }
        }
    }
}

struct ShapesEditor: View {
    @Binding var layout: PadLayout
    let strictness: Double
    @State private var recording: PadShape?

    var body: some View {
        Form {
            Section {
                ForEach($layout.shapes) { $shape in
                    DisclosureGroup {
                        TextField(t("Name", "نام"), text: $shape.name)
                        ActionEditor(title: t("Does", "کار"), action: $shape.action)
                        HStack {
                            Button(shape.isReady ? t("Draw It Again…", "رسم دوباره…") : t("Finish Recording…", "ادامهٔ ضبط…")) { recording = shape }
                            Spacer()
                            Button(t("Delete", "حذف"), role: .destructive) { layout.shapes.removeAll { $0.id == shape.id } }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            StrokeShape(points: shape.samples.first ?? [])
                                .stroke(.tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                                .frame(width: 58, height: 40).environment(\.layoutDirection, .leftToRight)
                            Text(shape.name)
                            Spacer()
                            Text(shape.isReady ? shape.action.label : t("Not finished", "ناتمام"))
                                .foregroundStyle(shape.isReady ? Color.secondary : Color.orange)
                        }
                    }
                }
                if layout.shapes.isEmpty {
                    Text(t("No shapes yet. Draw one three times, then pick what it does.",
                           "هنوز شکلی نیست. یک شکل را سه بار بکشید و بعد کارش را انتخاب کنید.")).foregroundStyle(.secondary)
                }
            } footer: {
                Button(t("New Shape…", "شکل تازه…"), systemImage: "plus") {
                    recording = PadShape(name: t("Shape \(number(layout.shapes.count + 1))", "شکل \(number(layout.shapes.count + 1))"))
                }
            }
        }
        .formStyle(.grouped)
        .sheet(item: $recording) { shape in
            ShapeRecorder(shape: shape, others: layout.shapes, strictness: strictness) { done in
                if let i = layout.shapes.firstIndex(where: { $0.id == done.id }) { layout.shapes[i] = done } else { layout.shapes.append(done) }
            }
        }
    }
}

struct ShapeRecorder: View {
    @State var shape: PadShape
    let others: [PadShape]
    let strictness: Double
    let finish: (PadShape) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var samples: [[PadPoint]] = []
    @State private var live: [PadPoint] = []
    @State private var message: String?
    private let controller = TrackpadController.shared

    var body: some View {
        VStack(spacing: 14) {
            Text(t("Draw the shape three times", "شکل را سه بار بکشید")).font(.title2.bold())
            Text(controller.isRunning
                 ? t("Hold your key and draw on the trackpad with one finger, or drag inside the box.",
                     "کلید خود را نگه دارید و با یک انگشت روی ترک‌پد بکشید، یا داخل کادر بکشید.")
                 : t("Drag inside the box to draw. Drawing on the trackpad works once the pad is on and allowed.",
                     "داخل کادر بکشید. رسم روی خود ترک‌پد بعد از روشن شدن پد و دادن مجوز کار می‌کند."))
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 16).fill(.quaternary.opacity(0.5))
                    ForEach(samples.indices, id: \.self) { StrokeShape(points: samples[$0]).stroke(.secondary.opacity(0.35), lineWidth: 3) }
                    StrokeShape(points: live).stroke(.tint, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                }
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 2)
                    .onChanged { live.append(PadPoint($0.location.x / geo.size.width, 1 - $0.location.y / geo.size.height)) }
                    .onEnded { _ in take(live); live = [] })
            }
            .aspectRatio(PadDiagram.aspect, contentMode: .fit).environment(\.layoutDirection, .leftToRight)
            HStack(spacing: 8) {
                ForEach(0..<PadShape.samplesNeeded, id: \.self) {
                    Image(systemName: $0 < samples.count ? "checkmark.circle.fill" : "circle").foregroundStyle($0 < samples.count ? Color.green : .secondary)
                }
            }
            .font(.title3).accessibilityLabel(t("\(number(samples.count)) of 3 recorded", "\(number(samples.count)) از ۳ ضبط شد"))
            Text(message ?? " ").foregroundStyle(.orange).multilineTextAlignment(.center)
            if samples.count >= PadShape.samplesNeeded {
                Form {
                    TextField(t("Name", "نام"), text: $shape.name)
                    ActionEditor(title: t("Does", "کار"), action: $shape.action)
                }.formStyle(.grouped).scrollDisabled(true).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button(t("Start Over", "از اول")) { samples = []; message = nil }.disabled(samples.isEmpty)
                Spacer()
                Button(t("Cancel", "لغو")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(t("Save", "ذخیره")) { shape.samples = samples; finish(shape); dismiss() }
                    .keyboardShortcut(.defaultAction).disabled(samples.count < PadShape.samplesNeeded)
            }
        }
        .padding(24).frame(width: 480)
        .onAppear { controller.recorder = { stroke, ended in if ended { live = []; take(stroke) } else { live = stroke } } }
        .onDisappear { controller.recorder = nil }
    }

    private func take(_ stroke: [PadPoint]) {
        guard samples.count < PadShape.samplesNeeded else { return }
        let recognizer = ShapeRecognizer(strictness: strictness)
        guard ShapeRecognizer.isUsable(stroke) else {
            message = t("That was too small. Draw it bigger.", "خیلی کوچک بود. بزرگ‌تر بکشید."); return
        }
        if let twin = recognizer.conflict(for: stroke, in: others, excluding: shape.id) {
            message = t("Too close to “\(twin.name)”. Try another shape.", "خیلی شبیه «\(twin.name)» است. شکل دیگری بکشید."); return
        }
        guard recognizer.agrees(stroke, with: samples) else {
            message = t("That one looks different. Draw the same shape again.", "این یکی فرق داشت. همان شکل را دوباره بکشید."); return
        }
        message = nil
        samples.append(stroke)
    }
}

struct FeelEditor: View {
    @Binding var settings: TrackpadSettings

    var body: some View {
        Form {
            Section {
                LabeledContent(t("Hold", "نگه داشتن")) {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(78)), count: 4), spacing: 6) {
                        ForEach(HoldKey.allCases) { key in
                            Toggle(key.title, isOn: Binding(
                                get: { settings.holdKeys.contains(key) },
                                set: { if $0 { settings.holdKeys.insert(key) } else if settings.holdKeys.count > 1 { settings.holdKeys.remove(key) } }
                            )).toggleStyle(.button).frame(maxWidth: .infinity)
                        }
                    }.environment(\.layoutDirection, .leftToRight).fixedSize()
                }
                if settings.holdKeys.count > 1 {
                    Picker(t("To start the pad", "برای شروع پد"), selection: $settings.anyHoldKey) {
                        Text(t("Hold all of them together", "همه را با هم نگه دارید")).tag(false)
                        Text(t("Any one of them is enough", "هرکدام کافی است")).tag(true)
                    }
                }
                LabeledContent(t("Wait before the pad starts", "مکث پیش از شروع پد")) {
                    HStack {
                        Slider(value: $settings.holdDelay, in: 0...0.6, step: 0.05).labelsHidden()
                            .accessibilityLabel(t("Wait before the pad starts", "مکث پیش از شروع پد"))
                            .accessibilityValue(t("\(number(Int(settings.holdDelay * 1000))) milliseconds", "\(number(Int(settings.holdDelay * 1000))) میلی‌ثانیه"))
                        Text(t("\(number(Int(settings.holdDelay * 1000))) ms", "\(number(Int(settings.holdDelay * 1000))) میلی‌ثانیه"))
                            .foregroundStyle(.secondary).frame(width: 100, alignment: .trailing)
                    }
                }
            } header: { Text(t("Key", "کلید")) }
            Section(t("On Screen", "روی صفحه")) {
                Picker(t("Show", "نمایش"), selection: $settings.display) {
                    Text(t("Small indicator", "نشانگر کوچک")).tag(PadDisplay.indicator)
                    Text(t("Whole pad", "کل پد")).tag(PadDisplay.fullPad)
                    Text(t("Nothing", "هیچ")).tag(PadDisplay.nothing)
                }
                if settings.display != .nothing {
                    Picker(t("Place", "جا"), selection: $settings.displayPlace) {
                        Text(t("Bottom of the screen", "پایین صفحه")).tag(PadDisplayPlace.bottom)
                        Text(t("Top of the screen", "بالای صفحه")).tag(PadDisplayPlace.top)
                        Text(t("Beside the pointer", "کنار نشانگر")).tag(PadDisplayPlace.pointer)
                    }
                    LabeledSlider(title: t("Size", "اندازه"), value: $settings.displayScale, range: 0.7...1.6)
                }
            }
            Section(t("Feel", "حس")) {
                Picker(t("Tick in the trackpad", "تیک لرزشی ترک‌پد"), selection: $settings.haptics) {
                    Text(t("Off", "خاموش")).tag(Haptics.off)
                    Text(t("Light", "ملایم")).tag(Haptics.light)
                    Text(t("Strong", "قوی")).tag(Haptics.strong)
                }
                LabeledSlider(title: t("How exact shapes must be", "دقت لازم برای شکل‌ها"), value: $settings.strictness, range: 0...1)
            }
        }
        .formStyle(.grouped)
    }
}
