import Foundation

/// A personal observation, never an input to either score.
struct CheckIn: Codable, Equatable {
    let day: Date
    var feeling: Int
    let morning: Int?
    let original: Int?
}

struct CheckIns: Codable, Equatable {
    private(set) var entries: [CheckIn] = []

    func recent(now: Date, calendar: Calendar) -> [CheckIn] {
        let today = calendar.startOfDay(for: now)
        let first = calendar.date(byAdding: .day, value: -27, to: today)!
        return entries.filter { $0.day >= first && $0.day <= today }
    }

    mutating func record(_ feeling: Int, snapshot: SignalSnapshot?, now: Date, calendar: Calendar) {
        guard (1...5).contains(feeling) else { return }
        let today = calendar.startOfDay(for: now)
        entries = recent(now: now, calendar: calendar)
        if let index = entries.firstIndex(where: { $0.day == today }) {
            // Editing how you felt must not pick up a later calculation.
            entries[index].feeling = feeling
        } else {
            let signal = snapshot?.currentDay(asOf: now, calendar: calendar)
            let original = snapshot?.currentRecovery(asOf: now, calendar: calendar)
            entries.append(CheckIn(day: today, feeling: feeling, morning: signal?.recovery, original: original?.score))
        }
    }

    struct Comparison {
        let count: Int
        let morning: Int?
        let original: Int?
    }

    // Compare only the exact same dates. Unscored check-ins are still visible.
    static func compare(_ entries: [CheckIn], range: ClosedRange<Int>) -> Comparison {
        let pairs = entries.filter { range.contains($0.feeling) && $0.morning != nil && $0.original != nil }
        func mean(_ values: [Int]) -> Int? {
            values.isEmpty ? nil : Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
        }
        return Comparison(count: pairs.count, morning: mean(pairs.compactMap(\.morning)),
                          original: mean(pairs.compactMap(\.original)))
    }
}
