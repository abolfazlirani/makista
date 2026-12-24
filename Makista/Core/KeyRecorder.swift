import Carbon.HIToolbox
import MakistaKit
import SwiftUI

/// Records a key press as a shortcut.
struct KeyRecorder: View {
    @Binding var combo: KeyCombo?
    @State private var monitor: Any?

    var body: some View {
        Button { monitor == nil ? start() : stop() } label: {
            Text(monitor != nil ? t("Press the keys…", "کلیدها را بزنید…") : combo?.label ?? t("Record", "ضبط"))
                .frame(minWidth: 90)
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let f = event.modifierFlags
            var m: UInt64 = 0
            if f.contains(.command) { m |= KeyCombo.command }
            if f.contains(.shift) { m |= KeyCombo.shift }
            if f.contains(.option) { m |= KeyCombo.option }
            if f.contains(.control) { m |= KeyCombo.control }
            var pressed = KeyCombo(event.keyCode, m)
            if f.contains(.function), !pressed.isFunctionKey { pressed.modifiers |= KeyCombo.function }
            combo = pressed
            stop()
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

extension KeyCombo {
    var label: String {
        var s = modifiers & Self.function != 0 && !isFunctionKey ? "fn " : ""
        if modifiers & Self.control != 0 { s += "⌃" }
        if modifiers & Self.option != 0 { s += "⌥" }
        if modifiers & Self.shift != 0 { s += "⇧" }
        if modifiers & Self.command != 0 { s += "⌘" }
        s += character?.uppercased() ?? Self.name(of: keyCode)
        #if !APPSTORE
        s = "\u{2066}" + s + "\u{2069}"
        #endif
        return s
    }

    private static let special: [Int: String] = [
        kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫", kVK_Escape: "⎋", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘",
        kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5",
        kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    /// The key's letter on a Latin layout, so ⌘C reads the same while typing Persian.
    static func name(of code: UInt16) -> String {
        if let s = special[Int(code)] { return s }
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "#\(code)" }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0, chars = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes {
            UCKeyTranslate($0.bindMemory(to: UCKeyboardLayout.self).baseAddress!, code, UInt16(kUCKeyActionDisplay), 0,
                           UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &length, &chars)
        }
        guard status == noErr, length > 0 else { return "#\(code)" }
        return String(utf16CodeUnits: chars, count: length).uppercased()
    }
}
