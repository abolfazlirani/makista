import Foundation
import Testing
@testable import MakistaKit
@testable import PadKit

@Suite struct DockJournalTests {
    typealias V = DockJournal.Value

    @Test func missingSettingsGoBackToMissing() {
        var dock: [String: V] = [:]
        let read = { (k: String) in dock[k] ?? .absent }
        let j = DockJournal.begin(existing: nil, read: read)
        #expect(j.original == ["autohide": .absent, "autohide-delay": .absent])
        dock = j.written
        #expect(j.restoring(read: read) == ["autohide": .absent, "autohide-delay": .absent])
    }

    @Test func theUsersOwnChangeWins() {
        var dock: [String: V] = ["autohide": .bool(false)]
        let read = { (k: String) in dock[k] ?? .absent }
        let j = DockJournal.begin(existing: nil, read: read)
        dock = j.written
        dock["autohide-delay"] = .number(0.2)
        #expect(j.restoring(read: read) == ["autohide": .bool(false)])
    }

    /// After a crash the Dock still holds Makista's values; they must not be taken for the originals.
    @Test func aSecondStartKeepsTheFirstOriginals() {
        var dock: [String: V] = [:]
        let read = { (k: String) in dock[k] ?? .absent }
        let first = DockJournal.begin(existing: nil, read: read)
        dock = first.written
        #expect(DockJournal.begin(existing: first, read: read) == first)
    }

    @Test func wholeNumbersStayWholeAndOlderJournalsStillLoad() throws {
        let j = DockJournal(original: ["autohide": .integer(1), "autohide-delay": .integer(0)])
        #expect(try JSONDecoder().decode(DockJournal.self, from: JSONEncoder().encode(j)) == j)
        #expect(j.restoring { DockJournal.hidden[$0] ?? .absent } == j.original)
        let old = #"{"original":{"autohide":{"absent":{}},"autohide-delay":{"number":{"_0":0.5}}},"written":{"autohide":{"bool":{"_0":true}},"autohide-delay":{"number":{"_0":1000}}}}"#
        #expect(try JSONDecoder().decode(DockJournal.self, from: Data(old.utf8)) == DockJournal(original: ["autohide": .absent, "autohide-delay": .number(0.5)]))
    }
}

@Suite struct SharedItemTests {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    @Test func timerCountsPausesAndExtends() {
        var t = RunningTimer(duration: 60, now: t0)
        #expect(t.remaining(at: t0 + 20) == 40)
        t.pause(now: t0 + 20)
        #expect(t.remaining(at: t0 + 500) == 40 && !t.isFinished(at: t0 + 500))
        t.resume(now: t0 + 500)
        t.add(30, now: t0 + 500)
        #expect(t.remaining(at: t0 + 500) == 70)
        #expect(t.isFinished(at: t0 + 571))
        #expect(t.progress(at: t0 + 571) == 1)
    }

    @Test func stopwatchAddsUp() {
        var s = Stopwatch()
        s.toggle(now: t0); s.lap(now: t0 + 3); s.toggle(now: t0 + 5)
        #expect(s.elapsed(at: t0 + 100) == 5 && s.laps == [3])
        s.toggle(now: t0 + 100)
        #expect(s.elapsed(at: t0 + 102) == 7)
    }

    @Test func awakeSessionEnds() {
        #expect(AwakeSession().isActive(at: .distantFuture))
        #expect(!AwakeSession(end: t0).isActive(at: t0 + 1))
    }

    @Test func savedItemsSurviveMissingFields() throws {
        func read<T: Decodable>(_ type: T.Type, _ json: String) throws -> T { try JSONDecoder().decode(T.self, from: Data(json.utf8)) }
        #expect(try read(Note.self, #"{"text":"a","future":1}"#).text == "a")
        #expect(try read(ToDo.self, #"{"text":"a","isDone":"yes"}"#).isDone == false)
        let t = try read(RunningTimer.self, #"{"duration":60,"pausedRemainder":20}"#)
        #expect(t.isPaused && t.remaining(at: t0) == 20 && !t.hasRung && t.label.isEmpty)
        #expect(throws: DecodingError.self) { try read(RunningTimer.self, #"{"duration":60}"#) }
        #expect(throws: DecodingError.self) { try read(Note.self, #"{"id":"x"}"#) }
        let trip = try read(Countdown.self, #"{"title":"Trip","date":1000}"#)
        #expect(trip.date == Date(timeIntervalSinceReferenceDate: 1000) && trip.symbol == "calendar")
        #expect(try read(Stopwatch.self, #"{"laps":[1,"x",3]}"#).laps == [1, 3])
        #expect(try read(AwakeSession.self, "{}") == AwakeSession())
        var paused = RunningTimer(label: "Tea", duration: 60, now: t0); paused.pause(now: t0 + 5); paused.hasRung = true
        #expect(try JSONDecoder().decode(RunningTimer.self, from: JSONEncoder().encode(paused)) == paused)
    }

    @Test func removedItemsGoBackToTheirPlaces() {
        var list = ["a", "b", "c", "d"].map { ToDo(text: $0) }, removed = Removed<ToDo>()
        let all = list
        removed.take([list[0].id, list[2].id], from: &list)
        #expect(list.map(\.text) == ["b", "d"])
        removed.take([UUID()], from: &list)
        removed.take([list[1].id], from: &list)
        #expect(removed.putBack(into: &list) == [all[3].id] && removed.putBack(into: &list) == [all[0].id, all[2].id])
        #expect(list == all && removed.isEmpty)
    }

    @Test func colorFormats() {
        let c = SharedColor(red: 1, green: 0.5, blue: 0)
        #expect(c.hex == "#FF8000" && c.rgb == "rgb(255, 128, 0)" && c.hsl == "hsl(30, 100%, 50%)")
        #expect(SharedColor(red: 0.5, green: 0.5, blue: 0.5).hsl == "hsl(0, 0%, 50%)")
        #expect(SharedColor(red: 1, green: 0, blue: 0.5).hsl == "hsl(330, 100%, 50%)")
    }
}
