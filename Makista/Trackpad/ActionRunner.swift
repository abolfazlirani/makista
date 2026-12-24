import AppKit
import MakistaKit
import PadKit

/// The apps in the order they were last used.
@MainActor final class RecentApps {
    static let shared = RecentApps()
    private var order: [pid_t] = []

    private init() {
        if let front = NSWorkspace.shared.frontmostApplication { order = [front.processIdentifier] }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            let pid = app.processIdentifier
            MainActor.assumeIsolated {
                RecentApps.shared.order.removeAll { $0 == pid }
                RecentApps.shared.order.insert(pid, at: 0)
            }
        }
    }

    var apps: [NSRunningApplication] {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }
        return running.sorted { rank($0) < rank($1) }
    }
    private func rank(_ app: NSRunningApplication) -> Int { order.firstIndex(of: app.processIdentifier) ?? .max }

    static func activate(_ app: NSRunningApplication) {
        // Accessibility access lets this work from the background, where a plain activate may be ignored.
        let element = AXUIElementCreateApplication(app.processIdentifier)
        if AXUIElementSetAttributeValue(element, kAXFrontmostAttribute as CFString, kCFBooleanTrue) != .success { app.activate() }
        if app.isHidden { app.unhide() }
    }
}

@MainActor enum ActionRunner {
    enum Outcome: Equatable { case done, failed(String) }

    private static let c = KeyCombo.command, s = KeyCombo.shift, k = KeyCombo.control
    private static let skyLight = UnsafeMutableRawPointer(bitPattern: -2)

    @discardableResult static func run(_ action: PadAction) -> Outcome {
        guard action.isComplete else { return .failed(t("Nothing is set here", "اینجا کاری تنظیم نشده")) }
        switch action.kind {
        case .none: break
        case .playPause: KeySender.media(16)
        case .nextTrack: KeySender.media(17)
        case .previousTrack: KeySender.media(18)
        case .volumeUp: changeVolume(1 / 16)
        case .volumeDown: changeVolume(-1 / 16)
        case .mute: SystemVolume.isMuted.toggle()
        case .brightnessUp: changeBrightness(1 / 16)
        case .brightnessDown: changeBrightness(-1 / 16)
        case .sleepDisplay: return launch("/usr/bin/pmset", ["displaysleepnow"])
        case .lockScreen: return lockScreen()
        case .screenshotFull: return hotKey(.screenshotFull)
        case .screenshotArea: return hotKey(.screenshotArea)
        case .screenshotTools: return hotKey(.screenshotTools)
        case .missionControl: return dock("com.apple.expose.awake", else: .missionControl)
        case .appWindows: return dock("com.apple.expose.front.awake", else: .appWindows)
        case .showDesktop: return dock("com.apple.showdesktop.awake", else: .showDesktop)
        case .spotlight: return hotKey(.spotlight)
        case .copy: press(8, c)
        case .paste: press(9, c)
        case .cut: press(7, c)
        case .undo: press(6, c)
        case .redo: press(6, c | s)
        case .selectAll: press(0, c)
        case .newTab: press(17, c)
        case .closeTab: press(13, c)
        case .nextTab: changeTab(1)
        case .previousTab: changeTab(-1)
        case .back: press(33, c)
        case .forward: press(30, c)
        case .reload: press(15, c)
        case .minimize: press(46, c)
        case .fullScreen: press(3, KeyCombo.function)
        case .lastApp:
            guard RecentApps.shared.apps.count > 1 else { return .failed(t("No other app is open", "برنامهٔ دیگری باز نیست")) }
            RecentApps.activate(RecentApps.shared.apps[1])
        case .open:
            guard FileManager.default.fileExists(atPath: action.value) else { return .failed(t("That item is gone", "این مورد دیگر نیست")) }
            NSWorkspace.shared.open(URL(filePath: action.value))
        case .link:
            guard let url = link(action.value), NSWorkspace.shared.open(url) else { return .failed(t("This link can’t be opened", "این لینک باز نمی‌شود")) }
        case .shortcut: if let combo = action.combo { KeySender.press(combo) }
        case .typeText: KeySender.type(action.value)
        case .runShortcut: return launch("/usr/bin/shortcuts", ["run", action.value],
                                          orSay: t("This Shortcut didn’t finish. It may have been renamed or deleted.", "این Shortcut کامل نشد. شاید نامش عوض یا حذف شده باشد."))
        }
        return .done
    }

    /// Told when something already started turns out to have failed.
    static var onLateFailure: ((String) -> Void)?

    static func link(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // In "localhost:3000" what comes before the colon is a host, not a scheme.
        let parts = trimmed.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let isPort = parts.count == 2 && parts[1].first?.isNumber == true && !["tel", "sms", "facetime", "facetime-audio"].contains(parts[0].lowercased())
        if !isPort, let url = URL(string: trimmed), url.scheme != nil { return url }
        let host = trimmed.split(whereSeparator: { ":/".contains($0) }).first.map { $0.lowercased() } ?? ""
        let isLocal = host == "localhost" || host == "127.0.0.1" || host.hasSuffix(".local")
        return URL(string: (isLocal ? "http://" : "https://") + trimmed)
    }

    static func switchDesktop(_ step: Int) -> Outcome { hotKey(step > 0 ? .desktopRight : .desktopLeft) }

    private static func press(_ key: UInt16, _ modifiers: UInt64) { KeySender.press(.us(key, modifiers)) }

