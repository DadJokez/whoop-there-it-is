import Foundation

struct BaselineVital: Codable, Equatable {
    let value: Double
    let baseline: Double?
}

struct RecoveryReading: Codable, Equatable {
    enum HRVWindow: String, Codable { case overnight, daily }
    let date: Date
    let score: Int?
    let hrv: BaselineVital?
    let restingHeartRate: BaselineVital?
    // Nil for older snapshots and when there is no current HRV reading.
    var hrvWindow: HRVWindow?
}

struct WorkoutRollup: Codable, Equatable {
    let title: String
    let date: Date
    let durationMinutes: Int
    let workingSets: Int?
    let loadedSets: Int?
    let volumePounds: Double?
}

struct TrainingRollup: Codable, Equatable {
    let liftCount: Int?
    let liftingMinutes: Int?
    let hevySessionCount: Int
    let workingSets: Int?
    let loadedSets: Int?
    let volumePounds: Double?
    let rowingMinutes: Int?
    let lastLift: WorkoutRollup?
    let lastHevyImport: Date?
}

struct SignalSnapshot: Codable, Equatable {
    static let widgetKind = "LiftSignal"
    let trainingUpdatedAt: Date
    let healthUpdatedAt: Date?
    let recovery: RecoveryReading?
    let sleepMinutes: Int?
    let sleepDate: Date?
    let training: TrainingRollup

    // Rolling totals are valid only for the local calendar day they were calculated on.
    func currentTraining(asOf date: Date, calendar: Calendar = .current) -> TrainingRollup? {
        guard trainingUpdatedAt <= date, calendar.isDate(trainingUpdatedAt, inSameDayAs: date) else { return nil }
        return training
    }

    func currentRecovery(asOf date: Date, calendar: Calendar = .current) -> RecoveryReading? {
        guard let recovery, let healthUpdatedAt, healthUpdatedAt <= date,
              calendar.isDate(healthUpdatedAt, inSameDayAs: date),
              calendar.isDate(recovery.date, inSameDayAs: date) else { return nil }
        return recovery
    }

    func currentSleep(asOf date: Date, calendar: Calendar = .current) -> Int? {
        guard let sleepDate, let healthUpdatedAt, healthUpdatedAt <= date, sleepDate <= healthUpdatedAt,
              calendar.isDate(sleepDate, inSameDayAs: date) else { return nil }
        return sleepMinutes
    }

    static func preview(now: Date = .now) -> Self {
        Self(trainingUpdatedAt: now, healthUpdatedAt: now,
             recovery: .init(date: now, score: 76,
                             hrv: .init(value: 55, baseline: 47),
                             restingHeartRate: .init(value: 53, baseline: 56), hrvWindow: .overnight),
             sleepMinutes: 442, sleepDate: now,
             training: .init(liftCount: 4, liftingMinutes: 201, hevySessionCount: 4,
                             workingSets: 48, loadedSets: 41, volumePounds: 28_420,
                             rowingMinutes: 17, lastLift: .init(title: "Upper Body",
                                 date: now, durationMinutes: 51, workingSets: 14, loadedSets: 12,
                                 volumePounds: 7_650), lastHevyImport: now))
    }
}

enum SnapshotStore {
    static var url: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "LiftSignalAppGroup") as? String else {
            return nil
        }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("widget-snapshot-v1.json")
    }

    static func load() -> SignalSnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SignalSnapshot.self, from: data)
    }

    static func save(_ snapshot: SignalSnapshot) throws {
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        try JSONEncoder().encode(snapshot).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

extension Int {
    var durationLabel: String {
        let hours = self / 60
        let minutes = self % 60
        return hours == 0 ? "\(minutes)m" : "\(hours)h \(String(format: "%02d", minutes))m"
    }
}
