import AppKit
import MakistaKit
import SwiftUI

/// What an item looks like, as plain values. Two that are equal need no second drawing.
struct MenuBarPicture: Equatable {
    struct Line: Equatable {
        var text: String, size: CGFloat, isBold = false
        /// A name over its figure is lighter than the figure.
        var isName = false
        var shade: SharedColor?
    }
    enum Kind: Equatable {
        case symbol(String, fill: Double?, size: CGFloat, isBold: Bool)
        case battery(Double, isCharging: Bool)
        case swatch(SharedColor)
        case text([Line])
        case graph([Double], under: [Double]?)
        case ring(Double?)
        case bars([Double?], [SharedColor?])
    }
    struct Piece: Equatable {
        var kind: Kind, width: CGFloat
        var shade: SharedColor?
        /// Room before it.
        var gap: CGFloat = 0
    }

    var pieces: [Piece] = []
    var isRightToLeft = false

    static let height: CGFloat = 22
    private static let gauge: CGFloat = 14
    var width: CGFloat { pieces.reduce(0) { $0 + $1.width + $1.gap }.rounded(.up) }
    /// Without a color of its own macOS draws it black or white, whichever the menu bar needs.
    var isPlain: Bool {
        !pieces.contains { piece in
            if piece.shade != nil { return true }
            switch piece.kind {
            case .swatch: return true
            case .text(let lines): return lines.contains { $0.shade != nil }
            case .bars(_, let shades): return shades.contains { $0 != nil }
            default: return false
            }
        }
    }

    func image() -> NSImage {
        let image = NSImage(size: CGSize(width: max(1, width), height: Self.height), flipped: false) { [self] _ in draw(isPlain ? .black : .labelColor); return true }
        image.isTemplate = isPlain
        // It has to follow a menu bar that turns from light to dark.
        image.cacheMode = .never
        return image
    }

    // MARK: Drawing

    func draw(_ ink: NSColor) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        var x: CGFloat = 0
        for piece in pieces {
            x += piece.gap
            let left = isRightToLeft ? width - x - piece.width : x
            context.saveGState()
            piece.draw(CGRect(x: left, y: 0, width: piece.width, height: Self.height), ink, isRightToLeft, context)
            context.restoreGState()
            x += piece.width
        }
    }

    // MARK: Measuring

    @MainActor private static var symbols: [String: NSImage] = [:]
    /// Nil when this macOS has no symbol of that name.
    @MainActor static func symbol(_ name: String, _ fill: Double?, _ size: CGFloat, _ isBold: Bool) -> NSImage? {
        // A dozen steps are more than any symbol has strokes.
        let fill = fill.map { (min(1, max(0, $0)) * 12).rounded() / 12 }, key = "\(name)|\(fill ?? -1)|\(size)|\(isBold)"
        if let known = symbols[key] { return known }
        let plain = fill.flatMap { NSImage(systemSymbolName: name, variableValue: $0, accessibilityDescription: nil) } ?? NSImage(systemSymbolName: name, accessibilityDescription: nil)
        guard let made = plain?.withSymbolConfiguration(.init(pointSize: size, weight: isBold ? .bold : .medium)) else { return nil }
        if symbols.count > 300 { symbols = [:] }
        symbols[key] = made
        return made
    }

    static func font(_ line: Line) -> NSFont {
        line.isName ? .systemFont(ofSize: line.size, weight: .semibold) : .monospacedDigitSystemFont(ofSize: line.size, weight: line.isBold ? .bold : .medium)
    }
    fileprivate static func typeset(_ line: Line) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: line.text, attributes: [
            .font: font(line), NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]))
    }
    static func width(_ line: Line) -> CGFloat { CGFloat(CTLineGetTypographicBounds(typeset(line), nil, nil, nil)).rounded(.up) }
}

private extension MenuBarPicture.Piece {
    @MainActor private static func symbolImage(_ name: String, _ fill: Double?, _ size: CGFloat, _ bold: Bool) -> NSImage? { MenuBarPicture.symbol(name, fill, size, bold) }

