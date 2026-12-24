import AppKit
import MakistaKit
import SwiftUI

enum DockEdge: String, Codable, CaseIterable { case bottom, left, right; var isSide: Bool { self != .bottom } }
enum DockArrangement: String, Codable, CaseIterable { case oneBar, apart }
enum DockHover: String, Codable, CaseIterable { case lift, magnify, name }
enum DockLabels: String, Codable, CaseIterable { case onHover, always, never }
enum DockMaterial: String, Codable, CaseIterable { case glass, frosted, solid }
enum DockAlignment: String, Codable, CaseIterable { case start, center, end }
#if !APPSTORE
enum DockOrder: String, Codable, CaseIterable { case language, leftToRight, rightToLeft }
#endif
#if APPSTORE
enum DockHiding: String, Codable, CaseIterable { case never, always }
#else
enum DockHiding: String, Codable, CaseIterable { case smart, always, never }
#endif
#if !APPSTORE
enum DockActiveClick: String, Codable, CaseIterable { case hide, windows, nothing }
#endif
enum DockOverflow: String, Codable, CaseIterable { case pages, stack }
enum DockDisplays: String, Codable, CaseIterable { case main, all, chosen }
enum DockWidgetSide: String, Codable, CaseIterable { case after, before }

struct DockLook: Codable, Equatable {
    var edge = DockEdge.bottom
    var arrangement = DockArrangement.apart
    var alignment = DockAlignment.center
    #if !APPSTORE
    var order = DockOrder.language
    #endif
    #if !APPSTORE
    var widgetSide = DockWidgetSide.after
    #else
    var widgetSide = DockWidgetSide.before
    #endif
    var iconSize = 48.0
    var hover = DockHover.lift
    var lift = 8.0
    var magnified = 76.0
    var labels = DockLabels.onHover
    var spacing = 8.0
    var padding = 9.0
    var radius = 20.0
    var edgeGap = 6.0
    var plateGap = 8.0
    var material = DockMaterial.glass
    var opacity = 1.0
    var tint: SharedColor?
    var tintStrength = 0.25
    /// 1 is the usual pace; 0 turns movement off.
    var motion = 1.0

    static let iconSizes = 16.0...128.0
}

struct DockBehavior: Codable, Equatable {
    #if !APPSTORE
    var hiding = DockHiding.smart
    #else
    var hiding = DockHiding.never
    #endif
    var revealDelay = 0.1
    var hideDelay = 0.4
    var revealThickness = 2.0
    #if !APPSTORE
    var overFullScreen = true
    #else
    var overFullScreen = false
    #endif
    var displays = DockDisplays.main
    var chosenDisplays: [String] = []
    #if !APPSTORE
    var showsRunning = true
    #else
    var showsRunning = false
    #endif
    var showsDots = true
    /// Icons of apps the user has hidden are drawn fainter.
    var dimsHidden = false
    var showsRecent = false
    var recentCount = 3
    #if !APPSTORE
    var showsBadges = true
    var listsWindows = true
    var activeClick = DockActiveClick.hide
    #endif
    #if !APPSTORE
    var bounces = true
    #else
    var bounces = false
    #endif
    #if !APPSTORE
    var showsTrash = true
    #endif
    var autoSeparators = true
    var showsProfileSwitcher = false
    var holdDuration = 0.4
    var overflow = DockOverflow.pages
    var isLocked = false
    var toggleShortcut: KeyCombo?
    var nextProfileShortcut: KeyCombo?
}

struct DockFolderView: Codable, Hashable {
    enum Layout: String, Codable, CaseIterable { case grid, days }
    enum Sort: String, Codable, CaseIterable { case added, name, kind, size }
    enum Face: String, Codable, CaseIterable { case folder, newest }
    enum Click: String, Codable, CaseIterable { case card, finder }
    var layout = Layout.grid
    var sort = Sort.added
    var face = Face.folder
    var click = Click.card
    var limit = 60
    var showsHidden = false
    var showsFreeSpace = true
    /// macOS asks before an app looks into Downloads, Desktop and the like. True once the user chose this
    /// folder in the open panel, dropped it here, or pressed the button that says so.
    var mayRead = false
}

