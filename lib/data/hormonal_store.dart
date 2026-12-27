// HORMONAL INSIGHTS STORE — what the cycle, pregnancy and lab screens keep.
//
// * Settings (on/off, mode, goal, contraception, the trend overlay, the
//   typical cycle length and symptoms given at setup) are a small JSON map in
//   Prefs: read on every frame of the screens, written by a tap.
// * Period and ovulation days live in `cycle_log`, the table the cycle maths
//   already reads: the first day of each run of period days is a `start`, the
//   rest are `period`, and a logged ovulation is `ovulation`.
// * Flow, cervical mucus and symptoms for a day are one `cycle_symptom` row:
//   `flow:<key>` and `mucus:<key>` tags beside the symptom names.
// * Lab tests (an uploaded or typed report: its name, when it was drawn and
//   which markers it holds) and pregnancies are two tables created on every
//   open, additive, so no schema version rides on them. Each lab VALUE stays
//   in `lab_result`, keyed on (marker, day drawn) as before.

import 'dart:convert';
import 'package:flutter/foundation.dart' show ValueNotifier;

import 'package:sqflite/sqflite.dart';

import '../state/prefs.dart';
import 'db.dart' show LocalDb;

// ─────────────────────────────── settings ──────────────────────────────────

/// What the hormonal-insights setup and settings screens decide.
class HormonalSettings {
  /// The feature is on (the Health card shows the cycle or pregnancy view).
  final bool on;

  /// Whether setup has been finished once.
  final bool setUp;

  /// 'menstruating', 'pregnant' or 'postpartum'.
  final String mode;

  /// Why they track: a key of [kCycleGoals].
  final String goal;

  /// A key of [kContraception].
  final String contraception;

  /// Show the cycle phase behind the trend graphs.
  final bool overlay;

  /// The typical cycle length given at setup, in days (21..45).
  final int cycleLength;

  /// Up to five symptoms they usually have.
  final List<String> typicalSymptoms;

  /// Cycle starts (yyyy-MM-dd) hidden from history and predictions.
  final List<String> hidden;

  const HormonalSettings({
    this.on = false,
    this.setUp = false,
    this.mode = 'menstruating',
    this.goal = 'understand',
    this.contraception = 'none',
    this.overlay = true,
    this.cycleLength = 28,
    this.typicalSymptoms = const [],
    this.hidden = const [],
  });

  bool get pregnant => mode == 'pregnant' || mode == 'postpartum';

  HormonalSettings copyWith({
    bool? on,
    bool? setUp,
    String? mode,
    String? goal,
    String? contraception,
    bool? overlay,
    int? cycleLength,
    List<String>? typicalSymptoms,
    List<String>? hidden,
  }) =>
      HormonalSettings(
        on: on ?? this.on,
        setUp: setUp ?? this.setUp,
        mode: mode ?? this.mode,
        goal: goal ?? this.goal,
        contraception: contraception ?? this.contraception,
        overlay: overlay ?? this.overlay,
        cycleLength: cycleLength ?? this.cycleLength,
        typicalSymptoms: typicalSymptoms ?? this.typicalSymptoms,
        hidden: hidden ?? this.hidden,
      );

  Map<String, Object?> toJson() => {
        'on': on,
        'set_up': setUp,
        'mode': mode,
        'goal': goal,
        'contraception': contraception,
        'overlay': overlay,
        'cycle_length': cycleLength,
        'typical_symptoms': typicalSymptoms,
        'hidden': hidden,
      };

  static HormonalSettings fromJson(Object? j) {
    if (j is! Map) return const HormonalSettings();
    List<String> strings(Object? v) =>
        [if (v is List) for (final s in v) '$s'];
    return HormonalSettings(
      on: j['on'] == true,
      setUp: j['set_up'] == true,
      mode: '${j['mode'] ?? 'menstruating'}',
      goal: '${j['goal'] ?? 'understand'}',
      contraception: '${j['contraception'] ?? 'none'}',
      overlay: j['overlay'] != false,
      cycleLength: ((j['cycle_length'] as num?)?.toInt() ?? 28).clamp(21, 45),
      typicalSymptoms: strings(j['typical_symptoms']),
      hidden: strings(j['hidden']),
    );
  }
}

