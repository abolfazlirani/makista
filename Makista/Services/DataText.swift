import CoreImage
import CoreImage.CIFilterBuiltins
import CryptoKit
import Foundation

/// Everything Text Tools can do. Each works on the whole text and leaves the original alone.
enum TextTool: String, CaseIterable, Codable, Identifiable, Sendable {
    case upper, lower, titleCase, sentence, camel, snake, kebab
    case trim, collapse, dropEmpty, dropDuplicates, join
    case sortUp, sortDown, reverse
    case base64, unbase64, percent, unpercent, html, unhtml
    case jsonPretty, jsonCompact
    #if !APPSTORE
    case persianDigits, latinDigits, persianLetters
    #endif
    case md5, sha1, sha256, sha512
    var id: Self { self }

    #if APPSTORE
    enum Group: CaseIterable { case letters, clean, sort, encode, json, hash }
    #else
    enum Group: CaseIterable { case letters, clean, sort, encode, json, persian, hash }
    #endif
    var group: Group {
        switch self {
        case .upper, .lower, .titleCase, .sentence, .camel, .snake, .kebab: .letters
        case .trim, .collapse, .dropEmpty, .dropDuplicates, .join: .clean
        case .sortUp, .sortDown, .reverse: .sort
        case .base64, .unbase64, .percent, .unpercent, .html, .unhtml: .encode
        case .jsonPretty, .jsonCompact: .json
        #if !APPSTORE
        case .persianDigits, .latinDigits, .persianLetters: .persian
        #endif
        case .md5, .sha1, .sha256, .sha512: .hash
        }
    }

