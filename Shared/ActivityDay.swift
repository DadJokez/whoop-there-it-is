import Foundation

/// Workouts read from Health. An imported CSV never becomes a sensor observation.
struct TimedWorkout {
    let workout: WorkoutRecord
    let source: CoverageSource
}

struct ActivityDay {
    struct Session {
        let workout: WorkoutRecord
        let watchRecorded: Bool
        let secondsToday: TimeInterval
        let pulse: WatchPulse.Reading
        let usualMinutes: Int?
        let priorCount: Int

        var minutes: Int { Int((secondsToday / 60).rounded()) }

        // A whole-session rating only makes sense with the full workout duration.
        var reportedLoad: Int? {
            guard let rating = workout.rating, (1...10).contains(rating) else { return nil }
            return Int((rating * SleepWindows.duration(workout.activeIntervals) / 60).rounded())
        }
    }

    let sessions: [Session]
    let watchWorkoutSeconds: TimeInterval
    let additionalWorkoutSeconds: TimeInterval
    let outsideSeconds: TimeInterval?
    let exerciseMinutes: Int?
    let unplacedExercise: Bool
    let steps: Int?
    let flights: Int?
    let hasOverlap: Bool

    /// Watch-only time includes exercise recorded during a third-party session.
    /// Unverified workout envelopes can explain that time, never increase it.
    let watchSeconds: TimeInterval
    let workoutReadFailed: Bool
    let exerciseReadFailed: Bool

    var watchMinutes: Int? { Self.minutes(watchSeconds) }
    var watchTimeNote: String? {
        if workoutReadFailed || exerciseReadFailed {
            return watchMinutes == nil ? "Couldn’t read Watch activity. Refresh to retry." : "Partial · some activity couldn’t be read"
        }
        return watchMinutes == nil ? "No timed Watch activity visible" : nil
    }
    var workoutMinutes: Int? { Self.minutes(watchWorkoutSeconds + additionalWorkoutSeconds) }
    var recordedMinutes: Int? {
        Self.minutes(watchWorkoutSeconds + additionalWorkoutSeconds + (outsideSeconds ?? 0))
    }
    // A partial sum can look like an easy day. Only report a day total when
    // every session has one rating, fits this day and has no overlapping copy.
    var reportedLoad: Int? {
        guard !sessions.isEmpty, !hasOverlap else { return nil }
        var total = 0.0
        for session in sessions {
            guard let rating = session.workout.rating, (1...10).contains(rating),
                  session.secondsToday == SleepWindows.duration(session.workout.activeIntervals) else { return nil }
            total += session.secondsToday * rating / 60
        }
        return Int(total.rounded())
    }

    var missingEffort: String? {
        if workoutReadFailed { return "Couldn’t read workouts. Refresh to retry." }
        if sessions.isEmpty { return "No visible workouts" }
        if hasOverlap { return "Overlapping workouts" }
        if sessions.contains(where: { $0.secondsToday != SleepWindows.duration($0.workout.activeIntervals) }) {
            return "A session spans midnight"
        }
        if sessions.contains(where: { !$0.workout.ratings.isEmpty && $0.workout.rating == nil }) {
            return "Conflicting ratings"
        }
        return reportedLoad == nil ? "Missing workout ratings" : nil
    }

    /// Reuse the same daily timeline for the prior 28 dates. A training day
    /// needs a workout. Watch time also needs independent Watch attribution.
    struct Usual {
        let watchMinutes: Double?
        let effortMinutes: Double?

        init(workouts: [TimedWorkout], exercise: [VitalSample]?, now: Date, calendar: Calendar) {
            let today = calendar.startOfDay(for: now)
            var minutes: [Double] = [], effort: [Double] = []
            for offset in -28 ..< 0 {
                let date = calendar.date(byAdding: .day, value: offset, to: today)!
                let end = calendar.date(byAdding: .day, value: 1, to: date)!
                let rows = workouts.filter { $0.workout.start < end && $0.workout.end > date }
                guard !rows.isEmpty else { continue }
                let movement = (exercise ?? []).filter { $0.observation.start < end && $0.observation.end > date }
                let day = ActivityDay.calculate(workouts: rows, exercise: movement, steps: [], flights: [],
                                                pulse: WatchPulse([], now: now), now: now, calendar: calendar, on: date)
                guard !day.sessions.isEmpty else { continue }
                if let value = day.watchMinutes, exercise != nil { minutes.append(Double(value)) }
                if let value = day.reportedLoad, value > 0 { effort.append(Double(value)) }
            }
            watchMinutes = minutes.count >= 5 ? RecoveryMath.median(minutes) : nil
            effortMinutes = effort.count >= 5 ? RecoveryMath.median(effort) : nil
        }
    }

    private static func minutes(_ seconds: TimeInterval) -> Int? {
        seconds > 0 ? max(1, Int((seconds / 60).rounded())) : nil
    }

