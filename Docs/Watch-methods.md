# Lift Signal · Measurement plan and prototype tests

28 December 2026 · Companion to the [research brief](Watch-research.md). All thresholds below are test proposals or existing code behavior. No personal health data was used. No new scoring model has been validated or shipped.

**Historical plan.** See the [current scoring trial](Scoring.md) for implemented rules and the original score retained for comparison.

## 1 · What the synthetic tests revealed

I ran the original Swift calculations from `Lift-Signal-Codex.zip` in an isolated copy. In `Shared/RecoveryMath.swift`, the current calculation adds 25 times a weighted combination of standardized log HRV (60%) and inverted resting heart rate (40%) to 50, then clips to 0–100. It uses the preceding 21 dates. The overnight path requires 14 comparable nights and a qualifying night today. Otherwise it uses calendar-day HRV. The reader currently requires two samples for an overnight value.

Here is a deliberately stable test history that isolates those switches. Give each of the 21 days a daily SDNN of 40 ms and resting pulse of 60 bpm. Set the most recent N nights to 50 ms, others missing. Last night stays 50 ms. The prototype's minimum spreads of 0.08 log units and 2 bpm apply.

| N | Today's daily SDNN | Today's resting bpm | Prototype output | Explanation |
|---:|---:|---:|---:|---|
| 14 | 48 | 60 | 50 | Overnight comparison |
| 13 | 48 | 60 | 84 | One fewer historical night forces the daily comparison |
| 13 | 36 | 60 | 30 | Same night, different daily reading |
| 14 | 48 | 64 | 30 | Revised resting pulse alone changes the score by 20 |
| 14 | 48 | Missing | No score | Resting pulse is required |

The 34-point jump is a constructed edge case. It says nothing about how often this occurs in real use. [Apple may revise resting heart rate](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/restingheartrate) for the current and previous day. To keep a morning reading stable, use measurements from the actual sleep episode. Compare daily resting heart rate separately.

Two further checks on the handoff exposed different risks.

- **Shift sleep.** Using a UTC calendar, 08:00–16:00 appeared once. A 13:00–19:00 sleep appeared on neither day because of the fixed 18:00 boundary. The [shared sleep reader](Data-flow.md) now builds episodes before assigning each to its wake date. The regression suite covers this late shift, split sleep, naps and clock changes.
- **Strength floor.** The standalone `Experiments/ScoreSandbox.swift` passed its assertions. A simulated 50-minute quiet-wrist lift went from 2.2 to 7.5 out of 21 solely because the experiment imposed a minimum of 1.6 units per minute for up to 75 minutes. Its hard 20-minute row scored 6.4. This ranking is a design assumption. It would also reward leaving a workout running. Keep this floor out of production.

### Why a two-sample rule can fail selectively

