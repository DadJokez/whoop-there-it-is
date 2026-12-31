import Foundation

func checkHevyLog(now: Date, calendar: Calendar) throws {
    let header = "title,start_time,end_time,exercise_title,set_type,weight_kg,reps,rpe,set_index"
    let prefix = "Lift,2026-12-28T13:00:00Z,2026-12-28T14:00:00Z,"
    func csv(_ rows: [String]) -> Data {
        Data(([header] + rows.map { prefix + $0 }).joined(separator: "\n").utf8)
    }
    let data = csv(["Press,normal,10,5,8,4", "Press,warmup,30,8,8.5,0", "Press,failure,,6,,2",
                    "Press,dropset,5,6,abc,3", "Press,cluster,10,1,11,6", "Press,normal,0,10,0,7",
                    "Pull Up,normal,,5,1,", "Pull Up,normal,,2,10,", "Pull Up,warm_up,,1,NaN,",
                    "Pull Up,warm-up,,1,inf,", "Pull Up,warmup,,bad,8,1"])
    let log = try HevyCSV.decodeLog(data, importedAt: now)
    let workout = log.workouts[0]
    precondition(log.workouts.count == 1 && log.importedAt == now && log.ignoredRPE == 5)
    precondition(workout.exercises.map(\.title) == ["Press", "Pull Up"])
    let sets = workout.exercises[0].sets
    precondition(sets.map(\.index) == [4, 0, 2, 3, 6, 7])
    precondition(sets.map(\.type) == [.normal, .warmup, .failure, .dropset, .other, .normal])
    precondition(sets.map(\.rpe) == [8, 8.5, nil, nil, nil, nil])
    precondition(sets[0].reps == 5 && abs(sets[0].pounds! - 22.046226218) < 1e-9)
    precondition(sets[2].pounds == nil && sets[5].pounds == nil)
    let pull = workout.exercises[1].sets
    precondition(pull.map(\.index) == [0, 1, 2, 3] && pull.map(\.rpe) == [1, 10, nil, nil])
    precondition(pull.map(\.type) == [.normal, .normal, .warmup, .warmup])
    let session = workout.session
    precondition(session.workingSets == 7 && session.loadedSets == 3)
    precondition(abs(session.volumePounds - 198.416035962) < 1e-8)
    let classic = try HevyCSV.decode(data)
    precondition(classic == [session])
    let oldText = """
    title,start_time,end_time,exercise_title,set_type,weight_lb,reps
    Lift,2026-12-28T13:00:00Z,2026-12-28T14:00:00Z,Press,normal,40,5
    Lift,2026-12-28T13:00:00Z,2026-12-28T14:00:00Z,Pull Up,normal,,9
    Lift,2026-12-28T13:00:00Z,2026-12-28T14:00:00Z,Press,normal,30,6
    """
    let previous = try HevyCSV.decodeLog(Data(oldText.utf8), importedAt: now)
    precondition(previous.ignoredRPE == 0 && previous.workouts[0].exercises[0].sets.map(\.index) == [0, 1])
    precondition(previous.workouts[0].exercises[0].sets.allSatisfy { $0.rpe == nil })
    precondition(previous.workouts[0].session.volumePounds == 380 && previous.workouts[0].session.workingSets == 3)
    let names = ["Rowing", "Rowing Machine", "Row Erg", "RowErg", "Rower", "Indoor Rowing"]
    let rowing = try HevyCSV.decodeLog(csv(names.map { "\($0),normal,20,3,6,0" } +
                                            ["Seated Rowing (Cable),normal,15,2,4,0"]), importedAt: now)
    precondition(rowing.workouts[0].exercises.map(\.title) == ["Seated Rowing (Cable)"])
    for row in ["Press,warmup,11,4,,", "Press,normal,3,0,,", "Press,normal,,bad,,", "Press,normal,5,-1,,"] {
        precondition((try? HevyCSV.decodeLog(csv([row]), importedAt: now)) == nil)
    }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("lift-synthetic-hevy-\(ProcessInfo.processInfo.processIdentifier)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = HevyStore(directory: directory)
    precondition(store.file.lastPathComponent == "hevy-log-v2.json" && store.summary.lastPathComponent == "hevy-summary-v1.json")
    let initially = try store.load()
    precondition(initially == nil)
    func write(_ data: Data, _ url: URL) throws {
        try data.writePrivate(to: url, protection: .completeFileProtectionUntilFirstUserAuthentication)
    }
    struct V1: Encodable { let sessions: [HevySession]; let importedAt: Date }
    let old = V1(sessions: [session], importedAt: now)
    try write(JSONEncoder().encode(old), store.summary)
    let legacy = try store.load()!
    precondition(legacy.sessions == [session] && legacy.importedAt == now && legacy.log == nil)
    precondition(legacy.detail == "Re-import for exercise detail")
    let totals = TrainingMath.rollup(lifts: nil, rowing: nil, hevy: legacy.sessions, importDate: legacy.importedAt,
                                     now: now, calendar: calendar).totals
    precondition(totals.liftCount == 1 && totals.workingSets == 7 && totals.loadedSets == 3 &&
                 abs(totals.volumePounds! - 198.416035962) < 1e-8 && totals.lastHevyImport == now)
    do {
        try store.replace(log) { _, _ in throw CocoaError(.fileWriteNoPermission) }
        preconditionFailure("Write failure ignored")
    } catch CocoaError.fileWriteNoPermission {}
    let preserved = try store.load()
    precondition(preserved?.sessions == [session] && !FileManager.default.fileExists(atPath: store.file.path))
    try store.replace(log, write: write)
    let current = try store.load()!
    precondition(current.log == log && current.detail == "Ignored RPE cells · 5" && current.sessions == [session])
    let keys = try store.file.resourceValues(forKeys: [.isExcludedFromBackupKey])
    precondition(keys.isExcludedFromBackup == true && !FileManager.default.fileExists(atPath: store.summary.path))
    try store.replace(previous, write: write)
    let replaced = try store.load()!
    precondition(replaced.log == previous && replaced.sessions.count == 1 && replaced.sessions[0].workingSets == 3)
    try write(JSONEncoder().encode(old), store.summary)
    try write(Data("broken".utf8), store.file)
    do {
        _ = try store.load()
        preconditionFailure("Fell back to a stale library after a damaged log")
    } catch is DecodingError {}
    print("Hevy v2 details, optional RPE, legacy totals, backup exclusion and safe replacement passed.")
}
