// CROSS-DAY PIPELINE — the cross-day analytics rollup (PURE, ISOLATE-SAFE).
//
// The per-day pipeline (onehz_pipeline.dart / deriveDayBundle) writes ONE
// derived bundle per physiological day. A whole family of tested analytics
// (illness CUSUM, multivariate anomaly, CTL/ATL/TSB load, skin-temp illness,
// the true Phillips SRI across days, social jetlag, chronotype, sleep debt,
// percentile-of-you, glass-box readiness, breathing-rate-variability) operate
// on a SERIES of days and were never wired in. This module gathers the recent
// day series and runs those families ONCE per derivation pass.
//
// PURITY: this file does NO DB/IO, no Flutter, no DateTime.now(), no Random —
// every input is supplied by the caller. The ONLY DateTime use is
// DateTime.parse(date) to read the calendar weekday for the free/work split,
// which is a deterministic function of the input string. Safe for Isolate.run
// and directly unit-testable.

import 'dart:math' as math;

import 'package:openstrap_analytics/onehz.dart' as ana;

import '../data/day_label.dart';

// Pure string helper only (the `need_input:name=…` note grammar) — no DB, no
// IO, no Flutter binding, so importing it does not compromise this file's
// isolate safety. One grammar for "a required input was missing" across both
// pipelines rather than a second one here.
import 'onehz_pipeline.dart' show needInputNote;
import 'whoop_scores.dart';