    func apply(_ text: String) throws -> String {
        switch self {
        case .upper: return text.uppercased()
        case .lower: return text.lowercased()
        case .titleCase: return text.capitalized
        case .sentence: return Self.sentences(text)
        case .camel:
            let w = Self.words(text)
            return w.enumerated().map { $0 == 0 ? $1 : $1.prefix(1).uppercased() + $1.dropFirst() }.joined()
        case .snake: return Self.words(text).joined(separator: "_")
        case .kebab: return Self.words(text).joined(separator: "-")
        case .trim: return Self.lines(text).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        case .collapse: return Self.lines(text).map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }.joined(separator: "\n")
        case .dropEmpty: return Self.lines(text).filter { !$0.allSatisfy(\.isWhitespace) }.joined(separator: "\n")
        case .dropDuplicates: var seen = Set<String>(); return Self.lines(text).filter { seen.insert($0).inserted }.joined(separator: "\n")
        case .join: return Self.lines(text).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
        case .sortUp: return Self.lines(text).sorted { $0.localizedStandardCompare($1) == .orderedAscending }.joined(separator: "\n")
        case .sortDown: return Self.lines(text).sorted { $0.localizedStandardCompare($1) == .orderedDescending }.joined(separator: "\n")
        case .reverse: return Self.lines(text).reversed().joined(separator: "\n")
        case .base64: return Data(text.utf8).base64EncodedString()
        case .unbase64:
            // Accepts the web-safe alphabet and missing padding too.
            var clean = text.filter { !$0.isWhitespace }.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            while clean.count % 4 != 0 { clean += "=" }
            guard let data = Data(base64Encoded: clean), let result = String(data: data, encoding: .utf8) else { throw DataProblem.notEncoded }
            return result
        case .percent:
            return text.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")) ?? text
        case .unpercent:
            guard let result = text.removingPercentEncoding else { throw DataProblem.notEncoded }
            return result
        case .html: return Self.escapes.reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
        case .unhtml: return Self.unescape(text)
        case .jsonPretty: return try JSONText.format(text, compact: false)
        case .jsonCompact: return try JSONText.format(text, compact: true)
        #if !APPSTORE
        case .persianDigits: return Self.digits(text, base: 0x06F0)
        case .latinDigits: return Self.digits(text, base: 0x30)
        case .persianLetters: return text.replacingOccurrences(of: "ي", with: "ی").replacingOccurrences(of: "ى", with: "ی").replacingOccurrences(of: "ك", with: "ک")
        #endif
        case .md5: return Self.hex(Insecure.MD5.hash(data: Data(text.utf8)))
        case .sha1: return Self.hex(Insecure.SHA1.hash(data: Data(text.utf8)))
        case .sha256: return Self.hex(SHA256.hash(data: Data(text.utf8)))
        case .sha512: return Self.hex(SHA512.hash(data: Data(text.utf8)))
        }
    }

    static func counts(_ text: String) -> (characters: Int, words: Int, lines: Int) {
        var words = 0
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in words += 1 }
        return (text.count, words, text.isEmpty ? 0 : lines(text).count)
    }

    // Swift counts "\r\n" as one character, so all line endings are covered.
    private static func lines(_ text: String) -> [String] { text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init) }
    private static func hex<D: Sequence>(_ digest: D) -> String where D.Element == UInt8 { digest.map { String(format: "%02x", $0) }.joined() }

    private static func words(_ text: String) -> [String] {
        var all: [String] = [], word = "", last: Character?
        for c in text {
            if c.isLetter || c.isNumber {
                if c.isUppercase, let last, last.isLowercase || last.isNumber, !word.isEmpty { all.append(word); word = "" }
                word.append(c)
            } else if !word.isEmpty, c != "'", c != "’" { all.append(word); word = "" }
            last = c
        }
        if !word.isEmpty { all.append(word) }
        return all.map { $0.lowercased() }
    }

    private static func sentences(_ text: String) -> String {
        var result = "", starts = true
        for c in text.lowercased() {
            if starts, c.isLetter { result += String(c).uppercased(); starts = false } else { result.append(c) }
            if Typed.stops.contains(c) { starts = true } else if c.isNumber { starts = false }
        }
        return result
    }

    #if !APPSTORE
    private static func digits(_ text: String, base: UInt32) -> String {
        var result = String.UnicodeScalarView()
        for s in text.unicodeScalars {
            let v = s.value
            let digit: UInt32? = (0x30...0x39).contains(v) ? v - 0x30 : (0x06F0...0x06F9).contains(v) ? v - 0x06F0 : (0x0660...0x0669).contains(v) ? v - 0x0660 : nil
            result.append(digit.flatMap { Unicode.Scalar(base + $0) } ?? s)
        }
        return String(result)
    }
    #endif

    // "&" goes first, so what the others add isn't escaped again.
    private static let escapes = [("&", "&amp;"), ("<", "&lt;"), (">", "&gt;"), ("\"", "&quot;"), ("'", "&#39;")]

    private static func unescape(_ text: String) -> String {
        let names = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}", "zwnj": "\u{200C}", "copy": "©", "hellip": "…", "mdash": "—", "ndash": "–", "laquo": "«", "raquo": "»"]
        var result = "", rest = Substring(text)
        while let start = rest.firstIndex(of: "&") {
            result += rest[..<start]
            rest = rest[start...]
            guard let end = rest.prefix(12).firstIndex(of: ";") else { result += "&"; rest = rest.dropFirst(); continue }
            let name = rest[rest.index(after: start)..<end]
            let code: UInt32? = name.hasPrefix("#x") || name.hasPrefix("#X") ? UInt32(name.dropFirst(2), radix: 16) : name.hasPrefix("#") ? UInt32(name.dropFirst()) : nil
            if let plain = names[String(name)] ?? code.flatMap(Unicode.Scalar.init).map({ String(Character($0)) }) {
                result += plain
                rest = rest[rest.index(after: end)...]
            } else { result += "&"; rest = rest.dropFirst() }
        }
        return result + rest
    }
}

extension TextTool {
    @MainActor var title: String {
        switch self {
        case .upper: t("UPPERCASE", "حروف بزرگ")
        case .lower: t("lowercase", "حروف کوچک")
        case .titleCase: t("Title Case", "حرف اول هر کلمه بزرگ")
        case .sentence: t("Sentence case", "حرف اول جمله بزرگ")
        case .camel: t("camelCase", "به شکل camelCase")
        case .snake: t("snake_case", "به شکل snake_case")
        case .kebab: t("kebab-case", "به شکل kebab-case")
        case .trim: t("Trim Spaces", "حذف فاصله‌های دو سر")
        case .collapse: t("Single Spaces", "یکی کردن فاصله‌ها")
        case .dropEmpty: t("Remove Empty Lines", "حذف خط‌های خالی")
        case .dropDuplicates: t("Remove Duplicate Lines", "حذف خط‌های تکراری")
        case .join: t("Join Lines", "یکی کردن خط‌ها")
        case .sortUp: t("Sort Lines Up", "مرتب‌سازی صعودی خط‌ها")
        case .sortDown: t("Sort Lines Down", "مرتب‌سازی نزولی خط‌ها")
        case .reverse: t("Reverse Lines", "وارونه کردن ترتیب خط‌ها")
        case .base64: t("Encode Base64", "کدگذاری Base64")
        case .unbase64: t("Decode Base64", "کدگشایی Base64")
        case .percent: t("Encode for a Link", "کدگذاری برای لینک")
        case .unpercent: t("Decode from a Link", "کدگشایی از لینک")
        case .html: t("Escape HTML", "تبدیل نویسه‌ها برای HTML")
        case .unhtml: t("Unescape HTML", "برگرداندن نویسه‌های HTML")
        case .jsonPretty: t("Format JSON", "مرتب کردن JSON")
        case .jsonCompact: t("Compact JSON", "فشرده کردن JSON")
        #if !APPSTORE
        case .persianDigits: t("Persian Digits", "رقم‌های فارسی")
        case .latinDigits: t("Latin Digits", "رقم‌های لاتین")
        case .persianLetters: t("Fix Persian Letters", "اصلاح «ی» و «ک» عربی")
        #endif
        case .md5: "MD5"
        case .sha1: "SHA-1"
        case .sha256: "SHA-256"
        case .sha512: "SHA-512"
        }
    }
}

