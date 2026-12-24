import MakistaKit
import SwiftUI

/// How one reading is drawn in the menu bar.
enum MenuBarStyle: String, Codable, CaseIterable, Identifiable {
    case symbol, figure, symbolFigure, nameFigure, graph, symbolGraph, graphFigure, ring, ringFigure, bars, barsFigure
    var id: Self { self }
    var hasSymbol: Bool { [.symbol, .symbolFigure, .symbolGraph].contains(self) }
    var hasFigure: Bool { [.figure, .symbolFigure, .nameFigure, .graphFigure, .ringFigure, .barsFigure].contains(self) }
    var hasGraph: Bool { [.graph, .symbolGraph, .graphFigure].contains(self) }
    var hasRing: Bool { self == .ring || self == .ringFigure }
    var hasBars: Bool { self == .bars || self == .barsFigure }
    @MainActor var title: String {
        switch self {
        case .symbol: t("Symbol", "نماد")
        case .figure: t("Figure", "عدد یا متن")
        case .symbolFigure: t("Symbol and figure", "نماد و عدد")
        case .nameFigure: t("Name over the figure", "نام بالای عدد")
        case .graph: t("Graph", "نمودار")
        case .symbolGraph: t("Symbol and graph", "نماد و نمودار")
        case .graphFigure: t("Graph and figure", "نمودار و عدد")
        case .ring: t("Ring", "حلقه")
        case .ringFigure: t("Ring and figure", "حلقه و عدد")
        case .bars: t("Bars", "ستون")
        case .barsFigure: t("Bars and figure", "ستون و عدد")
        }
    }
}

/// When an item has color. Without any it follows the menu bar's own black or white.
enum MenuBarPaint: String, Codable, CaseIterable { case warnings, always, never
    @MainActor var title: String {
        switch self {
        case .warnings: t("Only past a warning level", "فقط بعد از حد هشدار")
        case .always: t("Always", "همیشه")
        case .never: t("Never", "هیچ‌وقت")
        }
    }
}

enum MenuBarShows: String, Codable, CaseIterable { case always, active, warning }

enum MenuBarClick: String, Codable, CaseIterable { case panel, act, app, nothing }

/// How several readings share one item.
enum MenuBarJoin: String, Codable, CaseIterable { case row, stack, folded
    @MainActor var title: String {
        switch self {
        case .row: t("Side by side", "کنار هم")
        case .stack: t("In two small lines", "در دو خط کوچک")
        case .folded: t("Behind one symbol", "پشت یک نماد")
        }
    }
}

/// One reading or tool with its own look. An item holds one of them, or several side by side.
struct MenuBarPart: Codable, Hashable, Identifiable {
    var id = UUID()
    var kind: MenuBarKind
    /// Nil is the kind's usual one, here and below.
    var style: MenuBarStyle?
    /// By option key, like a Dock widget's.
    var options: [String: String] = [:]
    var symbol = ""
    var paint = MenuBarPaint.warnings
    var tint: SharedColor?
    var warns: Bool?
    var warnAt: Double?
    var alarmAt: Double?
    var shows: MenuBarShows?

    func value(_ key: String, _ initial: String) -> String { options[key] ?? initial }
    func number(_ key: String, _ initial: Double) -> Double { options[key].flatMap(Double.init).flatMap { $0.isFinite ? $0 : nil } ?? initial }
    func flag(_ key: String, _ initial: Bool) -> Bool { options[key].map { $0 == "true" } ?? initial }
    /// After how many days the shelf forgets a file, or zero for never. Earlier versions also saved fractions; those round up, so nothing leaves too soon.
    var expiryDays: Int { let days = number("expiry", 0); return days >= 1 ? Int(min(days, 36_500).rounded(.up)) : 0 }
    var doesWarn: Bool { warns ?? !(kind.measure?.isQuiet ?? false) }
    /// Without warnings "only past a warning level" would mean never, so it is always there then.
    var showing: MenuBarShows { let wanted = shows ?? kind.usuallyShows; return wanted == .warning && !doesWarn ? .always : wanted }
    /// The two depend on each other, so each choice takes the other along.
    mutating func show(_ new: MenuBarShows) { shows = new == kind.usuallyShows ? nil : new; if new == .warning { warn(true) } }
    mutating func warn(_ on: Bool) { warns = on == !(kind.measure?.isQuiet ?? false) ? nil : on; if !on, shows == .warning { shows = nil } }
    /// Ends the session once the plug is pulled, seen in the menu bar or not.
    var stopsOnBattery: Bool { kind == .keepAwake && flag("power", false) }
    /// For the Dock's cards, which are made for a placed widget.
    @MainActor var placed: PlacedWidget {
        var options = options
        if let measure = kind.measure, [.battery, .disk, .deviceBatteries].contains(kind) { options["low"] = String(warnAt ?? measure.warn) }
        if kind == .colors { options["click"] = "pick" }
        return PlacedWidget(id: id, kind: kind.widget?.id ?? "", size: .wide, options: options)
    }
}

