import SwiftUI

struct ReplayView: View {
    let sample: Bool
    @Environment(\.scenePhase) private var phase
    @State private var days = ReplayPeriod.defaultDays
    @State private var run = ReplayRun()

    var body: some View {
        DetailSheet("Replay history") {
            if sample { Label("Synthetic replay", systemImage: "testtube.2").foregroundStyle(SignalStyle.amber) }
            Text("This is a hindsight replay of completed wake dates. Late records are already here, so fewer scores may be available in real time.")
            Text("Only totals and comparisons appear. They stay in memory until you close this sheet. Gaps can reflect limited access, wear time or delayed sync.")
                .font(.footnote).foregroundStyle(SignalStyle.muted)
            Picker("Completed days", selection: $days) {
                ForEach(ReplayPeriod.options, id: \.self) { Text("\($0) days").tag($0) }
            }.pickerStyle(.segmented).disabled(run.isRunning)
            if run.isRunning {
                HStack {
                    ProgressView("Replaying history…")
                    Spacer()
                    Button("Cancel") { run.cancel() }
                }
            } else {
                if run.failed {
                    Text("Couldn’t finish the replay. Unlock your iPhone and try again.").foregroundStyle(SignalStyle.amber)
                }
                Button(run.report == nil ? "Run replay" : "Run again") { run.start() }
                    .buttonStyle(.bordered)
            }
            if let report = run.report {
                ReplayDetails(report: report)
            }
        }
        .onAppear { if sample { run.start() } }
        .onChange(of: days) { _, _ in
            if sample { run.start() } else { run.cancel() }
        }
        .onChange(of: phase) { _, value in if value == .background { run.cancel() } }
        .onDisappear { run.cancel() }
        .task(id: run.token) {
            guard run.isRunning else { return }
            let request = run.token
            do {
                let report = try await ReplayReader().read(days: days, sample: sample)
                try Task.checkCancellation()
                run.finish(report, for: request)
            } catch {
                if !Task.isCancelled { run.finish(nil, for: request) }
            }
        }
    }
}

struct ReplayDetails: View {
    let report: ReplayReport

    var body: some View {
        Text("\(report.watchNights) of \(report.days) days with Watch sleep").font(.headline)
        ForEach(report.series, id: \.id) { row in
            VStack(alignment: .leading, spacing: 9) {
                Text(row.id).font(.headline).foregroundStyle(SignalStyle.green)
                LabeledContent("Scored dates", value: "\(row.scored) of \(report.days)")
                DisclosureGroup("Why scores were missing") {
                    ForEach(AbstainReason.allCases, id: \.self) { reason in
                        LabeledContent(reason.rawValue, value: "\(row.abstentions[reason, default: 0])")
                    }
                }
                DisclosureGroup("Score percentiles") {
                    ForEach(ReplayReport.percentiles.indices, id: \.self) { i in
                        LabeledContent("P\(ReplayReport.percentiles[i])", value: number(row.quantiles[i]))
                    }
                }
                LabeledContent("Median absolute daily change", value: number(row.medianChange))
                LabeledContent("Lag-1 Spearman ρ", value: number(row.lagOne))
                Text("\(row.consecutive) consecutive scored pairs").font(.caption).foregroundStyle(SignalStyle.muted)
                forFloors(row)
                if row.id == MorningV2.id {
                    LabeledContent("Provisional scores", value: "\(row.provisional)")
                    DisclosureGroup("Seven-night trends") {
                        trendCounts("HRV", row.hrvTrends)
                        trendCounts("Sleeping pulse", row.pulseTrends)
                    }
                }
            }
        }
        ForEach(report.comparisons.indices, id: \.self) { i in
            let pair = report.comparisons[i]
            VStack(alignment: .leading, spacing: 9) {
                Text("\(pair.first) and \(pair.second)").font(.headline)
                LabeledContent("Scored by both", value: "\(pair.count)")
                LabeledContent("Spearman ρ", value: number(pair.correlation))
                LabeledContent("At least 25 points apart", value: "\(pair.largeDifferences)")
            }
        }
        VStack(alignment: .leading, spacing: 10) {
            Text("Overnight HRV samples").font(.headline)
            Text("Share of Watch nights by SDNN sample count").font(.footnote)
            ForEach(report.sampling, id: \.band) { band in
                DisclosureGroup("\(band.band.rawValue) · \(band.count) nights") {
                    if let shares = band.shares {
                        ForEach(shares.indices, id: \.self) { index in
                            LabeledContent(index == 5 ? "5+" : "\(index)", value: percent(shares[index]))
                        }
                    } else { Text("No nights in this range.") }
                }
            }
        }
        Text("A dash means there are too few observations or too little variation for that comparison.")
            .font(.footnote).foregroundStyle(SignalStyle.muted)
        reliability
        VStack(alignment: .leading, spacing: 9) {
            Text("Overnight flags").font(.headline)
            frequency("Short sleep runs", report.flags.short, report.flags.shortKnown)
            frequency("Sleep below usual", report.flags.below, report.flags.belowKnown)
            frequency("Vitals above usual", report.flags.high, report.flags.highKnown)
            Text("Counts include only dates with enough information for each comparison.")
                .font(.footnote).foregroundStyle(SignalStyle.muted)
        }
    }

