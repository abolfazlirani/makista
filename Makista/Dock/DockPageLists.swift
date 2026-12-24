import AppKit
import MakistaKit
import SwiftUI

/// Apps, folders, files and separators, in their order.
struct DockItemsList: View {
    @Binding var settings: DockSettings
    let profile: UUID
    @State private var open: UUID?

    init(settings: Binding<DockSettings>, profile: UUID, open: UUID? = nil) { _settings = settings; self.profile = profile; _open = State(initialValue: open) }

    private var items: [DockItem] { settings.items(of: profile) }
    private func edit(_ change: (inout [DockItem]) -> Void) { settings.editItems(of: profile, change) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Menu(t("Add", "افزودن")) {
                    Button(t("App…", "برنامه…")) { choose(apps: true) }
                    Button(t("Folder or File…", "پوشه یا فایل…")) { choose(apps: false) }
                    Button(t("Separator", "جداکننده")) { edit { $0.append(.separator()) } }
                }.fixedSize()
                #if !APPSTORE
                Button(t("Add from the Mac’s Dock", "افزودن از داک مک")) {
                    let found = MacDockList.items()
                    edit { items in for new in found where new.kind != .separator && !items.contains(where: { $0.isSame(as: new) }) { items.append(new) } }
                    settings.hasImported = true
                }
                #endif
                Spacer()
                Text(settings.profile(profile).ownItems == nil ? t("Shared by all profiles", "مشترک میان همهٔ نمایه‌ها") : t("Only in this profile", "فقط در این نمایه")).font(.callout).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            if items.isEmpty {
                ContentUnavailableView {
                    Label(t("Nothing kept in the \(Bar.en)", "چیزی در \(Bar.fa) نگه داشته نشده"), systemImage: "dock.rectangle")
                } description: {
                    Text(settings.hasImported ? t("Add apps and folders here, or drag them onto the \(Bar.en).", "برنامه‌ها و پوشه‌ها را این‌جا اضافه کنید یا روی \(Bar.fa) بکشید.")
                         : Self.beginning)
                }
            } else {
                List {
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 8) {
                            row(item)
                            if open == item.id, item.kind == .folder { folder(item).padding(.leading, 38).padding(.bottom, 6) }
                        }
                        .padding(.vertical, 2)
                        .contextMenu { mover(item.id) }
                    }
                    .onMove { from, to in edit { $0.move(fromOffsets: from, toOffset: to) } }
                }
                .scrollContentBackground(.hidden)
            }
        }
    }

    #if APPSTORE
    private static let beginning = "It begins with a few widgets. Add apps and folders here, or drag them onto the Bar."
    #else
    private static var beginning: String { t("The first time you turn it on, Makista copies the list of the Mac’s Dock.", "بار اول که روشنش کنید، مکیستا فهرست داک مک را کپی می‌کند.") }
    #endif

    @ViewBuilder private func mover(_ id: UUID) -> some View {
        let i = items.firstIndex { $0.id == id } ?? 0
        Button(t("Move Up", "انتقال به بالا")) { edit { if i > 0, i < $0.count { $0.swapAt(i, i - 1) } } }.disabled(i == 0)
        Button(t("Move Down", "انتقال به پایین")) { edit { if i + 1 < $0.count { $0.swapAt(i, i + 1) } } }.disabled(i + 1 >= items.count)
        Divider()
        Button(t("Remove", "حذف"), role: .destructive) { edit { $0.removeAll { $0.id == id } } }
    }

    private func row(_ item: DockItem) -> some View {
        HStack(spacing: 10) {
            if item.kind == .separator {
                Image(systemName: "square.split.2x1").frame(width: 28).foregroundStyle(.secondary)
                Text(t("Separator", "جداکننده")).foregroundStyle(.secondary)
            } else {
                Image(nsImage: DockIcons.icon(item)).resizable().aspectRatio(contentMode: .fit).frame(width: 28, height: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).lineLimit(1)
                    if item.url == nil { Text(t("Not found on this Mac", "روی این مک پیدا نشد")).font(.caption).foregroundStyle(.orange) }
                }
            }
            Spacer()
            if item.kind == .folder { DockRowButton(symbol: "slider.horizontal.3", label: t("Folder options", "گزینه‌های پوشه")) { withAnimation { open = open == item.id ? nil : item.id } } }
            DockRowButton(symbol: "minus.circle", label: t("Remove", "حذف")) { edit { $0.removeAll { $0.id == item.id } } }
        }
    }

    private func folder(_ item: DockItem) -> some View {
        let f = Binding(get: { items.first { $0.id == item.id }?.folder ?? item.folder },
                        set: { new in edit { items in if let i = items.firstIndex(where: { $0.id == item.id }) { items[i].folder = new } } })
        return Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
            line(t("A click", "کلیک")) { DockPicker("", f.click) { $0.title }.labelsHidden().fixedSize() }
            line(t("Icon", "آیکون")) { DockPicker("", f.face) { $0.title }.labelsHidden().fixedSize() }
            line(t("View As", "نوع نمایش")) { DockPicker("", f.layout) { $0.title }.labelsHidden().fixedSize() }
            line(t("Sort By", "مرتب‌سازی")) { DockPicker("", f.sort) { $0.title }.labelsHidden().fixedSize() }
            line(t("At most", "حداکثر")) { Stepper(value: f.limit, in: 5...500, step: 5) { Text(t("\(number(f.wrappedValue.limit)) items", "\(number(f.wrappedValue.limit)) مورد")) } .fixedSize() }
            line(t("Hidden files", "فایل‌های پنهان")) { Toggle("", isOn: f.showsHidden).labelsHidden().toggleStyle(.switch).controlSize(.small) }
            line(t("Free space", "فضای خالی")) { Toggle("", isOn: f.showsFreeSpace).labelsHidden().toggleStyle(.switch).controlSize(.small) }
        }
    }
    private func line(_ title: String, @ViewBuilder _ control: () -> some View) -> some View {
        GridRow { Text(title).foregroundStyle(.secondary); control().accessibilityLabel(title) }
    }

    /// The settings may live elsewhere than in the running Dock, so what is chosen goes through the binding.
    private func choose(apps: Bool) {
        let panel = DockController.itemPanel(apps: apps)
        guard panel.runModal() == .OK else { return }
        settings.add(panel.urls, to: profile)
    }
}

