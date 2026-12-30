import Foundation

func checkWeeklySets() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let now = ISO8601DateFormatter().date(from: "2026-03-11T16:00:00Z")!
    let today = calendar.startOfDay(for: now)
    func day(_ daysAgo: Int) -> Date { calendar.date(byAdding: .day, value: -daysAgo, to: today)! }
    func set(_ type: HevySetType = .normal, _ rpe: Double? = nil, reps: Int = 5) -> HevySet {
        HevySet(index: 1, type: type, reps: reps, pounds: nil, rpe: rpe)
    }
    func workout(_ date: Date, _ title: String, _ sets: [HevySet]) -> HevyWorkout {
        HevyWorkout(title: "Day", start: date, end: date.addingTimeInterval(600),
                    exercises: [.init(title: title, sets: sets)])
    }
    let table = ExerciseMuscles.table
    precondition(table.count >= 150 && Muscle.allCases.count == 17)
    precondition(Set(table.values.map(\.primary)) == Set(Muscle.allCases))
    for (title, mapping) in table {
        precondition(title == ExerciseMuscles.normalized(title))
        precondition(!mapping.secondary.contains(mapping.primary) && Set(mapping.secondary).count == mapping.secondary.count)
    }
    precondition(ExerciseMuscles.normalized("  BENCH \t Press  (Barbell)\n") == "bench press (barbell)")
    precondition(ExerciseMuscles.lookup("Bench  PRESS (barbell)", overrides: [:])?.primary == .chest)
    precondition(ExerciseMuscles.lookup("SQUAT (Barbell)", overrides: [:])?.primary == .quadriceps)
    precondition(ExerciseMuscles.lookup("Lat Pulldown (Cable)", overrides: [:])?.secondary == [.biceps])
    let bench = workout(day(0), "  Bench   PRESS ", [set(.warmup), set(), set(), set()])
    let pull = workout(day(1), "Lat Pulldown", [set(), set(), set(), set(.dropset)])
    let worked = WeeklySets(workouts: [pull, bench], latestHealthLift: nil, overrides: [:], now: now, calendar: calendar)!
    let totals = Dictionary(uniqueKeysWithValues: worked.rows.map { ($0.label, $0.current.total) })
    precondition(totals == ["Chest": 3, "Triceps": 1.5, "Shoulders": 1.5, "Lats": 3, "Biceps": 1.5])
    precondition(!worked.hasComparison && worked.rows.allSatisfy { $0.average == nil })
    let custom = workout(day(1), "Unknown   Press", [set(.failure, 5), set(.normal, 7), set(.other, 6.5), set(),
                                                      set(.warmup, 10), set(.dropset, 10), set(.normal, 10, reps: 0)])
    let unassigned = WeeklySets(workouts: [custom], latestHealthLift: nil, overrides: [:], now: now, calendar: calendar)!
    precondition(unassigned.rows.count == 1 && unassigned.rows[0].label == "Unassigned" && unassigned.rows[0].current.total == 4)
    precondition(unassigned.rows[0].current == WeeklySets.Count(close: 2, notClose: 1, unrated: 1))
    precondition(unassigned.titles["unknown press"] == "Unknown   Press" && WeeklySets.closeThreshold == 7)
    let mapped = WeeklySets(workouts: [custom, bench], latestHealthLift: nil,
                            overrides: ["unknown press": .glutes, "bench press": .traps], now: now, calendar: calendar)!
    precondition(mapped.rows.map(\.muscle) == [.glutes, .traps] && mapped.rows[0].current == unassigned.rows[0].current)
    let exercise = workout(day(0), "Bench Press", custom.exercises[0].sets)
    let weighted = WeeklySets(workouts: [exercise], latestHealthLift: nil, overrides: [:], now: now, calendar: calendar)!
    precondition(weighted.rows.first { $0.muscle == .shoulders }!.current == .init(close: 1, notClose: 0.5, unrated: 0.5))

    // March 8 skips an hour. The first midnight is 143 hours before today, not 144.
    precondition(today.timeIntervalSince(day(6)) == 143 * 3600)
    func block(_ date: Date, _ count: Int) -> HevyWorkout {
        workout(date, "Bench Press", Array(repeating: set(), count: count))
    }
    let blocks = [block(day(6), 2), block(day(6).addingTimeInterval(-1), 1), block(day(14), 2),
                  block(day(21), 3), block(day(34), 4), block(day(34).addingTimeInterval(-1), 100),
                  block(now.addingTimeInterval(-30), 80)]
    let week = WeeklySets(workouts: blocks, latestHealthLift: day(6), overrides: [:], now: now, calendar: calendar)!
    precondition(!week.stale && week.hasComparison && week.newest == day(6))
    precondition(week.rows[0].current.total == 2 && week.rows[0].average == 2.5 && week.rows[1].average == 1.25)
    let partial = WeeklySets(workouts: [bench, block(day(33), 30)], latestHealthLift: nil, overrides: [:],
                             now: now, calendar: calendar)!
    precondition(!partial.hasComparison && partial.rows[0].average == nil)
    let old = WeeklySets(workouts: [block(day(10), 2), block(day(16), 3)], latestHealthLift: day(9),
                         overrides: [:], now: now, calendar: calendar)!
    precondition(old.stale && old.newest == day(10) && old.rows.first?.current.total == 5)
    precondition(WeeklySets(workouts: [], latestHealthLift: nil, overrides: [:], now: now, calendar: calendar) == nil)

    // A dropset still contributes to the existing Hevy totals, but extends the previous muscle set.
    let csv = """
    title,start_time,end_time,exercise_title,set_type,weight_lb,reps,rpe
    Lift,2026-03-11T13:00:00Z,2026-03-11T14:00:00Z,Bench Press,normal,40,5,7
    Lift,2026-03-11T13:00:00Z,2026-03-11T14:00:00Z,Bench Press,dropset,20,5,8
    """
    let log = try HevyCSV.decodeLog(Data(csv.utf8), importedAt: now)
    let imported = WeeklySets(workouts: log.workouts, latestHealthLift: nil, overrides: [:], now: now, calendar: calendar)!
    precondition(imported.rows.first { $0.muscle == .chest }?.current == .init(close: 1))
    let summary = TrainingMath.rollup(lifts: nil, rowing: nil, hevy: HevyLibrary(log: log).sessions,
                                      importDate: now, now: now, calendar: calendar).totals
    precondition(summary.workingSets == 2 && summary.volumePounds == 300)
    let snapshot = SignalSnapshot(trainingUpdatedAt: now, healthUpdatedAt: nil, recovery: nil,
                                  sleepMinutes: nil, sleepDate: nil, training: summary)
    let payload = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self)
    precondition(["Bench Press", "dropset", "rpe", "muscle", "exercise"].allSatisfy { !payload.contains($0) })

    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("muscle-tests-\(ProcessInfo.processInfo.processIdentifier)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = MuscleStore(directory: directory)
    let empty = try store.load()
    precondition(empty.isEmpty)
    try store.save(["unknown press": .glutes]) { try $0.writePrivate(to: $1, protection: .completeFileProtectionUntilFirstUserAuthentication) }
    let saved = try store.load()
    let resources = try store.file.resourceValues(forKeys: [.isExcludedFromBackupKey])
    precondition(resources.isExcludedFromBackup == true && saved == ["unknown press": .glutes])
    print("Weekly fractional sets, assignment overrides, effort, staleness and DST boundaries passed.")
}
