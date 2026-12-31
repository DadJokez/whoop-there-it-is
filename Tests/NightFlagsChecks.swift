import Foundation

func checkNightFlags(now: Date, calendar: Calendar) throws {
    let today = calendar.startOfDay(for: now)
    func night(_ offset: Int, _ minutes: Int? = 450, pulse: Double? = 55, respiration: Double? = 14,
               temperature: Double? = 36) -> NightSummary {
        let date = calendar.date(byAdding: .day, value: -offset, to: today)!
        let hrv = HRVNight(samples: [40, 60], spanMinutes: 30, minutes: minutes)
        return NightSummary(wakeDate: date, wake: minutes == nil ? nil : date.addingTimeInterval(7 * 3600),
            minutes: minutes, otherMinutes: 0, hrv: [.sdnn: hrv], pulse: .init(occupied: 24, possible: 30, median: pulse),
            pulseOdd: pulse, pulseEven: pulse, respiratoryRate: respiration, appleSleepingWristTemperature: temperature)
    }
    let baseline = (1...14).map { night($0) }
    func assess(_ current: NightSummary, _ prior: [NightSummary] = []) -> NightFlags {
        NightFlags(current: current, prior: prior, calendar: calendar)
    }
    let short = assess(night(0, 360), [night(2, 180), night(1, nil)])
    precondition(short.shortRun && short.knownCount == 2 && short.shortCount == 2)
    precondition(short.messages.contains("Short recorded sleep on 2 of the last 3 nights."))
    let mixed = assess(night(0, 361), [night(2, 360), night(1, nil)])
    precondition(!mixed.shortRun && mixed.knownCount == 2 && mixed.shortCount == 1)
    let gap = assess(night(0, 170), [night(1, 360), night(2, nil), night(3, 360)])
    precondition(!gap.shortRun && gap.knownCount == 1)
    precondition(!assess(night(0, 360), [night(3, 300), night(1, 179)]).shortRun)
    precondition(assess(night(0, nil), [night(1, 240), night(2, 330)]).shortRun)
    precondition(assess(night(0, 360), baseline).belowUsual == true)
    precondition(assess(night(0, 361), baseline).belowUsual == false)
    precondition(assess(night(0, 179), baseline).belowUsual == nil)
    precondition(assess(night(0, 180), Array(baseline.dropLast())).belowUsual == nil)

    let high = night(0, pulse: 59, respiration: 15, temperature: 36.4)
    let all = assess(high, baseline)
    precondition(all.available == 3 && all.elevated == 3 && all.vitalsElevated)
    precondition(all.pulse!.spread == 2 && all.respiration!.spread == 0.5 && all.temperature!.spread == 0.2)
    let near = assess(night(0, pulse: 58.9999, respiration: 14.9999, temperature: 36.39999), baseline)
    precondition(near.available == 3 && near.elevated == 0)
    let low = assess(night(0, pulse: 45, respiration: 11, temperature: 35), baseline)
    precondition(low.elevated == 0 && !low.vitalsElevated)
    let thirteen = assess(high, Array(baseline.dropLast()) + [night(29), night(0), night(-1)])
    precondition(thirteen.available == 0 && thirteen.pulse == nil && thirteen.temperature == nil && thirteen.respiration == nil)
    let justEnough = Array(baseline.dropLast()) + [night(28)]
    precondition(assess(high, justEnough).available == 3)
    for length: Int? in [nil, 179, 180] {
        let limited = assess(night(0, length, pulse: 59, respiration: 15, temperature: 36.4), baseline)
        let history = assess(high, Array(baseline.dropLast()) + [night(28, length)])
        let expected = length == 180 ? 3 : 0
        precondition(limited.available == expected && limited.elevated == expected)
        precondition(history.available == expected && history.elevated == expected)
    }
    let one = assess(night(0, pulse: 59), baseline)
    precondition(one.available == 3 && one.elevated == 1 && !one.vitalsElevated)
    let two = assess(night(0, pulse: 59, respiration: 15, temperature: nil), baseline)
    precondition(two.available == 2 && two.vitalsElevated && two.compact == "2 vitals above usual")
    let insufficient = assess(night(0, pulse: 59, respiration: nil, temperature: nil), baseline)
    precondition(insufficient.available == 1 && !insufficient.vitalsElevated &&
                 insufficient.messages == ["Not enough overnight vitals"])
    let varying = (1...14).map { night($0, pulse: $0 <= 7 ? 50 : 60, respiration: $0 <= 7 ? 12 : 16,
                                      temperature: $0 <= 7 ? 35.5 : 36.5) }
    let wide = assess(high, varying)
    precondition(wide.pulse!.center == 55 && wide.respiration!.center == 14 && wide.temperature!.center == 36)
    precondition(abs(wide.pulse!.spread - 7.413) < 1e-10 && abs(wide.respiration!.spread - 2.9652) < 1e-10)
    precondition(abs(wide.temperature!.spread - 0.7413) < 1e-10 && wide.elevated == 0)

    func sample(_ second: Double, _ duration: Double, _ value: Double, _ source: CoverageSource = .ultra) -> VitalSample {
        let time = today.addingTimeInterval(second)
        return VitalSample(observation: .init(start: time, end: time.addingTimeInterval(duration), source: source), value: value)
    }
    let spans = [DateInterval(start: today, duration: 7200), DateInterval(start: today.addingTimeInterval(7800), duration: 7200)]
    let first = sample(60, 30, 14)
    let invalid = [sample(7500, 30, 12), sample(7199, 3, 15), sample(900, 12, 15, .manual), first, first]
    let breaths = invalid + [sample(7800, 10, 18), sample(8400, 40, 13)]
    let wrist = [sample(-120, 200, 36), sample(-60, 60, 38), sample(7200, 300, 37), sample(30, 60, 38, .manual)]
    let vitals = OvernightVitals(respiration: breaths, temperature: wrist, now: now)
    precondition(vitals.breathing(in: spans) == 14 && vitals.wrist(in: spans) == 36)
    precondition(OvernightVitals(respiration: Array(breaths.dropLast()), now: now).breathing(in: spans) == nil)
    precondition(OvernightVitals(temperature: wrist + [wrist[0]], now: now).wrist(in: spans) == nil)
    precondition(OvernightVitals(temperature: Array(wrist.dropFirst()), now: now).wrist(in: spans) == nil)
    let sleep = SleepWindows(asleep: spans, awake: [], calendar: calendar)
    let built = NightSummary.build(dates: [today], sleep: sleep, sdnn: [], pulse: WatchPulse([], now: now),
                                   now: now, vitals: vitals)[0]
    precondition(built.respiratoryRate == 14 && built.appleSleepingWristTemperature == 36)

    let period = ReplayPeriod(days: 90, now: now, calendar: calendar)
    let nights = (1...150).reversed().map { offset in
        offset <= 2 ? night(offset, 360, pulse: 59, respiration: 15, temperature: 36.4) : night(offset)
    }
    let replay = try ReplayReport(period: period, nights: nights)
    precondition(replay.flags.short == 1 && replay.flags.shortKnown == 90)
    precondition(replay.flags.below == 2 && replay.flags.belowKnown == 90)
    precondition(replay.flags.high == 2 && replay.flags.highKnown == 90)
    let sparse = NightFlags.Frequencies([short, mixed, gap])
    precondition(sparse.short == 1 && sparse.shortKnown == 1 && sparse.belowKnown == 0 && sparse.highKnown == 0)
    let without = nights.map { night -> NightSummary in
        var copy = night
        copy.respiratoryRate = nil
        copy.appleSleepingWristTemperature = nil
        return copy
    }
    let absent = try ReplayReport(period: period, nights: without)
    precondition(absent.flags.highKnown == 0 && absent.flags.short == 1)
    for algorithm in ReplayReport.registered {
        for i in 60..<150 {
            func outcome(_ history: [NightSummary]) -> MorningOutcome {
                algorithm.evaluate(current: history[i], prior: Array(history[(i - algorithm.lookback)..<i]))
            }
            let a = outcome(nights), b = outcome(without)
            precondition(a.score != nil && a.score == b.score && a.floorBound == b.floorBound && a.abstain == b.abstain)
        }
    }
    let example = ScoreExample(reference: now, calendar: calendar)
    precondition(example.flags.vitalsElevated && example.morning.score == 75 && example.trial.estimate != nil)
    precondition(ReplayReport.registered.map { $0.id }.contains("morning-v2"))
    print("Short recordings, gaps, optional overnight vitals, threshold edges and score isolation passed.")
}
