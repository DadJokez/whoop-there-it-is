import Foundation

/// The audit is independent of recovery, training totals and the widget snapshot.
enum CoverageMetric: String, CaseIterable, Identifiable {
    case sleep = "Sleep"
    case pulse = "Heart rate"
    case sdnn = "HRV · SDNN"
    case rmssd = "HRV · RMSSD"
    case respiration = "Respiratory rate"
    case temperature = "Wrist temperature"
    case resting = "Resting heart rate"
    case steps = "Steps"
    case flights = "Flights climbed"
    case exercise = "Exercise minutes"
    case physical = "Physical effort · METs"
    case workouts = "Workouts"
    case effort = "Workout effort"
    case estimate = "Estimated effort"

    var id: Self { self }
    static let nightly: [Self] = [.sleep, .sdnn, .rmssd, .pulse, .respiration, .temperature]
    static let daily: [Self] = [.resting, .steps, .flights, .exercise, .physical]
}

struct CoverageSource: Hashable {
    let label: String
    let isWatch: Bool

    static let ultra = Self(label: "Apple Watch Ultra 3", isWatch: true)
    static let manual = Self(label: "Manual entry", isWatch: false)

    // The source revision identifies the writer. Prefer metadata for the generating device.
    static func sensor(product: String?, hardware: String?, model: String?, manufacturer: String?,
                       manual: Bool, deviceName: String? = nil, nonWrist: Bool = false,
                       appleWriter: Bool = false) -> Self {
        if manual { return .manual }
        // Save only fixed category labels. Device names can contain personal information.
        let hints = [model, hardware, deviceName].compactMap { $0?.lowercased() }
        if hints.contains(where: { $0.contains("airpods") }) { return Self(label: "AirPods", isWatch: false) }
        if hints.contains(where: { $0.contains("powerbeats") }) { return Self(label: "Powerbeats", isWatch: false) }
        if nonWrist { return Self(label: "Non-wrist sensor", isWatch: false) }
        let product = product?.lowercased()
        let hardware = hardware?.lowercased()
        let model = model?.lowercased()
        let writer = product?.hasPrefix("watch") == true
        let watchHardware = hardware?.hasPrefix("watch") == true
        let maker = manufacturer?.lowercased().trimmingCharacters(in: .whitespaces)
        let apple = ["apple", "apple inc.", "apple inc"].contains(maker ?? "")
        if let maker, !maker.isEmpty, !apple { return Self(label: "Other device", isWatch: false) }
        let watchModel = model == "watch" || model?.hasPrefix("apple watch") == true
        if let model, !model.isEmpty, !watchModel {
            if model.contains("iphone") { return Self(label: "iPhone", isWatch: false) }
            if model.contains("headphone") { return Self(label: "Headphones", isWatch: false) }
            return Self(label: apple ? "Other Apple device" : "Other device", isWatch: false)
        }
        if writer, watchHardware, product != hardware {
            return Self(label: "Conflicting sources", isWatch: false)
        }
        // Apple-derived signals can lack HKDevice. Never promote a third-party
        // writer on watchOS to a sensor, or ignore contradictory device evidence.
        let appleDerived = appleWriter && writer && (hardware?.isEmpty != false || watchHardware || watchModel)
        if watchHardware || (watchModel && apple) || appleDerived {
            if (watchHardware ? hardware : product) == "watch7,12" { return .ultra }
            return Self(label: "Other or unspecified Watch", isWatch: true)
        }
        if writer { return Self(label: "Watch writer only", isWatch: false) }
        return Self(label: product?.hasPrefix("iphone") == true ? "iPhone" : "Unclear source", isWatch: false)
    }
}

struct CoverageSample: Hashable {
    let start: Date
    let end: Date
    let source: CoverageSource
    var fromSeries = false

    func fallsWithin(_ span: DateInterval) -> Bool {
        start >= span.start && start < span.end && end >= start && end <= span.end
    }
}

