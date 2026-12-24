import Foundation

/// Works out a typed sum by itself, in decimal, so 0.1 + 0.2 is 0.3. Nothing typed is ever run as code.
///
/// Percent works as on a pocket calculator: 200 + 10% is 220, and 200 × 10% is 20.
enum CalculatorMath {
    enum Problem: Error, Equatable { case unfinished, unknown(String), zeroDivision, tooLarge
        @MainActor var text: String {
            switch self {
            case .unfinished: t("Not finished yet", "هنوز کامل نیست")
            case .unknown(let what): t("Can’t read “\(what)”", "«\(what)» خوانده نشد")
            case .zeroDivision: t("Can’t divide by zero", "تقسیم بر صفر ممکن نیست")
            case .tooLarge: t("The number is too large", "عدد خیلی بزرگ است")
            }
        }
    }
    private enum Token: Equatable { case number(Decimal), plus, minus, times, divide, percent, open, close }

    /// `exact` is an earlier result and the shortened text it was shown as. While the sum still starts with that text, the result itself is used.
    static func evaluate(_ text: String, exact: (text: String, value: Decimal)? = nil) throws -> Decimal {
        var text = text[...], first: Decimal?
        if let exact, !exact.text.isEmpty, text.hasPrefix(exact.text) {
            let rest = text.dropFirst(exact.text.count)
            // A digit typed right after it makes it another number.
            if rest.first.map({ $0.wholeNumberValue != nil || (Typed.points + Typed.commas + Typed.thousands).contains($0) }) != true { text = rest; first = exact.value }
        }
        var parser = Parser(tokens: try tokens(text, after: first))
        let value = try parser.sum(depth: 0)
        guard parser.at == parser.tokens.count else { throw Problem.unfinished }
        return value
    }

    /// Takes the commas out of a typed number. One alone is a decimal mark, as in 2,5, unless it parts off three digits, as in 1,200. Nil when it can't be read.
    static func withoutCommas(_ number: String) -> String? {
        let number = Typed.pointed(number)
        guard let comma = number.firstIndex(of: ",") else { return number }
        if let point = number.firstIndex(of: "."), number[point...].contains(",") { return nil }
        let before = number[..<comma].filter(\.isNumber), after = number[comma...].dropFirst()
        let isDecimal = !after.contains(",") && !after.contains(".") && (after.prefix(while: \.isNumber).count != 3 || !(1...3).contains(before.count) || before.first == "0")
        return number.replacingOccurrences(of: ",", with: isDecimal ? "." : "")
    }

    private static func tokens(_ text: Substring, after first: Decimal?) throws -> [Token] {
        var found: [Token] = first.map { [.number($0)] } ?? [], digits = ""
        func finish() throws {
            guard !digits.isEmpty else { return }
            guard let plain = withoutCommas(digits), plain != ".", plain.filter({ $0 == "." }).count < 2, let value = Decimal(string: plain, locale: Locale(identifier: "en_US_POSIX")) else { throw Problem.unknown(digits) }
            guard digits.count <= 60 else { throw Problem.tooLarge }
            found.append(.number(value)); digits = ""
        }
        for c in text {
            // Digits of every script are plain digits here.
            if let digit = c.wholeNumberValue, (0...9).contains(digit), c.unicodeScalars.first?.properties.numericType == .decimal { digits += String(digit); continue }
            if Typed.points.contains(c) { digits += "."; continue }
            if Typed.commas.contains(c) { digits += ","; continue }
            if (Typed.thousands + Typed.directions + Typed.isolates).contains(c) { continue }
            try finish()
            if Typed.percents.contains(c) { found.append(.percent); continue }
            switch c {
            case "+": found.append(.plus)
            case "-", "−", "–": found.append(.minus)
            case "*", "×", "·", "x", "X": found.append(.times)
            case "/", "÷", ":": found.append(.divide)
            case "(": found.append(.open)
            case ")": found.append(.close)
            case "=": break
            default: if !c.isWhitespace { throw Problem.unknown(String(c)) }
            }
        }
        try finish()
        guard !found.isEmpty else { throw Problem.unfinished }
        return found
    }

