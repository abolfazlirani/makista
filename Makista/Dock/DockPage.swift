import AppKit
import MakistaKit
import SwiftUI

/// The Dock's settings, with the bar itself on top.
struct DockPage: View {
    @Binding var settings: DockSettings
    @State private var tab: Tab
    @State private var chosen: UUID?

    enum Tab: CaseIterable { case look, behavior, items, widgets, profiles
        @MainActor var title: String {
            switch self {
            case .look: t("Look", "ظاهر")
            case .behavior: t("Behavior", "رفتار")
            case .items: t("Apps", "برنامه‌ها")
            case .widgets: t("Widgets", "ابزارک‌ها")
            case .profiles: t("Profiles", "نمایه‌ها")
            }
        }
    }

    init(settings: Binding<DockSettings>, tab: Tab = .look) { _settings = settings; _tab = State(initialValue: tab) }

    /// The profile the page works on.
    private var profile: UUID { settings.profile(chosen ?? settings.current).id }

    #if APPSTORE
    private var introduction: String {
        t("This is how it will look. Turn it on when you like it. It sits beside the Mac’s own Dock.",
          "نوار شما این شکلی خواهد بود. هر وقت پسندیدید روشنش کنید. کنار داک خود مک می‌نشیند.")
    }
    private var whyHidden: String { t("The Bar is hidden until you move the pointer to its edge.", "نوار پنهان است تا وقتی نشانگر را به لبهٔ آن ببرید.") }
    #else
    private var introduction: String {
        t("This is how it will look. Turn it on when you like it; the Mac’s own Dock stays until you say otherwise.",
          "\(Bar.fa) شما این شکلی خواهد بود. هر وقت پسندیدید روشنش کنید؛ داک خود مک تا وقتی نخواهید سر جایش می‌ماند.")
    }
    private var whyHidden: String {
        settings.behavior.hiding == .always ? t("The \(Bar.en) is hidden until you move the pointer to its edge.", "\(Bar.fa) پنهان است تا وقتی نشانگر را به لبهٔ آن ببرید.")
          : t("The \(Bar.en) is hidden now because a window lies where it goes. Move the pointer to that edge to see it.", "\(Bar.fa) الان پنهان است، چون پنجره‌ای روی جای آن است. نشانگر را به همان لبه ببرید تا بیاید.")
    }
    #endif

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Toggle(t("On", "روشن"), isOn: $settings.enabled).toggleStyle(.switch)
                Spacer(minLength: 0)
                Picker("", selection: $tab) { ForEach(Tab.allCases, id: \.self) { Text($0.title).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().fixedSize().accessibilityLabel(t("Section", "بخش"))
                Spacer(minLength: 0)
                if settings.profiles.count > 1 {
                    Picker(t("Profile", "نمایه"), selection: Binding(get: { profile }, set: { chosen = $0 })) {
                        ForEach(settings.profiles) { Text($0.displayName).tag($0.id) }
                    }
                    .labelsHidden().frame(maxWidth: 150).accessibilityLabel(t("Profile", "نمایه")).help(t("The profile you are changing", "نمایه‌ای که تغییر می‌دهید"))
                }
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 10)
            DockPreview(settings: settings, profile: profile).padding(.horizontal, 20)
            if !settings.enabled {
                Text(introduction)
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24).padding(.top, 8)
            }
            #if !APPSTORE
            if settings.enabled { MacDockNotice(settings: $settings) }
            #endif
            if settings.enabled, DockController.shared.isOutOfSight {
                HStack(spacing: 10) {
                    Image(systemName: "eye.slash").foregroundStyle(.orange).accessibilityHidden(true)
                    Text(whyHidden)
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button(t("Show It", "نشانش بده")) { DockController.shared.introduce() }
                    Button(t("Never Hide", "هیچ‌وقت پنهان نشود")) { settings.behavior.hiding = .never }
                }
                .padding(.horizontal, 24).padding(.top, 10)
            }
            switch tab {
            case .look: DockLookForm(look: $settings.look)
            case .behavior: DockBehaviorForm(settings: $settings)
            case .items: DockItemsList(settings: $settings, profile: profile)
            case .widgets: DockWidgetsList(settings: $settings, profile: profile)
            case .profiles: DockProfilesForm(settings: $settings, chosen: Binding(get: { profile }, set: { chosen = $0 }))
            }
        }
    }
}

private struct DockLookForm: View {
    @Binding var look: DockLook

