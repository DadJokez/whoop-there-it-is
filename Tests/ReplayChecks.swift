import Foundation

private enum Probe: MorningAlgorithm {
    static let id = "synthetic"
    static let lookback = 60
    static func evaluate(current: NightSummary, prior: [NightSummary]) -> MorningOutcome {
        precondition(prior.count == 60 && prior.last!.wakeDate < current.wakeDate)
        precondition(prior.last!.otherMinutes + 1 == current.otherMinutes)
        let value = [10, 30, 75, 50, 74, 40][(current.otherMinutes - 60) % 6]
        return MorningOutcome(score: value, abstain: nil, floorBound: [])
    }
}

private enum SecondProbe: MorningAlgorithm {
    static let id = "comparison"
    static let lookback = 2
    static func evaluate(current: NightSummary, prior: [NightSummary]) -> MorningOutcome {
        precondition(prior.count == 2 && prior[0].otherMinutes == current.otherMinutes - 2)
        let value: Int? = [35, 54, nil, 50, 49, 15][(current.otherMinutes - 60) % 6]
        return MorningOutcome(score: value, abstain: value == nil ? .noSleep : nil, floorBound: ["Pulse"])
    }
}

func checkReplay(now: Date, calendar: Calendar) async throws {
    let series = [0.0, 10, 20, 40]
    precondition(Statistics.quantile([], 0.5) == nil && Statistics.quantile([9], 0.95) == 9)
    precondition(Statistics.quantile(series, 0) == 0 && Statistics.quantile(series, 1) == 40)
    precondition(Statistics.quantile(series, 0.25) == 7.5 && Statistics.quantile(series, 0.75) == 25)
    precondition(Statistics.quantile([1, 5, 2, 2, 3], 0.25) == 2)
    precondition(Statistics.ranks([9, 5, 9, 7, 9]) == [4, 1, 4, 2, 4])
    precondition(Statistics.spearman([1, 1, 1], [1, 2, 3]) == nil)
    precondition(Statistics.spearman([], []) == nil && Statistics.spearman([1, 2], [0]) == nil)
    precondition(Statistics.spearman([1, 2, 3], [3, 2, 1]) == -1)
    // Centered ranks [-1.5,0,0,1.5] and [-1.5,0,1.5,0], dot 2.25 and squared lengths 4.5.
    precondition(Statistics.spearman([1, 2, 2, 9], [1, 3, 4, 3]) == 0.5)

    precondition(ReplayPeriod.options == [90, 180, 365] && ReplayPeriod.defaultDays == 180)
    for days in ReplayPeriod.options {
        let period = ReplayPeriod(days: days, now: now, calendar: calendar)
        let today = calendar.startOfDay(for: now)
        precondition(period.dates.count == days + 60 && period.queryRange.end == today)
        precondition(period.dates.last == calendar.date(byAdding: .day, value: -1, to: today))
        precondition(period.queryRange.start == calendar.date(byAdding: .day, value: -days - 61, to: today))
        precondition(period.dates.allSatisfy { $0 == calendar.startOfDay(for: $0) })
        let report = try ReplayReport(period: period, nights: period.example())
        precondition(report.days == days && report.watchNights < days && report.series[0].scored > 0)
    }

    let period = ReplayPeriod(days: 120, now: now, calendar: calendar)
    func night(_ index: Int, minutes: Int? = 420, samples: [Double] = [50, 50], span: Int = 15,
               pulse: Double? = 55) -> NightSummary {
        let day = period.dates[index]
        let hrv = HRVNight(samples: minutes == nil ? [] : samples, spanMinutes: span, minutes: minutes)
        let bpm = minutes == nil ? nil : pulse
        let bins = WatchPulse.Reading(occupied: bpm == nil ? 0 : 28, possible: 28, median: bpm)
        return NightSummary(wakeDate: day, wake: minutes == nil ? nil : day.addingTimeInterval(7 * 3600),
                            minutes: minutes, otherMinutes: index, hrv: [.sdnn: hrv], pulse: bins, pulseOdd: bpm, pulseEven: bpm)
    }
    let constant = (0..<180).map { night($0) }
    precondition(Morning.lookback == 28 && Morning.id == "morning-v1")
    let steady = try ReplayReport(period: period, nights: constant)
    let v1 = steady.series[0]
    precondition(v1.id == "morning-v1" && v1.scored == 120 && v1.abstentions.isEmpty)
    precondition(steady.days == 120 && steady.watchNights == 120 && v1.quantiles == [50, 50, 50, 50, 50])
    precondition(v1.consecutive == 119 && v1.medianChange == 0 && v1.lagOne == nil)
    precondition(v1.floorShares == ["HRV": 1, "Pulse": 1])
    for i in 60..<180 {
        let result = Morning.evaluate(current: constant[i], prior: Array(constant[(i-28)..<i]))
        precondition(result.score == 50 && result.floorBound == ["HRV", "Pulse"] && result.abstain == nil)
    }
    let broken = (0..<180).map { night($0, minutes: $0 % 3 == 0 ? nil : 420) }
    let gaps = try ReplayReport(period: period, nights: broken)
    let g = gaps.series[0]
    precondition(g.scored == 80 && g.abstentions == [.noSleep: 40] && g.consecutive == 40)
    precondition(g.floorShares == ["HRV": 1, "Pulse": 1] && gaps.watchNights == 80)
    precondition(gaps.sampling[0].counts == [0, 0, 80, 0, 0, 0])
    let varied = (0..<28).map { i in
        night(i, samples: i < 14 ? [20, 20] : [80, 80], pulse: i < 14 ? 40 : 70)
    }
    precondition(Morning.evaluate(current: night(60), prior: varied).floorBound.isEmpty)
    let reasons: [(NightSummary, AbstainReason)] = [
        (night(60, minutes: nil), .noSleep), (night(60, minutes: 179), .shortRecording),
        (night(60, samples: [40]), .tooFewHRV), (night(60, span: 14), .tooClose),
        (night(60, pulse: nil), .pulseGaps), (night(60), .buildingBaseline)
    ]
    for (input, reason) in reasons {
        let result = Morning.evaluate(current: input, prior: [])
        precondition(result.score == nil && result.abstain == reason)
    }

    let short = ReplayPeriod(days: 6, now: now, calendar: calendar)
    let six = (0..<66).map { i in
        let n = night(i)
        return NightSummary(wakeDate: short.dates[i], wake: nil, minutes: n.minutes, otherMinutes: i,
                            hrv: n.hrv, pulse: n.pulse, pulseOdd: nil, pulseEven: nil)
    }
    let probes = try ReplayReport(period: short, nights: six, algorithms: [Probe.self, SecondProbe.self])
    precondition(probes.comparisons.count == 1 && probes.series[0].quantiles == [15, 32.5, 45, 68, 74.75])
    let pair = probes.comparisons[0]
    // Co-scored ranks [1,2,4,5,3] and [2,5,4,3,1], sum of squared differences = 18.
    precondition(pair.count == 5 && pair.largeDifferences == 3 && abs(pair.correlation! - 0.1) < 1e-12)
    let second = probes.series[1]
    precondition(second.scored == 5 && second.consecutive == 3 && second.medianChange == 19)
    // Consecutive pairs (35,54), (50,49), (49,15). Ranks [1,3,2] and [3,2,1].
    precondition(second.lagOne == -0.5 && second.floorShares == ["HRV": 0, "Pulse": 1])
    let bins = [359, 360, 449, 450, 451, 500].enumerated().map { i, m in
        night(i, minutes: m, samples: Array(repeating: 30, count: i == 5 ? 8 : i))
    } + [night(6, minutes: nil)]
    precondition(ReplaySampling(.all, nights: bins).counts == [1, 1, 1, 1, 1, 1])
    precondition(ReplaySampling(.short, nights: bins).counts == [1, 0, 0, 0, 0, 0])
    precondition(ReplaySampling(.medium, nights: bins).counts == [0, 1, 1, 1, 0, 0])
    precondition(ReplaySampling(.long, nights: bins).shares == [0, 0, 0, 0, 0.5, 0.5])
    precondition(ReplaySampling(.all, nights: []).shares == nil)
    let empty = try ReplayReport(period: period, nights: (0..<180).map { night($0, minutes: nil) })
    precondition(empty.series[0].floorShares.isEmpty && empty.series[0].quantiles.allSatisfy { $0 == nil })
    do {
        _ = try ReplayReport(period: period, nights: constant.reversed())
        preconditionFailure("Out-of-order dates passed")
    } catch ReplayReport.ReplayError.incomplete {}

    let windows = period.dates.map { DateInterval(start: $0, duration: 7 * 3600) }
    let sleep = SleepWindows(asleep: windows, awake: [], calendar: calendar)
    var batches: [Int] = []
    let summary = try await period.summaries(sleep: sleep, sdnn: [], now: now) { ranges in
        batches.append(ranges.count)
        precondition(ranges.allSatisfy { windows.contains($0) })
        return []
    }
    precondition(summary.count == 180 && batches == Array(repeating: 14, count: 12) + [12])
    let canceled = await Task {
        var calls = 0
        do {
            _ = try await period.summaries(sleep: sleep, sdnn: [], now: now) { _ in
                calls += 1
                if calls == 2 { withUnsafeCurrentTask { $0?.cancel() } }
                return []
            }
        } catch is CancellationError { return calls == 2 }
        catch { return false }
        return false
    }.value
    precondition(canceled)
    var run = ReplayRun()
    run.start()
    let initial = run.token
    precondition(run.isRunning)
    run.cancel()
    run.finish(steady, for: initial)
    precondition(run.report == nil && !run.isRunning && !run.failed)
    run.start()
    run.finish(steady, for: initial)
    precondition(run.report == nil && run.isRunning)
    run.finish(gaps, for: run.token)
    precondition(!run.isRunning && run.report?.watchNights == 80)
    run.start()
    precondition(run.report == nil)
    run.finish(nil, for: run.token)
    precondition(!run.isRunning && run.failed && run.report == nil)
    print("Replay padding, 120-night fixtures, gap-safe pairs, ranking, batches and cancellation passed.")
}
