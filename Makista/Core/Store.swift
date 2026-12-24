import MakistaKit
import Observation
import SwiftUI

enum AppAppearance: String, Codable, CaseIterable, Identifiable {
    case system, light, dark
    var id: Self { self }
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

struct MakistaSettings: Codable, Equatable {
    #if APPSTORE
    var language: AppLanguage { AppLanguage() }
    #else
    var language: AppLanguage = .system
    #endif
    var appearance: AppAppearance = .system
    var showMenuBarIcon = true
    #if !APPSTORE
    var trackpad = TrackpadSettings()
    #endif
    var system = SystemSettings()
    var dock = DockSettings()
    var island = IslandSettings()
    #if !APPSTORE
    var windows = WindowsSettings()
    var menuBar = MenuBarSettings()
    #endif
    var guide = GuideSettings()
}

extension MakistaSettings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        #if !APPSTORE
        language = c.read(.language, language)
        #endif
        appearance = c.read(.appearance, appearance)
        showMenuBarIcon = c.read(.showMenuBarIcon, showMenuBarIcon)
        #if !APPSTORE
        trackpad = c.read(.trackpad, trackpad)
        #endif
        system = c.read(.system, system)
        dock = c.read(.dock, dock)
        island = c.read(.island, island)
        #if !APPSTORE
        windows = c.read(.windows, windows)
        menuBar = c.read(.menuBar, menuBar)
        #endif
        guide = c.read(.guide, guide)
    }
}

/// Every setting, kept in one JSON file and saved shortly after each change.
@MainActor @Observable final class Store {
    static let shared = Store()

    var settings: MakistaSettings {
        didSet {
            guard settings != oldValue else { return }
            scheduleSave()
            for observer in observers { observer(oldValue, settings) }
        }
    }
    @ObservationIgnored private var observers: [(MakistaSettings, MakistaSettings) -> Void] = []
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    @ObservationIgnored private let file: URL

    #if DEBUG
    /// A folder of its own for each test run, shared with the helpers that run starts.
    nonisolated static let testFolder: URL? = {
        guard CommandLine.arguments.contains(where: { ["--selftest", "--livetest", "--snapshot", "--docktest", "--stage"].contains($0) }) else { return nil }
        let key = "MAKISTA_TEST_FOLDER"
        if let path = ProcessInfo.processInfo.environment[key] { return URL(filePath: path, directoryHint: .isDirectory) }
        let folder = URL.temporaryDirectory.appending(path: "MakistaTest-\(getpid())", directoryHint: .isDirectory)
        setenv(key, folder.path(percentEncoded: false), 1)
        return folder
    }()
    #endif

    static var folder: URL {
        #if DEBUG
        // Tests never touch the user's own files.
        if let testFolder { return testFolder }
        #endif
        return URL.applicationSupportDirectory.appending(path: "Makista", directoryHint: .isDirectory)
    }

    private init() {
        file = Self.folder.appending(path: "settings.json")
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        guard let data = try? Data(contentsOf: file) else { settings = MakistaSettings(); return }
        if let loaded = Self.decode(data) {
            settings = loaded
        } else {
            // Unreadable settings are set aside, never overwritten.
            let stamp = Int(Date.now.timeIntervalSince1970)
            try? FileManager.default.copyItem(at: file, to: Self.folder.appending(path: "settings-unreadable-\(stamp).json"))
            settings = MakistaSettings()
        }
    }

    func observe(_ change: @escaping (_ old: MakistaSettings, _ new: MakistaSettings) -> Void) { observers.append(change) }

    static func decode(_ data: Data) -> MakistaSettings? { try? JSONDecoder().decode(MakistaSettings.self, from: data) }

    private func scheduleSave() {
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    func save() {
        pendingSave?.cancel()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(settings).write(to: file, options: .atomic)
    }
}
