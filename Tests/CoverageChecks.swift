import Foundation

func checkCoverage(now: Date, calendar: Calendar) {
    let period = CoverageMath.range(now: now, calendar: calendar)
    let today = period.end
    let day = today.addingTimeInterval(-86400)
    let start = day.addingTimeInterval(-3600)
    func sample(_ start: Date, _ seconds: Double = 0, source: CoverageSource = .ultra) -> CoverageSample {
        CoverageSample(start: start, end: start.addingTimeInterval(seconds), source: source)
    }
    let phone = CoverageSource.sensor(product: "iPhone18,1", hardware: nil, model: nil,
                                      manufacturer: nil, manual: false)
    precondition(!phone.isWatch)
    precondition(CoverageSource.sensor(product: "Watch7,12", hardware: nil, model: nil,
                                       manufacturer: nil, manual: false, appleWriter: true) == .ultra)
    for (hardware, maker, manual) in [("Watch7,5", "Apple", false), ("Watch7,12", "Apple", true),
                                        ("strap", "Polar", false)] {
        precondition(!CoverageSource.sensor(product: "Watch7,12", hardware: hardware, model: nil,
                                            manufacturer: maker, manual: manual).isWatch)
    }
    let empty = CoverageMath.report(AuditInput(), now: now, calendar: calendar)
    precondition(empty.days.count == 28 && empty.observed(.sleep) == 0 && empty.workouts.isEmpty)
    precondition(empty.days.first?.id == period.start && empty.days.last?.id == day)
    var input = AuditInput()
    input.samples[.sleep] = [sample(start, 8 * 3600), sample(day, 600), sample(day.addingTimeInterval(43200), 600),
                             sample(today, 1800), sample(period.start.addingTimeInterval(-3600), 7200)]
    input.awake = [sample(day, 1800)]
    input.samples[.sdnn] = [sample(start, 60), sample(day, 60), sample(day.addingTimeInterval(1800), 45),
                            sample(day.addingTimeInterval(7 * 3600)), sample(start, 45, source: phone)]
    input.samples[.rmssd] = [sample(start, 20)]
    input.samples[.temperature] = [sample(start.addingTimeInterval(-300), 8 * 3600)]
    input.samples[.steps] = [sample(today), sample(period.start), sample(start, source: phone)]
    input.samples[.flights] = [sample(day, source: phone)]
    input.unavailable[.respiration] = "Query failed"
    input.limitedSince[.pulse] = day
    let lift = day.addingTimeInterval(36000)
    let end = lift.addingTimeInterval(300)
    let pause = DateInterval(start: lift.addingTimeInterval(60), duration: 120)
    input.samples[.pulse] = [sample(start), sample(start.addingTimeInterval(20)), sample(day),
                             sample(lift), sample(lift.addingTimeInterval(30)), sample(pause.start),
                             sample(pause.end), sample(lift.addingTimeInterval(250), source: phone), sample(end)]
    input.workouts = [
        WorkoutRecord(start: lift, end: end, activity: "Strength", recorder: "Hevy", pauses: [pause],
                      ratings: [8, 8], estimates: [6]),
        WorkoutRecord(start: pause.start, end: end, activity: "Strength", recorder: "Apple Watch"),
        WorkoutRecord(start: end, end: end.addingTimeInterval(600), activity: "Workout #987", recorder: "Other"),
        WorkoutRecord(start: today, end: today.addingTimeInterval(300), activity: "Yoga", recorder: "Apple Watch"),
        WorkoutRecord(start: now, end: now.addingTimeInterval(50), activity: "Future", recorder: "Other")
    ]
    let report = CoverageMath.report(input, now: now, calendar: calendar)
    let night = report.days.last!
    precondition(report.days.first?.sleepMinutes == 120 && night.sleepMinutes == 450)
    precondition(night.pulseBins == 1 && night.sleepBins == 30)
    precondition(night.counts[.sdnn] == 2 && night.counts[.rmssd] == 1 && night.counts[.temperature] == 1)
    precondition(report.observed(.sdnn, minimum: 2) == 1 && report.observed(.sleep) == 2)
    precondition(report.observed(.steps) == 1 && report.observed(.flights) == 0)
    precondition(report.sources[.steps]?["iPhone"] == 1 && report.sources[.steps]?[CoverageSource.ultra.label] == 1)
    precondition(report.unavailable[.respiration] != nil && report.limitedSince[.pulse] == day)
    precondition(report.workouts.count == 4 && report.workouts[0].record.start == today)
    precondition(report.workouts[1].record.activity == "Workout #987" && !report.workouts[1].overlaps)
    let hevy = report.workouts.last!
    precondition(hevy.record.recorder == "Hevy" && hevy.activeBins == 3 && hevy.pulseBins == 2)
    precondition(hevy.record.ratings == [8] && hevy.record.estimates == [6])
    precondition(hevy.record.rating == 8)
    var edit = hevy.record
    edit.ratings.insert(9)
    precondition(edit.rating == nil)
    edit.preferredRatings = [8]
    precondition(edit.rating == 8)
    edit.preferredRatings = [9]
    precondition(edit.rating == 9)
    edit.preferredRatings = [8, 9]
    precondition(edit.rating == nil)
    edit.preferredRatings = [6]
    precondition(edit.rating == nil)
    edit.ratings = []
    precondition(edit.rating == nil && edit.estimates == [6])
    precondition(hevy.overlaps && report.workouts[2].overlaps && report.workouts[2].record.ratings.isEmpty)
    let sampleReport = CoverageReport.example(now: now, calendar: calendar)
    precondition(sampleReport.days.count == 28 && sampleReport.observed(.sleep) == 25)
    precondition(sampleReport.workouts.count == 14 && sampleReport.workouts.filter { $0.record.rating != nil }.count == 4)
    let first = sampleReport.workouts.first!.record
    precondition(first.ratings.count == 2 && first.rating == 8 && first.estimates == [6])
    // A completed sleep across the old 18:00 boundary and a 23-hour local calendar day.
    let spring = calendar.date(from: DateComponents(year: 2026, month: 3, day: 9))!
    let shift = calendar.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 13))!
    let dst = CoverageMath.report(AuditInput(samples: [.sleep: [sample(shift, 21600)]]), now: spring, calendar: calendar)
    precondition(dst.days.last?.sleepMinutes == 360 && Set(dst.days.map(\.id)).count == 28)
    precondition(spring.timeIntervalSince(dst.days.last!.id) == 23 * 3600)
    print("Coverage, sources, gaps, overnight windows, effort, overlaps, pauses and DST checks passed.")
}
