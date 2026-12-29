import Foundation
import HealthKit

/// Shared, read-only translation. Raw identifiers are local to each query.
enum HealthRecords {
    static func source(_ sample: HKSample) -> CoverageSource {
        let location = (sample.metadata?[HKMetadataKeyHeartRateSensorLocation] as? NSNumber)?.intValue
        let nonWrist = location.map {
            $0 != HKHeartRateSensorLocation.other.rawValue && $0 != HKHeartRateSensorLocation.wrist.rawValue
        } ?? false
        return CoverageSource.sensor(
            product: sample.sourceRevision.productType, hardware: sample.device?.hardwareVersion,
            model: sample.device?.model, manufacturer: sample.device?.manufacturer,
            manual: sample.metadata?[HKMetadataKeyWasUserEntered] as? Bool == true,
            deviceName: sample.device?.name, nonWrist: nonWrist,
            appleWriter: sample.sourceRevision.source.bundleIdentifier.hasPrefix("com.apple."))
    }

    static func vital(_ sample: HKQuantitySample) -> VitalSample {
        let unit: HKUnit = sample.quantityType == HKQuantityType(.heartRateVariabilitySDNN)
            ? .secondUnit(with: .milli) : HKUnit.count().unitDivided(by: .minute())
        let observation = CoverageSample(start: sample.startDate, end: sample.endDate, source: source(sample))
        return VitalSample(observation: observation, value: sample.quantity.doubleValue(for: unit))
    }

    static func sleep(_ sample: HKCategorySample) -> (sample: CoverageSample, awake: Bool)? {
        guard let stage = HKCategoryValueSleepAnalysis(rawValue: sample.value),
              [HKCategoryValueSleepAnalysis.awake, .asleepUnspecified, .asleepCore, .asleepDeep, .asleepREM].contains(stage),
              sample.endDate > sample.startDate else { return nil }
        return (CoverageSample(start: sample.startDate, end: sample.endDate, source: source(sample)),
                stage == .awake)
    }

    @available(iOS 18, *)
    static var effortTypes: [HKQuantityType] {
        [HKQuantityType(.workoutEffortScore), HKQuantityType(.estimatedWorkoutEffortScore)]
    }

    struct Workouts {
        var records: [UUID: WorkoutRecord]
        var effortIssue: String?
    }

    static func workouts(_ rows: [HKWorkout], store: HKHealthStore) async throws -> Workouts {
        var result = Workouts(records: [:])
        for row in rows { result.records[row.uuid] = record(row) }
        guard #available(iOS 18, *) else {
            result.effortIssue = "Requires iOS 18"
            return result
        }
        guard !rows.isEmpty else { return result }
        do {
            try await attachEfforts(to: &result.records, store: store, preferred: false)
        } catch {
            try Task.checkCancellation()
            if (error as? HKError)?.code == .errorDatabaseInaccessible { throw error }
            result.effortIssue = "Effort query failed"
            return result
        }
        // Keep raw ratings distinct from estimates. An edit can leave several linked
        // samples. A failed preference lookup never invalidates unambiguous records.
        if result.records.values.contains(where: { $0.ratings.count > 1 }) {
            do {
                try await attachEfforts(to: &result.records, store: store, preferred: true)
            } catch {
                try Task.checkCancellation()
                if (error as? HKError)?.code == .errorDatabaseInaccessible { throw error }
            }
        }
        return result
    }

    @available(iOS 18, *)
    private static func attachEfforts(to records: inout [UUID: WorkoutRecord], store: HKHealthStore,
                                      preferred: Bool) async throws {
        try Task.checkCancellation()
        let ids = Set(records.compactMap { !preferred || $0.value.ratings.count > 1 ? $0.key : nil })
        let descriptor = HKWorkoutEffortRelationshipQueryDescriptor(
            predicate: HKQuery.predicateForObjects(with: ids), anchor: nil,
            option: preferred ? .mostRelevant : .default)
        let result = try await descriptor.result(for: store)
        let reported = HKQuantityType(.workoutEffortScore), estimate = HKQuantityType(.estimatedWorkoutEffortScore)
        for link in result.relationships where link.activity == nil && ids.contains(link.workout.uuid) {
            let id = link.workout.uuid
            for case let sample as HKQuantitySample in link.samples ?? [] {
                guard sample.quantity.is(compatibleWith: .appleEffortScore()) else { continue }
                let value = sample.quantity.doubleValue(for: .appleEffortScore())
                guard (1...10).contains(value) else { continue }
                if sample.quantityType == reported {
                    if preferred { records[id]?.preferredRatings.insert(value) }
                    else { records[id]?.ratings.insert(value) }
                } else if !preferred && sample.quantityType == estimate {
                    records[id]?.estimates.insert(value)
                }
            }
        }
    }

    static func record(_ workout: HKWorkout) -> WorkoutRecord {
        let writer = workout.sourceRevision.source
        let recorder: String
        if writer.bundleIdentifier.hasPrefix("com.apple.") {
            recorder = workout.sourceRevision.productType?.hasPrefix("Watch") == true ? "Apple Watch" : "Apple Health"
        } else {
            recorder = writer.name
        }
        var paused: Date?
        var gaps: [DateInterval] = []
        for event in (workout.workoutEvents ?? []).sorted(by: { $0.dateInterval.start < $1.dateInterval.start }) {
            let date = event.dateInterval.start
            switch event.type {
            case .pause, .motionPaused: paused = paused ?? date
            case .resume, .motionResumed:
                if let start = paused, date > start { gaps.append(DateInterval(start: start, end: date)) }
                paused = nil
            default: break
            }
        }
        if let paused, paused < workout.endDate { gaps.append(DateInterval(start: paused, end: workout.endDate)) }
        var zoneSeconds: Int?
        if #available(iOS 27, *), let zones = workout.zoneGroup(for: HKQuantityType(.heartRate)) {
            let duration = zones.zoneDurations.reduce(0.0) { $0 + $1.duration }
            if duration.isFinite, duration > 0, duration <= workout.endDate.timeIntervalSince(workout.startDate) + 1 {
                zoneSeconds = Int(duration.rounded())
            }
        }
        return WorkoutRecord(start: workout.startDate, end: workout.endDate,
                             activity: name(workout.workoutActivityType), recorder: recorder, pauses: gaps,
                             zoneSeconds: zoneSeconds)
    }

    private static func name(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .traditionalStrengthTraining: "Strength"
        case .functionalStrengthTraining: "Functional strength"
        case .rowing: "Rowing"
        case .yoga: "Yoga"
        case .flexibility: "Flexibility"
        case .walking: "Walking"
        case .running: "Running"
        case .cycling: "Cycling"
        case .swimming: "Swimming"
        case .hiking: "Hiking"
        case .elliptical: "Elliptical"
        case .coreTraining: "Core training"
        case .highIntensityIntervalTraining: "HIIT"
        case .mixedCardio: "Mixed cardio"
        case .cooldown: "Cooldown"
        case .stairClimbing: "Stair climbing"
        case .pilates: "Pilates"
        case .pickleball: "Pickleball"
        case .other: "Other"
        default: "Workout #\(type.rawValue)"
        }
    }
}
