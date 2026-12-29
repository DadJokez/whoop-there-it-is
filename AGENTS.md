# Lift Signal development

Open `Lift-Signal-Handoff.md` first. The user wants a private iPhone widget for someone who mostly lifts and occasionally rows. Start with the planning session described in the handoff. The source here is an unsigned prototype. Proposed calculations are experiments.

- Keep the existing app working. The primary scores must be possible from Apple Watch Ultra sensors alone. Route source-ambiguous readings, imported Hevy logs and subjective ratings away from the automatic path. Explain uncertainty and data gaps.
- Work on the requested milestone. If the user simply says to start, discuss the design choices first. Keep v1 behavior until its replacement is tested. Do not infer that all later experiments have been approved.
- Keep personal health data on device. Use synthetic fixtures, no health values or persistent device identifiers in logs, no external analytics, account or backend. Keep device trials separate from software checks. Avoid clinical and safety claims.
- Use SwiftUI, HealthKit and WidgetKit. Keep query adapters separate from deterministic Swift calculations. Use availability checks for newer iOS types. Keep project.yml and the checked-in project consistent. Regenerate using xcodegen generate when the target structure changes. Check for accidental signing changes.
- Run bash Scripts/check.sh and bash Scripts/build-ios.sh from this folder on macOS. Update the checks for new source files. Run the design sandbox separately with `bash Scripts/sandbox.sh`. Report what passed, what could not be tested and any changes to product assumptions.
- Keep the documentation current. Source provenance, measurement limitations, missing-data behavior, privacy and duplicate handling are acceptance criteria. Private device data, signing materials and build caches stay out of source control.

## Build, review and merge loop

The issues linked from #2 are approved specs. No planning session is needed for them. Build them in the order #2 gives.

- One issue per pull request, branched from an up-to-date `main`, using the pull request template with `Closes #<issue>`.
- Before pushing, run `bash Scripts/check.sh` and `bash Scripts/build-ios.sh`.
- Every push is reviewed automatically against `CLAUDE.md` once `core-checks` passes. If the review requests changes, fix them on the same branch and push again. If you think a finding is wrong, say why in a comment on the pull request and stop work on it. Do not argue by re-pushing.
- Rob has delegated merging. You may merge your own pull request when, and only when, both `core-checks` and `Claude verdict` are green on its current head commit: `gh pr merge <n> --squash --delete-branch`. Never use `--admin`. Never merge with a check missing, pending or red.
- Never add or remove the labels `review-passed`, `needs-codex` or `needs-rob`. Never change `.github/**`, `CLAUDE.md` or this file, and never edit an issue's spec.
- `needs-rob` on an issue or pull request means Rob decides. Leave it open and move to the next issue that does not depend on it.
- A criterion that needs a physical iPhone or Watch goes under "Device checks still needed". Do not claim it.
- If a spec is wrong or unclear, comment on the issue and move on.
- If the gate itself is broken (no `Claude verdict` 30 minutes after `core-checks` passes), merge nothing. Build the next issue on a branch stacked on the previous one and open its pull request against that branch.
- When you stop, comment on #2 with what merged, what is open and why.
