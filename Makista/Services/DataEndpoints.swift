import Foundation
import Observation

struct EndpointReport: Equatable, Sendable {
    struct Check: Equatable, Sendable, Identifiable {
        var id: Date { date }
        var date: Date
        var isUp: Bool
        var milliseconds: Double
        var code: Int?
        var problem: DataProblem?
    }
    /// Oldest first.
    var checks: [Check] = []
    /// When it last went up or down, as far as Makista has seen.
    var since: Date?
    var last: Check? { checks.last }

    mutating func add(_ check: Check, keeping limit: Int = 60) {
        if last?.isUp != check.isUp { since = check.date }
        checks.append(check)
        if checks.count > limit { checks.removeFirst(checks.count - limit) }
    }
}

enum EndpointCheck {
    static func url(_ address: String) -> URL? {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host()?.isEmpty == false else { return nil }
        return url
    }
    static func accepts(_ code: Int, expected: Int) -> Bool { expected == 0 ? (200..<400).contains(code) : code == expected }

    /// Nil when it is the Mac that is offline, which says nothing about the server.
    static func problem(_ error: Error, isOnline: Bool) -> DataProblem? {
        switch (error as? URLError)?.code {
        case .notConnectedToInternet, .dataNotAllowed: return nil
        // A server that hangs up looks the same as a connection that broke.
        case .networkConnectionLost: return isOnline ? .noAnswer : nil
        default: return .from(error)
        }
    }

    /// Times one request up to the first bytes of the answer; the page itself isn't downloaded. Nil when the Mac is offline.
    static func run(_ endpoint: Endpoint) async -> EndpointReport.Check? {
        let date = Date.now
        guard let url = url(endpoint.address) else { return .init(date: date, isUp: false, milliseconds: 0, code: nil, problem: .badAddress) }
        let session = WebAccess.session(delegate: endpoint.followsRedirects ? nil : StayPut())
        defer { session.invalidateAndCancel() }
        var request = WebAccess.request(url, method: endpoint.method.rawValue)
        request.timeoutInterval = min(max(endpoint.timeout, 1), 120)
        let clock = ContinuousClock(), start = clock.now
        func elapsed() -> Double { let d = (clock.now - start).components; return Double(d.seconds) * 1000 + Double(d.attoseconds) / 1e15 }
        do {
            let (_, response) = try await session.bytes(for: request)
            let time = elapsed()
            guard let code = (response as? HTTPURLResponse)?.statusCode else { return .init(date: date, isUp: false, milliseconds: time, code: nil, problem: .badAnswer) }
            let good = accepts(code, expected: endpoint.expected)
            return .init(date: date, isUp: good, milliseconds: time, code: code, problem: good ? nil : .unexpectedStatus(code))
        } catch {
            let time = elapsed()
            guard let problem = problem(error, isOnline: await OnlineWatch.shared.isOnline) else { return nil }
            return .init(date: date, isUp: false, milliseconds: time, code: nil, problem: problem)
        }
    }

    private final class StayPut: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    }
}

/// Checks the addresses the user added, each at its own pace, while something on screen shows them.
@MainActor @Observable final class EndpointData {
    static let shared = EndpointData()
    private(set) var reports: [UUID: EndpointReport] = [:]
    /// Those that couldn't be checked because the Mac is offline. Their reports keep the last real result.
    private(set) var offline: Set<UUID> = []
    @ObservationIgnored private let refresher = Refresher()

    private init() {
        DataStore.shared.observe { old, new in
            guard old.endpoints != new.endpoints else { return }
            for endpoint in old.endpoints where new.endpoints.first(where: { $0.id == endpoint.id }).map({ $0.address != endpoint.address || $0.method != endpoint.method || $0.expected != endpoint.expected }) ?? true {
                EndpointData.shared.reports[endpoint.id] = nil
                EndpointData.shared.offline.remove(endpoint.id)
            }
            EndpointData.shared.refresher.nowIfWatched { await EndpointData.shared.check(all: false) }
        }
        OnlineWatch.shared.observe {
            if !EndpointData.shared.offline.isEmpty { EndpointData.shared.refresher.nowIfWatched { await EndpointData.shared.check(all: false) } }
        }
    }

    var down: Int { DataStore.shared.settings.endpoints.count { !offline.contains($0.id) && reports[$0.id]?.last?.isUp == false } }

    func watch() async {
        await refresher.watch(every: { max(5, DataStore.shared.settings.endpoints.map(\.interval).min() ?? 60) }) { await self.check(all: false) }
    }
    func refresh() async { await refresher.now { await self.check(all: true) } }

    private func check(all: Bool) async {
        let now = Date.now
        let due = DataStore.shared.settings.endpoints.filter { e in
            guard !all, !offline.contains(e.id), let last = reports[e.id]?.last else { return true }
            // Half a second of slack, so a check that is almost due isn't put off a whole round.
            return now.timeIntervalSince(last.date) >= max(5, e.interval) - 0.5
        }
        await withTaskGroup(of: (UUID, EndpointReport.Check?).self) { group in
            for endpoint in due { group.addTask { (endpoint.id, await EndpointCheck.run(endpoint)) } }
            for await (id, result) in group where DataStore.shared.settings.endpoints.contains(where: { $0.id == id }) {
                guard let result else { offline.insert(id); continue }
                offline.remove(id)
                reports[id, default: EndpointReport()].add(result)
            }
        }
    }
}
