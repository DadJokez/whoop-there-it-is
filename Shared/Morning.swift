import Foundation

/// One vote per occupied interval. A burst of readings cannot dominate the night.
/// Inputs are sorted and deduplicated once for the entire review period.
struct WatchPulse {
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
        binned(windows, bin: bin).reading
    }

    func binned(_ windows: [DateInterval], bin: TimeInterval) -> (reading: Reading, occupied: [Double]) {
        guard let origin = windows.first?.start, bin > 0 else {
            return (Reading(occupied: 0, possible: 0, median: nil), [])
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
        let reading = Reading(occupied: covered.count, possible: values.count,
                              median: enough ? RecoveryMath.median(covered) : nil)
        return (reading, covered)
    }
}

struct Morning {
    struct Metric {
        let value: Double?
        let nights: Int
        let usual: Double?
        let points: Double?
        let floorBound: Bool
    }

    let wake: Date?
    let minutes: Int?
    let usualMinutes: Int?
    let otherMinutes: Int
    let sdnnCount: Int
    let sdnnSpan: Int
    let bins: WatchPulse.Reading
    let hrv: Metric
    let pulse: Metric

    var score: Int? {
        guard let a = hrv.points, let b = pulse.points else { return nil }
        return Int((50 + a + b).rounded())
    }

    var abstention: AbstainReason? {
        if minutes == nil { return .noSleep }
        if (minutes ?? 0) < Self.minimumMinutes { return .shortRecording }
        if hrv.value == nil { return sdnnCount < 2 ? .tooFewHRV : .tooClose }
        if pulse.value == nil { return .pulseGaps }
        if score == nil { return .buildingBaseline }
        return nil
    }

    var reason: String? {
        switch abstention {
        case .noSleep: return "No Watch sleep ending today"
        case .shortRecording: return "Short recording · possible gap"
        case .tooFewHRV: return "Need two overnight HRV readings"
        case .tooClose: return "HRV readings too close together"
        case .pulseGaps: return "Gaps in sleeping pulse"
        case .buildingBaseline: return "Building baseline · \(min(hrv.nights, pulse.nights)) of \(Self.minimumNights) nights"
        case nil: return nil
        }
    }

    static let minimumNights = 14
    static let minimumMinutes = 180

    static func assess(sleep: SleepWindows, sdnn: [VitalSample], pulse: WatchPulse,
                       now: Date, calendar: Calendar) -> Morning {
        let today = calendar.startOfDay(for: now)
        let dates = (-28...0).map { calendar.date(byAdding: .day, value: $0, to: today)! }
        let nights = NightSummary.build(dates: dates, sleep: sleep, sdnn: sdnn, pulse: pulse, now: now)
        return assess(current: nights[28], prior: Array(nights.prefix(28)))
    }

    static func assess(current: NightSummary, prior: [NightSummary]) -> Morning {
        let history = prior.filter { $0.wakeDate < current.wakeDate }.sorted { $0.wakeDate < $1.wakeDate }.suffix(28)
        let sdnn = current.hrv[.sdnn]
        return Morning(wake: current.wake, minutes: current.minutes,
                       usualMinutes: usualDuration(Array(history)),
                       otherMinutes: current.otherMinutes, sdnnCount: sdnn?.samples.count ?? 0,
                       sdnnSpan: sdnn?.spanMinutes ?? 0, bins: current.pulse,
                       hrv: compare(sdnn?.medianMs, with: history.compactMap { $0.hrv[.sdnn]?.medianMs }, logHRV: true),
                       pulse: compare(current.bpm, with: history.compactMap(\.bpm), logHRV: false))
    }

    static func usualDuration(_ history: [NightSummary]) -> Int? {
        let durations = history.filter(\.longEnough).compactMap(\.minutes).map(Double.init)
        return durations.count < minimumNights ? nil : median(durations).map { Int($0.rounded()) }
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
            return Metric(value: value, nights: values.count, usual: nil, points: nil, floorBound: false)
        }
        let deviation = median(values.map { abs($0 - center) }) ?? 0
        let floor = logHRV ? 0.08 : 2
        let spread = max(floor, 1.4826 * deviation)
        let points = value.map { current in
            let change = logHRV ? log(current) - center : center - current
            return min(25, max(-25, 12.5 * change / spread))
        }
        return Metric(value: value, nights: values.count,
                      usual: logHRV ? exp(center) : center, points: points, floorBound: spread == floor)
    }
}
