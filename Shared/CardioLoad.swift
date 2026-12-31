import Foundation

enum CardioLoad {
    struct Anchor: Equatable {
        enum Source: String { case observed = "Observed", predicted = "Age-predicted" }
        let value: Double
        let source: Source

        static func select(observed: Double?, age: Int?) -> Anchor? {
            let actual = observed.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            if let age, age >= 0 {
                let estimate = 208 - 0.7 * Double(age)
                if estimate > (actual ?? 0) { return Anchor(value: estimate, source: .predicted) }
            }
            return actual.map { Anchor(value: $0, source: .observed) }
        }
    }

    struct Observation: Codable, Equatable {
        let value: Double?
        let computed: Date

        func needsRefresh(now: Date, todayPeak: Double?, calendar: Calendar) -> Bool {
            now < computed || now > calendar.date(byAdding: .day, value: 30, to: computed)!
                || (todayPeak ?? 0) > (value ?? 0)
        }
    }

    struct Bin {
        let seconds: Double
        let median: Double?
        let samples: Int
    }

    static func weight(bpm: Double, maximum: Double) -> Int {
        // A decimal zone boundary can round one ULP below its inclusive cutoff.
        switch (bpm / maximum).nextUp {
        case ..<0.5: 0
        case ..<0.6: 1
        case ..<0.7: 2
        case ..<0.8: 3
        case ..<0.9: 4
        default: 5
        }
    }

    struct Session {
        let start: Date
        let end: Date
        let active: [DateInterval]
        let bins: [Bin]

        init?(_ item: TimedWorkout, pulse: [VitalSample], now: Date, window: DateInterval? = nil) {
            let workout = item.workout
            guard item.source.isWatch, workout.end <= now else { return nil }
            let spans = workout.activeIntervals.compactMap { span -> DateInterval? in
                if let window { return span.intersection(with: window) }
                return span
            }.filter { $0.duration > 0 }
            guard let origin = spans.first?.start else { return nil }
            start = workout.start
            end = workout.end
            active = spans
            // Use the same clock-minute origin as WatchPulse. A pause can split one bin.
            var seconds: [Int: Double] = [:]
            for span in spans {
                let first = Int(span.start.timeIntervalSince(origin) / 60)
                let stop = Int(ceil(span.end.timeIntervalSince(origin) / 60))
                for index in first..<stop {
                    let bin = DateInterval(start: origin.addingTimeInterval(Double(index) * 60), duration: 60)
                    seconds[index, default: 0] += span.intersection(with: bin)?.duration ?? 0
                }
            }
            var readings: [Int: [Double]] = [:]
            for sample in WatchHistory.distinct(pulse, now: now) where spans.contains(where: sample.observation.fallsWithin) {
                let index = Int(sample.observation.start.timeIntervalSince(origin) / 60)
                readings[index, default: []].append(sample.value)
            }
            bins = seconds.keys.sorted().map { index in
                let values = readings[index] ?? []
                return Bin(seconds: seconds[index]!, median: RecoveryMath.median(values), samples: values.count)
            }
        }

        var peak: Double? {
            guard SleepWindows.duration(active) >= 600 else { return nil }
            return bins.filter { $0.samples >= 3 }.compactMap(\.median).max()
        }

        func measure(using anchor: Anchor) -> Day {
            var load = 0.0, covered = 0.0, active = 0.0
            for bin in bins {
                active += bin.seconds
                guard let median = bin.median else { continue }
                covered += bin.seconds
                load += Double(CardioLoad.weight(bpm: median, maximum: anchor.value)) * bin.seconds / 60
            }
            return Day(load: load, coveredMinutes: covered / 60, activeMinutes: active / 60)
        }
    }

    struct Day: Codable, Equatable {
        let load: Double
        let coveredMinutes: Double
        let activeMinutes: Double
        let partial: Bool

        init(load: Double, coveredMinutes: Double, activeMinutes: Double) {
            self.load = load
            self.coveredMinutes = coveredMinutes
            self.activeMinutes = activeMinutes
            partial = coveredMinutes * 5 < activeMinutes * 4
        }

