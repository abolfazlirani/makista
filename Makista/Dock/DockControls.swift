import AppKit
import MakistaKit
import SwiftUI

/// A slider with its value written beside it.
struct DockSlider: View {
    enum Unit { case points, seconds, share, times }
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step = 1.0
    var unit = Unit.points

    @MainActor static func text(_ value: Double, _ unit: Unit) -> String {
        let locale = Store.shared.settings.language.locale
        switch unit {
        case .points: return t("\(number(Int(value.rounded()))) pt", "\(number(Int(value.rounded()))) پوینت")
        case .share: return percent(value)
        case .seconds:
            let n = value.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
            return t("\(n) s", "\(n) ثانیه")
        case .times:
            let n = value.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
            return value <= 0 ? t("Off", "خاموش") : t("\(n)×", "\(n) برابر")
        }
    }

    var body: some View {
        LabeledContent(title) {
            HStack {
                // Rounded here, as a slider with steps draws a mark for each of them.
                Slider(value: Binding(get: { value }, set: { value = min(max(($0 / step).rounded() * step, range.lowerBound), range.upperBound) }), in: range)
                    .labelsHidden().accessibilityLabel(title).accessibilityValue(Self.text(value, unit)).frame(minWidth: 120)
                Text(Self.text(value, unit)).monospacedDigit().foregroundStyle(.secondary).frame(width: 76, alignment: .trailing)
            }
        }
    }
}

/// A picker over every case of a choice, with names for them.
struct DockPicker<Choice: Hashable & CaseIterable>: View where Choice.AllCases: RandomAccessCollection {
    let title: String
    @Binding var value: Choice
    let name: (Choice) -> String
    init(_ title: String, _ value: Binding<Choice>, _ name: @escaping (Choice) -> String) { self.title = title; _value = value; self.name = name }
    var body: some View { Picker(title, selection: $value) { ForEach(Choice.allCases, id: \.self) { Text(name($0)).tag($0) } } }
}

/// The size and the options of one placed widget. Its card and the settings page share it.
struct WidgetOptionsEditor: View {
    @Binding var widget: PlacedWidget

    var body: some View {
        if let kind = DockWidgets.kind(widget.kind) {
            VStack(alignment: .leading, spacing: 10) {
                if kind.sizes.count > 1 {
                    row(t("Size", "اندازه")) {
                        Picker("", selection: $widget.size) { ForEach(kind.sizes, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize()
                            .accessibilityLabel(t("Size", "اندازه"))
                    }
                }
                ForEach(kind.options) { option in control(option) }
                if !widget.options.isEmpty {
                    Button(t("Back to the Usual Options", "برگشت به گزینه‌های معمول")) { widget.options = [:] }.buttonStyle(.link)
                }
            }
        }
    }

    private func row(_ title: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack { Text(title).lineLimit(2).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 12); control() }
    }
    private func text(_ o: WidgetOption) -> Binding<String> {
        Binding(get: { widget.options[o.id] ?? o.initial }, set: { widget.options[o.id] = $0 == o.initial ? nil : $0 })
    }
    private static func plain(_ v: Double) -> String { v == v.rounded() && abs(v) < 1e15 ? String(Int(v)) : String(v) }

    @ViewBuilder private func control(_ o: WidgetOption) -> some View {
        switch o.control {
        case .toggle:
            row(o.title) { Toggle("", isOn: Binding(get: { text(o).wrappedValue == "true" }, set: { text(o).wrappedValue = $0 ? "true" : "false" })).toggleStyle(.switch).controlSize(.small).labelsHidden().accessibilityLabel(o.title) }
        case .text:
            row(o.title) { TextField("", text: text(o)).textFieldStyle(.roundedBorder).labelsHidden().frame(width: 170).accessibilityLabel(o.title) }
        case .number(let range, let step):
            let value = Binding<Double>(get: { Double(text(o).wrappedValue) ?? Double(o.initial) ?? range.lowerBound },
                                        set: { if $0.isFinite { text(o).wrappedValue = Self.plain(min(max($0, range.lowerBound), range.upperBound)) } })
            row(o.title) {
                HStack(spacing: 4) {
                    TextField("", value: value, format: .number.precision(.fractionLength(0...2)).locale(Store.shared.settings.language.locale))
                        .textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).labelsHidden().frame(width: 74).accessibilityLabel(o.title)
                    Stepper("", value: value, in: range, step: step).labelsHidden().accessibilityLabel(o.title)
                }
            }
        case .choice(let choices):
            row(o.title) {
                Picker("", selection: text(o)) {
                    ForEach(choices, id: \.value) { Text($0.title).tag($0.value) }
                    // A choice that is gone, such as a removed project, still shows as chosen.
                    if !choices.contains(where: { $0.value == text(o).wrappedValue }) { Text(t("No longer available", "دیگر در دسترس نیست")).tag(text(o).wrappedValue) }
                }
                .labelsHidden().fixedSize().accessibilityLabel(o.title)
            }
        case .folder:
            let path = text(o).wrappedValue
            row(o.title) {
                if !path.isEmpty { Text((path as NSString).lastPathComponent).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(path) }
                Button(t("Choose…", "انتخاب…")) {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true; panel.canChooseFiles = false
                    panel.prompt = t("Choose", "انتخاب")
                    NSApp.activate(ignoringOtherApps: true)
                    if panel.runModal() == .OK, let url = panel.url {
                        text(o).wrappedValue = url.plainPath
                        #if APPSTORE
                        widget.options[o.id + PlacedWidget.bookmarkEnding] = KeptFile.bookmark(url)?.base64EncodedString()
                        #endif
                    }
                }
            }
        }
    }
}

