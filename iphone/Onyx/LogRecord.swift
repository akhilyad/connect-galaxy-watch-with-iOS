import Foundation

/// One line of the online log. Every field is a fixed word, a number or a time. Nothing here can hold a message, a name or a number.
struct LogRecord: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case session, route, sync, error }
    var t: Kind
    var id: String
    var at: Date
    var ended: Date?
    var reason: String?
    var kind: String?
    var outcome: String?
    var ms: Int?
    var bytes: Int?
    var ok: Bool?
    var code: String?
    var step: String?

    static func session(at: Date = .now) -> LogRecord { .init(t: .session, id: UUID().uuidString, at: at) }
    static func sync(began: Date, bytes: Int, ok: Bool, now: Date = .now) -> LogRecord {
        .init(t: .sync, id: UUID().uuidString, at: began, ms: Int(now.timeIntervalSince(began) * 1000), bytes: bytes, ok: ok)
    }
    static func error(_ code: String, step: String) -> LogRecord { .init(t: .error, id: UUID().uuidString, at: .now, code: code, step: step) }

    private static let kinds: Set = ["call", "missed", "message", "alert", "audio", "alerts", "battery"]

    /// A line of the watch's events.csv. The identifier is its place in the file, so sending it twice changes nothing.
    static func route(_ line: String, file: String, index: Int) -> LogRecord? {
        let p = line.split(separator: ",").map(String.init)
        guard p.count == 3, let ms = Double(p[0]), kinds.contains(p[1]), p[2].wholeMatch(of: /[a-z0-9_]{1,16}/) != nil else { return nil }
        return .init(t: .route, id: "\(file):\(index)", at: Date(timeIntervalSince1970: ms / 1000), kind: p[1], outcome: p[2])
    }

    var isAlert: Bool { t == .route && ["call", "missed", "message", "alert"].contains(kind) }
}
