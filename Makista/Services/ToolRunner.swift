import Foundation

/// Runs a program by its full path with separate arguments. No shell is involved.
enum ToolRunner {
    struct Output: Sendable {
        var status: Int32
        var data: Data
        var errors: String
        var text: String { String(decoding: data, as: UTF8.self) }
    }

    private final class Running: @unchecked Sendable {
        private let lock = NSLock()
        private var process: Process?
        private var stopped = false
        var wasStopped: Bool { lock.withLock { stopped } }
        /// False when it was stopped before it began.
        func begin(_ p: Process) throws -> Bool {
            try lock.withLock { if stopped { return false }; try p.run(); process = p; return true }
        }
        func stop() {
            lock.withLock {
                stopped = true
                if let process, process.isRunning { process.terminate() }
            }
        }
    }

    static func run(_ path: String, _ arguments: [String], timeout: TimeInterval = 20) async throws -> Output {
        guard FileManager.default.isExecutableFile(atPath: path) else { throw DataProblem.toolMissing((path as NSString).lastPathComponent) }
        let running = Running()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { done in
                DispatchQueue.global(qos: .utility).async {
                    done.resume(with: Result { try runNow(path, arguments, timeout, running) })
                }
            }
        } onCancel: { running.stop() }
    }

    private static func runNow(_ path: String, _ arguments: [String], _ timeout: TimeInterval, _ running: Running) throws -> Output {
        let process = Process(), out = Pipe(), err = Pipe()
        process.executableURL = URL(filePath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = out
        process.standardError = err
        // Apps opened from the Finder don't get the shell's search path.
        process.environment = ProcessInfo.processInfo.environment.merging([
            "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "en_US.UTF-8", "NO_COLOR": "1",
            "GIT_TERMINAL_PROMPT": "0", "GIT_OPTIONAL_LOCKS": "0", "GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1",
        ]) { _, new in new }
        guard try running.begin(process) else { throw CancellationError() }
        let limit = DispatchWorkItem { running.stop() }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: limit)
        // Both pipes are emptied at once, so a chatty program can't block on a full one.
        var errors = Data()
        let group = DispatchGroup()
        DispatchQueue.global(qos: .utility).async(group: group) { errors = err.fileHandleForReading.readDataToEndOfFile() }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        process.waitUntilExit()
        limit.cancel()
        if running.wasStopped { throw DataProblem.timedOut }
        return Output(status: process.terminationStatus, data: data, errors: String(decoding: errors, as: UTF8.self))
    }

    /// The user's own choice first, then the usual places.
    static func find(_ name: String, chosen: String) -> String? {
        let files = FileManager.default
        let own = (chosen as NSString).expandingTildeInPath
        if !chosen.isEmpty { return files.isExecutableFile(atPath: own) ? own : nil }
        return ["/opt/homebrew/bin/", "/usr/local/bin/"].map { $0 + name }.first { files.isExecutableFile(atPath: $0) }
    }

    /// Apple's git and xcrun open an install window when the tools are missing, so this is asked first.
    static func hasDeveloperTools() async -> Bool {
        guard let out = try? await run("/usr/bin/xcode-select", ["-p"], timeout: 5), out.status == 0 else { return false }
        return FileManager.default.fileExists(atPath: out.text.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
