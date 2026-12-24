import CoreGraphics
import Foundation
import MakistaKit

/// Everything a window can be told to do. The raw values are what the settings file holds.
enum WindowPlace: String, Codable, CaseIterable, Identifiable, Sendable {
    case leftHalf, rightHalf, centerHalf, topHalf, bottomHalf
    case topLeft, topRight, bottomLeft, bottomRight
    case firstThird, centerThird, lastThird, firstTwoThirds, centerTwoThirds, lastTwoThirds
    case firstFourth, secondFourth, thirdFourth, lastFourth, firstThreeFourths, centerThreeFourths, lastThreeFourths
    case topLeftSixth, topCenterSixth, topRightSixth, bottomLeftSixth, bottomCenterSixth, bottomRightSixth
    case maximize, almostMaximize, maximizeHeight, maximizeWidth, larger, smaller
    case center, restore, moveLeft, moveRight, moveUp, moveDown, nextDisplay, previousDisplay
    var id: Self { self }

    enum Group: CaseIterable { case halves, corners, thirds, fourths, sixths, size, move }
    var group: Group {
        switch self {
        case .leftHalf, .rightHalf, .centerHalf, .topHalf, .bottomHalf: .halves
        case .topLeft, .topRight, .bottomLeft, .bottomRight: .corners
        case .firstThird, .centerThird, .lastThird, .firstTwoThirds, .centerTwoThirds, .lastTwoThirds: .thirds
        case .firstFourth, .secondFourth, .thirdFourth, .lastFourth, .firstThreeFourths, .centerThreeFourths, .lastThreeFourths: .fourths
        case .topLeftSixth, .topCenterSixth, .topRightSixth, .bottomLeftSixth, .bottomCenterSixth, .bottomRightSixth: .sixths
        case .maximize, .almostMaximize, .maximizeHeight, .maximizeWidth, .larger, .smaller: .size
        case .center, .restore, .moveLeft, .moveRight, .moveUp, .moveDown, .nextDisplay, .previousDisplay: .move
        }
    }

    /// The part of the screen it takes, 0...1 from the top left corner. Nil where the answer depends on the window.
    /// Thirds and quarters follow the longer side, so on an upright screen they lie on top of each other.
    func unit(portrait: Bool) -> CGRect? {
        func along(_ start: Double, _ length: Double) -> CGRect {
            portrait ? CGRect(x: 0, y: start, width: 1, height: length) : CGRect(x: start, y: 0, width: length, height: 1)
        }
        func sixth(_ column: Int, _ row: Int) -> CGRect {
            if !portrait { return CGRect(x: Double(column) / 3, y: Double(row) / 2, width: 1 / 3, height: 1 / 2) }
            // Corners stay corners; the two middle ones become the middle row.
            let (c, r) = column == 1 ? (row, 1) : (column / 2, row * 2)
            return CGRect(x: Double(c) / 2, y: Double(r) / 3, width: 1 / 2, height: 1 / 3)
        }
        switch self {
        case .leftHalf, .rightHalf, .centerHalf, .topHalf, .bottomHalf, .topLeft, .topRight, .bottomLeft, .bottomRight:
            return shared(1 / 2, .width, portrait: portrait)
        case .firstThird: return along(0, 1 / 3)
        case .centerThird: return along(1 / 3, 1 / 3)
        case .lastThird: return along(2 / 3, 1 / 3)
        case .firstTwoThirds: return along(0, 2 / 3)
        case .centerTwoThirds: return along(1 / 6, 2 / 3)
        case .lastTwoThirds: return along(1 / 3, 2 / 3)
        case .firstFourth: return along(0, 1 / 4)
        case .secondFourth: return along(1 / 4, 1 / 4)
        case .thirdFourth: return along(1 / 2, 1 / 4)
        case .lastFourth: return along(3 / 4, 1 / 4)
        case .firstThreeFourths: return along(0, 3 / 4)
        case .centerThreeFourths: return along(1 / 8, 3 / 4)
        case .lastThreeFourths: return along(1 / 4, 3 / 4)
        case .topLeftSixth: return sixth(0, 0)
        case .topCenterSixth: return sixth(1, 0)
        case .topRightSixth: return sixth(2, 0)
        case .bottomLeftSixth: return sixth(0, 1)
        case .bottomCenterSixth: return sixth(1, 1)
        case .bottomRightSixth: return sixth(2, 1)
        case .maximize: return CGRect(x: 0, y: 0, width: 1, height: 1)
        default: return nil
        }
    }

