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
        .description("Morning recovery, recorded sleep and today’s Watch activity.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct SignalWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SignalEntry

    private var snapshot: SignalSnapshot? { entry.snapshot }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let snapshot, let day = snapshot.currentDay(asOf: entry.date) {
                if family == .systemSmall { small(day) } else { medium(day) }
                Spacer(minLength: 0)
                if let refreshed = snapshot.healthUpdatedAt {
                    HStack(spacing: 4) {
                        if day.partial { Image(systemName: "exclamationmark.circle").foregroundStyle(SignalStyle.amber) }
                        Text((day.partial ? "Partial · " : "Checked ") + refreshed.formatted(date: .omitted, time: .shortened))
                    }
                    .font(.caption2).foregroundStyle(SignalStyle.muted).lineLimit(1).minimumScaleFactor(0.7)
                }
            } else {
                SignalLabel(text: "Lift Signal", color: SignalStyle.green)
                Spacer(minLength: 0)
                if let count = snapshot?.currentTraining(asOf: entry.date)?.liftCount {
                    Text("\(count) lifts · 7 days").font(.headline)
                }
                Text(snapshot == nil ? "Open Lift Signal to get started." : "Open Lift Signal to refresh today.")
                    .font(.subheadline.weight(.medium)).foregroundStyle(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .privacySensitive()
        .containerBackground(SignalStyle.background, for: .widget)
    }

    private var sleep: String { snapshot?.currentSleep(asOf: entry.date)?.durationLabel ?? "—" }

    private func small(_ day: TodaySignal) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if day.hideRecovery {
                Text("Check in or skip").font(.headline).foregroundStyle(SignalStyle.green)
                    .lineLimit(2).minimumScaleFactor(0.75)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(day.recovery?.formatted() ?? "—")
                        .font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(SignalStyle.green)
                    Text("Recovery").font(.caption.bold()).foregroundStyle(.white)
                }
                .lineLimit(1).minimumScaleFactor(0.66)
                if let score = day.recovery { RecoveryScale(score: score) }
                else { Text(day.reason ?? "Open app").font(.caption2).foregroundStyle(SignalStyle.muted).lineLimit(2) }
            }
            Text("Sleep \(sleep)").foregroundStyle(SignalStyle.blue)
            Text(day.watchMinutes.map { "Watch \($0) min" } ??
                 day.recordedMinutes.map { "Recorded \($0) min" } ?? "No Watch time yet")
                .foregroundStyle(SignalStyle.amber)
        }
        .font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
    }

    private func medium(_ day: TodaySignal) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                SignalLabel(text: "Recovery", color: SignalStyle.green)
                if day.hideRecovery {
                    Text("Check in or skip").font(.headline).foregroundStyle(.white)
                } else if let score = day.recovery {
                    Text("\(score)").font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit().foregroundStyle(SignalStyle.green)
                    RecoveryScale(score: score)
                } else {
                    Text(day.reason ?? "Open app").lineLimit(2).foregroundStyle(SignalStyle.muted)
                }
                Text("Sleep \(sleep)").foregroundStyle(SignalStyle.blue)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle().fill(SignalStyle.divider).frame(width: 1)
            VStack(alignment: .leading, spacing: 4) {
                SignalLabel(text: "Daily strain", color: SignalStyle.amber)
                Text(day.watchMinutes?.formatted() ?? "—")
                    .font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(SignalStyle.amber)
                Text(day.watchMinutes == nil ? "No Watch time yet" : "Watch minutes").foregroundStyle(.white)
                if let minutes = day.recordedMinutes, minutes != day.watchMinutes {
                    Text("\(minutes) min all sources")
                } else if let count = snapshot?.currentTraining(asOf: entry.date)?.liftCount {
                    Text("\(count) lifts · 7 days")
                }
            }
            .foregroundStyle(SignalStyle.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
    }
}
