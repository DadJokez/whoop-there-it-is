import Foundation

/// Synthetic observations exercise the same calculations as a Health refresh.
struct ScoreExample {
    static let shared = ScoreExample()
    let morning: Morning
    let trial: MorningV2.Result
    let flags: NightFlags
    let activity: ActivityDay
    let usual: ActivityDay.Usual
    let cardio: CardioLoad.Report
    let ratedWeek: RatedWeek

    init(reference: Date = .now, calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: reference)
        let now = today.addingTimeInterval(17 * 3600)
        func point(_ date: Date, _ value: Double, length: Double = 0) -> VitalSample {
            VitalSample(observation: .init(start: date, end: date.addingTimeInterval(length), source: .ultra),
                        value: value)
        }
        var spans: [DateInterval] = [], hrv: [VitalSample] = [], pulse: [VitalSample] = []
        // Preserve the v1 example's 23 prior nights and add an older v2 history.
        for index in 0...MorningV2.lookback where index <= 23 || index > Morning.lookback {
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
        let earlier = [34, 27, 24, 20, 13, 6, 3].map { offset -> WorkoutRecord in
            let time = calendar.date(byAdding: .day, value: -offset, to: start)!
            return WorkoutRecord(start: time, end: time.addingTimeInterval(45 * 60),
                                 activity: "Strength", recorder: "Watch", ratings: offset == 6 ? [] : [8])
        }
        ratedWeek = RatedWeek(workouts: workouts + earlier, now: now, calendar: calendar)
        usual = ActivityDay.Usual(workouts: earlier.map { TimedWorkout(workout: $0, source: .ultra) },
                                  exercise: [], now: now, calendar: calendar)
        let cardioSessions = workouts.compactMap {
            CardioLoad.Session(TimedWorkout(workout: $0, source: .ultra), pulse: pulse, now: now)
        }
        let history = Dictionary(uniqueKeysWithValues: [44, 65, 70, 81, 94].enumerated().map { index, points in
            (calendar.date(byAdding: .day, value: -index - 1, to: today)!,
             CardioLoad.Day(load: Double(points), coveredMinutes: 30, activeMinutes: 30))
        })
        cardio = CardioLoad.Report(today: cardioSessions, anchor: .select(observed: 180, age: nil),
                                   history: history, now: now, calendar: calendar)
        let dates = (-MorningV2.lookback...0).map { calendar.date(byAdding: .day, value: $0, to: today)! }
        let sleep = SleepWindows(asleep: spans, awake: [], calendar: calendar)
        var nights = NightSummary.build(dates: dates, sleep: sleep, sdnn: hrv, pulse: heart, now: now)
        for i in nights.indices where nights[i].longEnough {
            nights[i].respiratoryRate = nights[i].wakeDate == today ? 16 : 14
            nights[i].appleSleepingWristTemperature = nights[i].wakeDate == today ? 36.5 : 35.9
        }
        let current = nights[MorningV2.lookback], prior = Array(nights.dropLast())
        morning = Morning.assess(current: current, prior: prior)
        trial = MorningV2.assess(current: current, prior: prior)
        flags = NightFlags(current: current, prior: prior, calendar: calendar)
        activity = ActivityDay.calculate(
            workouts: workouts.map { TimedWorkout(workout: $0, source: .ultra) },
            exercise: [point(rowEnd.addingTimeInterval(-1200), 1800, length: 1800)],
            steps: [point(rowEnd, 8240)], flights: [point(rowEnd, 9)], pulse: heart, now: now, calendar: calendar)
    }
}
