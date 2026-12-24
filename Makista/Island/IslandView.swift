import AppKit
import MakistaKit
import SwiftUI

/// The pill's outline: joined to the top edge with small curves, or a rounded shape of its own.
struct IslandShape: Shape {
    var corner: CGFloat
    var isAttached: Bool
    var animatableData: CGFloat { get { corner } set { corner = newValue } }

    func path(in rect: CGRect) -> Path {
        let r = max(0, min(corner, rect.height / 2, rect.width / 2))
        guard isAttached else { return Path(roundedRect: rect, cornerRadius: r, style: .continuous) }
        let f = min(IslandMetrics.flare, rect.height / 3)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX - f, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY + f), control: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.maxY), control: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY - r), control: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + f))
        p.addQuadCurve(to: CGPoint(x: rect.maxX + f, y: rect.minY), control: CGPoint(x: rect.maxX, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

struct IslandRoot: View {
    let place: IslandPlace
    private var controller: IslandController { .shared }

    var body: some View {
        let settings = controller.settings, metrics = place.metrics, size = place.isOpen ? metrics.open : place.size.total
        let language = Store.shared.settings.language
        let shape = IslandShape(corner: place.isOpen ? settings.corner : metrics.isAttached ? min(12, size.height / 2) : size.height / 2, isAttached: metrics.isAttached)
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                if place.isOpen {
                    IslandOpenView(place: place).frame(width: metrics.open.width, height: metrics.open.height).transition(.opacity)
                } else {
                    IslandPill(face: place.face, size: place.size, height: metrics.pillHeight).transition(.opacity)
                        // For VoiceOver and other tools that press rather than point.
                        .accessibilityAction { if !place.isPreview { controller.open(on: place.display) } }
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(shape)
            .background { surface(shape, settings) }
            .contentShape(shape)
            .onTapGesture { if !place.isOpen, !place.isPreview { controller.pillClicked(place.display) } }
            .padding(.top, metrics.gap)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.layoutDirection, language.direction)
        .environment(\.locale, language.locale)
        .environment(\.controlActiveState, .key)
        .islandLook(settings.look)
    }

    @ViewBuilder private func surface(_ shape: IslandShape, _ settings: IslandSettings) -> some View {
        if settings.idle == .hidden, place.face.isQuiet, !place.isOpen, place.metrics.notch == nil, !place.isPreview {
            // Not quite clear, or the pointer would go through it.
            shape.fill(.black.opacity(0.01))
        } else if settings.look == .glass, place.metrics.notch == nil {
            let corner = shape.corner
            // The upper corners lie beyond the screen's edge.
            Color.clear.glass(corner).padding(.top, shape.isAttached ? -corner : 0)
        } else {
            shape.fill(.black)
                .overlay { if place.isOpen { shape.stroke(.white.opacity(0.08), lineWidth: 1) } }
                .shadow(color: .black.opacity(place.isOpen ? 0.35 : 0), radius: 10, y: 4)
        }
    }
}

extension View {
    /// Black is dark in every appearance; glass follows the Mac's.
    @ViewBuilder func islandLook(_ look: IslandLook) -> some View {
        if look == .black { environment(\.colorScheme, .dark) } else { self }
    }
}

// MARK: Closed

struct IslandPill: View {
    let face: IslandFace
    let size: IslandSize
    let height: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 4) { leading; dots }
                Spacer(minLength: 0)
                HStack(spacing: 6) { trailing }
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10)
            .frame(width: size.width, height: height)
            if let speech = face.speech {
                HStack(spacing: 8) {
                    GuideFigureView(mood: speech.mood, moves: Store.shared.settings.guide.moves, words: speech.words).frame(width: 72, height: 66)
                    Text(speech.words).font(.system(size: 13, weight: .medium)).lineLimit(3).minimumScaleFactor(0.85).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 12).padding(.bottom, 6).frame(width: size.width, height: size.line, alignment: .top)
                .transition(.move(edge: .top).combined(with: .opacity))
            } else if let line = face.line, size.line > 0 {
                Text(islandLine(line)).font(.system(size: 12, weight: .medium)).lineLimit(1).padding(.horizontal, 14).frame(width: size.width, height: size.line, alignment: .top)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(t("Makista Island", "جزیرهٔ مکیستا"))
        .accessibilityValue(spoken)
        .accessibilityAddTraits(.isButton)
    }

    private var dots: some View {
        HStack(spacing: 4) { ForEach(face.dots) { Circle().fill($0.tint.color).frame(width: 6, height: 6) } }
    }

    @ViewBuilder private var leading: some View {
        if let notice = face.notice {
            Image(systemName: notice.symbol).foregroundStyle(notice.tint.color).frame(width: 18).contentTransition(.symbolEffect(.replace))
        } else if let main = face.main {
            switch main {
            case .timer(let timer): IslandTimerRing(timer: timer, width: 2.5).frame(width: 15, height: 15)
            case .event(let event): RoundedRectangle(cornerRadius: 2).fill(Color(islandHex: event.color)).frame(width: 4, height: 14)
            case .download: Image(systemName: "arrow.down.circle.fill").foregroundStyle(.blue)
            case .media: IslandArtwork(size: 18, corner: 4)
            case .charging: Image(systemName: "bolt.fill").foregroundStyle(.green)
            }
        }
    }

    @ViewBuilder private var trailing: some View {
        if let notice = face.notice {
            if let level = notice.level {
                IslandBar(value: level).frame(width: 52, height: 5)
                Text(percent(level)).monospacedDigit().frame(width: 38, alignment: .trailing)
            } else { Text(notice.short).lineLimit(1) }
        } else if let main = face.main {
            if let second = face.second { Image(systemName: second.kind.symbol).font(.system(size: 11)).foregroundStyle(.secondary) }
            switch main {
            case .timer(let timer): IslandTimerText(timer: timer).monospacedDigit()
            case .event(let event): IslandEventCountdown(event: event)
            case .download(let item):
                if let progress = item.progress { Text(percent(progress)).monospacedDigit() } else { Image(systemName: "ellipsis") }
            case .media(let track):
                if face.showsMediaTitle, !track.title.isEmpty { Text(track.title).lineLimit(1) } else { Image(systemName: "waveform").foregroundStyle(.secondary) }
            case .charging(let charge): Text(percent(charge)).monospacedDigit()
            }
        }
    }

    private var spoken: String {
        if let notice = face.notice { return notice.sentence }
        var parts: [String] = []
        switch face.main {
        case .timer(let timer): parts.append(t("Timer, \(IslandDates.clock(timer.remaining(at: .now))) left", "تایمر، \(IslandDates.clock(timer.remaining(at: .now))) مانده"))
        case .event(let event): parts.append(t("Next: \(event.title)", "بعدی: \(event.title)"))
        case .download(let item): parts.append(t("Downloading \(item.name)", "در حال دانلود \(item.name)"))
        case .media(let track): parts.append(t("Playing \(track.title)", "در حال پخش \(track.title)"))
        case .charging(let charge): parts.append(t("Charging, \(percent(charge))", "در حال شارژ، \(percent(charge))"))
        case nil: break
        }
        parts += face.dots.map { $0.sign.title }
        return parts.isEmpty ? t("Nothing going on", "خبری نیست") : parts.joined(separator: t(", ", "، "))
    }
}