    func draw(_ rect: CGRect, _ ink: NSColor, _ isRightToLeft: Bool, _ context: CGContext) {
        let color = shade?.ink ?? ink, gauge: CGFloat = 14
        color.setFill(); color.setStroke()
        let box = CGRect(x: rect.minX, y: (rect.height - gauge) / 2, width: rect.width, height: gauge)
        switch kind {
        case .symbol(let name, let fill, let size, let bold):
            guard let image = MainActor.assumeIsolated({ Self.symbolImage(name, fill, size, bold) }) else { return }
            let place = CGRect(x: rect.midX - image.size.width / 2, y: rect.midY - image.size.height / 2, width: image.size.width, height: image.size.height)
            // Drawn in black and colored afterwards, so that a symbol's lighter strokes stay lighter.
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            image.draw(in: place)
            color.setFill()
            place.insetBy(dx: -1, dy: -1).fill(using: .sourceAtop)
            context.endTransparencyLayer()
        case .battery(let charge, let isCharging):
            let body = CGRect(x: rect.minX + 0.5, y: rect.midY - 5.5, width: rect.width - 3.5, height: 11)
            let outline = NSBezierPath(roundedRect: body, xRadius: 3.2, yRadius: 3.2)
            color.withAlphaComponent(0.5).setStroke(); outline.lineWidth = 1; outline.stroke()
            color.withAlphaComponent(0.5).setFill()
            NSBezierPath(roundedRect: CGRect(x: body.maxX + 1, y: rect.midY - 2, width: 1.5, height: 4), xRadius: 0.75, yRadius: 0.75).fill()
            let room = body.insetBy(dx: 1.8, dy: 1.8)
            color.setFill()
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            NSBezierPath(roundedRect: CGRect(x: room.minX, y: room.minY, width: max(1.5, room.width * min(1, max(0, charge))), height: room.height), xRadius: 1.6, yRadius: 1.6).fill()
            if isCharging {
                let bolt = NSBezierPath(), c = CGPoint(x: body.midX, y: body.midY)
                bolt.move(to: CGPoint(x: c.x + 1.3, y: c.y + 5)); bolt.line(to: CGPoint(x: c.x - 3, y: c.y - 0.7)); bolt.line(to: CGPoint(x: c.x - 0.3, y: c.y - 0.7))
                bolt.line(to: CGPoint(x: c.x - 1.3, y: c.y - 5)); bolt.line(to: CGPoint(x: c.x + 3, y: c.y + 0.7)); bolt.line(to: CGPoint(x: c.x + 0.3, y: c.y + 0.7)); bolt.close()
                // A thin gap keeps the bolt readable on a full battery and on an empty one.
                context.setBlendMode(.clear); bolt.lineWidth = 1.8; bolt.stroke(); context.setBlendMode(.normal)
                bolt.fill()
            }
            context.endTransparencyLayer()
        case .swatch(let paint):
            let path = NSBezierPath(roundedRect: CGRect(x: rect.minX + 0.5, y: rect.midY - 5.5, width: rect.width - 1, height: 11), xRadius: 3, yRadius: 3)
            paint.ink.setFill(); path.fill()
            ink.withAlphaComponent(0.35).setStroke(); path.lineWidth = 0.75; path.stroke()
        case .text(let lines):
            for (i, line) in lines.enumerated() {
                let set = MenuBarPicture.typeset(line), width = CGFloat(CTLineGetTypographicBounds(set, nil, nil, nil)), font = MenuBarPicture.font(line)
                // Digits and capitals sit on the middle of the bar, or of their half of it.
                let middle = lines.count == 1 ? rect.midY : i == 0 ? rect.midY + 5 : rect.midY - 4.8
                context.textMatrix = .identity
                context.textPosition = CGPoint(x: isRightToLeft ? rect.maxX - width : rect.minX, y: middle - font.capHeight / 2)
                context.setFillColor((line.shade?.ink ?? ink).withAlphaComponent(line.isName ? 0.75 : 1).cgColor)
                CTLineDraw(set, context)
            }
        case .graph(let values, let under):
            let frame = NSBezierPath(roundedRect: box, xRadius: 3, yRadius: 3)
            color.withAlphaComponent(0.16).setFill(); frame.fill()
            frame.addClip()
            color.setFill()
            if let under {
                area(values, CGRect(x: box.minX, y: box.midY, width: box.width, height: box.height / 2), up: true)
                color.withAlphaComponent(0.55).setFill()
                area(under, CGRect(x: box.minX, y: box.minY, width: box.width, height: box.height / 2), up: false)
            } else { area(values, box, up: true) }
        case .ring(let share):
            let line: CGFloat = 2.6, circle = box.insetBy(dx: line / 2, dy: line / 2), track = NSBezierPath(ovalIn: circle)
            color.withAlphaComponent(0.25).setStroke(); track.lineWidth = line; track.stroke()
            guard let share, share > 0 else { return }
            let arc = NSBezierPath()
            arc.appendArc(withCenter: CGPoint(x: circle.midX, y: circle.midY), radius: circle.width / 2, startAngle: 90, endAngle: 90 - 360 * min(1, share), clockwise: true)
            color.setStroke(); arc.lineWidth = line; arc.lineCapStyle = share < 1 ? .round : .butt; arc.stroke()
        case .bars(let shares, let shades):
            let (bar, gap) = Self.bar(shares.count)
            for i in shares.indices {
                let place = isRightToLeft ? shares.count - 1 - i : i, ink = (shades.indices.contains(i) ? shades[i]?.ink : nil) ?? color
                let full = CGRect(x: box.minX + CGFloat(place) * (bar + gap), y: box.minY, width: bar, height: box.height)
                ink.withAlphaComponent(0.22).setFill(); NSBezierPath(roundedRect: full, xRadius: bar / 3, yRadius: bar / 3).fill()
                guard let share = shares[i], share > 0 else { continue }
                ink.setFill(); NSBezierPath(roundedRect: CGRect(x: full.minX, y: full.minY, width: bar, height: max(1.5, full.height * min(1, share))), xRadius: bar / 3, yRadius: bar / 3).fill()
            }
        }
    }

