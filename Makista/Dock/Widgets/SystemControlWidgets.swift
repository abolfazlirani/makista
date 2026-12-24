import MakistaKit
import PadKit
import SwiftUI

// MARK: - Lock and Sleep

enum LockSleepWidget: DockWidget {
    static let id = "lockSleep"
    static var title: String { t("Lock and Sleep", "قفل و خواب") }
    static let symbol = "lock"
    static let group = DockWidgetGroup.mac
    enum Act: String, CaseIterable, Identifiable { case lock, display, saver, sleep
        var id: Self { self }
        @MainActor var title: String {
            switch self {
            case .lock: t("Lock Screen", "قفل صفحه")
            case .display: t("Turn Off Display", "خاموش کردن صفحه")
            case .saver: t("Screen Saver", "محافظ صفحه")
            case .sleep: t("Sleep", "خواب")
            }
        }
        var symbol: String { switch self { case .lock: "lock.fill"; case .display: "display"; case .saver: "sparkles.tv"; case .sleep: "moon.fill" } }
        @MainActor func run() {
            switch self {
            case .lock: ActionRunner.run(PadAction(.lockScreen))
            case .display: ActionRunner.run(PadAction(.sleepDisplay))
            case .saver: NSWorkspace.shared.open(URL(filePath: "/System/Library/CoreServices/ScreenSaverEngine.app"))
            case .sleep: Task { _ = try? await ToolRunner.run("/usr/bin/pmset", ["sleepnow"], timeout: 10) }
            }
        }
    }
    static var options: [WidgetOption] {
        [.choice("click", t("Click", "کلیک"), Act.allCases.map { ($0.rawValue, $0.title) } + [("card", t("Open the card", "باز کردن کارت"))])]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { LockSleepFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { LockSleepCard() }
    static func click(_ widget: PlacedWidget) -> Bool {
        guard let act = Act(rawValue: widget.value("click", "lock")) else { return false }
        act.run()
        return true
    }
}

private struct LockSleepFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let act = LockSleepWidget.Act(rawValue: widget.value("click", "lock")), title = act?.title ?? LockSleepWidget.title, symbol = act?.symbol ?? "lock.fill"
        if widget.size == .wide { WideFace(height: height, name: LockSleepWidget.title, title: title, detail: act == nil ? "" : t("With one click", "با یک کلیک")) { FaceSymbol(height: height, name: symbol, tint: .indigo) } }
        else { SmallFace(height: height, name: title, value: "") { FaceSymbol(height: height, name: symbol, tint: .indigo) } }
    }
}

private struct LockSleepCard: View {
    var body: some View {
        WidgetCard(title: LockSleepWidget.title, symbol: LockSleepWidget.symbol) {
            TileGrid(items: LockSleepWidget.Act.allCases.map { act in Tile(id: act.rawValue, symbol: act.symbol, title: act.title, action: act.run) })
        }
    }
}

// MARK: - Controls

