import MakistaKit
import SceneKit
import SwiftUI

struct GuideSettings: Codable, Equatable {
    var isOn = true
    var moves = true
    var hasToured = false
}

extension GuideSettings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        isOn = c.read(.isOn, isOn); moves = c.read(.moves, moves); hasToured = c.read(.hasToured, hasToured)
    }
}

/// Something Makista says, with what can be done about it.
struct GuideLine {
    let text: String
    var mood = GuideMood.calm
    var actions: [(title: String, run: @MainActor () -> Void)] = []
}

/// What Makista says and when: a tour on the first day, then a few words about the page that is open.
@MainActor @Observable final class Guide {
    static let shared = Guide()
    /// The step of the tour, or nil outside it.
    private(set) var step: Int?
    private(set) var isTalking = true
    private var place = 0
    private var page: Page?

    private var settings: GuideSettings { get { Store.shared.settings.guide } set { Store.shared.settings.guide = newValue } }

    func open(_ new: Page?) {
        guard new != page else { return }
        page = new; place = 0
        if step == nil { isTalking = true }
    }
    func startIfNew() { if settings.isOn, !settings.hasToured, step == nil { startTour() } }
    func startTour() { settings.isOn = true; go(0) }
    func endTour() { step = nil; settings.hasToured = true; place = 0; isTalking = true }
    private func go(_ new: Int) {
        guard tour.indices.contains(new) else { endTour(); return }
        step = new; isTalking = true
        if let page = tour[new].page { Navigation.shared.page = page }
    }
    var isLastStep: Bool { step == tour.count - 1 }
    func next() {
        if let step { go(step + 1); return }
        if !isTalking { isTalking = true; return }
        place += 1
        if place >= lines.count { place = 0; isTalking = false }
    }
    func back() { if let step, step > 0 { go(step - 1) } }
    func hush() { if step != nil { endTour() }; isTalking = false }

    var line: GuideLine? {
        guard isTalking else { return nil }
        if let step { return tour[step].line }
        let all = lines
        return all.isEmpty ? nil : all[min(place, all.count - 1)]
    }
    var hasMore: Bool { step == nil && place + 1 < lines.count }

    // MARK: The tour

    private var tour: [(page: Page?, line: GuideLine)] {
        #if APPSTORE
        let parts: [(page: Page?, line: GuideLine)] = [
            (.dock, GuideLine(text: t("This is my Bar: your apps, folders and \(number(DockWidgets.all.count)) widgets, beside the Mac’s own Dock. Turn it on with the switch above.",
                                      "این نوار من است: برنامه‌ها، پوشه‌ها و \(number(DockWidgets.all.count)) ابزارک، کنار داک خود مک. با کلید بالا روشنش کن."), mood: .pointing))]
        #else
        let parts: [(page: Page?, line: GuideLine)] = [
            (nil, GuideLine(text: t("Which language shall we speak?", "به چه زبانی حرف بزنیم؟"), mood: .thinking, actions: [
                ("فارسی", { Store.shared.settings.language = .persian }), ("English", { Store.shared.settings.language = .english })])),
            (.trackpad, Permission.shared.granted
               ? GuideLine(text: t("Hold your key and slide one finger along the right edge of the trackpad. Hear that? That’s the volume.",
                                   "کلیدت را نگه دار و یک انگشت را روی لبهٔ راست ترک‌پد بالا و پایین ببر. صدا کم و زیاد می‌شود!"), mood: .pointing)
               : GuideLine(text: t("The trackpad needs one permission from macOS. The box above says how to give it. Take your time; everything else works without it.",
                                   "ترک‌پد یک مجوز از مک می‌خواهد. کادر بالای صفحه راهش را می‌گوید. عجله نکن؛ بقیهٔ چیزها بدون آن هم کار می‌کنند."), mood: .pointing,
                           actions: [(t("Open System Settings", "باز کردن تنظیمات سیستم"), { Permission.shared.openSettings() })])),
            (.dock, GuideLine(text: t("This is my own \(Bar.en), with 49 widgets. Turn it on with the switch above. Your Mac’s Dock stays until you say so.",
                                      "این \(Bar.fa) خود من است، با ۴۹ ابزارک. با کلید بالا روشنش کن. داک مک تا وقتی نخواهی سر جایش می‌ماند."), mood: .pointing))]
        #endif
        return [(nil, GuideLine(text: t("Hello! I’m Makista. I live down here and show you around. It takes a minute.",
                                 "سلام! من مکیستام. همین پایین زندگی می‌کنم و همه‌جا را نشانت می‌دهم. یک دقیقه بیشتر طول نمی‌کشد."), mood: .happy))] + parts + [
         (.island, GuideLine(text: t("The Island sits at the top of the screen: timers, notes, a shelf for files. Rest the pointer on it and it opens.",
                                     "جزیره بالای صفحه می‌نشیند: تایمر، یادداشت و قفسه‌ای برای فایل‌ها. نشانگر را رویش نگه دار تا باز شود."), mood: .pointing)),
         (.sources, GuideLine(text: t("Here you decide what I may read, such as your calendar or music. I only look where you let me.",
                                      "این‌جا تو می‌گویی چه چیزهایی را بخوانم، مثل تقویم یا موسیقی. فقط جایی را نگاه می‌کنم که اجازه بدهی."), mood: .calm)),
         (nil, GuideLine(text: t("That’s all! Click me on any page for a tip. If you’d rather be alone, General has a switch for me.",
                                 "تمام شد! در هر صفحه روی من کلیک کن تا نکته‌ای بگویم. اگر خواستی تنها باشی، کلیدم در صفحهٔ «عمومی» است."), mood: .happy))]
    }

