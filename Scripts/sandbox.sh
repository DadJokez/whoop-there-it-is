#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/liftsignal-design.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
swift -module-cache-path "$tmp/modules" Experiments/ScoreSandbox.swift
swift -module-cache-path "$tmp/modules" Experiments/DayComparison.swift
swiftc -j 1 -module-cache-path "$tmp/modules" Shared/Snapshot.swift Shared/RecoveryMath.swift \
    Experiments/MorningComparison.swift -o "$tmp/morning"
"$tmp/morning"
