import ServiceManagement
import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    #if APPSTORE
    case dock, island, sources, general, about
    #else
    case trackpad, dock, island, windows, menuBar, sources, general, about
    #endif
    var id: Self { self }
    /// The page the window opens on.
    #if APPSTORE
    static let first = Page.dock
    #else
    static let first = Page.trackpad
    #endif
    @MainActor var title: String {
        switch self {
        #if !APPSTORE
        case .trackpad: t("Trackpad", "ترک‌پد")
        #endif
        case .dock: t("\(Bar.en)", "\(Bar.fa)")
        case .island: t("Island", "جزیره")
        #if !APPSTORE
        case .windows: t("Windows", "پنجره‌ها")
        case .menuBar: t("Menu Bar", "نوار منو")
        #endif
        case .sources: t("Sources", "منابع")
        case .general: t("General", "عمومی")
        case .about: t("About", "درباره")
        }
    }
    var symbol: String {
        switch self {
        #if !APPSTORE
        case .trackpad: "hand.draw"
        #endif
        case .dock: "dock.rectangle"
        case .island: "capsule.tophalf.filled"
        #if !APPSTORE
        case .windows: "macwindow.on.rectangle"
        case .menuBar: "menubar.rectangle"
        #endif
        case .sources: "antenna.radiowaves.left.and.right"
        case .general: "gearshape"
        case .about: "info.circle"
        }
    }
}

/// The page the settings window shows, so other parts can open it at their own.
@MainActor @Observable final class Navigation {
    static let shared = Navigation()
    var page: Page? = Page.first
}

struct RootView: View {
    @Bindable private var navigation = Navigation.shared
    @Bindable private var store = Store.shared

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: $navigation.page) { page in
                Label(page.title, systemImage: page.symbol).tag(page)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { if store.settings.guide.isOn { GuideCorner() } }
            // As with the pages: the window decides the height, not the longest thing Makista might say in no width at all.
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .navigationSplitViewColumnWidth(min: 190, ideal: 215, max: 260)
        } detail: {
            Group {
                switch navigation.page ?? Page.first {
                #if !APPSTORE
                case .trackpad: TrackpadPage(settings: $store.settings.trackpad)
                #endif
                case .dock: DockPage(settings: $store.settings.dock)
                case .island: IslandPage(settings: $store.settings.island)
                #if !APPSTORE
                case .windows: WindowsPage(settings: $store.settings.windows)
                case .menuBar: MenuBarPage(settings: $store.settings.menuBar)
                #endif
                case .sources: SourcesPage()
                case .general: GeneralPage()
                case .about: AboutPage()
                }
            }
            // The window decides the size. Asked for its least height at no width at all, a page with wrapping text names one past the screen.
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
            .navigationTitle((navigation.page ?? Page.first).title)
        }
        .environment(\.layoutDirection, store.settings.language.direction)
        .environment(\.locale, store.settings.language.locale)
    }
}

struct GeneralPage: View {
    @Bindable private var store = Store.shared
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var needsApproval = false

    var body: some View {
        Form {
            Section {
                #if !APPSTORE
                Picker(t("Language", "زبان"), selection: $store.settings.language) {
                    Text(t("Same as the Mac", "مثل مک")).tag(AppLanguage.system)
                    Text(verbatim: "فارسی").tag(AppLanguage.persian)
                    Text(verbatim: "English").tag(AppLanguage.english)
                }
                #endif
                Picker(t("Appearance", "ظاهر"), selection: $store.settings.appearance) {
                    Text(t("Same as the Mac", "مثل مک")).tag(AppAppearance.system)
                    Text(t("Light", "روشن")).tag(AppAppearance.light)
                    Text(t("Dark", "تیره")).tag(AppAppearance.dark)
                }
            }
            Section {
                Toggle(t("Open at login", "اجرا هنگام ورود به مک"), isOn: Binding(get: { atLogin }, set: setLogin))
                if let loginError { Text(loginError).foregroundStyle(.red) }
                if needsApproval {
                    LabeledContent(t("Makista is off under Login Items.", "مکیستا در Login Items خاموش است.")) {
                        Button(t("Open Login Items", "باز کردن Login Items")) { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                Toggle(t("Show in the menu bar", "نمایش در نوار منو"), isOn: $store.settings.showMenuBarIcon)
                if !store.settings.showMenuBarIcon {
                    Text(t("To open this window later, open Makista again from Applications.",
                           "برای باز کردن دوبارهٔ این پنجره، مکیستا را از پوشهٔ برنامه‌ها اجرا کنید."))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Section(t("Makista, Your Guide", "مکیستا، راهنمای شما")) {
                Toggle(t("Show Makista in this window", "نمایش مکیستا در این پنجره"), isOn: $store.settings.guide.isOn)
                if store.settings.guide.isOn {
                    Toggle(t("Let it move", "حرکت کند"), isOn: $store.settings.guide.moves)
                    Button(t("Start the Tour", "شروع گشت")) { Guide.shared.startTour() }
                }
            }
            #if !APPSTORE
            Section(t("Permission", "مجوز")) { PermissionRow() }
            #endif
        }
        .formStyle(.grouped)
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = t("macOS didn’t allow this: ", "macOS اجازه نداد: ") + error.localizedDescription
        }
        atLogin = SMAppService.mainApp.status == .enabled
        needsApproval = on && SMAppService.mainApp.status == .requiresApproval
        if needsApproval { loginError = nil }
    }
}

struct AboutPage: View {
    @State private var hellos = 0

    var body: some View {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        VStack(spacing: 10) {
            GuideFigureView(mood: hellos == 0 ? .calm : .happy, moves: Store.shared.settings.guide.moves, words: "\(hellos)")
                .frame(width: 220, height: 190).contentShape(.rect).onTapGesture { hellos += 1 }
                .accessibilityHidden(true)
            Text(t("Makista", "مکیستا")).font(.largeTitle.bold())
            Text(t("Version \(version)", "نسخهٔ \(version)")).foregroundStyle(.secondary)
            #if !APPSTORE
            Text(t("A trackpad, a \(Bar.en) and an Island that are yours to shape.", "ترک‌پد، \(Bar.fa) و جزیره‌ای که خودت شکلشان می‌دهی."))
            Text(t("Your touches are read as they happen and never saved or sent.",
                   "لمس‌های شما همان لحظه خوانده می‌شوند و هیچ‌جا ذخیره یا ارسال نمی‌شوند."))
                .foregroundStyle(.secondary)
            #else
            Text(t("A Bar and an Island that are yours to shape.", "نوار و جزیره‌ای که خودت شکلشان می‌دهی."))
            Text(t("Notes, files and events stay on this Mac. Makista has no account, no ads and no tracking.",
                   "یادداشت‌ها، فایل‌ها و رویدادها روی همین مک می‌مانند. مکیستا حساب کاربری، تبلیغ و ردیابی ندارد."))
                .foregroundStyle(.secondary)
            HStack(spacing: 18) {
                Link("Privacy Policy", destination: StoreLinks.privacy)
                Link("Support", destination: StoreLinks.support)
            }
            #endif
            Text(t("Free, under the MIT licence.", "رایگان، با مجوز MIT.")).font(.callout).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center).padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
