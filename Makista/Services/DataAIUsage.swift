import Foundation
import Observation

enum CodingTool: String, Codable, CaseIterable, Identifiable, Sendable {
    case claudeCode, codex, gemini, openCode, copilot, droid
    var id: Self { self }
    /// Product names stay as they are in both languages.
    var name: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .gemini: "Gemini CLI"
        case .openCode: "OpenCode"
        case .copilot: "Copilot CLI"
        case .droid: "Droid"
        }
    }
    /// The folder each tool makes for itself. Only its presence is looked at.
    var folder: String {
        switch self {
        case .claudeCode: ".claude"
        case .codex: ".codex"
        case .gemini: ".gemini"
        case .openCode: ".local/share/opencode"
        case .copilot: ".copilot"
        case .droid: ".factory"
        }
    }
}

struct UsageWindow: Equatable, Sendable, Identifiable {
    /// Length in minutes: 300 for five hours, 10080 for a week.
    var minutes: Int
    var usedPercent: Double
    var resets: Date?
    var id: Int { minutes }
    /// Nil once the window has started again, since nothing newer is known.
    func used(at now: Date) -> Double? { if let resets, resets <= now { nil } else { usedPercent } }

    @MainActor var title: String {
        switch minutes {
        case 10_080: t("Week", "هفته")
        case 43_200...44_640: t("Month", "ماه")
        case let m where m >= 1440 && m % 1440 == 0: t("\(number(m / 1440)) days", "\(number(m / 1440)) روز")
        case let m where m >= 60 && m % 60 == 0: t("\(number(m / 60)) hours", "\(number(m / 60)) ساعت")
        default: t("\(number(minutes)) minutes", "\(number(minutes)) دقیقه")
        }
    }
}

struct ToolUsage: Equatable, Sendable {
    var windows: [UsageWindow]
    var plan: String?
    var measured: Date
}

enum ToolState: Equatable, Sendable {
    case ready(ToolUsage)
    case notInstalled
    /// Claude Code hands its limits only to a status line, which the user has to approve.
    case needsStatusLine
    /// Set up, but no limits have been written yet.
    case nothingYet
    /// Installed, but it keeps no limits on this Mac.
    case keepsNoLimits
    case unreadable

    @MainActor func text(_ tool: CodingTool) -> String {
        switch self {
        case .ready: ""
        case .notInstalled: t("\(tool.name) wasn’t found on this Mac.", "\(tool.name) روی این مک پیدا نشد.")
        case .needsStatusLine: t("Connect it in Makista’s settings to see its limits.", "برای دیدن سقف مصرف، آن را در تنظیمات مکیستا وصل کنید.")
        case .nothingYet: t("Use \(tool.name) once and its limits show up here.", "یک بار از \(tool.name) استفاده کنید تا سقف مصرف این‌جا دیده شود.")
        case .keepsNoLimits: t("\(tool.name) doesn’t keep its limits on this Mac, so there is nothing to show.", "\(tool.name) سقف مصرف را روی این مک نگه نمی‌دارد، پس چیزی برای نمایش نیست.")
        case .unreadable: t("Its usage file couldn’t be read. A newer version may write it differently.", "فایل مصرف آن خوانده نشد. شاید نسخهٔ تازه‌تر آن را طور دیگری می‌نویسد.")
        }
    }
}

/// Reads limits from Codex's session files. Only the `rate_limits` object is decoded; the conversation around it never is.
enum CodexUsage {
    struct Limits: Decodable {
        struct Window: Decodable { var used_percent: Double?; var window_minutes: Double?; var resets_at: Double?; var resets_in_seconds: Double? }
        var primary: Window?
        var secondary: Window?
        var plan_type: String?
        var limit_id: String?
    }

    /// The last usable limits in the end of a session file. `fallback` dates them when the line has no time.
    static func last(in tail: Data, fallback: Date) -> ToolUsage? {
        let mark = Data("\"rate_limits\"".utf8)
        var end = tail.endIndex, other: ToolUsage?
        // Quotes inside a conversation are escaped, so this mark only matches the real key.
        while let found = tail.range(of: mark, options: .backwards, in: tail.startIndex..<end) {
            end = found.lowerBound
            guard let object = object(in: tail, after: found.upperBound), let limits = try? JSONDecoder().decode(Limits.self, from: object) else { continue }
            let measured = time(in: tail, before: found.lowerBound) ?? fallback
            let windows = [limits.primary, limits.secondary].compactMap { $0 }.compactMap { w -> UsageWindow? in
                guard let used = w.used_percent, let minutes = w.window_minutes, minutes > 0, minutes < 1e7 else { return nil }
                return UsageWindow(minutes: Int(minutes), usedPercent: min(max(used, 0), 100),
                                   resets: w.resets_at.map(Date.init(timeIntervalSince1970:)) ?? w.resets_in_seconds.map { measured.addingTimeInterval($0) })
            }.sorted { $0.minutes < $1.minutes }
            guard !windows.isEmpty else { continue }
            let usage = ToolUsage(windows: windows, plan: limits.plan_type, measured: measured)
            // Some models have a limit of their own; the shared one is what people mean.
            if limits.limit_id == nil || limits.limit_id == "codex" { return usage }
            if other == nil { other = usage }
        }
        return other
    }

