# whoop-there-it-is

## Lift Signal

Lift Signal is a local SwiftUI app for people who lift and use an Apple Watch. The iPhone dashboard and both WidgetKit sizes show morning recovery, sleep and recorded activity. No subscription, server, analytics or AI service is required.

**Scoring trial** · [Read the formula and worked examples](Docs/Scoring.md) · [Follow the data](Docs/Data-flow.md) · [Check a real device](Docs/Device-check.md)

[Dashboard preview](Docs/Today.png) · [Small and medium widget previews](Docs/Widgets.png) · Synthetic data only

## A day in Lift Signal

- **Morning recovery** compares overnight Watch SDNN and sleeping pulse with your own previous 28 nights. Each needs 14 eligible nights. Fifty is usual. Missing readings get an explanation. Tap for the points, sleep coverage and a comparison with the original score.
- **Daily strain** shows unique minutes of Watch workouts and timed exercise. Open it for every workout, other recorders, pulse coverage, steps and flights. A linked whole-session Fitness rating stays visible even when pulse is sparse. Reported effort × active minutes is a separate estimate. There is no target to chase.
- **Morning check-in** is an optional 1–5 rating of how you felt on waking. The comparison uses only dates with both scores. In Settings, enable **Check in before seeing recovery** to reduce the influence of seeing a score first. You can skip, edit today's feeling or delete all check-ins.
- **Training · Last 7 days** retains lifting and rowing, the last lift and optional imported Hevy totals. **Settings** holds access, sample mode and CSV import.

Select **Try sample data** before connecting Health, or use **Settings → Show sample data**. Synthetic examples never replace a real widget reading. These calculations are experimental personal trends. No assessment of muscle recovery or instruction to exercise is implied.

## Inspect coverage

Open **28-day data coverage** on the dashboard, then **Check Apple Health**. This asks for read access only. For a synthetic walkthrough, turn on **Show sample data** before opening the sheet. You can run the audit without connecting the separate dashboard refresh. Each report lives in memory only. Close the sheet to discard it.

- **Sleep** shows the 28 completed local wake dates through yesterday. Open **Sleep sources and gaps** for record end dates and missing windows. A failed read hides the timeline. Nightly details show duration, 15-minute pulse coverage and separate SDNN and RMSSD sample counts. A day of padding captures the first night. An overnight episode ending today enters the history tomorrow.
- **Workouts** inventories records from all writers, including Hevy, and lists today's workouts separately. After a rating edit, refresh the sheet. If several ratings are linked to one session, the app shows Health's preferred rating or flags a conflict. Estimates stay separate. Expand **Pulse** for the Watch, accessory and shared minute counts. The historical total counts records through yesterday, including possible duplicates flagged for review. No strain score is derived from these counts.
- **Daily** shows days with a Watch record for resting pulse, steps, flights, exercise and estimated metabolic effort. Visibility is different from quantity. Missing samples can reflect access, recording or sync gaps.

See [device checks and limitations](Docs/Device-check.md), [research](Docs/Watch-research.md) and [methods](Docs/Watch-methods.md). The original handoff and sandbox describe earlier proposals. Automated reps, load inference and individual muscle recovery are outside scope.

## Run on an iPhone

1. Open **LiftSignal.xcodeproj** on the Mac in Xcode. The project is included. XcodeGen is only needed to regenerate it after editing `project.yml`.
2. In **Signing & Capabilities**, select your development team for **LiftSignal** and **LiftSignalWidget**. Both targets use the same App Group. If Xcode cannot register `group.co.lindmark.liftsignal` on your team, choose a unique identifier and update `LIFT_SIGNAL_APP_GROUP` for both targets. The widget bundle identifier must start with the app bundle identifier followed by a period.
3. Connect and unlock your iPhone, allow pairing if prompted, and select it as the run destination. Press **⌘R**. Follow the phone’s Developer Mode prompt if shown. A free Personal Team installation can expire after seven days.
4. Open **Lift Signal** once and tap **Connect Apple Health**. Allow the readings you want to display. Open **Health → profile → Apps and Services → Lift Signal** to change permissions later.
5. Touch and hold the Home Screen, select **Edit → Add Widget**, and find **Lift Signal**. Choose medium for a side-by-side view. Open the companion app and tap refresh if the widget is still waiting for data.

The app targets iOS 17 and later. Background updates use HealthKit observer queries. The phone may delay refreshes while locked, and iOS schedules widget updates. Both sizes show when Health was checked and expire today's summary at the next local day. A stale file cannot supply today's numbers. Opening the app refreshes its readings.

## Optional Hevy import

Hevy workouts shared to Apple Health are sufficient for the coverage check and a linked session effort on **Last lift**. A CSV is optional for set and volume details on the dashboard. A CSV-only entry has no Health effort link.

In Hevy, go to **Profile → Settings → Export & Import Data → Export Data → Export Workouts**. Save the CSV to Files, then tap **Settings → Import Hevy workout CSV** in Lift Signal. Import a fresh export to update sets and volume. An import replaces the previous export, and Settings shows its date. The app reads the CSV locally with no Hevy credentials.

