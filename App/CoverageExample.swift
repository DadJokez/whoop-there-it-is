import Foundation

extension CoverageReport {
    static func example(now: Date = .now, calendar: Calendar = .current) -> CoverageReport {
        let today = calendar.startOfDay(for: now)
        var input = AuditInput()
        input.heartbeat = []
        func add(_ metric: CoverageMetric, at start: Date, duration: Double = 0,
                 source: CoverageSource = .ultra) {
            input.samples[metric, default: []].append(
                CoverageSample(start: start, end: start.addingTimeInterval(duration), source: source))
        }
        for index in 1...28 {
            let day = calendar.date(byAdding: .day, value: -index, to: today)!
            let noon = day.addingTimeInterval(12 * 3600)
            if ![7, 16, 22].contains(index) {
                let wake = day.addingTimeInterval(7 * 3600)
                let duration = Double(400 + index * 23 % 85) * 60
                let bed = wake.addingTimeInterval(-duration)
                add(.sleep, at: bed, duration: duration)
                for i in stride(from: 0, to: Int(duration), by: 600) where i != 1200 {
                    add(.pulse, at: bed.addingTimeInterval(Double(i)))
                }
                if index % 6 != 0 { add(.sdnn, at: bed.addingTimeInterval(3600)) }
                if index % 3 != 0 {
                    input.heartbeat?.append(CoverageSample(start: bed.addingTimeInterval(3600),
                                                           end: bed.addingTimeInterval(3660), source: .ultra))
                }
                if index % 4 != 0 { add(.sdnn, at: wake.addingTimeInterval(-3600)) }
                if index % 8 != 0 { add(.temperature, at: bed, duration: duration) }
                add(.respiration, at: bed.addingTimeInterval(2700))
            }
            for metric in [CoverageMetric.resting, .steps, .exercise, .physical] { add(metric, at: noon) }
            if index % 3 != 0 { add(.flights, at: noon) }
            add(.steps, at: noon, source: CoverageSource(label: "iPhone", isWatch: false))
            if index.isMultiple(of: 2) { continue }
            let row = index % 6 == 3
            let yoga = index % 6 == 5
            let minutes = row ? 18 : yoga ? 25 : 52
            // The newest sample lift demonstrates a corrected rating and a separate estimate.
            let edited = index == 1
            let rated = !row && !yoga && index != 13
            input.workouts.append(WorkoutRecord(start: noon, end: noon.addingTimeInterval(Double(minutes * 60)),
                activity: row ? "Rowing" : yoga ? "Yoga" : "Strength",
                recorder: row || yoga ? "Apple Watch" : "Hevy",
                ratings: edited ? [8, 9] : (rated ? [8] : []), estimates: row || edited ? [6] : [],
                preferredRatings: edited ? [8] : []))
            for i in 0..<minutes where i % 9 != 0 {
                add(.pulse, at: noon.addingTimeInterval(Double(i * 60)))
            }
        }
        return CoverageMath.report(input, now: now, calendar: calendar)
    }
}
