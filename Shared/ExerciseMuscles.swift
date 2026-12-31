import Foundation

enum Muscle: String, Codable, CaseIterable {
    case abdominals, abductors, adductors, biceps, calves, chest, forearms, glutes, hamstrings
    case lats, lowerBack, neck, quadriceps, shoulders, traps, triceps, upperBack

    var label: String {
        switch self {
        case .lowerBack: "Lower back"
        case .upperBack: "Upper back"
        default: rawValue.capitalized
        }
    }
}

struct ExerciseMuscles: Equatable {
    let primary: Muscle
    let secondary: [Muscle]

    static func normalized(_ title: String) -> String {
        title.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func lookup(_ title: String, overrides: [String: Muscle]) -> Self? {
        let key = normalized(title)
        if let chosen = overrides[key] { return Self(primary: chosen, secondary: []) }
        return table[key]
    }

    // Built-in exercise names only. Muscle assignments are editable estimates for training history.
    static let table: [String: ExerciseMuscles] = {
        var table = [String: ExerciseMuscles]()
        func add(_ primary: Muscle, _ secondary: [Muscle], _ titles: [String]) {
            for title in titles { table[normalized(title)] = Self(primary: primary, secondary: secondary) }
        }
        add(.abdominals, [], [
            "Bicycle Crunch", "Bicycle Crunch Raised Legs", "Cable Crunch", "Crunch", "Crunch (Machine)",
            "Crunch (Weighted)", "Decline Crunch", "Decline Crunch (Weighted)", "Knee Raise Parallel Bars",
            "Leg Raise Parallel Bars", "Lying Knee Raise", "Lying Leg Raise", "Spiderman",
        ])
        add(.abdominals, [.forearms], [
            "Hanging Knee Raise", "Hanging Leg Raise",
        ])
        add(.abductors, [], [
            "Hip Abduction (Cable)", "Hip Abduction (Machine)",
        ])
        add(.adductors, [], [
            "Hip Adduction (Cable)", "Hip Adduction (Machine)",
        ])
        add(.biceps, [], [
            "21s Bicep Curl", "Behind the Back Curl (Cable)", "Bicep Curl (Barbell)", "Bicep Curl (Cable)",
            "Bicep Curl (Dumbbell)", "Bicep Curl (Machine)", "Bicep Curl (Suspension)",
            "Overhead Curl (Cable)", "Preacher Curl (Barbell)", "Preacher Curl (Dumbbell)",
            "Preacher Curl (Machine)", "Spider Curl (Barbell)", "Spider Curl (Dumbbell)",
        ])
        add(.biceps, [.forearms], [
            "Cross Body Hammer Curl", "Hammer Curl (Band)", "Hammer Curl (Cable)", "Hammer Curl (Dumbbell)",
            "Reverse Curl (Barbell)", "Reverse Curl (Cable)", "Reverse Curl (Dumbbell)",
            "Reverse Grip Concentration Curl", "Seated Incline Hammer Curl (Dumbbell)",
            "Waiter Curl (Dumbbell)",
        ])
        add(.calves, [], [
            "Calf Extension (Machine)", "Seated Calf Raise", "Standing Calf Raise",
            "Standing Calf Raise (Barbell)", "Standing Calf Raise (Dumbbell)", "Standing Calf Raise (Machine)",
        ])
        add(.chest, [], [
            "Butterfly (Pec Deck)", "Cable Fly Crossovers", "Chest Fly (Band)", "Chest Fly (Dumbbell)",
            "Chest Fly (Machine)", "Chest Fly (Suspension)", "Decline Chest Fly (Dumbbell)",
            "Incline Chest Fly (Dumbbell)", "Low Cable Fly Crossovers", "Single Arm Cable Crossover",
        ])
        add(.chest, [.abdominals, .shoulders, .triceps], [
            "Plank Pushup",
        ])
        add(.chest, [.shoulders, .triceps], [
            "Bench Press", "Bench Press (Barbell)", "Bench Press (Cable)", "Bench Press (Dumbbell)",
            "Bench Press (Smith Machine)", "Chest Dip", "Chest Dip (Assisted)", "Chest Press (Band)",
            "Chest Press (Machine)", "Clap Push Ups", "Decline Bench Press (Barbell)", "Decline Push Up",
            "Incline Bench Press (Barbell)", "Incline Bench Press (Dumbbell)",
            "Incline Bench Press (Smith Machine)", "Incline Chest Press (Machine)",
            "Iso-Lateral Chest Press (Machine)", "Push Up", "Ring Dips",
        ])
        add(.forearms, [], [
            "Behind the Back Wrist Curl (Barbell)", "Reverse Wrist Curl (Dumbbell)",
            "Seated Palms Up Wrist Curl", "Seated Wrist Curl (Barbell)",
        ])
        add(.glutes, [.abductors], [
            "Lateral Leg Raises",
        ])
        add(.glutes, [.adductors, .hamstrings, .quadriceps], [
            "Glute Bridge (Barbell)", "Hip Thrust (Barbell)", "Hip Thrust (Dumbbell)", "Hip Thrust (Machine)",
            "Hip Thrust (Smith Machine)",
        ])
        add(.glutes, [.hamstrings], [
            "Glute Kickback (Machine)", "Glute Kickback on Floor", "Standing Cable Glute Kickbacks",
        ])
        add(.glutes, [.hamstrings, .lowerBack], [
            "Cable Pull Through",
        ])
        add(.glutes, [.hamstrings, .lowerBack, .quadriceps], [
            "Deadlift (Band)", "Deadlift (Barbell)", "Deadlift (Dumbbell)", "Sumo Deadlift",
        ])
        add(.glutes, [.hamstrings, .quadriceps], [
            "Glute Bridge", "Hip Thrust",
        ])
        add(.hamstrings, [.calves], [
            "Lying Leg Curl (Machine)", "Seated Leg Curl (Machine)", "Standing Leg Curls",
        ])
        add(.hamstrings, [.glutes], [
            "Glute Ham Raise", "Nordic Hamstrings Curls",
        ])
        add(.hamstrings, [.glutes, .lats, .lowerBack, .upperBack], [
            "Good Morning (Barbell)", "Romanian Deadlift (Barbell)", "Romanian Deadlift (Dumbbell)",
            "Romanian Deadlift (Smith Machine)", "Single Leg Romanian Deadlift (Barbell)",
        ])
        add(.hamstrings, [.glutes, .lowerBack], [
            "Single Leg Romanian Deadlift (Dumbbell)",
        ])
        add(.lats, [.biceps], [
            "Lat Pulldown", "Lat Pulldown (Band)", "Lat Pulldown (Cable)", "Lat Pulldown (Machine)",
            "Single Arm Lat Pulldown",
        ])
        add(.lats, [.biceps, .forearms, .upperBack], [
            "Chin Up", "Chin Up (Assisted)", "Chin Up (Weighted)", "Dumbbell Row", "Kipping Pull Up",
            "Negative Pull Up", "Pull Up", "Pull Up (Assisted)", "Pull Up (Band)",
        ])
        add(.lats, [.chest, .triceps, .upperBack], [
            "Pullover (Dumbbell)", "Pullover (Machine)",
        ])
        add(.lats, [.triceps], [
            "Rope Straight Arm Pulldown", "Straight Arm Lat Pulldown (Cable)",
        ])
        add(.lowerBack, [], [
            "Back Extension (Machine)",
        ])
        add(.lowerBack, [.glutes, .hamstrings], [
            "Back Extension (Hyperextension)", "Back Extension (Weighted Hyperextension)", "Superman",
        ])
        add(.neck, [], [
            "Lying Neck Curls", "Lying Neck Curls (Weighted)", "Lying Neck Extension",
            "Lying Neck Extension (Weighted)",
        ])
        add(.quadriceps, [], [
            "Leg Extension (Machine)", "Single Leg Extensions",
        ])
        add(.quadriceps, [.abductors, .glutes, .hamstrings], [
            "Lateral Lunge",
        ])
        add(.quadriceps, [.adductors, .glutes, .hamstrings], [
            "Sumo Squat (Barbell)",
        ])
        add(.quadriceps, [.calves, .glutes, .hamstrings], [
            "Jump Squat", "Jumping Lunge",
        ])
        add(.quadriceps, [.glutes, .hamstrings], [
            "Belt Squat (Machine)", "Box Squat (Barbell)", "Bulgarian Split Squat (Barbell)",
            "Bulgarian Split Squat (Dumbbell)", "Dumbbell Step Up", "Front Squat", "Full Squat",
            "Goblet Squat", "Hack Squat", "Hack Squat (Machine)", "Leg Press (Machine)",
            "Leg Press Horizontal (Machine)", "Lunge", "Lunge (Barbell)", "Lunge (Dumbbell)",
            "Pause Squat (Barbell)", "Pendulum Squat (Machine)", "Single Leg Press (Machine)",
            "Split Squat (Dumbbell)", "Squat", "Squat (Barbell)", "Squat (Machine)", "Squat (Smith Machine)",
            "Step Up",
        ])
        add(.quadriceps, [.glutes, .hamstrings, .shoulders, .triceps, .upperBack], [
            "Overhead Dumbbell Lunge",
        ])
        add(.shoulders, [], [
            "Front Raise (Band)", "Front Raise (Barbell)", "Front Raise (Cable)", "Front Raise (Dumbbell)",
            "Lateral Raise (Band)", "Lateral Raise (Cable)", "Lateral Raise (Dumbbell)",
            "Lateral Raise (Machine)",
        ])
        add(.shoulders, [.abdominals, .triceps], [
            "Overhead Press (Barbell)",
        ])
        add(.shoulders, [.biceps], [
            "Face Pull",
        ])
        add(.shoulders, [.biceps, .forearms, .traps, .upperBack], [
            "Upright Row (Barbell)", "Upright Row (Cable)", "Upright Row (Dumbbell)",
        ])
        add(.shoulders, [.chest, .triceps], [
            "Pike Pushup",
        ])
        add(.shoulders, [.traps], [
            "Overhead Plate Raise",
        ])
        add(.shoulders, [.triceps], [
            "Kettlebell Shoulder Press", "Overhead Press (Dumbbell)", "Overhead Press (Smith Machine)",
            "Seated Overhead Press (Barbell)", "Seated Overhead Press (Dumbbell)",
            "Seated Shoulder Press (Machine)", "Shoulder Press (Dumbbell)", "Shoulder Press (Machine Plates)",
            "Shoulder Press (Machine)",
        ])
        add(.shoulders, [.upperBack], [
            "Band Pullaparts", "Chest Supported Reverse Fly (Dumbbell)", "Chest Supported Y Raise (Dumbbell)",
            "Rear Delt Reverse Fly (Cable)", "Rear Delt Reverse Fly (Dumbbell)",
            "Rear Delt Reverse Fly (Machine)", "Reverse Fly Single Arm (Cable)",
        ])
        add(.traps, [.neck], [
            "Shrug (Barbell)", "Shrug (Cable)", "Shrug (Dumbbell)", "Shrug (Machine)",
        ])
        add(.triceps, [], [
            "Overhead Triceps Extension (Cable)", "Seated Triceps Press",
            "Single Arm Tricep Extension (Dumbbell)", "Skullcrusher (Barbell)", "Skullcrusher (Dumbbell)",
            "Triceps Extension (Cable)", "Triceps Kickback (Cable)", "Triceps Kickback (Dumbbell)",
            "Triceps Pressdown", "Triceps Pushdown",
        ])
        add(.triceps, [.chest, .shoulders], [
            "Bench Dip", "Bench Press - Close Grip (Barbell)", "Triceps Dip",
        ])
        add(.triceps, [.shoulders], [
            "Floor Triceps Dip",
        ])
        add(.upperBack, [.biceps, .forearms, .lats], [
            "Bent Over Row (Band)", "Bent Over Row (Barbell)", "Bent Over Row (Dumbbell)",
            "Bent Over Row (Smith Machine)", "Chest Supported Incline Row (Dumbbell)",
            "Chest Supported T Bar Row", "Inverted Row", "Landmine Row", "Meadows Rows (Barbell)",
            "Pendlay Row (Barbell)", "Renegade Row (Dumbbell)", "Seal Row (Barbell)", "Seal Row (Dumbbell)",
            "Seated Cable Row - Bar Grip", "Seated Cable Row - V Grip (Cable)", "Seated Row (Machine)",
            "Single Arm Cable Row", "T Bar Row",
        ])
        add(.upperBack, [.biceps, .forearms, .lats, .traps], [
            "Seated Cable Row - Bar Wide Grip",
        ])
        add(.upperBack, [.biceps, .lats], [
            "Seated Rowing (Cable)",
        ])
        add(.upperBack, [.glutes, .hamstrings, .lats, .lowerBack, .traps], [
            "Rack Pull",
        ])
        return table
    }()
}

struct MuscleStore {
    let directory: URL
    var file: URL { directory.appendingPathComponent("exercise-muscles-v1.json") }

    func load() throws -> [String: Muscle] {
        do { return try JSONDecoder().decode([String: Muscle].self, from: Data(contentsOf: file)) }
        catch CocoaError.fileReadNoSuchFile { return [:] }
    }

    func save(_ assignments: [String: Muscle], write: (Data, URL) throws -> Void = { try $0.writePrivate(to: $1) }) throws {
        try write(JSONEncoder().encode(assignments), file)
    }
}