    // MARK: Tips

    private var lines: [GuideLine] {
        let all = Store.shared.settings
        switch page ?? Page.first {
        #if !APPSTORE
        case .trackpad:
            var out: [GuideLine] = []
            if !Permission.shared.granted {
                out.append(GuideLine(text: t("I can’t feel your key yet. macOS needs to allow me first.", "هنوز کلیدت را حس نمی‌کنم. اول باید مک به من اجازه بدهد."), mood: .thinking,
                                     actions: [(t("Open System Settings", "باز کردن تنظیمات سیستم"), { Permission.shared.openSettings() })]))
            } else if !all.trackpad.enabled {
                out.append(GuideLine(text: t("The trackpad is resting. Turn it on above and it becomes a control pad while you hold your key.", "ترک‌پد الان خاموش است. از بالا روشنش کن تا با نگه داشتن کلید، پد کنترل شود."),
                                     actions: [(t("Turn It On", "روشنش کن"), { Store.shared.settings.trackpad.enabled = true })]))
            }
            out.append(GuideLine(text: t("Click any part of the pad to change what it does.", "روی هر بخش پد کلیک کن تا کارش را عوض کنی."), mood: .pointing))
            out.append(GuideLine(text: t("In Shapes you can teach me a drawing: draw it three times, and I’ll do your bidding when I see it again.", "در «شکل‌ها» می‌توانی نقاشی یادم بدهی: سه بار بکش، بعد هر وقت ببینمش کارت را انجام می‌دهم.")))
            out.append(GuideLine(text: t("Every app can have its own pad. The menu beside Layout has 42 ready ones.", "هر برنامه می‌تواند پد خودش را داشته باشد. منوی کنار «چیدمان» ۴۲ قالب آماده دارد.")))
            return out
        #endif
        case .dock:
            var out: [GuideLine] = []
            if !all.dock.enabled {
                out.append(GuideLine(text: t("Shall I put my \(Bar.en) on the screen? You can take it away again any time.", "\(Bar.fa)م را روی صفحه بگذارم؟ هر وقت بخواهی برش می‌دارم."),
                                     actions: [(t("Turn It On", "روشنش کن"), { Store.shared.settings.dock.enabled = true })]))
            }
            out.append(GuideLine(text: t("Press and hold a widget to open its card. A click does its quick job.", "ابزارک را فشار بده و نگه دار تا کارتش باز شود. یک کلیک کار سریعش را انجام می‌دهد."), mood: .pointing))
            #if !APPSTORE
            out.append(GuideLine(text: t("Widgets has five ready sets, if you don’t know where to begin.", "اگر نمی‌دانی از کجا شروع کنی، «ابزارک‌ها» پنج مجموعهٔ آماده دارد.")))
            #else
            out.append(GuideLine(text: t("Widgets has four ready sets, if you don’t know where to begin.", "اگر نمی‌دانی از کجا شروع کنی، «ابزارک‌ها» چهار مجموعهٔ آماده دارد.")))
            #endif
            out.append(GuideLine(text: t("Work and home can have a \(Bar.en) each: that’s what Profiles are for.", "کار و خانه می‌توانند هرکدام \(Bar.fa) خودشان را داشته باشند؛ «نمایه‌ها» برای همین است.")))
            return out
        case .island:
            var out: [GuideLine] = []
            if !all.island.enabled {
                out.append(GuideLine(text: t("The Island isn’t out yet. Shall I bring it up?", "جزیره هنوز بیرون نیامده. بیاورمش؟"),
                                     actions: [(t("Turn It On", "روشنش کن"), { Store.shared.settings.island.enabled = true })]))
            }
            out.append(GuideLine(text: t("Drag a file onto the Island and it waits there on the shelf.", "فایلی را روی جزیره بکش تا همان‌جا در قفسه منتظرت بماند."), mood: .pointing))
            out.append(GuideLine(text: t("Pin it and it stays open while you work.", "سنجاقش کن تا وقتی کار می‌کنی باز بماند.")))
            out.append(GuideLine(text: t("Signs tells you when a microphone or camera is on. Each one has its own switch.", "«نشانه‌ها» خبر می‌دهند که میکروفون یا دوربین روشن است. هرکدام کلید خودش را دارد.")))
            return out
        #if !APPSTORE
        case .windows:
            var out: [GuideLine] = []
            if !Permission.shared.granted {
                out.append(GuideLine(text: t("To move windows I need the same permission as the trackpad.", "برای جابه‌جا کردن پنجره‌ها همان مجوز ترک‌پد را لازم دارم."), mood: .thinking,
                                     actions: [(t("Open System Settings", "باز کردن تنظیمات سیستم"), { Permission.shared.openSettings() })]))
            } else if !all.windows.enabled {
                out.append(GuideLine(text: t("Shall I help you tidy your windows?", "کمکت کنم پنجره‌هایت را مرتب کنی؟"),
                                     actions: [(t("Turn It On", "روشنش کن"), { Store.shared.settings.windows.enabled = true })]))
            }
            out.append(GuideLine(text: t("Drag a window to an edge of the screen and let go. It takes its place by itself.", "پنجره را تا لبهٔ صفحه بکش و رها کن. خودش سر جایش می‌نشیند."), mood: .pointing))
            out.append(GuideLine(text: t("Place your windows as you like them, then save them as a layout. One key brings them all back.", "پنجره‌ها را همان‌طور که دوست داری بچین و چیدمان را ذخیره کن. یک کلید همه را برمی‌گرداند.")))
            return out
        case .menuBar:
            var out: [GuideLine] = []
            if !all.menuBar.enabled {
                out.append(GuideLine(text: t("Shall I put a few readings up beside the clock?", "چند عدد کنار ساعت بگذارم؟"),
                                     actions: [(t("Turn It On", "روشنش کن"), { Store.shared.settings.menuBar.enabled = true })]))
            }
            out.append(GuideLine(text: t("Combine a few and they share one place.", "چندتا را با هم ترکیب کن تا یک جا بگیرند."), mood: .pointing))
            return out
        #endif
        case .sources:
            return [GuideLine(text: t("Everything that needs an answer from you is off until you turn it on here.", "هرچه اجازهٔ تو را بخواهد خاموش است تا این‌جا روشنش کنی.")),
                    GuideLine(text: t("Copies marked as private, like passwords, are never kept.", "کپی‌هایی که خصوصی علامت خورده‌اند، مثل رمزها، هیچ‌وقت نگه داشته نمی‌شوند."), mood: .thinking)]
        case .general:
            return [GuideLine(text: t("Want to see everything again? I’d love to show you around.", "می‌خواهی دوباره همه‌جا را ببینی؟ خوشحال می‌شوم نشانت بدهم."), mood: .happy,
                              actions: [(t("Start the Tour", "شروع گشت"), { Guide.shared.startTour() })])]
        case .about:
            #if !APPSTORE
            return [GuideLine(text: t("That’s me! Nothing you do here is sent anywhere.", "این منم! هیچ کاری که این‌جا می‌کنی جایی فرستاده نمی‌شود."), mood: .happy)]
            #else
            return [GuideLine(text: t("That’s me! What you keep here stays on this Mac.", "این منم! هرچه این‌جا نگه داری روی همین مک می‌ماند."), mood: .happy)]
            #endif
        }
    }
}

