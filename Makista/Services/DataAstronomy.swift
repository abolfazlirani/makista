import Foundation

private func sinD(_ x: Double) -> Double { sin(x * .pi / 180) }
private func cosD(_ x: Double) -> Double { cos(x * .pi / 180) }
private func turn(_ x: Double) -> Double { let r = x.truncatingRemainder(dividingBy: 360); return r < 0 ? r + 360 : r }

extension Date {
    var julianDay: Double { timeIntervalSince1970 / 86_400 + 2_440_587.5 }
    init(julianDay: Double) { self.init(timeIntervalSince1970: (julianDay - 2_440_587.5) * 86_400) }
}

/// Sunrise and sunset, worked out on this Mac from the standard low-precision solar formulas (good to about a minute).
struct SunDay: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case normal, alwaysUp, alwaysDown }
    var kind: Kind
    var noon: Date
    var sunrise: Date?
    var sunset: Date?
    /// Civil twilight, when there is enough light to see by.
    var dawn: Date?
    var dusk: Date?
    var dayLength: TimeInterval {
        switch kind {
        case .alwaysUp: 86_400
        case .alwaysDown: 0
        case .normal: if let sunrise, let sunset { sunset.timeIntervalSince(sunrise) } else { 0 }
        }
    }
}

enum SunMath {
    /// Declination in degrees and the equation of time in minutes. `century` counts Julian centuries from 2000.
    static func position(century c: Double) -> (declination: Double, equationOfTime: Double) {
        let meanLongitude = turn(280.46646 + c * (36000.76983 + c * 0.0003032))
        let anomaly = turn(357.52911 + c * (35999.05029 - 0.0001537 * c))
        let e = 0.016708634 - c * (0.000042037 + 0.0000001267 * c)
        let center = sinD(anomaly) * (1.914602 - c * (0.004817 + 0.000014 * c)) + sinD(2 * anomaly) * (0.019993 - 0.000101 * c) + sinD(3 * anomaly) * 0.000289
        let node = 125.04 - 1934.136 * c
        let longitude = meanLongitude + center - 0.00569 - 0.00478 * sinD(node)
        let tilt = 23 + (26 + (21.448 - c * (46.815 + c * (0.00059 - c * 0.001813))) / 60) / 60 + 0.00256 * cosD(node)
        let declination = asin(sinD(tilt) * sinD(longitude)) * 180 / .pi
        let y = pow(tan(tilt / 2 * .pi / 180), 2)
        let eot = y * sinD(2 * meanLongitude) - 2 * e * sinD(anomaly) + 4 * e * y * sinD(anomaly) * cosD(2 * meanLongitude)
            - 0.5 * y * y * sinD(4 * meanLongitude) - 1.25 * e * e * sinD(2 * anomaly)
        return (declination, eot * 180 / .pi * 4)
    }

    /// The day is the calendar day that `date` falls on in `zone`. East is positive.
    static func day(_ date: Date, latitude: Double, longitude: Double, zone: TimeZone) -> SunDay {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        calendar.timeZone = .gmt
        let midnight = (calendar.date(from: parts) ?? date).julianDay
        func at(_ minutes: Double) -> (declination: Double, equationOfTime: Double) { position(century: (midnight + minutes / 1440 - 2_451_545) / 36_525) }

        var noon = 720 - 4 * longitude
        for _ in 0..<2 { noon = 720 - 4 * longitude - at(noon).equationOfTime }

        func crossing(_ altitude: Double, rising: Bool) -> Double? {
            var minutes = noon
            for _ in 0..<4 {
                let sun = at(minutes)
                let c = (sinD(altitude) - sinD(latitude) * sinD(sun.declination)) / (cosD(latitude) * cosD(sun.declination))
                guard abs(c) <= 1 else { return nil }
                let angle = acos(c) * 180 / .pi
                minutes = 720 - 4 * (longitude + (rising ? angle : -angle)) - sun.equationOfTime
            }
            return minutes
        }
        func moment(_ minutes: Double?) -> Date? { minutes.map { Date(julianDay: midnight + $0 / 1440) } }
        // The upper edge touches the horizon, with ordinary refraction.
        let rise = crossing(-0.833, rising: true), set = crossing(-0.833, rising: false)
        let highest = 90 - abs(latitude - at(noon).declination)
        let kind: SunDay.Kind = rise != nil && set != nil ? .normal : highest > -0.833 ? .alwaysUp : .alwaysDown
        return SunDay(kind: kind, noon: Date(julianDay: midnight + noon / 1440), sunrise: moment(rise), sunset: moment(set),
                      dawn: moment(crossing(-6, rising: true)), dusk: moment(crossing(-6, rising: false)))
    }

