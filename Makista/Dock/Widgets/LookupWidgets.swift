import CoreServices
import SwiftUI

// MARK: - Dictionary

/// Looks words up in the dictionaries the user has turned on in Apple's Dictionary app. Nothing leaves the Mac.
enum WordLookup {
    static func definition(_ word: String) async -> String? {
        await Task.detached(priority: .userInitiated) {
            let text = word as NSString
            return DCSCopyTextDefinition(nil, text, CFRange(location: 0, length: text.length))?.takeRetainedValue() as String?
        }.value
    }

    /// The dictionary answers in one long line. This starts a new one at each sense, example group and section.
    static func paragraphs(_ text: String) -> [String] {
        var text = text
        // The word and how it is said stand between two bars; the meaning comes after them.
        let bars = text.indices.filter { text[$0] == "|" }.prefix(2)
        if bars.count == 2, let end = bars.last, text.distance(from: text.startIndex, to: end) < 160 { text.insert("\n", at: text.index(after: end)) }
        for mark in ["▶", "•", "▸"] { text = text.replacingOccurrences(of: " \(mark)", with: "\n\(mark)") }
        for section in ["PHRASES", "PHRASAL VERBS", "DERIVATIVES", "ORIGIN", "USAGE"] { text = text.replacingOccurrences(of: " \(section) ", with: "\n\(section)\n") }
        // Senses count up from 1, and start again with each part of speech.
        var out = "", next = 2, rest = text[...]
        while let space = rest.firstIndex(of: " ") {
            out += rest[..<space]
            rest = rest[rest.index(after: space)...]
            let word = rest.prefix { $0 != " " }
            if word == "1" { out += "\n"; next = 2 } else if word == String(next) { out += "\n"; next += 1 } else { out += " " }
        }
        out += rest
        return out.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Whether a text reads left to right, by its first letter.
    static func isLeftToRight(_ text: String) -> Bool {
        #if APPSTORE
        return true
        #else
        guard let first = text.unicodeScalars.first(where: { $0.properties.isAlphabetic }) else { return true }
        return !(0x0590...0x08FF).contains(first.value) && !(0xFB1D...0xFEFC).contains(first.value)
        #endif
    }
}

enum DictionaryWidget: DockWidget {
    static let id = "dictionary"
    static var title: String { t("Dictionary", "واژه‌نامه") }
    static let symbol = "character.book.closed"
    static let group = DockWidgetGroup.tools
    static var options: [WidgetOption] {
        [.toggle("recent", t("Remember the last words", "به خاطر سپردن آخرین واژه‌ها"), true), .number("size", t("Text size", "اندازهٔ متن"), 11...20, 13)]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { DictionaryFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { DictionaryCard(widget: widget) }
}

private struct DictionaryFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let last = widget.flag("recent", true) ? WidgetMemory.shared.saved.words.first : nil
        if widget.size == .wide, let last {
            WideFace(height: height, name: DictionaryWidget.title, title: last, detail: t("Last looked up", "آخرین واژه")) { FaceSymbol(height: height, name: DictionaryWidget.symbol, tint: .brown) }
        } else { ToolFace(widget: widget, height: height, name: DictionaryWidget.title, symbol: DictionaryWidget.symbol, detail: t("Look up a word", "یافتن معنی واژه"), tint: .brown) }
    }
}

private struct DictionaryCard: View {
    let widget: PlacedWidget
    @State private var text = ""
    @State private var shown: (word: String, paragraphs: [String])?
    @State private var guesses: [String] = []
    @State private var isLooking = false
    @FocusState private var focused: Bool

