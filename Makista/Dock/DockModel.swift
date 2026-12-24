import AppKit
import Observation
import SwiftUI

/// What one bar shows, worked out from the settings, the open apps and the pointer.
@MainActor @Observable final class DockModel {
    enum Drop: Equatable {
        case item(Int), widget(Int), onto(String)
    }

    var settings = DockSettings()
    var profileID = DockSettings.firstProfile
    /// The whole panel, from its top left corner.
    var canvas = CGSize(width: 800, height: 160)
    var pointer: CGPoint?
    var drop: Drop?
    /// The tile being dragged; its place closes up meanwhile.
    var dragged: String?
    var page = 0
    var isShown = true
    /// False while hidden, so that widgets and folders stop reading.
    var isMounted = true
    var isPreview = false
    /// Each widget's width for a height of 1, once drawn.
    var ratios: [UUID: CGFloat] = [:]

    var look: DockLook { settings.look }
    var behavior: DockBehavior { settings.behavior }
    var profile: DockProfile { settings.profile(profileID) }
    var isMirrored: Bool {
        #if APPSTORE
        return false
        #else
        guard look.edge == .bottom else { return false }
        return switch look.order { case .leftToRight: false; case .rightToLeft: true; case .language: Store.shared.settings.language.isPersian }
        #endif
    }

    static let margin: CGFloat = 8
    private var alongLength: CGFloat { look.edge.isSide ? canvas.height : canvas.width }

    // MARK: Layout

    struct Layout {
        var tiles: [DockTile] = []
        var arranged = DockArranged()
        var icon: CGFloat = 48
        /// The room between the paddings, across the bar.
        var inner: CGFloat = 48
        var pages: [Range<Int>] = []
        var page = 0
        /// Widgets that wait in the stack.
        var waiting: [PlacedWidget] = []
        func tile(_ id: String) -> DockTile? { tiles.first { $0.id == id } }
    }

    #if APPSTORE
    private func isInvitation(_ tile: DockTile) -> Bool { tile == .invitation }
    #else
    private func isInvitation(_ tile: DockTile) -> Bool { false }
    #endif

    private var sideLabel: CGFloat { look.labels == .always && look.edge.isSide ? 14 : 0 }
    private var underLabel: CGFloat { look.labels == .always && !look.edge.isSide ? 14 : 0 }
    static func faceHeight(_ icon: CGFloat) -> CGFloat { max(icon, 26) }

    /// Wide faces have no room on a bar that runs up the side.
    func shown(_ w: PlacedWidget) -> PlacedWidget {
        guard look.edge.isSide, w.size == .wide, DockWidgets.kind(w.kind)?.sizes.contains(.small) ?? false else { return w }
        var w = w; w.size = .small; return w
    }

    private func length(of w: PlacedWidget, _ icon: CGFloat) -> CGFloat {
        let ratio = ratios[w.id] ?? (shown(w).size == .wide ? 2.4 : 1), height = Self.faceHeight(icon)
        return look.edge.isSide ? height / max(1, ratio) + sideLabel : max(height * ratio, height * 0.6)
    }

