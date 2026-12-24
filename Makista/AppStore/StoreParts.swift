import AppKit
import MakistaKit
import SwiftUI

/// Taps felt in the trackpad, through the call Apple offers for them.
@MainActor enum Haptic {
    @discardableResult static func tick(_ strength: Haptics) -> Bool {
        guard strength != .off else { return false }
        NSHapticFeedbackManager.defaultPerformer.perform(strength == .strong ? .levelChange : .alignment, performanceTime: .now)
        return true
    }
}

/// A short line near the foot of the screen, for what went wrong or can't be done. It never takes clicks or focus.
@MainActor final class DockMessage {
    private var panel: NSPanel?
    private var hiding: Task<Void, Never>?

    func show(_ text: String) {
        hiding?.cancel()
        let panel = panel ?? make()
        self.panel = panel
        let host = NSHostingView(rootView: Label(text, systemImage: "info.circle").font(.system(size: 14, weight: .medium)).lineLimit(3).multilineTextAlignment(.leading)
            .frame(maxWidth: 440).fixedSize().padding(.horizontal, 18).padding(.vertical, 12).background(.regularMaterial, in: .rect(cornerRadius: 18, style: .continuous))
            .environment(\.layoutDirection, Store.shared.settings.language.direction))
        panel.contentView = host
        let size = host.fittingSize, area = NSScreen.main?.visibleFrame ?? .zero
        panel.setFrame(CGRect(x: area.midX - size.width / 2, y: area.minY + 120, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        hiding = Task { [weak panel] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { panel?.orderOut(nil) }
        }
    }

    private func make() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return panel
    }
}
