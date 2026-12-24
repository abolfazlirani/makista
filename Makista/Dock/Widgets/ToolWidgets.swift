import MakistaKit
#if !APPSTORE
import PadKit
#endif
import SwiftUI

/// The face of a widget that opens a tool and has little to show by itself.
struct ToolFace: View {
    let widget: PlacedWidget, height: CGFloat, name: String, symbol: String
    var detail = ""
    /// A short word under the symbol of a small face.
    var word = ""
    var tint: Color?
    var body: some View {
        if widget.size == .wide { WideFace(height: height, name: name, title: name, detail: detail) { FaceSymbol(height: height, name: symbol, tint: tint) } }
        else { SmallFace(height: height, name: name, value: detail) { if word.isEmpty { FaceSymbol(height: height, name: symbol, tint: tint) } else { FaceLabel(height: height, symbol: symbol, text: word, tint: tint) } } }
    }
}

// MARK: - Note

enum NoteWidget: DockWidget {
    static let id = "note"
    static var title: String { t("Note", "یادداشت") }
    static let symbol = "note.text"
    static let group = DockWidgetGroup.tools
    static var options: [WidgetOption] {
        [.choice("which", t("Note", "یادداشت"), [("", t("The latest", "تازه‌ترین"))] + SharedStore.shared.notes.map { ($0.id.uuidString, name($0)) }), .number("size", t("Text size", "اندازهٔ متن"), 10...28, 14),
         .toggle("private", t("Hide the text on the face", "پنهان کردن متن روی ابزارک"), false)]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { NoteFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { NoteCard(widget: widget) }
    static func shown(_ widget: PlacedWidget) -> Note? { SharedStore.shared.notes.first { $0.id.uuidString == widget.value("which", "") } ?? SharedStore.shared.notes.max { $0.modified < $1.modified } }
    static func name(_ note: Note) -> String { lines(note).first.map { String($0.prefix(40)) } ?? t("Empty note", "یادداشت خالی") }
    static func lines(_ note: Note) -> [String] { note.text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
}

private struct NoteFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let lines = widget.flag("private", false) ? [] : NoteWidget.shown(widget).map(NoteWidget.lines) ?? []
        if widget.size == .wide {
            WideFace(height: height, name: NoteWidget.title, title: lines.first ?? NoteWidget.title, detail: lines.count > 1 ? lines[1] : lines.isEmpty ? t("Click to write", "برای نوشتن کلیک کنید") : "") { FaceSymbol(height: height, name: NoteWidget.symbol, tint: .orange) }
        } else {
            SmallFace(height: height, name: NoteWidget.title, value: lines.first ?? "") {
                if lines.isEmpty { FaceSymbol(height: height, name: NoteWidget.symbol, tint: .orange) }
                else {
                    Text(lines.joined(separator: "\n")).font(.system(size: height * 0.17)).lineLimit(4).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(height * 0.13)
                }
            }
        }
    }
}

private struct NoteCard: View {
    let widget: PlacedWidget
    @Bindable private var store = SharedStore.shared
    @State private var chosen: UUID?
    @State private var asksToDelete = false

