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
    Shared/Morning.swift Shared/NightSummary.swift Tests/MorningChecks.swift \
    Tests/MorningOracle.swift Tests/NightSummaryChecks.swift \
    Shared/Statistics.swift Shared/Replay.swift App/ReplayExample.swift Tests/ReplayChecks.swift \
    Shared/Reliability.swift Tests/ReliabilityChecks.swift \
    Shared/MorningV2.swift Tests/MorningV2Checks.swift \
    Shared/ActivityDay.swift Tests/ActivityChecks.swift \
    Shared/CheckIns.swift App/ScoreExample.swift Tests/CheckInChecks.swift \
    Tests/CoverageChecks.swift Tests/FlowChecks.swift Tests/IntervalChecks.swift Tests/check.swift -o "$tmp/check"
"$tmp/check"
swiftc -frontend -parse App/ReplayReader.swift App/ReplayView.swift
swiftc -frontend -parse App/WeeklySetsView.swift
for f in App/Info.plist App/LiftSignal.entitlements Widget/Info.plist Widget/LiftSignalWidget.entitlements; do
    plutil -lint "$f"
done
