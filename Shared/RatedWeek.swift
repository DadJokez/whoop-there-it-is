import Foundation

/// User ratings only. Keep each whole workout on its local completion date.
struct RatedWeek {
    struct Window {
        let total: Double?
        let rated: Int
        let workouts: Int
        let reason: String?

        var coverage: String { "\(rated) of \(workouts) workouts rated" }
        var qualifier: String? { rated < workouts ? "rated workouts only" : nil }

        init(_ records: [WorkoutRecord], weeks: Int, unavailable: String? = nil) {
            let loads = records.compactMap { record -> Double? in
                guard let rating = record.rating, (1...10).contains(rating) else { return nil }
                let seconds = SleepWindows.duration(record.activeIntervals)
                return seconds > 0 ? rating * seconds / 60 : nil
            }
            workouts = records.count
            rated = loads.count
            if let unavailable {
                total = nil
                reason = unavailable
            } else if loads.isEmpty {
                total = nil
                reason = records.isEmpty ? "No visible workouts" : "No rated workouts"
            } else {
                total = loads.reduce(0, +) / Double(weeks)
                reason = nil
            }
        }
    }

    let thisWeek: Window
    let typicalWeek: Window

    static func start(now: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: -34, to: calendar.startOfDay(for: now))!
    }

    init(workouts: [WorkoutRecord], earlierEnd: Date? = nil, historyQueryFailed: Bool = false,
         effortIssue: String? = nil, now: Date, calendar: Calendar) {
        let today = calendar.startOfDay(for: now)
        let first = Self.start(now: now, calendar: calendar)
        let current = calendar.date(byAdding: .day, value: -6, to: today)!
        let valid = workouts.filter { $0.end <= now && $0.end > $0.start }
        let enough = earlierEnd.map { $0 < first } == true ||
            valid.contains { calendar.startOfDay(for: $0.end) <= first }
        let missingHistory = historyQueryFailed ? "Workout history query failed" : "Need 28 days of earlier workout history"
        thisWeek = Window(valid.filter { $0.end >= current }, weeks: 1, unavailable: effortIssue)
        typicalWeek = Window(valid.filter { $0.end >= first && $0.end < current }, weeks: 4,
                             unavailable: enough ? effortIssue : missingHistory)
    }
}
