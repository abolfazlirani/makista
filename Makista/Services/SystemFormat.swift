import Foundation

/// Figures written the way the chosen language writes them.
@MainActor enum SystemFormat {
    private static var locale: Locale { Store.shared.settings.language.locale }

    /// Storage counts in thousands, as Finder does.
    static func storage(_ bytes: Int64) -> String { scaled(Double(bytes), 1000, bits: false) }
    /// Memory counts in 1024s, as Activity Monitor does.
    static func memory(_ bytes: Int64) -> String { scaled(Double(bytes), 1024, bits: false) }

    static func diskSpeed(_ bytesPerSecond: Double) -> String { perSecond(scaled(bytesPerSecond, 1000, bits: false)) }
    static func networkSpeed(_ bytesPerSecond: Double) -> String {
        let bits = SystemOptions.shared.settings.networkInBits
        return perSecond(scaled(bits ? bytesPerSecond * 8 : bytesPerSecond, 1000, bits: bits))
    }
    private static func perSecond(_ amount: String) -> String { t("\(amount)/s", "\(amount) در ثانیه") }

    private static func scaled(_ amount: Double, _ step: Double, bits: Bool) -> String {
        let units = bits
            ? [t("bit", "بیت"), t("Kb", "کیلوبیت"), t("Mb", "مگابیت"), t("Gb", "گیگابیت"), t("Tb", "ترابیت")]
            : [t("B", "بایت"), t("KB", "کیلوبایت"), t("MB", "مگابایت"), t("GB", "گیگابایت"), t("TB", "ترابایت")]
        var value = amount.isFinite ? max(0, amount) : 0, unit = 0
        // 999.5 would be written as 1,000, so it moves up already.
        while value >= step - 0.5, unit < units.count - 1 { value /= step; unit += 1 }
        let digits = unit < 2 || value >= 99.95 ? 0 : 1
        return "\(value.formatted(.number.precision(.fractionLength(0...digits)).locale(locale))) \(units[unit])"
    }

    static func temperature(_ celsius: Double) -> String {
        let choice = SystemOptions.shared.settings.degrees
        let fahrenheit = choice == .fahrenheit || (choice == .system && UnitTemperature(forLocale: .current) == .fahrenheit)
        let shown = fahrenheit ? celsius * 9 / 5 + 32 : celsius
        return shown.formatted(.number.precision(.fractionLength(0)).locale(locale)) + (fahrenheit ? "°F" : "°C")
    }

    /// The two largest units, such as "1 day, 10 hr".
    static func duration(_ seconds: Double) -> String {
        let whole = Duration.seconds(max(0, seconds).rounded())
        let width: Duration.UnitsFormatStyle.UnitWidth = pick(.abbreviated, .wide)
        // Below a minute the seconds are the figure; above it they are noise.
        let units: Set<Duration.UnitsFormatStyle.Unit> = seconds < 60 ? [.seconds] : [.days, .hours, .minutes]
        return whole.formatted(.units(allowed: units, width: width, maximumUnitCount: 2).locale(locale))
    }
}