/// Build the cross-day analytics bundle from a time-ordered (OLDEST FIRST) list
/// of per-day records and the user profile.
///
/// Each [daysOldestFirst] element is one day shaped like:
///   {'date': 'YYYY-MM-DD', 'rhr': num?, 'rmssd': num?, 'readiness': num?,
///    'resp_rate': num?, 'skin_temp_z': num?, 'trimp': num?,
///    'onset_sec': int?, 'wake_sec': int?, 'tst_min': int?,
///    'hypnogram': [{start,end,stage}]?}
///
/// Returns a JSON-safe map of the latest/aggregate cross-day results. Every
/// absent family serializes its honest `Metric.absent` envelope (value "—",
/// confidence 0) or null — never a fabricated number. `illness`, `anomaly` and
/// `temp_illness` are each the newest SETTLED night that family could score
/// (its inputs present), carrying that night's own `date` (null when none).
/// [cycleStartDates] are the user's own logged cycle-start days (`YYYY-MM-DD`,
/// any order). They are a CALENDAR log, never a detection: everything derived
/// from them says "the second half of your logged cycle", never "your luteal
/// phase". Empty ⇒ every cycle-aware family behaves exactly as it did before.
///
/// [sessionTypesByDate] maps a day label to every SAVED session that started
/// that day (TS-11). A day with more than one is dropped by the analytics, not
/// split — it belongs to no single type. Empty ⇒ `session_cost` is absent,
/// which is also its state for the first ten sessions of any type.
Map<String, dynamic> buildCrossDayBundle(
  List<Map<String, dynamic>> daysOldestFirst,
  Map<String, dynamic> profile, {
  List<String> cycleStartDates = const [],
  Map<String, List<String>> sessionTypesByDate = const {},
  Map<String, Map<String, double?>>? nightSeries,
}) {
  final days = daysOldestFirst;
  final n = days.length;

  // ── per-series arrays (preserve order, parallel to `days`) ─────────────────
  final dates = <String>[for (final d in days) (d['date'] as String?) ?? ''];
  final rhrList = <double?>[for (final d in days) _numOrNull(d['rhr'])];
  final rmssdList = <double?>[for (final d in days) _numOrNull(d['rmssd'])];
  final readyList = <double?>[for (final d in days) _numOrNull(d['readiness'])];
  final respList = <double?>[for (final d in days) _numOrNull(d['resp_rate'])];
  final tempList = <double?>[
    for (final d in days) _numOrNull(d['skin_temp_z']),
  ];

  // A day flagged `unsettled` (today, until it was derived from a complete
  // overnight: the data edge at least an hour past wake) is a truncated
  // reading, not a physiological signal — it must not drive an
  // illness/anomaly/temperature ALERT. It stays in `days` for everything else
  // (readiness, RHR trend, load, sleep debt, `recent`), which is why this is a
  // per-input null rather than dropping the row from the list.
  final unsettled = <bool>[for (final d in days) d['unsettled'] == true];
  T? settled<T>(int i, T? v) => unsettled[i] ? null : v;

  // ── illness CUSUM (NightSignal) on nightly RHR ─────────────────────────────
  final illness = ana.illnessCusum(dates, [
    for (var i = 0; i < n; i++) settled(i, rhrList[i]),
  ]);

  // ── multivariate anomaly {RHR↑,HRV↓,temp↑,resp↑} ───────────────────────────
  // Build one AnomalyFeatures per day (same length as dates). Days with all
  // features null still occupy a slot — the detector handles the nulls
  // internally (needs ≥2 present features tonight to compute a distance).
  final feats = <ana.AnomalyFeatures>[
    for (var i = 0; i < n; i++)
      ana.AnomalyFeatures(
        rhr: settled(i, rhrList[i]),
        hrv: settled(i, rmssdList[i]),
        temp: settled(i, tempList[i]),
        resp: settled(i, respList[i]),
      ),
  ];
  final anomaly = ana.multivariateAnomaly(dates, feats);

  // ── CTL/ATL/TSB training load from the daily-TRIMP series ──────────────────
  // `ctlAtlTsb` is an EWMA that treats its input as ONE SAMPLE PER CALENDAR DAY
  // (λ = 1 − e^(−1/τ) per element) and documents "a missing day contributes a
  // 0-load impulse (rest day) — the EWMA decays". Filtering to only the days
  // that carry a TRIMP handed it a COMPRESSED calendar instead: a user who
  // trains sporadically (say 10 loaded days across 90) got 10 consecutive
  // "days" of load with no decay between them, so fitness/fatigue never fell
  // across the gaps and TSB was systematically wrong. Build a DENSE per-day
  // series over the observed date span instead — a day with no TRIMP, and a
  // calendar day with no derived row at all, are both 0-load impulses.
  final dailyTrimp = _denseDailyTrimp(dates, [
    for (final d in days) _numOrNull(d['trimp']),
  ]);
  final load = ana.ctlAtlTsb(dailyTrimp);
  // Training status compares today's load with last week's. Every date reads
  // this one rollup, so the week-ago figure has to travel in it.
  final loadWeekAgo = dailyTrimp.length > 7
      ? ana.ctlAtlTsb(dailyTrimp.sublist(0, dailyTrimp.length - 7)).value
      : null;

  // ── skin-temp illness flag (Smarr, cycle-aware) ────────────────────────────
  // WH-01 — the `luteal` argument was written, typed and never passed, so the
  // `lutealConfound` branch has never once executed and the flag has been
  // crying "elevated" for the two weeks a month when a sustained rise is the
  // most ordinary thing in the world. It ANNOTATES, never silences: the day
  // exception still fires, with the confound named. Suppressing a real illness
  // is worse than the false alarm.
  final luteal = _lutealFlags(dates, cycleStartDates);
  //
  // A WHOOP 4 night whose skin temp moved with the band's ambient channel is
  // left out (`skin_temp_illness_ok`, see `skinTempIllnessEligible`): the
  // illness watch should not fire on a warm bedroom. A record without the key
  // (built by an older caller) keeps the old behaviour.
  final tempIllness = ana.tempIllnessFlag(dates, [
    for (var i = 0; i < n; i++)
      days[i]['skin_temp_illness_ok'] == false
          ? null
          : settled(i, tempList[i]),
  ], luteal: luteal);

  // ── circadian: mid-sleep, free/work split, jetlag, chronotype, sleep debt ──
  // mid-sleep epoch = (onset+wake)/2; local clock-hours in [0,24) via mod-day.
  // durationH = tst_min/60. APPROXIMATION: we lack a real work/free calendar,
  // so we split free (Sat/Sun) vs work (Mon–Fri) purely by the calendar
  // weekday of `date` (DateTime.parse(date).weekday: 6,7 => free).
  final freeMidH = <double>[];
  final workMidH = <double>[];
  final freeDurH = <double>[];
  final allDurH = <double>[];
  for (final d in days) {
    final onset = (d['onset_sec'] as num?)?.toDouble();
    final wake = (d['wake_sec'] as num?)?.toDouble();
    final tstMin = (d['tst_min'] as num?)?.toDouble();
    final dur = tstMin == null ? null : tstMin / 60.0;
    if (dur != null) allDurH.add(dur);
    if (onset == null || wake == null) continue;
    final midSec = (onset + wake) / 2.0;
    // LOCAL clock-hours [0,24). onset/wake are epoch SECONDS (UTC); `% 86400`
    // would give the UTC time-of-day, not the user's wall clock — convert via a
    // local DateTime so a UTC+5:30 user's 08:00 wake reads as 08:00, not 02:30.
    final midH = _localTodMin(midSec.round()) / 60.0;
    final free = _isFreeDay(d['date'] as String?);
    if (free) {
      freeMidH.add(midH);
      if (dur != null) freeDurH.add(dur);
    } else {
      workMidH.add(midH);
    }
  }
  final avgWeekDurH = _mean(allDurH) ?? 0.0;

  final socialJetlag = ana.socialJetlag(freeMidH, workMidH);
  final chronotype = ana.chronotype(
    freeMidH,
    freeDurH,
    avgWeekSleepDurH: avgWeekDurH,
    totalDaysObserved: allDurH.length,
  );

  // sleep debt: recent = last up-to-7 durations; free = free-day durations.
  final recentDurH = allDurH.length <= 7
      ? allDurH
      : allDurH.sublist(allDurH.length - 7);
  final sleepDebt = ana.sleepDebt(recentDurH, freeDurH);

  // ── percentile-of-you for today vs history (history = all-but-last) ────────
  // rhr is LOWER-is-better — the same orientation `_glassInput` ten lines below
  // has always passed for this exact list. Unoriented, a night with the user's
  // lowest resting HR in a month came back labelled "among your worst".
  final percentiles = <String, dynamic>{
    'rmssd': _pctOfYou(rmssdList, ana.Better.higher),
    'rhr': _pctOfYou(rhrList, ana.Better.lower),
    'readiness': _pctOfYou(readyList, ana.Better.higher),
  };

  // ── glass-box readiness from today's value + history per input ─────────────
  // rmssd higher-better; rhr/resp lower-better; skin_temp_z lower-ABS better
  // (so we orient temp by its absolute deviation, lower=better).
  final gbInputs = <ana.GlassBoxInput>[];
  final gbRmssd = _glassInput('hrv', rmssdList, ana.wHrv, lowerIsBetter: false);
  if (gbRmssd != null) gbInputs.add(gbRmssd);
  final gbRhr =
      _glassInput('rhr', rhrList, ana.wRhr, lowerIsBetter: true, quantum: 1);
  if (gbRhr != null) gbInputs.add(gbRhr);
  final gbResp = _glassInput('resp', respList, ana.wResp, lowerIsBetter: true);
  if (gbResp != null) gbInputs.add(gbResp);
  // temp: use absolute z so "further from your baseline" is worse. `tempList`
  // here is `skin_temp_z` — already a z-score against the raw-ADC baseline
  // (onehz_pipeline.dart's `skinTempZ`, which has its OWN quantum:1 guard on
  // the raw-ADC dispersion before the z is computed at all). It's continuous,
  // not integer-quantized, so no quantum here (unlike readiness_composite's
  // `tempInput`, which is fed the raw ADC mean and genuinely needs quantum:1).
  final gbTemp = _glassInput(
    'temp',
    _absList(tempList),
    ana.wTemp,
    lowerIsBetter: true,
  );
  if (gbTemp != null) gbInputs.add(gbTemp);
  // NOT the headline score — `readinessComposite` is, and it is computed
  // elsewhere. This call is kept only for glassBoxReadiness's percentile-of-you
  // breakdown and deterministic narrative, which readinessComposite does not
  // produce, and for back-compat with the stored "readiness_glassbox" key.
  // It feeds no notification: the low-readiness push reads the ring's own
  // composite.
  //
  // Migrating this to readinessComposite is a deliberate open decision, not an
  // oversight: it changes user-visible numbers, so it needs a kAlgoVersion bump
  // and a release note. Suppressed rather than silently switched.
  // ignore: deprecated_member_use
  final glassBox = ana.glassBoxReadiness(gbInputs);

  // ── breathing-rate variability across the resp-rate series ─────────────────
  final brpm = <double>[for (final v in respList) ?v];
  final brv = ana.breathingRateVariability(brpm);

  // ── true Phillips SRI across days on a 1440-epoch (1-min) clock grid ───────
  final (sri, sriDates) = _crossDaySri(days);
  // SLP-08 — which two nights. `SriPair.dayIndex` indexes the SRI grid (one
  // per day row, plus one pad per gap) and nothing else (the analytics never
  // sees a date), so here is the only place
  // it can be resolved into the two nights it compared. Pairs the mask left too
  // thin were already dropped upstream, so a half-unobserved weekend cannot top
  // the list for having no data.
  //
  // It is arithmetic, not a verdict: a decomposition of a number already on
  // screen. It does not license telling anyone their weekend is harming them.
  final sriJson = sri.toJson((v) => v.toJson());
  final sriValue = sriJson['value'];
  if (sriValue is Map) {
    for (final p in ((sriValue['pairs'] as List?) ?? const []).whereType<Map>()) {
      final d = (p['day_index'] as num?)?.toInt();
      if (d == null || d <= 0 || d >= sriDates.length) continue;
      p['prev_date'] = sriDates[d - 1];
      p['date'] = sriDates[d];
    }
  }

  // ── TS-12 — overreaching as TWO FACTS, not a score ────────────────────────
  // A coincidence detector over two outputs that already run every day. The
  // recent nights and the baseline they are judged against must not overlap, or
  // the elevation is compared against itself — hence the split below.
  //
  // IN-APP FEED ONLY. No new notification class: `_runNotifications` reads
  // `illness`/`anomaly`/`temp_illness` and this key is deliberately not one of
  // them. Illness, travel, altitude, alcohol and a run of poor sleep all
  // produce the identical pair, and the copy has to name them.
  const recentNights = 5;
  final recentFrom = math.max(0, n - recentNights);
  final overreaching = ana.overreachingConjunction(
    load: load,
    rhrRecent: [
      for (var i = recentFrom; i < n; i++) settled(i, rhrList[i]),
    ],
    rhrBaselineWindow: [
      for (var i = math.max(0, recentFrom - 28); i < recentFrom; i++)
        ?rhrList[i],
    ],
  );

  // ── TS-11 — what each session type cost you the next morning ──────────────
  // Reuses the daily series and the robust baseline; nothing new is measured.
  // The refusals ARE the feature (multi-session days dropped, thin nights
  // dropped, under 10 mornings refused outright), because the confounding is
  // total: hard sessions cluster with late nights, alcohol, stress and travel.
  // Association only, with n printed beside every row.
  final sleepCoverage = <double?>[
    for (final d in days) _numOrNull(d['sleep_coverage']),
  ];
  Map<String, dynamic> morningEffects(String metric, List<double?> series) =>
      ana
          .sessionMorningEffects(
            dates: dates,
            values: series,
            metric: metric,
            sessionTypesByDate: sessionTypesByDate,
            coverage: sleepCoverage,
          )
          .toJson((v) => [for (final e in v) e.toJson()]);

  // ── circadian rhythm: nonparametric battery + 24 h cosinor ────────────────
  final circadian = _crossDayCircadian(days);

  // ── SLEEP COACH: need (baseline + debt + strain − naps) + performance +
  //    recommended bedtime + cycle-aligned wake (all forward-looking for tonight).
  // baseline need = the personal OSD (from sleepDebt) when known, else 8 h.
  final osdH = sleepDebt.present ? sleepDebt.value!.osdHours : null;
  // Personal optimal sleep duration, floored/capped to a physiological band:
  // the OSD estimate is noisy with few nights and can read implausibly low
  // (e.g. 5.6 h), which would push the recommended bedtime far too late. Adults
  // need ~7-9.5 h, so clamp into that range.
  //
  // NO 8 h DEFAULT. It used to substitute the population mean when there was no
  // personal estimate, and every number built on it — tonight's need, the
  // recommended bedtime, the cycle-aligned wake time and sleep performance —
  // was then a population figure presented as the user's own, with nothing on
  // screen saying so. Absent input yields an absent metric; the coach fills in
  // once enough nights exist to estimate an OSD.
  final double? baselineNeedSec =
      osdH == null ? null : (osdH.clamp(7.0, 9.5)) * 3600.0;
  const noOsd = ana.Metric<ana.SleepNeed>.absent(
    tier: ana.Tier.estimate,
    inputs_used: ['osd_hours'],
    note: 'need_baseline:have=0,need=1',
  );
  // WHOOP's need, night by night (whoop_scores.dart): baseline + the Strain of
  // the day before (patent curve) + half of the previous night's shortfall −
  // that day's naps. Built as a chain over every row so each night's debt is
  // measured against that night's OWN need, as WHOOP's is.
  //
  // TODAY's strain and naps feed TONIGHT only, and only when today has a
  // reading (`_todayNum`). An unmeasured day adds and removes nothing rather
  // than borrowing an earlier day's figure (AGENTS §3.3); `strain_bonus_min`
  // and `nap_credit_min` stay NULL then, so the card can say so.
  final todayStrainNum = _todayNum(days, 'strain');
  final todayNapMin = _todayNum(days, 'nap_min');
  final chain = baselineNeedSec == null
      ? null
      : whoopSleepNeeds(
          baselineMin: baselineNeedSec / 60,
          nights: [
            for (var i = 0; i < n; i++)
              (
                tstMin: _numOrNull(days[i]['tst_min']),
                // The day before, only when the row before IS that day.
                priorStrain: i > 0 && _isDayBefore(days[i - 1], days[i])
                    ? _numOrNull(days[i - 1]['strain'])
                    : null,
                priorNapMin: i > 0 && _isDayBefore(days[i - 1], days[i])
                    ? _numOrNull(days[i - 1]['nap_min'])
                    : null,
              ),
          ],
          todayStrain: todayStrainNum,
          todayNapMin: todayNapMin,
        );
  final tonight = chain?.last;
  final need = tonight == null
      ? noOsd
      : ana.Metric<ana.SleepNeed>(
          value: ana.SleepNeed(tonight.needMin * 60),
          confidence: 0.6,
          tier: ana.Tier.estimate,
          inputs_used: const ['osd_hours', 'strain', 'sleep_debt', 'naps'],
          note: 'WHOOP need: baseline + strain (patent curve) + half of last '
              "night's shortfall − naps",
        );
  final appliedNapCreditMin =
      tonight == null || todayNapMin == null ? null : tonight.napMin.round();
  final appliedStrainBonusMin = tonight == null || todayStrainNum == null
      ? null
      : tonight.strainMin.round();
  // Last night: the night ending this morning, scored against ITS OWN need
  // (yesterday's strain and naps, the debt carried into it) — not tonight's.
  final lastNight = chain != null && days.isNotEmpty && days.last['is_today'] == true
      ? chain[n - 1]
      : null;
  final lastTstMin = _todayNum(days, 'tst_min');
  // WHOOP Sleep Consistency: the newest nights' onset and wake clock times.
  // A night the travel plan moved (`travel`) is left out: following the plan
  // must not cost consistency.
  ({double onset, double wake})? windowOf(Map<String, dynamic> d) {
    if (d['travel'] == true) return null;
    final on = d['onset_sec'], off = d['wake_sec'];
    if (on is! num || off is! num || off - on < 3 * 3600) return null;
    final onset = _localTodMin(on.toInt());
    // Noon-to-noon clock: a 01:00 onset sits 120 min after a 23:00 one.
    final o = onset < 12 * 60 ? onset + 24 * 60 : onset;
    return (onset: o, wake: o + (off.toInt() - on.toInt()) / 60);
  }

  double? newestConsistency(List<({double onset, double wake})> w) =>
      whoopSleepConsistency(w.length > 4 ? w.sublist(w.length - 4) : w);

  final windows = [for (final d in days) ?windowOf(d)];
  final consistency = days.isNotEmpty &&
          days.last['is_today'] == true &&
          days.last['travel'] != true &&
          days.last['onset_sec'] is num
      ? newestConsistency(windows)
      : null;
  final perfPct = whoopSleepPerformance(
    tstMin: lastTstMin,
    needMin: lastNight?.needMin,
    efficiencyPct: _todayNum(days, 'efficiency'),
    consistencyPct: consistency,
  );
  final perf = perfPct != null
      ? ana.Metric<ana.SleepPerformance>(
          value: ana.SleepPerformance(perfPct),
          confidence: 0.6,
          tier: ana.Tier.estimate,
          inputs_used: [
            'tst', 'sleep_need', 'efficiency',
            if (consistency != null) 'consistency',
          ],
          note: 'WHOOP-fit performance: 0.272 hours vs needed + 0.327 '
              'consistency + 0.368 efficiency',
        )
      : ana.Metric<ana.SleepPerformance>.absent(
          tier: ana.Tier.estimate,
          inputs_used: const ['tst', 'sleep_need', 'efficiency'],
          // Name the input that is actually missing; when it is the need
          // itself, carry the need's own reason forward.
          note: lastNight == null
              ? need.note
              : lastTstMin == null
              ? needInputNote('tst_min')
              : needInputNote('efficiency'),
        );
  // Every night in the window, scored the way last night is above, for the
  // history the bundle itself does not hold (it is rebuilt for today only).
  if (nightSeries != null && chain != null) {
    final seen = <({double onset, double wake})>[];
    for (var i = 0; i < n; i++) {
      final d = days[i];
      if (windowOf(d) case final w?) seen.add(w);
      final date = d['date'];
      if (date is! String) continue;
      final c = d['onset_sec'] is num && d['travel'] != true
          ? newestConsistency(seen)
          : null;
      nightSeries[date] = {
        'sleep_last_need_min': chain[i].needMin,
        'sleep_consistency': c,
        'sleep_performance': whoopSleepPerformance(
          tstMin: _numOrNull(d['tst_min']),
          needMin: chain[i].needMin,
          efficiencyPct: _numOrNull(d['efficiency']),
          consistencyPct: c,
        ),
      };
    }
  }
  // typical wake clock-minute + efficiency from recent days (medians).
  final wakeMins = <double>[
    for (final d in days)
      if (d['wake_sec'] != null) _localTodMin((d['wake_sec'] as num).toInt()),
  ];
  final effs = <double>[for (final d in days) ?_numOrNull(d['efficiency'])];
  final typicalWakeMin = _median(wakeMins);
  // The habit itself, for the planner's "stay consistent": the median bedtime
  // and wake time of the last 7 recorded nights, on a noon-to-noon clock so a
  // 23:30 and a 00:30 night average to midnight, not to noon. Three nights at
  // least, as WHOOP's own planner asks; under that it is absent.
  final recentWindows =
      windows.length > 7 ? windows.sublist(windows.length - 7) : windows;
  final habitBedMin = recentWindows.length < 3
      ? null
      : _median([for (final w in recentWindows) w.onset])! % 1440;
  final habitWakeMin = recentWindows.length < 3
      ? null
      : _median([for (final w in recentWindows) w.wake])! % 1440;
  // NO INVENTED 88 %. Bedtime is "wake − need ÷ efficiency", so a substituted
  // efficiency moves the recommendation by real minutes (at a need of 8 h, 88 %
  // vs a true 95 % is 36 min of bedtime the user did not need to give up). A
  // user with no measured efficiency yet gets no recommendation — the same rule
  // that already makes `need` itself absent without a personal OSD.
  final typicalEff = _median(effs);
  final bedtime = (need.present && typicalWakeMin != null && typicalEff != null)
      ? ana.recommendedBedtime(
          needSec: need.value!.needSec,
          typicalWakeMinOfDay: typicalWakeMin,
          typicalEfficiencyPct: typicalEff,
        )
      : ana.Metric<ana.BedtimeRec>.absent(
          tier: ana.Tier.estimate,
          inputs_used: const ['sleep_need', 'wake_time', 'efficiency'],
          note: !need.present
              ? need.note
              : typicalWakeMin == null
              ? needInputNote('wake_time')
              : needInputNote('efficiency'),
        );
  // Same efficiency as the bedtime above, by construction — the two ends of one
  // night must be backed off the same time-in-bed. `bedtime.present` already
  // implies `typicalEff != null`; the check is here so the compiler agrees.
  final wakeRec = (need.present && bedtime.present && typicalEff != null)
      ? ana.recommendedWake(
          bedtimeMinOfDay: bedtime.value!.bedtimeMinOfDay,
          needSec: need.value!.needSec,
          typicalEfficiencyPct: typicalEff,
        )
      : ana.Metric<ana.WakeRec>.absent(
          tier: ana.Tier.estimate,
          inputs_used: const ['sleep_need', 'bedtime', 'efficiency'],
          note: !need.present
              ? need.note
              : !bedtime.present
              ? bedtime.note
              : needInputNote('efficiency'),
        );

  // ── STRAIN COACH: today's target from today's recovery (WHOOP sizes it
  //    from recovery, not from past load; whoopStrainTarget).
  // `_todayNum` is the stamped read: on a day whose derive has not run yet
  // there is no recovery, and the target is absent rather than built from
  // yesterday's readiness, which is the outcome the screens already render.
  final recordedRec = _todayNum(days, 'readiness');
  // "I feel ill" (the user's own word, IllnessMode): today's target is the
  // recover band whatever the night scored, until they feel well again.
  final illUntil = profile['ill_until'];
  final todayDate = days.isEmpty ? null : days.last['date'] as String?;
  final ill = illUntil is String &&
      todayDate != null &&
      days.last['is_today'] == true &&
      todayDate.compareTo(illUntil) <= 0;
  final recToday = ill && recordedRec != null
      ? math.min(recordedRec, kWhoopRecoveryRedBelow - 1)
      : recordedRec;
  final tgt = whoopStrainTarget(recToday);
  final strainTgt = tgt == null
      ? const ana.Metric<ana.StrainTarget>.absent(
          tier: ana.Tier.estimate, inputs_used: ['recovery'])
      : ana.Metric<ana.StrainTarget>(
          value: ana.StrainTarget(
            targetMin: tgt.lo,
            targetMax: tgt.hi,
            band: recToday! < kWhoopRecoveryRedBelow
                ? 'recover'
                : recToday < kWhoopRecoveryGreenFrom
                    ? 'maintain'
                    : 'push',
            rationale: ill
                ? 'Kept easy while you feel ill.'
                : "Target sized by today's recovery.",
          ),
          confidence: 0.6,
          tier: ana.Tier.estimate,
          inputs_used: const ['recovery'],
        );

  // VO₂max and Fitness Age used to be computed here. Both are DELETED, not
  // disabled. `maxHr` was a constant per user and `vo2maxEstimate` returned
  // 15.3·maxHr/restingHr, so the app's VO₂max was exactly k/RHR — the RHR chart
  // with a different unit on the axis. `physiologicalAge` then subtracted
  // (vo2max−35)/5 AND added (rhr−60)/6: the same variable, the same direction,
  // counted twice, with divisors chosen by nobody. There is no honest version
  // as a number — not in years, not in mL/kg/min, and not as a trend — and a
  // submaximal estimate is 13-15 % MAPE, i.e. the same class of thing.

  // ── the entry every ALERT surface reads: the newest SCORED night ─────────
  // `.last` is today's row, whose alert inputs `settled()` withholds until its
  // overnight is complete — and a withheld night is green / unflagged / normal
  // by construction, so publishing `.last` published "nothing to report" on
  // every pass. The same holds for a settled day with no overnight inputs (a
  // day worn only in daytime): each family holds it at its quiet state, and
  // publishing it would hide a run that is still open. So each family
  // publishes the newest settled night that carried ITS inputs (illness: the
  // nightly RHR; anomaly: the ≥2 features it needs to score a night;
  // temperature: the skin-temperature z). Outputs are parallel to `dates`.
  // The entry carries its OWN `date`; consumers must date findings with it,
  // never with `recent.last`.
  int? newestScored(bool Function(int i) hasInput) {
    for (var i = n - 1; i >= 0; i--) {
      if (!unsettled[i] && hasInput(i)) return i;
    }
    return null; // nothing settled and scored → no verdict, not a green one
  }

  T? at<T>(List<T> out, int? i) => (i == null || i >= out.length) ? null : out[i];
  final latestIllness = at(illness, newestScored((i) => rhrList[i] != null));
  final latestAnomaly = at(
    anomaly,
    newestScored((i) =>
        [rhrList[i], rmssdList[i], tempList[i], respList[i]]
            .where((v) => v != null)
            .length >=
        2),
  );
  final latestTemp = at(tempIllness, newestScored((i) => tempList[i] != null));

  // per-day flags (for notifications / trends): asleep/illness/anomaly/temp,
  // plus the nightly RESTING HR the "your resting HR trend shifted" CUSUM
  // notification reads back off these rows. That consumer
  // (`DerivationEngine._runNotifications`) needed `r['rhr']` and this builder
  // never emitted it, so its series was always empty, its `length >= 10` gate
  // never passed, and the notification was dead code. The value is already
  // computed right here (`rhrList`, parallel to `dates`) — emit it rather than
  // delete a wanted feature. Null stays null (the consumer filters on `is num`).
  //
  // The rhr here is deliberately RAW (not `settled`) — the trend wants today's
  // partial value. The flag travels with it so the one consumer that fires an
  // ALERT off the latest value can stand down on a half-drained night instead
  // of announcing a trend shift that corrects an hour later.
  final recent = <Map<String, dynamic>>[];
  for (var i = 0; i < n; i++) {
    recent.add({
      'date': dates[i],
      'rhr': rhrList[i],
      'unsettled': unsettled[i],
      'illness': i < illness.length && illness[i].state == ana.IllnessState.red,
      'anomaly': i < anomaly.length && anomaly[i].flagged,
      'temp':
          i < tempIllness.length &&
          tempIllness[i].flag == ana.TempFlag.elevated,
    });
  }

  return <String, dynamic>{
    'computed_at_marker': true,
    'n_days': n,
    'illness': latestIllness?.toJson(),
    'anomaly': latestAnomaly?.toJson(),
    'temp_illness': latestTemp?.toJson(),
    'load': {
      ...load.toJson((v) => v.toJson()),
      if (loadWeekAgo != null) 'week_ago': loadWeekAgo.toJson(),
    },
    // `value.pairs[]` carries the two night labels (SLP-08) alongside the
    // headline SRI — same arithmetic, decomposed.
    'regularity': sriJson,
    'overreaching': overreaching.toJson((v) => v.toJson()),
    'session_cost': {
      'rhr': morningEffects('rhr', rhrList),
      'rmssd': morningEffects('rmssd', rmssdList),
    },
    'social_jetlag': socialJetlag.toJson((v) => v.toJson()),
    'chronotype': chronotype.toJson((v) => v.toJson()),
    // IS / IV / RA / L5 / M10 (van Someren 1999) and the single-component
    // 24 h cosinor (Halberg/Nelson 1979). Both are ordinary Metric envelopes,
    // absent with a `need_baseline:` note until enough COMPLETE days exist.
    'circadian_rhythm': circadian.np,
    'circadian_cosinor': circadian.cosinor,
    // How the two above were fed: the run of consecutive fully-covered days
    // that was admitted, and the phase reference. Lets the UI say "5 of 7
    // nights" without re-deriving it from the note.
    'circadian_coverage': circadian.coverage,
    'sleep_debt': sleepDebt.toJson((v) => v.toJson()),
    'readiness_glassbox': glassBox.toJson((v) => v.toJson()),
    'brv': brv.toJson((v) => v.toJson()),
    // ── Coaching + fitness (forward-looking, today) ──
    'sleep_coach': <String, dynamic>{
      'need': need.toJson((v) => v.toJson()),
      // Minutes the nap credit ACTUALLY removed from `need` — not the raw nap
      // minutes, which the clamp can partly swallow. Lets the card show the
      // adjustment instead of applying it invisibly. Null means today produced
      // no nap reading, which is different from a confident zero: the UI must
      // not render "−0m" for "we do not know".
      'nap_credit_min': appliedNapCreditMin,
      // Minutes the strain bonus ACTUALLY added to `need`, same measure-what-
      // was-applied rule as `nap_credit_min` (the clamp can swallow part of it).
      // Null means today produced no strain reading — NOT a rest day. The UI
      // must not render "+0m" for "we do not know", and the missing bonus is
      // worth up to 45 min of need.
      'strain_bonus_min': appliedStrainBonusMin,
      'performance': perf.toJson((v) => v.toJson()),
      // The debt carried into tonight (minutes), last night's own need, and
      // WHOOP's 4-night Sleep Consistency for last night. Null: not known.
      'debt_min': tonight?.debtMin,
      'last_night_need_min': lastNight?.needMin,
      'consistency': consistency,
      'bedtime': bedtime.toJson((v) => v.toJson()),
      'wake': wakeRec.toJson((v) => v.toJson()),
      // Clock minutes of the usual bedtime and wake time (see above). Null
      // under three recorded nights.
      'habit_bed_min': habitBedMin,
      'habit_wake_min': habitWakeMin,
    },
    'strain_coach': strainTgt.toJson((v) => v.toJson()),
    'percentiles': percentiles,
    'recent': recent,
  };
}