/// Why they track their cycle (setup step 1 and the GOAL row).
const kCycleGoals = <(String, String)>[
  ('understand', 'Better understand my body'),
  ('condition', 'Manage a hormonal condition'),
  ('training', 'To optimize my training'),
  ('reproductive', 'Support my reproductive health goals'),
  ('perimenopause', 'Monitor perimenopause'),
  ('other', 'Something else'),
];

/// The GOAL row reads the goal as the reference does.
String goalLabel(String key) => switch (key) {
      'training' => 'Training optimization',
      'condition' => 'Hormonal condition',
      'reproductive' => 'Reproductive health',
      'perimenopause' => 'Perimenopause',
      _ => 'Cycle & symptom tracking',
    };

/// Contraception choices, in the setup's order.
const kContraception = <(String, String)>[
  ('pill', 'Birth control pills'),
  ('hormonal_iud', 'Hormonal IUD'),
  ('copper_iud', 'Copper IUD'),
  ('patch', 'Patches'),
  ('implant', 'Arm implant'),
  ('ring', 'Vaginal ring'),
  ('injection', 'Injections'),
  ('none', 'None of the above'),
];

String contraceptionLabel(String key) =>
    kContraception.where((c) => c.$1 == key).firstOrNull?.$2 ??
    'None of the above';

/// Hormonal contraception suppresses ovulation, so no phase is estimated.
bool contraceptionHormonal(String key) =>
    const {'pill', 'hormonal_iud', 'patch', 'implant', 'ring', 'injection'}
        .contains(key);

class HormonalPrefs {
  HormonalPrefs._();

  static const _key = 'hormonal.settings';

  static HormonalSettings get settings {
    final raw = Prefs.getString(_key, '');
    if (raw.isEmpty) return const HormonalSettings();
    try {
      return HormonalSettings.fromJson(jsonDecode(raw));
    } catch (_) {
      return const HormonalSettings();
    }
  }

  static void save(HormonalSettings s) {
    Prefs.setString(_key, jsonEncode(s.toJson()));
    _refreshHidden();
  }

  static const _hideKey = 'hormonal.hideScores';

  /// Whether Home hides its sleep and recovery scores: the followed
  /// pregnancy's "Hide metrics", honoured only while Hormonal Insights is on
  /// in postpartum mode.
  static bool get scoresHidden {
    final s = settings;
    return s.on && s.mode == 'postpartum' && Prefs.getBool(_hideKey, false);
  }

  /// [scoresHidden], for Home to listen to.
  static final scoresHiddenListenable = ValueNotifier<bool>(scoresHidden);

  static void _refreshHidden() => scoresHiddenListenable.value = scoresHidden;

  /// Mirrors the followed pregnancy's "Hide metrics" for [scoresHidden].
  static void setHideScores(bool on) {
    Prefs.setBool(_hideKey, on);
    _refreshHidden();
  }
}
// ─────────────────────────────── cycle days ────────────────────────────────

/// Flow choices for a day (the symptoms page's first tab).
const kFlows = <(String, String)>[
  ('none', 'No Flow'),
  ('light', 'Light Flow'),
  ('medium', 'Medium Flow'),
  ('heavy', 'Heavy Flow'),
  ('spotting', 'Spotting'),
];

/// Cervical mucus choices: key, name, what it looks like.
const kMucus = <(String, String, String)>[
  ('dry', 'Dry', 'No noticeable mucus'),
  ('egg_white', 'Egg White (Ovulating)', 'Clear and stretchy like raw egg whites'),
  ('glue', 'Glue-like', "Sticks to finger but doesn't stretch"),
  ('creamy', 'Creamy', 'Smooth, lotion-like, white or cloudy'),
  ('watery', 'Watery', 'Thin, clear, watery fluid'),
  ('pink', 'Pink, Brown, or Tan', 'Pink or brown spotting outside menstruation'),
  ('off', 'Something is Off', 'Chunky, strong odor, green/yellow/grey color'),
];

