import Foundation

func assertParity(_ live: Morning, _ old: MorningOracle) {
    precondition(live.score == old.score && live.reason == old.reason && live.wake == old.wake)
    precondition(live.minutes == old.minutes && live.usualMinutes == old.usualMinutes &&
                 live.otherMinutes == old.otherMinutes)
    precondition(live.sdnnCount == old.sdnnCount && live.sdnnSpan == old.sdnnSpan)
    precondition(live.bins.occupied == old.bins.occupied && live.bins.possible == old.bins.possible &&
                 live.bins.median == old.bins.median)
    for (metric, expected) in [(live.hrv, old.hrv), (live.pulse, old.pulse)] {
        precondition(metric.value == expected.value && metric.nights == expected.nights &&
                     metric.usual == expected.usual && metric.points == expected.points)
    }
}

func checkNightSummaries(now: Date, calendar: Calendar) {
    let day = calendar.startOfDay(for: now)
    func sample(_ t: Date, _ value: Double) -> VitalSample {
        .init(observation: .init(start: t, end: t, source: .ultra), value: value)
    }
    func split(_ count: Int) -> NightSummary {
        let sleep = SleepWindows(asleep: [.init(start: day, duration: 10800)], awake: [], calendar: calendar)
        // Deliberate empty bins change which measurements would be odd in wall time.
        let indices = [0, 2, 3, 6, 7, 9, 11]
        let values = [51.0, 60, 53, 80, 55, 70, 57]
        var pulse = (0..<count).map { sample(day.addingTimeInterval(Double(indices[$0] * 900)), values[$0]) }
        pulse += [sample(day.addingTimeInterval(1), 42), sample(day.addingTimeInterval(2), 120)]
        let sdnn = [sample(day.addingTimeInterval(900), 20), sample(day, 80)]
        return NightSummary.build(dates: [day], sleep: sleep, sdnn: sdnn,
                                  pulse: WatchPulse(pulse, now: now), now: now)[0]
    }
    let seven = split(7), six = split(6), five = split(5)
    precondition(seven.pulse.occupied == 7 && seven.pulseOdd == 54 && seven.pulseEven == 70)
    precondition(six.pulseOdd == 53 && six.pulseEven == 70)
    precondition(five.pulseOdd == nil && five.pulseEven == nil)
    precondition(seven.wakeDate == day && seven.hrv.count == 1)
    let night = seven.hrv[.sdnn]!
    precondition(night.samples == [80, 20] && night.spanMinutes == 15 && night.medianMs == 50)
    precondition(abs(night.lnValue! - 3.6888794541139363) < 1e-12) // ln(40)
    let odd = HRVNight(samples: [80, 20, 50], spanMinutes: 15, minutes: 180)
    precondition(odd.medianMs == 50 && abs(odd.lnValue! - 3.912023005428146) < 1e-12)
    let sleep = SleepWindows(asleep: [.init(start: day, duration: 10800)], awake: [], calendar: calendar)
    for invalid in [0.0, -1, .nan, .infinity, -.infinity] {
        let mixed = HRVNight(samples: [invalid, 30, 40], spanMinutes: 15, minutes: 180)
        precondition(mixed.samples == [30, 40])
        precondition(mixed.medianMs == 35 && abs(mixed.lnValue! - 3.545038417888046) < 1e-12)
        let single = HRVNight(samples: [30, invalid], spanMinutes: 15, minutes: 180)
        precondition(single.samples == [30] && single.spanMinutes == 0)
        precondition(single.medianMs == nil && single.lnValue == nil)
        let empty = HRVNight(samples: [invalid, 0], spanMinutes: 15, minutes: 180)
        precondition(empty.samples.isEmpty && empty.spanMinutes == 0)
        precondition(empty.medianMs == nil && empty.lnValue == nil)
        // Both raw paths discard invalid samples before counting or measuring the span.
        let readings = [sample(day, invalid), sample(day.addingTimeInterval(60), 30),
                        sample(day.addingTimeInterval(960), 40)]
        for count in 2...3 {
            let sdnn = Array(readings.prefix(count))
            let expected = MorningOracle.assess(sleep: sleep, sdnn: sdnn, pulse: OracleWatchPulse([], now: now),
                                                now: now, calendar: calendar)
            let summary = NightSummary.build(dates: [day], sleep: sleep, sdnn: sdnn,
                                             pulse: WatchPulse([], now: now), now: now)[0]
            precondition(expected.sdnnCount == count - 1 && expected.sdnnSpan == (count == 3 ? 15 : 0))
            precondition(expected.hrv.value == (count == 3 ? 35 : nil))
            assertParity(Morning.assess(current: summary, prior: []), expected)
            assertParity(Morning.assess(sleep: sleep, sdnn: sdnn, pulse: WatchPulse([], now: now),
                                        now: now, calendar: calendar), expected)
        }
    }
    let prior = (1...14).map { offset in
        NightSummary(wakeDate: calendar.date(byAdding: .day, value: -offset, to: day)!,
                     wake: nil, minutes: 180, otherMinutes: 0,
                     hrv: [.sdnn: HRVNight(samples: [50, 50], spanMinutes: 15, minutes: 180)],
                     pulse: seven.pulse, pulseOdd: nil, pulseEven: nil)
    }
    // Even-count v1 regression: [80, 20] must compare as 50 ms, not exp(median(ln)) = 40 ms.
    let rawMedianV1 = Morning.assess(current: seven, prior: prior)
    precondition(rawMedianV1.hrv.value == 50 && rawMedianV1.hrv.points == 0 && rawMedianV1.score == 50)
    func extra(_ offset: Int) -> NightSummary {
        NightSummary(wakeDate: calendar.date(byAdding: .day, value: offset, to: day)!,
                     wake: nil, minutes: 180, otherMinutes: 0,
                     hrv: [.sdnn: HRVNight(samples: [90, 90], spanMinutes: 15, minutes: 180)],
                     pulse: seven.pulse, pulseOdd: nil, pulseEven: nil)
    }
    let contaminated = Morning.assess(current: seven, prior: prior + [extra(0), extra(1)])
    precondition(contaminated.hrv.nights == 14 && contaminated.pulse.nights == 14)
    let overlong = Morning.assess(current: seven, prior: prior + (-29 ... -15).map(extra))
    precondition(overlong.hrv.nights == 28 && overlong.pulse.nights == 28)
    precondition(abs(overlong.hrv.usual! - 67.08203932499) < 1e-8)
    for ineligible in [HRVNight(samples: [40, 60], spanMinutes: 15, minutes: 179),
                       HRVNight(samples: [40, 60], spanMinutes: 14, minutes: 180),
                       HRVNight(samples: [40], spanMinutes: 15, minutes: 180)] {
        precondition(ineligible.medianMs == nil && ineligible.lnValue == nil)
    }

    var seed: UInt64 = 201
    func draw(_ limit: Int) -> Int {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return Int((seed >> 16) % UInt64(limit))
    }
    let dates = (-28...0).map { calendar.date(byAdding: .day, value: $0, to: day)! }
    var scored = 0, reasons = Set<String>()
    for iteration in 0..<240 {
        var sleep: [DateInterval] = [], sdnn: [VitalSample] = [], pulse: [VitalSample] = []
        for date in dates {
            let kind = date == day ? iteration % 10 : draw(18)
            if kind == 0 { continue }
            let wake = date.addingTimeInterval(8 * 3600)
            let duration = kind == 1 ? 100 + draw(80) : 180 + draw(340)
            let bed = wake.addingTimeInterval(-Double(duration * 60))
            sleep.append(.init(start: bed, end: wake))
            if kind == 6 { sleep.append(.init(start: bed.addingTimeInterval(-9000), duration: 1800)) }
            let count = kind == 2 ? 1 : (kind == 3 ? 2 : 2 + draw(4))
            for index in 0..<count {
                let t = bed.addingTimeInterval(Double(index * (kind == 3 ? 600 : 1000)))
                sdnn.append(sample(t, Double(12 + draw(80))))
            }
            for index in 0..<(duration / 15) where kind != 4 && draw(10) > 0 {
                let t = bed.addingTimeInterval(Double(index * 900))
                pulse.append(sample(t, Double(40 + draw(40))))
            }
        }
        let windows = SleepWindows(asleep: sleep.reversed(), awake: [], calendar: calendar)
        let expected = MorningOracle.assess(sleep: windows, sdnn: sdnn, pulse: OracleWatchPulse(pulse, now: now),
                                            now: now, calendar: calendar)
        let heart = WatchPulse(pulse, now: now)
        let summaries = NightSummary.build(dates: dates, sleep: windows, sdnn: sdnn, pulse: heart, now: now)
        assertParity(Morning.assess(current: summaries.last!, prior: Array(summaries.dropLast())), expected)
        assertParity(Morning.assess(sleep: windows, sdnn: sdnn, pulse: heart, now: now, calendar: calendar), expected)
        if let reason = expected.reason { reasons.insert(reason) } else { scored += 1 }
    }
    precondition(scored >= 80 && reasons.count >= 5)
    print("Frozen morning oracle matched 240 histories, split halves and raw versus log medians passed.")
}
