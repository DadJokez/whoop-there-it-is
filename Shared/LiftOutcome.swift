import Foundation

/// Derived only for the check-in sheet. Never an input to a morning score.
enum LiftOutcome {
    static func estimate(_ set: HevySet) -> Double? {
        guard let pounds = set.pounds, pounds.isFinite, pounds > 0, set.type != .warmup,
              (1...12).contains(set.reps) else { return nil }
        return pounds * (1 + Double(set.reps) / 30)
    }

    struct Performance {
        let top: Double
        let expected: Double
        var residual: Double { 100 * (top / expected - 1) }
    }

    struct Session {
        let start: Date
        let exercises: [String: Performance]

        var index: Double? {
            guard exercises.count >= 2 else { return nil }
            return Statistics.quantile(exercises.values.map(\.residual), 0.5)
        }
    }

    static func sessions(_ workouts: [HevyWorkout], now: Date, calendar: Calendar) -> [Session] {
        struct Top {
            let date: Date
            let end: Date
            let value: Double
        }
        var history: [String: [Top]] = [:]
        let ordered = workouts.filter { $0.start < $0.end && $0.end <= now }.sorted { $0.start < $1.start }
        return ordered.map { workout in
            let first = calendar.date(byAdding: .day, value: -90, to: workout.start)!
            var tops: [String: Double] = [:]
            for exercise in workout.exercises {
                let key = exercise.title.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
                guard !key.isEmpty, let best = exercise.sets.compactMap(estimate).max() else { continue }
                tops[key] = max(tops[key] ?? 0, best)
            }
            var performances: [String: Performance] = [:]
            for (key, value) in tops {
                var recent = (history[key] ?? []).filter { $0.date >= first }
                let earlier = recent.filter { $0.end <= workout.start }.suffix(5)
                if earlier.count >= 3, let expected = Statistics.quantile(earlier.map(\.value), 0.5) {
                    performances[key] = Performance(top: value, expected: expected)
                }
                recent.append(Top(date: workout.start, end: workout.end, value: value))
                history[key] = recent
            }
            return Session(start: workout.start, exercises: performances)
        }
    }

    /// Only scores captured in the local check-in. No reconstruction or replay input.
    static func recorded(_ sessions: [Session], entries: [CheckIn], calendar: Calendar) throws -> [Association.Row] {
        let byDay = Dictionary(entries.map { (calendar.startOfDay(for: $0.day), $0) },
                               uniquingKeysWith: { a, b in a.recordedAt < b.recordedAt ? a : b })
        guard let first = byDay.keys.min(), let last = byDay.keys.max() else { return [] }
        let length = calendar.dateComponents([.day], from: first, to: last).day! + 1
        var all = [String: [Association.Pair]](), blinded = [String: [Association.Pair]]()
        for session in sessions {
            let date = calendar.startOfDay(for: session.start)
            guard let entry = byDay[date], let outcome = session.index else { continue }
            let offset = calendar.dateComponents([.day], from: first, to: date).day!
            for (id, score) in entry.scores {
                let pair = Association.Pair(day: offset, outcome: outcome, score: Double(score))
                all[id, default: []].append(pair)
                if entry.blinded == true { blinded[id, default: []].append(pair) }
            }
        }
        return try all.keys.sorted().map { id in
            try Association.Row(id: id, all: Association.Summary(all[id] ?? [], length: length),
                                blinded: Association.Summary(blinded[id] ?? [], length: length))
        }
    }
}
