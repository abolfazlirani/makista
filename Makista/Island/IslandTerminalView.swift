import AppKit
import SwiftUI

struct IslandTerminal: View {
    private var session: IslandTerminalSession { .shared }
    private var settings: IslandSettings { IslandController.shared.settings }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Text(verbatim: session.title).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer()
                if session.state == .running {
                    Button { session.end() } label: { Image(systemName: "stop.circle") }.buttonStyle(IslandIconStyle(size: 20))
                        .help(t("End the shell", "پایان دادن به شِل")).accessibilityLabel(t("End the shell", "پایان دادن به شِل"))
                }
            }
            switch session.state {
            case .running: picture
            case .ended(let code):
                picture
                HStack {
                    Text(code == 0 ? t("The shell has ended.", "شِل تمام شد.") : t("The shell ended with code \(number(Int(code))).", "شِل با کد \(number(Int(code))) تمام شد.")).font(.system(size: 11)).foregroundStyle(.secondary)
                    Button(t("Start Again", "شروع دوباره")) { session.start() }.buttonStyle(IslandTextStyle())
                }
            case .failed(let reason):
                IslandEmpty(symbol: "terminal", title: t("The shell didn’t start", "شِل اجرا نشد"), advice: reason) { Button(t("Try Again", "دوباره")) { session.start() }.buttonStyle(IslandTextStyle()) }
            case .idle:
                IslandEmpty(symbol: "terminal", title: t("No shell is running", "شِلی در حال اجرا نیست"), advice: t("It starts your own login shell, with your own settings.", "شِل خودتان را با تنظیمات خودتان اجرا می‌کند.")) {
                    Button(t("Start", "شروع")) { session.start() }.buttonStyle(IslandTextStyle(isMain: true))
                }
            }
        }
    }
    private var picture: some View {
        IslandTerminalPicture(fontSize: settings.terminalFont, optionIsMeta: settings.terminalOptionIsMeta, isDark: settings.look == .black, wantsCursor: IslandController.shared.model.wantsCursor)
            .environment(\.layoutDirection, .leftToRight)
    }
}

private struct IslandTerminalPicture: NSViewRepresentable {
    let fontSize: Double
    let optionIsMeta: Bool
    let isDark: Bool
    let wantsCursor: Bool
    func makeNSView(context: Context) -> IslandTerminalView {
        let view = IslandTerminalView()
        IslandTerminalSession.shared.view = view
        IslandTerminalSession.shared.refresh()
        return view
    }
    func updateNSView(_ view: IslandTerminalView, context: Context) {
        view.setFont(fontSize)
        view.optionIsMeta = optionIsMeta
        view.forcesDark = isDark
        if wantsCursor { DispatchQueue.main.async { if view.window?.isKeyWindow == true { view.window?.makeFirstResponder(view) }; IslandController.shared.model.wantsCursor = false } }
    }
}

/// Draws the terminal's grid and turns keys into what programs expect.
final class IslandTerminalView: NSView, NSTextInputClient {
    var optionIsMeta = false
    var forcesDark = true { didSet { if forcesDark != oldValue { needsDisplay = true } } }
    private var session: IslandTerminalSession { .shared }
    private var fontSize = 0.0
    private var fonts: [NSFont] = []
    private(set) var cell = CGSize(width: 7, height: 15)
    private var ascent: CGFloat = 12
    /// Lines scrolled back from the newest.
    private var back = 0
    private var scrollRest: CGFloat = 0
    private var lastPushed = 0
    private var marked = ""
    private struct Place: Equatable, Comparable { var line: Int; var column: Int; static func < (a: Place, b: Place) -> Bool { (a.line, a.column) < (b.line, b.column) } }
    /// Counted from the first line ever, so a selection stays on its text while more arrives.
    private var selection: (from: Place, to: Place)?
    private static let inset: CGFloat = 6

    override init(frame: NSRect) {
        super.init(frame: frame)
        setFont(12)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        setAccessibilityElement(true)
        setAccessibilityRole(.textArea)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var needsPanelToBecomeKey: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; marked = ""; return true }
    override func accessibilityLabel() -> String? { t("Terminal", "ترمینال") }
    override func accessibilityValue() -> Any? { session.screen.visibleText }

