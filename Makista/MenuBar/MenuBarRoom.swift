import AppKit
import MakistaKit

/// How much of the menu bar Makista's items may take, and which of them that is enough for.
struct MenuBarRoom: Equatable {
    /// The bar's own width.
    var bar = 0.0
    /// What the items may take together.
    var most = 0.0
    /// What those on the bar take now.
    var used = 0.0
    var hasNotch = false

    /// `free` is what the items could take without reaching the menus of the app in front, once that is known.
    static func of(_ screen: MenuBarScreen, _ settings: MenuBarSettings, free: Double?) -> MenuBarRoom {
        let most = min(screen.width * settings.limit, screen.end - screen.border(settings), free ?? .infinity)
        return MenuBarRoom(bar: screen.width, most: max(0, most), hasNotch: screen.notchEnd != nil)
    }
    /// What the items take now, and what still lies free beside them or is missing already.
    static func free(_ screen: MenuBarScreen, _ settings: MenuBarSettings, own: Double, leftmost: Double?) -> Double? {
        // In a menu bar that runs from right to left the menus are at the other end, and nothing here holds.
        guard let leftmost, own > 0, !screen.isMirrored else { return nil }
        return own + leftmost - screen.border(settings)
    }

    /// Fills the room beginning beside the clock, where macOS hides items last. `widths` end there.
    /// One that had no room comes back only with some to spare, so nothing flickers in and out.
    static func plan(_ widths: [(id: UUID, width: Double)], most: Double, more: Double?, shown: Set<UUID>, spare: Double = 14) -> (shown: Set<UUID>, waiting: [UUID]) {
        func fill(_ most: Double) -> Set<UUID> {
            var kept: Set<UUID> = [], sum = 0.0
            for item in widths.reversed() where sum + item.width + (shown.isEmpty || shown.contains(item.id) ? 0 : spare) <= most { kept.insert(item.id); sum += item.width }
            return kept
        }
        var kept = fill(most)
        if kept.count < widths.count, let more { kept = fill(most - more) }
        return (kept, widths.map(\.id).filter { !kept.contains($0) })
    }
}

/// The display with the menu bar.
struct MenuBarScreen: Equatable {
    var start = 0.0, width = 1440.0
    /// Where the room beside the notch begins, on a display that has one.
    var notchEnd: Double?
    /// The whole menu bar runs from right to left when the Mac's own language does.
    var isMirrored = false
    var end: Double { start + width }
    /// Where the items must stop, so that the menus keep their room.
    func border(_ settings: MenuBarSettings) -> Double { notchEnd ?? start + width * settings.menuRoom }
    /// A status item that has no place yet reports one off the bar.
    func holds(_ frame: CGRect, top: Double) -> Bool { frame.minX > start && frame.maxX <= end + 1 && abs(frame.maxY - top) < 12 && frame.height < 60 }

    @MainActor static func now(holding frame: CGRect?) -> MenuBarScreen {
        let screens = NSScreen.screens
        guard let screen = frame.flatMap({ f in screens.first { $0.frame.contains(CGPoint(x: f.midX, y: f.midY)) } }) ?? screens.first else { return MenuBarScreen() }
        return MenuBarScreen(start: screen.frame.minX, width: screen.frame.width, notchEnd: screen.safeAreaInsets.top > 0 ? screen.auxiliaryTopRightArea.map { Double($0.minX) } : nil,
                             isMirrored: Locale.preferredLanguages.first.map { Locale.Language(identifier: $0).characterDirection == .rightToLeft } ?? false)
    }

    @MainActor static func top(holding frame: CGRect?) -> Double {
        let screens = NSScreen.screens
        return Double((frame.flatMap { f in screens.first { $0.frame.contains(CGPoint(x: f.midX, y: f.midY)) } } ?? screens.first)?.frame.maxY ?? 0)
    }

    /// Where the items of all apps begin. Before macOS 27 each is a small window; since then macOS draws them all in one and doesn't say.
    nonisolated static func leftmost(from start: Double, to end: Double) -> Double? {
        if #available(macOS 27, *) { return nil }
        let level = CGWindowLevelForKey(.statusWindow)
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return all.compactMap { window -> Double? in
            guard (window[kCGWindowLayer as String] as? NSNumber)?.int32Value == level, let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
            return frame.minY < 60 && frame.height < 60 && frame.width < (end - start) / 2 && frame.minX >= start && frame.maxX <= end + 1 ? frame.minX : nil
        }.min()
    }
}

/// Light by day and dark by night, when the user wants it and has already allowed the switch.
enum MenuBarDaylight {
    /// The change that came last, and what it changed to.
    @MainActor static func last(_ part: MenuBarPart, _ now: Date, place: SunPlace?, calendar: Calendar = .current) -> (dark: Bool, since: Date)? {
        var changes: [(Bool, Date)] = []
        switch part.value("schedule", "") {
        case "sun":
            guard let place else { return nil }
            for days in -1...0 {
                let sun = SunMath.day(now.addingTimeInterval(Double(days) * 86_400), latitude: place.latitude, longitude: place.longitude, zone: place.timeZone)
                if let rise = sun.sunrise { changes.append((false, rise)) }
                if let set = sun.sunset { changes.append((true, set)) }
            }
        case "hours":
            let light = Int(part.number("lightAt", 7)), dark = Int(part.number("darkAt", 19))
            guard light != dark, let yesterday = calendar.date(byAdding: .day, value: -1, to: now) else { return nil }
            for day in [yesterday, now] {
                for (isDark, hour) in [(false, light), (true, dark)] { if let at = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) { changes.append((isDark, at)) } }
            }
        default: return nil
        }
        return changes.filter { $0.1 <= now }.max { $0.1 < $1.1 }.map { (dark: $0.0, since: $0.1) }
    }
}

/// What the menu bar remembers beside its settings.
struct MenuBarMemory: Codable, Equatable {
    /// The schedule last followed and its last change, so that one made by hand holds until the next.
    var schedule = ""
    var since: Date?
    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schedule = c.read(.schedule, ""); since = c.read(.since, nil)
    }
}
