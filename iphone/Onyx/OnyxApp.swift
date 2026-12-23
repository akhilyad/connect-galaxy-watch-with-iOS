import SwiftUI

@main
struct OnyxApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    init() {
        // The titles of the inner pages, as light as the ones above the docks.
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: .systemFont(ofSize: 34, weight: .regular))]
    }

    var body: some Scene {
        WindowGroup {
            RootView().environment(model).tint(Theme.ink)
                .onChange(of: phase, initial: true) { _, now in model.scene(active: now == .active) }
        }
    }
}

@MainActor @Observable
final class AppModel {
    let watch: WatchConnection
    let health = HealthWriter()
    let log = OnlineLog()
    private(set) var heart: HeartReading?
    private(set) var hourly: [HourHeart] = []
    private(set) var steps = 0
    private(set) var stepHours: [HourSteps] = []
    /// The newest alerts and problems, newest first.
    private(set) var history: [LogRecord] = []
    private(set) var problems: [LogRecord] = []
    var alertsToday: [LogRecord] { history.filter { Calendar.current.isDateInToday($0.at) } }
    var rules = AlertRules.load() { didSet { if rules != oldValue { rules.save(); watch.wantedRules = rules.checksum; watch.sendRules(rules); watch.confirmSoon() } } }
    var onboarded = UserDefaults.standard.bool(forKey: "onboarded") { didSet { UserDefaults.standard.set(onboarded, forKey: "onboarded") } }

    init() {
        watch = WatchConnection()
        watch.onNewReadings = { [weak self] in self?.newReadings() }
        watch.onRecord = { [weak self] in self?.record($0) }
        watch.onReady = { [weak self] in guard let self else { return }; self.watch.sendRules(self.rules) }
        watch.wantedRules = rules.checksum
        watch.onRulesDiffer = { [weak self] in guard let self else { return }; self.watch.sendRules(self.rules) }
        #if DEBUG
        if Demo.isOn { Demo.fill(self); return }
        #endif
        reload()
    }

    var channels: [Channel] {
        #if DEBUG
        if let c = Demo.channels { return c }
        #endif
        return Channel.all(watch.status, connected: watch.state == .connected, version: watch.version)
    }

    func scene(active: Bool) {
        #if DEBUG
        if Demo.isOn { return }
        #endif
        watch.watchClosely(active)
        guard active else { return }
        health.refresh(); reload(); watch.syncIfDue()
        Task { await health.saveNew(); await sendLog() }
    }

    func sendLog() async { await log.send(watch: watch.status, paired: watch.state != .notPaired) }

    private func record(_ r: LogRecord) {
        if r.t == .error { problems = Array(([r] + problems).prefix(30)) }
        log.add([r])
    }

    private func newReadings() {
        reload()
        log.add(newEvents())
        Task { await health.saveNew(); await sendLog() }
    }

    /// The watch's events that have not been put in the online log yet.
    private func newEvents() -> [LogRecord] {
        let key = "eventProgress"
        var progress = UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]
        let files = ReadingStore.standard.names().filter { $0.hasSuffix("/events.csv") }
        var out: [LogRecord] = []
        for f in files {
            let from = progress[f] ?? 0
            let (lines, end) = ReadingStore.standard.lines(f, from: from)
            out += lines.enumerated().compactMap { LogRecord.route($1, file: f, index: from + $0) }
            progress[f] = end
        }
        UserDefaults.standard.set(progress.filter { files.contains($0.key) }, forKey: key)
        return out
    }

    private func reload() {
        let store = ReadingStore.standard
        heart = store.latestHeart; steps = store.stepsToday(); stepHours = store.stepsByHour(); hourly = store.heartByHour()
        history = store.names().filter { $0.hasSuffix("/events.csv") }.suffix(3)
            .flatMap { f in store.lines(f, from: 0).lines.enumerated().compactMap { LogRecord.route($1, file: f, index: $0) } }
            .filter(\.isAlert).sorted { $0.at > $1.at }
    }

    #if DEBUG
    func demo(heart: HeartReading, hourly: [HourHeart], stepHours: [HourSteps], history: [LogRecord]) { self.heart = heart; self.hourly = hourly; self.stepHours = stepHours; steps = stepHours.map(\.count).reduce(0, +); self.history = history }
    #endif
}
