import Foundation

/// How files and folders the user chose are remembered, so that they are found again after a rename, a move or a relaunch.
enum KeptFile {
    static func bookmark(_ url: URL) -> Data? {
        #if APPSTORE
        // A file that was just dropped or chosen is open to Makista only through this address.
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        return try? url.bookmarkData(options: .withSecurityScope)
        #else
        return try? url.bookmarkData()
        #endif
    }

    static func find(_ bookmark: Data) -> URL? {
        #if APPSTORE
        return FileAccess.shared.open(bookmark)
        #else
        var stale = false
        return try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &stale)
        #endif
    }

    /// The user's own folder. In a sandbox `NSHomeDirectory` is the app's.
    static let home: String = {
        #if APPSTORE
        if let entry = getpwuid(getuid()), let folder = entry.pointee.pw_dir { return String(cString: folder) }
        #endif
        return NSHomeDirectory()
    }()
}