    private static func object(in data: Data, after start: Data.Index) -> Data? {
        var i = start
        while i < data.endIndex, [0x20, 0x3A].contains(data[i]) { i += 1 }
        guard i < data.endIndex, data[i] == UInt8(ascii: "{") else { return nil }
        let first = i
        var depth = 0, inText = false, escaped = false
        while i < data.endIndex {
            let b = data[i]
            if inText { if escaped { escaped = false } else if b == UInt8(ascii: "\\") { escaped = true } else if b == UInt8(ascii: "\"") { inText = false } }
            else if b == UInt8(ascii: "\"") { inText = true }
            else if b == UInt8(ascii: "{") { depth += 1 }
            else if b == UInt8(ascii: "}") { depth -= 1; if depth == 0 { return data[first...i] } }
            else if b == 0x0A { return nil }
            i += 1
        }
        return nil
    }

    /// The line's own `timestamp`, which Codex writes first.
    private static func time(in data: Data, before end: Data.Index) -> Date? {
        let lineStart = data[..<end].lastIndex(of: 0x0A).map { $0 + 1 } ?? data.startIndex
        let head = String(decoding: data[lineStart..<min(end, lineStart + 80)], as: UTF8.self)
        guard let match = head.firstMatch(of: #/"timestamp"\s*:\s*"([^"]+)"/#) else { return nil }
        let text = String(match.1)
        return (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) ?? (try? Date(text, strategy: .iso8601))
    }

    static func read(folder: URL) -> ToolState {
        let files = FileManager.default
        guard files.fileExists(atPath: folder.path(percentEncoded: false)) else { return .notInstalled }
        let recent = newest(folder.appending(path: "sessions", directoryHint: .isDirectory))
        guard !recent.isEmpty else { return .nothingYet }
        var best: ToolUsage?
        for (url, changed) in recent.prefix(8) {
            // Later files can't hold anything newer than this.
            if let best, best.measured >= changed { break }
            guard let handle = try? FileHandle(forReadingFrom: url), let size = try? handle.seekToEnd() else { continue }
            defer { try? handle.close() }
            for reach in [UInt64(131_072), 1_048_576, 8_388_608] {
                let from = size > reach ? size - reach : 0
                guard (try? handle.seek(toOffset: from)) != nil, let tail = try? handle.readToEnd() else { break }
                if let found = last(in: tail, fallback: changed) {
                    if best.map({ found.measured > $0.measured }) ?? true { best = found }
                    break
                }
                if from == 0 { break }
            }
        }
        return best.map { .ready($0) } ?? .nothingYet
    }

    /// Session files, newest change first, from the last thirty days that have any. Folders are year/month/day.
    private static func newest(_ sessions: URL) -> [(URL, Date)] {
        func inside(_ url: URL) -> [URL] {
            ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles)) ?? [])
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
        }
        var days: [URL] = []
        for year in inside(sessions) where days.count < 30 { for month in inside(year) where days.count < 30 { days += inside(month) } }
        return days.prefix(30).flatMap(inside).filter { $0.pathExtension == "jsonl" }.compactMap { url in
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { (url, $0) }
        }.sorted { $0.1 > $1.1 }
    }
}

/// Claude Code's limits, from a small file written by a status line that the user approves.
///
/// The file is `Usage/claude-code.json` in Makista's folder:
/// `{"version":1,"savedAt":1766500000,"rate_limits":{"five_hour":{"used_percentage":23.5,"resets_at":1766510000},"seven_day":{…}}}`
/// `rate_limits` is copied as Claude Code gives it; either window may be missing or null.
enum ClaudeUsage {
    struct File: Codable, Equatable {
        struct Window: Codable, Equatable { var used_percentage: Double?; var resets_at: Double? }
        struct Limits: Codable, Equatable { var five_hour: Window?; var seven_day: Window? }
        var version: Int
        var savedAt: Double
        var rate_limits: Limits
    }

    @MainActor static var folder: URL { Store.folder.appending(path: "Usage", directoryHint: .isDirectory) }
    @MainActor static var file: URL { folder.appending(path: "claude-code.json") }
    @MainActor static var script: URL { folder.appending(path: "claude-status-line.sh") }