The private, backup-excluded log keeps exercise names, sets, reps, recorded load and optional set effort (RPE). Missing effort stays blank. The import notice counts nonempty RPE cells that are unreadable or outside 1–10. If a set index is absent, sets keep their zero-based order within the exercise. Warm-ups stay in the detail and are excluded from working totals. Unknown types count as work. The widget keeps its existing summary fields only.

Older imports retain their totals and show **Re-import for exercise detail**. A successful import replaces the previous library. The app never requires a Hevy account connection.

**Training → Sets by muscle** shows the seven local dates through today for completed, imported workouts. If Health has a more recent strength workout, the table is labeled out of date and shows the week ending on the newest imported workout. The four-week mean is available only when the import spans the four preceding seven-day blocks. A CSV cannot establish that every session was logged.

The built-in title map is an estimate. Each counted set credits its primary muscle 1 and secondary muscles ½ each. Choose a muscle for an unassigned exercise or replace a default mapping locally. A manual choice credits only that muscle. Warm-ups add nothing. Treating dropsets as extensions and classifying failure or RPE ≥ 7 as close are provisional display rules. Missing effort is unrated. These estimates stay separate from the existing Hevy totals, automatic scores and widget.

## How the metrics work

Tap **Morning recovery** after refreshing for the overnight inputs, eligible history and point contributions. The dashboard and the separate audit share source checks, sleep grouping and effort selection. The audit never updates the score or widget. Linked effort stays optional and has no effect on recovery.

| Metric | Calculation |
| --- | --- |
| Morning recovery | Two equal, capped contributions centered at 50. Compare overnight log SDNN and inverted sleeping pulse with separate robust baselines. [All eligibility rules and constants](Docs/Scoring.md) are in the source. |
| Daily strain | Merge Watch workout intervals and timed Watch exercise. Label extra third-party time separately. Keep effort-minutes, steps, flights and pulse in their own units. |
| Original comparison | openFitness’s 60/40 HRV and resting-heart-rate formula, using the 21 preceding days. Each signal needs at least 14 comparable readings. HRV uses overnight medians when there is enough history, and uses daily medians with a daily baseline otherwise. Only Watch-attributed readings enter this comparison. Small minimum standard deviations prevent nearly constant values from producing extreme scores. |
| Sleep | Time asleep in the longest sleep session ending today, with overlapping sleep segments counted once and awake time removed. Shorter episodes appear separately in the coverage report. |
| Lifting | Today and the six previous calendar days of Apple Health strength workouts and Hevy sessions. Matching Health and Hevy records count as one lift. |
| Sets and volume | Only imported Hevy sessions contribute sets and volume. Work sets exclude warm-ups and include bodyweight sets with reps. Volume sums recorded positive external weight times reps and is displayed in pounds. The dashboard displays how many sessions are covered by the import. |
| Rowing | Minutes from rowing workouts recorded in Apple Health. A resistance exercise such as a cable row still counts as lifting. |

Recovery is a personal wellness estimate. Lifting volume is a training-log total and doesn't measure proximity to failure or compare effort across exercises. Health data and imported Hevy logs stay on the phone. The app shares the latest display summary locally with its widget.

## Optional discussion with AI

The app never contacts an AI service. If desired, ask ChatGPT or another assistant a question using only facts you are comfortable sharing. For example, “I had a hard strength workout rated 8/10, with moderate pulse and long rests. Explain what these signals can and cannot tell me. Separate observations from assumptions.” Leave out identifiers. [Health in ChatGPT](https://help.openai.com/en/articles/20001036-health-in-chatgpt) is a separate optional connection for eligible accounts. It does not receive this app’s internal scores automatically.

## Attribution and verification

The original recovery formula is adapted from the public [openFitness score documentation](https://github.com/aninda-ghosh/openFitness#score-formulas). Lift Signal uses its own SwiftUI interface, HealthKit queries, and lifting calculations.

The scoring trial and embedded widget passed a generic iOS build and a signed update installed on a physical iPhone. The earlier data-flow build launched on that phone and its extension process started. The [device trial](Docs/Device-check.md) confirmed Ultra 3 sleep and Hevy records. An edited Hevy rating matched Fitness in both views, and a mixed Watch and AirPods workout reconciled after subtracting shared intervals. Widget expiry passed software checks. Physical Home Screen rollover and overnight delivery remain unverified. The app's **Show sample data** toggle previews the dashboard without sending sample data to the widget.

Run the checks on a Mac with Xcode 27 or later for the new availability-guarded HealthKit APIs. The deployment target remains iOS 17.

```sh
bash Scripts/check.sh
bash Scripts/sandbox.sh
bash Scripts/build-ios.sh
```

All scoring and explanations run locally. There is no network service, advertising SDK, AI dependency or paid feature. This is an unpublished prototype. Choose a license and verify notices before distributing the source.
