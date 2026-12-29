import SwiftUI

struct TodayView: View {
    let today: TodaySignal?
    let sleep: Int?
    let morning: Morning?
    let flags: NightFlags?
    let activity: ActivityDay?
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

    private var activityFace: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("Daily strain", "figure.strengthtraining.traditional", SignalStyle.amber)
            if let minutes = today?.watchMinutes {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(minutes.formatted())
                        .font(.system(size: 48, weight: .semibold, design: .rounded))
                        .monospacedDigit().foregroundStyle(SignalStyle.amber)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text("Watch minutes").font(.subheadline).foregroundStyle(SignalStyle.muted)
                }
                .accessibilityElement(children: .combine)
            } else {
                Text("No timed Watch activity yet").font(.subheadline).foregroundStyle(SignalStyle.muted)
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
                    if let load = activity.reportedLoad {
                        Text("\(load) effort-minutes · \(activity.sessions.count == 1 ? "1 rated workout" : "\(activity.sessions.count) rated workouts")")
                            .font(.footnote).foregroundStyle(SignalStyle.muted)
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

extension Double {
    var effortLabel: String { formatted(.number.precision(.fractionLength(0...1))) + "/10" }
}