enum ControlsWidget: DockWidget {
    static let id = "controls"
    static var title: String { t("Controls", "کنترل‌ها") }
    static let symbol = "slider.horizontal.3"
    static let group = DockWidgetGroup.mac
    static let actions: [ActionKind] = [.missionControl, .showDesktop, .screenshotArea, .screenshotTools, .spotlight, .lockScreen]
    static var options: [WidgetOption] {
        [.choice("click", t("Click", "کلیک"), [("card", t("Open the card", "باز کردن کارت"))] + (actions + [.mute]).map { ($0.rawValue, $0.title) }),
         .toggle("buttons", t("Buttons in the card", "دکمه‌ها در کارت"), true)]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { ControlsFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { ControlsCard(widget: widget) }
    static func click(_ widget: PlacedWidget) -> Bool {
        guard let kind = ActionKind(rawValue: widget.value("click", "card")) else { return false }
        return ActionRunner.run(PadAction(kind)) == .done
    }
}

private struct ControlsFace: View {
    let widget: PlacedWidget, height: CGFloat
    @State private var levels: [Double?] = [nil, nil, nil]
    var body: some View {
        let kind = ActionKind(rawValue: widget.value("click", "card")), names = [t("Brightness", "روشنایی"), t("Keyboard light", "نور صفحه‌کلید"), t("Volume", "صدا")]
        if widget.size == .wide {
            VStack(spacing: height * 0.09) {
                ForEach(0..<3, id: \.self) { i in
                    HStack(spacing: height * 0.1) {
                        Image(systemName: ["sun.max.fill", "keyboard", "speaker.wave.2.fill"][i]).font(.system(size: height * 0.17)).frame(width: height * 0.3)
                        CardBar(share: levels[i] ?? 0, tint: .primary.opacity(0.75)).scaleEffect(y: height * 0.09 / 6)
                    }
                }
            }
            .padding(.horizontal, height * 0.2).frame(width: height * FaceSize.wide, height: height).contentShape(Rectangle()).inMakistaLanguage()
            .accessibilityElement(children: .ignore).accessibilityLabel(ControlsWidget.title)
            .accessibilityValue(zip(names, levels).compactMap { name, level in level.map { "\(name) \(percent($0))" } }.joined(separator: ", "))
            .task { while !Task.isCancelled { let new = [DisplayBrightness.level, KeyboardLight.level, SystemVolume.level]; if new != levels { levels = new }; try? await Task.sleep(for: .seconds(2), tolerance: .seconds(1)) } }
        } else { SmallFace(height: height, name: kind?.title ?? ControlsWidget.title, value: "") { FaceSymbol(height: height, name: kind?.symbol ?? ControlsWidget.symbol) } }
    }
}

private struct ControlsCard: View {
    let widget: PlacedWidget
    @State private var brightness: Double?
    @State private var keyboard: Double?
    @State private var message: String?
    var body: some View {
        WidgetCard(title: ControlsWidget.title, symbol: ControlsWidget.symbol) {
            slider("sun.max.fill", t("Brightness", "روشنایی"), brightness, t("This display can’t be dimmed from here.", "نور این صفحه از این‌جا کم و زیاد نمی‌شود.")) { brightness = $0; DisplayBrightness.level = $0 }
            slider("keyboard", t("Keyboard light", "نور صفحه‌کلید"), keyboard, t("This keyboard has no light.", "این صفحه‌کلید نور ندارد.")) { keyboard = $0; KeyboardLight.level = $0 }
            VolumeSlider()
            if widget.flag("buttons", true) {
                TileGrid(items: ControlsWidget.actions.map { kind in
                    Tile(id: kind.rawValue, symbol: kind.symbol, title: kind.title) { if case .failed(let why) = ActionRunner.run(PadAction(kind)) { message = why } else { message = nil } }
                })
                if let message { Text(message).font(.caption).foregroundStyle(.orange) }
            }
        }
        .task { while !Task.isCancelled { brightness = DisplayBrightness.level; keyboard = KeyboardLight.level; try? await Task.sleep(for: .seconds(2)) } }
    }

    @ViewBuilder private func slider(_ symbol: String, _ name: String, _ level: Double?, _ missing: String, _ set: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).frame(minWidth: 20).foregroundStyle(.secondary).accessibilityHidden(true)
            if let level {
                Slider(value: Binding(get: { level }, set: set), in: 0...1).controlSize(.small).accessibilityLabel(name).accessibilityValue(percent(level))
                Text(percent(level)).font(.caption).monospacedDigit().foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
            } else { Text(missing).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
        }
    }
}

// MARK: - Spaces

enum SpacesWidget: DockWidget {
    static let id = "spaces"
    static var title: String { t("Spaces", "دسکتاپ‌ها") }
    static let symbol = "rectangle.split.3x1"
    static let group = DockWidgetGroup.mac
    static var options: [WidgetOption] {
        [.choice("click", t("Click", "کلیک"), [("right", t("Go one to the right", "رفتن به دسکتاپ راست")), ("left", t("Go one to the left", "رفتن به دسکتاپ چپ")), ("overview", ActionKind.missionControl.title), ("card", t("Open the card", "باز کردن کارت"))])]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { SpacesFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { SpacesCard() }
    static func click(_ widget: PlacedWidget) -> Bool {
        switch widget.value("click", "right") {
        case "overview": return ActionRunner.run(PadAction(.missionControl)) == .done
        case "card": return false
        // Without the permission the keys would go nowhere, so the card explains it.
        case let side: return Permission.shared.granted && ActionRunner.switchDesktop(side == "left" ? -1 : 1) == .done
        }
    }
}

private struct SpacesFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let click = widget.value("click", "right"), symbol = click == "right" ? "arrow.right.square" : click == "left" ? "arrow.left.square" : "rectangle.split.3x1"
        let what = click == "right" ? t("One to the right", "یکی به راست") : click == "left" ? t("One to the left", "یکی به چپ") : click == "overview" ? ActionKind.missionControl.title : ""
        if widget.size == .wide { WideFace(height: height, name: SpacesWidget.title, title: SpacesWidget.title, detail: what) { FaceSymbol(height: height, name: symbol) } }
        else { SmallFace(height: height, name: SpacesWidget.title, value: what) { FaceSymbol(height: height, name: symbol) } }
    }
}

private struct SpacesCard: View {
    private let permission = Permission.shared
    var body: some View {
        let left = SystemHotKey.desktopLeft.combo, right = SystemHotKey.desktopRight.combo
        WidgetCard(title: SpacesWidget.title, symbol: SpacesWidget.symbol) {
            HStack(spacing: 8) {
                step("arrow.left", t("Left", "چپ"), left?.label, -1); step("arrow.right", t("Right", "راست"), right?.label, 1)
            }
            .leftToRight()
            Button { ActionRunner.run(PadAction(.missionControl)) } label: { Label(ActionKind.missionControl.title, systemImage: ActionKind.missionControl.symbol).frame(maxWidth: .infinity) }
            if left == nil || right == nil {
                Text(t("Turn on “Move left a space” and “Move right a space” in System Settings, under Keyboard, Keyboard Shortcuts, Mission Control.", "در تنظیمات سیستم، بخش Keyboard، سپس Keyboard Shortcuts و Mission Control، گزینه‌های Move left a space و Move right a space را روشن کنید."))
                    .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if !permission.granted {
                Text(t("To press the shortcut for you, Makista needs to be allowed in System Settings, under Privacy & Security, \(permission.pageName). The steps are in Makista’s settings.", "برای این‌که مکیستا میان‌بر را به‌جای شما بزند، باید در تنظیمات سیستم، بخش Privacy & Security، صفحهٔ \(permission.pageName) اجازه بدهید. مرحله‌ها در تنظیمات مکیستا آمده است."))
                    .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                Button(t("Open System Settings", "باز کردن تنظیمات سیستم")) { permission.openSettings() }
            }
            Text(t("macOS gives apps no list of your desktops, so Makista can’t name or count them. It goes left and right by pressing your own shortcut.", "مک فهرست دسکتاپ‌ها را در اختیار برنامه‌ها نمی‌گذارد؛ پس مکیستا نمی‌تواند نام یا تعدادشان را نشان دهد. با زدن میان‌بر خودتان به چپ و راست می‌رود."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func step(_ symbol: String, _ title: String, _ keys: String?, _ by: Int) -> some View {
        Button { _ = ActionRunner.switchDesktop(by) } label: {
            VStack(spacing: 4) { Image(systemName: symbol).font(.title2); Text(title).font(.callout); Text(keys ?? t("Off", "خاموش")).font(.caption).foregroundStyle(.secondary) }
                .frame(maxWidth: .infinity, minHeight: 66).background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(keys == nil || !permission.granted).opacity(keys == nil || !permission.granted ? 0.5 : 1)
    }
}