    var body: some View {
        let note = store.notes.first { $0.id == chosen } ?? NoteWidget.shown(widget)
        WidgetCard(title: NoteWidget.title, symbol: NoteWidget.symbol, width: 320) {
            if let note {
                TextEditor(text: Binding(get: { store.notes.first { $0.id == note.id }?.text ?? "" }, set: { text in
                    guard let i = store.notes.firstIndex(where: { $0.id == note.id }), store.notes[i].text != text else { return }
                    store.notes[i].text = text; store.notes[i].modified = .now
                }))
                .font(.system(size: widget.number("size", 14))).scrollContentBackground(.hidden).padding(6).frame(height: 200)
                .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous)).id(note.id).accessibilityLabel(NoteWidget.title)
                HStack {
                    Text(t("Saved \(WidgetDates.ago(note.modified))", "ذخیره شد، \(WidgetDates.ago(note.modified))")).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    CopyButton(text: note.text).buttonStyle(.borderless)
                    IconButton(symbol: "trash", label: t("Delete Note", "حذف یادداشت")) { if note.text.isEmpty { delete(note) } else { asksToDelete = true } }
                }
                .confirmationDialog(t("Delete this note?", "این یادداشت حذف شود؟"), isPresented: $asksToDelete) { Button(t("Delete", "حذف"), role: .destructive) { delete(note) } } message: { Text(t("For a short while you can still bring it back.", "تا مدت کوتاهی می‌توانید آن را برگردانید.")) }
            } else {
                CardEmpty(symbol: NoteWidget.symbol, title: t("No notes yet", "هنوز یادداشتی نیست"), advice: t("Notes are saved as you type and shared with the rest of Makista.", "یادداشت‌ها هنگام نوشتن ذخیره می‌شوند و در همه‌جای مکیستا یکی‌اند.")) { Button(t("New Note", "یادداشت تازه"), action: add).buttonStyle(.borderedProminent) }
            }
        } accessory: {
            if !store.notes.isEmpty {
                Menu {
                    ForEach(store.notes.sorted { $0.modified > $1.modified }) { item in Button(NoteWidget.name(item)) { chosen = item.id } }
                } label: { Image(systemName: "list.bullet") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(t("All Notes", "همهٔ یادداشت‌ها"))
                IconButton(symbol: "square.and.pencil", label: t("New Note", "یادداشت تازه"), action: add)
            }
            if !store.deletedNotes.isEmpty { IconButton(symbol: "arrow.uturn.backward", label: t("Undo Delete", "برگرداندن یادداشت")) { chosen = store.restoreNote() ?? chosen } }
        }
    }
    private func add() { let new = Note(); store.notes.append(new); chosen = new.id }
    private func delete(_ note: Note) { store.deleteNote(note.id); chosen = nil }
}

// MARK: - Color Picker

enum ColorPickerWidget: DockWidget {
    static let id = "colorPicker"
    static var title: String { t("Color Picker", "رنگ‌بردار") }
    static let symbol = "eyedropper"
    static let group = DockWidgetGroup.tools
    static var options: [WidgetOption] {
        [.choice("format", t("Copy as", "کپی به شکل"), [("hex", "HEX"), ("rgb", "RGB"), ("hsl", "HSL"), ("swift", "SwiftUI")]), .toggle("copies", t("Copy the color once picked", "کپی رنگ پس از انتخاب"), true),
         .choice("click", t("Click", "کلیک"), [("pick", t("Pick a color", "برداشتن رنگ")), ("card", t("Open the card", "باز کردن کارت"))])]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { ColorPickerFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { ColorPickerCard(widget: widget) }
    static func click(_ widget: PlacedWidget) -> Bool {
        guard widget.value("click", "pick") == "pick" else { return false }
        pick(widget)
        return true
    }
    private static var sampler: NSColorSampler?
    static func pick(_ widget: PlacedWidget) {
        let sampler = NSColorSampler()
        self.sampler = sampler
        sampler.show { color in
            MainActor.assumeIsolated {
                self.sampler = nil
                guard let c = color?.usingColorSpace(.sRGB) else { return }
                let picked = SharedColor(red: c.redComponent, green: c.greenComponent, blue: c.blueComponent)
                SharedStore.shared.addColor(picked)
                if widget.flag("copies", true) { WidgetClipboard.copy(text(picked, widget.value("format", "hex"))) }
            }
        }
    }
    static func text(_ color: SharedColor, _ format: String) -> String {
        switch format {
        case "rgb": color.rgb
        case "hsl": color.hsl
        case "swift": String(format: "Color(red: %.3f, green: %.3f, blue: %.3f)", locale: Locale(identifier: "en_US_POSIX"), color.red, color.green, color.blue)
        default: color.hex
        }
    }
}

private struct ColorPickerFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let last = SharedStore.shared.colors.first
        if widget.size == .wide {
            WideFace(height: height, name: ColorPickerWidget.title, title: last.map { pick("", "\u{200E}") + $0.hex } ?? ColorPickerWidget.title, detail: last == nil ? t("Click to pick", "برای برداشتن کلیک کنید") : t("Last picked", "آخرین رنگ")) {
                if let last { RoundedRectangle(cornerRadius: height * 0.16, style: .continuous).fill(last.color).overlay(RoundedRectangle(cornerRadius: height * 0.16, style: .continuous).strokeBorder(.primary.opacity(0.15))).frame(width: height * 0.6, height: height * 0.6) }
                else { FaceSymbol(height: height, name: "eyedropper") }
            }
        } else {
            SmallFace(height: height, name: ColorPickerWidget.title, value: last?.hex ?? "") {
                FaceSymbol(height: height, name: "eyedropper").overlay(alignment: .bottomTrailing) {
                    if let last { Circle().fill(last.color).overlay(Circle().strokeBorder(.primary.opacity(0.25))).frame(width: height * 0.26, height: height * 0.26).offset(x: height * 0.08, y: height * 0.06) }
                }
            }
        }
    }
}

