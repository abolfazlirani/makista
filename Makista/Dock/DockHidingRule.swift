import AppKit

struct DockSeenWindow: Equatable, Sendable {
    var owner: pid_t
    var ownerName: String
    var layer: Int
    var alpha: Double
    /// From the top left of the main display, as macOS lists windows.
    var bounds: CGRect
}

enum DockHidingRule {
    /// True when an ordinary window of another app needs the bar's place.
    static func isCovered(_ bar: CGRect, by windows: [DockSeenWindow], own: pid_t) -> Bool {
        let needed = bar.insetBy(dx: 2, dy: 2)
        return windows.contains { isOrdinary($0, own) && $0.bounds.width > 60 && $0.bounds.height > 60 && $0.bounds.intersects(needed) }
    }

    /// Only a full-screen window covers a display to its last point, menu bar included. Beside a camera notch it may
    /// begin below it, where a zoomed window begins too, but then the menu bar is gone.
    static func isFullScreen(_ screen: CGRect, _ windows: [DockSeenWindow], own: pid_t, notch: CGFloat = 0) -> Bool {
        let menuBar = windows.contains { $0.layer == 24 && $0.ownerName == "Window Server" && $0.bounds.intersects(screen) }
        let top = screen.minY + (menuBar ? 0 : notch)
        return windows.contains { isOrdinary($0, own) && $0.bounds.minX <= screen.minX && $0.bounds.minY <= top && $0.bounds.maxX >= screen.maxX && $0.bounds.maxY >= screen.maxY }
    }

    private static func isOrdinary(_ w: DockSeenWindow, _ own: pid_t) -> Bool {
        w.layer == 0 && w.alpha > 0.05 && w.owner != own && w.ownerName != "Dock" && w.ownerName != "Window Server"
    }

    /// Whether an app has a window the user can see. Finder's desktop isn't one, and neither are menus and tiny helpers.
    static func hasWindow(_ app: pid_t, _ windows: [DockSeenWindow]) -> Bool {
        windows.contains { $0.owner == app && $0.layer == 0 && $0.alpha > 0.05 && $0.bounds.width > 60 && $0.bounds.height > 60 }
    }

    /// The windows on screen, front to back. Needs no permission as names are left out.
    static func scan() -> [DockSeenWindow] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { w in
            guard let box = w[kCGWindowBounds as String] as? NSDictionary, let bounds = CGRect(dictionaryRepresentation: box),
                  let owner = (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value else { return nil }
            return DockSeenWindow(owner: owner, ownerName: w[kCGWindowOwnerName as String] as? String ?? "",
                                  layer: (w[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0,
                                  alpha: (w[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1, bounds: bounds)
        }
    }
}
