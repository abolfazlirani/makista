import AppKit
import MakistaKit
import SwiftUI
import UniformTypeIdentifiers

/// Listens for the keys of a new shortcut. Meanwhile Makista's own window shortcuts rest, or they would answer instead,
/// so it ends by itself as soon as the user turns to another app or window.
@MainActor @Observable final class WindowKeyRecording {
    private(set) var isOn = false
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    func start(_ heard: @escaping (KeyCombo) -> Void) {
        stop()
        isOn = true
        WindowHotKeys.shared.isPaused = true
        observers = [NSApplication.didResignActiveNotification, NSWindow.didResignKeyNotification, NSWindow.willCloseNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.stop() } }
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { [weak self] event in
            // A click anywhere ends the recording and does what it would have done.
            guard event.type == .keyDown else { DispatchQueue.main.async { self?.stop() }; return event }
            let f = event.modifierFlags
            var m: UInt64 = 0
            if f.contains(.command) { m |= KeyCombo.command }
            if f.contains(.shift) { m |= KeyCombo.shift }
            if f.contains(.option) { m |= KeyCombo.option }
            if f.contains(.control) { m |= KeyCombo.control }
            if event.keyCode != 53 || m != 0 { heard(KeyCombo(event.keyCode, m)) } // Escape alone changes nothing
            self?.stop()
            return nil
        }
    }
    func stop() {
        guard isOn else { return }
        isOn = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        WindowHotKeys.shared.isPaused = false
    }
}

struct WindowKeyRecorder: View {
    let title: String
    @Binding var combo: KeyCombo?
    @State private var recording = WindowKeyRecording()

    var body: some View {
        HStack(spacing: 6) {
            Button { recording.isOn ? recording.stop() : recording.start { combo = $0 } } label: {
                Text(recording.isOn ? t("Press the keys…", "کلیدها را بزنید…") : combo?.label ?? t("Record", "ضبط")).frame(minWidth: 78)
            }
            .accessibilityLabel(t("Shortcut for \(title)", "میان‌بر \(title)")).accessibilityValue(combo?.label ?? t("None", "ندارد"))
            Button { combo = nil } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless).foregroundStyle(.secondary)
                .opacity(combo == nil ? 0 : 1).disabled(combo == nil).accessibilityHidden(combo == nil)
                .accessibilityLabel(t("Remove the shortcut for \(title)", "حذف میان‌بر \(title)")).help(t("Remove the shortcut", "حذف میان‌بر"))
        }
        .onDisappear { recording.stop() }
    }
}

/// A shortcut with its name, its picture and what stands in its way.
struct WindowShortcutRow: View {
    let trigger: WindowTrigger
    var title: String?
    var glyph: WindowGlyph?
    @Binding var combo: KeyCombo?
    let settings: WindowsSettings

    var body: some View {
        let name = title ?? trigger.title(settings)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                if let glyph { glyph }
                Text(name)
                Spacer(minLength: 8)
                WindowKeyRecorder(title: name, combo: $combo)
            }
            if let combo, let why = WindowsController.shared.problem(combo, for: trigger, in: settings) { WindowNote(why, warns: true) }
        }
    }
}

struct WindowNote: View {
    let text: String
    var warns = false
    init(_ text: String, warns: Bool = false) { self.text = text; self.warns = warns }
    var body: some View {
        Group { if warns { Label(text, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) } else { Text(text).foregroundStyle(.secondary) } }
            .font(.callout).fixedSize(horizontal: false, vertical: true)
    }
}

/// A line across the page that says something and offers to do something about it.
struct WindowBanner<Actions: View>: View {
    let symbol: String, text: String
    @ViewBuilder var actions: () -> Actions
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(.orange).accessibilityHidden(true)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            actions()
        }
        .padding(.horizontal, 24).padding(.top, 8)
    }
}

struct WindowPermissionBanner: View {
    private let permission = Permission.shared
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(t("To move windows, Makista needs one permission.", "مکیستا برای جابه‌جایی پنجره‌ها یک مجوز لازم دارد.")).font(.headline)
                Text(t("Allow it in System Settings, under Privacy & Security, on this page:", "در تنظیمات سیستم، بخش Privacy & Security، در این صفحه اجازه بدهید:")).foregroundStyle(.secondary)
                Text(verbatim: permission.pageName).bold().environment(\.layoutDirection, .leftToRight)
                if permission.status == .someApps {
                    Text(t("Makista is allowed for some apps only. Take it off the list and add it again, for all apps.", "مکیستا فقط برای چند برنامه اجازه دارد. آن را از فهرست بردارید و دوباره، برای همهٔ برنامه‌ها، اضافه کنید.")).foregroundStyle(.orange)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(t("Open System Settings", "باز کردن تنظیمات سیستم")) { permission.openSettings() }
        }
        .padding(12).background(.primary.opacity(0.05), in: .rect(cornerRadius: 12)).padding(.horizontal, 20).padding(.top, 8)
    }
}

