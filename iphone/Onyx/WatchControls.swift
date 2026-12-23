import Foundation

/// A quick setting as the watch reported it. `value` is nil when the watch won't tell.
struct WatchControl: Equatable {
    var value: Int?
    var min = 0, max = 1
    /// False when the watch doesn't let WatchLink change it.
    var allowed = true

    /// "value,min,max,allowed"
    init?(_ text: String) {
        let p = text.split(separator: ",").map(String.init)
        guard p.count == 4, let low = Int(p[1]), let high = Int(p[2]), low < high else { return nil }
        value = Int(p[0]); min = low; max = high; allowed = p[3] == "1"
    }
}

/// Changes made here that the watch has not confirmed yet. The newest change to a setting replaces the one before it.
struct ChangeBox: Codable, Equatable {
    struct Change: Codable, Equatable {
        var value: Int
        var made: Date
        /// The request number while an answer is awaited.
        var request: UInt16?
        var tries = 0
    }
    enum Outcome: Equatable { case done, notAllowed, unknown, different, silent }

    private(set) var changes: [String: Change] = [:]
    private var last: UInt16 = 0

    /// A volume chosen yesterday would be a surprise today.
    static let keep: TimeInterval = 12 * 3600
    static let maxTries = 2

    mutating func nextRequest() -> UInt16 { last = last &+ 1; return last }

    mutating func want(_ key: String, _ value: Int, now: Date = .now) { changes[key] = Change(value: value, made: now) }

    /// Changes to send now, each with its request number.
    mutating func due(now: Date = .now) -> [(key: String, value: Int, request: UInt16)] {
        changes = changes.filter { now.timeIntervalSince($0.value.made) < Self.keep }
        var out: [(key: String, value: Int, request: UInt16)] = []
        for key in changes.keys.sorted() where changes[key]?.request == nil {
            let r = nextRequest()
            changes[key]?.request = r; changes[key]?.tries += 1
            out.append((key, changes[key]!.value, r))
        }
        return out
    }

    /// The setting this answer belongs to. An answer to an older change of the same setting is nobody's.
    mutating func answered(_ request: UInt16) -> String? {
        guard let key = changes.first(where: { $0.value.request == request })?.key else { return nil }
        changes[key] = nil
        return key
    }

    /// No answer came. Returns the setting when it was given up, nil when it will be sent again.
    mutating func unanswered(_ request: UInt16) -> String? {
        guard let key = changes.first(where: { $0.value.request == request })?.key else { return nil }
        guard changes[key]!.tries < Self.maxTries else { changes[key] = nil; return key }
        changes[key]?.request = nil
        return nil
    }

    /// The link dropped, so whatever was on its way is sent again next time.
    mutating func disconnected() { for key in changes.keys { changes[key]?.request = nil; changes[key]?.tries = 0 } }
}

/// The apps, tiles and faces installed on the watch, see Catalog.kt.
struct WatchCatalog: Equatable {
    struct Item: Equatable, Identifiable, Hashable { let id: String; let name: String }
    var apps: [Item] = [], tiles: [Item] = [], faces: [Item] = []
    var current: Item?

    init() {}
    init(_ d: Data) {
        for line in String(decoding: d, as: UTF8.self).split(separator: "\n") {
            let p = line.split(separator: "\t").map(String.init)
            guard p.count == 3 else { continue }
            let item = Item(id: p[1], name: p[2])
            switch p[0] { case "app": apps.append(item); case "tile": tiles.append(item); case "face": faces.append(item); case "current": current = item; default: break }
        }
    }
}

/// The watch's last answers, kept on this phone so every page has something to show at once.
struct AnswerStore {
    var defaults = UserDefaults.standard
    func save(_ d: Data, as name: String, at date: Date = .now) { defaults.set(d, forKey: "answer.\(name)"); defaults.set(date, forKey: "answer.\(name).at") }
    func load(_ name: String) -> (data: Data, at: Date)? {
        guard let d = defaults.data(forKey: "answer.\(name)"), let at = defaults.object(forKey: "answer.\(name).at") as? Date else { return nil }
        return (d, at)
    }
    func clear() { for n in ["status", "apps", "catalog"] { defaults.removeObject(forKey: "answer.\(n)"); defaults.removeObject(forKey: "answer.\(n).at") } }
}