    /// The same side or corner with another share of the screen. Nil for places that have only one size.
    func shared(_ s: Double, _ axis: WindowCornerAxis, portrait: Bool) -> CGRect? {
        let w = axis == .height ? 0.5 : s, h = axis == .width ? 0.5 : s
        switch self {
        case .leftHalf: return CGRect(x: 0, y: 0, width: s, height: 1)
        case .rightHalf: return CGRect(x: 1 - s, y: 0, width: s, height: 1)
        case .topHalf: return CGRect(x: 0, y: 0, width: 1, height: s)
        case .bottomHalf: return CGRect(x: 0, y: 1 - s, width: 1, height: s)
        case .centerHalf: return portrait ? CGRect(x: 0, y: (1 - s) / 2, width: 1, height: s) : CGRect(x: (1 - s) / 2, y: 0, width: s, height: 1)
        case .topLeft: return CGRect(x: 0, y: 0, width: w, height: h)
        case .topRight: return CGRect(x: 1 - w, y: 0, width: w, height: h)
        case .bottomLeft: return CGRect(x: 0, y: 1 - h, width: w, height: h)
        case .bottomRight: return CGRect(x: 1 - w, y: 1 - h, width: w, height: h)
        default: return nil
        }
    }

    enum Direction { case left, right, up, down }
    /// Where another press carries the window, and the side it arrives at there.
    var onward: (Direction, WindowPlace)? {
        switch self {
        case .leftHalf: (.left, .rightHalf)
        case .rightHalf: (.right, .leftHalf)
        case .topHalf: (.up, .bottomHalf)
        case .bottomHalf: (.down, .topHalf)
        case .topLeft: (.left, .topRight)
        case .topRight: (.right, .topLeft)
        case .bottomLeft: (.left, .bottomRight)
        case .bottomRight: (.right, .bottomLeft)
        case .moveLeft: (.left, .moveRight)
        case .moveRight: (.right, .moveLeft)
        case .moveUp: (.up, .moveDown)
        case .moveDown: (.down, .moveUp)
        default: nil
        }
    }

    /// The places of the same size beside this one, in reading order.
    var row: [WindowPlace]? {
        let rows: [[WindowPlace]] = [[.firstThird, .centerThird, .lastThird], [.firstTwoThirds, .centerTwoThirds, .lastTwoThirds],
                                     [.firstFourth, .secondFourth, .thirdFourth, .lastFourth], [.firstThreeFourths, .centerThreeFourths, .lastThreeFourths],
                                     [.topLeftSixth, .topCenterSixth, .topRightSixth, .bottomLeftSixth, .bottomCenterSixth, .bottomRightSixth]]
        return rows.first { $0.contains(self) }
    }

    /// The place that covers exactly this part of the screen.
    static func matching(_ unit: CGRect, portrait: Bool) -> WindowPlace? {
        allCases.first { $0.unit(portrait: portrait).map { WindowGeometry.near($0, unit, 0.001) } ?? false }
    }
}

enum WindowCornerAxis: String, Codable, CaseIterable, Sendable { case width, height, both }

/// Where a drag, a key or a list entry sends a window. Written as one word, such as "leftHalf" or "zone:…".
enum WindowTarget: Hashable, Codable, Sendable {
    case none, place(WindowPlace), zone(UUID)

    var code: String {
        switch self {
        case .none: "none"
        case .place(let p): p.rawValue
        case .zone(let id): "zone:" + id.uuidString
        }
    }
    init?(code: String) {
        if code == "none" { self = .none }
        else if let place = WindowPlace(rawValue: code) { self = .place(place) }
        else if code.hasPrefix("zone:"), let id = UUID(uuidString: String(code.dropFirst(5))) { self = .zone(id) }
        else { return nil }
    }
    init(from decoder: Decoder) throws {
        let code = try decoder.singleValueContainer().decode(String.self)
        guard let target = WindowTarget(code: code) else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: code)) }
        self = target
    }
    func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(code) }
}