private struct ColorPickerCard: View {
    let widget: PlacedWidget
    @State private var chosen: SharedColor?
    var body: some View {
        let colors = SharedStore.shared.colors, shown = chosen.flatMap { colors.contains($0) ? $0 : nil } ?? colors.first
        WidgetCard(title: ColorPickerWidget.title, symbol: ColorPickerWidget.symbol) {
            Button { chosen = nil; ColorPickerWidget.pick(widget) } label: { Label(t("Pick from the Screen", "برداشتن از صفحه"), systemImage: "eyedropper").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent).controlSize(.large)
            if let shown {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(shown.color).overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.primary.opacity(0.15))).frame(width: 62)
                    VStack(spacing: 2) {
                        ForEach(["hex", "rgb", "hsl", "swift"], id: \.self) { format in
                            let text = ColorPickerWidget.text(shown, format)
                            HStack { Text(verbatim: text).font(.caption.monospaced()).lineLimit(1).minimumScaleFactor(0.6); Spacer(minLength: 2); CopyButton(text: text).buttonStyle(.borderless) }.leftToRight()
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8), spacing: 6) {
                    ForEach(colors, id: \.hex) { color in
                        Button { chosen = color } label: { RoundedRectangle(cornerRadius: 6).fill(color.color).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(color == shown ? 0.8 : 0.15), lineWidth: color == shown ? 2 : 1)).frame(height: 26) }.buttonStyle(.plain).accessibilityLabel(color.hex)
                    }
                }
                Button(t("Clear Colors", "پاک کردن رنگ‌ها")) { SharedStore.shared.colors = [] }.controlSize(.small)
            } else { Text(t("Colors you pick are kept here.", "رنگ‌هایی که برمی‌دارید این‌جا می‌مانند.")).font(.callout).foregroundStyle(.secondary) }
        }
    }
}

// MARK: - Shortcuts

#if !APPSTORE
/// The names of the user's Shortcuts, asked of macOS's own tool when something shows them.
@MainActor @Observable final class ShortcutNames {
    static let shared = ShortcutNames()
    private(set) var names: [String]?
    private var asked = Date.distantPast
    func load() {
        guard Date.now.timeIntervalSince(asked) > 10 else { return }
        asked = .now
        Task { let new = await ActionRunner.shortcutNames(); if new != names { names = new } }
    }
}
#endif

enum ShortcutsWidget: DockWidget {
    static let id = "shortcuts"
    static let title = "Shortcuts"
    static let symbol = "square.2.layers.3d"
    static let group = DockWidgetGroup.tools
    #if APPSTORE
    static var options: [WidgetOption] { [.text("shortcut", t("A click runs (name)", "کلیک اجرا می‌کند (نام)"))] }
    #else
    static var options: [WidgetOption] {
        let library = ShortcutNames.shared
        Task { library.load() }
        return [library.names.map { names in .choice("shortcut", t("A click runs", "کلیک اجرا می‌کند"), [("", t("Nothing, it opens the card", "هیچ، کارت باز می‌شود"))] + names.map { ($0, $0) }) } ?? .text("shortcut", t("A click runs (name)", "کلیک اجرا می‌کند (نام)"))]
    }
    #endif
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { ShortcutsFace(widget: widget, height: height) }
    #if APPSTORE
    static func card(_ widget: PlacedWidget) -> some View { ShortcutsCard(widget: widget) }
    static func click(_ widget: PlacedWidget) -> Bool { run(widget.value("shortcut", "")) }
    /// The Shortcuts app itself runs it, asked through the address Apple gives for that.
    static func address(_ name: String) -> URL? {
        var parts = URLComponents(string: "shortcuts://run-shortcut")
        parts?.queryItems = [URLQueryItem(name: "name", value: name)]
        return name.isEmpty ? nil : parts?.url
    }
    /// Whatever the user is working in stays in front.
    static var quietly: NSWorkspace.OpenConfiguration { let how = NSWorkspace.OpenConfiguration(); how.activates = false; return how }
    @discardableResult static func run(_ name: String) -> Bool {
        guard let address = address(name) else { return false }
        NSWorkspace.shared.open(address, configuration: quietly) { _, error in
            guard error != nil else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { DockController.shared.say("Shortcuts couldn’t be opened.") } }
        }
        return true
    }
    #else
    static func card(_ widget: PlacedWidget) -> some View { ShortcutsCard() }
    static func click(_ widget: PlacedWidget) -> Bool {
        let name = widget.value("shortcut", "")
        return !name.isEmpty && ActionRunner.run(PadAction(.runShortcut, value: name)) == .done
    }
    #endif
}

