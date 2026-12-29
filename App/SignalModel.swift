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
    @Published private(set) var checkIns = CheckIns()
    @Published private(set) var checkInIssue: String?
    @Published private(set) var checkInFirst = UserDefaults.standard.bool(forKey: "checkInFirst")
    @Published private var skippedDay: Date?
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
        loadCheckIns()
        // A skip should last through a same-day relaunch without saving a
        // check-in. The visibility flag already belongs to the local day.
        if checkInFirst, checkInIssue == nil, let saved = snapshot?.currentDay(asOf: .now),
           !saved.hideRecovery, !checkIns.entries.contains(where: { $0.day == saved.day }) {
            skippedDay = saved.day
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
            try JSONEncoder().encode(library).writePrivate(to: Self.hevyURL())
            hevy = library
            // Coalesce a concurrent change. An import cannot refresh the age of a cached Health result.
            await refresh(healthChanged: true)
        } catch {
            notice = error.localizedDescription
        }
    }

    func fileImportFailed(_ error: Error) { notice = error.localizedDescription }

    func waitingForCheckIn(at date: Date) -> Bool {
        let day = Calendar.current.startOfDay(for: date)
        return checkInFirst && skippedDay != day && !checkIns.entries.contains { $0.day == day }
    }

    func setCheckInFirst(_ enabled: Bool) {
        checkInFirst = enabled
        skippedDay = nil
        UserDefaults.standard.set(enabled, forKey: "checkInFirst")
        updateVisibility()
    }

    func skipToday() {
        skippedDay = Calendar.current.startOfDay(for: .now)
        updateVisibility()
    }

    func recordFeeling(_ value: Int) {
        guard !showSampleData, !working, (1...5).contains(value) else { return }
        do {
            // Read before writing. A protected file may have been unavailable at launch.
            var log = try Self.readCheckIns()
            log.record(value, snapshot: snapshot, now: .now, calendar: .current)
            try JSONEncoder().encode(log).writePrivate(to: Self.checkInURL())
            checkIns = log
            checkInIssue = nil
            skippedDay = nil
            updateVisibility()
        } catch {
            checkInIssue = "Couldn’t save your check-in. Unlock your iPhone and try again."
        }
    }

    func deleteCheckIns() {
        do {
            try FileManager.default.removeItem(at: Self.checkInURL())
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            // There is nothing left to remove.
        } catch {
            checkInIssue = "Couldn’t remove check-ins. Please try again."
            return
        }
        checkIns = CheckIns()
        checkInIssue = nil
        skippedDay = nil
        updateVisibility()
    }

    private static func checkInURL() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: true).appendingPathComponent("check-ins-v1.json")
    }

    private static func readCheckIns() throws -> CheckIns {
        do {
            return try JSONDecoder().decode(CheckIns.self, from: Data(contentsOf: checkInURL()))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return CheckIns()
        }
    }

    private func loadCheckIns() {
        do {
            checkIns = try Self.readCheckIns()
            checkInIssue = nil
        } catch {
            checkInIssue = "Couldn’t open saved check-ins. Unlock your iPhone and refresh."
        }
    }

    private func updateVisibility() {
        guard var next = snapshot, next.currentDay(asOf: .now) != nil else { return }
        next.today?.hideRecovery = waitingForCheckIn(at: .now)
        // Changing the display must never advance the last successful Health read.
        saveSnapshot(next)
    }

    private func loadLatest() async {
        working = true
        defer { working = false }
        let now = Date.now
        if checkInIssue != nil { loadCheckIns() }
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
        let today = health.map { readings in
            let missing = readings.failedQueries.first { ["sleep", "HRV", "heart rate"].contains($0) }
            return TodaySignal(day: Calendar.current.startOfDay(for: now), recovery: readings.morning.score,
                        reason: missing.map { "Couldn’t refresh " + $0 } ?? readings.morning.reason,
                        watchMinutes: readings.activity.watchMinutes,
                        recordedMinutes: readings.activity.recordedMinutes,
                        partial: !readings.failedQueries.isEmpty || readings.activity.unplacedExercise,
                        hideRecovery: waitingForCheckIn(at: now))
        }
        let next = SignalSnapshot(trainingUpdatedAt: now, healthUpdatedAt: health == nil ? nil : now,
                                  recovery: health?.recovery, sleepMinutes: health?.sleepMinutes,
                                  sleepDate: health?.sleepDate, training: result.totals, today: today)
        saveSnapshot(next)
    }

    private func saveSnapshot(_ next: SignalSnapshot) {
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
