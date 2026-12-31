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
        let morning: Morning
        let trial: MorningV2.Result?
        let flags: NightFlags
        let activity: ActivityDay
        let usual: ActivityDay.Usual
        let cardio: CardioLoad.Report?
        let ratedWeek: RatedWeek?
    }

    private let store = HKHealthStore()
    private var observers: [HKObserverQuery] = []

    var available: Bool { HKHealthStore.isHealthDataAvailable() }

    private var types: [HKSampleType] {
        var types: [HKSampleType] = [
            HKQuantityType(.heartRateVariabilitySDNN), HKQuantityType(.restingHeartRate),
            HKCategoryType(.sleepAnalysis), HKObjectType.workoutType(), HKQuantityType(.heartRate),
            HKQuantityType(.appleExerciseTime), HKQuantityType(.stepCount), HKQuantityType(.flightsClimbed)
        ]
        if #available(iOS 18, *) { types.append(contentsOf: HealthRecords.effortTypes) }
        return types
    }

    func requestAccess() async throws {
        let base = Set(types.map { $0 as HKObjectType })
        var requested = base.union(HealthRecords.optionalVitalTypes)
        if let birth = HKObjectType.characteristicType(forIdentifier: .dateOfBirth) { requested.insert(birth) }
        do { try await store.requestAuthorization(toShare: [], read: requested) }
        catch {
            try Task.checkCancellation()
            try await store.requestAuthorization(toShare: [], read: base)
        }
    }

    func observeChanges(onChange: @escaping @MainActor () async -> Void) {
        guard available, observers.isEmpty else { return }
        // A new pulse or step sample is too frequent a trigger for a month of history.
        // Foreground refresh, sleep, workouts and hourly exercise delivery cover these.
        let frequent = [HKQuantityType(.heartRate), HKQuantityType(.stepCount), HKQuantityType(.flightsClimbed)]
        for type in types where !frequent.contains(where: { $0 == type }) {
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
        try await DashboardQueries(store: store).read(now: now, calendar: calendar)
    }
}

// Keep series expansion and scoring off the main actor. A fresh query context
// isolates partial failures to this refresh and retains no samples afterward.
private struct DashboardQueries {
    let store: HKHealthStore

