import Foundation

func checkLiftOutcome(now: Date, calendar: Calendar) throws {
    func set(_ weight: Double?, _ reps: Int = 6, _ type: HevySetType = .normal) -> HevySet {
        HevySet(index: 0, type: type, reps: reps, pounds: weight, rpe: nil)
    }
    func date(_ ago: Int) -> Date {
        calendar.date(byAdding: .day, value: -ago, to: calendar.startOfDay(for: now))!.addingTimeInterval(3600)
    }
    func exercise(_ title: String, _ sets: [HevySet]) -> HevyExercise { .init(title: title, sets: sets) }
    func workout(_ ago: Int, _ exercises: [HevyExercise]) -> HevyWorkout {
        HevyWorkout(title: "Session", start: date(ago), end: date(ago).addingTimeInterval(1800), exercises: exercises)
    }
    func previous(_ ago: Int, _ expected: Double) -> HevyWorkout {
        workout(ago, [exercise("Bench Press", [set(expected / 1.2)]), exercise("Row", [set(100)])])
    }
    func analyze(_ records: [HevyWorkout]) -> LiftOutcome.Session {
        LiftOutcome.sessions(records.reversed(), now: now, calendar: calendar).last!
    }
    precondition(LiftOutcome.estimate(set(225, 5)) == 262.5)
    precondition(abs(LiftOutcome.estimate(set(100, 12))! - 140) < 1e-8)
    precondition(abs(LiftOutcome.estimate(set(60, 1))! - 62) < 1e-8)
    for invalid in [set(300, 13), set(0, 6), set(nil, 8), set(-5, 1), set(80, 0), set(300, 6, .warmup)] {
        precondition(LiftOutcome.estimate(invalid) == nil)
    }
    let prior = [previous(90, 250), previous(14, 255), previous(7, 260)]
    let current = workout(0, [exercise("Bench    PRESS", [set(300, 13), set(280, 1, .warmup), set(210, 4), set(225, 5)]),
                              exercise("Bench Press", [set(200, 3)]), exercise("Row", [set(90)])])
    let start = current.start.addingTimeInterval(-1800)
    func finishing(_ end: Date) -> HevyWorkout {
        HevyWorkout(title: "Earlier", start: start, end: end, exercises: prior[2].exercises)
    }
    let invalid = [finishing(start.addingTimeInterval(-1)), finishing(start), finishing(now.addingTimeInterval(1))]
    precondition(LiftOutcome.sessions(invalid, now: now, calendar: calendar).isEmpty)
    precondition(LiftOutcome.sessions([finishing(now)], now: now, calendar: calendar).count == 1)
    // A third prior session qualifies only if it finished by the start of the target lift.
    let firstTwo = Array(prior.prefix(2))
    let adjacent = analyze(firstTwo + [finishing(current.start), current])
    precondition(adjacent.exercises["bench press"]?.expected == 255)
    let overlapping = analyze(firstTwo + [finishing(current.start.addingTimeInterval(1)), current])
    precondition(overlapping.exercises.isEmpty && overlapping.index == nil)
    let result = analyze(prior + [current])
    let bench = result.exercises["bench press"]!
    precondition(bench.expected == 255 && bench.top == 262.5 && abs(bench.residual - 2.941) < 0.0005)
    precondition(abs(result.exercises["row"]!.residual + 10) < 1e-10)
    precondition(abs(result.index! + 3.5294117647) < 1e-8)
    let stale = analyze([previous(91, 250)] + Array(prior.suffix(2)) + [current])
    precondition(stale.exercises.isEmpty && stale.index == nil)
    precondition(analyze(Array(prior.suffix(2)) + [current]).exercises.isEmpty)
    let one = analyze(prior + [workout(0, [exercise("Bench Press", [set(225, 5)])])])
    precondition(one.exercises.count == 1 && one.index == nil)
    let six = [previous(42, 800), previous(35, 100), previous(28, 110), previous(21, 120),
               previous(14, 130), previous(7, 140)]
    precondition(analyze(six + [current]).exercises["bench press"]?.expected == 120)
    precondition(analyze(Array(six.suffix(4)) + [current]).exercises["bench press"]?.expected == 125)
    let twoSessions = [current, workout(0, [exercise("Row", [set(170)])])]
    precondition(LiftOutcome.sessions(twoSessions, now: now, calendar: calendar).allSatisfy { $0.index == nil })

    // This interface accepts only recorded check-ins. A missing score cannot be supplied by a feeling.
    let records = (0..<45).map { previous($0, Double(150 + (($0 * 17) % 41))) }
    let sessions = LiftOutcome.sessions(records, now: now, calendar: calendar)
    let entries = (0..<45).map { i -> CheckIn in
        let time = date(i)
        let scores = i < 22 ? ["trial": 80 - i] : (i == 25 ? ["other": 40] : [:])
        return CheckIn(day: calendar.startOfDay(for: time), feeling: 1, scores: scores,
                       blinded: i < 20 ? true : nil, recordedAt: time.addingTimeInterval(-900))
    }
    let rows = try LiftOutcome.recorded(sessions, entries: entries, calendar: calendar)
    precondition(rows.map(\.id) == ["other", "trial"] && rows[0].all.n == 1)
    precondition(rows[1].all.n == 22 && rows[1].blinded.n == 20 && rows[1].all.rho != nil && rows[1].all.interval != nil)
    precondition(rows[1].all.shift != nil)
    let noRecorded = try LiftOutcome.recorded(sessions, entries: [], calendar: calendar)
    precondition(noRecorded.isEmpty)
    let none = try LiftOutcome.recorded(sessions, entries: [entries[23]], calendar: calendar)
    precondition(none.isEmpty)
    let changed = entries.map { item -> CheckIn in var copy = item; copy.feeling = 5; return copy }
    let alternate = try LiftOutcome.recorded(sessions, entries: changed, calendar: calendar)
    precondition(alternate[1].all.rho == rows[1].all.rho && entries[0].scores == ["trial": 80])
    let shifted = try LiftOutcome.recorded([result], entries: [entries[1]], calendar: calendar)
    precondition(shifted.isEmpty)
    // Each completed session pairs once, even if a second session shares the same morning.
    let later = LiftOutcome.Session(start: result.start.addingTimeInterval(3600), exercises: result.exercises)
    let doubled = try LiftOutcome.recorded([result, later], entries: [entries[0]], calendar: calendar)
    precondition(doubled.count == 1 && doubled[0].all.n == 2 && doubled[0].blinded.n == 2)
    let repeated = sessions.flatMap { [$0, $0] }
    let twice = try LiftOutcome.recorded(repeated, entries: entries, calendar: calendar)
    precondition(twice[1].all.n == 44 && twice[1].blinded.n == 40)
    precondition(twice[1].all.rho == rows[1].all.rho)
    precondition(twice[1].all.shift?.used == rows[1].all.shift?.used &&
                 twice[1].all.shift?.insufficient == rows[1].all.shift?.insufficient)
    // A dense calendar with two sessions on every day still rotates 28 dates, not 56 sessions.
    let dense = (0..<28).map { i -> LiftOutcome.Session in
        let performance = LiftOutcome.Performance(top: 100 + Double(i), expected: 100)
        return LiftOutcome.Session(start: date(i), exercises: ["a": performance, "b": performance])
    }
    let denseEntries = (0..<28).map { i in
        CheckIn(day: calendar.startOfDay(for: date(i)), feeling: 2, scores: ["trial": i], blinded: true, recordedAt: date(i))
    }
    let paired = try LiftOutcome.recorded(dense.flatMap { [$0, $0] }, entries: denseEntries, calendar: calendar)[0].all
    precondition(paired.n == 56 && paired.rho == 1 && paired.shift?.used == 15 && paired.shift?.extreme == 0)
    print("Lifting estimates, top sets, history bounds, local check-in pairing and role separation passed.")
}