/// Fills as time passes. Drawn once a second, and only while it runs.
struct IslandTimerRing: View {
    let timer: RunningTimer
    var width: CGFloat = 3
    var body: some View {
        TimelineView(.periodic(from: .now, by: timer.isPaused || timer.hasRung ? 3600 : 1)) { context in
            // From the top and clockwise in every language; right to left would mirror the quarter turn.
            ZStack {
                Circle().stroke(.primary.opacity(0.2), lineWidth: width)
                Circle().trim(from: 0, to: min(1, max(0.001, timer.progress(at: context.date))))
                    .stroke(timer.isPaused ? Color.secondary : .orange, style: StrokeStyle(lineWidth: width, lineCap: .round)).rotationEffect(.degrees(-90))
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .padding(width / 2)
        .accessibilityHidden(true)
    }
}
struct IslandTimerText: View {
    let timer: RunningTimer
    var body: some View {
        TimelineView(.periodic(from: .now, by: timer.isPaused || timer.hasRung ? 3600 : 1)) { Text(IslandDates.clock(timer.remaining(at: $0.date))) }
    }
}
struct IslandEventCountdown: View {
    let event: UpcomingEvent
    var body: some View {
        TimelineView(.everyMinute) { context in
            let minutes = Int((event.start.timeIntervalSince(context.date) / 60).rounded(.up))
            Text(minutes > 0 ? IslandDates.minutes(minutes) : t("Now", "الان"))
        }
    }
}

struct IslandBar: View {
    var value: Double
    var tint: Color = .primary
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.18))
                if value > 0 { Capsule().fill(tint).frame(width: max(g.size.height, g.size.width * min(1, value))) }
            }
        }
        .accessibilityHidden(true)
    }
}

