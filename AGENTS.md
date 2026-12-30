# Lift Signal development

Open `Lift-Signal-Handoff.md` first. The user wants a private iPhone widget for someone who mostly lifts and occasionally rows. Start with the planning session described in the handoff. The source here is an unsigned prototype. Proposed calculations are experiments.

- Keep the existing app working. The primary scores must be possible from Apple Watch Ultra sensors alone. Route source-ambiguous readings, imported Hevy logs and subjective ratings away from the automatic path. Explain uncertainty and data gaps.
- Work on the requested milestone. If the user simply says to start, discuss the design choices first. Keep v1 behavior until its replacement is tested. Do not infer that all later experiments have been approved.
- Keep personal health data on device. Use synthetic fixtures, no health values or persistent device identifiers in logs, no external analytics, account or backend. Keep device trials separate from software checks. Avoid clinical and safety claims.
- Use SwiftUI, HealthKit and WidgetKit. Keep query adapters separate from deterministic Swift calculations. Use availability checks for newer iOS types. Keep project.yml and the checked-in project consistent. Regenerate using xcodegen generate when the target structure changes. Check for accidental signing changes.
- Run bash Scripts/check.sh and bash Scripts/build-ios.sh from this folder on macOS. Update the checks for new source files. Run the design sandbox separately with `bash Scripts/sandbox.sh`. Report what passed, what could not be tested and any changes to product assumptions.
- Keep the documentation current. Source provenance, measurement limitations, missing-data behavior, privacy and duplicate handling are acceptance criteria. Private device data, signing materials and build caches stay out of source control.

## Build, review and merge loop

Rob delegates the routine build, review, fix and merge loop to Codex and Claude. Work through #2 in dependency order. The existing v1 trial in #1 is the approved baseline described in `CLAUDE.md` §2. A fresh Claude review is still required.

- One issue per pull request, branched from an up-to-date `main`, using the pull request template with `Closes #<issue>`.
- Before pushing, run `bash Scripts/check.sh` and `bash Scripts/build-ios.sh`. For review tooling also run `python3 -B -m unittest discover -s .github/scripts`.
- Stay with each PR through CI and Claude's review. Read the actual review for the current head. Fix failed checks and technical blockers on the same branch, add regression coverage, push and repeat without waiting for a prompt. For a disputed finding give evidence and request a fresh review. Do not keep retrying an unchanged rejection.
- Resolve small, reversible implementation choices within the written scope. Document the choice, trade-off and tests in the PR for independent review. Prefer the written spec over a deviation. Escalate only decisions reserved in `CLAUDE.md` §7. Move on to independent work while a real hold is open.
- If a review failed to start or finish, check the run and dispatch the trusted workflow from main with `gh workflow run claude-code-review.yml --ref main -f pr=<n>`. A former bot-only hold can be re-evaluated this way. Never change the review labels yourself. Never edit an issue's spec. Change review rules only when explicitly asked by Rob, in a separate rules-only PR.
- Before merging, check the live PR and every linked issue for holds. Require a clean merge into main, green `core-checks` and `Claude verdict` and the latest workflow bot's exact PASS for the current commit. Never merge with a check missing, pending or red. Never use `--admin`. Use `gh pr merge <n> --squash --match-head-commit <sha>`. Retarget dependent PRs and check they stayed open before deleting a merged branch. Retest each child against main and require a fresh review before landing it.
- A criterion that needs a physical iPhone or Watch goes under "Device checks still needed". Do not claim it.
- If a contradiction changes the product or makes an acceptance criterion impossible, document it on the issue and continue independent work.
- If the gate is still broken 30 minutes after `core-checks` passes, merge nothing. Stack work on the prerequisite branch and open the PR against it.
- When you stop, comment on #2 with what merged, what is open and why.