private struct ShortcutsFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let name = widget.value("shortcut", "")
        if widget.size == .wide { WideFace(height: height, name: ShortcutsWidget.title, title: name.isEmpty ? ShortcutsWidget.title : name, detail: name.isEmpty ? t("Click to choose one", "برای انتخاب کلیک کنید") : t("Click to run", "برای اجرا کلیک کنید")) { FaceSymbol(height: height, name: ShortcutsWidget.symbol, tint: .pink) } }
        else { SmallFace(height: height, name: ShortcutsWidget.title, value: name) { if name.isEmpty { FaceSymbol(height: height, name: ShortcutsWidget.symbol, tint: .pink) } else { FaceLabel(height: height, symbol: ShortcutsWidget.symbol, text: name, tint: .pink) } } }
    }
}

#if APPSTORE
private struct ShortcutsCard: View {
    let widget: PlacedWidget
    @Environment(\.setWidgetOption) private var setOption
    @State private var name = ""
    var body: some View {
        WidgetCard(title: ShortcutsWidget.title, symbol: ShortcutsWidget.symbol) {
            Text(t("Write the name of one of your Shortcuts, just as the Shortcuts app shows it.", "نام یکی از Shortcutهای خود را همان‌طور بنویسید که در برنامهٔ Shortcuts دیده می‌شود."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField(t("Name", "نام"), text: $name).textFieldStyle(.roundedBorder).fromLeadingEdge().onSubmit(keep)
                Button(t("Run", "اجرا")) { keep(); ShortcutsWidget.run(name.trimmingCharacters(in: .whitespaces)) }
                    .buttonStyle(.borderedProminent).disabled(name.allSatisfy(\.isWhitespace))
            }
            Text(verbatim: "The Shortcuts app opens to run it.").font(.caption).foregroundStyle(.secondary)
            Button(t("Open Shortcuts", "باز کردن Shortcuts")) {
                if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.shortcuts") { NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) }
            }
            .controlSize(.small)
        }
        .onAppear { name = widget.value("shortcut", "") }
        .onDisappear(perform: keep)
    }
    private func keep() { let new = name.trimmingCharacters(in: .whitespaces); if new != widget.value("shortcut", "") { setOption?("shortcut", new) } }
}
#else
private struct ShortcutsCard: View {
    private let library = ShortcutNames.shared
    private struct Item: Identifiable { var id: String }
    @State private var search = ""
    @State private var started: String?
    @State private var problem: String?
    var body: some View {
        WidgetCard(title: ShortcutsWidget.title, symbol: ShortcutsWidget.symbol) {
            if let names = library.names {
                if names.isEmpty {
                    CardEmpty(symbol: ShortcutsWidget.symbol, title: t("No Shortcuts found", "Shortcut پیدا نشد"), advice: t("Make one in the Shortcuts app and it shows up here.", "یکی در برنامهٔ Shortcuts بسازید تا این‌جا دیده شود.")) { Button(t("Open Shortcuts", "باز کردن Shortcuts"), action: openApp) }
                } else {
                    let shown = names.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }.map(Item.init)
                    if names.count > 7 { TextField(t("Search", "جستجو"), text: $search, prompt: Text(t("Search", "جستجو"))).textFieldStyle(.roundedBorder).fromLeadingEdge() }
                    if shown.isEmpty { Text(DataProblem.notFound.title).font(.callout).foregroundStyle(.secondary) }
                    CardList(items: shown, limit: 7, rowHeight: 34) { item in
                        HStack {
                            Text(item.id).font(.callout).lineLimit(1)
                            Spacer()
                            if started == item.id { Text(t("Started", "اجرا شد")).font(.caption).foregroundStyle(.secondary) }
                            IconButton(symbol: "play.circle.fill", label: t("Run \(item.id)", "اجرای \(item.id)")) { run(item.id) }.font(.title3)
                        }
                    }
                }
                if let problem { Text(problem).font(.caption).foregroundStyle(.orange) }
            } else { CardLoading() }
        }
        .onAppear { library.load() }
    }
    private func run(_ name: String) {
        if case .failed(let why) = ActionRunner.run(PadAction(.runShortcut, value: name)) { problem = why; return }
        problem = nil; started = name
        Task { try? await Task.sleep(for: .seconds(2)); if started == name { started = nil } }
    }
    private func openApp() { if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.shortcuts") { NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) } }
}
#endif

// MARK: - Calculator

@MainActor @Observable final class CalculatorState {
    var text = ""
    var last: Decimal?
    /// The result that was last put in the field, before it was shortened to fit.
    var exact: (text: String, value: Decimal)?
    /// The sum that gave `last`, newest first.
    var history: [(id: Int, sum: String, result: Decimal)] = []
    func put(_ result: Decimal, _ locale: Locale) {
        text = CalculatorMath.entry(result, locale: locale)
        // Kept only when shortening lost something: a third times three is shown as 100 and is 100 from then on.
        let shown = (try? CalculatorMath.evaluate(text)) ?? 0
        exact = abs(shown - result) <= abs(result) * Decimal(sign: .plus, exponent: -25, significand: 1) ? nil : (text, result)
    }
    private static var states: [UUID: CalculatorState] = [:]
    static func of(_ widget: PlacedWidget) -> CalculatorState {
        if let known = states[widget.id] { return known }
        let made = CalculatorState(); states[widget.id] = made
        return made
    }
}

enum CalculatorWidget: DockWidget {
    static let id = "calculator"
    static var title: String { t("Calculator", "ماشین حساب") }
    static let symbol = "plus.forwardslash.minus"
    static let group = DockWidgetGroup.tools
    static var options: [WidgetOption] { [.toggle("history", t("Earlier results in the card", "نتیجه‌های قبلی در کارت"), true), .toggle("copies", t("Copy each result", "کپی هر نتیجه"), false)] }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { CalculatorFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { CalculatorCard(widget: widget) }
}

private struct CalculatorFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let state = CalculatorState.of(widget), result = state.last.map { CalculatorMath.format($0, locale: WidgetDates.language.locale) }
        if widget.size == .wide { WideFace(height: height, name: CalculatorWidget.title, title: result ?? CalculatorWidget.title, detail: result == nil ? t("Click to open", "برای باز کردن کلیک کنید") : t("Last result", "آخرین نتیجه")) { FaceSymbol(height: height, name: CalculatorWidget.symbol, tint: .orange) } }
        else { SmallFace(height: height, name: CalculatorWidget.title, value: result ?? "") { if let result { FaceLabel(height: height, symbol: CalculatorWidget.symbol, text: result, tint: .orange) } else { FaceSymbol(height: height, name: CalculatorWidget.symbol, tint: .orange) } } }
    }
}

