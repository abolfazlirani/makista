import Darwin
import Foundation
import Observation

/// A program on a pseudo-terminal of its own. Reading and parsing happen on its queue, so a flood of text never holds up the app.
final class IslandPty: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.makista.terminal", qos: .userInitiated)
    private let master: Int32
    let process: pid_t
    private var reader: DispatchSourceRead?
    private var exit: DispatchSourceProcess?
    private var screen: IslandTerminalScreen
    private var isTold = false
    private var unsent: [UInt8] = []
    private var writer: DispatchSourceWrite?
    private var isClosed = false
    private var hasExited = false
    private let changed: @Sendable (IslandTerminalScreen) -> Void
    private let ended: @Sendable (Int32) -> Void

    struct Failure: Error { var code: Int32; var text: String { String(cString: strerror(code)) } }

    /// `name` is what the program sees as its own name; a leading dash makes a shell a login shell.
    init(path: String, name: String, arguments: [String] = [], folder: String, environment: [String: String], columns: Int, rows: Int, historyLimit: Int,
         changed: @escaping @Sendable (IslandTerminalScreen) -> Void, ended: @escaping @Sendable (Int32) -> Void) throws {
        self.changed = changed
        self.ended = ended
        screen = IslandTerminalScreen(columns: columns, rows: rows, historyLimit: historyLimit)
        var main: Int32 = -1, other: Int32 = -1
        var size = winsize(ws_row: UInt16(clamping: rows), ws_col: UInt16(clamping: columns), ws_xpixel: 0, ws_ypixel: 0)
        guard openpty(&main, &other, nil, nil, &size) == 0 else { throw Failure(code: errno) }
        guard let device = ttyname(other).map({ String(cString: $0) }) else { let code = errno; close(main); close(other); throw Failure(code: code) }
        var modes = termios()
        // Backspace has to take away a whole Persian letter, not one of its bytes.
        if tcgetattr(other, &modes) == 0 { modes.c_iflag |= tcflag_t(IUTF8); tcsetattr(other, TCSANOW, &modes) }

        var files: posix_spawn_file_actions_t?, about: posix_spawnattr_t?
        posix_spawn_file_actions_init(&files); posix_spawnattr_init(&about)
        defer { posix_spawn_file_actions_destroy(&files); posix_spawnattr_destroy(&about) }
        posix_spawn_file_actions_addopen(&files, 0, device, O_RDWR, 0)
        posix_spawn_file_actions_adddup2(&files, 0, 1)
        posix_spawn_file_actions_adddup2(&files, 0, 2)
        posix_spawn_file_actions_addchdir_np(&files, folder)
        var all = sigset_t(), none = sigset_t()
        sigfillset(&all); sigemptyset(&none)
        posix_spawnattr_setsigdefault(&about, &all)
        posix_spawnattr_setsigmask(&about, &none)
        // Nothing else Makista has open reaches the shell.
        posix_spawnattr_setflags(&about, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_CLOEXEC_DEFAULT))

        // The terminal opened above came before the new session. Opened again inside it, it becomes the one that Control-C and job control go through.
        // The small shell doing that then turns into the program, so there is still one process.
        let opener = #"d=$1 n=$2 p=$3; shift 3; exec 0<>"$d" 1>&0 2>&0; exec -a "$n" "$p" "$@""#
        var words = (["bash", "-c", opener, "bash", device, name, path] + arguments).map { strdup($0) } + [nil], settings = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { words.forEach { free($0) }; settings.forEach { free($0) } }
        var child: pid_t = 0
        let result = posix_spawn(&child, "/bin/bash", &files, &about, &words, &settings)
        close(other)
        guard result == 0 else { close(main); throw Failure(code: result) }
        master = main
        process = child
        _ = fcntl(main, F_SETFL, fcntl(main, F_GETFL) | O_NONBLOCK)
        _ = fcntl(main, F_SETFD, FD_CLOEXEC)

        let reader = DispatchSource.makeReadSource(fileDescriptor: main, queue: queue)
        reader.setEventHandler { [weak self] in self?.read() }
        reader.setCancelHandler { close(main) }
        self.reader = reader
        reader.resume()
        let exit = DispatchSource.makeProcessSource(identifier: child, eventMask: .exit, queue: queue)
        // Holds on to this object until the program is gone, so its last word is always taken and no dead process stays behind.
        exit.setEventHandler { [self] in
            var status: Int32 = 0
            waitpid(child, &status, 0)
            hasExited = true
            read()
            closeUp()
            self.exit?.cancel()
            self.exit = nil
            // A signal is told as 128 and its number, the way shells do.
            self.ended(status & 0x7F == 0 ? status >> 8 & 0xFF : 128 + (status & 0x7F))
        }
        self.exit = exit
        exit.resume()
    }

    private func read() {
        guard !isClosed else { return }
        var buffer = [UInt8](repeating: 0, count: 65_536)
        // A few turns at most, so typing gets through while text pours in.
        for _ in 0..<4 {
            let count = Darwin.read(master, &buffer, buffer.count)
            if count > 0 { screen.feed(buffer[0..<count]) }
            if count < buffer.count {
                if count == 0 || count < 0 && errno != EAGAIN && errno != EINTR { closeUp() }
                break
            }
        }
        if !screen.replies.isEmpty { let replies = screen.replies; screen.replies = []; write(replies) }
        tell()
    }
    /// At most sixty times a second.
    private func tell() {
        guard !isTold else { return }
        isTold = true
        queue.asyncAfter(deadline: .now() + 0.016) { [weak self] in guard let self else { return }; isTold = false; changed(screen) }
    }

    func send(_ bytes: [UInt8]) { queue.async { self.write(bytes) } }
    private func write(_ bytes: [UInt8]) {
        guard !isClosed else { return }
        unsent += bytes
        push()
    }
    private func push() {
        while !unsent.isEmpty {
            let count = unsent.withUnsafeBytes { Darwin.write(master, $0.baseAddress, min($0.count, 4096)) }
            if count > 0 { unsent.removeFirst(count); continue }
            if errno == EINTR { continue }
            guard errno == EAGAIN else { unsent = []; return }
            // The program isn't reading. The rest waits until it does.
            if writer == nil {
                let new = DispatchSource.makeWriteSource(fileDescriptor: master, queue: queue)
                new.setEventHandler { [weak self] in self?.push() }
                writer = new
                new.resume()
            }
            return
        }
        writer?.cancel(); writer = nil
    }

    func resize(columns: Int, rows: Int) {
        queue.async { [self] in
            guard !isClosed, columns != screen.columns || rows != screen.rows else { return }
            screen.resize(columns: columns, rows: rows)
            var size = winsize(ws_row: UInt16(clamping: rows), ws_col: UInt16(clamping: columns), ws_xpixel: 0, ws_ypixel: 0)
            _ = ioctl(master, TIOCSWINSZ, &size)
            tell()
        }
    }
    func setHistoryLimit(_ limit: Int) { queue.async { self.screen.historyLimit = limit } }
    var snapshot: IslandTerminalScreen { queue.sync { screen } }
    /// A program other than the one started here has the terminal, such as a build the shell is waiting for.
    var isBusy: Bool { queue.sync { let front = isClosed ? 0 : tcgetpgrp(master); return front > 0 && front != process } }

    private func closeUp() {
        guard !isClosed else { return }
        isClosed = true
        writer?.cancel(); writer = nil
        reader?.cancel(); reader = nil
    }
    /// Closing a terminal window does the same: everything started in it is told to end.
    func end() {
        queue.async { [self] in
            guard !hasExited else { return }
            let front = tcgetpgrp(master)
            kill(-process, SIGHUP)
            if front > 0, front != process { kill(-front, SIGHUP) }
            closeUp()
            // A shell that won't listen is not left running without a window.
            queue.asyncAfter(deadline: .now() + 2) { [self] in if !hasExited { kill(-process, SIGKILL) } }
        }
    }
}

