import SwiftUI

// MARK: - Dev Servers

enum DevServersWidget: DockWidget {
    static let id = "devServers"
    static var title: String { t("Dev Servers", "سرورهای محلی") }
    static let symbol = "server.rack"
    static let group = DockWidgetGroup.developer
    static var options: [WidgetOption] {
        [.choice("click", t("Click", "کلیک"), [("card", t("Open the card", "باز کردن کارت")), ("open", t("Open the server, when there is only one", "باز کردن سرور، وقتی فقط یکی است"))]),
         .toggle("network", t("Warn about servers that others can reach", "هشدار برای سرورهایی که دیگران هم به آن دسترسی دارند"), true)]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { DevServersFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { DevServersCard(widget: widget) }
    static func click(_ widget: PlacedWidget) -> Bool {
        guard widget.value("click", "card") == "open", let servers = SystemPorts.shared.servers, servers.count == 1, let address = servers[0].address else { return false }
        return NSWorkspace.shared.open(address)
    }
    static func name(_ server: SystemPorts.Server) -> String { server.project ?? server.app ?? server.program }
    /// Never the name again.
    static func detail(_ server: SystemPorts.Server) -> String { [server.app, server.program].compactMap { $0 }.first { $0 != name(server) } ?? t("Process \(String(server.pid))", "پردازهٔ \(String(server.pid))") }
    /// A port is a name, so it has no separators and stays in Latin digits, as in an address.
    static func port(_ server: SystemPorts.Server) -> String { String(server.port) }
}

private struct DevServersFace: View {
    let widget: PlacedWidget, height: CGFloat
    private let ports = SystemPorts.shared
    var body: some View {
        let servers = ports.servers, first = servers?.first
        Group {
            if widget.size == .wide {
                WideFace(height: height, name: DevServersWidget.title, title: servers == nil ? "–" : first.map(DevServersWidget.name) ?? t("No servers", "سروری نیست"),
                         detail: servers.map { $0.isEmpty ? t("Nothing is listening", "چیزی منتظر اتصال نیست") : $0.count == 1 ? "localhost:\(DevServersWidget.port($0[0]))" : t("\(number($0.count)) running", "\(number($0.count)) در حال اجرا") } ?? "") {
                    FaceSymbol(height: height, name: DevServersWidget.symbol, tint: first == nil ? .secondary : .green)
                }
            } else {
                SmallFace(height: height, name: DevServersWidget.title, value: servers.map { number($0.count) } ?? "") { FaceLabel(height: height, symbol: DevServersWidget.symbol, text: servers.map { number($0.count) } ?? "–", tint: first == nil ? .secondary : .green) }
            }
        }
        .watching(ports)
    }
}

private struct DevServersCard: View {
    let widget: PlacedWidget
    private let ports = SystemPorts.shared
    var body: some View {
        WidgetCard(title: DevServersWidget.title, symbol: DevServersWidget.symbol, width: 320) {
            if let servers = ports.servers {
                if servers.isEmpty {
                    CardEmpty(symbol: DevServersWidget.symbol, title: t("No servers are running", "سروری در حال اجرا نیست"), advice: t("Start one, such as npm run dev, and it shows up here.", "یکی را اجرا کنید، مثلاً با ‎npm run dev‎، تا این‌جا دیده شود."))
                } else {
                    CardList(items: servers, limit: 6, rowHeight: 44) { server in
                        HStack(spacing: 8) {
                            RowText(title: DevServersWidget.name(server), detail: DevServersWidget.detail(server))
                            Spacer(minLength: 4)
                            if server.isOpenToNetwork, widget.flag("network", true) {
                                Image(systemName: "wifi.exclamationmark").foregroundStyle(.orange).help(t("Other devices on your network can reach it too.", "دستگاه‌های دیگر شبکه هم به آن دسترسی دارند.")).accessibilityLabel(t("Open to the network", "باز به شبکه"))
                            }
                            Text(verbatim: ":" + DevServersWidget.port(server)).font(.callout.monospaced()).foregroundStyle(.secondary).leftToRight()
                            if let address = server.address {
                                CopyButton(text: address.absoluteString).buttonStyle(.borderless)
                                IconButton(symbol: "safari", label: t("Open in Browser", "باز کردن در مرورگر")) { NSWorkspace.shared.open(address) }
                            }
                        }
                    }
                }
            } else { CardLoading() }
        }
        .watching(ports)
    }
}

// MARK: - Git

enum GitWidget: DockWidget {
    static let id = "git"
    static var title: String { t("Git", "گیت") }
    static let symbol = "arrow.triangle.branch"
    static let group = DockWidgetGroup.developer
    static var options: [WidgetOption] {
        [.choice("project", t("Project", "پروژه"), [("", t("The first with changes", "اولین پروژه‌ای که تغییر دارد"))] + GitData.shared.projects.map { ($0.id.uuidString, $0.folder.name) }),
         .choice("click", t("Click", "کلیک"), [("card", t("Open the card", "باز کردن کارت")), ("folder", t("Open the folder", "باز کردن پوشه"))])]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { GitFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { GitCard() }
    static func shown(_ widget: PlacedWidget) -> GitProject? {
        let all = GitData.shared.projects
        return all.first { $0.id.uuidString == widget.value("project", "") } ?? all.first { $0.state.value?.isClean == false } ?? all.first
    }
    static func click(_ widget: PlacedWidget) -> Bool {
        guard widget.value("click", "card") == "folder", let project = shown(widget) else { return false }
        return NSWorkspace.shared.open(project.folder.url)
    }
    static func changes(_ s: GitStatus) -> Int { s.staged + s.changed + s.untracked + s.conflicts }
    static func summary(_ s: GitStatus) -> String {
        var parts = [s.isClean ? t("Clean", "بدون تغییر") : t("\(number(changes(s))) changed", "\(number(changes(s))) تغییر")]
        if s.conflicts > 0 { parts.append(t("\(number(s.conflicts)) in conflict", "\(number(s.conflicts)) تداخل")) }
        if s.ahead > 0 { parts.append("↑\(number(s.ahead))") }
        if s.behind > 0 { parts.append("↓\(number(s.behind))") }
        return WidgetDates.row(parts)
    }
}

private struct GitFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let project = GitWidget.shown(widget), status = project?.state.value, dirty = status?.isClean == false
        Group {
            if widget.size == .wide {
                WideFace(height: height, name: GitWidget.title, title: project.map { p in status?.branch.map { WidgetDates.row([p.folder.name, $0]) } ?? p.folder.name } ?? t("No project", "پروژه‌ای نیست"),
                         detail: status.map(GitWidget.summary) ?? project?.state.problem?.title ?? (project == nil ? t("Click to add one", "برای افزودن کلیک کنید") : "")) {
                    FaceSymbol(height: height, name: GitWidget.symbol, tint: status == nil ? .secondary : dirty ? .orange : .green)
                }
            } else {
                SmallFace(height: height, name: GitWidget.title, value: [project?.folder.name, status.map(GitWidget.summary)].compactMap { $0 }.joined(separator: ", ")) {
                    FaceLabel(height: height, symbol: GitWidget.symbol, text: status.map { $0.isClean ? t("Clean", "تمیز") : number(GitWidget.changes($0)) } ?? (project == nil ? t("Add", "افزودن") : "–"), tint: status == nil ? .secondary : dirty ? .orange : .green)
                }
            }
        }
        .task { await GitData.shared.watch() }
    }
}

private struct GitCard: View {
    private let data = GitData.shared
    var body: some View {
        WidgetCard(title: GitWidget.title, symbol: GitWidget.symbol, width: 320) {
            if data.projects.isEmpty {
                CardEmpty(symbol: "folder.badge.plus", title: t("No projects yet", "هنوز پروژه‌ای نیست"), advice: t("Choose folders with Git projects. Makista only reads their state.", "پوشهٔ پروژه‌های گیت را انتخاب کنید. مکیستا فقط وضعیتشان را می‌خواند.")) {
                    Button(t("Choose Folders…", "انتخاب پوشه‌ها…"), action: add).buttonStyle(.borderedProminent)
                }
            } else {
                CardList(items: data.projects, limit: 6, rowHeight: 48) { project in
                    HStack(spacing: 8) {
                        let status = project.state.value
                        Circle().fill(status == nil ? .gray : status?.conflicts ?? 0 > 0 ? .red : status?.isClean == true ? .green : .orange).frame(width: 8, height: 8).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(project.folder.name).font(.callout.weight(.medium))
                                if let status { Text(status.branch ?? status.commit.map { String($0.prefix(7)) } ?? "").font(.caption.monospaced()).foregroundStyle(.secondary) }
                            }
                            .lineLimit(1)
                            Text(status.map(GitWidget.summary) ?? project.state.problem?.title ?? t("Reading…", "در حال خواندن…")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        IconButton(symbol: "folder", label: t("Open the Folder", "باز کردن پوشه")) { NSWorkspace.shared.open(project.folder.url) }
                        IconButton(symbol: "minus.circle", label: t("Remove from the List", "حذف از فهرست")) { DataStore.shared.settings.git.folders.removeAll { $0.id == project.id } }.foregroundStyle(.secondary)
                    }
                }
            }
        } accessory: {
            if !data.projects.isEmpty { IconButton(symbol: "plus", label: t("Add Projects", "افزودن پروژه"), action: add) }
        }
        .task { await data.watch() }
    }
    private func add() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.allowsMultipleSelection = true
        panel.prompt = t("Add", "افزودن")
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK { data.add(panel.urls) }
    }
}

// MARK: - GitHub

/// Shown while GitHub is off, and when `gh` isn't ready.
private struct GitHubProblem: View {
    let problem: DataProblem
    var body: some View {
        if problem == .off {
            CardEmpty(symbol: "network", title: t("GitHub is off", "گیت‌هاب خاموش است"), advice: t("Makista asks GitHub through gh, the command-line tool you are signed in to. It never sees your sign-in.", "مکیستا از راه gh، ابزار خط فرمانی که با آن وارد شده‌اید، از گیت‌هاب می‌پرسد و هرگز اطلاعات ورودتان را نمی‌بیند.")) {
                Button(t("Turn On", "روشن کردن")) { DataStore.shared.settings.gitHub.isOn = true }.buttonStyle(.borderedProminent)
            }
        } else { ProblemView(problem: problem) }
    }
}

enum GitHubWidget: DockWidget {
    static let id = "gitHub"
    static var title: String { t("GitHub", "گیت‌هاب") }
    static let symbol = "arrow.triangle.pull"
    static let group = DockWidgetGroup.developer
    static var options: [WidgetOption] {
        [.choice("count", t("The face counts", "شمارش روی ابزارک"), [("review", t("Pull requests to review", "درخواست‌های منتظر بررسی")), ("mine", t("Your open pull requests", "درخواست‌های باز شما"))]),
         .toggle("mine", t("Your pull requests in the card", "درخواست‌های شما در کارت"), true), .toggle("runs", t("Actions in the card", "Actions در کارت"), true),
         .choice("click", t("Click", "کلیک"), [("card", t("Open the card", "باز کردن کارت")), ("site", t("Open them on GitHub", "باز کردن در گیت‌هاب"))])]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { GitHubFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { GitHubCard(widget: widget) }
    static func click(_ widget: PlacedWidget) -> Bool {
        guard widget.value("click", "card") == "site", let url = URL(string: widget.value("count", "review") == "mine" ? "https://github.com/pulls" : "https://github.com/pulls/review-requested") else { return false }
        return NSWorkspace.shared.open(url)
    }
}

private struct GitHubFace: View {
    let widget: PlacedWidget, height: CGFloat
    private let data = GitHubData.shared
    var body: some View {
        let mine = widget.value("count", "review") == "mine", list = data.pulls.value.map { mine ? $0.mine : $0.toReview }
        let word = mine ? t("open", "باز") : t("to review", "برای بررسی"), failing = data.pulls.value?.mine.contains { $0.checks == .failed } ?? false
        Group {
            if widget.size == .wide {
                WideFace(height: height, name: GitHubWidget.title, title: list.map { "\(number($0.count)) \(word)" } ?? GitHubWidget.title, detail: list?.first?.title ?? data.pulls.problem?.title ?? "") { FaceSymbol(height: height, name: GitHubWidget.symbol, tint: failing ? .red : list == nil ? .secondary : .green) }
            } else {
                SmallFace(height: height, name: GitHubWidget.title, value: list.map { "\(number($0.count)) \(word)" } ?? data.pulls.problem?.title ?? "") {
                    FaceLabel(height: height, symbol: GitHubWidget.symbol, text: list.map { number($0.count) } ?? (data.pulls.problem == .off ? t("Off", "خاموش") : "–"), tint: failing ? .red : list == nil ? .secondary : .green)
                }
            }
        }
        .task { await data.watch(.pulls) }
    }
}

private struct GitHubCard: View {
    let widget: PlacedWidget
    private let data = GitHubData.shared
    var body: some View {
        WidgetCard(title: GitHubWidget.title, symbol: GitHubWidget.symbol, width: 340) {
            switch data.pulls {
            case .idle, .loading: CardLoading()
            case .problem(let problem): GitHubProblem(problem: problem)
            case .ready(let pulls):
                section(t("To review", "برای بررسی"), pulls.toReview, t("Nobody is waiting for you.", "کسی منتظر شما نیست."))
                if widget.flag("mine", true) { section(t("Yours", "مال شما"), pulls.mine, t("You have no open pull requests.", "درخواست باز ندارید.")) }
                if widget.flag("runs", true) { runs }
            }
        } accessory: {
            if data.pulls.value != nil { IconButton(symbol: "arrow.clockwise", label: t("Refresh", "تازه کردن")) { Task { await data.refresh(.pulls); await data.refresh(.runs) } } }
        }
        .task { await data.watch(.pulls) }.task { if widget.flag("runs", true) { await data.watch(.runs) } }
    }

    @ViewBuilder private func section(_ title: String, _ list: [PullRequest], _ empty: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            if list.isEmpty { Text(empty).font(.callout).foregroundStyle(.secondary) }
            CardList(items: list, limit: 4) { pull in
                link(pull.checks, pull.title, WidgetDates.row(["\(pull.repository) #\(String(pull.number))", WidgetDates.ago(pull.updated), pull.isDraft ? t("Draft", "پیش‌نویس") : ""]), pull.url)
            }
        }
    }

    @ViewBuilder private var runs: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: "Actions").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            switch data.runs {
            case .ready(let runs) where !runs.isEmpty:
                CardList(items: runs, limit: 4) { run in link(run.state, "\(run.workflow): \(run.title)", WidgetDates.row([run.repository, run.branch, WidgetDates.ago(run.updated)]), run.url) }
            case .ready: Text(t("No runs yet", "هنوز اجرایی نیست")).font(.callout).foregroundStyle(.secondary)
            case .problem(let problem): Text(problem == .nothingChosen ? t("Add repositories in Makista’s settings to see their runs.", "برای دیدن اجراها، مخزن‌ها را در تنظیمات مکیستا اضافه کنید.") : problem.title).font(.callout).foregroundStyle(.secondary)
            default: ProgressView().controlSize(.small)
            }
        }
    }

    private func link(_ state: CheckState, _ title: String, _ detail: String, _ url: URL?) -> some View {
        Button { if let url { NSWorkspace.shared.open(url) } } label: {
            HStack(spacing: 8) {
                Image(systemName: state.symbol).foregroundStyle(state == .passed ? .green : state == .failed ? .red : state == .running || state == .waiting ? .orange : .secondary).accessibilityLabel(state.title)
                RowText(title: title, detail: detail)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Contributions

enum ContributionsWidget: DockWidget {
    static let id = "contributions"
    static var title: String { t("Contributions", "مشارکت‌ها") }
    static let symbol = "square.grid.3x3.fill"
    static let group = DockWidgetGroup.developer
    static let colors: [(value: String, color: Color)] = [("green", .green), ("blue", .blue), ("purple", .purple), ("orange", .orange), ("accent", .accentColor)]
    static var options: [WidgetOption] {
        [.choice("figure", t("Small face shows", "حالت کوچک نشان دهد"), [("today", t("Today", "امروز")), ("streak", t("Days in a row", "روزهای پیاپی"))]),
         .choice("color", t("Color", "رنگ"), [("green", t("Green", "سبز")), ("blue", t("Blue", "آبی")), ("purple", t("Purple", "بنفش")), ("orange", t("Orange", "نارنجی")), ("accent", t("The Mac’s accent", "رنگ اصلی مک"))])]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { ContributionsFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { ContributionsCard(widget: widget) }
    static func tint(_ widget: PlacedWidget) -> Color { colors.first { $0.value == widget.value("color", "green") }?.color ?? .green }
}

/// Weeks as columns, oldest at the left as on GitHub.
private struct ContributionGrid: View {
    let weeks: [[ContributionDay]], cell: CGFloat, gap: CGFloat, tint: Color
    var body: some View {
        Canvas { context, _ in
            for (x, week) in weeks.enumerated() {
                // A first or last week can be short; the first one ends on its last row.
                let top = x == 0 ? 7 - week.count : 0
                for (y, day) in week.enumerated() {
                    let box = CGRect(x: CGFloat(x) * (cell + gap), y: CGFloat(y + top) * (cell + gap), width: cell, height: cell)
                    context.fill(Path(roundedRect: box, cornerRadius: cell * 0.25), with: .color(day.level == 0 ? .primary.opacity(0.1) : tint.opacity(0.25 + 0.1875 * Double(day.level))))
                }
            }
        }
        .frame(width: max(0, CGFloat(weeks.count) * (cell + gap) - gap), height: 7 * (cell + gap) - gap).leftToRight().accessibilityHidden(true)
    }
}

private struct ContributionsFace: View {
    let widget: PlacedWidget, height: CGFloat
    private let data = GitHubData.shared
    var body: some View {
        let ready = data.contributions.value, tint = ContributionsWidget.tint(widget), problem = data.contributions.problem
        Group {
            if widget.size == .wide {
                if let ready {
                    HStack(spacing: height * 0.12) {
                        VStack(spacing: 0) {
                            Text(number(ready.today)).font(.system(size: height * 0.32, weight: .semibold, design: .rounded))
                            Text(t("today", "امروز")).font(.system(size: height * 0.17)).foregroundStyle(.secondary)
                        }
                        .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity)
                        ContributionGrid(weeks: Array(ready.weeks.suffix(17)), cell: height * 0.08, gap: height * 0.025, tint: tint)
                    }
                    .padding(.horizontal, height * 0.16).frame(width: height * FaceSize.wide, height: height).contentShape(Rectangle()).inMakistaLanguage()
                    .accessibilityElement(children: .ignore).accessibilityLabel(ContributionsWidget.title).accessibilityValue(t("\(number(ready.today)) today", "\(number(ready.today)) امروز"))
                } else { WideFace(height: height, name: ContributionsWidget.title, title: ContributionsWidget.title, detail: problem?.title ?? "") { FaceSymbol(height: height, name: ContributionsWidget.symbol, tint: .secondary, size: 0.36) } }
            } else {
                let streak = widget.value("figure", "today") == "streak"
                SmallFace(height: height, name: ContributionsWidget.title, value: ready.map { number(streak ? $0.streak : $0.today) } ?? problem?.title ?? "") {
                    if let ready { FaceStat(height: height, figure: number(streak ? ready.streak : ready.today), caption: streak ? t("in a row", "روز پیاپی") : t("today", "امروز"), tint: tint) }
                    else { FaceLabel(height: height, symbol: ContributionsWidget.symbol, text: problem == .off ? t("Off", "خاموش") : "–", tint: .secondary) }
                }
            }
        }
        .task { await data.watch(.contributions) }
    }
}

private struct ContributionsCard: View {
    let widget: PlacedWidget
    private let data = GitHubData.shared
    var body: some View {
        WidgetCard(title: ContributionsWidget.title, symbol: ContributionsWidget.symbol, width: 404) {
            switch data.contributions {
            case .idle, .loading: CardLoading()
            case .problem(let problem): GitHubProblem(problem: problem)
            case .ready(let all):
                HStack {
                    stat(number(all.today), t("Today", "امروز")); stat(number(all.streak), t("Days in a row", "روز پیاپی")); stat(number(all.longestStreak), t("Longest run", "بیشترین پیاپی")); stat(number(all.total), t("Last 12 months", "یک سال گذشته"))
                }
                ContributionGrid(weeks: Array(all.weeks.suffix(53)), cell: 5.4, gap: 1.6, tint: ContributionsWidget.tint(widget)).frame(maxWidth: .infinity)
                HStack {
                    Text(verbatim: "@" + all.login).leftToRight()
                    Spacer()
                    if let url = URL(string: "https://github.com/\(all.login)") { Button(t("Open on GitHub", "باز کردن در گیت‌هاب")) { NSWorkspace.shared.open(url) }.buttonStyle(.link) }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        .task { await data.watch(.contributions) }
    }
    private func stat(_ figure: String, _ name: String) -> some View {
        VStack(spacing: 0) { Text(figure).font(.title2.weight(.semibold)).monospacedDigit(); Text(name).font(.caption).foregroundStyle(.secondary) }.lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

// MARK: - Containers

enum ContainersWidget: DockWidget {
    static let id = "containers"
    static var title: String { t("Containers", "کانتینرها") }
    static let symbol = "shippingbox"
    static let group = DockWidgetGroup.developer
    static var options: [WidgetOption] { [.toggle("stopped", t("Stopped ones in the card", "متوقف‌شده‌ها در کارت"), true), .text("filter", t("Only names that contain", "فقط نام‌هایی که دارند"))] }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { ContainersFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { ContainersCard(widget: widget) }
    static func shown(_ widget: PlacedWidget, _ list: ContainerList) -> [ContainerInfo] {
        let filter = widget.value("filter", "").trimmingCharacters(in: .whitespaces)
        return list.containers.filter { filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) }
    }
}

private struct ContainersFace: View {
    let widget: PlacedWidget, height: CGFloat
    private let data = ContainerData.shared
    var body: some View {
        let running = data.state.value.map { ContainersWidget.shown(widget, $0).count(where: \.isRunning) }, tint: Color = running ?? 0 > 0 ? .blue : .secondary
        Group {
            if widget.size == .wide {
                WideFace(height: height, name: ContainersWidget.title, title: running.map { t("\(number($0)) running", "\(number($0)) در حال اجرا") } ?? ContainersWidget.title, detail: data.state.value?.engine ?? (data.state.problem == .socketMissing ? t("No engine running", "موتوری روشن نیست") : data.state.problem?.title ?? "")) { FaceSymbol(height: height, name: ContainersWidget.symbol, tint: tint) }
            } else { SmallFace(height: height, name: ContainersWidget.title, value: running.map(number) ?? data.state.problem?.title ?? "") { FaceLabel(height: height, symbol: ContainersWidget.symbol, text: running.map(number) ?? "–", tint: tint) } }
        }
        .task { await data.watch() }
    }
}

private struct ContainersCard: View {
    let widget: PlacedWidget
    private let data = ContainerData.shared
    var body: some View {
        WidgetCard(title: ContainersWidget.title, symbol: ContainersWidget.symbol, width: 320) {
            switch data.state {
            case .idle, .loading: CardLoading()
            case .problem(let problem): ProblemView(problem: problem, symbol: ContainersWidget.symbol) { Button(t("Try Again", "تلاش دوباره")) { Task { await data.refresh() } } }
            case .ready(let list):
                let shown = ContainersWidget.shown(widget, list).filter { $0.isRunning || widget.flag("stopped", true) }
                if shown.isEmpty { CardEmpty(symbol: ContainersWidget.symbol, title: t("No containers", "کانتینری نیست"), advice: t("\(list.engine) is running, but has nothing to show.", "\(list.engine) در حال اجراست ولی چیزی برای نمایش ندارد.")) }
                CardList(items: shown, limit: 6, rowHeight: 44) { item in
                    HStack(spacing: 8) {
                        Circle().fill(item.isRunning ? .green : .gray).frame(width: 8, height: 8).accessibilityLabel(item.isRunning ? t("Running", "در حال اجرا") : t("Stopped", "متوقف"))
                        RowText(title: item.name, detail: item.image)
                        Spacer(minLength: 4)
                        ForEach(item.ports.prefix(2), id: \.self) { port in
                            Button { if let url = URL(string: "http://localhost:\(port)") { NSWorkspace.shared.open(url) } } label: { Text(verbatim: ":\(port)").font(.caption.monospaced()).leftToRight() }.buttonStyle(.link).help(t("Open in Browser", "باز کردن در مرورگر"))
                        }
                    }
                }
                Text(t("From \(list.engine). Makista only reads.", "از \(list.engine). مکیستا فقط می‌خواند.")).font(.caption).foregroundStyle(.secondary)
            }
        }
        .task { await data.watch() }
    }
}

// MARK: - Simulators

enum SimulatorsWidget: DockWidget {
    static let id = "simulators"
    static var title: String { t("Simulators", "شبیه‌سازها") }
    static let symbol = "iphone"
    static let group = DockWidgetGroup.developer
    static var options: [WidgetOption] { [.toggle("running", t("Only the running ones in the card", "فقط روشن‌ها در کارت"), false), .toggle("opens", t("Open the Simulator app after starting one", "پس از روشن کردن، برنامهٔ Simulator باز شود"), true)] }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { SimulatorsFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { SimulatorsCard(widget: widget) }
}

private struct SimulatorsFace: View {
    let widget: PlacedWidget, height: CGFloat
    private let data = SimulatorData.shared
    var body: some View {
        let running = data.state.value?.filter(\.isRunning), tint: Color = running?.isEmpty == false ? .blue : .secondary
        Group {
            if widget.size == .wide {
                WideFace(height: height, name: SimulatorsWidget.title, title: running.map { $0.count == 1 ? $0[0].name : $0.isEmpty ? t("None running", "هیچ‌کدام روشن نیست") : t("\(number($0.count)) running", "\(number($0.count)) روشن") } ?? SimulatorsWidget.title,
                         detail: running?.count == 1 ? running?.first?.system ?? "" : data.state.problem?.title ?? data.state.value.map { t("\(number($0.count)) available", "\(number($0.count)) موجود") } ?? "") { FaceSymbol(height: height, name: SimulatorsWidget.symbol, tint: tint) }
            } else { SmallFace(height: height, name: SimulatorsWidget.title, value: running.map { number($0.count) } ?? "") { FaceLabel(height: height, symbol: SimulatorsWidget.symbol, text: running.map { number($0.count) } ?? "–", tint: tint) } }
        }
        .task { await data.watch() }
    }
}

private struct SimulatorsCard: View {
    let widget: PlacedWidget
    private let data = SimulatorData.shared
    @State private var search = ""
    var body: some View {
        WidgetCard(title: SimulatorsWidget.title, symbol: SimulatorsWidget.symbol, width: 320) {
            switch data.state {
            case .idle, .loading: CardLoading()
            case .problem(let problem): ProblemView(problem: problem, symbol: SimulatorsWidget.symbol)
            case .ready(let all):
                let pool = all.filter { $0.isRunning || $0.isBusy || !widget.flag("running", false) }, shown = pool.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.system.localizedCaseInsensitiveContains(search) }
                if pool.count > 6 { TextField(t("Search", "جستجو"), text: $search, prompt: Text(t("Search", "جستجو"))).textFieldStyle(.roundedBorder).fromLeadingEdge() }
                if shown.isEmpty { CardEmpty(symbol: SimulatorsWidget.symbol, title: search.isEmpty ? t("None running", "هیچ‌کدام روشن نیست") : t("Nothing found", "چیزی پیدا نشد"), advice: all.isEmpty ? t("Add simulators in Xcode, under Window, Devices and Simulators.", "در Xcode، منوی Window، بخش Devices and Simulators، شبیه‌ساز اضافه کنید.") : "") }
                CardList(items: shown.sorted { ($0.isRunning ? 0 : 1) < ($1.isRunning ? 0 : 1) }, limit: 6) { item in
                    HStack(spacing: 8) {
                        Image(systemName: item.name.contains("iPad") ? "ipad" : item.name.contains("Watch") ? "applewatch" : item.name.contains("TV") ? "appletv" : "iphone").foregroundStyle(item.isRunning ? .blue : .secondary).frame(width: 22)
                        RowText(title: item.name, detail: item.system)
                        Spacer(minLength: 4)
                        if item.isBusy { ProgressView().controlSize(.small) }
                        else if item.isRunning { Button(t("Stop", "خاموش")) { Task { await data.stop(item) } }.controlSize(.small) }
                        else { Button(t("Start", "روشن")) { Task { await data.start(item); if widget.flag("opens", true), data.actionProblem == nil { openApp() } } }.controlSize(.small) }
                    }
                }
                if let problem = data.actionProblem { Text(problem.title + " " + problem.advice).font(.caption).foregroundStyle(.orange).lineLimit(3) }
            }
        }
        .task { await data.watch() }
    }
    private func openApp() {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iphonesimulator") { NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) }
    }
}

// MARK: - AI Usage

enum AIUsageWidget: DockWidget {
    static let id = "aiUsage"
    static var title: String { t("AI Usage", "مصرف هوش مصنوعی") }
    static let symbol = "gauge.with.dots.needle.50percent"
    static let group = DockWidgetGroup.developer
    static var options: [WidgetOption] {
        [.choice("tool", t("Tool", "ابزار"), [("", t("The one closest to its limit", "نزدیک‌ترین به سقف"))] + CodingTool.allCases.map { ($0.rawValue, $0.name) }),
         .choice("window", t("Limit", "سقف"), [("highest", t("The fullest", "پرترین")), ("short", t("The short one", "سقف کوتاه‌مدت")), ("long", t("The long one", "سقف بلندمدت"))]),
         .toggle("left", t("Show what is left instead", "به‌جایش باقی‌مانده را نشان بده"), false), .toggle("quiet", t("Tools without figures in the card", "ابزارهای بی‌عدد در کارت"), true)]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { AIUsageFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { AIUsageCard(widget: widget) }

    static func shown(_ widget: PlacedWidget, _ now: Date) -> (tool: CodingTool, window: UsageWindow, used: Double)? {
        let data = AIUsageData.shared, only = CodingTool(rawValue: widget.value("tool", ""))
        let all = data.shown.filter { only == nil || $0 == only }.compactMap { tool -> (tool: CodingTool, window: UsageWindow, used: Double)? in
            guard case .ready(let usage) = data.tools[tool] else { return nil }
            let windows = usage.windows.compactMap { w in w.used(at: now).map { (window: w, used: $0) } }
            let pick = switch widget.value("window", "highest") {
            case "short": windows.min { $0.window.minutes < $1.window.minutes }
            case "long": windows.max { $0.window.minutes < $1.window.minutes }
            default: windows.max { $0.used < $1.used }
            }
            return pick.map { (tool, $0.window, $0.used) }
        }
        return all.max { $0.used < $1.used }
    }
    static func resets(_ date: Date, _ now: Date) -> String {
        let (figure, unit) = WidgetDates.ahead(date.timeIntervalSince(now))
        return t("resets in \(figure) \(unit)", "\(figure) \(unit) تا شروع دوباره")
    }
}

private struct AIUsageFace: View {
    let widget: PlacedWidget, height: CGFloat
    private let data = AIUsageData.shared
    var body: some View {
        Ticking(every: 60) { now in
            let shown = AIUsageWidget.shown(widget, now), high = shown.map { data.isHigh($0.window, at: now) } ?? false
            let share = shown.map { (widget.flag("left", false) ? 100 - $0.used : $0.used) / 100 }
            if widget.size == .wide {
                WideFace(height: height, name: AIUsageWidget.title, title: shown.map(\.tool.name) ?? AIUsageWidget.title, detail: shown.map { s in s.window.resets.map { AIUsageWidget.resets($0, now) } ?? s.window.title } ?? t("No limits to show", "سقفی برای نمایش نیست")) {
                    FaceRing(height: height, share: share, tint: high ? .red : .accentColor, diameter: 0.66) { RingText(height: height * 0.85, text: share.map(percent) ?? "–") }
                }
            } else {
                SmallFace(height: height, name: AIUsageWidget.title, value: [shown?.tool.name, share.map(percent)].compactMap { $0 }.joined(separator: ", ")) {
                    if share == nil { FaceSymbol(height: height, name: AIUsageWidget.symbol) } else { FaceRing(height: height, share: share, tint: high ? .red : .accentColor, diameter: 0.8) { RingText(height: height, text: share.map(percent) ?? "–") } }
                }
            }
        }
        .task { await data.watch() }
    }
}

private struct AIUsageCard: View {
    let widget: PlacedWidget
    private let data = AIUsageData.shared
    @State private var showsSetup = false
    @State private var setupError: String?
    var body: some View {
        WidgetCard(title: AIUsageWidget.title, symbol: AIUsageWidget.symbol, width: 330) {
            if data.tools.isEmpty { CardLoading() }
            Ticking(every: 60) { now in
                ForEach(data.shown) { tool in
                    if let state = data.tools[tool] {
                        if case .ready(let usage) = state { ready(tool, usage, now) }
                        else if state != .notInstalled, widget.flag("quiet", true) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tool.name).font(.callout.weight(.medium))
                                Text(state.text(tool)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                            if tool == .claudeCode, state == .needsStatusLine { setup }
                        }
                    }
                }
            }
            if !data.tools.isEmpty, data.tools.values.allSatisfy({ $0 == .notInstalled }) {
                CardEmpty(symbol: AIUsageWidget.symbol, title: t("No coding tools found", "ابزاری پیدا نشد"), advice: t("Makista looks for \(CodingTool.allCases.map(\.name).joined(separator: ", ")) on this Mac.", "مکیستا روی این مک دنبال \(CodingTool.allCases.map(\.name).joined(separator: "، ")) می‌گردد."))
            }
        } accessory: { IconButton(symbol: "arrow.clockwise", label: t("Refresh", "تازه کردن")) { Task { await data.refresh() } } }
        .task { await data.watch() }
    }

    private func ready(_ tool: CodingTool, _ usage: ToolUsage, _ now: Date) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(tool.name).font(.callout.weight(.semibold))
                Spacer()
                Text(t("measured \(WidgetDates.ago(usage.measured, now: now))", "اندازه‌گیری \(WidgetDates.ago(usage.measured, now: now))")).font(.caption2).foregroundStyle(.secondary)
            }
            ForEach(usage.windows) { window in
                let used = window.used(at: now), left = widget.flag("left", false)
                HStack {
                    Text(window.title)
                    Spacer()
                    if let resets = window.resets, resets > now { Text(AIUsageWidget.resets(resets, now)).foregroundStyle(.secondary) }
                    Text(used.map { percent((left ? 100 - $0 : $0) / 100) } ?? t("Started again", "از نو شروع شد")).monospacedDigit().fontWeight(.medium)
                }
                .font(.caption)
                CardBar(share: (left ? 100 - (used ?? 0) : used ?? 0) / 100, tint: data.isHigh(window, at: now) ? .red : .accentColor)
            }
        }
    }

    @ViewBuilder private var setup: some View {
        if showsSetup {
            VStack(alignment: .leading, spacing: 6) {
                Text(t("Makista put a small script in its own folder. It saves only the usage limits. Ask Claude Code to use it as your status line, with this text:", "مکیستا اسکریپت کوچکی در پوشهٔ خودش گذاشت که فقط سقف مصرف را ذخیره می‌کند. با این متن از Claude Code بخواهید آن را خط وضعیت شما کند:")).fixedSize(horizontal: false, vertical: true)
                Text(verbatim: request).font(.caption.monospaced()).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).padding(8).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8)).leftToRight()
                CopyButton(text: request, label: t("Copy Text", "کپی متن")).controlSize(.small)
            }
            .font(.caption)
        } else {
            Button(t("Set Up Claude Code…", "راه‌اندازی Claude Code…")) {
                do { try ClaudeUsage.installScript(); showsSetup = true; setupError = nil } catch { setupError = error.localizedDescription }
            }
            .controlSize(.small)
            if let setupError { Text(setupError).font(.caption).foregroundStyle(.orange) }
        }
    }
    /// Read by Claude Code, so it stays in English. An existing status line is kept.
    private var request: String {
        let script = ClaudeUsage.script.path(percentEncoded: false)
        return "Set my Claude Code status line command in ~/.claude/settings.json to run \"\(script)\". If I already have a status line, keep it: run \"\(script)\" --pass and pipe it into my existing command."
    }
}
