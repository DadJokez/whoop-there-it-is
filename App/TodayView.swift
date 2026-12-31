import SwiftUI

struct TodayView: View {
    let today: TodaySignal?
    let sleep: Int?
    let morning: Morning?
    let flags: NightFlags?
    let activity: ActivityDay?
    let cardio: CardioLoad.Report?
    let ratedWeek: RatedWeek?
    let usual: ActivityDay.Usual?
    let hidden: Bool
    let openMorning: () -> Void
    let openActivity: () -> Void
    let openCheckIn: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: hidden ? openCheckIn : openMorning) {
                morningFace.padding(20).contentShape(Rectangle())
            }
            Divider().overlay(SignalStyle.divider).padding(.horizontal, 20)
            Button(action: openActivity) {
                activityFace.padding(20).contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .multilineTextAlignment(.leading)
        .background(SignalStyle.panel, in: RoundedRectangle(cornerRadius: 26))
        .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(SignalStyle.divider))
        .privacySensitive()
    }

    private func heading(_ title: String, _ icon: String, _ color: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.subheadline.weight(.semibold))
            Text(title).font(.headline)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(SignalStyle.muted)
        }
        .foregroundStyle(color)
    }

    private var morningFace: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("Morning recovery", "sunrise.fill", SignalStyle.green)
            if hidden {
                Text("Check in or skip to reveal your score.")
                    .font(.subheadline).foregroundStyle(SignalStyle.muted)
            } else {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
                layout {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(today?.recovery?.formatted() ?? "—")
                            .font(.system(size: 60, weight: .semibold, design: .rounded))
                            .monospacedDigit().tracking(-2)
                            .foregroundStyle(SignalStyle.green)
                        if today?.recovery != nil {
                            Text("/ 100").font(.subheadline).foregroundStyle(SignalStyle.muted)
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityElement(children: .combine)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    if let sleep {
                        VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 3) {
                            Text(sleep.durationLabel)
                                .font(.system(.title3, design: .rounded, weight: .semibold))
                                .foregroundStyle(SignalStyle.blue)
                                .lineLimit(1).minimumScaleFactor(0.7)
                            Text(sleepNote(sleep)).font(.caption).foregroundStyle(SignalStyle.muted)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if let score = today?.recovery {
                    RecoveryScale(score: score)
                    HStack(spacing: 4) {
                        Text("Lower")
                        Spacer()
                        Text("50 is usual").foregroundStyle(.white)
                        Spacer()
                        Text("Higher")
                    }
                    .font(.caption).foregroundStyle(SignalStyle.muted)
                } else {
                    Text(today?.reason ?? "Refresh for today’s readings")
                        .font(.subheadline).foregroundStyle(SignalStyle.muted)
                }
                if let flags, !flags.compact.isEmpty {
                    Text(flags.compact).font(.caption).foregroundStyle(SignalStyle.blue)
                        .accessibilityLabel(flags.messages.joined(separator: " "))
                }
            }
        }
    }

    private func sleepNote(_ minutes: Int) -> String {
        guard let usual = morning?.usualMinutes else { return "Sleep recorded" }
        let delta = minutes - usual
        if delta == 0 { return "Usual sleep" }
        return "Sleep " + (delta < 0 ? "−" : "+") + abs(delta).durationLabel
    }

    private func week(_ name: String, _ window: RatedWeek.Window) -> some View {
        let value = window.total.map { $0.formatted(.number.precision(.fractionLength(0...1))) }
        let summary = value.map { $0 + " effort-minutes" } ?? window.reason ?? "Unavailable"
        let spoken = [name, summary, window.coverage, window.qualifier].compactMap { $0 }.joined(separator: ". ")
        return VStack(alignment: .leading, spacing: 3) {
            Text(name + (value.map { "  " + $0 } ?? "")).fontWeight(.semibold).foregroundStyle(.primary)
            if let reason = window.reason { Text(reason) }
            Text("\(window.rated) of \(window.workouts) rated")
            if let qualifier = window.qualifier { Text(qualifier) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(spoken))
    }

    private var activityFace: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("Daily strain", "figure.strengthtraining.traditional", SignalStyle.amber)
            DayLoadLane(unit: "Watch minutes", value: today?.watchMinutes.map(Double.init),
                        usual: usual?.watchMinutes, reason: activity?.watchTimeNote ?? "Refresh for Watch activity",
                        note: today?.watchMinutes == nil ? nil : activity?.watchTimeNote)
            DayLoadLane(unit: "Cardio points", value: cardio?.total.value?.load, usual: cardio?.usual,
                        reason: cardio?.total.reason ?? "Refresh for cardio load",
                        note: cardio?.total.measurement?.partial == true ? "Partial · lower bound" : nil)
            DayLoadLane(unit: "Effort-minutes", value: activity?.reportedLoad.map(Double.init),
                        usual: usual?.effortMinutes, reason: activity?.missingEffort ?? "Refresh for ratings")
            if let ratedWeek {
                let weeks = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                weeks {
                    week("This week", ratedWeek.thisWeek)
                    week("Typical week", ratedWeek.typicalWeek)
                }
                .font(.caption).foregroundStyle(SignalStyle.muted)
            }
            if let extra = today?.recordedMinutes, extra != today?.watchMinutes {
                Text("\(extra) min including other workout records")
                    .font(.subheadline).foregroundStyle(SignalStyle.muted)
            }
            if let activity {
                if let session = activity.sessions.first(where: { $0.workout.isStrength }) ?? activity.sessions.first {
                    let row = session.workout
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                    layout {
                        Text("\(row.activity) · \(session.minutes.durationLabel)").font(.subheadline.weight(.medium))
                        if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                        if let rating = row.rating {
                            Text("Effort \(rating.effortLabel)").font(.subheadline.bold())
                                .foregroundStyle(SignalStyle.amber)
                        } else if !row.ratings.isEmpty {
                            Text("Conflicting ratings").font(.caption).foregroundStyle(SignalStyle.amber)
                        }
                    }
                } else if let steps = activity.steps {
                    Text("\(steps.formatted()) steps" + (activity.flights.map { " · \($0) flights" } ?? ""))
                        .font(.subheadline).foregroundStyle(SignalStyle.muted)
                }
                if activity.unplacedExercise {
                    Text("Some exercise time couldn’t be placed.").font(.caption).foregroundStyle(SignalStyle.amber)
                }
            }
        }
    }
}

