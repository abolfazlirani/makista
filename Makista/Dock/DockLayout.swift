import AppKit

/// One thing in the bar, measured along the screen edge.
struct DockSlot: Equatable {
    enum Kind: Equatable { case icon, fixed }
    var id: String
    var kind: Kind
    var length: CGFloat
    /// Slots with the same number share a piece of glass.
    var plate: Int
}

/// Where everything goes. `along` runs with the screen edge, `cross` away from it, both from the panel's corner.
struct DockArranged: Equatable {
    struct Place: Equatable { var start: CGFloat; var length: CGFloat; var center: CGFloat { start + length / 2 } }
    var places: [String: Place] = [:]
    var plates: [Int: Place] = [:]
    var extent = Place(start: 0, length: 0)
}

/// The arithmetic of the bar, apart from any view so it can be checked by itself.
enum DockLayout {
    struct Measures: Equatable {
        var spacing: CGFloat = 8, padding: CGFloat = 9, plateGap: CGFloat = 8
        var available: CGFloat = 1000
        var alignment = DockAlignment.center
        /// The size an icon reaches right under the pointer. Nil when icons don't grow.
        var magnified: CGFloat?
    }

    static func length(_ slots: [DockSlot], _ m: Measures) -> CGFloat {
        guard !slots.isEmpty else { return 0 }
        var total: CGFloat = 0, plate: Int?
        for slot in slots {
            if plate == nil { total += m.padding } else if plate == slot.plate { total += m.spacing } else { total += m.padding * 2 + m.plateGap }
            total += slot.length
            plate = slot.plate
        }
        return total + m.padding
    }

    static func arrange(_ slots: [DockSlot], _ m: Measures, pointer: CGFloat? = nil) -> DockArranged {
        let rest = place(slots, m, lengths: slots.map(\.length))
        let slack = m.available - rest.extent.length
        let shift = switch m.alignment { case .start: CGFloat(0); case .center: slack / 2; case .end: slack }
        let resting = moved(rest, by: max(0, shift))
        guard let pointer, let top = m.magnified, !slots.isEmpty else { return resting }

        let lengths = slots.map { slot -> CGFloat in
            guard slot.kind == .icon, top > slot.length, let place = resting.places[slot.id] else { return slot.length }
            let reach = max(slot.length, 24) * 2.6, distance = min(abs(pointer - place.center) / reach, 1)
            return slot.length + (top - slot.length) * (1 + cos(.pi * distance)) / 2
        }
        var grown = place(slots, m, lengths: lengths)
        // On a full bar the icons grow only as far as the screen allows.
        if grown.extent.length > m.available, grown.extent.length > rest.extent.length {
            let part = max(0, m.available - rest.extent.length) / (grown.extent.length - rest.extent.length)
            grown = place(slots, m, lengths: zip(slots, lengths).map { $0.length + ($1 - $0.length) * part })
        }
        // Whatever is under the pointer stays under it while its neighbours make room.
        var from: [CGFloat] = [resting.extent.start], to: [CGFloat] = [0]
        for slot in slots {
            guard let a = resting.places[slot.id], let b = grown.places[slot.id] else { continue }
            from += [a.start, a.start + a.length]; to += [b.start, b.start + b.length]
        }
        from.append(resting.extent.start + resting.extent.length); to.append(grown.extent.length)
        let inside = min(max(pointer, from[0]), from[from.count - 1])
        var there = to[to.count - 1]
        for i in 1..<from.count where inside <= from[i] {
            let span = from[i] - from[i - 1]
            there = to[i - 1] + (span > 0 ? (inside - from[i - 1]) / span : 0) * (to[i] - to[i - 1])
            break
        }
        let room = max(0, m.available - grown.extent.length)
        return moved(grown, by: min(max(inside - there, 0), room))
    }

    private static func place(_ slots: [DockSlot], _ m: Measures, lengths: [CGFloat]) -> DockArranged {
        var out = DockArranged(), x: CGFloat = 0, plate: Int?, plateStart: CGFloat = 0
        for (slot, length) in zip(slots, lengths) {
            if plate == nil { x = m.padding } else if plate == slot.plate { x += m.spacing } else {
                x += m.padding
                out.plates[plate ?? 0] = .init(start: plateStart, length: x - plateStart)
                x += m.plateGap; plateStart = x; x += m.padding
            }
            out.places[slot.id] = .init(start: x, length: length)
            x += length
            plate = slot.plate
        }
        if let plate { x += m.padding; out.plates[plate] = .init(start: plateStart, length: x - plateStart) }
        out.extent = .init(start: 0, length: x)
        return out
    }

    private static func moved(_ a: DockArranged, by d: CGFloat) -> DockArranged {
        func m(_ p: DockArranged.Place) -> DockArranged.Place { .init(start: p.start + d, length: p.length) }
        return DockArranged(places: a.places.mapValues(m), plates: a.plates.mapValues(m), extent: m(a.extent))
    }

    // MARK: Fitting

    /// Splits widgets into pages that each fit. A widget wider than the room still gets a page of its own.
    static func pages(_ lengths: [CGFloat], room: CGFloat, between: CGFloat) -> [Range<Int>] {
        var out: [Range<Int>] = [], start = 0, used: CGFloat = 0
        for (i, length) in lengths.enumerated() {
            let added = (i == start ? 0 : between) + length
            if i > start, used + added > room { out.append(start..<i); start = i; used = length } else { used += added }
        }
        if start < lengths.count { out.append(start..<lengths.count) }
        return out
    }

    struct Plan: Equatable { var icon: CGFloat; var pages: [Range<Int>] }

    /// The largest icon size at which every app fits beside at least the widest widget, and the widget pages that leaves.
    /// - Parameters:
    ///   - apps: the length of everything that isn't a widget, for an icon size.
    ///   - widgets: each widget's length on the bar for an icon size.
    ///   - control: the length of the page dots or the stack button for an icon size.
    ///   - between: what lies between two widgets.
    static func plan(wanted: CGFloat, smallest: CGFloat = 16, available: CGFloat, between: CGFloat,
                     apps: (CGFloat) -> CGFloat, widgets: (CGFloat) -> [CGFloat], control: (CGFloat) -> CGFloat) -> Plan {
        var icon = max(wanted, smallest)
        while true {
            let taken = apps(icon), lengths = widgets(icon)
            let gap = taken > 0 && !lengths.isEmpty ? between : 0, room = available - taken - gap
            let all = lengths.reduce(0, +) + between * CGFloat(max(0, lengths.count - 1))
            if all <= room, taken <= available { return Plan(icon: icon, pages: lengths.isEmpty ? [] : [0..<lengths.count]) }
            let left = room - control(icon) - between
            if let widest = lengths.max(), widest <= left { return Plan(icon: icon, pages: pages(lengths, room: left, between: between)) }
            if icon <= smallest { return Plan(icon: smallest, pages: pages(lengths, room: max(left, 0), between: between)) }
            icon = max(smallest, icon - 1)
        }
    }
}

/// Whether the bar is on screen, and why.
struct DockPresence: Equatable {
    /// The hiding mode, or a full-screen app, wants it gone.
    var isUnwanted = false
    var isRevealed = false
    var hasPointer = false
    /// Open menus, cards and drags.
    var holds = 0
    var isShown: Bool { !isUnwanted || isRevealed || hasPointer || holds > 0 }
}