/// Makista at the foot of the sidebar, with what it has to say above it.
struct GuideCorner: View {
    private let guide = Guide.shared
    private var settings: GuideSettings { Store.shared.settings.guide }

    var body: some View {
        VStack(spacing: 2) {
            if let line = guide.line { bubble(line).transition(.scale(scale: 0.92, anchor: .bottom).combined(with: .opacity)) }
            GuideFigureView(mood: guide.line?.mood ?? .calm, moves: settings.moves, words: guide.line?.text ?? "")
                .frame(height: 104)
                .contentShape(.rect)
                .onTapGesture { guide.next() }
                .accessibilityElement().accessibilityAddTraits(.isButton)
                .accessibilityLabel(t("Makista, your guide", "مکیستا، راهنمای شما")).accessibilityHint(t("Says another tip", "نکته‌ای دیگر می‌گوید"))
                .accessibilityAction { guide.next() }
                .help(t("Click me for a tip", "برای یک نکته روی من کلیک کن"))
        }
        .padding(.horizontal, 10).padding(.bottom, 6)
        .animation(.snappy(duration: 0.25), value: guide.line?.text)
        .onChange(of: Navigation.shared.page, initial: true) { _, page in guide.open(page) }
        .onAppear { guide.startIfNew() }
    }

    private func bubble(_ line: GuideLine) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(line.text).font(.callout).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            ForEach(line.actions.indices, id: \.self) { i in
                Button { line.actions[i].run() } label: { Text(line.actions[i].title).frame(maxWidth: .infinity) }.controlSize(.small)
            }
            HStack(spacing: 6) {
                if let step = guide.step {
                    if step > 0 { Button(t("Back", "قبلی")) { guide.back() }.buttonStyle(.borderless) }
                    Spacer(minLength: 0)
                    if !guide.isLastStep { Button(t("Skip", "رد کردن")) { guide.endTour() }.buttonStyle(.borderless).foregroundStyle(.secondary) }
                    Button(guide.isLastStep ? t("Done", "تمام") : t("Next", "بعدی")) { guide.next() }.buttonStyle(.borderedProminent)
                } else {
                    if guide.hasMore { Button(t("Another", "یکی دیگر")) { guide.next() }.buttonStyle(.borderless) }
                    Spacer(minLength: 0)
                    Button(t("Close", "بستن"), systemImage: "xmark") { guide.hush() }.labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.secondary)
                }
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(.quaternary.opacity(0.7), in: .rect(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .bottom) { Tail().fill(.quaternary.opacity(0.7)).frame(width: 16, height: 8).offset(y: 8) }
        .padding(.bottom, 8)
    }

