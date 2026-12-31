import Foundation

@main
struct Check {
    static func main() async throws {
        let iso = ISO8601DateFormatter()
        func time(_ text: String) -> Date { iso.date(from: text)! }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let now = time("2026-12-28T18:00:00Z")
        checkCoverage(now: now, calendar: calendar)
        try checkFlow(now: now, calendar: calendar)
        checkIntervals()
        checkMorning(now: now, calendar: calendar)
        checkNightSummaries(now: now, calendar: calendar)
        try await checkReplay(now: now, calendar: calendar)
        try checkReliability(now: now, calendar: calendar)
        try checkMorningV2(now: now, calendar: calendar)
        try checkNightFlags(now: now, calendar: calendar)
        checkActivity(now: now, calendar: calendar)
        try checkCardio(now: now, calendar: calendar)
        try checkDayLoad(now: now, calendar: calendar)
        checkRatedWeek()
        checkActivityIntervals(calendar: calendar)
        try checkCheckIns(now: now, calendar: calendar)
        try checkAssociations(calendar: calendar)
        try checkHevyLog(now: now, calendar: calendar)
        try checkWeeklySets()
        try checkLiftOutcome(now: now, calendar: calendar)
        let today = calendar.startOfDay(for: now)
        let history = (1...21).map {
            RecoveryDay(date: calendar.date(byAdding: .day, value: -$0, to: today)!,
                        overnightHRV: 50, dailyHRV: 40, restingHeartRate: 60)
        }
        let neutral = RecoveryDay(date: today, overnightHRV: 50, dailyHRV: 100, restingHeartRate: 60)
        let favorable = RecoveryDay(date: today, overnightHRV: nil, dailyHRV: 48, restingHeartRate: 57)
        let missing = RecoveryDay(date: today, overnightHRV: nil, dailyHRV: nil, restingHeartRate: 60)
        precondition(RecoveryMath.reading(days: [neutral] + history, now: now, calendar: calendar)?.score == 50)
        precondition(RecoveryMath.reading(days: [favorable] + history, now: now, calendar: calendar)!.score! > 50)
        precondition(RecoveryMath.reading(days: [missing] + history, now: now, calendar: calendar)?.score == nil)
        precondition(RecoveryMath.reading(days: [neutral] + history.prefix(5), now: now, calendar: calendar)?.score == nil)
        precondition(RecoveryMath.reading(days: history, now: now, calendar: calendar) == nil)

        let breakdown = RecoveryMath.assessment(days: [favorable] + history, now: now, calendar: calendar)!
        precondition(!breakdown.overnight && breakdown.hrvDays == 21 && breakdown.heartDays == 21)
        precondition(abs(breakdown.hrvPoints! - 15 * log(1.2) / 0.08) < 0.0001)
        precondition(breakdown.heartPoints == 15 && breakdown.reading.score == 99)
        let switchDay = RecoveryDay(date: today, overnightHRV: 50, dailyHRV: 48, restingHeartRate: 60)
        for n in [13, 14] {
            let limited = history.enumerated().map { i, d in
                RecoveryDay(date: d.date, overnightHRV: i < n ? 50 : nil, dailyHRV: 40, restingHeartRate: 60)
            }
            let detail = RecoveryMath.assessment(days: [switchDay] + limited, now: now, calendar: calendar)!
            precondition(detail.overnight == (n == 14) && detail.reading.score == (n == 14 ? 50 : 84))
        }

        let spans = [
            DateInterval(start: time("2026-12-28T04:00:00Z"), duration: 7 * 3600),
            DateInterval(start: time("2026-12-28T04:30:00Z"), duration: 1200),
            DateInterval(start: time("2026-12-28T16:00:00Z"), duration: 1800)
        ]
        precondition(SleepWindows(asleep: spans, awake: [], calendar: calendar).main[today]?.map(\.duration) == [7 * 3600])

        let csv = #"""
        title,start_time,end_time,description,exercise_title,set_type,weight_kg,reps,duration_seconds
        "Upper, ""Heavy""",2026-12-28T14:00:00Z,2026-12-28T15:00:00Z,"multi
        line",Bench Press,warmup,30,10,
        "Upper, ""Heavy""",2026-12-28T14:00:00Z,2026-12-28T15:00:00Z,,Bench Press,normal,70,8,
        "Upper, ""Heavy""",2026-12-28T14:00:00Z,2026-12-28T15:00:00Z,,Pull Up,normal,,7,
        Cardio,2026-12-28T15:00:00Z,2026-12-28T15:20:00Z,,Rowing Machine,normal,,10,1200
        """#
        let hevy = try HevyCSV.decode(Data(csv.replacingOccurrences(of: "\n", with: "\r\n").utf8))
        precondition(hevy.count == 1 && hevy[0].title == "Upper, \"Heavy\"")
        precondition(hevy[0].workingSets == 2 && hevy[0].loadedSets == 1)
        precondition(abs(hevy[0].volumePounds - 1234.5886682) < 0.01)

        let csvPounds = """
        title,start_time,end_time,exercise_title,set_type,weight_lbs,reps
        Day,"28 Dec 2026, 09:00","28 Dec 2026, 10:00",Bench Press,normal,135,5
        """
        let converted = try HevyCSV.decode(Data(csvPounds.utf8))
        precondition(converted.first?.volumePounds == 675)
        precondition((try? HevyCSV.decode(Data((csv + "\n\"unfinished").utf8))) == nil)

        let health = TrainingSession(title: "Strength Training", start: time("2026-12-28T14:03:00Z"),
                                     end: time("2026-12-28T15:01:00Z"))
        let rower = TrainingSession(title: "Rowing", start: time("2026-12-28T16:00:00Z"),
                                    end: time("2026-12-28T16:20:00Z"))
        let rollup = TrainingMath.rollup(lifts: [health], rowing: [rower, rower], hevy: hevy,
                                         importDate: now, now: now, calendar: calendar).totals
        precondition(rollup.liftCount == 1 && rollup.workingSets == 2 && rollup.rowingMinutes == 20)
        precondition(rollup.lastLift?.title == hevy[0].title)
        let fallback = TrainingMath.rollup(lifts: [health], rowing: nil, hevy: [],
                                           importDate: nil, now: now, calendar: calendar).totals
        precondition(fallback.liftCount == 1 && fallback.workingSets == nil && fallback.rowingMinutes == nil)
        print("Recovery, sleep, Hevy import, and workout deduplication checks passed.")
    }
}
