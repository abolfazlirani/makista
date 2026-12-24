import Foundation

/// A key with its modifiers. `modifiers` uses the CGEventFlags raw bits.
public struct KeyCombo: Codable, Hashable, Sendable {
    public var keyCode: UInt16
    public var modifiers: UInt64
    /// What the key should type, when the shortcut is known by its character. The key itself is then found on
    /// the user's own keyboard. Nil for keys the user recorded and for keys such as arrows.
    public var character: String?

    public static let command: UInt64 = 0x100000
    public static let shift: UInt64 = 0x20000
    public static let option: UInt64 = 0x80000
    public static let control: UInt64 = 0x40000
    public static let function: UInt64 = 0x800000

    public init(_ keyCode: UInt16, _ modifiers: UInt64 = 0, character: String? = nil) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.character = character
    }

    /// A shortcut written with the key positions of a US keyboard, meant by its character.
    public static func us(_ keyCode: UInt16, _ modifiers: UInt64 = 0) -> KeyCombo {
        KeyCombo(keyCode, modifiers, character: usCharacters[keyCode])
    }

    private static let usCharacters: [UInt16: String] = {
        let rows: [(UInt16, String)] = [(0, "asdfhgzxcv"), (11, "bqweryt123465=97-80]ou[ip"), (37, "lj'k;\\,/nm."), (50, "`")]
        return Dictionary(uniqueKeysWithValues: rows.flatMap { start, keys in keys.enumerated().map { (start + UInt16($0.offset), String($0.element)) } })
    }()

    /// Arrows, F-keys and the like, whose events macOS marks as function keys.
    public var isFunctionKey: Bool { Self.functionKeys.contains(keyCode) }
    public var isArrow: Bool { (123...126).contains(keyCode) }
    private static let functionKeys: Set<UInt16> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
                                                    114, 115, 116, 117, 119, 121, 123, 124, 125, 126]
}
