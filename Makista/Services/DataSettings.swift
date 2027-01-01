import Foundation
import Observation

/// A folder the user chose, found again even after it is renamed or moved.
struct PickedFolder: Codable, Hashable, Identifiable {
    var id = UUID()
    var path: String
    var bookmark: Data?

    init(_ url: URL) { path = url.path(percentEncoded: false); bookmark = KeptFile.bookmark(url) }
    var url: URL {
        if let bookmark, let url = KeptFile.find(bookmark) { return url }
        return URL(filePath: path, directoryHint: .isDirectory)
    }
    var name: String { url.lastPathComponent }
    var exists: Bool { var folder: ObjCBool = false; return FileManager.default.fileExists(atPath: url.path(percentEncoded: false), isDirectory: &folder) && folder.boolValue }
}

struct Endpoint: Codable, Hashable, Identifiable {
    enum Method: String, Codable, CaseIterable { case get = "GET", head = "HEAD" }
    var id = UUID()
    var name = ""
    var address = ""
    var method = Method.get
    /// Zero accepts any code from 200 to 399.
    var expected = 0
    var timeout = 10.0
    var interval = 60.0
    var followsRedirects = true
}

/// Everything about the data sources that can be changed. Sources that use the network start off.
struct DataSettings: Codable, Equatable {
    struct Players: Codable, Equatable {
        var connected: [MusicPlayer] = []
        /// Shown when both are open and neither or both are playing.
        var preferred = MusicPlayer.music
        #if !APPSTORE
        /// Spotify gives only a web address for its artwork.
        var loadsSpotifyArtwork = false
        #endif
    }
    #if !APPSTORE
    struct LyricsChoice: Codable, Equatable {
        var isOn = false
        /// Seconds to show a line early (positive) or late.
        var lead = 0.0
        var rememberedSongs = 50
    }
    #endif
    struct Calendars: Codable, Equatable {
        var hidden: [String] = []
        var showsAllDay = true
        var hidesDeclined = true
        /// Days after today.
        var lookAheadDays = 1
    }
    #if !APPSTORE
    struct Usage: Codable, Equatable {
        var codexFolder = ""
        var warnAt = 80.0
        var interval = 60.0
        var hiddenTools: [CodingTool] = []
    }
    struct Git: Codable, Equatable {
        var folders: [PickedFolder] = []
        var toolPath = ""
        var countsUntracked = true
    }
    struct GitHub: Codable, Equatable {
        var isOn = false
        var toolPath = ""
        /// "owner/name", for Actions.
        var repositories: [String] = []
        var runsPerRepository = 10
        var onlyFailures = false
        var interval = 300.0
    }
    struct Containers: Codable, Equatable {
        var socket = ""
        var showsStopped = true
        var interval = 10.0
    }
    struct Simulators: Codable, Equatable {
        var onlyRunning = false
        var interval = 15.0
    }
    #endif
    struct Downloads: Codable, Equatable {
        var folder: PickedFolder?
        var limit = 50
        var showsHidden = false
    }
    struct Clipboard: Codable, Equatable {
        var isOn = false
        var limit = 50
        var interval = 0.5
        var largestMegabytes = 10.0
        /// Bundle identifiers whose copies are left out.
        var ignoredApps: [String] = []
        var keepsImages = true
        var keepsFiles = true
        var includesOtherDevices = true
        /// macOS reports its default, which is to ask, but let Makista read without asking.
        var readsUnasked = false
    }

    var players = Players()
    #if !APPSTORE
    var lyrics = LyricsChoice()
    #endif
    var calendars = Calendars()
    #if !APPSTORE
    var usage = Usage()
    var git = Git()
    var gitHub = GitHub()
    var containers = Containers()
    var simulators = Simulators()
    /// Those Makista can wake from its menu.
    var computers: [WakeComputer] = []
    #endif
    var endpoints: [Endpoint] = []
    var downloads = Downloads()
    var clipboard = Clipboard()
    /// Nil follows the Mac's time zone.
    var sunPlace: SunPlace?
    var secret = SecretRecipe()
    var qr = QRStyle()

    /// Lays saved values over the defaults, so an option added in an update starts at its default.
    static func decode(_ data: Data) -> DataSettings? {
        guard let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let base = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(DataSettings())) as? [String: Any],
              let merged = try? JSONSerialization.data(withJSONObject: merge(base, saved)) else { return nil }
        return try? JSONDecoder().decode(DataSettings.self, from: merged)
    }
    private static func merge(_ base: [String: Any], _ over: [String: Any]) -> [String: Any] {
        base.merging(over) { a, b in
            if let a = a as? [String: Any], let b = b as? [String: Any] { return merge(a, b) }
            return b
        }
    }
}

@MainActor @Observable final class DataStore {
    static let shared = DataStore()

    var settings: DataSettings {
        didSet {
            guard settings != oldValue else { return }
            save()
            for observer in observers { observer(oldValue, settings) }
        }
    }
    @ObservationIgnored private var observers: [(DataSettings, DataSettings) -> Void] = []
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private let file = Store.folder.appending(path: "data-sources.json")

    private init() {
        guard let data = try? Data(contentsOf: file) else { settings = DataSettings(); return }
        if let loaded = DataSettings.decode(data) { settings = loaded; return }
        // Unreadable settings are set aside, never overwritten.
        try? FileManager.default.copyItem(at: file, to: Store.folder.appending(path: "data-sources-unreadable-\(Int(Date.now.timeIntervalSince1970)).json"))
        settings = DataSettings()
    }

    func observe(_ change: @escaping (_ old: DataSettings, _ new: DataSettings) -> Void) { observers.append(change) }

    private func save() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    /// Writes at once, before the app quits.
    func flush() {
        pending?.cancel()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(settings) else { return }
        try? data.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false))
    }
}
