import SwiftUI

struct DetailSheet<Content: View>: View {
    let title: String
    let content: Content
    @Environment(\.dismiss) private var dismiss

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) { content }
                    .padding(20).frame(maxWidth: 580).frame(maxWidth: .infinity)
            }
            .background(SignalStyle.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
        .tint(SignalStyle.green)
        .privacySensitive()
    }
}

struct MorningDetails: View {
    let morning: Morning?
    let today: TodaySignal?

    var body: some View {
        if let morning {
            VStack(alignment: .leading, spacing: 9) {
                if let score = morning.score {
                    Text("\(score) / 100").font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .foregroundStyle(SignalStyle.green)
                    RecoveryScale(score: score)
                    Text("50 is your usual level. This trial compares two overnight signals with your previous 28 nights.")
                } else {
                    Text(today?.reason ?? morning.reason ?? "Waiting for data").font(.title3.bold())
                    Text("Both signals need 14 qualifying nights in the previous 28. Missing data stays blank.")
                }
                if let wake = morning.wake {
                    Text("Watch sleep through " + wake.formatted(date: .omitted, time: .shortened)
                         + ". Late sleep records can revise this comparison.")
                        .font(.footnote).foregroundStyle(SignalStyle.muted)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if let minutes = morning.minutes {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Recorded sleep", systemImage: "moon.fill").font(.headline).foregroundStyle(SignalStyle.blue)
                    Text(minutes.durationLabel + (morning.usualMinutes.map { " · Usual \($0.durationLabel)" } ?? ""))
                    if morning.otherMinutes > 0 {
                        Text("Another \(morning.otherMinutes.durationLabel) recorded separately.")
                    }
                    Text("Only the longest sleep counts here. A short recording could be a short night or time off your wrist. Sleep length earns no points.")
                        .font(.footnote).foregroundStyle(SignalStyle.muted)
                }
            }
            if morning.minutes != nil {
                metric("Overnight HRV", morning.hrv, unit: "ms",
                       note: morning.sdnnCount < 2 ? "Fewer than two SDNN readings"
                           : "\(morning.sdnnCount) SDNN readings · \(morning.sdnnSpan) min from first to last")
                metric("Sleeping pulse", morning.pulse, unit: "bpm",
                       note: "\(morning.bins.occupied) of \(morning.bins.possible) quarter hours sampled")
            }
            if let a = morning.hrv.points, let b = morning.pulse.points, let score = morning.score {
                VStack(alignment: .leading, spacing: 8) {
                    Text("50 \(points(a)) \(points(b)) ≈ \(score)").monospacedDigit().font(.headline)
                    if a * b < 0 {
                        Text("Your HRV and sleeping pulse point in different directions.").foregroundStyle(SignalStyle.amber)
                    }
                    Text("Higher HRV and lower sleeping pulse add points. Each can move the score up or down by 25. We round the total once.")
                }
            }
            DisclosureGroup("Which readings count?") {
                VStack(alignment: .leading, spacing: 9) {
                    Text("We require at least 3 hours of recorded sleep. Two Watch HRV samples must be at least 15 minutes apart. Daytime readings never fill a gap.")
                    Text("We take the median pulse in each 15-minute interval, then the median of those values. We need half the intervals and at least one in every third.")
                    Text("We compare each signal with its own nightly median. One typical spread is worth 12.5 points. The spread is 1.4826 × the median absolute deviation, with floors of 0.08 for log HRV and 2 bpm for pulse.")
                    Text("This trial score compares your overnight readings with your own history. It can’t measure muscle fatigue.")
                }
                .padding(.top, 8).font(.footnote).foregroundStyle(SignalStyle.muted)
            }
        } else {
            Text(today == nil ? "Refresh to check today’s sleep." : "Saved summary. Refresh for the calculation.")
        }
    }

    private func points(_ value: Double) -> String {
        value.formatted(.number.sign(strategy: .always()).precision(.fractionLength(1)))
    }

    private func metric(_ title: String, _ metric: Morning.Metric, unit: String, note: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if let value = metric.points {
                    Text(points(value) + " pts").foregroundStyle(SignalStyle.green).monospacedDigit()
                }
            }
            if let value = metric.value {
                Text(value.formatted(.number.precision(.fractionLength(1))) + " " + unit
                     + (metric.usual.map { " · Usual " + $0.formatted(.number.precision(.fractionLength(1))) } ?? ""))
            }
            Text(note)
            Text("\(metric.nights) qualifying nights in 28")
        }
        .font(.subheadline).padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(SignalStyle.panel, in: RoundedRectangle(cornerRadius: 18))
    }
}