    /// Time runs left to right in every language, and the newest value is at the right.
    private func area(_ values: [Double], _ box: CGRect, up: Bool) {
        guard values.count > 1 else { return }
        let step = box.width / CGFloat(max(1, SystemHistory.length - 1)), first = box.maxX - step * CGFloat(values.count - 1), base = up ? box.minY : box.maxY
        let path = NSBezierPath()
        path.move(to: CGPoint(x: first, y: base))
        for (i, value) in values.enumerated() {
            let tall = max(0.75, box.height * value)
            path.line(to: CGPoint(x: first + step * CGFloat(i), y: up ? base + tall : base - tall))
        }
        path.line(to: CGPoint(x: box.maxX, y: base)); path.close(); path.fill()
    }
}

extension MenuBarPicture.Piece {
    /// Many bars, such as those of the cores, are thinner.
    static func bar(_ count: Int) -> (width: CGFloat, gap: CGFloat) { count > 12 ? (2, 1) : count > 4 ? (3, 1) : (4.5, 2) }
}

extension SharedColor {
    var ink: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: 1) }
    init?(_ color: Color) {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        self.init(red: c.redComponent, green: c.greenComponent, blue: c.blueComponent)
    }
}

// MARK: - From faces to a picture

extension MenuBarPicture {
    typealias Entry = (part: MenuBarPart, face: MenuBarFace)

    @MainActor static func of(_ item: MenuBarItem, _ entries: [Entry], _ settings: MenuBarSettings) -> MenuBarPicture {
        var picture = MenuBarPicture(isRightToLeft: Store.shared.settings.language.isPersian)
        guard !entries.isEmpty else { return picture }
        if item.isCombined, item.join == .folded {
            let worst = entries.filter { $0.part.paint != .never }.map(\.face.level).max() ?? .normal
            picture.pieces = [symbol(item.glyph, nil, settings, settings.color(worst))]
        } else if entries.count > 1, item.join == .stack {
            for start in stride(from: 0, to: entries.count, by: 2) {
                let lines = entries[start..<min(start + 2, entries.count)].map { small($0, settings) }
                var piece = text(lines.map(\.line), widest: settings.steadyWidth ? lines.map(\.widest) : [])
                piece.gap = start == 0 ? 0 : item.gap
                picture.pieces.append(piece)
            }
        } else {
            for entry in entries {
                var pieces = pieces(entry.part, entry.face, settings)
                if !picture.pieces.isEmpty, !pieces.isEmpty { pieces[0].gap = item.gap }
                picture.pieces += pieces
            }
        }
        return picture
    }

