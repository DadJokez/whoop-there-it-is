import Foundation

// Numeric readings are transient. The coverage report only receives time and source.
struct VitalSample {
    let observation: CoverageSample
    let value: Double
}

enum WatchHistory {
    static func sleep(asleep: [CoverageSample], awake: [CoverageSample], now: Date,
                       calendar: Calendar) -> SleepWindows {
        func intervals(_ samples: [CoverageSample]) -> [DateInterval] {
            samples.compactMap { sample in
                guard sample.source.isWatch, sample.start < sample.end, sample.end <= now else { return nil }
                return DateInterval(start: sample.start, end: sample.end)
            }
        }
        return SleepWindows(asleep: intervals(asleep), awake: intervals(awake), calendar: calendar)
    }

    // One instant cannot provide the two independent observations needed for overnight HRV.
    // Discard conflicting duplicates instead of choosing a value by query order.
    static func distinct(_ readings: [VitalSample], now: Date) -> [VitalSample] {
        var values = [Date: VitalSample]()
        var conflicts = Set<Date>()
        for reading in readings {
            let sample = reading.observation
            guard sample.source.isWatch, sample.start <= sample.end, sample.start < now, sample.end <= now,
                  reading.value.isFinite, reading.value > 0 else { continue }
            if let prior = values[sample.start], prior.value != reading.value || prior.observation.end != sample.end {
                conflicts.insert(sample.start)
            } else {
                values[sample.start] = reading
            }
        }
        for date in conflicts { values[date] = nil }
        return Array(values.values)
    }

    static func days(sdnn: [VitalSample], resting: [VitalSample], nights: [Date: [DateInterval]],
                     now: Date, calendar: Calendar) -> [RecoveryDay] {
        let today = calendar.startOfDay(for: now)
        let hrv = distinct(sdnn, now: now)
        let pulse = distinct(resting, now: now)
        return (0...21).map { index in
            let day = calendar.date(byAdding: .day, value: -index, to: today)!
            let night = nights[day] ?? []
            let overnight = hrv.filter { night.contains(where: $0.observation.fallsWithin) }
            let daily = hrv.filter { calendar.isDate($0.observation.start, inSameDayAs: day) }
            let heart = pulse.filter { calendar.isDate($0.observation.start, inSameDayAs: day) }
            return RecoveryDay(date: day,
                               overnightHRV: overnight.count >= 2 ? RecoveryMath.median(overnight.map(\.value)) : nil,
                               dailyHRV: RecoveryMath.median(daily.map(\.value)),
                               restingHeartRate: RecoveryMath.median(heart.map(\.value)))
        }
    }
}