/// One item in the menu bar.
struct MenuBarItem: Codable, Hashable, Identifiable {
    var id = UUID()
    var isOn = true
    var parts: [MenuBarPart]
    /// Only a combined item has a name and a symbol of its own.
    var name = ""
    var symbol = ""
    var join = MenuBarJoin.row
    var gap = 7.0
    var click: MenuBarClick?
    /// The app a click opens, when it does.
    var app = ""

    init(id: UUID = UUID(), _ parts: [MenuBarPart]) { self.id = id; self.parts = parts }
    init(id: UUID = UUID(), _ kind: MenuBarKind) { self.id = id; parts = [MenuBarPart(kind: kind)] }

    var isCombined: Bool { parts.count > 1 }
    static let usualSymbol = "square.grid.2x2"
    /// The combined item's own symbol, or its only reading's.
    @MainActor var glyph: String {
        if isCombined { return symbol.isEmpty ? Self.usualSymbol : symbol }
        return parts.first.map { $0.symbol.isEmpty ? $0.kind.symbol : $0.symbol } ?? Self.usualSymbol
    }
    /// Only a lone tool can act at once; a combined item opens its panel.
    @MainActor var action: MenuBarClick {
        let act = parts.count == 1 && parts[0].kind.act != nil
        switch click {
        case .act where !act: return .panel
        case .app where app.isEmpty: return .panel
        case let click?: return click
        case nil: return act && parts[0].kind.actsAtOnce ? .act : .panel
        }
    }
    @MainActor var title: String {
        if isCombined, !name.isEmpty { return name }
        return parts.map(\.kind.title).joined(separator: t(", ", "، "))
    }
}

enum MenuBarOverflow: String, Codable, CaseIterable { case gather, leaveOut }

struct MenuBarSettings: Codable, Equatable {
    var enabled = false
    /// The last one is beside the clock.
    var items = MenuBarSettings.usual
    var textSize = 12.0
    var isBold = false
    var graphWidth = 30.0
    var steadyWidth = true
    var warnColor = SharedColor(red: 1, green: 0.62, blue: 0.04)
    var alarmColor = SharedColor(red: 1, green: 0.27, blue: 0.23)
    /// The largest share of the menu bar Makista's items may take together.
    var limit = 0.35
    /// The share kept free for the menus of the app in front, on a display without a notch.
    var menuRoom = 0.4
    var overflow = MenuBarOverflow.gather
    var holdDuration = 0.6
    var tooltips = true

    static let textSizes = 9.0...15.0, graphWidths = 14.0...90.0, limits = 0.1...0.8, menuRooms = 0.1...0.8, holds = 0.3...2.0

    /// Always the same ids, so untouched settings stay equal from one launch to the next.
    static let usual: [MenuBarItem] = [MenuBarKind.overview, .cpu, .memory].enumerated().map { i, kind in
        let last = UInt8(i + 1)
        func id(_ group: UInt8) -> UUID { UUID(uuid: (0x4D, 0x4B, 0x4D, 0x42, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, group, last)) }
        var part = MenuBarPart(id: id(2), kind: kind)
        part.style = kind.style
        return MenuBarItem(id: id(1), [part])
    }
}

// MARK: Reading what an earlier or later version wrote