/// A screen, measured from the top left corner of the main one as the accessibility interface does.
struct DeskDisplay: Equatable, Sendable, Identifiable {
    var id: String
    var name: String
    var frame: CGRect
    /// Without the menu bar and the Mac's Dock.
    var visible: CGRect
    var isMain = false
    var isPortrait: Bool { frame.height > frame.width }
}

struct WindowInsets: Codable, Equatable, Sendable {
    var top = 0.0, left = 0.0, bottom = 0.0, right = 0.0
    func inset(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX + left, y: r.minY + top, width: max(1, r.width - left - right), height: max(1, r.height - top - bottom))
    }
    static func + (a: WindowInsets, b: WindowInsets) -> WindowInsets { WindowInsets(top: a.top + b.top, left: a.left + b.left, bottom: a.bottom + b.bottom, right: a.right + b.right) }
}

extension WindowInsets {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func margin(_ key: CodingKeys) -> Double { clampWindow(c.read(key, 0), WindowsSettings.marginRange) }
        self.init(top: margin(.top), left: margin(.left), bottom: margin(.bottom), right: margin(.right))
    }
}

/// The room windows have on one display.
struct WindowArea: Equatable, Sendable {
    var display: DeskDisplay
    /// Everything windows may use.
    var full: CGRect
    /// The same without the margins the user wants free.
    var inner: CGRect
    var gap: Double
    var id: String { display.id }
    var isPortrait: Bool { display.isPortrait }

    /// Half a gap comes off each side another place can touch, so neighbours end up exactly one gap apart.
    func frame(_ unit: CGRect) -> CGRect {
        func edge(_ share: Double, _ start: Double, _ length: Double, _ inward: Double) -> Double {
            let inside = share > 0.001 && share < 0.999 ? inward * gap / 2 : 0
            return (start + share * length + inside).rounded()
        }
        let x0 = edge(unit.minX, inner.minX, inner.width, 1), x1 = edge(unit.maxX, inner.minX, inner.width, -1)
        let y0 = edge(unit.minY, inner.minY, inner.height, 1), y1 = edge(unit.maxY, inner.minY, inner.height, -1)
        return CGRect(x: x0, y: y0, width: max(1, x1 - x0), height: max(1, y1 - y0))
    }
}

/// Sums only: nothing here touches a window.
enum WindowGeometry {
    static func near(_ a: CGRect, _ b: CGRect, _ slack: Double = 3) -> Bool {
        abs(a.minX - b.minX) <= slack && abs(a.minY - b.minY) <= slack && abs(a.width - b.width) <= slack && abs(a.height - b.height) <= slack
    }
    static func sameSize(_ a: CGRect, _ b: CGRect, _ slack: Double = 3) -> Bool { abs(a.width - b.width) <= slack && abs(a.height - b.height) <= slack }

    /// From the bottom left of AppKit to the top left of the accessibility interface, and back: the sum is its own opposite.
    static func flip(_ r: CGRect, _ mainHeight: Double) -> CGRect { CGRect(x: r.minX, y: mainHeight - r.maxY, width: r.width, height: r.height) }

    /// Moves a frame inside a room, making it smaller only where it is larger than the room.
    static func fit(_ r: CGRect, in room: CGRect) -> CGRect {
        let w = min(r.width, room.width), h = min(r.height, room.height)
        return CGRect(x: min(max(r.minX, room.minX), room.maxX - w), y: min(max(r.minY, room.minY), room.maxY - h), width: w, height: h)
    }

    static func centered(_ size: CGSize, in room: CGRect) -> CGRect {
        let w = min(size.width, room.width), h = min(size.height, room.height)
        return CGRect(x: (room.midX - w / 2).rounded(), y: (room.midY - h / 2).rounded(), width: w, height: h)
    }

    /// Where a frame goes that couldn't take the size it was meant to. It keeps to the side of the screen it was sent to.
    static func settled(_ size: CGSize, wanted: CGRect, in room: CGRect) -> CGRect {
        func along(_ length: Double, _ start: Double, _ end: Double, _ low: Double, _ high: Double) -> Double {
            if abs(length - (end - start)) <= 1 { return start }
            let atLow = start - low <= 24, atHigh = high - end <= 24
            let at = atLow == atHigh ? (start + end - length) / 2 : atLow ? start : end - length
            return max(low, min(at, high - length)).rounded()
        }
        return CGRect(x: along(size.width, wanted.minX, wanted.maxX, room.minX, room.maxX),
                      y: along(size.height, wanted.minY, wanted.maxY, room.minY, room.maxY), width: size.width, height: size.height)
    }

