import Foundation
import HealthKit

/// Foreground request only. Release the raw objects before scoring and return aggregates.
actor ReplayReader {
    private let store = HKHealthStore()

    func read(days: Int, sample: Bool) async throws -> ReplayReport {
        try Task.checkCancellation()
        if sample {
            let period = ReplayPeriod(days: days, now: .now, calendar: .current)
            return try ReplayReport(period: period, nights: period.example())
        }
        guard HKHealthStore.isHealthDataAvailable() else { throw CoverageReader.ReadError.unavailable }
        let types: Set<HKObjectType> = [HKCategoryType(.sleepAnalysis), HKQuantityType(.heartRate),
                                        HKQuantityType(.heartRateVariabilitySDNN)]
        try await HealthRecords.requestWithVitals(types, store: store)
        try Task.checkCancellation()
        let calendar = Calendar.current, now = Date.now
        let period = ReplayPeriod(days: days, now: now, calendar: calendar)
        let nights = try await history(period: period, now: now, calendar: calendar)
        try Task.checkCancellation()
        return try ReplayReport(period: period, nights: nights)
    }

    private func history(period: ReplayPeriod, now: Date, calendar: Calendar) async throws -> [NightSummary] {
        let sleep = try await HealthRecords.sleepHistory(range: period.queryRange, now: now, calendar: calendar, store: store)
        try Task.checkCancellation()
        let sdnn = try await HealthRecords.quantities(HKQuantityType(.heartRateVariabilitySDNN),
            unit: .secondUnit(with: .milli), windows: [period.queryRange], watchOnly: true, store: store)
        let vitals = try await HealthRecords.optionalVitals(period.queryRange, now: now, store: store)
        return try await period.summaries(sleep: sleep, sdnn: sdnn, now: now, vitals: vitals) { windows in
            try await HealthRecords.quantities(HKQuantityType(.heartRate), unit: .count().unitDivided(by: .minute()),
                                               windows: windows, watchOnly: true, store: store)
        }
    }
}

extension HealthRecords {
    static func sleepHistory(range: DateInterval, now: Date, calendar: Calendar, store: HKHealthStore) async throws -> SleepWindows {
        let predicate = HKQuery.predicateForSamples(withStart: range.start, end: range.end)
        let query = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis),
                                                                         predicate: predicate)], sortDescriptors: [])
        let records = try await query.result(for: store).compactMap(HealthRecords.sleep)
        return WatchHistory.sleep(asleep: records.filter { !$0.awake }.map(\.sample),
                                  awake: records.filter(\.awake).map(\.sample), now: now, calendar: calendar)
    }
}
