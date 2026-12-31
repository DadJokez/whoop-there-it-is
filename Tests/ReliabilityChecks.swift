import Foundation

func fixtureF60(now: Date, calendar: Calendar) -> [NightSummary] {
    let today = calendar.startOfDay(for: now)
    return (1...60).reversed().map { j in
        let day = calendar.date(byAdding: .day, value: -j, to: today)!
        let t = Double(j)
        let values = (0..<(2 + j % 3)).map { m in
            exp(3.90 + 0.18 * sin(0.9 * t) + 0.10 * cos(1.7 * t + 2.1 * Double(m)))
        }
        let pulse = 55 + 3 * sin(0.7 * t + 1)
        let hrv = HRVNight(samples: values, spanMinutes: 60, minutes: 450)
        let reading = WatchPulse.Reading(occupied: 30, possible: 30, median: pulse)
        return NightSummary(wakeDate: day, wake: day.addingTimeInterval(7 * 3600), minutes: 450, otherMinutes: 0,
                            hrv: [.sdnn: hrv], pulse: reading, pulseOdd: pulse + 0.60 * cos(t), pulseEven: pulse - 0.60 * cos(t))
    }
}

func checkReliability(now: Date, calendar: Calendar) throws {
    func close(_ x: Double, _ expected: Double) { precondition(abs(x - expected) <= 1e-5) }
    let nights = fixtureF60(now: now, calendar: calendar)
    let estimate = Reliability.hrv(nights, series: .sdnn)!
    precondition(estimate.n == 60 && estimate.N == 180 && estimate.meanSamples == 3)
    close(estimate.msb, 0.050238)
    close(estimate.msw, 0.006862)
    close(estimate.k0, 2.996234)
    close(estimate.icc, 0.678444)
    let pulse = Reliability.pulse(nights)!
    precondition(pulse.n == 60)
    close(pulse.r, 0.924386)
    close(pulse.reliability, 0.960707)
    let period = ReplayPeriod(days: 90, now: now, calendar: calendar)
    let padded = Array(period.example().dropLast(60)) + nights
    let report = try ReplayReport(period: period, nights: padded)
    let audit = report.reliability
    precondition(audit.pulseNights == 60 && audit.rows.count == 1 && audit.rows[0].series == .sdnn)
    let row = audit.rows[0]
    precondition(row.count == 60 && row.meanSamples == 3 && row.estimates.count == 4)
    close(row.estimate!.icc, 0.678444)
    close(row.estimates[0], 0.808420)
    close(row.estimates[1], 0.863567)
    close(row.estimates[2], 0.894062)
    close(row.estimates[3], 0.913415)
    close(audit.pulseEstimate!.reliability, 0.960707)

    func replacing(_ night: NightSummary, _ values: [Double], even: Double? = nil,
                   series: HRVSeries = .sdnn) -> NightSummary {
        let hrv = HRVNight(samples: values, spanMinutes: 60, minutes: 450)
        return NightSummary(wakeDate: night.wakeDate, wake: night.wake, minutes: 450, otherMinutes: 0,
                            hrv: [series: hrv], pulse: night.pulse, pulseOdd: night.pulseOdd, pulseEven: even)
    }
    let perfect = nights.enumerated().map { i, night in
        replacing(night, Array(repeating: Double(i + 30), count: 3), even: night.pulseOdd)
    }
    let exact = Reliability.hrv(perfect, series: .sdnn)!
    precondition(exact.msw == 0 && exact.icc == 1 && Reliability.pulse(perfect)!.reliability == 1)
    let flatMeans = nights.map { replacing($0, [20, 80]) }
    let negative = Reliability.hrv(flatMeans, series: .sdnn)!
    precondition(negative.icc < 0 && negative.msw > 0)
    close(negative.icc, -1)
    let negativeRow = Reliability.Audit(chronological: flatMeans).rows[0]
    precondition(negativeRow.estimate!.icc < 0 && negativeRow.estimates == [0, 0, 0, 0])
    let constant = nights.map { replacing($0, [40, 40], even: 53) }
    precondition(Reliability.hrv(constant, series: .sdnn) == nil && Reliability.pulse(constant) == nil)
    let nineteen = Array(nights.prefix(19)) + [replacing(nights[19], [35])]
    precondition(Reliability.hrv(nineteen, series: .sdnn) == nil && Reliability.pulse(nineteen) == nil)
    let sparse = Reliability.Audit(chronological: nineteen)
    precondition(sparse.rows[0].count == 19 && sparse.rows[0].estimates.isEmpty && sparse.pulseNights == 19)
    let twenty = Array(nights.prefix(20))
    precondition(Reliability.hrv(twenty, series: .sdnn)?.n == 20 && Reliability.pulse(twenty)?.n == 20)
    let mixed = twenty + nights.suffix(40).map { replacing($0, [70, 70, 70], series: .rmssdBeats) }
    let multiple = Reliability.Audit(chronological: mixed)
    precondition(multiple.rows.map(\.series) == [.sdnn, .rmssdBeats] && multiple.rows.map(\.count) == [20, 40])
    precondition(multiple.rows[0].estimate!.icc == Reliability.hrv(twenty, series: .sdnn)!.icc)
    precondition(multiple.rows[1].estimate == nil)
    let invalid = nineteen + [replacing(nights[20], [0, 40]), replacing(nights[21], [30, .nan])]
    precondition(Reliability.hrv(invalid, series: .sdnn) == nil)
    precondition(Reliability.spearmanBrown(-1, k: 2) == nil)
    print("Reliability F60, unequal samples, negative ICC, thresholds and 60-date window passed.")
}