    /// The next sunrise or sunset within a week. None near the poles in midsummer and midwinter.
    static func next(after now: Date, latitude: Double, longitude: Double, zone: TimeZone) -> (isSunrise: Bool, date: Date)? {
        for offset in -1...7 {
            let day = day(now.addingTimeInterval(Double(offset) * 86_400), latitude: latitude, longitude: longitude, zone: zone)
            if let rise = day.sunrise, rise > now { return (true, rise) }
            if let set = day.sunset, set > now { return (false, set) }
        }
        return nil
    }
}

enum MoonPhase: Int, CaseIterable, Sendable {
    case new, waxingCrescent, firstQuarter, waxingGibbous, full, waningGibbous, lastQuarter, waningCrescent

    func symbol(southern: Bool = false) -> String {
        let names = ["new.moon", "waxing.crescent", "first.quarter", "waxing.gibbous", "full.moon", "waning.gibbous", "last.quarter", "waning.crescent"]
        // South of the equator the lit side is the other one, as in the opposite half of the month.
        let shown = southern && rawValue % 4 != 0 ? 8 - rawValue : rawValue
        return "moonphase." + names[shown]
    }

    @MainActor var title: String {
        switch self {
        case .new: t("New Moon", "ماه نو")
        case .waxingCrescent: t("Waxing Crescent", "هلال رو به رشد")
        case .firstQuarter: t("First Quarter", "تربیع اول")
        case .waxingGibbous: t("Waxing Gibbous", "کوژماه رو به رشد")
        case .full: t("Full Moon", "ماه کامل")
        case .waningGibbous: t("Waning Gibbous", "کوژماه رو به کاهش")
        case .lastQuarter: t("Last Quarter", "تربیع آخر")
        case .waningCrescent: t("Waning Crescent", "هلال رو به کاهش")
        }
    }
}

struct MoonDay: Equatable, Sendable {
    var phase: MoonPhase
    /// Share of the disc that is lit, 0...1.
    var lit: Double
    /// Days since the last new moon.
    var age: Double
    /// SunPlace in the month: 0 new, 0.5 full.
    var cycle: Double
    var nextNew: Date
    var nextFull: Date
}

/// Moon phases from Jean Meeus's series, good to a few minutes.
enum MoonMath {
    static func day(_ date: Date) -> MoonDay {
        // Quarter `n` counts quarters from the new moon of 6 January 2000.
        var n = Int(((date.julianDay - 2_451_550.1) / 29.530588861 * 4).rounded(.down)) - 2
        while quarter(n + 1) <= date { n += 1 }
        let before = quarter(n), after = quarter(n + 1)
        let index = ((n % 4) + 4) % 4
        // A quarter is named on the day around its moment; between them the moon is a crescent or gibbous.
        let phase: MoonPhase
        if date.timeIntervalSince(before) < 43_200 { phase = MoonPhase(rawValue: index * 2) ?? .new }
        else if after.timeIntervalSince(date) < 43_200 { phase = MoonPhase(rawValue: (index * 2 + 2) % 8) ?? .new }
        else { phase = MoonPhase(rawValue: index * 2 + 1) ?? .new }
        let share = date.timeIntervalSince(before) / after.timeIntervalSince(before)
        return MoonDay(phase: phase, lit: illumination(date), age: date.timeIntervalSince(quarter(n - index)) / 86_400,
                       cycle: (Double(index) + share) / 4, nextNew: quarter(n - index + 4), nextFull: quarter(index < 2 ? n - index + 2 : n - index + 6))
    }