struct WorkoutRecord {
    let start: Date
    let end: Date
    let activity: String
    let recorder: String
    var pauses: [DateInterval] = []
    var ratings: Set<Double> = []
    var estimates: Set<Double> = []
    var preferredRatings: Set<Double> = []
    var zoneSeconds: Int?
    var isStrength = false

    var activeIntervals: [DateInterval] {
        guard end > start else { return [] }
        return SleepWindows.subtract(SleepWindows.merge(pauses), from: [DateInterval(start: start, end: end)])
    }

    // An edit can leave more than one linked value. Neither numeric order nor
    // the time of the workout establishes which one Health considers relevant.
    var rating: Double? {
        if ratings.count == 1 { return ratings.first }
        guard preferredRatings.count == 1, let value = preferredRatings.first,
              ratings.contains(value) else { return nil }
        return value
    }
}

struct AuditInput {
    var heartbeat: [CoverageSample]?
    var samples: [CoverageMetric: [CoverageSample]] = [:]
    var awake: [CoverageSample] = []
    var otherSleepEnds: [Date] = []
    var workouts: [WorkoutRecord] = []
    var unavailable: [CoverageMetric: String] = [:]
    var limitedSince: [CoverageMetric: Date] = [:]
}

/// Only series envelopes are needed. A reading can match many envelopes but earns one match.
struct BeatCoverage {
    let series: Int
    let matched: Int
    let readings: Int

    static func count(in spans: [DateInterval], series: [CoverageSample], sdnn: [CoverageSample]) -> BeatCoverage {
        let inside = series.filter { sample in
            sample.source.isWatch && sample.start < sample.end && spans.contains(where: sample.fallsWithin)
        }
        let readings = sdnn.filter { $0.source.isWatch && spans.contains(where: $0.fallsWithin) }
        let matched = readings.count { reading in
            inside.contains { envelope in
                if reading.start == reading.end {
                    return envelope.start <= reading.start && reading.start < envelope.end
                }
                return reading.start < envelope.end && reading.end > envelope.start
            }
        }
        return BeatCoverage(series: inside.count, matched: matched, readings: readings.count)
    }

    var summary: String {
        guard readings > 0 else { return "No visible overnight HRV readings" }
        let percent = Int((100 * Double(matched) / Double(readings)).rounded())
        return "Beat-to-beat data for \(matched) of \(readings) overnight HRV readings (\(percent)%)"
    }
}

enum SleepGap: String, CaseIterable {
    case limited = "History limited by Health access"
    case noRecords = "No visible sleep records ended on this date"
    case noAsleep = "Records ended here without an asleep stage"
    case otherSource = "Only other sources had asleep stages ending here"
    case nextMorning = "All Watch stages ending here belong to the next wake date"
    case secondary = "Watch stages include a shorter sleep on the next wake date"
    case awakeOverlap = "Watch stages were fully covered by awake records"
    case noEpisode = "Watch stages ended here without a matching wake date"
}

struct CoverageDay: Identifiable {
    let id: Date
    var beats: BeatCoverage?
    var sleepMinutes: Int?
    var sleepGap: SleepGap?
    var otherSleepMinutes = 0
    var earlyWatchPulse = false
    var counts: [CoverageMetric: Int] = [:]
    var pulseBins = 0
    var sleepBins = 0
}

struct WorkoutCoverage: Identifiable {
    let id: Int
    let record: WorkoutRecord
    let pulse: PulseCoverage
    var activeBins: Int { pulse.total }
    var pulseBins: Int { pulse.watch }
    let overlapSeconds: Int
    var overlaps: Bool { overlapSeconds > 0 }
}

struct PulseCoverage {
    let total: Int
    let observed: Int
    let watch: Int
    let bySource: [String: Int]
    let seriesBins: Int
    let sharedBins: Int

    var outsideWatch: Int { observed - watch }
    var missing: Int { total - observed }
}

struct CoverageReport {
    let checked: Date
    let days: [CoverageDay]
    let today: Date
    let workouts: [WorkoutCoverage]
    let sources: [CoverageMetric: [String: Int]]
    let unavailable: [CoverageMetric: String]
    let limitedSince: [CoverageMetric: Date]

