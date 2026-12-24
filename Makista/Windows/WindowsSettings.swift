import CoreGraphics
import Foundation
import MakistaKit

enum WindowRepeat: String, Codable, CaseIterable, Sendable { case sizes, displays, both, nothing }
enum WindowCrossing: String, Codable, CaseIterable, Sendable { case share, size }
enum WindowShare: String, Codable, CaseIterable, Sendable {
    case twoThirds, third, quarter, threeQuarters
    var value: Double { switch self { case .twoThirds: 2 / 3; case .third: 1 / 3; case .quarter: 1 / 4; case .threeQuarters: 3 / 4 } }
}

/// A key held during a drag.
enum WindowDragKey: String, Codable, CaseIterable, Sendable {
    case none, shift, control, option, command
    var mask: UInt64 { switch self { case .none: 0; case .shift: KeyCombo.shift; case .control: KeyCombo.control; case .option: KeyCombo.option; case .command: KeyCombo.command } }
    func isHeld(_ flags: UInt64) -> Bool { self != .none && flags & mask != 0 }
}

/// Everything a shortcut can start. Layouts and zones carry their own shortcut.
enum WindowCommand: Hashable, Sendable {
    case place(WindowPlace), grid, companion, refit
    var key: String { switch self { case .place(let p): p.rawValue; case .grid: "grid"; case .companion: "companion"; case .refit: "refit" } }

    static let usual: [String: KeyCombo] = {
        let c = KeyCombo.control | KeyCombo.option
        let places: [(WindowPlace, KeyCombo)] = [
            (.leftHalf, KeyCombo(123, c)), (.rightHalf, KeyCombo(124, c)), (.topHalf, KeyCombo(126, c)), (.bottomHalf, KeyCombo(125, c)),
            (.topLeft, .us(32, c)), (.topRight, .us(34, c)), (.bottomLeft, .us(38, c)), (.bottomRight, .us(40, c)),
            (.firstThird, .us(2, c)), (.centerThird, .us(3, c)), (.lastThird, .us(5, c)),
            (.firstTwoThirds, .us(14, c)), (.centerTwoThirds, .us(15, c)), (.lastTwoThirds, .us(17, c)),
            (.maximize, KeyCombo(36, c)), (.maximizeHeight, KeyCombo(126, c | KeyCombo.shift)), (.larger, .us(24, c)), (.smaller, .us(27, c)),
            (.center, .us(8, c)), (.restore, KeyCombo(51, c)),
            (.nextDisplay, KeyCombo(124, c | KeyCombo.command)), (.previousDisplay, KeyCombo(123, c | KeyCombo.command)),
        ]
        var all = Dictionary(uniqueKeysWithValues: places.map { ($0.0.rawValue, $0.1) })
        all[WindowCommand.grid.key] = KeyCombo(49, c)
        all[WindowCommand.companion.key] = .us(11, c)
        all[WindowCommand.refit.key] = .us(45, c)
        return all
    }()
}

/// A part of the screen the user drew, 0...1 from the top left corner.
struct WindowZone: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name = ""
    var x = 0.0, y = 0.0, width = 0.5, height = 1.0
    var shortcut: KeyCombo?
    /// The displays it belongs to. Empty for all of them.
    var displays: [String] = []

    static let smallest = 0.05
    var unit: CGRect {
        get { CGRect(x: x, y: y, width: width, height: height) }
        set {
            width = min(max(newValue.width, Self.smallest), 1); height = min(max(newValue.height, Self.smallest), 1)
            x = min(max(newValue.minX, 0), 1 - width); y = min(max(newValue.minY, 0), 1 - height)
        }
    }
    func isOn(_ display: String) -> Bool { displays.isEmpty || displays.contains(display) }
}

/// One window of a saved layout.
struct WindowSeat: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var bundleID = ""
    var app = ""
    var title = ""
    /// 0...1 of the room on its display.
    var x = 0.0, y = 0.0, width = 1.0, height = 1.0
    var display = ""
    var displayName = ""
    var unit: CGRect {
        get { CGRect(x: x, y: y, width: width, height: height) }
        set { x = newValue.minX; y = newValue.minY; width = newValue.width; height = newValue.height }
    }
}

struct WindowLayout: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name = ""
    var shortcut: KeyCombo?
    var seats: [WindowSeat] = []
    /// The one display it was saved for. Nil for all of them.
    var display: String?
    var returnsWithDisplay = false
    var matchesTitles = true
}

struct WindowException: Codable, Equatable, Identifiable, Sendable {
    var bundleID = ""
    var name = ""
    var shortcuts = true
    var dragging = true
    var id: String { bundleID }
}

