import AppKit
import AVFoundation
import MakistaKit
import SwiftUI
import UniformTypeIdentifiers

struct IslandPage: View {
    @Binding var settings: IslandSettings
    @State private var tab: Tab
    enum Tab: CaseIterable { case pill, apps, signs, options }

    init(settings: Binding<IslandSettings>, tab: Tab = .pill) { _settings = settings; _tab = State(initialValue: tab) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Toggle(t("On", "روشن"), isOn: $settings.enabled).toggleStyle(.switch)
                Spacer()
                Picker("", selection: $tab) {
                    Text(t("Pill", "شکل و رفتار")).tag(Tab.pill)
                    Text(t("Apps", "برنامه‌ها")).tag(Tab.apps)
                    Text(t("Signs", "نشانه‌ها")).tag(Tab.signs)
                    Text(t("Options", "گزینه‌ها")).tag(Tab.options)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            IslandPreview(settings: settings)
            switch tab {
            case .pill: IslandPillForm(settings: $settings)
            case .apps: IslandAppsForm(settings: $settings)
            case .signs: IslandSignsForm(settings: $settings)
            case .options: IslandOptionsForm(settings: $settings)
            }
        }
        // The app does this as well; here it makes the preview follow at once.
        .onChange(of: settings, initial: true) { _, new in IslandController.shared.settings = new }
    }
}

// MARK: Preview

/// Shows one example in the preview. Pressing Show on a sign sets it.
@MainActor @Observable final class IslandExample {
    static let shared = IslandExample()
    private(set) var notice: IslandNotice?
    @ObservationIgnored private var ending: Task<Void, Never>?

    func show(_ sign: IslandSign, _ settings: IslandSettings) {
        #if !APPSTORE
        let level = sign == .volume ? SystemVolume.level : sign == .brightness ? DisplayBrightness.level : nil
        #else
        let level = sign == .volume ? SystemVolume.level : nil
        #endif
        var notice = IslandNotice(source: .sign(sign), symbol: sign.symbol, short: level == nil ? t("On", "روشن") : "", level: level, sentence: level.map { "\(sign.title) \(percent($0))" } ?? sign.title, seconds: settings.sign(sign).seconds)
        notice.tint = switch sign { case .microphone: .orange; case .camera, .capsLock, .connection: .green; case .recorder: .red; case .focus: .purple; default: .plain }
        self.notice = notice
        ending?.cancel()
        ending = Task { try? await Task.sleep(for: .seconds(max(1, notice.seconds))); if !Task.isCancelled { self.notice = nil } }
    }
}

struct IslandPreview: View {
    let settings: IslandSettings
    @State private var place = { let place = IslandPlace(display: 0); place.isPreview = true; return place }()
    @State private var isOpen: Bool
    private var model: IslandModel { IslandController.shared.model }

    init(settings: IslandSettings, isOpen: Bool = false) { self.settings = settings; _isOpen = State(initialValue: isOpen) }

