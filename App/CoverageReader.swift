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
                var observations: [CoverageSample] = []
                var seen = Set<UUID>()
                var cursor = padding
                var awake: [CoverageSample] = []
                var vitals: [VitalSample] = []
                repeat {
                    try Task.checkCancellation()
                    // A month of frequent pulse samples can be hundreds of thousands of objects.
                    let end = metric == .pulse ? min(now, cursor.addingTimeInterval(2 * 86400)) : now
                    let predicate = HKQuery.predicateForSamples(withStart: cursor, end: end)
                    cursor = end
                    let descriptor = HKSampleQueryDescriptor(predicates: [.sample(type: type, predicate: predicate)],
                                                             sortDescriptors: [])
                    let records = try await descriptor.result(for: store)
                    var series: [UUID: HKQuantitySample] = [:]
                    for sample in records where seen.insert(sample.uuid).inserted {
                        if let category = sample as? HKCategorySample {
                            guard let sleep = HealthRecords.sleep(category) else {
                                input.otherSleepEnds.append(category.endDate)
                                continue
                            }
                            if sleep.awake { awake.append(sleep.sample) }
                            else { observations.append(sleep.sample) }
                        } else if (metric == .sdnn || metric == .resting), let quantity = sample as? HKQuantitySample {
                            let vital = HealthRecords.vital(quantity)
                            if vital.observation.source.isWatch { vitals.append(vital) }
                            else { observations.append(vital.observation) }
                        } else if metric == .pulse, let quantity = sample as? HKQuantitySample, quantity.count > 1 {
                            series[quantity.uuid] = quantity
                        } else {
                            observations.append(CoverageSample(start: sample.startDate, end: sample.endDate,
                                                               source: HealthRecords.source(sample)))
                        }
                    }
                    if !series.isEmpty { observations += try await pulseSeries(series) }
                } while cursor < now
                if metric == .sleep { input.awake = awake }
                observations += WatchHistory.distinct(vitals, now: now).map(\.observation)
                input.samples[metric] = observations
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

    enum ReadError: Error { case unavailable, locked, incompleteSeries }

    private static func failure(_ error: Error) throws -> String {
        try Task.checkCancellation()
        if (error as? HKError)?.code == .errorDatabaseInaccessible { throw ReadError.locked }
        if case ReadError.incompleteSeries = error { return "Couldn’t read every pulse interval. Refresh to retry." }
        return "Query failed"
    }

    // A quantity sample may be a container. Use each actual observation's time, never
    // its parent's duration, and keep the generating source attached to every entry.
    private func pulseSeries(_ parents: [UUID: HKQuantitySample]) async throws -> [CoverageSample] {
        let filter = HKQuery.predicateForObjects(with: Set(parents.keys))
        let descriptor = HKQuantitySeriesSampleQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.heartRate), predicate: filter),
            options: [.includeSample, .orderByQuantitySampleStartDate])
        var readings: [CoverageSample] = []
        var remaining = parents.mapValues(\.count)
        let sources = parents.mapValues { HealthRecords.source($0) }
        for try await entry in descriptor.results(for: store) {
            try Task.checkCancellation()
            guard let id = entry.sample?.uuid, let source = sources[id] else { throw ReadError.incompleteSeries }
            remaining[id]? -= 1
            readings.append(CoverageSample(start: entry.dateInterval.start, end: entry.dateInterval.end,
                                            source: source, fromSeries: true))
        }
        guard remaining.values.allSatisfy({ $0 == 0 }) else { throw ReadError.incompleteSeries }
        return readings
    }
}