// ── helpers (all pure) ───────────────────────────────────────────────────────

double? _numOrNull(Object? v) => v is num ? v.toDouble() : null;

/// The sleep-coach figures worth a daily history, read off a built bundle:
/// tonight's need and the debt carried into it (minutes), and last night's
/// own need, WHOOP Sleep Performance and Sleep Consistency.
/// Absent envelopes are null, never 0 — `metric_series` stores the null so a
/// day whose need went absent does not keep an earlier pass's value.
Map<String, double?> sleepCoachDaySeries(Map<String, dynamic> bundle) {
  Map? valueOf(Object? env) =>
      env is Map && env['value'] is Map ? env['value'] as Map : null;
  final coach = bundle['sleep_coach'];
  final needSec = _numOrNull(valueOf(coach is Map ? coach['need'] : null)?['need_sec']);
  final debtMin = _numOrNull(coach is Map ? coach['debt_min'] : null);
  final perf = valueOf(coach is Map ? coach['performance'] : null)?['pct'];
  return {
    'sleep_need_min': needSec == null ? null : needSec / 60,
    'sleep_debt_min': debtMin,
    'sleep_last_need_min':
        _numOrNull(coach is Map ? coach['last_night_need_min'] : null),
    'sleep_performance': _numOrNull(perf),
    'sleep_consistency': _numOrNull(coach is Map ? coach['consistency'] : null),
  };
}

