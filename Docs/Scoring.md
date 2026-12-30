# Lift Signal scoring trial

## What belongs on the first screen

- Give someone who lifts two answers at a glance. How did the night compare with usual, and how much activity has been recorded today?
- Keep the tone calm, factual and personal. Leave out goals and training prescriptions.
- Always show today's two readings or the reason for a gap, when they were checked and the latest relevant effort. Put explanations, weekly history and tools one tap away.
- Use rounded, monospaced system digits for the readings and Dynamic Type for explanations.
- Keep the existing charcoal background, green for recovery, blue for sleep and amber for activity. Labels carry the meaning without color.
- Show a centered reference mark at the person's usual level. A score of 50 belongs in the middle. Avoid progress rings that imply a goal.
- Use native disclosures and sheets. Never animate a missing reading from zero or substitute sample data for a gap.

## Morning recovery

[Morning.swift](../Shared/Morning.swift) implements an experimental **within-person overnight comparison**. Fifty means the center of the user's recent observations. A reading of 75 does not mean 75% recovered. There is no instruction to train, rest or change the weight on the bar.

1. Read Watch-attributed asleep stages and awake intervals, with one extra date at the start. Merge overlapping stages, subtract awake time, and group interruptions of up to 75 minutes. Choose the longest episode ending on each local wake date. Count only recorded asleep time. The episode can include gaps or be a nap. A later sleep sync can change it.
2. Show minutes recorded, plus the difference from the median of qualifying previous durations when available. An episode needs 180 recorded minutes to enter a comparison. This excludes many naps and partial recordings but also excludes genuinely short nights. Three hours cannot establish a complete night. Short or missing sleep never becomes a zero. Sleep length earns no points.
3. Use the median of positive, distinct [Watch SDNN observations](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/heartratevariabilitysdnn) in milliseconds. Require at least two starts at least 15 minutes apart, each sample contained in one asleep span. Discard conflicting simultaneous values. A cluster, daytime SDNN, RMSSD or resting heart rate cannot fill a missing signal.
4. Divide the main episode into 15-minute intervals from its first asleep time. Ignore intervals with no asleep time. For each interval with readings, take the median Watch bpm, then take the median of those medians. Require at least half the eligible intervals and a reading in each third of the eligible intervals. Bursts within one interval get one vote. Correct attribution and enough readings still cannot establish measurement accuracy.
5. Compare each metric with **14 or more eligible nights among the previous 28 local dates**. Each night supplies at most one value per metric. Baselines are independent. Today's measurements never enter their own baseline. If either signal or baseline is missing, give the reason and keep individual readings visible where possible. Never reweight the remaining signal.

### Reproducing the points