    func layout(withDrop: Bool = true, pointer: Bool = true) -> Layout {
        let list = DockAppList.shared
        var items = settings.items(of: profileID), widgets = profile.widgets
        items.removeAll { $0.id.uuidString == dragged }
        widgets.removeAll { $0.id.uuidString == dragged }
        var apps = DockTile.apps(items: items, running: list.running.filter { DockTile.running($0).id != dragged }, recent: list.recent, behavior: behavior)
        if behavior.showsProfileSwitcher, settings.profiles.count > 1 { apps.append(.profiles) }
        #if APPSTORE
        if settings.items(of: profileID).isEmpty, !behavior.isLocked { apps.insert(.invitation, at: 0) }
        #endif
        if withDrop, case .item(let index)? = drop {
            let ids = Set(items.map(\.id.uuidString)), spots = apps.indices.filter { ids.contains(apps[$0].id) }
            let at = index > 0 && index <= spots.count ? spots[index - 1] + 1 : spots.first ?? 0
            apps.insert(.gap, at: at)
        }

        func appSlots(_ icon: CGFloat) -> [DockSlot] {
            apps.map { tile in
                let isLine = switch tile { case .divider: true; case .item(let i): i.kind == .separator; default: false }
                return isLine ? DockSlot(id: tile.id, kind: .fixed, length: max(3, icon * 0.1), plate: 0)
                    : tile == .gap ? DockSlot(id: tile.id, kind: .fixed, length: icon + sideLabel, plate: 0)
                    : isInvitation(tile) ? DockSlot(id: tile.id, kind: .fixed, length: look.edge.isSide ? icon + sideLabel : icon * 2.7, plate: 0)
                    : DockSlot(id: tile.id, kind: look.edge.isSide && sideLabel > 0 ? .fixed : .icon, length: icon + sideLabel, plate: 0)
            }
        }
        let apart = look.arrangement == .apart
        var measures = DockLayout.Measures(spacing: look.spacing, padding: look.padding, plateGap: look.plateGap, available: max(60, alongLength - Self.margin * 2),
                                           alignment: look.alignment, magnified: look.hover == .magnify ? look.magnified : nil)
        let between: CGFloat = apart ? look.padding * 2 + look.plateGap : look.spacing
        // In one bar a line divides the widgets from the apps.
        func line(_ icon: CGFloat) -> CGFloat { apart ? 0 : max(3, icon * 0.1) + look.spacing }
        func control(_ icon: CGFloat) -> CGFloat { behavior.overflow == .pages ? 14 : icon }
        let plan = DockLayout.plan(wanted: look.iconSize, available: measures.available, between: between,
                                   apps: { DockLayout.length(appSlots($0), measures) + (widgets.isEmpty ? 0 : (apps.isEmpty ? look.padding * 2 : 0) + (apart ? 0 : line($0))) },
                                   widgets: { icon in widgets.map { length(of: $0, icon) } }, control: control)

        let icon = plan.icon, face = Self.faceHeight(icon), pages = plan.pages
        let current = behavior.overflow == .pages ? min(page, max(0, pages.count - 1)) : 0
        let range = pages.indices.contains(current) ? pages[current] : 0..<0
        var here = widgets[range].map(DockTile.widget)
        if withDrop, case .widget(let index)? = drop { here.insert(.gap, at: min(max(0, index - range.lowerBound), here.count)) }
        if pages.count > 1 { here.append(behavior.overflow == .pages ? .pager : .more) }

        var number = 1
        var widgetSlots = here.map { tile -> DockSlot in
            defer { number += 1 }
            let length: CGFloat = switch tile {
            case .widget(let w): self.length(of: w, icon)
            case .pager: 14
            case .more: icon
            default: face
            }
            return DockSlot(id: tile.id, kind: .fixed, length: length, plate: apart ? number : 0)
        }
        var appSide = appSlots(icon)
        if !apart, !appSide.isEmpty, !widgetSlots.isEmpty {
            let line = DockTile.divider("widgets")
            let slot = DockSlot(id: line.id, kind: .fixed, length: max(3, icon * 0.1), plate: 0)
            if look.widgetSide == .after { here.insert(line, at: 0); widgetSlots.insert(slot, at: 0) } else { here.append(line); widgetSlots.append(slot) }
        }
        let after = look.widgetSide == .after
        let slots = after ? appSide + widgetSlots : widgetSlots + appSide
        appSide = []
        // An always-visible name under a growing icon would be left behind.
        if sideLabel > 0 { measures.magnified = nil }
        let along = pointer && drop == nil ? self.pointer.map { self.along($0) - Self.margin } : nil
        return Layout(tiles: after ? apps + here : here + apps, arranged: DockLayout.arrange(slots, measures, pointer: along), icon: icon,
                      inner: widgets.isEmpty ? icon : max(icon, face), pages: pages, page: current,
                      waiting: behavior.overflow == .stack && pages.count > 1 ? Array(widgets[range.upperBound...]) : [])
    }

    // MARK: From measures to points

    func thickness(_ l: Layout) -> CGFloat { l.inner + look.padding * 2 + underLabel }

    /// How deep the panel has to be for the bar, what grows out of it, and the names above.
    var depth: CGFloat {
        let l = layout(withDrop: false, pointer: false)
        let growth = look.hover == .magnify ? max(0, look.magnified - l.icon) : look.hover == .lift ? look.lift : 0
        return look.edgeGap + thickness(l) + growth + (look.edge.isSide ? 260 : 44)
    }

    func along(_ p: CGPoint) -> CGFloat { look.edge.isSide ? p.y : isMirrored ? canvas.width - p.x : p.x }
    func cross(_ p: CGPoint) -> CGFloat { switch look.edge { case .bottom: canvas.height - p.y; case .left: p.x; case .right: canvas.width - p.x } }