    func read(now: Date, calendar: Calendar) async throws -> HealthReader.Readings {
        let today = calendar.startOfDay(for: now)
        let from = calendar.date(byAdding: .day, value: -29, to: today)!
        let period = [DateInterval(start: from, end: now)]
        let day = [DateInterval(start: today, end: now)]
        var failures: [String] = []
        func measurements(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit,
                          _ ranges: [DateInterval], _ name: String) async throws -> [VitalSample] {
            do {
                return try await HealthRecords.quantities(HKQuantityType(id), unit: unit, windows: ranges,
                                                          watchOnly: true, store: store)
            } catch {
                try Task.checkCancellation()
                if (error as? HKError)?.code == .errorDatabaseInaccessible { throw error }
                failures.append(name)
                return []
            }
        }
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let sdnn = try await measurements(.heartRateVariabilitySDNN, .secondUnit(with: .milli), period, "HRV")
        let resting = try await measurements(.restingHeartRate, bpm, period, "resting heart rate")
        let sleeps: [HKCategorySample]? = try await samples(HKCategoryType(.sleepAnalysis), from: from, to: now)
        let effortStart = RatedWeek.start(now: now, calendar: calendar)
        // Include sessions that finish exactly at midnight on the first date.
        let workouts: [HKWorkout]? = try await samples(HKObjectType.workoutType(), from: effortStart,
                                                       to: nil, options: .strictEndDate)
        if sleeps == nil { failures.append("sleep") }
        if workouts == nil { failures.append("workouts") }
        let sleepRecords = (sleeps ?? []).compactMap(HealthRecords.sleep)
        let sleep = WatchHistory.sleep(asleep: sleepRecords.filter { !$0.awake }.map(\.sample),
                                       awake: sleepRecords.filter(\.awake).map(\.sample), now: now, calendar: calendar)
        let days = WatchHistory.days(sdnn: sdnn, resting: resting, nights: sleep.main, now: now, calendar: calendar)
        let assessment = sleeps == nil ? nil : RecoveryMath.assessment(days: days, now: now, calendar: calendar)
        var seen = Set<UUID>()
        let history = (workouts ?? []).filter {
            $0.startDate < $0.endDate && $0.endDate >= effortStart && $0.endDate <= now && seen.insert($0.uuid).inserted
        }
        // The longer rating window must not extend the dashboard's existing workout range.
        let training = history.filter { $0.endDate >= from }
        func isLift(_ row: HKWorkout) -> Bool {
            [.traditionalStrengthTraining, .functionalStrengthTraining].contains(row.workoutActivityType)
        }
        let links = try await HealthRecords.workouts(history, store: store)
        // A rest day at the left edge need not hide an otherwise complete history.
        // Check one earlier end date, without fetching older ratings.
        var earlierEnd: Date?
        var historyQueryFailed = false
        if !history.isEmpty && !history.contains(where: { calendar.isDate($0.endDate, inSameDayAs: effortStart) }) {
            let predicate = HKQuery.predicateForSamples(withStart: nil, end: effortStart, options: .strictEndDate)
            let query = HKSampleQueryDescriptor(predicates: [.workout(predicate)],
                                                sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
            do {
                if let older = try await query.result(for: store).first, older.startDate < older.endDate {
                    earlierEnd = older.endDate
                }
            } catch {
                try Task.checkCancellation()
                if (error as? HKError)?.code == .errorDatabaseInaccessible { throw error }
                historyQueryFailed = true
                failures.append("workout history")
            }
        }
        let rated = workouts == nil ? nil : RatedWeek(workouts: history.compactMap { links.records[$0.uuid] },
                                                     earlierEnd: earlierEnd, historyQueryFailed: historyQueryFailed,
                                                     effortIssue: links.effortIssue, now: now, calendar: calendar)
        let timed = training.map { row in
            TimedWorkout(workout: links.records[row.uuid] ?? HealthRecords.record(row), source: HealthRecords.source(row))
        }
        let lifts = training.filter(isLift).map {
            TrainingSession(title: "Strength Training", start: $0.startDate, end: $0.endDate, record: links.records[$0.uuid])
        }
        let rowing = training.filter { $0.workoutActivityType == .rowing }.map {
            TrainingSession(title: "Rowing", start: $0.startDate, end: $0.endDate, record: HealthRecords.record($0))
        }
        // Only query the sleeping windows and today's sessions. Historical daytime
        // workout streams cannot change the morning and can be very large.
        var windows = sleep.main.values.compactMap { spans -> DateInterval? in
            guard let first = spans.first, let last = spans.last else { return nil }
            return .init(start: first.start, end: last.end)
        }
        windows += timed.filter { $0.source != .manual && $0.workout.end > today }.map {
            DateInterval(start: max(today, $0.workout.start), end: $0.workout.end)
        }
        let pulse = WatchPulse(try await measurements(.heartRate, bpm, windows, "heart rate"), now: now)
        let exercise = try await measurements(.appleExerciseTime, .second(), day, "exercise time")
        let steps = try await measurements(.stepCount, .count(), day, "steps")
        let flights = try await measurements(.flightsClimbed, .count(), day, "flights")
        try Task.checkCancellation()
        if sleeps == nil && workouts == nil && sdnn.isEmpty && resting.isEmpty &&
            exercise.isEmpty && steps.isEmpty && flights.isEmpty { throw ReadError.unavailable }
        let dates = (-Morning.lookback...0).map { calendar.date(byAdding: .day, value: $0, to: today)! }
        let vitals = try await HealthRecords.optionalVitals(period[0], now: now, store: store)
        let recent = NightSummary.build(dates: dates, sleep: sleep, sdnn: sdnn, pulse: pulse, now: now, vitals: vitals)
        let current = recent[Morning.lookback]
        let prior = Array(recent.dropLast())
        let morning = Morning.assess(current: current, prior: prior)
        let flags = NightFlags(current: current, prior: prior, calendar: calendar)
        var trial: MorningV2.Result?
        do {
            // Reuse the 28 v1 dates. A failed older read cannot alter the dashboard or widget.
            var older: [NightSummary] = []
            if current.hrv[.sdnn]?.lnValue != nil, current.bpm != nil {
                let extra = (-MorningV2.lookback ..< -Morning.lookback).map {
                    calendar.date(byAdding: .day, value: $0, to: today)!
                }
                let start = calendar.date(byAdding: .day, value: -1, to: extra[0])!
                older = try await HealthRecords.summaries(dates: extra, range: .init(start: start, end: dates[0]),
                                                          now: now, calendar: calendar, store: store)
            }
            trial = MorningV2.assess(current: current, prior: older + prior)
        } catch {
            try Task.checkCancellation()
            failures.append("v2 history")
        }
        let activity = ActivityDay.calculate(workouts: timed, exercise: exercise, steps: steps,
                                             flights: flights, pulse: pulse, now: now, calendar: calendar,
                                             workoutReadFailed: workouts == nil,
                                             exerciseReadFailed: failures.contains("exercise time"))
        var priorExercise: [VitalSample]?
        if timed.contains(where: { $0.workout.start < today }) {
            let start = calendar.date(byAdding: .day, value: -28, to: today)!
            let prior = try await measurements(.appleExerciseTime, .second(), [.init(start: start, end: today)],
                                               "exercise history")
            if !failures.contains("exercise history") { priorExercise = prior }
        }
        let usual = ActivityDay.Usual(workouts: timed, exercise: priorExercise, now: now, calendar: calendar)
        var cardio: CardioLoad.Report?
        if workouts != nil {
            do {
                cardio = try await CardioReader(store: store, now: now, calendar: calendar).read(workouts: timed)
            } catch {
                try Task.checkCancellation()
                failures.append("cardio load")
            }
        }
        return HealthReader.Readings(assessment: assessment, failedQueries: failures, effortIssue: links.effortIssue,
                                     sleepMinutes: morning.minutes, sleepDate: morning.wake,
                                     lifts: training.isEmpty ? nil : lifts, rowing: training.isEmpty ? nil : rowing,
                                     morning: morning, trial: trial, flags: flags, activity: activity, usual: usual,
                                     cardio: cardio, ratedWeek: rated)
    }

    private enum ReadError: Error { case unavailable }

    // Nil means a query failed. A successful empty response can also indicate restricted access.
    private func samples<Sample: HKSample>(_ type: HKSampleType, from: Date, to: Date?,
                                           options: HKQueryOptions = []) async throws -> [Sample]? {
        try Task.checkCancellation()
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to, options: options)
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
