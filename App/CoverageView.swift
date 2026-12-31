import SwiftUI

struct CoverageView: View {
    let sample: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var report: CoverageReport?
    @State private var loading = false
    @State private var failure: String?
    @State private var request = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if loading {
                        ProgressView("Checking visible records…").frame(maxWidth: .infinity)
                    }
                    if let failure {
                        Label(failure, systemImage: "exclamationmark.circle")
                            .foregroundStyle(SignalStyle.amber).font(.subheadline)
                    }
                    if let report {
                        CoverageDetails(report: report, sample: sample)
                    } else if !loading && !sample {
                        introduction
                    }
                }
                .padding(20).frame(maxWidth: 580).frame(maxWidth: .infinity)
            }
            .background(SignalStyle.background.ignoresSafeArea())
            .navigationTitle(sample ? "Sample coverage" : "Data coverage")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if report != nil && !sample {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Refresh", systemImage: "arrow.clockwise") { request += 1 }
                            .disabled(loading)
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task(id: request) {
                if sample { report = .example() }
                else if request > 0 { await load() }
            }
        }
        .tint(SignalStyle.green)
        .preferredColorScheme(.dark)
        .privacySensitive()
        .onDisappear { report = nil }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("What did your Watch capture?")
                .font(.system(.title, design: .rounded, weight: .bold))
            Text("Review the last 28 complete days and today’s workouts. Choose which Apple Health categories to share.")
                .foregroundStyle(SignalStyle.muted)
            VStack(alignment: .leading, spacing: 18) {
                Label("Sleep, overnight pulse, HRV, breathing and wrist temperature", systemImage: "moon.stars")
                Label("Optional beat-to-beat series counts", systemImage: "waveform.path.ecg")
                Label("Workout sources, heart rate coverage and linked effort ratings", systemImage: "dumbbell")
                Label("Resting pulse, steps, flights, exercise and physical effort", systemImage: "figure.walk")
            }
            .font(.subheadline)
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(SignalStyle.panel, in: RoundedRectangle(cornerRadius: 20))
            Label("Read only · On this iPhone", systemImage: "lock")
                .font(.headline).foregroundStyle(SignalStyle.green)
            Text("The report stays in memory while this sheet is open. It never writes to Health, updates the widget or changes the scoring formula. You can skip any category.")
                .font(.footnote).foregroundStyle(SignalStyle.muted)
            Button { request += 1 } label: {
                Text(failure == nil ? "Check Apple Health" : "Try again")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(SignalStyle.background)
        }
    }

    @MainActor private func load() async {
        loading = true
        failure = nil
        defer { loading = false }
        do {
            let next = try await CoverageReader().read()
            try Task.checkCancellation()
            report = next
        } catch is CancellationError {
            return
        } catch {
            let previous = report == nil ? "" : " Showing the previous check."
            switch error {
            case CoverageReader.ReadError.locked: failure = "Unlock your iPhone and try again." + previous
            case CoverageReader.ReadError.unavailable: failure = "Apple Health isn’t available on this device."
            default: failure = "Couldn’t complete the Health check. Try again." + previous
            }
        }
    }
}
