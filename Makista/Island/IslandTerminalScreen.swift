import Foundation

/// The text grid of a terminal and the parser that fills it: what a VT100 does, with the xterm additions
/// today's shells and full-screen programs rely on. It draws nothing and knows nothing about processes.
struct IslandTerminalScreen {
    enum Ink: Equatable, Hashable { case normal, indexed(UInt8), rgb(UInt8, UInt8, UInt8) }
    struct Style: Equatable, Hashable {
        var ink = Ink.normal, paper = Ink.normal
        var bold = false, dim = false, italic = false, underline = false, inverse = false, hidden = false, struck = false
    }
    struct Cell: Equatable {
        /// Empty for the second half of a wide character.
        var text = " "
        var style = Style()
        var isWide = false
    }
    struct Line: Equatable {
        var cells: [Cell]
        /// The next line goes on where this one ran out of room.
        var wraps = false
    }
    struct Cursor: Equatable { var row = 0, column = 0, style = Style(), usesLines = false, isOrigin = false }

    private(set) var columns: Int
    private(set) var rows: Int
    private(set) var lines: [Line]
    private(set) var history: [Line] = []
    /// Lines that ever went into the history, so a view can keep its place while old ones fall off.
    private(set) var pushed = 0
    private(set) var cursor = Cursor()
    private(set) var title = ""
    private(set) var isCursorVisible = true
    private(set) var isAlternate = false
    private(set) var arrowsAreApplication = false
    private(set) var bracketsPaste = false
    private(set) var bells = 0
    /// Answers to questions a program asked, to be sent back to it.
    var replies: [UInt8] = []

    var historyLimit: Int { didSet { trimHistory() } }
    private var saved = Cursor()
    private var mainLines: [Line] = [], mainSaved = Cursor(), mainCursor = Cursor()
    private var top = 0, bottom: Int
    /// The last column is full and the next character starts a new line.
    private var isPendingWrap = false
    private var wrapsLines = true, inserts = false
    private var tabs: Set<Int> = []
    private var last: String?
    private var g0Lines = false, g1Lines = false, usesG1 = false

    init(columns: Int, rows: Int, historyLimit: Int = 3000) {
        self.columns = max(2, columns); self.rows = max(1, rows); self.historyLimit = historyLimit
        bottom = self.rows - 1
        lines = Array(repeating: Line(cells: Array(repeating: Cell(), count: self.columns)), count: self.rows)
        resetTabs()
    }

    private var blank: Cell { var cell = Cell(); cell.style.paper = cursor.style.paper; return cell }
    private var blankLine: Line { Line(cells: Array(repeating: blank, count: columns)) }
    private mutating func resetTabs() { tabs = Set(stride(from: 8, to: max(columns, 512), by: 8)) }
    private mutating func trimHistory() { if history.count > historyLimit { history.removeFirst(history.count - max(0, historyLimit)) } }

    // MARK: Parsing

    private enum State { case ground, escape, charset(Int), hash, csi, osc, oscEscape, text, textEscape }
    private var state = State.ground
    private var numbers: [[Int]] = [], mark: UInt8 = 0, between: UInt8 = 0
    private var words: [UInt8] = []
    private var partial: [UInt8] = [], wanted = 0

    mutating func feed(_ bytes: some Sequence<UInt8>) { for byte in bytes { take(byte) } }

    private mutating func take(_ byte: UInt8) {
        // Inside a title or a private string, everything up to its end belongs to it.
        switch state {
        case .osc:
            if byte == 0x07 { finishOSC() } else if byte == 0x1B { state = .oscEscape } else if byte == 0x18 || byte == 0x1A { state = .ground } else if words.count < 4096 { words.append(byte) }
            return
        case .oscEscape:
            finishOSC()
            if byte != 0x5C { state = .escape; take(byte) }
            return
        case .text:
            if byte == 0x1B { state = .textEscape } else if byte == 0x18 || byte == 0x1A { state = .ground }
            return
        case .textEscape:
            if byte == 0x5C { state = .ground } else { state = .escape; take(byte) }
            return
        default: break
        }
        if byte < 0x20 || byte == 0x7F { flushPartial(); control(byte); return }
        switch state {
        case .ground: character(byte)
        case .escape: escape(byte)
        case .charset(let slot):
            if slot == 0 { g0Lines = byte == 0x30 } else if slot == 1 { g1Lines = byte == 0x30 }
            cursor.usesLines = usesG1 ? g1Lines : g0Lines
            state = .ground
        case .hash:
            if byte == 0x38 { for r in 0..<rows { for c in 0..<columns { lines[r].cells[c] = Cell(text: "E") } }; move(0, 0) }
            state = .ground
        case .csi: sequence(byte)
        default: state = .ground
        }
    }

