import Foundation
import MakistaKit

/// What the Mac's own Dock was set to before Makista hid it.
///
/// A missing setting is recorded as missing, so putting it back removes it rather than writing a default.
/// A setting the user has changed since is left as they set it.
public struct DockJournal: Codable, Equatable, Sendable {
    public enum Value: Codable, Equatable, Sendable {
        case absent, bool(Bool), number(Double), integer(Int64)
    }

    public var original: [String: Value]
    public var written: [String: Value]

    /// Hides the Dock for as long as anyone would wait for it.
    public static let hidden: [String: Value] = ["autohide": .bool(true), "autohide-delay": .number(1000)]

    public init(original: [String: Value], written: [String: Value] = DockJournal.hidden) {
        self.original = original
        self.written = written
    }

    /// Records the current settings, unless an earlier journal still holds the true originals.
    public static func begin(existing: DockJournal?, read: (String) -> Value) -> DockJournal {
        existing ?? DockJournal(original: Dictionary(uniqueKeysWithValues: hidden.keys.map { ($0, read($0)) }))
    }

    /// The settings to write back, given what they are now.
    public func restoring(read: (String) -> Value) -> [String: Value] {
        written.reduce(into: [:]) { out, entry in
            if read(entry.key) == entry.value, let old = original[entry.key] { out[entry.key] = old }
        }
    }
}