    static func calculate(workouts: [TimedWorkout], exercise: [VitalSample], steps: [VitalSample],
                          flights: [VitalSample], pulse: WatchPulse, now: Date, calendar: Calendar,
                          on date: Date? = nil, workoutReadFailed: Bool = false,
                          exerciseReadFailed: Bool = false) -> ActivityDay {
        let today = calendar.startOfDay(for: date ?? now)
        let day = DateInterval(start: today, end: min(now, calendar.date(byAdding: .day, value: 1, to: today)!))
        let start = calendar.date(byAdding: .day, value: -28, to: today)!
        let eligible = workouts.filter {
            $0.source != .manual && $0.workout.start < $0.workout.end && $0.workout.end <= now
                && $0.workout.end > start
        }
        let recent = eligible.filter { $0.workout.end > today && $0.workout.start < day.end }.sorted {
            if $0.workout.end != $1.workout.end { return $0.workout.end > $1.workout.end }
            if $0.workout.start != $1.workout.start { return $0.workout.start > $1.workout.start }
            return $0.workout.recorder < $1.workout.recorder
        }
        var all: [DateInterval] = [], watch: [DateInterval] = []
        var sessions: [Session] = []
        for item in recent {
            let row = item.workout
            let spans = row.activeIntervals.compactMap { $0.intersection(with: day) }.filter { $0.duration > 0 }
            guard !spans.isEmpty else { continue }
            all += spans
            if item.source.isWatch { watch += spans }
            // Skip overlapping copies in the comparison pool. Never count today as history.
            let prior = eligible.filter {
                $0.workout.activity == row.activity && $0.workout.start >= start &&
                $0.workout.end <= min(today, row.start) && !$0.workout.activeIntervals.isEmpty
            }
            let minutes = prior.compactMap { other -> Double? in
                let matches = prior.filter { $0.workout.end > other.workout.start && $0.workout.start < other.workout.end }
                guard matches.count == 1 else { return nil }
                return SleepWindows.duration(other.workout.activeIntervals) / 60
            }
            let usual = minutes.count >= 5 ? RecoveryMath.median(minutes).map { Int($0.rounded()) } : nil
            sessions.append(Session(workout: row, watchRecorded: item.source.isWatch,
                                    secondsToday: SleepWindows.duration(spans), pulse: pulse.summarize(spans, bin: 60),
                                    usualMinutes: usual, priorCount: minutes.count))
        }
        let workout = SleepWindows.merge(all)
        let watchWorkouts = SleepWindows.merge(watch)
        let time = SleepWindows.duration(workout)
        let watchTime = SleepWindows.duration(watchWorkouts)
        let observations = WatchHistory.distinct(exercise, now: now)
        var timed: [DateInterval] = []
        var unknown = false
        for sample in observations where sample.observation.end >= today {
            let span = DateInterval(start: sample.observation.start, end: sample.observation.end)
            // Cumulative seconds smaller than their container don't identify which
            // part was active. A point sample doesn't describe a minute either.
            guard span.duration > 0, abs(span.duration - sample.value) < 0.01 else {
                unknown = true
                continue
            }
            if let slice = span.intersection(with: day), slice.duration > 0 { timed.append(slice) }
        }
        let movement = SleepWindows.merge(timed)
        let outside = SleepWindows.duration(SleepWindows.subtract(workout, from: movement))
        let automatic = SleepWindows.duration(SleepWindows.merge(watchWorkouts + movement))
        return ActivityDay(sessions: sessions, watchWorkoutSeconds: watchTime,
                           additionalWorkoutSeconds: time - watchTime,
                           outsideSeconds: movement.isEmpty ? nil : outside,
                           exerciseMinutes: total(observations, during: day, divisor: 60),
                           unplacedExercise: unknown,
                           steps: total(WatchHistory.distinct(steps, now: now), during: day),
                           flights: total(WatchHistory.distinct(flights, now: now), during: day),
                           hasOverlap: SleepWindows.duration(all) - time > 0.001, watchSeconds: automatic,
                           workoutReadFailed: workoutReadFailed, exerciseReadFailed: exerciseReadFailed)
    }

    // Only add disjoint cumulative samples contained in the current local day.
    // A second data source or a boundary-straddling total cannot be prorated.
    private static func total(_ samples: [VitalSample], during day: DateInterval, divisor: Double = 1) -> Int? {
        var end = day.start
        var sum = 0.0
        for sample in samples.sorted(by: { $0.observation.start < $1.observation.start }) {
            let point = sample.observation
            guard point.end > day.start || point.start == day.start else { continue }
            guard point.fallsWithin(day), point.start >= end else { return nil }
            end = point.end
            sum += sample.value / divisor
        }
        return sum >= 0.5 && sum < Double(Int.max) ? Int(sum.rounded()) : nil
    }
}
