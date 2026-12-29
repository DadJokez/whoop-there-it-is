import Foundation

struct HevySession: Codable, Equatable {
    let title: String
    let start: Date
    let end: Date
    let workingSets: Int
    let loadedSets: Int
    let volumePounds: Double
}

struct TrainingSession {
    let title: String
    let start: Date
    let end: Date
    var hevy: HevySession? = nil

    // Only the original Health workout can carry a linked effort. Never encode it into the widget.
    var record: WorkoutRecord?

    var activeIntervals: [DateInterval] {
        if let record { return record.activeIntervals }
        return end > start ? [DateInterval(start: start, end: end)] : []
    }

    var minutes: Int { Int((SleepWindows.duration(activeIntervals) / 60).rounded()) }

    var rollup: WorkoutRollup {
        .init(title: title, date: start, durationMinutes: minutes, workingSets: hevy?.workingSets,
              loadedSets: hevy?.loadedSets, volumePounds: hevy.flatMap { $0.loadedSets > 0 ? $0.volumePounds : nil })
    }

    func matches(_ other: Self) -> Bool {
        let overlap = min(end, other.end).timeIntervalSince(max(start, other.start))
        let shortestDuration = min(end.timeIntervalSince(start), other.end.timeIntervalSince(other.start))
        return overlap >= max(60, shortestDuration * 0.5)
            || (abs(start.timeIntervalSince(other.start)) <= 5 * 60 && overlap > 0)
    }
}

enum TrainingMath {
    static func rollup(lifts: [TrainingSession]?, rowing: [TrainingSession]?, hevy: [HevySession],
                       importDate: Date?, now: Date, calendar: Calendar) -> (totals: TrainingRollup, lastRecord: WorkoutRecord?) {
        let start = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) ?? now
        let week = DateInterval(start: start, end: now)
        let imported = hevy.filter { $0.start < $0.end && $0.end <= now }.map {
            TrainingSession(title: $0.title, start: $0.start, end: $0.end, hevy: $0)
        }
        var sessions = imported
        let completed = (lifts ?? []).filter { $0.start < $0.end && $0.end <= now }
        let ordered = completed.sorted { lhs, rhs in
            if lhs.minutes != rhs.minutes { return lhs.minutes > rhs.minutes }
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            return (lhs.record?.recorder ?? "") < (rhs.record?.recorder ?? "")
        }
        for lift in ordered {
            if !sessions.contains(where: { $0.matches(lift) }) { sessions.append(lift) }
        }

        let recent = sessions.filter { week.contains($0.start) }
        let records = recent.compactMap(\.hevy)
        let loadedSets = records.reduce(0) { $0 + $1.loadedSets }
        let rowingPeriods = (rowing ?? []).filter { $0.end <= now }.flatMap(\.activeIntervals).compactMap {
            $0.intersection(with: week)
        }
        let rowingMinutes = Int((SleepWindows.merge(rowingPeriods).reduce(0) { $0 + $1.duration } / 60).rounded())
        let countAvailable = lifts != nil || !recent.isEmpty
        let last = sessions.max { $0.start < $1.start }
        let liftSeconds = SleepWindows.duration(SleepWindows.merge(recent.flatMap(\.activeIntervals)))
        let totals = TrainingRollup(liftCount: countAvailable ? recent.count : nil,
                     liftingMinutes: countAvailable ? Int((liftSeconds / 60).rounded()) : nil,
                     hevySessionCount: records.count,
                     workingSets: records.isEmpty ? nil : records.reduce(0) { $0 + $1.workingSets },
                     loadedSets: loadedSets > 0 ? loadedSets : nil,
                     volumePounds: loadedSets > 0 ? records.reduce(0) { $0 + $1.volumePounds } : nil,
                     rowingMinutes: rowing == nil ? nil : rowingMinutes,
                     lastLift: last?.rollup, lastHevyImport: importDate)
        return (totals, last?.record)
    }
}

enum HevyCSV {
    enum ImportError: LocalizedError {
        case unreadable, invalidCSV, missingColumns, invalidRow(Int), noLiftingSessions
        var errorDescription: String? {
            switch self {
            case .unreadable: "Choose a UTF-8 Hevy workout export."
            case .invalidCSV: "The workout file contains a malformed quoted field."
            case .missingColumns: "Choose Hevy’s Export Workouts CSV."
            case let .invalidRow(number): "Workout dates or set data could not be read in row \(number)."
            case .noLiftingSessions: "This export contains no lifting sets."
            }
        }
    }

