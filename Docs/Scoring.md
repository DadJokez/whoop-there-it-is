# Lift Signal scoring trial

## What belongs on the first screen

- Give someone who lifts two answers at a glance. How did the night compare with usual, and how much activity has been recorded today?
- Keep the tone calm, factual and personal. Leave out goals and training prescriptions.
- Always show today's two readings or the reason for a gap, when they were checked and the latest relevant effort. Put explanations, weekly history and tools one tap away.
- Use rounded, monospaced system digits for the readings and Dynamic Type for explanations.
- Keep the existing charcoal background, green for recovery, blue for sleep and amber for activity. Labels carry the meaning without color.
- Show a centered reference mark at the person's usual level. A score of 50 belongs in the middle. Avoid progress rings that imply a goal.
- Use native disclosures and sheets. Never animate a missing reading from zero or substitute sample data for a gap.

## Signal reliability in replay

The audit uses only the last 60 completed wake dates. For each HRV series separately, nights with at least two qualifying samples contribute to a one-way random effects ICC on log milliseconds. The effective sample count accounts for unequal numbers of readings. A negative ICC is visible in the audit. The displayed reliability calculations use a zero to one range. Spearman–Brown models the reliability of an average, so applying it to a nightly median is an approximation.

Pulse uses the correlation of odd and even occupied-bin medians over paired nights, adjusted to full length. Neither estimate is shown with fewer than 20 qualifying nights or when the ratio is undefined. The audit has no effect on v1.

## Sleep and overnight vitals

A short run means two or more recorded nights of 180–360 minutes in the last three local wake dates. Missing and shorter recordings are unknown. Sleep at least 90 minutes below the existing 28-date usual duration is marked separately. Recorded sleep can undercount actual sleep, including while the Watch is off or charging.

For each vital, use the prior 28 wake dates and at least 14 available nights. All three metrics require at least 180 recorded minutes on the current night and on each baseline night. Compare with the median plus twice the larger of the floor and 1.4826 times the median absolute deviation. The floors are 2 bpm for sleeping pulse, 0.5 breaths per minute for respiratory rate and 0.20 °C for sleeping wrist temperature. Use the existing pulse bins, at least three distinct Watch respiratory samples inside main sleep and exactly one Watch temperature interval overlapping it. The two additional reads are optional. Missing metrics stay unavailable. Two elevated measures on the same night raise the flag.

Flags are descriptive. They have no scoring weight and stay out of the widget. Replay counts them only when the outcome can be determined. For a three-date run, two observed short nights establish it and two observed longer nights rule it out.

## Morning recovery

[NightSummary.swift](../Shared/NightSummary.swift) reduces each wake date once. The v1 comparison logs the median of raw SDNN readings. For two samples of 20 and 80 ms that gives ln(50). The separate median of logged samples gives ln(40). The alternating halves of occupied pulse bins are available for reliability checks only. A frozen pre-refactor implementation in Tests checks that the displayed v1 results stay identical.

Both medians ignore nonpositive and nonfinite readings. The Watch reader filters those readings before it counts samples or measures the time between them. If none remain, both medians are unavailable. The pulse audit requires at least three occupied bins in each alternating half. A night can meet that requirement even when its duration or gaps prevent a morning score.

[Morning.swift](../Shared/Morning.swift) implements an experimental **within-person overnight comparison**. Fifty means the center of the user's recent observations. A score of 75 is 25 points above that center. The scale cannot measure muscle fatigue or tell you how much to train.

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

## Morning v2 trial

The morning detail sheet compares today with personal history. The home screen and widget still use v1. The first check-in of the day saves the v2 score when available. Later edits leave the recorded scores alone. Sleep, Watch pulse and one HRV series are the only inputs. Replay shows trend frequencies among nights with a trend, counts provisional scores and reports when each minimum spread applied.

### Which nights qualify

Each date has one summary, including days with no recording. Start with today's median of the natural logs of eligible HRV readings in milliseconds, x, and sleeping pulse, p. A series needs a value today and at least 30 of the previous 60 wake dates. Prefer beat-derived RMSSD, otherwise use SDNN. Native RMSSD remains audit-only. Live inputs currently provide only SDNN.

The established tier needs at least 30 nights with both signals in the previous 60 wake dates. Otherwise the provisional tier needs at least 14 nights with both signals in the previous 28 dates. Fewer pairs withhold the percentile. Missing dates still occupy a place in each window. The HRV series gate still applies, so 29 prior HRV nights cannot select a series. Within the selected window, each signal uses its own available measurements for its baseline and reliability. Only paired nights enter the ranking. Today's values never enter the baseline or reliability estimates.