    func setFont(_ size: Double) {
        let size = min(max(size, 8), 28)
        guard size != fontSize else { return }
        fontSize = size
        let plain = NSFont.monospacedSystemFont(ofSize: size, weight: .regular), bold = NSFont.monospacedSystemFont(ofSize: size, weight: .bold)
        let manager = NSFontManager.shared
        fonts = [plain, bold, manager.convert(plain, toHaveTrait: .italicFontMask), manager.convert(bold, toHaveTrait: .italicFontMask)]
        ascent = ceil(plain.ascender)
        cell = CGSize(width: ("M" as NSString).size(withAttributes: [.font: plain]).width, height: ceil(plain.ascender - plain.descender + plain.leading) + 1)
        fitGrid()
        needsDisplay = true
    }
    override func setFrameSize(_ newSize: NSSize) { super.setFrameSize(newSize); fitGrid() }
    private func fitGrid() {
        guard bounds.width > 60, bounds.height > 20 else { return }
        session.resize(columns: Int((bounds.width - Self.inset * 2) / cell.width), rows: Int((bounds.height - Self.inset * 2) / cell.height))
    }

    func screenChanged() {
        let screen = session.screen
        // Someone reading further up stays on the same lines.
        if back > 0 { back = min(screen.history.count, back + max(0, screen.pushed - lastPushed)) }
        lastPushed = screen.pushed
        needsDisplay = true
    }

    // MARK: Drawing