    var body: some View {
        let recent = widget.flag("recent", true) ? WidgetMemory.shared.saved.words : []
        WidgetCard(title: DictionaryWidget.title, symbol: DictionaryWidget.symbol, width: 340) {
            HStack(spacing: 6) {
                TextField(t("Word", "واژه"), text: $text, prompt: Text(t("Type a word, then press Return", "واژه را بنویسید و Return را بزنید"))).textFieldStyle(.roundedBorder).fromLeadingEdge().focused($focused).onSubmit { look(text) }
                IconButton(symbol: "magnifyingglass", label: t("Look Up", "جستجو")) { look(text) }.disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if isLooking { CardLoading() }
            else if let shown {
                if shown.paragraphs.isEmpty {
                    CardEmpty(symbol: "questionmark.circle", title: t("“\(shown.word)” wasn’t found", "«\(shown.word)» پیدا نشد"),
                              advice: guesses.isEmpty ? t("Makista looks in the dictionaries that are turned on in the settings of Apple’s Dictionary app.", "مکیستا در واژه‌نامه‌هایی می‌گردد که در تنظیمات برنامهٔ Dictionary مک روشن هستند.") : t("Did you mean one of these?", "منظورتان یکی از این‌هاست؟")) {
                        if guesses.isEmpty { Button(t("Open Dictionary", "باز کردن Dictionary")) { open("") } } else { words(guesses) }
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(shown.paragraphs.enumerated()), id: \.offset) { i, line in
                                Text(verbatim: line).font(.system(size: widget.number("size", 13), weight: i == 0 ? .semibold : .regular))
                                    .foregroundStyle(line == line.uppercased() && line.count > 3 && line.allSatisfy { $0.isLetter || $0 == " " } ? .secondary : .primary)
                            }
                        }
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 8)
                    }
                    .frame(height: 230).environment(\.layoutDirection, WordLookup.isLeftToRight(shown.paragraphs[0]) ? .leftToRight : .rightToLeft)
                    HStack {
                        Button(t("Open in Dictionary", "باز کردن در Dictionary")) { open(shown.word) }.controlSize(.small)
                        Spacer()
                        CopyButton(text: shown.paragraphs.joined(separator: "\n")).buttonStyle(.borderless)
                    }
                }
            } else if recent.isEmpty {
                Text(t("Meanings come from the dictionaries on this Mac.", "معنی‌ها از واژه‌نامه‌های همین مک می‌آیند.")).font(.callout).foregroundStyle(.secondary)
            }
            if shown == nil, !isLooking, !recent.isEmpty { words(recent) }
        } accessory: {
            if shown != nil { IconButton(symbol: "xmark.circle", label: t("Clear", "پاک کردن")) { shown = nil; text = ""; focused = true } }
            else if !recent.isEmpty { IconButton(symbol: "trash", label: t("Forget These Words", "فراموش کردن این واژه‌ها")) { WidgetMemory.shared.saved.words = [] } }
        }
        .onAppear { focused = true }
    }

    private func words(_ list: [String]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
            ForEach(list, id: \.self) { word in
                Button { text = word; look(word) } label: { Text(verbatim: word).font(.callout).lineLimit(1).padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 28).background(.primary.opacity(0.07), in: .rect(cornerRadius: 8, style: .continuous)).contentShape(Rectangle()) }.buttonStyle(.plain)
            }
        }
    }

    private func look(_ typed: String) {
        let word = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty, word.count <= 100 else { return }
        isLooking = true
        Task {
            let found = await WordLookup.definition(word)
            shown = (word, found.map(WordLookup.paragraphs) ?? [])
            guesses = found == nil ? Array((NSSpellChecker.shared.guesses(forWordRange: NSRange(location: 0, length: (word as NSString).length), in: word, language: nil, inSpellDocumentWithTag: 0) ?? []).prefix(6)) : []
            if found != nil, widget.flag("recent", true) { WidgetMemory.shared.lookedUp(word) }
            isLooking = false
        }
    }

    private func open(_ word: String) {
        if !word.isEmpty, let name = word.addingPercentEncoding(withAllowedCharacters: .alphanumerics), let url = URL(string: "dict://\(name)") { NSWorkspace.shared.open(url) }
        else if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Dictionary") { NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) }
    }
}

