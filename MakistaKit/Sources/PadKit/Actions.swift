import Foundation
import MakistaKit

public enum ActionKind: String, Codable, CaseIterable, Sendable {
    case none
    // Music and sound
    case playPause, nextTrack, previousTrack, volumeUp, volumeDown, mute
    // Screen
    case brightnessUp, brightnessDown, sleepDisplay, lockScreen
    case screenshotFull, screenshotArea, screenshotTools
    // Mac
    case missionControl, appWindows, showDesktop, spotlight
    // Editing
    case copy, paste, cut, undo, redo, selectAll
    // Tabs and windows
    case newTab, closeTab, nextTab, previousTab, back, forward, reload
    case minimize, fullScreen, lastApp
    // Open and custom
    case open, link, shortcut, typeText, runShortcut

    public enum Group: String, CaseIterable, Sendable { case sound, screen, mac, editing, tabs, custom }

    public var group: Group? {
        switch self {
        case .none: nil
        case .playPause, .nextTrack, .previousTrack, .volumeUp, .volumeDown, .mute: .sound
        case .brightnessUp, .brightnessDown, .sleepDisplay, .lockScreen,
             .screenshotFull, .screenshotArea, .screenshotTools: .screen
        case .missionControl, .appWindows, .showDesktop, .spotlight: .mac
        case .copy, .paste, .cut, .undo, .redo, .selectAll: .editing
        case .newTab, .closeTab, .nextTab, .previousTab, .back, .forward, .reload,
             .minimize, .fullScreen, .lastApp: .tabs
        case .open, .link, .shortcut, .typeText, .runShortcut: .custom
        }
    }
}

/// What a button or a drawn shape does.
public struct PadAction: Codable, Hashable, Sendable {
    public var kind: ActionKind
    /// Used by `.shortcut`.
    public var combo: KeyCombo?
    /// A path, a link, a text or a Shortcut's name, by kind.
    public var value: String

    public init(_ kind: ActionKind, combo: KeyCombo? = nil, value: String = "") {
        self.kind = kind
        self.combo = combo
        self.value = value
    }

    public static func key(_ code: UInt16, _ modifiers: UInt64 = 0) -> PadAction {
        PadAction(.shortcut, combo: .us(code, modifiers))
    }

    /// False while a detail the action needs is still missing.
    public var isComplete: Bool {
        switch kind {
        case .none: false
        case .shortcut: combo != nil
        case .open, .link, .typeText, .runShortcut: !value.isEmpty
        default: true
        }
    }
}

public enum SliderKind: String, Codable, CaseIterable, Sendable {
    case off, volume, brightness, keyboardBrightness, scroll, zoom
    case switchApps, switchTabs, switchDesktops, undoRedo, trackPosition, custom

    /// Follows the finger smoothly; the others fire once per step.
    public var isContinuous: Bool {
        switch self {
        case .volume, .brightness, .keyboardBrightness, .scroll, .trackPosition: true
        default: false
        }
    }
}

extension PadAction {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(c.read(.kind, .none), combo: c.read(.combo, nil), value: c.read(.value, ""))
    }
}
