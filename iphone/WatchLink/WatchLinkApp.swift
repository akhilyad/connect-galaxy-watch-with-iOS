import SwiftUI

@main
struct WatchLinkApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            HomeView().environment(model)
                .onChange(of: phase) { _, now in if now == .active { model.becameActive() } }
        }
    }
}

@MainActor @Observable
final class AppModel {
    let watch = WatchConnection()
    let health = HealthWriter()
    private(set) var heart: HeartReading?
    private(set) var steps = 0

    init() {
        watch.onNewReadings = { [weak self] in self?.newReadings() }
        reload()
    }

    func becameActive() { health.refresh(); reload(); watch.syncIfDue(); Task { await health.saveNew() } }
    private func newReadings() { reload(); Task { await health.saveNew() } }
    private func reload() { heart = ReadingStore.standard.latestHeart; steps = ReadingStore.standard.stepsToday() }
}
