import Foundation

struct WeeklySets {
    /// Provisional classification of logged set effort, for display only.
    static let closeThreshold = 7.0

    struct Count: Equatable {
        var close = 0.0
        var notClose = 0.0
        var unrated = 0.0
        var total: Double { close + notClose + unrated }

        mutating func add(_ set: HevySet, weight: Double) {
            if set.type == .failure || (set.rpe.map { $0 >= WeeklySets.closeThreshold } ?? false) {
                close += weight
            } else if set.rpe != nil { notClose += weight }
            else { unrated += weight }
        }
    }

    struct Row {
        let muscle: Muscle?
        let current: Count
        let average: Double?
        var label: String { muscle?.label ?? "Unassigned" }
    }

    let newest: Date
    let stale: Bool
    let rows: [Row]
    let titles: [String: String]
    let hasComparison: Bool

    init?(workouts: [HevyWorkout], latestHealthLift: Date?, overrides: [String: Muscle],
          now: Date, calendar: Calendar) {
        let completed = workouts.filter { $0.start < $0.end && $0.end <= now }
        guard let last = completed.map(\.start).max(), let first = completed.map(\.start).min() else { return nil }
        newest = last
        stale = latestHealthLift.map { $0 > last } ?? false
        // For stale logs present the last imported week, clearly dated, with its own preceding blocks.
        let anchor = calendar.startOfDay(for: stale ? last : now)
        let currentStart = calendar.date(byAdding: .day, value: -6, to: anchor)!
        let priorStart = calendar.date(byAdding: .day, value: -28, to: currentStart)!
        let covered = calendar.startOfDay(for: first) <= priorStart && last >= currentStart
        hasComparison = covered
        var current: [Muscle?: Count] = [:], previous: [Muscle?: Count] = [:]
        var names = [String: String]()
        for workout in completed where workout.start >= priorStart {
            let recent = workout.start >= currentStart
            for exercise in workout.exercises {
                let key = ExerciseMuscles.normalized(exercise.title)
                let mapping = ExerciseMuscles.lookup(exercise.title, overrides: overrides)
                for set in exercise.sets where set.reps >= 1 && set.type != .warmup && set.type != .dropset {
                    if names[key] == nil { names[key] = exercise.title }
                    func credit(_ muscle: Muscle?, _ weight: Double) {
                        if recent { current[muscle, default: Count()].add(set, weight: weight) }
                        else { previous[muscle, default: Count()].add(set, weight: weight) }
                    }
                    credit(mapping?.primary, 1)
                    for secondary in mapping?.secondary ?? [] { credit(secondary, 0.5) }
                }
            }
        }
        titles = names
        let muscles: [Muscle?] = Muscle.allCases.map { $0 } + [nil]
        rows = muscles.compactMap { muscle in
            guard current[muscle] != nil || (covered && previous[muscle] != nil) else { return nil }
            return Row(muscle: muscle, current: current[muscle] ?? Count(),
                       average: covered ? (previous[muscle]?.total ?? 0) / 4 : nil)
        }
    }
}
