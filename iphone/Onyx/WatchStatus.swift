import Foundation

struct SeenApp: Equatable, Identifiable {
    let id: String   // bundle id
    let name: String

    static func parse(_ d: Data) -> [SeenApp] {
        String(decoding: d, as: UTF8.self).split(separator: "\n").compactMap { line in
            let p = line.split(separator: "\t")
            return p.count == 2 ? SeenApp(id: String(p[0]), name: String(p[1])) : nil
        }
    }
}

/// The watch's answer to a status question, see Status.kt.
struct WatchStatus: Equatable {
    var app = "", model = ""
    var clock = Date.distantPast, utcOffset = 0
    var battery = 0, charging = false
    var alertsOn = false, shownOnWatch = true, callAudio = false, media = false
    var lastAlert: Date?, lastCall: Date?, lastMedia: Date?
    var heartAllowed = true, stepsAllowed = true
    var lastHeart: Date?, lastSteps: Date?
    /// Quick settings by name. Empty for a watch app older than version 3.
    var controls: [String: WatchControl] = [:]
    /// The alert rules the watch holds. Nil for a watch app older than version 3.
    var rulesChecksum: UInt32?
    /// Onyx's face on the watch. `asking` means the wearer still has to allow it, `installed` that only they can choose it.
    enum FaceState: String { case none, showing, installed, asking }
    var faceState = FaceState.none
    /// The photo the watch holds, 0 for none. Nil for a watch app older than version 4.
    var photoChecksum: UInt32?
    var tileAdded = false
    var received = Date.distantPast

    init() {}

    init(_ d: Data, received: Date) {
        var v: [String: String] = [:]
        for line in String(decoding: d, as: UTF8.self).split(separator: "\n") {
            if let i = line.firstIndex(of: "=") { v[String(line[..<i])] = String(line[line.index(after: i)...]) }
        }
        func date(_ k: String) -> Date? { v[k].flatMap(Double.init).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0 / 1000) : nil } }
        func on(_ k: String) -> Bool { v[k] == "1" }
        app = v["app"] ?? ""; model = v["model"] ?? ""
        clock = date("time") ?? received; utcOffset = v["utcoffset"].flatMap { Int($0) } ?? TimeZone.current.secondsFromGMT(for: received)
        battery = v["battery"].flatMap { Int($0) } ?? 0; charging = on("charging")
        alertsOn = on("alerts"); shownOnWatch = on("shown"); callAudio = on("audio"); media = on("media")
        lastAlert = date("lastalert"); lastCall = date("lastcall"); lastMedia = date("lastmedia")
        heartAllowed = on("heartok"); stepsAllowed = on("stepsok")
        lastHeart = date("lastheart"); lastSteps = date("laststeps")
        rulesChecksum = v["rulesum"].flatMap { UInt32($0) }
        faceState = v["facestate"].flatMap(FaceState.init(rawValue:)) ?? .none
        photoChecksum = v["photosum"].flatMap { UInt32($0) }; tileAdded = on("tileadded")
        for (k, text) in v where k.hasPrefix("c.") { controls[String(k.dropFirst(2))] = WatchControl(text) }
        self.received = received
    }
}

enum Level: Int, Comparable {
    case good, unknown, warn, bad
    static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
}

/// One thing the watch does for the wearer, judged by what really came through.
struct Channel: Identifiable, Equatable {
    enum Kind: String, CaseIterable { case alerts, calls, music, health }
    enum Fix: Equatable { case none, bluetoothSettings, restartAlerts, sync }
    let kind: Kind
    var level: Level
    var summary: String
    var detail: String
    var fix = Fix.none
    var lastSeen: Date?
    var id: Kind { kind }

    /// How long an answer counts as current. The watch checks in every 10 minutes when the app is closed.
    static let fresh: TimeInterval = 15 * 60

    static func all(_ s: WatchStatus?, connected: Bool, version: Int, now: Date = .now) -> [Channel] {
        guard connected else {
            return Kind.allCases.map { Channel(kind: $0, level: .bad, summary: "No link", detail: "Bring the watch near this iPhone. It connects by itself.", lastSeen: s?.last($0)) }
        }
        guard version == 0 || version >= 2 else {
            return Kind.allCases.map { Channel(kind: $0, level: .unknown, summary: "Can't tell", detail: "The WatchLink app on the watch is too old to report this. Install the newest one.") }
        }
        guard let s, now.timeIntervalSince(s.received) < fresh else {
            return Kind.allCases.map { Channel(kind: $0, level: .unknown, summary: "Checking", detail: "Waiting for the watch to answer.", lastSeen: s?.last($0)) }
        }
        return [alerts(s), calls(s), music(s), health(s, now: now)]
    }

