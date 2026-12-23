import XCTest
@testable import Onyx

final class StatusTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_944_400)
    private func status(_ changes: [String: String] = [:]) -> WatchStatus {
        var v = ["time": "1797944400000", "utcoffset": "3600", "battery": "72", "alerts": "1", "shown": "1", "audio": "1", "media": "1", "heartok": "1", "stepsok": "1",
                 "lastheart": "1797944000000", "lastalert": "1797944000000", "lastcall": "0"]
        v.merge(changes) { $1 }
        return WatchStatus(Data(v.map { "\($0.key)=\($0.value)\n" }.joined().utf8), received: now)
    }
    private func channel(_ k: Channel.Kind, _ s: WatchStatus?, connected: Bool = true, version: Int = 2) -> Channel {
        Channel.all(s, connected: connected, version: version, now: now).first { $0.kind == k }!
    }

    func testMissingHealthPermissionIsExplained() {
        XCTAssertTrue(HealthWriter.explain("Missing com.apple.developer.healthkit entitlement.").contains("installed"))
        XCTAssertEqual(HealthWriter.explain("Something else"), "Something else")
    }

    func testEverythingGood() {
        XCTAssertEqual(Channel.all(status(), connected: true, version: 2, now: now).map(\.level), [.good, .good, .good, .good])
        XCTAssertNil(status().lastCall)
    }

    func testConnectedAloneIsNotGood() {
        XCTAssertEqual(channel(.alerts, nil).level, .unknown)
        var old = status(); old.received = now - 3600
        XCTAssertEqual(channel(.alerts, old).level, .unknown)
        XCTAssertEqual(channel(.alerts, status(), version: 1).level, .unknown)
        XCTAssertEqual(channel(.alerts, status(), connected: false).level, .bad)
    }

    func testEachAlertProblemHasItsOwnFix() {
        XCTAssertEqual(channel(.alerts, status(["alerts": "0"])).fix, .bluetoothSettings)
        XCTAssertEqual(channel(.alerts, status(["shown": "0"])).summary, "Not showing")
        XCTAssertEqual(channel(.calls, status(["audio": "0"])).level, .warn)
        XCTAssertEqual(channel(.health, status(["lastheart": "1797900000000"])).summary, "Gone quiet")
        XCTAssertEqual(channel(.health, status(["lastheart": "1797900000000", "charging": "1"])).summary, "On the charger")
        XCTAssertEqual(channel(.health, status(["lastheart": "0", "laststeps": "0", "charging": "1"])).level, .good)
    }

    func testClock() {
        let paris = TimeZone(identifier: "Europe/Paris")!
        XCTAssertNil(status().clockProblem(zone: paris))
        XCTAssertNotNil(status(["utcoffset": "0"]).clockProblem(zone: paris))
        XCTAssertNotNil(status(["time": "1797944000000"]).clockProblem(zone: paris))
    }

    func testRulesAlwaysSendSomething() {
        XCTAssertEqual(AlertRules().lines, ["rules\t1"])
        XCTAssertEqual(AlertRules(muted: ["b", "a"], quietOn: true, quietFrom: 1320, quietTo: 420).lines, ["rules\t1", "mute\ta", "mute\tb", "quiet\t1320\t420"])
    }

    func testEventsKeepOnlyFixedWords() {
        XCTAssertEqual(LogRecord.route("1797944400000,message,shown", file: "20261222/events.csv", index: 3)?.id, "20261222/events.csv:3")
        XCTAssertNil(LogRecord.route("1797944400000,message,Hello Mom", file: "f", index: 0))
        XCTAssertNil(LogRecord.route("1797944400000,Mom,shown", file: "f", index: 0))
    }

    func testNewFramesAndCommands() {
        XCTAssertEqual(LinkProtocol.Frame(Data([0x15, 0, 0, 65])), .status(Data([65])))
        XCTAssertEqual([UInt8](LinkProtocol.ask(LinkProtocol.status, chunk: 500)), [3, 0xF4, 1])
        XCTAssertEqual(LinkProtocol.versionNumber(Data("watchlink/2".utf8)), 2)
        XCTAssertEqual(LinkProtocol.versionNumber(Data("x".utf8)), 1)
    }

    @MainActor func testRecordsMatchWhatTheServerExpects() throws {
        let r = LogRecord.route("1797944400000,call,phoneapp", file: "f", index: 0)!
        let j = try JSONSerialization.jsonObject(with: OnlineLog.encoder.encode(r)) as? [String: String]
        XCTAssertEqual(j, ["t": "route", "id": "f:0", "at": "2026-12-22T13:00:00Z", "kind": "call", "outcome": "phoneapp"])
    }

    @MainActor func testOutboxReplacesASessionWhenItEnds() {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        UserDefaults.standard.set(true, forKey: "onlineLog")
        defer { UserDefaults.standard.removeObject(forKey: "onlineLog") }
        let log = OnlineLog(file: file)
        var s = LogRecord.session(at: now)
        log.add([s]); s.ended = now; log.add([s])
        XCTAssertEqual(log.waiting, 1)
        XCTAssertEqual(OnlineLog(file: file).waiting, 1)
    }
}