// MARK: - Converter

/// What one copy of the converter shows. The units are remembered by kind.
@MainActor @Observable final class ConverterState {
    var text = "1"
    var last: (from: String, to: String)?
    private static var states: [UUID: ConverterState] = [:]
    static func of(_ widget: PlacedWidget) -> ConverterState {
        if let known = states[widget.id] { return known }
        let made = ConverterState(); states[widget.id] = made
        return made
    }
}

enum ConverterWidget: DockWidget {
    static let id = "converter"
    static var title: String { t("Converter", "مبدل یکاها") }
    static let symbol = "arrow.left.arrow.right"
    static let group = DockWidgetGroup.tools
    static var options: [WidgetOption] {
        [.choice("kind", t("Converts", "تبدیل"), [("", t("The last kind used", "آخرین نوع به‌کاررفته"))] + ConvertKind.allCases.map { ($0.rawValue, $0.title) }), .toggle("all", t("Show the other units too", "نمایش یکاهای دیگر هم"), true)]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { ConverterFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { ConverterCard(widget: widget) }

    static func kind(_ widget: PlacedWidget) -> ConvertKind {
        ConvertKind(rawValue: widget.value("kind", "")) ?? ConvertKind(rawValue: WidgetMemory.shared.saved.unitKind) ?? .length
    }
    private static let usual: [ConvertKind: (String, String)] = [
        .length: ("cm", "in"), .mass: ("kg", "lb"), .temperature: ("c", "f"), .area: ("m2", "ft2"), .volume: ("l", "gal"), .speed: ("kmh", "mph"), .time: ("h", "min"),
        .data: ("gb", "gib"), .energy: ("kcal", "kj"), .power: ("kw", "hp"), .pressure: ("bar", "psi"), .angle: ("deg", "rad"), .fuel: ("l100", "mpg"),
    ]
    static func units(_ kind: ConvertKind) -> (from: ConvertUnit, to: ConvertUnit)? {
        let saved = WidgetMemory.shared.saved.units[kind.rawValue] ?? [], usual = usual[kind]
        guard let from = saved.first.flatMap(kind.unit) ?? usual.flatMap({ kind.unit($0.0) }) ?? kind.units.first,
              let to = (saved.count > 1 ? kind.unit(saved[1]) : nil) ?? usual.flatMap({ kind.unit($0.1) }) ?? kind.units.last else { return nil }
        return (from, to)
    }
    /// A figure with its unit, which keeps its order in Persian too.
    static func text(_ value: Double, _ unit: ConvertUnit, short: Bool = false) -> String {
        let size = abs(value), fits = short && size >= 0.001 && size < 1e6
        return pick("", "\u{2066}") + (fits ? value.formatted(.number.precision(.significantDigits(1...(size >= 1000 ? 6 : 4))).locale(WidgetDates.language.locale)) : ConvertKind.format(value, locale: WidgetDates.language.locale)) + " " + unit.symbol + pick("", "\u{2069}")
    }
}

private struct ConverterFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let state = ConverterState.of(widget), kind = ConverterWidget.kind(widget), units = ConverterWidget.units(kind)
        let value = ConvertKind.parse(state.text, slashIsPoint: pick(false, true)), result = units.flatMap { units in value.flatMap { ConvertKind.convert($0, from: units.from, to: units.to) } }
        if widget.size == .wide, let units, let value, let result {
            WideFace(height: height, name: ConverterWidget.title, title: ConverterWidget.text(result, units.to, short: true), detail: "= " + ConverterWidget.text(value, units.from, short: true)) { FaceSymbol(height: height, name: kind.symbol, tint: .teal) }
        } else { ToolFace(widget: widget, height: height, name: ConverterWidget.title, symbol: ConverterWidget.symbol, detail: kind.title, tint: .teal) }
    }
}

