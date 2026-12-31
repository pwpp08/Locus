# WHOOP freeze goldens

Byte-identical pins of everything the band path stores for three synthetic
days (gen4 and gen5, full profile, 14 seeded baseline days), one file per
family and timezone. Written by `test/whoop_freeze_golden_test.dart`; see its
header for how to run each zone and which branches (zone sources, saved-session
HR ceiling, a confirmed nap, review suggestions) it forces. CI runs all three
zones (`.github/workflows/test.yml`).

Regenerate (`GENERATE_GOLDEN=1`) only with owner approval. A failing golden
means a WHOOP number moved. Fix the change, not the golden.

## History

- v128, 2026-12-30: regenerated to repair the red CI run after `49fb028` and
  `871134a`. No physiological or derived value moved; across all six files
  the only differences are `algo_version` 127 → 128 and the new nullable
  `sessions.distance_m` column (`null`) added for the distance/route editor.
  Generated locally under UTC, +05:30 and -04:00.

- v127, 2026-12-24: regenerated with the owner's approval. `readiness_lnrmssd`
  is absent on a night without HRV; the synthetic nights have HRV, so the only
  difference in any of the six files is `algo_version` 126 → 127. Generated
  locally under UTC, +05:30 and -04:00.

- v126, 2026-12-21: regenerated with the owner's approval, covering 125 and 126. 125 reads the band's own SpO2 result; the fixtures carry none, so only `algo_version` moves for it. 126 reads WHOOP 4 skin temperature from the inner[72] sensor (tenths of °C) instead of the u16 @68 count. The fixture now seeds that sensor (gen4's `g4Word72`, gen5's `skinTempC`, 31.5-34.2 °C) and a °C baseline, so only the skin-temperature values move: `skin_temp_adc`, `skin_temp_z`, `skin_temp_dev_c`, the skin_temp baseline, wellness envelope and day curve, plus the payload hashes. Generated locally under UTC, +05:30 and -04:00.

- v124, 2026-12-12: regenerated with the owner's approval, covering 122 to 124. 122 learns from the person's own answers (no answers in the fixtures). 123 looks further back for a detected workout's start, so each `activity_suggestions` entry's `start_ts` and `detection_start` moved 60 s earlier (ids still key on the detector's start). 124 adds `steps.band_motion`, null here (`too_little_counted_walking`). The two-device golden did not move. Generated on CI under UTC, +05:30 and -04:00 (temporary `golden-regen-v124` branch).

- v121, 2026-12-03: regenerated with the owner's approval. Data sources: the day, night and workout come from the first device on each list that recorded it, and every score is Locus's own. The fixtures are one WHOOP band, so only `algo_version` moves. Generated on CI under UTC, +05:30 and -04:00 (temporary `golden-regen-v121` branch).

- 2026-11-17 (algo stays 118): regenerated at the owner's request to repair
  the red run after a4b6e4bd. A detected activity's suggestion now starts and
  ends where the heart rate actually rose and settled (`refineWorkoutEdges`),
  so each `activity_suggestions` entry's `start_ts`, `end_ts`,
  `detection_*` and `duration_min` moved by seconds; its id still keys on
  the detector's start. No stored day value moved. Generated on CI under
  UTC, +05:30 and -04:00 (temporary `golden-regen-edges` branch).

- v118, 2026-11-17: regenerated with the owner's approval. A strength
  session's muscular load counts only its working minutes and caps at 75;
  the fixtures hold no strength session, so only `algo_version` moves.
  Generated on CI under UTC, +05:30 and -04:00 (temporary
  `golden-regen-v118` branch).

- v119, 2026-11-20: the strain target zone is half as wide and sleep latency
  runs to persistent sleep (ten unbroken minutes). The fixtures hold no
  recovery (the target abstains) and no latency, so only `algo_version`
  moves. Generated on CI under UTC, +05:30 and -04:00 (temporary
  `golden-regen-v119` branch).

- v120, 2026-11-24: regenerated with the owner's approval. Detected
  workouts split by breaks of 15 minutes or less merge into one. The
  fixtures hold no such split, so only `algo_version` moves. Generated on CI
  under UTC, +05:30 and -04:00 (temporary `golden-regen-v120` branch).

- v117, 2026-11-15: regenerated with the owner's approval. Energy under the
  40 % HRR gate now prices light movement (`compute/day_energy.dart`), so
  `calories`, `calories_total` and the active share move; sleep latency comes
  from the lie-down before onset (`compute/sleep_latency.dart`), so `sol_sec`
  and `sol_min` appear where they were null; a confirmed nap carries its
  `staging` (`compute/nap_staging.dart`). Generated on CI under UTC, +05:30
  and -04:00 (temporary `golden-regen-v117` branch).

- v116, 2026-11-11: regenerated with the owner's approval, for the Sleep
  Planner's "stay consistent" (`crossday_pipeline.dart`). The sleep coach
  gains `habit_bed_min` and `habit_wake_min`, the median bedtime and wake
  time of the last seven recorded nights (null under three). No stored day
  value moved and `kAlgoVersion` stays 116: the cross-day rollup is rebuilt on
  every derive, so the keys arrive with the next sync. Generated on CI under
  UTC, +05:30 and -04:00 (temporary `golden-regen-habit` branch).

- v116: regenerated with the owner's approval, for WHOOP parity
  (`compute/whoop_scores.dart`). Recovery is WHOOP's fitted logistic, so
  `readiness`, its `composite_z`, drivers (HRV, RHR, RR; temp leaves) and note
  moved, the baseline note reads `need=5`, and the calibration night count
  reads 0 (the WHOOP fit does not self-calibrate). The sleep coach gains
  `debt_min`, `last_night_need_min` and `consistency` (null on these days).
  No strain or zone value moved on the synthetic days. `two_device_day_expected`
  moved the same way. Generated on CI under UTC, +05:30 and -04:00
  (temporary `golden-regen-v116` branch).

- v115: regenerated with the owner's approval, for the strain-never-falls
  change (`compute/strain_peak.dart`). The only difference in any of the six
  files is `algo_version` 114 → 115 (nine places each); no stored value moved,
  because the synthetic days' strain only climbs. Generated on CI under UTC,
  +05:30 and -04:00.

- v114: regenerated (owner-requested test repair). Intended differences: the
  new `series.resp_timeline` (the overnight breathing line) and `algo_version`
  114 with the payload hashes that follow from them. One unrelated difference
  is also in these files: `dyn_p90` moved in its last float digit
  (0.016617360477042792 → 0.0166173604770428). It reproduces from the v113
  commit's own code on today's CI runners, so it is the toolchain, not a code
  change; the files were generated on CI (Linux, three zones) and were
  byte-identical across three separate runners.