struct WindowEdges: Codable, Equatable, Sendable {
    var isOn = true
    var landscape: [String: WindowTarget] = WindowEdges.usual(portrait: false)
    var portrait: [String: WindowTarget] = WindowEdges.usual(portrait: true)
    /// Points from the edge at which a place is offered, and how far a corner reaches along it.
    var depth = 10.0
    var corner = 90.0
    var betweenDisplays = true
    /// Held to drag without snapping, held to snap at all, and held to see the user's own zones.
    var skipKey = WindowDragKey.command
    var neededKey = WindowDragKey.none
    var zoneKey = WindowDragKey.shift
    var haptics = true

    static func usual(portrait: Bool) -> [String: WindowTarget] {
        let all: [WindowSpot: WindowPlace] = [.left: .leftHalf, .right: .rightHalf, .top: portrait ? .topHalf : .maximize, .bottom: .bottomHalf,
                                              .topLeft: .topLeft, .topRight: .topRight, .bottomLeft: .bottomLeft, .bottomRight: .bottomRight]
        return Dictionary(uniqueKeysWithValues: all.map { ($0.key.rawValue, WindowTarget.place($0.value)) })
    }
    func target(_ spot: WindowSpot, portrait isPortrait: Bool) -> WindowTarget { (isPortrait ? portrait : landscape)[spot.rawValue] ?? .none }
}

struct WindowPreviewLook: Codable, Equatable, Sendable {
    var isOn = true
    var showsName = true
    var opacity = 0.35
    var radius = 14.0
    /// Nil follows the Mac's accent color.
    var tint: SharedColor?
}

struct WindowMotion: Codable, Equatable, Sendable {
    var glides = true
    var duration = 0.25
    var followsReduceMotion = true
}

struct WindowGrab: Codable, Equatable, Sendable {
    enum Resize: String, Codable, CaseIterable, Sendable { case rightButton, withShift, off }
    enum Corner: String, Codable, CaseIterable, Sendable { case nearest, bottomRight }
    var isOn = false
    var modifiers: UInt64 = KeyCombo.control | KeyCombo.option
    var resize = Resize.rightButton
    var corner = Corner.nearest
    var raises = true
    var snaps = true

    static let keys: [UInt64] = [KeyCombo.control, KeyCombo.option, KeyCombo.shift, KeyCombo.command, KeyCombo.function]
    static let allKeys: UInt64 = keys.reduce(0, |)
}

struct WindowGaps: Codable, Equatable, Sendable {
    var between = 0.0
    var margins = WindowInsets()
    var whenMaximized = true
    var mainDisplayOnly = false
}

struct WindowSizes: Codable, Equatable, Sendable {
    var almostWidth = 0.9, almostHeight = 0.9
    var step = 30.0
    /// The least share of the screen "smaller" goes down to.
    var least = 0.25
}

/// One app that keeps a strip of its screen while other windows share the rest.
struct WindowCompanion: Codable, Equatable, Sendable {
    enum Side: String, Codable, CaseIterable, Sendable { case left, right }
    var isOn = false
    var bundleID = ""
    var name = ""
    var side = Side.right
    var width = 400.0
    /// Puts everything back in place when the app opens or a display comes or goes.
    var keepsFitting = true
    var isActive: Bool { isOn && !bundleID.isEmpty }
}

struct WindowGrid: Codable, Equatable, Sendable {
    var columns = 6, rows = 4
    var closesAfterPick = true
    var showsOnScreen = true
}

struct WindowSurroundings: Codable, Equatable, Sendable {
    enum DockRoom: String, Codable, CaseIterable, Sendable { case whenShown, always, never }
    /// Only ever set by a button that says so.
    var pausesMacTiling = false
    var dockRoom = DockRoom.whenShown
    var stageRoom = true
    var stageWidth = 190.0
    var showsInMenu = true
}

/// Everything about arranging windows.
struct WindowsSettings: Codable, Equatable {
    var enabled = false
    /// By `WindowCommand.key`. One that isn't here has no shortcut.
    var shortcuts = WindowCommand.usual
    var zones: [WindowZone] = []
    var layouts: [WindowLayout] = []

    var repeats = WindowRepeat.sizes
    /// The sizes that follow the half, in this order.
    var shares: [WindowShare] = [.twoThirds, .third]
    var cornerAxis = WindowCornerAxis.width
    var walksRow = false
    var maximizeAgainRestores = true
    var restoresOnDragAway = true
    var crossing = WindowCrossing.share
    var pointerFollows = false

    var edges = WindowEdges()
    var preview = WindowPreviewLook()
    var motion = WindowMotion()
    var grab = WindowGrab()
    var gaps = WindowGaps()
    var sizes = WindowSizes()
    var companion = WindowCompanion()
    var grid = WindowGrid()
    var exceptions: [WindowException] = []
    var surroundings = WindowSurroundings()