    /// Everything one reading shows, by its style.
    @MainActor static func pieces(_ part: MenuBarPart, _ face: MenuBarFace, _ settings: MenuBarSettings) -> [Piece] {
        let style = part.style ?? part.kind.style, alert = part.paint == .never ? nil : settings.color(face.level)
        let shade = part.paint == .always ? alert ?? part.tint ?? part.kind.tint : alert
        var pieces: [Piece] = []
        if style.hasSymbol { pieces.append(picture(face, settings, shade)) }
        if style.hasGraph {
            let all = face.graph + (face.under ?? []), top = max(face.top ?? max(all.max() ?? 0, part.kind.graphFloor), 0.000_001)
            // Half points are as fine as a screen draws, so smaller changes draw nothing new.
            let step = face.under == nil ? 28.0 : 14.0
            func shares(_ values: [Double]) -> [Double] { values.map { (min(1, max(0, $0 / top)) * step).rounded() / step } }
            pieces.append(Piece(kind: .graph(shares(face.graph), under: face.under.map(shares)), width: settings.graphWidth, shade: shade))
        }
        if style.hasRing { pieces.append(Piece(kind: .ring(face.share.map { share -> Double in (min(1, max(0, share)) * 100).rounded() / 100 }), width: gauge, shade: shade)) }
        if style.hasBars {
            let bars = face.bars.isEmpty ? [MenuBarFace.Bar()] : face.bars, size = Piece.bar(bars.count)
            let shares: [Double?] = bars.map { bar in bar.share.map { (share: Double) -> Double in (min(1, max(0, share)) * 28).rounded() / 28 } }
            pieces.append(Piece(kind: .bars(shares, bars.map { part.paint == .never ? nil : settings.color($0.level) }),
                                width: CGFloat(bars.count) * (size.width + size.gap) - size.gap, shade: part.paint == .always ? part.tint ?? part.kind.tint : nil))
        }
        if style.hasFigure, face.lines.contains(where: { !$0.isEmpty }) {
            let size = settings.textSize, bold = settings.isBold
            var lines: [Line], widest = settings.steadyWidth ? face.widest : []
            if style == .nameFigure {
                let figure = face.lines.joined(separator: " ")
                lines = [Line(text: part.kind.short, size: max(6.5, size * 0.58), isName: true, shade: alert), Line(text: figure, size: size * 0.84, isBold: bold, shade: alert)]
                widest = widest.isEmpty ? [] : [part.kind.short, widest.joined(separator: " ")]
            } else {
                // Two lines share the height of the bar, whatever size one alone has.
                let each = face.lines.count > 1 ? min(9.5, size * 0.78) : size
                lines = face.lines.prefix(2).map { Line(text: $0, size: each, isBold: bold, shade: alert) }
            }
            pieces.append(text(lines, widest: widest))
        }
        // Something has to be there to click on.
        if pieces.isEmpty { pieces = [picture(face, settings, shade)] }
        for i in pieces.indices.dropFirst() { pieces[i].gap = 4 }
        return pieces
    }

    /// Its name and figure on one small line.
    @MainActor private static func small(_ entry: Entry, _ settings: MenuBarSettings) -> (line: Line, widest: String) {
        let figure = entry.face.lines.filter { !$0.isEmpty }.joined(separator: " "), widest = entry.face.widest.joined(separator: " ")
        let line = Line(text: "\(entry.part.kind.short) \(figure.isEmpty ? "–" : figure)", size: min(9.5, settings.textSize * 0.78), isBold: settings.isBold, shade: entry.part.paint == .never ? nil : settings.color(entry.face.level))
        return (line, widest.isEmpty ? "" : "\(entry.part.kind.short) \(widest)")
    }

