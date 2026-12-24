import MakistaKit
import SwiftUI

extension SharedColor { var paint: Color { Color(.sRGB, red: red, green: green, blue: blue) } }

extension DockLook {
    func animation(_ still: Bool) -> Animation? { still || motion <= 0 ? nil : .spring(response: 0.28 / motion, dampingFraction: 0.82) }
}

/// The glass behind apps and widgets.
struct DockPlate: View {
    let look: DockLook

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: look.radius, style: .continuous)
        ZStack {
            switch look.material {
            case .glass: Color.clear.glass(look.radius)
            case .frosted: shape.fill(.ultraThinMaterial).overlay(shape.strokeBorder(.primary.opacity(0.12)))
            case .solid: shape.fill(Color(nsColor: .windowBackgroundColor)).overlay(shape.strokeBorder(.primary.opacity(0.12)))
            }
            if let tint = look.tint { shape.fill(tint.paint.opacity(look.tintStrength)) }
        }
        .opacity(look.opacity)
        // Clear glass would let clicks through to the window below; this much color doesn't show but takes them.
        .background(shape.fill(.black.opacity(0.05)))
    }
}

/// The bar itself. It only draws: `DockHost` handles the mouse for all of it.
struct DockBarView: View {
    let model: DockModel
    var act: (DockTile, DockGesture) -> Void = { _, _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if model.isMounted { bar }
        }
        .frame(width: model.canvas.width, height: model.canvas.height)
        .environment(\.layoutDirection, .leftToRight)
        .environment(\.locale, Store.shared.settings.language.locale)
    }

    private var bar: some View {
        let l = model.layout(), look = model.look, motion = look.animation(reduceMotion)
        let hovered = model.pointer.flatMap { model.tile(at: $0, l) }
        return ZStack(alignment: .topLeading) {
            ForEach(l.arranged.plates.keys.sorted(), id: \.self) { plate in
                DockPlate(look: look).placed(model.plateRect(plate, l))
            }
            ForEach(l.tiles) { tile in
                DockTileView(model: model, tile: tile, isHovered: hovered == tile, icon: l.icon, pages: l.pages.count, page: l.page)
                    .placed(lifted(model.tileRect(tile, l), tile, hovered))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(model.title(tile))
                    .accessibilityValue(copies(tile) ? t("Copying…", "در حال کپی…") : "")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHidden(model.title(tile).isEmpty)
                    .accessibilityAction { act(tile, .click) }
                    .accessibilityAction(named: t("Show menu", "نمایش منو")) { act(tile, .menu) }
            }
            if let hovered, model.drop == nil { name(hovered, l) }
        }
        .offset(hiddenOffset(l))
        .opacity(model.isShown ? 1 : 0)
        .animation(motion, value: l.arranged)
        .animation(motion, value: hovered?.id)
        .animation(motion, value: model.isShown)
    }

    private func copies(_ tile: DockTile) -> Bool { if case .item(let i) = tile, i.kind == .folder { DockTrash.isFilling(i.path) } else { false } }

    private func lifted(_ r: CGRect, _ tile: DockTile, _ hovered: DockTile?) -> CGRect {
        guard model.look.hover == .lift, tile == hovered else { return r }
        switch tile {
        case .divider, .gap, .pager, .widget: return r
        case .item(let i) where i.kind == .separator: return r
        default: break
        }
        let d = model.look.lift
        return switch model.look.edge { case .bottom: r.offsetBy(dx: 0, dy: -d); case .left: r.offsetBy(dx: d, dy: 0); case .right: r.offsetBy(dx: -d, dy: 0) }
    }

    private func hiddenOffset(_ l: DockModel.Layout) -> CGSize {
        guard !model.isShown else { return .zero }
        let d = model.look.edgeGap + model.thickness(l)
        return switch model.look.edge { case .bottom: CGSize(width: 0, height: d); case .left: CGSize(width: -d, height: 0); case .right: CGSize(width: d, height: 0) }
    }

    @ViewBuilder private func name(_ tile: DockTile, _ l: DockModel.Layout) -> some View {
        let title = model.title(tile)
        if !title.isEmpty, model.look.labels == .onHover || (model.look.hover == .name && model.look.labels != .always) {
            let r = lifted(model.tileRect(tile, l), tile, tile), bar = model.barRect(l), wide = model.canvas.width
            let label = Text(title).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle).padding(.horizontal, 10).frame(height: 24).background { Color.clear.glass(12) }
            Group {
                switch model.look.edge {
                case .bottom:
                    label.frame(width: 280).position(x: min(max(r.midX, 60), wide - 60), y: min(r.minY, bar.minY) - 18)
                case .left:
                    // Beside an upright bar a name starts at the bar, however long it is.
                    let x = max(r.maxX, bar.maxX) + 8, room = max(40, wide - x)
                    label.frame(width: room, alignment: .leading).position(x: x + room / 2, y: r.midY)
                case .right:
                    let room = max(40, min(r.minX, bar.minX) - 8)
                    label.frame(width: room, alignment: .trailing).position(x: room / 2, y: r.midY)
                }
            }
            .allowsHitTesting(false).accessibilityHidden(true).transition(.opacity)
        }
    }
}

