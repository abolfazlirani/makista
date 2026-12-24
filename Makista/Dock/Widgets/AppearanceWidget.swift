import SwiftUI

// MARK: - Appearance

/// Light or Dark for the whole Mac, through System Events. macOS asks for permission the first time, which only the card's button may bring up.
@MainActor @Observable final class MacAppearance {
    static let shared = MacAppearance()
    private(set) var isDark = MacAppearance.now
    private(set) var isDenied = false
    private(set) var isWorking = false
    private static var now: Bool { UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleInterfaceStyle"] as? String == "Dark" }
    var followsTime: Bool { UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleInterfaceStyleSwitchesAutomatically"] as? Bool == true }

    private init() {
        DistributedNotificationCenter.default().addObserver(forName: .init("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { _ in
            // The new value is written a moment after the notice.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { MainActor.assumeIsolated { MacAppearance.shared.isDark = MacAppearance.now } }
        }
    }

    func set(dark: Bool) {
        guard !isWorking else { return }
        isWorking = true
        Task {
            let script = "tell application \"System Events\" to tell appearance preferences to set dark mode to \(dark ? "true" : "false")"
            let out = try? await ToolRunner.run("/usr/bin/osascript", ["-e", script], timeout: 120)
            isWorking = false
            isDenied = out?.status != 0
            WidgetMemory.shared.saved.canSwitchAppearance = !isDenied
            isDark = Self.now
        }
    }
}

enum AppearanceWidget: DockWidget {
    static let id = "appearance"
    static var title: String { t("Appearance", "ظاهر مک") }
    static let symbol = "circle.lefthalf.filled"
    static let group = DockWidgetGroup.tools
    static var options: [WidgetOption] { [.toggle("clickSwitches", t("Switch with a click", "تغییر با کلیک"), true)] }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { AppearanceFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { AppearanceCard() }
    static func click(_ widget: PlacedWidget) -> Bool {
        guard widget.flag("clickSwitches", true), WidgetMemory.shared.saved.canSwitchAppearance else { return false }
        MacAppearance.shared.set(dark: !MacAppearance.shared.isDark)
        return true
    }
}

private struct AppearanceFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let dark = MacAppearance.shared.isDark, state = dark ? t("Dark", "تیره") : t("Light", "روشن")
        ToolFace(widget: widget, height: height, name: AppearanceWidget.title, symbol: dark ? "moon.fill" : "sun.max.fill", detail: state, tint: dark ? .indigo : .orange)
    }
}

private struct AppearanceCard: View {
    private let mac = MacAppearance.shared
    var body: some View {
        WidgetCard(title: AppearanceWidget.title, symbol: AppearanceWidget.symbol) {
            if mac.isDenied {
                ProblemView(problem: .notAllowed("System Events"), symbol: "hand.raised") { SystemSettingsButton(page: "Automation") }
            }
            TileGrid(items: [Tile(id: "light", symbol: "sun.max.fill", title: t("Light", "روشن"), isOn: !mac.isDark) { mac.set(dark: false) }, Tile(id: "dark", symbol: "moon.fill", title: t("Dark", "تیره"), isOn: mac.isDark) { mac.set(dark: true) }]).disabled(mac.isWorking)
            if !WidgetMemory.shared.saved.canSwitchAppearance {
                Text(t("The first time you choose one, macOS asks whether Makista may control System Events. That is the part of macOS that switches the appearance.", "بار اول که یکی را انتخاب کنید، مک می‌پرسد آیا مکیستا اجازه دارد System Events را کنترل کند. این همان بخشی از مک است که ظاهر را عوض می‌کند.")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if mac.followsTime { Text(t("Your Mac is set to change by itself during the day, so it may change back.", "مک شما طوری تنظیم شده که در طول روز خودش عوض شود؛ پس شاید دوباره برگردد.")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
    }
}