    private struct Parser {
        let tokens: [Token]
        var at = 0
        private var next: Token? { at < tokens.count ? tokens[at] : nil }
        init(tokens: [Token]) { self.tokens = tokens }

        mutating func sum(depth: Int) throws -> Decimal {
            guard depth < 60 else { throw Problem.tooLarge }
            var total = try product(depth).value
            while let sign = next, sign == .plus || sign == .minus {
                at += 1
                let (value, isShare) = try product(depth)
                // "+ 10%" means ten percent of what comes before it.
                let part = isShare ? try calculate(total, value, NSDecimalMultiply) : value
                total = try calculate(total, part, sign == .plus ? NSDecimalAdd : NSDecimalSubtract)
            }
            return total
        }

        /// `isShare` when it is nothing but a figure with a percent sign.
        private mutating func product(_ depth: Int) throws -> (value: Decimal, isShare: Bool) {
            var (value, isShare) = try signed(depth)
            while let next {
                if next == .times || next == .divide { at += 1 } else if next != .open { break } // 2(3) is 2 × 3
                let by = try signed(depth).value
                if next == .divide, by.isZero { throw Problem.zeroDivision }
                value = try calculate(value, by, next == .divide ? NSDecimalDivide : NSDecimalMultiply)
                isShare = false
            }
            return (value, isShare)
        }

        private mutating func signed(_ depth: Int) throws -> (value: Decimal, isShare: Bool) {
            var negative = false
            while let sign = next, sign == .minus || sign == .plus { if sign == .minus { negative.toggle() }; at += 1 }
            var value: Decimal
            switch next {
            case .number(let number): value = number; at += 1
            case .open:
                at += 1
                value = try sum(depth: depth + 1)
                // Brackets left open at the end are closed for the user.
                if next == .close { at += 1 } else if next != nil { throw Problem.unfinished }
            default: throw Problem.unfinished
            }
            var isShare = false
            while next == .percent { at += 1; value = try calculate(value, 100, NSDecimalDivide); isShare = true }
            return (negative ? -value : value, isShare)
        }

        private func calculate(_ a: Decimal, _ b: Decimal, _ work: (UnsafeMutablePointer<Decimal>, UnsafePointer<Decimal>, UnsafePointer<Decimal>, NSDecimalNumber.RoundingMode) -> NSDecimalNumber.CalculationError) throws -> Decimal {
            var result = Decimal(), a = a, b = b
            switch work(&result, &a, &b, .plain) {
            case .overflow: throw Problem.tooLarge
            case .divideByZero: throw Problem.zeroDivision
            // Too small to hold is as good as nothing.
            case .underflow: return 0
            default: return result
            }
        }
    }

    static func format(_ value: Decimal, locale: Locale) -> String {
        let size = abs(value)
        if size != 0, size >= Decimal(sign: .plus, exponent: 15, significand: 1) || size < Decimal(sign: .plus, exponent: -9, significand: 1) {
            return value.formatted(.number.notation(.scientific).precision(.significantDigits(1...8)).locale(locale))
        }
        // Below one the zeros after the mark say nothing, so they don't count as digits.
        if size != 0, size < 1 { return value.formatted(.number.precision(.significantDigits(1...12)).locale(locale)) }
        return value.formatted(.number.precision(.fractionLength(0...10)).locale(locale))
    }
    /// For the entry field: like `format`, but never in the scientific way, which can't be typed back in, and without separators,
    /// which would be read as a decimal mark once a digit is added or taken away.
    static func entry(_ value: Decimal, locale: Locale) -> String {
        let size = abs(value)
        let isSmall = size != 0 && size < 1, isExtreme = size != 0 && (size >= Decimal(sign: .plus, exponent: 15, significand: 1) || size < Decimal(sign: .plus, exponent: -9, significand: 1))
        let style = Decimal.FormatStyle.number.grouping(.never).locale(locale)
        return value.formatted(isExtreme ? style.precision(.fractionLength(0...38)) : isSmall ? style.precision(.significantDigits(1...12)) : style.precision(.fractionLength(0...10)))
    }
    /// Without separators and in Latin digits, for other apps.
    static func plain(_ value: Decimal) -> String { NSDecimalNumber(decimal: value).description(withLocale: Locale(identifier: "en_US_POSIX")) }
}
