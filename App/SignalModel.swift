import Foundation
import SwiftUI
import WidgetKit

@MainActor
final class SignalModel: ObservableObject {
    @Published private(set) var snapshot = SnapshotStore.load()
    @Published private(set) var working = false
    @Published private(set) var lastLiftRecord: WorkoutRecord?
    @Published private(set) var healthRequested = UserDefaults.standard.bool(forKey: "healthRequested")
    @Published private(set) var notice: String?
    @Published var importPresented = false
    @Published var showSampleData = false

    private let health = HealthReader()
    private var hevy: HevyLibrary?
    private(set) var currentHealth: HealthReader.Readings?
    private var refreshTask: Task<Void, Never>?
    private var waitingForHealthChange = false

    struct HevyLibrary: Codable {
        let sessions: [HevySession]
        let importedAt: Date
    }

    init() {
        if let url = try? Self.hevyURL(), let data = try? Data(contentsOf: url) {
            hevy = try? JSONDecoder().decode(HevyLibrary.self, from: data)
        }
    }

    func start() {
        guard healthRequested else { return }
        health.observeChanges { [weak self] in await self?.refresh(healthChanged: true) }
    }

    func connect() async {
        guard health.available else {
            notice = "Apple Health is unavailable on this device."
            return
        }
        do {
            try await health.requestAccess()
            healthRequested = true
            UserDefaults.standard.set(true, forKey: "healthRequested")
            start()
            await refresh()
        } catch {
            notice = "Apple Health access couldn’t be requested. You can try again."
        }
    }

    func refresh(healthChanged: Bool = false) async {
        if let refreshTask {
            waitingForHealthChange = waitingForHealthChange || healthChanged
            await refreshTask.value
            return
        }
        let task = Task { @MainActor in
            repeat {
                waitingForHealthChange = false
                await loadLatest()
            } while waitingForHealthChange
            refreshTask = nil
        }
        refreshTask = task
        await task.value
    }

    func importHevy(_ url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let sessions = try await Task.detached(priority: .userInitiated) {
                try HevyCSV.decode(Data(contentsOf: url))
            }.value
            let library = HevyLibrary(sessions: sessions, importedAt: .now)
            try JSONEncoder().encode(library).write(to: Self.hevyURL(), options: [.atomic, .completeFileProtection])
            hevy = library
            // Coalesce a concurrent change. An import cannot refresh the age of a cached Health result.
            await refresh(healthChanged: true)
        } catch {
            notice = error.localizedDescription
        }
    }

    func fileImportFailed(_ error: Error) { notice = error.localizedDescription }

    private func loadLatest() async {
        working = true
        defer { working = false }
        let now = Date.now
        if healthRequested {
            do {
                guard health.available else { throw CocoaError(.fileReadUnknown) }
                let health = try await health.read(now: now, calendar: .current)
                currentHealth = health
                notice = health.failedQueries.isEmpty ? nil
                    : "Couldn’t read " + health.failedQueries.joined(separator: ", ") + ". Refresh to retry."
                publish(health: health, now: now)
            } catch {
                currentHealth = nil
                lastLiftRecord = nil
                notice = snapshot == nil ? "Apple Health couldn’t refresh. Unlock your iPhone and retry."
                    : "Apple Health couldn’t refresh. Showing saved data where available."
                // No cache rewrite, timestamp advance or widget reload on failure.
            }
        } else if hevy != nil {
            publish(health: nil, now: now)
        }
    }

    private func publish(health: HealthReader.Readings?, now: Date) {
        let result = TrainingMath.rollup(lifts: health?.lifts, rowing: health?.rowing,
                                         hevy: hevy?.sessions ?? [], importDate: hevy?.importedAt,
                                         now: now, calendar: .current)
        lastLiftRecord = result.lastRecord
        let next = SignalSnapshot(trainingUpdatedAt: now, healthUpdatedAt: health == nil ? nil : now,
                                  recovery: health?.recovery, sleepMinutes: health?.sleepMinutes,
                                  sleepDate: health?.sleepDate, training: result.totals)
        snapshot = next
        do {
            try SnapshotStore.save(next)
            WidgetCenter.shared.reloadTimelines(ofKind: SignalSnapshot.widgetKind)
        } catch {
            notice = "The app refreshed, but the widget couldn’t read its shared data. Check App Groups signing in Xcode."
        }
    }

    private static func hevyURL() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: true).appendingPathComponent("hevy-summary-v1.json")
    }
}

@MainActor
final class SignalAppDelegate: NSObject, UIApplicationDelegate {
    let model = SignalModel()

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        model.start()
        return true
    }
}
