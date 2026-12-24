import AppIntents
import Foundation

/// Makista's filter in System Settings › Focus. macOS runs it when a Focus that has it starts, and again when it ends.
struct IslandFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Show in Makista’s Island"
    static let description: IntentDescription? = "The Island tells you when this Focus starts and ends."

    @Parameter(title: "Name", description: "What the Island calls this Focus.")
    var name: String?
    /// macOS sends every value back to its default when the Focus ends, which is how an end is told from a start.
    @Parameter(title: "Show it", default: false)
    var isOn: Bool

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name ?? "Focus")", subtitle: isOn ? "Shown in the Island" : "Turn on “Show it”")
    }

    func perform() async throws -> some IntentResult {
        let new = isOn ? name ?? "" : nil
        await MainActor.run { IslandFocus.take(new) }
        return .result()
    }
}

/// The Focus macOS last told Makista about. An empty name means one without a name; nil means none.
@MainActor enum IslandFocus {
    private(set) static var current: String?
    static var changed: ((_ old: String?, _ new: String?) -> Void)?

    static func take(_ new: String?) {
        let old = current
        guard old != new else { return }
        current = new
        changed?(old, new)
    }

    /// Asks macOS for the filter in force, for a Focus that began before Makista did.
    static func refresh() async {
        guard let filter = try? await IslandFocusFilter.current else { return }
        take(filter.isOn ? filter.name ?? "" : nil)
    }
}
