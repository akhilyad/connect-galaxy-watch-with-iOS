import XCTest
@testable import Onyx

final class LinkTests: XCTestCase {
    private var store: ReadingStore!

    override func setUp() { store = ReadingStore(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)) }
    override func tearDown() { try? FileManager.default.removeItem(at: store.root) }

    func testChecksumMatchesTheStandardValue() { XCTAssertEqual(CRC32.checksum(Data("123456789".utf8)), 0xCBF43926) }

    func testListingRejectsAnythingThatIsNotADayAndCsvFile() {
        let text = "20261222/hr.csv,10\n../../evil.csv,5\n20261222/../x.csv,5\n20261222/steps.csv,abc\n"
        XCTAssertEqual(LinkProtocol.parseListing(Data(text.utf8)), [.init(name: "20261222/hr.csv", size: 10)])
    }

    func testGetCommandLayout() {
        XCTAssertEqual([UInt8](LinkProtocol.getCommand(name: "a", offset: 258, length: 3, chunk: 500)), [2, 1, 97, 2, 1, 0, 0, 3, 0, 0, 0, 0xF4, 1])
    }

    func testEndFrame() {
        XCTAssertEqual(LinkProtocol.Frame(Data([0x11, 0, 0, 5, 0, 0, 0, 1, 2, 3, 4])), .end(total: 5, crc: 0x04030201))
        XCTAssertNil(LinkProtocol.Frame(Data([0x11, 0, 0, 5])))
    }

    func testPiecesNeverSplitALineAndMarkStartAndEnd() {
        let lines = ["Zoé\t+331", "José\t+332", "Ana\t+333"]
        let pieces = LinkProtocol.pieces(command: 0x42, lines: lines, limit: 24)
        XCTAssertGreaterThan(pieces.count, 1)
        XCTAssertTrue(pieces.allSatisfy { $0.count <= 24 })
        XCTAssertEqual(pieces.first?[1], 1)
        XCTAssertEqual(pieces.last?[1], 2)
        XCTAssertEqual(pieces.map { String(decoding: $0.dropFirst(2), as: UTF8.self) }.joined(), lines.joined(separator: "\n") + "\n")
        XCTAssertEqual(LinkProtocol.pieces(command: 0x42, lines: ["a"], limit: 24).first?[1], 3)
    }

    func testHalfReceivedLineWaits() throws {
        try store.append(Data("1000,72.0\n20".utf8), to: "20261222/hr.csv")
        let first = store.lines("20261222/hr.csv", from: 0)
        XCTAssertEqual(first.lines, ["1000,72.0"])
        try store.append(Data("00,80.0\n".utf8), to: "20261222/hr.csv")
        XCTAssertEqual(store.lines("20261222/hr.csv", from: first.end).lines, ["2000,80.0"])
    }

    func testAnOldHeartReadingIsNotShownAsCurrent() {
        let r = HeartReading(date: Date(timeIntervalSince1970: 0), bpm: 88.6)
        XCTAssertEqual(r.current(at: Date(timeIntervalSince1970: 1799)), 89)
        XCTAssertNil(r.current(at: Date(timeIntervalSince1970: 1800)))
    }

    func testReadingsAreParsedAndThinned() {
        XCTAssertNil(ReadingStore.heart("1000,0"))
        XCTAssertNil(ReadingStore.steps("2000,1000,5"))
        XCTAssertEqual(ReadingStore.steps("1000,2000,5")?.count, 5)
        let r = [0, 10, 61].map { HeartReading(date: Date(timeIntervalSince1970: $0), bpm: 70) }
        XCTAssertEqual(ReadingStore.onePerMinute(r).count, 2)
    }

    func testStepsTodayIgnoresYesterday() throws {
        let now = Date()
        let start = Calendar.current.startOfDay(for: now).timeIntervalSince1970 * 1000
        try store.append(Data("\(Int(start) - 5000),\(Int(start) - 1000),100\n\(Int(start)),\(Int(start) + 1),7\n".utf8), to: "20261222/steps.csv")
        XCTAssertEqual(store.stepsToday(now: now), 7)
        XCTAssertEqual(store.stepsByHour(now: now), [HourSteps(hour: 0, count: 7)])
    }

    func testOldDaysAreRemoved() throws {
        try store.append(Data("x\n".utf8), to: "20200101/hr.csv")
        try store.append(Data("x\n".utf8), to: "20990101/hr.csv")
        store.removeOld()
        XCTAssertEqual(store.names(), ["20990101/hr.csv"])
    }
}
