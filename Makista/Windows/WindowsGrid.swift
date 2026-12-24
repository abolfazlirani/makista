import AppKit
import MakistaKit
import SwiftUI

/// A block of cells. One corner stays where the choice began, the other follows the pointer or the keys.
struct WindowGridChoice: Equatable {
    var columns: Int, rows: Int
    var from: (x: Int, y: Int), to: (x: Int, y: Int)

    init(columns: Int, rows: Int) {
        self.columns = columns; self.rows = rows
        from = (0, 0); to = (max(0, columns / 2 - 1), rows - 1)
    }
    static func == (a: Self, b: Self) -> Bool { a.columns == b.columns && a.rows == b.rows && a.from == b.from && a.to == b.to }

    var x: ClosedRange<Int> { min(from.x, to.x)...max(from.x, to.x) }
    var y: ClosedRange<Int> { min(from.y, to.y)...max(from.y, to.y) }
    func contains(_ column: Int, _ row: Int) -> Bool { x.contains(column) && y.contains(row) }

    var unit: CGRect {
        CGRect(x: Double(x.lowerBound) / Double(columns), y: Double(y.lowerBound) / Double(rows), width: Double(x.count) / Double(columns), height: Double(y.count) / Double(rows))
    }

    mutating func move(_ dx: Int, _ dy: Int) {
        let dx = min(max(dx, -x.lowerBound), columns - 1 - x.upperBound), dy = min(max(dy, -y.lowerBound), rows - 1 - y.upperBound)
        from.x += dx; to.x += dx; from.y += dy; to.y += dy
    }
    mutating func stretch(_ dx: Int, _ dy: Int) {
        to.x = min(max(to.x + dx, 0), columns - 1); to.y = min(max(to.y + dy, 0), rows - 1)
    }
    static func cell(at p: CGPoint, in size: CGSize, columns: Int, rows: Int) -> (x: Int, y: Int) {
        (min(max(Int(p.x / max(size.width, 1) * Double(columns)), 0), columns - 1), min(max(Int(p.y / max(size.height, 1) * Double(rows)), 0), rows - 1))
    }
}

@MainActor @Observable final class WindowGridModel {
    var choice = WindowGridChoice(columns: 6, rows: 4)
    var display: DeskDisplay?
    var app = ""
    var canSwitchDisplay = false
    var name: String {
        let portrait = display?.isPortrait ?? false
        if let place = WindowPlace.matching(choice.unit, portrait: portrait) { return place.title(portrait: portrait) }
        return t("\(number(choice.x.count)) × \(number(choice.y.count)) cells", "\(number(choice.x.count)) در \(number(choice.y.count)) خانه")
    }
}

/// A small screen of cells. Drag across them, or use the keys.
struct WindowGridView: View {
    @Bindable var model: WindowGridModel
    var pick: () -> Void
    var nextDisplay: () -> Void
    var close: () -> Void

