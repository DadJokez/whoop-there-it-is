import Foundation

extension ReplayPeriod {
    func example() -> [NightSummary] {
        dates.enumerated().map { index, day in
            let phase = Double(index)
            let missing = index.isMultiple(of: 13)
            let minutes: Int? = missing ? nil : 330 + (index * 7) % 170
            let samples = (0..<(missing ? 0 : 1 + index % 5)).map { offset in
                45 + 7 * sin(0.8 * phase) + 4 * cos(phase + Double(offset))
            }
            let hrv = HRVNight(samples: samples, spanMinutes: max(0, samples.count - 1) * 45, minutes: minutes)
            let bpm = 55 + 3 * cos(phase / 2)
            let bins = (minutes ?? 0) / 15
            let pulse = WatchPulse.Reading(occupied: bins, possible: bins, median: missing ? nil : bpm)
            return NightSummary(wakeDate: day, wake: missing ? nil : day.addingTimeInterval(7 * 3600),
                                minutes: minutes, otherMinutes: 0, hrv: [.sdnn: hrv], pulse: pulse,
                                pulseOdd: missing ? nil : bpm + cos(phase), pulseEven: missing ? nil : bpm - cos(phase),
                                respiratoryRate: missing ? nil : (index % 9 == 0 ? 17 : 14),
                                appleSleepingWristTemperature: missing ? nil : (index % 9 == 0 ? 36.5 : 35.9))
        }
    }
}