    func zone(_ id: UUID) -> WindowZone? { zones.first { $0.id == id } }
    func shortcut(_ command: WindowCommand) -> KeyCombo? { shortcuts[command.key] }
    func ignores(_ bundleID: String?, dragging: Bool) -> Bool { bundleID.map { id in exceptions.contains { $0.bundleID == id && (dragging ? $0.dragging : $0.shortcuts) } } ?? false }

    /// Being on, changing the Mac's own settings and holding back clicks stay the choice of whoever sits at this Mac, whatever a file says.
    func withSwitches(of now: WindowsSettings) -> WindowsSettings {
        var new = self
        new.enabled = now.enabled; new.surroundings.pausesMacTiling = now.surroundings.pausesMacTiling; new.grab.isOn = now.grab.isOn
        return new
    }

    /// Takes a zone out together with everything that points at it.
    mutating func removeZone(_ id: UUID) {
        zones.removeAll { $0.id == id }
        edges.landscape = edges.landscape.mapValues { $0 == .zone(id) ? .none : $0 }
        edges.portrait = edges.portrait.mapValues { $0 == .zone(id) ? .none : $0 }
    }

    /// Every shortcut with what it starts, in a fixed order.
    var allShortcuts: [(KeyCombo, WindowTrigger)] {
        var out: [(KeyCombo, WindowTrigger)] = []
        for command in WindowPlace.allCases.map(WindowCommand.place) + [.grid, .companion, .refit] { if let k = shortcut(command) { out.append((k, .command(command))) } }
        for zone in zones { if let k = zone.shortcut { out.append((k, .zone(zone.id))) } }
        for layout in layouts { if let k = layout.shortcut { out.append((k, .layout(layout.id))) } }
        return out
    }
}

enum WindowTrigger: Hashable, Sendable { case command(WindowCommand), zone(UUID), layout(UUID) }

// MARK: Reading settings of any age

/// Keeps a number read from a file inside what the page offers.
func clampWindow(_ v: Double, _ range: ClosedRange<Double>) -> Double { v.isFinite ? min(max(v, range.lowerBound), range.upperBound) : range.lowerBound }

private extension KeyedDecodingContainer {
    /// A table whose unreadable entries are left out.
    func readTable<T: Decodable>(_ key: Key, _ fallback: @autoclosure () -> [String: T]) -> [String: T] {
        (try? decodeIfPresent([String: Lossy<T>].self, forKey: key))?.compactMapValues(\.value) ?? fallback()
    }
}

extension WindowsSettings {
    static let depths = 1.0...40.0, corners = 20.0...300.0, opacities = 0.05...1.0, radii = 0.0...40.0, durations = 0.1...0.8
    static let gapRange = 0.0...60.0, marginRange = 0.0...200.0, almostRange = 0.5...0.99, steps = 5.0...200.0, leasts = 0.1...0.5
    static let companionWidths = 240.0...900.0, stageWidths = 60.0...300.0, columnRange = 4...12, rowRange = 3...8

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        enabled = c.read(.enabled, enabled)
        shortcuts = c.readTable(.shortcuts, shortcuts)
        var seen: Set<UUID> = []
        zones = c.readList(.zones, zones).filter { seen.insert($0.id).inserted }
        layouts = c.readList(.layouts, layouts).filter { seen.insert($0.id).inserted }
        repeats = c.read(.repeats, repeats)
        var shareSeen: Set<WindowShare> = []
        shares = c.readList(.shares, shares).filter { shareSeen.insert($0).inserted }
        cornerAxis = c.read(.cornerAxis, cornerAxis)
        walksRow = c.read(.walksRow, walksRow)
        maximizeAgainRestores = c.read(.maximizeAgainRestores, maximizeAgainRestores)
        restoresOnDragAway = c.read(.restoresOnDragAway, restoresOnDragAway)
        crossing = c.read(.crossing, crossing)
        pointerFollows = c.read(.pointerFollows, pointerFollows)
        edges = c.read(.edges, edges)
        preview = c.read(.preview, preview)
        motion = c.read(.motion, motion)
        grab = c.read(.grab, grab)
        gaps = c.read(.gaps, gaps)
        sizes = c.read(.sizes, sizes)
        companion = c.read(.companion, companion)
        grid = c.read(.grid, grid)
        var apps: Set<String> = []
        exceptions = c.readList(.exceptions, exceptions).filter { !$0.bundleID.isEmpty && apps.insert($0.bundleID).inserted }
        surroundings = c.read(.surroundings, surroundings)
    }
}