private struct CalculatorCard: View {
    let widget: PlacedWidget
    @State private var problem: CalculatorMath.Problem?
    @FocusState private var focused: Bool
    private static let keys = [["C", "(", ")", "÷"], ["7", "8", "9", "×"], ["4", "5", "6", "−"], ["1", "2", "3", "+"], ["%", "0", ".", "="]]

    var body: some View {
        @Bindable var state = CalculatorState.of(widget)
        let locale = WidgetDates.language.locale, preview = try? CalculatorMath.evaluate(state.text, exact: state.exact)
        WidgetCard(title: CalculatorWidget.title, symbol: CalculatorWidget.symbol, width: 264) {
            VStack(alignment: .trailing, spacing: 2) {
                HStack {
                    TextField(t("Sum", "محاسبه"), text: $state.text, prompt: Text(verbatim: number(0))).textFieldStyle(.plain).font(.system(size: 26, weight: .medium, design: .rounded)).multilineTextAlignment(.trailing)
                        .focused($focused).onSubmit(equals).onChange(of: state.text) { problem = nil; if state.text.isEmpty { state.exact = nil } }
                    IconButton(symbol: "delete.left", label: t("Delete Last", "حذف آخری")) { _ = state.text.popLast() }.disabled(state.text.isEmpty)
                }
                Text(problem?.text ?? preview.map { "= " + CalculatorMath.format($0, locale: locale) } ?? " ").font(.callout).monospacedDigit().foregroundStyle(problem == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(10).background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous)).leftToRight()
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(Self.keys, id: \.self) { row in GridRow { ForEach(row, id: \.self) { key($0) } } }
            }
            .leftToRight()
            if widget.flag("history", true), !state.history.isEmpty {
                VStack(spacing: 4) {
                    ForEach(state.history.prefix(3), id: \.id) { item in
                        Button { state.put(item.result, locale) } label: {
                            HStack { Text(item.sum).lineLimit(1).truncationMode(.head).foregroundStyle(.secondary); Spacer(minLength: 6); Text("= " + CalculatorMath.format(item.result, locale: locale)).monospacedDigit().lineLimit(1) }.font(.caption).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .leftToRight()
            }
        } accessory: { if let last = state.last { CopyButton(text: Typed.copied(CalculatorMath.plain(last))) } }
        .onAppear { focused = true }
    }

    private func key(_ key: String) -> some View {
        let isDigit = key.first?.isNumber == true
        let face = isDigit ? number(Int(key) ?? 0) : key == "." ? Typed.point : key == "%" ? pick("%", "٪") : key
        let names = ["C": t("Clear", "پاک کردن"), "÷": t("Divide", "تقسیم"), "×": t("Multiply", "ضرب"), "−": t("Subtract", "منها"), "+": t("Add", "به‌علاوه"), "=": t("Equals", "مساوی"), "%": t("Percent", "درصد"), ".": t("Decimal point", "ممیز")]
        return Button { press(key, face) } label: {
            Text(verbatim: face).font(.system(size: 18, weight: .medium, design: .rounded)).frame(maxWidth: .infinity, minHeight: 36)
                .foregroundStyle(key == "=" ? .white : "÷×−+".contains(key) ? .orange : .primary)
                .background(key == "=" ? AnyShapeStyle(.orange) : AnyShapeStyle(.primary.opacity(isDigit || key == "." ? 0.09 : 0.05)), in: RoundedRectangle(cornerRadius: 9, style: .continuous)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(names[key] ?? face)
    }
    private func press(_ key: String, _ face: String) {
        let state = CalculatorState.of(widget)
        switch key { case "C": state.text = ""; state.exact = nil; problem = nil; case "=": equals(); default: state.text += face }
    }
    private func equals() {
        let state = CalculatorState.of(widget)
        guard !state.text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        do {
            let result = try CalculatorMath.evaluate(state.text, exact: state.exact)
            state.history.insert((id: (state.history.first?.id ?? 0) + 1, sum: state.text, result: result), at: 0)
            state.history = Array(state.history.prefix(20))
            state.last = result
            state.put(result, WidgetDates.language.locale)
            if widget.flag("copies", false) { WidgetClipboard.copy(Typed.copied(CalculatorMath.plain(result))) }
        } catch { problem = error as? CalculatorMath.Problem ?? .unfinished }
    }
}

// MARK: - Emoji

enum EmojiWidget: DockWidget {
    static let id = "emoji"
    static var title: String { t("Emoji", "ایموجی") }
    static let symbol = "face.smiling"
    static let group = DockWidgetGroup.tools
    static var options: [WidgetOption] {
        [.choice("tone", t("Skin tone", "رنگ پوست"), [("0", "👋"), ("1", "👋🏻"), ("2", "👋🏼"), ("3", "👋🏽"), ("4", "👋🏾"), ("5", "👋🏿")]),
         .choice("click", t("Click", "کلیک"), [("card", t("Open the card", "باز کردن کارت")), ("last", t("Copy the last one used", "کپی آخرین ایموجی"))])]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { EmojiFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { EmojiCard(widget: widget) }
    static func click(_ widget: PlacedWidget) -> Bool {
        guard widget.value("click", "card") == "last", let last = WidgetMemory.shared.saved.emojis.first else { return false }
        WidgetClipboard.copy(last)
        return true
    }
}

private struct EmojiFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let used = WidgetMemory.shared.saved.emojis
        if widget.size == .wide, !used.isEmpty {
            HStack(spacing: height * 0.06) { ForEach(used.prefix(4), id: \.self) { Text($0).font(.system(size: height * 0.42)) } }
                .frame(width: height * FaceSize.wide, height: height).contentShape(Rectangle()).accessibilityElement(children: .ignore).accessibilityLabel(EmojiWidget.title)
        } else { ToolFace(widget: widget, height: height, name: EmojiWidget.title, symbol: EmojiWidget.symbol, detail: t("Click to find one", "برای پیدا کردن کلیک کنید"), tint: .orange) }
    }
}

private struct EmojiCard: View {
    let widget: PlacedWidget
    @State private var search = ""
    @State private var group = EmojiList.Group.faces
    @State private var copied: String?
    var body: some View {
        let recent = WidgetMemory.shared.saved.emojis, items = search.trimmingCharacters(in: .whitespaces).isEmpty ? EmojiList.all.first { $0.group == group }?.items ?? [] : EmojiList.search(search)
        WidgetCard(title: EmojiWidget.title, symbol: EmojiWidget.symbol, width: 320) {
            TextField(t("Search", "جستجو"), text: $search, prompt: Text(t("Search, such as heart", "جستجو، مثلاً قلب"))).textFieldStyle(.roundedBorder).fromLeadingEdge()
            if search.isEmpty {
                if !recent.isEmpty { HStack(spacing: 0) { ForEach(recent.prefix(8), id: \.self) { emoji in button(emoji, emoji) } } }
                HStack(spacing: 0) {
                    ForEach(EmojiList.Group.allCases) { item in
                        Button { group = item } label: { Image(systemName: item.symbol).foregroundStyle(item == group ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)).frame(maxWidth: .infinity, minHeight: 24).contentShape(Rectangle()) }
                            .buttonStyle(.plain).help(item.title).accessibilityLabel(item.title).accessibilityAddTraits(item == group ? .isSelected : [])
                    }
                }
            }
            if items.isEmpty { Text(t("Nothing found. Try another word.", "چیزی پیدا نشد. کلمهٔ دیگری را امتحان کنید.")).font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 60) }
            else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 8), spacing: 2) { ForEach(items) { item in button(EmojiList.toned(item.text, Int(widget.value("tone", "0")) ?? 0), t(item.english, item.persian.isEmpty ? item.english : item.persian)) } }
                }
                .frame(height: 220)
            }
            Text(copied.map { t("\($0) copied", "\($0) کپی شد") } ?? t("Click one to copy it, then paste it where you like.", "روی هرکدام کلیک کنید تا کپی شود، بعد هرجا خواستید بچسبانید.")).font(.caption).foregroundStyle(.secondary)
        }
    }
    private func button(_ emoji: String, _ name: String) -> some View {
        Button { WidgetClipboard.copy(emoji); WidgetMemory.shared.usedEmoji(emoji); copied = emoji } label: { Text(emoji).font(.system(size: 24)).frame(maxWidth: .infinity, minHeight: 34).contentShape(Rectangle()) }.buttonStyle(.plain).help(name).accessibilityLabel(name)
    }
}

