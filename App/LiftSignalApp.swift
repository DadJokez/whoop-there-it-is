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
    private enum Sheet: String, Identifiable {
        case morning, activity, checkIn, training, coverage, settings
        var id: String { rawValue }
    }

    @State private var presented: Sheet?
    @State private var replayPresented = false
    @State private var importAfterDismissal = false
    @Environment(\.scenePhase) private var scenePhase

    private var shown: SignalSnapshot? { model.showSampleData ? .preview() : model.snapshot }
    private var today: TodaySignal? { shown?.currentDay(asOf: .now) }
    private var hidden: Bool { !model.showSampleData && model.waitingForCheckIn(at: .now) }
    private var recovery: RecoveryReading? { shown?.currentRecovery(asOf: .now) }
    private var training: TrainingRollup? { shown?.currentTraining(asOf: .now) }
    private var sleepText: String { shown?.currentSleep(asOf: .now)?.durationLabel ?? "—" }
    private var morning: Morning? {
        if model.showSampleData { return ScoreExample.shared.morning }
        return today == nil ? nil : model.currentHealth?.morning
    }
    private var flags: NightFlags? {
        if model.showSampleData { return ScoreExample.shared.flags }
        return today == nil ? nil : model.currentHealth?.flags
    }
    private var activity: ActivityDay? {
        if model.showSampleData { return ScoreExample.shared.activity }
        return today == nil ? nil : model.currentHealth?.activity
    }
    private var cardio: CardioLoad.Report? {
        if model.showSampleData { return ScoreExample.shared.cardio }
        return today == nil ? nil : model.currentHealth?.cardio
    }
    private var ratedWeek: RatedWeek? {
        if model.showSampleData { return ScoreExample.shared.ratedWeek }
        return today == nil ? nil : model.currentHealth?.ratedWeek
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if model.showSampleData {
                    Button("Sample data · Return to my day") { model.showSampleData = false }
                        .font(.subheadline.bold()).foregroundStyle(SignalStyle.amber).frame(minHeight: 44)
                } else if let notice = model.notice {
                    Label(notice, systemImage: "info.circle")
                        .font(.footnote).foregroundStyle(SignalStyle.amber)
                }
                if model.healthRequested || model.showSampleData {
                    TodayView(today: today, sleep: shown?.currentSleep(asOf: .now),
                              morning: morning, flags: flags, activity: activity, cardio: cardio, ratedWeek: ratedWeek,
                              usual: model.showSampleData ? ScoreExample.shared.usual :
                                 (today == nil ? nil : model.currentHealth?.usual), hidden: hidden,
                              openMorning: { presented = .morning }, openActivity: { presented = .activity },
                              openCheckIn: { presented = .checkIn })
                } else {
                    introduction
                }
                VStack(spacing: 0) {
                    if model.healthRequested && !model.showSampleData {
                        let checkedIn = model.checkIns.entries.contains { Calendar.current.isDateInToday($0.day) }
                        menuRow(checkedIn ? "Your check-ins" : "Morning check-in",
                                icon: checkedIn ? "checkmark.circle" : "face.smiling", sheet: .checkIn)
                        Divider().overlay(SignalStyle.divider)
                    }
                    menuRow("Training · Last 7 days", icon: "dumbbell", sheet: .training)
                    Divider().overlay(SignalStyle.divider)
                    menuRow("28-day data coverage", icon: "calendar.badge.clock", sheet: .coverage)
                }
            }
            .padding(20)
            .frame(maxWidth: 580)
            .frame(maxWidth: .infinity)
        }
        .background(SignalStyle.background.ignoresSafeArea())
        .sheet(item: $presented, onDismiss: {
            if importAfterDismissal {
                importAfterDismissal = false
                model.importPresented = true
            }
        }) { sheet in
            switch sheet {
            case .coverage: CoverageView(sample: model.showSampleData)
            case .morning:
                DetailSheet("Morning recovery") {
                    if hidden {
                        Text("Check in or skip to reveal your score.")
                    } else {
                        MorningDetails(morning: morning, today: today)
                        MorningTrialDetails(trial: model.showSampleData ? ScoreExample.shared.trial :
                                            (today == nil ? nil : model.currentHealth?.trial))
                        if let flags {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Overnight context").font(.headline)
                                ForEach(flags.messages, id: \.self) { message in Text(message) }
                                Text("These comparisons don’t change your score. Recorded sleep can undercount sleep when your Watch is off or charging.")
                                    .font(.footnote).foregroundStyle(SignalStyle.muted)
                            }
                        }
                        DisclosureGroup("Compare the original score") { recoveryCard.padding(.top, 10) }
                            .tint(SignalStyle.green)
                    }
                }
            case .activity:
                DetailSheet("Daily strain") {
                    ActivityDetails(activity: activity, today: today, cardio: cardio,
                                    ratedWeek: ratedWeek,
                                    effortIssue: model.showSampleData ? nil : model.currentHealth?.effortIssue)
                }
            case .checkIn: CheckInView(model: model)
            case .training:
                DetailSheet("Last seven days") {
                    trainingCard
                    if !model.showSampleData, let log = model.hevy?.log {
                        WeeklySetsView(log: log, latestHealthLift: model.currentHealth?.lifts?.map(\.start).max())
                    }
                    if let workout = training?.lastLift { lastLift(workout) }
                }
            case .settings:
                DetailSheet("Settings") { settings }
                    .sheet(isPresented: $replayPresented) { ReplayView(sample: model.showSampleData) }
            }
        }
        .refreshable { if !model.showSampleData { await model.refresh() } }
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
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Lift Signal")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .tracking(-1.1).accessibilityAddTraits(.isHeader)
                if !model.showSampleData, let updated = shown?.healthUpdatedAt {
                    Text(today == nil ? "Last checked " + updated.formatted(date: .abbreviated, time: .shortened)
                         : "Today · Checked " + updated.formatted(date: .omitted, time: .shortened))
                        .font(.caption).foregroundStyle(SignalStyle.muted)
                } else {
                    Text(Date.now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                        .font(.caption).foregroundStyle(SignalStyle.muted)
                }
            }
            Spacer(minLength: 0)
            if model.healthRequested && !model.showSampleData {
                Button { Task { await model.refresh() } } label: {
                    Group {
                        if model.working { ProgressView() }
                        else { Image(systemName: "arrow.clockwise").font(.headline) }
                    }
                    .frame(width: 44, height: 44)
                }
                .foregroundStyle(SignalStyle.green).accessibilityLabel("Refresh data").disabled(model.working)
            }
            Button { presented = .settings } label: {
                Image(systemName: "gearshape").font(.title3).frame(width: 44, height: 44)
            }
            .foregroundStyle(.white).background(SignalStyle.panel, in: Circle()).accessibilityLabel("Settings")
        }
        .buttonStyle(.plain)
    }

    private var introduction: some View {
        card {
            Label("Start with Apple Health", systemImage: "heart").font(.headline).foregroundStyle(SignalStyle.green)
            Text("Compare last night with your usual sleep and see what your Watch recorded today.")
            Text("Read only. Calculated on this iPhone. You choose what to share.")
                .font(.footnote).foregroundStyle(SignalStyle.muted)
            Button { Task { await model.connect() } } label: {
                Text("Connect Apple Health").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent).tint(SignalStyle.green).foregroundStyle(SignalStyle.background)
            Button("Try sample data") { model.showSampleData = true }
                .frame(maxWidth: .infinity, minHeight: 44).foregroundStyle(SignalStyle.green)
        }
    }

    private func menuRow(_ text: String, icon: String, sheet: Sheet) -> some View {
        Button { presented = sheet } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).frame(width: 24).foregroundStyle(SignalStyle.muted)
                Text(text).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(SignalStyle.muted)
            }
            .frame(minHeight: 52).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var recoveryCard: some View {
        card {
            HStack {
                SignalLabel(text: "Original · 21 days", color: SignalStyle.green)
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
                importAfterDismissal = true
                presented = nil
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
            Button { replayPresented = true } label: {
                Label("Replay history", systemImage: "clock.arrow.circlepath")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Toggle("Show sample data", isOn: $model.showSampleData).font(.subheadline)
            Toggle("Check in before seeing recovery",
                   isOn: Binding(get: { model.checkInFirst }, set: model.setCheckInFirst))
                .font(.subheadline).disabled(model.showSampleData)
            Text("Hide recovery in the app and widget until you check in or skip. Widget updates can take time.")
                .font(.caption).foregroundStyle(SignalStyle.muted)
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
