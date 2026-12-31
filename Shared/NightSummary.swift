import Foundation

enum HRVSeries: String, CaseIterable { case sdnn, rmssdBeats, rmssdNative }

struct HRVNight {
    let samples: [Double]
    let spanMinutes: Int
    private let eligible: Bool

    init(samples: [Double], spanMinutes: Int, minutes: Int?) {
        // Only qualifying observations count toward eligibility and reliability.
        self.samples = samples.filter { $0.isFinite && $0 > 0 }
        self.spanMinutes = self.samples.count >= 2 ? spanMinutes : 0
        eligible = (minutes ?? 0) >= Morning.minimumMinutes && self.samples.count >= 2 && spanMinutes >= 15
    }

    var medianMs: Double? { eligible ? RecoveryMath.median(samples) : nil }

    var lnValue: Double? {
        guard eligible else { return nil }
        let logs = samples.map(log).sorted()
        return (logs[(logs.count - 1) / 2] + logs[logs.count / 2]) / 2
    }
}

/// Derived observations for one local wake date, including dates without sleep.
struct NightSummary {
    let wakeDate: Date
    let wake: Date?
    let minutes: Int?
    let otherMinutes: Int
    let hrv: [HRVSeries: HRVNight]
    let pulse: WatchPulse.Reading
    let pulseOdd: Double?
    let pulseEven: Double?
    var respiratoryRate: Double?
    var appleSleepingWristTemperature: Double?

    var longEnough: Bool { (minutes ?? 0) >= Morning.minimumMinutes }
    var bpm: Double? { longEnough ? pulse.median : nil }

    static func build(dates: [Date], sleep: SleepWindows, sdnn: [VitalSample],
                      pulse: WatchPulse, now: Date, vitals: OvernightVitals? = nil) -> [NightSummary] {
        let distinct = WatchHistory.distinct(sdnn, now: now).sorted { $0.observation.start < $1.observation.start }
        return dates.map { day in
            let spans = sleep.main[day] ?? []
            let seconds = SleepWindows.duration(spans)
            let minutes = spans.isEmpty ? nil : Int(seconds / 60)
            let other = SleepWindows.duration(sleep.all[day] ?? []) - seconds
            let readings = distinct.filter { spans.contains(where: $0.observation.fallsWithin) }
            let span: Int
            if let first = readings.first, let last = readings.last {
                span = Int(last.observation.start.timeIntervalSince(first.observation.start) / 60)
            } else { span = 0 }
            let night = HRVNight(samples: readings.map(\.value), spanMinutes: span, minutes: minutes)
            let bins = pulse.binned(spans, bin: 15 * 60)
            func half(_ start: Int) -> Double? {
                guard bins.occupied.count >= 6 else { return nil }
                let indices = stride(from: start, to: bins.occupied.count, by: 2)
                return RecoveryMath.median(indices.map { bins.occupied[$0] })
            }
            return NightSummary(wakeDate: day, wake: spans.last?.end, minutes: minutes,
                                otherMinutes: max(0, Int(other / 60)), hrv: [.sdnn: night],
                                pulse: bins.reading, pulseOdd: half(0), pulseEven: half(1),
                                respiratoryRate: vitals?.breathing(in: spans),
                                appleSleepingWristTemperature: vitals?.wrist(in: spans))
        }
    }
}