    /// A step larger or smaller. Sides that lie on the edge of the room stay there; a window as tall as the room stays as tall.
    static func stepped(_ r: CGRect, by step: Double, in room: CGRect, least: Double) -> CGRect {
        let left = r.minX <= room.minX + 3, right = r.maxX >= room.maxX - 3, top = r.minY <= room.minY + 3, bottom = r.maxY >= room.maxY - 3
        let fills = left && right && top && bottom
        func axis(_ a: Double, _ b: Double, _ atLow: Bool, _ atHigh: Bool, _ low: Double, _ high: Double) -> (Double, Double) {
            if step > 0 { return (max(low, a - step), min(high, b + step)) }
            if atLow && atHigh && !fills { return (a, b) }
            var a2 = a, b2 = b
            if fills || !atLow { a2 -= step }
            if fills || !atHigh { b2 += step }
            let shortest = min(b - a, (high - low) * least)
            if b2 - a2 < shortest {
                if atLow && !fills { b2 = a2 + shortest } else if atHigh && !fills { a2 = b2 - shortest } else { let m = (a + b) / 2; a2 = m - shortest / 2; b2 = m + shortest / 2 }
            }
            return (a2, b2)
        }
        let (x0, x1) = axis(r.minX, r.maxX, left, right, room.minX, room.maxX), (y0, y1) = axis(r.minY, r.maxY, top, bottom, room.minY, room.maxY)
        return CGRect(x: x0.rounded(), y: y0.rounded(), width: (x1 - x0).rounded(), height: (y1 - y0).rounded())
    }

    /// The part of a room a frame takes, and the frame that part makes elsewhere.
    static func share(_ r: CGRect, of room: CGRect) -> CGRect {
        guard room.width > 0, room.height > 0 else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        return CGRect(x: (r.minX - room.minX) / room.width, y: (r.minY - room.minY) / room.height, width: r.width / room.width, height: r.height / room.height)
    }
    static func expand(_ unit: CGRect, in room: CGRect) -> CGRect {
        let r = CGRect(x: room.minX + unit.minX * room.width, y: room.minY + unit.minY * room.height, width: unit.width * room.width, height: unit.height * room.height)
        return fit(CGRect(x: r.minX.rounded(), y: r.minY.rounded(), width: max(1, r.width.rounded()), height: max(1, r.height.rounded())), in: room)
    }

    /// The display that shows most of a frame, or the nearest one.
    static func home(_ r: CGRect, _ areas: [WindowArea]) -> WindowArea? {
        func overlap(_ a: WindowArea) -> Double { let i = a.display.frame.intersection(r); return i.isNull ? 0 : i.width * i.height }
        func far(_ a: WindowArea) -> Double { hypot(a.display.frame.midX - r.midX, a.display.frame.midY - r.midY) }
        guard let best = areas.max(by: { overlap($0) < overlap($1) }) else { return nil }
        return overlap(best) > 0 ? best : areas.min { far($0) < far($1) }
    }

    /// The display on that side, if one lies there.
    static func neighbor(of area: WindowArea, _ side: WindowPlace.Direction, _ areas: [WindowArea]) -> WindowArea? {
        let f = area.display.frame
        let there = areas.filter { other in
            let o = other.display.frame
            guard other.id != area.id else { return false }
            let besides = o.minY < f.maxY && o.maxY > f.minY, above = o.minX < f.maxX && o.maxX > f.minX
            switch side {
            case .left: return besides && o.maxX <= f.minX + 1
            case .right: return besides && o.minX >= f.maxX - 1
            case .up: return above && o.maxY <= f.minY + 1
            case .down: return above && o.minY >= f.maxY - 1
            }
        }
        return there.min { hypot($0.display.frame.midX - f.midX, $0.display.frame.midY - f.midY) < hypot($1.display.frame.midX - f.midX, $1.display.frame.midY - f.midY) }
    }

    /// Displays from left to right, then from top to bottom.
    static func ordered(_ areas: [WindowArea]) -> [WindowArea] {
        areas.sorted { ($0.display.frame.minX, $0.display.frame.minY) < ($1.display.frame.minX, $1.display.frame.minY) }
    }

