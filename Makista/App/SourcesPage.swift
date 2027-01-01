import SwiftUI
import UniformTypeIdentifiers

/// Where the Dock, the Island and the widgets get what they show. Everything that needs an answer from macOS,
/// the network or another app is off until it is turned on here or in the widget itself.
struct SourcesPage: View {
    @Bindable private var store = Store.shared
    @Bindable private var data = DataStore.shared
    @State var tab = Tab.personal

    enum Tab: CaseIterable { case personal
        #if !APPSTORE
        case developer
        #endif
        case mac
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text(t("Personal", "شخصی")).tag(Tab.personal)
                #if !APPSTORE
                Text(t("Developer", "برنامه‌نویسی")).tag(Tab.developer)
                #endif
                Text(t("Your Mac", "مک")).tag(Tab.mac)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize().padding(.vertical, 12)
            Form {
                switch tab {
                case .personal: PersonalSources(settings: $data.settings)
                #if !APPSTORE
                case .developer: DeveloperSources(settings: $data.settings)
                #endif
                case .mac: SystemSettingsSection(settings: $store.settings.system)
                }
                #if APPSTORE
                Section { Link("Privacy Policy", destination: StoreLinks.privacy) }
                #endif
            }
            .formStyle(.grouped)
        }
    }
}

private struct PersonalSources: View {
    @Binding var settings: DataSettings
    private let players = NowPlayingData.shared, calendar = CalendarData.shared, clipboard = ClipboardData.shared, downloads = DownloadsData.shared

