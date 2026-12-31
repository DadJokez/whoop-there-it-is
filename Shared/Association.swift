import Foundation

enum Association {
    static let guidance = "About 47 paired mornings are needed to detect a moderate link (ρ = 0.4) with 80% power; about 85 for ρ = 0.3."
    static let caveat = "Observational only. Unblinded answers can be influenced by the score."

    struct Pair {
        let day: Int
        let outcome: Double
        let score: Double
    }

    struct Interval: Equatable {
        let low: Double
        let high: Double
    }

    static func interval(rho: Double, n: Int) -> Interval? {
        guard n > 3, (-1...1).contains(rho) else { return nil }
        let margin = 1.645 * sqrt(1.06 / Double(n - 3))
        return Interval(low: tanh(atanh(rho) - margin), high: tanh(atanh(rho) + margin))
    }

    struct ShiftTest {
        let used: Int
        let insufficient: Int
        let constant: Int
        let extreme: Int

        var p: Double? { used == 0 ? nil : Double(1 + extreme) / Double(1 + used) }
    }

    /// Preserve calendar gaps. Re-rank after each shift when the paired subset changes.
    static func shifts(_ pairs: [Pair], length: Int, rho: Double) throws -> ShiftTest {
        var used = 0, insufficient = 0, constant = 0, extreme = 0
        if length >= 14 {
            let scores = Dictionary(pairs.map { ($0.day, $0.score) }, uniquingKeysWith: { first, _ in first })
            let dense = scores.count == length && pairs.count == length
            let xRanks = dense ? Statistics.ranks(pairs.map(\.outcome)) : []
            let yRanks = dense ? Statistics.ranks(pairs.map(\.score)) : []
            for shift in 7...(length - 7) {
                try Task.checkCancellation()
                let shifted: Double?
                if dense {
                    let cut = yRanks.index(yRanks.startIndex, offsetBy: shift)
                    let rotated = Array(yRanks[cut...]) + yRanks[..<cut]
                    shifted = Statistics.pearson(xRanks, rotated)
                } else {
                    var x: [Double] = [], y: [Double] = []
                    for pair in pairs {
                        guard let value = scores[(pair.day + shift) % length] else { continue }
                        x.append(pair.outcome)
                        y.append(value)
                    }
                    guard x.count * 5 >= pairs.count * 4 else { insufficient += 1; continue }
                    shifted = Statistics.spearman(x, y)
                }
                guard let shifted else { constant += 1; continue }
                used += 1
                if abs(shifted) >= abs(rho) { extreme += 1 }
            }
        }
        return ShiftTest(used: used, insufficient: insufficient, constant: constant, extreme: extreme)
    }

    struct Summary {
        let n: Int
        let rho: Double?
        let interval: Interval?
        let shift: ShiftTest?

        var explanation: String? {
            if n < 20 { return Association.guidance }
            return rho == nil ? "Too little variation for a correlation." : nil
        }

        init(_ pairs: [Pair], length: Int) throws {
            n = pairs.count
            guard n >= 20, let correlation = Statistics.spearman(pairs.map(\.outcome), pairs.map(\.score)) else {
                rho = nil
                interval = nil
                shift = nil
                return
            }
            rho = correlation
            interval = Association.interval(rho: correlation, n: pairs.count)
            shift = try Association.shifts(pairs.sorted { $0.day < $1.day }, length: length, rho: correlation)
        }
    }

    struct Row {
        let id: String
        let all: Summary
        let blinded: Summary
    }

    static func checkIns(_ entries: [CheckIn], calendar: Calendar) throws -> [Row] {
        let ordered = entries.sorted { $0.day < $1.day }
        guard let start = ordered.first?.day, let last = ordered.last?.day else { return [] }
        let first = calendar.startOfDay(for: start)
        func offset(_ date: Date) -> Int {
            calendar.dateComponents([.day], from: first, to: calendar.startOfDay(for: date)).day!
        }
        let length = offset(last) + 1
        let ids = Set(ordered.flatMap { $0.scores.keys }).sorted()
        return try ids.map { id in
            var all: [Pair] = [], blinded: [Pair] = []
            for entry in ordered {
                guard let score = entry.scores[id] else { continue }
                let pair = Pair(day: offset(entry.day), outcome: Double(entry.feeling), score: Double(score))
                all.append(pair)
                if entry.blinded == true { blinded.append(pair) }
            }
            return try Row(id: id, all: Summary(all, length: length), blinded: Summary(blinded, length: length))
        }
    }
}
