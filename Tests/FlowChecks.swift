import Foundation

// All times, values, names and device combinations here are synthetic.
func checkFlow(now: Date, calendar: Calendar) throws {
    let today = calendar.startOfDay(for: now)
    func at(_ seconds: Int) -> Date { today.addingTimeInterval(Double(seconds)) }
    func sample(_ seconds: Int, _ length: Int = 0, _ source: CoverageSource = .ultra) -> CoverageSample {
        CoverageSample(start: at(seconds), end: at(seconds + length), source: source)
    }
    func report(_ input: AuditInput) -> CoverageReport {
        CoverageMath.report(input, now: now, calendar: calendar)
    }

    let other = CoverageSource.sensor(product: "Watch7,12", hardware: nil, model: "AirPods",
                                      manufacturer: "Apple Inc.", manual: false)
    precondition(!other.isWatch && other.label == "AirPods")
    precondition(!CoverageSource.sensor(product: "Watch7,12", hardware: nil, model: nil,
                                        manufacturer: nil, manual: false).isWatch)
    precondition(!CoverageSource.sensor(product: "Watch7,12", hardware: nil, model: "Watch",
                                        manufacturer: "Apple", manual: false, nonWrist: true).isWatch)
    precondition(CoverageSource.sensor(product: "iPhone", hardware: "Watch7,12", model: "Watch",
                                       manufacturer: "Apple", manual: false) == .ultra)
    precondition(CoverageSource.sensor(product: "Watch7,12", hardware: nil, model: "Watch",
                                       manufacturer: "Apple", manual: true) == .manual)
    precondition(CoverageSource.sensor(product: "Watch7,12", hardware: nil, model: nil,
                                       manufacturer: "Apple", manual: false, deviceName: "Test AirPods") == other)

    let session = WorkoutRecord(start: at(0), end: at(360), activity: "Strength", recorder: "Hevy",
                                pauses: [DateInterval(start: at(180), end: at(240))], zoneSeconds: 255)
    var grouped = sample(300, 0, other)
    grouped.fromSeries = true
    let pulse = [sample(-1), sample(0), sample(0), sample(60, 0, other), sample(123), sample(125, 0, other),
                 sample(129), sample(180), sample(240, 0, .manual), grouped, sample(360)]
    for points in [pulse, Array(pulse.reversed()), pulse + pulse] {
        let totals = report(AuditInput(samples: [.pulse: points], workouts: [session])).workouts[0].pulse
        precondition(totals.total == 5 && totals.observed == 4 && totals.missing == 1)
        precondition(totals.watch == 2 && totals.outsideWatch == 2 && totals.sharedBins == 1)
        precondition(totals.bySource == [other.label: 3, CoverageSource.ultra.label: 2] && totals.seriesBins == 1)
    }
    var shifted = session
    shifted.pauses = [DateInterval(start: at(0), end: at(75)), DateInterval(start: at(60), end: at(90))]
    let active = report(AuditInput(samples: [.pulse: [sample(89), sample(90), sample(120)]], workouts: [shifted]))
    precondition(active.workouts[0].pulse.total == 5 && active.workouts[0].pulse.watch == 2)
    precondition(report(AuditInput(workouts: [session])).workouts[0].pulse.observed == 0)
    precondition(report(AuditInput(workouts: [session], unavailable: [.workouts: "Failed"])).workouts.isEmpty)
    print("Mixed sensors, grouped samples, paused intervals, duplicates and source conflicts passed.")

    let night = [sample(-3600, 1800), sample(-1800, 5400), sample(3600, 3600), sample(0, 60)]
    let awake = [sample(120, 60), sample(100, 60), sample(1000, 100, other)]
    let nights = WatchHistory.sleep(asleep: night, awake: awake, now: now, calendar: calendar).main
    precondition(nights[today] == [DateInterval(start: at(-3600), end: at(100)),
                                  DateInterval(start: at(180), end: at(7200))])
    let previous = report(AuditInput(samples: [.sleep: night, .pulse: [sample(-83000)]], awake: awake)).days.last!
    precondition(previous.sleepGap == .nextMorning && previous.earlyWatchPulse)
    let failed = report(AuditInput(samples: [.sleep: night], unavailable: [.sleep: "Failed"]))
    precondition(failed.days.allSatisfy { $0.sleepMinutes == nil && $0.sleepGap == nil })
    precondition(report(AuditInput()).days.allSatisfy { $0.sleepGap == .noRecords })
    precondition(report(AuditInput(awake: [sample(-3600, 60)])).days.last?.sleepGap == .noAsleep)
    precondition(report(AuditInput(otherSleepEnds: [at(-3600)])).days.last?.sleepGap == .noAsleep)
    precondition(report(AuditInput(samples: [.sleep: [sample(-3600, 60, other)]])).days.last?.sleepGap == .otherSource)
    precondition(report(AuditInput(samples: [.sleep: [sample(-3600, 60)]], awake: [sample(-3600, 120)])).days.last?.sleepGap == .awakeOverlap)
    precondition(report(AuditInput(limitedSince: [.sleep: today])).days.last?.sleepGap == .limited)
    precondition(report(AuditInput(samples: [.pulse: [sample(-83000, 0, other)]])).days.last?.earlyWatchPulse == false)
    let shift = [sample(-11 * 3600, 6 * 3600)]
    precondition(report(AuditInput(samples: [.sleep: shift])).days.last?.sleepMinutes == 360)
    let split = WatchHistory.sleep(asleep: [sample(0, 90), sample(4590, 100), sample(9191, 180)],
                                    awake: [], now: now, calendar: calendar)
    precondition(split.main[today]?.count == 2 && SleepWindows.duration(split.main[today]!) == 190)
    let shortThenLong = [sample(-1800, 900), sample(-900, 1800), sample(6100, 7200)]
    let partial = report(AuditInput(samples: [.sleep: shortThenLong]))
    precondition(partial.days.last?.sleepGap == .secondary)
    let shiftedDay = report(AuditInput(samples: [.sleep: shortThenLong.map {
        CoverageSample(start: $0.start.addingTimeInterval(-86400), end: $0.end.addingTimeInterval(-86400), source: .ultra)
    }]))
    precondition(shiftedDay.days.last?.sleepMinutes == 120 && shiftedDay.days.last?.otherSleepMinutes == 45)
    print("Sleep trace, awake intervals, midnight, late sleep, split sleep and query failure checks passed.")

    func vital(_ seconds: Int, _ value: Double, _ duration: Int = 0, _ source: CoverageSource = .ultra) -> VitalSample {
        VitalSample(observation: sample(seconds, duration, source), value: value)
    }
    let valid = [vital(-1000, 50), vital(180, 70), vital(180, 70)]
    let extras = [vital(99, 7, 2), vital(110, 8), vital(7200, 9), vital(490, 10, 1, other),
                  vital(400, 11, 0, .manual), vital(600, .nan), vital(700, -1), vital(601, 0),
                  vital(6000, 32), vital(6000, 40), vital(70000, 45)]
    let heart = [vital(10, 64), vital(30, 170, 0, other)]
    let days = WatchHistory.days(sdnn: valid + extras, resting: heart, nights: nights, now: now, calendar: calendar)
    precondition(days.count == 22 && days.first?.overnightHRV == 60 && days.first?.restingHeartRate == 64)
    precondition(days.first?.dailyHRV == 8.5)
    let sparse = WatchHistory.days(sdnn: Array(valid.dropFirst()), resting: [], nights: nights, now: now, calendar: calendar)
    precondition(sparse[0].overnightHRV == nil && sparse[0].dailyHRV == 70 && sparse[0].restingHeartRate == nil)
    let reversed = WatchHistory.days(sdnn: (valid + extras).reversed(), resting: [], nights: nights, now: now, calendar: calendar)
    precondition(reversed[0].overnightHRV == days[0].overnightHRV && reversed[0].dailyHRV == days[0].dailyHRV)
    let noSleep = WatchHistory.days(sdnn: valid, resting: heart, nights: [:], now: now, calendar: calendar)
    precondition(noSleep[0].overnightHRV == nil && noSleep[0].dailyHRV == 70)
    print("Daily and overnight inputs, distinct observations, boundaries and source isolation passed.")

    // Late wear can look exactly like a short night. Earlier pulse or HRV cannot backfill sleep.
    let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
    let hour = 3600
    var lateWear = AuditInput(samples: [.pulse: [sample(hour), sample(5 * hour)]])
    let absent = CoverageMath.report(lateWear, now: tomorrow, calendar: calendar).days.last!
    precondition(absent.sleepMinutes == nil && absent.sleepGap == .noRecords && absent.earlyWatchPulse)
    let recorded = [sample(4 * hour, 2 * hour)]
    lateWear.samples[.sleep] = recorded
    let short = CoverageMath.report(lateWear, now: tomorrow, calendar: calendar).days.last!
    precondition(short.sleepMinutes == 120 && short.sleepBins == 8 && short.pulseBins == 1)
    let windows = WatchHistory.sleep(asleep: recorded, awake: [], now: now, calendar: calendar)
    let readings = [vital(hour, 90), vital(4 * hour - 30, 80, 60), vital(5 * hour, 50)]
    let late = WatchHistory.days(sdnn: readings, resting: heart, nights: windows.main, now: now, calendar: calendar)
    precondition(late[0].overnightHRV == nil && late[0].dailyHRV == 80)
    print("Missing and late-start sleep preserve unknown time and exclude outside readings.")

    // More readings can make one night eligible, but never replace a missing date.
    let prior = calendar.date(byAdding: .day, value: -1, to: today)!
    let start = prior.addingTimeInterval(Double(4 * hour))
    let priorNight = CoverageSample(start: start, end: start.addingTimeInterval(Double(2 * hour)), source: .ultra)
    let twoNights = WatchHistory.sleep(asleep: recorded + [priorNight], awake: [], now: now, calendar: calendar)
    for count in [1, 2, 24] {
        let history = (0..<count).map { index -> VitalSample in
            let time = start.addingTimeInterval(Double(index * 300))
            return VitalSample(observation: CoverageSample(start: time, end: time, source: .ultra), value: 50)
        }
        let samples = history + [vital(4 * hour, 50), vital(5 * hour, 50)]
        let days = WatchHistory.days(sdnn: samples, resting: heart, nights: twoNights.main, now: now, calendar: calendar)
        let detail = RecoveryMath.assessment(days: days, now: now, calendar: calendar)!
        precondition(detail.overnightDays == (count == 1 ? 0 : 1))
        precondition(detail.currentNightEligible && !detail.overnight && detail.reading.score == nil)
    }
    print("Sparse and frequent HRV readings count at most once per qualifying night.")

    var lift = session
    lift.estimates = [5]
    for original in 1...10 {
        for corrected in 1...10 where original != corrected {
            lift.ratings = [Double(original), Double(corrected)]
            lift.preferredRatings = [Double(corrected)]
            let training = TrainingSession(title: "Strength", start: lift.start, end: lift.end, record: lift)
            let rolled = TrainingMath.rollup(lifts: [training, training], rowing: nil, hevy: [], importDate: nil,
                                             now: now, calendar: calendar)
            let audited = report(AuditInput(workouts: [lift])).workouts[0].record
            precondition(rolled.lastRecord?.rating == Double(corrected) && audited.rating == rolled.lastRecord?.rating)
            let activity = ActivityDay.calculate(workouts: [.init(workout: lift, source: .ultra)],
                                                exercise: [], steps: [], flights: [],
                                                pulse: WatchPulse([], now: now), now: now, calendar: calendar)
            precondition(activity.sessions.first?.workout.rating == Double(corrected))
            precondition(activity.watchMinutes == 5 && activity.reportedLoad == 5 * corrected)
            precondition(rolled.totals.liftCount == 1 && rolled.totals.liftingMinutes == 5)
            let encoded = try JSONEncoder().encode(rolled.totals)
            let text = String(decoding: encoded, as: UTF8.self)
            precondition(!text.contains("rating") && !text.contains("estimate") && !text.contains("recorder"))
        }
    }
    let csv = HevySession(title: "CSV", start: lift.start, end: lift.end, workingSets: 2, loadedSets: 1, volumePounds: 30)
    let another = TrainingSession(title: "Strength", start: lift.start, end: lift.end, record: lift)
    let ongoing = TrainingSession(title: "Ongoing", start: now.addingTimeInterval(-60), end: now.addingTimeInterval(60))
    let totals = TrainingMath.rollup(lifts: [another, ongoing], rowing: [another, another], hevy: [csv],
                                     importDate: now, now: now, calendar: calendar)
    precondition(totals.totals.lastLift?.title == "CSV" && totals.lastRecord == nil && totals.totals.liftCount == 1)
    precondition(totals.totals.rowingMinutes == 5)
    let log = """
    title,start_time,end_time,exercise_title,set_type,weight_lbs,reps
    Lift,2026-06-05T16:00:00Z,2026-06-05T17:00:00Z,Seated Rowing (Cable),normal,50,8
    Lift,2026-06-05T16:00:00Z,2026-06-05T17:00:00Z,Throwing Med Ball,normal,10,6
    Lift,2026-06-05T16:00:00Z,2026-06-05T17:00:00Z,Rowing Machine,normal,100,10
    """
    let imported = try HevyCSV.decode(Data(log.utf8))
    precondition(imported[0].workingSets == 2 && imported[0].volumePounds == 460)
    print("All 90 effort edits, workout identity, duplicate lifts, CSV separation and paused rowing passed.")

    let snapshot = SignalSnapshot.preview(now: now)
    precondition(snapshot.currentTraining(asOf: now, calendar: calendar) != nil)
    for offset in [-60, 12 * 3600, 8 * 86400] {
        let later = now.addingTimeInterval(Double(offset))
        precondition(snapshot.currentTraining(asOf: later, calendar: calendar) == nil)
        precondition(snapshot.currentRecovery(asOf: later, calendar: calendar) == nil)
        precondition(snapshot.currentSleep(asOf: later, calendar: calendar) == nil)
    }
    let live = try JSONEncoder().encode(snapshot)
    var legacy = try JSONSerialization.jsonObject(with: live) as! [String: Any]
    var recovery = legacy["recovery"] as! [String: Any]
    recovery.removeValue(forKey: "hrvWindow")
    legacy["recovery"] = recovery
    let old = try JSONDecoder().decode(SignalSnapshot.self, from: JSONSerialization.data(withJSONObject: legacy))
    precondition(old.recovery?.hrvWindow == nil && old.training == snapshot.training)
    for (month, day, hours) in [(3, 8, 23), (11, 1, 25)] {
        let date = calendar.date(from: DateComponents(year: 2026, month: month, day: day))!
        let transition = SignalSnapshot.preview(now: date)
        let next = date.addingTimeInterval(Double(hours * 3600))
        precondition(transition.currentTraining(asOf: next.addingTimeInterval(-1), calendar: calendar) != nil)
        precondition(transition.currentTraining(asOf: next, calendar: calendar) == nil)
    }
    print("Snapshot compatibility, freshness, future clocks and both daylight saving transitions passed.")
}