const kPhysicalSymptoms = [
  'Acne', 'Back Pain', 'Bloating', 'Body Odor Changes', 'Breast Growth',
  'Breast Tenderness', 'Chills', 'Constipation', 'Cravings', 'Diarrhea',
  'Dizziness', 'Fatigue', 'Gas', 'Headache', 'Hot Flashes',
  'Menstrual Cramps', 'Muscle/Body Aches', 'Nausea', 'Night Sweats',
  'Pelvic Pain', 'Vaginal Dryness',
];

const kMoodSymptoms = [
  'Anxiety', 'Brain Fog', 'Decreased Libido', 'Energy Level',
  'Increased Libido', 'Irritability', 'Mood Swings', 'Overwhelm',
  'Reduced Motivation', 'Sadness',
];

/// The symptoms the setup offers (step 7).
const kSetupSymptoms = [
  'Bloating', 'Headache', 'Menstrual Cramps', 'Vaginal Dryness',
  'Breast Growth', 'Increased Libido', 'Decreased Libido', 'Mood Swings',
  'Pelvic Pain', 'Energy Level', 'Brain Fog',
];

/// One day's log: flow, mucus and symptoms.
class DayLog {
  final String date;
  final String? flow, mucus;
  final List<String> symptoms;
  const DayLog(this.date, {this.flow, this.mucus, this.symptoms = const []});

  bool get isEmpty => flow == null && mucus == null && symptoms.isEmpty;

  List<String> toTags() => [
        if (flow != null) 'flow:$flow',
        if (mucus != null) 'mucus:$mucus',
        ...symptoms,
      ];

  static DayLog fromTags(String date, List<String> tags) {
    String? flow, mucus;
    final out = <String>[];
    for (final t in tags) {
      if (t.startsWith('flow:')) {
        flow = t.substring(5);
      } else if (t.startsWith('mucus:')) {
        mucus = t.substring(6);
      } else {
        out.add(t);
      }
    }
    return DayLog(date, flow: flow, mucus: mucus, symptoms: out);
  }
}

class CycleStore {
  CycleStore._();

  /// Every day logged as period, and every logged ovulation.
  static Future<({Set<String> period, Set<String> ovulation})> days() async {
    final period = <String>{}, ovulation = <String>{};
    for (final r in await LocalDb.cycleLogs()) {
      final d = r['date'] as String;
      switch (r['kind']) {
        case 'start' || 'period':
          period.add(d);
        case 'ovulation':
          ovulation.add(d);
      }
    }
    return (period: period, ovulation: ovulation);
  }

  /// Replaces the period days with [days]: each run's first day is a
  /// `start`, the rest `period`. Ovulation rows on other days are kept; one
  /// on a day now marked as period gives way to it.
  static Future<void> setPeriodDays(Set<String> days) async {
    final now = await CycleStore.days();
    final sorted = days.toList()..sort();
    for (final d in now.period) {
      if (!days.contains(d)) await LocalDb.deleteCycleLog(d);
    }
    DateTime? prev;
    for (final d in sorted) {
      final at = DateTime.parse(d);
      final run = prev != null &&
          DateTime(prev.year, prev.month, prev.day + 1) ==
              DateTime(at.year, at.month, at.day);
      await LocalDb.putCycleLog(d, run ? 'period' : 'start');
      prev = at;
    }
  }

  static Future<void> addPeriodDay(String day) async {
    final now = await days();
    await setPeriodDays({...now.period, day});
  }

  static Future<void> setOvulation(String day, bool on) async {
    final now = await days();
    if (on) {
      if (now.period.contains(day)) return;
      await LocalDb.putCycleLog(day, 'ovulation');
    } else if (now.ovulation.contains(day)) {
      await LocalDb.deleteCycleLog(day);
    }
  }

  /// Every day's flow, mucus and symptoms, newest first.
  static Future<List<DayLog>> logs() async => [
        for (final r in await LocalDb.cycleSymptoms())
          DayLog.fromTags(r['date'] as String, _tags(r['symptoms_json'])),
      ];

