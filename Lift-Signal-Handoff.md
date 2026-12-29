# Lift Signal · Codex project handoff

**28 December 2026**  ·  Native iPhone app and Home Screen widget  ·  Apple Watch Ultra

> **Current status** — This is the original planning brief. The read-only audit and data-flow pass are implemented and have run on a physical iPhone. Start with [current behavior](Docs/Data-flow.md) and [device verification](Docs/Device-check.md). Confirm the data before scoring and simplify the interface afterward using always, sometimes, never. Set detection, rep counting, weight inference and muscle recovery are out of scope.

## Start the new Codex thread

Open the extracted **LiftSignal** folder in Codex. The correct folder contains this document, `AGENTS.md`, `project.yml` and `LiftSignal.xcodeproj`. Paste the following as your first message.

> Pick up Lift Signal from Lift-Signal-Handoff.md. Inspect the existing Swift project and run its baseline checks. Start in planning mode. I want a WHOOP-like strain and recovery experience from Apple Watch Ultra data, optimized for someone who lifts much more than he does cardio. Cover all workouts, everyday movement and motion data. Walk me through the main design choices and give me your recommendation before changing the scoring or UI. Treat the prototype and experiments as starting points. Keep the app private and local.

## Product brief

Replace the parts of Athlytic and WHOOP that matter day to day with a personal widget. The two questions are **“How recovered do I look this morning?”** and **“How much work have I accumulated today?”** A glance should answer both. Opening the app should explain what drove each number, how fresh the data is and how much evidence supports it.

- Lifting is the priority. Typical training is push, pull and lower body with machine work, some rowing and mobility. Keep rowing workouts distinct from strength exercises such as cable rows.
- Account for every recorded workout type, including unfamiliar types, plus movement outside workouts such as walking, stairs, yardwork and recreational sports. Count a time interval once.
- Use Apple Watch Ultra as the source for the core scores. Explore wrist motion explicitly. An iPhone may read, calculate and display the results. Keep Hevy as optional context. The user has not chosen whether to enter effort ratings.
- Retain a native small and medium iPhone widget. Favor a simple daily view, readable labels and one-tap detail. Keep processing local. No additional wearable, account, server or subscription is part of the brief.
- Working scales are morning recovery from 0 to 100 and daily strain from 0 to 21. Both are proposals. The goal is useful personal trends. No proprietary WHOOP formula or clinical readiness claim is implied.

## What is in the project today

| Area | Current implementation |
| --- | --- |
| iPhone | SwiftUI app, HealthKit read authorization, refresh and observer queries, sample-data mode, optional Hevy CSV import |
| Recovery | Independent Swift implementation based on the public openFitness formula. A 21-day lookback, at least 14 comparable readings, 60% log HRV and 40% inverted resting HR. Prefers overnight SDNN, with a daily fallback. Sleep duration is displayed separately. |
| Training | Seven calendar days of strength sessions and rowing minutes. Overlapping Hevy and Health lifts are matched. Imported working sets and external volume in pounds exclude warm-ups. |
| Widget | Small and medium WidgetKit views load a shared local snapshot. See `Docs/Widget-v1.png` for a synthetic preview. |
| Checks | Swift core tests, plist checks, unsigned device build and embedded widget verification passed on the development Mac with Xcode 27.3. |

**Still to build** — all-day strain, source verification for the selected Ultra, expanded HealthKit reads, motion capture, an updated recovery model, confidence and explanation views, and a watchOS companion if needed. There is no live Hevy sync. The app has not been signed, installed or validated on a physical iPhone or Watch.

## Where to work