/// Something the user keeps in the Dock.
struct DockItem: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case app, folder, file, separator }
    var id = UUID()
    var kind: Kind
    var bundleID: String?
    var path = ""
    var name = ""
    var folder = DockFolderView()
    #if APPSTORE
    /// Lets the sandbox open it again after a relaunch. Nil for the Mac's own apps, which need none.
    var bookmark: Data?
    #endif

    static func separator() -> DockItem { DockItem(kind: .separator) }

    /// Nil for what a Dock can't hold.
    init?(url: URL, chosen: Bool) {
        var isFolder: ObjCBool = false
        let path = url.path(percentEncoded: false)
        guard url.isFileURL, FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) else { return nil }
        self.path = url.plainPath
        if url.pathExtension.lowercased() == "app" {
            kind = .app
            bundleID = Bundle(url: url)?.bundleIdentifier
            name = FileManager.default.displayName(atPath: path)
            if name.hasSuffix(".app") { name.removeLast(4) }
        } else {
            kind = isFolder.boolValue ? .folder : .file
            name = url.lastPathComponent
            folder.mayRead = chosen
        }
        #if APPSTORE
        if kind != .app || !FileManager.default.isReadableFile(atPath: path) || !["/Applications/", "/System/"].contains(where: path.hasPrefix) { bookmark = KeptFile.bookmark(url) }
        folder.mayRead = bookmark != nil
        #endif
    }

    init(kind: Kind, bundleID: String? = nil, path: String = "", name: String = "") {
        self.kind = kind; self.bundleID = bundleID; self.path = path; self.name = name
    }

    /// Where it is now. An app that moved is found again by its identifier. Never waits for a server.
    @MainActor var url: URL? {
        if kind == .separator { return nil }
        #if APPSTORE
        // Being there says nothing in a sandbox, where closed files can be seen as well. Only the bookmark opens it, also when its
        // disk came after Makista, or when it was moved. What lies on a server is opened away from the main thread, see `KeptAccess`.
        if let bookmark, !DockFar.isFar(path), let url = KeptFile.find(bookmark), FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) { return url }
        #endif
        if DockFar.shared.exists(path) { return URL(filePath: path) }
        #if APPSTORE
        // The server has answered that it isn't there, so it may have been moved.
        if let bookmark, DockFar.isFar(path), let url = KeptFile.find(bookmark), FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) { return url }
        #endif
        return bundleID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
    }

    func isSame(as other: DockItem) -> Bool {
        guard kind == other.kind, kind != .separator else { return false }
        if let bundleID, kind == .app { return bundleID == other.bundleID }
        return path == other.path
    }
}

/// One of up to nine Docks. Its look is shared; its widgets are its own and its apps can be.
struct DockProfile: Codable, Equatable, Identifiable {
    var id = UUID()
    var name = ""
    var symbol = "square.grid.2x2"
    var widgets: [PlacedWidget] = []
    /// Nil shows the apps all Docks share.
    var ownItems: [DockItem]?
    var shortcut: KeyCombo?
    var displays: [String] = []
    var frontApps: [String] = []

    @MainActor var displayName: String { name.isEmpty ? t("My \(Bar.en)", "\(Bar.fa) من") : name }
}

struct DockSettings: Codable, Equatable {
    static let profileLimit = 9
    /// Fixed, so two fresh settings are equal.
    static let firstProfile = UUID(uuid: (0x4D, 0x61, 0x6B, 0x69, 0x6E, 0x6F, 0x40, 0x01, 0x80, 0, 0, 0, 0, 0, 0, 1))

    var enabled = false
    var look = DockLook()
    var behavior = DockBehavior()
    /// Apps, folders, files and separators that every Dock shares.
    var items: [DockItem] = []
    var hasImported = false
    var profiles = [DockProfile(id: DockSettings.firstProfile)]
    /// The Dock the user picked last. Rules can put another one on screen for a while.
    var current = DockSettings.firstProfile
    #if !APPSTORE
    /// Hides the Mac's own Dock while Makista's is on.
    var hidesMacDock = false
    #endif

    func profile(_ id: UUID) -> DockProfile { profiles.first { $0.id == id } ?? profiles.first ?? DockProfile(id: Self.firstProfile) }
    func items(of id: UUID) -> [DockItem] { profile(id).ownItems ?? items }

    /// Changes the list a Dock really shows: its own, or the one all share.
    mutating func editItems(of id: UUID, _ change: (inout [DockItem]) -> Void) {
        if let i = profiles.firstIndex(where: { $0.id == id }), var own = profiles[i].ownItems { change(&own); profiles[i].ownItems = own } else { change(&items) }
    }
    mutating func editProfile(_ id: UUID, _ change: (inout DockProfile) -> Void) {
        if let i = profiles.firstIndex(where: { $0.id == id }) { change(&profiles[i]) }
    }

