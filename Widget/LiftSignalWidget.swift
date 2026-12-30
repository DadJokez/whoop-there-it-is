import SwiftUI
import WidgetKit

struct SignalEntry: TimelineEntry {
    let date: Date
    let snapshot: SignalSnapshot?
}

private struct SignalProvider: TimelineProvider {
    func placeholder(in context: Context) -> SignalEntry {
        let now = Date.now
        return .init(date: now, snapshot: .preview(now: now))
    }

    func getSnapshot(in context: Context, completion: @escaping (SignalEntry) -> Void) {
        let now = Date.now
        completion(.init(date: now, snapshot: context.isPreview ? .preview(now: now) : SnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SignalEntry>) -> Void) {
        let now = Date.now
        let snapshot = SnapshotStore.load()
        let nextHour = now.addingTimeInterval(60 * 60)
        let tomorrow = Calendar.current.dateInterval(of: .day, for: now)?.end ?? nextHour
        // Schedule expiry even if WidgetKit delays the next provider refresh.
        let entries = [SignalEntry(date: now, snapshot: snapshot), SignalEntry(date: tomorrow, snapshot: snapshot)]
        completion(Timeline(entries: entries, policy: .after(nextHour)))
    }
}

@main
struct LiftSignalWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SignalSnapshot.widgetKind, provider: SignalProvider()) { entry in
            SignalWidgetView(entry: entry)
        }
        .configurationDisplayName("Lift Signal")
        .description("Recovery, sleep, and your last seven days of lifting.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct SignalWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SignalEntry

    private var snapshot: SignalSnapshot? { entry.snapshot }

    private var recovery: RecoveryReading? { snapshot?.currentRecovery(asOf: entry.date) }
    private var sleep: String { snapshot?.currentSleep(asOf: entry.date)?.durationLabel ?? "—" }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Image(systemName: "dumbbell.fill")
                SignalLabel(text: "Lift Signal", color: SignalStyle.amber)
                Spacer(minLength: 0)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(SignalStyle.amber)

            if let snapshot {
                if family == .systemSmall {
                    small(snapshot)
                } else {
                    medium(snapshot)
                }
            } else {
                Spacer(minLength: 0)
                Text("Open Lift Signal to add your data.")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(SignalStyle.background, for: .widget)
    }

    private func small(_ snapshot: SignalSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            recoveryScore(size: 38)
            Spacer(minLength: 0)
            let training = snapshot.currentTraining(asOf: entry.date)
            Text(training == nil ? "Refresh for lifts" : "\(training?.liftCount?.formatted() ?? "—") lifts · 7 days")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .privacySensitive()
            Text("Sleep \(sleep)")
                .font(.caption2)
                .foregroundStyle(SignalStyle.muted)
                .privacySensitive()
        }
    }

    private func medium(_ snapshot: SignalSnapshot) -> some View {
        let training = snapshot.currentTraining(asOf: entry.date)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    recoveryScore(size: 32)
                    HStack(spacing: 7) {
                        if let hrv = recovery?.hrv {
                            Text("HRV \(hrv.value.formatted(.number.precision(.fractionLength(0))))")
                        }
                        if let resting = recovery?.restingHeartRate {
                            Text("RHR \(resting.value.formatted(.number.precision(.fractionLength(0))))")
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(SignalStyle.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .privacySensitive()
                    Text("Sleep \(sleep)")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(SignalStyle.blue)
                        .privacySensitive()
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Rectangle().fill(SignalStyle.divider).frame(width: 1)
                VStack(alignment: .leading, spacing: 5) {
                    if let training {
                        SignalLabel(text: "Lifting · 7 days", color: SignalStyle.amber)
                        Text("\(training.liftCount?.formatted() ?? "—") lifts")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white)
                            .monospacedDigit()
                        if let sets = training.workingSets {
                            if let volume = training.volumePounds {
                                Text("\(sets) sets · \(volume.formatted(.number.notation(.compactName))) lb")
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .accessibilityLabel("\(sets) Hevy work sets, \(volume.formatted(.number.precision(.fractionLength(0)))) pounds of lifting volume")
                            } else {
                                Text("\(sets) Hevy work sets")
                            }
                        } else {
                            Text("Import Hevy for sets")
                        }
                        if let last = training.lastLift {
                            Text(last.title)
                                .lineLimit(1)
                                .accessibilityLabel("Last lift: \(last.title)")
                        }
                    } else {
                        Text("Open Lift Signal to refresh lifts.")
                    }
                }
                .font(.caption2)
                .foregroundStyle(SignalStyle.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .privacySensitive()
            }
            if let refreshed = snapshot.healthUpdatedAt {
                Text("Health \(refreshed.formatted(.dateTime.month(.abbreviated).day().hour().minute()))")
                    .font(.system(size: 9))
                    .foregroundStyle(SignalStyle.muted)
            }
        }
    }

    private func recoveryScore(size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(recovery?.score?.formatted() ?? "—")
                .font(.system(size: size, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(SignalStyle.green)
                .privacySensitive()
            Text(recovery?.hrvWindow == .daily ? "Recovery · daily HRV" : "Recovery")
                .font(.caption2.weight(.semibold))
                .minimumScaleFactor(0.75)
                .foregroundStyle(SignalStyle.muted)
        }
        .accessibilityElement(children: .combine)
    }
}