  static Future<DayLog> log(String day) async =>
      (await logs()).where((l) => l.date == day).firstOrNull ?? DayLog(day);

  /// Saves [log]. A flow other than none or spotting also marks the day as a
  /// period day, as logging flow does in the reference.
  static Future<void> saveLog(DayLog log) async {
    await LocalDb.putCycleSymptoms(log.date, log.toTags());
    final f = log.flow;
    if (f == 'light' || f == 'medium' || f == 'heavy') {
      await addPeriodDay(log.date);
    }
  }

  static List<String> _tags(Object? json) {
    try {
      final j = jsonDecode('${json ?? '[]'}');
      return [if (j is List) for (final s in j) '$s'];
    } catch (_) {
      return const [];
    }
  }
}

// ──────────────────────────────── lab tests ────────────────────────────────

/// One lab report: what it is called, when it was drawn and which markers it
/// holds. The values themselves are `lab_result` rows on [takenOn].
class LabTest {
  final String id;
  final String name;

  /// yyyy-MM-dd the blood was drawn.
  final String takenOn;

  /// HH:mm, or empty.
  final String time;

  /// 'upload' or 'manual'.
  final String source;

  /// 'analyzing', 'review' (values read, not confirmed yet) or 'done'.
  final String status;
  final String fileName;
  final List<String> markers;

  /// The values read from the report and not yet confirmed: marker → value.
  final Map<String, double> pending;

  /// 'premenopause', 'postmenopause', 'postpartum', 'pregnant' or ''.
  final String lifeStage;
  final String contraception;

  /// 'follicular', 'ovulatory', 'luteal', 'menstrual', 'unknown' or ''.
  final String phase;
  final int createdAt;

  const LabTest({
    required this.id,
    required this.name,
    required this.takenOn,
    this.time = '',
    this.source = 'upload',
    this.status = 'analyzing',
    this.fileName = '',
    this.markers = const [],
    this.pending = const {},
    this.lifeStage = '',
    this.contraception = '',
    this.phase = '',
    this.createdAt = 0,
  });

  LabTest copyWith({
    String? name,
    String? takenOn,
    String? time,
    String? status,
    String? fileName,
    List<String>? markers,
    Map<String, double>? pending,
    String? lifeStage,
    String? contraception,
    String? phase,
  }) =>
      LabTest(
        id: id,
        name: name ?? this.name,
        takenOn: takenOn ?? this.takenOn,
        time: time ?? this.time,
        source: source,
        status: status ?? this.status,
        fileName: fileName ?? this.fileName,
        markers: markers ?? this.markers,
        pending: pending ?? this.pending,
        lifeStage: lifeStage ?? this.lifeStage,
        contraception: contraception ?? this.contraception,
        phase: phase ?? this.phase,
        createdAt: createdAt,
      );

  Map<String, Object?> toRow() => {
        'id': id,
        'name': name,
        'taken_on': takenOn,
        'taken_time': time,
        'source': source,
        'status': status,
        'file_name': fileName,
        'markers_json': jsonEncode(markers),
        'pending_json': jsonEncode(pending),
        'life_stage': lifeStage,
        'contraception': contraception,
        'phase': phase,
        'created_at': createdAt,
      };

  static LabTest fromRow(Map<String, Object?> r) {
    List<String> markers = const [];
    Map<String, double> pending = const {};
    try {
      final m = jsonDecode('${r['markers_json'] ?? '[]'}');
      markers = [if (m is List) for (final s in m) '$s'];
      final p = jsonDecode('${r['pending_json'] ?? '{}'}');
      pending = {
        if (p is Map)
          for (final e in p.entries)
            if (e.value is num) '${e.key}': (e.value as num).toDouble(),
      };
    } catch (_) {}
    return LabTest(
      id: '${r['id']}',
      name: '${r['name'] ?? ''}',
      takenOn: '${r['taken_on'] ?? ''}',
      time: '${r['taken_time'] ?? ''}',
      source: '${r['source'] ?? 'upload'}',
      status: '${r['status'] ?? 'done'}',
      fileName: '${r['file_name'] ?? ''}',
      markers: markers,
      pending: pending,
      lifeStage: '${r['life_stage'] ?? ''}',
      contraception: '${r['contraception'] ?? ''}',
      phase: '${r['phase'] ?? ''}',
      createdAt: (r['created_at'] as num?)?.toInt() ?? 0,
    );
  }
}