The live read reuses the existing 28 dates. When both current signals qualify, it queries the earlier 32 wake dates in batches of at most 14. A failed older query leaves the v1 result available. Extra reads can increase refresh time and energy use. Measure this on a paired phone.

### Calculation

- For each signal use the median c and spread σ = max(floor, 1.4826 × median absolute deviation). The floors are 0.08 for log HRV and 2 bpm for pulse. Use z_h = (x − c_h) / σ_h and z_p = (c_p − p) / σ_p.
- Use the reliability audit on the same baseline. Clamp HRV ICC to 0.05–0.95, defaulting to 0.30. For k samples, R_h(k) = k × ICC / (1 + (k − 1) × ICC). Clamp the split-half pulse estimate R_p to 0.05–0.99, defaulting to 0.90.
- Compute C = (R_h(k) × z_h + R_p × z_p) / 2. Use the same baseline and estimates for every comparison night, with each night's own k. Among n paired nights, count L lower composites and E ties. Round 100 × (L + 0.5 × E + 0.5) / (n + 1) to nearest with halves away from zero, then clamp to 1–99.
- With within-night SD s_w = √MSW or 0.20 if unavailable, SE_C = R_h(k) × s_w / √k / σ_h / 2. Rank C − SE_C and C + SE_C the same way. The band represents HRV sampling noise only. It ignores pulse uncertainty and other sources of error.
- For each signal, average the last seven wake dates including today when at least four values are present. Standardize the mean using the same center, spread and sign as above. Absolute shifts below 0.5 are within range, 0.5 to below 1 are notable and 1 or more are outside the usual range. The “HRV unusually high for you” flag appears at z_h ≥ 2. It leaves the score unchanged.

### Worked synthetic example

In fixture F60, night j = 1…60 has k = 2 + (j mod 3) log readings, each 3.90 + 0.18 sin(0.9j) + 0.10 cos(1.7j + 2.1m), for m = 0…k−1. Pulse is 55 + 3 sin(0.7j + 1), with alternating halves offset by ±0.60 cos(j). Angles are in radians. Every night has 450 recorded minutes.

Today’s log readings [3.92, 4.05, 3.98] and pulse 53 give x = 3.98. HRV center and spread are 3.921216 and 0.162205. Pulse center and spread are 54.948228 and 2.977132. The standardized values are 0.362408 and 0.654398. ICC 0.678444 gives R_h(3) = 0.863567, with R_p = 0.960707. C = 0.470824 exceeds 52 of 60 historical composites, yielding **86**. With s_w = 0.082835 and SE_C = 0.127307 the band is **76–89**. The seven-night HRV mean 3.906141 is −0.092934 spreads from usual, within range.

## Daily strain

The card keeps three independent units. Watch minutes describe timed activity, cardio points describe Watch pulse during workouts and effort-minutes reflect personal ratings. The three never combine. A hard lift can have a high reported effort with modest cardio points. A gray tick marks the usual training day within each row. The dot shows today's position. Each scale is independent and has no target. Missing values carry a reason.

If today's workout or exercise read fails, the card marks any available Watch minutes as partial. When neither source supplies minutes, it distinguishes a read failure from a successful query with no visible timed activity. A successful empty response can also reflect limited access. VoiceOver announces a usual value only when the row shows its marker.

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

[Check-ins](../Shared/CheckIns.swift) are optional and private to the phone. Each first answer saves the local day, timestamp, feeling, whether recovery was hidden and the available scores by algorithm ID. A missing score has no key. Edits preserve that first snapshot. The log keeps the latest 1,095 entries. The individual view still covers 28 local dates. Migrated entries have unknown visibility and use the original day as the timestamp. **Delete all check-ins** removes both file versions without touching Health. The widget receives no answers, effort ratings, workout pulse or sensor history.

See [data flow](Data-flow.md), [device checks](Device-check.md) and the [automated tests](../Tests). The scoring trial is independent of the original standalone design sandbox.

## Check-in associations

The check-in sheet retains the 28-day band table and individual mornings. The separate association table uses all retained mornings with both a feeling and a recorded score for that algorithm. The blinded column requires an explicit blinded answer. Earlier entries with unknown blinding stay in All only. There is no new file, network request or widget field.

