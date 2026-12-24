import AppKit
import ApplicationServices

struct DockWindowRef: Identifiable, @unchecked Sendable {
    let id: Int
    let title: String
    let isMinimized: Bool
    fileprivate let element: AXUIElement
}

/// Windows of other apps and the badges on their icons. Every call here checks the permission first.
@MainActor enum DockAccess {
    nonisolated private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var out: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &out) == .success ? out : nil
    }

    static func windows(of pid: pid_t) async -> [DockWindowRef] {
        guard Permission.shared.granted else { return [] }
        return (try? await offMain {
            let app = AXUIElementCreateApplication(pid)
            // An app that hangs must not hold the menu up.
            AXUIElementSetMessagingTimeout(app, 0.4)
            return (value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []).enumerated().compactMap { i, window in
                guard value(window, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole else { return nil }
                return DockWindowRef(id: i, title: value(window, kAXTitleAttribute) as? String ?? "",
                                     isMinimized: value(window, kAXMinimizedAttribute) as? Bool ?? false, element: window)
            }
        }) ?? []
    }

    static func show(_ window: DockWindowRef, of app: NSRunningApplication) {
        guard Permission.shared.granted else { return }
        if window.isMinimized { AXUIElementSetAttributeValue(window.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
        AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        RecentApps.activate(app)
    }

    /// The Mac's Dock keeps every app's badge, also while it is hidden. By app path.
    static func badges() async -> [String: String] {
        guard Permission.shared.granted, let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return [:] }
        let pid = dock.processIdentifier
        return (try? await offMain {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 1)
            var found: [String: String] = [:]
            for list in value(app, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                for item in value(list, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                    guard let label = value(item, "AXStatusLabel") as? String, !label.isEmpty else { continue }
                    let address = value(item, kAXURLAttribute)
                    guard let url = address as? URL else { continue }
                    found[url.plainPath] = label
                }
            }
            return found
        }) ?? [:]
    }
}
