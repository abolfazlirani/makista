import Carbon.HIToolbox
import MakistaKit

/// Finds the key that types a character on the user's keyboard. Apps match a shortcut by its character,
/// so on a French keyboard the key an American calls A would quit the app instead of selecting all.
@MainActor enum KeyboardKeys {
    typealias Map = [String: (code: UInt16, extra: UInt64)]
    private static var maps: (plain: Map, command: Map)?
    private static var isWatching = false

    static func resolve(_ combo: KeyCombo) -> KeyCombo {
        guard let character = combo.character else { return combo }
        let maps = current()
        let map = combo.modifiers & KeyCombo.command != 0 ? maps.command : maps.plain
        // The key that types + without Shift, where there is one, is what zooms there.
        if character == "=", combo.modifiers == KeyCombo.command, let plus = map["+"], plus.extra == 0 { return KeyCombo(plus.code, combo.modifiers) }
        guard let key = map[character] else { return combo }
        if key.extra & KeyCombo.option != 0, combo.modifiers == KeyCombo.command, character == "[" || character == "]" {
            return KeyCombo(UInt16(character == "[" ? kVK_LeftArrow : kVK_RightArrow), KeyCombo.command)
        }
        return KeyCombo(key.code, combo.modifiers | key.extra)
    }

    private static func current() -> (plain: Map, command: Map) {
        if let maps { return maps }
        if !isWatching {
            isWatching = true
            DistributedNotificationCenter.default().addObserver(forName: .init(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { maps = nil }
            }
        }
        let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue()
        let made = (source.map { map(of: $0, command: false) } ?? [:], source.map { map(of: $0, command: true) } ?? [:])
        maps = made
        return made
    }

    static func map(of source: TISInputSource, command: Bool) -> Map {
        guard let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return [:] }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        let keypad: Set<UInt16> = [65, 67, 69, 71, 75, 76, 78, 81, 82, 83, 84, 85, 86, 87, 88, 89, 91, 92]
        var map: Map = [:]
        data.withUnsafeBytes { bytes in
            guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return }
            for (carbon, extra) in [(0, 0), (shiftKey, KeyCombo.shift), (optionKey, KeyCombo.option), (shiftKey | optionKey, KeyCombo.shift | KeyCombo.option)] {
                let state = UInt32((carbon | (command ? cmdKey : 0)) >> 8) & 0xFF
                for code in UInt16(0)..<127 where !keypad.contains(code) {
                    var dead: UInt32 = 0, length = 0, units = [UniChar](repeating: 0, count: 4)
                    guard UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), state, UInt32(LMGetKbdType()),
                                         OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &length, &units) == noErr, length > 0 else { continue }
                    let text = String(utf16CodeUnits: units, count: length)
                    if map[text] == nil { map[text] = (code, extra) }
                }
            }
        }
        return map
    }
}
