# Checking coverage on a real iPhone

Use the iPhone paired with the Watch. No raw Health export, API key or Hevy CSV is needed. Keep any real readings and screenshots out of the repository.

## Optional beat-to-beat probe

Open 28-day data coverage and run Check Apple Health. Allow the optional heartbeat series category to test coverage. Under During sleep, read the Beat-to-beat series summary. Expand Nightly details to inspect the two counts. Report only the summary percentage on [issue #7](https://github.com/DadJokez/whoop-there-it-is/issues/7). If there are no visible samples, report that wording instead. Do not post screenshots or individual readings.

Verify the rest of the audit still works with heartbeat access off. Close and reopen the sheet to check that the report is gone. This check counts series envelopes during main sleep and never opens individual beats.

## Scoring trial

The scoring update built for iOS. Both development signatures, embedded profiles and the shared App Group were verified. The signed update installed in place. The following hardware checks are separate from the earlier data-flow trial and the synthetic results.

1. With the iPhone unlocked, open Lift Signal. Use **Settings → Review Health access** if the new signals have not been requested. Accept only the read categories you want. Refresh the dashboard. Check that the timestamp advances.
2. Open **Morning recovery**. Check overnight HRV count and spread, recorded sleep, occupied quarter hours and qualifying nights. If either signal is short of 14 of the last 28, expect an explanation. A daytime HRV sample should not change this reading. A late sleep correction may. **Compare the original score** can still change after daytime readings.
3. Inspect **Daily strain** on a lifting day and a non-workout day. Check the workout recorder, pauses, timed exercise, other-source minutes and visible steps. Verify an existing edited Fitness rating appears once on that session. An Apple estimate alone never produces effort-minutes. Check for a missing aggregate total if a session is unrated, overlaps or crosses midnight.
4. Optionally choose **Settings → Check in before seeing recovery**. Check both widgets after a reload. Use **Skip today** to reveal the score without a record, or rate your own morning once. Review the counts. No test answer is needed on a personal device.
5. Compare the small and medium widgets across midnight, a locked refresh and a delayed sync. Verify the last check time and review battery impact over multiple days. A successful install does not establish any of these behaviors.

The [dashboard](Today.png) and [widget](Widgets.png) previews use synthetic SwiftUI renders on the Mac. The previews cannot verify iPhone layout or live Health data. Software tests cover the timing and source arithmetic, score calculation, old snapshots, check-in edits and backup exclusion. A multiweek [prospective comparison](Scoring.md#personal-validation) remains a separate test.

## Earlier data-flow trial

### Build and launch checks

- A free Xcode Personal Team issued device profiles for the app and widget. Both signatures and the shared group were verified. The signed app launched on a physical iPhone and the embedded extension process started. Home Screen widget freshness still needs a separate check.
- The first device trial confirmed visible Ultra 3 sleep records and Hevy workouts. Editing a Fitness rating exposed two values on one workout in the original audit. On the updated build, the same session appeared once with just the edited rating. See the results below.
- For a fresh install, enable Developer Mode if prompted. If iOS blocks first launch, check **Settings → General → VPN & Device Management** for the developer profile belonging to your own signing account. With the free team, repeat provisioning after seven days. Check that both managed profiles include the same App Group if signing fails.
- Keep the phone unlocked for the first Health request. The cable can be removed after installation. The app reads Health locally.

### Device trial results

**The edited rating passed on a physical iPhone.** In iPhone Mirroring, the workout in Apple Fitness matched the Hevy entry in Lift Signal by recorder, date, time and duration. Only the preferred value appeared. The original rating stayed out of the UI after switching apps, refreshing, opening and closing sample mode, dismissing a check during loading and running a new check. The test left sample mode off. It did not write to Fitness or Health. One matched edit does not establish how HealthKit resolves every possible conflict.

**Other checks that passed on the phone.** The dashboard explanation added up after rounding. The three coverage tabs worked. The effort explanation, estimates, overnight metrics, source lists and nightly details expanded. An estimate stayed behind its own disclosure when a workout also had a rating. The report kept its place on returning from Fitness. A canceled check could be reopened without a stuck spinner or stale sample results.

### Follow-up data-flow trial

The signed app was updated in place. The trial used read-only views in iPhone Mirroring. No raw Health export, screenshots, personal values or device identifiers were saved in the project.

| Check | Result | Limit |
| --- | --- | --- |
| Heart rate during a Hevy lift | Watch and AirPods source categories were visible in the same workout. Taking the union of the intervals accounted for the full active window. The old Watch-only count was a subset. The new display identifies shared intervals and shows a separate zone duration when provided. | An occupied interval can contain a single observation. The check cannot reproduce Apple's internal source selection or infer missing seconds. |
| Effort after editing in Fitness | Last lift and the current workout showed the same single preferred rating after reopening and rechecking. The historical subtotal was explicitly through yesterday. | Exact links come from Health. One device trial cannot guarantee the preference for every edit. The coverage sheet is a point-in-time report. Refresh it after changes. |
| Recovery inputs | The daily HRV indicator and check time were visible. The explanation showed insufficient qualifying overnight history. Each visible Watch sleep window in the audit had multiple SDNN observations. | A daily comparison can change. The overnight eligibility threshold is unchanged and unvalidated. |
| Sleep dates | Raw record ends on dates without a wake window were either absent or accounted for on the next wake date, including a shorter episode. Watch pulse alone never created sleep. | Missing visible records cannot establish why the gap occurred or whether the Watch was worn. |
| Rollover and failures | Mac tests hid stale training for both sizes and suppressed the calendar for a failed sleep query. | Physical midnight delivery, restricted access and locked-phone behavior still require a device trial. |

See the [data-flow rules](Data-flow.md) for the calculation boundaries and what the app keeps on device.

### Software checks

- Run the three scripts in the [README](../README.md). The deterministic checks include all 90 ordered edits between different whole-number ratings, conflicting and missing ratings, pauses, duplicate sources, source isolation, CSV parsing, two sleep episodes on one wake date, old snapshot decoding, time shifts and stale data.
- The reference test compares 512 repeatable workout cases to an independent second-by-second count. Another 36 date cases exercise six time zones, including a half-hour daylight saving shift. These tests validate the app's arithmetic given known inputs.
- A standalone Mac test used unsaved HealthKit objects to exercise the shared adapter. It checked stage classification, unit conversion, manual and non-wrist filtering, Apple Watch and headphone attribution, and pause and resume events. It used macOS availability guards and never opened a Health store. Only the iPhone trial exercised real effort relationships and zone summaries.
- Separate offscreen Mac SwiftUI checks covered 75 coverage views across five widths, three tabs and five states. Ten widget renders covered both sizes with empty, current, daily-HRV, previous-day and eight-day-old fixtures. A temporary in-memory refresh test simulated failed reads before and after success, changes arriving during a refresh, and a deleted effort. These checks bypass Apple's actual HealthKit and WidgetKit delivery.
- The device trial left sample mode off. No permissions, workout ratings, accessibility settings or Home Screen layouts were changed by these checks. Battery impact, overnight sync, a live CSV import, physical widget placement and older OS versions remain untested.

## Daily strain comparison

Run `bash Scripts/check.sh --render-day-load` on a Mac to regenerate the [synthetic dashboard](Today.png) and inspect the additional states under `work/day-load/`. The normal check command renders in memory. It covers 320, 350, 360, 375, 390, 402, 430 and 440 points, including an accessibility layout, all three rows, minutes alone, missing intensity anchor, partial coverage and overlaps.

On an iPhone, use VoiceOver to check that each reading announces its own unit and that the detail sheet opens. Compare the effort rating with Fitness after an edit. Check the weekly rating counts, an incomplete pulse timeline and a session crossing midnight. Confirm that exercise history refresh time is acceptable, weekly muscle sets remain under Training and widgets retain their prior contents.

## One short test for each workflow

1. Open **28-day data coverage** with sample mode on. Check that the example shows 25 recorded nights, 14 workout records and four ratings across five Hevy sessions. The newest example lift shows one preferred rating of 8/10. Expand **Estimated effort** to see a separate estimate of 6/10. Close the sheet and turn off sample mode.
2. Open the sheet again and choose **Check Apple Health**. Grant only the desired read categories. Confirm the dates end yesterday. In **Sleep**, inspect **Sleep sources and gaps** and the pulse and HRV rows. Note whether the expected Watch model appears. Daily wear does not guarantee two HRV readings per night.
3. In **Workouts**, locate one completed Hevy workout already synced to Health. Check the date, time and recorder. On iOS 18 or later with compatible Watch software, open **Fitness → Sessions → that workout → Effort**. If available, enter an honest 1–10 whole-session rating or inspect an existing one. After sync, refresh the coverage sheet. The same record should show the rating, with no new workout. For a latest Health lift, confirm the dashboard agrees after its own refresh. A session from today is above the previous 28 days. Do not start a second recorder.
4. Check an Apple-recorded row or other cardio workout. Estimated effort should stay separately labeled. Verify yoga and flexibility retain the recorded type. Compare the duration with any recorded pauses. Check overlap warnings if two apps wrote the same workout.
5. Compare **Daily** with visible Watch records in Health. Tap a row to see other source categories. Check that a gap cannot be mistaken for a recommendation to exercise.
6. Verify changing permissions, limited history, locked-phone refresh, overnight sync and widget freshness on hardware. Check the app and widget sign with the same App Group. The coverage sheet never publishes its data to the widget.

## How to interpret a discrepancy

- Apple [documents editing effort in Fitness](https://support.apple.com/guide/watch/apdd16e8761a/watchos). [Hevy documents Health sync](https://help.hevyapp.com/hc/en-us/articles/36957445562775-Hevy-Not-Syncing-to-Apple-Health-Step-by-Step-Troubleshooting-Guide). Specific third-party sessions still need device verification. Check the correct workout, sync, read permissions for both effort types and OS support before treating an absent link as an unrated workout.
- The app requests [HealthKit relationships](https://developer.apple.com/documentation/updates/healthkit) by workout, matches the workout UUID in memory and uses only whole-workout relationships. A link does not independently verify who entered it. The Hevy subtotal uses the recorder name. CSV ratings, estimated scores and nearby unlinked values cannot fill a missing rating.
- Equal ratings count once. When several different ratings are linked, the app asks HealthKit for its [most relevant sample](https://developer.apple.com/documentation/healthkit/hkworkouteffortrelationshipqueryoptions/mostrelevant). Only a single matching reported value qualifies. This preference does not guarantee edit order. If the result is ambiguous, the app flags a conflict and leaves the workout out of the rated subtotal. The workout still counts as a record.
- The audit uses Watch metadata, including the Ultra 3 model code from Xcode's device profile. Manual and conflicting sources are separated. Other Watch models can contribute. A writer label does not prove which physical sensor supplied a sample. Mixed Watches, incomplete metadata and external sensors need review before a Watch-specific score.
- For sleep, overlapping asleep periods count once. Known awake periods are excluded. The longest episode ending each day supplies overnight comparisons. Shorter episodes appear separately. The reader groups breaks up to 75 minutes. An isolated nap can count. HRV is counted only when contained inside asleep time. Temperature can span a whole night. Sample counts and occupied bins measure availability, never accuracy. RMSSD is queried on iOS 27 or later when available.
- Workout coverage uses minute bins aligned to the session, excluding known paused time. A partial bin counts if there is active time. A single pulse sample marks a bin present. Grouped samples contribute individual observation times. Manual entries are excluded. The report separates Watch and other sources and counts each shared interval once. Distinct overlapping workouts are shown to expose duplicate recording. They do not generate extra strain points.
- HealthKit can hide records for privacy. Empty results cannot distinguish denied access from absent data. Refresh after unlocking or after a delayed sync. If a check fails, verify the displayed timestamp.

**Feedback can stay anonymous.** Useful details are iOS and watchOS versions, which source labels appeared, whether ratings matched in Fitness, and any unexplained gaps. No dates, precise vitals or device IDs are necessary.

## Replay history

- Turn on sample data. Open Settings → Replay history. Switch among 90, 180 and 365 completed wake dates and verify the synthetic label, aggregates, and explanations. The current day and the 60 dates of baseline padding stay outside the report.
- Turn sample mode off. Run 180 days on an unlocked iPhone after granting read access. Time the run from tapping Run replay to the aggregates appearing. Record elapsed seconds and pass/fail against the under-60-second target only. Leave health measurements, device identifiers and screenshots out of the record.
- Cancel during the pulse batches, restart, send the app to the background and return. Verify the spinner clears and no partial or previous results appear. Dismiss and reopen. A new run is required. Verify no widget, App Group or report file changes from replay.
- Try limited history and missing permissions. No sleep is separate from recorded sleep with no visible SDNN. Gaps break day-to-day pairs. Constant or insufficient data leaves correlations blank. This hindsight calculation can include late syncs unavailable on the original morning.