        var coverageLabel: String {
            "\(coveredMinutes.formatted(.number.precision(.fractionLength(0...1)))) of \(activeMinutes.formatted(.number.precision(.fractionLength(0...1)))) min covered"
                + (partial ? " · partial · lower bound" : "")
        }
    }

    struct Total {
        // A lower bound of zero with no readings is coverage, not measured exertion.
        let measurement: Day?
        let reason: String?
        var value: Day? {
            guard let measurement, measurement.coveredMinutes > 0 else { return nil }
            return measurement
        }

        init(_ sessions: [Session], anchor: Anchor?) {
            guard let anchor else { measurement = nil; reason = "No intensity anchor yet"; return }
            guard !sessions.isEmpty else { measurement = nil; reason = "No Watch workout recorded"; return }
            let spans = sessions.flatMap(\.active)
            guard SleepWindows.duration(spans) - SleepWindows.duration(SleepWindows.merge(spans)) <= 0.001 else {
                measurement = nil
                reason = "Overlapping Watch workouts"
                return
            }
            let readings = sessions.map { $0.measure(using: anchor) }
            let day = Day(load: readings.reduce(0) { $0 + $1.load },
                          coveredMinutes: readings.reduce(0) { $0 + $1.coveredMinutes },
                          activeMinutes: readings.reduce(0) { $0 + $1.activeMinutes })
            measurement = day
            reason = day.coveredMinutes > 0 ? nil : "No visible workout pulse"
        }
    }

    struct Report {
        let anchor: Anchor?
        let total: Total
        let usual: Double?
        let percentile: Int?
        let sessions: [(start: Date, end: Date, day: Day)]

        func measurement(for session: ActivityDay.Session) -> Day? {
            guard session.watchRecorded else { return nil }
            let row = session.workout
            let matches = sessions.filter { $0.start == row.start && $0.end == row.end }
            return matches.count == 1 ? matches[0].day : nil
        }

        init(today: [Session], anchor: Anchor?, history: [Date: Day], now: Date, calendar: Calendar) {
            self.anchor = anchor
            let result = Total(today, anchor: anchor)
            total = result
            sessions = today.compactMap { session in
                guard let anchor else { return nil }
                return (session.start, session.end, session.measure(using: anchor))
            }
            let end = calendar.startOfDay(for: now)
            let start = calendar.date(byAdding: .day, value: -28, to: end)!
            let prior = history.filter { $0.key >= start && $0.key < end && $0.value.load > 0 }.map(\.value.load)
            usual = prior.count >= 5 ? RecoveryMath.median(prior) : nil
            if let load = result.value?.load, prior.count >= 5 {
                let below = prior.filter { $0 < load }.count
                let tied = prior.filter { $0 == load }.count
                percentile = Int((100 * (Double(below) + 0.5 * Double(tied)) / Double(prior.count)).rounded())
            } else { percentile = nil }
        }
    }

    static func observed(_ sessions: [Session], now: Date, calendar: Calendar) -> Double? {
        let start = calendar.date(byAdding: .day, value: -365, to: now)!
        return sessions.filter { $0.start >= start && $0.end <= now }.compactMap(\.peak).max()
    }

    // Call only after a successful query, including an empty result after deletion.
    static func replacing(_ history: [Date: Day], since start: Date, with days: [Date: [Session]],
                          anchor: Anchor) -> [Date: Day] {
        var updated = history.filter { $0.key < start }
        for (date, sessions) in days where date >= start {
            updated[date] = Total(sessions, anchor: anchor).value
        }
        return updated
    }

    static func capped(_ values: [Date: Day], now: Date, calendar: Calendar) -> [Date: Day] {
        let end = calendar.startOfDay(for: now)
        let first = calendar.date(byAdding: .day, value: -89, to: end)!
        return values.filter { $0.key >= first && $0.key <= end && calendar.startOfDay(for: $0.key) == $0.key }
    }
}
