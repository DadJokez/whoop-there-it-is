#!/bin/bash
# Reproducible compilation check. No device, signing or registration.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/liftsignal-build.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
if ! xcodebuild -jobs 1 -project LiftSignal.xcodeproj -scheme LiftSignal -configuration Debug \
    -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath "$tmp/DerivedData" \
    CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO build >"$tmp/build.log" 2>&1; then
    tail -n 100 "$tmp/build.log"
    exit 1
fi
app="$tmp/DerivedData/Build/Products/Debug-iphoneos/LiftSignal.app"
ext="$app/PlugIns/LiftSignalWidget.appex"
test -f "$app/LiftSignal"
test -f "$ext/LiftSignalWidget"
point="$(/usr/libexec/PlistBuddy -c 'Print :NSExtension:NSExtensionPointIdentifier' "$ext/Info.plist")"
test "$point" = "com.apple.widgetkit-extension"
group="$(/usr/libexec/PlistBuddy -c 'Print :LiftSignalAppGroup' "$app/Info.plist")"
test -n "$group"
test "$group" = "$(/usr/libexec/PlistBuddy -c 'Print :LiftSignalAppGroup' "$ext/Info.plist")"
grep -E 'warning:|BUILD SUCCEEDED' "$tmp/build.log" | tail -n 12 || true
printf 'Unsigned iOS app and embedded WidgetKit extension built. Shared plist group %s\n' "$group"
