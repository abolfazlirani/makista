import AppKit
import MakistaKit

/// Brightness of the built-in display. Apple offers no public call for it.
enum DisplayBrightness {
    private static let lib = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let read = dlsym(lib, "DisplayServicesGetBrightness").map {
        unsafeBitCast($0, to: (@convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32).self) }
    private static let write = dlsym(lib, "DisplayServicesSetBrightness").map {
        unsafeBitCast($0, to: (@convention(c) (CGDirectDisplayID, Float) -> Int32).self) }

    private static var display: CGDirectDisplayID {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8), n: UInt32 = 0
        CGGetOnlineDisplayList(8, &ids, &n)
        return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
    }

    static var level: Double? {
        get { var v: Float = 0; return read?(display, &v) == 0 ? Double(v) : nil }
        set { if let newValue { _ = write?(display, Float(min(max(newValue, 0), 1))) } }
    }
}

/// The keyboard's backlight.
enum KeyboardLight {
    private static let client: NSObject? = {
        guard dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW) != nil,
              let type = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else { return nil }
        return type.init()
    }()
    private static let keyboard: UInt64? =
        (client?.perform(Selector(("copyKeyboardBacklightIDs")))?.takeRetainedValue() as? [NSNumber])?.first?.uint64Value

    static var level: Double? {
        get {
            let sel = Selector(("brightnessForKeyboard:"))
            guard let client, let keyboard, client.responds(to: sel) else { return nil }
            let f = unsafeBitCast(client.method(for: sel), to: (@convention(c) (AnyObject, Selector, UInt64) -> Float).self)
            return Double(f(client, sel, keyboard))
        }
        set {
            let sel = Selector(("setBrightness:forKeyboard:"))
            guard let newValue, let client, let keyboard, client.responds(to: sel) else { return }
            let f = unsafeBitCast(client.method(for: sel), to: (@convention(c) (AnyObject, Selector, Float, UInt64) -> Bool).self)
            _ = f(client, sel, Float(min(max(newValue, 0), 1)), keyboard)
        }
    }
}

/// Taps felt in the trackpad.
@MainActor enum Haptic {
    private typealias Create = @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
    private typealias Open = @convention(c) (CFTypeRef, UInt32) -> Int32
    private typealias Actuate = @convention(c) (CFTypeRef, Int32, UInt32, Float, Float) -> Int32
    private static let lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)
    private static let create = dlsym(lib, "MTActuatorCreateFromDeviceID").map { unsafeBitCast($0, to: Create.self) }
    private static let open = dlsym(lib, "MTActuatorOpen").map { unsafeBitCast($0, to: Open.self) }
    private static let actuate = dlsym(lib, "MTActuatorActuate").map { unsafeBitCast($0, to: Actuate.self) }
    private static var actuators: [CFTypeRef] = []

    static func prepare() {
        guard let create, let open else { return }
        actuators = TouchReader.shared.deviceIDs.compactMap { id in
            guard let a = create(id)?.takeRetainedValue(), open(a, 0) == 0 else { return nil }
            return a
        }
    }

    /// True when the trackpad's motor took the request.
    @discardableResult static func tick(_ strength: Haptics) -> Bool {
        guard strength != .off else { return false }
        var done = false
        if let actuate { for a in actuators where actuate(a, strength == .strong ? 6 : 4, 0, 0, 0) == 0 { done = true } }
        if !done { NSHapticFeedbackManager.defaultPerformer.perform(strength == .strong ? .levelChange : .alignment, performanceTime: .now) }
        return done
    }
}

/// Sends keys and media keys, marked so Makista's own tap lets them through.
enum KeySender {
    // A private source keeps the hold key, which is physically down, out of what is sent.
    private static let source = CGEventSource(stateID: .privateState)

    @MainActor static func press(_ wanted: KeyCombo) {
        let combo = KeyboardKeys.resolve(wanted)
        var flags = combo.modifiers
        // macOS marks these keys so, and its own shortcuts look for the marks.
        if combo.isFunctionKey { flags |= KeyCombo.function }
        if combo.isArrow { flags |= 0x200000 }
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: combo.keyCode, keyDown: down) else { return }
            e.flags = CGEventFlags(rawValue: flags)
            send(e)
        }
    }

    static func type(_ text: String) {
        for character in text {
            let units = Array(String(character).utf16)
            for down in [true, false] {
                guard let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { return }
                e.flags = []
                e.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                send(e)
            }
        }
    }

    /// `key` is an NX_KEYTYPE code.
    static func media(_ key: Int) {
        for down in [true, false] {
            let phase = down ? 0xA : 0xB
            let e = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(phase << 8)),
                                       timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: key << 16 | phase << 8, data2: -1)
            if let e = e?.cgEvent { send(e) }
        }
    }

    static func scroll(_ pixels: Int32) {
        guard let e = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 1, wheel1: pixels, wheel2: 0, wheel3: 0) else { return }
        e.flags = []
        send(e)
    }

    private static func send(_ e: CGEvent) {
        e.setIntegerValueField(.eventSourceUserData, value: EventTap.ownEvent)
        e.post(tap: .cgSessionEventTap)
    }
}

/// The user's own keys for macOS features, as set in System Settings.
enum SystemHotKey: Int32 {
    case screenshotFull = 28, screenshotArea = 30, screenshotTools = 184
    case missionControl = 32, appWindows = 33, showDesktop = 36
    case spotlight = 64, desktopLeft = 79, desktopRight = 81

    private static let handle = UnsafeMutableRawPointer(bitPattern: -2)
    var combo: KeyCombo? {
        typealias Get = @convention(c) (Int32, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt32>) -> Int32
        typealias Enabled = @convention(c) (Int32) -> Bool
        guard let g = dlsym(Self.handle, "CGSGetSymbolicHotKeyValue"), let e = dlsym(Self.handle, "CGSIsSymbolicHotKeyEnabled"),
              unsafeBitCast(e, to: Enabled.self)(rawValue) else { return nil }
        var character: UInt16 = 0, key: UInt16 = 0, flags: UInt32 = 0
        guard unsafeBitCast(g, to: Get.self)(rawValue, &character, &key, &flags) == 0, key != 0xFFFF else { return nil }
        return KeyCombo(key, UInt64(flags))
    }
}