/// The Island's one shell. It keeps running while the Island is closed and ends with Makista, or when the user ends it.
@MainActor @Observable final class IslandTerminalSession {
    static let shared = IslandTerminalSession()
    enum State: Equatable { case idle, running, ended(Int32), failed(String) }

    private(set) var state = State.idle
    private(set) var title = ""
    /// Something runs in the shell that would be lost with it.
    var isBusy: Bool { state == .running && pty?.isBusy == true }
    /// Drawn by the view; not observed, since it changes with every letter.
    @ObservationIgnored private(set) var screen = IslandTerminalScreen(columns: 80, rows: 24)
    @ObservationIgnored weak var view: IslandTerminalView?
    @ObservationIgnored private var pty: IslandPty?
    @ObservationIgnored private var size = (columns: 80, rows: 12)
    @ObservationIgnored private var run = 0

    static var loginShell: String {
        if let entry = getpwuid(getuid()), let shell = entry.pointee.pw_shell { let path = String(cString: shell); if !path.isEmpty { return path } }
        return "/bin/zsh"
    }

    func start(shell: String = "", folder: String = "", arguments: [String] = [], isLogin: Bool = true, extra: [String: String] = [:]) {
        guard state != .running else { return }
        let settings = IslandController.shared.settings
        let chosen = shell.isEmpty ? settings.terminalShell : shell, path = chosen.isEmpty ? Self.loginShell : (chosen as NSString).expandingTildeInPath
        guard FileManager.default.isExecutableFile(atPath: path) else { state = .failed(t("\(path) isn’t a program.", "\(path) یک برنامه نیست.")); return }
        let wanted = ((folder.isEmpty ? settings.terminalFolder : folder) as NSString).expandingTildeInPath
        var isFolder: ObjCBool = false
        let place = !wanted.isEmpty && FileManager.default.fileExists(atPath: wanted, isDirectory: &isFolder) && isFolder.boolValue ? wanted : NSHomeDirectory()
        var environment = ProcessInfo.processInfo.environment.filter { ["HOME", "USER", "LOGNAME", "PATH", "TMPDIR", "LANG", "LC_ALL", "LC_CTYPE", "SSH_AUTH_SOCK", "__CF_USER_TEXT_ENCODING"].contains($0.key) }
        environment.merge(["TERM": "xterm-256color", "COLORTERM": "truecolor", "TERM_PROGRAM": "Makista", "SHELL": path]) { _, new in new }
        // Without a language, shells take Persian for unreadable bytes.
        if environment["LANG"] == nil, environment["LC_ALL"] == nil, environment["LC_CTYPE"] == nil { environment["LC_CTYPE"] = "UTF-8" }
        environment.merge(extra) { _, new in new }
        run += 1
        let run = run, name = (path as NSString).lastPathComponent
        do {
            let pty = try IslandPty(path: path, name: isLogin ? "-" + name : name, arguments: arguments, folder: place, environment: environment, columns: size.columns, rows: size.rows, historyLimit: settings.terminalLines,
                                    changed: { screen in DispatchQueue.main.async { MainActor.assumeIsolated { IslandTerminalSession.shared.take(screen, run) } } },
                                    ended: { code in DispatchQueue.main.async { MainActor.assumeIsolated { IslandTerminalSession.shared.finished(run, code) } } })
            self.pty = pty
            screen = pty.snapshot
            title = name
            state = .running
        } catch { state = .failed((error as? IslandPty.Failure)?.text ?? error.localizedDescription) }
    }

    /// For a view that has just appeared. From then on, new screens come by themselves.
    func refresh() { if let pty { take(pty.snapshot, run) } }
    private func take(_ new: IslandTerminalScreen, _ run: Int) {
        guard run == self.run, pty != nil, view != nil else { return }
        screen = new
        if !screen.title.isEmpty, screen.title != title { title = screen.title }
        view?.screenChanged()
    }
    private func finished(_ run: Int, _ code: Int32) {
        guard run == self.run, state == .running else { return }
        if let pty { screen = pty.snapshot }
        state = .ended(code)
        pty = nil
        view?.screenChanged()
    }

    func send(_ bytes: [UInt8]) { pty?.send(bytes) }
    func send(_ text: String) { send(Array(text.utf8)) }
    func resize(columns: Int, rows: Int) {
        guard columns > 1, rows > 0, (columns, rows) != size else { return }
        size = (columns, rows)
        pty?.resize(columns: columns, rows: rows)
    }
    func setHistoryLimit(_ limit: Int) { pty?.setHistoryLimit(limit) }
    func end() {
        guard let pty else { state = .idle; return }
        run += 1
        self.pty = nil
        pty.end()
        state = .idle
    }
}
