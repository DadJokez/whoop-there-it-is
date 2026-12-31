// Frozen pre-LS-02 implementation at 7f0553d. Only the two type names differ.
import Foundation

/// One vote per occupied interval. A burst of readings cannot dominate the night.
/// Inputs are sorted and deduplicated once for the entire review period.
struct OracleWatchPulse {
    struct Reading {
        let occupied: Int
        let possible: Int
        let median: Double?
    }

    private let readings: [VitalSample]

    init(_ samples: [VitalSample], now: Date) {
        readings = WatchHistory.distinct(samples, now: now).sorted { $0.observation.start < $1.observation.start }
    }

    func summarize(_ windows: [DateInterval], bin: TimeInterval) -> Reading {
        guard let origin = windows.first?.start, bin > 0 else {
            return Reading(occupied: 0, possible: 0, median: nil)
        }
        var eligible = Set<Int>()
        var buckets: [Int: [Double]] = [:]
        for span in windows {
            let first = Int(span.start.timeIntervalSince(origin) / bin)
            let end = Int(ceil(span.end.timeIntervalSince(origin) / bin))
            eligible.formUnion(first..<end)
            var i = 0, upper = readings.count
            while i < upper {
                let middle = (i + upper) / 2
                if readings[middle].observation.start < span.start { i = middle + 1 } else { upper = middle }
            }
            while i < readings.count && readings[i].observation.start < span.end {
                let sample = readings[i]
                if sample.observation.fallsWithin(span) {
                    let index = Int(sample.observation.start.timeIntervalSince(origin) / bin)
                    buckets[index, default: []].append(sample.value)
                }
                i += 1
            }
        }
        let values = eligible.sorted().map { RecoveryMath.median(buckets[$0] ?? []) }
        let covered = values.compactMap { $0 }
        let enough = values.count >= 3 && covered.count * 2 >= values.count && (0..<3).allSatisfy { third in
            let start = third * values.count / 3
            let end = (third + 1) * values.count / 3
            return values[start..<end].contains(where: { $0 != nil })
        }
        return Reading(occupied: covered.count, possible: values.count,
                       median: enough ? RecoveryMath.median(covered) : nil)
    }
}

struct MorningOracle {
    struct Metric {
        let value: Double?
        let nights: Int
        let usual: Double?
        let points: Double?
    }

    let wake: Date?
    let minutes: Int?
    let usualMinutes: Int?
    let otherMinutes: Int
    let sdnnCount: Int
    let sdnnSpan: Int
    let bins: OracleWatchPulse.Reading
    let hrv: Metric
    let pulse: Metric

    var score: Int? {
        guard let a = hrv.points, let b = pulse.points else { return nil }
        return Int((50 + a + b).rounded())
    }

    var reason: String? {
        if minutes == nil { return "No Watch sleep ending today" }
        if (minutes ?? 0) < Self.minimumMinutes { return "Short recording · possible gap" }
        if hrv.value == nil { return sdnnCount < 2 ? "Need two overnight HRV readings" : "HRV readings too close together" }
        if pulse.value == nil { return "Gaps in sleeping pulse" }
        if score == nil { return "Building baseline · \(min(hrv.nights, pulse.nights)) of \(Self.minimumNights) nights" }
        return nil
    }

    static let minimumNights = 14
    static let minimumMinutes = 180

    private struct Night {
        let minutes: Int?
        let pulse: OracleWatchPulse.Reading
        let sdnn: [VitalSample]

        var longEnough: Bool { (minutes ?? 0) >= MorningOracle.minimumMinutes }
        var span: Int {
            guard let first = sdnn.first, let last = sdnn.last else { return 0 }
            return Int(last.observation.start.timeIntervalSince(first.observation.start) / 60)
        }
        var hrv: Double? {
            guard longEnough, span >= 15 else { return nil }
            return RecoveryMath.median(sdnn.map(\.value))
        }
        var bpm: Double? { longEnough ? pulse.median : nil }
    }

    static func assess(sleep: SleepWindows, sdnn: [VitalSample], pulse: OracleWatchPulse,
                       now: Date, calendar: Calendar) -> MorningOracle {
        let today = calendar.startOfDay(for: now)
        let hrv = WatchHistory.distinct(sdnn, now: now).sorted { $0.observation.start < $1.observation.start }
        func night(_ day: Date) -> Night {
            let spans = sleep.main[day] ?? []
            let seconds = SleepWindows.duration(spans)
            return Night(minutes: spans.isEmpty ? nil : Int(seconds / 60),
                         pulse: pulse.summarize(spans, bin: 15 * 60),
                         sdnn: hrv.filter { spans.contains(where: $0.observation.fallsWithin) })
        }
        let current = night(today)
        let prior = (1...28).map { night(calendar.date(byAdding: .day, value: -$0, to: today)!) }
        let durations = prior.filter(\.longEnough).compactMap(\.minutes).map(Double.init)
        let other = SleepWindows.duration(sleep.all[today] ?? []) - SleepWindows.duration(sleep.main[today] ?? [])
        return MorningOracle(wake: sleep.main[today]?.last?.end, minutes: current.minutes,
                       usualMinutes: durations.count < minimumNights ? nil : median(durations).map { Int($0.rounded()) },
                       otherMinutes: max(0, Int(other / 60)), sdnnCount: current.sdnn.count,
                       sdnnSpan: current.span, bins: current.pulse,
                       hrv: compare(current.hrv, with: prior.compactMap(\.hrv), logHRV: true),
                       pulse: compare(current.bpm, with: prior.compactMap(\.bpm), logHRV: false))
    }

    // RecoveryMath.median rejects nonpositive sensor readings. Here zeros and
    // negatives are valid for absolute deviations and log-transformed values.
    private static func median(_ data: [Double]) -> Double? {
        let sorted = data.sorted()
        guard !sorted.isEmpty else { return nil }
        return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
    }

    private static func compare(_ value: Double?, with history: [Double], logHRV: Bool) -> Metric {
        let values = logHRV ? history.map(log) : history
        guard values.count >= minimumNights, let center = median(values) else {
            return Metric(value: value, nights: values.count, usual: nil, points: nil)
        }
        let deviation = median(values.map { abs($0 - center) }) ?? 0
        let spread = max(logHRV ? 0.08 : 2, 1.4826 * deviation)
        let points = value.map { current in
            let change = logHRV ? log(current) - center : center - current
            return min(25, max(-25, 12.5 * change / spread))
        }
        return Metric(value: value, nights: values.count,
                      usual: logHRV ? exp(center) : center, points: points)
    }
}