    private struct Tail: Shape {
        func path(in r: CGRect) -> Path { Path { p in p.move(to: r.origin); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY)); p.closeSubpath() } }
    }
}

/// The figure itself. It moves only while its window can be seen, and dozes off when nothing happens for a while.
struct GuideFigureView: NSViewRepresentable {
    let mood: GuideMood
    let moves: Bool
    /// A change of words is a reason to move, even in the same mood.
    let words: String

    func makeNSView(context: Context) -> GuideStage { GuideStage() }
    func updateNSView(_ view: GuideStage, context: Context) { view.show(mood, moves: moves && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, words: words) }
    static func dismantleNSView(_ view: GuideStage, coordinator: ()) { view.end() }
}

final class GuideStage: SCNView {
    private let figure = GuideFigure()
    private var living: Task<Void, Never>?
    private var moves = true
    private var words: String?
    private var lastMouse = CGPoint.zero
    private var quiet = 0.0

    init() {
        super.init(frame: .zero, options: nil)
        scene = figure.scene
        pointOfView = figure.scene.rootNode.childNode(withName: "camera", recursively: false)
        backgroundColor = .clear
        antialiasingMode = .multisampling4X
        preferredFramesPerSecond = 30
        allowsCameraControl = false
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }
    // Clicks belong to the SwiftUI view around it.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ mood: GuideMood, moves: Bool, words: String) {
        self.moves = moves
        guard words != self.words else { return }
        let isFirst = self.words == nil
        self.words = words
        quiet = 0
        if figure.mood == mood, mood != .calm { figure.set(.calm, still: true) }
        figure.set(mood, still: !moves)
        if moves, !isFirst, mood == .calm { figure.hop() }
        live()
    }

    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); window == nil ? end() : live() }
    func end() { living?.cancel(); living = nil }

    /// Four looks a second at where the pointer is; the drawing itself happens only when something moves.
    private func live() {
        guard living == nil, window != nil else { return }
        living = Task { [weak self] in
            var beat = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250), tolerance: .milliseconds(60))
                guard let self, !Task.isCancelled else { return }
                guard moves, let window, window.occlusionState.contains(.visible) else { continue }
                beat += 1
                let mouse = NSEvent.mouseLocation, moved = hypot(mouse.x - lastMouse.x, mouse.y - lastMouse.y) > 4
                quiet = moved ? 0 : quiet + 0.25
                if figure.mood == .asleep { if moved { figure.set(.calm); figure.hop() } else if beat % 24 == 0 { figure.breathe() }; lastMouse = mouse; continue }
                if quiet > 45 { figure.look(0, 0); figure.set(.asleep); continue }
                if moved {
                    lastMouse = mouse
                    let me = window.convertPoint(toScreen: convert(CGPoint(x: bounds.midX, y: bounds.midY), to: nil))
                    figure.look((mouse.x - me.x) / 500, (mouse.y - me.y) / 400)
                }
                if beat % 17 == 0 || beat % 41 == 0 { figure.blink() } else if beat % 23 == 0 { figure.breathe() }
                // What it had to show is over; back to simply being there.
                if quiet > 6, figure.mood != .calm { figure.set(.calm) }
            }
        }
    }
}
