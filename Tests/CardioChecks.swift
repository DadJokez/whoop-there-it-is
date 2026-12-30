import Foundation

func checkCardio(now: Date, calendar: Calendar) throws {
    let today = calendar.startOfDay(for: now)
    func day(_ n: Int) -> Date { calendar.date(byAdding: .day, value: -n, to: today)! }
    func workout(_ start: Date, _ seconds: Double, _ pauses: [DateInterval] = [], _ source: CoverageSource = .ultra) -> TimedWorkout {
        TimedWorkout(workout: WorkoutRecord(start: start, end: start.addingTimeInterval(seconds),
                                          activity: "Strength", recorder: "Watch", pauses: pauses), source: source)
    }
    func sample(_ date: Date, _ seconds: Double, _ bpm: Double, _ source: CoverageSource = .ultra) -> VitalSample {
        let t = date.addingTimeInterval(seconds)
        return VitalSample(observation: CoverageSample(start: t, end: t, source: source), value: bpm)
    }
    let anchor = CardioLoad.Anchor.select(observed: 180, age: nil)!
    precondition(anchor.source == .observed && anchor.value == 180)
    precondition(CardioLoad.Anchor.select(observed: nil, age: nil) == nil)
    precondition(CardioLoad.Anchor.select(observed: nil, age: 40) == .init(value: 180, source: .predicted))
    precondition(CardioLoad.Anchor.select(observed: 179, age: 40)?.source == .predicted)
    precondition(CardioLoad.Anchor.select(observed: 181, age: 40) == .init(value: 181, source: .observed))
    precondition(CardioLoad.Anchor.select(observed: nil, age: 31)?.value == 186.3)
    precondition(CardioLoad.Anchor.select(observed: 180, age: 40) == anchor)
    let missing = CardioLoad.Total([], anchor: nil)
    precondition(missing.value == nil && missing.reason == "No intensity anchor yet")
    precondition(CardioLoad.Total([], anchor: anchor).reason == "No Watch workout recorded")
    for (index, bpm) in [90.0, 108, 126, 144, 162].enumerated() {
        precondition(CardioLoad.weight(bpm: bpm, maximum: 180) == index + 1)
        precondition(CardioLoad.weight(bpm: bpm - 0.01, maximum: 180) == index)
    }
    // 149.04 / 186.3 rounds just below 0.8 in binary floating point.
    for (index, bpm) in [93.15, 111.78, 130.41, 149.04, 167.67].enumerated() {
        precondition(CardioLoad.weight(bpm: bpm, maximum: 186.3) == index + 1)
        precondition(CardioLoad.weight(bpm: bpm - 0.001, maximum: 186.3) == index)
    }
    let bins = Array(repeating: 117.0, count: 10) + Array(repeating: 153.0, count: 5) + [85, 85, 85]
    let points = bins.enumerated().map { sample(today, Double($0.offset * 60), $0.element) }
    let row = workout(today, 1200)
    let session = CardioLoad.Session(row, pulse: points, now: now)!
    let result = session.measure(using: anchor)
    precondition(result.load == 40 && result.coveredMinutes == 18 && result.activeMinutes == 20 && !result.partial)
    precondition(result.coveredMinutes / result.activeMinutes == 0.9)
    let limited = CardioLoad.Session(row, pulse: Array(points.prefix(15)), now: now)!.measure(using: anchor)
    precondition(limited.partial && limited.coveredMinutes == 15 && limited.coverageLabel.hasSuffix("partial · lower bound"))
    let boundary = CardioLoad.Session(row, pulse: Array(points.prefix(16)), now: now)!.measure(using: anchor)
    precondition(!boundary.partial && boundary.coveredMinutes == 16)
    let blank = CardioLoad.Session(row, pulse: [], now: now)!
    let unknown = CardioLoad.Total([blank], anchor: anchor)
    precondition(unknown.measurement == .init(load: 0, coveredMinutes: 0, activeMinutes: 20))
    precondition(unknown.measurement?.partial == true && unknown.value == nil && unknown.reason == "No visible workout pulse")
    let easy = CardioLoad.Session(row, pulse: [sample(today, 20, 85)], now: now)!
    let measuredZero = CardioLoad.Total([easy], anchor: anchor)
    precondition(measuredZero.value?.load == 0 && measuredZero.value?.coveredMinutes == 1 && measuredZero.reason == nil)
    let paused = workout(today, 150, [.init(start: today.addingTimeInterval(30), duration: 60)])
    let samples = [sample(today, 0, 90), sample(today, 5, 108), sample(today, 10, 180), sample(today, 45, 180),
                   sample(today, 90, 144), sample(today, 120, 162), sample(today, 150, 200)]
    let split = CardioLoad.Session(paused, pulse: samples, now: now)!
    precondition(split.bins.map(\.seconds) == [30, 30, 30] && split.bins.map(\.median) == [108, 144, 162])
    let partial = split.measure(using: anchor)
    precondition(partial.activeMinutes == 1.5 && partial.coveredMinutes == 1.5 && partial.load == 5.5)
    let following = CardioLoad.Session(workout(today.addingTimeInterval(1200), 30),
                                       pulse: [sample(today, 1200, 162)], now: now)!
    let both = CardioLoad.Total([session, following], anchor: anchor)
    precondition(both.value?.load == 42.5 && both.value?.coveredMinutes == 18.5 && both.reason == nil)
    let overlap = CardioLoad.Total([session, split], anchor: anchor)
    precondition(overlap.value == nil && overlap.reason == "Overlapping Watch workouts")
    precondition(CardioLoad.Session(workout(today, 1200, [], .manual), pulse: points, now: now) == nil)
    precondition(CardioLoad.Session(workout(now, 3), pulse: [], now: now) == nil)
    let midnight = CardioLoad.Session(workout(today.addingTimeInterval(-60), 90), pulse: points, now: now,
                                      window: .init(start: today, end: now))!
    precondition(midnight.measure(using: anchor).load == 1 && midnight.measure(using: anchor).activeMinutes == 0.5)

    func historical(_ date: Date, _ duration: Double, _ n: Int, _ base: Double) -> CardioLoad.Session {
        let readings = [sample(date, 0, base - 10), sample(date, 20, base), sample(date, 30, base + 80)]
        return CardioLoad.Session(workout(date, duration), pulse: Array(readings.prefix(n)) +
                                  [readings[0], sample(date, 5, 220, .manual)], now: now)!
    }
    let from = calendar.date(byAdding: .day, value: -365, to: now)!
    let peak = historical(from, 600, 3, 184)
    let invalid = [historical(from.addingTimeInterval(-1), 600, 3, 200), historical(day(2), 599, 3, 210),
                   historical(day(1), 601, 2, 202)]
    precondition(CardioLoad.observed(invalid, now: now, calendar: calendar) == nil)
    precondition(CardioLoad.observed(invalid + [peak, historical(day(3), 610, 3, 180)], now: now, calendar: calendar) == 184)
    let pausedLong = workout(today, 720, [.init(start: today.addingTimeInterval(120), duration: 180)])
    precondition(CardioLoad.Session(pausedLong, pulse: samples, now: now)!.peak == nil)
    let cache = CardioLoad.Observation(value: 184, computed: day(30))
    precondition(!cache.needsRefresh(now: today, todayPeak: 184, calendar: calendar))
    precondition(cache.needsRefresh(now: today, todayPeak: 185, calendar: calendar))
    precondition(cache.needsRefresh(now: today.addingTimeInterval(1), todayPeak: nil, calendar: calendar))
    precondition(CardioLoad.Observation(value: nil, computed: today).needsRefresh(now: now, todayPeak: 90, calendar: calendar))

    func score(_ load: Double) -> CardioLoad.Day { .init(load: load, coveredMinutes: 20, activeMinutes: 20) }
    var history = [today: score(99), day(1): score(10), day(2): score(20), day(3): score(40),
                   day(4): score(80), day(5): score(0), day(29): score(100)]
    let sparse = CardioLoad.Report(today: [session], anchor: anchor, history: history, now: now, calendar: calendar)
    precondition(sparse.usual == nil && sparse.percentile == nil)
    history[day(28)] = score(30)
    let report = CardioLoad.Report(today: [session], anchor: anchor, history: history, now: now, calendar: calendar)
    precondition(report.usual == 30 && report.percentile == 70 && report.sessions[0].day == result)
    let unanswered = CardioLoad.Report(today: [blank], anchor: anchor, history: history, now: now, calendar: calendar)
    precondition(unanswered.percentile == nil && unanswered.sessions[0].day == unknown.measurement)
    let removed = CardioLoad.replacing(history, since: day(2), with: [:], anchor: anchor)
    precondition(removed[today] == nil && removed[day(1)] == nil && removed[day(2)] == nil && removed[day(3)] == score(40))

    // Freeze both accepted widget envelopes. Cardio values stay in the app.
    let snapshot = SignalSnapshot.preview(now: now, calendar: calendar)
    let encoded = try JSONEncoder().encode(snapshot)
    var envelope = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    precondition(Set(envelope.keys) == ["trainingUpdatedAt", "healthUpdatedAt", "recovery", "sleepMinutes",
                                      "sleepDate", "training", "today"])
    let current = envelope.removeValue(forKey: "today") as! [String: Any]
    precondition(Set(current.keys) == ["day", "recovery", "watchMinutes", "recordedMinutes", "partial", "hideRecovery"])
    let old = try JSONDecoder().decode(SignalSnapshot.self, from: JSONSerialization.data(withJSONObject: envelope))
    precondition(old.today == nil && old.training == snapshot.training && old.recovery == snapshot.recovery)
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("cardio-checks-\(ProcessInfo.processInfo.processIdentifier)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = CardioStore(directory: directory)
    let noHistory = try store.history(now: now, calendar: calendar)
    let noAnchor = try store.observation()
    precondition(noHistory == nil && noAnchor == nil)
    func write(_ data: Data, _ url: URL) throws {
        try data.writePrivate(to: url, protection: .completeFileProtectionUntilFirstUserAuthentication)
    }
    let long = Dictionary(uniqueKeysWithValues: (-1...120).map { (day($0), score(Double($0 + 1))) })
    try store.save(history: long, now: now, calendar: calendar, write: write)
    try store.save(cache, write: write)
    let back = try store.history(now: now, calendar: calendar)!
    let restored = try store.observation()
    precondition(back.count == 90 && back[today] == score(1) && back[day(89)] == score(90))
    precondition(back[day(90)] == nil && back[day(-1)] == nil && restored == cache)
    precondition(store.anchorURL.lastPathComponent == "load-anchor-v1.json" && store.historyURL.lastPathComponent == "load-history-v1.json")
    for url in [store.anchorURL, store.historyURL] {
        let values = try url.resourceValues(forKeys: [.isExcludedFromBackupKey])
        precondition(values.isExcludedFromBackup == true)
    }
    let object = try JSONSerialization.jsonObject(with: Data(contentsOf: store.anchorURL)) as! [String: Any]
    precondition(Set(object.keys) == ["computed", "value"])
    let stored = try JSONSerialization.jsonObject(with: Data(contentsOf: store.historyURL)) as! [String: [String: Any]]
    precondition(stored.count == 90 && Set(stored["2026-12-28"]!.keys) == ["load", "coveredMinutes", "activeMinutes", "partial"])
    print("Cardio bins, anchor selection and expiry, active-time coverage, overlap and protected history passed.")
}
