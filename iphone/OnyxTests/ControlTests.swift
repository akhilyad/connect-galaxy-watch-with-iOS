import XCTest
@testable import Onyx

final class ControlTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_944_400)

    func testControlReadings() {
        XCTAssertEqual(WatchControl("7,0,15,1")?.value, 7)
        let hidden = WatchControl("-,0,1,0")
        XCTAssertNil(hidden?.value); XCTAssertEqual(hidden?.allowed, false)
        XCTAssertNil(WatchControl("7,0,15")); XCTAssertNil(WatchControl("1,1,1,1"))
        let s = WatchStatus(Data("battery=50\nrulesum=3421780262\nc.media=7,0,15,1\nc.odd=x\n".utf8), received: now)
        XCTAssertEqual(s.controls.keys.sorted(), ["media"]); XCTAssertEqual(s.rulesChecksum, 3_421_780_262)
    }

    func testTheNewestChangeWins() {
        var box = ChangeBox()
        box.want("media", 3, now: now)
        let first = box.due(now: now)
        XCTAssertEqual(first.map(\.value), [3]); XCTAssertTrue(box.due(now: now).isEmpty)
        box.want("media", 9, now: now)
        let second = box.due(now: now)
        XCTAssertNil(box.answered(first[0].request))   // the old answer must not clear the new change
        XCTAssertEqual(box.changes["media"]?.value, 9)
        XCTAssertEqual(box.answered(second[0].request), "media"); XCTAssertTrue(box.changes.isEmpty)
    }

    func testUnansweredChangesAreTriedTwice() {
        var box = ChangeBox()
        box.want("dnd", 1, now: now)
        XCTAssertNil(box.unanswered(box.due(now: now)[0].request))
        XCTAssertEqual(box.unanswered(box.due(now: now)[0].request), "dnd")
        XCTAssertTrue(box.changes.isEmpty)
    }

    func testChangesWaitForTheLinkButNotForever() throws {
        var box = ChangeBox()
        box.want("ring", 2, now: now); _ = box.due(now: now); box.disconnected()
        box = try JSONDecoder().decode(ChangeBox.self, from: JSONEncoder().encode(box))
        XCTAssertEqual(box.due(now: now + 3600).map(\.value), [2])
        box.disconnected()
        XCTAssertTrue(box.due(now: now + 13 * 3600).isEmpty); XCTAssertTrue(box.changes.isEmpty)
    }

    func testCatalog() {
        let c = WatchCatalog(Data("app\ta/.A\tAlarm\nface\tf/.F\tBig\nbroken\ntile\tt/.T\tSteps\ncurrent\tf/.F\tBig\n".utf8))
        XCTAssertEqual(c.apps.map(\.name), ["Alarm"]); XCTAssertEqual(c.tiles.count, 1); XCTAssertEqual(c.current, c.faces.first)
    }

    func testRequestsAndResults() {
        XCTAssertEqual([UInt8](LinkProtocol.request(LinkProtocol.set, 258, "a=1")), [0x47, 2, 1, 97, 61, 49])
        XCTAssertEqual(LinkProtocol.Frame(Data([0x19, 0, 0, 2, 1, 0, 49, 53])), .result(request: 258, outcome: 0, value: 15))
        XCTAssertEqual(LinkProtocol.Frame(Data([0x19, 0, 0, 2, 1, 4])), .result(request: 258, outcome: 4, value: nil))
        XCTAssertNil(LinkProtocol.Frame(Data([0x19, 0, 0, 2])))
    }

    func testRulesChecksumCoversEveryLine() {
        XCTAssertEqual(AlertRules().checksum, CRC32.checksum(Data("rules\t1\n".utf8)))
        XCTAssertNotEqual(AlertRules().checksum, AlertRules(muted: ["a"]).checksum)
    }

    func testAnswersAreKept() {
        let d = UserDefaults(suiteName: UUID().uuidString)!
        let s = AnswerStore(defaults: d)
        s.save(Data([1]), as: "status", at: now)
        XCTAssertEqual(s.load("status")?.data, Data([1])); XCTAssertEqual(s.load("status")?.at, now)
        s.clear(); XCTAssertNil(s.load("status"))
    }
}