    /// Which Dock a display shows. What the user just picked wins until the front app changes, then the
    /// front app's rule, then the display's, then the last pick.
    func resolve(display: String, front: String?, picked: UUID?) -> UUID {
        if let picked, profiles.contains(where: { $0.id == picked }) { return picked }
        if let front, let match = profiles.first(where: { $0.frontApps.contains(front) }) { return match.id }
        if let match = profiles.first(where: { $0.displays.contains(display) }) { return match.id }
        return profile(current).id
    }
}

// MARK: Reading older and damaged files

extension DockLook {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        func within(_ key: CodingKeys, _ now: Double, _ range: ClosedRange<Double>) -> Double {
            let v = c.read(key, now)
            return v.isFinite ? min(max(v, range.lowerBound), range.upperBound) : now
        }
        edge = c.read(.edge, edge); arrangement = c.read(.arrangement, arrangement); alignment = c.read(.alignment, alignment)
        #if !APPSTORE
        order = c.read(.order, order)
        #endif
        widgetSide = c.read(.widgetSide, widgetSide)
        iconSize = within(.iconSize, iconSize, Self.iconSizes)
        hover = c.read(.hover, hover); lift = within(.lift, lift, 0...40); magnified = within(.magnified, magnified, Self.iconSizes)
        labels = c.read(.labels, labels)
        spacing = within(.spacing, spacing, 0...40); padding = within(.padding, padding, 4...40); radius = within(.radius, radius, 0...64)
        edgeGap = within(.edgeGap, edgeGap, 0...80); plateGap = within(.plateGap, plateGap, 0...60)
        material = c.read(.material, material); opacity = within(.opacity, opacity, 0...1)
        tint = c.read(.tint, tint); tintStrength = within(.tintStrength, tintStrength, 0...1)
        motion = within(.motion, motion, 0...2)
    }
}

extension DockBehavior {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        hiding = c.read(.hiding, hiding)
        revealDelay = min(max(c.read(.revealDelay, revealDelay), 0), 5); hideDelay = min(max(c.read(.hideDelay, hideDelay), 0), 10)
        revealThickness = min(max(c.read(.revealThickness, revealThickness), 1), 20)
        overFullScreen = c.read(.overFullScreen, overFullScreen)
        displays = c.read(.displays, displays); chosenDisplays = c.readList(.chosenDisplays, chosenDisplays)
        showsRunning = c.read(.showsRunning, showsRunning); showsDots = c.read(.showsDots, showsDots); dimsHidden = c.read(.dimsHidden, dimsHidden)
        showsRecent = c.read(.showsRecent, showsRecent); recentCount = min(max(c.read(.recentCount, recentCount), 1), 10)
        #if !APPSTORE
        showsBadges = c.read(.showsBadges, showsBadges); listsWindows = c.read(.listsWindows, listsWindows)
        activeClick = c.read(.activeClick, activeClick); showsTrash = c.read(.showsTrash, showsTrash)
        #endif
        bounces = c.read(.bounces, bounces)
        autoSeparators = c.read(.autoSeparators, autoSeparators)
        showsProfileSwitcher = c.read(.showsProfileSwitcher, showsProfileSwitcher)
        holdDuration = min(max(c.read(.holdDuration, holdDuration), 0.2), 2)
        overflow = c.read(.overflow, overflow); isLocked = c.read(.isLocked, isLocked)
        toggleShortcut = c.read(.toggleShortcut, toggleShortcut); nextProfileShortcut = c.read(.nextProfileShortcut, nextProfileShortcut)
    }
}

extension DockFolderView {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        layout = c.read(.layout, layout); sort = c.read(.sort, sort); face = c.read(.face, face); click = c.read(.click, click)
        limit = min(max(c.read(.limit, limit), 5), 500); showsHidden = c.read(.showsHidden, showsHidden)
        showsFreeSpace = c.read(.showsFreeSpace, showsFreeSpace); mayRead = c.read(.mayRead, mayRead)
    }
}

extension DockItem {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(kind: try c.decode(Kind.self, forKey: .kind), bundleID: c.read(.bundleID, nil), path: c.read(.path, ""), name: c.read(.name, ""))
        id = c.read(.id, id); folder = c.read(.folder, folder)
        #if APPSTORE
        bookmark = c.read(.bookmark, nil)
        #endif
    }
}

