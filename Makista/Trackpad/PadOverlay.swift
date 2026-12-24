import AppKit
import MakistaKit
import PadKit
import SwiftUI

@MainActor @Observable final class OverlayModel {
    enum Content: Equatable {
        case slider(SliderKind, Double?)
        case buttons(Int?)
        case stroke([PadPoint])
        case apps([pid_t], Int)
        case message(symbol: String, text: String, good: Bool)
        case pad
    }
    var content: Content?
    var layout = PadLayout(name: "")
    var levels: [PadZone: Double] = [:]
    var stroke: [PadPoint] = []
    var finger: PadPoint?
    var selected: PadZone?
    var note: String?
    var scale = 1.0
}

/// The small panel that shows what the pad is doing. It never takes clicks or focus.
@MainActor final class PadOverlay {
    let model = OverlayModel()
    private var panel: NSPanel?
    private var hiding: Task<Void, Never>?
    private var place = PadDisplayPlace.bottom

    func show(_ content: OverlayModel.Content, place: PadDisplayPlace, scale: Double, for duration: Duration? = nil) {
        hiding?.cancel()
        model.content = content
        model.scale = scale
        self.place = place
        let panel = panel ?? make()
        self.panel = panel
        position(panel)
        if !panel.isVisible || panel.alphaValue < 1 {
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        }
        if let duration { hide(after: duration) }
    }

    func hide(after delay: Duration = .zero) {
        hiding?.cancel()
        hiding = Task { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled, let self, let panel = self.panel else { return }
            await NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().alphaValue = 0 }
            guard !Task.isCancelled else { return }
            panel.orderOut(nil)
            self.model.content = nil
        }
    }

    private func make() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.canHide = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.contentView = NSHostingView(rootView: OverlayView(model: model))
        return p
    }

    private func position(_ panel: NSPanel) {
        guard let view = panel.contentView else { return }
        view.layoutSubtreeIfNeeded()
        let size = view.fittingSize, mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        var origin: CGPoint
        switch place {
        case .bottom: origin = CGPoint(x: area.midX - size.width / 2, y: area.minY + 24)
        case .top: origin = CGPoint(x: area.midX - size.width / 2, y: area.maxY - size.height - 12)
        case .pointer: origin = CGPoint(x: mouse.x + 18, y: mouse.y - size.height - 18)
        }
        origin.x = min(max(origin.x, area.minX + 8), area.maxX - size.width - 8)
        origin.y = min(max(origin.y, area.minY + 8), area.maxY - size.height - 8)
        panel.setFrame(CGRect(origin: origin, size: size), display: true)
    }
}

struct OverlayView: View {
    let model: OverlayModel

    var body: some View {
        content
            .scaleEffect(model.scale)
            .frame(width: size.width * model.scale, height: size.height * model.scale)
            .padding(14)
            .environment(\.layoutDirection, .leftToRight)
            .environment(\.locale, Store.shared.settings.language.locale)
    }

    private var size: CGSize {
        switch model.content {
        case .slider: CGSize(width: 260, height: 52)
        case .buttons: CGSize(width: CGFloat(max(model.layout.buttons.count, 1)) * 78 + 16, height: 68)
        case .stroke: CGSize(width: 178, height: 124)
        case .apps(let pids, _): CGSize(width: min(CGFloat(pids.count), 9) * 60 + 20, height: 92)
        case .message: CGSize(width: 260, height: 52)
        case .pad: CGSize(width: 340, height: 262)
        case nil: CGSize(width: 1, height: 1)
        }
    }

    @ViewBuilder private var content: some View {
        switch model.content {
        case .slider(let kind, let level):
            HStack(spacing: 12) {
                Image(systemName: kind.symbol).font(.title3).frame(width: 26)
                if let level {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.primary.opacity(0.18))
                            Capsule().fill(.primary).frame(width: max(8, g.size.width * level))
                        }
                    }.frame(height: 8)
                    Text(percent(level)).monospacedDigit().font(.callout.weight(.medium)).frame(width: 44, alignment: .trailing)
                } else {
                    Text(kind.title).font(.callout.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 16).frame(width: size.width, height: size.height).glass(26)
        case .buttons(let index):
            HStack(spacing: 4) {
                ForEach(Array(model.layout.buttons.enumerated()), id: \.offset) { i, button in
                    VStack(spacing: 4) {
                        Image(systemName: button.icon).font(.title3).frame(height: 22)
                        Text(button.label).font(.system(size: 10)).lineLimit(1)
                    }
                    .padding(4).frame(width: 74, height: 54)
                    .background(RoundedRectangle(cornerRadius: 14).fill(.primary.opacity(i == index ? 0.2 : 0)))
                }
            }
            .frame(width: size.width, height: size.height).glass(20)
        case .stroke(let points):
            StrokeShape(points: points).stroke(.tint, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .padding(12).frame(width: size.width, height: size.height).glass(20)
        case .apps(let pids, let index):
            let start = min(max(0, index - 4), max(0, pids.count - 9))
            VStack(spacing: 4) {
                HStack(spacing: 6) {
                    ForEach(Array(pids.enumerated()).dropFirst(start).prefix(9), id: \.offset) { i, pid in
                        Image(nsImage: NSRunningApplication(processIdentifier: pid)?.icon ?? NSImage()).resizable().frame(width: 42, height: 42)
                            .padding(6).background(RoundedRectangle(cornerRadius: 12).fill(.primary.opacity(i == index ? 0.22 : 0)))
                    }
                }
                Text(pids.indices.contains(index) ? NSRunningApplication(processIdentifier: pids[index])?.localizedName ?? "" : "").font(.caption)
            }
            .frame(width: size.width, height: size.height).glass(20)
        case .message(let symbol, let text, let good):
            Label(text, systemImage: symbol).font(.callout.weight(.medium)).lineLimit(1)
                .foregroundStyle(good ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .padding(.horizontal, 16).frame(width: size.width, height: size.height).glass(26)
        case .pad:
            VStack(spacing: 6) {
                PadDiagram(layout: model.layout, selected: model.selected, levels: model.levels, stroke: model.stroke, finger: model.finger)
                Text(model.note ?? " ").font(.caption.weight(.medium))
            }
            .padding(8).frame(width: size.width, height: size.height).glass(28)
        case nil:
            Color.clear
        }
    }
}
