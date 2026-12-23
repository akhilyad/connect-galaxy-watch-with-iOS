import XCTest
import UIKit
@testable import Onyx

final class FaceTests: XCTestCase {
    func testAChoiceTravelsAsOneNumber() {
        XCTAssertEqual(FaceChoice(.stack, .coral).number, 7)
        XCTAssertEqual(FaceChoice(number: 19), FaceChoice(.photo, .lilac))
        XCTAssertNil(FaceChoice(number: 20)); XCTAssertNil(FaceChoice(number: -1))
    }

    func testEveryChoiceHasAPicture() {
        for i in 0..<20 { let c = FaceChoice(number: i)!; XCTAssertNotNil(UIImage(named: c.picture), c.picture) }
    }

    func testTheTileTakesThreeLines() {
        XCTAssertEqual(TileLine.chosen(31), [.steps, .heart, .battery])
        XCTAssertEqual(TileLine.chosen(16), [.link])
    }

    func testAPhotoIsCutIntoNumberedPieces() {
        let d = Data((0..<10).map { UInt8($0) })
        let c = LinkProtocol.photoCommands(d, request: 0x0201, limit: 7)
        XCTAssertEqual(c.count, 4)
        XCTAssertEqual(c[0], Data([0x49, 0, 0, 0, 1, 2, 3]))
        XCTAssertEqual(c[2], Data([0x49, 2, 0, 8, 9]))
        XCTAssertEqual(c[3], Data([0x4A, 1, 2, 10, 0, 0, 0]) + CRC32.checksum(d).littleEndianData)
        XCTAssertEqual(LinkProtocol.photoCommands(Data(), request: 1, limit: 100), [Data([0x4A, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0])])
    }

    func testTheSquareFollowsThePeople() {
        let size = CGSize(width: 400, height: 1000)
        XCTAssertEqual(WatchPhoto.square(in: size, around: nil), CGRect(x: 0, y: 300, width: 400, height: 400))
        XCTAssertEqual(WatchPhoto.square(in: size, around: CGRect(x: 100, y: 50, width: 100, height: 100)), CGRect(x: 0, y: 0, width: 400, height: 400))
        XCTAssertEqual(WatchPhoto.square(in: size, around: CGRect(x: 100, y: 550, width: 100, height: 100)), CGRect(x: 0, y: 400, width: 400, height: 400))
    }

    func testAPhotoIsMadeSmall() throws {
        let big = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 800)).image { c in
            for i in 0..<200 { UIColor(hue: CGFloat(i) / 200, saturation: 0.8, brightness: 0.9, alpha: 1).setFill(); c.fill(CGRect(x: i * 6, y: 0, width: 6, height: 800)) }
        }
        let small = try XCTUnwrap(WatchPhoto.prepare(XCTUnwrap(big.jpegData(compressionQuality: 0.9))))
        let image = try XCTUnwrap(UIImage(data: small))
        XCTAssertEqual(image.size, CGSize(width: 450, height: 450))
        XCTAssertLessThanOrEqual(small.count, 60_000)
        XCTAssertNil(WatchPhoto.prepare(Data("no".utf8)))
    }

    func testReadsFacePhotoAndTileFromTheStatus() {
        let s = WatchStatus(Data("facestate=asking\nc.face=7,0,19,1\nphotosum=4000000000\ntileadded=1\n".utf8), received: .now)
        XCTAssertEqual(s.faceState, .asking); XCTAssertEqual(s.controls["face"]?.value, 7)
        XCTAssertEqual(s.photoChecksum, 4_000_000_000); XCTAssertTrue(s.tileAdded)
        XCTAssertNil(WatchStatus(Data(), received: .now).photoChecksum)
    }
}
