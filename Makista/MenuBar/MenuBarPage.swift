import MakistaKit
import SwiftUI

struct MenuBarPage: View {
    @Binding var settings: MenuBarSettings
    @State private var tab: Tab
    private let controller: MenuBarController
    private let open: UUID?
    enum Tab: CaseIterable { case items, look, room }

    init(settings: Binding<MenuBarSettings>, tab: Tab = .items, open: UUID? = nil, controller: MenuBarController? = nil) {
        _settings = settings; _tab = State(initialValue: tab); self.open = open
        self.controller = controller ?? .shared
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Toggle(t("On", "روشن"), isOn: $settings.enabled).toggleStyle(.switch)
                Spacer()
                Picker("", selection: $tab) {
                    Text(t("Items", "موردها")).tag(Tab.items)
                    Text(t("Look", "ظاهر")).tag(Tab.look)
                    Text(t("Room and Clicks", "جا و کلیک")).tag(Tab.room)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            MenuBarStrip(settings: settings, waiting: settings.enabled ? controller.waiting : []).padding(.horizontal, 20).padding(.bottom, 4)
            switch tab {
            case .items: MenuBarItemsForm(settings: $settings, controller: controller, open: open)
            case .look: MenuBarLookForm(settings: $settings)
            case .room: MenuBarRoomForm(settings: $settings, controller: controller)
            }
        }
        // The app does this as well; here it makes the page follow at once.
        .onChange(of: settings, initial: true) { _, new in controller.settings = new }
        .onChange(of: controller.asked, initial: true) { _, new in if new != nil { tab = .items } }
    }
}

/// What the menu bar would show, with real readings.
private struct MenuBarStrip: View {
    let settings: MenuBarSettings, waiting: [UUID]
    var body: some View {
        let items = settings.items.filter(\.isOn)
        ScrollView(.horizontal) {
            HStack(spacing: 14) {
                if items.isEmpty { Text(t("Nothing is chosen yet.", "هنوز چیزی انتخاب نشده است.")).font(.callout).foregroundStyle(.secondary).environment(\.layoutDirection, WidgetDates.language.direction) }
                ForEach(items) { item in MenuBarLivePicture(item: item, settings: settings).opacity(isThere(item) ? 1 : 0.35).help(item.title) }
                Image(systemName: "switch.2").foregroundStyle(.tertiary).accessibilityHidden(true)
            }
            .padding(.horizontal, 12).frame(minHeight: 32)
        }
        .scrollIndicators(.never).defaultScrollAnchor(.trailing)
        // The bar itself runs this way whatever language Makista speaks.
        .leftToRight()
        .background(.primary.opacity(0.06), in: .rect(cornerRadius: 10)).clipShape(.rect(cornerRadius: 10))
        .accessibilityElement(children: .contain).accessibilityLabel(t("Preview", "پیش‌نمایش"))
    }
    private func isThere(_ item: MenuBarItem) -> Bool { !waiting.contains(item.id) && item.parts.contains { MenuBarFaces.isShown($0, MenuBarFaces.face($0, .now)) } }
}

// MARK: Items

private struct MenuBarItemsForm: View {
    @Binding var settings: MenuBarSettings
    let controller: MenuBarController
    @State private var opened: UUID?

    init(settings: Binding<MenuBarSettings>, controller: MenuBarController, open: UUID?) { _settings = settings; self.controller = controller; _opened = State(initialValue: open) }