    /// Keeps the limits and nothing else. With `--pass` it hands its input on, so an existing status line can follow it:
    /// `"…/claude-status-line.sh" --pass | existing-command`
    static let scriptText = """
    #!/bin/sh
    # Written by Makista. Claude Code runs this as its status line.
    # It saves only the usage limits, next to this file, and shows nothing.
    folder=$(dirname "$0")
    input=$(cat)
    limits=$(printf '%s' "$input" | /usr/bin/plutil -extract rate_limits json -o - - 2>/dev/null) || limits=
    case "$limits" in
    "{"*)
        umask 077
        new="$folder/.claude-code.$$"
        printf '{"version":1,"savedAt":%s,"rate_limits":%s}' "$(date +%s)" "$limits" > "$new" && mv -f "$new" "$folder/claude-code.json"
        ;;
    esac
    if [ "$1" = "--pass" ]; then printf '%s' "$input"; fi
    exit 0

    """

    /// Puts the script in Makista's own folder. Claude Code's settings are left for the user to change.
    @MainActor static func installScript() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try Data(scriptText.utf8).write(to: script, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path(percentEncoded: false))
    }

    static func read(home: URL = .homeDirectory, file: URL, script: URL) -> ToolState {
        let files = FileManager.default
        if let data = try? Data(contentsOf: file) { return usage(data).map { .ready($0) } ?? .unreadable }
        guard files.fileExists(atPath: home.appending(path: CodingTool.claudeCode.folder).path(percentEncoded: false)) else { return .notInstalled }
        return files.fileExists(atPath: script.path(percentEncoded: false)) ? .nothingYet : .needsStatusLine
    }

    static func usage(_ data: Data) -> ToolUsage? {
        guard let file = try? JSONDecoder().decode(File.self, from: data), file.version == 1 else { return nil }
        let windows = [(300, file.rate_limits.five_hour), (10_080, file.rate_limits.seven_day)].compactMap { minutes, window -> UsageWindow? in
            guard let used = window?.used_percentage else { return nil }
            return UsageWindow(minutes: minutes, usedPercent: min(max(used, 0), 100), resets: window?.resets_at.map(Date.init(timeIntervalSince1970:)))
        }
        return windows.isEmpty ? nil : ToolUsage(windows: windows, plan: nil, measured: Date(timeIntervalSince1970: file.savedAt))
    }
}

/// How much of each coding tool's limits is used, from files on this Mac. Nothing is sent anywhere and no sign-in is read.
@MainActor @Observable final class AIUsageData {
    static let shared = AIUsageData()
    private(set) var tools: [CodingTool: ToolState] = [:]
    @ObservationIgnored private let refresher = Refresher()

    private init() {
        DataStore.shared.observe { old, new in if old.usage != new.usage { AIUsageData.shared.refresher.nowIfWatched { await AIUsageData.shared.read() } } }
    }

    /// The tools to show, the ones with numbers first.
    var shown: [CodingTool] {
        let hidden = DataStore.shared.settings.usage.hiddenTools
        func rank(_ tool: CodingTool) -> Int { switch tools[tool] { case .ready: 0; case .needsStatusLine, .nothingYet, .unreadable: 1; case .keepsNoLimits: 2; default: 3 } }
        return CodingTool.allCases.filter { !hidden.contains($0) }.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    /// Whether a window has passed the level the user wants to hear about.
    func isHigh(_ window: UsageWindow, at now: Date = .now) -> Bool { (window.used(at: now) ?? 0) >= DataStore.shared.settings.usage.warnAt }

    func watch() async { await refresher.watch(every: { max(10, DataStore.shared.settings.usage.interval) }) { await self.read() } }
    func refresh() async { await refresher.now { await self.read() } }

    private func read() async {
        let custom = DataStore.shared.settings.usage.codexFolder
        let codex = custom.isEmpty ? URL.homeDirectory.appending(path: CodingTool.codex.folder) : URL(filePath: (custom as NSString).expandingTildeInPath)
        let file = ClaudeUsage.file, script = ClaudeUsage.script
        tools = (try? await offMain {
            var all: [CodingTool: ToolState] = [:]
            for tool in CodingTool.allCases {
                switch tool {
                case .codex: all[tool] = CodexUsage.read(folder: codex)
                case .claudeCode: all[tool] = ClaudeUsage.read(file: file, script: script)
                default: all[tool] = FileManager.default.fileExists(atPath: URL.homeDirectory.appending(path: tool.folder).path(percentEncoded: false)) ? .keepsNoLimits : .notInstalled
                }
            }
            return all
        }) ?? [:]
    }
}
