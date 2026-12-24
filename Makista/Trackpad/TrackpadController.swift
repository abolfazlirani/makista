import AppKit
import MakistaKit
import PadKit
import Observation

/// Joins the hold key, the fingers and the layout, and carries out what comes of them.
@MainActor @Observable final class TrackpadController {
    static let shared = TrackpadController()

    /// Set while a shape is being recorded; drawings go there instead of running actions.
    @ObservationIgnored var recorder: ((_ stroke: [PadPoint], _ ended: Bool) -> Void)?

    @ObservationIgnored private let reader = TouchReader.shared
    @ObservationIgnored private let tap = EventTap()
    @ObservationIgnored private let overlay = PadOverlay()
    @ObservationIgnored private var session = PadSession(layout: PadLayout(name: ""))
    @ObservationIgnored private var device: UInt?
    @ObservationIgnored private var starting: Task<Void, Never>?
    @ObservationIgnored private var silence: Task<Void, Never>?
    @ObservationIgnored private var levels: [PadZone: Double] = [:]
    @ObservationIgnored private var ticks: [PadZone: Int] = [:]
    @ObservationIgnored private var track: (app: String, seconds: Double, length: Double)?
    @ObservationIgnored private var trackTurn: UUID?
    @ObservationIgnored private var trackMoved = false
    @ObservationIgnored private var chosenApp: (apps: [NSRunningApplication], index: Int)?
    @ObservationIgnored private var scrollRest = 0.0
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var needsReopening = false
    @ObservationIgnored private var touchedAtPress = false

    private(set) var isRunning = false
    /// Set by the self-test, which has no real key to hold.
    @ObservationIgnored var simulating = false

