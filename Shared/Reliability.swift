import Foundation

enum Reliability {
    static let minimumNights = 20

    struct HRV {
        let n: Int
        let N: Int
        let msb: Double
        let msw: Double
        let k0: Double
        let icc: Double

        var meanSamples: Double { Double(N) / Double(n) }
    }

    /// One-way random-effects ICC(1). Preserve negative estimates for diagnostics.
    static func hrv(_ nights: [NightSummary], series: HRVSeries) -> HRV? {
        let groups = nights.compactMap { night -> [Double]? in
            guard let samples = night.hrv[series]?.samples, samples.count >= 2,
                  samples.allSatisfy({ $0.isFinite && $0 > 0 }) else { return nil }
            return samples.map(log)
        }
        let n = groups.count
        guard n >= minimumNights else { return nil }
        let N = groups.reduce(0) { $0 + $1.count }
        let total = groups.reduce(0.0) { $0 + $1.reduce(0, +) }
        let grand = total / Double(N)
        var between = 0.0, within = 0.0, sizeSquares = 0.0
        guard let first = groups.first?.first, groups.contains(where: { group in
            group.contains { $0 != first }
        }) else { return nil }
        for group in groups {
            let size = Double(group.count)
            let mean = group.allSatisfy { $0 == group[0] } ? group[0] : group.reduce(0, +) / size
            between += size * (mean - grand) * (mean - grand)
            for x in group { within += (x - mean) * (x - mean) }
            sizeSquares += size * size
        }
        let msb = between / Double(n - 1)
        let msw = within / Double(N - n)
        let k0 = (Double(N) - sizeSquares / Double(N)) / Double(n - 1)
        let denominator = msb + (k0 - 1) * msw
        guard denominator > 0 else { return nil }
        return HRV(n: n, N: N, msb: msb, msw: msw, k0: k0, icc: (msb - msw) / denominator)
    }

    /// Spearman–Brown describes an average. Its use for a nightly median is approximate.
    static func spearmanBrown(_ correlation: Double, k: Int) -> Double? {
        let denominator = 1 + Double(k - 1) * correlation
        guard k > 0, denominator > 0 else { return nil }
        return Double(k) * correlation / denominator
    }

    struct Pulse {
        let n: Int
        let r: Double
        let reliability: Double
    }

    static func pulse(_ nights: [NightSummary]) -> Pulse? {
        let pairs = nights.compactMap { night -> (Double, Double)? in
            guard let odd = night.pulseOdd, let even = night.pulseEven,
                  odd.isFinite, even.isFinite else { return nil }
            return (odd, even)
        }
        guard pairs.count >= minimumNights,
              let r = Statistics.pearson(pairs.map(\.0), pairs.map(\.1)),
              let result = spearmanBrown(r, k: 2) else { return nil }
        return Pulse(n: pairs.count, r: r, reliability: result)
    }

    struct Audit {
        struct Row {
            let series: HRVSeries
            let count: Int
            let meanSamples: Double?
            let estimate: HRV?
            var estimates: [Double] {
                guard let estimate else { return [] }
                let clamped = min(1, max(0, estimate.icc))
                return (2...5).compactMap { Reliability.spearmanBrown(clamped, k: $0) }
            }
        }
        let rows: [Row]
        let pulseNights: Int
        let pulseEstimate: Pulse?

        init(chronological: [NightSummary]) {
            let recent = Array(chronological.suffix(60))
            rows = HRVSeries.allCases.compactMap { series in
                let values = recent.compactMap { $0.hrv[series] }
                guard !values.isEmpty else { return nil }
                let counts = values.filter { $0.samples.count >= 2 && $0.samples.allSatisfy { $0.isFinite && $0 > 0 } }
                    .map { $0.samples.count }
                let mean = counts.isEmpty ? nil : Double(counts.reduce(0, +)) / Double(counts.count)
                return Row(series: series, count: counts.count, meanSamples: mean,
                           estimate: Reliability.hrv(recent, series: series))
            }
            pulseNights = recent.filter { $0.pulseOdd?.isFinite == true && $0.pulseEven?.isFinite == true }.count
            pulseEstimate = Reliability.pulse(recent)
        }
    }
}