    var body: some View {
        Form {
            Section(t("Shape", "شکل")) {
                DockPicker(t("Arrangement", "چیدمان"), $look.arrangement) { $0.title }
                DockPicker(t("Widgets", "ابزارک‌ها"), $look.widgetSide) { $0.title }
                DockPicker(t("Place on the screen", "جای \(Bar.fa) روی صفحه"), $look.edge) { $0.title }
                DockPicker(t("Along the edge", "جا در طول لبه"), $look.alignment) { $0.title(look.edge) }
                #if !APPSTORE
                if !look.edge.isSide { DockPicker(t("Order", "ترتیب"), $look.order) { $0.title } }
                #endif
            }
            Section {
                DockSlider(title: t("Icon size", "اندازهٔ آیکون‌ها"), value: $look.iconSize, range: DockLook.iconSizes)
                DockSlider(title: t("Between icons", "فاصلهٔ آیکون‌ها"), value: $look.spacing, range: 0...40)
                DockSlider(title: t("Around icons", "حاشیهٔ دور آیکون‌ها"), value: $look.padding, range: 4...40)
                if look.arrangement == .apart { DockSlider(title: t("Between pieces", "فاصلهٔ تکه‌ها"), value: $look.plateGap, range: 0...60) }
                DockSlider(title: t("Round corners", "گردی گوشه‌ها"), value: $look.radius, range: 0...64)
                DockSlider(title: t("From the screen’s edge", "فاصله از لبهٔ صفحه"), value: $look.edgeGap, range: 0...80)
            } header: { Text(t("Size", "اندازه")) } footer: {
                Text(t("If there is no room for every app, the icons shrink until there is.", "اگر همهٔ برنامه‌ها جا نشوند، آیکون‌ها تا جایی که لازم باشد کوچک می‌شوند."))
            }
            Section(t("Under the Pointer", "زیر نشانگر")) {
                DockPicker(t("Icon", "آیکون"), $look.hover) { $0.title }
                if look.hover == .lift { DockSlider(title: t("How far it lifts", "مقدار بالا آمدن"), value: $look.lift, range: 0...40) }
                if look.hover == .magnify {
                    DockSlider(title: t("Largest size", "بزرگ‌ترین اندازه"), value: $look.magnified, range: DockLook.iconSizes)
                    if look.magnified <= look.iconSize {
                        Text(t("Make this larger than the icon size to see it.", "برای دیدن اثرش، این را از اندازهٔ آیکون‌ها بزرگ‌تر کنید.")).font(.callout).foregroundStyle(.secondary)
                    }
                }
                DockPicker(t("Show names", "نمایش نام‌ها"), $look.labels) { $0.title }
                DockSlider(title: t("Speed of movement", "سرعت حرکت"), value: $look.motion, range: 0...2, step: 0.1, unit: .times)
            }
            Section(t("Surface", "سطح")) {
                DockPicker(t("Material", "جنس"), $look.material) { $0.title }
                DockSlider(title: t("Opacity", "پررنگی زمینه"), value: $look.opacity, range: 0...1, step: 0.01, unit: .share)
                Toggle(t("Tint", "رنگ‌آمیزی"), isOn: Binding(get: { look.tint != nil }, set: { look.tint = $0 ? SharedColor(red: 0.25, green: 0.45, blue: 0.85) : nil }))
                if let tint = look.tint {
                    ColorPicker(t("Color", "رنگ"), selection: Binding(get: { tint.paint }, set: { new in
                        if let c = NSColor(new).usingColorSpace(.sRGB) { look.tint = SharedColor(red: c.redComponent, green: c.greenComponent, blue: c.blueComponent) }
                    }), supportsOpacity: false)
                    DockSlider(title: t("Strength", "شدت"), value: $look.tintStrength, range: 0...1, step: 0.01, unit: .share)
                }
            }
            Section { Button(t("Back to the Usual Look", "برگشت به ظاهر معمول")) { look = DockLook() }.disabled(look == DockLook()) }
        }
        .formStyle(.grouped)
    }
}

private struct DockBehaviorForm: View {
    @Binding var settings: DockSettings
    @State private var displays: [(id: String, name: String)] = []

