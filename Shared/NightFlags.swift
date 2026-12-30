import Foundation

struct OvernightVitals {
    let respiration: [VitalSample]
    let temperature: [VitalSample]

    init(respiration: [VitalSample] = [], temperature: [VitalSample] = [], now: Date) {
        self.respiration = WatchHistory.distinct(respiration, now: now)
        // Keep distinct parent samples, even when their envelopes coincide.
        self.temperature = temperature.filter {
            $0.observation.source.isWatch && $0.observation.start < $0.observation.end
                && $0.observation.end <= now && $0.value.isFinite
        }
    }

    func breathing(in spans: [DateInterval]) -> Double? {
        let values = respiration.filter { spans.contains(where: $0.observation.fallsWithin) }.map(\.value)
        return values.count >= 3 ? RecoveryMath.median(values) : nil
    }

    func wrist(in spans: [DateInterval]) -> Double? {
        let overlaps = temperature.filter { sample in
            spans.contains { sample.observation.start < $0.end && sample.observation.end > $0.start }
        }
        return overlaps.count == 1 ? overlaps[0].value : nil
    }
}

struct NightFlags {
    struct Vital {
        let center: Double
        let spread: Double
        let elevated: Bool

        init?(_ value: Double?, prior: [Double], floor: Double) {
            guard let value, prior.count >= 14, let median = Statistics.quantile(prior, 0.5),
                  let mad = Statistics.quantile(prior.map { abs($0 - median) }, 0.5) else { return nil }
            center = median
            spread = max(floor, 1.4826 * mad)
            // Compare in the original units to keep the decimal temperature boundary inclusive.
            elevated = value >= center + 2 * spread
        }
    }

    let shortCount: Int
    let knownCount: Int
    var shortRun: Bool { shortCount >= 2 }
    let belowUsual: Bool?
    let pulse: Vital?
    let respiration: Vital?
    let temperature: Vital?
    var available: Int { [pulse, respiration, temperature].compactMap { $0 }.count }
    var elevated: Int { [pulse, respiration, temperature].filter { $0?.elevated == true }.count }
    var vitalsElevated: Bool { elevated >= 2 }

    /// Only context for display. Neither algorithm consumes this result.
    init(current: NightSummary, prior: [NightSummary], calendar: Calendar) {
        let first = calendar.date(byAdding: .day, value: -28, to: current.wakeDate)!
        let start = calendar.date(byAdding: .day, value: -2, to: current.wakeDate)!
        let history = prior.filter { $0.wakeDate >= first && $0.wakeDate < current.wakeDate }
        let lastThree = (history + [current]).filter { $0.wakeDate >= start && $0.longEnough }.compactMap(\.minutes)
        knownCount = lastThree.count
        shortCount = lastThree.filter { $0 <= 360 }.count
        if current.longEnough, let minutes = current.minutes, let usual = Morning.usualDuration(history) {
            belowUsual = minutes <= usual - 90
        } else { belowUsual = nil }
        pulse = Vital(current.bpm, prior: history.compactMap(\.bpm), floor: 2)
        let eligible = history.filter(\.longEnough)
        respiration = Vital(current.longEnough ? current.respiratoryRate : nil,
                            prior: eligible.compactMap(\.respiratoryRate), floor: 0.5)
        temperature = Vital(current.longEnough ? current.appleSleepingWristTemperature : nil,
                            prior: eligible.compactMap(\.appleSleepingWristTemperature), floor: 0.20)
    }

    var messages: [String] {
        var lines: [String] = []
        if shortRun { lines.append("Short recorded sleep on \(shortCount) of the last 3 nights.") }
        if belowUsual == true { lines.append("Recorded sleep was at least 90 minutes below usual.") }
        if available < 2 { lines.append("Not enough overnight vitals") }
        if vitalsElevated { lines.append("\(elevated) of \(available) overnight vitals are above your usual range.") }
        return lines
    }

    var compact: String {
        var labels: [String] = []
        if shortRun { labels.append("\(shortCount) short nights") }
        if belowUsual == true { labels.append("Sleep below usual") }
        if vitalsElevated { labels.append("\(elevated) vitals above usual") }
        return labels.joined(separator: " · ")
    }

    struct Frequencies {
        let short: Int
        let shortKnown: Int
        let below: Int
        let belowKnown: Int
        let high: Int
        let highKnown: Int

        init(_ flags: [NightFlags]) {
            short = flags.filter(\.shortRun).count
            // A run is known once two nights are short or two are known non-short.
            shortKnown = flags.filter { $0.shortRun || $0.knownCount - $0.shortCount >= 2 }.count
            below = flags.filter { $0.belowUsual == true }.count
            belowKnown = flags.compactMap(\.belowUsual).count
            high = flags.filter(\.vitalsElevated).count
            highKnown = flags.filter { $0.available >= 2 }.count
        }
    }
}
