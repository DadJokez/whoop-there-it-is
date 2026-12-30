import SwiftUI
import UniformTypeIdentifiers

@main
struct LiftSignalApp: App {
    @UIApplicationDelegateAdaptor(SignalAppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            Dashboard(model: delegate.model)
                .preferredColorScheme(.dark)
        }
    }
}

struct Dashboard: View {
    @ObservedObject var model: SignalModel
    @State private var coveragePresented = false
    @State private var trainingPresented = false
    @Environment(\.scenePhase) private var scenePhase

    private var shown: SignalSnapshot? { model.showSampleData ? .preview() : model.snapshot }
    private var recovery: RecoveryReading? { shown?.currentRecovery(asOf: .now) }
    private var training: TrainingRollup? { shown?.currentTraining(asOf: .now) }
    private var sleepText: String { shown?.currentSleep(asOf: .now)?.durationLabel ?? "—" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if model.showSampleData { SignalLabel(text: "Sample data", color: SignalStyle.amber) }
                if !model.showSampleData, let notice = model.notice {
                    Label(notice, systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(SignalStyle.amber)
                }
                Button { coveragePresented = true } label: {
                    HStack {
                        Image(systemName: "calendar.badge.clock")
                        Text("28-day data coverage").font(.headline)
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.bold())
                    }
                    .foregroundStyle(SignalStyle.green)
                    .padding(.horizontal, 17).frame(minHeight: 50)
                    .background(SignalStyle.panel, in: RoundedRectangle(cornerRadius: 17))
                }
                .buttonStyle(.plain)
                recoveryCard
                trainingCard
                if let workout = training?.lastLift { lastLift(workout) }
                settings
            }
            .padding(20)
            .frame(maxWidth: 580)
            .frame(maxWidth: .infinity)
        }
        .background(SignalStyle.background.ignoresSafeArea())
        .sheet(isPresented: $coveragePresented) {
            CoverageView(sample: model.showSampleData)
        }
        .refreshable { await model.refresh() }
        .task { await model.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.refresh() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            Task { await model.refresh(healthChanged: true) }
        }
        .fileImporter(isPresented: $model.importPresented, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            switch result {
            case let .success(url): Task { await model.importHevy(url) }
            case let .failure(error): model.fileImportFailed(error)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                SignalLabel(text: Date.now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                Text("Lift Signal")
                    .font(.system(size: 37, weight: .bold, design: .rounded))
                    .tracking(-1.6)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer()
            Button {
                Task { await model.refresh() }
            } label: {
                if model.working { ProgressView().frame(width: 45, height: 45) }
                else {
                    Image(systemName: "arrow.clockwise").font(.headline).frame(width: 45, height: 45)
                }
            }
            .foregroundStyle(SignalStyle.green)
            .background(SignalStyle.panel, in: Circle())
            .accessibilityLabel("Refresh data")
            .disabled(model.working)
        }
    }

    private var recoveryCard: some View {
        card {
            HStack {
                SignalLabel(text: "Recovery", color: SignalStyle.green)
                Spacer()
                Image(systemName: "waveform.path").foregroundStyle(SignalStyle.green)
            }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(recovery?.score?.formatted() ?? "—")
                    .font(.system(size: 64, weight: .semibold, design: .rounded))
                    .tracking(-3)
                    .foregroundStyle(SignalStyle.green)
                    .monospacedDigit()
                if recovery?.score != nil {
                    Text("/ 100").font(.callout).foregroundStyle(SignalStyle.muted)
                }
            }
            .accessibilityElement(children: .combine)
            if let window = recovery?.hrvWindow {
                Text(window == .daily ? "Daily HRV · Can change today" : "Overnight HRV")
                    .font(.subheadline.weight(.medium)).foregroundStyle(SignalStyle.green)
            }
            if !model.showSampleData, let updated = shown?.healthUpdatedAt, recovery != nil {
                Text("Health checked " + updated.formatted(date: .omitted, time: .shortened))
                    .font(.caption).foregroundStyle(SignalStyle.muted)
            }
            if recovery?.score == nil {
                Text(model.healthRequested
                     ? "Waiting for today’s readings and enough baseline data."
                     : "Connect Apple Health to see your recovery and sleep.")
                    .font(.footnote).foregroundStyle(SignalStyle.muted)
            }
            Divider().overlay(SignalStyle.divider)
            HStack(alignment: .top, spacing: 12) {
                vital("HRV", value: recovery?.hrv, unit: "ms")
                vital("Resting HR", value: recovery?.restingHeartRate, unit: "bpm")
                SignalValue(value: sleepText, label: "Last night", color: SignalStyle.blue)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            DisclosureGroup("How recovery works") {
                VStack(alignment: .leading, spacing: 8) {
                    if model.showSampleData {
                        Text("This sample score illustrates the layout. It uses no Health data.")
                    } else if let health = model.currentHealth, let detail = health.assessment,
                              detail.reading == recovery {
                        if detail.reading.hrv == nil {
                            Text("No current Watch HRV reading.")
                        } else if detail.overnight {
                            Text("Using overnight Watch SDNN.")
                        } else {
                            if !detail.currentNightEligible { Text("Fewer than two Watch HRV readings in today’s sleep window.") }
                            if detail.overnightDays < 14 { Text("Only \(detail.overnightDays) of 21 previous nights qualify. We need 14.") }
                            Text("Using daily Watch SDNN. New readings can change the result.")
                        }
                        Text("Prior 21 days · HRV \(detail.hrvDays) · Resting pulse \(detail.heartDays)")
                        if let hrv = detail.hrvPoints, let heart = detail.heartPoints {
                            Text("Starting score 50 · HRV \(points(hrv)) · Resting pulse \(points(heart))")
                                .monospacedDigit().foregroundStyle(.white)
                        }
                    } else if recovery != nil {
                        Text("Showing saved readings. Refresh to see the point breakdown.")
                    }
                    Text("Each signal needs 14 days of history and a reading today. Overnight HRV needs two samples and 14 qualifying nights. Otherwise we compare daily readings.")
                    Text("We start at 50. A typical spread above your log HRV average adds 15 points. A typical spread below your usual resting pulse adds 10. Opposite changes subtract points. We round and limit the result to 0–100.")
                    Text("This is a personal trend. Sleep duration and workout effort don’t change this score.")
                }
                .font(.footnote).foregroundStyle(SignalStyle.muted)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
            }
            .font(.subheadline).tint(SignalStyle.green)
        }
    }

    private func points(_ value: Double) -> String {
        value.formatted(.number.sign(strategy: .always()).precision(.fractionLength(1)))
    }

    private func vital(_ title: String, value: BaselineVital?, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            SignalValue(value: value.map { "\($0.value.formatted(.number.precision(.fractionLength(0)))) \(unit)" } ?? "—",
                        label: title)
            if let baseline = value?.baseline {
                Text("Usual \(baseline.formatted(.number.precision(.fractionLength(0))))")
                    .font(.caption2)
                    .foregroundStyle(SignalStyle.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var trainingCard: some View {
        card {
            HStack {
                SignalLabel(text: "Training · 7 days", color: SignalStyle.amber)
                Spacer()
                Image(systemName: "dumbbell").foregroundStyle(SignalStyle.amber)
            }
            HStack(alignment: .top, spacing: 14) {
                SignalValue(value: training?.liftCount?.formatted() ?? "—", label: "Lift sessions")
                    .frame(maxWidth: .infinity, alignment: .leading)
                SignalValue(value: training?.workingSets?.formatted() ?? "—", label: "Hevy work sets")
                    .frame(maxWidth: .infinity, alignment: .leading)
                SignalValue(value: training?.volumePounds.map { "\($0.formatted(.number.precision(.fractionLength(0)))) lb" } ?? "—",
                            label: "Hevy volume")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if shown != nil && training == nil {
                Text("Refresh to update the seven-day window.").font(.footnote).foregroundStyle(SignalStyle.amber)
            }
            if let training, training.hevySessionCount > 0 {
                Text("Hevy totals cover \(training.hevySessionCount) imported \(training.hevySessionCount == 1 ? "session" : "sessions").")
                    .font(.caption).foregroundStyle(SignalStyle.muted)
            }
            if !model.showSampleData, let library = model.hevy, library.log == nil {
                Text(library.detail).font(.caption).foregroundStyle(SignalStyle.muted)
            }
            if !model.showSampleData, let log = model.hevy?.log {
                Button("Sets by muscle", systemImage: "tablecells") { trainingPresented = true }
                    .sheet(isPresented: $trainingPresented) {
                        NavigationStack {
                            ScrollView {
                                WeeklySetsView(log: log, latestHealthLift: model.currentHealth?.lifts?.map(\.start).max())
                                    .padding(20).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .background(SignalStyle.background.ignoresSafeArea())
                            .navigationTitle("Training")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Done") { trainingPresented = false }
                                }
                            }
                        }
                        .tint(SignalStyle.green)
                        .preferredColorScheme(.dark)
                    }
            }
            Divider().overlay(SignalStyle.divider)
            HStack {
                Label("Rowing", systemImage: "figure.rower")
                Spacer()
                Text(training?.rowingMinutes?.durationLabel ?? "—").monospacedDigit()
            }
            .font(.footnote).foregroundStyle(SignalStyle.blue)
        }
    }

    private func lastLift(_ workout: WorkoutRollup) -> some View {
        card {
            HStack {
                SignalLabel(text: "Last lift")
                Spacer()
                Text(workout.date.formatted(.dateTime.month(.abbreviated).day()))
                    .font(.caption).foregroundStyle(SignalStyle.muted)
            }
            Text(workout.title).font(.headline)
            if !model.showSampleData, let record = model.lastLiftRecord {
                if let rating = record.rating {
                    Text(record.recorder + " · Effort " + rating.formatted(.number.precision(.fractionLength(0...1))) + "/10")
                        .font(.subheadline.weight(.medium)).foregroundStyle(SignalStyle.amber)
                } else if let issue = model.currentHealth?.effortIssue {
                    Text("Effort · " + issue).font(.footnote).foregroundStyle(SignalStyle.muted)
                } else if !record.ratings.isEmpty {
                    Text("Conflicting effort ratings · Check Fitness").font(.footnote).foregroundStyle(SignalStyle.amber)
                } else {
                    Text(record.recorder + " · No linked effort").font(.footnote).foregroundStyle(SignalStyle.muted)
                }
            }
            HStack(spacing: 11) {
                Text(workout.durationMinutes.durationLabel)
                if let sets = workout.workingSets { Text("\(sets) work sets") }
                if let volume = workout.volumePounds {
                    Text("\(volume.formatted(.number.precision(.fractionLength(0)))) lb volume")
                }
            }
            .font(.footnote).foregroundStyle(SignalStyle.muted)
        }
    }

    private var settings: some View {
        card {
            Button {
                Task { await model.connect() }
            } label: {
                Label(model.healthRequested ? "Review Health access" : "Connect Apple Health",
                      systemImage: "heart")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if model.healthRequested {
                Text("Manage read permissions in Health → profile → Apps and Services → Lift Signal.")
                    .font(.caption).foregroundStyle(SignalStyle.muted)
            }
            Button {
                model.importPresented = true
            } label: {
                Label("Import Hevy workout CSV", systemImage: "square.and.arrow.down")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !model.showSampleData, let library = model.hevy {
                Text("Hevy imported \(library.importedAt.formatted(.dateTime.month().day().hour().minute()))")
                    .font(.caption).foregroundStyle(SignalStyle.muted)
                Text(library.detail)
                    .font(.caption).foregroundStyle(SignalStyle.muted)
            }
            if !model.showSampleData, let date = model.snapshot?.healthUpdatedAt {
                Text("Health refreshed \(date.formatted(.dateTime.month().day().hour().minute()))")
                    .font(.caption).foregroundStyle(SignalStyle.muted)
            }
            Toggle("Show sample data", isOn: $model.showSampleData).font(.subheadline)
        }
        .buttonStyle(.borderless)
        .tint(SignalStyle.green)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 13, content: content)
            .padding(17)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(SignalStyle.panel, in: RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(SignalStyle.divider, lineWidth: 1))
    }
}