extension DockProfile {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        id = c.read(.id, id); name = c.read(.name, name); symbol = c.read(.symbol, symbol)
        widgets = c.readList(.widgets, widgets)
        ownItems = c.contains(.ownItems) ? (try? c.decodeIfPresent([Lossy<DockItem>].self, forKey: .ownItems))?.compactMap(\.value) : nil
        shortcut = c.read(.shortcut, shortcut)
        displays = c.readList(.displays, displays); frontApps = c.readList(.frontApps, frontApps)
    }
}

extension DockSettings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        enabled = c.read(.enabled, enabled); look = c.read(.look, look); behavior = c.read(.behavior, behavior)
        items = c.readList(.items, items); hasImported = c.read(.hasImported, hasImported)
        let saved: [DockProfile] = c.readList(.profiles, profiles)
        if !saved.isEmpty { profiles = Array(saved.prefix(Self.profileLimit)) }
        current = c.read(.current, current)
        #if !APPSTORE
        hidesMacDock = c.read(.hidesMacDock, hidesMacDock)
        #endif
    }
}

// MARK: Presets

/// A ready set of widgets. Kinds are matched loosely, and one this copy of Makista doesn't have is left out.
struct DockPreset: Identifiable {
    let id: String
    let symbol: String
    let title: Words
    let about: Words
    let widgets: [(kinds: [String], size: WidgetSize)]

    #if APPSTORE
    private static let developer: [DockPreset] = []
    #else
    private static let developer = [
        DockPreset(id: "workshop", symbol: "hammer", title: Words("Workshop", "کارگاه کد"),
                   about: Words("Projects, servers, pull requests and AI limits.", "پروژه‌ها، سرورها، پول‌ریکوئست‌ها و سهمیهٔ هوش مصنوعی."),
                   widgets: [(["git"], .wide), (["github"], .small), (["devservers", "ports"], .small), (["containers", "docker"], .small), (["aiusage"], .wide), (["clipboard"], .small)])]
    #endif

    static let all: [DockPreset] = [
        DockPreset(id: "daily", symbol: "sun.horizon", title: Words("Day to Day", "روزمره"),
                   about: Words("The time, what’s next, what’s playing and the battery.", "ساعت، برنامهٔ بعدی، آهنگ در حال پخش و باتری."),
                   widgets: [(["clock"], .small), (["upnext"], .wide), (["nowplaying"], .wide), (["battery"], .small), (["shelf"], .small)])] + developer + [
        DockPreset(id: "deepwork", symbol: "scope", title: Words("Deep Work", "کار عمیق"),
                   about: Words("One list, one timer and a Mac that stays awake.", "یک فهرست، یک تایمر و مکی که بیدار می‌ماند."),
                   widgets: [(["pomodoro"], .wide), (["todo"], .wide), (["note", "notes"], .small), (["keepawake"], .small), (["upnext"], .small)]),
        DockPreset(id: "studydesk", symbol: "books.vertical", title: Words("Study Desk", "میز مطالعه"),
                   about: Words("Deadlines, sessions, a dictionary and a calculator.", "مهلت‌ها، نوبت‌های مطالعه، واژه‌نامه و ماشین‌حساب."),
                   widgets: [(["countdown"], .wide), (["pomodoro"], .small), (["dictionary"], .small), (["calculator"], .small), (["note", "notes"], .small), (["progress"], .small)]),
        DockPreset(id: "engineroom", symbol: "gauge.with.needle", title: Words("Engine Room", "اتاق فرمان"),
                   about: Words("Processor, memory, network, storage and battery.", "پردازنده، حافظه، شبکه، فضا و باتری."),
                   widgets: [(["activity"], .wide), (["network"], .wide), (["storage"], .small), (["battery"], .wide), (["sound"], .small)]),
    ]

    static func plain(_ id: String) -> String { id.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// Its widgets, reusing copies the user already set up. Copies of other kinds stay when they were set up.
    func apply(to current: [PlacedWidget], known: [(id: String, sizes: [WidgetSize])]) -> [PlacedWidget] {
        var rest = current, out: [PlacedWidget] = []
        for wanted in widgets {
            guard let kind = known.first(where: { wanted.kinds.contains(Self.plain($0.id)) }) else { continue }
            if let i = rest.firstIndex(where: { $0.kind == kind.id }) { out.append(rest.remove(at: i)); continue }
            out.append(PlacedWidget(kind: kind.id, size: kind.sizes.contains(wanted.size) ? wanted.size : kind.sizes.first ?? .small))
        }
        return out + rest.filter { !$0.options.isEmpty }
    }
}

@MainActor extension DockWidgets {
    static func kind(_ id: String) -> (any DockWidget.Type)? { all.first { $0.id == id } }
    static var known: [(id: String, sizes: [WidgetSize])] { all.map { ($0.id, $0.sizes) } }
}

#if !APPSTORE
/// The Mac's own Dock, read and never written.
enum MacDockList {
    static func items() -> [DockItem] {
        func list(_ key: String) -> [[String: Any]] {
            CFPreferencesCopyAppValue(key as CFString, "com.apple.dock" as CFString) as? [[String: Any]] ?? []
        }
        let apps = parse(list("persistent-apps")), others = parse(list("persistent-others"))
        return apps + others
    }