    @MainActor private static func picture(_ face: MenuBarFace, _ settings: MenuBarSettings, _ shade: SharedColor?) -> Piece {
        switch face.picture {
        case .battery(let charge, let isCharging): Piece(kind: .battery((charge * 50).rounded() / 50, isCharging: isCharging), width: 25, shade: shade)
        case .color(let color): Piece(kind: .swatch(color), width: 13)
        case .none: symbol(face.symbol, face.fill, settings, shade)
        }
    }

    @MainActor private static func symbol(_ name: String, _ fill: Double?, _ settings: MenuBarSettings, _ shade: SharedColor?) -> Piece {
        let size = CGFloat(settings.textSize + 1.5), name = Self.symbol(name, nil, size, settings.isBold) == nil ? "questionmark.square.dashed" : name
        let width: CGFloat = Self.symbol(name, fill, size, settings.isBold)?.size.width ?? size
        // Filled and hollow versions differ a little; what stands beside them shouldn't move.
        return Piece(kind: .symbol(name, fill: fill, size: size, isBold: settings.isBold), width: (settings.steadyWidth ? max(width, size * 1.3) : width).rounded(.up), shade: shade)
    }

    @MainActor private static func text(_ lines: [Line], widest: [String]) -> Piece {
        var width = lines.map(Self.width).max() ?? 0
        for (line, text) in zip(lines, widest) { var line = line; line.text = digits(text); width = max(width, Self.width(line)) }
        return Piece(kind: .text(lines), width: width)
    }
    /// The widest figures are written with Latin digits in some places.
    @MainActor private static func digits(_ text: String) -> String {
        guard Store.shared.settings.language.isPersian else { return text }
        return String(text.map { c in c.isASCII ? c.wholeNumberValue.flatMap { UnicodeScalar(0x06F0 + UInt32($0)).map(Character.init) } ?? c : c })
    }
}

extension MenuBarSettings {
    func color(_ level: MenuBarLevel) -> SharedColor? { switch level { case .normal: nil; case .warn: warnColor; case .alarm: alarmColor } }
}

extension MenuBarKind {
    /// Its color when it is always colored and the user chose none.
    var tint: SharedColor {
        let hex = switch self {
        case .cpu, .overview, .network, .wifi: "#0A84FF"
        case .memory, .battery, .deviceBatteries, .vpn, .docker: "#30D158"
        case .gpu, .aiUsage, .appearance: "#BF5AF2"
        case .disk, .ping, .uptime, .devServers: "#64D2FF"
        case .sensors, .stopwatch, .timers, .sunMoon, .reminders: "#FF9F0A"
        case .calendar, .date, .countdown, .nowPlaying: "#FF375F"
        case .keepAwake, .notes, .git, .todos: "#E5A50A"
        case .worldClocks, .shelf, .colors, .eject: "#5E9EA0"
        }
        return SharedColor(hex: hex) ?? SharedColor(red: 0.04, green: 0.52, blue: 1)
    }
    /// The least a graph's top stands for, so that a trickle doesn't look like a flood.
    var graphFloor: Double {
        switch self { case .network: 20_000; case .disk: 200_000; case .ping: 40; default: 0 }
    }
}

/// An item's picture inside a SwiftUI view, in the color of the text around it.
struct MenuBarPictureView: NSViewRepresentable {
    let picture: MenuBarPicture
    func makeNSView(context: Context) -> Drawing { Drawing() }
    func updateNSView(_ view: Drawing, context: Context) { if view.picture != picture { view.picture = picture; view.needsDisplay = true; view.invalidateIntrinsicContentSize() } }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Drawing, context: Context) -> CGSize? { CGSize(width: max(1, picture.width), height: MenuBarPicture.height) }

    final class Drawing: NSView {
        var picture = MenuBarPicture()
        override var intrinsicContentSize: NSSize { NSSize(width: max(1, picture.width), height: MenuBarPicture.height) }
        override func draw(_ dirtyRect: NSRect) { picture.draw(.labelColor) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func isAccessibilityElement() -> Bool { false }
    }
}
