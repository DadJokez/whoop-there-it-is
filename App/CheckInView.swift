import SwiftUI

struct CheckInView: View {
    @ObservedObject var model: SignalModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    private var entries: [CheckIn] { model.checkIns.recent(now: .now, calendar: .current) }
    private var current: Int? { entries.first { Calendar.current.isDateInToday($0.day) }?.feeling }
    private let options = ["Drained", "Below usual", "About usual", "Good", "Great"]

    var body: some View {
        DetailSheet("Check-in") {
            Text("How did you feel when you woke up?").font(.title2.bold())
            Text("Optional. Choose once per day or edit today’s answer. This never changes your score.")
                .font(.subheadline).foregroundStyle(SignalStyle.muted)
            if let issue = model.checkInIssue {
                Text(issue).foregroundStyle(SignalStyle.amber)
            }
            VStack(spacing: 0) {
                ForEach(1...5, id: \.self) { value in
                    Button {
                        model.recordFeeling(value)
                        if model.checkInIssue == nil { dismiss() }
                    } label: {
                        HStack(spacing: 15) {
                            Text("\(value)").font(.headline).foregroundStyle(SignalStyle.green)
                            Text(options[value - 1])
                            Spacer()
                            Image(systemName: current == value ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(current == value ? SignalStyle.green : SignalStyle.muted)
                        }
                        .frame(minHeight: 51).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(model.working)
                    .accessibilityAddTraits(current == value ? .isSelected : [])
                    if value != 5 { Divider() }
                }
            }
            .padding(.horizontal, 16).background(SignalStyle.panel, in: RoundedRectangle(cornerRadius: 18))
            if model.working { ProgressView("Updating readings…") }
            if model.waitingForCheckIn(at: .now) {
                Button("Skip today and show recovery") { model.skipToday(); dismiss() }.frame(minHeight: 44)
            }
            if !entries.isEmpty {
                Divider()
                Text("Last 28 days").font(.headline)
                let available = entries.compactMap(\.morning).count
                let paired = CheckIns.compare(entries, range: 1...5).count
                Text("\(entries.count) check-ins · \(available) with morning recovery · \(paired) with both scores")
                if paired > 0 {
                    Text("Average scores on the same dates").font(.subheadline.bold())
                    comparison("Low · 1–2", range: 1...2)
                    comparison("Usual · 3", range: 3...3)
                    comparison("Good · 4–5", range: 4...5)
                }
                DisclosureGroup("Individual mornings") {
                    ForEach(entries.reversed(), id: \.day) { entry in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(entry.day.formatted(.dateTime.month(.abbreviated).day())
                                 + " · Felt \(entry.feeling)/5").font(.subheadline.bold())
                            Text("Morning " + (entry.morning?.formatted() ?? "—")
                                 + "   Original " + (entry.original?.formatted() ?? "—"))
                                .font(.subheadline.monospacedDigit()).foregroundStyle(SignalStyle.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
                        .accessibilityElement(children: .combine)
                    }
                }
                Text("We save the scores available at check-in. Later syncs and edits leave those scores alone. A few days or seeing the score first can skew the comparison.")
                    .font(.footnote).foregroundStyle(SignalStyle.muted)
            }
            if !model.checkIns.entries.isEmpty {
                CheckInAnalysis(entries: model.checkIns.entries)
                if let log = model.hevy?.log {
                    LiftingAnalysis(workouts: log.workouts, entries: model.checkIns.entries)
                }
            }
            Text("Check-ins stay on this iPhone, outside Health and the widget. You can hide recovery before checking in from Settings.")
                .font(.footnote).foregroundStyle(SignalStyle.muted)
            if !model.checkIns.entries.isEmpty || model.checkInIssue != nil {
                Button("Delete all check-ins", role: .destructive) { confirmDelete = true }.frame(minHeight: 44)
                    .confirmationDialog("Remove all check-ins from this iPhone?", isPresented: $confirmDelete,
                                        titleVisibility: .visible) {
                        Button("Delete all check-ins", role: .destructive) { model.deleteCheckIns() }
                    }
            }
        }
    }

    @ViewBuilder private func comparison(_ title: String, range: ClosedRange<Int>) -> some View {
        let result = CheckIns.compare(entries, range: range)
        if let new = result.morning, let old = result.original {
            VStack(alignment: .leading, spacing: 5) {
                Text(title + " · \(result.count) " + (result.count == 1 ? "day" : "days")).font(.subheadline.bold())
                Text("Morning \(new)   Original \(old)").font(.subheadline.monospacedDigit())
            }
        }
    }
}

private struct CheckInAnalysis: View {
    let entries: [CheckIn]
    @State private var rows: [Association.Row]?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Feeling and score · All history").font(.headline)
            if let rows {
                if rows.isEmpty { Text("No paired mornings yet.") }
                AssociationTable(rows: rows)
            } else { ProgressView("Comparing mornings…") }
            Text(Association.caveat).font(.footnote).foregroundStyle(SignalStyle.muted)
        }
        .privacySensitive()
        .task(id: entries) {
            rows = nil
            let values = entries
            let calendar = Calendar.current
            let worker = Task.detached(priority: .userInitiated) {
                try Association.checkIns(values, calendar: calendar)
            }
            let result = await withTaskCancellationHandler {
                try? await worker.value
            } onCancel: { worker.cancel() }
            if !Task.isCancelled { rows = result ?? [] }
        }
    }
}

struct AssociationTable: View {
    let rows: [Association.Row]
    var smallSampleNote = Association.guidance