| Path | Purpose |
| --- | --- |
| `App/HealthReader.swift` | Query windows, source selection, sleep, heart-rate variability, resting heart rate and workout filtering. Today it prefers any Watch and can fall back to other sources. |
| `App/SignalModel.swift` | Refresh, caching, Hevy import, publishing and widget reloads |
| `App/LiftSignalApp.swift` | iPhone dashboard, settings and sample mode |
| `Shared/RecoveryMath.swift` | Baselines, recovery score and main sleep window |
| `Shared/Training.swift` | CSV parsing, deduplication and training totals |
| `Shared/Snapshot.swift` and `Shared/SignalStyle.swift` | Shared data contract, synthetic preview and styling |
| `Widget/LiftSignalWidget.swift` | Widget layouts and timeline |
| `Tests/check.swift` | Deterministic Swift checks |
| `Experiments/ScoreSandbox.swift` | Optional synthetic arithmetic examples. Outside all app targets. The constants are placeholders and no scoring decision has been made. |
| `project.yml`, `LiftSignal.xcodeproj`, `README.md` | Target definitions, ready-to-open project and device setup instructions |

## Next working session

1. **Plan first.** Verify the actual Ultra generation, watchOS and iOS versions, overnight wear and which app starts lifting sessions. Identify what can be read retrospectively and what would need a Watch app. Review the design with the user in the new thread.
2. **First proposed build milestone.** Add a read-only data coverage screen before replacing the scores. Inventory the prior 28 days by source, overnight HRV type and sample count, sleeping heart rate, sleep duration, respiratory rate, wrist temperature, workout types, workout heart-rate coverage, effort, physical effort, steps and flights. Show unknowns and gaps. Use synthetic fixtures for software tests.
3. **Prototype and compare.** Keep current recovery as a baseline. Evaluate a sleep-aware morning score and a single daily strain calculation across strength, cardio and non-workout movement. Track supporting evidence independently. Test quiet-wrist leg press, dumbbell sets, rowing, an active day without a workout, overlapping recordings, charging gaps and missed sleep.
4. **Test motion on the Watch.** Evaluate set boundaries, repetitions, tempo and rest periods against known sessions. Compare with the same sessions scored without motion. Choose the recording workflow with the user.
5. **Integrate and verify.** Update the shared snapshot and both widget sizes, preserve existing imports, display freshness, then test signing, permissions, overnight refresh, battery use and workout capture on real devices.

## Run from the project root on a Mac

```sh
bash Scripts/check.sh
bash Scripts/build-ios.sh
# Optional, only for exploring the design
bash Scripts/sandbox.sh
```

The checked-in project targets iOS 17 or later. XcodeGen is only needed to regenerate the project after structural changes. The shared App Group is `group.co.lindmark.liftsignal`. For a device build, select the same development team on both targets in Xcode. See the README for signing and setup.

## Research bookmarks for the planning session

- [openFitness score documentation](https://github.com/aninda-ghosh/openFitness#score-formulas) · [WHOOP strain](https://www.whoop.com/us/en/thelocker/how-does-whoop-strain-work-101/) · [WHOOP recovery](https://support.whoop.com/s/article/WHOOP-Recovery?language=en_US)
- [Apple Watch heart sensing](https://support.apple.com/en-us/120277) · [Overnight vitals](https://support.apple.com/guide/watch/vitals-apd15aa7ed96/watchos) · [HealthKit updates and workout effort](https://developer.apple.com/documentation/updates/healthkit) · [Physical effort](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/physicaleffort)
- [Core Motion on Apple Watch](https://developer.apple.com/videos/play/wwdc2023/10179/) · [Accelerometer recording](https://developer.apple.com/documentation/coremotion/cmsensorrecorder/recordaccelerometer%28forduration%3A%29) · [Workout sessions](https://developer.apple.com/documentation/healthkit/hkworkoutsession)
- [Review of Apple Watch measurement accuracy](https://pubmed.ncbi.nlm.nih.gov/41513748/) · [Strength exercise recognition review](https://pmc.ncbi.nlm.nih.gov/articles/PMC12513948/) · [HRV and strength recovery](https://pubmed.ncbi.nlm.nih.gov/32079921/) · [Perceived exertion in resistance exercise](https://pubmed.ncbi.nlm.nih.gov/35000021/) · [Training load methods](https://pmc.ncbi.nlm.nih.gov/articles/PMC5673663/)

This package is self-contained. It includes the original prototype, synthetic examples and development notes. No personal Health exports, credentials or unrelated chat history are needed.
