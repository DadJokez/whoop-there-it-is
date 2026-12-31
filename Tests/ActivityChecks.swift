import Foundation

func checkActivity(now: Date, calendar: Calendar) {
    let today = calendar.startOfDay(for: now)
    func at(_ minute: Int) -> Date { today.addingTimeInterval(Double(minute * 60)) }
    let thirdParty = CoverageSource(label: "Phone", isWatch: false)
    func row(_ start: Int, _ end: Int, type: String = "Strength", source: CoverageSource = .ultra,
             rating: Double? = nil, pauses: [DateInterval] = []) -> TimedWorkout {
        var rec = WorkoutRecord(start: at(start), end: at(end), activity: type, recorder: "Session", pauses: pauses)
        if let rating { rec.ratings = [rating] }
        return .init(workout: rec, source: source)
    }
    func sample(_ start: Int, _ end: Int, _ value: Double, _ source: CoverageSource = .ultra) -> VitalSample {
        .init(observation: .init(start: at(start), end: at(end), source: source), value: value)
    }
    func read(_ rows: [TimedWorkout], _ movements: [VitalSample] = [], pulse: [VitalSample] = [],
              steps: [VitalSample] = [], flights: [VitalSample] = []) -> ActivityDay {
        ActivityDay.calculate(workouts: rows, exercise: movements, steps: steps, flights: flights,
                              pulse: WatchPulse(pulse, now: now), now: now, calendar: calendar)
    }
    let lift = row(0, 50, rating: 8)
    let cardio = row(50, 70, type: "Rowing")
    let ratedRow = row(50, 70, type: "Rowing", rating: 7)
    precondition(read([lift, ratedRow]).reportedLoad == 540)
    precondition(read([lift, cardio]).reportedLoad == nil && read([lift, lift]).reportedLoad == nil)
    precondition(read([row(-20, 12, rating: 9)]).reportedLoad == nil)
    let movement = [sample(32, 50, 18 * 60), sample(90, 102, 12 * 60)]
    let combined = read([lift, cardio], movement)
    precondition(combined.watchMinutes == 82 && combined.recordedMinutes == 82)
    precondition(combined.workoutMinutes == 70 && combined.outsideSeconds == 720)
    precondition(combined.exerciseMinutes == 30 && !combined.hasOverlap)
    let duplicate = read([cardio, lift, lift], movement + movement)
    precondition(duplicate.hasOverlap && duplicate.watchMinutes == 82 && duplicate.exerciseMinutes == 30)
    precondition(read([row(0, 60, pauses: [.init(start: at(20), end: at(30))])]).watchMinutes == 50)
    precondition(read([row(-20, 7, rating: 8)]).sessions.first?.reportedLoad == 216)
    precondition(read([row(-20, 7)]).watchMinutes == 7)
    precondition(read([row(-20, 0)]).watchMinutes == nil)
    precondition(read([row(0, 3000)]).watchMinutes == nil)
    precondition(read([row(1, 50, type: "Unknown")]).watchMinutes == 49)
    let mixed = read([row(0, 50, source: thirdParty, rating: 8), cardio], movement)
    precondition(mixed.watchMinutes == 50 && mixed.workoutMinutes == 70 && mixed.recordedMinutes == 82)
    precondition(mixed.sessions.last?.reportedLoad == 400 && mixed.sessions.first?.reportedLoad == nil)
    let quiet = read([row(0, 50, rating: 3)], pulse: [sample(4, 4, 110)])
    let loud = read([lift], pulse: (0..<50).map { sample($0, $0, 150) })
    precondition(quiet.watchMinutes == loud.watchMinutes && quiet.sessions[0].reportedLoad == 150)
    precondition(quiet.sessions[0].pulse.median == nil && loud.sessions[0].pulse.median == 150)
    precondition(read([lift], pulse: (0..<50).map { sample($0, $0, 150, thirdParty) }).sessions[0].pulse.occupied == 0)
    precondition(read([row(0, 50, source: .manual)]).sessions.isEmpty)
    let aggregate = read([lift], [sample(40, 80, 1800)])
    precondition(aggregate.watchMinutes == 50 && aggregate.unplacedExercise && aggregate.exerciseMinutes == 30)
    precondition(aggregate.outsideSeconds == nil && read([], [sample(45, 45, 60)]).watchMinutes == nil)
    precondition(read([], [sample(-5, 5, 600)]).watchMinutes == 5)
    precondition(read([], movement).watchMinutes == 30 && read([]).recordedMinutes == nil)
    let busy = read([], steps: [sample(0, 2, 150), sample(0, 2, 150), sample(10, 11, 100, thirdParty)],
                    flights: [sample(5, 6, 2)])
    precondition(busy.steps == 150 && busy.flights == 2 && busy.watchMinutes == nil)
    precondition(read([], steps: [sample(0, 5, 300), sample(1, 6, 302)]).steps == nil)
    let prior = (1...5).map { row(-1440 * $0, -1440 * $0 + 41) }
    precondition(read([lift] + prior).sessions[0].usualMinutes == 41)
    precondition(read([lift, prior[0]] + prior).sessions[0].usualMinutes == nil)
    print("Watch time, other recorders, exercise placement, daily movement and separate reported effort passed.")
}

