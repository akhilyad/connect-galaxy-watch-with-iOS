import Foundation

/// Which apps may alert on the watch, and when it stays silent. The watch stores a copy and applies it by itself.
struct AlertRules: Codable, Equatable {
    var muted: Set<String> = []
    var quietOn = false
    var quietFrom = 22 * 60, quietTo = 7 * 60   // minutes from midnight

    private static let key = "alertRules"
    static func load() -> AlertRules { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(AlertRules.self, from: $0) } ?? AlertRules() }
    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key) }

    /// The first line is always there, so that clearing every rule still sends something.
    var lines: [String] {
        ["rules\t1"] + muted.sorted().map { "mute\t\($0)" } + (quietOn && quietFrom != quietTo ? ["quiet\t\(quietFrom)\t\(quietTo)"] : [])
    }

    /// What the watch reports once it holds exactly these rules.
    var checksum: UInt32 { CRC32.checksum(Data(lines.map { $0 + "\n" }.joined().utf8)) }
}
