import SwiftUI

#if APPSTORE
#if !ONE_LANGUAGE
#error("This edition is built from a copy with one language. Run Tools/store.sh, or Tools/store.sh --debug.")
#endif
/// The App Store edition is written in one language. Tools/edition.py makes its sources, in which every text has its English wording only.
/// Dates and figures follow the region and the clock set on the Mac.
struct AppLanguage: Equatable, Sendable {
    var direction: LayoutDirection { .leftToRight }
    var menuDirection: NSUserInterfaceLayoutDirection { .leftToRight }

    var locale: Locale {
        var parts = Locale.Components(locale: .current)
        parts.languageComponents = .init(languageCode: .english, region: Locale.current.region)
        parts.numberingSystem = Locale.NumberingSystem("latn")
        parts.calendar = .gregorian
        return Locale(components: parts)
    }
    /// The Mac's own calendar where its months are the ones this edition writes, and the Gregorian one otherwise.
    var calendar: Calendar {
        [.gregorian, .buddhist, .japanese, .republicOfChina].contains(Calendar.current.identifier) ? .current : Calendar(identifier: .gregorian)
    }

    static let written = [AppLanguage()]
    @MainActor static func use(_ language: AppLanguage) {}
}

@MainActor func t(_ text: String) -> String { text }
@MainActor func pick<T>(_ value: T) -> T { value }

/// A text in a table.
struct Words: Hashable, Sendable {
    let english: String
    init(_ text: String) { english = text }
    @MainActor var text: String { english }
}
#else
enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case system, persian, english
    var id: Self { self }

    var isPersian: Bool {
        switch self {
        case .persian: true
        case .english: false
        case .system: Locale.preferredLanguages.first?.hasPrefix("fa") ?? false
        }
    }
    var locale: Locale { Locale(identifier: isPersian ? "fa" : "en") }
    var direction: LayoutDirection { isPersian ? .rightToLeft : .leftToRight }
    var menuDirection: NSUserInterfaceLayoutDirection { isPersian ? .rightToLeft : .leftToRight }
    /// The Mac's own, whatever the language. Widgets and the Island can be set to another.
    var calendar: Calendar { .current }

    static let written: [AppLanguage] = [.english, .persian]
    @MainActor static func use(_ language: AppLanguage) { Store.shared.settings.language = language }
}

/// Picks the text for the language chosen in Settings. Views that call it redraw when it changes.
///
/// In calls of `t`, `pick` and `Words` the App Store edition keeps only the first wording, so nothing else may be written in another language.
@MainActor func t(_ english: String, _ persian: String) -> String {
    Store.shared.settings.language.isPersian ? persian.startingRightToLeft : english
}

/// The same for anything else that differs: a mark, a width, a side.
@MainActor func pick<T>(_ english: @autoclosure () -> T, _ persian: @autoclosure () -> T) -> T {
    Store.shared.settings.language.isPersian ? persian() : english()
}

/// Both wordings of a text in a table.
struct Words: Hashable, Sendable {
    let english: String, persian: String
    init(_ english: String, _ persian: String) { self.english = english; self.persian = persian }
    @MainActor var text: String { t(english, persian) }
}

private extension String {
    /// A sentence takes its direction from its first letter, so a Persian one that opens with a Latin name needs a mark to stay right to left.
    var startingRightToLeft: String {
        guard let first = unicodeScalars.first(where: { $0.properties.isAlphabetic }), first.value < 0x0590,
              unicodeScalars.contains(where: { (0x0600...0x06FF).contains($0.value) && $0.properties.isAlphabetic }) else { return self }
        return "\u{200F}" + self
    }
}
#endif

@MainActor func number(_ value: Int) -> String {
    value.formatted(.number.locale(Store.shared.settings.language.locale))
}

@MainActor func percent(_ value: Double) -> String {
    value.formatted(.percent.precision(.fractionLength(0)).locale(Store.shared.settings.language.locale))
}

/// The marks people type in numbers, lists and sentences.
enum Typed {
    #if APPSTORE
    static let points = ".", commas = ",", thousands = "'", percents = "%", stops = ".!?\n", directions = "\u{200E}", isolates = "\u{2066}\u{2069}"
    /// The decimal mark of the Mac's region.
    static var point: String { AppLanguage().locale.decimalSeparator ?? "." }
    /// The same number with a point for its decimal mark. Where the region writes 1.234,5 the two marks change places.
    static func pointed(_ number: String) -> String {
        point == "," ? String(number.map { $0 == "," ? "." : $0 == "." ? "," : $0 }) : number
    }
    /// A plain number to copy, with the decimal mark `pointed` reads back.
    static func copied(_ plain: String) -> String { point == "," ? plain.replacingOccurrences(of: ".", with: ",") : plain }
    #else
    static let points = ".٫", commas = ",،", thousands = "٬'", percents = "%٪", stops = ".!?؟\n", directions = "\u{200E}\u{200F}", isolates = "\u{2066}\u{2067}\u{2069}"
    @MainActor static var point: String { pick(".", "٫") }
    static func pointed(_ number: String) -> String { number }
    static func copied(_ plain: String) -> String { plain }
    #endif
}

/// What the bar of apps and widgets is called.
enum Bar {
    #if APPSTORE
    static let en = "Bar"
    #else
    static let en = "Dock", fa = "داک"
    #endif
}