// MARK: - Clipboard

enum ClipboardWidget: DockWidget {
    static let id = "clipboard"
    static var title: String { t("Clipboard", "کلیپ‌بورد") }
    static let symbol = "doc.on.clipboard"
    static let group = DockWidgetGroup.tools
    static var options: [WidgetOption] { [.toggle("shows", t("Show the last copy on a wide face", "نمایش آخرین کپی در حالت پهن"), false), .toggle("source", t("Say where each copy came from", "نمایش مبدأ هر کپی"), true)] }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { ClipboardFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { ClipboardCard(widget: widget) }
    static func symbol(_ item: ClipboardItem) -> String { switch item.content { case .text: "text.alignleft"; case .link: "link"; case .image: "photo"; case .files: "doc" } }
    static func text(_ item: ClipboardItem) -> String {
        if case .image(_, let w, let h) = item.content { return t("Image, \(number(w)) × \(number(h))", "تصویر، \(number(w)) × \(number(h))") }
        return item.text.split(whereSeparator: \.isNewline).first { !$0.allSatisfy(\.isWhitespace) }.map { String($0.prefix(200)).trimmingCharacters(in: .whitespaces) } ?? t("Blank text", "متن خالی")
    }
}

private struct ClipboardFace: View {
    let widget: PlacedWidget, height: CGFloat
    private let data = ClipboardData.shared
    var body: some View {
        let on = data.access == .working, count = data.items.count
        if widget.size == .wide {
            WideFace(height: height, name: ClipboardWidget.title, title: on && widget.flag("shows", false) ? data.items.first.map(ClipboardWidget.text) ?? ClipboardWidget.title : ClipboardWidget.title,
                     detail: !on ? data.access == .off ? t("Off", "خاموش") : t("Needs your permission", "اجازهٔ شما لازم است") : count == 0 ? t("Nothing yet", "هنوز چیزی نیست") : t("\(number(count)) kept", "\(number(count)) مورد")) { FaceSymbol(height: height, name: ClipboardWidget.symbol, tint: on ? .accentColor : .secondary) }
        } else { SmallFace(height: height, name: ClipboardWidget.title, value: on ? number(count) : t("Off", "خاموش")) { FaceLabel(height: height, symbol: ClipboardWidget.symbol, text: on ? number(count) : t("Off", "خاموش"), tint: on ? .accentColor : .secondary) } }
    }
}

private struct ClipboardCard: View {
    let widget: PlacedWidget
    private let data = ClipboardData.shared
    @State private var search = ""
    @State private var copied: UUID?
    var body: some View {
        WidgetCard(title: ClipboardWidget.title, symbol: ClipboardWidget.symbol, width: 330) {
            if !DataStore.shared.settings.clipboard.isOn {
                CardEmpty(symbol: ClipboardWidget.symbol, title: t("Clipboard history is off", "تاریخچهٔ کلیپ‌بورد خاموش است"),
                          advice: t("Makista can keep what you copy until you quit it. Nothing is written to disk, and what password managers copy is skipped.", "مکیستا می‌تواند کپی‌هایتان را تا وقتی باز است نگه دارد. چیزی روی دیسک نوشته نمی‌شود و کپی‌های برنامه‌های رمز کنار گذاشته می‌شوند.")) {
                    Button(t("Turn On", "روشن کردن")) { data.turnOn() }.buttonStyle(.borderedProminent)
                    Text(t("macOS may ask whether Makista can read what other apps copy.", "شاید مک بپرسد آیا مکیستا می‌تواند کپی‌های برنامه‌های دیگر را بخواند.")).font(.caption).foregroundStyle(.secondary)
                }
            } else if data.access == .needsAllowing || data.access == .refused {
                CardEmpty(symbol: "hand.raised", title: t("macOS isn’t allowing it yet", "مک هنوز اجازه نداده است"), advice: data.access.text) { SystemSettingsButton(page: "Pasteboard") }
            } else if data.access == .needsFirstRead {
                CardEmpty(symbol: "hand.raised", title: t("One step is left", "یک قدم مانده است"), advice: data.access.text) { Button(t("Continue", "ادامه")) { data.readOnce() }.buttonStyle(.borderedProminent) }
            } else {
                let items = search.isEmpty ? data.items : data.search(search)
                if data.isPaused { HStack { Text(t("Paused. New copies are not kept.", "متوقف است. کپی‌های تازه نگه داشته نمی‌شوند.")).font(.callout).foregroundStyle(.secondary); Spacer(); Button(t("Resume", "ادامه")) { data.isPaused = false } } }
                if data.items.count > 5 { TextField(t("Search", "جستجو"), text: $search, prompt: Text(t("Search", "جستجو"))).textFieldStyle(.roundedBorder).fromLeadingEdge() }
                if items.isEmpty { CardEmpty(symbol: ClipboardWidget.symbol, title: search.isEmpty ? t("Nothing yet", "هنوز چیزی نیست") : t("Nothing found", "چیزی پیدا نشد"), advice: search.isEmpty ? data.access.text : "") }
                CardList(items: items.filter(\.isPinned) + items.filter { !$0.isPinned }, limit: 7, rowHeight: 42) { row($0) }
            }
        } accessory: {
            if DataStore.shared.settings.clipboard.isOn {
                Menu {
                    Button(data.isPaused ? t("Resume", "ادامه") : t("Pause", "توقف")) { data.isPaused.toggle() }
                    Button(t("Clear, but Keep Pins", "پاک کردن، بجز سنجاق‌شده‌ها")) { data.clear() }
                    Button(t("Clear Everything", "پاک کردن همه")) { data.clear(includingPinned: true) }
                    Divider()
                    Button(t("Turn Off", "خاموش کردن")) { data.turnOff() }
                } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(t("More", "بیشتر"))
            }
        }
    }
    private func row(_ item: ClipboardItem) -> some View {
        HStack(spacing: 8) {
            Button { data.copy(item); copied = item.id } label: {
                HStack(spacing: 8) {
                    Image(systemName: copied == item.id ? "checkmark" : ClipboardWidget.symbol(item)).foregroundStyle(copied == item.id ? .green : .secondary).frame(width: 20)
                    RowText(title: ClipboardWidget.text(item), detail: WidgetDates.row([widget.flag("source", true) ? item.source.map(FrontAppTime.name) ?? "" : "", WidgetDates.ago(item.date)])).frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(t("Copy again", "کپی دوباره"))
            IconButton(symbol: item.isPinned ? "pin.fill" : "pin", label: item.isPinned ? t("Unpin", "برداشتن سنجاق") : t("Pin", "سنجاق کردن")) { data.togglePin(item) }.foregroundStyle(.secondary)
            IconButton(symbol: "minus.circle", label: t("Delete", "حذف")) { data.remove(item) }.foregroundStyle(.secondary)
        }
    }
}