    var body: some View {
        ScrollViewReader { scroll in
            Form {
                Section {
                    if settings.items.isEmpty { Text(t("Nothing here yet. Add something below.", "هنوز چیزی این‌جا نیست. از پایین اضافه کنید.")).foregroundStyle(.secondary) }
                    ForEach(Array(settings.items.enumerated()), id: \.element.id) { i, item in
                        VStack(alignment: .leading, spacing: 10) {
                            row(item, i)
                            if opened == item.id { MenuBarItemEditor(settings: $settings, id: item.id) { opened = $0 }.padding(.leading, 6).padding(.bottom, 6) }
                        }
                        .id(item.id)
                    }
                } header: { Text(t("In the Menu Bar", "در نوار منو")) } footer: {
                    Text(t("The last one stands beside the clock. You can also hold ⌘ and drag them in the menu bar itself, or drag one off it.", "آخری کنار ساعت می‌نشیند. در خود نوار منو هم می‌توانید با نگه داشتن ⌘ جابه‌جایشان کنید یا یکی را بیرون بکشید."))
                }
                ForEach(MenuBarGroup.allCases, id: \.self) { group in
                    Section(group.title) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 8)], spacing: 8) { ForEach(group.kinds) { kind in add(kind) } }
                    }
                }
            }
            .formStyle(.grouped)
            .onChange(of: controller.asked, initial: true) { _, new in
                guard let new else { return }
                opened = new; controller.asked = nil
                scroll.scrollTo(new, anchor: .top)
            }
        }
    }

    private func add(_ kind: MenuBarKind) -> some View {
        let count = settings.items.flatMap(\.parts).count { $0.kind == kind }
        return Button { settings.add(kind) } label: {
            HStack(spacing: 8) {
                Image(systemName: kind.symbol).frame(width: 20).foregroundStyle(.tint)
                Text(kind.title).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                Image(systemName: count > 0 ? "checkmark" : "plus").font(.caption).foregroundStyle(.secondary)
            }
            .padding(8).background(.primary.opacity(0.05), in: .rect(cornerRadius: 9)).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel(t("Add \(kind.title)", "افزودن \(kind.title)")).accessibilityValue(count > 0 ? t("Already there", "هم‌اکنون هست") : "")
        .help(count > 0 ? t("Already there. A click adds another one.", "هم‌اکنون هست. با کلیک یکی دیگر اضافه می‌شود.") : "")
    }

    private func row(_ item: MenuBarItem, _ i: Int) -> some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(get: { item.isOn }, set: { on in edit(item.id) { $0.isOn = on } })).toggleStyle(.switch).controlSize(.mini).labelsHidden().accessibilityLabel(item.title)
            Image(systemName: item.glyph).frame(width: 22).foregroundStyle(.tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).lineLimit(1)
                if settings.enabled, controller.waiting.contains(item.id) { Text(t("No room for it now", "الان جا ندارد")).font(.caption).foregroundStyle(.orange) }
                else if item.isCombined { Text(t("Combined, \(number(item.parts.count)) readings", "ترکیبی، \(number(item.parts.count)) مورد")).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 8)
            OrderButtons(index: i, count: settings.items.count) { to in if settings.items.indices.contains(to) { settings.items.swapAt(i, to) } }
            DockRowButton(symbol: "slider.horizontal.3", label: t("Options", "گزینه‌ها")) { withAnimation { opened = opened == item.id ? nil : item.id } }
            DockRowButton(symbol: "minus.circle", label: t("Remove \(item.title)", "حذف \(item.title)")) { settings.items.removeAll { $0.id == item.id } }
        }
        .contextMenu {
            Button(t("Duplicate", "ساختن یک کپی")) {
                var copy = item
                copy.id = UUID(); for j in copy.parts.indices { copy.parts[j].id = UUID() }
                settings.items.insert(copy, at: i)
            }
        }
    }
    private func edit(_ id: UUID, _ change: (inout MenuBarItem) -> Void) { if let i = settings.items.firstIndex(where: { $0.id == id }) { change(&settings.items[i]) } }
}

// MARK: Look

private struct MenuBarLookForm: View {
    @Binding var settings: MenuBarSettings
    var body: some View {
        Form {
            Section(t("Text and Graphs", "متن و نمودار")) {
                DockSlider(title: t("Text size", "اندازهٔ متن"), value: $settings.textSize, range: MenuBarSettings.textSizes, step: 0.5)
                Toggle(t("Bold", "پررنگ"), isOn: $settings.isBold)
                DockSlider(title: t("Width of graphs", "پهنای نمودارها"), value: $settings.graphWidth, range: MenuBarSettings.graphWidths)
                Toggle(isOn: $settings.steadyWidth) {
                    Text(t("Keep each item’s width", "پهنای هر مورد ثابت بماند"))
                    Text(t("Leaves room for the longest figure, so the items beside it don’t move.", "برای بلندترین عدد جا نگه می‌دارد تا موردهای کناری تکان نخورند."))
                }
            }
            Section {
                color(t("Warning", "هشدار"), $settings.warnColor)
                color(t("Serious warning", "هشدار جدی"), $settings.alarmColor)
            } header: { Text(t("Warning Colors", "رنگ هشدار")) } footer: { Text(t("Each reading has its own warning levels, among its options.", "حد هشدار هر مورد در گزینه‌های خودش است.")) }
            Section {
                Toggle(t("Say more under the pointer", "توضیح بیشتر زیر نشانگر"), isOn: $settings.tooltips)
            }
        }
        .formStyle(.grouped)
    }
    private func color(_ title: String, _ value: Binding<SharedColor>) -> some View {
        ColorPicker(title, selection: Binding(get: { Color(value.wrappedValue) }, set: { if let new = SharedColor($0) { value.wrappedValue = new } }), supportsOpacity: false)
    }
}