    static func decode(_ data: Data) throws -> [HevySession] {
        guard let text = String(data: data, encoding: .utf8) else { throw ImportError.unreadable }
        let rows = try parse(text.replacingOccurrences(of: "\u{feff}", with: "", options: .anchored))
        guard let header = rows.first else { throw ImportError.missingColumns }
        let columns = header.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        let required = ["title", "start_time", "end_time", "exercise_title", "set_type", "reps"]
        guard required.allSatisfy(columns.contains),
              columns.contains("weight_kg") || columns.contains("weight_lbs") || columns.contains("weight_lb") else {
            throw ImportError.missingColumns
        }
        let poundColumn = columns.contains("weight_lbs") ? "weight_lbs" : "weight_lb"
        let dateFormats = ["d MMM yyyy, HH:mm:ss", "d MMM yyyy, HH:mm", "d MMM yyyy, h:mm a", "yyyy-MM-dd HH:mm:ss"]
            .map { format in
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.calendar = Calendar(identifier: .gregorian)
                formatter.dateFormat = format
                return formatter
            }
        let iso = ISO8601DateFormatter()
        let isoFractional = ISO8601DateFormatter()
        isoFractional.formatOptions.insert(.withFractionalSeconds)
        var dateCache: [String: Date] = [:]
        func date(_ value: String) -> Date? {
            if let cached = dateCache[value] { return cached }
            let parsed = iso.date(from: value) ?? isoFractional.date(from: value)
                ?? dateFormats.lazy.compactMap { $0.date(from: value) }.first
            dateCache[value] = parsed
            return parsed
        }

        // A Hevy workout has a row per set. Keep counts and volume separately
        // so bodyweight sets count and timer-only cardio doesn't enter lifting load.
        struct Key: Hashable { let title: String; let start: Date; let end: Date }
        var totals: [Key: (working: Int, loaded: Int, volume: Double)] = [:]

        for (index, row) in rows.dropFirst().enumerated() where row.contains(where: { !$0.isEmpty }) {
            guard row.count == header.count else { throw ImportError.invalidRow(index + 2) }
            func field(_ name: String) -> String {
                guard let column = columns.firstIndex(of: name) else { return "" }
                return row[column].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let exercise = field("exercise_title")
            let repText = field("reps")
            let setType = field("set_type").lowercased()
            guard !exercise.isEmpty, !repText.isEmpty, !["warmup", "warm-up", "warm_up"].contains(setType) else { continue }
            let name = exercise.lowercased()
            // A substring of “Throwing” or a cable rowing exercise is not a rowing machine.
            let ergNames = ["rowing", "rowing machine", "row erg", "rowerg", "rower", "indoor rowing"]
            guard !ergNames.contains(name) else { continue }
            guard let reps = Int(repText), reps >= 0,
                  let start = date(field("start_time")), let end = date(field("end_time")), end >= start else {
                throw ImportError.invalidRow(index + 2)
            }
            guard reps > 0 else { continue }
            let title = field("title")
            let key = Key(title: title.isEmpty ? "Strength Training" : title, start: start, end: end)
            var summary = totals[key] ?? (0, 0, 0)
            summary.working += 1
            let kg = field("weight_kg")
            let pounds = field(poundColumn)
            let weight = kg.isEmpty ? Double(pounds) : Double(kg).map { $0 * 2.2046226218 }
            if let weight, weight.isFinite, weight > 0, weight < 100_000, reps < 100_000 {
                summary.loaded += 1
                summary.volume += weight * Double(reps)
            }
            totals[key] = summary
        }
        guard !totals.isEmpty else { throw ImportError.noLiftingSessions }
        return totals.map { key, value in
            HevySession(title: key.title, start: key.start, end: key.end, workingSets: value.working,
                         loadedSets: value.loaded, volumePounds: value.volume)
        }.sorted { $0.start > $1.start }
    }

    private static func parse(_ text: String) throws -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var closedQuote = false
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            index = text.index(after: index)
            if quoted {
                if character == "\"" {
                    if index < text.endIndex, text[index] == "\"" {
                        field.append("\"")
                        index = text.index(after: index)
                    } else {
                        quoted = false
                        closedQuote = true
                    }
                } else {
                    field.append(character)
                }
            } else if character == "," || character.isNewline {
                row.append(field)
                field = ""
                closedQuote = false
                if character.isNewline {
                    rows.append(row)
                    row = []
                }
            } else if character == "\"", field.isEmpty, !closedQuote {
                quoted = true
            } else if character == "\"" || closedQuote {
                throw ImportError.invalidCSV
            } else {
                field.append(character)
            }
        }
        guard !quoted else { throw ImportError.invalidCSV }
        if !field.isEmpty || !row.isEmpty || closedQuote { rows.append(row + [field]) }
        return rows
    }
}