/// Make [value] safe to hand to `jsonEncode`, dropping only the leaves that are
/// not.
///
/// ONE bad leaf used to destroy the WHOLE cross-day artifact. `jsonEncode`
/// throws `JsonUnsupportedObjectError` on a NaN or an Infinity, and the only
/// caller wrapped the encode in a catch that logged and returned — so a single
/// non-finite double took illness, anomaly, CTL/ATL/TSB, chronotype, the sleep
/// coach, VO₂max and every percentile down with it, silently, for as long as
/// the field stayed non-finite. That is not a hypothetical: an input with too
/// little history emitted `double.nan` as its percentile, which is every user's
/// first week.
///
/// The artifact is a bag of independent metrics, so it must degrade one field
/// at a time. A non-finite number, or anything else JSON cannot represent,
/// becomes `null` — which every reader here already means as ABSENT — and its
/// dotted path is appended to [droppedPaths] so the loss is recorded rather
/// than inferred.
Object? sanitizeForJson(
  Object? value,
  List<String> droppedPaths, {
  String path = '',
}) {
  if (value == null || value is bool || value is String) return value;
  if (value is num) {
    if (value is int) return value;
    if (value.isFinite) return value;
    droppedPaths.add(path.isEmpty ? '<root>' : path);
    return null;
  }
  if (value is Map) {
    final out = <String, dynamic>{};
    for (final e in value.entries) {
      final k = e.key;
      // A non-String key cannot be a JSON object key at all; keeping the value
      // under a stringified key would invent a field name, so drop the pair.
      if (k is! String) {
        droppedPaths.add(path.isEmpty ? '<key:$k>' : '$path.<key:$k>');
        continue;
      }
      out[k] = sanitizeForJson(
        e.value,
        droppedPaths,
        path: path.isEmpty ? k : '$path.$k',
      );
    }
    return out;
  }
  if (value is List) {
    return [
      for (var i = 0; i < value.length; i++)
        sanitizeForJson(value[i], droppedPaths, path: '$path[$i]'),
    ];
  }
  // Anything else (a DateTime, an un-`toJson`ed model, …) has no JSON form.
  droppedPaths.add(path.isEmpty ? '<root>' : path);
  return null;
}

