# What an Apple Watch can tell a lifter

**Lift Signal · Research brief · 28 December 2026**

Build a free iPhone app and widget that answer two questions. **How did last night compare with my usual nights? What have I done today?** Let people see the measurements, the gaps and the math. Everything essential should work offline with a compatible Apple Watch and paired iPhone.

**The failure to avoid.** Someone finishes a hard lifting session feeling spent and sees “below target” because their heart rate stayed moderate between efforts. A cardiovascular measure can be accurate and still give the wrong impression about the whole session. Give the lift its own place in the daily summary. Leave out any universal target that tells the lifter to do more based on pulse alone.

## A glance at an ordinary day

The examples below use made-up readings. The morning stays anchored to sleep, while today's work accumulates.

> **Morning · Shorter sleep, usual sleeping pulse**
>
> 6 h 08 asleep, 58 min below usual. Sleeping pulse 54 bpm, usually 53. One HRV reading, too little for a trend today.
>
> **Today · Hard lift, 52 min · Rowing 18 min**
>
> 12 more exercise minutes outside workouts. Strength effort 8/10, entered on Watch. Pulse data covered 16 of 18 rowing minutes. Updated at 4:10 pm.

Without a rating, show “Strength 52 min · usual session length” if there is enough comparable history. Otherwise just show the duration. Leave effort unknown. Without sleep tracking, keep today's activity and skip the morning comparison. The small widget can show the two headlines. A tap should explain how each was derived.

## Where the opportunity is

