import SwiftUI

/// Dates, times and lengths of time as the widgets write them.
@MainActor enum WidgetDates {
    private static var formatters: [String: DateFormatter] = [:]
    static var language: AppLanguage { Store.shared.settings.language }

    // MARK: Calendars

    static func calendarOption() -> WidgetOption {
        let automatic = [("auto", t("Automatic", "خودکار"))], others = [("gregorian", t("Gregorian", "میلادی")), ("hijri", t("Hijri", "هجری قمری"))]
        #if APPSTORE
        let choices = automatic + others
        #else
        let choices = automatic + [("persian", t("Persian", "هجری شمسی"))] + others
        #endif
        return .choice("calendar", t("Calendar", "تقویم"), choices)
    }

    /// Automatic is the Mac's own calendar.
    static func calendar(_ widget: PlacedWidget) -> Calendar {
        var calendar: Calendar
        switch widget.value("calendar", "auto") {
        #if !APPSTORE
        case "persian": calendar = Calendar(identifier: .persian)
        #endif
        case "gregorian": calendar = Calendar(identifier: .gregorian)
        case "hijri": calendar = Calendar(identifier: .islamicUmmAlQura)
        default: calendar = language.calendar
        }
        calendar.locale = language.locale
        calendar.timeZone = .current
        calendar.firstWeekday = Calendar.current.firstWeekday
        return calendar
    }

    // MARK: Text

    /// `template` lists the wanted fields, such as "EEEEdMMMM"; their order follows the language.
    static func text(_ date: Date, _ template: String, _ calendar: Calendar, zone: TimeZone = .current) -> String {
        formatter(template, isTemplate: true, calendar, zone).string(from: date)
    }

    enum Clock: String { case system, twelve = "12", twentyFour = "24" }
    static func clockOption() -> WidgetOption {
        .choice("hours", t("Clock", "ساعت"), [("system", t("Same as the Mac", "مثل مک")), ("24", t("24-hour", "۲۴ ساعته")), ("12", t("12-hour", "۱۲ ساعته"))])
    }
    static func usesTwelveHours(_ widget: PlacedWidget) -> Bool {
        switch widget.value("hours", "system") {
        case "12": true
        case "24": false
        default: [.oneToTwelve, .zeroToEleven].contains(Locale.current.hourCycle)
        }
    }

    static func time(_ date: Date, twelve: Bool, seconds: Bool = false, marker: Bool = true, zone: TimeZone = .current) -> String {
        let format = (twelve ? "h:mm" : "HH:mm") + (seconds ? ":ss" : "") + (twelve && marker ? " a" : "")
        return formatter(format, isTemplate: false, Calendar(identifier: .gregorian), zone).string(from: date)
    }

    private static func formatter(_ format: String, isTemplate: Bool, _ calendar: Calendar, _ zone: TimeZone) -> DateFormatter {
        let key = "\(format)|\(calendar.identifier)|\(zone.identifier)|\(language.locale.identifier)"
        if let known = formatters[key] { return known }
        let made = DateFormatter()
        made.locale = language.locale
        made.calendar = calendar
        made.timeZone = zone
        if isTemplate { made.setLocalizedDateFormatFromTemplate(format) } else { made.dateFormat = format }
        #if !APPSTORE
        // macOS puts the year first when a Persian date has a weekday, so the usual Persian order is written here.
        if isTemplate, language.isPersian { made.dateFormat = persianOrder(format) }
        #endif
        if formatters.count > 200 { formatters = [:] }
        formatters[key] = made
        return made
    }

    #if !APPSTORE
    /// Weekday, day, month, year, then the time, from the fields of a template.
    private static func persianOrder(_ template: String) -> String {
        func field(_ letters: String) -> String { template.filter { letters.contains($0) } }
        let date = ["Ec", "d", "ML", "y"].map(field).filter { !$0.isEmpty }.joined(separator: " ")
        let time = ["H", "m", "s"].map(field).filter { !$0.isEmpty }.joined(separator: ":")
        return time.isEmpty ? date : date.isEmpty ? time : "\(date)، 'ساعت' \(time)"
    }
    #endif

    /// Short facts in a row. Each keeps its own direction, so a Latin name doesn't pull the Persian after it out of order.
    static func row(_ parts: [String]) -> String {
        (pick("\u{200E}", "\u{200F}")) + parts.filter { !$0.isEmpty }.map { "\u{2068}\($0)\u{2069}" }.joined(separator: " · ")
    }

    // MARK: Lengths

    /// "4:05", or "1:04:05" from an hour on.
    static func countdown(_ seconds: Double, hundredths: Bool = false) -> String {
        let whole = Int(max(0, seconds.isFinite ? seconds : 0)), h = whole / 3600, m = whole / 60 % 60, s = whole % 60
        var text = h > 0 ? "\(digits(h)):\(digits(m, 2)):\(digits(s, 2))" : "\(digits(m)):\(digits(s, 2))"
        if hundredths { text += Typed.point + digits(Int((max(0, seconds) * 100).rounded(.down)) % 100, 2) }
        return text
    }
    /// Time left, which reads zero only once it is over.
    static func left(_ seconds: Double) -> String { countdown(seconds.rounded(.up)) }

    static func digits(_ value: Int, _ length: Int = 1) -> String {
        value.formatted(.number.grouping(.never).precision(.integerLength(length...)).locale(language.locale))
    }

    /// The largest unit alone: a figure and its name.
    static func span(_ seconds: Double) -> (figure: String, unit: String) {
        let minutes = Int((abs(seconds) / 60).rounded(.up))
        if minutes < 60 { return (number(minutes), t("min", "دقیقه")) }
        let hours = Int((abs(seconds) / 3600).rounded())
        if hours < 48 { return (number(hours), t("hr", "ساعت")) }
        return (number(Int((abs(seconds) / 86_400).rounded())), t("days", "روز"))
    }

    /// Time still to come, as short as `span` but never more than is left: "45 min", "1:31 hr", "3 days". Zero once it is over.
    static func ahead(_ seconds: Double) -> (figure: String, unit: String) {
        let minutes = Int((max(0, seconds) / 60).rounded(.up))
        if minutes < 60 { return (number(minutes), t("min", "دقیقه")) }
        if minutes < 48 * 60 { return ("\(digits(minutes / 60)):\(digits(minutes % 60, 2))", t("hr", "ساعت")) }
        return (number(minutes / 1440), t("days", "روز"))
    }

    static func ago(_ date: Date, now: Date = .now) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return t("just now", "همین حالا") }
        let (figure, unit) = span((seconds / 60).rounded(.down) * 60)
        return t("\(figure) \(unit) ago", "\(figure) \(unit) پیش")
    }
}
