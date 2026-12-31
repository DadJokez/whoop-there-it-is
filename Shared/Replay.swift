import Foundation

protocol MorningAlgorithm {
    static var id: String { get }
    static var lookback: Int { get }
    static func evaluate(current: NightSummary, prior: [NightSummary]) -> MorningOutcome
}

enum AbstainReason: String, CaseIterable {
    case noSleep = "No Watch sleep"
    case shortRecording = "Short recording"
    case tooFewHRV = "Too few HRV readings"
    case tooClose = "HRV readings too close"
    case pulseGaps = "Pulse gaps"
    case buildingBaseline = "Building baseline"
}

struct MorningOutcome {
    let score: Int?
    let abstain: AbstainReason?
    let floorBound: Set<String>
    var hrvTrend: MorningV2.State?
    var pulseTrend: MorningV2.State?
    var provisional = false
}

extension Morning: MorningAlgorithm {
    static let id = "morning-v1"
    static let lookback = 28

    static func evaluate(current: NightSummary, prior: [NightSummary]) -> MorningOutcome {
        let morning = assess(current: current, prior: prior)
        var floors = Set<String>()
        if morning.hrv.floorBound { floors.insert("HRV") }
        if morning.pulse.floorBound { floors.insert("Pulse") }
        return MorningOutcome(score: morning.score, abstain: morning.abstention, floorBound: floors)
    }
}

struct ReplayPeriod {
    static let options = [90, 180, 365]
    static let defaultDays = 180
    static let padding = 60
    let days: Int
    let dates: [Date]
    let queryRange: DateInterval
    let calendar: Calendar

    init(days: Int, now: Date, calendar: Calendar) {
        self.days = days
        self.calendar = calendar
        let today = calendar.startOfDay(for: now)
        let count = days + Self.padding
        dates = (-count ..< 0).map { calendar.date(byAdding: .day, value: $0, to: today)! }
        // Include the bedtime preceding the first padded wake date.
        queryRange = DateInterval(start: calendar.date(byAdding: .day, value: -count - 1, to: today)!, end: today)
    }

    /// Scope each batch's raw pulse stream to a maximum of 14 wake dates.
    func summaries(sleep: SleepWindows, sdnn: [VitalSample], now: Date, vitals: OvernightVitals? = nil,
                   readPulse: ([DateInterval]) async throws -> [VitalSample]) async throws -> [NightSummary] {
        try await Self.summaries(dates: dates, sleep: sleep, sdnn: sdnn, now: now, vitals: vitals, readPulse: readPulse)
    }

    static func summaries(dates: [Date], sleep: SleepWindows, sdnn: [VitalSample], now: Date, vitals: OvernightVitals? = nil,
                          readPulse: ([DateInterval]) async throws -> [VitalSample]) async throws -> [NightSummary] {
        var nights: [NightSummary] = []
        for start in stride(from: 0, to: dates.count, by: 14) {
            try Task.checkCancellation()
            let batch = Array(dates[start...].prefix(14))
            let windows = batch.flatMap { sleep.main[$0] ?? [] }
            let samples = windows.isEmpty ? [] : try await readPulse(windows)
            try Task.checkCancellation()
            nights += NightSummary.build(dates: batch, sleep: sleep, sdnn: sdnn,
                                         pulse: WatchPulse(samples, now: now), now: now, vitals: vitals)
        }
        return nights
    }
}

struct ReplaySampling {
    enum Band: String, CaseIterable {
        case all = "All Watch nights", short = "Under 6 h", medium = "6–7.5 h", long = "Over 7.5 h"
    }
    let band: Band
    let counts: [Int]
    var count: Int { counts.reduce(0, +) }
    var shares: [Double]? { count > 0 ? counts.map { Double($0) / Double(count) } : nil }

    init(_ band: Band, nights: [NightSummary]) {
        self.band = band
        var bins = Array(repeating: 0, count: 6)
        for night in nights {
            guard let minutes = night.minutes else { continue }
            let group: Band = minutes < 360 ? .short : (minutes <= 450 ? .medium : .long)
            if band == .all || group == band { bins[min(5, night.hrv[.sdnn]?.samples.count ?? 0)] += 1 }
        }
        counts = bins
    }
}

struct ReplayReport {
    static let registered: [MorningAlgorithm.Type] = [Morning.self, MorningV2.self]
    static let percentiles = [5, 25, 50, 75, 95]

    struct Series {
        let id: String
        let scored: Int
        let abstentions: [AbstainReason: Int]
        let quantiles: [Double?]
        let medianChange: Double?
        let lagOne: Double?
        let consecutive: Int
        let floorShares: [String: Double]
        let hrvTrends: [MorningV2.State: Int]
        let pulseTrends: [MorningV2.State: Int]
        let provisional: Int