| Product | What it already does | What to borrow or improve |
|---|---|---|
| [Apple Training Load](https://support.apple.com/guide/watch/track-your-training-load-apde4c07a6cf/watchos) and [Readiness](https://support.apple.com/en-us/128112) | Compares seven days of training with a 28-day reference. On [Series 12 and Ultra 4](https://support.apple.com/guide/watch/readiness-flx4gnzby346/watchos), Readiness changes through the day with sleep, activity and vitals. | Use existing Watch recordings. Offer older models a transparent morning view that stays separate from today's work. |
| [WHOOP](https://www.whoop.com/us/en/thelocker/how-does-whoop-strain-work-101/) | Combines cardiovascular and estimated muscular work. Exercise details, sets, reps and weight improve its estimates according to WHOOP. | Make lifting visible even when pulse is modest. Name what was actually recorded. |
| [Athlytic](https://athlyticapp.com/getting-started/) | Compares HRV and resting pulse with a 60-day reference. Exertion reflects elevated heart rate. | Explain personal deviations and show when a heart-based measure misses strength work. |
| [openFitness](https://github.com/aninda-ghosh/openFitness#score-formulas) | Publishes a 21-day recovery formula and a heart-zone strain calculation. | A useful reproducible comparison for the existing prototype. The constants still need testing. |

These are product descriptions. A [review of 14 composite scores from 10 manufacturers](https://doi.org/10.1515/teb-2025-0001) found limited validation and inconsistent methods. Matching a commercial number would show agreement with that product. It would tell us little about how a person will perform tomorrow.

## What the evidence changes

### 1. Pulse is worth using, especially for steady exercise

An [82-study Apple Watch review](https://pmc.ncbi.nlm.nih.gov/articles/PMC12823594/) found very small pooled heart-rate bias (−0.27 bpm), with much wider limits of agreement (−7.19 to +6.64 bpm). Those are pooled results across conditions, with no guarantee for a particular set. Energy expenditure errors were frequently large. Avoid turning active calories into a precise strain score.

[In 29 people wearing Series 6](https://pubmed.ncbi.nlm.nih.gov/36803578/), correlations with a chest strap were stronger for squats, deadlifts and seated cable rows than for curl-to-press and burpees. Correlation alone does not establish small error. Even perfect heart rate would measure the cardiovascular response, leaving the weight and proximity to failure unknown.

**Decision.** For rowing and other steady work, show time by intensity when covered. For strength, lead with session duration and optional effort. A cable row stays a strength exercise. A rowing workout stays rowing. Treat a session with long rests and low pulse as meaningful time with uncertain muscular demand.

### 2. Morning trends and workout difficulty answer different questions

In a [small squat experiment](https://pubmed.ncbi.nlm.nih.gov/32079921/), eight trained men did eight sets of ten squats. Changes in HRV and bar speed did not track each other over the following 72 hours. Another [13-person training study](https://pubmed.ncbi.nlm.nih.gov/32871555/) found that nighttime HRV could reflect a period of heavier training while strength still tended to improve. Together they suggest value for trends and caution about day-specific predictions. Neither provides a universal cutoff.

A [meta-analysis of HRV-guided endurance training](https://pubmed.ncbi.nlm.nih.gov/34489178/) found small, statistically uncertain performance advantages over predetermined training. Transferring its findings to heavy lifting adds another uncertainty.

**Decision.** Report what changed overnight. Never imply that a high score proves muscle recovery, estimates injury risk or determines whether a workout is safe. A brief warning about recent lifting volume can be factual, such as “Three strength sessions in four days.” Avoid automatic weight or rest prescriptions.

### 3. Consistent conditions matter more than another decimal place

Apple's [2024 sensing paper, pp. 9–13](https://www.apple.com/health/pdf/Heart_Rate_Calorimetry_Activity_on_Apple_Watch_November_2024.pdf) describes opportunistic HRV capture when still, with a default four-hour attempt interval for that generation. The newer [Series 12 and Ultra 4](https://support.apple.com/en-us/120277) can record daytime pulse as often as every five seconds. Even on these models, Recovery HRV depends on stillness. A dense pulse trace does not guarantee dense HRV.

A [Series 9 and Ultra 2 comparison](https://pubmed.ncbi.nlm.nih.gov/39409260/) with 39 adults and 316 paired measurements found average HRV underestimation of 8.31 ms and mean absolute error of 20.46 ms against a Polar H10/Kubios reference. This study used a particular measurement protocol. Applying an 8.31 ms correction to overnight readings would be unjustified.

**Decision.** Compare a person's own overnight readings of the same type, from a consistent device and sampling context. Show sample count and age. Keep SDNN and RMSSD separate. These HRV metrics summarize different aspects of beat timing. A new watch or a major change in capture frequency deserves a visible baseline check. Never ask users to change heart-condition settings to increase sampling.

### 4. Put sleep duration ahead of sleep-stage scores

[Research on acute sleep loss](https://pubmed.ncbi.nlm.nih.gov/35708888/) supports its relevance to performance, with differences by task and timing. A [35-person lab study](https://pubmed.ncbi.nlm.nih.gov/39460013/) found useful duration estimates in healthy sleepers. A [six-device validation](https://pubmed.ncbi.nlm.nih.gov/40303381/) found more difficulty recognizing wakefulness and moderate stage agreement for Series 8. Devices, software and populations differ.

**Decision.** Show time asleep and the difference from usual. Habitual short sleep can still be short, so show absolute hours too. Postpone REM targets, deep sleep bonuses, exact sleep debt and a combined sleep grade. Count overlapping asleep intervals once and exclude awake gaps. Keep naps visible separately and handle shift sleep explicitly.

### 5. Give a hard lift fair credit

A [resistance-exercise meta-analysis](https://pubmed.ncbi.nlm.nih.gov/35000021/) found a strong pooled relationship between perceived exertion and comparison measures (r = 0.88 across 75 studies), with substantial heterogeneity (I² = 96.1%). That supports asking about difficulty. It does not validate any particular conversion from Apple's effort scale to muscle stress.

[Apple introduced end-of-workout effort ratings](https://www.apple.com/newsroom/2024/06/watchos-11-brings-powerful-health-and-fitness-insights/) including manual strength ratings. Reuse a rating when available. Keep estimates distinct from personal entries. Never make users enter it twice.

In a [controlled comparison of resistance workouts](https://pubmed.ncbi.nlm.nih.gov/24378665/), participants rated the heavier session 5.7 versus 4.3 despite matched volume and work rate. Recovery heart rate measured 20 minutes afterward was similar. Heart rates around individual efforts did differ. That supports keeping the person’s own account of difficulty alongside the pulse trace.

**Decision.** If the person rated the lift hard, lead with that in the daily summary even when cardiovascular demand was modest. Keep the automatic measurements reproducible without any input. No mandatory prompts or lifting log. Automatic rep counting, weight inference and individual muscle recovery are out of scope.

### 6. Compare like workouts before combining them

For a row, compare cardiovascular work with prior rows. For a lift, compare session duration with prior lifts and, separately, compare reported difficulty when available. Distinguish a long session from a difficult one. A typical lift for a frequent lifter can still be very hard.

Keep cardio credit intact. Avoid a fixed lifting bonus, a cardio penalty or an instruction to close an exertion gap. If there is no effort rating, two similar recordings may represent very different experiences. Say what the Watch saw and leave that distinction open. The existing iPhone and widget can support this approach without a new Watch recording workflow.

## A sustainable free product

- **Free to use.** No login, hosted scoring service, subscription, analytics SDK or required AI. A free App Store listing is the simplest mainstream installation path. The publisher normally pays [US$99 per membership year](https://developer.apple.com/programs/whats-included/). [Free Personal Team provisioning expires after seven days](https://developer.apple.com/support/compare-memberships/), and signing entitlements for this app and widget still need testing.
- **Open by design.** Publish the calculation rules, constants, change history, test cases and limitations with the code. Review provenance and select a license before publishing. The handoff credits openFitness, whose README identifies MIT. Verify the license and notices for any reused material. Keep real health records, signing details, screenshots of personal data and identifiable bug reports out of the repository.
- **Optional AI explanations.** Use ChatGPT as the first documented example. Keep a reviewed plain-language summary usable with any assistant. [Health in ChatGPT](https://help.openai.com/en/articles/20001036-health-in-chatgpt) can connect to Apple Health on iPhone for eligible US accounts, including Free. That is a separate permission and does not automatically expose this app's custom calculations. Users who want an explanation can instead review a short summary and choose what to paste. Remove identifiers and exact dates by default. Copied health details remain sensitive and leave the device if shared. No automatic upload.
- **No API dependency.** [API billing is separate](https://help.openai.com/en/articles/9039756-managing-billing-for-chatgpt-and-the-api-platform), with [credits for some eligible plans](https://developers.openai.com/api/docs/guides/chatgpt-api-credits). A paid ChatGPT plan is unnecessary for the widget. Keep the arithmetic reproducible on the phone. Follow [Apple's privacy and health rules, sections 5.1.2 and 5.1.3](https://developer.apple.com/app-store/review/guidelines/) before adding any sharing.

**First release decision.** The read-only [28-day coverage check](Device-check.md) has reached an initial device trial. If the Watch supports useful comparisons, ship a stable sleep-based morning summary and an activity summary with a timestamp. Test richer scoring against those simple summaries before giving it space on the widget. The [methods and prototype tests](Watch-methods.md) lay out the decision rules.