    private var size: CGSize {
        let f = model.display?.frame.size ?? CGSize(width: 16, height: 10)
        guard f.width > 0, f.height > 0 else { return CGSize(width: 380, height: 238) }
        let scale = min(380 / f.width, 300 / f.height)
        return CGSize(width: (f.width * scale).rounded(), height: (f.height * scale).rounded())
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.name).font(.headline).contentTransition(.opacity)
                    Text(model.canSwitchDisplay ? "\(model.app) · \(model.display?.name ?? "")" : model.app).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                if model.canSwitchDisplay {
                    Button(action: nextDisplay) { Image(systemName: "display.2") }.buttonStyle(.borderless).help(t("Next display (Tab)", "نمایشگر بعدی (Tab)")).accessibilityLabel(t("Next display", "نمایشگر بعدی"))
                }
                Button(action: close) { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless).foregroundStyle(.secondary)
                    .help(t("Close (Esc)", "بستن (Esc)")).accessibilityLabel(t("Close", "بستن"))
            }
            cells
            Text(t("Drag across the cells. Or: arrows move, ⇧ and arrows stretch, Return places.", "روی خانه‌ها بکشید. یا: فلش‌ها جابه‌جا می‌کنند، ⇧ و فلش اندازه را عوض می‌کند، Return می‌چیند."))
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: max(size.width, 300))
        .padding(18)
        .glass(26)
    }

    private var cells: some View {
        let c = model.choice
        return Canvas { context, area in
            let w = area.width / Double(c.columns), h = area.height / Double(c.rows)
            for column in 0..<c.columns {
                for row in 0..<c.rows {
                    let cell = Path(roundedRect: CGRect(x: Double(column) * w + 2, y: Double(row) * h + 2, width: w - 4, height: h - 4), cornerRadius: 6)
                    context.fill(cell, with: c.contains(column, row) ? .style(.tint) : .style(.primary.opacity(0.1)))
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(.rect)
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { drag in
                let cell = { WindowGridChoice.cell(at: $0, in: size, columns: c.columns, rows: c.rows) }
                var new = c
                new.from = cell(drag.startLocation); new.to = cell(drag.location)
                if new != model.choice { model.choice = new }
            }
            .onEnded { _ in pick() })
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement()
        .accessibilityLabel(t("Part of the screen", "بخش صفحه"))
        .accessibilityValue(Self.spoken(model))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { pick() }
        .accessibilityAction(named: t("Move left", "جابه‌جایی به چپ")) { model.choice.move(-1, 0) }
        .accessibilityAction(named: t("Move right", "جابه‌جایی به راست")) { model.choice.move(1, 0) }
        .accessibilityAction(named: t("Move up", "جابه‌جایی به بالا")) { model.choice.move(0, -1) }
        .accessibilityAction(named: t("Move down", "جابه‌جایی به پایین")) { model.choice.move(0, 1) }
        .accessibilityAction(named: t("Wider", "پهن‌تر")) { model.choice.stretch(1, 0) }
        .accessibilityAction(named: t("Narrower", "باریک‌تر")) { model.choice.stretch(-1, 0) }
        .accessibilityAction(named: t("Taller", "بلندتر")) { model.choice.stretch(0, 1) }
        .accessibilityAction(named: t("Shorter", "کوتاه‌تر")) { model.choice.stretch(0, -1) }
    }

    static func spoken(_ m: WindowGridModel) -> String {
        let c = m.choice
        return m.name + t(", columns \(number(c.x.lowerBound + 1)) to \(number(c.x.upperBound + 1)), rows \(number(c.y.lowerBound + 1)) to \(number(c.y.upperBound + 1))",
                          "، ستون \(number(c.x.lowerBound + 1)) تا \(number(c.x.upperBound + 1))، ردیف \(number(c.y.lowerBound + 1)) تا \(number(c.y.upperBound + 1))")
    }
}

/// The panel the grid lives in. It takes the keyboard for its arrows while it is open, but the app in front stays in front.
final class WindowGridPanel: NSPanel {
    var onKey: (NSEvent) -> Bool = { _ in false }
    var onLeave: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        canHide = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    }
    override func sendEvent(_ event: NSEvent) { if event.type == .keyDown, onKey(event) { return }; super.sendEvent(event) }
    override func cancelOperation(_ sender: Any?) { onLeave() }
    override func resignKey() { super.resignKey(); onLeave() }
}

/// What a key means to the grid.
enum WindowGridKey: Equatable {
    case move(Int, Int), stretch(Int, Int), pick, nextDisplay, close
    init?(code: UInt16, shift: Bool) {
        let arrows: [UInt16: (Int, Int)] = [123: (-1, 0), 124: (1, 0), 125: (0, 1), 126: (0, -1)]
        if let (x, y) = arrows[code] { self = shift ? .stretch(x, y) : .move(x, y); return }
        switch code {
        case 36, 76, 49: self = .pick
        case 48: self = .nextDisplay
        case 53: self = .close
        default: return nil
        }
    }
}
