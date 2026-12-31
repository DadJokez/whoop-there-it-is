# Lift Signal data flow

The [scoring trial](Scoring.md) shares source selection, sleep windows and effort preferences with the read-only coverage report. The original 21-day formula remains available for comparison.

## What happens when you refresh

| Path | Input and handling | Output |
| --- | --- | --- |
| Dashboard | HealthKit reads Watch sleep, SDNN, sleeping and workout pulse, resting heart rate, exercise, steps, flights and completed workouts. It requests linked effort on supported systems. The iPhone checks on launch, foreground entry, a significant clock change or a manual refresh. Observer updates are best effort. | The app calculates morning recovery, unique activity time and separate rated effort alongside the older recovery and training summaries. The preferred effort stays in memory on the matching Health workout. |
| 28-day check | An explicit, read-only request inventories 28 completed local dates through yesterday, with an extra day for the first night. Completed workouts starting today appear separately. The check shares the dashboard’s source, sleep and rating rules. | Counts, sources, gaps and workout details stay in the open sheet. Close to discard. Refresh the sheet after editing a workout in Fitness. It never publishes its report to the widget. |
| Optional Hevy file | A user-selected CSV provides session summaries, working sets and external volume. A fresh file replaces the previous import. | The private summary stays on the phone. The import can enrich training totals. It cannot supply a missing Health effort or alter recovery. |
| Optional check-in | A 1–5 feeling and the two available scores at response time are saved to private app storage. One entry per local day is retained, up to 1,095. The 28-date filter applies only to the recent view. | Show matched dates, editing and deletion. The widget receives the display preference but no answer. |
| Widget | The app writes a compact summary atomically to the local App Group after a refresh. The widget reads that file. | The two sizes use the same date gates as the dashboard. A separate midnight entry expires the prior day and rolling week. iOS controls delivery timing. |

## Resolving conflicting records

