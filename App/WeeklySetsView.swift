import SwiftUI

struct WeeklySetsView: View {
    let log: HevyLog
    let latestHealthLift: Date?
    @State private var assignments: [String: Muscle]?
    @State private var storageFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sets by muscle").font(.headline)
            if storageFailed {
                Text("Couldn’t access the saved assignments. Unlock your iPhone and try again.")
                    .font(.footnote).foregroundStyle(SignalStyle.amber)
                Button("Reload assignments") { load() }
            }
            if let assignments {
                if let week = WeeklySets(workouts: log.workouts, latestHealthLift: latestHealthLift, overrides: assignments,
                                         now: .now, calendar: .current) {
                    if week.stale {
                        Label("Out of date · Week ending \(week.newest.formatted(date: .abbreviated, time: .omitted))",
                              systemImage: "clock.badge.exclamationmark").foregroundStyle(SignalStyle.amber)
                    } else { Text("Last 7 days in the import") }
                    Text("Import covers through \(week.newest.formatted(date: .abbreviated, time: .omitted))")
                        .font(.footnote).foregroundStyle(SignalStyle.muted)
                    if week.rows.isEmpty {
                        Text("No counted sets in this window.")
                    } else {
                        table(week)
                        Text("Each primary set counts once. Supporting muscles get half. Warm-ups and dropset extensions add no sets. Close means failure or a logged RPE of at least 7.")
                            .font(.footnote).foregroundStyle(SignalStyle.muted)
                        if !week.hasComparison {
                            Text("Four-week average needs an import spanning the four preceding weeks.")
                                .font(.caption).foregroundStyle(SignalStyle.muted)
                        }
                    }
                    let unknown = week.titles.keys.sorted().filter { ExerciseMuscles.lookup($0, overrides: assignments) == nil }
                    if !unknown.isEmpty {
                        Text("Unassigned").font(.subheadline.bold())
                        pickers(unknown, week)
                    }
                    let known = week.titles.keys.sorted().filter { !unknown.contains($0) }
                    if !known.isEmpty {
                        DisclosureGroup("Exercise assignments") {
                            Text("Choosing a muscle gives it full credit and removes automatic half credits. Choose Default to reset.")
                                .font(.footnote)
                            pickers(known, week)
                        }
                    }
                } else { Text("No completed workouts in this import.") }
            }
        }
        .onAppear { load() }
        .privacySensitive()
    }

    private func table(_ week: WeeklySets) -> some View {
        ScrollView(.horizontal) {
            Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 10) {
                GridRow {
                    Text("Muscle").gridColumnAlignment(.leading)
                    Text("Sets")
                    Text("Close")
                    Text("Not close")
                    Text("Unrated")
                    if week.hasComparison { Text("4-wk avg") }
                }.font(.caption.bold()).foregroundStyle(SignalStyle.muted)
                ForEach(week.rows, id: \.label) { row in
                    GridRow {
                        Text(row.label)
                        Text(value(row.current.total)).bold()
                        Text(value(row.current.close))
                        Text(value(row.current.notClose))
                        Text(value(row.current.unrated))
                        if let mean = row.average { Text(value(mean)) }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(row.label), \(value(row.current.total)) sets, \(value(row.current.close)) close, \(value(row.current.notClose)) not close, \(value(row.current.unrated)) unrated. " + (row.average.map { "Four-week average \(value($0))" } ?? ""))
                }
            }
            .font(.subheadline).monospacedDigit().fixedSize()
            .padding(.bottom, 5)
        }
    }

    private func value(_ count: Double) -> String {
        count.formatted(.number.precision(.fractionLength(0...3)))
    }

    private func pickers(_ keys: [String], _ week: WeeklySets) -> some View {
        ForEach(keys, id: \.self) { key in
            let label = week.titles[key] ?? key
            let fallback = ExerciseMuscles.table[key]?.primary.label ?? "Unassigned"
            LabeledContent(label) {
                Picker(label, selection: Binding<Muscle?>(get: { assignments?[key] }, set: { save($0, for: key) })) {
                    Text("Default · \(fallback)").tag(nil as Muscle?)
                    ForEach(Muscle.allCases, id: \.self) { muscle in Text(muscle.label).tag(Optional(muscle)) }
                }.labelsHidden().pickerStyle(.menu)
            }.font(.subheadline)
        }
    }

    private func load() {
        do {
            assignments = try MuscleStore(directory: HevyStore.local().directory).load()
            storageFailed = false
        } catch { storageFailed = true }
    }

    private func save(_ muscle: Muscle?, for key: String) {
        guard var next = assignments else { return }
        next[key] = muscle
        do {
            try MuscleStore(directory: HevyStore.local().directory).save(next)
            assignments = next
            storageFailed = false
        } catch { storageFailed = true }
    }
}