// ─────────────────────────────── pregnancies ───────────────────────────────

class Pregnancy {
  final String id;
  final String name;

  /// yyyy-MM-dd.
  final String dueOn;

  /// yyyy-MM-dd, or empty while pregnant.
  final String deliveredOn;

  /// 'single', 'twins', 'triplets' or ''.
  final String children;

  /// Birth weight in grams, or null.
  final int? weightG;

  /// A key of [kDeliveryMethods], or ''.
  final String method;

  /// Hide recovery and sleep scores during postpartum.
  final bool hideMetrics;

  /// Archived: shown under Previous Pregnancies only.
  final bool archived;
  final int createdAt;

  const Pregnancy({
    required this.id,
    required this.dueOn,
    this.name = '',
    this.deliveredOn = '',
    this.children = '',
    this.weightG,
    this.method = '',
    this.hideMetrics = false,
    this.archived = false,
    this.createdAt = 0,
  });

  bool get delivered => deliveredOn.isNotEmpty;

  Pregnancy copyWith({
    String? name,
    String? dueOn,
    String? deliveredOn,
    String? children,
    int? weightG,
    String? method,
    bool? hideMetrics,
    bool? archived,
  }) =>
      Pregnancy(
        id: id,
        name: name ?? this.name,
        dueOn: dueOn ?? this.dueOn,
        deliveredOn: deliveredOn ?? this.deliveredOn,
        children: children ?? this.children,
        weightG: weightG ?? this.weightG,
        method: method ?? this.method,
        hideMetrics: hideMetrics ?? this.hideMetrics,
        archived: archived ?? this.archived,
        createdAt: createdAt,
      );

  Map<String, Object?> toRow() => {
        'id': id,
        'name': name,
        'due_on': dueOn,
        'delivered_on': deliveredOn,
        'children': children,
        'weight_g': weightG,
        'method': method,
        'hide_metrics': hideMetrics ? 1 : 0,
        'archived': archived ? 1 : 0,
        'created_at': createdAt,
      };

  static Pregnancy fromRow(Map<String, Object?> r) => Pregnancy(
        id: '${r['id']}',
        name: '${r['name'] ?? ''}',
        dueOn: '${r['due_on'] ?? ''}',
        deliveredOn: '${r['delivered_on'] ?? ''}',
        children: '${r['children'] ?? ''}',
        weightG: (r['weight_g'] as num?)?.toInt(),
        method: '${r['method'] ?? ''}',
        hideMetrics: r['hide_metrics'] == 1,
        archived: r['archived'] == 1,
        createdAt: (r['created_at'] as num?)?.toInt() ?? 0,
      );
}

const kDeliveryMethods = <(String, String)>[
  ('vaginal', 'Vaginal'),
  ('induction', 'Vaginal after induction'),
  ('unplanned_c', 'Unplanned cesarean'),
  ('planned_c', 'Planned cesarean'),
  ('vbac', 'VBAC (Vaginal birth after cesarean)'),
];

// ──────────────────────────────── the store ────────────────────────────────

class HormonalStore {
  HormonalStore._();