    private func frequency(_ label: String, _ count: Int, _ known: Int) -> some View {
        LabeledContent(label, value: known > 0 ? "\(count) of \(known)" : "Insufficient data")
    }

    private var reliability: some View {
        let audit = report.reliability
        return VStack(alignment: .leading, spacing: 10) {
            Text("Signal reliability").font(.headline)
            Text("Reliability is the share of night-to-night variation that reflects the night itself rather than when the samples happened to land (0 to 1).")
            Text("Last 60 wake dates. ICC is the raw estimate and can be negative. Reliability for a nightly median is approximate.")
                .font(.footnote).foregroundStyle(SignalStyle.muted)
            ForEach(audit.rows, id: \.series) { row in
                Text(row.series.rawValue.uppercased()).font(.subheadline.bold())
                LabeledContent("Nights used", value: "\(row.count)")
                LabeledContent("Mean samples per night", value: number(row.meanSamples))
                if let estimate = row.estimate {
                    LabeledContent("ICC", value: number(estimate.icc))
                    let estimates = row.estimates
                    ForEach(estimates.indices, id: \.self) { index in
                        LabeledContent("R at \(index + 2) samples", value: number(estimates[index]))
                    }
                } else {
                    Text(row.count < 20 ? "Need 20 nights with two or more samples." : "Too little variation to estimate reliability.")
                }
            }
            Text("Sleeping pulse").font(.subheadline.bold())
            LabeledContent("Paired nights", value: "\(audit.pulseNights)")
            if let pulse = audit.pulseEstimate {
                LabeledContent("Split-half reliability", value: number(min(1, max(0, pulse.reliability))))
            } else {
                Text(audit.pulseNights < 20 ? "Need 20 nights with both halves." : "No stable split-half estimate.")
            }
        }
    }

    private func trendCounts(_ name: String, _ counts: [MorningV2.State: Int]) -> some View {
        let total = counts.values.reduce(0, +)
        return VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.subheadline.bold())
            if total == 0 { Text("No eligible trends") }
            else {
                ForEach(MorningV2.State.allCases, id: \.self) { state in
                    let count = counts[state, default: 0]
                    LabeledContent(state.rawValue, value: "\(count) of \(total) · \(percent(Double(count) / Double(total)))")
                }
            }
        }
    }

    @ViewBuilder private func forFloors(_ row: ReplayReport.Series) -> some View {
        if row.scored > 0 {
            DisclosureGroup("Minimum spread used") {
                ForEach(row.floorShares.keys.sorted(), id: \.self) { floor in
                    LabeledContent(floor, value: percent(row.floorShares[floor]!))
                }
                Text("Share of scored dates where the baseline spread reached its lower limit.").font(.footnote)
            }
        }
    }

    private func number(_ value: Double?) -> String {
        value?.formatted(.number.precision(.fractionLength(0...3))) ?? "—"
    }

    private func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0...1)))
    }
}
