import Foundation

enum Statistics {
    /// Type 7, including both endpoints. Zero and negative values are valid.
    static func quantile(_ values: [Double], _ p: Double) -> Double? {
        guard !values.isEmpty, (0...1).contains(p) else { return nil }
        let sorted = values.sorted()
        let index = p * Double(sorted.count - 1)
        let lo = Int(index), hi = Int(ceil(index))
        return sorted[lo] + (index - Double(lo)) * (sorted[hi] - sorted[lo])
    }

    static func ranks(_ values: [Double]) -> [Double] {
        let indices = values.indices.sorted { values[$0] < values[$1] }
        var result = Array(repeating: 0.0, count: indices.count)
        var first = 0
        while first < indices.count {
            var end = first + 1
            while end < indices.count && values[indices[end]] == values[indices[first]] { end += 1 }
            let rank = Double(first + 1 + end) / 2
            for i in first..<end { result[indices[i]] = rank }
            first = end
        }
        return result
    }

    static func spearman(_ x: [Double], _ y: [Double]) -> Double? {
        pearson(ranks(x), ranks(y))
    }

    static func pearson(_ x: [Double], _ y: [Double]) -> Double? {
        guard x.count == y.count, x.count >= 2,
              x.contains(where: { $0 != x[0] }), y.contains(where: { $0 != y[0] }) else { return nil }
        let mx = x.reduce(0, +) / Double(x.count), my = y.reduce(0, +) / Double(y.count)
        var xx = 0.0, yy = 0.0, xy = 0.0
        for i in x.indices {
            let a = x[i] - mx, b = y[i] - my
            xx += a * a
            yy += b * b
            xy += a * b
        }
        guard xx > 0, yy > 0 else { return nil }
        return min(1, max(-1, xy / sqrt(xx * yy)))
    }
}
