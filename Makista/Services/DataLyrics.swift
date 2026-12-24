import Foundation
import Observation

struct LyricLine: Equatable, Sendable, Identifiable {
    var id: Int
    var time: Double
    var text: String
}

struct Lyrics: Equatable, Sendable {
    /// In order of time. Empty when only plain text is known.
    var lines: [LyricLine] = []
    var plain = ""
    var isInstrumental = false

    /// The line being sung at `seconds`, or nil before the first.
    func current(at seconds: Double) -> Int? {
        var low = 0, high = lines.count
        while low < high { let mid = (low + high) / 2; if lines[mid].time <= seconds { low = mid + 1 } else { high = mid } }
        return low == 0 ? nil : low - 1
    }
}

enum LRC {
    /// Reads `[mm:ss.xx]` lines, several times on one line, `[offset:ms]` and the word times some files carry.
    static func parse(_ text: String) -> [LyricLine] {
        var found: [(time: Double, text: String)] = [], offset = 0.0
        for raw in text.split(whereSeparator: \.isNewline) {
            var rest = raw.drop { $0.isWhitespace || $0 == "\u{FEFF}" }, times: [Double] = []
            while rest.first == "[", let end = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<end]
                if let time = seconds(tag) { times.append(time) }
                else if tag.lowercased().hasPrefix("offset:"), let ms = Double(tag.dropFirst(7).trimmingCharacters(in: .whitespaces)) { offset = ms / 1000 }
                else { break }
                rest = rest[rest.index(after: end)...].drop { $0 == " " }
            }
            guard !times.isEmpty else { continue }
            let words = removeWordTimes(rest).trimmingCharacters(in: .whitespaces)
            for time in times { found.append((time, words)) }
        }
        // A positive offset shows the words sooner.
        return found.enumerated().sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }
            .enumerated().map { LyricLine(id: $0, time: max(0, $1.element.time - offset), text: $1.element.text) }
    }

    private static func seconds(_ tag: Substring) -> Double? {
        let parts = tag.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3, parts.allSatisfy({ $0.first?.isASCII == true && $0.first?.isNumber == true }) else { return nil }
        // Some files write the fraction after a colon: [01:02:50].
        if parts.count == 3, let m = Double(parts[0]), let s = Double(parts[1]), let f = Double("0." + parts[2]), s < 60 { return m * 60 + s + f }
        guard parts.count == 2, let m = Double(parts[0]), let s = Double(parts[1].replacingOccurrences(of: ",", with: ".")), s < 60 else { return nil }
        return m * 60 + s
    }

    private static func removeWordTimes(_ text: Substring) -> String {
        var result = "", rest = text
        while let start = rest.firstIndex(of: "<"), let end = rest[start...].firstIndex(of: ">") {
            let isTime = seconds(rest[rest.index(after: start)..<end]) != nil
            result += isTime ? rest[..<start] : rest[...end]
            rest = rest[rest.index(after: end)...]
        }
        return result + rest
    }
}

/// Words of the song from LRCLIB, a free public library. Off until the user turns it on; kept in memory only.
@MainActor @Observable final class LyricsData {
    static let shared = LyricsData()

    private(set) var state = DataState<Lyrics>.problem(.off)
    @ObservationIgnored private var remembered: [(key: String, lyrics: Lyrics?)] = []
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var key = ""
    @ObservationIgnored private var blockedUntil: Date?
    @ObservationIgnored let server: URL
    @ObservationIgnored private let session = WebAccess.session()

    init(server: URL = URL(string: "https://lrclib.net")!) { self.server = server }

    /// Call when the song changes and only while lyrics are on screen. Sends the title, artist, album and length.
    func load(title: String, artist: String, album: String, duration: Double?) {
        let choice = DataStore.shared.settings.lyrics
        guard choice.isOn else { task?.cancel(); key = ""; state = .problem(.off); return }
        guard !title.isEmpty, !artist.isEmpty else { task?.cancel(); key = ""; state = .problem(.notFound); return }
        let new = [title, artist, album, duration.map { String(Int($0.rounded())) } ?? ""].joined(separator: "\u{1F}")
        if new == key, state.value != nil || state == .loading || state == .problem(.notFound) { return }
        key = new
        task?.cancel()
        if let known = remembered.first(where: { $0.key == new }) { state = known.lyrics.map { .ready($0) } ?? .problem(.notFound); return }
        if let blockedUntil, blockedUntil > .now { state = .problem(.tryLater(blockedUntil)); return }
        guard let url = Self.address(server, title: title, artist: artist, album: album, duration: duration) else { state = .problem(.badAddress); return }
        state = .loading
        task = Task { [session] in
            do {
                let (data, response) = try await session.data(for: WebAccess.request(url))
                guard !Task.isCancelled, key == new else { return }
                switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
                case 200: let lyrics = try Self.read(data); remember(new, lyrics, choice.rememberedSongs); state = .ready(lyrics)
                case 404: remember(new, nil, choice.rememberedSongs); state = .problem(.notFound)
                case 429:
                    let wait = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 60
                    let until = Date.now.addingTimeInterval(wait)
                    blockedUntil = until; state = .problem(.tryLater(until))
                case let code: state = .problem(.unexpectedStatus(code))
                }
            } catch {
                if !Task.isCancelled, key == new { state = .problem(.from(error)) }
            }
        }
    }

    func forgetAll() { remembered = []; key = ""; state = .idle }

    private func remember(_ key: String, _ lyrics: Lyrics?, _ limit: Int) {
        remembered.append((key, lyrics))
        if remembered.count > max(1, limit) { remembered.removeFirst(remembered.count - max(1, limit)) }
    }

    nonisolated static func address(_ server: URL, title: String, artist: String, album: String, duration: Double?) -> URL? {
        var parts = URLComponents(url: server.appending(path: "api/get"), resolvingAgainstBaseURL: false)
        var items = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist)]
        if !album.isEmpty { items.append(URLQueryItem(name: "album_name", value: album)) }
        if let duration, (1...3600).contains(duration) { items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
        parts?.queryItems = items
        // Servers read a bare plus as a space.
        let query = parts?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        parts?.percentEncodedQuery = query
        return parts?.url
    }

    nonisolated static func read(_ data: Data) throws -> Lyrics {
        struct Answer: Decodable { var instrumental: Bool?; var plainLyrics: String?; var syncedLyrics: String? }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { throw DataProblem.badAnswer }
        let lyrics = Lyrics(lines: LRC.parse(answer.syncedLyrics ?? ""), plain: answer.plainLyrics ?? "", isInstrumental: answer.instrumental ?? false)
        guard lyrics.isInstrumental || !lyrics.lines.isEmpty || !lyrics.plain.isEmpty else { throw DataProblem.notFound }
        return lyrics
    }
}