    var body: some View {
        Section {
            ForEach(MusicPlayer.allCases) { player in
                LabeledContent(player.title) {
                    HStack {
                        if let note = note(player) { Text(note).foregroundStyle(.secondary).font(.callout) }
                        if settings.players.connected.contains(player) {
                            Button(t("Disconnect", "قطع")) { players.disconnect(player) }
                        } else {
                            Button(t("Connect…", "اتصال…")) { Task { await players.connect(player) } }.disabled(!player.isInstalled)
                        }
                    }
                }
            }
            #if !APPSTORE
            if settings.players.connected.count > 1 {
                Picker(t("When both are playing, show", "وقتی هر دو پخش می‌کنند، نشان بده"), selection: $settings.players.preferred) {
                    ForEach(MusicPlayer.allCases) { Text($0.title).tag($0) }
                }
            }
            if settings.players.connected.contains(.spotify) {
                Toggle(t("Load Spotify’s cover art from the internet", "جلد آهنگ‌های اسپاتیفای را از اینترنت بگیر"), isOn: $settings.players.loadsSpotifyArtwork)
            }
            #endif
        } header: { Text(t("Music", "موسیقی")) } footer: {
            Text(t("macOS asks once whether Makista may control the player. Open the player first.", "مک یک بار می‌پرسد که مکیستا اجازهٔ کنترل پخش‌کننده را دارد یا نه. اول پخش‌کننده را باز کنید."))
        }

        #if !APPSTORE
        Section {
            Toggle(t("Look up lyrics on the internet", "متن ترانه را از اینترنت پیدا کن"), isOn: $settings.lyrics.isOn)
            if settings.lyrics.isOn {
                Stepper(value: $settings.lyrics.lead, in: -5...5, step: 0.25) {
                    LabeledContent(t("Show each line early by", "هر خط را زودتر نشان بده")) {
                        Text(SourceFormat.seconds(settings.lyrics.lead)).foregroundStyle(.secondary)
                    }
                }
            }
        } header: { Text(t("Lyrics", "متن ترانه")) } footer: {
            Text(t("The song’s name, artist, album and length are sent to LRCLIB, a free public library.", "نام آهنگ، خواننده، آلبوم و طول آن به LRCLIB، کتابخانه‌ای عمومی و رایگان، فرستاده می‌شود."))
        }
        #endif

        Section {
            if CalendarData.isAllowed {
                ForEach(calendar.calendars) { choice in
                    Toggle(choice.title, isOn: shown(choice.id))
                }
                Toggle(t("All-day events", "رویدادهای تمام‌روز"), isOn: $settings.calendars.showsAllDay)
                Toggle(t("Hide events you declined", "رویدادهایی را که رد کرده‌اید پنهان کن"), isOn: $settings.calendars.hidesDeclined)
                Stepper(value: $settings.calendars.lookAheadDays, in: 1...14) {
                    LabeledContent(t("Days ahead", "چند روز جلوتر")) { Text(number(settings.calendars.lookAheadDays)).foregroundStyle(.secondary) }
                }
            } else {
                LabeledContent(t("Your calendar isn’t connected.", "تقویم وصل نشده است.")) {
                    Button(t("Connect…", "اتصال…")) { Task { await calendar.connect() } }
                }
                if case .problem(let problem) = calendar.state, problem != .calendarNotAsked { Text(problem.title).foregroundStyle(.red) }
            }
        } header: { Text(t("Calendar", "تقویم")) } footer: {
            Text(t("macOS asks once. Events are only read, and stay on this Mac.", "مک یک بار اجازه می‌خواهد. رویدادها فقط خوانده می‌شوند و روی همین مک می‌مانند."))
        }
        .task { await calendar.watch() }

        Section {
            Toggle(t("Keep a history of what you copy", "تاریخچهٔ کپی‌ها را نگه دار"), isOn: Binding(
                get: { settings.clipboard.isOn }, set: { $0 ? clipboard.turnOn() : clipboard.turnOff() }))
            if settings.clipboard.isOn {
                if clipboard.access != .working { Text(clipboard.access.text).foregroundStyle(.orange) }
                if clipboard.access == .needsFirstRead { Button(t("Continue", "ادامه")) { clipboard.readOnce() } }
                Stepper(value: $settings.clipboard.limit, in: 10...500, step: 10) {
                    LabeledContent(t("Copies kept", "تعداد کپی‌ها")) { Text(number(settings.clipboard.limit)).foregroundStyle(.secondary) }
                }
                Toggle(t("Images", "عکس‌ها"), isOn: $settings.clipboard.keepsImages)
                Toggle(t("Files", "فایل‌ها"), isOn: $settings.clipboard.keepsFiles)
                Toggle(t("Copies from your other devices", "کپی‌های دستگاه‌های دیگر شما"), isOn: $settings.clipboard.includesOtherDevices)
                AppList(title: t("Never keep copies from", "از این برنامه‌ها نگه ندار"), ids: $settings.clipboard.ignoredApps)
            }
        } header: { Text(t("Clipboard", "کلیپ‌بورد")) } footer: {
            Text(t("Kept in memory only and forgotten when Makista quits. Passwords that apps mark as private are skipped. macOS may ask for your permission.",
                   "فقط در حافظه می‌ماند و با بستن مکیستا فراموش می‌شود. رمزهایی که برنامه‌ها خصوصی علامت می‌زنند نگه داشته نمی‌شوند. شاید مک از شما اجازه بخواهد."))
        }

        #if APPSTORE
        Section {
            ForEach($settings.endpoints) { $endpoint in EndpointRow(endpoint: $endpoint) { settings.endpoints.removeAll { $0.id == endpoint.id } } }
            Button(t("Add an Address", "افزودن نشانی"), systemImage: "plus") { settings.endpoints.append(Endpoint()) }
        } header: { Text(t("Addresses to Check", "نشانی‌هایی که بررسی شوند")) } footer: {
            Text(t("Your own websites and servers, for the Endpoints widget. Makista only asks them whether they answer.", "وب‌سایت‌ها و سرورهای خودتان، برای ابزارک «نشانی‌ها». مکیستا فقط می‌پرسد که پاسخ می‌دهند یا نه."))
        }
        #endif

        #if !APPSTORE
        Section {
            ForEach($settings.computers) { $computer in WakeComputerRow(computer: $computer) { WakeData.shared.stop(computer.id); settings.computers.removeAll { $0.id == computer.id } } }
            Button(t("Add a Computer", "افزودن کامپیوتر"), systemImage: "plus") { settings.computers.append(WakeComputer()) }
        } header: { Text(t("Computers to Wake", "کامپیوترهایی که بیدار شوند")) } footer: {
            Text(t("Each gets a line in the menu of Makista’s icon. One click wakes it and waits until it answers. In that computer, turn on Wake-on-LAN and the service to ask; Windows Home has no Remote Desktop. The hardware address is that of its network card, usually the one with the cable.",
                   "هرکدام یک خط در منوی آیکون مکیستا می‌گیرد. با یک کلیک بیدارش می‌کند و منتظر جوابش می‌ماند. در آن کامپیوتر Wake-on-LAN و سرویسی را که باید جواب بدهد روشن کنید؛ ویندوز Home ریموت دسکتاپ ندارد. نشانی سخت‌افزاری مال کارت شبکهٔ آن است، معمولاً همان که کابل دارد."))
        }
        #endif

        Section(t("Downloads", "دانلودها")) {
            LabeledContent(settings.downloads.folder?.name ?? t("No folder chosen", "پوشه‌ای انتخاب نشده")) {
                HStack {
                    if settings.downloads.folder != nil { Button(t("Stop Watching", "دیگر نگاه نکن")) { settings.downloads.folder = nil } }
                    Button(t("Choose…", "انتخاب…")) { downloads.chooseFolder() }
                }
            }
        }

        Section {
            Picker(t("Sunrise and sunset for", "طلوع و غروب برای"), selection: $settings.sunPlace) {
                Text(t("The Mac’s time zone", "منطقهٔ زمانی مک")).tag(SunPlace?.none)
                ForEach(SunPlace.cities) { Text($0.title).tag(SunPlace?.some($0)) }
            }
        } header: { Text(t("Sun", "خورشید")) } footer: {
            Text(t("Worked out on this Mac, without asking for your location.", "روی همین مک حساب می‌شود و موقعیت شما پرسیده نمی‌شود."))
        }
    }

