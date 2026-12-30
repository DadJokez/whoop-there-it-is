#!/bin/bash
# Run on macOS with Xcode selected. This never opens HealthKit.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/liftsignal-tests.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export CLANG_MODULE_CACHE_PATH="$tmp/modules"
swiftc -j 1 -module-cache-path "$tmp/modules" Shared/Snapshot.swift Shared/RecoveryMath.swift \
    Shared/Training.swift Shared/Coverage.swift Shared/WatchHistory.swift App/CoverageExample.swift \
    Shared/HevyLog.swift Tests/HevyLogChecks.swift \
    Shared/ExerciseMuscles.swift Shared/WeeklySets.swift Tests/WeeklySetsChecks.swift \
    Shared/Morning.swift Tests/MorningChecks.swift \
    Shared/ActivityDay.swift Tests/ActivityChecks.swift \
    Shared/SignalStyle.swift App/TodayView.swift Tests/DayLoadChecks.swift \
    Shared/CardioLoad.swift Shared/CardioStore.swift Tests/CardioChecks.swift \
    Shared/RatedWeek.swift Tests/RatedWeekChecks.swift \
    Shared/CheckIns.swift App/ScoreExample.swift Tests/CheckInChecks.swift \
    Tests/CoverageChecks.swift Tests/FlowChecks.swift Tests/IntervalChecks.swift Tests/check.swift -o "$tmp/check"
"$tmp/check" "$@"
swiftc -frontend -parse App/WeeklySetsView.swift
swiftc -frontend -parse App/CardioReader.swift
for f in App/Info.plist App/LiftSignal.entitlements Widget/Info.plist Widget/LiftSignalWidget.entitlements; do
    plutil -lint "$f"
done