struct IslandArtwork: View {
    let size: CGFloat
    let corner: CGFloat
    var body: some View {
        Group {
            if let image = NowPlayingData.shared.artwork { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
            else { Image(systemName: "music.note").font(.system(size: size * 0.42)).foregroundStyle(.secondary).frame(width: size, height: size).background(.primary.opacity(0.12)) }
        }
        .frame(width: size, height: size).clipShape(.rect(cornerRadius: corner, style: .continuous))
        .accessibilityHidden(true)
    }
}

extension Color {
    init(islandHex hex: String) {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0x8E8E93
        self.init(.sRGB, red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
    init(_ color: SharedColor) { self.init(.sRGB, red: color.red, green: color.green, blue: color.blue) }
}

// MARK: Open

struct IslandOpenView: View {
    let place: IslandPlace
    private var controller: IslandController { .shared }

    var body: some View {
        // The preview always shows the first app, so looking at Settings doesn't move the real Island.
        let model = controller.model, settings = controller.settings, app = place.isPreview ? settings.firstApp : model.app
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(app.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Spacer(minLength: place.metrics.notch ?? 0)
                Button { controller.togglePin() } label: { Image(systemName: model.pinned ? "pin.fill" : "pin") }
                    .help(model.pinned ? t("Let it close", "اجازهٔ بسته شدن") : t("Keep it open", "باز نگه داشتن"))
                    .accessibilityLabel(t("Keep the Island open", "جزیره باز بماند")).accessibilityAddTraits(model.pinned ? .isSelected : [])
                Button { controller.openSettings() } label: { Image(systemName: "gearshape") }
                    .help(t("Settings", "تنظیمات")).accessibilityLabel(t("Settings", "تنظیمات"))
            }
            .buttonStyle(IslandIconStyle())
            .padding(.horizontal, 16)
            .frame(height: max(place.metrics.pillHeight, 26))
            .padding(.top, 2)
            IslandAppView(app: app, isPreview: place.isPreview)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 16).padding(.vertical, 6)
                .id(app)
            tabs(settings.apps + (place.isPreview ? [] : model.guest.map { [$0] } ?? []), app, model)
        }
        .font(.system(size: 13))
    }

    private func tabs(_ apps: [IslandApp], _ shown: IslandApp, _ model: IslandModel) -> some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(apps) { app in
                        Button { if model.app != app { model.app = app; Haptic.tick(controller.settings.haptics) } } label: {
                            Image(systemName: app.symbol).font(.system(size: 13, weight: .medium)).frame(width: 30, height: 26)
                                .foregroundStyle(app == shown ? .primary : .secondary)
                                .background(.primary.opacity(app == shown ? 0.16 : 0), in: .capsule).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).id(app).help(app.title).accessibilityLabel(app.title).accessibilityAddTraits(app == shown ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 12)
                .frame(minWidth: place.metrics.open.width)
            }
            .onAppear { reader.scrollTo(shown) }
            .onChange(of: shown) { _, app in reader.scrollTo(app) }
        }
        .frame(height: IslandMetrics.tabs)
    }
}

struct IslandAppView: View {
    let app: IslandApp
    var isPreview = false
    var body: some View {
        switch app {
        case .home: IslandHome()
        case .nowPlaying: IslandNowPlaying()
        #if !APPSTORE
        case .lyrics: IslandLyrics()
        #endif
        case .timer: IslandTimers()
        case .battery: IslandBattery()
        case .upNext: IslandUpNext()
        case .shelf: IslandShelf()
        case .clipboard: IslandClipboard()
        case .notes: IslandNotes()
        #if !APPSTORE
        case .terminal: if isPreview { onlyThere } else { IslandTerminal() }
        case .usage: IslandUsage()
        #endif
        case .color: IslandColors()
        case .awake: IslandAwake()
        case .mirror: if isPreview { onlyThere } else { IslandMirror() }
        case .downloads: IslandDownloads()
        case .devices: IslandDevices()
        case .stats: IslandStats()
        }
    }
    private var onlyThere: some View {
        IslandEmpty(symbol: app.symbol, title: app.title, advice: t("This one runs only in the Island itself.", "این یکی فقط در خود جزیره اجرا می‌شود."))
    }
}

