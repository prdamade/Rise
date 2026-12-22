import Foundation
import HealthKit
import SwiftData

/// Optional Apple Health sync for sleep. Everything works without it.
@MainActor
final class HealthService: ObservableObject {
    static let shared = HealthService()

    @Published private(set) var isAvailable = HKHealthStore.isHealthDataAvailable()
    @Published private(set) var lastMessage: String?

    private let store = HKHealthStore()
    private var sleepType: HKCategoryType { HKCategoryType(.sleepAnalysis) }

    private var generation = 0
    func reset() {
        generation += 1
        lastMessage = nil
        UserDefaults.standard.removeObject(forKey: Keys.writeHealth)
    }

    func setWriting(_ enabled: Bool) async {
        let version = generation
        guard enabled, isAvailable else {
            UserDefaults.standard.set(false, forKey: Keys.writeHealth)
            return
        }
        do {
            try await store.requestAuthorization(toShare: [sleepType], read: [])
            guard generation == version else { return }
            let granted = store.authorizationStatus(for: sleepType) == .sharingAuthorized
            UserDefaults.standard.set(granted, forKey: Keys.writeHealth)
            lastMessage = granted ? nil : "Allow sleep writing in Apple Health to turn this on."
        } catch {
            lastMessage = "Could not enable saving to Apple Health."
        }
    }

    private func requestAccess() async -> Bool {
        guard isAvailable else {
            lastMessage = "Apple Health isn't available on this device."
            return false
        }
        do {
            try await store.requestAuthorization(toShare: [], read: [sleepType])
            return true
        } catch {
            lastMessage = "Health access failed: \(error.localizedDescription)"
            return false
        }
    }

    /// Imports the last `days` of "asleep" samples from Health, merged into nightly sessions.
    func importSleep(days: Int = 30) async -> Int {
        let version = generation
        guard await requestAccess(), generation == version else { return 0 }
        let start = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        let predicate = HKQuery.predicateForSamples(withStart: start, end: Date())
        let samples: [HKCategorySample] = await withCheckedContinuation { cont in
            let q = HKSampleQuery(sampleType: sleepType, predicate: predicate, limit: HKObjectQueryNoLimit,
                                  sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]) { _, results, _ in
                cont.resume(returning: (results as? [HKCategorySample]) ?? [])
            }
            store.execute(q)
        }
        guard generation == version else { return 0 }
        let asleepValues: Set<Int> = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue))
        let asleep = samples.filter { asleepValues.contains($0.value) && $0.sourceRevision.source.bundleIdentifier != Bundle.main.bundleIdentifier }

        // Merge overlaps without counting awake intervals as sleep.
        var nights: [(Date, Date)] = []
        for s in asleep {
            if let last = nights.last, s.startDate <= last.1 {
                nights[nights.count - 1].1 = max(last.1, s.endDate)
            } else {
                nights.append((s.startDate, s.endDate))
            }
        }
        nights = nights.filter { $0.1 > $0.0 && $0.1 <= Date() }

        let ctx = Persistence.context
        let existing = (try? ctx.fetch(FetchDescriptor<SleepSession>())) ?? []
        var added = 0
        for (s, e) in nights {
            let overlaps = existing.contains { ex in
                let exEnd = ex.end ?? Date()
                return ex.start < e && s < exEnd
            }
            if !overlaps {
                ctx.insert(SleepSession(start: s, end: e, source: "health"))
                added += 1
            }
        }
        try? ctx.save()
        lastMessage = added == 0 ? "No new sleep found in Health." : "Imported \(added) interval\(added == 1 ? "" : "s") from Health."
        return added
    }

    /// Writes a finished session to Health if the user allowed it. Silently does nothing otherwise.
    func save(session: SleepSession) {
        guard isAvailable, UserDefaults.standard.bool(forKey: Keys.writeHealth),
              session.source == "manual", let end = session.end, end > session.start, end <= Date(),
              store.authorizationStatus(for: sleepType) == .sharingAuthorized else { return }
        let sample = HKCategorySample(type: sleepType, value: HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
                                      start: session.start, end: end)
        store.save(sample) { _, _ in }
    }
}
