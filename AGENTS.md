# Lift Signal development

Open `Lift-Signal-Handoff.md` first. The user wants a private iPhone widget for someone who mostly lifts and occasionally rows. Start with the planning session described in the handoff. The source here is an unsigned prototype. Proposed calculations are experiments.

- Keep the existing app working. The primary scores must be possible from Apple Watch Ultra sensors alone. Route source-ambiguous readings, imported Hevy logs and subjective ratings away from the automatic path. Explain uncertainty and data gaps.
- Work on the requested milestone. If the user simply says to start, discuss the design choices first. Keep v1 behavior until its replacement is tested. Do not infer that all later experiments have been approved.
- Keep personal health data on device. Use synthetic fixtures, no health values or persistent device identifiers in logs, no external analytics, account or backend. Keep device trials separate from software checks. Avoid clinical and safety claims.
- Use SwiftUI, HealthKit and WidgetKit. Keep query adapters separate from deterministic Swift calculations. Use availability checks for newer iOS types. Keep project.yml and the checked-in project consistent. Regenerate using xcodegen generate when the target structure changes. Check for accidental signing changes.
- Run bash Scripts/check.sh and bash Scripts/build-ios.sh from this folder on macOS. Update the checks for new source files. Run the design sandbox separately with `bash Scripts/sandbox.sh`. Report what passed, what could not be tested and any changes to product assumptions.
- Keep the documentation current. Source provenance, measurement limitations, missing-data behavior, privacy and duplicate handling are acceptance criteria. Private device data, signing materials and build caches stay out of source control.