    private static let basic: [UInt32] = [0x1D1F21, 0xE5534B, 0x57AB5A, 0xC69026, 0x539BF5, 0xB083F0, 0x39C5CF, 0xC9D1D9, 0x6E7681, 0xFF7B72, 0x7EE787, 0xE3B341, 0x79C0FF, 0xD2A8FF, 0x76E3EA, 0xFFFFFF]
    static func color(_ index: UInt8) -> NSColor {
        func rgb(_ r: Int, _ g: Int, _ b: Int) -> NSColor { NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1) }
        let i = Int(index)
        if i < 16 { let v = Int(basic[i]); return rgb(v >> 16 & 255, v >> 8 & 255, v & 255) }
        if i < 232 { let steps = [0, 95, 135, 175, 215, 255], n = i - 16; return rgb(steps[n / 36], steps[n / 6 % 6], steps[n % 6]) }
        let gray = 8 + (i - 232) * 10
        return rgb(gray, gray, gray)
    }
    private static func color(_ ink: IslandTerminalScreen.Ink) -> NSColor? {
        switch ink {
        case .normal: nil
        case .indexed(let i): color(i)
        case .rgb(let r, let g, let b): NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
        }
    }

    private func colors(_ style: IslandTerminalScreen.Style) -> (ink: NSColor, paper: NSColor?) {
        let normal: NSColor = forcesDark ? NSColor(white: 0.93, alpha: 1) : .labelColor
        var ink = style.ink
        // Bold lifts the eight basic colors to their brighter twins, as most terminals do.
        if style.bold, case .indexed(let i) = ink, i < 8 { ink = .indexed(i + 8) }
        var front = Self.color(ink) ?? normal, behind = Self.color(style.paper)
        if style.inverse { (front, behind) = (behind ?? (forcesDark ? .black : .windowBackgroundColor), front) }
        if style.dim { front = front.withAlphaComponent(0.6) }
        if style.hidden { front = .clear }
        return (front, behind)
    }

    /// Letters that join or run right to left are drawn as whole words, or they would come out unreadable.
    private static func joins(_ text: String) -> Bool {
        guard let v = text.unicodeScalars.first?.value else { return false }
        return (0x0590...0x08FF).contains(v) || (0xFB1D...0xFDFF).contains(v) || (0xFE70...0xFEFE).contains(v)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let screen = session.screen, first = screen.lineCount - screen.rows - back, dropped = screen.pushed - screen.history.count
        (forcesDark ? NSColor.white.withAlphaComponent(0.05) : NSColor.labelColor.withAlphaComponent(0.05)).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
        context.saveGState()
        context.clip(to: bounds)
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for row in 0..<screen.rows {
            guard let line = screen.line(first + row) else { continue }
            let y = Self.inset + CGFloat(row) * cell.height
            guard y < bounds.maxY else { break }
            draw(line, at: y, in: context)
            drawSelection(first + row + dropped, columns: line.cells.count, y: y)
        }
        drawCursor(screen, in: context)
        context.restoreGState()
    }

    private func draw(_ line: IslandTerminalScreen.Line, at y: CGFloat, in context: CGContext) {
        let cells = line.cells
        var i = 0
        while i < cells.count {
            let style = cells[i].style, joined = Self.joins(cells[i].text)
            var end = i + 1
            if joined {
                // Spaces inside a phrase belong to it; those after it don't.
                var look = end
                while look < cells.count, cells[look].style == style, Self.joins(cells[look].text) || cells[look].text == " " { look += 1; if Self.joins(cells[look - 1].text) { end = look } }
            } else if !cells[i].isWide {
                while end < cells.count, cells[end].style == style, !cells[end].isWide, !Self.joins(cells[end].text), cells[end].text.utf8.count == 1, cells[i].text.utf8.count == 1 { end += 1 }
            } else { end = min(cells.count, i + 2) }
            let x = Self.inset + CGFloat(i) * cell.width, width = CGFloat(end - i) * cell.width
            let (ink, paper) = colors(style)
            if let paper { paper.setFill(); CGRect(x: x, y: y, width: width, height: cell.height).fill() }
            let text = cells[i..<end].map(\.text).joined()
            if !text.allSatisfy({ $0 == " " }) || style.underline || style.struck { draw(text, style, ink, x: x, y: y, width: width, fits: joined, in: context) }
            i = end
        }
    }

    private func draw(_ text: String, _ style: IslandTerminalScreen.Style, _ ink: NSColor, x: CGFloat, y: CGFloat, width: CGFloat, fits: Bool, in context: CGContext) {
        let font = fonts[(style.bold ? 1 : 0) + (style.italic ? 2 : 0)]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: ink, .ligature: 0]))
        context.saveGState()
        context.translateBy(x: x, y: y + ascent)
        if fits {
            // Joined writing has widths of its own; it is pressed into its cells when it is wider.
            let own = CTLineGetTypographicBounds(line, nil, nil, nil)
            if own > Double(width), own > 0 { context.scaleBy(x: width / own, y: 1) }
        }
        context.textPosition = .zero
        CTLineDraw(line, context)
        context.restoreGState()
        ink.setFill()
        if style.underline { CGRect(x: x, y: y + ascent + 1.5, width: width, height: 1).fill() }
        if style.struck { CGRect(x: x, y: y + ascent * 0.65, width: width, height: 1).fill() }
    }

    private func drawCursor(_ screen: IslandTerminalScreen, in context: CGContext) {
        let row = screen.cursor.row + back
        guard screen.isCursorVisible, session.state == .running, row < screen.rows else { return }
        let area = CGRect(x: Self.inset + CGFloat(screen.cursor.column) * cell.width, y: Self.inset + CGFloat(row) * cell.height, width: cell.width, height: cell.height)
        let color: NSColor = forcesDark ? .white : .labelColor
        if !marked.isEmpty {
            draw(marked, IslandTerminalScreen.Style(underline: true), color, x: area.minX, y: area.minY, width: CGFloat(marked.count) * cell.width, fits: true, in: context)
        } else if window?.firstResponder === self, window?.isKeyWindow == true { color.withAlphaComponent(0.55).setFill(); area.fill(using: .sourceOver) }
        else { color.withAlphaComponent(0.6).setStroke(); NSBezierPath(rect: area.insetBy(dx: 0.5, dy: 0.5)).stroke() }
    }

    private func drawSelection(_ line: Int, columns: Int, y: CGFloat) {
        guard let range = columnsSelected(line, columns) else { return }
        NSColor.selectedTextBackgroundColor.withAlphaComponent(0.5).setFill()
        CGRect(x: Self.inset + CGFloat(range.lowerBound) * cell.width, y: y, width: CGFloat(range.count) * cell.width, height: cell.height).fill(using: .sourceOver)
    }
    private func columnsSelected(_ line: Int, _ columns: Int) -> Range<Int>? {
        guard let selection else { return nil }
        let a = min(selection.from, selection.to), b = max(selection.from, selection.to)
        guard a != b, line >= a.line, line <= b.line else { return nil }
        let start = line == a.line ? min(a.column, columns) : 0, end = line == b.line ? min(b.column, columns) : columns
        return start < end ? start..<end : nil
    }

    // MARK: Mouse

    private func place(_ event: NSEvent) -> Place {
        let point = convert(event.locationInWindow, from: nil), screen = session.screen
        let row = min(max(0, Int((point.y - Self.inset) / cell.height)), screen.rows - 1)
        return Place(line: screen.lineCount - screen.rows - back + row + screen.pushed - screen.history.count, column: min(max(0, Int(((point.x - Self.inset) / cell.width).rounded())), screen.columns))
    }
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let start = place(event)
        selection = (start, start)
        if event.clickCount == 2 { selectWord(event) } else if event.clickCount > 2 { selection = (Place(line: start.line, column: 0), Place(line: start.line, column: session.screen.columns)) }
        needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) { selection?.to = place(event); needsDisplay = true }
    private func selectWord(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil), screen = session.screen, line = place(event).line, dropped = screen.pushed - screen.history.count
        guard let cells = screen.line(line - dropped)?.cells, !cells.isEmpty else { return }
        let column = min(max(0, Int((point.x - Self.inset) / cell.width)), cells.count - 1)
        var a = column, b = column
        while a > 0, cells[a - 1].text != " " { a -= 1 }
        while b < cells.count, cells[b].text != " " { b += 1 }
        selection = (Place(line: line, column: a), Place(line: line, column: b))
    }
    override func scrollWheel(with event: NSEvent) {
        let screen = session.screen
        scrollRest += event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / cell.height : event.scrollingDeltaY * 3
        let steps = Int(scrollRest)
        guard steps != 0 else { return }
        scrollRest -= CGFloat(steps)
        if screen.isAlternate {
            // Programs such as less have no history here; they scroll with the arrow keys.
            let key = (screen.arrowsAreApplication ? "\u{1B}O" : "\u{1B}[") + (steps > 0 ? "A" : "B")
            session.send(String(repeating: key, count: min(abs(steps), 10)))
        } else { back = min(max(0, back + steps), screen.history.count); needsDisplay = true }
    }

    // MARK: Copy and paste

    private var selectedText: String {
        let screen = session.screen, dropped = screen.pushed - screen.history.count
        guard let selection else { return "" }
        var text = ""
        for line in min(selection.from, selection.to).line...max(selection.from, selection.to).line {
            guard let content = screen.line(line - dropped), let range = columnsSelected(line, content.cells.count) else { continue }
            var part = content.cells[range].map(\.text).joined()
            if range.upperBound == content.cells.count, !content.wraps { while part.last == " " { part.removeLast() } }
            text += part + (range.upperBound == content.cells.count && content.wraps ? "" : "\n")
        }
        if text.last == "\n" { text.removeLast() }
        return text
    }
    @objc func copy(_ sender: Any?) {
        let text = selectedText
        guard !text.isEmpty else { return }
        WidgetClipboard.copy(text)
    }
    @objc func paste(_ sender: Any?) { if let text = NSPasteboard.general.string(forType: .string) { send(pasted: text) } }
    override func selectAll(_ sender: Any?) {
        let screen = session.screen, dropped = screen.pushed - screen.history.count
        selection = (Place(line: dropped, column: 0), Place(line: dropped + screen.lineCount - 1, column: screen.columns))
        needsDisplay = true
    }
    /// Control characters are taken out, so pasted text can't end the paste early and run something.
    static func clean(_ text: String) -> String {
        String(String.UnicodeScalarView(text.replacingOccurrences(of: "\r\n", with: "\r").replacingOccurrences(of: "\n", with: "\r").unicodeScalars.filter { $0 == "\r" || $0 == "\t" || $0.value >= 0x20 && !(0x7F...0x9F).contains($0.value) }))
    }
    private func send(pasted text: String) {
        let text = Self.clean(text)
        session.send(session.screen.bracketsPaste ? "\u{1B}[200~" + text + "\u{1B}[201~" : text)
        back = 0
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        for (title, action) in [(t("Copy", "کپی"), #selector(copy(_:))), (t("Paste", "چسباندن"), #selector(paste(_:))), (t("Select All", "انتخاب همه"), #selector(selectAll(_:)))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        return menu
    }

    // MARK: Keys

    /// What a key sends, or nil when it is ordinary text.
    static func bytes(for key: UInt16, characters: String?, flags: NSEvent.ModifierFlags, application: Bool, optionIsMeta: Bool) -> String? {
        let shift = flags.contains(.shift), option = flags.contains(.option), control = flags.contains(.control)
        let modifier = 1 + (shift ? 1 : 0) + (option ? 2 : 0) + (control ? 4 : 0)
        func arrow(_ letter: String) -> String { modifier > 1 ? "\u{1B}[1;\(modifier)\(letter)" : (application ? "\u{1B}O" : "\u{1B}[") + letter }
        func page(_ n: Int) -> String { modifier > 1 ? "\u{1B}[\(n);\(modifier)~" : "\u{1B}[\(n)~" }
        switch key {
        case 126: return arrow("A")
        case 125: return arrow("B")
        case 124: return option && !shift && !control ? "\u{1B}f" : arrow("C")
        case 123: return option && !shift && !control ? "\u{1B}b" : arrow("D")
        case 115: return arrow("H")
        case 119: return arrow("F")
        case 116: return page(5)
        case 121: return page(6)
        case 117: return page(3)
        case 51: return option ? "\u{1B}\u{7F}" : control ? "\u{08}" : "\u{7F}"
        case 36, 76: return option ? "\u{1B}\r" : "\r"
        case 48: return shift ? "\u{1B}[Z" : "\t"
        case 53: return "\u{1B}"
        case 122: return modifier > 1 ? "\u{1B}[1;\(modifier)P" : "\u{1B}OP"
        case 120: return modifier > 1 ? "\u{1B}[1;\(modifier)Q" : "\u{1B}OQ"
        case 99: return modifier > 1 ? "\u{1B}[1;\(modifier)R" : "\u{1B}OR"
        case 118: return modifier > 1 ? "\u{1B}[1;\(modifier)S" : "\u{1B}OS"
        case 96: return page(15)
        case 97: return page(17)
        case 98: return page(18)
        case 100: return page(19)
        case 101: return page(20)
        case 109: return page(21)
        case 103: return page(23)
        case 111: return page(24)
        default: break
        }
        guard let scalar = characters?.lowercased().unicodeScalars.first else { return nil }
        if control {
            let code: UInt8? = switch scalar {
            case "a"..."z": UInt8(scalar.value - 0x60)
            case "@", " ", "2": 0
            case "[", "3": 0x1B
            case "\\", "4": 0x1C
            case "]", "5": 0x1D
            case "^", "6": 0x1E
            case "_", "-", "/", "7": 0x1F
            case "8": 0x7F
            default: nil
            }
            if let code { return (option ? "\u{1B}" : "") + String(Unicode.Scalar(code)) }
        }
        if option, optionIsMeta, let characters { return "\u{1B}" + characters }
        return nil
    }

    override func keyDown(with event: NSEvent) {
        NSCursor.setHiddenUntilMouseMoves(true)
        // Control and a letter should work on a Persian keyboard as well, where the key's own character is Persian.
        var plain = event.charactersIgnoringModifiers
        if event.modifierFlags.contains(.control), plain?.unicodeScalars.first.map({ !$0.isASCII }) ?? true { plain = event.characters(byApplyingModifiers: .command) }
        if marked.isEmpty, !event.modifierFlags.contains(.command),
           let text = Self.bytes(for: event.keyCode, characters: plain, flags: event.modifierFlags, application: session.screen.arrowsAreApplication, optionIsMeta: optionIsMeta) {
            typed(text)
        } else { interpretKeyEvents([event]) }
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command else { return super.performKeyEquivalent(with: event) }
        // By key, so they work with every keyboard language.
        switch letter(event) {
        case "c": copy(nil)
        case "v": paste(nil)
        case "a": selectAll(nil)
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
    private func letter(_ event: NSEvent) -> String? { event.characters(byApplyingModifiers: .command)?.lowercased() }
    /// A new line or tab that arrives as text, as from tools that type for the user, comes here rather than as its own key.
    override func doCommand(by selector: Selector) {
        switch selector {
        case #selector(insertNewline(_:)): typed("\r")
        case #selector(insertTab(_:)): typed("\t")
        default: break
        }
    }
    private func typed(_ text: String) { back = 0; selection = nil; session.send(text) }

    // MARK: Text input, for dead keys and input methods

    func insertText(_ string: Any, replacementRange: NSRange) {
        marked = ""
        typed((string as? NSAttributedString)?.string ?? string as? String ?? "")
    }
    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) { marked = (string as? NSAttributedString)?.string ?? string as? String ?? ""; needsDisplay = true }
    func unmarkText() { marked = ""; needsDisplay = true }
    func selectedRange() -> NSRange { NSRange(location: 0, length: 0) }
    func markedRange() -> NSRange { marked.isEmpty ? NSRange(location: NSNotFound, length: 0) : NSRange(location: 0, length: marked.utf16.count) }
    func hasMarkedText() -> Bool { !marked.isEmpty }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func characterIndex(for point: NSPoint) -> Int { NSNotFound }
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        let cursor = session.screen.cursor
        let area = CGRect(x: Self.inset + CGFloat(cursor.column) * cell.width, y: Self.inset + CGFloat(cursor.row) * cell.height, width: cell.width, height: cell.height)
        return window?.convertToScreen(convert(area, to: nil)) ?? .zero
    }
}