  static Future<void> create(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS lab_test (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        taken_on TEXT NOT NULL,
        taken_time TEXT NOT NULL DEFAULT '',
        source TEXT NOT NULL DEFAULT 'upload',
        status TEXT NOT NULL DEFAULT 'done',
        file_name TEXT NOT NULL DEFAULT '',
        markers_json TEXT NOT NULL DEFAULT '[]',
        pending_json TEXT NOT NULL DEFAULT '{}',
        life_stage TEXT NOT NULL DEFAULT '',
        contraception TEXT NOT NULL DEFAULT '',
        phase TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pregnancy (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL DEFAULT '',
        due_on TEXT NOT NULL,
        delivered_on TEXT NOT NULL DEFAULT '',
        children TEXT NOT NULL DEFAULT '',
        weight_g INTEGER,
        method TEXT NOT NULL DEFAULT '',
        hide_metrics INTEGER NOT NULL DEFAULT 0,
        archived INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      )
    ''');
  }

  // ── lab tests ───────────────────────────────────────────────────────────

  /// Every test, newest draw first.
  static Future<List<LabTest>> labTests() async {
    final db = await LocalDb.instance;
    final rows = await db.query('lab_test',
        orderBy: 'taken_on DESC, created_at DESC');
    return [for (final r in rows) LabTest.fromRow(r)];
  }

  static Future<LabTest?> labTest(String id) async {
    final db = await LocalDb.instance;
    final rows = await db.query('lab_test', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : LabTest.fromRow(rows.first);
  }

  static Future<void> saveLabTest(LabTest t) async {
    final db = await LocalDb.instance;
    await db.insert('lab_test', t.toRow(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// A new test under a fresh id.
  static LabTest newLabTest(
      {required String name,
      required String takenOn,
      String time = '',
      String source = 'upload'}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return LabTest(
      id: 'lt$now',
      name: name,
      takenOn: takenOn,
      time: time,
      source: source,
      createdAt: now,
    );
  }

  /// Confirms [markers] of [t] with [values] (marker → value): every one is a
  /// `lab_result` on the day drawn, and the test is done.
  static Future<LabTest> confirmLabTest(LabTest t,
      {required Map<String, double> values,
      required Map<String, String> units}) async {
    for (final e in values.entries) {
      await LocalDb.putLabResult(
        marker: e.key,
        takenOn: t.takenOn,
        value: e.value,
        unit: units[e.key] ?? '',
      );
    }
    final done = t.copyWith(
        markers: values.keys.toList(), pending: const {}, status: 'done');
    await saveLabTest(done);
    return done;
  }

  /// Deletes the test and the values it brought in, leaving any marker still
  /// referenced by another test drawn on the same day.
  static Future<void> deleteLabTest(LabTest t) async {
    final db = await LocalDb.instance;
    final others = await db.query(
      'lab_test',
      columns: ['markers_json'],
      where: 'taken_on = ? AND id != ?',
      whereArgs: [t.takenOn, t.id],
    );
    final kept = <String>{};
    for (final r in others) {
      try {
        final m = jsonDecode('${r['markers_json'] ?? '[]'}');
        if (m is List) {
          for (final s in m) {
            kept.add('$s');
          }
        }
      } catch (_) {}
    }
    for (final m in t.markers) {
      if (!kept.contains(m)) {
        await LocalDb.deleteLabResult(m, t.takenOn);
      }
    }
    await db.delete('lab_test', where: 'id = ?', whereArgs: [t.id]);
  }

  // ── pregnancies ─────────────────────────────────────────────────────────

  static Future<List<Pregnancy>> pregnancies() async {
    final db = await LocalDb.instance;
    final rows = await db.query('pregnancy', orderBy: 'due_on DESC');
    return [for (final r in rows) Pregnancy.fromRow(r)];
  }

  /// The pregnancy being followed now (not archived), if any.
  static Future<Pregnancy?> current() async =>
      (await pregnancies()).where((p) => !p.archived).firstOrNull;

  static Future<void> savePregnancy(Pregnancy p) async {
    final db = await LocalDb.instance;
    await db.insert('pregnancy', p.toRow(),
        conflictAlgorithm: ConflictAlgorithm.replace);
    HormonalPrefs.setHideScores((await current())?.hideMetrics ?? false);
  }

  static Pregnancy newPregnancy(String dueOn) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return Pregnancy(id: 'pg$now', dueOn: dueOn, createdAt: now);
  }

  static Future<void> deletePregnancy(String id) async {
    final db = await LocalDb.instance;
    await db.delete('pregnancy', where: 'id = ?', whereArgs: [id]);
    HormonalPrefs.setHideScores((await current())?.hideMetrics ?? false);
  }
}