/// Local wall-clock minute-of-day [0,1440) for an epoch SECOND. Uses a local
/// DateTime (the isolate inherits the device timezone) so clock times match what
/// the user sees — NOT the UTC `% 86400` time-of-day. Deterministic given the
/// system zone (same property the file's existing DateTime.parse(date) relies on).
double _localTodMin(int epochSec) {
  final t = DateTime.fromMillisecondsSinceEpoch(epochSec * 1000);
  return t.hour * 60.0 + t.minute + t.second / 60.0;
}

double? _mean(List<double> xs) {
  if (xs.isEmpty) return null;
  var s = 0.0;
  for (final x in xs) {
    s += x;
  }
  return s / xs.length;
}

/// Median of present values (null when empty). Pure.
double? _median(List<double> xs) {
  if (xs.isEmpty) return null;
  final s = [...xs]..sort();
  final mid = s.length ~/ 2;
  return s.length.isOdd ? s[mid] : (s[mid - 1] + s[mid]) / 2.0;
}

/// The value of [key] on the MOST RECENT day only, or null if that day did not
/// produce one.
///
/// Unlike a walk back to the last non-null, this never reaches back to an earlier day. For a
/// TODAY-scoped quantity that is the difference between "we have no reading"
/// and a fabricated one: a backward walk over 'nap_min' would credit YESTERDAY's
/// naps against tonight's sleep need whenever today's nap detection abstained,
/// which is imputation (AGENTS §3.3) and always errs toward recommending less
/// sleep than the user needs.
/// Requires the last record to be explicitly stamped `is_today` (see
/// `_refreshCrossDayInputArtifact`). Taking `days.last` positionally is not
/// enough: on a day with no derived row yet, the most recent record IS
/// yesterday, so a positional read reproduces the very imputation this replaces.
/// Whether row [a] is the calendar day right before row [b].
bool _isDayBefore(Map<String, dynamic> a, Map<String, dynamic> b) {
  final day = b['date'];
  return day is String && a['date'] == dayLabelBefore(day, 1);
}

