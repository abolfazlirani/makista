import Foundation

/// The bytes for waking a computer, and for telling from an answer that it is awake.
public enum Wake {
    /// Digits of any keyboard as 0 to 9.
    public static func latin(_ text: String) -> String {
        String(text.map { c in if !c.isASCII, c.isNumber, let n = c.wholeNumberValue, (0...9).contains(n) { Character(String(n)) } else { c } })
    }

    /// Six bytes from "02:00:5E:10:0A:BC" in any usual spelling, or nil.
    public static func hardwareAddress(_ text: String) -> [UInt8]? {
        let trimmed = latin(text).trimmingCharacters(in: .whitespacesAndNewlines), separators: Set<Character> = [":", "-", ".", " "]
        guard trimmed.allSatisfy({ $0.isASCII && ($0.isHexDigit || separators.contains($0)) }) else { return nil }
        var digits = ""
        for part in trimmed.split(whereSeparator: { separators.contains($0) }) {
            // "0:5:9a:…" is how macOS itself writes a leading zero away.
            digits += part.count == 1 ? "0" + part : String(part)
        }
        guard digits.count == 12 else { return nil }
        let all = Array(digits), bytes = stride(from: 0, to: 12, by: 2).compactMap { UInt8(String(all[$0...$0 + 1]), radix: 16) }
        // All zeros and all ones are nobody's address.
        return bytes.count == 6 && Set(bytes) != [0] && Set(bytes) != [255] ? bytes : nil
    }

    /// Six times 0xFF, then the address sixteen times.
    public static func packet(_ address: [UInt8]) -> [UInt8] {
        [UInt8](repeating: 0xFF, count: 6) + (0..<16).flatMap { _ in address }
    }

    /// Asks a Windows computer's Remote Desktop to begin. It is the first message of the protocol and signs in to nothing.
    public static let remoteDesktopQuestion: [UInt8] = [3, 0, 0, 19, 14, 0xE0, 0, 0, 0, 0, 0, 1, 0, 8, 0, 11, 0, 0, 0]
    /// A confirmation of that first message. Nil while too little has come to say.
    public static func isRemoteDesktop(_ answer: [UInt8]) -> Bool? {
        if let first = answer.first, first != 3 { return false }
        return answer.count < 6 ? nil : answer[5] & 0xF0 == 0xD0
    }
    /// An SSH server introduces itself.
    public static func isSSH(_ answer: [UInt8]) -> Bool? {
        let name = Array("SSH-".utf8)
        return answer.count < name.count ? (name.starts(with: answer) ? nil : false) : answer.starts(with: name)
    }
}
