import Foundation
import HealthKit

/// Sequential, bounded workout queries. Only daily aggregates and the observed anchor leave memory.
struct CardioReader {
    let store: HKHealthStore
    let now: Date
    let calendar: Calendar

    func read(workouts: [TimedWorkout]) async throws -> CardioLoad.Report {
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                    appropriateFor: nil, create: true)
        let cache = CardioStore(directory: directory)
        let today = calendar.startOfDay(for: now)
        let earliest = calendar.date(byAdding: .day, value: -89, to: today)!
        let current = try await sessions(workouts, within: DateInterval(start: today, end: now))
        let cached = try cache.observation()
        let saved = try cache.history(now: now, calendar: calendar)
        let refresh = cached?.needsRefresh(now: now, todayPeak: current.compactMap(\.peak).max(), calendar: calendar) ?? true
        var history = saved ?? [:]
        let recent = calendar.date(byAdding: .day, value: -1, to: today)!
        let last = saved?.keys.max() ?? recent
        let since = refresh || saved == nil ? earliest : min(recent, max(earliest, last))
        let year = calendar.date(byAdding: .day, value: -365, to: now)!
        let from = refresh ? year : since
        let descriptor = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForSamples(withStart: from, end: now))],
                                                 sortDescriptors: [])
        let samples = try await descriptor.result(for: store)
        var seen = Set<UUID>()
        let rows = samples.compactMap { sample -> TimedWorkout? in
            guard sample.endDate <= now, sample.startDate < sample.endDate, seen.insert(sample.uuid).inserted else { return nil }
            let source = HealthRecords.source(sample)
            guard source.isWatch else { return nil }
            return TimedWorkout(workout: HealthRecords.record(sample), source: source)
        }
        var days: [Date: [CardioLoad.Session]] = [:]
        var peak: Double?
        for row in rows {
            try Task.checkCancellation()
            let record = row.workout
            let windows = record.activeIntervals
            guard !windows.isEmpty else { continue }
            if !refresh && record.start >= today { continue }
            let pulse = try await heart(windows)
            if refresh, let session = CardioLoad.Session(row, pulse: pulse, now: now),
               let value = CardioLoad.observed([session], now: now, calendar: calendar) {
                peak = max(peak ?? 0, value)
            }
            var day = max(since, calendar.startOfDay(for: record.start))
            while day < min(today, record.end) {
                let next = calendar.date(byAdding: .day, value: 1, to: day)!
                if let session = CardioLoad.Session(row, pulse: pulse, now: now, window: DateInterval(start: day, end: next)) {
                    days[day, default: []].append(session)
                }
                day = next
            }
        }
        try Task.checkCancellation()
        let observed = refresh ? peak : cached?.value
        let anchor = CardioLoad.Anchor.select(observed: observed, age: age())
        // Replace only successfully queried dates. A deleted workout cannot survive as a score.
        if !rows.isEmpty && anchor != nil {
            history = history.filter { $0.key < since }
        }
        for (date, sessions) in days {
            history[date] = CardioLoad.Total(sessions, anchor: anchor).value
        }
        let report = CardioLoad.Report(today: current, anchor: anchor, history: history, now: now, calendar: calendar)
        history[today] = report.total.value
        if anchor != nil {
            try cache.save(history: history, now: now, calendar: calendar)
        }
        if refresh {
            try cache.save(CardioLoad.Observation(value: observed, computed: now))
        }
        return report
    }

    private func age() -> Int? {
        guard let components = try? store.dateOfBirthComponents(), components.year != nil,
              components.month != nil, components.day != nil else { return nil }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        guard let birth = gregorian.date(from: components), birth <= now else { return nil }
        return gregorian.dateComponents([.year], from: birth, to: now).year
    }

    private func sessions(_ workouts: [TimedWorkout], within day: DateInterval) async throws -> [CardioLoad.Session] {
        var result: [CardioLoad.Session] = []
        for row in workouts where row.source.isWatch && row.workout.end > day.start && row.workout.end <= day.end {
            try Task.checkCancellation()
            let spans = row.workout.activeIntervals.compactMap { $0.intersection(with: day) }.filter { $0.duration > 0 }
            guard !spans.isEmpty else { continue }
            if let session = CardioLoad.Session(row, pulse: try await heart(spans), now: now, window: day) {
                result.append(session)
            }
        }
        return result
    }

    private func heart(_ windows: [DateInterval]) async throws -> [VitalSample] {
        try await HealthRecords.quantities(HKQuantityType(.heartRate), unit: .count().unitDivided(by: .minute()),
                                           windows: windows, watchOnly: true, store: store)
    }
}