struct DockRowButton: View {
    let symbol: String, label: String
    let act: () -> Void
    var body: some View { Button(action: act) { Image(systemName: symbol) }.buttonStyle(.borderless).accessibilityLabel(label).help(label) }
}

/// The widgets of one profile, ready sets and everything that can be added.
struct DockWidgetsList: View {
    @Binding var settings: DockSettings
    let profile: UUID
    @State private var open: UUID?
    private struct Kind: Identifiable { let id: String, title: String, symbol: String, size: WidgetSize }

    init(settings: Binding<DockSettings>, profile: UUID, open: UUID? = nil) { _settings = settings; self.profile = profile; _open = State(initialValue: open) }

    private var widgets: [PlacedWidget] { settings.profile(profile).widgets }
    private func edit(_ change: (inout [PlacedWidget]) -> Void) { settings.editProfile(profile) { change(&$0.widgets) } }

    var body: some View {
        List {
            Section(t("Ready Sets", "مجموعه‌های آماده")) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 10, alignment: .top)], spacing: 10) {
                    ForEach(DockPreset.all) { preset in
                        Button { edit { $0 = preset.apply(to: $0, known: DockWidgets.known) } } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Label(preset.title.text, systemImage: preset.symbol).font(.callout.weight(.semibold))
                                Text(preset.about.text).font(.caption).foregroundStyle(.secondary).lineLimit(3, reservesSpace: true).multilineTextAlignment(.leading)
                            }
                            .padding(10).frame(maxWidth: .infinity, alignment: .topLeading).background(.primary.opacity(0.06), in: .rect(cornerRadius: 12)).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listRowSeparator(.hidden)
                Text(t("A set replaces the widgets here. Those whose options you changed are kept.", "هر مجموعه جای ابزارک‌های فعلی را می‌گیرد. آن‌هایی که گزینه‌هایشان را تغییر داده‌اید می‌مانند.")).font(.caption).foregroundStyle(.secondary)
            }
            Section(t("In the \(Bar.en)", "در \(Bar.fa)")) {
                if widgets.isEmpty { Text(t("No widgets yet. Choose a set above or add one below.", "هنوز ابزارکی نیست. از بالا یک مجموعه انتخاب کنید یا از پایین اضافه کنید.")).foregroundStyle(.secondary) }
                ForEach(widgets) { widget in
                    VStack(alignment: .leading, spacing: 10) {
                        row(widget)
                        if open == widget.id {
                            WidgetOptionsEditor(widget: Binding(get: { widgets.first { $0.id == widget.id } ?? widget },
                                                                set: { new in edit { all in if let i = all.firstIndex(where: { $0.id == new.id }) { all[i] = new } } }))
                                .frame(maxWidth: 440).padding(.leading, 34).padding(.bottom, 6)
                        }
                    }
                    .padding(.vertical, 2)
                    .contextMenu {
                        let i = widgets.firstIndex { $0.id == widget.id } ?? 0
                        Button(t("Move Up", "انتقال به بالا")) { edit { if i > 0, i < $0.count { $0.swapAt(i, i - 1) } } }.disabled(i == 0)
                        Button(t("Move Down", "انتقال به پایین")) { edit { if i + 1 < $0.count { $0.swapAt(i, i + 1) } } }.disabled(i + 1 >= widgets.count)
                        Button(t("Duplicate", "ساختن یک کپی")) { edit { var copy = widget; copy.id = UUID(); $0.insert(copy, at: min(i + 1, $0.count)) } }
                    }
                }
                .onMove { from, to in edit { $0.move(fromOffsets: from, toOffset: to) } }
            }
            ForEach(DockWidgetGroup.allCases, id: \.self) { group in
                let kinds = DockWidgets.all.filter { $0.group == group }.map { Kind(id: $0.id, title: $0.title, symbol: $0.symbol, size: $0.sizes.first ?? .small) }
                if !kinds.isEmpty {
                    Section(group.title) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 8)], spacing: 8) {
                            ForEach(kinds) { kind in
                                Button { edit { $0.append(PlacedWidget(kind: kind.id, size: kind.size)) } } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: kind.symbol).frame(width: 20).foregroundStyle(.tint)
                                        Text(kind.title).lineLimit(1)
                                        Spacer(minLength: 4)
                                        Image(systemName: "plus").font(.caption).foregroundStyle(.secondary)
                                    }
                                    .padding(8).background(.primary.opacity(0.05), in: .rect(cornerRadius: 9)).contentShape(.rect)
                                }
                                .buttonStyle(.plain).accessibilityLabel(t("Add \(kind.title)", "افزودن \(kind.title)"))
                            }
                        }
                        .listRowSeparator(.hidden)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden).padding(.top, 8)
    }

    #if APPSTORE
    private static var unknown: String { t("Makista doesn’t know this widget.", "مکیستا این ابزارک را نمی‌شناسد.") }
    #else
    private static var unknown: String { t("This copy of Makista doesn’t have it.", "این نسخهٔ مکیستا آن را ندارد.") }
    #endif

    private func row(_ widget: PlacedWidget) -> some View {
        let kind = DockWidgets.kind(widget.kind)
        return HStack(spacing: 10) {
            Image(systemName: kind?.symbol ?? "questionmark.square.dashed").frame(width: 24).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(kind?.title ?? t("Unknown widget", "ابزارک ناشناخته"))
                Text(kind.map { $0.sizes.count > 1 ? widget.size.title : "" } ?? Self.unknown).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let kind, !kind.options.isEmpty || kind.sizes.count > 1 {
                DockRowButton(symbol: "slider.horizontal.3", label: t("Options", "گزینه‌ها")) { withAnimation { open = open == widget.id ? nil : widget.id } }
            }
            DockRowButton(symbol: "minus.circle", label: t("Remove", "حذف")) { edit { $0.removeAll { $0.id == widget.id } } }
        }
    }
}

