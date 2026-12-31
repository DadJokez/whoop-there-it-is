import Foundation
import HealthKit

/// Foreground-only audit. No observer, persistence, writes or widget publication.
actor CoverageReader {
    private let store = HKHealthStore()
    private var types: [CoverageMetric: HKSampleType] {
        var result: [CoverageMetric: HKSampleType] = [
            .sleep: HKCategoryType(.sleepAnalysis), .pulse: HKQuantityType(.heartRate),
            .sdnn: HKQuantityType(.heartRateVariabilitySDNN), .resting: HKQuantityType(.restingHeartRate),
            .temperature: HKQuantityType(.appleSleepingWristTemperature),
            .respiration: HKQuantityType(.respiratoryRate), .steps: HKQuantityType(.stepCount),
            .flights: HKQuantityType(.flightsClimbed), .exercise: HKQuantityType(.appleExerciseTime),
            .physical: HKQuantityType(.physicalEffort), .workouts: HKObjectType.workoutType()
        ]
        if #available(iOS 18, *) {
            result[.effort] = HKQuantityType(.workoutEffortScore)
            result[.estimate] = HKQuantityType(.estimatedWorkoutEffortScore)
        }
        if #available(iOS 27, *) { result[.rmssd] = HKQuantityType(.heartRateVariabilityRMSSD) }
        return result
    }

    func read() async throws -> CoverageReport {
        guard HKHealthStore.isHealthDataAvailable() else { throw ReadError.unavailable }
        let types = self.types
        let required = Set(types.values.map { $0 as HKObjectType })
        let heartbeat = HKSeriesType.heartbeat()
        var requested = required.union([heartbeat])
        do {
            try await store.requestAuthorization(toShare: [], read: requested)
        } catch {
            try Task.checkCancellation()
            requested = required
            try await store.requestAuthorization(toShare: [], read: required)
        }
        let now = Date.now, calendar = Calendar.current
        let range = CoverageMath.range(now: now, calendar: calendar)
        let padding = calendar.date(byAdding: .day, value: -1, to: range.start)!
        var input = AuditInput()
        if #available(iOS 27, *) {
            if let limits = try? await store.earliestAuthorizedSampleDate(for: requested) {
                for (metric, type) in types {
                    if let date = limits[type], date > padding { input.limitedSince[metric] = date }
                }
            }
        } else { input.unavailable[.rmssd] = "Requires iOS 27" }

        if requested.contains(heartbeat) {
            try Task.checkCancellation()
            let predicate = HKQuery.predicateForSamples(withStart: padding, end: range.end)
            let query = HKSampleQueryDescriptor(predicates: [.sample(type: heartbeat, predicate: predicate)],
                                                sortDescriptors: [])
            // A sample query returns parent intervals. Never open a heartbeat series query.
            do {
                var seen = Set<UUID>()
                input.heartbeat = try await query.result(for: store).compactMap { sample in
                    guard seen.insert(sample.uuid).inserted else { return nil }
                    return CoverageSample(start: sample.startDate, end: sample.endDate, source: HealthRecords.source(sample))
                }
            } catch {
                try Task.checkCancellation()
                input.heartbeat = nil
            }
        }

        // Release HealthKit objects between types. Only timestamps and source categories survive.
        for metric in CoverageMetric.nightly + CoverageMetric.daily {
            try Task.checkCancellation()
            guard let type = types[metric] else { continue }
            do {
                if let quantity = type as? HKQuantityType, [.pulse, .sdnn, .resting].contains(metric) {
                    let unit: HKUnit = metric == .sdnn ? .secondUnit(with: .milli) : .count().unitDivided(by: .minute())
                    let readings = try await HealthRecords.quantities(quantity, unit: unit,
                        windows: [DateInterval(start: padding, end: now)], watchOnly: false, store: store)
                    if metric == .pulse {
                        input.samples[metric] = readings.map(\.observation)
                    } else {
                        let other = readings.filter { !$0.observation.source.isWatch }
                        input.samples[metric] = (other + WatchHistory.distinct(readings, now: now)).map(\.observation)
                    }
                    continue
                }
                let predicate = HKQuery.predicateForSamples(withStart: padding, end: now)
                let descriptor = HKSampleQueryDescriptor(predicates: [.sample(type: type, predicate: predicate)],
                                                         sortDescriptors: [])
                let records = try await descriptor.result(for: store)
                var seen = Set<UUID>()
                for sample in records where seen.insert(sample.uuid).inserted {
                    if let category = sample as? HKCategorySample {
                        guard let sleep = HealthRecords.sleep(category) else {
                            input.otherSleepEnds.append(category.endDate)
                            continue
                        }
                        if sleep.awake { input.awake.append(sleep.sample) }
                        else { input.samples[metric, default: []].append(sleep.sample) }
                    } else {
                        let observation = CoverageSample(start: sample.startDate, end: sample.endDate,
                                                         source: HealthRecords.source(sample))
                        input.samples[metric, default: []].append(observation)
                    }
                }
            } catch { input.unavailable[metric] = try Self.failure(error) }
        }

        let workouts = HKQuery.predicateForSamples(withStart: range.start, end: now, options: .strictStartDate)
        do {
            let descriptor = HKSampleQueryDescriptor(predicates: [.workout(workouts)], sortDescriptors: [])
            let rows = try await descriptor.result(for: store).filter { $0.endDate <= now && $0.endDate > $0.startDate }
            let sessions = try await HealthRecords.workouts(rows, store: store)
            input.workouts = Array(sessions.records.values)
            input.unavailable[.effort] = sessions.effortIssue
            input.unavailable[.estimate] = sessions.effortIssue
        } catch { input.unavailable[.workouts] = try Self.failure(error) }
        try Task.checkCancellation()
        return CoverageMath.report(input, now: now, calendar: calendar)
    }

    enum ReadError: Error { case unavailable, locked }

    private static func failure(_ error: Error) throws -> String {
        try Task.checkCancellation()
        if (error as? HKError)?.code == .errorDatabaseInaccessible { throw ReadError.locked }
        if case HealthRecords.QuantityError.incompleteSeries = error { return "Couldn’t read every measurement. Refresh to retry." }
        return "Query failed"
    }
}
