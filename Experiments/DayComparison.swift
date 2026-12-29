import Foundation

// Synthetic experiments only. Each range contains known minute indices on one day.
// Never expand an aggregate such as "30 exercise minutes today" into invented timestamps.
struct DayComparison {
    struct Workout {
        let minutes: Range<Int>
        var paused: Set<Int> = []
        var reportedEffort: Int? = nil

        var active: Set<Int> { Set(minutes).subtracting(paused) }

        // Deliberately separate from automatic time accounting.
        var perceivedLoad: Int? {
            guard let effort = reportedEffort, (1...10).contains(effort), !active.isEmpty else { return nil }
            return active.count * effort
        }
    }

    let workouts: [Workout]
    let exercise: Set<Int>?
    var workoutMinutes: Set<Int> { workouts.reduce(into: Set<Int>()) { $0.formUnion($1.active) } }
    var outsideMinutes: Int? { exercise?.subtracting(workoutMinutes).count }
    var accountedMinutes: Int? {
        if workoutMinutes.isEmpty && exercise == nil { return nil }
        return workoutMinutes.count + (outsideMinutes ?? 0)
    }

    static func runChecks() {
        let hard = Workout(minutes: 0..<50, reportedEffort: 8)
        let easy = Workout(minutes: 0..<50, reportedEffort: 3)
        let unreported = Workout(minutes: 0..<50)
        let row = Workout(minutes: 50..<70, reportedEffort: 8)
        let easyLong = Workout(minutes: 0..<110, reportedEffort: 4)
        let movement = Set(32..<50).union(90..<102)
        let day = DayComparison(workouts: [hard, row], exercise: movement)
        let duplicate = DayComparison(workouts: [hard, unreported, row], exercise: movement)
        let paused = Workout(minutes: 0..<60, paused: Set(25..<35))
        precondition(day.accountedMinutes == 82 && day.outsideMinutes == 12)
        precondition(day.accountedMinutes == duplicate.accountedMinutes)
        precondition(DayComparison(workouts: [paused], exercise: nil).accountedMinutes == 50)
        precondition(DayComparison(workouts: [], exercise: movement).accountedMinutes == 30)
        precondition(DayComparison(workouts: [], exercise: nil).accountedMinutes == nil)
        precondition(DayComparison(workouts: [unreported], exercise: nil).outsideMinutes == nil)
        precondition(hard.active == easy.active && easy.active == unreported.active)
        precondition(hard.perceivedLoad == 400 && easy.perceivedLoad == 150 && row.perceivedLoad == 160)
        precondition(unreported.perceivedLoad == nil && Workout(minutes: 0..<30, reportedEffort: 0).perceivedLoad == nil)
        precondition(easyLong.perceivedLoad! > hard.perceivedLoad!)
        print("Synthetic day · 70 workout minutes + 12 outside = 82 unique minutes, even with a duplicate")
        print("50-minute lifts · 8/10, 3/10 and missing effort have identical automatic duration")
        print("Duration × effort · 110 min at 4/10 gives 440 vs 50 min at 8/10 giving 400")
        print("Time, perceived intensity and cardiovascular demand answer different questions.")
    }
}

DayComparison.runChecks()
