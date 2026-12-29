import Foundation

// Compare optimized minute coverage against an independent second-by-second reference.
// A fixed seed and whole-second sample times make each failure reproducible.
func checkIntervals() {
    var seed: UInt64 = 175
    func draw(_ limit: Int) -> Int {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return Int((seed >> 16) % UInt64(limit))
    }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/New_York")!
    let now = Date(timeIntervalSince1970: 1_780_365_600)
    let sources = [
        CoverageSource.ultra, .manual, CoverageSource(label: "A", isWatch: false),
        CoverageSource(label: "B", isWatch: false),
    ]
    for _ in 0..<512 {
        let length = 1 + draw(3700)
        let start = now.addingTimeInterval(-Double(length + draw(3600)) - 0.125)
        func date(_ seconds: Int) -> Date { start.addingTimeInterval(Double(seconds)) }
        var active = Array(repeating: true, count: length)
        var pauses = [DateInterval]()
        for _ in 0..<draw(12) {
            let t = draw(length + 120) - 60
            let duration = draw(210) + 1
            pauses.append(DateInterval(start: date(t), duration: Double(duration)))
            for s in t..<(t + duration) where active.indices.contains(s) { active[s] = false }
        }
        let valid = Set(active.indices.filter { active[$0] }.map { $0 / 60 })
        var points: [CoverageSample] = []
        var perMinute = [Int: Set<String>]()
        for _ in 0..<draw(650) {
            let t = draw(length + 60) - 30
            let source = sources[draw(sources.count)]
            points.append(CoverageSample(start: date(t), end: date(t + draw(70)), source: source))
            if active.indices.contains(t) && active[t] && source != .manual {
                perMinute[t / 60, default: []].insert(source.label)
            }
        }
        let record = WorkoutRecord(
            start: start, end: date(length), activity: "Strength", recorder: "A", pauses: pauses)
        let coverage = CoverageMath.report(
            AuditInput(samples: [.pulse: points], workouts: [record]), now: now, calendar: cal
        ).workouts[0].pulse
        precondition(coverage.total == valid.count && coverage.observed == perMinute.count)
        precondition(
            coverage.watch == perMinute.values.filter { $0.contains(CoverageSource.ultra.label) }.count)
        precondition(coverage.sharedBins == perMinute.values.filter { $0.count > 1 }.count)
        precondition(coverage.missing + coverage.outsideWatch + coverage.watch == coverage.total)
        for source in sources {
            precondition(
                coverage.bySource[source.label, default: 0]
                    == perMinute.values.filter { $0.contains(source.label) }.count)
        }
    }
    print(
        "Independent one-second reference matched 512 mixed-sensor scenarios with boundary and pause variations."
    )
    var count = 0
    for zone in [
        "UTC", "America/New_York", "America/Los_Angeles", "Asia/Kathmandu", "Australia/Lord_Howe",
        "Pacific/Auckland",
    ] {
        cal.timeZone = TimeZone(identifier: zone)!
        for (m, d) in [(1, 1), (3, 9), (4, 6), (10, 5), (11, 2), (12, 31)] {
            let day = cal.date(from: DateComponents(year: 2026, month: m, day: d))!
            let start = cal.date(byAdding: .day, value: -1, to: day)!
            let wake = cal.date(bySettingHour: 7, minute: 0, second: 0, of: start)!
            let night = CoverageSample(start: wake.addingTimeInterval(-8 * 3600), end: wake, source: .ultra)
            let workout = WorkoutRecord(
                start: start, end: start.addingTimeInterval(3600), activity: "Yoga", recorder: "W")
            let input = AuditInput(samples: [.sleep: [night]], workouts: [workout])
            let report = CoverageMath.report(input, now: day, calendar: cal)
            precondition(report.days.count == 28 && Set(report.days.map(\.id)).count == 28)
            precondition(report.days.last?.id == start && report.days.last?.sleepMinutes == 480)
            precondition(report.workouts.count == 1 && report.workouts[0].record.start < report.today)
            precondition(report.workouts[0].pulse.total == 60)
            let snapshot = SignalSnapshot.preview(now: day.addingTimeInterval(-1))
            precondition(snapshot.currentTraining(asOf: day, calendar: cal) == nil)
            count += 1
        }
    }
    print("Six local calendars passed", count, "wake-date, year-end, rollover and DST scenarios.")
}
