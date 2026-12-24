import SwiftUI

enum WidgetSize: String, Codable, CaseIterable { case small, wide }

/// One widget placed in a Dock. The same kind may be placed many times, each copy with its own options.
struct PlacedWidget: Codable, Hashable, Identifiable {
    var id = UUID()
    /// `DockWidget.id` of its kind.
    var kind: String
    var size = WidgetSize.small
    /// The copy's own options, by option key.
    var options: [String: String] = [:]
}

/// An option a copy can have. Settings builds the control from it.
struct WidgetOption: Identifiable {
    enum Control { case toggle, text, number(ClosedRange<Double>, step: Double), choice([(value: String, title: String)]), folder }
    let id: String
    let title: String
    let control: Control
    let initial: String
}

/// A kind of Dock widget. Faces are drawn `height` points tall; the shell adds the glass, the hover and the card's window.
@MainActor protocol DockWidget {
    /// Stable and saved in settings, such as "timer".
    static var id: String { get }
    static var title: String { get }
    static var symbol: String { get }
    static var group: DockWidgetGroup { get }
    static var sizes: [WidgetSize] { get }
    static var options: [WidgetOption] { get }
    associatedtype Face: View
    associatedtype Card: View
    /// What sits in the Dock. Sample only while on screen: start in `.task`, which ends when it leaves.
    @ViewBuilder static func face(_ widget: PlacedWidget, height: CGFloat) -> Face
    /// What opens on press and hold.
    @ViewBuilder static func card(_ widget: PlacedWidget) -> Card
    /// The quick action of a click. Return false to open the card instead.
    static func click(_ widget: PlacedWidget) -> Bool
}

extension DockWidget {
    static var sizes: [WidgetSize] { [.small, .wide] }
    static var options: [WidgetOption] { [] }
    static func click(_ widget: PlacedWidget) -> Bool { false }
}

extension PlacedWidget {
    func value(_ key: String, _ initial: String) -> String { options[key] ?? initial }
    func number(_ key: String, _ initial: Double) -> Double { options[key].flatMap(Double.init) ?? initial }
    /// The place of a folder the user chose for this copy.
    func folder(_ key: String) -> String {
        #if APPSTORE
        if let kept = bookmark(key), let url = KeptFile.find(kept) { return url.path(percentEncoded: false) }
        #endif
        return value(key, "")
    }
    #if APPSTORE
    /// Beside the path of a folder lies what lets the sandbox open it again.
    static let bookmarkEnding = ".bookmark"
    func bookmark(_ key: String) -> Data? { options[key + Self.bookmarkEnding].flatMap { Data(base64Encoded: $0) } }
    #endif
    func flag(_ key: String, _ initial: Bool) -> Bool { options[key].map { $0 == "true" } ?? initial }
}

enum DockWidgetGroup: String, CaseIterable { case time, focus, media, mac, developer, tools
    @MainActor var title: String {
        switch self {
        case .time: t("Time and Calendar", "زمان و تقویم")
        case .focus: t("Focus", "تمرکز")
        case .media: t("Media", "رسانه")
        case .mac: t("Your Mac", "مک")
        case .developer: t("Developer", "برنامه‌نویسی")
        case .tools: t("Tools", "ابزارها")
        }
    }
}
