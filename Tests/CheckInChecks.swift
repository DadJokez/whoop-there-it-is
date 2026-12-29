import Foundation

func checkCheckIns(now: Date, calendar: Calendar) throws {
    let today = calendar.startOfDay(for: now)
    let snapshot = SignalSnapshot.preview(now: now, calendar: calendar)
    let sample = ScoreExample.shared
    precondition(sample.morning.score == snapshot.today?.recovery && sample.morning.minutes == snapshot.sleepMinutes)
    precondition(sample.activity.watchMinutes == snapshot.today?.watchMinutes)
    precondition(sample.activity.recordedMinutes == snapshot.today?.recordedMinutes)
    precondition(sample.activity.reportedLoad == 556 && sample.activity.sessions.last?.workout.rating == 8)
    var log = CheckIns()
    log.record(0, snapshot: snapshot, now: now, calendar: calendar)
    log.record(6, snapshot: snapshot, now: now, calendar: calendar)
    precondition(log.entries.isEmpty)
    log.record(3, snapshot: snapshot, now: now, calendar: calendar)
    log.record(5, snapshot: nil, now: now, calendar: calendar)
    precondition(log.entries == [CheckIn(day: today, feeling: 5, morning: 75, original: 76)])
    let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
    log.record(4, snapshot: snapshot, now: tomorrow, calendar: calendar)
    precondition(log.entries.count == 2 && log.entries.last?.morning == nil)
    let result = CheckIns.compare(log.entries, range: 4...5)
    precondition(result.morning == 75 && result.original == 76 && result.count == 1)
    precondition(CheckIns.compare(log.entries, range: 1...2).morning == nil)
    var unpaired = CheckIns()
    let morningOnly = SignalSnapshot(trainingUpdatedAt: now, healthUpdatedAt: now, recovery: nil,
                                     sleepMinutes: nil, sleepDate: nil, training: snapshot.training,
                                     today: snapshot.today)
    unpaired.record(4, snapshot: morningOnly, now: now, calendar: calendar)
    let saved = unpaired.recent(now: now, calendar: calendar)
    precondition(saved.count == 1 && saved[0].morning == 75 && saved[0].original == nil)
    precondition(CheckIns.compare(saved, range: 1...5).count == 0)
    for i in 2...28 {
        let next = calendar.date(byAdding: .day, value: i, to: today)!
        log.record(1, snapshot: nil, now: next, calendar: calendar)
    }
    precondition(log.entries.count == 28 && log.entries.first?.day == tomorrow)
    let copy = try JSONDecoder().decode(CheckIns.self, from: JSONEncoder().encode(log))
    precondition(copy == log)
    let data = try JSONEncoder().encode(snapshot)
    let text = String(decoding: data, as: UTF8.self)
    for key in ["rating", "feeling", "entries", "reportedLoad", "samples", "recorder", "device", "uuid"] {
        precondition(!text.contains(key))
    }
    var legacy = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    legacy.removeValue(forKey: "today")
    let old = try JSONDecoder().decode(SignalSnapshot.self, from: JSONSerialization.data(withJSONObject: legacy))
    precondition(old.today == nil && old.recovery == snapshot.recovery)
    precondition(snapshot.currentDay(asOf: now, calendar: calendar)?.recovery == 75)
    precondition(snapshot.currentDay(asOf: now.addingTimeInterval(-1), calendar: calendar) == nil)
    precondition(snapshot.currentDay(asOf: tomorrow, calendar: calendar) == nil)
    var shifted = calendar
    shifted.timeZone = TimeZone(secondsFromGMT: 7200)!
    precondition(snapshot.currentDay(asOf: now, calendar: shifted) == nil)
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    // Match SnapshotStore's actual protection class. The Mac can be locked during CI.
    try data.writePrivate(to: file, protection: .completeFileProtectionUntilFirstUserAuthentication)
    let backup = try file.resourceValues(forKeys: [.isExcludedFromBackupKey])
    precondition(backup.isExcludedFromBackup == true)
    print("Check-in edits, missed dates, matched comparisons, private storage and old widget files passed.")
}
