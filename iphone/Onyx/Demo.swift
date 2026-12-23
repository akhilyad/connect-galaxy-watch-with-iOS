#if DEBUG
import Foundation

/// Made-up data for screenshots: launch with -demo good|trouble and -screen watch|faces|settings|notifications|quick|tiles|apps|link|health|log|hello|pair.
@MainActor
enum Demo {
    private static func argument(_ name: String) -> String? {
        let a = ProcessInfo.processInfo.arguments
        return a.firstIndex(of: name).flatMap { a.indices.contains($0 + 1) ? a[$0 + 1] : nil }
    }
    static let mode = argument("-demo")
    static let screen = argument("-screen")
    static var isOn: Bool { mode != nil }

    static var status: WatchStatus {
        var s = WatchStatus()
        s.app = "0.1.30"; s.model = "SM-L310"; s.battery = 72; s.clock = .now; s.received = .now; s.utcOffset = TimeZone.current.secondsFromGMT()
        s.alertsOn = true; s.callAudio = mode != "trouble"; s.media = true; s.shownOnWatch = mode != "trouble"
        s.lastAlert = .now - 240; s.lastCall = .now - 7200; s.lastMedia = .now - 1500; s.lastHeart = .now - 420; s.lastSteps = .now - 600
        for (k, v) in ["media": "9,0,15,1", "ring": "5,0,7,1", "alert": "5,0,7,1", "dnd": "0,0,1,0", "auto": "1,0,1,0", "bright": "140,1,255,0", "always": "1,0,1,0", "tilt": "1,0,1,0", "touch": "1,0,1,0", "face": "7,0,19,1", "tile": "7,0,31,1"] { s.controls[k] = WatchControl(v) }
        s.faceState = mode == "trouble" ? .asking : .showing; s.photoChecksum = 0; s.tileAdded = mode != "trouble"
        return s
    }

    static var channels: [Channel]? { isOn ? Channel.all(status, connected: true, version: 4) : nil }

    private static var catalog: WatchCatalog {
        func lines(_ kind: String, _ names: String) -> String { names.split(separator: ",").map { "\(kind)\t\($0)\t\($0)\n" }.joined() }
        return WatchCatalog(Data((lines("app", "Alarm,Calculator,Calendar,Camera controller,Gallery,Messages,Music,Phone,Samsung Health,Settings,Stopwatch,Timer,Voice recorder,WatchLink,Weather")
            + lines("tile", "Alarm,Calendar,Daily activity,Heart rate,Music,Sleep,Steps,Timer,Weather") + lines("face", "Analogue classic,Big number,Digital neon,Photos,Spatial number,Ultra info board") + lines("current", "Spatial number")).utf8))
    }

    static func fill(_ m: AppModel) {
        m.onboarded = screen != "hello" && screen != "pair"
        if m.onboarded { m.watch.demo(status, apps: [("net.whatsapp.WhatsApp", "WhatsApp"), ("com.apple.MobileSMS", "Messages"), ("com.apple.mobilemail", "Mail")].map { SeenApp(id: $0.0, name: $0.1) }, catalog: catalog) }
        let hours = 6...max(12, Calendar.current.component(.hour, from: .now))
        let hourly = hours.map { h in let b = 64 + Double((h * 37) % 23); return HourHeart(hour: h, low: b - 7, average: b, high: b + 12 + Double((h * 13) % 17)) }
        let stepHours = hours.map { HourSteps(hour: $0, count: 120 + ($0 * 347) % 910) }
        let history = [("message", "shown", 4), ("message", "shown", 31), ("call", "phoneapp", 120), ("alert", "quiet", 170), ("missed", "shown", 240), ("message", "shown", 255), ("message", "shown", 330), ("alert", "muted", 395), ("message", "shown", 460)]
            .map { LogRecord(t: .route, id: "\($0.2)", at: .now - Double($0.2) * 60, kind: $0.0, outcome: mode == "trouble" ? "blocked" : $0.1) }
        if screen == "notifications" { m.rules.quietOn = true }
        m.demo(heart: HeartReading(date: .now - 420, bpm: 71), hourly: hourly, stepHours: stepHours, history: history)
    }
}
#endif