double? _todayNum(List<Map<String, dynamic>> days, String key) {
  if (days.isEmpty) return null;
  final last = days.last;
  if (last['is_today'] != true) return null;
  return _numOrNull(last[key]);
}

/// Sat/Sun => free day. We lack a real work/free calendar; the weekday split is
/// an explicit approximation (DateTime.parse is a pure function of the string).
bool _isFreeDay(String? date) {
  if (date == null || date.isEmpty) return false;
  final dt = DateTime.tryParse(date);
  if (dt == null) return false;
  return dt.weekday == DateTime.saturday || dt.weekday == DateTime.sunday;
}

/// Per-night "is this date in the SECOND HALF of the cycle it belongs to",
/// parallel to [dates]. All-false when there is nothing to count from.
///
/// Each date walks back to its NEAREST PRECEDING logged start — NOT through
/// `getCycle`, which counts from the LAST start only and therefore produces
/// nonsense for every historical day. The cycle's length is the gap to the NEXT
/// logged start; the still-open cycle uses the median of her own completed
/// gaps, and with fewer than two completed cycles there is no length to use, so
/// the open cycle contributes nothing rather than a guess.
///
/// A date more than 1.5 cycles past its start is a lapse in logging, not a
/// four-week luteal phase — it stops counting.
List<bool> _lutealFlags(List<String> dates, List<String> cycleStartDates) {
  final out = List<bool>.filled(dates.length, false);
  final starts = <DateTime>[
    for (final s in cycleStartDates) ?DateTime.tryParse(s),
  ]..sort();
  if (starts.isEmpty) return out;

  final gaps = <double>[
    for (var i = 1; i < starts.length; i++)
      starts[i].difference(starts[i - 1]).inDays.toDouble(),
  ].where((g) => g >= 15 && g <= 60).toList();
  final medianGap = _median(gaps);

  for (var i = 0; i < dates.length; i++) {
    final d = DateTime.tryParse(dates[i]);
    if (d == null) continue;
    // Nearest PRECEDING start (inclusive: the start day is cycle day 1).
    var si = -1;
    for (var k = 0; k < starts.length; k++) {
      if (starts[k].isAfter(d)) break;
      si = k;
    }
    if (si < 0) continue; // before she ever logged — nothing to count from
    final elapsed = d.difference(starts[si]).inDays;
    // Closed cycle → its own measured length. Open cycle → her median, if she
    // has one.
    final len = si + 1 < starts.length
        ? starts[si + 1].difference(starts[si]).inDays.toDouble()
        : medianGap;
    if (len == null || len < 15) continue;
    if (elapsed > 1.5 * len) continue; // stale log, not a long luteal phase
    if (elapsed >= len / 2) out[i] = true;
  }
  return out;
}

/// Guard on how far [_denseDailyTrimp] will densify. Past this the input is not
/// a plausible recent-history window (a corrupt/absurd date), so we fall back to
/// the raw per-row series rather than allocating an unbounded list.
const int _maxDenseTrimpDays = 400;

/// A DENSE per-calendar-day TRIMP series (oldest→newest) over the span covered
/// by [dates], with every unloaded or unobserved day contributing a 0 impulse.
///
/// [dates] and [trimps] are parallel (one entry per derived day, oldest first);
/// [dates] may skip calendar days entirely (an underived day has no row).
/// PURE: `DateTime.parse` / `DateTime(y, m, d + 1)` are deterministic functions
/// of the input strings, and the day-step normalizes DST-length days correctly.
List<double> _denseDailyTrimp(List<String> dates, List<double?> trimps) {
  // NO observed load at all is not "a run of zero-load days" — it is no load
  // history. Densifying it would hand the EWMA a synthetic all-zero series and
  // turn "we have never seen a workout" into a confident CTL/ATL/TSB of 0,
  // which is the fabrication this whole pass exists to remove. Abstain by
  // handing back an empty series and let the load model decline.
  if (!trimps.any((t) => t != null)) return const <double>[];
  // The series starts at the first day load was MEASURED. The days before it
  // (imported history with a strain but no TRIMP, the days before the band
  // was worn) are unknown, not rest: counting them as 0-load days held the
  // 42-day chronic load near zero while the 7-day acute load filled in a
  // week, so a new user read as overreaching (acute ÷ chronic past 2) with
  // training readiness's load factor at 0. Gaps AFTER it stay rest days.
  String? firstLoaded;
  for (var i = 0; i < dates.length && i < trimps.length; i++) {
    final date = dates[i];
    if (trimps[i] == null || DateTime.tryParse(date) == null) continue;
    if (firstLoaded == null || date.compareTo(firstLoaded) < 0) {
      firstLoaded = date;
    }
  }
  final byDate = <String, double>{};
  String? first, last;
  for (var i = 0; i < dates.length && i < trimps.length; i++) {
    final date = dates[i];
    if (date.isEmpty || DateTime.tryParse(date) == null) continue;
    if (firstLoaded != null && date.compareTo(firstLoaded) < 0) continue;
    byDate[date] = trimps[i] ?? 0.0;
    first ??= date;
    if (last == null || date.compareTo(last) > 0) last = date;
    if (date.compareTo(first) < 0) first = date;
  }
  if (first == null || last == null) return const <double>[];
  final start = DateTime.parse(first);
  final end = DateTime.parse(last);
  final out = <double>[];
  var cursor = DateTime(start.year, start.month, start.day);
  final stop = DateTime(end.year, end.month, end.day);
  while (!cursor.isAfter(stop)) {
    if (out.length >= _maxDenseTrimpDays) {
      // Implausible span — don't densify; the honest per-row series is better
      // than an arbitrarily long zero-padded one.
      return [for (final v in trimps) v ?? 0.0];
    }
    out.add(byDate[dayLabelOf(cursor)] ?? 0.0);
    cursor = DateTime(cursor.year, cursor.month, cursor.day + 1);
  }
  return out;
}