At 20 pairs, show Spearman correlation with average ranks for ties. The approximate 90% interval is tanh of atanh(ρ) plus or minus 1.645 times the square root of 1.06/(n − 3). Constant ranks have no correlation.

For T local dates from first through last check-in, rotate the score dates by 7 through T − 7 days, keeping calendar gaps. Re-rank each paired subset, skip shifts under 80% of the original pair count or without variation, and count absolute correlations at least as large as observed. Add one to that count and the usable-shift count before dividing. With no usable shifts there is no comparison. Observational only. Unblinded answers can be influenced by the score.

## Lifting outcome

Exercise identity ignores case and repeated or surrounding whitespace. When the same title occurs more than once within one session, its strongest qualifying set wins. Two qualifying sessions on the same day each pair with the same recorded score. The sample size counts sessions and the shift test rotates calendar days, so those sessions move together. Repeated observations on one day can make the interval look more precise than it is.

Only completed sessions with a positive duration count. A prior session must have ended by the start of the lift being evaluated. Back-to-back sessions qualify, but sessions that overlap the start of the lift cannot contribute to its baseline.

Only loaded sets of 1–12 reps outside warm-ups qualify. Per exercise, take the largest estimate in the session, pounds × (1 + reps / 30). The expectation is the median of that exercise’s last three to five qualifying sessions within 90 calendar days. Compare the current estimate to that expectation as a percentage difference. For instance, 225 × 5 estimates 262.5 against a prior median of 255, or +2.941%. The session index is the median difference across at least two qualifying exercises.

Match each session to the scores saved in the check-in on its local start date. The table uses the same rank, interval, shift and blinding rules as check-in analysis. There is no retrospective score reconstruction. The outcome stays in memory and cannot affect scores or the widget. Exercise order, deloads, programmed load changes and technique all move this number. Observational only.

## Weekly rated effort

The weekly comparison reads linked personal ratings for every visible workout ending on the last 35 local dates. Each rated workout contributes its full active minutes after pauses times its 1–10 rating on the local day it ends. This week includes today and the preceding six dates. Typical week is the sum on days 7 through 34 before today divided by four. A workout on or before the first date of that four-week period establishes the observed history span. If that first day was a rest day, a separate one-record query checks for an earlier completed workout. It reads no older ratings and contributes no load. A failed earlier-workout query hides only the comparison and reports the read failure. A restricted or short history can still hide the comparison. This measures the span of visible records and cannot establish that every workout was logged.

Always show rated and visible workout counts. An estimate, a missing rating or an unresolved edit cannot fill a gap. Partial totals cover rated workouts only. Entirely unrated windows have no total. If effort access requires a newer iOS version or the query failed, show that reason alongside the weekly figures. These comparisons are recalculated in memory on refresh and remain separate from both the automatic path and the original daily effort rules.

## Cardio load

Only Watch-attributed workouts and Watch pulse contribute. In each active one-minute bin the median pulse divided by the intensity anchor gives a weight of 0 below 50%, then 1, 2, 3, 4 or 5 starting at 50%, 60%, 70%, 80% and 90%. Multiply by the active seconds divided by 60. Local midnight splits a workout across days. Exclude pauses and count each observed bin only once. No interpolation. Coverage under 80% is a partial lower bound. Uncovered bins contribute zero to the mathematical lower bound. With no pulse at all, show the uncovered minutes and the reason, withhold the measured load and percentile, and omit the date from comparisons. A recorded pulse below the first zone can produce a measured zero. Overlapping active workouts withhold the day total. Heart-rate zones under-read lifting.

Use the higher of the observed reference and 208 minus 0.7 times age when optional birth-date access is available. The observed reference is the highest bin median with at least three distinct readings in Watch sessions of at least ten active minutes in the trailing 365 days. An exact tie uses the observed reference. Refresh after 30 days or a higher qualifying reading today. Successful refreshes replace the queried dates, even if a workout was deleted. An optional age estimate can change between refreshes, so cached dates can reflect a different reference until the next backfill. Without either reference the comparison is unavailable.

Only the observed reference, its computation date and up to 90 local days of totals and coverage are saved in protected, backup-excluded app storage. Birth date, age, predicted reference and raw readings are never saved. The initial history read processes workouts sequentially and releases each pulse stream. A usual day needs at least five positive-load days among the previous 28 local dates. Use the median and count days below today's value plus half of ties for its percentile. These numbers are independent of effort and sets.