    func rect(_ place: DockArranged.Place, cross: CGFloat, depth: CGFloat) -> CGRect {
        let start = place.start + Self.margin
        return switch look.edge {
        case .bottom: CGRect(x: isMirrored ? canvas.width - start - place.length : start, y: canvas.height - cross - depth, width: place.length, height: depth)
        case .left: CGRect(x: cross, y: start, width: depth, height: place.length)
        case .right: CGRect(x: canvas.width - cross - depth, y: start, width: depth, height: place.length)
        }
    }

    func plateRect(_ plate: Int, _ l: Layout) -> CGRect { l.arranged.plates[plate].map { rect($0, cross: look.edgeGap, depth: thickness(l)) } ?? .zero }
    func barRect(_ l: Layout) -> CGRect { rect(l.arranged.extent, cross: look.edgeGap, depth: thickness(l)) }

    func tileRect(_ tile: DockTile, _ l: Layout) -> CGRect {
        guard let place = l.arranged.places[tile.id] else { return .zero }
        let bottom = look.edgeGap + look.padding + underLabel
        switch tile {
        case .divider, .gap, .pager: return rect(place, cross: bottom, depth: l.inner)
        case .item(let i) where i.kind == .separator: return rect(place, cross: bottom, depth: l.inner)
        #if APPSTORE
        case .invitation: return rect(place, cross: bottom + max(0, (l.inner - l.icon) / 2), depth: l.icon)
        #endif
        case .widget:
            var r = rect(place, cross: bottom + (l.inner - Self.faceHeight(l.icon)) / 2, depth: Self.faceHeight(l.icon))
            r.size.height -= sideLabel
            return r
        default:
            let size = place.length - sideLabel, still = max(0, (l.inner - l.icon) / 2)
            var r = rect(place, cross: bottom + still, depth: size)
            if sideLabel > 0 { r.size.height = size }
            return r
        }
    }

    func contains(_ p: CGPoint, _ l: Layout) -> Bool {
        guard !l.tiles.isEmpty else { return false }
        let a = along(p) - Self.margin, c = cross(p), e = l.arranged.extent
        let growth = pointer == nil ? 0 : look.hover == .magnify ? max(0, look.magnified - l.icon) : look.hover == .lift ? look.lift : 0
        return a >= e.start && a <= e.start + e.length && c >= -4 && c <= look.edgeGap + thickness(l) + growth
    }

    /// The tile under a point, counting half the space on each side.
    func tile(at p: CGPoint, _ l: Layout) -> DockTile? {
        guard contains(p, l) else { return nil }
        let a = along(p) - Self.margin, half = max(look.spacing, 4) / 2
        return l.tiles.first { tile in
            guard let place = l.arranged.places[tile.id] else { return false }
            if case .gap = tile { return false }
            return a >= place.start - half && a <= place.start + place.length + half
        }
    }

    // MARK: Drops

    /// Where something let go at this point would land among the user's items. Counted without the gap, so the gap never moves its own target.
    func itemIndex(at p: CGPoint) -> Int {
        let l = layout(withDrop: false, pointer: false), a = along(p) - Self.margin
        return settings.items(of: profileID).filter { $0.id.uuidString != dragged }.filter { (l.arranged.places[$0.id.uuidString]?.center ?? .infinity) < a }.count
    }

    /// The same among all widgets, those on earlier pages included.
    func widgetIndex(at p: CGPoint) -> Int {
        let l = layout(withDrop: false, pointer: false), a = along(p) - Self.margin
        let range = l.pages.indices.contains(l.page) ? l.pages[l.page] : 0..<0
        let here = l.tiles.compactMap { if case .widget(let w) = $0 { w } else { nil } }
        return range.lowerBound + here.filter { (l.arranged.places[$0.id.uuidString]?.center ?? .infinity) < a }.count
    }

    // MARK: Words

    func title(_ tile: DockTile) -> String {
        switch tile {
        case .item(let i): i.kind == .separator ? "" : i.name
        case .running(let a), .recent(let a): a.name
        case .widget(let w): DockWidgets.kind(w.kind)?.title ?? t("Unknown widget", "ابزارک ناشناخته")
        #if !APPSTORE
        case .trash: t("Trash", "سطل زباله")
        #else
        case .invitation: "Add apps and folders, or drag them here"
        #endif
        case .pager: t("More widgets", "ابزارک‌های بیشتر")
        case .more: t("More widgets", "ابزارک‌های بیشتر")
        case .profiles: profile.displayName
        case .divider, .gap: ""
        }
    }
}
