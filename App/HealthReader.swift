import Foundation
import HealthKit

@MainActor
final class HealthReader {
    struct Readings {
        let assessment: RecoveryAssessment?
        var recovery: RecoveryReading? { assessment?.reading }
        let failedQueries: [String]
        let effortIssue: String?
        let sleepMinutes: Int?
        let sleepDate: Date?
        let lifts: [TrainingSession]?
        let rowing: [TrainingSession]?
    }

    private let store = HKHealthStore()
    private let hrv = HKQuantityType(.heartRateVariabilitySDNN)
    private let resting = HKQuantityType(.restingHeartRate)
    private let sleep = HKCategoryType(.sleepAnalysis)
    private let workout = HKObjectType.workoutType()
    private var observers: [HKObserverQuery] = []

    var available: Bool { HKHealthStore.isHealthDataAvailable() }

    private var types: [HKSampleType] {
        var types: [HKSampleType] = [hrv, resting, sleep, workout]
        if #available(iOS 18, *) { types.append(contentsOf: HealthRecords.effortTypes) }
        return types
    }

    func requestAccess() async throws {
        try await store.requestAuthorization(toShare: [], read: Set(types.map { $0 as HKObjectType }))
    }

    func observeChanges(onChange: @escaping @MainActor () async -> Void) {
        guard available, observers.isEmpty else { return }
        for type in types {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, complete, error in
                guard error == nil else { complete(); return }
                Task { @MainActor in
                    await onChange()
                    complete()
                }
            }
            observers.append(query)
            store.execute(query)
            store.enableBackgroundDelivery(for: type, frequency: .hourly) { _, _ in
                // Foreground refresh still works if background delivery is unavailable.
            }
        }
    }

    func read(now: Date, calendar: Calendar) async throws -> Readings {
        let today = calendar.startOfDay(for: now)
        let from = calendar.date(byAdding: .day, value: -22, to: today) ?? today
        let hrvs: [HKQuantitySample]? = try await samples(hrv, from: from, to: now)
        let restingRates: [HKQuantitySample]? = try await samples(resting, from: from, to: now)
        let sleeps: [HKCategorySample]? = try await samples(sleep, from: from, to: now)
        let workouts: [HKWorkout]? = try await samples(workout, from: from, to: now)
        let training = (workouts ?? []).filter { $0.startDate < now && $0.endDate <= now && $0.endDate > $0.startDate }
        var failures: [String] = []
        if hrvs == nil { failures.append("HRV") }
        if restingRates == nil { failures.append("resting heart rate") }
        if sleeps == nil { failures.append("sleep") }
        if workouts == nil { failures.append("workouts") }
        if failures.count == 4 { throw ReadError.unavailable }

        let sleepRecords = (sleeps ?? []).compactMap(HealthRecords.sleep)
        let sleepWindows = WatchHistory.sleep(asleep: sleepRecords.filter { !$0.awake }.map(\.sample),
                                         awake: sleepRecords.filter(\.awake).map(\.sample),
                                         now: now, calendar: calendar)
        let night = sleepWindows.main[today] ?? []
        let days = WatchHistory.days(sdnn: (hrvs ?? []).map(HealthRecords.vital),
                                     resting: (restingRates ?? []).map(HealthRecords.vital),
                                     nights: sleepWindows.main, now: now, calendar: calendar)
        // A failed sleep query must not switch a score to a different comparison mode.
        let assessment = sleeps == nil ? nil : RecoveryMath.assessment(days: days, now: now, calendar: calendar)
        let strength = training.filter {
            [.traditionalStrengthTraining, .functionalStrengthTraining].contains($0.workoutActivityType)
        }
        let links = try await HealthRecords.workouts(strength, store: store)
        let lifts = strength.map {
            TrainingSession(title: "Strength Training", start: $0.startDate, end: $0.endDate, record: links.records[$0.uuid])
        }
        let rowing = training.filter { $0.workoutActivityType == .rowing }.map {
            TrainingSession(title: "Rowing", start: $0.startDate, end: $0.endDate, record: HealthRecords.record($0))
        }
        return Readings(assessment: assessment, failedQueries: failures, effortIssue: links.effortIssue,
                        sleepMinutes: night.isEmpty ? nil : Int((SleepWindows.duration(night) / 60).rounded()),
                        sleepDate: night.last?.end,
                        lifts: training.isEmpty ? nil : lifts, rowing: training.isEmpty ? nil : rowing)
    }

    private enum ReadError: Error { case unavailable }

    // Nil means a query failed. A successful empty response can also indicate restricted access.
    private func samples<Sample: HKSample>(_ type: HKSampleType, from: Date, to: Date) async throws -> [Sample]? {
        try Task.checkCancellation()
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let query = HKSampleQueryDescriptor(predicates: [.sample(type: type, predicate: predicate)],
                                             sortDescriptors: [])
        do {
            return try await query.result(for: store) as? [Sample]
        } catch {
            try Task.checkCancellation()
            if (error as? HKError)?.code == .errorDatabaseInaccessible { throw error }
            return nil
        }
    }
}
