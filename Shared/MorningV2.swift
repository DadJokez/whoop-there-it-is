import Foundation

/// Experimental comparison only. Callers provide one summary per local wake
/// date in chronological order, including blank dates, as in ReplayPeriod.
enum MorningV2: MorningAlgorithm {
    static let id = "morning-v2"
    static let lookback = 60

    enum Tier: String { case established = "Established", provisional = "Provisional" }
    enum State: String, CaseIterable {
        case within = "Within usual range", notable = "Notable", outside = "Outside usual range"
    }

    struct Baseline {
        let center: Double
        let spread: Double
        let floorBound: Bool

        init(_ values: [Double], floor: Double) {
            // MAD includes zeros. RecoveryMath.median filters those out.
            let midpoint = Statistics.quantile(values, 0.5)!
            let raw = 1.4826 * Statistics.quantile(values.map { abs($0 - midpoint) }, 0.5)!
            center = midpoint
            spread = max(floor, raw)
            floorBound = raw < floor
        }

        func z(_ value: Double) -> Double { (value - center) / spread }
    }

    struct Trend {
        let mean: Double
        let delta: Double
        var state: State { abs(delta) < 0.5 ? .within : (abs(delta) < 1 ? .notable : .outside) }

        init?(_ values: [Double], baseline: Baseline, inverse: Bool) {
            guard values.count >= 4 else { return nil }
            mean = values.reduce(0, +) / Double(values.count)
            delta = baseline.z(mean) * (inverse ? -1 : 1)
        }
    }

    struct Estimate {
        let tier: Tier
        let series: HRVSeries
        let hrv: Baseline
        let pulse: Baseline
        let logHRV: Double
        let zHRV: Double
        let zPulse: Double
        let icc: Double
        let rHRV: Double
        let rPulse: Double
        let withinSD: Double
        let defaultHRV: Bool
        let defaultPulse: Bool
        let composite: Double
        let standardError: Double
        let below: Int
        let paired: Int
        let score: Int
        let low: Int
        let high: Int
        let hrvTrend: Trend?
        let pulseTrend: Trend?

        var hrvHigh: Bool { zHRV >= 2 }
        var floors: Set<String> {
            var names = Set<String>()
            if hrv.floorBound { names.insert("HRV") }
            if pulse.floorBound { names.insert("Pulse") }
            return names
        }
    }

    struct Result {
        let day: Date
        let estimate: Estimate?
        let abstain: AbstainReason?
        let reason: String?
    }

    static func evaluate(current: NightSummary, prior: [NightSummary]) -> MorningOutcome {
        let result = assess(current: current, prior: prior)
        let value = result.estimate
        return MorningOutcome(score: value?.score, abstain: result.abstain, floorBound: value?.floors ?? [],
                              hrvTrend: value?.hrvTrend?.state, pulseTrend: value?.pulseTrend?.state,
                              provisional: value?.tier == .provisional)
    }

    static func rank(_ value: Double, among history: [Double]) -> Int {
        let below = history.filter { $0 < value }.count
        let tied = history.filter { $0 == value }.count
        let raw = 100 * (Double(below) + 0.5 * Double(tied) + 0.5) / Double(history.count + 1)
        return max(1, min(99, Int(raw.rounded())))
    }

    static func assess(current: NightSummary, prior: [NightSummary]) -> Result {
        func missing(_ kind: AbstainReason, _ message: String? = nil) -> Result {
            Result(day: current.wakeDate, estimate: nil, abstain: kind, reason: message ?? kind.rawValue)
        }
        guard current.minutes != nil else { return missing(.noSleep) }
        guard current.longEnough else { return missing(.shortRecording) }
        let recent = Array(prior.filter { $0.wakeDate < current.wakeDate }.suffix(lookback))
        let available = [HRVSeries.rmssdBeats, .sdnn].filter { current.hrv[$0]?.lnValue != nil }
        if available.isEmpty {
            let count = max(current.hrv[.sdnn]?.samples.count ?? 0, current.hrv[.rmssdBeats]?.samples.count ?? 0)
            return missing(count < 2 ? .tooFewHRV : .tooClose)
        }
        guard let bpm = current.bpm else { return missing(.pulseGaps) }
        func count(_ series: HRVSeries) -> Int {
            recent.filter { $0.hrv[series]?.lnValue != nil }.count
        }
        // Select a single series before testing the pulse history. A provisional
        // result cannot waive the minimum history for choosing an HRV series.
        guard let series = available.first(where: { count($0) >= 30 }),
              let reading = current.hrv[series], let x = reading.lnValue else {
            return missing(.buildingBaseline, "Building HRV history · \(available.map(count).max() ?? 0) of 30")
        }
        // Keep missing dates in place until the lookback is selected. Only nights
        // with both readings can support a percentile for a two-signal score.
        let byDate = recent.map { night -> (log: Double, pulse: Double, k: Int)? in
            guard let value = night.hrv[series], let log = value.lnValue, let rate = night.bpm else { return nil }
            return (log, rate, value.samples.count)
        }
        let full = byDate.compactMap { $0 }
        let established = full.count >= 30
        let pairs = established ? full : byDate.suffix(28).compactMap { $0 }
        guard pairs.count >= 14 else {
            return missing(.buildingBaseline, "Building baseline · \(pairs.count) of 14")
        }
        let window = established ? recent : Array(recent.suffix(28))
        let logs = window.compactMap { $0.hrv[series]?.lnValue }
        let pulses = window.compactMap(\.bpm)
        let hrv = Baseline(logs, floor: 0.08)
        let pulse = Baseline(pulses, floor: 2)
        let hrvAudit = Reliability.hrv(window, series: series)
        let pulseAudit = Reliability.pulse(window)
        let icc = min(0.95, max(0.05, hrvAudit?.icc ?? 0.30))
        let rPulse = min(0.99, max(0.05, pulseAudit?.reliability ?? 0.90))
        let within = hrvAudit.map { sqrt($0.msw) } ?? 0.20
        func reliability(_ k: Int) -> Double { Reliability.spearmanBrown(icc, k: k)! }
        let history = pairs.map { pair in
            (reliability(pair.k) * hrv.z(pair.log) - rPulse * pulse.z(pair.pulse)) / 2
        }
        let k = reading.samples.count
        let rHRV = reliability(k)
        let zHRV = hrv.z(x), zPulse = -pulse.z(bpm)
        let composite = (rHRV * zHRV + rPulse * zPulse) / 2
        let error = rHRV * (within / sqrt(Double(k))) / hrv.spread / 2
        let week = recent.suffix(6) + [current]
        let value = Estimate(tier: established ? .established : .provisional, series: series,
                             hrv: hrv, pulse: pulse, logHRV: x, zHRV: zHRV, zPulse: zPulse,
                             icc: icc, rHRV: rHRV, rPulse: rPulse, withinSD: within,
                             defaultHRV: hrvAudit == nil, defaultPulse: pulseAudit == nil,
                             composite: composite, standardError: error,
                             below: history.filter { $0 < composite }.count, paired: history.count,
                             score: rank(composite, among: history),
                             low: rank(composite - error, among: history), high: rank(composite + error, among: history),
                             hrvTrend: Trend(week.compactMap { $0.hrv[series]?.lnValue }, baseline: hrv, inverse: false),
                             pulseTrend: Trend(week.compactMap(\.bpm), baseline: pulse, inverse: true))
        return Result(day: current.wakeDate, estimate: value, abstain: nil, reason: nil)
    }
}