    private mutating func control(_ byte: UInt8) {
        switch byte {
        case 0x07: bells += 1
        case 0x08: cursor.column = max(0, cursor.column - 1); isPendingWrap = false
        case 0x09:
            cursor.column = tabs.filter { $0 > cursor.column }.min().map { min($0, columns - 1) } ?? columns - 1
        case 0x0A, 0x0B, 0x0C: lineFeed()
        case 0x0D: cursor.column = 0; isPendingWrap = false
        case 0x0E: usesG1 = true; cursor.usesLines = g1Lines
        case 0x0F: usesG1 = false; cursor.usesLines = g0Lines
        case 0x18, 0x1A: state = .ground
        case 0x1B: state = .escape
        default: break
        }
    }

    private mutating func escape(_ byte: UInt8) {
        state = .ground
        switch byte {
        case UInt8(ascii: "["): numbers = [[]]; mark = 0; between = 0; state = .csi
        case UInt8(ascii: "]"): words = []; state = .osc
        case UInt8(ascii: "P"), UInt8(ascii: "X"), UInt8(ascii: "^"), UInt8(ascii: "_"): state = .text
        case UInt8(ascii: "("): state = .charset(0)
        case UInt8(ascii: ")"): state = .charset(1)
        case UInt8(ascii: "*"), UInt8(ascii: "+"), UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "/"), UInt8(ascii: "%"), UInt8(ascii: " "): state = .charset(2)
        case UInt8(ascii: "#"): state = .hash
        case UInt8(ascii: "7"): saved = cursor
        case UInt8(ascii: "8"): restore()
        case UInt8(ascii: "D"): lineFeed()
        case UInt8(ascii: "E"): cursor.column = 0; lineFeed()
        case UInt8(ascii: "M"): isPendingWrap = false; if cursor.row == top { scrollDown(1) } else { cursor.row = max(0, cursor.row - 1) }
        case UInt8(ascii: "H"): tabs.insert(cursor.column)
        case UInt8(ascii: "c"): let kept = (history, pushed); self = IslandTerminalScreen(columns: columns, rows: rows, historyLimit: historyLimit); (history, pushed) = kept
        default: break
        }
    }

    // MARK: Characters

    private mutating func character(_ byte: UInt8) {
        if byte < 0x80 {
            flushPartial()
            put(cursor.usesLines && byte >= 0x60 ? Self.lineDrawing[Int(byte) - 0x60] : Self.ascii[Int(byte)], wide: false)
            return
        }
        if byte & 0xC0 == 0x80, !partial.isEmpty {
            partial.append(byte)
            if partial.count == wanted { let bytes = partial; partial = []; decoded(bytes) }
            return
        }
        flushPartial()
        wanted = byte & 0xE0 == 0xC0 ? 2 : byte & 0xF0 == 0xE0 ? 3 : byte & 0xF8 == 0xF0 ? 4 : 0
        if wanted == 0 { put("\u{FFFD}", wide: false) } else { partial = [byte] }
    }
    /// A character cut off by something else shows as unreadable, once.
    private mutating func flushPartial() { if !partial.isEmpty { partial = []; put("\u{FFFD}", wide: false) } }

    private mutating func decoded(_ bytes: [UInt8]) {
        guard let scalar = String(validatingUTF8: bytes.map { CChar(bitPattern: $0) } + [0])?.unicodeScalars.first else { put("\u{FFFD}", wide: false); return }
        switch Self.width(scalar) {
        case 0: combine(scalar)
        case let w: put(String(scalar), wide: w == 2)
        }
    }

    /// Marks and joiners belong to the character before them.
    private mutating func combine(_ scalar: Unicode.Scalar) {
        var column = isPendingWrap ? cursor.column : cursor.column - 1
        guard column >= 0 else { return }
        if lines[cursor.row].cells[column].text.isEmpty, column > 0 { column -= 1 }
        guard lines[cursor.row].cells[column].text.unicodeScalars.count < 12 else { return }
        lines[cursor.row].cells[column].text.unicodeScalars.append(scalar)
    }

    private mutating func put(_ text: String, wide: Bool) {
        last = text
        if isPendingWrap, wrapsLines { lines[cursor.row].wraps = true; cursor.column = 0; lineFeed() }
        isPendingWrap = false
        if wide, cursor.column == columns - 1 {
            guard wrapsLines else { return }
            lines[cursor.row].wraps = true; cursor.column = 0; lineFeed()
        }
        let width = wide ? 2 : 1, row = cursor.row, column = cursor.column
        if inserts {
            lines[row].cells.insert(contentsOf: Array(repeating: blank, count: width), at: column)
            lines[row].cells.removeLast(width)
        }
        for c in column..<column + width { unpair(row, c) }
        lines[row].cells[column] = Cell(text: text, style: cursor.style, isWide: wide)
        if wide { lines[row].cells[column + 1] = Cell(text: "", style: cursor.style) }
        if column + width >= columns { cursor.column = columns - 1; isPendingWrap = true } else { cursor.column += width }
    }

    /// Writing over half of a wide character clears its other half.
    private mutating func unpair(_ row: Int, _ column: Int) {
        guard lines[row].cells.indices.contains(column) else { return }
        if lines[row].cells[column].isWide, column + 1 < columns { lines[row].cells[column + 1] = blank }
        if lines[row].cells[column].text.isEmpty, column > 0 { lines[row].cells[column - 1] = blank }
    }

    // MARK: Moving and scrolling

    private mutating func move(_ row: Int, _ column: Int) {
        let low = cursor.isOrigin ? top : 0, high = cursor.isOrigin ? bottom : rows - 1
        cursor.row = min(max(low, row + low), high)
        cursor.column = min(max(0, column), columns - 1)
        isPendingWrap = false
    }
    private mutating func lineFeed() {
        isPendingWrap = false
        if cursor.row == bottom { scrollUp(1) } else if cursor.row < rows - 1 { cursor.row += 1 }
    }
    private mutating func scrollUp(_ count: Int, from start: Int? = nil) {
        let first = start ?? top
        for _ in 0..<min(max(0, count), bottom - first + 1) {
            let gone = lines.remove(at: first)
            // Only what leaves the top of the whole screen is worth remembering.
            if first == 0, start == nil, !isAlternate { history.append(gone); pushed += 1 }
            lines.insert(blankLine, at: bottom)
        }
        // Dropped in larger steps, since removing from the front moves the whole list.
        if history.count > historyLimit + 256 { trimHistory() }
    }
    private mutating func scrollDown(_ count: Int, from start: Int? = nil) {
        let first = start ?? top
        for _ in 0..<min(max(0, count), bottom - first + 1) { lines.remove(at: bottom); lines.insert(blankLine, at: first) }
    }
    private mutating func erase(_ row: Int, _ range: Range<Int>) {
        let range = range.clamped(to: 0..<columns)
        guard lines.indices.contains(row), !range.isEmpty else { return }
        unpair(row, range.lowerBound); unpair(row, range.upperBound - 1)
        for c in range { lines[row].cells[c] = blank }
        if range.upperBound == columns { lines[row].wraps = false }
    }
    private mutating func restore() { cursor = saved; cursor.row = min(cursor.row, rows - 1); cursor.column = min(cursor.column, columns - 1); isPendingWrap = false }

    // MARK: Control sequences

    private mutating func sequence(_ byte: UInt8) {
        switch byte {
        case 0x30...0x39:
            let i = numbers.count - 1
            if numbers[i].isEmpty { numbers[i].append(0) }
            let j = numbers[i].count - 1
            numbers[i][j] = min(max(0, numbers[i][j]) * 10 + Int(byte - 0x30), 65_535)
        case 0x3A: let i = numbers.count - 1; if numbers[i].isEmpty { numbers[i].append(-1) }; if numbers[i].count < 16 { numbers[i].append(-1) }
        case 0x3B: if numbers.count < 32 { numbers.append([]) }
        case 0x3C...0x3F: mark = byte
        case 0x20...0x2F: between = byte
        case 0x40...0x7E: state = .ground; perform(byte)
        default: state = .ground
        }
    }

    private func number(_ i: Int, _ fallback: Int) -> Int {
        guard numbers.indices.contains(i), let value = numbers[i].first, value >= 0 else { return fallback }
        return value
    }
    /// For counts, where zero means one.
    private func count(_ i: Int = 0) -> Int { max(1, number(i, 1)) }

    private mutating func perform(_ byte: UInt8) {
        if mark == UInt8(ascii: "?") {
            if byte == UInt8(ascii: "h") || byte == UInt8(ascii: "l") { for i in numbers.indices { privateMode(number(i, 0), byte == UInt8(ascii: "h")) } }
            else if byte == UInt8(ascii: "J") || byte == UInt8(ascii: "K") { mark = 0; perform(byte) }
            return
        }
        if mark == UInt8(ascii: ">"), byte == UInt8(ascii: "c"), between == 0 { answer("\u{1B}[>0;0;0c"); return }
        if between == UInt8(ascii: "!"), byte == UInt8(ascii: "p") { softReset(); return }
        guard mark == 0, between == 0 else { return }
        let row = cursor.row, column = cursor.column
        switch Character(Unicode.Scalar(byte)) {
        case "A": cursor.row = max(row >= top ? top : 0, row - count()); isPendingWrap = false
        case "B", "e": cursor.row = min(row <= bottom ? bottom : rows - 1, row + count()); isPendingWrap = false
        case "C", "a": cursor.column = min(columns - 1, column + count()); isPendingWrap = false
        case "D": cursor.column = max(0, column - count()); isPendingWrap = false
        case "E": cursor.row = min(row <= bottom ? bottom : rows - 1, row + count()); cursor.column = 0; isPendingWrap = false
        case "F": cursor.row = max(row >= top ? top : 0, row - count()); cursor.column = 0; isPendingWrap = false
        case "G", "`": cursor.column = min(columns - 1, count() - 1); isPendingWrap = false
        case "d": move(count() - 1, column)
        case "H", "f": move(count(0) - 1, count(1) - 1)
        case "I": for _ in 0..<min(count(), columns) { control(0x09) }
        case "Z": for _ in 0..<min(count(), columns) { cursor.column = tabs.filter { $0 < cursor.column }.max() ?? 0 }; isPendingWrap = false
        case "J":
            switch number(0, 0) {
            case 0: erase(row, column..<columns); for r in row + 1..<max(row + 1, rows) { erase(r, 0..<columns) }
            case 1: for r in 0..<row { erase(r, 0..<columns) }; erase(row, 0..<column + 1)
            case 2: for r in 0..<rows { erase(r, 0..<columns) }
            case 3: history = []
            default: break
            }
            isPendingWrap = false
        case "K":
            switch number(0, 0) {
            case 0: erase(row, column..<columns)
            case 1: erase(row, 0..<column + 1)
            case 2: erase(row, 0..<columns)
            default: break
            }
            isPendingWrap = false
        case "L": if (top...bottom).contains(row) { scrollDown(count(), from: row); cursor.column = 0; isPendingWrap = false }
        case "M": if (top...bottom).contains(row) { scrollUp(count(), from: row); cursor.column = 0; isPendingWrap = false }
        case "@":
            let n = min(count(), columns - column)
            unpair(row, column)
            lines[row].cells.insert(contentsOf: Array(repeating: blank, count: n), at: column); lines[row].cells.removeLast(n); isPendingWrap = false
        case "P":
            let n = min(count(), columns - column)
            unpair(row, column); unpair(row, column + n - 1)
            lines[row].cells.removeSubrange(column..<column + n); lines[row].cells.append(contentsOf: Array(repeating: blank, count: n)); isPendingWrap = false
        case "X": erase(row, column..<min(columns, column + count())); isPendingWrap = false
        case "S": scrollUp(count())
        case "T": if numbers.count <= 1 { scrollDown(count()) }
        case "b": if let last { for _ in 0..<min(count(), columns * rows) { put(last, wide: last.unicodeScalars.first.map { Self.width($0) == 2 } ?? false) } }
        case "r":
            let low = count(0) - 1, high = min(rows, number(1, rows) == 0 ? rows : number(1, rows)) - 1
            if low < high { top = low; bottom = high; move(0, 0) }
        case "s": saved = cursor
        case "u": restore()
        case "g": if number(0, 0) == 3 { tabs = [] } else { tabs.remove(column) }
        case "h": if number(0, 0) == 4 { inserts = true }
        case "l": if number(0, 0) == 4 { inserts = false }
        case "m": styles()
        case "n":
            if number(0, 0) == 5 { answer("\u{1B}[0n") }
            if number(0, 0) == 6 { answer("\u{1B}[\(cursor.row - (cursor.isOrigin ? top : 0) + 1);\(cursor.column + 1)R") }
        case "c": answer("\u{1B}[?62;22c")
        default: break
        }
    }
    private mutating func answer(_ text: String) { if replies.count < 4096 { replies += Array(text.utf8) } }

    private mutating func privateMode(_ mode: Int, _ on: Bool) {
        switch mode {
        case 1: arrowsAreApplication = on
        case 6: cursor.isOrigin = on; move(0, 0)
        case 7: wrapsLines = on
        case 25: isCursorVisible = on
        case 47, 1047: alternate(on)
        case 1048: if on { saved = cursor } else { restore() }
        case 1049: alternate(on)
        case 2004: bracketsPaste = on
        default: break
        }
    }
    private mutating func alternate(_ on: Bool) {
        guard on != isAlternate else { return }
        if on {
            mainLines = lines; mainSaved = saved; mainCursor = cursor
            isAlternate = true
            lines = Array(repeating: blankLine, count: rows)
        } else {
            isAlternate = false
            lines = mainLines; saved = mainSaved; cursor = mainCursor
            mainLines = []
            fit()
        }
        top = 0; bottom = rows - 1; isPendingWrap = false
    }
    private mutating func softReset() {
        cursor.style = Style(); cursor.isOrigin = false; cursor.usesLines = false; g0Lines = false; g1Lines = false; usesG1 = false
        top = 0; bottom = rows - 1; wrapsLines = true; inserts = false; isCursorVisible = true; arrowsAreApplication = false; saved = Cursor()
    }

    private mutating func styles() {
        var i = 0
        /// 38 and 48, written with semicolons or with colons.
        func color(_ group: [Int]) -> Ink? {
            var parts = Array(group.dropFirst())
            if parts.isEmpty {
                parts = numbers.dropFirst(i + 1).map { $0.first ?? 0 }
                if parts.first == 5, parts.count >= 2 { i += 2 } else if parts.first == 2, parts.count >= 4 { i += 4 } else { i = numbers.count; return nil }
            } else if parts.first == 2, parts.count >= 5 { parts.remove(at: 1) }
            func byte(_ v: Int) -> UInt8 { UInt8(min(max(v, 0), 255)) }
            if parts.first == 5, parts.count >= 2 { return .indexed(byte(parts[1])) }
            if parts.first == 2, parts.count >= 4 { return .rgb(byte(parts[1]), byte(parts[2]), byte(parts[3])) }
            return nil
        }
        while i < numbers.count {
            let group = numbers[i], code = max(0, group.first ?? 0)
            switch code {
            case 0: cursor.style = Style()
            case 1: cursor.style.bold = true
            case 2: cursor.style.dim = true
            case 3: cursor.style.italic = true
            case 4: cursor.style.underline = group.count < 2 || group[1] != 0
            case 7: cursor.style.inverse = true
            case 8: cursor.style.hidden = true
            case 9: cursor.style.struck = true
            case 21: cursor.style.underline = true
            case 22: cursor.style.bold = false; cursor.style.dim = false
            case 23: cursor.style.italic = false
            case 24: cursor.style.underline = false
            case 27: cursor.style.inverse = false
            case 28: cursor.style.hidden = false
            case 29: cursor.style.struck = false
            case 30...37: cursor.style.ink = .indexed(UInt8(code - 30))
            case 38: if let ink = color(group) { cursor.style.ink = ink }
            case 39: cursor.style.ink = .normal
            case 40...47: cursor.style.paper = .indexed(UInt8(code - 40))
            case 48: if let ink = color(group) { cursor.style.paper = ink }
            case 49: cursor.style.paper = .normal
            case 58: _ = color(group)
            case 90...97: cursor.style.ink = .indexed(UInt8(code - 82))
            case 100...107: cursor.style.paper = .indexed(UInt8(code - 92))
            default: break
            }
            i += 1
        }
    }

    private mutating func finishOSC() {
        state = .ground
        let text = String(decoding: words, as: UTF8.self)
        words = []
        // Only the title is used. Requests to read or change the clipboard are dropped on purpose.
        guard let split = text.firstIndex(of: ";"), ["0", "2"].contains(text[..<split]) else { return }
        title = String(text[text.index(after: split)...].filter { !$0.isNewline }.prefix(200))
    }

    // MARK: Size

    mutating func resize(columns newColumns: Int, rows newRows: Int) {
        let newColumns = max(2, newColumns), newRows = max(1, newRows)
        guard newColumns != columns || newRows != rows else { return }
        columns = newColumns; rows = newRows
        fit()
        if isAlternate {
            // The screen underneath is fitted when the program leaves.
            cursor.row = min(cursor.row, rows - 1)
        }
        cursor.column = min(cursor.column, columns - 1)
        top = 0; bottom = rows - 1; isPendingWrap = false
        resetTabs()
    }

    /// Long lines are cut, not wrapped anew: the shell redraws its prompt by itself.
    private mutating func fit() {
        for r in lines.indices where lines[r].cells.count != columns {
            if lines[r].cells.count > columns {
                lines[r].cells.removeLast(lines[r].cells.count - columns)
                if lines[r].cells[columns - 1].isWide { lines[r].cells[columns - 1] = Cell() }
            } else { lines[r].cells += Array(repeating: Cell(), count: columns - lines[r].cells.count) }
        }
        while lines.count > rows {
            // Empty lines below the cursor go first, then the oldest move up into the history.
            if cursor.row < lines.count - 1 { lines.removeLast() } else {
                let gone = lines.removeFirst()
                if !isAlternate { history.append(gone); pushed += 1 }
                cursor.row = max(0, cursor.row - 1)
            }
        }
        while lines.count < rows { lines.append(Line(cells: Array(repeating: Cell(), count: columns))) }
        cursor.row = min(cursor.row, rows - 1); cursor.column = min(cursor.column, columns - 1)
        saved.row = min(saved.row, rows - 1); saved.column = min(saved.column, columns - 1)
        trimHistory()
    }

    // MARK: Reading

    /// Lines counted from the oldest one kept.
    var lineCount: Int { history.count + lines.count }
    func line(_ i: Int) -> Line? { i < 0 ? nil : i < history.count ? history[i] : i - history.count < lines.count ? lines[i - history.count] : nil }
    static func text(_ line: Line) -> String {
        var text = line.cells.map(\.text).joined()
        if !line.wraps { while text.last == " " { text.removeLast() } }
        return text
    }
    var visibleText: String {
        var texts = lines.map(Self.text)
        while texts.last?.isEmpty == true { texts.removeLast() }
        return texts.joined(separator: "\n")
    }

    private static let ascii = (0..<128).map { String(Unicode.Scalar(UInt8($0))) }
    private static let lineDrawing = Array("◆▒␉␌␍␊°±␤␋┘┐┌└┼⎺⎻─⎼⎽├┤┴┬│≤≥π≠£· ").map(String.init)

    /// Columns a character takes: none for marks, two for East Asian wide letters and emoji.
    static func width(_ scalar: Unicode.Scalar) -> Int {
        let v = scalar.value
        if v < 0x300 { return v == 0xAD ? 0 : 1 }
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .enclosingMark, .format: return 0
        default: break
        }
        switch v {
        case 0x1100...0x115F, 0x2329...0x232A, 0x2E80...0x303E, 0x3041...0x33FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xA000...0xA4CF, 0xA960...0xA97F,
             0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE6F, 0xFF00...0xFF60, 0xFFE0...0xFFE6, 0x20000...0x3FFFD: return 2
        case 0x1F3FB...0x1F3FF: return 0
        default: return scalar.properties.isEmojiPresentation ? 2 : 1
        }
    }
}
