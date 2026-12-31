import Foundation

func checkMorningV2(now: Date, calendar: Calendar) throws {
    typealias V2 = MorningV2
    let today = calendar.startOfDay(for: now)
    let f60 = fixtureF60(now: now, calendar: calendar)
    func close(_ x: Double, _ expected: Double, line: UInt = #line) {
        precondition(abs(x - expected) <= 1e-5, "F60 mismatch", line: line)
    }
    func night(_ ago: Int = 0, logs: [Double] = [4, 4], pulse: Double? = 55, minutes: Int? = 450,
               span: Int = 60, beats: [Double]? = nil, native: Bool = false) -> NightSummary {
        let date = calendar.date(byAdding: .day, value: -ago, to: today)!
        func reading(_ values: [Double]) -> HRVNight {
            HRVNight(samples: values.map(exp), spanMinutes: span, minutes: minutes)
        }
        var series: [HRVSeries: HRVNight] = [.sdnn: reading(logs)]
        if let beats { series[.rmssdBeats] = reading(beats) }
        if native { series[.rmssdNative] = reading([6, 6]) }
        return NightSummary(wakeDate: date, wake: minutes == nil ? nil : date.addingTimeInterval(7 * 3600),
                            minutes: minutes, otherMinutes: 0, hrv: series,
                            pulse: .init(occupied: pulse == nil ? 0 : 30, possible: 30, median: pulse),
                            pulseOdd: pulse, pulseEven: pulse)
    }
    let current = night(logs: [3.92, 4.05, 3.98], pulse: 53)
    let result = V2.assess(current: current, prior: f60)
    let v = result.estimate!
    precondition(V2.lookback == 60 && V2.id == "morning-v2" && result.reason == nil)
    precondition(v.series == .sdnn && v.tier == .established && v.floors.isEmpty)
    close(v.hrv.center, 3.921216)
    close(v.hrv.spread, 0.162205)
    close(v.pulse.center, 54.948228)
    close(v.pulse.spread, 2.977132)
    close(v.logHRV, 3.98)
    close(v.zHRV, 0.362408)
    close(v.zPulse, 0.654398)
    close(v.icc, 0.678444)
    close(v.rHRV, 0.863567)
    close(v.rPulse, 0.960707)
    close(v.composite, 0.470824)
    precondition(v.below == 52 && v.paired == 60 && v.score == 86)
    close(v.withinSD, 0.082835)
    close(v.standardError, 0.127307)
    precondition(v.low == 76 && v.high == 89 && !v.hrvHigh && !v.defaultHRV && !v.defaultPulse)
    close(v.hrvTrend!.mean, 3.906141)
    close(v.hrvTrend!.delta, -0.092934)
    close(v.pulseTrend!.mean, 54.386800)
    close(v.pulseTrend!.delta, 0.188580)
    precondition(v.hrvTrend?.state == .within && v.pulseTrend?.state == .within)
    let changed = night(logs: [6, 6, 6, 6], pulse: 40)
    let fresh = V2.assess(current: changed, prior: [night(61)] + f60 + [current, night(-1)]).estimate!
    precondition(fresh.hrv.center == v.hrv.center && fresh.hrv.spread == v.hrv.spread &&
                 fresh.pulse.center == v.pulse.center && fresh.pulse.spread == v.pulse.spread &&
                 fresh.icc == v.icc && fresh.rPulse == v.rPulse && fresh.withinSD == v.withinSD)
    precondition(fresh.hrvHigh && fresh.score == 99)
    var previousX = 0, previousP = 0
    for index in 0...40 {
        let x = 3.4 + Double(index) / 40
        let xScore = V2.assess(current: night(logs: [x, x]), prior: f60).estimate!.score
        let pScore = V2.assess(current: night(pulse: 70 - 0.75 * Double(index)), prior: f60).estimate!.score
        precondition(xScore >= previousX && pScore >= previousP)
        previousX = xScore
        previousP = pScore
    }
    let two = V2.assess(current: night(logs: [4.1, 4.1]), prior: f60).estimate!
    let four = V2.assess(current: night(logs: [4.1, 4.1, 4.1, 4.1]), prior: f60).estimate!
    precondition(two.zHRV == four.zHRV && two.rHRV < four.rHRV && abs(two.composite) < abs(four.composite))
    precondition(V2.rank(2, among: [1, 2, 2, 3]) == 50 && V2.rank(0, among: [1, 2, 3]) == 13)
    precondition(V2.rank(0, among: Array(repeating: 1, count: 120)) == 1)
    precondition(V2.rank(2, among: Array(repeating: 1, count: 120)) == 99)

    // Independently cross the HRV series gate, the pulse tier and the recent minimum.
    let ages = (1...60).reversed()
    func tier(_ recent: Int, _ older: Int) -> V2.Result {
        let nights = ages.map { j in
            night(j, logs: j <= 28 ? [4, 4] : [5, 5],
                  pulse: j <= recent ? 51 : (j > 28 && j <= 28 + older ? 55 : nil))
        }
        return V2.assess(current: current, prior: nights)
    }
    let provisional = tier(14, 15).estimate!
    precondition(provisional.tier == .provisional && provisional.paired == 14)
    precondition(provisional.hrv.center == 4 && provisional.pulse.center == 51)
    precondition(provisional.floors == ["HRV", "Pulse"] && provisional.defaultHRV && provisional.defaultPulse)
    close(provisional.icc, 0.30)
    close(provisional.withinSD, 0.20)
    close(provisional.rPulse, 0.90)
    close(provisional.hrv.spread, 0.08)
    close(provisional.pulse.spread, 2)
    precondition(tier(13, 16).reason == "Building baseline · 13 of 14")
    func sparseHRV(_ n: Int) -> [NightSummary] {
        ages.map { j in
            night(j, logs: j <= n || j > 28 ? [4, 4] : [], pulse: j <= 15 || (j > 28 && j <= 42) ? 55 : nil)
        }
    }
    let recent14 = V2.evaluate(current: current, prior: sparseHRV(14))
    precondition(recent14.provisional && recent14.score != nil)
    precondition(V2.assess(current: current, prior: sparseHRV(13)).reason == "Building baseline · 13 of 14")
    let established = tier(14, 16).estimate!
    precondition(established.tier == .established && established.paired == 30 && established.hrv.center == 5)
    precondition(established.icc == 0.95 && established.rPulse == 0.99)
    let tooFew = ages.map { night($0, logs: $0 <= 29 ? [4, 4] : [], native: true) }
    precondition(V2.assess(current: night(native: true), prior: tooFew).reason == "Building HRV history · 29 of 30")
    // Both signals have at least 30 readings. Only the overlap can support a rank.
    func overlap(_ count: Int) -> V2.Result {
        let history = ages.map { night($0, logs: $0 <= 30 ? [4, 4] : [], pulse: $0 <= count || $0 > 30 ? 55 : nil) }
        return V2.assess(current: current, prior: history)
    }
    for count in [0, 1, 13] {
        let insufficient = overlap(count)
        precondition(insufficient.estimate == nil && insufficient.reason == "Building baseline · \(count) of 14")
    }
    precondition(overlap(14).estimate?.tier == .provisional && overlap(14).estimate?.paired == 14)
    precondition(overlap(29).estimate?.tier == .provisional && overlap(29).estimate?.paired == 28)
    precondition(overlap(30).estimate?.tier == .established && overlap(30).estimate?.paired == 30)
    for count in [29, 30] {
        let dual = ages.map { night($0, beats: $0 <= count ? [3, 3] : nil, native: true) }
        let trial = V2.assess(current: night(beats: [3, 3], native: true), prior: dual).estimate!
        precondition(trial.series == (count == 30 ? .rmssdBeats : .sdnn))
        precondition(trial.hrv.center == (count == 30 ? 3 : 4) && trial.logHRV == trial.hrv.center)
        precondition(trial.paired == (count == 30 ? 30 : 60) && trial.score == 50)
        precondition(V2.assess(current: current, prior: dual).estimate?.series == .sdnn)
    }
    let flat = ages.map { night($0) }
    precondition(V2.assess(current: night(logs: [4.16, 4.16]), prior: flat).estimate!.hrvHigh)
    precondition(!V2.assess(current: night(logs: [4.159, 4.159]), prior: flat).estimate!.hrvHigh)
    let anti = ages.map { night($0, logs: [3, 5]) }
    precondition(V2.assess(current: current, prior: anti).estimate?.icc == 0.05)
    let oppositePulse = ages.map { j -> NightSummary in
        let row = night(j)
        return NightSummary(wakeDate: row.wakeDate, wake: row.wake, minutes: row.minutes, otherMinutes: 0,
                            hrv: row.hrv, pulse: row.pulse, pulseOdd: Double(j) + 40,
                            pulseEven: 120 - Double(j) + (j.isMultiple(of: 2) ? 5 : -5))
    }
    let lowPulse = V2.assess(current: current, prior: oppositePulse).estimate!
    precondition(lowPulse.rPulse == 0.05 && !lowPulse.defaultPulse && lowPulse.defaultHRV)
    for (missing, kind) in [(night(minutes: nil), AbstainReason.noSleep), (night(minutes: 179), .shortRecording),
                            (night(logs: [4]), .tooFewHRV), (night(span: 14), .tooClose), (night(pulse: nil), .pulseGaps)] {
        let failed = V2.assess(current: missing, prior: f60)
        precondition(failed.abstain == kind && failed.estimate == nil && failed.reason != nil)
    }

    let center = V2.Baseline([55, 55, 55], floor: 2)
    for (value, state) in [(55.99, V2.State.within), (56, .notable), (54, .notable), (57, .outside), (53, .outside)] {
        let trend = V2.Trend([value, value, value, value], baseline: center, inverse: true)!
        precondition(trend.state == state && (trend.delta > 0) == (value < 55))
    }
    let gaps = ages.map { $0 <= 4 ? night($0, logs: [], pulse: nil) : night($0) }
    let sparse = V2.assess(current: current, prior: gaps).estimate!
    precondition(sparse.hrvTrend == nil && sparse.pulseTrend == nil)
    let threeGaps = ages.map { $0 <= 3 ? night($0, logs: [], pulse: nil) : night($0) }
    let fourValues = V2.assess(current: night(), prior: threeGaps).estimate!
    precondition(fourValues.hrvTrend?.mean == 4 && fourValues.pulseTrend?.mean == 55)
    let period = ReplayPeriod(days: 90, now: now, calendar: calendar)
    let replayNights = (1...150).reversed().map { night($0) }
    let replay = try ReplayReport(period: period, nights: replayNights)
    let row = replay.series.first { $0.id == V2.id }!
    precondition(row.scored == 90 && row.provisional == 0 && row.hrvTrends == [.within: 90] && row.pulseTrends == [.within: 90])
    precondition(row.floorShares == ["HRV": 1, "Pulse": 1] && replay.comparisons.first?.count == 90)
    let oneMissing = V2.evaluate(current: night(minutes: nil), prior: f60)
    let mixed = ReplayReport.Series(id: V2.id, outcomes: [recent14, oneMissing, V2.evaluate(current: changed, prior: f60)])
    precondition(mixed.provisional == 1 && mixed.scored == 2 && mixed.abstentions[.noSleep] == 1)
    precondition(mixed.hrvTrends[.outside] == 1 && mixed.hrvTrends.values.reduce(0, +) == 2)
    let sample = ScoreExample.shared
    precondition(sample.trial.estimate != nil && sample.morning.hrv.nights == 23 && sample.morning.score == 75)
    var checkIns = CheckIns()
    let snapshot = SignalSnapshot.preview(now: now, calendar: calendar)
    checkIns.record(3, snapshot: snapshot, trial: result, blinded: true, now: now, calendar: calendar)
    checkIns.record(5, snapshot: snapshot, trial: nil, blinded: false, now: now, calendar: calendar)
    precondition(checkIns.entries[0].scores == ["morning-v1": 75, "original-21d": 76, "morning-v2": 86])
    let tomorrow = calendar.date(byAdding: .day, value: 1, to: now)!
    checkIns.record(4, snapshot: snapshot, trial: result, blinded: false, now: tomorrow, calendar: calendar)
    precondition(checkIns.entries[1].scores.isEmpty)
    print("Morning v2 F60, tiers, source isolation, trend states, replay and saved score checks passed.")
}