    var body: some View {
        let b = settings.behavior
        Form {
            Section(t("Hiding", "پنهان شدن")) {
                DockPicker(t("Hide the \(Bar.en)", "پنهان شدن \(Bar.fa)"), $settings.behavior.hiding) { $0.title }
                DockSlider(title: t("Wait before it appears", "مکث پیش از پیدا شدن"), value: $settings.behavior.revealDelay, range: 0...2, step: 0.05, unit: .seconds)
                DockSlider(title: t("Wait before it leaves", "مکث پیش از رفتن"), value: $settings.behavior.hideDelay, range: 0...5, step: 0.1, unit: .seconds)
                DockSlider(title: t("Edge that brings it back", "پهنای لبه‌ای که آن را برمی‌گرداند"), value: $settings.behavior.revealThickness, range: 1...20)
                Toggle(t("Available over full-screen apps", "در دسترس روی برنامه‌های تمام‌صفحه"), isOn: $settings.behavior.overFullScreen)
                DockShortcutRow(title: t("Shortcut to show or hide it", "میان‌بر نمایش و پنهان کردن"), combo: $settings.behavior.toggleShortcut)
            }
            Section(t("Displays", "نمایشگرها")) {
                DockPicker(t("Show the \(Bar.en) on", "نمایش \(Bar.fa) روی"), $settings.behavior.displays) { $0.title }
                if b.displays == .chosen {
                    ForEach(displays, id: \.id) { d in Toggle(d.name, isOn: $settings.behavior.chosenDisplays.has(d.id)) }
                    if !displays.contains(where: { b.chosenDisplays.contains($0.id) }) {
                        Text(t("None of the chosen displays is connected, so the main one is used.", "هیچ‌کدام از نمایشگرهای انتخابی وصل نیست، پس از نمایشگر اصلی استفاده می‌شود.")).font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            Section(t("Apps", "برنامه‌ها")) {
                Toggle(t("Show open apps", "نمایش برنامه‌های باز"), isOn: $settings.behavior.showsRunning)
                Toggle(t("Dot beside open apps", "نقطه کنار برنامه‌های باز"), isOn: $settings.behavior.showsDots)
                Toggle(t("Fade the icons of hidden apps", "کم‌رنگ کردن آیکون برنامه‌های پنهان"), isOn: $settings.behavior.dimsHidden)
                Toggle(t("Show recent apps", "نمایش برنامه‌های اخیر"), isOn: $settings.behavior.showsRecent)
                if b.showsRecent { LabeledContent(t("How many", "تعداد")) { HStack { Text(number(b.recentCount)).foregroundStyle(.secondary); Stepper("", value: $settings.behavior.recentCount, in: 1...10).labelsHidden().accessibilityLabel(t("How many", "تعداد")) } } }
                #if !APPSTORE
                DockPicker(t("A click on the app in front", "کلیک روی برنامهٔ جلویی"), $settings.behavior.activeClick) { $0.title }
                #endif
                Toggle(t("Icons bounce while an app opens", "پریدن آیکون هنگام باز شدن برنامه"), isOn: $settings.behavior.bounces)
            }
            #if !APPSTORE
            Section {
                Toggle(t("Badges on icons", "نشان عدد روی آیکون‌ها"), isOn: $settings.behavior.showsBadges)
                Toggle(t("List an app’s windows in its menu", "فهرست پنجره‌ها در منوی برنامه"), isOn: $settings.behavior.listsWindows)
                if !Permission.shared.granted, b.showsBadges || b.listsWindows || b.activeClick == .windows {
                    LabeledContent {
                        Button(t("Open System Settings", "باز کردن تنظیمات سیستم")) { Permission.shared.openSettings() }
                    } label: {
                        Text(t("These need Makista’s permission in System Settings. Everything else works without it.",
                               "این‌ها به مجوز مکیستا در تنظیمات سیستم نیاز دارند. بقیهٔ \(Bar.fa) بدون آن کار می‌کند.")).foregroundStyle(.secondary)
                    }
                }
            } header: { Text(t("Badges and Windows", "نشان‌ها و پنجره‌ها")) }
            #endif
            Section(t("In the Bar", "در نوار")) {
                #if !APPSTORE
                Toggle(t("Trash", "سطل زباله"), isOn: $settings.behavior.showsTrash)
                #endif
                Toggle(t("Lines between groups", "خط میان گروه‌ها"), isOn: $settings.behavior.autoSeparators)
                DockPicker(t("Widgets that don’t fit", "ابزارک‌هایی که جا نمی‌شوند"), $settings.behavior.overflow) { $0.title }
                DockSlider(title: t("Press and hold", "مدت نگه داشتن"), value: $settings.behavior.holdDuration, range: 0.2...2, step: 0.05, unit: .seconds)
                Toggle(t("Lock the layout", "قفل کردن چیدمان"), isOn: $settings.behavior.isLocked)
            }
            #if !APPSTORE
            MacDockSection(settings: $settings)
            #endif
        }
        .formStyle(.grouped)
        .onAppear(perform: look)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in look() }
    }

    private func look() { displays = DockDisplayNames.all() }
}

@MainActor enum DockDisplayNames {
    static func all() -> [(id: String, name: String)] { NSScreen.screens.map { (DockController.identifier(of: $0), $0.localizedName) } }
}

extension Binding where Value == [String] {
    /// Whether the list holds this one, as a switch.
    func has(_ id: String) -> Binding<Bool> {
        Binding<Bool>(get: { wrappedValue.contains(id) }, set: { on in
            if on { if !wrappedValue.contains(id) { wrappedValue.append(id) } } else { wrappedValue.removeAll { $0 == id } }
        })
    }
}