struct MorningTrialDetails: View {
    let trial: MorningV2.Result?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("v2 trial").font(.headline)
            if let value = trial?.estimate {
                Text("\(value.tier.rawValue) · \(value.series == .sdnn ? "SDNN" : "Beat RMSSD")")
                    .font(.subheadline.bold())
                Text("\(value.score) · band \(value.low)–\(value.high)").font(.title2.bold())
                Text("Better than about \(value.score)% of your last \(value.paired) nights with both readings.")
                Text("The band estimates HRV sampling noise only. It omits pulse uncertainty.")
                    .font(.footnote).foregroundStyle(SignalStyle.muted)
                reliability("HRV", value.rHRV, fallback: value.defaultHRV)
                reliability("Pulse", value.rPulse, fallback: value.defaultPulse)
                trend("HRV", value.hrvTrend, inverse: false)
                trend("Pulse", value.pulseTrend, inverse: true)
                if value.hrvHigh { Text("HRV unusually high for you").font(.subheadline.bold()) }
                if !value.floors.isEmpty {
                    Text("Minimum spread used for \(value.floors.sorted().joined(separator: " and ")).")
                        .font(.footnote)
                }
            } else {
                Text(trial?.reason ?? "Refresh for the v2 comparison.")
            }
        }
    }

    private func reliability(_ signal: String, _ value: Double, fallback: Bool) -> some View {
        let number = value.formatted(.number.precision(.fractionLength(2)))
        return LabeledContent("\(signal) reliability", value: number + (fallback ? " · default" : ""))
    }

    private func trend(_ signal: String, _ trend: MorningV2.Trend?, inverse: Bool) -> some View {
        LabeledContent("\(signal) · 7 nights") {
            if let trend {
                let higher = inverse ? trend.delta < 0 : trend.delta > 0
                Text(trend.state.rawValue + (trend.state == .within ? "" : (higher ? " · higher" : " · lower")))
            } else { Text("Need 4 nights") }
        }
    }
}

struct ActivityDetails: View {
    let activity: ActivityDay?
    let today: TodaySignal?
    let cardio: CardioLoad.Report?
    let ratedWeek: RatedWeek?
    let effortIssue: String?