Suppose attempts happen exactly every four hours, the start phase is uniformly random each night, and each attempt independently succeeds with probability 0.8. The four-hour cadence comes from [Apple's 2024 paper](https://www.apple.com/health/pdf/Heart_Rate_Calorimetry_Activity_on_Apple_Watch_November_2024.pdf). The success rate and independence are invented for sensitivity testing. Real samples can cluster and may depend on movement, settings and device.

For a continuous sleep length H between four and eight hours, the chance of two successes in this example is `p = (H / 4 − 1) × 0.8²`. Assuming independent identical nights, the chance of using the overnight path is `p × P(Binomial(historyDays, p) ≥ 14)`, before requiring a resting pulse.

| H | Two samples tonight | Tonight plus 14 of 21 | Tonight plus 14 of 28 |
|---:|---:|---:|---:|
| 6 h | 32% | 0.04% | 1.15% |
| 7.5 h | 56% | 12.53% | 44.64% |
| 8 h | 64% | 31.86% | 61.24% |

These are hypothetical probabilities, **not Watch coverage estimates**. The risk is that shorter nights systematically disappear when users most want context. A longer lookback cannot fix sparse data tonight. Measure availability by sleep length and keep sleep and pulse useful independently.

## 2 · First milestone, a read-only coverage report

**Current build.** The [device checklist](Device-check.md) describes the implemented subset. This section also includes future evaluation ideas. No retrospective replay of 28 historical scores, workout intensity ranking, source lock, or new strain formula is enabled. Sleep pulse coverage counts occupied bins. It does not yet compute sleeping pulse comparisons.

Keep the existing widget and score untouched while measuring feasibility. Look back over 28 completed local dates, with boundary padding for overnight episodes. Show today separately. Query only approved categories. Report observed counts, gaps and source ambiguity for each one. An expanded audit can be optional.

| Question | What to inventory | How it changes the design |
|---|---|---|
| Which Watch? | Writer, product family, generating device where present, source changes and manual entries. Count ambiguous and conflicting samples separately. | Pick a Watch for automatic data. Multiple models, external straps and phone-only imports require explicit separation. |
| What happens at night? | Asleep intervals, HR coverage by time, maximum gap, SDNN and RMSSD separately with 0, 1 or 2+ samples per night. Include missing sleep dates separately. | Compare the 14/21 and 14/28 eligibility rules chronologically. Use extra earlier history for a full replay, otherwise label dates with insufficient prior history. |
| What else is available? | Daily resting HR, respiratory rate, wrist temperature on supported models. Record dated values and gaps. | Show optional context only. Avoid making limited hardware or a single missed measurement block the rest of the app. |
| What happened during exercise? | All workout types, recorder, durations, pauses, linked effort, zone configuration, sampled heart-rate minutes and longest gap. | Show whether time in zones is credible. Preserve unfamiliar types and sessions with no HR. |
| What happens outside workouts? | Watch exercise minutes, steps, flights, physical-effort intervals and overlap with workouts. | Determine whether the app can attribute non-workout time or should display separate daily totals. |

**Provenance.** The handoff checks whether `productType` starts with “Watch” and can fall back to all sources. [Source revision](https://developer.apple.com/documentation/healthkit/hkobject/sourcerevision) identifies the writer. [Device](https://developer.apple.com/documentation/healthkit/hkobject/device) describes the generator where available. A [paired external heart monitor](https://support.apple.com/en-us/105002) is possible. Treat agreement as evidence, never a hardware guarantee. Keep ambiguous values and imported workouts labeled outside the Watch-only path. A third-party session may supply context for independently attributed Watch pulse.

**Privacy and freshness.** [Read authorization](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data) can hide records, so an empty result means “No visible samples.” On iOS 27 check the earliest authorized date where supplied. Treat a [locked database](https://developer.apple.com/documentation/healthkit/hkerror/code/errordatabaseinaccessible) as a temporary failure. Show the last successful update, observation date and partial-day status. [WidgetKit schedules reloads](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date). Never promise a real-time score or let yesterday pass for today. Share only a minimal protected snapshot. Redact sensitive widget content, exclude private caches from backup, support local deletion, and keep health values and device IDs out of logs.

### What the SDK supports

A separate Swift typecheck passed with Xcode 27.3, the iPhoneOS 27.3 SDK and an iOS 17 deployment target using availability guards. It confirmed the declarations below. The [device trial](Device-check.md) separately records what was seen on a physical iPhone.

- **iOS 17 baseline.** Sleep, heart rate, [SDNN](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/heartratevariabilitysdnn), workouts, steps, flights, [exercise time](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/appleexercisetime) and [physical effort](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/physicaleffort). Physical effort is a discrete metabolic estimate in METs, distinct from the user's workout rating.
- **iOS 18 and later.** [Effort relationships](https://developer.apple.com/documentation/updates/healthkit) link workout or activity with effort. Separate estimated samples from reported effort, inspect provenance and do not add both.
- **iOS 27 and later.** Probe [RMSSD](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/heartratevariabilityrmssd) independently. Read [workout zone durations and definitions](https://developer.apple.com/videos/play/wwdc2026/207/) when present. Detect limited history per data type. Do not assume the presence of any specific Watch dataset from the phone OS or infer Apple's branded Readiness calculation.

## 3 · Algorithms to compare

### Morning

1. Merge overlapping asleep intervals and subtract confirmed awake time. Group intervals into episodes, retaining gaps without counting them as sleep. Start by testing the existing 75-minute grouping rule. Select the longest completed main episode by wake date, flag ambiguous split sleep and avoid relabeling a nap as a full night just to fill a gap.
2. Sum asleep minutes. For sleeping pulse, take the median within each occupied 15-minute bin, then the median of those medians. This limits the influence of bursts of readings. Report occupied bins out of eligible bins and coverage across the night. Test 50% and 75% occupancy with observations in each third. Sparse observations can still be shown with a warning.
3. Use a nightly median of same-type positive HRV samples contained within asleep time. Deduplicate first. One reading is a spot observation. Report the spread in time of multiple readings since clustered readings can give a false sense of coverage. Do not substitute a breathing session, daytime value or a different HRV metric.
4. For each metric separately, compare with the median of eligible prior nights and display the difference in the original unit. Start with 14 usable nights in the preceding 28. Exclude today. Test a central 80% historical range against a simpler median-only display. At small sample sizes percentile boundaries are unstable. A habitual range describes that person, with no clinical interpretation.
5. Keep the morning tied to the episode. Allow clearly labeled corrections for late sleep data. Separate the morning snapshot from new daytime observations. When signals conflict, name the disagreement. When history is thin, show raw readings and how many more nights are needed.

**Why no new percentage yet?** Compare sleep alone, sleep plus sleeping pulse, and then the incremental value of HRV. Keep the old score as a benchmark. A weighted average can hide a very short night behind high HRV. A fixed composite also loses comparability when inputs disappear.

**Synthetic morning check.** Run `bash Scripts/sandbox.sh` to reproduce [MorningComparison.swift](../Experiments/MorningComparison.swift). In an invented night with a burst of pulse readings near the end, the raw median was 70 bpm and the median of 15-minute bins was 56 bpm. This compares with a usual 54 bpm. Sleep was 60 minutes shorter than usual. One SDNN reading was insufficient for an HRV comparison. A missing final third withheld the pulse comparison only. Requiring 14 prior nights, two SDNN samples and at least half of pulse bins with each third represented are provisional choices. The experiment leaves the dashboard unchanged.

### Today's work

**Primary test.** A difficult lift with modest pulse must never produce a whole-day “below target” message. The first version has no universal minimum exertion goal. The summary can use a clearly attributed personal rating, while automatic metrics remain independent of it.

| Synthetic check | Expected result |
|---|---|
| 52-minute strength session, modest pulse, person reports 8/10 | “Hard lift · 52 min · 8/10 reported.” Show cardiovascular demand separately. |
| Same recording, person reports 3/10 | Show the lower rating. No automatic strength bonus. |
| Same recording, no rating or estimated effort only | Show duration. Label an estimate if present. Do not infer an easy or hard session. |
| 20-minute hard row with reliable pulse | Keep the full cardiovascular result. A high reading alone does not establish greater total fatigue than the lift. |
| Both sessions on the same day, no overlap | Show both and 72 workout minutes. No duplicate credit for heart rate or a linked rating. |
| A short lift rated hard and a much longer easy lift | Preserve the distinction between effort and duration even if the longer session has a larger duration-weighted total. |

For an automatic comparison, show the median duration of previous same-type workouts in the last 28 days alongside today's duration. Use five prior sessions as a provisional minimum for testing, show the count, and omit the comparison when history is thin. This measures time. Do not use duration rank to classify intensity. For cardio, compare zone minutes only across compatible zone settings and similar coverage.

Use one timeline. Deduplicate workouts by ID, then reconcile obvious cross-source copies without dropping distinct adjacent sessions. Split at midnight, overlaps and pauses. Count each elapsed interval once. Keep ordinary rest between sets inside session duration. Remove only known pauses. Preserve provenance where workout labels disagree.

| Method | Calculation and example | What it buys and what it misses |
|---|---|---|
| **Start here** | Union of recorded workout minutes plus confidently located exercise minutes outside that union. A 50-minute lift, 20-minute row and 30 exercise minutes, 18 inside workouts, yield 82 accounted minutes. | Very clear. Captures time, with no intensity equivalence implied. If exercise samples span a boundary without enough time detail, show daily exercise time separately. |
| Cardiovascular experiment | [Edwards TRIMP](https://pmc.ncbi.nlm.nih.gov/articles/PMC5673663/) weights minutes in five successive 10-point bands of maximum HR from 50% to 100% by 1 through 5. Ten minutes in band 2 and five in band 4 give 40 arbitrary units. | Transparent but depends on a credible maximum and adequate sampling. Apple zones may use different or custom boundaries. Label a weighted Apple-zone variant separately. Prefer minutes by zone if parameters are uncertain. |
| Optional perceived load | [Session RPE](https://pmc.ncbi.nlm.nih.gov/articles/PMC5673663/) multiplies a whole-session rating by duration in minutes. A 50-minute session rated 8 gives 400 arbitrary units. | Captures difficulty HR misses, but long rests can inflate it. Apple's 1–10 effort is a related proxy. Do not equate it to a standardized session-RPE protocol, set difficulty or reps in reserve. Compare like sessions with the same rating method. |
| Optional continuous activity experiment | Where time-resolved MET estimates have known support, sum `max(MET − 1, 0) × observed minutes`. Thirty observed minutes at 3 MET yield 60 net MET-minutes. | One consistent estimate across different activities if coverage permits. The 1-MET resting assumption is approximate. It misses mechanical loading. Do not stretch point samples across gaps. |

**Never sum the rows.** Heart rate, exercise minutes, effort and METs often describe the same work in incompatible units. Keep time and effort distinct. Defer a common 0–21 target until it can represent both modes without systematically understating hard lifts. A weekly trend can still show how much time went to each workout type.

For a busy day with no workout, show Watch steps, flights and exercise minutes. These give credit to walking, stairs and some yardwork, but slow chores and carrying loads may be missed. Missing samples do not prove inactivity. Avoid converting stress-related pulse spikes or gaps between background readings into exercise. A workout minute with at least one HR sample counts as observed for a coverage audit only. It does not establish a full minute in that zone.

### Reproducing the training comparison

Run `bash Scripts/sandbox.sh`. The checks in [DayComparison.swift](../Experiments/DayComparison.swift) use only invented minutes. A 50-minute lift, a 20-minute row and 30 exercise minutes overlapping the lift by 18 produce 82 unique minutes. A second copy of the lift does not increase that total. Only intervals with known timing qualify for this calculation. A gap means missing observations, so time outside a workout can remain unknown.

Two 50-minute lifts with identical automatic data can have reported effort ratings of 8 and 3. Duration times rating gives 400 and 150. An easy 110-minute session rated 4 produces 440, so that product can rank a longer, easier session above a shorter, harder one. Keep the original rating visible with duration. Never use this arithmetic as a cutoff for whether someone trained hard enough. The example does not write to the dashboard or the widget.

## 4 · What would justify adding complexity?

- **First 28 days.** Report usable nights by metric and sleep duration, workout coverage by type, missing intervals, possible duplicates, source switches and refresh delays. Test on an older Watch as well as newer hardware before claiming broad compatibility. Verify actual OS versions, overnight wear and the app that normally records strength training.
- **Prospective trial.** For four to six further weeks, optionally record a morning self-rating before seeing the app. Track how a comparable existing warm-up feels or performs on push, pull and lower days. Keep these as separate outcomes. Compare like exercises and conditions. A short personal trial can reveal usability problems and suggest patterns, with limited power to generalize.
- **Fair comparison.** Use prior dates only. Freeze rules before the trial, compare methods on the same eligible dates and report abstention rates on all dates. For an optional numeric prediction of a 1–5 rating, compare mean absolute error against the person's rolling median rating. For ranked indicators compare rank association, count misleading reassuring readings and inspect discordant days. Never evaluate a rating-derived score against the same rating. A more complex method needs a repeatable improvement without dropping the hard nights.
- **Test the cardio bias directly.** In a voluntary trial, ask how hard each whole session felt before revealing the summary. Compare the fraction of self-rated hard sessions classified easy by a pulse-only approach, separately for lifting and cardio. Track easy sessions misclassified hard too, and show counts of unrated or unclassified sessions. Compare on the same workouts. A summary that abstains on every lift has not demonstrated predictive accuracy. A displayed personal rating cannot validate itself.
- **Release checks.** Synthetic cases should cover identical samples twice, overlapping workout sources, midnight and daylight saving transitions, pauses, naps, missed overnight wear, charging gaps, limited history, revised RHR, an unrated lift, an active day with no workouts, unknown workout types and stale widget data. Check permission changes, reliability and battery on physical devices before release.

## Reproduce the baseline switch

Run this in Terminal from the extracted, unmodified LiftSignal folder on a Mac with Swift. It reads the existing calculation files and synthetic values only. Expected scores are 50, 84, 30, 30 and nil.

```sh
(
  set -eu
  tmp=$(mktemp -d)
  trap 'rm "$tmp/main.swift" "$tmp/replay" && rmdir "$tmp"' EXIT
  cat > "$tmp/main.swift" <<'SWIFT'
import Foundation

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(secondsFromGMT: 0)!
let today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1700000000))

func score(nights: Int, daily: Double, resting: Double?) -> Int? {
    var days = (1...21).map { i in
        RecoveryDay(date: calendar.date(byAdding: .day, value: -i, to: today)!,
                    overnightHRV: i <= nights ? 50 : nil,
                    dailyHRV: 40, restingHeartRate: 60)
    }
    days.append(RecoveryDay(date: today, overnightHRV: 50,
                            dailyHRV: daily, restingHeartRate: resting))
    return RecoveryMath.reading(days: days, now: today, calendar: calendar)?.score
}

let scores = [score(nights: 14, daily: 48, resting: 60),
              score(nights: 13, daily: 48, resting: 60),
              score(nights: 13, daily: 36, resting: 60),
              score(nights: 14, daily: 48, resting: 64),
              score(nights: 14, daily: 48, resting: nil)]
print(scores)
precondition(scores == [50, 84, 30, 30, nil])
SWIFT
  swiftc -j 2 Shared/Snapshot.swift Shared/RecoveryMath.swift "$tmp/main.swift" -o "$tmp/replay"
  "$tmp/replay"
)
```