    private static func alerts(_ s: WatchStatus) -> Channel {
        var c = Channel(kind: .alerts, level: .good, summary: s.lastAlert == nil ? "Ready" : "Arriving", detail: "Messages and app alerts go straight from this iPhone to the watch.", fix: .restartAlerts, lastSeen: s.lastAlert)
        if !s.alertsOn {
            c.level = .bad; c.summary = "Not shared"; c.fix = .bluetoothSettings
            c.detail = "In Settings > Bluetooth, tap the (i) next to the watch and turn on Share System Notifications."
        } else if !s.shownOnWatch {
            c.level = .bad; c.summary = "Not showing"; c.fix = .none
            c.detail = "They reach the watch, but it isn't allowed to show them. On the watch: Settings > Notifications, then turn on WatchLink."
        }
        return c
    }

    private static func calls(_ s: WatchStatus) -> Channel {
        s.callAudio
            ? Channel(kind: .calls, level: .good, summary: "Ready", detail: "Calls ring in the watch's own Phone app, with sound on the watch.", lastSeen: s.lastCall)
            : Channel(kind: .calls, level: .warn, summary: "No sound", detail: "Calls ring on the watch, but you can't talk through it. In Settings > Bluetooth, tap the watch so it says Connected.", fix: .bluetoothSettings, lastSeen: s.lastCall)
    }

    private static func music(_ s: WatchStatus) -> Channel {
        s.media
            ? Channel(kind: .music, level: .good, summary: "Ready", detail: "Play, skip and volume work from the watch.", lastSeen: s.lastMedia)
            : Channel(kind: .music, level: .warn, summary: "Not linked", detail: "The watch can't reach this iPhone's player yet.", fix: .restartAlerts, lastSeen: s.lastMedia)
    }

    private static func health(_ s: WatchStatus, now: Date) -> Channel {
        let last = [s.lastHeart, s.lastSteps].compactMap { $0 }.max()
        if !s.heartAllowed || !s.stepsAllowed {
            return Channel(kind: .health, level: .warn, summary: "Not allowed", detail: "Open WatchLink on the watch and allow heart rate and activity.", lastSeen: last)
        }
        if s.charging, last.map({ now.timeIntervalSince($0) > 3600 }) ?? true {
            return Channel(kind: .health, level: .good, summary: "On the charger", detail: "New readings start when the watch is back on the wrist.", fix: .sync, lastSeen: last)
        }
        guard let last else { return Channel(kind: .health, level: .unknown, summary: "No reading yet", detail: "The first readings can take a while. The watch has to be on the wrist.", fix: .sync) }
        return now.timeIntervalSince(last) > 6 * 3600
            ? Channel(kind: .health, level: .warn, summary: "Gone quiet", detail: "No new reading for a while. Check that the watch is on the wrist and not in power saving.", fix: .sync, lastSeen: last)
            : Channel(kind: .health, level: .good, summary: "Recording", detail: "Heart rate and steps are collected on the watch and copied here.", fix: .sync, lastSeen: last)
    }
}

extension WatchStatus {
    /// The name on the box, for the Galaxy Watch7 this was made for.
    var title: String { model.hasPrefix("SM-L30") || model.hasPrefix("SM-L31") ? "Galaxy Watch7" : "Galaxy Watch" }

    func last(_ k: Channel.Kind) -> Date? {
        switch k { case .alerts: lastAlert; case .calls: lastCall; case .music: lastMedia; case .health: [lastHeart, lastSteps].compactMap { $0 }.max() }
    }

    /// Nil when the watch shows the right time. A small difference is normal, because the answer takes a moment to arrive.
    func clockProblem(zone: TimeZone = .current) -> String? {
        if utcOffset != zone.secondsFromGMT(for: received) { return "The watch is in another time zone than this iPhone." }
        let off = Int(abs(clock.timeIntervalSince(received)) / 60)
        return off >= 2 ? "The watch's clock is \(off) minutes off." : nil
    }
}