    var beatSummary: String {
        let visible = days.compactMap(\.beats)
        guard !visible.isEmpty else { return "No visible samples" }
        guard unavailable[.sdnn] == nil else { return "Overnight HRV unavailable" }
        return BeatCoverage(series: visible.reduce(0) { $0 + $1.series },
                            matched: visible.reduce(0) { $0 + $1.matched },
                            readings: visible.reduce(0) { $0 + $1.readings }).summary
    }

    func observed(_ metric: CoverageMetric, minimum: Int = 1) -> Int {
        days.filter { ($0.counts[metric] ?? 0) >= minimum }.count
    }
}

enum CoverageMath {
    static func range(now: Date, calendar: Calendar) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        return DateInterval(start: calendar.date(byAdding: .day, value: -28, to: today)!, end: today)
    }

    // Each occupied bin is counted once regardless of sampling frequency. Exclude gaps.
    private static func bins(_ windows: [DateInterval], pulse: [CoverageSample],
                             origin: Date, seconds: Double) -> PulseCoverage {
        var all = Set<Int>(), observed = Set<Int>(), watch = Set<Int>(), series = Set<Int>()
        var sources: [String: Set<Int>] = [:]
        var shared = Set<Int>()
        for span in windows {
            let lower = Int(span.start.timeIntervalSince(origin) / seconds)
            let upper = Int(ceil(span.end.timeIntervalSince(origin) / seconds))
            all.formUnion(lower..<upper)
            // Locate this interval instead of scanning the entire month for each sleep fragment.
            var i = pulse.startIndex, end = pulse.endIndex
            while i < end {
                let mid = i + (end - i) / 2
                if pulse[mid].start < span.start { i = mid + 1 } else { end = mid }
            }
            while i < pulse.endIndex && pulse[i].start < span.end {
                let point = pulse[i]
                let index = Int(point.start.timeIntervalSince(origin) / seconds)
                let newSource = sources[point.source.label, default: []].insert(index).inserted
                if !observed.insert(index).inserted && newSource { shared.insert(index) }
                if point.source.isWatch { watch.insert(index) }
                if point.fromSeries { series.insert(index) }
                i += 1
            }
        }
        return PulseCoverage(total: all.count, observed: observed.count, watch: watch.count,
                             bySource: sources.mapValues(\.count), seriesBins: series.count, sharedBins: shared.count)
    }

    static func report(_ input: AuditInput, now: Date, calendar: Calendar) -> CoverageReport {
        let period = range(now: now, calendar: calendar)
        var sources: [CoverageMetric: [String: Int]] = [:]
        var watch: [CoverageMetric: [CoverageSample]] = [:]
        for (metric, samples) in input.samples where input.unavailable[metric] == nil {
            for sample in samples where sample.start < period.end && sample.end >= period.start {
                // Sleep can start the night before the reporting period.
                if sample.start >= period.start || metric == .sleep {
                    sources[metric, default: [:]][sample.source.label, default: 0] += 1
                }
            }
            if metric != .pulse { watch[metric] = samples.filter { $0.source.isWatch } }
        }
        let sleep = WatchHistory.sleep(asleep: watch[.sleep] ?? [], awake: input.awake, now: now, calendar: calendar)
        let series = (input.heartbeat ?? []).filter {
            $0.source.isWatch && $0.start < $0.end && $0.end <= period.end
                && ($0.end > period.start || sleep.main[period.start]?.contains(where: $0.fallsWithin) == true)
        }
        let pulse = input.unavailable[.pulse] == nil
            ? (input.samples[.pulse] ?? []).filter { $0.source != .manual && $0.start < now }.sorted { $0.start < $1.start }
            : []
        // These are raw local end dates, before stage merging or source filtering.
        // A bedtime fragment can belong to the next wake date. Never infer sleep from pulse.
        let sleepEnds = Dictionary(grouping: input.samples[.sleep] ?? []) { calendar.startOfDay(for: $0.end) }
        let otherEnds = Set((input.otherSleepEnds + input.awake.map(\.end)).map { calendar.startOfDay(for: $0) })
        let days = (0..<28).map { index -> CoverageDay in
            let date = calendar.date(byAdding: .day, value: index, to: period.start)!
            let next = calendar.date(byAdding: .day, value: 1, to: date)!
            var day = CoverageDay(id: date)
            for metric in CoverageMetric.daily {
                day.counts[metric] = watch[metric]?.count { $0.start >= date && $0.start < next } ?? 0
            }
            guard input.unavailable[.sleep] == nil else { return day }
            guard let spans = sleep.main[date], let first = spans.first else {
                let ends = sleepEnds[date] ?? []
                let watchEnds = ends.filter { $0.source.isWatch }
                if let limit = input.limitedSince[.sleep], limit > date { day.sleepGap = .limited }
                else if !watchEnds.isEmpty {
                    let stages = watchEnds.filter { $0.end > $0.start }.map { DateInterval(start: $0.start, end: $0.end) }
                    let usable = SleepWindows.subtract(sleep.awake, from: SleepWindows.merge(stages))
                    if usable.isEmpty { day.sleepGap = .awakeOverlap }
                    else if SleepWindows.subtract(sleep.main[next] ?? [], from: usable).isEmpty {
                        day.sleepGap = .nextMorning
                    } else if SleepWindows.subtract(sleep.all[next] ?? [], from: usable).isEmpty {
                        day.sleepGap = .secondary
                    } else { day.sleepGap = .noEpisode }
                }
                else if !ends.isEmpty { day.sleepGap = .otherSource }
                else { day.sleepGap = otherEnds.contains(date) ? .noAsleep : .noRecords }
                if let six = calendar.date(bySettingHour: 6, minute: 0, second: 0, of: date) {
                    day.earlyWatchPulse = bins([DateInterval(start: date, end: six)], pulse: pulse,
                                               origin: date, seconds: 900).watch > 0
                }
                return day
            }
            let main = SleepWindows.duration(spans)
            day.sleepMinutes = Int((main / 60).rounded())
            day.otherSleepMinutes = Int(((SleepWindows.duration(sleep.all[date] ?? []) - main) / 60).rounded())
            day.counts[.sleep] = 1
            if !series.isEmpty {
                day.beats = BeatCoverage.count(in: spans, series: series, sdnn: watch[.sdnn] ?? [])
            }
            for metric in CoverageMetric.nightly where metric != .sleep && metric != .pulse {
                day.counts[metric] = watch[metric]?.count { sample in
                    spans.contains { span in
                        if metric == .temperature {
                            // Temperature can summarize a whole sleep episode.
                            return sample.start < span.end && (sample.end > span.start || sample.start >= span.start)
                        }
                        return sample.fallsWithin(span)
                    }
                } ?? 0
            }
            let coverage = bins(spans, pulse: pulse, origin: first.start, seconds: 900)
            day.counts[.pulse] = coverage.watch
            day.pulseBins = coverage.watch
            day.sleepBins = coverage.total
            return day
        }

        let records = input.workouts.filter {
            input.unavailable[.workouts] == nil &&
            $0.start >= period.start && $0.start < now && $0.end > $0.start && $0.end <= now
        }.sorted { $0.start > $1.start }
        let workouts = records.enumerated().map { index, record -> WorkoutCoverage in
            let coverage = bins(record.activeIntervals, pulse: pulse, origin: record.start, seconds: 60)
            let overlaps = records.indices.compactMap { other -> DateInterval? in
                guard other != index else { return nil }
                let start = max(records[other].start, record.start)
                let end = min(records[other].end, record.end)
                return start < end ? DateInterval(start: start, end: end) : nil
            }
            return WorkoutCoverage(id: index, record: record, pulse: coverage,
                                   overlapSeconds: Int(ceil(SleepWindows.duration(SleepWindows.merge(overlaps)))))
        }
        return CoverageReport(checked: now, days: days, today: period.end, workouts: workouts,
                              sources: sources, unavailable: input.unavailable, limitedSince: input.limitedSince)
    }
}