/// An app the user picks, from the open ones or from disk.
struct WindowAppMenu: View {
    let title: String
    var taken: Set<String> = []
    let pick: (_ bundleID: String, _ name: String) -> Void

    var body: some View {
        Menu(title) {
            Section(t("Open Now", "برنامه‌های باز")) {
                ForEach(open, id: \.0) { id, name, icon in
                    Button { pick(id, name) } label: { Label { Text(name) } icon: { if let icon { Image(nsImage: icon) } } }
                }
            }
            Button(t("Another App…", "برنامهٔ دیگر…")) { choose() }
        }
        .fixedSize()
    }

    private var open: [(String, String, NSImage?)] {
        // Makista leaves its own windows alone, so there is nothing to choose it for.
        var seen = taken.union([Bundle.main.bundleIdentifier].compactMap { $0 })
        return NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap { app in
            guard let id = app.bundleIdentifier, seen.insert(id).inserted else { return nil }
            let icon = app.icon
            icon?.size = NSSize(width: 16, height: 16)
            return (id, app.localizedName ?? id, icon)
        }
        .sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }
    }
    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        panel.prompt = t("Choose", "انتخاب")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier, id != Bundle.main.bundleIdentifier, !taken.contains(id) else { return }
        pick(id, FileManager.default.displayName(atPath: url.path(percentEncoded: false)).replacingOccurrences(of: ".app", with: ""))
    }
}

struct WindowAppIcon: View {
    let bundleID: String
    var body: some View {
        Group {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) { Image(nsImage: DockIcons.icon(url.plainPath)).resizable().aspectRatio(contentMode: .fit) }
            else { Image(systemName: "app.dashed").resizable().aspectRatio(contentMode: .fit).foregroundStyle(.secondary) }
        }
        .frame(width: 26, height: 26).accessibilityHidden(true)
    }
}

/// Picks what an edge or a corner does. Every order there is, and the user's own zones.
struct WindowTargetMenu: View {
    let spot: WindowSpot
    let isPortrait: Bool
    @Binding var target: WindowTarget
    let settings: WindowsSettings

    var body: some View {
        Menu {
            Button(WindowTarget.none.title(settings)) { target = .none }
            ForEach(WindowPlace.Group.allCases, id: \.self) { group in
                Menu(group.title) { ForEach(WindowPlace.allCases.filter { $0.group == group }) { place in Button(place.title(portrait: isPortrait)) { target = .place(place) } } }
            }
            if !settings.zones.isEmpty { Menu(t("My Zones", "ناحیه‌های من")) { ForEach(settings.zones) { zone in Button(zone.title) { target = .zone(zone.id) } } } }
        } label: { Text(target.title(settings, portrait: isPortrait)).lineLimit(1) }
        .menuStyle(.button).controlSize(.small)
        .accessibilityLabel(spot.title).accessibilityValue(target.title(settings, portrait: isPortrait)).help(spot.title)
    }
}

/// A screen with a menu at each edge and corner, where that edge or corner is.
struct WindowEdgeMap: View {
    @Binding var settings: WindowsSettings
    @Binding var isPortrait: Bool

    private func target(_ spot: WindowSpot) -> Binding<WindowTarget> {
        Binding(get: { settings.edges.target(spot, portrait: isPortrait) }, set: { new in
            if isPortrait { settings.edges.portrait[spot.rawValue] = new } else { settings.edges.landscape[spot.rawValue] = new }
        })
    }

