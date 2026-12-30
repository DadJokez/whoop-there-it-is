import Foundation

enum HevySetType: String, Codable { case normal, warmup, failure, dropset, other }

struct HevySet: Codable, Equatable {
    let index: Int
    let type: HevySetType
    let reps: Int
    let pounds: Double?
    let rpe: Double?
}

struct HevyExercise: Codable, Equatable {
    let title: String
    let sets: [HevySet]
}

struct HevyWorkout: Codable, Equatable {
    let title: String
    let start: Date
    let end: Date
    let exercises: [HevyExercise]

    var session: HevySession {
        var working = 0, loaded = 0, volume = 0.0
        for exercise in exercises {
            for set in exercise.sets where set.type != .warmup && set.reps > 0 {
                working += 1
                if let pounds = set.pounds, pounds.isFinite, pounds > 0, pounds < 100_000, set.reps < 100_000 {
                    loaded += 1
                    volume += pounds * Double(set.reps)
                }
            }
        }
        return HevySession(title: title, start: start, end: end, workingSets: working,
                           loadedSets: loaded, volumePounds: volume)
    }
}

struct HevyLog: Codable, Equatable {
    let workouts: [HevyWorkout]
    let ignoredRPE: Int
    let importedAt: Date
}

struct HevyLibrary {
    let sessions: [HevySession]
    let importedAt: Date
    let log: HevyLog?

    init(log: HevyLog) {
        self.log = log
        sessions = log.workouts.map(\.session)
        importedAt = log.importedAt
    }

    init(sessions: [HevySession], importedAt: Date) {
        log = nil
        self.sessions = sessions
        self.importedAt = importedAt
    }

    var detail: String {
        guard let log else { return "Re-import for exercise detail" }
        return "Ignored RPE cells · \(log.ignoredRPE)"
    }
}

struct HevyStore {
    let directory: URL
    var summary: URL { directory.appendingPathComponent("hevy-summary-v1.json") }
    var file: URL { directory.appendingPathComponent("hevy-log-v2.json") }

    static func local() throws -> Self {
        try Self(directory: FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                   appropriateFor: nil, create: true))
    }

    func load() throws -> HevyLibrary? {
        struct Legacy: Decodable {
            let sessions: [HevySession]
            let importedAt: Date
        }
        do {
            let log = try JSONDecoder().decode(HevyLog.self, from: Data(contentsOf: file))
            return HevyLibrary(log: log)
        } catch CocoaError.fileReadNoSuchFile {
            do {
                let old = try JSONDecoder().decode(Legacy.self, from: Data(contentsOf: summary))
                return HevyLibrary(sessions: old.sessions, importedAt: old.importedAt)
            } catch CocoaError.fileReadNoSuchFile { return nil }
        }
    }

    func replace(_ log: HevyLog, write: (Data, URL) throws -> Void = { try $0.writePrivate(to: $1) }) throws {
        try write(JSONEncoder().encode(log), file)
        // Old summaries never take precedence, even if the device locks during cleanup.
        try? FileManager.default.removeItem(at: summary)
    }
}

extension Data {
    func writePrivate(to destination: URL, protection: WritingOptions = .completeFileProtection) throws {
        var url = destination
        try write(to: url, options: [.atomic, protection])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }
}