extension WindowZone {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        id = c.read(.id, id); name = c.read(.name, name)
        unit = CGRect(x: c.read(.x, x), y: c.read(.y, y), width: c.read(.width, width), height: c.read(.height, height))
        shortcut = c.read(.shortcut, nil); displays = c.readList(.displays, [])
    }
}
extension WindowSeat {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        id = c.read(.id, id)
        // Without its app there is nothing a seat could be for.
        bundleID = try c.decode(String.self, forKey: .bundleID)
        app = c.read(.app, bundleID); title = c.read(.title, "")
        x = clampWindow(c.read(.x, x), -2...2); y = clampWindow(c.read(.y, y), -2...2); width = clampWindow(c.read(.width, width), 0.01...3); height = clampWindow(c.read(.height, height), 0.01...3)
        display = c.read(.display, ""); displayName = c.read(.displayName, "")
    }
}
extension WindowLayout {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        id = c.read(.id, id); name = c.read(.name, name); shortcut = c.read(.shortcut, nil); seats = c.readList(.seats, []); display = c.read(.display, nil)
        returnsWithDisplay = c.read(.returnsWithDisplay, returnsWithDisplay); matchesTitles = c.read(.matchesTitles, matchesTitles)
    }
}
extension WindowException {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        bundleID = c.read(.bundleID, ""); name = c.read(.name, bundleID); shortcuts = c.read(.shortcuts, shortcuts); dragging = c.read(.dragging, dragging)
    }
}
extension WindowEdges {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        isOn = c.read(.isOn, isOn)
        landscape = c.readTable(.landscape, landscape); portrait = c.readTable(.portrait, portrait)
        depth = clampWindow(c.read(.depth, depth), WindowsSettings.depths); corner = clampWindow(c.read(.corner, corner), WindowsSettings.corners)
        betweenDisplays = c.read(.betweenDisplays, betweenDisplays)
        skipKey = c.read(.skipKey, skipKey); neededKey = c.read(.neededKey, neededKey); zoneKey = c.read(.zoneKey, zoneKey)
        haptics = c.read(.haptics, haptics)
    }
}
extension WindowPreviewLook {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        isOn = c.read(.isOn, isOn); showsName = c.read(.showsName, showsName)
        opacity = clampWindow(c.read(.opacity, opacity), WindowsSettings.opacities); radius = clampWindow(c.read(.radius, radius), WindowsSettings.radii)
        tint = c.read(.tint, nil)
    }
}
extension WindowMotion {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        glides = c.read(.glides, glides); duration = clampWindow(c.read(.duration, duration), WindowsSettings.durations)
        followsReduceMotion = c.read(.followsReduceMotion, followsReduceMotion)
    }
}
extension WindowGrab {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        isOn = c.read(.isOn, isOn); modifiers = c.read(.modifiers, modifiers) & Self.allKeys
        // With no key at all every click would be taken from the apps.
        if modifiers & ~KeyCombo.shift == 0 { modifiers = WindowGrab().modifiers }
        resize = c.read(.resize, resize); corner = c.read(.corner, corner); raises = c.read(.raises, raises); snaps = c.read(.snaps, snaps)
    }
}
extension WindowGaps {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        between = clampWindow(c.read(.between, between), WindowsSettings.gapRange); margins = c.read(.margins, margins)
        whenMaximized = c.read(.whenMaximized, whenMaximized); mainDisplayOnly = c.read(.mainDisplayOnly, mainDisplayOnly)
    }
}
extension WindowSizes {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        almostWidth = clampWindow(c.read(.almostWidth, almostWidth), WindowsSettings.almostRange); almostHeight = clampWindow(c.read(.almostHeight, almostHeight), WindowsSettings.almostRange)
        step = clampWindow(c.read(.step, step), WindowsSettings.steps); least = clampWindow(c.read(.least, least), WindowsSettings.leasts)
    }
}
extension WindowCompanion {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        isOn = c.read(.isOn, isOn); bundleID = c.read(.bundleID, bundleID); name = c.read(.name, name); side = c.read(.side, side)
        width = clampWindow(c.read(.width, width), WindowsSettings.companionWidths); keepsFitting = c.read(.keepsFitting, keepsFitting)
    }
}
extension WindowGrid {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        columns = min(max(c.read(.columns, columns), WindowsSettings.columnRange.lowerBound), WindowsSettings.columnRange.upperBound)
        rows = min(max(c.read(.rows, rows), WindowsSettings.rowRange.lowerBound), WindowsSettings.rowRange.upperBound)
        closesAfterPick = c.read(.closesAfterPick, closesAfterPick); showsOnScreen = c.read(.showsOnScreen, showsOnScreen)
    }
}
extension WindowSurroundings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        pausesMacTiling = c.read(.pausesMacTiling, pausesMacTiling); dockRoom = c.read(.dockRoom, dockRoom)
        stageRoom = c.read(.stageRoom, stageRoom); stageWidth = clampWindow(c.read(.stageWidth, stageWidth), WindowsSettings.stageWidths)
        showsInMenu = c.read(.showsInMenu, showsInMenu)
    }
}