extension TextTool.Group {
    @MainActor var title: String {
        switch self {
        case .letters: t("Letter Case", "بزرگی و کوچکی حروف")
        case .clean: t("Clean Up", "پاک‌سازی")
        case .sort: t("Order", "ترتیب")
        case .encode: t("Encode and Decode", "کدگذاری و کدگشایی")
        case .json: "JSON"
        #if !APPSTORE
        case .persian: t("Persian", "فارسی")
        #endif
        case .hash: t("Fingerprints", "اثر انگشت متن")
        }
    }
}

/// Lays JSON out again without touching its numbers, texts or the order of its keys.
enum JSONText {
    static func format(_ text: String, compact: Bool, indent: String = "  ") throws -> String {
        let data = Data(text.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
        guard (try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) != nil else { throw DataProblem.notJSON }
        var out: [UInt8] = [], depth = 0, inText = false, escaped = false
        let bytes = [UInt8](data), step = [UInt8](indent.utf8)
        func isSpace(_ b: UInt8) -> Bool { b == 0x20 || b == 0x0A || b == 0x0D || b == 0x09 }
        func newLine() { out.append(0x0A); for _ in 0..<depth { out += step } }
        for (i, b) in bytes.enumerated() {
            if inText {
                out.append(b)
                if escaped { escaped = false } else if b == UInt8(ascii: "\\") { escaped = true } else if b == UInt8(ascii: "\"") { inText = false }
                continue
            }
            if isSpace(b) { continue }
            if compact { if b == UInt8(ascii: "\"") { inText = true }; out.append(b); continue }
            switch b {
            case UInt8(ascii: "\""): inText = true; out.append(b)
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                out.append(b)
                let next = bytes[(i + 1)...].first { !isSpace($0) }
                if next != UInt8(ascii: "}"), next != UInt8(ascii: "]") { depth += 1; newLine() } else { depth += 1 }
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                depth -= 1
                if let last = out.last, last != UInt8(ascii: "{"), last != UInt8(ascii: "[") { newLine() }
                out.append(b)
            case UInt8(ascii: ","): out.append(b); newLine()
            case UInt8(ascii: ":"): out.append(b); out.append(0x20)
            default: out.append(b)
            }
        }
        return String(decoding: out, as: UTF8.self)
    }
}

struct QRStyle: Codable, Equatable, Sendable {
    /// How much of the code may be damaged and still scan: about 7, 15, 25 and 30 percent.
    enum Correction: String, Codable, CaseIterable, Sendable { case low = "L", medium = "M", quarter = "Q", high = "H" }
    var correction = Correction.medium
    /// Empty squares around the code. Scanners expect four.
    var margin = 4
    /// Pixels across, at least; the image is a whole number of pixels per square so it stays sharp.
    var pixels = 1024
}

enum QRCode {
    static func image(_ text: String, style: QRStyle = QRStyle()) throws -> CGImage {
        guard !text.isEmpty else { throw DataProblem.nothingChosen }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = style.correction.rawValue
        guard let code = filter.outputImage, let small = CIContext(options: [.useSoftwareRenderer: true]).createCGImage(code, from: code.extent) else { throw DataProblem.tooLong }
        // Core Image leaves one empty square on each side.
        let margin = min(max(style.margin, 0), 20) - 1
        let squares = small.width + 2 * margin
        let scale = max(1, (style.pixels + squares - 1) / squares), side = squares * scale
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw DataProblem.tooLong }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        context.interpolationQuality = .none
        context.draw(small, in: CGRect(x: margin * scale, y: margin * scale, width: small.width * scale, height: small.height * scale))
        guard let image = context.makeImage() else { throw DataProblem.tooLong }
        return image
    }
}