/// Absolute value of each present element (used to orient skin-temp by |z|).
List<double?> _absList(List<double?> xs) => [for (final v in xs) v?.abs()];

/// percentile-of-you JSON for the LAST value vs the all-but-last history.
/// Returns the honest absent envelope when there is no last value / no history.
///
/// [better] is which end of the scale is the GOOD end — it decides the label
/// ("among your best" vs "among your worst"), not the percentile. Getting it
/// wrong inverts the sentence the user reads: a resting HR in the 95th
/// percentile is the user's WORST night, not their best.
Map<String, dynamic> _pctOfYou(List<double?> series, ana.Better better) {
  if (series.isEmpty || series.last == null) {
    // No value tonight -> absent envelope (the package's own shape).
    return ana
        .percentileOfYou(double.nan, const <double>[], better: better)
        .toJson((v) => v.toJson());
  }
  final value = series.last!;
  final history = <double>[
    for (var i = 0; i < series.length - 1; i++)
      if (series[i] != null) series[i]!,
  ];
  return ana
      .percentileOfYou(value, history, better: better)
      .toJson((v) => v.toJson());
}

/// Build a GlassBoxInput for the LAST value vs the all-but-last history. Returns
/// null when there is no value tonight (so the input is simply absent — the
/// package reweights over the inputs that ARE present, never zero-filling).
ana.GlassBoxInput? _glassInput(
  String label,
  List<double?> series,
  double weight, {
  required bool lowerIsBetter,
  double quantum = 0,
}) {
  if (series.isEmpty || series.last == null) return null;
  final history = <double>[
    for (var i = 0; i < series.length - 1; i++)
      if (series[i] != null) series[i]!,
  ];
  return ana.GlassBoxInput(
    label: label,
    value: series.last!,
    history: history,
    weight: weight,
    lowerIsBetter: lowerIsBetter,
    quantum: quantum,
  );
}

/// Minimum consecutive fully-covered days for the nonparametric battery.
///
/// IS is a between-day statistic: it asks how reproducible your 24 h profile is
/// from one day to the next, and it cannot answer that from two days. Seven is
/// the standard actigraphy recording protocol behind the published IS/IV/RA
/// reference ranges (van Someren 1999), so anything shorter would be scored
/// against norms it does not belong to.
const int kCircadianNpMinDays = 7;

/// Minimum consecutive fully-covered days for the 24 h cosinor.
///
/// A single day fits three parameters through 24 points and will always return
/// SOME amplitude and acrophase — including from noise. Three days is the point
/// at which a stable phase estimate is a claim about the person rather than
/// about one day's shape. (`cosinor` separately enforces ≥8 points and reports
/// the ADJUSTED R², so overfitting is already penalised in the fit itself.)
const int kCircadianCosinorMinDays = 3;

/// The circadian block: two envelopes plus what fed them.
typedef _Circadian = ({
  Map<String, dynamic> np,
  Map<String, dynamic> cosinor,
  Map<String, dynamic> coverage,
});

/// Nonparametric circadian metrics + a 24 h cosinor over the HOURLY HR profile.
///
/// INPUT HONESTY. The textbook input is continuous accelerometry (ENMO), and we
/// cannot use it: the 1 Hz substrate is pruned at `rawRetentionDays`, so no
/// multi-day accel series exists to analyse. What survives is `day_result`,
/// which is never pruned, and the per-day hourly HR profile stored on it.
/// `circadianNonparametric` names an HR series as an accepted input alongside
/// activity, and HR carries the same circadian rhythm the battery measures —
/// but M10/L5 are then the most- and least-ACTIVE-HR windows, not step counts,
/// and RA is an HR amplitude ratio. The note on each envelope says so. Skin
/// temperature is deliberately NOT used: the only stored temperature channel is
/// `skin_temp_raw`, which is not a temperature.
///
/// DAY ADMISSION. A day enters only when all 24 local-hour bins are covered
/// (≥5 real minutes each, enforced upstream in `_hourlyHrProfile`). Missing hours
/// are never filled — an imputed hour is exactly the kind of smooth, regular
/// signal IS is designed to reward, so imputation would manufacture rhythm
/// strength out of missing data. Only the LONGEST RUN of calendar-consecutive
/// admitted days is used (ties go to the more recent one), because IV differences
/// successive epochs and a jump across a multi-day gap is not a real hour-to-hour
/// transition. `first_day`/`last_day` in the coverage block date that run.
///
/// (A spring-forward day has 23 local hours, so one bin can never be covered and
/// the day is excluded. That is the honest outcome; it costs one day, twice a year.)
_Circadian _crossDayCircadian(List<Map<String, dynamic>> days) {
  const inputs = ['hourly_hr_epochs'];
  const epochsPerDay = 24;

  // LONGEST run of calendar-consecutive days with a complete 24 h profile —
  // not the trailing one.
  //
  // This used to keep only the run alive when the loop ended, and TODAY IS
  // ALWAYS INCOMPLETE: `days` carries today flagged `unsettled` rather than
  // dropped, and today cannot have 24 covered local hours until midnight. So the
  // final day always cleared the run and `have` was 0 every day, forever — IS/IV
  // and the cosinor were absent permanently while the note claimed `have=0`
  // about a corpus with 88–97 % daily coverage. That note was a false statement
  // about the user's own data. Measured on the real gen4 export: 08-08..08-12 is
  // a 5-day run, 08-13 fails (22/24 bins), 08-14 passes, 08-15 fails — shipped
  // have=0, correct have=5.
  final run = <List<double>>[];
  final best = <List<double>>[];
  String? runFirstDate;
  String? bestFirstDate;
  String? bestLastDate;
  String? prevDate;
  void keepBest() {
    // `>=` so that on a tie the MORE RECENT run wins — a circadian profile is
    // about how the user lives now.
    if (run.isNotEmpty && run.length >= best.length) {
      best
        ..clear()
        ..addAll(run);
      bestFirstDate = runFirstDate;
      bestLastDate = prevDate;
    }
  }

  for (final d in days) {
    final date = d['date'] as String?;
    final profile = _completeHourlyProfile(d['hourly_hr']);
    if (date == null || profile == null) {
      keepBest();
      run.clear();
      runFirstDate = null;
      prevDate = null;
      continue;
    }
    if (prevDate != null && !_isNextDay(prevDate, date)) {
      keepBest();
      run.clear();
      runFirstDate = null;
    }
    if (run.isEmpty) runFirstDate = date;
    run.add(profile);
    prevDate = date;
  }
  keepBest();

  final have = best.length;
  final x = <double>[for (final day in best) ...day];

  final np = have >= kCircadianNpMinDays
      ? ana.circadianNonparametric(x, epochsPerDay)
      : ana.Metric<ana.CircadianNp>.absent(
          tier: ana.Tier.high,
          inputs_used: inputs,
          note: ana.needBaselineNote(have: have, need: kCircadianNpMinDays),
        );

  // Cosinor time base: the run is consecutive by construction, so element i is
  // exactly i hours after the run's first midnight — and hour-of-day is `i % 24`,
  // which is what makes the acrophase readable as a clock time.
  final cos = have >= kCircadianCosinorMinDays
      ? ana.cosinor([for (var i = 0; i < x.length; i++) i.toDouble()], x)
      : ana.Metric<ana.CosinorFit>.absent(
          tier: ana.Tier.high,
          inputs_used: inputs,
          note: ana.needBaselineNote(
            have: have,
            need: kCircadianCosinorMinDays,
          ),
        );

  return (
    np: _withInputNote(np.toJson((v) => v.toJson())),
    cosinor: _withInputNote(cos.toJson((v) => v.toJson())),
    coverage: <String, dynamic>{
      'days_used': have,
      'days_need_np': kCircadianNpMinDays,
      'days_need_cosinor': kCircadianCosinorMinDays,
      'first_day': bestFirstDate,
      'last_day': bestLastDate,
      'signal': 'hourly_hr',
    },
  );
}