    var body: some View {
        ForEach(rows, id: \.id) { row in
            Text(row.id).font(.subheadline.bold())
            HStack(alignment: .top, spacing: 12) {
                column("All", row.all)
                column("Blinded", row.blinded)
            }
            if row.all.n < 20 || row.blinded.n < 20 {
                Text(smallSampleNote).font(.footnote).foregroundStyle(SignalStyle.muted)
            }
        }
    }

    private func column(_ label: String, _ value: Association.Summary) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).bold()
            Text("n = \(value.n)")
            if let rho = value.rho, let interval = value.interval, let shift = value.shift {
                Text("ρ \(number(rho))")
                Text("90% interval\n\(number(interval.low)) to \(number(interval.high))")
                if let p = shift.p {
                    Text("Shift p \(number(p))")
                } else { Text("No usable shifts") }
                Text("\(shift.used) shifts used · \(shift.insufficient + shift.constant) skipped")
                    .foregroundStyle(SignalStyle.muted)
            } else if value.n >= 20, let note = value.explanation { Text(note) }
        }
        .font(.footnote.monospacedDigit())
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(3)))
    }
}

private struct LiftingAnalysis: View {
    let workouts: [HevyWorkout]
    let entries: [CheckIn]
    @State private var rows: [Association.Row]?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Lifting outcome").font(.headline)
            Text("Recorded check-in scores only").font(.subheadline.bold())
            Text("Each session compares your strongest qualifying sets with the same exercises in earlier sessions. It needs two exercises with at least three prior sessions each.")
                .font(.footnote)
            if let rows {
                if rows.isEmpty { Text("No qualifying sessions paired with a check-in yet.") }
                AssociationTable(rows: rows, smallSampleNote: "Need 20 paired sessions for a comparison.")
            } else { ProgressView("Comparing sessions…") }
            Text("Exercise order, deloads, programmed load changes and technique all move this number. Observational only.")
                .font(.footnote).foregroundStyle(SignalStyle.muted)
        }
        .privacySensitive()
        .task(id: entries) {
            rows = nil
            let log = workouts, values = entries, calendar = Calendar.current, now = Date.now
            let worker = Task.detached(priority: .userInitiated) {
                let sessions = LiftOutcome.sessions(log, now: now, calendar: calendar)
                try Task.checkCancellation()
                return try LiftOutcome.recorded(sessions, entries: values, calendar: calendar)
            }
            let result = await withTaskCancellationHandler {
                try? await worker.value
            } onCancel: { worker.cancel() }
            if !Task.isCancelled { rows = result ?? [] }
        }
    }
}
