import Foundation
import Observation

struct GitStatus: Equatable, Sendable {
    /// Nil when no branch is checked out.
    var branch: String?
    var commit: String?
    var upstream: String?
    var ahead = 0, behind = 0
    var staged = 0, changed = 0, untracked = 0, conflicts = 0
    var isClean: Bool { staged + changed + untracked + conflicts == 0 }

    /// Reads `git status --porcelain=v2 --branch -z`.
    static func parse(_ text: String) -> GitStatus {
        var s = GitStatus(), skip = false
        for entry in text.split(separator: "\0") {
            // The old name of a renamed file follows it as an entry of its own.
            if skip { skip = false; continue }
            let p = entry.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: false)
            switch p.first {
            case "#" where p.count > 2:
                let value = entry.split(separator: " ", maxSplits: 2).last.map(String.init) ?? ""
                switch p[1] {
                case "branch.oid": s.commit = value == "(initial)" ? nil : value
                case "branch.head": s.branch = value == "(detached)" ? nil : value
                case "branch.upstream": s.upstream = value
                case "branch.ab":
                    let n = value.split(separator: " ").compactMap { Int($0) }
                    if n.count == 2 { s.ahead = n[0]; s.behind = -n[1] }
                default: break
                }
            case "1", "2":
                guard p.count > 1, p[1].count == 2 else { continue }
                if p[1].first != "." { s.staged += 1 }
                if p[1].last != "." { s.changed += 1 }
                skip = p[0] == "2"
            case "u": s.conflicts += 1
            case "?": s.untracked += 1
            default: break
            }
        }
        return s
    }
}

struct GitProject: Equatable, Identifiable {
    var folder: PickedFolder
    var state = DataState<GitStatus>.idle
    var id: UUID { folder.id }
}

/// The state of the chosen Git projects. Runs `git status`, read-only, when macOS says something in a folder changed.
@MainActor @Observable final class GitData {
    static let shared = GitData()
    private(set) var projects: [GitProject] = []

    @ObservationIgnored private let holder = WatchHolder()
    @ObservationIgnored private var watchers: [UUID: FolderWatcher] = [:]
    @ObservationIgnored private var waiting: Set<UUID> = []
    @ObservationIgnored private var worker: Task<Void, Never>?

    private init() {
        match()
        DataStore.shared.observe { old, new in
            guard old.git != new.git else { return }
            GitData.shared.match()
            if GitData.shared.holder.isHeld { GitData.shared.stop(); GitData.shared.start() }
        }
    }

    private func match() {
        let known = Dictionary(projects.map { ($0.id, $0.state) }) { a, _ in a }
        projects = DataStore.shared.settings.git.folders.map { GitProject(folder: $0, state: known[$0.id] ?? .idle) }
    }

    func add(_ urls: [URL]) {
        let known = Set(DataStore.shared.settings.git.folders.map(\.path))
        DataStore.shared.settings.git.folders += urls.map { PickedFolder($0) }.filter { !known.contains($0.path) }
    }

    func watch() async { await holder.hold(start: start, stop: stop) }

    private func start() {
        for project in projects where project.folder.exists {
            let id = project.id
            watchers[id] = FolderWatcher([project.folder.url], latency: 1) { GitData.shared.mark([id]) }
        }
        mark(projects.map(\.id))
    }

    private func stop() {
        watchers.values.forEach { $0.stop() }
        watchers = [:]
        worker?.cancel(); worker = nil; waiting = []
    }

    func refresh() { mark(projects.map(\.id)) }

    /// One project at a time, and a busy folder at most every two seconds.
    private func mark(_ ids: [UUID]) {
        waiting.formUnion(ids)
        guard worker == nil else { return }
        worker = Task {
            while !waiting.isEmpty, !Task.isCancelled {
                let round = projects.filter { waiting.contains($0.id) }
                waiting = []
                for project in round where !Task.isCancelled {
                    if let i = projects.firstIndex(where: { $0.id == project.id }) { projects[i].state.beginLoading() }
                    let state = await Self.read(project.folder, DataStore.shared.settings.git)
                    guard !Task.isCancelled else { return }
                    if let i = projects.firstIndex(where: { $0.id == project.id }), projects[i].state != state { projects[i].state = state }
                }
                try? await Task.sleep(for: .seconds(2))
            }
            if !Task.isCancelled { worker = nil }
        }
    }

    private static func git(_ settings: DataSettings.Git) async throws -> String {
        if let path = ToolRunner.find("git", chosen: settings.toolPath) { return path }
        if !settings.toolPath.isEmpty { throw DataProblem.toolMissing("git") }
        guard await ToolRunner.hasDeveloperTools() else { throw DataProblem.developerToolsMissing }
        return "/usr/bin/git"
    }

    /// `core.fsmonitor` is switched off because a project could name a program of its own there.
    private static func arguments(_ folder: PickedFolder, _ rest: [String]) -> [String] {
        ["--no-optional-locks", "-c", "core.fsmonitor=false", "-C", folder.url.path(percentEncoded: false)] + rest
    }

    static func read(_ folder: PickedFolder, _ settings: DataSettings.Git) async -> DataState<GitStatus> {
        guard folder.exists else { return .problem(.folderMissing) }
        do {
            let out = try await ToolRunner.run(git(settings), arguments(folder, ["status", "--porcelain=v2", "--branch", "-z", "--untracked-files=" + (settings.countsUntracked ? "normal" : "no")]))
            if out.status == 0 { return .ready(GitStatus.parse(out.text)) }
            if out.errors.contains("not a git repository") { return .problem(.notARepository) }
            return .problem(.failed(out.errors.trimmingCharacters(in: .whitespacesAndNewlines)))
        } catch { return .problem(.from(error)) }
    }

    /// "owner/name" when the project's origin is on GitHub.
    static func gitHubName(_ folder: PickedFolder) async -> String? {
        guard let tool = try? await git(DataStore.shared.settings.git),
              let out = try? await ToolRunner.run(tool, arguments(folder, ["remote", "get-url", "origin"])), out.status == 0 else { return nil }
        return GitHubName.from(remote: out.text)
    }
}

enum GitHubName {
    static func isValid(_ text: String) -> Bool { text.wholeMatch(of: #/[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9._-]+/#) != nil && !text.hasSuffix("/.") && !text.hasSuffix("/..") }

    static func from(remote: String) -> String? {
        let text = remote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = text.firstMatch(of: #/^(?:https?://(?:[^@/]+@)?github\.com/|(?:ssh://)?git@github\.com[:/])([^/]+/[^/]+?)(?:\.git)?/?$/#) else { return nil }
        let name = String(match.1)
        return isValid(name) ? name : nil
    }
}