extension MenuBarPart {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(kind: try c.decode(MenuBarKind.self, forKey: .kind))
        id = c.read(.id, id)
        style = c.read(.style, nil)
        if let known = style, !kind.styles.contains(known) { style = nil }
        options = c.read(.options, options); symbol = c.read(.symbol, symbol)
        paint = c.read(.paint, paint); tint = c.read(.tint, nil)
        warns = c.read(.warns, nil); warnAt = c.read(.warnAt, nil); alarmAt = c.read(.alarmAt, nil); shows = c.read(.shows, nil)
    }
}

extension MenuBarItem {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: c.read(.id, UUID()), c.readList(.parts, []))
        if parts.isEmpty { throw DecodingError.dataCorruptedError(forKey: .parts, in: c, debugDescription: "Nothing to show") }
        isOn = c.read(.isOn, isOn); name = c.read(.name, name); symbol = c.read(.symbol, symbol); join = c.read(.join, join)
        gap = min(max(c.read(.gap, gap), 0), 30)
        click = c.read(.click, nil); app = c.read(.app, app)
    }
}

extension MenuBarSettings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        func held(_ value: Double, _ range: ClosedRange<Double>) -> Double { min(max(value, range.lowerBound), range.upperBound) }
        enabled = c.read(.enabled, enabled)
        items = c.readList(.items, items)
        textSize = held(c.read(.textSize, textSize), Self.textSizes)
        isBold = c.read(.isBold, isBold)
        graphWidth = held(c.read(.graphWidth, graphWidth), Self.graphWidths)
        steadyWidth = c.read(.steadyWidth, steadyWidth)
        warnColor = c.read(.warnColor, warnColor); alarmColor = c.read(.alarmColor, alarmColor)
        limit = held(c.read(.limit, limit), Self.limits)
        menuRoom = held(c.read(.menuRoom, menuRoom), Self.menuRooms)
        overflow = c.read(.overflow, overflow)
        holdDuration = held(c.read(.holdDuration, holdDuration), Self.holds)
        tooltips = c.read(.tooltips, tooltips)
        // Two items with one id would fight over one place in the menu bar.
        var seen: Set<UUID> = []
        for i in items.indices {
            if !seen.insert(items[i].id).inserted { items[i].id = UUID() }
            for j in items[i].parts.indices where !seen.insert(items[i].parts[j].id).inserted { items[i].parts[j].id = UUID() }
        }
    }

    // MARK: Changing the list

    /// New items go farthest from the clock, where macOS puts them too, so nothing else moves.
    mutating func add(_ kind: MenuBarKind) { items.insert(MenuBarItem(kind), at: 0) }

    /// Puts an item's readings into another item. Its own place goes.
    mutating func combine(_ id: UUID, into other: UUID) {
        guard id != other, let from = items.firstIndex(where: { $0.id == id }), items.contains(where: { $0.id == other }) else { return }
        let parts = items.remove(at: from).parts
        guard let to = items.firstIndex(where: { $0.id == other }) else { return }
        if from <= to { items[to].parts.insert(contentsOf: parts, at: 0) } else { items[to].parts += parts }
        items[to].isOn = true
    }

    /// Gives each reading of a combined item a place of its own again.
    mutating func takeApart(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].isCombined else { return }
        let old = items[i]
        items.replaceSubrange(i...i, with: old.parts.enumerated().map { n, part in
            var item = MenuBarItem(id: n == 0 ? old.id : UUID(), [part])
            item.isOn = old.isOn
            return item
        })
    }

    /// Gives one reading of a combined item a place of its own beside it. Returns the new item's id.
    @discardableResult mutating func takeOut(_ part: UUID) -> UUID? {
        guard let i = items.firstIndex(where: { $0.isCombined && $0.parts.contains { $0.id == part } }), let j = items[i].parts.firstIndex(where: { $0.id == part }) else { return nil }
        var item = MenuBarItem([items[i].parts.remove(at: j)])
        item.isOn = items[i].isOn
        items.insert(item, at: i)
        return item.id
    }

    func item(holding part: UUID) -> MenuBarItem? { items.first { $0.parts.contains { $0.id == part } } }
    mutating func edit(part id: UUID, _ change: (inout MenuBarPart) -> Void) {
        for i in items.indices { for j in items[i].parts.indices where items[i].parts[j].id == id { change(&items[i].parts[j]) } }
    }
}
