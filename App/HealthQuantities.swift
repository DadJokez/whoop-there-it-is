import Foundation
import HealthKit

extension HealthRecords {
    static var optionalVitalTypes: Set<HKObjectType> {
        if #available(iOS 16, *) {
            return [HKQuantityType(.respiratoryRate), HKQuantityType(.appleSleepingWristTemperature)]
        }
        return []
    }

    static func requestWithVitals(_ base: Set<HKObjectType>, store: HKHealthStore) async throws {
        do {
            try await store.requestAuthorization(toShare: [], read: base.union(optionalVitalTypes))
        } catch {
            try Task.checkCancellation()
            try await store.requestAuthorization(toShare: [], read: base)
        }
    }

    static func optionalVitals(_ range: DateInterval, now: Date, store: HKHealthStore) async throws -> OvernightVitals? {
        guard #available(iOS 16, *) else { return nil }
        func read(_ type: HKQuantityTypeIdentifier, _ unit: HKUnit) async throws -> [VitalSample] {
            do {
                return try await quantities(HKQuantityType(type), unit: unit, windows: [range], watchOnly: true, store: store)
            } catch {
                try Task.checkCancellation()
                return []
            }
        }
        let breathing = try await read(.respiratoryRate, .count().unitDivided(by: .minute()))
        let wrist = try await read(.appleSleepingWristTemperature, .degreeCelsius())
        return OvernightVitals(respiration: breathing, temperature: wrist, now: now)
    }

    enum QuantityError: Error { case incompleteSeries }

    /// Read the actual entries, including their times and units. Never expand a
    /// parent quantity across its duration. UUIDs are scoped to this refresh.
    static func quantities(_ type: HKQuantityType, unit: HKUnit, windows: [DateInterval],
                           watchOnly: Bool, store: HKHealthStore) async throws -> [VitalSample] {
        var output: [VitalSample] = []
        var seen = Set<UUID>()
        for range in SleepWindows.merge(windows) {
            var start = range.start
            while start < range.end {
                try Task.checkCancellation()
                // Bound memory for high-frequency workout streams. Sparse
                // measures such as SDNN need only one query for the month.
                let end = type == HKQuantityType(.heartRate)
                    ? min(start.addingTimeInterval(2 * 86400), range.end) : range.end
                let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
                let query = HKSampleQueryDescriptor(predicates: [.quantitySample(type: type, predicate: predicate)],
                                                    sortDescriptors: [])
                let rows = try await query.result(for: store)
                var parents: [UUID: CoverageSource] = [:]
                var remaining: [UUID: Int] = [:]
                for row in rows where seen.insert(row.uuid).inserted {
                    let sensor = source(row)
                    if watchOnly && !sensor.isWatch { continue }
                    if row.count > 1 {
                        parents[row.uuid] = sensor
                        remaining[row.uuid] = row.count
                    } else {
                        let observation = CoverageSample(start: row.startDate, end: row.endDate, source: sensor)
                        output.append(VitalSample(observation: observation, value: row.quantity.doubleValue(for: unit)))
                    }
                }
                start = end
                guard !parents.isEmpty else { continue }
                let filter = HKQuery.predicateForObjects(with: Set(parents.keys))
                let series = HKQuantitySeriesSampleQueryDescriptor(
                    predicate: .quantitySample(type: type, predicate: filter),
                    options: [.includeSample, .orderByQuantitySampleStartDate])
                for try await entry in series.results(for: store) {
                    try Task.checkCancellation()
                    guard let id = entry.sample?.uuid, let sensor = parents[id] else {
                        throw QuantityError.incompleteSeries
                    }
                    remaining[id]? -= 1
                    let observation = CoverageSample(start: entry.dateInterval.start, end: entry.dateInterval.end,
                                                     source: sensor, fromSeries: true)
                    output.append(VitalSample(observation: observation, value: entry.quantity.doubleValue(for: unit)))
                }
                guard remaining.values.allSatisfy({ $0 == 0 }) else { throw QuantityError.incompleteSeries }
            }
        }
        return output
    }
}