// A separate model of one second at a time catches overcounting across
// shifted starts, pauses, exact copies and overlapping recorders.
func checkActivityIntervals(calendar: Calendar) {
    var seed: UInt64 = 2087
    func draw(_ limit: Int) -> Int {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return Int((seed >> 16) % UInt64(limit))
    }
    let midnight = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_780_365_600))
    func date(_ second: Int) -> Date { midnight.addingTimeInterval(Double(second)) }
    let now = date(1800)
    let other = CoverageSource(label: "Recorder", isWatch: false)
    let sources: [CoverageSource] = [.ultra, .manual, other]
    for _ in 0..<512 {
        var workouts: [TimedWorkout] = [], exercise: [VitalSample] = []
        var all = Set<Int>(), watch = Set<Int>(), movement = Set<Int>()
        for _ in 0..<draw(8) {
            let start = draw(1650) - 90, end = start + 10 + draw(220)
            let pause = start + draw(end - start - 1), resume = min(end, pause + draw(80))
            let source = sources[draw(3)]
            let row = WorkoutRecord(start: date(start), end: date(end), activity: "Other", recorder: "App",
                                    pauses: [DateInterval(start: date(pause), end: date(resume))])
            workouts.append(.init(workout: row, source: source))
            if source == .manual { continue }
            for t in start..<end where t >= 0 && !(pause..<resume).contains(t) {
                all.insert(t)
                if source.isWatch { watch.insert(t) }
            }
        }
        for i in 0..<draw(24) {
            let start = i * 62 + draw(30) - 16, end = start + 1 + draw(160)
            let source = sources[draw(3)]
            let point = CoverageSample(start: date(start), end: date(end), source: source)
            exercise.append(VitalSample(observation: point, value: Double(end - start)))
            if source.isWatch { movement.formUnion((start..<end).filter { $0 >= 0 }) }
        }
        let day = ActivityDay.calculate(workouts: Array(workouts.reversed()) + workouts,
                                        exercise: exercise + exercise, steps: [], flights: [],
                                        pulse: WatchPulse([], now: now), now: now, calendar: calendar)
        precondition(day.watchWorkoutSeconds == Double(watch.count))
        precondition(day.watchSeconds == Double(watch.union(movement).count))
        precondition(day.additionalWorkoutSeconds == Double(all.subtracting(watch).count))
        precondition((day.outsideSeconds ?? 0) == Double(movement.subtracting(all).count))
    }
    for (month, day, hours) in [(3, 8, 23), (11, 1, 25)] {
        let start = calendar.date(from: DateComponents(year: 2026, month: month, day: day))!
        let finish = calendar.date(byAdding: .day, value: 1, to: start)!.addingTimeInterval(-1)
        let row = WorkoutRecord(start: start.addingTimeInterval(-20), end: finish, activity: "Test", recorder: "Watch")
        let actual = ActivityDay.calculate(workouts: [.init(workout: row, source: .ultra)], exercise: [], steps: [],
                                           flights: [], pulse: WatchPulse([], now: finish), now: finish, calendar: calendar)
        precondition(actual.watchSeconds == Double(hours * 3600 - 1))
    }
    print("Daily time matched an independent second-by-second reference in 512 scenarios and both DST transitions.")
}