// MARK: Room and clicks

private struct MenuBarRoomForm: View {
    @Binding var settings: MenuBarSettings
    let controller: MenuBarController
    @State private var asksToReset = false

    var body: some View {
        let room = controller.room
        Form {
            Section {
                DockSlider(title: t("At most, of the menu bar’s width", "حداکثر، از پهنای نوار منو"), value: $settings.limit, range: MenuBarSettings.limits, step: 0.05, unit: .share)
                if !room.hasNotch { DockSlider(title: t("Kept free for menus", "جای خالی برای منوها"), value: $settings.menuRoom, range: MenuBarSettings.menuRooms, step: 0.05, unit: .share) }
                Picker(t("What doesn’t fit", "آنچه جا نشود"), selection: $settings.overflow) {
                    Text(t("Waits behind one symbol", "پشت یک نماد می‌ماند")).tag(MenuBarOverflow.gather)
                    Text(t("Is left out", "نشان داده نمی‌شود")).tag(MenuBarOverflow.leaveOut)
                }
                if settings.enabled, room.most > 0 {
                    LabeledContent(t("Now", "اکنون")) {
                        Text(controller.waiting.isEmpty ? t("Everything fits", "همه جا شده‌اند") : t("\(number(controller.waiting.count)) had no room", "\(number(controller.waiting.count)) مورد جا نشد")).foregroundStyle(controller.waiting.isEmpty ? Color.secondary : .orange)
                    }
                }
            } header: { Text(t("Room", "جا")) } footer: {
                Text(note)
            }
            Section {
                DockSlider(title: t("Press and hold for", "مدت نگه داشتن"), value: $settings.holdDuration, range: MenuBarSettings.holds, step: 0.1, unit: .seconds)
            } header: { Text(t("Clicks", "کلیک")) } footer: {
                Text(t("What a click does is among each item’s options. Where it doesn’t open the panel, holding the item or clicking it with the right button does.", "کار کلیک در گزینه‌های هر مورد است. جایی که کلیک پنجره را باز نمی‌کند، با نگه داشتن مورد یا کلیک راست باز می‌شود."))
            }
            Section(t("Something Missing?", "چیزی دیده نمی‌شود؟")) {
                Text(t("macOS can hide any app’s items: look under Menu Bar in System Settings. It doesn’t tell Makista when it does.", "مک می‌تواند موردهای هر برنامه‌ای را پنهان کند: در تنظیمات سیستم بخش Menu Bar را ببینید. مک این را به مکیستا خبر نمی‌دهد.")).font(.callout).foregroundStyle(.secondary)
                Button(t("Open System Settings", "باز کردن تنظیمات سیستم")) { if let url = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension") { NSWorkspace.shared.open(url) } }
            }
            Section {
                Button(t("Back to the Usual Items and Look…", "برگشت به موردها و ظاهر معمول…")) { asksToReset = true }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(t("Go back to the usual menu bar?", "نوار منو به حالت معمول برگردد؟"), isPresented: $asksToReset) {
            Button(t("Go Back", "برگردان"), role: .destructive) { let on = settings.enabled; settings = MenuBarSettings(); settings.enabled = on }
            Button(t("Cancel", "انصراف"), role: .cancel) {}
        } message: { Text(t("Your items and their options here are lost. Notes, timers and the rest stay.", "موردها و گزینه‌هایشان در این صفحه از بین می‌روند. یادداشت‌ها، تایمرها و بقیه می‌مانند.")) }
    }
    private var note: String {
        let base = t("Makista’s items never take more than this, to leave room for the ones you already have. The ones beside the clock come first.", "موردهای مکیستا بیشتر از این جا نمی‌گیرند تا برای موردهای دیگر شما جا بماند. اول آن‌هایی می‌آیند که کنار ساعت‌اند.")
        guard #available(macOS 27, *) else { return base }
        return base + " " + t("This macOS doesn’t say how much room other apps’ items take. If something of theirs is missing, choose a smaller share.", "این نسخهٔ macOS نمی‌گوید موردهای برنامه‌های دیگر چقدر جا گرفته‌اند. اگر چیزی از آن‌ها دیده نمی‌شود، سهم کمتری انتخاب کنید.")
    }
}