    /// Eases to a stop without going past it: a critically damped spring, 0...1.
    static func glide(_ t: Double) -> Double {
        func spring(_ x: Double) -> Double { 1 - (1 + x) * exp(-x) }
        return t >= 1 ? 1 : t <= 0 ? 0 : spring(6.64 * t) / spring(6.64)
    }
    static func between(_ a: CGRect, _ b: CGRect, _ p: Double) -> CGRect {
        func mix(_ x: Double, _ y: Double) -> Double { (x + (y - x) * p).rounded() }
        return CGRect(x: mix(a.minX, b.minX), y: mix(a.minY, b.minY), width: mix(a.width, b.width), height: mix(a.height, b.height))
    }

    // MARK: Dragging

    /// The corner or side of a display the pointer is at. Corners win over sides. Where another display lies beyond
    /// the edge, the pointer has to be right on it, as it is usually only passing through.
    static func spot(at p: CGPoint, _ displays: [DeskDisplay], depth: Double, corner: Double, betweenDisplays: Bool) -> (DeskDisplay, WindowSpot)? {
        guard let d = displays.first(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(p) }) else { return nil }
        let f = d.frame
        func shared(_ probe: CGPoint) -> Bool { displays.contains { $0.id != d.id && $0.frame.contains(probe) } }
        func hit(_ distance: Double, _ probe: CGPoint) -> Bool {
            guard distance <= depth else { return false }
            return shared(probe) ? betweenDisplays && distance <= 2 : true
        }
        let left = hit(p.x - f.minX, CGPoint(x: f.minX - 4, y: p.y)), right = hit(f.maxX - p.x, CGPoint(x: f.maxX + 4, y: p.y))
        let top = hit(p.y - f.minY, CGPoint(x: p.x, y: f.minY - 4)), bottom = hit(f.maxY - p.y, CGPoint(x: p.x, y: f.maxY + 4))
        guard left || right || top || bottom else { return nil }
        let nearLeft = p.x - f.minX <= corner, nearRight = f.maxX - p.x <= corner, nearTop = p.y - f.minY <= corner, nearBottom = f.maxY - p.y <= corner
        if (left && nearTop) || (top && nearLeft) { return (d, .topLeft) }
        if (right && nearTop) || (top && nearRight) { return (d, .topRight) }
        if (left && nearBottom) || (bottom && nearLeft) { return (d, .bottomLeft) }
        if (right && nearBottom) || (bottom && nearRight) { return (d, .bottomRight) }
        return (d, left ? .left : right ? .right : top ? .top : .bottom)
    }

    /// The frame of a window held anywhere. Moving shifts it; resizing pulls one corner while the opposite one stays.
    static func grabbed(_ r: CGRect, by d: CGSize, resizing corner: (right: Bool, bottom: Bool)?, least: CGSize = CGSize(width: 120, height: 80)) -> CGRect {
        guard let corner else { return r.offsetBy(dx: d.width.rounded(), dy: d.height.rounded()) }
        let w = max(least.width, r.width + (corner.right ? d.width : -d.width)).rounded(), h = max(least.height, r.height + (corner.bottom ? d.height : -d.height)).rounded()
        return CGRect(x: corner.right ? r.minX : r.maxX - w, y: corner.bottom ? r.minY : r.maxY - h, width: w, height: h)
    }

    /// True when a window's size was changed at one of its sides rather than the window being moved.
    static func isResize(from a: CGRect, to b: CGRect) -> Bool {
        guard !sameSize(a, b, 2) else { return false }
        let x = abs(a.minX - b.minX) < 2 || abs(a.maxX - b.maxX) < 2, y = abs(a.minY - b.minY) < 2 || abs(a.maxY - b.maxY) < 2
        return x && y
    }

    /// A window that gets its earlier size back while it is dragged stays under the pointer.
    static func undocked(_ now: CGRect, size: CGSize, pointer p: CGPoint) -> CGRect {
        let share = now.width > 0 ? min(max((p.x - now.minX) / now.width, 0), 1) : 0.5
        return CGRect(x: (p.x - share * size.width).rounded(), y: now.minY, width: size.width, height: size.height)
    }
}

enum WindowSpot: String, Codable, CaseIterable, Sendable { case topLeft, top, topRight, left, right, bottomLeft, bottom, bottomRight }
