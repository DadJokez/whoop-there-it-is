import Foundation

struct CardioStore {
    let directory: URL
    var anchorURL: URL { directory.appendingPathComponent("load-anchor-v1.json") }
    var historyURL: URL { directory.appendingPathComponent("load-history-v1.json") }

    func observation() throws -> CardioLoad.Observation? {
        do { return try JSONDecoder().decode(CardioLoad.Observation.self, from: Data(contentsOf: anchorURL)) }
        catch CocoaError.fileReadNoSuchFile { return nil }
    }

    func history(now: Date, calendar: Calendar) throws -> [Date: CardioLoad.Day]? {
        let contents: [String: CardioLoad.Day]
        do { contents = try JSONDecoder().decode([String: CardioLoad.Day].self, from: Data(contentsOf: historyURL)) }
        catch CocoaError.fileReadNoSuchFile { return nil }
        let formatter = Self.dayFormat(calendar)
        var mapped: [Date: CardioLoad.Day] = [:]
        for (key, day) in contents {
            if let date = formatter.date(from: key) { mapped[calendar.startOfDay(for: date)] = day }
        }
        return CardioLoad.capped(mapped, now: now, calendar: calendar)
    }

    func save(_ observation: CardioLoad.Observation, write: (Data, URL) throws -> Void = { try $0.writePrivate(to: $1) }) throws {
        try write(JSONEncoder().encode(observation), anchorURL)
    }

    func save(history: [Date: CardioLoad.Day], now: Date, calendar: Calendar,
              write: (Data, URL) throws -> Void = { try $0.writePrivate(to: $1) }) throws {
        let formatter = Self.dayFormat(calendar)
        var mapped: [String: CardioLoad.Day] = [:]
        for (date, day) in CardioLoad.capped(history, now: now, calendar: calendar) {
            mapped[formatter.string(from: date)] = day
        }
        try write(JSONEncoder().encode(mapped), historyURL)
    }

    private static func dayFormat(_ calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }
}
