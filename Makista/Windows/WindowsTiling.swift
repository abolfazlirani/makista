import AppKit
import MakistaKit
import PadKit

/// The Mac's own window arranging, as far as Makista looks at it or touches it. Tests bring their own.
protocol TilingPreferences: AnyObject, Sendable {
    /// Nil when it holds something Makista can't put back exactly, or is fixed by an administrator.
    func read(_ key: String) -> DockJournal.Value?
    /// `.absent` removes the setting.
    func write(_ values: [String: DockJournal.Value]) -> Bool
}

final class MacTilingPreferences: TilingPreferences {
    private var app: CFString { "com.apple.WindowManager" as CFString }
    func read(_ key: String) -> DockJournal.Value? {
        CFPreferencesAppSynchronize(app)
        if CFPreferencesAppValueIsForced(key as CFString, app) { return nil }
        guard let value = CFPreferencesCopyValue(key as CFString, app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else { return .absent }
        return MacDockPreferences.value(value)
    }
    func write(_ values: [String: DockJournal.Value]) -> Bool {
        for (key, value) in values where MacTiling.keys.contains(key) {
            CFPreferencesSetValue(key as CFString, MacDockPreferences.plain(value), app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        }
        return CFPreferencesSynchronize(app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }
}

/// Switches the Mac's own snapping off while Makista's is on, and back afterwards. What was there is written to disk
/// first and stays there until it is back, so a run that is cut short is put right by the next one.
final class MacTiling {
    static let keys = ["EnableTilingByEdgeDrag", "EnableTopTilingByEdgeDrag", "EnableTilingOptionAccelerator"]
    static let paused = Dictionary(uniqueKeysWithValues: keys.map { ($0, DockJournal.Value.bool(false)) })

    let preferences: TilingPreferences
    private let file: URL
    init(preferences: TilingPreferences, folder: URL) { self.preferences = preferences; file = folder.appending(path: "mac-tiling.json") }

    /// A setting that isn't there counts as on, as macOS itself has it.
    private func isOn(_ key: String) -> Bool {
        switch preferences.read(key) {
        case .bool(let on)?: on
        case .integer(let n)?: n != 0
        case .number(let n)?: n != 0
        case .absent?: true
        case nil: false
        }
    }
    var snapsAtEdges: Bool { isOn(Self.keys[0]) || isOn(Self.keys[1]) }
    var isPaused: Bool { FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) }

    /// Stage Manager with its strip in view.
    var showsStage: Bool {
        func holds(_ key: String) -> Bool {
            switch preferences.read(key) {
            case .bool(let on)?: on
            case .integer(let n)?: n != 0
            default: false
            }
        }
        return holds("GloballyEnabled") && !holds("AutoHide")
    }

    private var journal: DockJournal? { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(DockJournal.self, from: $0) } }

    /// False when nothing was changed.
    @discardableResult func pause() -> Bool {
        var now: [String: DockJournal.Value] = [:]
        for key in Self.keys {
            guard let value = preferences.read(key) else { return false }
            now[key] = value
        }
        var journal = journal ?? DockJournal(original: now, written: Self.paused)
        // Whatever the user set since an earlier run is what they want back.
        for (key, written) in Self.paused where now[key] != written { journal.original[key] = now[key] ?? .absent }
        guard let data = try? JSONEncoder().encode(journal), (try? data.write(to: file, options: .atomic)) != nil else { return false }
        if preferences.write(Self.paused) { return true }
        restore()
        return false
    }

    /// Puts back what was there. A setting the user has changed since stays as it is.
    @discardableResult func restore() -> Bool {
        guard isPaused else { return true }
        let back: [String: DockJournal.Value]
        if let journal { back = journal.restoring { preferences.read($0) ?? .absent } } else {
            // The note can't be read. Removing Makista's own values gives the Mac its usual ones.
            back = Dictionary(uniqueKeysWithValues: Self.keys.filter { preferences.read($0) == .bool(false) }.map { ($0, .absent) })
        }
        guard preferences.write(back) else { return false }
        return (try? FileManager.default.removeItem(at: file)) != nil
    }
}

/// The real desktop is off limits in a test run: there are no windows, and settings live in memory.
final class NoWindowDesk: WindowDesk {
    var isAllowed: Bool { false }
    func front() -> DeskWindow? { nil }
    func window(at point: CGPoint) -> DeskWindow? { nil }
    func windows(of bundleID: String?) -> [DeskWindow] { [] }
    func isRunning(_ bundleID: String) -> Bool { false }
    func title(of window: DeskWindow) -> String { "" }
    func frame(of window: DeskWindow) -> CGRect? { nil }
    func isFullScreen(_ window: DeskWindow) -> Bool { false }
    func setPosition(_ point: CGPoint, of window: DeskWindow) {}
    func setSize(_ size: CGSize, of window: DeskWindow) {}
    func raise(_ window: DeskWindow) {}
    func begin(_ window: DeskWindow) {}
    func end(_ window: DeskWindow) {}
    func movePointer(to point: CGPoint) {}
}
final class MemoryTilingPreferences: TilingPreferences, @unchecked Sendable {
    var values: [String: DockJournal.Value]
    var refuses = false
    init(_ values: [String: DockJournal.Value] = [:]) { self.values = values }
    func read(_ key: String) -> DockJournal.Value? { values[key] ?? .absent }
    func write(_ new: [String: DockJournal.Value]) -> Bool {
        if refuses { return false }
        for (k, v) in new { values[k] = v == .absent ? nil : v }
        return true
    }
}
