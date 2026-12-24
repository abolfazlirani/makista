import Foundation

/// Web requests without cookies, caches or anything about the user.
enum WebAccess {
    /// Makista and its version, which is all a server learns about who asks.
    static let name = "Makista/" + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0")

    static func session(delegate: URLSessionDelegate? = nil) -> URLSession {
        let setup = URLSessionConfiguration.ephemeral
        setup.httpCookieStorage = nil
        setup.urlCache = nil
        setup.requestCachePolicy = .reloadIgnoringLocalCacheData
        setup.timeoutIntervalForRequest = 15
        // Otherwise every request names the user's languages.
        setup.httpAdditionalHeaders = ["Accept-Language": "*"]
        return URLSession(configuration: setup, delegate: delegate, delegateQueue: nil)
    }
    static func request(_ url: URL, method: String = "GET") -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(name, forHTTPHeaderField: "User-Agent")
        return request
    }
}