    var body: some View {
        if let activity {
            VStack(alignment: .leading, spacing: 8) {
                Text("Cardio load").font(.headline)
                if let report = cardio {
                    if let day = report.total.value {
                        Text("\(day.load.formatted(.number.precision(.fractionLength(0...1)))) cardio points")
                            .font(.title2.bold())
                    } else { Text(report.total.reason ?? "Cardio load unavailable") }
                    if let measurement = report.total.measurement { Text(measurement.coverageLabel) }
                    if let anchor = report.anchor {
                        Text("\(anchor.source.rawValue) intensity anchor · \(anchor.value.formatted(.number.precision(.fractionLength(0...1)))) bpm")
                    }
                    if let usual = report.usual {
                        Text("Usual training day · \(usual.formatted(.number.precision(.fractionLength(0...1)))) cardio points")
                        if let rank = report.percentile { Text("Today’s percentile · \(rank)") }
                    } else { Text("Usual needs five training days in the previous 28 days.") }
                } else { Text("Cardio load unavailable. Refresh to retry.") }
                Text("Each usual marker uses at least five qualifying training days in the last 28 days. Each row has its own units.")
                    .font(.footnote).foregroundStyle(SignalStyle.muted)
                Text("Heart-rate zones under-read lifting. Only Watch workouts count. Missing readings add no points.")
                    .font(.footnote).foregroundStyle(SignalStyle.muted)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(activity.watchMinutes.map { "\($0) Watch minutes" } ?? activity.watchTimeNote ?? "Refresh for Watch activity")
                    .font(.system(.title, design: .rounded, weight: .bold)).foregroundStyle(SignalStyle.amber)
                if activity.watchMinutes != nil, let note = activity.watchTimeNote {
                    Text(note).font(.caption).foregroundStyle(SignalStyle.amber)
                }
                Text("We count Watch workout time and timed Watch exercise once. This measures time, so a higher heart rate adds no extra minutes.")
                if let watch = activity.watchMinutes {
                    let workouts = Int((activity.watchWorkoutSeconds / 60).rounded())
                    if workouts > 0 && watch > workouts {
                        Text("\(workouts) min of Watch workouts + \(watch - workouts) min of other Watch exercise")
                            .font(.subheadline).foregroundStyle(SignalStyle.muted)
                    } else {
                        Text(workouts > 0 ? "Only Watch workouts added time." : "Only timed Watch exercise was visible.")
                            .font(.subheadline).foregroundStyle(SignalStyle.muted)
                    }
                }
                if activity.additionalWorkoutSeconds > 0, let recorded = activity.recordedMinutes {
                    Text("Other recorders add context. Including them gives \(recorded) unique minutes across all visible workouts and timed exercise.")
                }
                if activity.hasOverlap {
                    Label("Overlapping workouts share time. The records below are shown separately.", systemImage: "square.on.square")
                        .foregroundStyle(SignalStyle.amber)
                }
                if let minutes = activity.exerciseMinutes {
                    Text("Watch exercise total · \(minutes) min. This can include workouts.").font(.footnote)
                }
                if activity.unplacedExercise {
                    Text("Some exercise could not be placed on the timeline. Those samples are excluded from the combined time.")
                        .font(.footnote).foregroundStyle(SignalStyle.amber)
                }
                if activity.steps != nil || activity.flights != nil {
                    Divider()
                    if let steps = activity.steps { Label("\(steps.formatted()) steps", systemImage: "figure.walk") }
                    if let flights = activity.flights { Label("\(flights) flights climbed", systemImage: "stairs") }
                    Text("Watch counts give context without adding time twice.").font(.footnote).foregroundStyle(SignalStyle.muted)
                }
            }
            if let ratedWeek {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Weekly rated effort").font(.headline)
                    effortWindow("This week", ratedWeek.thisWeek)
                    effortWindow("Typical week", ratedWeek.typicalWeek)
                    Text("Each workout counts on the day it ended. Typical is the weekly average over the previous four weeks.")
                        .font(.footnote).foregroundStyle(SignalStyle.muted)
                }
            }
            if !activity.sessions.isEmpty {
                if let total = activity.reportedLoad {
                    Text("\(total) effort-minutes").font(.title3.bold()).foregroundStyle(SignalStyle.amber)
                    Text("For each workout, multiply your Fitness effort by minutes excluding pauses, then add the results. Compare similar workouts. Longer rests can inflate this estimate.")
                } else {
                    Text("A rated total needs a linked effort for every workout, with no overlaps or sessions spanning midnight.")
                        .font(.subheadline).foregroundStyle(SignalStyle.muted)
                }
                if let effortIssue { Text(effortIssue).foregroundStyle(SignalStyle.amber) }
                ForEach(activity.sessions.indices, id: \.self) { index in session(activity.sessions[index]) }
            }
            Text("Everyday movement can be missed. Missing data never means an easy session or a need to train more.")
                .font(.footnote).foregroundStyle(SignalStyle.muted)
        } else {
            Text(today == nil ? "Refresh for today’s activity." : "Saved summary. Refresh for session details.")
        }
    }

    private func effortWindow(_ label: String, _ window: RatedWeek.Window) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline.bold())
            if let total = window.total {
                Text("\(total.formatted(.number.precision(.fractionLength(0...1)))) effort-minutes")
            } else { Text(window.reason ?? "Unavailable") }
            Text([window.coverage, window.qualifier].compactMap { $0 }.joined(separator: " · "))
                .font(.footnote).foregroundStyle(SignalStyle.muted)
        }
    }

    private func session(_ session: ActivityDay.Session) -> some View {
        let row = session.workout
        return VStack(alignment: .leading, spacing: 7) {
            Text("\(row.activity) · \(session.minutes.durationLabel) today").font(.headline)
            Text(row.recorder + " · " + row.start.formatted(date: .omitted, time: .shortened)
                 + (session.watchRecorded ? (row.recorder == "Apple Watch" ? "" : " · Watch") : " · Other recorder"))
                .foregroundStyle(SignalStyle.muted)
            if let rating = row.rating, let load = session.reportedLoad {
                Text("Effort \(rating.effortLabel) · \(load) effort-minutes for the full session")
                    .fontWeight(.semibold).foregroundStyle(SignalStyle.amber)
            } else if !row.ratings.isEmpty {
                Text("Conflicting ratings · Check Fitness").foregroundStyle(SignalStyle.amber)
            } else if row.estimates.count == 1, let estimate = row.estimates.first {
                Text("Estimated \(estimate.effortLabel) · Excluded from rated effort")
            } else {
                Text("No linked effort rating")
            }
            if let usual = session.usualMinutes {
                Text("Usual full session \(usual.durationLabel) · \(session.priorCount) previous workouts of this type")
            }
            if !session.watchRecorded {
                Text("Cardio load needs a Watch-attributed workout.")
            } else if let cardio, cardio.anchor != nil {
                if let measured = cardio.measurement(for: session) {
                    if measured.coveredMinutes > 0 {
                        Text("\(measured.load.formatted(.number.precision(.fractionLength(0...1)))) cardio points")
                    } else {
                        Text("No visible workout pulse")
                    }
                    Text(measured.coverageLabel)
                } else {
                    Text("Couldn’t identify one matching cardio record.")
                }
            } else {
                Text(cardio?.total.reason ?? "Refresh for cardio load")
            }
            Text("Watch pulse in \(session.pulse.occupied) of \(session.pulse.possible) minute intervals")
            if let bpm = session.pulse.median {
                Text("Median pulse \(bpm.formatted(.number.precision(.fractionLength(0)))) bpm")
            } else {
                Text("Too few well-spaced Watch readings for a pulse comparison.")
                    .fixedSize(horizontal: false, vertical: true).foregroundStyle(SignalStyle.muted)
            }
        }
        .font(.subheadline).padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(SignalStyle.panel, in: RoundedRectangle(cornerRadius: 18))
    }
}
