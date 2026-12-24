import Foundation

/// One unit. `scale` and `offset` turn it into the base unit of its kind.
struct ConvertUnit: Hashable, Identifiable, Sendable {
    var id: String
    var symbol: String
    var name: Words
    var scale: Double
    var offset = 0.0
    /// Litres per 100 km goes down as the others go up.
    var isInverse = false
    @MainActor var title: String { name.text }
}

enum ConvertKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case length, mass, temperature, area, volume, speed, time, data, energy, power, pressure, angle, fuel
    var id: Self { self }

    var symbol: String {
        switch self {
        case .length: "ruler"
        case .mass: "scalemass"
        case .temperature: "thermometer.medium"
        case .area: "square.dashed"
        case .volume: "cube"
        case .speed: "speedometer"
        case .time: "clock"
        case .data: "internaldrive"
        case .energy: "flame"
        case .power: "bolt"
        case .pressure: "gauge.with.dots.needle.33percent"
        case .angle: "angle"
        case .fuel: "fuelpump"
        }
    }

    @MainActor var title: String {
        switch self {
        case .length: t("Length", "طول")
        case .mass: t("Weight", "وزن")
        case .temperature: t("Temperature", "دما")
        case .area: t("Area", "مساحت")
        case .volume: t("Volume", "حجم")
        case .speed: t("Speed", "سرعت")
        case .time: t("Time", "زمان")
        case .data: t("Data", "داده")
        case .energy: t("Energy", "انرژی")
        case .power: t("Power", "توان")
        case .pressure: t("Pressure", "فشار")
        case .angle: t("Angle", "زاویه")
        case .fuel: t("Fuel Economy", "مصرف سوخت")
        }
    }

    var units: [ConvertUnit] { Self.table[self] ?? [] }
    func unit(_ id: String) -> ConvertUnit? { units.first { $0.id == id } }

    private static func u(_ id: String, _ symbol: String, _ name: Words, _ scale: Double, _ offset: Double = 0, inverse: Bool = false) -> ConvertUnit {
        ConvertUnit(id: id, symbol: symbol, name: name, scale: scale, offset: offset, isInverse: inverse)
    }

    /// Exact definitions wherever the unit has one.
    private static let table: [ConvertKind: [ConvertUnit]] = {
        var all: [ConvertKind: [ConvertUnit]] = [:]
        all[.length] = [
            u("mm", "mm", Words("Millimeters", "میلی‌متر"), 0.001), u("cm", "cm", Words("Centimeters", "سانتی‌متر"), 0.01), u("m", "m", Words("Meters", "متر"), 1),
            u("km", "km", Words("Kilometers", "کیلومتر"), 1000), u("in", "in", Words("Inches", "اینچ"), 0.0254), u("ft", "ft", Words("Feet", "فوت"), 0.3048),
            u("yd", "yd", Words("Yards", "یارد"), 0.9144), u("mi", "mi", Words("Miles", "مایل"), 1609.344), u("nmi", "nmi", Words("Nautical Miles", "مایل دریایی"), 1852)]
        all[.mass] = [
            u("mg", "mg", Words("Milligrams", "میلی‌گرم"), 0.000001), u("g", "g", Words("Grams", "گرم"), 0.001), u("kg", "kg", Words("Kilograms", "کیلوگرم"), 1),
            u("t", "t", Words("Tonnes", "تن"), 1000), u("oz", "oz", Words("Ounces", "اونس"), 0.028349523125), u("lb", "lb", Words("Pounds", "پوند"), 0.45359237),
            u("st", "st", Words("Stones", "استون"), 6.35029318), u("ozt", "oz t", Words("Troy Ounces", "اونس طلا"), 0.0311034768), u("ct", "ct", Words("Carats", "قیراط"), 0.0002)]
        all[.temperature] = [
            u("c", "°C", Words("Celsius", "سلسیوس"), 1, 273.15), u("f", "°F", Words("Fahrenheit", "فارنهایت"), 5.0 / 9, 459.67 * 5 / 9), u("k", "K", Words("Kelvin", "کلوین"), 1)]
        all[.area] = [
            u("cm2", "cm²", Words("Square Centimeters", "سانتی‌متر مربع"), 0.0001), u("m2", "m²", Words("Square Meters", "متر مربع"), 1), u("ha", "ha", Words("Hectares", "هکتار"), 10_000),
            u("km2", "km²", Words("Square Kilometers", "کیلومتر مربع"), 1_000_000), u("in2", "in²", Words("Square Inches", "اینچ مربع"), 0.00064516),
            u("ft2", "ft²", Words("Square Feet", "فوت مربع"), 0.09290304), u("ac", "ac", Words("Acres", "ایکر"), 4046.8564224), u("mi2", "mi²", Words("Square Miles", "مایل مربع"), 2_589_988.110336)]
        all[.volume] = [
            u("ml", "mL", Words("Milliliters", "میلی‌لیتر"), 0.001), u("l", "L", Words("Liters", "لیتر"), 1), u("m3", "m³", Words("Cubic Meters", "متر مکعب"), 1000),
            u("tsp", "tsp", Words("Teaspoons (US)", "قاشق چای‌خوری (آمریکا)"), 0.00492892159375), u("tbsp", "tbsp", Words("Tablespoons (US)", "قاشق غذاخوری (آمریکا)"), 0.01478676478125),
            u("floz", "fl oz", Words("Fluid Ounces (US)", "اونس مایع (آمریکا)"), 0.0295735295625), u("cup", "cup", Words("Cups (US)", "پیمانه (آمریکا)"), 0.2365882365),
            u("pt", "pt", Words("Pints (US)", "پاینت (آمریکا)"), 0.473176473), u("gal", "gal", Words("Gallons (US)", "گالن (آمریکا)"), 3.785411784),
            u("galuk", "gal UK", Words("Gallons (UK)", "گالن (بریتانیا)"), 4.54609)]
        all[.speed] = [
            u("mps", "m/s", Words("Meters per Second", "متر بر ثانیه"), 1), u("kmh", "km/h", Words("Kilometers per Hour", "کیلومتر بر ساعت"), 1 / 3.6),
            u("mph", "mph", Words("Miles per Hour", "مایل بر ساعت"), 0.44704), u("kn", "kn", Words("Knots", "گره دریایی"), 1852.0 / 3600), u("fps", "ft/s", Words("Feet per Second", "فوت بر ثانیه"), 0.3048)]
        all[.time] = [
            u("ms", "ms", Words("Milliseconds", "میلی‌ثانیه"), 0.001), u("s", "s", Words("Seconds", "ثانیه"), 1), u("min", "min", Words("Minutes", "دقیقه"), 60),
            u("h", "h", Words("Hours", "ساعت"), 3600), u("d", "d", Words("Days", "روز"), 86_400), u("wk", "wk", Words("Weeks", "هفته"), 604_800), u("yr", "yr", Words("Years (365.25 days)", "سال (۳۶۵٫۲۵ روز)"), 31_557_600)]
        all[.data] = [
            u("bit", "bit", Words("Bits", "بیت"), 0.125), u("b", "B", Words("Bytes", "بایت"), 1), u("kb", "KB", Words("Kilobytes", "کیلوبایت"), 1e3), u("mb", "MB", Words("Megabytes", "مگابایت"), 1e6),
            u("gb", "GB", Words("Gigabytes", "گیگابایت"), 1e9), u("tb", "TB", Words("Terabytes", "ترابایت"), 1e12), u("mbit", "Mbit", Words("Megabits", "مگابیت"), 125_000), u("gbit", "Gbit", Words("Gigabits", "گیگابیت"), 1.25e8),
            u("kib", "KiB", Words("Kibibytes", "کیبی‌بایت"), 1024), u("mib", "MiB", Words("Mebibytes", "مبی‌بایت"), 1_048_576), u("gib", "GiB", Words("Gibibytes", "گیبی‌بایت"), 1_073_741_824)]
        all[.energy] = [
            u("j", "J", Words("Joules", "ژول"), 1), u("kj", "kJ", Words("Kilojoules", "کیلوژول"), 1000), u("cal", "cal", Words("Calories", "کالری"), 4.184), u("kcal", "kcal", Words("Kilocalories", "کیلوکالری"), 4184),
            u("wh", "Wh", Words("Watt Hours", "وات ساعت"), 3600), u("kwh", "kWh", Words("Kilowatt Hours", "کیلووات ساعت"), 3_600_000), u("btu", "BTU", Words("British Thermal Units", "بی‌تی‌یو"), 1055.05585262)]
        all[.power] = [
            u("w", "W", Words("Watts", "وات"), 1), u("kw", "kW", Words("Kilowatts", "کیلووات"), 1000), u("mw", "MW", Words("Megawatts", "مگاوات"), 1_000_000),
            u("hp", "hp", Words("Horsepower", "اسب بخار"), 745.69987158227022), u("ps", "PS", Words("Metric Horsepower", "اسب بخار متریک"), 735.49875)]
        all[.pressure] = [
            u("pa", "Pa", Words("Pascals", "پاسکال"), 1), u("kpa", "kPa", Words("Kilopascals", "کیلوپاسکال"), 1000), u("bar", "bar", Words("Bars", "بار"), 100_000),
            u("atm", "atm", Words("Atmospheres", "اتمسفر"), 101_325), u("psi", "psi", Words("Pounds per Square Inch", "پوند بر اینچ مربع"), 6894.757293168361),
            u("mmhg", "mmHg", Words("Millimeters of Mercury", "میلی‌متر جیوه"), 133.322387415)]
        all[.angle] = [
            u("deg", "°", Words("Degrees", "درجه"), .pi / 180), u("rad", "rad", Words("Radians", "رادیان"), 1), u("grad", "gon", Words("Gradians", "گرادیان"), .pi / 200), u("turn", "tr", Words("Turns", "دور"), 2 * .pi)]
        all[.fuel] = [
            u("l100", "L/100km", Words("Liters per 100 km", "لیتر در ۱۰۰ کیلومتر"), 100, inverse: true), u("kml", "km/L", Words("Kilometers per Liter", "کیلومتر بر لیتر"), 1),
            u("mpg", "mpg", Words("Miles per Gallon (US)", "مایل بر گالن (آمریکا)"), 1.609344 / 3.785411784), u("mpguk", "mpg UK", Words("Miles per Gallon (UK)", "مایل بر گالن (بریتانیا)"), 1.609344 / 4.54609)]
        return all
    }()

    /// Nil when there is no answer, such as litres per 100 km for zero.
    static func convert(_ value: Double, from: ConvertUnit, to: ConvertUnit) -> Double? {
        if from.isInverse || to.isInverse, value == 0 { return nil }
        let base = from.isInverse ? from.scale / value : value * from.scale + from.offset
        let result = to.isInverse ? to.scale / base : (base - to.offset) / to.scale
        return result.isFinite ? result : nil
    }

    /// Reads a typed number in any digits. In Persian the slash is a decimal mark; otherwise 3/4 is three quarters.
    static func parse(_ text: String, slashIsPoint: Bool) -> Double? {
        if text.contains("/"), !slashIsPoint, !text.contains(where: { $0.wholeNumberValue != nil && !$0.isASCII }) {
            let parts = text.split(separator: "/", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            // "1 1/2" isn't read at all, so that it is never taken for 11/2.
            guard parts.count == 2, !parts.contains(where: { $0.contains(where: \.isWhitespace) }),
                  let top = parse(parts[0], slashIsPoint: false), let bottom = parse(parts[1], slashIsPoint: false), bottom != 0 else { return nil }
            return top / bottom
        }
        var clean = ""
        for c in text {
            if let digit = c.wholeNumberValue, digit < 10 { clean += String(digit) }
            else if c == "/" || Typed.points.contains(c) { clean += "." }
            else if Typed.commas.contains(c) { clean += "," }
            else if c != "'" && Typed.thousands.contains(c) || c.isWhitespace || Typed.directions.contains(c) { continue }
            else if c == "−" || c == "-" { clean += "-" }
            else if c == "e" || c == "E" { clean += "e" }
            else { return nil }
        }
        return CalculatorMath.withoutCommas(clean).flatMap(Double.init)
    }

    /// Up to eight meaningful digits, in the chosen language's numerals.
    static func format(_ value: Double, locale: Locale) -> String {
        let size = abs(value)
        if size != 0, size >= 1e12 || size < 1e-6 {
            return value.formatted(.number.notation(.scientific).precision(.significantDigits(1...6)).locale(locale))
        }
        return value.formatted(.number.precision(.significantDigits(1...max(8, size >= 1 ? Int(log10(size)) + 3 : 8))).locale(locale))
    }
}