private extension View {
    func placed(_ r: CGRect) -> some View { frame(width: max(0, r.width), height: max(0, r.height)).position(x: r.midX, y: r.midY) }
}

struct DockTileView: View {
    let model: DockModel
    let tile: DockTile
    let isHovered: Bool
    let icon: CGFloat
    let pages: Int
    let page: Int
    private let apps = DockAppList.shared

    var body: some View {
        content
            .brightness(model.drop == .onto(tile.id) ? -0.25 : 0)
            .overlay(alignment: .bottom) { caption }
            .overlay(alignment: dotSide) { dot }
    }

    @ViewBuilder private var content: some View {
        switch tile {
        case .item(let item):
            switch item.kind {
            case .separator: line
            case .app: app(DockIcons.icon(item), running: apps.isRunning(item), key: item.bundleID ?? item.path, missing: item.url == nil)
            case .folder: DockFolderFace(item: item, isLive: !model.isPreview)
            case .file: picture(DockIcons.icon(item)).overlay { if item.url == nil { missingMark } }
            }
        case .running(let a): app(DockIcons.icon(a.path), running: a, key: a.id, missing: false)
        case .recent(let a): app(DockIcons.icon(a.path), running: nil, key: a.id, missing: false)
        case .divider: line
        #if !APPSTORE
        case .trash: DockTrashFace()
        #else
        case .invitation: DockInvitation(isSide: model.look.edge.isSide, isHovered: isHovered)
        #endif
        case .widget(let w): DockFace(model: model, widget: w, height: DockModel.faceHeight(icon))
        case .pager:
            let dots = ForEach(0..<max(pages, 1), id: \.self) { i in
                Circle().fill(.primary.opacity(i == page ? 0.85 : 0.3)).frame(width: 5, height: 5)
            }
            Group { if model.look.edge.isSide { HStack(spacing: 5) { dots } } else { VStack(spacing: 5) { dots } } }.frame(maxWidth: .infinity, maxHeight: .infinity)
        case .more: symbol("square.stack.3d.up")
        case .profiles: symbol(model.profile.symbol)
        case .gap: Color.clear
        }
    }

    private func symbol(_ name: String) -> some View {
        GeometryReader { g in
            Image(systemName: name).font(.system(size: g.size.width * 0.46)).frame(width: g.size.width, height: g.size.height)
        }
    }

