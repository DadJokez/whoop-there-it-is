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
    log.record(0, snapshot: snapshot, blinded: false, now: now, calendar: calendar)
    log.record(6, snapshot: snapshot, blinded: false, now: now, calendar: calendar)
    precondition(log.entries.isEmpty)
    log.record(3, snapshot: snapshot, blinded: true, now: now, calendar: calendar)
    log.record(5, snapshot: nil, blinded: false, now: now.addingTimeInterval(3600), calendar: calendar)
    precondition(log.entries == [CheckIn(day: today, feeling: 5, scores: ["morning-v1": 75, "original-21d": 76], blinded: true, recordedAt: now)])
    let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
    log.record(4, snapshot: snapshot, blinded: false, now: tomorrow, calendar: calendar)
    precondition(log.entries.count == 2 && log.entries.last?.morning == nil)
    let result = CheckIns.compare(log.entries, range: 4...5)
    precondition(result.morning == 75 && result.original == 76 && result.count == 1)
    precondition(CheckIns.compare(log.entries, range: 1...2).morning == nil)
    var unpaired = CheckIns()
    let morningOnly = SignalSnapshot(trainingUpdatedAt: now, healthUpdatedAt: now, recovery: nil,
                                     sleepMinutes: nil, sleepDate: nil, training: snapshot.training,
                                     today: snapshot.today)
    unpaired.record(4, snapshot: morningOnly, blinded: false, now: now, calendar: calendar)
    let saved = unpaired.recent(now: now, calendar: calendar)
    precondition(saved.count == 1 && saved[0].morning == 75 && saved[0].original == nil)
    precondition(CheckIns.compare(saved, range: 1...5).count == 0)
    precondition(log.entries.last?.scores.isEmpty == true && log.entries.last?.blinded == false)
    precondition(saved[0].scores == ["morning-v1": 75])
    precondition(!log.shouldHideRecovery(enabled: true, skippedDay: nil, now: now, calendar: calendar))
    let empty = CheckIns()
    precondition(empty.shouldHideRecovery(enabled: true, skippedDay: nil, now: now, calendar: calendar))
    precondition(!empty.shouldHideRecovery(enabled: false, skippedDay: nil, now: now, calendar: calendar))
    precondition(!empty.shouldHideRecovery(enabled: true, skippedDay: today, now: now, calendar: calendar))
    precondition(empty.entries.isEmpty)
    for i in 2...1095 {
        let next = calendar.date(byAdding: .day, value: i, to: today)!
        log.record(1, snapshot: nil, blinded: false, now: next, calendar: calendar)
        if i == 399 {
            precondition(log.entries.count == 400 && log.entries.first?.day == today)
            let recent = log.recent(now: next, calendar: calendar)
            precondition(recent.count == 28 && recent.first?.day == calendar.date(byAdding: .day, value: 372, to: today))
            precondition(recent.last?.day == next)
        }
        if i == 1094 { precondition(log.entries.count == 1095 && log.entries.first?.day == today) }
    }
    precondition(log.entries.count == 1095 && log.entries.first?.day == tomorrow)
    for (i, entry) in log.entries.enumerated() {
        precondition(entry.day == calendar.date(byAdding: .day, value: i + 1, to: today))
    }
    try checkMigration()
    let copy = try JSONDecoder().decode(CheckIns.self, from: JSONEncoder().encode(log))
    precondition(copy == log)
    let data = try JSONEncoder().encode(snapshot)
    let text = String(decoding: data, as: UTF8.self)
    for key in ["rating", "feeling", "entries", "scores", "recordedAt", "blinded", "reportedLoad", "samples", "recorder", "device", "uuid"] {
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

private func checkMigration() throws {
    let fm = FileManager.default
    let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: directory) }
    let old = directory.appendingPathComponent("check-ins-v1.json")
    let new = directory.appendingPathComponent("check-ins-v2.json")
    let fixture = Data(#"{"entries":[{"day":0,"feeling":2,"morning":0,"original":40},{"day":86400,"feeling":4,"original":65}]}"#.utf8)
    // Synthetic Mac-only writes use the protection class available on a locked runner.
    let fixtureWrite: (Data, URL) throws -> Void = { data, url in
        try data.writePrivate(to: url, protection: .completeFileProtectionUntilFirstUserAuthentication)
    }
    try fixtureWrite(fixture, old)
    let failed = CheckInStore(directory: directory) { _, _ in throw CocoaError(.fileWriteNoPermission) }
    do { _ = try failed.load(); preconditionFailure("Unexpected migration success") }
    catch let error as CocoaError { precondition(error.code == .fileWriteNoPermission) }
    let retained = try Data(contentsOf: old)
    precondition(retained == fixture && !fm.fileExists(atPath: new.path))
    let store = CheckInStore(directory: directory, write: fixtureWrite)
    let migrated = try store.load()
    precondition(migrated.entries.count == 2 && !fm.fileExists(atPath: old.path))
    precondition(migrated.entries[0].scores == ["morning-v1": 0, "original-21d": 40])
    precondition(migrated.entries[1].scores == ["original-21d": 65])
    precondition(migrated.entries.map(\.feeling) == [2, 4])
    precondition(migrated.entries.allSatisfy { $0.blinded == nil && $0.day == $0.recordedAt })
    let backup = try new.resourceValues(forKeys: [.isExcludedFromBackupKey])
    precondition(backup.isExcludedFromBackup == true)
    let roundTrip = try store.load()
    precondition(roundTrip == migrated)
    struct Oversized: Encodable { let entries: [CheckIn] }
    let reversed = (0...1095).reversed().map { offset -> CheckIn in
        let day = Date(timeIntervalSinceReferenceDate: Double(offset * 86400))
        return CheckIn(day: day, feeling: 3, scores: [:], blinded: nil, recordedAt: day)
    }
    try fixtureWrite(JSONEncoder().encode(Oversized(entries: reversed)), new)
    let bounded = try store.load()
    precondition(bounded.entries.count == 1095 && bounded.entries == Array(reversed.dropLast().reversed()))

    // A second process can remove the legacy path between the successful write and cleanup.
    try store.deleteAll()
    try fixtureWrite(fixture, old)
    let concurrent = CheckInStore(directory: directory) { data, url in
        try fixtureWrite(data, url)
        try fm.removeItem(at: old)
    }
    let stillVisible = try concurrent.load()
    precondition(stillVisible == migrated && fm.fileExists(atPath: new.path))
    try fixtureWrite(fixture, old)
    let corrupt = Data("corrupt".utf8)
    try fixtureWrite(corrupt, new)
    var visible = migrated
    let issue = visible.refresh { try store.load() }
    precondition(issue == "Couldn’t open saved check-ins. Unlock your iPhone and refresh.")
    let original = try Data(contentsOf: old), damaged = try Data(contentsOf: new)
    precondition(visible == migrated && original == fixture && damaged == corrupt)
    try store.deleteAll()
    precondition(!fm.fileExists(atPath: old.path) && !fm.fileExists(atPath: new.path))
    try store.deleteAll()
    let reset = try store.load()
    precondition(reset.entries.isEmpty)
    print("Check-in migration, retained scores, protected-write failure, damaged v2, notices and deletion passed.")
}