/// Up to nine profiles and what brings each of them up.
struct DockProfilesForm: View {
    @Binding var settings: DockSettings
    @Binding var chosen: UUID
    @State private var deleting: DockProfile?
    @State private var displays: [(id: String, name: String)] = []

    static let symbols = ["square.grid.2x2", "house", "briefcase", "hammer", "book", "paintbrush", "music.note", "gamecontroller", "terminal", "moon.stars", "sun.max", "graduationcap", "camera", "airplane", "heart", "star"]

    var body: some View {
        Form {
            Section {
                ForEach(settings.profiles) { p in
                    HStack(spacing: 10) {
                        Button { chosen = p.id } label: {
                            HStack(spacing: 10) {
                                Image(systemName: p.symbol).frame(width: 22).foregroundStyle(.tint)
                                Text(p.displayName).lineLimit(1)
                                Spacer()
                                if p.id == settings.current { Text(t("In use", "در حال استفاده")).font(.caption).foregroundStyle(.secondary) }
                                if p.id == chosen { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }.contentShape(.rect)
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(p.id == chosen ? .isSelected : [])
                        if settings.profiles.count > 1 { DockRowButton(symbol: "trash", label: t("Delete \(p.displayName)", "حذف \(p.displayName)")) { deleting = p } }
                    }
                }
                HStack {
                    Button(t("New Profile", "نمایهٔ تازه")) { add(DockProfile(name: freeName(t("Profile", "نمایه")))) }
                    Button(t("Duplicate", "ساختن یک کپی")) { add(copy(settings.profile(chosen))) }
                    Spacer()
                    if settings.profiles.count >= DockSettings.profileLimit { Text(t("Nine is the most.", "بیشتر از نه نمایه نمی‌شود.")).foregroundStyle(.secondary) }
                }
                .disabled(settings.profiles.count >= DockSettings.profileLimit)
            } header: { Text(t("Profiles", "نمایه‌ها")) } footer: {
                Text(t("Each profile has its own widgets and, if you like, its own apps. The look is the same in all of them.", "هر نمایه ابزارک‌های خودش و اگر بخواهید برنامه‌های خودش را دارد. ظاهر \(Bar.fa) در همه یکسان است."))
            }
            if let i = settings.profiles.firstIndex(where: { $0.id == chosen }) { details($settings.profiles[i]) }
            Section(t("Switching", "جابه‌جایی")) {
                Toggle(t("Button in the \(Bar.en)", "دکمه‌ای در \(Bar.fa)"), isOn: $settings.behavior.showsProfileSwitcher)
                DockShortcutRow(title: t("Shortcut for the next profile", "میان‌بر نمایهٔ بعدی"), combo: $settings.behavior.nextProfileShortcut)
            }
        }
        .formStyle(.grouped)
        .onAppear { displays = DockDisplayNames.all() }
        .confirmationDialog(t("Delete “\(deleting?.displayName ?? "")”?", "\u{200F}«\(deleting?.displayName ?? "")» حذف شود؟"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { p in
            Button(t("Delete", "حذف"), role: .destructive) { settings.deleteProfile(p.id); if chosen == p.id { chosen = settings.current } }
            Button(t("Cancel", "انصراف"), role: .cancel) {}
        } message: { _ in Text(t("Its widgets and its own apps go with it.", "ابزارک‌ها و برنامه‌های خودش هم با آن حذف می‌شوند.")) }
    }

    private func add(_ p: DockProfile) { if settings.addProfile(p) { chosen = p.id } }
    private func copy(_ p: DockProfile) -> DockProfile { p.duplicate(named: freeName(p.displayName)) }
    private func freeName(_ base: String) -> String {
        let taken = Set(settings.profiles.map(\.displayName))
        return (2...99).lazy.map { "\(base) \(number($0))" }.first { !taken.contains($0) } ?? base
    }

    @ViewBuilder private func details(_ p: Binding<DockProfile>) -> some View {
        Section(p.wrappedValue.displayName) {
            TextField(t("Name", "نام"), text: p.name, prompt: Text(t("My \(Bar.en)", "\(Bar.fa) من")))
            LabeledContent(t("Symbol", "نماد")) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 4), count: 8), spacing: 4) {
                    ForEach(Self.symbols, id: \.self) { s in
                        Button { p.wrappedValue.symbol = s } label: {
                            Image(systemName: s).frame(width: 30, height: 26).background(.primary.opacity(p.wrappedValue.symbol == s ? 0.16 : 0), in: .rect(cornerRadius: 7)).contentShape(.rect)
                        }.buttonStyle(.plain).accessibilityLabel(s.replacingOccurrences(of: ".", with: " ")).accessibilityAddTraits(p.wrappedValue.symbol == s ? .isSelected : [])
                    }
                }.fixedSize()
            }
            Toggle(t("Its own apps and folders", "برنامه‌ها و پوشه‌های جداگانه"), isOn: Binding(get: { p.wrappedValue.ownItems != nil }, set: { p.wrappedValue.ownItems = $0 ? settings.items.map(\.fresh) : nil }))
            if p.wrappedValue.id != settings.current {
                Button(t("Use This Profile Now", "استفاده از این نمایه")) { let id = p.wrappedValue.id; settings.current = id; if DockController.shared.settings.enabled { DockController.shared.pick(id) } }
            }
        }
        Section {
            DockShortcutRow(title: t("Shortcut", "میان‌بر"), combo: p.shortcut)
            ForEach(displays, id: \.id) { d in Toggle(t("On \(d.name)", "روی \(d.name)"), isOn: p.displays.has(d.id)) }
            ForEach(p.wrappedValue.frontApps, id: \.self) { id in
                HStack {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                        Image(nsImage: DockIcons.icon(url.plainPath)).resizable().frame(width: 20, height: 20).accessibilityHidden(true)
                        Text(FileManager.default.displayName(atPath: url.plainPath).replacingOccurrences(of: ".app", with: ""))
                    } else { Text(verbatim: id).foregroundStyle(.secondary) }
                    Spacer()
                    DockRowButton(symbol: "minus.circle", label: t("Remove", "حذف")) { p.wrappedValue.frontApps.removeAll { $0 == id } }
                }
            }
            Menu(t("Add an App…", "افزودن برنامه…")) {
                let open = DockAppList.shared.running.filter { app in app.bundleID.map { !p.wrappedValue.frontApps.contains($0) } ?? false }
                ForEach(open) { app in Button(app.name) { if let id = app.bundleID { p.wrappedValue.frontApps.append(id) } } }
                if !open.isEmpty { Divider() }
                Button(t("Another App…", "برنامه‌ای دیگر…")) {
                    let panel = DockController.itemPanel(apps: true)
                    guard panel.runModal() == .OK else { return }
                    for id in panel.urls.compactMap({ Bundle(url: $0)?.bundleIdentifier }) where !p.wrappedValue.frontApps.contains(id) { p.wrappedValue.frontApps.append(id) }
                }
            }.fixedSize()
        } header: { Text(t("Comes Up By Itself", "نمایش خودکار")) } footer: {
            Text(t("With its shortcut, on a display, or while one of these apps is in front. The app wins over the display.", "با میان‌برش، روی یک نمایشگر، یا وقتی یکی از این برنامه‌ها جلوست. برنامه بر نمایشگر مقدم است."))
        }
    }
}