struct DayLoadLane: View {
    let unit: String
    let value: Double?
    let usual: Double?
    let reason: String
    var note: String?

    // The 10-point dot and 2-point tick share a center on a usual day.
    static func offsets(value: Double, usual: Double, width: CGFloat) -> (tick: CGFloat, dot: CGFloat) {
        let travel = max(0, width - 10)
        let distance = (value - usual) / max(value, usual)
        return (travel / 2 + 4, travel * CGFloat(1 + distance) / 2)
    }

    private func amount(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }

    var spoken: String {
        var parts = [value.map { "\(amount($0)) \(unit)" } ?? "\(unit). \(reason)"]
        if let note { parts.append(note) }
        if value != nil, let usual, usual > 0 { parts.append("Usual \(amount(usual)) \(unit)") }
        return parts.joined(separator: ". ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(unit).font(.subheadline.weight(.medium))
                Spacer(minLength: 0)
                if let value {
                    Text(amount(value)).font(.system(.title2, design: .rounded, weight: .semibold))
                        .monospacedDigit().foregroundStyle(SignalStyle.amber)
                }
            }
            if let value, let usual, usual > 0 {
                HStack(spacing: 12) {
                    GeometryReader { proxy in
                        let positions = Self.offsets(value: value, usual: usual, width: proxy.size.width)
                        ZStack(alignment: .leading) {
                            Capsule().fill(SignalStyle.divider).frame(height: 3)
                            Rectangle().fill(SignalStyle.muted).frame(width: 2, height: 10)
                                .offset(x: positions.tick)
                            Circle().fill(SignalStyle.amber).frame(width: 10, height: 10)
                                .offset(x: positions.dot)
                        }
                    }.frame(height: 10)
                    Text("Usual \(amount(usual))").font(.caption).foregroundStyle(SignalStyle.muted)
                        .frame(minWidth: 64, alignment: .trailing)
                }
            } else if value == nil {
                Text(reason).font(.caption).foregroundStyle(SignalStyle.muted)
            } else {
                Text("Usual needs 5 training days").font(.caption).foregroundStyle(SignalStyle.muted)
            }
            if let note { Text(note).font(.caption.weight(.medium)).foregroundStyle(SignalStyle.amber) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(spoken))
    }
}

extension Double {
    var effortLabel: String { formatted(.number.precision(.fractionLength(0...1))) + "/10" }
}