    private func shown(_ id: String) -> Binding<Bool> {
        Binding(get: { !settings.calendars.hidden.contains(id) }, set: { on in
            settings.calendars.hidden.removeAll { $0 == id }
            if !on { settings.calendars.hidden.append(id) }
        })
    }

    private func note(_ player: MusicPlayer) -> String? {
        if !player.isInstalled { return t("Not installed", "نصب نیست") }
        switch players.connections[player] {
        case .notRunning where !settings.players.connected.contains(player): return t("Open it first", "اول آن را باز کنید")
        case .denied: return t("Allow Makista under Privacy & Security, Automation", "مکیستا را در Privacy & Security، بخش Automation مجاز کنید")
        default: return nil
        }
    }
}

#if !APPSTORE
private struct DeveloperSources: View {
    @Binding var settings: DataSettings
    private let usage = AIUsageData.shared
    @State private var problem: String?

    var body: some View {
        Section {
            ForEach(CodingTool.allCases) { tool in
                Toggle(isOn: Binding(get: { !settings.usage.hiddenTools.contains(tool) }, set: { on in
                    settings.usage.hiddenTools.removeAll { $0 == tool }
                    if !on { settings.usage.hiddenTools.append(tool) }
                })) {
                    Text(verbatim: tool.name)
                    if let state = usage.tools[tool], state != .needsStatusLine, !state.text(tool).isEmpty { Text(state.text(tool)) }
                }
            }
            LabeledSlider(title: t("Warn when this much is used", "هشدار وقتی این‌قدر مصرف شد"), value: Binding(
                get: { settings.usage.warnAt / 100 }, set: { settings.usage.warnAt = ($0 * 100).rounded() }), range: 0.5...1)
            if usage.tools[.claudeCode] == .needsStatusLine || usage.tools[.claudeCode] == .nothingYet {
                VStack(alignment: .leading, spacing: 8) {
                    Text(t("Claude Code gives its limits only to a status line. Copy this and add it to ~/.claude/settings.json yourself. If you already have a status line, use the second form.",
                           "Claude Code سقف مصرف را فقط به «خط وضعیت» می‌دهد. این را کپی کنید و خودتان به ~/.claude/settings.json اضافه کنید. اگر خط وضعیت دارید، شکل دوم را به کار ببرید."))
                    CopyLine(text: statusLine(""), before: installScript)
                    CopyLine(text: statusLine(" --pass | "), before: installScript)
                    if let problem { Text(problem).foregroundStyle(.red) }
                }
            }
        } header: { Text(t("AI Usage", "مصرف هوش مصنوعی")) } footer: {
            Text(t("Read from files on this Mac. Conversations are never read and nothing is sent.", "از فایل‌های همین مک خوانده می‌شود. گفت‌وگوها خوانده نمی‌شوند و چیزی فرستاده نمی‌شود."))
        }
        .task { await usage.watch() }

        Section(t("Git Projects", "پروژه‌های گیت")) {
            FolderList(folders: $settings.git.folders)
            Toggle(t("Count new files", "فایل‌های تازه را هم بشمار"), isOn: $settings.git.countsUntracked)
        }

        Section {
            Toggle(t("Connect to GitHub", "اتصال به گیت‌هاب"), isOn: $settings.gitHub.isOn)
            if settings.gitHub.isOn {
                LinesField(title: t("Projects for Actions", "پروژه‌ها برای Actions"), example: "owner/name", values: $settings.gitHub.repositories)
                Toggle(t("Only failed runs", "فقط اجراهای ناموفق"), isOn: $settings.gitHub.onlyFailures)
                every($settings.gitHub.interval, [60, 300, 900, 1800])
            }
        } header: { Text(t("GitHub", "گیت‌هاب")) } footer: {
            Text(t("Uses GitHub’s own command-line tool, gh, with the account you signed in to there.", "از ابزار خط فرمان خود گیت‌هاب (gh) و حسابی که آنجا واردش شده‌اید استفاده می‌کند."))
        }

        Section {
            ForEach($settings.endpoints) { $endpoint in EndpointRow(endpoint: $endpoint) { settings.endpoints.removeAll { $0.id == endpoint.id } } }
            Button(t("Add an Address", "افزودن نشانی"), systemImage: "plus") { settings.endpoints.append(Endpoint()) }
        } header: { Text(t("Addresses to Check", "نشانی‌هایی که بررسی شوند")) }

        Section(t("Containers and Simulators", "کانتینرها و شبیه‌سازها")) {
            Toggle(t("Show stopped containers", "کانتینرهای متوقف را هم نشان بده"), isOn: $settings.containers.showsStopped)
            TextField(t("Engine socket", "سوکت موتور"), text: $settings.containers.socket, prompt: Text(t("Found automatically", "خودکار پیدا می‌شود")))
            Toggle(t("Only running simulators", "فقط شبیه‌سازهای روشن"), isOn: $settings.simulators.onlyRunning)
        }
    }

