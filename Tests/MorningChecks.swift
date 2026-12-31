import Foundation

func checkMorning(now: Date, calendar: Calendar) {
    let today = calendar.startOfDay(for: now)
    let accessory = CoverageSource(label: "Headphones", isWatch: false)
    func sample(_ time: Date, _ value: Double, _ source: CoverageSource = .ultra,
                length: Double = 0) -> VitalSample {
        VitalSample(observation: CoverageSample(start: time, end: time.addingTimeInterval(length), source: source),
                    value: value)
    }
    func read(_ count: Int, hrv: Double = 50, bpm: Double = 55, minutes: Int = 420,
              gap: Bool = false, spread: Double = 3600, missing: Bool = false,
              priorMissingPulse: Bool = false, daytime: Bool = false,
              history: [(hrv: Double, bpm: Double)]? = nil) -> Morning {
        var asleep: [DateInterval] = [], pulse: [VitalSample] = [], values: [VitalSample] = []
        for i in (missing ? 1 : 0)...count {
            let end = calendar.date(byAdding: .day, value: -i, to: today)!.addingTimeInterval(7 * 3600)
            let duration = (i == 0 ? minutes : 450) * 60
            let start = end.addingTimeInterval(-Double(duration))
            asleep.append(.init(start: start, end: end))
            for seconds in stride(from: 10, to: duration, by: 900) {
                if gap && i == 0 && seconds >= duration / 2 { continue }
                if priorMissingPulse && i == count { continue }
                let time = start.addingTimeInterval(Double(seconds))
                pulse.append(sample(time, i == 0 ? bpm : (history?[i - 1].bpm ?? 55)))
                pulse.append(sample(time, 120, accessory))
            }
            if i == 0 {
                for j in 1...100 { pulse.append(sample(start.addingTimeInterval(Double(j + 100)), 140)) }
                pulse.append(sample(end, 130))
                values.append(sample(end, 200))
                values.append(sample(end.addingTimeInterval(-5), 100, length: 10))
                values.append(sample(start.addingTimeInterval(1500), 200, accessory))
                if daytime {
                    for j in 1...250 { values.append(sample(end.addingTimeInterval(Double(j)), 150)) }
                }
            }
            let value = i == 0 ? hrv : (history?[i - 1].hrv ?? 50)
            values.append(sample(start, value))
            values.append(sample(start.addingTimeInterval(i == 0 ? spread : 3600), value))
        }
        let episodes = SleepWindows(asleep: asleep, awake: [], calendar: calendar)
        let result = Morning.assess(sleep: episodes, sdnn: values.reversed(), pulse: WatchPulse(pulse.reversed(), now: now),
                              now: now, calendar: calendar)
        let original = MorningOracle.assess(sleep: episodes, sdnn: values.reversed(),
                                            pulse: OracleWatchPulse(pulse.reversed(), now: now),
                                            now: now, calendar: calendar)
        assertParity(result, original)
        return result
    }
    let normal = read(14)
    // Independently tabulated with statistics.median on the transformed series.
    // In the even case the middle HRV pair is 44, 56 (geometric center, not 50).
    let varied: [(Double, Double)] = [
        (21, 42), (26, 43), (30, 45), (36, 47), (39, 48), (42, 51), (44, 53),
        (56, 56), (57, 57), (59, 60), (62, 62), (63, 65), (73, 67), (96, 81), (58, 58)
    ]
    let even = read(14, hrv: 61, bpm: 59, history: varied)
    precondition(abs(even.hrv.usual! - 49.63869458396344) < 1e-10 && even.pulse.usual == 54.5)
    precondition(abs(even.hrv.points! - 7.2467946422348035) < 1e-10)
    precondition(abs(even.pulse.points! + 5.058680696074465) < 1e-10 && even.score == 52)
    let odd = read(15, hrv: 61, bpm: 59, history: varied)
    precondition(abs(odd.hrv.usual! - 56) < 1e-10 && odd.pulse.usual == 56)
    precondition(abs(odd.hrv.points! - 2.7198335216755725) < 1e-10)
    precondition(abs(odd.pulse.points! + 3.16167543504654) < 1e-10 && odd.score == 50)
    let half = read(14, bpm: 53)
    precondition(half.hrv.points == 0 && half.pulse.points == 12.5 && half.score == 63)
    precondition(read(13).reason == "Building baseline · 13 of 14 nights")
    precondition(read(14, priorMissingPulse: true).reason == "Building baseline · 13 of 14 nights")
    precondition(read(13, gap: true).reason == "Gaps in sleeping pulse")
    precondition(read(13, gap: true, spread: 899).reason == "HRV readings too close together")
    precondition(read(13, gap: true, spread: 0).reason == "Need two overnight HRV readings")
    precondition(read(13, minutes: 179, gap: true, spread: 0).reason == "Short recording · possible gap")
    precondition(read(13, missing: true).reason == "No Watch sleep ending today")
    let earlier = DateInterval(start: today, duration: 3600)
    let later = DateInterval(start: today.addingTimeInterval(4200), duration: 7200)
    let ordered = SleepWindows(asleep: [later, earlier], awake: [], calendar: calendar)
    precondition(ordered.main[today] == [earlier, later])
    precondition(normal.score == 50 && normal.reason == nil && normal.hrv.nights == 14)
    precondition(normal.sdnnCount == 2 && normal.sdnnSpan == 60 && normal.bins.median == 55)
    precondition(normal.minutes == 420 && normal.usualMinutes == 450)
    precondition(read(13).score == nil && read(13).reason != nil && read(28).score == 50)
    precondition(read(29).hrv.nights == 28)
    precondition(read(18, priorMissingPulse: true).pulse.nights == 17)
    precondition(read(14, priorMissingPulse: true).score == nil)
    precondition(read(14, daytime: true).score == normal.score)
    precondition(read(14, hrv: 50 * exp(0.08), bpm: 53).score == 75)
    precondition(read(14, hrv: 50 * exp(-0.08), bpm: 57).score == 25)
    precondition(read(14, hrv: 120, bpm: 40).score == 100)
    precondition(read(14, hrv: 20, bpm: 90).score == 0)
    precondition(read(14, hrv: 120, bpm: 90).score == 50)
    let gap = read(20, gap: true)
    precondition(gap.score == nil && gap.hrv.value != nil && gap.pulse.value == nil)
    precondition(read(20, minutes: 179).score == nil && read(20, minutes: 180).score == 50)
    precondition(read(20, spread: 899).score == nil && read(20, spread: 900).score == 50)
    precondition(read(20, spread: 0).sdnnCount == 1 && read(20, spread: 0).score == nil)
    let missed = read(28, missing: true)
    precondition(missed.score == nil && missed.minutes == nil && missed.usualMinutes == 450)
    let repeated = [sample(today, 55), sample(today, 56), sample(today, 60, .manual)]
    let bad = WatchPulse(repeated, now: now).summarize([.init(start: today, duration: 3600)], bin: 900)
    precondition(bad.occupied == 0 && bad.possible == 4 && bad.median == nil)
    print("Morning baseline, partial sleep, clustered HRV, pulse coverage, score bounds and daytime isolation passed.")
}