private struct ConverterCard: View {
    let widget: PlacedWidget
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var state = ConverterState.of(widget)
        let kind = ConverterWidget.kind(widget), locale = WidgetDates.language.locale, value = ConvertKind.parse(state.text, slashIsPoint: pick(false, true))
        WidgetCard(title: ConverterWidget.title, symbol: ConverterWidget.symbol, width: 310) {
            if let units = ConverterWidget.units(kind) {
                let result = value.flatMap { ConvertKind.convert($0, from: units.from, to: units.to) }
                HStack(spacing: 8) {
                    TextField(t("Amount", "مقدار"), text: $state.text, prompt: Text(verbatim: number(0))).textFieldStyle(.plain).font(.system(size: 22, weight: .medium, design: .rounded)).fromLeadingEdge().focused($focused)
                    unitMenu(kind, units.from) { save(kind, $0, units.to) }
                }
                .padding(10).background(.primary.opacity(0.06), in: .rect(cornerRadius: 10, style: .continuous))
                HStack(spacing: 8) {
                    Text(verbatim: result.map { ConvertKind.format($0, locale: locale) } ?? "—").font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                        .textSelection(.enabled).leftToRight().frame(maxWidth: .infinity, alignment: .leading)
                    unitMenu(kind, units.to) { save(kind, units.from, $0) }
                }
                .padding(10).background(Color.accentColor.opacity(0.12), in: .rect(cornerRadius: 10, style: .continuous))
                if value == nil, !state.text.isEmpty { Text(t("Type a number, such as \(number(12)).", "یک عدد بنویسید، مثلاً \(number(12)).")).font(.caption).foregroundStyle(.orange) }
                HStack {
                    Button { save(kind, units.to, units.from) } label: { Label(t("Swap", "جابه‌جایی"), systemImage: "arrow.up.arrow.down") }
                    Spacer()
                    CopyButton(text: result.map(plain) ?? "", label: t("Copy", "کپی"))
                }
                .controlSize(.small)
                if widget.flag("all", true), let value {
                    let others = kind.units.filter { $0.id != units.from.id && $0.id != units.to.id }
                    if !others.isEmpty {
                        CardList(items: others, limit: 5, rowHeight: 28) { unit in
                            Button { save(kind, units.from, unit) } label: {
                                CardLine(title: unit.title, value: ConvertKind.convert(value, from: units.from, to: unit).map { ConverterWidget.text($0, unit) } ?? "—").contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        } accessory: {
            if ConvertKind(rawValue: widget.value("kind", "")) == nil {
                Picker(t("Kind", "نوع"), selection: Binding(get: { kind.rawValue }, set: { WidgetMemory.shared.saved.unitKind = $0 })) {
                    ForEach(ConvertKind.allCases) { Label($0.title, systemImage: $0.symbol).tag($0.rawValue) }
                }
                .labelsHidden().fixedSize().controlSize(.small)
            } else { Text(kind.title).font(.callout).foregroundStyle(.secondary) }
        }
        .onAppear { focused = true }
    }

    private func unitMenu(_ kind: ConvertKind, _ unit: ConvertUnit, _ pick: @escaping (ConvertUnit) -> Void) -> some View {
        Picker(t("Unit", "یکا"), selection: Binding(get: { unit.id }, set: { if let new = kind.unit($0) { pick(new) } })) { ForEach(kind.units) { Text($0.title).tag($0.id) } }
            .labelsHidden().frame(width: 140)
    }
    private func save(_ kind: ConvertKind, _ from: ConvertUnit, _ to: ConvertUnit) { WidgetMemory.shared.saved.units[kind.rawValue] = [from.id, to.id] }
    /// Without separators and in Latin digits, for other apps.
    private func plain(_ value: Double) -> String { Typed.copied(ConvertKind.format(value, locale: Locale(identifier: "en_US_POSIX")).replacingOccurrences(of: ",", with: "")) }
}
