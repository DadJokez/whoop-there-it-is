import Foundation

func checkRatedWeek() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let now = ISO8601DateFormatter().date(from: "2026-03-11T16:00:00Z")!
    let today = calendar.startOfDay(for: now)
    func day(_ n: Int) -> Date { calendar.date(byAdding: .day, value: -n, to: today)! }
    func session(_ daysAgo: Int, _ minutes: Double, _ rating: Double?, offset: Double = 10 * 3600) -> WorkoutRecord {
        let end = day(daysAgo).addingTimeInterval(offset)
        return WorkoutRecord(start: end.addingTimeInterval(-minutes * 60), end: end, activity: "Rowing",
                             recorder: "Watch", ratings: rating.map { [$0] } ?? [])
    }
    func report(_ records: [WorkoutRecord]) -> RatedWeek {
        RatedWeek(workouts: records, now: now, calendar: calendar)
    }
    precondition(RatedWeek.start(now: now, calendar: calendar) == day(34))
    precondition(today.timeIntervalSince(day(6)) == 143 * 3600)
    var paused = session(0, 25, 8)
    paused.pauses = [.init(start: paused.start, duration: 5 * 60)]
    let crossing = session(6, 30, 6, offset: 5 * 60)
    var conflict = session(4, 10, 10)
    conflict.ratings = [4, 10]
    var preferred = session(5, 20, 9)
    preferred.ratings = [3, 9]
    preferred.preferredRatings = [3]
    var estimated = session(3, 20, nil)
    estimated.estimates = [8]
    let current = [paused, crossing, conflict, preferred, estimated, session(1, 10, 5),
                   session(1, 10, 5, offset: 14 * 3600), session(2, 10, 5), session(3, 10, 5, offset: 15 * 3600),
                   session(4, 10, 5, offset: 15 * 3600), session(5, 10, 5, offset: 15 * 3600)]
    let prior = [session(7, 10, 7), session(14, 20, 5), session(22, 30, 8), session(34, 40, 4), session(18, 12, nil)]
    let week = report(current + prior + [session(35, 90, 10), session(0, 90, 10, offset: 19 * 3600)])
    // 160 paused + 180 across midnight + 60 edited + 6 x 50. Previous (70+100+240+160)/4.
    precondition(week.thisWeek.total == 700 && week.typicalWeek.total == 142.5)
    precondition(week.thisWeek.coverage == "9 of 11 workouts rated" && week.thisWeek.qualifier == "rated workouts only")
    precondition(week.typicalWeek.coverage == "4 of 5 workouts rated" && week.typicalWeek.qualifier == "rated workouts only")
    let limited = report([session(33, 60, 8), session(0, 30, 5)])
    precondition(limited.thisWeek.total == 150 && limited.thisWeek.qualifier == nil)
    precondition(limited.typicalWeek.total == nil && limited.typicalWeek.reason == "Need 28 days of earlier workout history")
    let afterRest = [session(33, 60, 8), session(0, 30, 5)]
    let older = RatedWeek(workouts: afterRest, earlierEnd: day(90), now: now, calendar: calendar)
    precondition(older.typicalWeek.total == 120 && older.typicalWeek.coverage == "1 of 1 workouts rated")
    precondition(older.thisWeek.total == 150 && older.thisWeek.workouts == 1)
    let tooRecent = RatedWeek(workouts: afterRest, earlierEnd: day(33), now: now, calendar: calendar)
    precondition(tooRecent.typicalWeek.total == nil)
    // The earlier-only lookup excludes the exact boundary. An in-window session there counts below.
    let boundary = RatedWeek(workouts: afterRest, earlierEnd: day(34), now: now, calendar: calendar)
    precondition(boundary.typicalWeek.total == nil)
    let failed = RatedWeek(workouts: afterRest, historyQueryFailed: true, now: now, calendar: calendar)
    precondition(failed.thisWeek.total == 150 && failed.typicalWeek.total == nil)
    precondition(failed.typicalWeek.reason == "Workout history query failed")
    for issue in ["Effort query failed", "Requires iOS 18"] {
        let unread = RatedWeek(workouts: [session(34, 5, nil), session(0, 5, nil)], effortIssue: issue,
                               now: now, calendar: calendar)
        precondition(unread.thisWeek.total == nil && unread.typicalWeek.total == nil)
        precondition(unread.thisWeek.reason == issue && unread.typicalWeek.reason == issue)
        precondition(unread.thisWeek.workouts == 1 && unread.typicalWeek.workouts == 1)
    }
    let firstDay = report([session(34, 30, 5, offset: 0)])
    precondition(firstDay.typicalWeek.total == 37.5 && firstDay.typicalWeek.workouts == 1)
    let exact = report([session(6, 10, 8, offset: 0), session(34, 30, 5, offset: 0),
                        session(6, 5, 8, offset: -1), session(34, 30, 6, offset: -1)])
    precondition(exact.thisWeek.total == 80 && exact.typicalWeek.total == 47.5)
    precondition(exact.typicalWeek.rated == 2 && exact.typicalWeek.qualifier == nil)
    let unresolved = report([conflict, estimated])
    precondition(unresolved.thisWeek.rated == 0 && unresolved.thisWeek.workouts == 2 &&
                 unresolved.thisWeek.total == nil && unresolved.thisWeek.reason == "No rated workouts")
    let empty = report([])
    precondition(empty.thisWeek.total == nil && empty.thisWeek.reason == "No visible workouts" &&
                 empty.thisWeek.coverage == "0 of 0 workouts rated")
    var pausedOut = session(3, 10, 9)
    pausedOut.pauses = [DateInterval(start: pausedOut.start, end: pausedOut.end)]
    let edges = report([session(0, 10, 0), session(1, 10, 11), session(2, 10, 1), session(4, 10, 10), pausedOut])
    precondition(edges.thisWeek.total == 110 && edges.thisWeek.coverage == "2 of 5 workouts rated")
    let fractional = report([session(2, 0.5, 5), session(4, 0.5, 5)])
    precondition(fractional.thisWeek.total == 5)
    print("Rated week, full history, linked edits, estimates, pauses and local end-date attribution passed.")
}