    var body: some View {
        let scale = isOpen ? 0.62 : 1.0
        VStack(spacing: 6) {
            GeometryReader { g in
                ZStack(alignment: .top) {
                    LinearGradient(colors: [.indigo.opacity(0.55), .teal.opacity(0.45)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Rectangle().fill(.black.opacity(0.18)).frame(height: 26 * scale)
                    IslandRoot(place: place).allowsHitTesting(false)
                        .frame(width: g.size.width / scale, height: g.size.height / scale, alignment: .top)
                        .scaleEffect(scale, anchor: .top)
                        .frame(width: g.size.width, height: g.size.height, alignment: .top)
                }
                .onChange(of: g.size.width, initial: true) { update(g.size.width) }
                .onChange(of: settings) { update(g.size.width) }
                .onChange(of: IslandExample.shared.notice) { if IslandExample.shared.notice != nil { isOpen = false }; update(g.size.width) }
                .onChange(of: isOpen) { update(g.size.width) }
            }
            .frame(height: isOpen ? min(280, (settings.height + 90) * scale) : 76)
            .clipShape(.rect(cornerRadius: 12, style: .continuous))
            HStack {
                Text(t("Preview", "پیش‌نمایش")).foregroundStyle(.secondary)
                Spacer()
                Button(isOpen ? t("Show Closed", "نمایش بسته") : t("Show Open", "نمایش باز")) { isOpen.toggle() }
            }.font(.callout)
        }
        .padding(.horizontal, 20)
        .animation(.easeInOut(duration: 0.2), value: isOpen)
    }

    private func update(_ width: CGFloat) {
        var face = model.face(settings)
        if let notice = IslandExample.shared.notice { face.notice = notice; face.line = settings.signStyle == .sentence ? notice.sentence : nil }
        let metrics = IslandMetrics(preview: max(width / (isOpen ? 0.62 : 1), 300), settings: settings)
        place.metrics = metrics
        place.face = face
        place.size = IslandSize.of(face, notch: nil, settings: settings, height: metrics.pillHeight)
        place.isOpen = isOpen
    }
}

// MARK: Pill

private struct IslandSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step = 1.0
    /// Left on the slider is left on the screen, in every language.
    var isPlace = false
    var text: (Double) -> String = { number(Int($0.rounded())) }
    var body: some View {
        LabeledContent(title) {
            HStack {
                Slider(value: Binding(get: { value }, set: { value = ($0 / step).rounded() * step }), in: range).labelsHidden().accessibilityLabel(title).accessibilityValue(text(value))
                    .environment(\.layoutDirection, isPlace ? .leftToRight : Store.shared.settings.language.direction)
                Text(text(value)).monospacedDigit().foregroundStyle(.secondary).frame(width: 84, alignment: .trailing)
            }
        }
    }
}
@MainActor private func islandSeconds(_ value: Double) -> String {
    let figure = value.formatted(.number.precision(.fractionLength(0...2)).locale(Store.shared.settings.language.locale))
    return t("\(figure) s", "\(figure) ثانیه")
}

struct IslandPillForm: View {
    @Binding var settings: IslandSettings
    private var hasNotch: Bool { NSScreen.screens.contains { $0.safeAreaInsets.top > 0 } }