For each series, use the median as center and [scaled median absolute deviation](https://www.itl.nist.gov/div898/software/dataplot/refman2/auxillar/mad.htm) as spread. Log-transform each nightly HRV value first. The displayed HRV reference is the exponential of the log center. Floors prevent tiny differences from producing large jumps when the baseline barely varies.

```text
spread(x) = 1.4826 × median(abs(x − median(x)))
h = natural log of the eligible prior nightly SDNN values
p = eligible prior nightly sleeping pulse values
HRV points   = clamp(12.5 × (ln(current SDNN) − median(h)) / max(0.08, spread(h)), −25, 25)
pulse points = clamp(12.5 × (median(p) − current bpm) / max(2, spread(p)), −25, 25)
morning      = round(50 + HRV points + pulse points)
```

In the [sample](../App/ScoreExample.swift), prior SDNN is 50 ms and sleeping pulse is 55 bpm. With 50 × exp(0.08) ms and 53 bpm, each contributes 12.5 points. The result is 75. Recorded sleep is 442 minutes against a usual 455. The old 21-day calculation is under **Morning recovery → Compare the original score**. Its daily HRV fallback and resting pulse can move during the day.

The formula, equal weights, caps, thresholds and time windows are **product hypotheses**. Published research supports monitoring these signals but cannot establish this combination as a recovery test. A [resistance exercise experiment](https://pubmed.ncbi.nlm.nih.gov/32079921/) found different recovery patterns for HRV and bar speed. A [review of commercial scores](https://doi.org/10.1515/teb-2025-0001) illustrates why the rules, evidence and limitations belong beside each result.

## Daily strain

The card keeps three independent units. Watch minutes describe timed activity, cardio points describe Watch pulse during workouts and effort-minutes reflect personal ratings. The three never combine. A hard lift can have a high reported effort with modest cardio points. A gray tick marks the usual training day within each row. The dot shows today's position. Each scale is independent and has no target. Missing values carry a reason.

For Watch minutes and effort-minutes the comparison is the median of at least five positive training days in the preceding 28 local dates. Today's data stays out. Watch minutes use the same time union as today on dates with a visible workout. A failed historical exercise query withholds that marker. Rated effort uses days with complete ratings, no overlaps and no sessions straddling midnight. Cardio points retain the separate comparison below. All three markers can be missing independently.

The two weekly figures under effort-minutes use that same unit. They include only the available ratings, show coverage and may be available when the complete daily total is missing. The detail sheet shows per-session cardio points and pulse coverage when the Watch record matches uniquely. Ambiguous duplicates and other recorders never inherit a session's cardio points.

[ActivityDay.swift](../Shared/ActivityDay.swift) keeps two units separate. One is automatic observed time. The other is an optional estimate of perceived work. There is no universal 0–21 goal. A high pulse receives no extra credit and a quiet wrist cannot turn a lift into an easy session.

### Watch minutes

- Take every completed Watch-attributed workout type, including strength, rowing, yoga and unfamiliar activities. Clip to the current local day. Subtract known pauses and count ordinary rests between sets. Merge overlapping active intervals. Keep intervals as elapsed seconds and round after merging. A partial positive minute displays as at least one minute.
- Read [Watch exercise time](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/appleexercisetime) in seconds. Expand grouped observations. Only a positive-duration sample whose quantity covers its interval within 0.01 seconds can be placed on the timeline. Merge those intervals with the workout union. Point samples and partial aggregates can contribute to a separate daily exercise total when disjoint and fully inside the day. Never invent which minutes they occupied.
- A synced third-party workout with unclear sensor attribution supplies labeled session context. The inclusive total merges all visible nonmanual workout intervals and timed Watch exercise. It can be larger than Watch minutes. A third-party writer can contribute Watch minutes only with independent Watch attribution. CSV entries, subjective ratings and accessory readings never increase the automatic total.
- Display disjoint Watch step and flight totals separately. Duplicates collapse. Overlapping intervals or counts spanning midnight can make a total unavailable. Gaps cannot establish inactivity. Carrying loads and slow chores can go unmeasured.
- A session's Watch pulse uses one-minute bins during active time and the same coverage rule as sleeping pulse. A pulse median requires at least three eligible bins. The audit separately exposes mixed sensors. It can show more occupied minutes than qualify for scoring.
- Compare a session with the median duration of at least five earlier same-type Health sessions in the previous 28 days. Exclude overlapping candidates. This is a time comparison only.

For example, 50 minutes lifting, 20 minutes rowing and 30 minutes of exercise with 18 already inside those workouts give **82 minutes**. A second copy of the lift adds nothing. If there is no qualifying timed sample, show a gap. The total is an observable lower bound when some samples cannot be placed.

### Reported effort

Use only a linked whole-workout Fitness rating from 1 through 10. Multiply the rating by full active minutes. Sum across the day only when every visible nonmanual workout has an unambiguous rating, all fit the day, and none overlap. Round the total once. Show an individual session's result even when a complete daily total is unavailable. Never substitute an Apple estimate, an earlier edit, a nearby workout or a CSV value.

In sample mode a 52-minute lift rated 8 contributes **416 effort-minutes** and a 20-minute row rated 7 adds 140. The rated total is 556. The Watch time includes 10 more timed minutes outside workouts and remains 82. Never add 556 to 82. Long rests can raise a duration-weighted estimate. Compare similar sessions and look at the rating itself.

[Research on resistance exercise ratings](https://pubmed.ncbi.nlm.nih.gov/35000021/) supports taking perceived difficulty seriously. Multiplying by duration borrows from [session RPE](https://www.frontiersin.org/journals/neuroscience/articles/10.3389/fnins.2017.00612/full). Apple's scale and collection timing differ from standardized protocols. This proxy cannot quantify muscular damage or make all workout types equivalent.

## Personal validation

1. For four to six weeks, optionally enable **Settings → Check in before seeing recovery**. The app and widget can hide recovery until you respond or skip. Widget updates may lag. Check in after refresh, before viewing the scores, at roughly the same time after waking.
2. Choose 1 (drained) through 5 (great). Skipping records no observation. An edit changes the feeling only. Neither the morning nor workout algorithm can read these answers. The check-in pairs with the scores available at that moment. Later data cannot silently improve yesterday's prediction.
3. Review **Your check-ins**. **Individual mornings** shows every answer from the last 28 local dates, even when a score was missing. Compare averages on matched days for low, usual and good mornings. Watch for missingness, very small groups and disagreement. A few agreeing days cannot establish predictive validity. The comparison is observational, especially if you saw the numbers before responding.
4. Separately compare a hard lift, a row and a day of walking. Check how much time was recorded, whether the effort matches Fitness and where pulse was too sparse. Never use the input rating to claim that effort-minutes predict that rating.

[Check-ins](../Shared/CheckIns.swift) are optional and private to the phone. The app stores the local day, answer and available scores in a protected file excluded from backup. It trims to 28 dates on the next save. **Delete all check-ins** removes that file without touching Health. The widget receives no answers, effort ratings, workout pulse or sensor history.

See [data flow](Data-flow.md), [device checks](Device-check.md) and the [automated tests](../Tests). The scoring trial is independent of the original standalone design sandbox.

## Weekly rated effort

The weekly comparison reads linked personal ratings for every visible workout ending on the last 35 local dates. Each rated workout contributes its full active minutes after pauses times its 1–10 rating on the local day it ends. This week includes today and the preceding six dates. Typical week is the sum on days 7 through 34 before today divided by four. A workout on or before the first date of that four-week period establishes the observed history span. If that first day was a rest day, a separate one-record query checks for an earlier completed workout. It reads no older ratings and contributes no load. A failed earlier-workout query hides only the comparison and reports the read failure. A restricted or short history can still hide the comparison. This measures the span of visible records and cannot establish that every workout was logged.

Always show rated and visible workout counts. An estimate, a missing rating or an unresolved edit cannot fill a gap. Partial totals cover rated workouts only. Entirely unrated windows have no total. If effort access requires a newer iOS version or the query failed, show that reason alongside the weekly figures. These comparisons are recalculated in memory on refresh and remain separate from both the automatic path and the original daily effort rules.

## Cardio load

Only Watch-attributed workouts and Watch pulse contribute. In each active one-minute bin the median pulse divided by the intensity anchor gives a weight of 0 below 50%, then 1, 2, 3, 4 or 5 starting at 50%, 60%, 70%, 80% and 90%. Multiply by the active seconds divided by 60. Local midnight splits a workout across days. Exclude pauses and count each observed bin only once. No interpolation. Coverage under 80% is a partial lower bound. Uncovered bins contribute zero to the mathematical lower bound. With no pulse at all, show the uncovered minutes and the reason, withhold the measured load and percentile, and omit the date from comparisons. A recorded pulse below the first zone can produce a measured zero. Overlapping active workouts withhold the day total. Heart-rate zones under-read lifting.

Use the higher of the observed reference and 208 minus 0.7 times age when optional birth-date access is available. The observed reference is the highest bin median with at least three distinct readings in Watch sessions of at least ten active minutes in the trailing 365 days. An exact tie uses the observed reference. Refresh after 30 days or a higher qualifying reading today. Successful refreshes replace the queried dates, even if a workout was deleted. An optional age estimate can change between refreshes, so cached dates can reflect a different reference until the next backfill. Without either reference the comparison is unavailable.

Only the observed reference, its computation date and up to 90 local days of totals and coverage are saved in protected, backup-excluded app storage. Birth date, age, predicted reference and raw readings are never saved. The initial history read processes workouts sequentially and releases each pulse stream. A usual day needs at least five positive-load days among the previous 28 local dates. Use the median and count days below today's value plus half of ties for its percentile. These numbers are independent of effort and sets.
