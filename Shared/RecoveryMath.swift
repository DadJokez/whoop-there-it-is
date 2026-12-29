import Foundation

struct RecoveryDay {
    let date: Date
    let overnightHRV: Double?
    let dailyHRV: Double?
    let restingHeartRate: Double?
}

struct RecoveryAssessment {
    let reading: RecoveryReading
    let overnight: Bool
    let currentNightEligible: Bool
    let overnightDays: Int
    let hrvDays: Int
    let heartDays: Int
    let hrvPoints: Double?
    let heartPoints: Double?
}

enum RecoveryMath {
    static func median(_ values: [Double]) -> Double? {
        let sorted = values.filter { $0.isFinite && $0 > 0 }.sorted()
        guard !sorted.isEmpty else { return nil }
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    static func reading(days: [RecoveryDay], now: Date, calendar: Calendar) -> RecoveryReading? {
        assessment(days: days, now: now, calendar: calendar)?.reading
    }

    static func assessment(days: [RecoveryDay], now: Date, calendar: Calendar) -> RecoveryAssessment? {
        guard let current = days.first(where: { calendar.isDate($0.date, inSameDayAs: now) }) else {
            return nil
        }
        let history = days.filter { $0.date < current.date }.sorted { $0.date > $1.date }.prefix(21)
        let nightHistory = history.compactMap(\.overnightHRV)
        let useOvernight = current.overnightHRV != nil && nightHistory.count >= 14
        let hrv = useOvernight ? current.overnightHRV : current.dailyHRV
        let hrvHistory = useOvernight ? nightHistory : history.compactMap(\.dailyHRV)
        let heartHistory = history.compactMap(\.restingHeartRate)
        let hrvStats = statistics(hrvHistory.map(log), minimumSpread: 0.08)
        let heartStats = statistics(heartHistory, minimumSpread: 2)
        let hrvVital = hrv.map { BaselineVital(value: $0, baseline: hrvStats.map { exp($0.mean) }) }
        let heartVital = current.restingHeartRate.map { BaselineVital(value: $0, baseline: heartStats?.mean) }
        guard hrvVital != nil || heartVital != nil else { return nil }

        // Starting point: openFitness's documented 60/40 Z-score formula.
        var hrvPoints: Double?
        var heartPoints: Double?
        let score: Int?
        if let hrv, let hrvStats, let resting = current.restingHeartRate, let heartStats {
            let hrvZ = (log(hrv) - hrvStats.mean) / hrvStats.spread
            let heartZ = (heartStats.mean - resting) / heartStats.spread
            hrvPoints = 25 * 0.6 * hrvZ
            heartPoints = 25 * 0.4 * heartZ
            score = Int(min(100, max(0, 50 + 25 * (0.6 * hrvZ + 0.4 * heartZ))).rounded())
        } else {
            score = nil
        }
        let reading = RecoveryReading(date: current.date, score: score, hrv: hrvVital, restingHeartRate: heartVital,
                                      hrvWindow: hrv == nil ? nil : (useOvernight ? .overnight : .daily))
        return RecoveryAssessment(reading: reading, overnight: useOvernight,
                                  currentNightEligible: current.overnightHRV != nil, overnightDays: nightHistory.count,
                                  hrvDays: hrvHistory.count, heartDays: heartHistory.count,
                                  hrvPoints: hrvPoints, heartPoints: heartPoints)
    }

    private static func statistics(_ values: [Double], minimumSpread: Double) -> (mean: Double, spread: Double)? {
        guard values.count >= 14 else { return nil }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0) { $0 + pow($1 - mean, 2) } / Double(values.count)
        return (mean, max(minimumSpread, sqrt(variance)))
    }
}

struct SleepWindows {
    let main: [Date: [DateInterval]]
    let all: [Date: [DateInterval]]
    let awake: [DateInterval]

    static func merge(_ periods: [DateInterval]) -> [DateInterval] {
        var merged: [DateInterval] = []
        for period in periods.sorted(by: { $0.start < $1.start }) {
            if let last = merged.last, period.start <= last.end {
                merged[merged.count - 1] = DateInterval(start: last.start, end: max(last.end, period.end))
            } else {
                merged.append(period)
            }
        }
        return merged
    }

    // Half-open intervals avoid counting a reading at the start of the next session twice.
    static func subtract(_ excluded: [DateInterval], from periods: [DateInterval]) -> [DateInterval] {
        var result: [DateInterval] = []
        for period in periods {
            var cursor = period.start
            for gap in excluded where gap.end > cursor && gap.start < period.end {
                if cursor < gap.start { result.append(DateInterval(start: cursor, end: gap.start)) }
                cursor = max(cursor, gap.end)
            }
            if cursor < period.end { result.append(DateInterval(start: cursor, end: period.end)) }
        }
        return result
    }

    init(asleep: [DateInterval], awake: [DateInterval], calendar: Calendar) {
        self.awake = Self.merge(awake)
        let sleep = Self.subtract(self.awake, from: Self.merge(asleep))
        var episodes: [[DateInterval]] = []
        for span in sleep {
            if let end = episodes.last?.last?.end, span.start.timeIntervalSince(end) <= 75 * 60 {
                episodes[episodes.count - 1].append(span)
            } else {
                episodes.append([span])
            }
        }
        var best: [Date: [DateInterval]] = [:]
        var all: [Date: [DateInterval]] = [:]
        for episode in episodes {
            let date = calendar.startOfDay(for: episode.last!.end)
            all[date, default: []].append(contentsOf: episode)
            if Self.duration(episode) > Self.duration(best[date] ?? []) { best[date] = episode }
        }
        self.main = best
        self.all = all
    }

    static func duration(_ windows: [DateInterval]) -> TimeInterval {
        windows.reduce(0) { $0 + $1.duration }
    }
}