    var body: some View {
        let direction = Store.shared.settings.language.direction
        VStack(spacing: 10) {
            Picker(t("Shape of the screen", "شکل صفحه"), selection: $isPortrait) {
                Text(t("Wide screens", "صفحه‌های افقی")).tag(false)
                Text(t("Upright screens", "صفحه‌های عمودی")).tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            Grid(horizontalSpacing: 8, verticalSpacing: isPortrait ? 34 : 16) {
                ForEach([[WindowSpot.topLeft, .top, .topRight], [.left, nil, .right], [.bottomLeft, .bottom, .bottomRight]], id: \.self) { row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, spot in
                            if let spot { cell(spot).environment(\.layoutDirection, direction) } else { Color.clear.frame(width: 1, height: 1) }
                        }
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: isPortrait ? 430 : 560)
            .background(RoundedRectangle(cornerRadius: 12).strokeBorder(.secondary.opacity(0.5), lineWidth: 1.5).background(.primary.opacity(0.04), in: .rect(cornerRadius: 12)))
            // The left edge is on the left in every language.
            .environment(\.layoutDirection, .leftToRight)
        }
        .frame(maxWidth: .infinity)
    }

    private func cell(_ spot: WindowSpot) -> some View {
        let now = target(spot).wrappedValue
        return VStack(spacing: 5) {
            switch now {
            case .place(let p): WindowGlyph(p, portrait: isPortrait, width: 34)
            case .zone(let id): WindowGlyph(unit: settings.zone(id)?.unit ?? .zero, width: 34)
            case .none: Image(systemName: "minus").foregroundStyle(.secondary).frame(height: 22).accessibilityHidden(true)
            }
            WindowTargetMenu(spot: spot, isPortrait: isPortrait, target: target(spot), settings: settings)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Draws and measures one zone. A drag draws it anew on a fine grid; the sliders do the same without a pointer.
struct WindowZoneEditor: View {
    @Binding var zone: WindowZone
    let others: [WindowZone]
    @State private var start: CGPoint?
    private static let columns = 24.0, rows = 16.0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { g in
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 10).fill(.primary.opacity(0.05))
                    Canvas { c, size in
                        for i in 1..<Int(Self.columns) { c.fill(Path(CGRect(x: Double(i) / Self.columns * size.width, y: 0, width: i % 6 == 0 ? 1 : 0.5, height: size.height)), with: .style(.primary.opacity(i % 6 == 0 ? 0.18 : 0.07))) }
                        for i in 1..<Int(Self.rows) { c.fill(Path(CGRect(x: 0, y: Double(i) / Self.rows * size.height, width: size.width, height: i % 4 == 0 ? 1 : 0.5)), with: .style(.primary.opacity(i % 4 == 0 ? 0.18 : 0.07))) }
                    }
                    ForEach(others) { block($0.unit, g.size).foregroundStyle(.secondary.opacity(0.18)) }
                    block(zone.unit, g.size).foregroundStyle(.tint.opacity(0.55))
                }
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 2).onChanged { drag in draw(drag.startLocation, drag.location, g.size) })
            }
            .aspectRatio(1.6, contentMode: .fit).frame(maxWidth: 420).environment(\.layoutDirection, .leftToRight).frame(maxWidth: .infinity)
            .accessibilityHidden(true)
            Text(t("Drag across the screen above to draw the zone.", "برای کشیدن ناحیه، روی صفحهٔ بالا بکشید.")).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            slider(t("From the left", "فاصله از چپ"), \.x, 0...0.95); slider(t("From the top", "فاصله از بالا"), \.y, 0...0.95)
            slider(t("Width", "عرض"), \.width, WindowZone.smallest...1); slider(t("Height", "ارتفاع"), \.height, WindowZone.smallest...1)
        }
    }

    private func block(_ u: CGRect, _ size: CGSize) -> some View {
        RoundedRectangle(cornerRadius: 6).frame(width: max(2, u.width * size.width - 4), height: max(2, u.height * size.height - 4)).offset(x: u.minX * size.width + 2, y: u.minY * size.height + 2)
    }
    private func slider(_ title: String, _ path: WritableKeyPath<WindowZone, Double>, _ range: ClosedRange<Double>) -> some View {
        DockSlider(title: title, value: Binding(get: { zone[keyPath: path] }, set: { v in
            var new = zone
            new[keyPath: path] = v
            // Pushed past the far side, a wider zone moves over rather than off the screen.
            new.unit = new.unit
            zone = new
        }), range: range, step: 0.01, unit: .share)
    }
    private func draw(_ a: CGPoint, _ b: CGPoint, _ size: CGSize) { zone.unit = Self.unit(from: a, to: b, in: size) }
    static func unit(from a: CGPoint, to b: CGPoint, in size: CGSize) -> CGRect {
        func low(_ v: Double, _ n: Double) -> Double { min(max((v * n).rounded(.down), 0), n - 1) / n }
        func high(_ v: Double, _ n: Double) -> Double { min(max((v * n).rounded(.up), 1), n) / n }
        let w = max(size.width, 1), h = max(size.height, 1)
        let x0 = low(min(a.x, b.x) / w, columns), x1 = high(max(a.x, b.x) / w, columns), y0 = low(min(a.y, b.y) / h, rows), y1 = high(max(a.y, b.y) / h, rows)
        return CGRect(x: x0, y: y0, width: max(x1 - x0, 0), height: max(y1 - y0, 0))
    }
}

/// Where the windows of a layout sit, one little screen for each display.
struct WindowLayoutGlyph: View {
    let seats: [WindowSeat]
    var body: some View {
        let displays = seats.map(\.display).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        HStack(spacing: 4) {
            ForEach(displays.prefix(3), id: \.self) { id in
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 5).strokeBorder(.secondary.opacity(0.7), lineWidth: 1)
                    ForEach(seats.filter { $0.display == id }.reversed()) { seat in
                        RoundedRectangle(cornerRadius: 2).fill(.tint.opacity(0.35)).overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(.tint, lineWidth: 1))
                            .frame(width: max(3, seat.width * 40), height: max(3, seat.height * 25)).offset(x: 2 + seat.x * 40, y: 2 + seat.y * 25)
                    }
                }
                .frame(width: 44, height: 29).clipShape(.rect(cornerRadius: 5))
            }
        }
        .environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
    }
}