    private var settings: TrackpadSettings { Store.shared.settings.trackpad }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        _ = RecentApps.shared
        reader.onFrame = { [weak self] device, contacts in self?.frame(contacts, from: device) }
        tap.onHold = { [weak self] in self?.hold($0) }
        tap.onTyping = { [weak self] in self?.end(cancelling: true) }
        tap.onClickPassed = { [weak self] in self?.giveBack() }
        ActionRunner.onLateFailure = { [weak self] in self?.report(.failed($0), symbol: "", text: "", quietly: false) }
        Store.shared.observe { [weak self] old, new in
            guard old.trackpad != new.trackpad else { return }
            self?.refresh()
            // Asked while the user is choosing it, rather than in the middle of a touch.
            if new.trackpad.usesTrackPosition, !old.trackpad.usesTrackPosition { TrackPosition.ask() }
        }
        Permission.shared.onChange = { [weak self] _ in self?.refresh() }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { TrackpadController.shared.reconnect() }
            }
        }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { TrackpadController.shared.leave() }
            }
        }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { TrackpadController.shared.leave() }
        }
        reader.watchForDevices { [weak self] in self?.reopenTrackpads() }
        refresh()
    }

    /// The user is going away, and the key may come up unseen.
    private func leave() {
        tap.state.withLock { $0.held = false }
        end(cancelling: true)
    }

    private func reopenTrackpads() {
        guard isRunning else { return }
        needsReopening = false
        if session.isHeld { end(cancelling: true) }
        reader.restart()
        Haptic.prepare()
    }

    func stop() {
        end(cancelling: true)
        tap.stop()
        reader.stop()
        isRunning = false
    }

    private func refresh() {
        let wanted = settings.holdKeys.reduce(UInt64(0)) { $0 | $1.mask }
        tap.state.withLock { [any = settings.anyHoldKey] in $0.wanted = wanted; $0.anyKey = any }
        let shouldRun = settings.enabled && Permission.shared.granted
        if shouldRun, !tap.isRunning {
            reader.start()
            Haptic.prepare()
            isRunning = tap.start()
        } else if !shouldRun, tap.isRunning || isRunning {
            stop()
        }
    }

    /// Trackpads go quiet after sleep, so they are opened again once now and once when slow ones are back.
    private func reconnect() {
        guard isRunning else { return }
        for delay in [1.0, 10.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                MainActor.assumeIsolated {
                    if self.session.isHeld { self.needsReopening = true } else { self.reopenTrackpads() }
                }
            }
        }
    }

    // MARK: The key

    func hold(_ down: Bool) {
        starting?.cancel()
        guard down else { end(cancelling: false); return }
        touchedAtPress = tap.isRunning && reader.isTouched
        guard settings.holdDelay > 0 else { begin(); return }
        starting = Task { [weak self, delay = settings.holdDelay] in
            try? await Task.sleep(for: .seconds(delay))
            if !Task.isCancelled { self?.begin() }
        }
    }

    private func begin() {
        // While a shape is being recorded the whole pad is for drawing.
        let drawing = PadLayout(name: "", left: PadSlider(.off), right: PadSlider(.off), bottom: PadSlider(.off), buttons: [], buttonsEnabled: false)
        guard let layout = recorder != nil ? drawing : settings.layouts.layout(for: NSWorkspace.shared.frontmostApplication?.bundleIdentifier) ?? settings.layouts.first else { return }
        reader.isListening = true
        // A finger or button that was down before the key belongs to the Mac, a drag above all.
        let isDragging = tap.isRunning && CGEventSource.buttonState(.combinedSessionState, button: .left)
        session.begin(layout: layout, touchInProgress: touchedAtPress && reader.isTouched || isDragging)
        device = nil
        overlay.model.layout = layout
        overlay.model.levels = currentLevels(layout)
        clearPicture()
        if settings.display == .fullPad { overlay.show(.pad, place: settings.displayPlace, scale: settings.displayScale) }
    }

    private func end(cancelling: Bool) {
        starting?.cancel()
        silence?.cancel()
        reader.isListening = false
        let wasBlocking = session.blocksClicks
        let effects = session.end()
        // The pointer comes back before anything else is done.
        tap.release()
        if wasBlocking { blockLateClick() }
        if cancelling { chosenApp = nil; track = nil }
        effects.forEach(perform)
        device = nil
        if needsReopening { DispatchQueue.main.async { MainActor.assumeIsolated { self.reopenTrackpads() } } }
        if settings.display == .fullPad || overlay.model.content == .pad { overlay.hide() } else { overlay.hide(after: .milliseconds(500)) }
    }

    private func giveBack() {
        let effects = session.giveBack()
        tap.release()
        effects.forEach(perform)
    }

    /// Tap to click sends its click just after the finger lifts, so the block outlives the touch.
    private func blockLateClick() {
        let until = ProcessInfo.processInfo.systemUptime + 0.35
        tap.state.withLock { $0.blockClicksUntil = until }
    }

    /// A key-up can be missed, for instance at a password field, so the key itself is asked.
    private var keyIsDown: Bool {
        let isDown = { (key: HoldKey) in CGEventSource.keyState(.hidSystemState, key: key.keyCode) }
        return settings.anyHoldKey ? settings.holdKeys.contains(where: isDown) : settings.holdKeys.allSatisfy(isDown)
    }

    // MARK: The fingers

    func frame(_ contacts: [Contact], from source: UInt) {
        guard session.isHeld else { return }
        if tap.isRunning, !simulating, !keyIsDown {
            tap.state.withLock { $0.held = false }
            end(cancelling: true)
            return
        }
        if device == nil {
            guard !contacts.isEmpty else { _ = session.frame([]); return }
            device = source
        }
        guard device == source else { return }
        let blockedClicks = session.blocksClicks, now = ProcessInfo.processInfo.systemUptime
        tap.state.withLock { $0.lastFrame = now }
        let effects = session.frame(contacts)
        if session.blocksPointer { tap.freeze() } else { tap.release() }
        tap.state.withLock { [blocks = session.blocksClicks, several = contacts.count > 1] s in
            s.blockClicks = blocks
            if several { s.blockClicksUntil = 0 } // two fingers are the Mac's, right-click included
        }
        if blockedClicks, contacts.isEmpty { blockLateClick() }
        overlay.model.finger = session.blocksPointer ? contacts.first?.point : nil
        effects.forEach(perform)
        if contacts.isEmpty { device = nil }
        watchForSilence(contacts.isEmpty)
    }

    /// If the trackpad stops reporting mid-touch, the pointer is given back rather than left stuck.
    private func watchForSilence(_ isEmpty: Bool) {
        silence?.cancel()
        guard !isEmpty else { return }
        silence = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let self, self.device != nil else { return }
            // The trackpad is gone, which is not the same as lifting the finger: nothing is carried out.
            self.giveBack()
            _ = self.session.frame([])
            self.device = nil
        }
    }

    // MARK: Effects

    private func perform(_ effect: PadEffect) {
        let isPad = settings.display == .fullPad
        switch effect {
        case .touched(let zone, _):
            overlay.model.selected = isPad ? zone : nil
            overlay.model.stroke = []
            overlay.model.note = nil
            if let slider = session.layout.slider(for: zone) { startSlide(zone, slider.kind) }
        case .slide(let zone, let change): slide(zone, change)
        case .step(let zone, let direction): step(zone, direction)
        case .hover(let index):
            overlay.model.selected = index.map(PadZone.button)
            show(.buttons(index))
        case .press(let index):
            guard session.layout.buttons.indices.contains(index) else { return }
            let button = session.layout.buttons[index]
            Haptic.tick(settings.haptics)
            report(ActionRunner.run(button.action), symbol: button.icon, text: button.label, quietly: true)
        case .stroke(let points):
            if let recorder { recorder(points, false) } else { overlay.model.stroke = points; show(.stroke(points)) }
        case .strokeEnded(let points):
            if let recorder { recorder(points, true); return }
            guard let match = ShapeRecognizer(strictness: settings.strictness).match(points, in: session.layout.shapes),
                  let shape = session.layout.shapes.first(where: { $0.id == match.id }) else {
                report(.failed(t("No match", "شکلی پیدا نشد")), symbol: "", text: "", quietly: false)
                return
            }
            Haptic.tick(settings.haptics)
            report(ActionRunner.run(shape.action), symbol: shape.action.kind.symbol, text: shape.action.label, quietly: false)
        case .lifted(let zone):
            finishSlide(zone)
            clearPicture()
            if !isPad, zone != .draw { overlay.hide(after: .milliseconds(700)) }
        case .cancelled:
            chosenApp = nil
            track = nil
            trackTurn = nil
            recorder?([], false)
            clearPicture()
            if !isPad { overlay.hide() }
        }
    }

    private func clearPicture() {
        overlay.model.finger = nil
        overlay.model.stroke = []
        overlay.model.selected = nil
        overlay.model.note = nil
    }

    private func show(_ content: OverlayModel.Content, for duration: Duration? = nil) {
        guard settings.display == .indicator else { return }
        overlay.show(content, place: settings.displayPlace, scale: settings.displayScale, for: duration)
    }

    private func report(_ outcome: ActionRunner.Outcome, symbol: String, text: String, quietly: Bool) {
        switch outcome {
        case .done:
            overlay.model.note = text
            if !quietly { show(.message(symbol: symbol, text: text, good: true), for: .milliseconds(900)) }
        case .failed(let why):
            overlay.model.note = why
            show(.message(symbol: "xmark.circle", text: why, good: false), for: .milliseconds(1400))
        }
    }

    private func currentLevels(_ layout: PadLayout) -> [PadZone: Double] {
        var out: [PadZone: Double] = [:]
        for zone in [PadZone.left, .right, .bottom] { out[zone] = layout.slider(for: zone).flatMap { level(of: $0.kind) } }
        return out
    }

    private func level(of kind: SliderKind) -> Double? {
        switch kind {
        case .volume: SystemVolume.level
        case .brightness: DisplayBrightness.level
        case .keyboardBrightness: KeyboardLight.level
        default: nil
        }
    }

    private func startSlide(_ zone: PadZone, _ kind: SliderKind) {
        scrollRest = 0
        levels[zone] = level(of: kind)
        if kind == .trackPosition {
            track = nil
            let turn = UUID()
            trackTurn = turn
            trackMoved = false
            TrackPosition.read { [weak self] answer in
                guard let self, self.trackTurn == turn else { return }
                let found: TrackPosition.Place
                switch answer {
                case .place(let place): found = place
                case .nothing:
                    self.report(.failed(t("Nothing is playing in Music or Spotify", "در Music یا Spotify چیزی پخش نمی‌شود")), symbol: "", text: "", quietly: false)
                    return
                case .denied:
                    self.report(.failed(t("Allow Makista under Privacy & Security, Automation", "مکیستا را در Privacy & Security، بخش Automation مجاز کنید")), symbol: "", text: "", quietly: false)
                    return
                case .needsConsent:
                    self.giveBack() // the pointer is needed to answer
                    TrackPosition.ask()
                    return
                }
                self.track = found
                self.levels[zone] = min(max(found.seconds / found.length, 0), 1)
                self.show(.slider(kind, self.levels[zone]))
            }
        }
        ticks[zone] = levels[zone].map { Int($0 * 16) }
        if kind == .switchApps {
            let apps = RecentApps.shared.apps
            chosenApp = apps.isEmpty ? nil : (apps, 0)
        }
        show(.slider(kind, levels[zone]))
    }

    private func slide(_ zone: PadZone, _ change: Double) {
        guard let slider = session.layout.slider(for: zone) else { return }
        if slider.kind == .scroll {
            scrollRest += change * 1500
            let whole = scrollRest.rounded(.towardZero)
            scrollRest -= whole
            if whole != 0 { KeySender.scroll(Int32(clamping: Int(whole))) }
            return
        }
        guard let old = levels[zone] else { return }
        let new = min(max(old + change, 0), 1)
        levels[zone] = new
        if new != old { trackMoved = true }
        switch slider.kind {
        case .volume:
            SystemVolume.level = new
            if new > old, SystemVolume.isMuted { SystemVolume.isMuted = false }
        case .brightness: DisplayBrightness.level = new
        case .keyboardBrightness: KeyboardLight.level = new
        default: break
        }
        overlay.model.levels[zone] = new
        show(.slider(slider.kind, new))
        let tick = Int(new * 16)
        if tick != ticks[zone] || (new != old && (new == 0 || new == 1)) {
            ticks[zone] = tick
            Haptic.tick(settings.haptics)
        }
    }

    private func step(_ zone: PadZone, _ direction: Int) {
        guard let slider = session.layout.slider(for: zone) else { return }
        Haptic.tick(settings.haptics)
        let up = direction > 0
        var outcome = ActionRunner.Outcome.done
        switch slider.kind {
        case .zoom: KeySender.press(.us(up ? 24 : 27, KeyCombo.command))
        case .switchTabs: outcome = ActionRunner.run(PadAction(up ? .nextTab : .previousTab))
        case .undoRedo: outcome = ActionRunner.run(PadAction(up ? .redo : .undo))
        case .switchDesktops: outcome = ActionRunner.switchDesktop(direction)
        case .custom: outcome = ActionRunner.run(up ? slider.increase : slider.decrease)
        case .switchApps:
            guard var chosen = chosenApp else { return }
            chosen.index = min(max(chosen.index + direction, 0), chosen.apps.count - 1)
            chosenApp = chosen
            overlay.model.note = chosen.apps[chosen.index].localizedName
            show(.apps(chosen.apps.map(\.processIdentifier), chosen.index))
            return
        default: break
        }
        if case .failed = outcome { report(outcome, symbol: "", text: "", quietly: false) }
    }

    private func finishSlide(_ zone: PadZone) {
        if let chosen = chosenApp, chosen.index > 0 { RecentApps.activate(chosen.apps[chosen.index]) }
        chosenApp = nil
        if session.layout.slider(for: zone)?.kind == .trackPosition, trackMoved, let track, let level = levels[zone] {
            TrackPosition.set(level * track.length, in: track.app)
        }
        track = nil
        trackTurn = nil
    }
}