    static func illumination(_ date: Date) -> Double {
        let c = (date.julianDay + clockGap / 86_400 - 2_451_545) / 36_525
        let d = 297.8501921 + 445267.1114034 * c - 0.0018819 * c * c
        let m = 357.5291092 + 35999.0502909 * c - 0.0001536 * c * c
        let mm = 134.9633964 + 477198.8675055 * c + 0.0087414 * c * c
        let angle = 180 - turn(d) - 6.289 * sinD(mm) + 2.1 * sinD(m) - 1.274 * sinD(2 * d - mm) - 0.658 * sinD(2 * d) - 0.214 * sinD(2 * mm) - 0.11 * sinD(d)
        return (1 + cosD(angle)) / 2
    }

    /// Seconds between the even time of the formulas and civil time, near enough for these decades.
    static let clockGap = 69.0

    static func quarter(_ n: Int) -> Date { Date(julianDay: julianEphemerisDay(quarter: n) - clockGap / 86_400) }

    static func julianEphemerisDay(quarter n: Int) -> Double {
        let k = Double(n) / 4, c = k / 1236.85, kind = ((n % 4) + 4) % 4
        let mean = 2_451_550.09766 + 29.530588861 * k + c * c * (0.00015437 + c * (-0.00000015 + 0.00000000073 * c))
        let e = 1 - c * (0.002516 + 0.0000074 * c), e2 = e * e
        let m = 2.5534 + 29.1053567 * k - c * c * (0.0000014 + 0.00000011 * c)
        let a = 201.5643 + 385.81693528 * k + c * c * (0.0107582 + 0.00001238 * c)
        let f = 160.7108 + 390.67050284 * k - c * c * (0.0016118 + 0.00000227 * c)
        let o = 124.7746 - 1.56375588 * k + c * c * (0.0020672 + 0.00000215 * c)

        func sum(_ terms: [(Double, Double)]) -> Double { terms.reduce(0) { $0 + $1.0 * sinD($1.1) } }
        if kind % 2 == 0 {
            // New and full moon share their angles and differ in the first few sizes.
            let v = kind == 0 ? [-0.40720, 0.17241, 0.01608, 0.01039, 0.00739, -0.00514, 0.00208] : [-0.40614, 0.17302, 0.01614, 0.01043, 0.00734, -0.00515, 0.00209]
            let main: [(Double, Double)] = [(v[0], a), (v[1] * e, m), (v[2], 2 * a), (v[3], 2 * f), (v[4] * e, a - m), (v[5] * e, a + m), (v[6] * e2, 2 * m)]
            let small: [(Double, Double)] = [
                (-0.00111, a - 2 * f), (-0.00057, a + 2 * f), (0.00056 * e, 2 * a + m), (-0.00042, 3 * a), (0.00042 * e, m + 2 * f),
                (0.00038 * e, m - 2 * f), (-0.00024 * e, 2 * a - m), (-0.00017, o), (-0.00007, a + 2 * m), (0.00004, 2 * a - 2 * f), (0.00004, 3 * m),
                (0.00003, a + m - 2 * f), (0.00003, 2 * a + 2 * f), (-0.00003, a + m + 2 * f), (0.00003, a - m + 2 * f), (-0.00002, a - m - 2 * f),
                (-0.00002, 3 * a + m), (0.00002, 4 * a)]
            return mean + sum(main) + sum(small)
        }
        let main: [(Double, Double)] = [
            (-0.62801, a), (0.17172 * e, m), (-0.01183 * e, a + m), (0.00862, 2 * a), (0.00804, 2 * f), (0.00454 * e, a - m), (0.00204 * e2, 2 * m),
            (-0.0018, a - 2 * f), (-0.0007, a + 2 * f), (-0.0004, 3 * a), (-0.00034 * e, 2 * a - m), (0.00032 * e, m + 2 * f), (0.00032 * e, m - 2 * f)]
        let small: [(Double, Double)] = [
            (-0.00028 * e2, a + 2 * m), (0.00027 * e, 2 * a + m), (-0.00017, o), (-0.00005, a - m - 2 * f), (0.00004, 2 * a + 2 * f),
            (-0.00004, a + m + 2 * f), (0.00004, a - 2 * m), (0.00003, a + m - 2 * f), (0.00003, 3 * m), (0.00002, 2 * a - 2 * f),
            (0.00002, a - m + 2 * f), (-0.00002, 3 * a + m)]
        let w = 0.00306 - 0.00038 * e * cosD(m) + 0.00026 * cosD(a) - 0.00002 * cosD(a - m) + 0.00002 * cosD(a + m) + 0.00002 * cosD(2 * f)
        return mean + sum(main) + sum(small) + (kind == 1 ? w : -w)
    }
}

