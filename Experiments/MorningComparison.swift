import Foundation

/// Synthetic inputs only. Previous nights are ordered oldest to newest, one per date
/// including missed nights. Each fixture has one Watch source and uses only SDNN.
@main struct MorningComparison {
    struct Night {
        var minutes: Double?
        var pulseBins: [[Double]]
        var sdnn: [Double]

        // These fixtures use 15-minute intervals. A burst in a single interval has one vote.
        func pulseMedian(minimumCoverage: Double) -> Double? {
            let bins = pulseBins.map(RecoveryMath.median)
            let readings = bins.compactMap { $0 }
            guard bins.count >= 3, Double(readings.count) >= minimumCoverage * Double(bins.count) else { return nil }
            for third in 0..<3 {
                let start = third * bins.count / 3
                let end = (third + 1) * bins.count / 3
                guard bins[start..<end].contains(where: { $0 != nil }) else { return nil }
            }
            return RecoveryMath.median(readings)
        }

        var pulse: Double? { pulseMedian(minimumCoverage: 0.5) }

        var hrv: Double? {
            let readings = sdnn.filter { $0.isFinite && $0 > 0 }
            return readings.count >= 2 ? RecoveryMath.median(readings) : nil
        }
    }

    static func change(_ key: KeyPath<Night, Double?>, last: Night, prior: [Night]) -> Double? {
        let values = prior.suffix(28).compactMap { $0[keyPath: key] }.filter { $0.isFinite && $0 > 0 }
        guard let current = last[keyPath: key], current.isFinite, current > 0,
              values.count >= 14, let usual = RecoveryMath.median(values) else { return nil }
        return current - usual
    }

    static func main() {
        let usual = Night(minutes: 450, pulseBins: Array(repeating: [54], count: 30), sdnn: [49, 51])
        let missed = Night(minutes: nil, pulseBins: [], sdnn: [])
        let early = Array(repeating: [54.0], count: 12)
        let later = Array(repeating: [56.0], count: 13)
        let burst = Array(repeating: 70.0, count: 30)
        let sparse = Night(minutes: 390, pulseBins: early + later + [burst], sdnn: [52])
        let prior = Array(repeating: usual, count: 14) + Array(repeating: missed, count: 14)
        precondition(RecoveryMath.median(sparse.pulseBins.flatMap { $0 }) == 70)
        precondition(change(\.minutes, last: sparse, prior: prior) == -60)
        precondition(change(\.pulse, last: sparse, prior: prior) == 2)
        precondition(change(\.hrv, last: sparse, prior: prior) == nil)
        precondition(change(\.hrv, last: usual, prior: prior) == 0)
        precondition(change(\.hrv, last: usual, prior: prior + [missed]) == nil)
        precondition(change(\.pulse, last: missed, prior: prior) == nil)
        let uneven = Night(minutes: 90, pulseBins: [[50], [], [52], [], [54], []], sdnn: [45, .nan])
        precondition(uneven.pulse == 52 && uneven.pulseMedian(minimumCoverage: 0.75) == nil)
        precondition(uneven.hrv == nil)
        let gap = Night(minutes: 90, pulseBins: [[50], [50], [52], [52], [], []], sdnn: [])
        precondition(gap.pulse == nil)
        precondition(change(\.minutes, last: gap, prior: prior) != nil)
        print("Synthetic morning · sleep −60 min, sleeping pulse +2 bpm, one SDNN sample left unscored")
        print("Equal time bins limited the burst to one vote. A missing final third withheld pulse only.")
        print("Dropping below 14 eligible nights withholds the comparison without changing the HRV source.")
    }
}
