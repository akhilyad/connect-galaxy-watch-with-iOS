import CoreBluetooth
import Foundation

/// The Bluetooth messages shared with the watch (LinkServer.kt). See docs/PROTOCOL.md.
enum LinkProtocol {
    static let service = CBUUID(string: "0B1F5C3A-7D2E-4A96-8C41-5E3A9D0F1A00")
    static let control = CBUUID(string: "0B1F5C3A-7D2E-4A96-8C41-5E3A9D0F1A01")
    static let data = CBUUID(string: "0B1F5C3A-7D2E-4A96-8C41-5E3A9D0F1A02")

    static let version = CBUUID(string: "0B1F5C3A-7D2E-4A96-8C41-5E3A9D0F1A03")

    static let list: UInt8 = 0x01, get: UInt8 = 0x02, status: UInt8 = 0x03, apps: UInt8 = 0x05, catalog: UInt8 = 0x06
    static let rules: UInt8 = 0x44, find: UInt8 = 0x45, restartAlerts: UInt8 = 0x46, set: UInt8 = 0x47, open: UInt8 = 0x48
    static let photo: UInt8 = 0x49, photoEnd: UInt8 = 0x4A
    static let synced: UInt8 = 0x41, contacts: UInt8 = 0x42, ack: UInt8 = 0x43

    enum Frame: Equatable {
        case fileData(Data), listing(Data), status(Data), apps(Data), end(total: Int, crc: UInt32), hint, error(String)
        case catalog(Data), result(request: UInt16, outcome: UInt8, value: Int?)

        init?(_ d: Data) {
            let bytes = [UInt8](d)
            guard bytes.count >= 3 else { return nil }
            let body = Data(bytes.dropFirst(3))
            switch bytes[0] {
            case 0x10: self = .fileData(body)
            case 0x11:
                guard body.count >= 8 else { return nil }
                self = .end(total: Int(body.littleEndian32(at: 0)), crc: body.littleEndian32(at: 4))
            case 0x12: self = .listing(body)
            case 0x14: self = .hint
            case 0x15: self = .status(body)
            case 0x17: self = .apps(body)
            case 0x18: self = .catalog(body)
            case 0x19:
                guard body.count >= 3 else { return nil }
                let b = [UInt8](body)
                self = .result(request: UInt16(b[0]) | UInt16(b[1]) << 8, outcome: b[2], value: Int(String(decoding: b[3...], as: UTF8.self)))
            case 0x1F: self = .error(String(decoding: body, as: UTF8.self))
            default: return nil
            }
        }
    }

    struct RemoteFile: Equatable { let name: String; let size: Int }

    /// Only plain "yyyyMMdd/name.csv" paths are accepted, because the name becomes a path on this phone.
    static func parseListing(_ d: Data) -> [RemoteFile] {
        String(decoding: d, as: UTF8.self).split(separator: "\n").compactMap { line in
            let p = line.split(separator: ",")
            guard p.count == 2, let size = Int(p[1]), size >= 0, p[0].wholeMatch(of: /\d{8}\/[a-z]+\.csv/) != nil else { return nil }
            return RemoteFile(name: String(p[0]), size: size)
        }
    }

    /// LIST, STATUS, APPS and CATALOG: a code and the packet size to answer with.
    static func ask(_ command: UInt8, chunk: UInt16) -> Data { Data([command]) + chunk.littleEndianData }

    /// "watchlink/2" is 2. Version 1 watches have no status, events or alert rules.
    static func versionNumber(_ d: Data) -> Int { String(decoding: d, as: UTF8.self).split(separator: "/").last.flatMap { Int($0) } ?? 1 }

    /// SET and OPEN: the request number comes back in the watch's answer.
    static func request(_ command: UInt8, _ number: UInt16, _ text: String) -> Data { Data([command]) + number.littleEndianData + Data(text.utf8) }

    /// A photo in numbered pieces, then its size and checksum. An empty photo removes the one on the watch.
    static func photoCommands(_ d: Data, request: UInt16, limit: Int) -> [Data] {
        let step = max(1, limit - 3)
        let parts = stride(from: 0, to: d.count, by: step).enumerated().map { i, at in
            Data([photo]) + UInt16(i).littleEndianData + d.subdata(in: at..<min(at + step, d.count))
        }
        return parts + [Data([photoEnd]) + request.littleEndianData + UInt32(d.count).littleEndianData + CRC32.checksum(d).littleEndianData]
    }

    static func getCommand(name: String, offset: Int, length: Int, chunk: UInt16) -> Data {
        let n = Data(name.utf8)
        return Data([get, UInt8(n.count)]) + n + UInt32(offset).littleEndianData + UInt32(length).littleEndianData + chunk.littleEndianData
    }

    /// Splits lines into ordered pieces of at most `limit` bytes. Bit 0 of the flag starts a list and bit 1 ends it.
    /// Pieces break only between lines, so a name with accents is never cut in the middle of a letter.
    static func pieces(command: UInt8, lines: [String], limit: Int) -> [Data] {
        var chunks: [Data] = []
        var now = Data()
        for line in lines {
            let bytes = Data((line + "\n").utf8)
            guard bytes.count <= limit - 2 else { continue }
            if now.count + bytes.count > limit - 2 { chunks.append(now); now = Data() }
            now.append(bytes)
        }
        if !now.isEmpty { chunks.append(now) }
        return chunks.enumerated().map { i, c in
            Data([command, (i == 0 ? 1 : 0) | (i == chunks.count - 1 ? 2 : 0)]) + c
        }
    }
}

extension FixedWidthInteger {
    var littleEndianData: Data { withUnsafeBytes(of: littleEndian) { Data($0) } }
}

extension Data {
    func littleEndian32(at i: Int) -> UInt32 {
        let b = [UInt8](self)
        return UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
    }
}

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { i in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1) }
        return c
    }

    static func checksum(_ d: Data) -> UInt32 {
        var c: UInt32 = 0xFFFFFFFF
        for b in d { c = table[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFFFFFF
    }
}
