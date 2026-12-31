import Foundation

/// A personal observation, never an input to either score.
struct CheckIn: Codable, Equatable {
    let day: Date
    var feeling: Int
    let scores: [String: Int]
    let blinded: Bool?
    let recordedAt: Date

    var morning: Int? { scores["morning-v1"] }
    var original: Int? { scores["original-21d"] }
}

struct CheckIns: Codable, Equatable {
    private(set) var entries: [CheckIn] = []

    init(entries: [CheckIn] = []) {
        self.entries = Array(entries.sorted { $0.day < $1.day }.suffix(1095))
    }

    mutating func refresh(using load: () throws -> CheckIns) -> String? {
        do {
            self = try load()
            return nil
        } catch {
            return "Couldn’t open saved check-ins. Unlock your iPhone and refresh."
        }
    }

    func recent(now: Date, calendar: Calendar) -> [CheckIn] {
        let today = calendar.startOfDay(for: now)
        let first = calendar.date(byAdding: .day, value: -27, to: today)!
        return entries.filter { $0.day >= first && $0.day <= today }
    }

    func shouldHideRecovery(enabled: Bool, skippedDay: Date?, now: Date, calendar: Calendar) -> Bool {
        let day = calendar.startOfDay(for: now)
        return enabled && skippedDay != day && !entries.contains { $0.day == day }
    }

    mutating func record(_ feeling: Int, snapshot: SignalSnapshot?, trial: MorningV2.Result? = nil,
                         blinded: Bool, now: Date, calendar: Calendar) {
        guard (1...5).contains(feeling) else { return }
        let today = calendar.startOfDay(for: now)
        if let index = entries.firstIndex(where: { $0.day == today }) {
            entries[index].feeling = feeling
            return
        }
        var scores = [String: Int]()
        scores["morning-v1"] = snapshot?.currentDay(asOf: now, calendar: calendar)?.recovery
        scores["original-21d"] = snapshot?.currentRecovery(asOf: now, calendar: calendar)?.score
        if let trial, trial.day == today { scores[MorningV2.id] = trial.estimate?.score }
        let entry = CheckIn(day: today, feeling: feeling, scores: scores, blinded: blinded, recordedAt: now)
        let index = entries.firstIndex { $0.day > today } ?? entries.endIndex
        entries.insert(entry, at: index)
        if entries.count > 1095 { entries.removeFirst(entries.count - 1095) }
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

struct CheckInStore {
    private let v1: URL
    private let v2: URL
    private let write: (Data, URL) throws -> Void

    init(directory: URL, write: @escaping (Data, URL) throws -> Void = { try $0.writePrivate(to: $1) }) {
        v1 = directory.appendingPathComponent("check-ins-v1.json")
        v2 = directory.appendingPathComponent("check-ins-v2.json")
        self.write = write
    }

    private struct Legacy: Decodable {
        struct Entry: Decodable {
            let day: Date
            let feeling: Int
            let morning: Int?
            let original: Int?
        }
        let entries: [Entry]
    }

    private func dataIfPresent(_ url: URL) throws -> Data? {
        do { return try Data(contentsOf: url) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
    }

    func load() throws -> CheckIns {
        // A corrupt or protected v2 is an error. Only a missing file permits migration.
        if let data = try dataIfPresent(v2) {
            let log = try JSONDecoder().decode(CheckIns.self, from: data)
            return CheckIns(entries: log.entries)
        }
        guard let data = try dataIfPresent(v1) else { return CheckIns() }
        let old = try JSONDecoder().decode(Legacy.self, from: data)
        let migrated = CheckIns(entries: old.entries.map { old in
            var scores = [String: Int]()
            scores["morning-v1"] = old.morning
            scores["original-21d"] = old.original
            return CheckIn(day: old.day, feeling: old.feeling, scores: scores, blinded: nil, recordedAt: old.day)
        })
        try save(migrated)
        // V2 is authoritative after the protected write. A cleanup failure must
        // not make the first launch report a failed load or hide the new log.
        try? FileManager.default.removeItem(at: v1)
        return migrated
    }

    func save(_ log: CheckIns) throws {
        try write(JSONEncoder().encode(log), v2)
    }

    func deleteAll() throws {
        // Remove the legacy file first so a failed deletion cannot resurrect it.
        for url in [v1, v2] {
            do { try FileManager.default.removeItem(at: url) }
            catch let error as CocoaError where error.code == .fileNoSuchFile { continue }
        }
    }
}