/// Somewhere to work out the sun for.
struct SunPlace: Codable, Hashable, Identifiable, Sendable {
    var english: String
    #if !APPSTORE
    var persian: String
    #endif
    var latitude: Double
    var longitude: Double
    var zone: String
    var id: String { english + zone }
    var timeZone: TimeZone { TimeZone(identifier: zone) ?? .current }
    @MainActor var title: String { t(english, persian) }

    /// The first listed city in the Mac's time zone, so no location permission is needed. Nil when none is listed.
    static func forZone(_ zone: TimeZone = .current) -> SunPlace? { cities.first { $0.zone == zone.identifier } }

    private typealias Row = (name: Words, latitude: Double, longitude: Double, zone: String)
    static let cities: [SunPlace] = {
        #if APPSTORE
        let rows = [first] + world
        return rows.map { SunPlace(english: $0.name.english, latitude: $0.latitude, longitude: $0.longitude, zone: $0.zone) }.sorted { $0.english < $1.english }
        #else
        let rows = [first] + near + world
        return rows.map { SunPlace(english: $0.name.english, persian: $0.name.persian, latitude: $0.latitude, longitude: $0.longitude, zone: $0.zone) }
        #endif
    }()
    private static let first: Row = (Words("Istanbul", "استانبول"), 41.01, 28.98, "Europe/Istanbul")
    #if !APPSTORE
    private static let near: [Row] = [
        (Words("Ankara", "آنکارا"), 39.93, 32.86, "Europe/Istanbul"), (Words("Izmir", "ازمیر"), 38.42, 27.14, "Europe/Istanbul"), (Words("Bursa", "بورسا"), 40.19, 29.06, "Europe/Istanbul"),
        (Words("Antalya", "آنتالیا"), 36.90, 30.70, "Europe/Istanbul"), (Words("Adana", "آدانا"), 37.00, 35.32, "Europe/Istanbul"), (Words("Konya", "قونیه"), 37.87, 32.48, "Europe/Istanbul"),
        (Words("Gaziantep", "غازی‌عینتاب"), 37.07, 37.38, "Europe/Istanbul"), (Words("Trabzon", "ترابزون"), 41.00, 39.72, "Europe/Istanbul"),
    ]
    #endif
    private static let world: [Row] = [
        (Words("Kabul", "کابل"), 34.53, 69.17, "Asia/Kabul"), (Words("Herat", "هرات"), 34.35, 62.20, "Asia/Kabul"), (Words("Dushanbe", "دوشنبه"), 38.56, 68.77, "Asia/Dushanbe"),
        (Words("Dubai", "دبی"), 25.20, 55.27, "Asia/Dubai"), (Words("Doha", "دوحه"), 25.29, 51.53, "Asia/Qatar"), (Words("Riyadh", "ریاض"), 24.71, 46.68, "Asia/Riyadh"),
        (Words("Kuwait City", "کویت"), 29.38, 47.99, "Asia/Kuwait"), (Words("Baghdad", "بغداد"), 33.31, 44.36, "Asia/Baghdad"),
        (Words("Baku", "باکو"), 40.41, 49.87, "Asia/Baku"), (Words("Yerevan", "ایروان"), 40.18, 44.51, "Asia/Yerevan"), (Words("Tbilisi", "تفلیس"), 41.72, 44.79, "Asia/Tbilisi"),
        (Words("Cairo", "قاهره"), 30.04, 31.24, "Africa/Cairo"), (Words("Beirut", "بیروت"), 33.89, 35.50, "Asia/Beirut"), (Words("Moscow", "مسکو"), 55.76, 37.62, "Europe/Moscow"),
        (Words("London", "لندن"), 51.51, -0.13, "Europe/London"), (Words("Dublin", "دوبلین"), 53.35, -6.26, "Europe/Dublin"), (Words("Lisbon", "لیسبون"), 38.72, -9.14, "Europe/Lisbon"),
        (Words("Madrid", "مادرید"), 40.42, -3.70, "Europe/Madrid"), (Words("Paris", "پاریس"), 48.86, 2.35, "Europe/Paris"), (Words("Brussels", "بروکسل"), 50.85, 4.35, "Europe/Brussels"),
        (Words("Amsterdam", "آمستردام"), 52.37, 4.90, "Europe/Amsterdam"), (Words("Berlin", "برلین"), 52.52, 13.41, "Europe/Berlin"), (Words("Zurich", "زوریخ"), 47.38, 8.54, "Europe/Zurich"),
        (Words("Rome", "رم"), 41.90, 12.50, "Europe/Rome"), (Words("Vienna", "وین"), 48.21, 16.37, "Europe/Vienna"), (Words("Prague", "پراگ"), 50.08, 14.44, "Europe/Prague"),
        (Words("Warsaw", "ورشو"), 52.23, 21.01, "Europe/Warsaw"), (Words("Copenhagen", "کپنهاگ"), 55.68, 12.57, "Europe/Copenhagen"), (Words("Oslo", "اسلو"), 59.91, 10.75, "Europe/Oslo"),
        (Words("Stockholm", "استکهلم"), 59.33, 18.07, "Europe/Stockholm"), (Words("Helsinki", "هلسینکی"), 60.17, 24.94, "Europe/Helsinki"), (Words("Athens", "آتن"), 37.98, 23.73, "Europe/Athens"),
        (Words("Kyiv", "کی‌یف"), 50.45, 30.52, "Europe/Kyiv"), (Words("New York", "نیویورک"), 40.71, -74.01, "America/New_York"), (Words("Toronto", "تورنتو"), 43.65, -79.38, "America/Toronto"),
        (Words("Chicago", "شیکاگو"), 41.88, -87.63, "America/Chicago"), (Words("Denver", "دنور"), 39.74, -104.99, "America/Denver"), (Words("Los Angeles", "لس‌آنجلس"), 34.05, -118.24, "America/Los_Angeles"),
        (Words("Vancouver", "ونکوور"), 49.28, -123.12, "America/Vancouver"), (Words("Mexico City", "مکزیکوسیتی"), 19.43, -99.13, "America/Mexico_City"),
        (Words("São Paulo", "سائوپائولو"), -23.55, -46.63, "America/Sao_Paulo"), (Words("Buenos Aires", "بوئنوس آیرس"), -34.60, -58.38, "America/Argentina/Buenos_Aires"),
        (Words("Lagos", "لاگوس"), 6.52, 3.38, "Africa/Lagos"), (Words("Nairobi", "نایروبی"), -1.29, 36.82, "Africa/Nairobi"), (Words("Johannesburg", "ژوهانسبورگ"), -26.20, 28.05, "Africa/Johannesburg"),
        (Words("Karachi", "کراچی"), 24.86, 67.00, "Asia/Karachi"), (Words("Delhi", "دهلی"), 28.61, 77.21, "Asia/Kolkata"), (Words("Mumbai", "بمبئی"), 19.08, 72.88, "Asia/Kolkata"),
        (Words("Tashkent", "تاشکند"), 41.30, 69.24, "Asia/Tashkent"), (Words("Almaty", "آلماتی"), 43.24, 76.89, "Asia/Almaty"), (Words("Bangkok", "بانکوک"), 13.76, 100.50, "Asia/Bangkok"),
        (Words("Singapore", "سنگاپور"), 1.35, 103.82, "Asia/Singapore"), (Words("Kuala Lumpur", "کوالالامپور"), 3.14, 101.69, "Asia/Kuala_Lumpur"), (Words("Hong Kong", "هنگ‌کنگ"), 22.32, 114.17, "Asia/Hong_Kong"),
        (Words("Shanghai", "شانگهای"), 31.23, 121.47, "Asia/Shanghai"), (Words("Seoul", "سئول"), 37.57, 126.98, "Asia/Seoul"), (Words("Tokyo", "توکیو"), 35.68, 139.69, "Asia/Tokyo"),
        (Words("Perth", "پرت"), -31.95, 115.86, "Australia/Perth"), (Words("Sydney", "سیدنی"), -33.87, 151.21, "Australia/Sydney"), (Words("Melbourne", "ملبورن"), -37.81, 144.96, "Australia/Melbourne"),
        (Words("Auckland", "اوکلند"), -36.85, 174.76, "Pacific/Auckland"),
    ]
}
