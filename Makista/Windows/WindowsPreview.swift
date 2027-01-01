import AppKit
import MakistaKit
import SwiftUI

/// What the preview draws, measured from the top left corner of its display.
@MainActor @Observable final class WindowPreviewModel {
    struct Box: Identifiable, Equatable { var id: String; var frame: CGRect; var name: String; var isChosen: Bool }
    var boxes: [Box] = []
    var look = WindowPreviewLook()
    var moves = true
}

struct WindowPreviewView: View {
    let model: WindowPreviewModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(model.boxes) { box in
                shape(box).frame(width: max(1, box.frame.width), height: max(1, box.frame.height)).offset(x: box.frame.minX, y: box.frame.minY)
                    .transition(.opacity)
            }
        }
        .animation(model.moves ? .smooth(duration: 0.18) : nil, value: model.boxes)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    private func shape(_ box: WindowPreviewModel.Box) -> some View {
        let outline = RoundedRectangle(cornerRadius: min(model.look.radius, box.frame.width / 2, box.frame.height / 2), style: .continuous)
        let tint = model.look.tint?.paint ?? Color(nsColor: .controlAccentColor)
        return ZStack {
            Color.clear.glass(outline.cornerSize.width)
            outline.fill(tint.opacity(model.look.opacity * (box.isChosen ? 1 : 0.35)))
            outline.strokeBorder(tint.opacity(box.isChosen ? 0.9 : 0.4), lineWidth: box.isChosen ? 2 : 1)
            if model.look.showsName, box.frame.width > 90, box.frame.height > 40 {
                Text(box.name).font(.title3.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center).padding(.horizontal, 14).padding(.vertical, 8)
                    .glass(16).padding(8)
            }
        }
    }
}

/// Shows where a window will land. It takes no clicks and never the keyboard.
@MainActor final class WindowPreviewPanel {
    let model = WindowPreviewModel()
    private var panel: NSPanel?
    private var hiding: Task<Void, Never>?

    /// Frames are the accessibility interface's, measured from the top left of the main display.
    func show(_ boxes: [WindowPreviewModel.Box], on display: DeskDisplay, mainHeight: Double, look: WindowPreviewLook, moves: Bool) {
        hiding?.cancel()
        let isFresh = panel?.isVisible != true
        let panel = panel ?? makeWithView()
        self.panel = panel
        let frame = WindowGeometry.flip(display.frame, mainHeight)
        if panel.frame != frame { panel.setFrame(frame, display: false); model.boxes = [] }
        model.look = look
        model.moves = moves && !isFresh
        model.boxes = boxes.map { var b = $0; b.frame = $0.frame.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY); return b }
        if isFresh || panel.alphaValue < 1 { panel.alphaValue = 1; panel.orderFrontRegardless() }
    }

    func hide() {
        guard let panel, panel.isVisible else { return }
        hiding?.cancel()
        hiding = Task { [weak self] in
            await NSAnimationContext.runAnimationGroup { $0.duration = 0.12; panel.animator().alphaValue = 0 }
            guard !Task.isCancelled else { return }
            panel.orderOut(nil)
            self?.model.boxes = []
        }
    }
    func close() { hiding?.cancel(); panel?.close(); panel = nil; model.boxes = [] }

    private func makeWithView() -> NSPanel {
        let p = Self.make(.floating), host = NSHostingView(rootView: WindowPreviewView(model: model))
        host.sizingOptions = []
        p.contentView = host
        return p
    }
    static func make(_ level: NSWindow.Level) -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = level
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.canHide = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return p
    }
}

/// A few words at the bottom of the screen, as wide and as tall as they need. It takes no clicks and never the keyboard.
@MainActor final class WindowMessagePanel {
    private var panel: NSPanel?
    private var hiding: Task<Void, Never>?

    static func host(_ text: String, isGood: Bool) -> (NSHostingController<some View>, CGSize) {
        let language = Store.shared.settings.language
        let host = NSHostingController(rootView: WindowMessageView(text: text, isGood: isGood).environment(\.layoutDirection, language.direction).environment(\.locale, language.locale))
        let size = host.sizeThatFits(in: CGSize(width: 460, height: 1000))
        // Otherwise the panel grows to the height the words would need at their narrowest.
        host.sizingOptions = []
        return (host, size)
    }

    func show(_ text: String, isGood: Bool, seconds: Double? = nil) {
        hiding?.cancel()
        let (host, size) = Self.host(text, isGood: isGood), panel = panel ?? WindowPreviewPanel.make(.statusBar), mouse = NSEvent.mouseLocation
        self.panel = panel
        guard let room = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame else { return }
        panel.contentView = host.view
        panel.setFrame(CGRect(x: room.midX - size.width / 2, y: room.minY + 24, width: size.width, height: size.height), display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        // More words take longer to read.
        hiding = Task {
            try? await Task.sleep(for: .seconds(seconds ?? max(2.5, Double(text.count) / 16)))
            guard !Task.isCancelled else { return }
            await NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().alphaValue = 0 }
            guard !Task.isCancelled else { return }
            panel.orderOut(nil)
        }
    }
}

struct WindowMessageView: View {
    let text: String
    let isGood: Bool
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: isGood ? "checkmark.circle" : "info.circle").accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout.weight(.medium)).foregroundStyle(isGood ? .primary : .secondary)
        .padding(.horizontal, 18).padding(.vertical, 14).glass(24).padding(12)
    }
}
