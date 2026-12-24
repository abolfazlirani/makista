import Carbon.HIToolbox
import MakistaKit

/// The shortcuts for windows. macOS delivers them; no key is watched.
@MainActor final class WindowHotKeys {
    static let shared = WindowHotKeys()
    private nonisolated static let mark: OSType = 0x4D6B576E // "MkWn"
    private var keys: [EventHotKeyRef] = []
    private var actions: [UInt32: () -> Void] = [:]
    private var wanted: [(KeyCombo, () -> Void)] = []
    private var handler: EventHandlerRef?
    private var layouts: NSObjectProtocol?
    private(set) var refused: Set<KeyCombo> = []
    var onChange: () -> Void = {}

    /// While a shortcut is being recorded, none of them may answer instead.
    var isPaused = false { didSet { if isPaused != oldValue { register() } } }

    func set(_ new: [(KeyCombo, () -> Void)]) {
        let isSame = new.map(\.0) == wanted.map(\.0)
        wanted = new
        if isSame { number() } else { register() }
    }

    private func number() { actions = Dictionary(uniqueKeysWithValues: wanted.enumerated().map { (UInt32($0.offset + 1), $0.element.1) }) }

    private func register() {
        keys.forEach { UnregisterEventHotKey($0) }
        keys = []; refused = []; actions = [:]
        guard !wanted.isEmpty, !isPaused else { return }
        install()
        number()
        for (i, (combo, _)) in wanted.enumerated() {
            let key = KeyboardKeys.resolve(combo)
            var made: EventHotKeyRef?
            let id = EventHotKeyID(signature: Self.mark, id: UInt32(i + 1))
            if DockHotKeys.isUsable(key), RegisterEventHotKey(UInt32(key.keyCode), DockHotKeys.carbon(key.modifiers), id, GetEventDispatcherTarget(), 0, &made) == noErr, let made { keys.append(made) }
            else { refused.insert(combo) }
        }
    }

    private func install() {
        if layouts == nil {
            // On another keyboard the same letters lie elsewhere. The table of keys renews itself on the same notice.
            layouts = DistributedNotificationCenter.default().addObserver(forName: .init(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main) { _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { WindowHotKeys.shared.register(); WindowHotKeys.shared.onChange() } }
            }
        }
        guard handler == nil else { return }
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == WindowHotKeys.mark else { return OSStatus(eventNotHandledErr) }
            let number = id.id
            return MainActor.assumeIsolated {
                guard let act = WindowHotKeys.shared.actions[number] else { return OSStatus(eventNotHandledErr) }
                act()
                return noErr
            }
        }, 1, &kind, nil, &handler)
    }
}