**Who saved it and who measured it.** A workout can be saved by Hevy while its pulse comes from more than one device. The [generating device](https://developer.apple.com/documentation/healthkit/hkobject/device) and the [device that saved a record](https://developer.apple.com/documentation/healthkit/hksourcerevision/producttype) answer different questions. Device model, hardware family, maker, location and manual-entry flags help separate sources. A name hint may identify headphones. The code discards names after classification. Apple-derived Watch records can use Watch product metadata in the absence of conflicting device information. A third-party Watch writer alone is insufficient. Multiple Watches can contribute. A model label does not authenticate an individual sensor.

**Heart rate.** [Apple documents multiple pulse streams during a workout](https://support.apple.com/guide/airpods/track-heart-rate-workouts-airpods-pro-3-dev1b40fb47d/27/web/27). The source drawer shows visible minute intervals by source, plus how many were shared. For example, ten Watch intervals and seven headphone intervals with two shared give fifteen unique intervals. The app counts each minute with a reading once. The Watch subset stays separate. It never uses an accessory reading as a Watch sample.

- Intervals start at workout start and exclude recorded pauses. A partly active interval is eligible. At adjacent boundaries a reading belongs to the later interval. A series contributes its [individual timestamps](https://developer.apple.com/documentation/healthkit/hkquantityseriessamplequerydescriptor). Expanding a single reading across its duration would invent coverage.
- A minute with one visible reading says nothing about the other seconds, the workout’s intensity or the accuracy of a sensor. A [HealthKit zone total](https://developer.apple.com/documentation/healthkit/hkworkoutzonegroup), where available, is a different measure. The displayed total rounds the sum of the zone durations. It may differ from summing rounded labels in Fitness.
- The audit keeps overlapping workouts visible for comparison. Overlap is the union of their coincident elapsed times. The historical summary counts workout records. The seven-day training summary instead matches overlapping lifts and merges rowing intervals. The time-based match between log entries is a heuristic and can merge genuine overlapping sessions.

**Effort.** On iOS 18 and later, the app uses the exact workout identifier only in memory. It accepts linked, whole-workout, reported values from 1 to 10. Equal values collapse. For conflicting reports it accepts just one [Health-preferred value](https://developer.apple.com/documentation/healthkit/hkworkouteffortrelationshipqueryoptions/mostrelevant) that also appears among the reports. This is a preference, with no guarantee of edit order. Unresolved conflicts stay unknown. Segment scores, estimates, a nearby workout and CSV set ratings cannot substitute. A CSV session selected as the last lift has no Health identifier, so it shows no inferred rating. Hevy Health sync alone is enough to show a linked rating on a Health workout.

## Sleep and recovery inputs

- **Missing or partial sleep.** If the Watch is on its charger at bedtime, the first sleep stage may arrive late or be absent. A short recording alone cannot distinguish this from a short night. Report only recorded time, leave missing duration unknown and avoid inferring a cause. [WatchKit battery state](https://developer.apple.com/documentation/watchkit/wkinterfacedevice/batterystate) describes the current state on the Watch. The iPhone reader has no charging history. Two HRV readings can qualify even in a partial window, so HRV eligibility does not establish a complete night.
- Merge overlapping Watch sleep stages and subtract Watch awake intervals. [Time in bed](https://developer.apple.com/documentation/healthkit/hkcategoryvaluesleepanalysis) alone does not establish sleep. Join breaks up to 75 minutes without adding the break time. Use local wake dates, including sleep ending late in the day. Keep shorter episodes visible separately. The main window is the longest by time asleep. A nap can be the only window.
- For a date without a window, the report checks raw record ends before episode grouping. It distinguishes no visible records, no asleep stages, other sources, limited history, awake overlap, stages attributed to a later wake date and unresolved cases. A Watch pulse between midnight and 6 a.m. is context only. It never fills a sleep gap.
- A qualifying overnight SDNN sample starts while asleep and finishes within that same asleep span. Multiple identical readings starting at the same instant count once. Conflicting simultaneous values or end times are dropped. Manual, conflicting and unclassified sources stay outside recovery. RMSSD is inventoried separately where available.
- **Sampling frequency.** One qualifying night contributes one median to the baseline. More readings can change that median and the number of nights that qualify. They cannot replace a missing night. The app never requests AFib data or infers a diagnosis or setting from sample frequency. [Apple documents more frequent rhythm checks](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/atrialfibrillationburden) with AFib History. [Apple requires a physician diagnosis and disables Irregular Rhythm Notifications during setup](https://support.apple.com/en-us/108375). Never ask users to enable this feature for fitness tracking.
- The new morning comparison requires 14 of 28 qualifying prior nights per metric and both current readings. It never takes a daytime fallback. [Scoring details](Scoring.md) cover the pulse bins, HRV spacing, sleep duration gate and sensitivity to missing recordings.
- The original comparison requires two qualifying overnight readings for today and 14 qualifying nights in the preceding 21 dates. Otherwise it compares daily SDNN against daily history. Resting pulse also needs 14 prior dates. The app states which window it used and when it checked. [Resting pulse can be revised](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/restingheartrate), so even an overnight HRV source cannot guarantee a frozen morning score.

## Failure and privacy rules

Missing or restricted data is unknown. A visible record count describes only what the app could read. An empty HealthKit response can also occur when access is withheld. Limited-history notices appear when HealthKit supplies a cutoff. A failed sleep query suppresses the night strip and sleep-based comparisons. A fully failed or locked refresh keeps the original cache timestamp and clears the live rating. A partially failed dashboard query identifies the missing category. Rolling training totals expire on the next local calendar day even if the underlying file remains. A dashboard refresh is independent of a coverage check.

No Health writes, raw exports, telemetry, cloud service or AI requests are needed. The widget file contains summary values, the last local day, a visibility flag, the HRV window, timestamps and a last workout summary. Health, Hevy and check-in files are excluded from backup on write. Check-ins are protected separately from the shared file. It never includes raw measurements, per-source traces, linked ratings or device identifiers. The sample toggle uses synthetic views and never writes its example values to the widget.

## Dashboard decisions

Use **always, sometimes, never** to decide what earns space. The score cards open the explanation. Training and coverage open separate sheets.

| Frequency | Information |
| --- | --- |
| Always | The answer for today, when it was checked and whether enough data exists. |
| Sometimes | A relevant reason, an optional effort, a sync issue or a change of source. Keep the full audit available when someone asks how the answer was produced. |
| Never | Treat an unknown as zero, show yesterday’s totals as current, count a shared interval twice, imply effort from missing pulse or require a subscription for the core calculation. |

See [device checks](Device-check.md) for the separate hardware and synthetic results.

## Check-in storage

On first load, the app reads `check-ins-v2.json`. Only a missing file permits migration from `check-ins-v1.json`. The score dictionary uses `morning-v1` and `original-21d`. A missing reading is omitted and a measured zero is preserved. Migration uses the original day for the recording time and leaves blinding unknown. A first answer records whether the recovery display was hidden. Skipping records nothing. Edits change only the feeling.

Both versions are local to the app. A protected, backup-excluded write must finish before the old file is removed. An unreadable v2 keeps both files untouched and surfaces an open error. Deletion removes both files, legacy first. No answer, timestamp of response or visibility history enters the widget.

The loader also sorts and caps an existing v2 file at the newest 1,095 entries. After a successful protected write, legacy cleanup is best effort. A cleanup failure cannot hide the successfully migrated log. Delete all still attempts both paths, legacy first.
