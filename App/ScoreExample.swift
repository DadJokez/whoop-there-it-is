import Foundation

/// Synthetic observations exercise the same calculations as a Health refresh.
struct ScoreExample {
    static let shared = ScoreExample()
    let morning: Morning
    let flags: NightFlags
    let activity: ActivityDay

    init() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let now = today.addingTimeInterval(17 * 3600)
        func point(_ date: Date, _ value: Double, length: Double = 0) -> VitalSample {
            VitalSample(observation: .init(start: date, end: date.addingTimeInterval(length), source: .ultra),
                        value: value)
        }
        var spans: [DateInterval] = [], hrv: [VitalSample] = [], pulse: [VitalSample] = []
        for index in 0...23 {
            let wake = calendar.date(byAdding: .day, value: -index, to: today)!.addingTimeInterval(7 * 3600)
            let bed = wake.addingTimeInterval(index == 0 ? -442 * 60 : -455 * 60)
            spans.append(DateInterval(start: bed, end: wake))
            for t in [1, 3, 5] {
                hrv.append(point(bed.addingTimeInterval(Double(t * 3600)), index == 0 ? 50 * exp(0.08) : 50))
            }
            for t in 0..<30 where t != 7 && t != 22 {
                pulse.append(point(bed.addingTimeInterval(Double(t * 900)), index == 0 ? 53 : 55))
            }
        }
        let start = today.addingTimeInterval(10 * 3600)
        let end = start.addingTimeInterval(52 * 60)
        let rowEnd = end.addingTimeInterval(20 * 60)
        let workouts = [
            WorkoutRecord(start: start, end: end, activity: "Strength", recorder: "Hevy",
                          ratings: [8, 9], preferredRatings: [8], isStrength: true),
            WorkoutRecord(start: end, end: rowEnd, activity: "Rowing", recorder: "Apple Watch", ratings: [7])
        ]
        for minute in 0..<72 where minute >= 52 || minute.isMultiple(of: 4) {
            pulse.append(point(start.addingTimeInterval(Double(minute * 60)), minute >= 52 ? 142 : 106))
        }
        let heart = WatchPulse(pulse, now: now)
        let days = (-28...0).map { calendar.date(byAdding: .day, value: $0, to: today)! }
        var nights = NightSummary.build(dates: days, sleep: SleepWindows(asleep: spans, awake: [], calendar: calendar),
                                        sdnn: hrv, pulse: heart, now: now)
        for i in nights.indices where nights[i].minutes != nil {
            nights[i].respiratoryRate = i == 28 ? 16 : 14
            nights[i].appleSleepingWristTemperature = i == 28 ? 36.5 : 35.9
        }
        let prior = Array(nights.dropLast())
        morning = Morning.assess(current: nights[28], prior: prior)
        flags = NightFlags(current: nights[28], prior: prior, calendar: calendar)
        activity = ActivityDay.calculate(
            workouts: workouts.map { TimedWorkout(workout: $0, source: .ultra) },
            exercise: [point(rowEnd.addingTimeInterval(-1200), 1800, length: 1800)],
            steps: [point(rowEnd, 8240)], flights: [point(rowEnd, 9)], pulse: heart, now: now, calendar: calendar)
    }
}
