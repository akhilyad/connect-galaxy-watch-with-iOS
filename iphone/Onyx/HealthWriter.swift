import HealthKit

/// Copies heart rate and steps from the watch into Apple Health. It never reads anything back.
@MainActor @Observable
final class HealthWriter {
    enum Status { case unavailable, notAsked, on, off }

    private(set) var status: Status = .notAsked
    private(set) var problem: String?
    private let store = HKHealthStore()
    private let readings: ReadingStore
    private var working = false
    private static let progressKey = "healthProgress"   // file name -> bytes already saved to Apple Health
    private let types: Set<HKSampleType> = [HKQuantityType(.heartRate), HKQuantityType(.stepCount)]

    init(readings: ReadingStore = .standard) { self.readings = readings; refresh() }

    func refresh() {
        guard HKHealthStore.isHealthDataAvailable() else { status = .unavailable; return }
        let all = types.map { store.authorizationStatus(for: $0) }
        status = all.contains(.sharingAuthorized) ? .on : all.contains(.notDetermined) ? .notAsked : .off
    }

    func askAccess() async {
        do { try await store.requestAuthorization(toShare: types, read: []); problem = nil }
        catch { problem = Self.explain(error.localizedDescription) }
        refresh()
        if status == .notAsked, problem == nil { problem = "Apple Health did not answer. Try again." }
        await saveNew()
    }

    /// Free install tools can leave the Apple Health permission out of the app. Then the system refuses without showing its own sheet.
    nonisolated static func explain(_ message: String) -> String {
        message.localizedCaseInsensitiveContains("entitlement")
            ? "Apple Health can't be used with the way Onyx was installed. Readings still show in Onyx."
            : message
    }

    /// Saves what has not been saved yet. Progress moves on only after Apple Health accepts a file's readings, and each sample
    /// has a fixed identifier, so a repeat after an interruption cannot count anything twice.
    func saveNew() async {
        guard status == .on, !working else { return }
        working = true
        defer { working = false }
        var progress = UserDefaults.standard.dictionary(forKey: Self.progressKey) as? [String: Int] ?? [:]
        let names = readings.names()
        for name in names {
            let isHeart = name.hasSuffix("/hr.csv")
            guard isHeart || name.hasSuffix("/steps.csv") else { continue }
            let type = HKQuantityType(isHeart ? .heartRate : .stepCount)
            guard store.authorizationStatus(for: type) == .sharingAuthorized else { continue }
            let (lines, end) = readings.lines(name, from: progress[name] ?? 0)
            guard !lines.isEmpty else { continue }
            let samples = isHeart ? heartSamples(lines) : stepSamples(lines)
            do {
                if !samples.isEmpty { try await store.save(samples) }
                progress[name] = end
                UserDefaults.standard.set(progress, forKey: Self.progressKey)
                problem = nil
            } catch { problem = "Could not save to Apple Health: \(error.localizedDescription)"; return }
        }
        UserDefaults.standard.set(progress.filter { names.contains($0.key) }, forKey: Self.progressKey)
    }

    private func metadata(_ id: String) -> [String: Any] { [HKMetadataKeySyncIdentifier: id, HKMetadataKeySyncVersion: 1] }

    private func heartSamples(_ lines: [String]) -> [HKQuantitySample] {
        let unit = HKUnit.count().unitDivided(by: .minute())
        return ReadingStore.onePerMinute(lines.compactMap(ReadingStore.heart)).map {
            HKQuantitySample(type: HKQuantityType(.heartRate), quantity: HKQuantity(unit: unit, doubleValue: $0.bpm), start: $0.date, end: $0.date,
                             metadata: metadata("watch-hr-\(Int($0.date.timeIntervalSince1970 / 60))"))
        }
    }

    private func stepSamples(_ lines: [String]) -> [HKQuantitySample] {
        lines.compactMap(ReadingStore.steps).map {
            HKQuantitySample(type: HKQuantityType(.stepCount), quantity: HKQuantity(unit: .count(), doubleValue: Double($0.count)), start: $0.start, end: $0.end,
                             metadata: metadata("watch-steps-\(Int($0.start.timeIntervalSince1970 * 1000))-\(Int($0.end.timeIntervalSince1970 * 1000))"))
        }
    }
}
