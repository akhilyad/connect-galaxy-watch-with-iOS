import Foundation

struct HeartReading: Equatable {
    let date: Date; let bpm: Double
    /// The number to show without its age, such as on the watch picture. Nil once it is too old to pass for the present.
    func current(at now: Date = .now) -> Int? { now.timeIntervalSince(date) < 30 * 60 ? Int(bpm.rounded()) : nil }
}
struct HourHeart: Equatable, Identifiable { let hour: Int; let low, average, high: Double; var id: Int { hour } }
struct HourSteps: Equatable, Identifiable { let hour: Int; let count: Int; var id: Int { hour } }
struct StepReading: Equatable { let start: Date; let end: Date; let count: Int }

/// The watch's files as they arrive on this phone: Application Support/Readings/<yyyyMMdd>/hr.csv and steps.csv.
struct ReadingStore {
    let root: URL

    static let standard = ReadingStore(root: URL.applicationSupportDirectory.appending(path: "Readings"))

    func url(_ name: String) -> URL { root.appending(path: name) }

    func size(_ name: String) -> Int {
        (try? FileManager.default.attributesOfItem(atPath: url(name).path)[.size] as? Int) ?? 0
    }

    func append(_ data: Data, to name: String) throws {
        let file = url(name)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: file.path) { try Data().write(to: file) }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }

    /// Every file held, as "yyyyMMdd/name.csv", oldest first.
    func names() -> [String] {
        let days = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return days.sorted().flatMap { day in
            ((try? FileManager.default.contentsOfDirectory(atPath: root.appending(path: day).path)) ?? [])
                .filter { $0.hasSuffix(".csv") }.sorted().map { "\(day)/\($0)" }
        }
    }

    /// The watch keeps at most 14 days, so after 30 the phone's copy is never needed again. Apple Health keeps the readings.
    func removeOld(now: Date = .now) {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd"
        let oldest = f.string(from: now.addingTimeInterval(-30 * 86_400))
        for day in Set(names().map { String($0.prefix(8)) }) where day < oldest { try? FileManager.default.removeItem(at: root.appending(path: day)) }
    }

    /// Complete lines from a byte position on, and the position after them. A half-received last line waits for the next sync.
    func lines(_ name: String, from offset: Int) -> (lines: [String], end: Int) {
        guard let data = try? Data(contentsOf: url(name)), offset <= data.count else { return ([], offset) }
        let rest = Data(data[offset...])
        guard let last = rest.lastIndex(of: UInt8(ascii: "\n")) else { return ([], offset) }
        let text = String(decoding: rest[...last], as: UTF8.self)
        return (text.split(separator: "\n").map(String.init), offset + last + 1)
    }

    static func heart(_ line: String) -> HeartReading? {
        let p = line.split(separator: ",")
        guard p.count == 2, let ms = Double(p[0]), let bpm = Double(p[1]), (25...250).contains(bpm) else { return nil }
        return HeartReading(date: Date(timeIntervalSince1970: ms / 1000), bpm: bpm)
    }

    static func steps(_ line: String) -> StepReading? {
        let p = line.split(separator: ",")
        guard p.count == 3, let s = Double(p[0]), let e = Double(p[1]), let n = Int(p[2]), n > 0, e >= s else { return nil }
        return StepReading(start: Date(timeIntervalSince1970: s / 1000), end: Date(timeIntervalSince1970: e / 1000), count: n)
    }

    /// The watch can report every second. One reading a minute is plenty for Apple Health and keeps it fast.
    static func onePerMinute(_ readings: [HeartReading]) -> [HeartReading] {
        var seen = Set<Int>()
        return readings.filter { seen.insert(Int($0.date.timeIntervalSince1970 / 60)).inserted }
    }

    var latestHeart: HeartReading? {
        names().last { $0.hasSuffix("/hr.csv") }.flatMap { lines($0, from: 0).lines.compactMap(Self.heart).max { $0.date < $1.date } }
    }

    /// Lowest, average and highest heart rate for each hour of today.
    func heartByHour(now: Date = .now) -> [HourHeart] {
        let start = Calendar.current.startOfDay(for: now)
        let today = names().suffix(6).filter { $0.hasSuffix("/hr.csv") }.flatMap { lines($0, from: 0).lines.compactMap(Self.heart) }.filter { $0.date >= start }
        return Dictionary(grouping: today) { Calendar.current.component(.hour, from: $0.date) }.map { hour, r in
            let b = r.map(\.bpm)
            return HourHeart(hour: hour, low: b.min()!, average: b.reduce(0, +) / Double(b.count), high: b.max()!)
        }.sorted { $0.hour < $1.hour }
    }

    func stepsToday(now: Date = .now) -> Int { stepsByHour(now: now).map(\.count).reduce(0, +) }

    func stepsByHour(now: Date = .now) -> [HourSteps] {
        let start = Calendar.current.startOfDay(for: now)
        let today = names().suffix(6).filter { $0.hasSuffix("/steps.csv") }
            .flatMap { lines($0, from: 0).lines.compactMap(Self.steps) }.filter { $0.start >= start }
        return Dictionary(grouping: today) { Calendar.current.component(.hour, from: $0.start) }
            .map { HourSteps(hour: $0, count: $1.map(\.count).reduce(0, +)) }.sorted { $0.hour < $1.hour }
    }
}
