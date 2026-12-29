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

Only loaded sets of 1–12 reps outside warm-ups qualify. Per exercise, take the largest estimate in the session, pounds × (1 + reps / 30). The expectation is the median of that exercise’s last three to five qualifying sessions within 90 calendar days. Compare the current estimate to that expectation as a percentage difference. For instance, 225 × 5 estimates 262.5 against a prior median of 255, or +2.941%. The session index is the median difference across at least two qualifying exercises.

Match each session to the scores saved in the check-in on its local start date. The table uses the same rank, interval, shift and blinding rules as check-in analysis. There is no retrospective score reconstruction. The outcome stays in memory and cannot affect scores or the widget. Exercise order, deloads, programmed load changes and technique all move this number. Observational only.
