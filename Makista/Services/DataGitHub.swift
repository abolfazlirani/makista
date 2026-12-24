import Foundation
import Observation

struct ContributionDay: Equatable, Sendable, Identifiable {
    /// "2026-12-23", the day as GitHub counts it.
    var id: String
    var count: Int
    /// 0...4, GitHub's own shading.
    var level: Int
}

struct Contributions: Equatable, Sendable {
    var login: String
    var total: Int
    var weeks: [[ContributionDay]]
    var days: [ContributionDay] { weeks.flatMap { $0 } }
    var today: Int { days.last?.count ?? 0 }
    /// Days in a row up to now. A day that has nothing yet doesn't end it until it is over.
    var streak: Int {
        var all = days[...]
        if all.last?.count == 0 { all = all.dropLast() }
        return all.reversed().prefix { $0.count > 0 }.count
    }
    var longestStreak: Int { days.reduce(into: (best: 0, now: 0)) { $0.now = $1.count > 0 ? $0.now + 1 : 0; $0.best = max($0.best, $0.now) }.best }
}

enum CheckState: String, Equatable, Sendable {
    case noChecks, waiting, running, passed, failed, skipped, cancelled
    var symbol: String {
        switch self {
        case .noChecks: "circle.dotted"
        case .waiting: "clock"
        case .running: "arrow.triangle.2.circlepath"
        case .passed: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        case .skipped: "minus.circle"
        case .cancelled: "slash.circle"
        }
    }
    @MainActor var title: String {
        switch self {
        case .noChecks: t("No checks", "بدون بررسی")
        case .waiting: t("Waiting", "در انتظار")
        case .running: t("Running", "در حال اجرا")
        case .passed: t("Passed", "موفق")
        case .failed: t("Failed", "ناموفق")
        case .skipped: t("Skipped", "رد شده")
        case .cancelled: t("Cancelled", "لغو شده")
        }
    }
}

struct PullRequest: Equatable, Sendable, Identifiable {
    var id: String { url.absoluteString }
    var number: Int
    var title: String
    var repository: String
    var author: String
    var url: URL
    var isDraft: Bool
    var updated: Date
    var checks: CheckState
}

struct PullRequests: Equatable, Sendable { var toReview: [PullRequest]; var mine: [PullRequest] }

struct WorkflowRun: Equatable, Sendable, Identifiable {
    var id: Int
    var repository: String
    var workflow: String
    var title: String
    var branch: String
    var state: CheckState
    var started: Date
    var updated: Date
    var url: URL?
}

enum GitHubAnswers {
    static let contributionsQuery = "query{viewer{login contributionsCollection{contributionCalendar{totalContributions weeks{contributionDays{date contributionCount contributionLevel}}}}}}"
    static let pullsQuery = """
    query{review:search(query:"is:pr is:open archived:false review-requested:@me sort:updated-desc",type:ISSUE,first:25){nodes{...p}} \
    mine:search(query:"is:pr is:open archived:false author:@me sort:updated-desc",type:ISSUE,first:25){nodes{...p}}} \
    fragment p on PullRequest{number title url isDraft updatedAt repository{nameWithOwner} author{login} commits(last:1){nodes{commit{statusCheckRollup{state}}}}}
    """