// MARK: Parts

struct IslandIconStyle: ButtonStyle {
    var size: CGFloat = 26
    func makeBody(configuration: Configuration) -> some View { Look(configuration: configuration, size: size) }
    private struct Look: View {
        let configuration: Configuration
        let size: CGFloat
        @State private var isOver = false
        @Environment(\.isEnabled) private var isEnabled
        var body: some View {
            configuration.label.frame(minWidth: size, minHeight: size)
                .background(.primary.opacity(configuration.isPressed ? 0.24 : isOver && isEnabled ? 0.12 : 0), in: .rect(cornerRadius: 8, style: .continuous))
                .opacity(isEnabled ? 1 : 0.35).contentShape(Rectangle()).onHover { isOver = $0 }
        }
    }
}

struct IslandTextStyle: ButtonStyle {
    var isMain = false
    var padding: CGFloat = 12
    func makeBody(configuration: Configuration) -> some View { Look(configuration: configuration, isMain: isMain, padding: padding) }
    private struct Look: View {
        let configuration: Configuration
        let isMain: Bool
        let padding: CGFloat
        @State private var isOver = false
        @Environment(\.isEnabled) private var isEnabled
        var body: some View {
            configuration.label.font(.system(size: 12, weight: .medium)).lineLimit(1).padding(.horizontal, padding).frame(minHeight: 26)
                .foregroundStyle(isMain ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .background(isMain ? AnyShapeStyle(Color.accentColor.opacity(configuration.isPressed ? 0.7 : 1)) : AnyShapeStyle(.primary.opacity(configuration.isPressed ? 0.28 : isOver ? 0.2 : 0.13)), in: .capsule)
                .opacity(isEnabled ? 1 : 0.4).contentShape(.capsule).onHover { isOver = $0 }
        }
    }
}

/// Puts the cursor in this field when the app was opened by a shortcut that asks for it.
private struct IslandCursor: ViewModifier {
    @FocusState private var isFocused: Bool
    func body(content: Content) -> some View {
        content.focused($isFocused).onAppear {
            let model = IslandController.shared.model
            guard model.wantsCursor else { return }
            // The panel gets the keyboard just after this.
            DispatchQueue.main.async { isFocused = true; model.wantsCursor = false }
        }
    }
}

extension View {
    func islandCursor() -> some View { modifier(IslandCursor()) }
    func islandCard(_ padding: CGFloat = 10) -> some View {
        self.padding(padding).background(.primary.opacity(0.08), in: .rect(cornerRadius: 12, style: .continuous))
    }
    func islandField() -> some View {
        textFieldStyle(.plain).padding(.horizontal, 10).frame(height: 28).background(.primary.opacity(0.1), in: .rect(cornerRadius: 8, style: .continuous))
    }
}

/// A Persian sentence that begins with a Latin name would otherwise be laid out left to right.
@MainActor func islandLine(_ text: String) -> String { t("", "\u{200F}") + text }

/// macOS draws its own switches grey in a panel that isn't the active window, so on and off would look alike.
struct IslandSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 8) {
                configuration.label
                Capsule().fill(configuration.isOn ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.primary.opacity(0.2))).frame(width: 34, height: 20)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) { Circle().fill(.white).padding(2) }
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).animation(.easeOut(duration: 0.15), value: configuration.isOn)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// Says honestly why there is nothing, and what to do.
struct IslandEmpty<Actions: View>: View {
    let symbol: String
    let title: String
    let advice: String
    @ViewBuilder var actions: Actions

    init(symbol: String, title: String, advice: String, @ViewBuilder actions: () -> Actions) {
        self.symbol = symbol; self.title = title; self.advice = advice; self.actions = actions()
    }
    var body: some View {
        VStack(spacing: 7) {
            Image(systemName: symbol).symbolRenderingMode(.monochrome).font(.system(size: 26, weight: .light)).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(islandLine(title)).font(.system(size: 13, weight: .semibold))
            if !advice.isEmpty { Text(islandLine(advice)).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 8) { actions }.padding(.top, 3)
        }
        .multilineTextAlignment(.center).frame(maxWidth: 400).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
extension IslandEmpty where Actions == EmptyView {
    init(symbol: String, title: String, advice: String) { self.init(symbol: symbol, title: title, advice: advice) { EmptyView() } }
}
