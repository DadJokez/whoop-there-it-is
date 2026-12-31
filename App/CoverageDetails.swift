import SwiftUI

struct CoverageDetails: View {
    enum Section: String, CaseIterable {
        case nights = "Sleep"
        case sessions = "Workouts"
        case activity = "Daily"
    }
    let report: CoverageReport
    let sample: Bool
    @State private var section: Section
    @Environment(\.dynamicTypeSize) private var textSize

    init(report: CoverageReport, sample: Bool, initial: Section = .nights) {
        self.report = report
        self.sample = sample
        _section = State(initialValue: initial)
    }

    private var period: String {
        let format = Date.FormatStyle.dateTime.month(.abbreviated).day()
        return report.days[0].id.formatted(format) + " – " + report.days[27].id.formatted(format)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 19) {
            if sample {
                Label("Sample data · No Health records used", systemImage: "flask")
                    .font(.footnote.weight(.medium)).foregroundStyle(SignalStyle.amber)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(period).font(.system(.title, design: .rounded, weight: .bold))
                note("28 complete days · Checked " + report.checked.formatted(date: .abbreviated, time: .shortened))
            }
            let tabs = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 3))
            tabs {
                ForEach(Section.allCases, id: \.self) { tab in
                    Button { section = tab } label: {
                        Text(tab.rawValue).font(.subheadline.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(tab == section ? SignalStyle.background : Color.white)
                            .background(tab == section ? SignalStyle.green : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 12))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(tab == section ? .isSelected : [])
                }
            }
            .padding(4).background(SignalStyle.panel, in: RoundedRectangle(cornerRadius: 16))
            if report.sources.isEmpty && report.workouts.isEmpty && report.unavailable[.sleep] == nil {
                note("No visible records. Check Health access or device sync. Missing data doesn’t mean zero activity.")
            }
            if !report.unavailable.isEmpty || !report.limitedSince.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Label("Some data is unavailable", systemImage: "info.circle")
                        .foregroundStyle(SignalStyle.amber).font(.subheadline.weight(.semibold))
                    ForEach(CoverageMetric.allCases) { metric in
                        if let issue = report.unavailable[metric] { note("\(metric.rawValue) · \(issue)") }
                        if let start = report.limitedSince[metric] {
                            note("\(metric.rawValue) · Access starts " + start.formatted(date: .abbreviated, time: .omitted))
                        }
                    }
                }
            }
            switch section {
            case .nights: nights
            case .sessions: sessions
            case .activity: daily
            }
            Divider()
            Label("How to read this", systemImage: "info.circle").font(.headline)
            note("Coverage counts visible records. A gap can mean no reading, delayed sync or limited access. It doesn’t mean zero activity. This check never changes your scores.")
            note("Watch readings use device or writer metadata. Multiple Watches may contribute. A Watch label alone can’t verify the sensor. Other sources are listed separately.")
            if !sample { note("Change access in Health → profile → Apps and Services → Lift Signal. Then refresh this screen.") }
        }
        .tint(SignalStyle.green)
        .foregroundStyle(Color.white)
    }

    @ViewBuilder private var nights: some View {
        if let issue = report.unavailable[.sleep] {
            panel {
                Text("Watch sleep unavailable").font(.headline)
                note(issue + ". Refresh to retry. Overnight coverage needs sleep records.")
            }
        } else if report.observed(.sleep) == 0 {
            panel {
                Text("No visible Watch sleep").font(.headline)
                note("Check sleep sync and Health access, then refresh. Overnight coverage needs sleep records.")
                sleepSources
            }
        } else {
            sleepDetails
        }
    }

    @ViewBuilder private var sleepDetails: some View {
        let hours = report.days.compactMap { $0.sleepMinutes.map(Double.init) }
        let median = RecoveryMath.median(hours).map { Int($0.rounded()).durationLabel } ?? "—"
        panel {
            Text("Sleep recorded").font(.headline)
            headline("\(hours.count) of 28 nights", SignalStyle.blue)
            strip(.sleep, color: SignalStyle.blue)
            note("Median time asleep · \(median)")
            if report.sources[.sleep]?[CoverageSource.ultra.label] != nil {
                Label("Ultra 3 sleep records found", systemImage: "applewatch")
                    .font(.footnote).foregroundStyle(SignalStyle.blue)
            }
            note("Each mark is one wake date, oldest first. Blue means the Watch recorded sleep. Gray means no visible sleep.")
        }
        if !hours.isEmpty {
            note("For each wake date we use the longest sleep episode. We merge overlaps, group breaks up to 75 minutes and exclude awake time. A nap can appear if it’s the only sleep recorded.")
        }
        panel {
            Text("During sleep").font(.headline)
            note("Nights with a reading, out of \(hours.count) recorded nights. Open a row for sources and gaps.")
            ForEach(CoverageMetric.nightly.filter { $0 != .sleep }) { metric in
                metricRow(metric, denominator: hours.count, color: SignalStyle.blue)
            }
            Text("Beat-to-beat series").font(.subheadline.bold())
            note(report.beatSummary)
            sleepSources
        }
        disclosure("Nightly details") {
            ForEach(report.days.reversed()) { day in
                Divider()
                Text(day.id.formatted(.dateTime.weekday(.abbreviated).month().day())).font(.subheadline.bold())
                if let minutes = day.sleepMinutes {
                    if report.unavailable[.pulse] == nil {
                        note("\(minutes.durationLabel) asleep · Pulse in \(day.pulseBins)/\(day.sleepBins) quarter-hours")
                    } else { note("\(minutes.durationLabel) asleep · Pulse unavailable") }
                    if day.otherSleepMinutes > 0 {
                        note("Other sleep · \(day.otherSleepMinutes.durationLabel) outside the main window")
                    }
                    note("SDNN \(samples(.sdnn, day)) · RMSSD \(samples(.rmssd, day))")
                    if let counts = day.beats {
                        let matches = report.unavailable[.sdnn] == nil
                            ? "\(counts.matched) of \(counts.readings) HRV readings matched" : "HRV unavailable"
                        note("Beat-to-beat series · \(counts.series) · \(matches)")
                    } else { note("Beat-to-beat series · No visible samples") }
                } else if let gap = day.sleepGap {
                    note(gap.rawValue)
                    if day.earlyWatchPulse { note("Watch pulse was visible between midnight and 6 a.m.") }
                }
            }
        }
    }

    private var sleepSources: some View {
        disclosure("Sleep sources and gaps") {
            sourceList(.sleep)
            let gaps = report.days.filter { $0.sleepGap != nil }
            if !gaps.isEmpty {
                Text("Dates without a Watch sleep window").font(.footnote.bold())
                ForEach(SleepGap.allCases, id: \.self) { gap in
                    let count = gaps.filter { $0.sleepGap == gap }.count
                    if count > 0 { note("\(count) · " + gap.rawValue) }
                }
                let early = gaps.filter(\.earlyWatchPulse).count
                if early > 0 { note("On \(early) of those dates we saw Watch pulse between midnight and 6 a.m. Pulse alone can’t establish sleep.") }
                note("Dates use local time. Each sleep belongs to its wake date. A gap never means zero hours asleep.")
            }
        }
    }

    private func samples(_ metric: CoverageMetric, _ day: CoverageDay) -> String {
        report.unavailable[metric] == nil ? String(day.counts[metric] ?? 0) : "—"
    }

    @ViewBuilder private var sessions: some View {
        let history = report.workouts.filter { $0.record.start < report.today }
        let today = report.workouts.filter { $0.record.start >= report.today }
        let rated = history.filter { $0.record.rating != nil }.count
        if !today.isEmpty { records(today, title: "Today") }
        panel {
            Text("Through yesterday").font(.headline)
            headline(report.unavailable[.workouts] == nil ? "\(history.count) in 28 days" : "Unavailable", SignalStyle.amber)
            if report.unavailable[.effort] == nil && !history.isEmpty {
                note("\(rated) with a clear rating · Estimates excluded")
                let hevy = history.filter { $0.record.recorder.localizedCaseInsensitiveContains("hevy") }
                if !hevy.isEmpty {
                    let linked = hevy.filter { $0.record.rating != nil }.count
                    Text("Hevy · \(linked) of \(hevy.count) rated").font(.subheadline.bold())
                        .foregroundStyle(SignalStyle.amber)
                }
            }
            if !history.isEmpty {
                let types = Dictionary(grouping: history, by: { $0.record.activity })
                ForEach(types.keys.sorted(), id: \.self) { name in
                    LabeledContent(name, value: "\(types[name]?.count ?? 0)").font(.subheadline)
                }
            }
        }
        disclosure("Where effort comes from") {
            note("In Fitness, open Sessions → workout → Effort. Add or change the 1–10 rating if available, then refresh here. Look for the Hevy session by date and time.")
            note("Only whole-workout ratings linked in Health count. After an edit, we use Health’s preferred rating when available. Conflicting ratings stay out of the count.")
            note("Watch estimates and Hevy set ratings stay separate. A missing rating means difficulty is unknown.")
        }
        note("Pulse counts one-minute intervals with a reading, excluding manual entries and recorded pauses. A reading doesn’t cover every second. Time in heart rate zones is a separate workout summary.")
        if !history.isEmpty { records(history, title: "Previous 28 days") }
        if report.workouts.isEmpty && report.unavailable[.workouts] == nil { note("No visible workout records. Check sync and access, then refresh.") }
    }

    private func records(_ rows: [WorkoutCoverage], title: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.headline)
            ForEach(rows) { row in
                let record = row.record
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text(record.activity + " · " + record.recorder).font(.subheadline.bold())
                    note(record.start.formatted(.dateTime.month().day().hour().minute()) + " – " +
                         record.end.formatted(date: .omitted, time: .shortened))
                    effortDetails(record)
                    pulseDetails(row)
                    if row.overlaps {
                        Label("Overlaps another workout · \(clockTime(row.overlapSeconds))", systemImage: "square.on.square")
                            .font(.footnote).foregroundStyle(SignalStyle.amber)
                    }
                }
            }
        }
    }

    private func clockTime(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    @ViewBuilder private func pulseDetails(_ row: WorkoutCoverage) -> some View {
        let pulse = row.pulse
        if report.unavailable[.pulse] != nil || pulse.total == 0 {
            note("Pulse coverage unavailable")
        } else if pulse.observed == 0 {
            note("No visible pulse readings during active time")
        } else {
            disclosure("Pulse · \(pulse.observed) of \(pulse.total) minute intervals") {
                note("Watch \(pulse.watch) · Other only \(pulse.outsideWatch) · No reading \(pulse.missing)")
                ForEach(pulse.bySource.keys.sorted(), id: \.self) { source in
                    note(source + " · " + (pulse.bySource[source] ?? 0).formatted())
                }
                if pulse.seriesBins > 0 { note("\(pulse.seriesBins) intervals include grouped readings.") }
                if pulse.sharedBins > 0 { note("Multiple sources in \(pulse.sharedBins) intervals. Each interval counts once.") }
                note("Watch counts include intervals shared with other sources.")
            }
        }
        if let seconds = row.record.zoneSeconds {
            note("Time in heart rate zones · " + clockTime(seconds) + " min")
        }
    }

    @ViewBuilder private func effortDetails(_ record: WorkoutRecord) -> some View {
        if let issue = report.unavailable[.effort] {
            note("Effort · " + issue)
        } else if let rating = record.rating {
            Text("Effort · " + scoreLabel(rating))
                .font(.subheadline.weight(.medium)).foregroundStyle(SignalStyle.amber)
            if record.ratings.count > 1 { note("Health’s preferred rating") }
        } else if !record.ratings.isEmpty {
            note("Conflicting ratings · Check Fitness and refresh")
        } else {
            note("No linked rating")
        }
        if !record.estimates.isEmpty {
            let label = record.estimates.sorted().map(scoreLabel).joined(separator: ", ")
            if record.ratings.isEmpty {
                note("Estimated effort · " + label)
            } else {
                disclosure("Estimated effort") { note("Estimate only · " + label) }
            }
        }
    }

    private func scoreLabel(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1))) + "/10"
    }

    @ViewBuilder private var daily: some View {
        panel {
            Text("Daily readings").font(.headline)
            note("Days with at least one Watch record. Each strip runs from oldest to newest. Tap a metric for gaps and sources.")
            ForEach(CoverageMetric.daily) { metric in
                metricRow(metric, denominator: 28, color: SignalStyle.green)
            }
        }
        note("Physical effort is a metabolic estimate from the Watch. It’s separate from your workout rating. Movement can overlap workouts, so these records are never added together.")
        disclosure("All heart rate sources") { sourceList(.pulse) }
    }

    private func metricRow(_ metric: CoverageMetric, denominator: Int, color: Color) -> some View {
        let count = report.observed(metric)
        let available = report.unavailable[metric] == nil && denominator > 0
        return VStack(alignment: .leading, spacing: 6) {
            Divider()
            disclosure(metric.rawValue + " · " + (available ? "\(count)/\(denominator)" : "—")) {
                if available {
                    if metric == .sdnn || metric == .rmssd {
                        let two = report.observed(metric, minimum: 2)
                        note("\(two) nights with 2+ samples · \(count - two) with one · \(denominator - count) with none")
                        note("SDNN and RMSSD measure heart rate variability differently. They stay separate.")
                    }
                    let missing = report.days.filter { day in
                        (!CoverageMetric.nightly.contains(metric) || day.sleepMinutes != nil) && (day.counts[metric] ?? 0) == 0
                    }
                    if count == 0 { note("No matching Watch readings") }
                    else if !missing.isEmpty {
                        note("Missing · " + missing.map { $0.id.formatted(.dateTime.month().day()) }.joined(separator: ", "))
                    } else { note("At least one reading on every eligible date") }
                }
                sourceList(metric)
            }
            if available { strip(metric, color: color) }
        }
    }

    @ViewBuilder private func sourceList(_ metric: CoverageMetric) -> some View {
        let sources = report.sources[metric] ?? [:]
        note("Previous 28 days · All times of day")
        if let issue = report.unavailable[metric] { note(issue) }
        else if sources.isEmpty { note("No visible records") }
        ForEach(sources.keys.sorted(), id: \.self) { name in
            note(name + " · " + (sources[name] ?? 0).formatted())
        }
    }

    private func strip(_ metric: CoverageMetric, color: Color) -> some View {
        HStack(spacing: 3) {
            ForEach(report.days) { day in
                let present = (day.counts[metric] ?? 0) > 0
                RoundedRectangle(cornerRadius: 2)
                    .fill(present ? color : SignalStyle.muted.opacity(0.35))
                    .frame(height: present ? 17 : 6)
            }
        }
        .frame(height: 18)
        .accessibilityHidden(true)
    }

    private func headline(_ title: String, _ color: Color) -> some View {
        Text(title).font(.system(.title2, design: .rounded, weight: .bold))
            .foregroundStyle(color).monospacedDigit().fixedSize(horizontal: false, vertical: true)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(SignalStyle.muted).fixedSize(horizontal: false, vertical: true)
    }

    private func panel<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(SignalStyle.panel, in: RoundedRectangle(cornerRadius: 20))
    }

    private func disclosure<Content: View>(_ title: String, @ViewBuilder content: @escaping () -> Content) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 8, content: content)
                .padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text(title).font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 44, alignment: .leading)
        }
    }
}