    private static func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let value = try? decoder.decode(type, from: data) else { throw DataProblem.badAnswer }
        return value
    }

    static func contributions(_ data: Data) throws -> Contributions {
        struct Answer: Decodable {
            struct Day: Decodable { var date: String; var contributionCount: Int; var contributionLevel: String }
            struct Week: Decodable { var contributionDays: [Day] }
            struct Sheet: Decodable { var totalContributions: Int; var weeks: [Week] }
            struct Collection: Decodable { var contributionCalendar: Sheet }
            struct Viewer: Decodable { var login: String; var contributionsCollection: Collection }
            struct Root: Decodable { var viewer: Viewer }
            var data: Root
        }
        let viewer = try decode(Answer.self, data).data.viewer, sheet = viewer.contributionsCollection.contributionCalendar
        let levels = ["NONE": 0, "FIRST_QUARTILE": 1, "SECOND_QUARTILE": 2, "THIRD_QUARTILE": 3, "FOURTH_QUARTILE": 4]
        return Contributions(login: viewer.login, total: sheet.totalContributions, weeks: sheet.weeks.map {
            $0.contributionDays.map { ContributionDay(id: $0.date, count: $0.contributionCount, level: levels[$0.contributionLevel] ?? 0) }
        })
    }

    static func pulls(_ data: Data) throws -> PullRequests {
        struct Answer: Decodable {
            struct Name: Decodable { var nameWithOwner: String }
            struct Person: Decodable { var login: String }
            struct Rollup: Decodable { var state: String }
            struct Commit: Decodable { var statusCheckRollup: Rollup? }
            struct CommitNode: Decodable { var commit: Commit }
            struct Commits: Decodable { var nodes: [CommitNode] }
            // Every field is optional: a result Makista's query doesn't fit comes back as {}.
            struct Pull: Decodable {
                var number: Int?; var title: String?; var url: URL?; var isDraft: Bool?; var updatedAt: Date?
                var repository: Name?; var author: Person?; var commits: Commits?
            }
            struct List: Decodable { var nodes: [Pull?] }
            struct Root: Decodable { var review: List; var mine: List }
            var data: Root
        }
        func plain(_ list: Answer.List) -> [PullRequest] {
            list.nodes.compactMap { $0 }.compactMap { p in
                guard let number = p.number, let url = p.url else { return nil }
                let state: CheckState = switch p.commits?.nodes.last?.commit.statusCheckRollup?.state {
                case "SUCCESS": .passed
                case "FAILURE", "ERROR": .failed
                case "PENDING", "EXPECTED": .running
                default: .noChecks
                }
                return PullRequest(number: number, title: p.title ?? "", repository: p.repository?.nameWithOwner ?? "", author: p.author?.login ?? "", url: url,
                                   isDraft: p.isDraft ?? false, updated: p.updatedAt ?? .distantPast, checks: state)
            }
        }
        let root = try decode(Answer.self, data).data
        return PullRequests(toReview: plain(root.review), mine: plain(root.mine))
    }

    static func runs(_ data: Data, repository: String) throws -> [WorkflowRun] {
        struct Answer: Decodable {
            struct Run: Decodable {
                var id: Int; var name: String?; var display_title: String?; var status: String?; var conclusion: String?; var head_branch: String?
                var created_at: Date; var run_started_at: Date?; var updated_at: Date; var html_url: URL?
            }
            var workflow_runs: [Run]
        }
        return try decode(Answer.self, data).workflow_runs.map { r in
            let state: CheckState = switch (r.status, r.conclusion) {
            case ("completed", "success"), ("completed", "neutral"): .passed
            case ("completed", "skipped"): .skipped
            case ("completed", "cancelled"): .cancelled
            case ("completed", _): .failed
            case ("in_progress", _): .running
            default: .waiting
            }
            return WorkflowRun(id: r.id, repository: repository, workflow: r.name ?? "", title: r.display_title ?? "", branch: r.head_branch ?? "", state: state,
                               started: r.run_started_at ?? r.created_at, updated: r.updated_at, url: r.html_url)
        }
    }

    static func problem(status: Int32, errors: String) -> DataProblem {
        let text = errors.lowercased()
        if status == 4 || text.contains("gh auth login") || text.contains("http 401") { return .notSignedIn }
        if text.contains("rate limit") { return .tryLater(.now.addingTimeInterval(900)) }
        if text.contains("http 404") { return .notFound }
        if text.contains("error connecting") || text.contains("could not resolve") || text.contains("no such host") || text.contains("dial tcp") { return .offline }
        return .failed(errors.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// GitHub through the user's own signed-in `gh`. Makista never sees the sign-in. Off until turned on.
@MainActor @Observable final class GitHubData {
    static let shared = GitHubData()
    private(set) var contributions = DataState<Contributions>.problem(.off)
    private(set) var pulls = DataState<PullRequests>.problem(.off)
    /// Running first, then the most recent.
    private(set) var runs = DataState<[WorkflowRun]>.problem(.off)
    enum Part { case contributions, pulls, runs }

    /// What couldn't be read for want of a connection.
    @ObservationIgnored private var missed: Set<Part> = []
    // One each, so a widget asks only for what it shows.
    @ObservationIgnored private let refreshers: [Part: Refresher] = [.contributions: Refresher(), .pulls: Refresher(), .runs: Refresher()]

    private init() {
        DataStore.shared.observe { old, new in
            guard old.gitHub != new.gitHub else { return }
            for (part, refresher) in GitHubData.shared.refreshers { refresher.nowIfWatched { await GitHubData.shared.read(part) } }
        }
        OnlineWatch.shared.observe {
            for part in GitHubData.shared.missed { GitHubData.shared.refreshers[part]?.nowIfWatched { await GitHubData.shared.read(part) } }
        }
    }

    func watch(_ part: Part) async { await refreshers[part]?.watch(every: { max(60, DataStore.shared.settings.gitHub.interval) }) { await self.read(part) } }
    func refresh(_ part: Part) async { await refreshers[part]?.now { await self.read(part) } }

    private func read(_ part: Part) async {
        let choice = DataStore.shared.settings.gitHub
        missed.remove(part)
        guard choice.isOn else { set(part, .off); return }
        guard let gh = ToolRunner.find("gh", chosen: choice.toolPath) else { set(part, .toolMissing("gh")); return }
        do {
            switch part {
            case .contributions:
                contributions.beginLoading()
                contributions = .ready(try GitHubAnswers.contributions(await Self.ask(gh, ["api", "graphql", "-f", "query=" + GitHubAnswers.contributionsQuery])))
            case .pulls:
                pulls.beginLoading()
                pulls = .ready(try GitHubAnswers.pulls(await Self.ask(gh, ["api", "graphql", "-f", "query=" + GitHubAnswers.pullsQuery])))
            case .runs:
                let names = choice.repositories.filter(GitHubName.isValid)
                guard !names.isEmpty else { runs = .problem(.nothingChosen); return }
                runs.beginLoading()
                var all: [WorkflowRun] = [], failure: DataProblem?
                for name in names {
                    let path = "repos/\(name)/actions/runs?per_page=\(min(max(choice.runsPerRepository, 1), 50))" + (choice.onlyFailures ? "&status=failure" : "")
                    do { all += try GitHubAnswers.runs(await Self.ask(gh, ["api", path]), repository: name) } catch { failure = .from(error) }
                }
                if all.isEmpty, let failure { set(part, failure); return }
                func isLive(_ run: WorkflowRun) -> Int { run.state == .running || run.state == .waiting ? 0 : 1 }
                runs = .ready(all.sorted { (isLive($0), $1.started) < (isLive($1), $0.started) })
            }
        } catch { set(part, .from(error)) }
    }

    private func set(_ part: Part, _ problem: DataProblem) {
        // What is on screen stays through a lost connection, and is read again after it.
        let passes = problem == .offline || problem == .timedOut
        if passes { missed.insert(part) }
        switch part {
        case .contributions: if !passes || contributions.value == nil { contributions = .problem(problem) }
        case .pulls: if !passes || pulls.value == nil { pulls = .problem(problem) }
        case .runs: if !passes || runs.value == nil { runs = .problem(problem) }
        }
    }

    private static func ask(_ gh: String, _ arguments: [String]) async throws -> Data {
        let out = try await ToolRunner.run(gh, arguments, timeout: 30)
        guard out.status == 0 else { throw GitHubAnswers.problem(status: out.status, errors: out.errors) }
        return out.data
    }
}