    private func statusLine(_ rest: String) -> String {
        let path = ClaudeUsage.script.path(percentEncoded: false)
        let command = "'\(path)'" + (rest.isEmpty ? "" : rest + "your-command")
        let quoted = (try? JSONEncoder().encode(["type": "command", "command": command])).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        return "\"statusLine\": " + quoted.replacing("\\/", with: "/")
    }

    private func installScript() {
        do { try ClaudeUsage.installScript(); problem = nil } catch { problem = error.localizedDescription }
    }

    private func every(_ value: Binding<Double>, _ choices: [Double]) -> some View {
        Picker(t("Check", "بررسی"), selection: value) {
            ForEach(choices.contains(value.wrappedValue) ? choices : (choices + [value.wrappedValue]).sorted(), id: \.self) {
                Text(t("Every \(SystemFormat.duration($0))", "هر \(SystemFormat.duration($0))")).tag($0)
            }
        }
    }
}
#endif

#if !APPSTORE
private enum SourceFormat {
    @MainActor static func seconds(_ value: Double) -> String {
        let text = value.formatted(.number.precision(.fractionLength(0...2)).locale(Store.shared.settings.language.locale))
        return t("\(text) s", "\(text) ثانیه")
    }
}

private struct CopyLine: View {
    let text: String
    let before: () -> Void
    @State private var copied = false

    var body: some View {
        HStack {
            Text(verbatim: text).font(.caption.monospaced()).lineLimit(2).textSelection(.enabled).environment(\.layoutDirection, .leftToRight)
            Spacer()
            Button(copied ? t("Copied", "کپی شد") : t("Copy", "کپی")) {
                before()
                WidgetClipboard.copy(text)
                copied = true
            }
        }
    }
}
#endif

