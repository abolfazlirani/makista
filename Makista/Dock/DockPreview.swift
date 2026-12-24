import AppKit
import SwiftUI

/// The bar as it will look, drawn by the same view that draws the real one. Hovering works; clicks do nothing.
struct DockPreview: View {
    let settings: DockSettings
    let profile: UUID
    @State private var model = Self.empty()

    /// Nothing is drawn until the settings are in, so the bar doesn't slide in from somewhere else.
    private static func empty() -> DockModel { let m = DockModel(); m.isPreview = true; m.isMounted = false; return m }

    private var height: CGFloat { settings.look.edge.isSide ? 250 : 170 }

    var body: some View {
        GeometryReader { g in
            let canvas = canvas, bar = model.barRect(model.layout(withDrop: false, pointer: false)), scale = Self.scale(bar, settings.look.edge, in: g.size)
            let at = Self.origin(bar, settings.look.edge, canvas: canvas, view: CGSize(width: g.size.width / scale, height: g.size.height / scale))
            ZStack(alignment: .topLeading) {
                backdrop
                DockBarView(model: model).frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
                    .scaleEffect(scale, anchor: .topLeading).offset(x: -at.x * scale, y: -at.y * scale)
                    .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                    .environment(\.layoutDirection, .leftToRight)
            }
            .contentShape(.rect)
            .onContinuousHover { phase in
                if case .active(let p) = phase {
                    let point = CGPoint(x: p.x / scale + at.x, y: p.y / scale + at.y)
                    model.pointer = model.contains(point, model.layout()) ? point : nil
                } else { model.pointer = nil }
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .frame(height: height).clipShape(.rect(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.1)))
        .accessibilityElement(children: .ignore).accessibilityLabel(t("Preview of the \(Bar.en)", "پیش‌نمایش \(Bar.fa)"))
        .onAppear(perform: apply)
        .onChange(of: settings) { apply() }
        .onChange(of: profile) { apply() }
        .onAppear { DockAppList.shared.start() }
        .onDisappear { if !DockController.shared.settings.enabled { DockAppList.shared.stop() } }
    }

    private var backdrop: some View {
        LinearGradient(colors: [Color(red: 0.36, green: 0.53, blue: 0.66), Color(red: 0.62, green: 0.70, blue: 0.62), Color(red: 0.86, green: 0.76, blue: 0.62)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// As long as the real screen's edge, so what fits here fits there.
    private var canvas: CGSize {
        let screen = (NSScreen.screens.first?.visibleFrame.size) ?? CGSize(width: 1440, height: 860)
        return settings.look.edge.isSide ? CGSize(width: 460, height: screen.height) : CGSize(width: screen.width, height: 460)
    }

    private func apply() {
        var shown = settings
        // Before the first start the Dock is empty; this is what it will begin with.
        if !shown.hasImported, shown.items.isEmpty {
            #if APPSTORE
            shown.fillFirst()
            #else
            shown.importMacDock()
            #endif
        }
        model.canvas = canvas
        model.settings = shown
        model.profileID = profile
        model.isMounted = true
    }

    /// Full size where the bar fits, smaller where it doesn't.
    static func scale(_ bar: CGRect, _ edge: DockEdge, in view: CGSize) -> CGFloat {
        let along = edge.isSide ? (view.height - 20) / max(bar.height, 1) : (view.width - 28) / max(bar.width, 1)
        let across = edge.isSide ? (view.width * 0.5) / max(bar.width, 1) : (view.height * 0.7) / max(bar.height, 1)
        return min(1, max(0.1, min(along, across)))
    }

    /// The part of the screen to show: the bar in the middle, but never past the screen's end.
    static func origin(_ bar: CGRect, _ edge: DockEdge, canvas: CGSize, view: CGSize) -> CGPoint {
        func held(_ mid: CGFloat, _ part: CGFloat, _ whole: CGFloat) -> CGFloat { part >= whole ? (whole - part) / 2 : max(0, min(mid - part / 2, whole - part)) }
        return switch edge {
        case .bottom: CGPoint(x: held(bar.midX, view.width, canvas.width), y: canvas.height - view.height)
        case .left: CGPoint(x: 0, y: held(bar.midY, view.height, canvas.height))
        case .right: CGPoint(x: canvas.width - view.width, y: held(bar.midY, view.height, canvas.height))
        }
    }
}