    /// In VS Code and its relatives Control-Tab opens a list instead, so their own keys for the next tab are used.
    private static func changeTab(_ step: Int) {
        let editors = ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.vscodium", "com.todesktop.230313mzl4w4u92", "com.exafunction.windsurf"]
        if let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, editors.contains(front) {
            press(step > 0 ? 124 : 123, c | KeyCombo.option)
        } else { press(48, step > 0 ? k : k | s) }
    }

    private static func hotKey(_ key: SystemHotKey) -> Outcome {
        guard let combo = key.combo else {
            return .failed(t("Its shortcut is off in System Settings", "میان‌بر آن در تنظیمات سیستم خاموش است"))
        }
        KeySender.press(combo)
        return .done
    }

    private static func dock(_ name: String, else key: SystemHotKey) -> Outcome {
        guard let f = dlsym(skyLight, "CoreDockSendNotification") else { return hotKey(key) }
        typealias Send = @convention(c) (CFString, Int32) -> Int32
        return unsafeBitCast(f, to: Send.self)(name as CFString, 0) == 0 ? .done : hotKey(key)
    }

    private static func lockScreen() -> Outcome {
        if let lib = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_NOW), let f = dlsym(lib, "SACLockScreenImmediate"),
           unsafeBitCast(f, to: (@convention(c) () -> Int32).self)() == 0 { return .done }
        press(12, c | k)
        return .done
    }

    private static func changeVolume(_ by: Double) {
        guard let now = SystemVolume.level else { KeySender.media(by > 0 ? 0 : 1); return }
        SystemVolume.level = now + by
        if by > 0, SystemVolume.isMuted { SystemVolume.isMuted = false }
    }

    private static func changeBrightness(_ by: Double) {
        guard let now = DisplayBrightness.level else { KeySender.media(by > 0 ? 2 : 3); return }
        DisplayBrightness.level = now + by
    }

    private static func launch(_ tool: String, _ arguments: [String], orSay problem: String? = nil) -> Outcome {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        if let problem {
            process.terminationHandler = { ended in
                if ended.terminationStatus != 0 { DispatchQueue.main.async { MainActor.assumeIsolated { onLateFailure?(problem) } } }
            }
        }
        do { try process.run(); return .done } catch { return .failed(error.localizedDescription) }
    }

    nonisolated static func shortcutNames() async -> [String] {
        await withCheckedContinuation { done in
            DispatchQueue.global().async {
                let process = Process(), pipe = Pipe()
                process.executableURL = URL(filePath: "/usr/bin/shortcuts")
                process.arguments = ["list"]
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice
                guard (try? process.run()) != nil else { done.resume(returning: []); return }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                done.resume(returning: String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init))
            }
        }
    }
}

/// Where the current track is, asked of Music or Spotify. macOS keeps other players' details from other apps.
/// Everything here happens away from the main thread, because a player may be slow to answer.
enum TrackPosition {
    typealias Place = (app: String, seconds: Double, length: Double)
    enum Answer { case place(Place), nothing, needsConsent, denied }

    private static let queue = DispatchQueue(label: "app.makista.track", qos: .userInitiated)
    private static let players = ["com.apple.Music", "com.spotify.client"]
    private static var running: [String] { players.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty } }

    @MainActor static func read(_ done: @escaping @MainActor (Answer) -> Void) {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        queue.async {
            let answer = find(front: front)
            DispatchQueue.main.async { MainActor.assumeIsolated { done(answer) } }
        }
    }

    /// Has macOS ask the user whether Makista may control the players that are open.
    static func ask() {
        DispatchQueue.global(qos: .userInitiated).async { for app in running { _ = permission(app, asking: true) } }
    }

    static func set(_ seconds: Double, in app: String) {
        queue.async { _ = script("tell application id \"\(app)\" to set player position to \(Int(seconds.rounded()))") }
    }

    private static func find(front: String?) -> Answer {
        var found: [(place: Place, isPlaying: Bool)] = [], denied = false, waiting = false
        for app in running {
            switch permission(app, asking: false) {
            case noErr: break
            case OSStatus(errAEEventNotPermitted): denied = true; continue
            case -1744: waiting = true; continue // errAEEventWouldRequireUserConsent
            default: continue
            }
            // Whole milliseconds, so the user's decimal separator doesn't matter. Spotify already counts a track's length that way.
            let scale = app == "com.apple.Music" ? " * 1000" : ""
            let text = script("""
                tell application id "\(app)"
                if player state is stopped then return ""
                set mode to "paused "
                if player state is playing then set mode to "playing "
                return mode & ((player position * 1000) as integer) & " " & ((duration of current track\(scale)) as integer)
                end tell
                """)
            let parts = (text ?? "").split(whereSeparator: \.isWhitespace)
            guard parts.count == 3, let at = Double(parts[1]), let length = Double(parts[2]), length > 0 else { continue }
            found.append(((app, at / 1000, length / 1000), parts[0] == "playing"))
        }
        // What the user hears comes first, then the player in front.
        let playing = found.filter(\.isPlaying)
        let choice = playing.isEmpty ? found : playing
        if let best = choice.first(where: { $0.place.app == front }) ?? choice.first { return .place(best.place) }
        return waiting ? .needsConsent : denied ? .denied : .nothing
    }

    private static func permission(_ app: String, asking: Bool) -> OSStatus {
        guard let target = NSAppleEventDescriptor(bundleIdentifier: app).aeDesc else { return OSStatus(procNotFound) }
        return AEDeterminePermissionToAutomateTarget(target, typeWildCard, typeWildCard, asking)
    }

    private static func script(_ body: String) -> String? {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/osascript")
        process.arguments = ["-e", "with timeout of 2 seconds\n\(body)\nend timeout"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }
}