    static func parse(_ tiles: [[String: Any]]) -> [DockItem] {
        tiles.compactMap { tile in
            let type = tile["tile-type"] as? String ?? ""
            if type.contains("spacer") { return .separator() }
            guard let data = tile["tile-data"] as? [String: Any], let file = data["file-data"] as? [String: Any],
                  let text = file["_CFURLString"] as? String else { return nil }
            // Old entries hold a plain path instead of an address.
            guard let url = (file["_CFURLStringType"] as? NSNumber)?.intValue == 0 ? URL(filePath: text) : URL(string: text), url.isFileURL else { return nil }
            let bundleID = data["bundle-identifier"] as? String, label = data["file-label"] as? String
            if type == "file-tile", url.pathExtension == "app" || bundleID != nil {
                // Safari's address points into a sealed volume; its identifier gives the usual place.
                let place = bundleID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) } ?? url
                guard var item = DockItem(url: place, chosen: false) else { return nil }
                if let label { item.name = label }
                return item
            }
            guard var item = DockItem(url: url, chosen: false) else { return nil }
            if let label { item.name = label }
            return item
        }
    }
}
#endif

extension DockSettings {
    #if APPSTORE
    /// What the bar begins with: widgets that need no permission. Apps and folders are the user's to add.
    /// Made once, so that the preview and the bar mean the same copies.
    private static let firstWidgets = [PlacedWidget(kind: "clock", options: ["style": "analog"]), PlacedWidget(kind: "todo", size: .wide), PlacedWidget(kind: "timer"),
                                       PlacedWidget(kind: "note"), PlacedWidget(kind: "shelf")]
    mutating func fillFirst() {
        hasImported = true
        guard items.isEmpty, profiles.allSatisfy({ $0.widgets.isEmpty && ($0.ownItems ?? []).isEmpty }) else { return }
        editProfile(current) { $0.widgets = Self.firstWidgets }
    }
    #else
    /// Adds what the Mac's Dock holds and this one doesn't.
    mutating func importMacDock(_ found: [DockItem] = MacDockList.items()) {
        hasImported = true
        for item in found where item.kind == .separator || !items.contains(where: { $0.isSame(as: item) }) { items.append(item) }
    }
    #endif

    /// Adds files the user chose or dropped. Dropping what is already there moves it.
    @discardableResult mutating func add(_ urls: [URL], to profile: UUID, at index: Int? = nil) -> Bool {
        let new = urls.compactMap { DockItem(url: $0, chosen: true) }
        guard !new.isEmpty else { return false }
        editItems(of: profile) { items in
            var at = min(max(index ?? items.count, 0), items.count)
            for var item in new {
                if let old = items.firstIndex(where: { $0.isSame(as: item) }) {
                    #if APPSTORE
                    let bookmark = item.bookmark
                    item = items.remove(at: old)
                    if bookmark != nil { item.bookmark = bookmark }
                    #else
                    item = items.remove(at: old)
                    #endif
                    item.folder.mayRead = true
                    if old < at { at -= 1 }
                }
                items.insert(item, at: at)
                at += 1
            }
        }
        return true
    }

    /// False when there are nine already.
    @discardableResult mutating func addProfile(_ p: DockProfile) -> Bool {
        guard profiles.count < Self.profileLimit else { return false }
        profiles.append(p)
        return true
    }

    /// The last one always stays.
    mutating func deleteProfile(_ id: UUID) {
        guard profiles.count > 1, let i = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles.remove(at: i)
        if current == id { current = profiles[min(i, profiles.count - 1)].id }
    }
}

extension DockItem {
    /// The same thing as an item of its own, for another list.
    var fresh: DockItem { var copy = self; copy.id = UUID(); return copy }
}

extension DockProfile {
    /// Everything but what brings the original up, which can't belong to two.
    func duplicate(named name: String) -> DockProfile {
        DockProfile(name: name, symbol: symbol, widgets: widgets.map { var w = $0; w.id = UUID(); return w }, ownItems: ownItems?.map(\.fresh))
    }
}