/// Records a shortcut, can clear it, and says when it can't work.
struct DockShortcutRow: View {
    let title: String
    @Binding var combo: KeyCombo?

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                KeyRecorder(combo: $combo)
                if combo != nil {
                    Button { combo = nil } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless).foregroundStyle(.secondary)
                        .accessibilityLabel(t("Remove the shortcut", "حذف میان‌بر")).help(t("Remove the shortcut", "حذف میان‌بر"))
                }
            }
        }
        if let combo, let why = problem(combo) { Label(why, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange) }
    }

    private func problem(_ combo: KeyCombo) -> String? {
        if !DockHotKeys.isUsable(combo) { return t("Add ⌘, ⌥ or ⌃, so the key still types in other apps.", "⌘، ⌥ یا ⌃ را هم بگیرید تا این کلید در برنامه‌های دیگر همچنان کار کند.") }
        return DockController.shared.taken.contains(combo) ? t("This shortcut is already in use. Choose another.", "این میان‌بر از قبل استفاده می‌شود. یکی دیگر انتخاب کنید.") : nil
    }
}

// MARK: Names of the choices

@MainActor extension DockArrangement { var title: String { self == .oneBar ? t("All in one bar", "همه در یک نوار") : t("Each widget apart", "هر ابزارک جدا") } }
@MainActor extension DockHover {
    var title: String { switch self { case .lift: t("Lift the icon", "بالا آمدن آیکون"); case .magnify: t("Magnify", "بزرگ شدن"); case .name: t("Name only", "فقط نام") } }
}
@MainActor extension DockLabels {
    var title: String { switch self { case .onHover: t("Under the pointer", "زیر نشانگر"); case .always: t("Always", "همیشه"); case .never: t("Never", "هیچ‌وقت") } }
}
@MainActor extension DockMaterial {
    var title: String {
        switch self {
        case .glass: if #available(macOS 26, *) { t("Liquid Glass", "شیشهٔ مایع") } else { t("Glass", "شیشه") }
        case .frosted: t("Frosted", "مات")
        case .solid: t("Solid", "یکدست")
        }
    }
}
@MainActor extension DockAlignment {
    func title(_ edge: DockEdge) -> String {
        switch self {
        case .center: t("In the middle", "وسط")
        case .start: edge.isSide ? t("At the top", "بالا") : t("At the start", "ابتدا")
        case .end: edge.isSide ? t("At the bottom", "پایین") : t("At the end", "انتها")
        }
    }
}
#if !APPSTORE
@MainActor extension DockOrder {
    var title: String { switch self { case .language: t("Same as the language", "مطابق زبان"); case .leftToRight: t("From the left", "از چپ"); case .rightToLeft: t("From the right", "از راست") } }
}
#endif
@MainActor extension DockWidgetSide { var title: String { self == .after ? t("After the apps", "بعد از برنامه‌ها") : t("Before the apps", "پیش از برنامه‌ها") } }
#if !APPSTORE
@MainActor extension DockActiveClick {
    var title: String { switch self { case .hide: t("Hides it", "آن را پنهان می‌کند"); case .windows: t("Shows its windows", "پنجره‌هایش را نشان می‌دهد"); case .nothing: t("Does nothing", "کاری نمی‌کند") } }
}
#endif
@MainActor extension DockOverflow { var title: String { self == .pages ? t("Pages with dots", "صفحه‌های نقطه‌دار") : t("A stack that opens", "دسته‌ای که باز می‌شود") } }
@MainActor extension DockDisplays {
    var title: String { switch self { case .main: t("Main display", "نمایشگر اصلی"); case .all: t("All displays", "همهٔ نمایشگرها"); case .chosen: t("Chosen displays", "نمایشگرهای انتخابی") } }
}
@MainActor extension DockFolderView.Face { var title: String { self == .folder ? t("The folder", "خود پوشه") : t("Its newest item", "تازه‌ترین مورد") } }
@MainActor extension DockFolderView.Click { var title: String { self == .card ? t("Opens its card", "کارتش را باز می‌کند") : t("Opens it in Finder", "در Finder باز می‌کند") } }
