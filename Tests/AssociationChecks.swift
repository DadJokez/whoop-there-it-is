import Foundation

func checkAssociations(calendar: Calendar) throws {
    let golden = Statistics.spearman([1, 2, 2, 3, 4, 5], [40, 35, 55, 50, 70, 65])!
    precondition(abs(golden - 0.753702) < 0.000001)
    let interval = Association.interval(rho: 0.5, n: 47)!
    precondition(abs(interval.low - 0.2858) < 0.00005 && abs(interval.high - 0.6666) < 0.00005)
    precondition(Statistics.ranks([2, 1, 4, 2]) == [2.5, 1, 4, 2.5])
    precondition(Association.interval(rho: 1, n: 20) == .init(low: 1, high: 1))
    precondition(Association.interval(rho: -1, n: 20) == .init(low: -1, high: -1))
    precondition(Association.interval(rho: 0.5, n: 3) == nil)
    let periodic = (0..<70).map { i in
        Association.Pair(day: i, outcome: Double(i % 7), score: Double(10 * (i % 7)))
    }
    let repeatWeek = try Association.Summary(periodic, length: 70)
    precondition(repeatWeek.rho == 1 && repeatWeek.shift?.used == 57 && repeatWeek.shift?.extreme == 9)
    precondition(abs(repeatWeek.shift!.p! - 10.0 / 58) < 1e-12)
    let opposite = (0..<70).map { i in
        Association.Pair(day: i, outcome: Double(i % 2), score: Double(i % 2))
    }
    let alternating = try Association.Summary(opposite, length: 70)
    precondition(alternating.shift?.p == 1 && alternating.shift?.extreme == 57)
    let nonPeriodic = (0..<100).map { i in
        let value = Double((i * 37 + 17) % 101)
        return Association.Pair(day: i, outcome: value, score: -value)
    }
    let strong = try Association.Summary(nonPeriodic, length: 100)
    precondition(strong.rho == -1 && strong.shift?.used == 87 && strong.shift?.extreme == 0)
    precondition(abs(strong.shift!.p! - 1.0 / 88) < 1e-12)
    let constant = try Association.Summary((0..<20).map { .init(day: $0, outcome: 1, score: Double($0)) }, length: 20)
    precondition(constant.rho == nil && constant.shift == nil && constant.explanation == "Too little variation for a correlation.")

    let start = calendar.startOfDay(for: ISO8601DateFormatter().date(from: "2026-03-02T12:00:00Z")!)
    func entry(_ day: Int, _ scores: [String: Int], _ blinded: Bool?) -> CheckIn {
        let date = calendar.date(byAdding: .day, value: day, to: start)!
        return CheckIn(day: date, feeling: day % 5 + 1, scores: scores, blinded: blinded, recordedAt: date)
    }
    let values = (0..<25).map { i -> CheckIn in
        var scores = ["v1": i, "other": 100 - i]
        if [2, 6, 10, 14, 18].contains(i) { scores["v1"] = nil }
        return entry(i, scores, i == 1 ? nil : i >= 21 ? false : true)
    }
    let rows = try Association.checkIns(values.reversed(), calendar: calendar)
    precondition(rows.map(\.id) == ["other", "v1"])
    let v1 = rows[1]
    precondition(v1.all.n == 20 && v1.all.rho != nil && v1.all.interval != nil && v1.all.explanation == nil)
    // Shift pair counts for s=7...18 are 15,18,16,15,15,17,17,15,15,16,18,15.
    precondition(v1.all.shift?.used == 6 && v1.all.shift?.insufficient == 6 && v1.all.shift?.constant == 0)
    precondition(v1.blinded.n == 15 && v1.blinded.rho == nil && v1.blinded.interval == nil)
    precondition(rows[0].blinded.n == 20 && rows[0].all.n == 25 && rows[0].blinded.shift?.used == 0)
    precondition(rows[0].blinded.shift?.insufficient == 12 && rows[0].blinded.shift?.p == nil)
    let fewer = try Association.checkIns(Array(values.dropLast()), calendar: calendar)[1].all
    precondition(fewer.n == 19 && fewer.rho == nil && fewer.shift == nil && fewer.interval == nil)
    precondition(fewer.explanation == "About 47 paired mornings are needed to detect a moderate link (ρ = 0.4) with 80% power; about 85 for ρ = 0.3.")
    let unscored = try Association.checkIns([entry(0, [:], nil)], calendar: calendar)
    precondition(unscored.isEmpty)
    let extended = try Association.checkIns(values + [entry(30, [:], false)], calendar: calendar)
    precondition(extended[0].all.n == 25)
    let tests = extended[0].all.shift!
    precondition(tests.used + tests.insufficient + tests.constant == 18)
    let sparse = try Association.checkIns(values.filter { $0.scores["v1"] != nil }, calendar: calendar)
    precondition(sparse[1].all.shift?.used == 6 && sparse[1].all.shift?.insufficient == 6)
    let older = try Association.checkIns((0..<42).map { entry($0, ["v1": $0], nil) }, calendar: calendar)
    precondition(older[0].all.n == 42 && older[0].blinded.n == 0)
    print("Check-in association vectors, confidence interval, shifts, gaps and blinded strata passed.")
}