        init(id: String, outcomes: [MorningOutcome]) {
            self.id = id
            let scores = outcomes.compactMap { $0.score.map(Double.init) }
            scored = scores.count
            provisional = outcomes.filter(\.provisional).count
            hrvTrends = Dictionary(grouping: outcomes.compactMap(\.hrvTrend), by: { $0 }).mapValues(\.count)
            pulseTrends = Dictionary(grouping: outcomes.compactMap(\.pulseTrend), by: { $0 }).mapValues(\.count)
            abstentions = Dictionary(grouping: outcomes.compactMap(\.abstain), by: { $0 }).mapValues(\.count)
            quantiles = ReplayReport.percentiles.map { Statistics.quantile(scores, Double($0) / 100) }
            let adjacent = ReplayReport.pairs(outcomes, outcomes.dropFirst())
            consecutive = adjacent.count
            medianChange = Statistics.quantile(adjacent.map { abs($0.0 - $0.1) }, 0.5)
            lagOne = Statistics.spearman(adjacent.map(\.0), adjacent.map(\.1))
            var bound: [String: Int] = ["HRV": 0, "Pulse": 0]
            for outcome in outcomes where outcome.score != nil {
                for floor in outcome.floorBound { bound[floor, default: 0] += 1 }
            }
            floorShares = scores.isEmpty ? [:] : bound.mapValues { Double($0) / Double(scores.count) }
        }
    }

    struct Comparison {
        let first: String
        let second: String
        let count: Int
        let correlation: Double?
        let largeDifferences: Int
    }

    let days: Int
    let watchNights: Int
    let series: [Series]
    let comparisons: [Comparison]
    let sampling: [ReplaySampling]
    let reliability: Reliability.Audit
    let flags: NightFlags.Frequencies

    private static func pairs(_ a: [MorningOutcome], _ b: ArraySlice<MorningOutcome>) -> [(Double, Double)] {
        zip(a, b).compactMap { left, right in
            guard let x = left.score, let y = right.score else { return nil }
            return (Double(x), Double(y))
        }
    }

    /// One entry per wake date, including empty dates. A missing night breaks both adjacent pairs.
    init(period: ReplayPeriod, nights: [NightSummary],
         algorithms: [MorningAlgorithm.Type] = registered) throws {
        guard nights.map(\.wakeDate) == period.dates else { throw ReplayError.incomplete }
        days = period.days
        let measured = Array(nights.suffix(period.days))
        reliability = Reliability.Audit(chronological: measured)
        flags = try NightFlags.Frequencies((ReplayPeriod.padding..<nights.count).map { i in
            try Task.checkCancellation()
            return NightFlags(current: nights[i], prior: Array(nights[(i - 28)..<i]), calendar: period.calendar)
        })
        watchNights = measured.filter { $0.minutes != nil }.count
        sampling = ReplaySampling.Band.allCases.map { ReplaySampling($0, nights: measured) }
        var results: [[MorningOutcome]] = []
        var summaries: [Series] = [], pairs: [Comparison] = []
        for algorithm in algorithms {
            guard (0...ReplayPeriod.padding).contains(algorithm.lookback) else { throw ReplayError.incomplete }
            let outcomes = try (ReplayPeriod.padding..<nights.count).map { i in
                try Task.checkCancellation()
                return algorithm.evaluate(current: nights[i], prior: Array(nights[(i - algorithm.lookback)..<i]))
            }
            for (index, previous) in results.enumerated() {
                let shared = Self.pairs(previous, outcomes[...])
                let correlation = Statistics.spearman(shared.map(\.0), shared.map(\.1))
                pairs.append(Comparison(first: algorithms[index].id, second: algorithm.id, count: shared.count,
                                        correlation: correlation, largeDifferences: shared.filter { abs($0.0 - $0.1) >= 25 }.count))
            }
            results.append(outcomes)
            summaries.append(Series(id: algorithm.id, outcomes: outcomes))
        }
        try Task.checkCancellation()
        series = summaries
        comparisons = pairs
    }

    enum ReplayError: Error { case incomplete }
}

/// The sheet owns this state. A late completion cannot publish after cancellation or a restart.
struct ReplayRun {
    private(set) var token = 0
    private(set) var isRunning = false
    private(set) var report: ReplayReport?
    private(set) var failed = false

    mutating func start() {
        cancel()
        isRunning = true
    }

    mutating func cancel() {
        token += 1
        isRunning = false
        report = nil
        failed = false
    }

    mutating func finish(_ result: ReplayReport?, for request: Int) {
        guard request == token, isRunning else { return }
        isRunning = false
        report = result
        failed = result == nil
    }
}