/// For what is written from left to right in every language. Its title stays where the page's other titles are.
struct LatinField: View {
    let title: String
    @Binding var text: String
    let example: String
    @Environment(\.layoutDirection) private var page
    var body: some View {
        LabeledContent(title) {
            TextField(title, text: $text, prompt: Text(verbatim: example)).labelsHidden().multilineTextAlignment(page == .rightToLeft ? .leading : .trailing).environment(\.layoutDirection, .leftToRight)
        }
    }
}

private struct EndpointRow: View {
    @Binding var endpoint: Endpoint
    let remove: () -> Void

    var body: some View {
        DisclosureGroup {
            LatinField(title: t("Address", "نشانی"), text: $endpoint.address, example: "https://")
            TextField(t("Name", "نام"), text: $endpoint.name)
            Picker(t("Method", "روش"), selection: $endpoint.method) { ForEach(Endpoint.Method.allCases, id: \.self) { Text(verbatim: $0.rawValue).tag($0) } }
            TextField(t("Expected code (0 for any success)", "کد مورد انتظار (۰ یعنی هر پاسخ موفق)"), value: $endpoint.expected, format: .number.grouping(.never))
            Stepper(value: $endpoint.interval, in: 10...3600, step: 10) {
                LabeledContent(t("Check every", "بررسی هر")) { Text(SystemFormat.duration(endpoint.interval)).foregroundStyle(.secondary) }
            }
            Toggle(t("Follow redirects", "تغییر مسیرها را دنبال کن"), isOn: $endpoint.followsRedirects)
            Button(t("Remove", "حذف"), role: .destructive, action: remove)
        } label: {
            Text(verbatim: endpoint.name.isEmpty ? endpoint.address.isEmpty ? t("New address", "نشانی تازه") : endpoint.address : endpoint.name)
        }
    }
}

#if !APPSTORE
private struct FolderList: View {
    @Binding var folders: [PickedFolder]
    @State private var choosing = false

    var body: some View {
        ForEach(folders) { folder in
            LabeledContent {
                Button(t("Remove", "حذف"), systemImage: "minus.circle") { folders.removeAll { $0.id == folder.id } }.labelStyle(.iconOnly).buttonStyle(.borderless)
            } label: {
                Text(verbatim: folder.name)
                Text(verbatim: folder.exists ? (folder.path as NSString).abbreviatingWithTildeInPath : t("The folder is gone", "پوشه دیگر نیست"))
            }
        }
        Button(t("Add a Folder…", "افزودن پوشه…"), systemImage: "plus") { choosing = true }
            .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder], allowsMultipleSelection: true) { result in
                guard case .success(let urls) = result else { return }
                for url in urls where !folders.contains(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) { folders.append(PickedFolder(url)) }
            }
    }
}
#endif

/// Apps kept by identifier, shown by name.
struct AppList: View {
    let title: String
    @Binding var ids: [String]
    @State private var choosing = false

    var body: some View {
        LabeledContent(title) {
            Button(t("Add…", "افزودن…")) { choosing = true }
                .fileImporter(isPresented: $choosing, allowedContentTypes: [.application], allowsMultipleSelection: true) { result in
                    guard case .success(let urls) = result else { return }
                    for id in urls.compactMap({ Bundle(url: $0)?.bundleIdentifier }) where !ids.contains(id) { ids.append(id) }
                }
        }
        ForEach(ids, id: \.self) { id in
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            LabeledContent {
                Button(t("Remove", "حذف"), systemImage: "minus.circle") { ids.removeAll { $0 == id } }.labelStyle(.iconOnly).buttonStyle(.borderless)
            } label: { Text(verbatim: url.map { FileManager.default.displayName(atPath: $0.path(percentEncoded: false)) } ?? id) }
        }
    }
}

#if !APPSTORE
/// A short list, one item to a line, stored when editing ends.
private struct LinesField: View {
    let title: String, example: String
    @Binding var values: [String]
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(title, text: $text, prompt: Text(verbatim: example), axis: .vertical).lineLimit(1...6).focused($focused)
            .onAppear { text = values.joined(separator: "\n") }
            .onChange(of: focused) { if !focused { store() } }
            .onDisappear(perform: store)
    }
    private func store() {
        let new = text.split(whereSeparator: { $0.isNewline || Typed.commas.contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if new != values { values = new }
    }
}
#endif
