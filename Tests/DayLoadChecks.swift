import AppKit
import SwiftUI

/// The production TodayView inside a fixed, synthetic Mac preview.
private struct PreviewPage: View {
    let card: TodayView

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Lift Signal").font(.system(.largeTitle, design: .rounded, weight: .bold)).tracking(-1.1)
                    Text("Today · Checked 9:41 AM").font(.caption).foregroundStyle(SignalStyle.muted)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.clockwise").font(.headline).foregroundStyle(SignalStyle.green)
                    .frame(width: 44, height: 44)
                Image(systemName: "gearshape").font(.title3).frame(width: 44, height: 44)
                    .background(SignalStyle.panel, in: Circle())
            }
            card
            VStack(spacing: 0) {
                row("Morning check-in", "face.smiling")
                Divider()
                row("Training · Last 7 days", "dumbbell")
                Divider()
                row("28-day data coverage", "calendar.badge.clock")
            }
        }
        .padding(20)
    }

    private func row(_ name: String, _ icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).frame(width: 24).foregroundStyle(SignalStyle.muted)
            Text(name).font(.subheadline.weight(.medium))
            Spacer()
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(SignalStyle.muted)
        }.frame(minHeight: 52)
    }
}

@MainActor
func checkDayLoad(now: Date, calendar: Calendar) throws {
    let sample = ScoreExample(reference: now, calendar: calendar)
    let snapshot = SignalSnapshot.preview(now: now, calendar: calendar)
    let today = calendar.startOfDay(for: now)
    let emptyPulse = WatchPulse([], now: now)
    func workout(_ ago: Int, _ minutes: Int, rating: Double? = 5, source: CoverageSource = .ultra) -> TimedWorkout {
        let start = calendar.date(byAdding: .day, value: -ago, to: today)!.addingTimeInterval(3600)
        let row = WorkoutRecord(start: start, end: start.addingTimeInterval(Double(minutes * 60)),
                                activity: "Rowing", recorder: "Watch", ratings: rating.map { [$0] } ?? [])
        return TimedWorkout(workout: row, source: source)
    }
    let history = [workout(1, 10), workout(2, 20), workout(3, 30), workout(4, 40), workout(28, 50),
                   workout(29, 60), workout(0, 60), workout(5, 60, source: .manual)]
    let usual = ActivityDay.Usual(workouts: history, exercise: [], now: now, calendar: calendar)
    precondition(usual.watchMinutes == 30 && usual.effortMinutes == 150)
    let sparse = ActivityDay.Usual(workouts: Array(history.prefix(4)), exercise: [], now: now, calendar: calendar)
    precondition(sparse.watchMinutes == nil && sparse.effortMinutes == nil)
    let failed = ActivityDay.Usual(workouts: history, exercise: nil, now: now, calendar: calendar)
    precondition(failed.watchMinutes == nil && failed.effortMinutes == 150)
    let extra = history[0].workout.start.addingTimeInterval(5 * 60)
    let movement = VitalSample(observation: .init(start: extra, end: extra.addingTimeInterval(60 * 60), source: .ultra),
                               value: 60 * 60)
    let combined = ActivityDay.Usual(workouts: history, exercise: [movement], now: now, calendar: calendar)
    precondition(combined.watchMinutes == 40 && combined.effortMinutes == 150)
    let duplicate = ActivityDay.Usual(workouts: history + [history[0]], exercise: [], now: now, calendar: calendar)
    precondition(duplicate.watchMinutes == 30 && duplicate.effortMinutes == nil)

    let row = workout(0, 20)
    let readings = (0..<20).map { minute -> VitalSample in
        let time = row.workout.start.addingTimeInterval(Double(60 * minute))
        return VitalSample(observation: .init(start: time, end: time, source: .ultra), value: 117)
    }
    let session = CardioLoad.Session(row, pulse: readings, now: now)!
    func report(_ sessions: [CardioLoad.Session], anchored: Bool = true) -> CardioLoad.Report {
        CardioLoad.Report(today: sessions, anchor: anchored ? .select(observed: 180, age: nil) : nil,
                          history: [:], now: now, calendar: calendar)
    }
    func activity(_ rows: [TimedWorkout]) -> ActivityDay {
        ActivityDay.calculate(workouts: rows, exercise: [], steps: [], flights: [],
                              pulse: emptyPulse, now: now, calendar: calendar)
    }
    let usualCardio = Dictionary(uniqueKeysWithValues: (1...5).map {
        (calendar.date(byAdding: .day, value: -$0, to: today)!,
         CardioLoad.Day(load: Double($0 * 10), coveredMinutes: 20, activeMinutes: 20))
    })
    let full = CardioLoad.Report(today: [session], anchor: .select(observed: 180, age: nil),
                                 history: usualCardio, now: now, calendar: calendar)
    precondition(full.usual == 30 && full.total.value?.partial == false)
    let unanchored = report([session], anchored: false)
    let overlap = report([session, session])
    let both = activity([row, row])
    let minutes = activity([workout(0, 20, rating: nil)])
    precondition(activity([]).watchTimeNote == "No timed Watch activity visible")
    precondition(minutes.watchTimeNote == nil)
    let failedWorkouts = ActivityDay.calculate(workouts: [], exercise: [], steps: [], flights: [],
        pulse: emptyPulse, now: now, calendar: calendar, workoutReadFailed: true)
    precondition(failedWorkouts.watchMinutes == nil && failedWorkouts.watchTimeNote == "Couldn’t read Watch activity. Refresh to retry.")
    precondition(failedWorkouts.missingEffort == "Couldn’t read workouts. Refresh to retry.")
    let partialTime = ActivityDay.calculate(workouts: [row], exercise: [], steps: [], flights: [],
        pulse: emptyPulse, now: now, calendar: calendar, exerciseReadFailed: true)
    precondition(partialTime.watchMinutes == 20 && partialTime.watchTimeNote == "Partial · some activity couldn’t be read")
    precondition(minutes.watchMinutes == 20 && minutes.reportedLoad == nil && minutes.missingEffort != nil)
    precondition(both.reportedLoad == nil && both.missingEffort == "Overlapping workouts")
    precondition(unanchored.total.reason == "No intensity anchor yet" && unanchored.sessions.isEmpty)
    precondition(overlap.total.value == nil && overlap.measurement(for: both.sessions[0]) == nil)
    precondition(report([session]).measurement(for: activity([row]).sessions[0])?.coveredMinutes == 20)
    precondition(sample.activity.reportedLoad == 556 && sample.activity.watchMinutes == 82)
    precondition(sample.usual.effortMinutes == 360 && sample.usual.watchMinutes == 45)
    precondition(sample.cardio.total.value?.partial == true && sample.cardio.usual == 70)
    // In a 110-point row, the center is 55 and the dot travels 100 points.
    for (value, expected) in [(0.0, 0.0), (15, 25), (30, 50), (60, 75)] {
        let offsets = DayLoadLane.offsets(value: value, usual: 30, width: 110)
        precondition(offsets.tick == 54 && offsets.dot == CGFloat(expected))
    }
    let narrow = DayLoadLane.offsets(value: 60, usual: 30, width: 8)
    precondition(narrow.tick == 4 && narrow.dot == 0)
    for unit in ["Watch minutes", "Cardio points", "Effort-minutes"] {
        let lane = DayLoadLane(unit: unit, value: 20, usual: 30, reason: "Missing")
        precondition(lane.spoken == "20 \(unit). Usual 30 \(unit)")
        let gap = DayLoadLane(unit: unit, value: nil, usual: 30, reason: "Missing")
        precondition(gap.spoken == "\(unit). Missing")
        let unknown = DayLoadLane(unit: unit, value: 20, usual: 0, reason: "Missing")
        precondition(unknown.spoken == "20 \(unit)")
    }

    let export = CommandLine.arguments.contains("--render-day-load")
    let output = URL(fileURLWithPath: "work/day-load", isDirectory: true)
    if export { try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true) }
    let cases: [(String, ActivityDay, CardioLoad.Report?, RatedWeek?)] = [
        ("all", activity([row]), full, RatedWeek(workouts: [row.workout], now: now, calendar: calendar)),
        ("minutes", minutes, nil, nil),
        ("no-anchor", activity([row]), unanchored, nil),
        ("partial", sample.activity, sample.cardio, sample.ratedWeek),
        ("overlap", both, overlap, nil)
    ]
    _ = NSApplication.shared
    for width in [320, 350, 360, 375, 390, 402, 430, 440] {
        var unique = Set<Data>()
        for (name, day, cardio, week) in cases {
            try autoreleasepool {
                let signal = TodaySignal(day: today, recovery: snapshot.today?.recovery, reason: nil,
                                         watchMinutes: day.watchMinutes, recordedMinutes: day.recordedMinutes,
                                         partial: day.unplacedExercise, hideRecovery: false)
                let card = TodayView(today: signal, sleep: snapshot.sleepMinutes, morning: sample.morning, flags: nil,
                                     activity: day, cardio: cardio, ratedWeek: week, usual: sample.usual,
                                     hidden: false, openMorning: {}, openActivity: {}, openCheckIn: {})
                let view = PreviewPage(card: card).frame(width: CGFloat(width)).background(SignalStyle.background)
                    .environment(\.colorScheme, .dark).environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.dynamicTypeSize, width == 320 ? .accessibility1 : .large)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                guard let image = renderer.cgImage else { preconditionFailure("Empty SwiftUI render") }
                precondition(image.width == width * 2 && image.height > 800)
                let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
                precondition(unique.insert(png).inserted)
                if export {
                    try png.write(to: output.appendingPathComponent("\(name)-\(width).png"))
                    if width == 390 && name == "partial" {
                        try png.write(to: URL(fileURLWithPath: "Docs/Today.png"))
                    }
                }
            }
        }
    }
    print("Day load, separate usual markers, spoken units and 40 synthetic SwiftUI renders passed.")
}