    var body: some View {
        Form {
            Section(t("Opening and closing", "باز و بسته شدن")) {
                Picker(t("Opens when", "باز می‌شود با"), selection: $settings.opening) {
                    Text(t("The pointer rests on it", "ماندن نشانگر روی آن")).tag(IslandOpening.hover)
                    Text(t("You click it", "کلیک")).tag(IslandOpening.click)
                    Text(t("Either one", "هر کدام")).tag(IslandOpening.both)
                }
                if settings.opening.byHover { IslandSlider(title: t("Wait before opening", "مکث پیش از باز شدن"), value: $settings.hoverDelay, range: 0...1.5, step: 0.05, text: islandSeconds) }
                IslandSlider(title: t("Wait before closing", "مکث پیش از بسته شدن"), value: $settings.closeDelay, range: 0.1...3, step: 0.1, text: islandSeconds)
                Toggle(t("Stay open while I’m typing in it", "تا وقتی در آن می‌نویسم باز بماند"), isOn: $settings.staysWhileTyping)
                Picker(t("Movement", "حرکت"), selection: $settings.motion) {
                    Text(t("Springy", "فنری")).tag(IslandMotion.springy)
                    Text(t("Calm", "آرام")).tag(IslandMotion.calm)
                    Text(t("None", "بدون حرکت")).tag(IslandMotion.none)
                }
                Picker(t("Felt in the trackpad", "لرزش ترک‌پد"), selection: $settings.haptics) {
                    Text(t("Off", "خاموش")).tag(Haptics.off)
                    Text(t("Light", "ملایم")).tag(Haptics.light)
                    Text(t("Strong", "قوی")).tag(Haptics.strong)
                }
            }
            Section {
                Picker(t("Material", "جنس"), selection: $settings.look) {
                    Text(t("Black", "سیاه")).tag(IslandLook.black)
                    Text(t("Glass", "شیشه‌ای")).tag(IslandLook.glass)
                }
                Picker(t("When nothing is going on", "وقتی خبری نیست"), selection: $settings.idle) {
                    Text(t("Show the pill", "نمایش کپسول")).tag(IslandIdle.pill)
                    Text(t("Hide it until I point there", "پنهان بماند تا نشانگر را آن‌جا ببرم")).tag(IslandIdle.hidden)
                }
                IslandSlider(title: t("Width", "پهنا"), value: $settings.pillWidth, range: 60...320, step: 5)
                Toggle(t("As tall as the menu bar", "هم‌قد نوار منو"), isOn: Binding(get: { settings.pillHeight == 0 }, set: { settings.pillHeight = $0 ? 0 : 28 }))
                if settings.pillHeight > 0 { IslandSlider(title: t("Height", "بلندی"), value: $settings.pillHeight, range: 18...44) }
                IslandSlider(title: t("Move left or right", "جابه‌جایی به چپ یا راست"), value: $settings.offset, range: -500...500, step: 5, isPlace: true)
                IslandSlider(title: t("Space above", "فاصله از بالا"), value: $settings.gap, range: 0...16)
            } header: { Text(t("Closed", "بسته")) } footer: {
                if hasNotch { Text(t("On a display with a notch the Island is black and wraps around it, so its width, height and place follow the notch.", "روی نمایشگری که ناچ دارد، جزیره سیاه است و دور آن می‌نشیند؛ پس پهنا، بلندی و جایش از ناچ پیروی می‌کند.")) }
            }
            Section(t("Open", "باز")) {
                IslandSlider(title: t("Width", "پهنا"), value: $settings.width, range: 460...900, step: 10)
                IslandSlider(title: t("Height", "بلندی"), value: $settings.height, range: 200...520, step: 10)
                IslandSlider(title: t("Corners", "گردی گوشه‌ها"), value: $settings.corner, range: 8...40)
            }
            Section(t("Displays", "نمایشگرها")) {
                Picker(t("Show on", "نمایش روی"), selection: $settings.displays) {
                    Text(t("Every display", "همهٔ نمایشگرها")).tag(IslandDisplays.all)
                    Text(t("The main display", "نمایشگر اصلی")).tag(IslandDisplays.main)
                    Text(t("The display with a notch", "نمایشگر ناچ‌دار")).tag(IslandDisplays.notch)
                    Text(t("The ones I choose", "آن‌هایی که انتخاب می‌کنم")).tag(IslandDisplays.chosen)
                }
                if settings.displays == .chosen {
                    ForEach(NSScreen.screens, id: \.islandUUID) { screen in
                        if let id = screen.islandUUID {
                            Toggle(isOn: Binding(get: { settings.chosenDisplays.contains(id) }, set: { on in settings.chosenDisplays.removeAll { $0 == id }; if on { settings.chosenDisplays.append(id) } })) { Text(verbatim: screen.localizedName) }
                        }
                    }
                }
                Toggle(t("Also beside full-screen apps", "کنار برنامه‌های تمام‌صفحه هم باشد"), isOn: $settings.besideFullScreen)
            }
            Section {
                Button(t("Return the Pill to Its First Settings", "برگرداندن شکل و رفتار به حالت اول")) {
                    let new = IslandSettings()
                    settings.opening = new.opening; settings.hoverDelay = new.hoverDelay; settings.closeDelay = new.closeDelay; settings.look = new.look; settings.idle = new.idle
                    settings.pillWidth = new.pillWidth; settings.pillHeight = new.pillHeight; settings.offset = new.offset; settings.gap = new.gap; settings.motion = new.motion
                    settings.width = new.width; settings.height = new.height; settings.corner = new.corner; settings.haptics = new.haptics; settings.staysWhileTyping = new.staysWhileTyping
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: Apps

struct IslandAppsForm: View {
    @Binding var settings: IslandSettings
    @State private var sets: [IslandSet] = []

    var body: some View {
        Form {
            Section {
                ForEach(IslandSet.allCases) { set in
                    Toggle(isOn: Binding(get: { sets.contains(set) }, set: { on in sets.removeAll { $0 == set }; if on { sets.append(set) } })) {
                        Label { VStack(alignment: .leading) { Text(set.title); Text(set.about).font(.callout).foregroundStyle(.secondary) } } icon: { Image(systemName: set.symbol) }
                    }
                    .toggleStyle(.checkbox)
                }
                HStack {
                    if let lead = sets.first { Text(t("Opens on \(lead.apps[0].title)", "با \(lead.apps[0].title) باز می‌شود")).foregroundStyle(.secondary) }
                    Spacer()
                    Button(t("Use These", "استفاده از این‌ها")) { IslandSet.apply(sets, to: &settings); sets = [] }.disabled(sets.isEmpty)
                }
            } header: { Text(t("Ready-made sets", "مجموعه‌های آماده")) } footer: {
                Text(t("Choose one or more. Apps and signs in them are turned on, the others off. The first one you choose decides what the Island opens on.",
                       "یکی یا چند تا انتخاب کنید. برنامه‌ها و نشانه‌های آن‌ها روشن و بقیه خاموش می‌شوند. اولین انتخاب تعیین می‌کند جزیره با چه چیزی باز شود."))
            }
            Section {
                ForEach(Array(settings.order.enumerated()), id: \.element) { i, app in
                    HStack(spacing: 10) {
                        Toggle(isOn: Binding(get: { !settings.hidden.contains(app) }, set: { on in settings.hidden.removeAll { $0 == app }; if !on { settings.hidden.append(app) } })) {
                            Label(app.title, systemImage: app.symbol)
                        }
                        .toggleStyle(.checkbox)
                        .disabled(settings.apps == [app])
                        Spacer()
                        IslandShortcut(name: app.rawValue, combo: Binding(get: { settings.shortcuts[app.rawValue] }, set: { settings.shortcuts[app.rawValue] = $0 }))
                        IslandMover(index: i, count: settings.order.count) { settings.order.swapAt(i, $0) }
                    }
                }
            } header: { Text(t("Apps, in the order of the tabs", "برنامه‌ها، به ترتیب زبانه‌ها")) } footer: {
                Text(t("A shortcut opens the Island on that app from anywhere.", "میان‌بُر، جزیره را از هر جایی روی همان برنامه باز می‌کند."))
            }
            Section(t("Opening", "باز شدن")) {
                Picker(t("Opens on", "باز شدن با"), selection: Binding(get: { settings.firstApp }, set: { settings.first = $0 })) { ForEach(settings.apps) { Text($0.title).tag($0) } }
                Picker(t("The next time", "دفعهٔ بعد"), selection: $settings.returnsToFirst) {
                    Text(t("Go back to that app", "برگشتن به همان برنامه")).tag(true)
                    Text(t("Stay on the one I used last", "ماندن روی آخرین برنامه")).tag(false)
                }
                Toggle(t("Open on what is live, such as a running timer", "اگر چیزی در جریان است، مثل تایمر، با همان باز شود"), isOn: $settings.opensWhatIsLive)
                Toggle(t("Open the Shelf when files are dragged onto the pill", "با کشیدن فایل روی کپسول، قفسه باز شود"), isOn: $settings.opensForFiles)
            }
            Section(t("Shortcuts", "میان‌بُرها")) {
                LabeledContent(t("Open or close the Island", "باز یا بسته کردن جزیره")) { IslandShortcut(name: "open", combo: $settings.openShortcut) }
                LabeledContent(t("Keep it open", "باز نگه داشتن")) { IslandShortcut(name: "pin", combo: $settings.pinShortcut) }
                Toggle(t("After a shortcut, type into the Island right away", "بعد از میان‌بُر، بلافاصله بشود در جزیره نوشت"), isOn: $settings.shortcutsTakeCursor)
            }
        }
        .formStyle(.grouped)
    }
}

private struct IslandShortcut: View {
    let name: String
    @Binding var combo: KeyCombo?
    var body: some View {
        HStack(spacing: 4) {
            if let combo, IslandHotKeys.carbon(combo) == nil || IslandController.shared.refusedShortcuts.contains(name) {
                let isPlain = IslandHotKeys.carbon(combo) == nil
                let text = isPlain ? t("Add ⌘, ⌥ or ⌃ to it.", "‏⌘، ⌥ یا ⌃ را هم با آن بزنید.") : t("Another app has this shortcut.", "برنامهٔ دیگری این میان‌بُر را دارد.")
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help(text).accessibilityLabel(text)
            }
            KeyRecorder(combo: $combo)
            Button { combo = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain).opacity(combo == nil ? 0 : 1).disabled(combo == nil)
                .accessibilityLabel(t("Remove the shortcut", "حذف میان‌بُر")).accessibilityHidden(combo == nil)
        }
    }
}

private struct IslandMover: View {
    let index: Int
    let count: Int
    let move: (Int) -> Void
    var body: some View {
        HStack(spacing: 2) {
            Button { move(index - 1) } label: { Image(systemName: "chevron.up") }.disabled(index == 0).accessibilityLabel(t("Move up", "بالا بردن"))
            Button { move(index + 1) } label: { Image(systemName: "chevron.down") }.disabled(index == count - 1).accessibilityLabel(t("Move down", "پایین بردن"))
        }
        .buttonStyle(.borderless)
    }
}

// MARK: Signs

struct IslandSignsForm: View {
    @Binding var settings: IslandSettings
    @State private var choosingRecorder = false

    var body: some View {
        Form {
            Section {
                Toggle(t("Makista tells you the news", "مکیستا خبرها را بگوید"), isOn: $settings.showsMakista)
                if settings.showsMakista {
                    LabeledContent(t("See how it looks", "ببینید چه شکلی است")) {
                        Button(t("Show on the Island", "نمایش روی جزیره")) {
                            IslandController.shared.model.show(IslandNotice(source: .live(.timer), symbol: "bell.fill", tint: .orange, sentence: t("This is how I bring you news.", "خبرها را این‌طور برایت می‌آورم."), seconds: 6,
                                                                            speech: IslandSpeech(words: t("Hello from up here! This is how I bring you news.", "سلام از این بالا! خبرها را این‌طور برایت می‌آورم."))))
                        }
                        .disabled(!settings.enabled)
                    }
                }
            } header: { Text(t("Makista", "مکیستا")) } footer: {
                Text(t("It comes down when a timer ends, a download finishes, an event is near, a device connects, the power or the connection changes. Other signs stay as they are.",
                       "وقتی تایمری تمام شود، دانلودی برسد، رویدادی نزدیک باشد، دستگاهی وصل شود یا برق و اینترنت تغییر کند، پایین می‌آید. نشانه‌های دیگر مثل قبل می‌مانند."))
            }
            Section(t("Signs", "نشانه‌ها")) {
                ForEach($settings.signs) { $sign in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Toggle(isOn: $sign.isOn) { Label(sign.kind.title, systemImage: sign.kind.symbol) }.toggleStyle(.checkbox)
                            Spacer()
                            IslandDuration(seconds: $sign.seconds).disabled(!sign.isOn)
                            Button(t("Show", "نمایش")) { IslandExample.shared.show(sign.kind, settings) }.help(t("Shows an example in the preview", "نمونه‌ای در پیش‌نمایش نشان می‌دهد"))
                        }
                        Text(sign.kind.about).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Section {
                Text(t("macOS tells Makista about a Focus only through a filter. In System Settings, open Focus, choose one, and under Focus Filters add Makista. Do this for each Focus you want to see.",
                       "\u{200F}macOS فقط از راه فیلتر به مکیستا خبر می‌دهد که حالت تمرکز روشن است. در تنظیمات سیستم، Focus را باز کنید، یکی را انتخاب کنید و در بخش Focus Filters مکیستا را اضافه کنید. این کار را برای هر حالتی که می‌خواهید ببینید انجام دهید."))
                    .fixedSize(horizontal: false, vertical: true)
                Button(t("Open Focus Settings", "باز کردن تنظیمات Focus")) { if let url = URL(string: "x-apple.systempreferences:com.apple.Focus-Settings.extension") { NSWorkspace.shared.open(url) } }
            } header: { Text(t("Setting up Focus", "راه‌اندازی تمرکز")) }
            Section(t("How signs look", "ظاهر نشانه‌ها")) {
                Picker(t("Show them", "نمایش به شکل"), selection: $settings.signStyle) {
                    Text(t("Beside the pill, short", "کوتاه، کنار کپسول")).tag(IslandSignStyle.beside)
                    Text(t("With a whole sentence below", "با یک جملهٔ کامل در زیر")).tag(IslandSignStyle.sentence)
                }
                Toggle(t("Keep a dot while the microphone, camera or a recorder is in use", "تا وقتی میکروفون، دوربین یا برنامهٔ ضبط در کار است یک نقطه بماند"), isOn: $settings.keepsDots)
            }
            Section(t("Screen recorders to look for", "برنامه‌های ضبط صفحه")) {
                ForEach(settings.recorders, id: \.self) { id in
                    HStack {
                        Text(verbatim: IslandSignsForm.name(id))
                        if NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) == nil { Text(t("Not on this Mac", "روی این مک نیست")).foregroundStyle(.secondary) }
                        Spacer()
                        Button { settings.recorders.removeAll { $0 == id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless).accessibilityLabel(t("Remove", "حذف"))
                    }
                }
                Button(t("Add an App…", "افزودن برنامه…")) { choosingRecorder = true }
                    .fileImporter(isPresented: $choosingRecorder, allowedContentTypes: [.application]) { result in
                        if let url = try? result.get(), let id = Bundle(url: url)?.bundleIdentifier, !settings.recorders.contains(id) { settings.recorders.append(id) }
                    }
            }
            Section {
                ForEach(Array(settings.lives.enumerated()), id: \.element.id) { i, live in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Toggle(isOn: Binding(get: { live.isOn }, set: { on in if settings.lives.indices.contains(i) { settings.lives[i].isOn = on } })) { Label(live.kind.title, systemImage: live.kind.symbol) }.toggleStyle(.checkbox)
                            Spacer()
                            if live.kind != .media, live.kind != .event {
                                IslandDuration(seconds: Binding(get: { live.seconds }, set: { value in if settings.lives.indices.contains(i) { settings.lives[i].seconds = value } })).disabled(!live.isOn)
                            }
                            IslandMover(index: i, count: settings.lives.count) { settings.lives.swapAt(i, $0) }
                        }
                        Text(live.kind.about).font(.callout).foregroundStyle(.secondary)
                    }
                }
            } header: { Text(t("Live activities, most important first", "فعالیت‌های زنده، مهم‌ترین در بالا")) } footer: {
                Text(t("When several go on at once, the highest one in this list shows beside the pill. The time is how long a message stays.", "اگر چند چیز هم‌زمان در جریان باشد، بالاترینِ این فهرست کنار کپسول می‌آید. زمان، مدت ماندن پیام است."))
            }
            Section(t("More about live activities", "جزئیات فعالیت‌های زنده")) {
                Toggle(t("Show a small symbol for the second one", "نماد کوچکی برای دومی هم نشان بده"), isOn: $settings.showsSecondLive)
                Toggle(t("Show the song’s title beside the pill", "نام آهنگ کنار کپسول بیاید"), isOn: $settings.showsMediaTitle)
                #if !APPSTORE
                Toggle(t("Show the line being sung under the pill", "خط در حال خواندن زیر کپسول بیاید"), isOn: $settings.showsLyricLine)
                if settings.showsLyricLine, !DataStore.shared.settings.lyrics.isOn { Text(t("Lyrics have to be turned on in the Lyrics app first.", "اول باید متن ترانه را در برنامهٔ خودش روشن کنید.")).font(.callout).foregroundStyle(.orange) }
                #endif
                Toggle(t("Show charging the whole time, not only at first", "شارژ شدن را تمام مدت نشان بده، نه فقط اولش"), isOn: $settings.showsWholeCharge)
                IslandSlider(title: t("Battery is low at", "باتری کم است از"), value: $settings.lowBattery, range: 5...50, step: 5, text: { percent($0 / 100) })
                Stepper(value: $settings.eventMinutes, in: 1...60) { LabeledContent(t("Show an event before it starts", "نمایش رویداد پیش از شروع"), value: IslandDates.minutes(settings.eventMinutes)) }
            }
        }
        .formStyle(.grouped)
    }

    #if APPSTORE
    private static let known = ["com.apple.screencaptureui": "Screenshot"]
    #else
    private static let known = ["com.apple.screencaptureui": "Screenshot", "com.obsproject.obs-studio": "OBS Studio", "com.loom.desktop": "Loom", "com.wulkano.kap": "Kap"]
    #endif
    static func name(_ id: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { FileManager.default.displayName(atPath: $0.path(percentEncoded: false)).replacingOccurrences(of: ".app", with: "") } ?? known[id] ?? id
    }
}

private struct IslandDuration: View {
    @Binding var seconds: Double
    var body: some View {
        Picker(t("How long", "مدت"), selection: $seconds) { ForEach(choices, id: \.self) { Text(islandSeconds($0)).tag($0) } }.labelsHidden().fixedSize().accessibilityLabel(t("How long it stays", "مدت ماندن"))
    }
    private var choices: [Double] { let usual = [1, 1.5, 2, 3, 4, 6, 10.0]; return usual.contains(seconds) ? usual : (usual + [seconds]).sorted() }
}

// MARK: Options

struct IslandOptionsForm: View {
    @Binding var settings: IslandSettings
    @Bindable private var data = DataStore.shared
    @State private var preset = ""
    @State private var isChoosing = false
    #if !APPSTORE
    @State private var choice = Choice.shell
    private enum Choice { case shell, folder, results }
    #endif

    var body: some View {
        Form {
            Section(IslandApp.home.title) {
                ForEach(IslandHomePart.allCases) { part in member(title(part), part, $settings.homeParts) }
                Picker(t("Calendar", "تقویم"), selection: $settings.calendar) {
                    Text(t("Automatic", "خودکار")).tag(IslandCalendar.automatic)
                    #if !APPSTORE
                    Text(t("Persian", "هجری شمسی")).tag(IslandCalendar.persian)
                    #endif
                    Text(t("Gregorian", "میلادی")).tag(IslandCalendar.gregorian)
                }
            }
            Section(IslandApp.upNext.title) {
                Stepper(value: $data.settings.calendars.lookAheadDays, in: 1...30) { LabeledContent(t("Days ahead", "روزهای پیش رو"), value: number(data.settings.calendars.lookAheadDays)) }
                Toggle(t("Show all-day events", "نمایش رویدادهای تمام‌روز"), isOn: $data.settings.calendars.showsAllDay)
            }
            Section(IslandApp.timer.title) {
                LabeledContent(t("Ready lengths", "مدت‌های آماده")) {
                    HStack(spacing: 4) {
                        ForEach(settings.timerPresets, id: \.self) { minutes in
                            Button { settings.timerPresets.removeAll { $0 == minutes } } label: { Text(number(minutes)).monospacedDigit() }.help(t("Click to remove", "برای حذف کلیک کنید")).accessibilityLabel(t("Remove \(IslandDates.minutes(minutes))", "حذف \(IslandDates.minutes(minutes))"))
                        }
                    }
                }
                LabeledContent(t("Add a length in minutes", "افزودن مدت به دقیقه")) {
                    HStack { TextField("", text: $preset).labelsHidden().textFieldStyle(.roundedBorder).frame(width: 60).onSubmit(addPreset); Button(t("Add", "افزودن"), action: addPreset).disabled(newPreset == nil) }
                }
            }
            Section(IslandApp.shelf.title) {
                Picker(t("Save new files", "ذخیرهٔ فایل‌های تازه"), selection: $settings.results) {
                    Text(t("In Makista’s own folder", "در پوشهٔ خود مکیستا")).tag(IslandResults.makista)
                    #if !APPSTORE
                    Text(t("Next to the original", "کنار فایل اصلی")).tag(IslandResults.beside)
                    #endif
                    Text(t("In a folder I choose", "در پوشه‌ای که انتخاب می‌کنم")).tag(IslandResults.folder)
                }
                #if !APPSTORE
                if settings.results == .beside { Text(t("macOS may ask once for each folder, such as Desktop or Documents.", "شاید macOS برای هر پوشه، مثل Desktop یا Documents، یک بار اجازه بخواهد.")).font(.callout).foregroundStyle(.secondary) }
                #endif
                if settings.results == .folder { LabeledContent(settings.resultsFolder?.name ?? t("No folder chosen", "پوشه‌ای انتخاب نشده")) { Button(t("Choose…", "انتخاب…")) { chooseResults() } } }
                IslandSlider(title: t("Quality of JPEG and HEIC", "کیفیت JPEG و HEIC"), value: $settings.imageQuality, range: 0.1...1, step: 0.05, text: { percent($0) })
            }
            #if !APPSTORE
            Section(IslandApp.terminal.title) {
                IslandSlider(title: t("Text size", "اندازهٔ متن"), value: $settings.terminalFont, range: 9...20)
                LabeledContent(t("Shell", "شِل")) {
                    HStack {
                        Text(verbatim: settings.terminalShell.isEmpty ? IslandTerminalSession.loginShell : settings.terminalShell).foregroundStyle(.secondary).environment(\.layoutDirection, .leftToRight)
                        if !settings.terminalShell.isEmpty { Button(t("Use My Own", "شِل خودم")) { settings.terminalShell = "" } }
                        Button(t("Choose…", "انتخاب…")) { choice = .shell; isChoosing = true }
                    }
                }
                LabeledContent(t("Starts in", "شروع از پوشهٔ")) {
                    HStack {
                        Text(verbatim: settings.terminalFolder.isEmpty ? "~" : (settings.terminalFolder as NSString).abbreviatingWithTildeInPath).foregroundStyle(.secondary).environment(\.layoutDirection, .leftToRight)
                        if !settings.terminalFolder.isEmpty { Button(t("Home", "پوشهٔ خانه")) { settings.terminalFolder = "" } }
                        Button(t("Choose…", "انتخاب…")) { choice = .folder; isChoosing = true }
                    }
                }
                Picker(t("Lines to remember", "تعداد خط‌های به‌یادمانده"), selection: $settings.terminalLines) { ForEach([500, 1000, 3000, 10_000], id: \.self) { Text(number($0)).tag($0) } }
                Toggle(t("Use Option as the Meta key", "کلید Option به‌جای Meta"), isOn: $settings.terminalOptionIsMeta)
            }
            #endif
            Section(IslandApp.color.title) {
                Toggle(t("Copy a color as soon as it is picked", "رنگ را همین که برداشته شد کپی کن"), isOn: $settings.copiesPickedColor)
                Picker(t("Copied as", "کپی به شکل"), selection: $settings.colorFormat) { ForEach(IslandColorFormat.allCases, id: \.self) { Text(verbatim: $0.title).tag($0) } }
            }
            Section(IslandApp.mirror.title) {
                Toggle(t("Flip the picture like a real mirror", "تصویر مثل آینهٔ واقعی برگردان باشد"), isOn: $settings.mirrorFlips)
                Picker(t("Camera", "دوربین"), selection: $settings.mirrorCamera) {
                    Text(t("The Mac’s usual one", "دوربین معمول مک")).tag("")
                    ForEach(IslandCamera.devices, id: \.uniqueID) { Text(verbatim: $0.localizedName).tag($0.uniqueID) }
                }
            }
            Section(IslandApp.stats.title) { ForEach(IslandStat.allCases) { part in member(title(part), part, $settings.stats) } }
        }
        .formStyle(.grouped)
        #if APPSTORE
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.folder]) { result in
            if let url = try? result.get() { settings.resultsFolder = PickedFolder(url) }
        }
        #else
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: choice == .shell ? [.unixExecutable, .item] : [.folder]) { result in
            guard let url = try? result.get() else { return }
            switch choice {
            case .shell: settings.terminalShell = url.path(percentEncoded: false)
            case .folder: settings.terminalFolder = url.path(percentEncoded: false)
            case .results: settings.resultsFolder = PickedFolder(url)
            }
        }
        #endif
    }

    private func chooseResults() {
        #if !APPSTORE
        choice = .results
        #endif
        isChoosing = true
    }

    private var newPreset: Int? { IslandTimers.minutes(preset).map { Int($0) }.flatMap { $0 > 0 && !settings.timerPresets.contains($0) ? $0 : nil } }
    private func addPreset() { if let newPreset { settings.timerPresets = (settings.timerPresets + [newPreset]).sorted(); preset = "" } }

    private func member<T: Equatable>(_ title: String, _ item: T, _ list: Binding<[T]>) -> some View {
        Toggle(title, isOn: Binding(get: { list.wrappedValue.contains(item) }, set: { on in list.wrappedValue.removeAll { $0 == item }; if on { list.wrappedValue.append(item) } }))
    }
    private func title(_ part: IslandHomePart) -> String {
        switch part {
        case .media: t("Now playing", "در حال پخش")
        case .week: t("This week", "این هفته")
        case .event: t("Next event", "رویداد بعدی")
        case .battery: t("Battery", "باتری")
        }
    }
    private func title(_ part: IslandStat) -> String {
        switch part {
        case .processor: t("Processor", "پردازنده")
        case .memory: t("Memory", "حافظه")
        case .graphics: t("Graphics", "گرافیک")
        case .network: t("Network", "شبکه")
        case .disk: t("Disk", "دیسک")
        #if !APPSTORE
        case .heat: t("Temperature", "دما")
        #endif
        }
    }
}