/// Append the substrate caveat to an envelope's note, so the claim never leaves
/// this file without saying what it was computed FROM.
Map<String, dynamic> _withInputNote(Map<String, dynamic> envelope) {
  const caveat = 'computed on hourly HEART-RATE means, not accelerometry '
      '(no multi-day accel survives raw pruning): M10/L5 are the highest- and '
      'lowest-HR windows and RA is an HR amplitude ratio';
  final existing = envelope['note'];
  // Never overwrite a `need_baseline:` note — the edge parses it verbatim.
  if (existing is String && existing.startsWith('need_baseline:')) {
    return envelope;
  }
  envelope['note'] = existing is String && existing.isNotEmpty
      ? '$existing; $caveat'
      : caveat;
  return envelope;
}

/// The day's 24 hourly means, or null if ANY hour is uncovered. No imputation.
List<double>? _completeHourlyProfile(Object? hourly) {
  if (hourly is! List || hourly.length != 24) return null;
  final out = <double>[];
  for (final v in hourly) {
    if (v is! num) return null; // null hour ⇒ day not admitted
    out.add(v.toDouble());
  }
  return out;
}

/// Is [b] the calendar day immediately after [a] ('YYYY-MM-DD')?
///
/// Parsed as UTC on purpose: these are date LABELS, and local parsing makes a
/// DST day 23 or 25 hours long, which rounds `inDays` to 0 or 2 and would break
/// a run that is genuinely consecutive.
bool _isNextDay(String a, String b) {
  final da = DateTime.tryParse('${a}T00:00:00Z');
  final db = DateTime.tryParse('${b}T00:00:00Z');
  if (da == null || db == null) return false;
  return db.difference(da).inDays == 1;
}

/// Reconstruct a per-minute asleep series for each day on a 1440-epoch grid from
/// the day's hypnogram (stage != 'wake' within [onset,wake] => asleep; minutes
/// with no hypnogram coverage => valid=false), concatenate across days, then run
/// the true Phillips SRI. If too few covered days, the package returns absent.
///
/// The SRI compares grid d-1 with grid d as if they were 24 h apart, so a
/// gap of missing calendar days gets one all-invalid grid rather than letting
/// the nights either side of it pair up. Returns the date of every grid, padding
/// included, since `SriPair.dayIndex` indexes those grids, not [days].
(ana.Metric<ana.SriResult>, List<String>) _crossDaySri(
    List<Map<String, dynamic>> days) {
  const epochsPerDay = 1440; // 1-minute epochs over 24 h
  final sleepWake = <bool>[];
  final valid = <bool>[];
  final gridDates = <String>[];

  for (final d in days) {
    final date = (d['date'] as String?) ?? '';
    if (gridDates.isNotEmpty) {
      final prev = DateTime.tryParse('${gridDates.last}T00:00:00Z');
      final cur = DateTime.tryParse('${date}T00:00:00Z');
      final gap = prev == null || cur == null ? 1 : cur.difference(prev).inDays;
      // One all-invalid grid already breaks the pair, so a gap of any length
      // pads ONE grid. The day list is the newest 90 rows, not 90 calendar
      // days: padding every missing day of a months-long break would allocate
      // 1440-epoch grids for all of it. The pad never surfaces in a pair (it
      // has no valid minutes), so its date is only a placeholder.
      for (var k = 1; k < math.min(gap, 2); k++) {
        final pad = prev!.add(Duration(days: k));
        gridDates.add(pad.toIso8601String().substring(0, 10));
        sleepWake.addAll(List<bool>.filled(epochsPerDay, false));
        valid.addAll(List<bool>.filled(epochsPerDay, false));
      }
    }
    gridDates.add(date);
    // Fresh blank day grid (all wake, all invalid until covered).
    final asleep = List<bool>.filled(epochsPerDay, false);
    final cov = List<bool>.filled(epochsPerDay, false);

    final hyp = d['hypnogram'];
    if (hyp is List) {
      for (final seg in hyp) {
        if (seg is! Map) continue;
        final start = (seg['start'] as num?)?.toDouble();
        final end = (seg['end'] as num?)?.toDouble();
        final stage = seg['stage'] as String?;
        if (start == null || end == null) continue;
        // Segment bounds are epoch SECONDS; map to clock-minute-of-day [0,1440).
        // this was using `start % 86400` directly, which is the UTC
        // time-of-day, not the user's wall clock - the exact mistake
        // _localTodMin (right here in this same file, used correctly at
        // line ~100) already exists to avoid.
        final startMin = _localTodMin(start.round()).floor();
        // end is exclusive of the segment's trailing edge; cover [start,end).
        // Its length is the time that PASSED, not the difference of two clock
        // readings: across the repeated hour of a fall-back night 01:50 → 01:10
        // read as a wrap and marked nearly the whole day asleep. An end past
        // 1440 (a segment crossing local midnight) wraps onto the grid below.
        final startSecOfDay = (_localTodMin(start.round()) * 60).round();
        final endMin =
            (startSecOfDay + end.round() - start.round() + 59) ~/ 60;
        final span = math.min(endMin - startMin, epochsPerDay);
        // 'unobserved' is the band seeing nothing (off wrist, lost contact):
        // neither asleep nor awake, so those minutes stay uncovered.
        if (stage == 'unobserved') continue;
        final asleepSeg = stage != null && stage != 'wake';
        for (var k = 0; k < span; k++) {
          final m = (startMin + k) % epochsPerDay;
          cov[m] = true;
          if (asleepSeg) asleep[m] = true;
        }
      }
    }
    sleepWake.addAll(asleep);
    valid.addAll(cov);
  }

  // SLP-08's per-pair floor. The analytics default is half a clock day (720
  // minutes), which is right for a grid built from continuous actigraphy and
  // UNREACHABLE on this one: `cov` is only set inside a hypnogram segment, so
  // an ordinary 8 h night marks 480 minutes and a pair — which needs the minute
  // observed on BOTH days — tops out around that. Left at the default the pairs
  // list is empty for every user forever, which reads as "no irregular nights"
  // rather than as a floor nobody can clear.
  //
  // 240 is four hours of clock-aligned overlap on both nights. It still throws
  // out the half-unobserved weekend the floor exists for, and it does NOT move
  // the published SRI: every accepted epoch counts toward the total whether or
  // not its pair is emitted.
  final m =
      ana.phillipsSri(sleepWake, epochsPerDay, valid: valid, minPairCases: 240);
  final r = m.value;
  if (r == null) return (m, gridDates);
  // phillipsSri sizes `days` and confidence off the grid length, so every
  // padded (all-invalid) day above would count as a comparison. Size them off
  // the pairs actually observed on both days instead, same formula.
  var observed = 0;
  for (var d = 1; d < gridDates.length; d++) {
    for (var e = 0; e < epochsPerDay; e++) {
      if (valid[(d - 1) * epochsPerDay + e] && valid[d * epochsPerDay + e]) {
        observed++;
        break;
      }
    }
  }
  return (
    ana.Metric<ana.SriResult>(
      value: ana.SriResult(r.sri, observed + 1, r.cases, r.pairs),
      confidence: (observed / 7.0).clamp(0.3, 0.95),
      tier: m.tier,
      inputs_used: m.inputs_used,
      drivers: m.drivers,
      note: m.note,
    ),
    gridDates,
  );
}