    private func picture(_ image: NSImage) -> some View { Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit) }
    private var missingMark: some View { Image(systemName: "questionmark.circle.fill").font(.system(size: icon * 0.4)).foregroundStyle(.white, .gray) }

    private func app(_ image: NSImage, running: DockApp?, key: String, missing: Bool) -> some View {
        picture(image)
            .opacity(model.behavior.dimsHidden && running?.running?.isHidden == true ? 0.6 : 1)
            .overlay { if missing { missingMark } }
            #if !APPSTORE
            .overlay(alignment: .topTrailing) { badge }
            #endif
            .modifier(Bounce(isOn: model.behavior.bounces && model.look.motion > 0 && apps.launching.contains(key), edge: model.look.edge, height: icon * 0.35))
    }

    private var line: some View {
        GeometryReader { g in
            let side = model.look.edge.isSide
            Capsule().fill(.primary.opacity(0.22))
                .frame(width: side ? g.size.width * 0.7 : 1, height: side ? 1 : g.size.height * 0.7)
                .frame(width: g.size.width, height: g.size.height)
        }
    }

    #if !APPSTORE
    private var path: String? {
        switch tile {
        case .item(let i) where i.kind == .app: i.url?.plainPath
        case .running(let a): a.path
        default: nil
        }
    }
    #endif

    #if !APPSTORE
    @ViewBuilder private var badge: some View {
        if model.behavior.showsBadges, let path, let text = DockController.shared.badges[path] {
            Text(verbatim: Int(text).map { number($0) } ?? text).font(.system(size: max(8, icon * 0.2), weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                .padding(.horizontal, max(3, icon * 0.08)).frame(minWidth: max(12, icon * 0.32), minHeight: max(12, icon * 0.32)).background(.red, in: .capsule)
                .offset(x: icon * 0.08, y: -icon * 0.06)
        }
    }
    #endif

    // MARK: Dots and names

    private var isOpen: Bool {
        switch tile {
        case .item(let i): i.kind == .app && apps.isRunning(i) != nil
        case .running: true
        default: false
        }
    }
    private var dotSide: Alignment { switch model.look.edge { case .bottom: .bottom; case .left: .leading; case .right: .trailing } }
    @ViewBuilder private var dot: some View {
        if model.behavior.showsDots, isOpen {
            let d = min(max(icon * 0.08, 3), 6), out = model.look.padding / 2 + d / 2 + (model.look.labels == .always && model.look.edge == .bottom ? 14 : 0)
            let up = isHovered && model.look.hover == .lift ? model.look.lift : 0
            Circle().fill(.primary.opacity(0.7)).frame(width: d, height: d)
                .offset(x: model.look.edge == .left ? -out - up : model.look.edge == .right ? out + up : 0, y: model.look.edge == .bottom ? out + up : 0)
        }
    }

    @ViewBuilder private var caption: some View {
        let title = tile == .pager ? "" : model.title(tile)
        if model.look.labels == .always, !title.isEmpty {
            Text(title).font(.system(size: 9.5)).lineLimit(1).truncationMode(.tail).frame(width: max(icon + model.look.spacing - 2, 20), height: 12).offset(y: 13)
        }
    }

    private struct Bounce: ViewModifier {
        let isOn: Bool, edge: DockEdge, height: CGFloat
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        func body(content: Content) -> some View {
            if isOn, !reduceMotion {
                content.phaseAnimator([0.0, 1.0]) { view, up in
                    view.offset(x: edge == .left ? up * height : edge == .right ? -up * height : 0, y: edge == .bottom ? -up * height : 0)
                } animation: { up in up == 1 ? .easeOut(duration: 0.3) : .easeIn(duration: 0.3) }
            } else { content }
        }
    }
}

#if APPSTORE
/// Where the apps will be. A click offers what can be added.
private struct DockInvitation: View {
    let isSide: Bool, isHovered: Bool
    var body: some View {
        GeometryReader { g in
            let shape = RoundedRectangle(cornerRadius: g.size.height * 0.24, style: .continuous)
            HStack(spacing: g.size.height * 0.14) {
                Image(systemName: "plus").font(.system(size: g.size.height * 0.34, weight: .semibold))
                if !isSide { Text(verbatim: "Add apps").font(.system(size: g.size.height * 0.27, weight: .medium)).lineLimit(1).minimumScaleFactor(0.6) }
            }
            .foregroundStyle(.secondary)
            .frame(width: g.size.width, height: g.size.height)
            .background(shape.fill(.primary.opacity(isHovered ? 0.12 : 0.04)))
            .overlay(shape.inset(by: 0.75).stroke(.primary.opacity(0.3), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
        }
    }
}
#endif

/// A widget's face, with its width reported back so the bar can make room.
struct DockFace: View {
    let model: DockModel
    let widget: PlacedWidget
    let height: CGFloat

    var body: some View {
        if let kind = DockWidgets.kind(widget.kind) {
            GeometryReader { g in
                Self.face(kind, model.shown(widget), height)
                    .environment(\.layoutDirection, Store.shared.settings.language.direction)
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                        // In steps, and shrinking only by more than one: a new width can change the icons' size, which rounds the width anew.
                        let ratio = (width / max(height, 1) * 20).rounded(.up) / 20, now = model.ratios[widget.id] ?? 0
                        if width > 0, ratio > now + 0.001 || ratio < now - 0.051 { model.ratios[widget.id] = ratio }
                    }
                    .scaleEffect(model.look.edge.isSide ? min(1, g.size.width / max(1, height * (model.ratios[widget.id] ?? 1))) : 1)
                    .frame(width: g.size.width, height: g.size.height)
            }
            .contentShape(.rect)
        } else {
            Image(systemName: "questionmark.square.dashed").font(.system(size: height * 0.5)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    static func face<W: DockWidget>(_ kind: W.Type, _ widget: PlacedWidget, _ height: CGFloat) -> AnyView { AnyView(kind.face(widget, height: height)) }
}

#if !APPSTORE
struct DockTrashFace: View {
    @State private var isFull: Bool?
    var body: some View {
        Image(nsImage: NSImage(named: isFull == true ? NSImage.trashFullName : NSImage.trashEmptyName) ?? NSImage()).resizable().aspectRatio(contentMode: .fit)
            .task {
                // The Trash sends no notice an ordinary app may hear, so its size is looked at now and then while on screen.
                while !Task.isCancelled {
                    isFull = await Task.detached { DockIcons.trashIsFull() }.value
                    try? await Task.sleep(for: .seconds(5), tolerance: .seconds(2))
                }
            }
    }
}
#endif

/// A folder's icon: the folder, or its newest item, with a bar while something downloads into it.
struct DockFolderFace: View {
    let item: DockItem
    let isLive: Bool
    @State private var newest: URL?

    /// Only the folder already chosen for downloads is followed, so nothing here asks for access.
    private var isDownloads: Bool { isLive && item.folder.mayRead && DataStore.shared.settings.downloads.folder?.url.plainPath == item.path }

    var body: some View {
        let shown = item.folder.face == .newest && item.folder.mayRead ? newest.map { DockIcons.icon($0.plainPath) } : nil
        Image(nsImage: shown ?? DockIcons.icon(item)).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            .overlay { if item.url == nil { Image(systemName: "questionmark.circle.fill").font(.title2).foregroundStyle(.white, .gray) } }
            .overlay(alignment: .bottom) {
                if DockTrash.isFilling(item.path) { ProgressView().progressViewStyle(.linear).padding(.horizontal, 4) } else if isDownloads { DownloadBar() }
            }
            .task(id: item) {
                guard item.folder.face == .newest, item.folder.mayRead, let url = item.url else { newest = nil; return }
                let hidden = item.folder.showsHidden
                @MainActor func look() async { newest = try? await offMain { try DownloadScan.items(in: url, showsHidden: hidden).first { !$0.isPartial }?.url } }
                await look()
                guard isLive else { return }
                let watcher = FolderWatcher([url]) { Task { await look() } }
                while !Task.isCancelled { try? await Task.sleep(for: .seconds(86_400)) }
                watcher?.stop()
            }
    }

    private struct DownloadBar: View {
        private let downloads = DownloadsData.shared
        var body: some View {
            Group {
                if let item = downloads.inProgress.first {
                    // Without a known total the bar only says that something is on its way.
                    Group { if let share = item.progress { ProgressView(value: share) } else { ProgressView() } }.progressViewStyle(.linear).padding(.horizontal, 4)
                        .accessibilityLabel(t("Downloading \(item.name)", "در حال دانلود \(item.name)"))
                } else { Color.clear.frame(height: 1) }
            }
            .task { await downloads.watch() }
        }
    }
}
