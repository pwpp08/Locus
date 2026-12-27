// Labs: the summary of every biomarker (Optimal / Sufficient / Out of
// Range), uploading an external lab report (the agreement, the test's
// details, what to know, choosing a PDF or photos, reading it in the
// background, confirming the biomarkers, the hormonal questions), test
// results, lab history and each biomarker's page.
//
// Nothing is invented: a report the model cannot read lands as "ready to
// review" with no values, and the person types them in.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../ai/lab_ai.dart';
import '../../coach/coach_files.dart' show readCoachFile;
import '../../data/db.dart' show LocalDb;
import '../../state/clock_format.dart' show formatClock;
import '../../state/app_state.dart' show AppState;
import '../../data/hormonal_store.dart';
import '../../data/lab_catalogue.dart';
import '../../data/lab_status.dart';
import '../../hormonal/cycle_model.dart' show dayKey, dayOf;
import '../../state/prefs.dart';
import '../../theme/theme_switcher.dart' show themedRoute;
import '../nutrition/food_parts.dart' show foodAiReady, foodConfigOf;
import '../screens/home_screen.dart' show go;
import '../ui2.dart';
import 'hi_kit.dart';

DateTime _today() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

String _dmy(String key) {
  final d = dayOf(key);
  return '${d.day} ${shortMonth(d.month)} ${d.year}';
}

String _dLong(String key) {
  final d = dayOf(key);
  return '${d.day} ${kMonths[d.month - 1]} ${d.year}';
}

/// The profile's sex, for sex-specific ranges.
String? labSex(BuildContext c) {
  try {
    return (c.read<AppState>().user?['sex'] as String?)?.toLowerCase();
  } catch (_) {
    return null;
  }
}

Color labColor(LabStatus s) => switch (s) {
  LabStatus.optimal => HI.optimal,
  LabStatus.sufficient => HI.sufficient,
  LabStatus.outOfRange => HI.outOfRange,
  LabStatus.noData => HI.pending,
};

/// "✓ Optimal", "• Sufficient", "! Out of Range".
class LabStatusPill extends StatelessWidget {
  final LabStatus status;

  /// The Health tab card's larger chip.
  final bool large;
  const LabStatusPill(this.status, {super.key, this.large = false});

  @override
  Widget build(BuildContext c) {
    final color = labColor(status);
    // Shrinks rather than overflow at large text sizes.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: large ? S.x2 : S.x1 + S.half,
          vertical: large ? S.x1 : S.half,
        ),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .16),
          borderRadius: R.rSm,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            switch (status) {
              LabStatus.optimal => Icon(
                LucideIcons.check,
                size: I.sm,
                color: color,
              ),
              LabStatus.outOfRange => Text(
                '!',
                style: (large ? HI.pill : HI.tiny).copyWith(color: color),
              ),
              _ => Container(
                width: S.x1 + S.half,
                height: S.x1 + S.half,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
            },
            const SizedBox(width: S.x1),
            Text(
              status.label,
              style: (large ? HI.pill : HI.tiny).copyWith(color: color),
            ),
          ],
        ),
      ),
    );
  }
}

// ──────────────────────────── the background read ──────────────────────────

/// Reads an uploaded report while the person carries on. The test is saved
/// as "analyzing" first; when the read ends it becomes "review" with the
/// values found (or none, with the reason), and the screens redraw.
class LabAnalyzer {
  LabAnalyzer._();
  static final _running = <String>{};

  static bool running(String id) => _running.contains(id);

  static void start(
    BuildContext c,
    LabTest t, {
    String text = '',
    List<Uint8List> photos = const [],
  }) {
    final ready = foodAiReady(c);
    final config = foodConfigOf(c);
    _running.add(t.id);
    unawaited(() async {
      var next = t.copyWith(status: 'review');
      try {
        if (!ready) {
          next = next.copyWith(fileName: '${t.fileName}|no-ai');
        } else if (text.trim().isEmpty && photos.isEmpty) {
          next = next.copyWith(fileName: '${t.fileName}|unreadable');
        } else {
          final r = await readLabReport(
            config: config,
            text: text,
            photos: photos,
          );
          next = next.copyWith(pending: r.values);
          if (t.name.trim().isEmpty && r.name.isNotEmpty) {
            next = next.copyWith(name: r.name);
          }
          // The collection date printed on the report wins over the day of
          // the upload, which is only the form's default.
          if (labDateToUse(r.date, t.takenOn, t.createdAt) case final d?) {
            next = next.copyWith(takenOn: d);
          }
        }
      } catch (e) {
        debugPrint('[labs] read failed: $e');
        next = next.copyWith(fileName: '${t.fileName}|failed');
      }
      _running.remove(t.id);
      await HormonalStore.saveLabTest(next);
      bumpHormonal();
    }());
  }
}

/// The report's printed collection date, when it should replace [takenOn]:
/// a real past date, and [takenOn] still the upload day's default (the day
/// [createdAt], seconds or milliseconds, fell on). A date the user picked
/// stays.
String? labDateToUse(String printed, String takenOn, int createdAt) {
  final d = DateTime.tryParse(printed);
  if (d == null || printed.length != 10) return null;
  final today = DateTime.now();
  if (d.isAfter(today) || d.year < 1990) return null;
  final ms = createdAt > 100000000000 ? createdAt : createdAt * 1000;
  final made = DateTime.fromMillisecondsSinceEpoch(ms);
  final madeDay = '${made.year.toString().padLeft(4, '0')}-'
      '${made.month.toString().padLeft(2, '0')}-${made.day.toString().padLeft(2, '0')}';
  return takenOn == madeDay && printed != takenOn ? printed : null;
}

/// Why a test in review has no values, from the marker left on its file name.
String? labReviewNote(LabTest t) {
  if (t.fileName.endsWith('|no-ai')) {
    return 'Reading reports needs the AI coach set up. Enter the values from '
        'your report below.';
  }
  if (t.fileName.endsWith('|unreadable')) {
    return 'This file has no readable text. Upload photos of the pages, or '
        'enter the values from your report below.';
  }
  if (t.fileName.endsWith('|failed')) {
    return 'The report could not be read this time. Enter the values from '
        'your report below.';
  }
  if (t.status == 'review' && t.pending.isEmpty) {
    return 'No biomarkers Locus tracks were found. Add the values from your '
        'report below.';
  }
  return null;
}

// ───────────────────────────── the upload flow ─────────────────────────────

const _agreedKey = 'labs.agreement';

/// The upload, from the agreement (first time only) to the test results.
Future<void> openLabUpload(BuildContext c) async {
  if (!Prefs.getBool(_agreedKey, false)) {
    final ok = await Navigator.of(c).push<bool>(
      themedRoute(
        (_) => const LabAgreementScreen(),
        name: 'LabAgreementScreen',
      ),
    );
    if (ok != true || !c.mounted) return;
    await showHiSaved(c);
    if (!c.mounted) return;
  }
  await Navigator.of(c).push(
    themedRoute((_) => const LabDetailsScreen(), name: 'LabDetailsScreen'),
  );
}

class LabAgreementScreen extends StatefulWidget {
  const LabAgreementScreen({super.key});

  @override
  State<LabAgreementScreen> createState() => _LabAgreementScreenState();
}

class _LabAgreementScreenState extends State<LabAgreementScreen> {
  var _a = false, _b = false;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    Widget check(bool on, String text, ValueChanged<bool> set) => Pressable(
      onTap: () => set(!on),
      semanticLabel: text,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x3),
        child: Row(
          children: [
            HiCheckBox(on, white: true, size: S.x6),
            const SizedBox(width: S.x5),
            Expanded(
              child: Text(
                text,
                style: F.stNote.copyWith(color: on ? p.ink : p.ink2),
              ),
            ),
          ],
        ),
      ),
    );
    return HiPage(
      title: 'External Upload Agreement',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(S.x4, S.x6, S.x4, S.x4),
        children: [
          Text(
            'External Upload Agreement',
            style: HI.h1.copyWith(color: p.ink),
          ),
          const SizedBox(height: S.x3),
          for (final t in const [
            'Locus is not a laboratory or a healthcare provider. What it '
                'shows about your lab results is general wellness '
                'information, not medical advice, and is not meant to '
                'diagnose, treat or prevent any condition or to replace care '
                'from a professional.',
            'Talk to your doctor about anything in your results. Locus does '
                'not know everything relevant to you, the biomarkers it '
                'tracks are not a complete picture, and it is not for use in '
                'an emergency.',
            'Locus uses the AI provider you set up to read the report you '
                'upload: the file’s text or pictures are sent to that '
                'provider, and nowhere else. AI can make mistakes, so you '
                'confirm every value before it is saved, and you are '
                'responsible for the values you enter by hand. Everything is '
                'stored on this phone.',
          ]) ...[
            Text(t, style: HI.body.copyWith(color: p.ink2)),
            const SizedBox(height: S.x4),
          ],
          const SizedBox(height: S.x2),
          check(
            _a,
            'I understand and agree to the statements listed above.',
            (v) => setState(() => _a = v),
          ),
          check(
            _b,
            'By uploading external health data, I acknowledge that my '
            'report is sent to my AI provider to be read.',
            (v) => setState(() => _b = v),
          ),
        ],
      ),
      foot: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Check the boxes to accept and continue',
            style: F.stNote.copyWith(color: p.ink2),
          ),
          const SizedBox(height: S.x2),
          HiButton(
            'Accept & continue',
            filled: true,
            onTap: _a && _b
                ? () {
                    Prefs.setBool(_agreedKey, true);
                    Navigator.of(c).pop(true);
                  }
                : null,
          ),
        ],
      ),
    );
  }
}

/// The BETA tag pulled up under the bar's title, where the reference has it.
class _BetaUnderTitle extends StatelessWidget {
  const _BetaUnderTitle();

  @override
  Widget build(BuildContext c) => Transform.translate(
    offset: const Offset(0, -S.x6),
    child: const Center(child: _UploadTitle()),
  );
}

/// UPLOAD LAB RESULTS with the BETA tag that explains itself.
class _UploadTitle extends StatelessWidget {
  const _UploadTitle();

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: () => AppSheet.show(
        c,
        title: 'Upload test beta',
        child: Text(
          'Reading lab reports works best with original PDF documents or '
          'screenshots, and may not work as well with photos of printed '
          'results. Reports in English read best: other languages are '
          'translated, which can cause mistakes in how a value is read.',
          style: HI.body.copyWith(color: P.of(c).ink2),
        ),
      ),
      semanticLabel: 'About the beta',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: S.x2, vertical: S.half),
        decoration: const BoxDecoration(color: HI.beta, borderRadius: R.rSm),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('BETA', style: HI.sec.copyWith(color: p.ink)),
            const SizedBox(width: S.x2),
            Icon(LucideIcons.info, size: I.sm, color: p.ink),
          ],
        ),
      ),
    );
  }
}

class LabDetailsScreen extends StatefulWidget {
  const LabDetailsScreen({super.key});

  @override
  State<LabDetailsScreen> createState() => _LabDetailsScreenState();
}

class _LabDetailsScreenState extends State<LabDetailsScreen> {
  final _name = TextEditingController();
  DateTime _date = _today();
  TimeOfDay _time = TimeOfDay.now();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String get _timeText => formatClock(_time.hour, _time.minute);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(top: S.x6, bottom: S.x2),
      child: Text(t.toUpperCase(), style: HI.sec.copyWith(color: p.ink)),
    );
    Widget box(Widget child, {VoidCallback? onTap, String? semantic}) {
      final b = Container(
        height: S.x10 + S.x1,
        padding: const EdgeInsets.symmetric(horizontal: S.x4),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: HI.field,
          borderRadius: R.rLg,
          border: Border.all(color: HI.rule),
        ),
        child: child,
      );
      return onTap == null
          ? b
          : Pressable(onTap: onTap, semanticLabel: semantic, child: b);
    }

    return HiPage(
      title: 'Upload Lab Results',
      lead: SwLead.close,
      step: '',
      trailing: null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x4),
        children: [
          const _BetaUnderTitle(),
          const SizedBox(height: S.x10),
          const Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: 72,
              height: 88,
              child: HiArt(HiArtKind.labs),
            ),
          ),
          const SizedBox(height: S.x8),
          Text('Add lab test details', style: HI.q.copyWith(color: p.ink)),
          const SizedBox(height: S.x2),
          Text(
            'Enter your test details so Locus can interpret your lab '
            'results correctly.',
            style: HI.body.copyWith(color: p.ink2),
          ),
          label('Lab test name'),
          box(
            AppField(
              bare: true,
              controller: _name,
              semanticLabel: 'Lab test name',
              textCapitalization: TextCapitalization.words,
              textStyle: HI.rowText,
              onChanged: (_) => setState(() {}),
            ),
          ),
          label('Date collected'),
          box(
            Row(
              children: [
                Expanded(
                  child: Text(
                    _dmy(dayKey(_date)),
                    style: HI.rowText.copyWith(color: p.ink),
                  ),
                ),
                Icon(LucideIcons.calendar, size: I.md, color: p.ink2),
              ],
            ),
            semantic: 'Date collected',
            onTap: () async {
              final d = await pickDate(
                c,
                initial: _date,
                first: DateTime(_today().year - 30),
                last: _today(),
              );
              if (d != null && mounted) setState(() => _date = d);
            },
          ),
          label('Time collected'),
          box(
            Text(_timeText, style: HI.rowText.copyWith(color: p.ink)),
            semantic: 'Time collected',
            onTap: () async {
              final t = await pickTime(c, initial: _time);
              if (t != null && mounted) setState(() => _time = t);
            },
          ),
        ],
      ),
      foot: HiButton(
        'Save',
        filled: true,
        onTap: _name.text.trim().isEmpty
            ? null
            : () {
                final t = HormonalStore.newLabTest(
                  name: _name.text.trim(),
                  takenOn: dayKey(_date),
                  time: _timeText,
                );
                Navigator.of(c).pushReplacement(
                  themedRoute(
                    (_) => LabChooseScreen(test: t),
                    name: 'LabChooseScreen',
                  ),
                );
              },
      ),
    );
  }
}

class LabChooseScreen extends StatefulWidget {
  final LabTest test;
  const LabChooseScreen({super.key, required this.test});

  @override
  State<LabChooseScreen> createState() => _LabChooseScreenState();
}

class _LabChooseScreenState extends State<LabChooseScreen> {
  // What was chosen: a PDF's text, or photos.
  String? _fileName;
  String _text = '';
  List<Uint8List> _photos = const [];
  String? _problem;

  Future<void> _files() async {
    try {
      final r = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'txt', 'csv'],
        withData: true,
      );
      final f = r?.files.single;
      if (f == null) return;
      final bytes = f.bytes ?? await File(f.path!).readAsBytes();
      if (!mounted) return;
      final read = readCoachFile(f.name, bytes);
      setState(() {
        _fileName = f.name;
        _text = read.text;
        _photos = const [];
        _problem =
            read.problem ??
            (read.text.trim().isEmpty
                ? 'This document has no readable text. It may be password '
                      'protected or a scan: try photos of the pages instead.'
                : null);
      });
    } catch (e) {
      debugPrint('[labs] pick: $e');
    }
  }

  Future<void> _images() async {
    try {
      final xs = await ImagePicker().pickMultiImage(
        maxWidth: 2000,
        imageQuality: 85,
      );
      if (xs.isEmpty) return;
      final list = [for (final x in xs) await x.readAsBytes()];
      if (!mounted) return;
      setState(() {
        _fileName = xs.length == 1 ? xs.single.name : '${xs.length} images';
        _photos = list;
        _text = '';
        _problem = null;
      });
    } catch (e) {
      debugPrint('[labs] images: $e');
    }
  }

  Future<void> _save() async {
    final t = widget.test.copyWith(fileName: _fileName ?? '');
    await HormonalStore.saveLabTest(t);
    if (!mounted) return;
    LabAnalyzer.start(context, t, text: _text, photos: _photos);
    bumpHormonal();
    Navigator.of(context).pushReplacement(
      themedRoute(
        (_) => LabTestResultsScreen(testId: t.id),
        name: 'LabTestResultsScreen',
      ),
    );
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    if (_fileName != null) {
      return HiPage(
        title: 'Upload Lab Results',
        body: Column(
          children: [
            const _UploadTitle(),
            const SizedBox(height: S.x4),
            Expanded(
              child: Container(
                width: double.infinity,
                color: HI.floor,
                padding: const EdgeInsets.all(S.x8),
                alignment: Alignment.center,
                child: _photos.isNotEmpty
                    ? ClipRRect(
                        borderRadius: R.rMd,
                        child: Image.memory(_photos.first, fit: BoxFit.contain),
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.fileText,
                            size: I.hero,
                            color: p.ink2,
                          ),
                          const SizedBox(height: S.x4),
                          Text(
                            _fileName!,
                            textAlign: TextAlign.center,
                            style: HI.rowText.copyWith(color: p.ink),
                          ),
                          if (_problem != null) ...[
                            const SizedBox(height: S.x3),
                            Text(
                              _problem!,
                              textAlign: TextAlign.center,
                              style: F.stNote.copyWith(color: HI.outOfRange),
                            ),
                          ],
                        ],
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(S.x5, S.x6, S.x5, S.x4),
              child: Container(
                padding: const EdgeInsets.all(S.x4),
                decoration: BoxDecoration(
                  color: HI.follicular.withValues(alpha: .14),
                  borderRadius: R.rLg,
                ),
                child: Row(
                  children: [
                    const Icon(
                      LucideIcons.flaskConical,
                      size: I.lg,
                      color: HI.follicular,
                    ),
                    const SizedBox(width: S.x3),
                    Expanded(
                      child: Text(
                        'Locus reads your uploaded results to match them to the '
                        'biomarkers it tracks. You confirm every value.',
                        style: F.stNote.copyWith(color: p.ink),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Text(
              _photos.isNotEmpty
                  ? '${_photos.length} ${_photos.length == 1 ? 'Image' : 'Images'} Total'
                  : '1 Document',
              style: HI.rowText.copyWith(color: p.ink),
            ),
          ],
        ),
        foot: Row(
          children: [
            Expanded(
              child: HiButton(
                'Re-upload',
                filled: true,
                onTap: () => setState(() => _fileName = null),
              ),
            ),
            const SizedBox(width: S.x3),
            Expanded(child: HiButton('Save', filled: true, onTap: _save)),
          ],
        ),
      );
    }
    const items = [
      (
        LucideIcons.clipboard,
        'Your lab summary shows your values and ranges, not a clinician’s '
            'reading of them.',
      ),
      (
        LucideIcons.chartColumn,
        'We only show data for biomarkers available in the Locus app.',
      ),
      (
        LucideIcons.fileUp,
        'You can only upload blood test results to Locus labs.',
      ),
      (
        LucideIcons.fileText,
        'Please upload your results in PDF files and in English, if '
            'possible.',
      ),
      (LucideIcons.hourglass, 'Upload only one set of lab results at a time.'),
      (
        LucideIcons.lockOpen,
        'Please make sure your file is not password-protected.',
      ),
    ];
    return HiPage(
      title: 'Upload Lab Results',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x4),
        children: [
          const _BetaUnderTitle(),
          Text(
            'What to know before uploading',
            style: HI.tour.copyWith(color: p.ink),
          ),
          const SizedBox(height: S.x3),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            decoration: const BoxDecoration(
              color: HI.cardSoft,
              borderRadius: R.rXl,
            ),
            child: Column(
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0)
                    Container(
                      height: S.hair,
                      margin: const EdgeInsets.only(left: S.x10),
                      color: HI.rule,
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: S.x5),
                    child: Row(
                      children: [
                        Icon(items[i].$1, size: I.md, color: HI.ovulatory),
                        const SizedBox(width: S.x5),
                        Expanded(
                          child: Text(
                            items[i].$2,
                            style: HI.rowText.copyWith(color: p.ink),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      foot: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          HiButton('Choose from files', filled: true, onTap: _files),
          const SizedBox(height: S.x3),
          HiButton('Choose from images', rim: p.ink2, onTap: _images),
        ],
      ),
    );
  }
}

// ──────────────────────────── confirming values ────────────────────────────

class LabEditBiomarkersScreen extends StatefulWidget {
  final LabTest test;
  const LabEditBiomarkersScreen({super.key, required this.test});

  @override
  State<LabEditBiomarkersScreen> createState() =>
      _LabEditBiomarkersScreenState();
}

class _LabEditBiomarkersScreenState extends State<LabEditBiomarkersScreen> {
  late final Map<String, String> _values = {
    for (final e in widget.test.pending.entries) e.key: _fmt(e.key, e.value),
  };
  final Map<String, String> _done = {};
  String _q = '';

  static String _fmt(String key, double v) {
    final m = kLabMarkersByKey[key];
    return m == null ? '$v' : m.format(v);
  }

  @override
  void initState() {
    super.initState();
    if (widget.test.status == 'done') {
      LocalDb.labResults().then((rows) {
        if (!mounted) return;
        setState(() {
          for (final r in rows) {
            if (r['taken_on'] == widget.test.takenOn &&
                widget.test.markers.contains(r['marker'])) {
              final k = r['marker'] as String;
              _values[k] = _fmt(k, (r['value'] as num).toDouble());
              _done[k] = _values[k]!;
            }
          }
        });
      });
    }
  }

  Future<void> _save() async {
    final values = <String, double>{};
    for (final e in _values.entries) {
      final v = double.tryParse(e.value.replaceAll(',', '.'));
      if (v != null) values[e.key] = v;
    }
    final next = widget.test.copyWith(pending: values);
    await HormonalStore.saveLabTest(next);
    if (!mounted) return;
    final female = (labSex(context) ?? '').startsWith('f');
    if (female) {
      final ok = await Navigator.of(context).push<bool>(
        themedRoute(
          (_) => LabHormonalScreen(test: next),
          name: 'LabHormonalScreen',
        ),
      );
      if (ok == true && mounted) Navigator.of(context).pop(true);
      return;
    }
    await finishLabTest(context, next);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final q = _q.toLowerCase();
    bool match(LabMarker m) =>
        q.isEmpty || m.label.toLowerCase().contains(q) || m.key.contains(q);
    final included = [
      for (final m in kLabMarkers)
        if (_values.containsKey(m.key) && match(m)) m,
    ];
    final others = [
      for (final m in kLabMarkers)
        if (!_values.containsKey(m.key) && match(m)) m,
    ]..sort((a, b) => a.label.compareTo(b.label));
    final note = labReviewNote(widget.test);
    Widget row(LabMarker m, bool on) => Padding(
      padding: const EdgeInsets.symmetric(vertical: S.x2),
      child: Row(
        children: [
          Pressable(
            onTap: () => setState(
              () => on ? _values.remove(m.key) : _values[m.key] = '',
            ),
            semanticLabel: m.label,
            child: HiCheckBox(on, white: true),
          ),
          const SizedBox(width: S.x5),
          Expanded(
            child: Text(
              m.label.toUpperCase(),
              style: HI.sec.copyWith(color: p.ink, letterSpacing: 1.2),
            ),
          ),
          if (on)
            Container(
              width: S.x12,
              height: S.x8,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: HI.row,
                borderRadius: R.rMd,
              ),
              child: AppField(
                key: ValueKey('v${m.key}'),
                bare: true,
                initialValue: _values[m.key],
                hint: m.unit,
                semanticLabel: '${m.label} value',
                textAlign: TextAlign.center,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textStyle: HI.rowText,
                onChanged: (v) => _values[m.key] = v,
              ),
            ),
        ],
      ),
    );
    return HiPage(
      title: 'Edit Biomarkers',
      lead: SwLead.close,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x4),
        children: [
          Text(
            'CONFIRM THE\nBIOMARKERS TESTED',
            style: HI.big.copyWith(color: p.ink, letterSpacing: 2.4),
          ),
          if (note != null) ...[
            const SizedBox(height: S.x3),
            Text(note, style: F.stNote.copyWith(color: HI.outOfRange)),
          ],
          const SizedBox(height: S.x4),
          _SearchBox(onChanged: (v) => setState(() => _q = v)),
          const SizedBox(height: S.x2),
          if (included.isNotEmpty) ...[
            const HiSection('Included in test'),
            for (final m in included) row(m, true),
          ],
          const HiSection('Not included in test'),
          for (final m in others) row(m, false),
        ],
      ),
      foot: HiButton(
        'Save',
        filled: true,
        onTap:
            _values.values.any(
              (v) => double.tryParse(v.replaceAll(',', '.')) != null,
            )
            ? _save
            : null,
      ),
    );
  }
}

/// Writes the confirmed values and shows SAVED.
Future<void> finishLabTest(BuildContext c, LabTest t) async {
  // Values removed since an earlier save go too.
  for (final k in t.markers) {
    if (!t.pending.containsKey(k)) {
      await LocalDb.deleteLabResult(k, t.takenOn);
    }
  }
  await HormonalStore.confirmLabTest(
    t,
    values: t.pending,
    units: {for (final k in t.pending.keys) k: kLabMarkersByKey[k]?.unit ?? ''},
  );
  bumpHormonal();
  if (c.mounted) await showHiSaved(c);
}

/// Life stage, contraception and cycle phase on the day of the test.
class LabHormonalScreen extends StatefulWidget {
  final LabTest test;
  const LabHormonalScreen({super.key, required this.test});

  @override
  State<LabHormonalScreen> createState() => _LabHormonalScreenState();
}

class _LabHormonalScreenState extends State<LabHormonalScreen> {
  var _at = 0;
  late String? _stage = _prefillStage();
  late String? _contra = _prefillContra();
  String? _phase;

  String? _prefillStage() {
    final s = HormonalPrefs.settings;
    if (!s.on) return null;
    return switch (s.mode) {
      'pregnant' => 'pregnant',
      'postpartum' => 'postpartum',
      _ => 'premenopause',
    };
  }

  String? _prefillContra() {
    final s = HormonalPrefs.settings;
    if (!s.on) return null;
    return s.contraception == 'none' ? 'none' : s.contraception;
  }

  bool get _prefilled => HormonalPrefs.settings.on;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final date = _dLong(widget.test.takenOn);
    Widget info() => Container(
      padding: const EdgeInsets.all(S.x4),
      decoration: BoxDecoration(
        color: HI.ovulatory.withValues(alpha: .16),
        borderRadius: R.rLg,
      ),
      child: Row(
        children: [
          const Icon(LucideIcons.info, size: I.md, color: HI.ovulatory),
          const SizedBox(width: S.x4),
          Expanded(
            child: Text(
              'Your test was performed on $date.',
              style: F.stNote.copyWith(color: HI.ovulatory),
            ),
          ),
        ],
      ),
    );
    Widget page(
      String title,
      String label,
      List<Widget> options, {
      bool top = false,
    }) => ListView(
      padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x4),
      children: [
        if (!top) const SizedBox(height: S.x16 + S.x16 + S.x2),
        Text(title, style: HI.tour.copyWith(color: p.ink)),
        const SizedBox(height: S.x2),
        Text(
          'This additional information ensures accurate and '
          'personalized coaching of your hormonal biomarkers.',
          style: HI.body.copyWith(color: p.ink2),
        ),
        const SizedBox(height: S.x6),
        info(),
        const SizedBox(height: S.x8),
        Row(
          children: [
            Text(
              '${label.toUpperCase()} ON ${date.toUpperCase()}',
              style: HI.sec.copyWith(color: p.ink2),
            ),
            const SizedBox(width: S.x2),
            Icon(LucideIcons.info, size: I.sm, color: p.ink2),
          ],
        ),
        const SizedBox(height: S.x4),
        for (final o in options) ...[o, const SizedBox(height: S.x3)],
        if (_prefilled && _at < 2)
          Padding(
            padding: const EdgeInsets.only(top: S.x2),
            child: Center(
              child: Text(
                'Pre-filled from your Hormonal Insights settings',
                style: F.stNote.copyWith(color: p.ink2),
              ),
            ),
          ),
      ],
    );
    Widget opt(String label, bool on, VoidCallback tap, {String? sub}) =>
        HiOption(label, sub: sub, selected: on, neutral: true, onTap: tap);
    // Phases only for a natural cycle.
    final cycling =
        _stage == 'premenopause' && !contraceptionHormonal(_contra ?? 'none');
    Future<void> done() async {
      final t = widget.test.copyWith(
        lifeStage: _stage ?? '',
        contraception: _contra ?? '',
        phase: _phase ?? '',
      );
      await finishLabTest(c, t);
      if (c.mounted) Navigator.of(c).pop(true);
    }

    switch (_at) {
      case 0:
        return HiPage(
          title: '',
          lead: SwLead.close,
          body: page('Confirm your hormonal life stage', 'Hormonal status', [
            for (final (k, l) in const [
              ('premenopause', 'Premenopause'),
              ('postmenopause', 'Postmenopause'),
              ('postpartum', 'Postpartum without period'),
              ('pregnant', 'Pregnant'),
            ])
              opt(l, _stage == k, () => setState(() => _stage = k)),
          ]),
          foot: HiButton(
            'Next',
            filled: true,
            onTap: _stage == null
                ? null
                : () => _stage == 'premenopause'
                      ? setState(() => _at = 1)
                      : done(),
          ),
        );
      case 1:
        return HiPage(
          title: '',
          onLead: () => setState(() => _at = 0),
          body: page('Confirm your contraception', 'Contraception', [
            opt(
              'Not using contraception',
              _contra == 'none',
              () => setState(() => _contra = 'none'),
            ),
            for (final (k, l) in kContraception)
              if (k != 'none')
                opt(l, _contra == k, () => setState(() => _contra = k)),
          ], top: true),
          foot: HiButton(
            'Next',
            filled: true,
            onTap: _contra == null
                ? null
                : () => cycling ? setState(() => _at = 2) : done(),
          ),
        );
      default:
        return HiPage(
          title: '',
          onLead: () => setState(() => _at = 1),
          body: page('Confirm your cycle phase', 'Cycle phase', [
            for (final (k, l, s) in const [
              ('follicular', 'Follicular', 'Typically Days 5-12'),
              ('ovulatory', 'Ovulatory', 'The day of ovulation +/- 1 day'),
              ('luteal', 'Luteal', 'Typically Days 17-28+'),
              ('menstrual', 'Menstrual', 'Typically Days 1-4'),
              ('unknown', "I don't know", null),
            ])
              opt(l, _phase == k, () => setState(() => _phase = k), sub: s),
          ]),
          foot: HiButton(
            'Save',
            filled: true,
            onTap: _phase == null ? null : done,
          ),
        );
    }
  }
}

// ───────────────────────────── shared pieces ───────────────────────────────

class _SearchBox extends StatelessWidget {
  final ValueChanged<String> onChanged;
  const _SearchBox({required this.onChanged});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      height: S.x12 + S.x2,
      padding: const EdgeInsets.symmetric(horizontal: S.x4),
      decoration: BoxDecoration(
        color: HI.field,
        borderRadius: R.rLg,
        border: Border.all(color: HI.rule),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.search, size: I.md, color: p.ink2),
          const SizedBox(width: S.x3),
          Expanded(
            child: AppField(
              bare: true,
              hint: 'Search for Vitamin D, Ferritin, etc.',
              semanticLabel: 'Search biomarkers',
              textStyle: HI.rowText,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

/// The ring of statuses with the count in the middle.
class LabRing extends StatelessWidget {
  final Map<LabStatus, int> counts;
  final double size;
  final VoidCallback? onTap;

  /// The figure in the middle, e.g. "25/25"; the count with results when null.
  final String? value;
  const LabRing({
    super.key,
    required this.counts,
    this.size = 190,
    this.onTap,
    this.value,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final total = counts.entries
        .where((e) => e.key != LabStatus.noData)
        .fold<int>(0, (a, e) => a + e.value);
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _RingPainter(counts, total, p.ink2),
        child: Padding(
          padding: const EdgeInsets.all(S.x6),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value ?? (total == 0 ? '--' : '$total'),
                  style: HI.count.copyWith(color: p.ink),
                ),
                const SizedBox(height: S.x2),
                Text('BIOMARKERS', style: HI.sec.copyWith(color: p.ink)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final Map<LabStatus, int> counts;
  final int total;
  final Color dim;
  _RingPainter(this.counts, this.total, this.dim);

  @override
  void paint(Canvas canvas, Size s) {
    final r = Rect.fromCircle(
      center: s.center(Offset.zero),
      radius: s.width / 2 - 8,
    );
    if (total == 0) {
      const n = 72;
      for (var i = 0; i < n; i++) {
        final a = i * 2 * math.pi / n;
        final o = s.center(Offset.zero);
        final r0 = s.width / 2 - 14, r1 = s.width / 2 - 2;
        canvas.drawLine(
          o + Offset(math.cos(a) * r0, math.sin(a) * r0),
          o + Offset(math.cos(a) * r1, math.sin(a) * r1),
          Paint()
            ..color = dim.withValues(alpha: .35)
            ..strokeWidth = 3
            ..strokeCap = StrokeCap.round,
        );
      }
      return;
    }
    var a = -math.pi / 2;
    for (final st in const [
      LabStatus.optimal,
      LabStatus.sufficient,
      LabStatus.outOfRange,
    ]) {
      final n = counts[st] ?? 0;
      if (n == 0) continue;
      final sweep = n / total * 2 * math.pi;
      canvas.drawArc(
        r,
        a + .03,
        math.max(.01, sweep - .06),
        false,
        Paint()
          ..color = labColor(st)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 9,
      );
      a += sweep;
    }
  }

  @override
  bool shouldRepaint(_RingPainter o) => true;
}

/// The ring and the three counts beside it.
class LabSummaryHeader extends StatelessWidget {
  final Map<LabStatus, int> counts;
  final String? updated;
  const LabSummaryHeader({super.key, required this.counts, this.updated});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final empty = counts.entries
        .where((e) => e.key != LabStatus.noData)
        .every((e) => e.value == 0);
    return Row(
      children: [
        LabRing(counts: counts, size: 180),
        const SizedBox(width: S.x6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final st in const [
                LabStatus.optimal,
                LabStatus.sufficient,
                LabStatus.outOfRange,
              ]) ...[
                Row(
                  children: [
                    Expanded(child: LabStatusPill(st)),
                    const SizedBox(width: S.x2),
                    Text(
                      empty ? '--' : '${counts[st] ?? 0}',
                      textScaler: TextScaler.noScaling,
                      style: HI.h1.copyWith(color: p.ink),
                    ),
                  ],
                ),
                const SizedBox(height: S.x4),
              ],
              if (updated != null)
                Text(
                  'Last updated: $updated',
                  style: F.stNote.copyWith(color: p.ink2),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The range bar: out of range at both ends, sufficient, optimal in the
/// middle, and a marker over the value.
class LabRangeBar extends StatelessWidget {
  final LabMarker marker;
  final double value;
  final String? sex;
  const LabRangeBar({
    super.key,
    required this.marker,
    required this.value,
    this.sex,
  });

  @override
  Widget build(BuildContext c) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 148),
    child: SizedBox(
      width: double.infinity,
      height: S.x6,
      child: CustomPaint(
        painter: _BarPainter(
          marker.rangeFor(sex),
          marker.optimalFor(sex),
          value,
          P.of(c).ink,
        ),
      ),
    ),
  );
}

class _BarPainter extends CustomPainter {
  final LabRefRange? ref, opt;
  final double value;
  final Color ink;
  _BarPainter(this.ref, this.opt, this.value, this.ink);

  @override
  void paint(Canvas canvas, Size s) {
    final top = s.height * .45, h = s.height * .45;
    if (ref == null) return;
    // Segments: below | sufficient low | optimal | sufficient high | above.
    final lo = ref!.low, hi = ref!.high;
    final span = (hi - lo).abs() < 1e-9 ? 1.0 : hi - lo;
    final min = lo - span * .35, max = hi + span * .35;
    double x(double v) => ((v - min) / (max - min)).clamp(0.0, 1.0) * s.width;
    void seg(double a, double b, Color color) {
      if (b <= a) return;
      canvas.drawRect(
        Rect.fromLTRB(x(a), top, x(b), top + h),
        Paint()..color = color.withValues(alpha: .28),
      );
      canvas.drawRect(
        Rect.fromLTRB(x(a), top, x(b), top + 3),
        Paint()..color = color,
      );
    }

    final oLo = math.max(opt?.low ?? lo, lo),
        oHi = math.min(opt?.high ?? hi, hi);
    seg(min, lo, HI.outOfRange);
    seg(lo, oLo, HI.sufficient);
    seg(oLo, oHi, HI.optimal);
    seg(oHi, hi, HI.sufficient);
    seg(hi, max, HI.outOfRange);
    final vx = x(value);
    final path = Path()
      ..moveTo(vx - 5, top - 9)
      ..lineTo(vx + 5, top - 9)
      ..lineTo(vx, top - 2)
      ..close();
    canvas.drawPath(path, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_BarPainter o) => o.value != value;
}

/// One biomarker card: name, value with unit, status and the range bar.
class LabMarkerCard extends StatelessWidget {
  final LabMarker marker;
  final double? value;
  final String? sex;
  const LabMarkerCard({
    super.key,
    required this.marker,
    required this.value,
    this.sex,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final v = value;
    final st = marker.status(v, sex: sex);
    return HiCard(
      padding: const EdgeInsets.fromLTRB(S.x4, S.x4, S.x4, S.x5),
      onTap: () => go(c, BiomarkerDetailsScreen(markerKey: marker.key)),
      semanticLabel: marker.label,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  marker.label,
                  style: HI.rowText.copyWith(color: p.ink),
                ),
              ),
              Icon(LucideIcons.chevronRight, size: I.md, color: p.ink2),
            ],
          ),
          const SizedBox(height: S.x3),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: v == null ? '--' : marker.format(v),
                            style: HI.value.copyWith(color: p.ink),
                          ),
                          if (v != null)
                            TextSpan(
                              text: ' ${marker.unit}',
                              style: F.stNote.copyWith(color: p.ink2),
                            ),
                        ],
                      ),
                    ),
                    if (v != null && st != LabStatus.noData) ...[
                      const SizedBox(height: S.x2),
                      LabStatusPill(st),
                    ],
                  ],
                ),
              ),
              if (v != null && marker.rangeFor(sex) != null)
                Flexible(
                  child: LabRangeBar(marker: marker, value: v, sex: sex),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

enum LabSort { status, az }

/// FILTER & SORT: STATUS / A TO Z and the statuses to show.
Future<(LabSort, Set<LabStatus>)?> showLabFilter(
  BuildContext c,
  LabSort sort,
  Set<LabStatus> only,
) => AppSheet.open<(LabSort, Set<LabStatus>)>(
  c,
  bare: true,
  scroll: true,
  builder: (d) {
    var s = sort;
    final set = {...only};
    return StatefulBuilder(
      builder: (d, update) {
        final p = P.of(d);
        void apply() => update(() {});
        Widget sortRow(LabSort k, String label) => Padding(
          padding: const EdgeInsets.only(bottom: S.x2),
          child: HiButton(
            label,
            filled: true,
            // The chosen order white, the other a grey tile.
            fill: s == k ? null : HI.post,
            square: true,
            onTap: () {
              s = k;
              apply();
            },
          ),
        );
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (did, _) {
            if (!did) Navigator.of(d).pop((s, set));
          },
          child: Container(
            decoration: const BoxDecoration(
              color: HI.card,
              borderRadius: R.rSheetTop,
            ),
            padding: EdgeInsets.fromLTRB(
              S.x4,
              S.x3,
              S.x4,
              MediaQuery.paddingOf(d).bottom + S.x6,
            ),
            // Scrolls on a short phone or at a large text size.
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: S.x16,
                    height: S.x1,
                    decoration: BoxDecoration(
                      color: p.ink2.withValues(alpha: .5),
                      borderRadius: R.rPill,
                    ),
                  ),
                  const SizedBox(height: S.x8),
                  Text(
                    'FILTER & SORT',
                    style: F.stTitle.copyWith(color: p.ink),
                  ),
                  const SizedBox(height: S.x6),
                  const HiSection('Sort by'),
                  const SizedBox(height: S.x4),
                  sortRow(LabSort.status, 'Status'),
                  sortRow(LabSort.az, 'A to Z'),
                  const SizedBox(height: S.x6),
                  const HiSection('Filter by status'),
                  const SizedBox(height: S.x3),
                  for (final st in const [
                    LabStatus.outOfRange,
                    LabStatus.sufficient,
                    LabStatus.optimal,
                    LabStatus.noData,
                  ])
                    Pressable(
                      onTap: () {
                        set.contains(st) ? set.remove(st) : set.add(st);
                        apply();
                      },
                      semanticLabel: st.label,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: S.x3),
                        child: Row(
                          children: [
                            HiCheckBox(set.contains(st), white: true),
                            const SizedBox(width: S.x5),
                            Text(
                              (st == LabStatus.noData
                                      ? 'No data available'
                                      : st.label)
                                  .toUpperCase(),
                              style: HI.sec.copyWith(
                                color: p.ink,
                                letterSpacing: 1.6,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  },
);

/// Search, FILTER & SORT and the biomarker cards grouped by status.
/// The list's sections: one "Results" while searching; by first letter for
/// A to Z; otherwise by status, worst first.
List<(String, List<LabMarker>)> labGroups(
  List<LabMarker> shown,
  LabSort sort, {
  required bool searching,
  required LabStatus Function(LabMarker) statusOf,
}) {
  final groups = <(String, List<LabMarker>)>[];
  if (searching) {
    if (shown.isNotEmpty) groups.add(('Results', shown));
  } else if (sort == LabSort.az) {
    // A to Z: by first letter, whatever the status, so it never reads like
    // the status order (with no results yet both were one list).
    for (final m in shown) {
      final letter = m.label.characters.first.toUpperCase();
      if (groups.isEmpty || groups.last.$1 != letter) {
        groups.add((letter, <LabMarker>[]));
      }
      groups.last.$2.add(m);
    }
  } else {
    for (final s in const [
      LabStatus.outOfRange,
      LabStatus.sufficient,
      LabStatus.optimal,
      LabStatus.noData,
    ]) {
      final l = [
        for (final m in shown)
          if (statusOf(m) == s) m,
      ];
      if (l.isNotEmpty) {
        groups.add((
          s == LabStatus.noData ? 'No Data Available' : s.label,
          l,
        ));
      }
    }
  }
  return groups;
}

class LabMarkerList extends StatefulWidget {
  /// marker → value; markers absent read No Data.
  final Map<String, double> values;
  final String? sex;

  /// Only these markers (a test's own); null for every marker.
  final Set<String>? only;
  const LabMarkerList({super.key, required this.values, this.sex, this.only});

  @override
  State<LabMarkerList> createState() => _LabMarkerListState();
}

class _LabMarkerListState extends State<LabMarkerList> {
  var _q = '';
  var _sort = LabSort.status;
  var _filter = <LabStatus>{};

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final q = _q.toLowerCase();
    final markers = [
      for (final m in kLabMarkers)
        if ((widget.only == null || widget.only!.contains(m.key)) &&
            (q.isEmpty || m.label.toLowerCase().contains(q)))
          m,
    ]..sort((a, b) => a.label.compareTo(b.label));
    LabStatus st(LabMarker m) =>
        m.status(widget.values[m.key], sex: widget.sex);
    final shown = [
      for (final m in markers)
        if (_filter.isEmpty || _filter.contains(st(m))) m,
    ];
    final groups = labGroups(shown, _sort, searching: q.isNotEmpty, statusOf: st);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SearchBox(onChanged: (v) => setState(() => _q = v)),
        const SizedBox(height: S.x4),
        Pressable(
          onTap: () async {
            final r = await showLabFilter(c, _sort, _filter);
            if (r != null && mounted) {
              setState(() {
                _sort = r.$1;
                _filter = r.$2;
              });
            }
          },
          semanticLabel: 'Filter and sort',
          child: Container(
            height: S.x12 + S.x2,
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            decoration: const BoxDecoration(
              color: HI.card,
              borderRadius: R.rLg,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'FILTER & SORT',
                    style: HI.sec.copyWith(color: p.ink, letterSpacing: 1.6),
                  ),
                ),
                Icon(LucideIcons.chevronDown, size: I.md, color: p.ink),
              ],
            ),
          ),
        ),
        if (groups.isEmpty) ...[
          const SizedBox(height: S.x8),
          Container(
            padding: const EdgeInsets.all(S.x8),
            decoration: BoxDecoration(
              borderRadius: R.rXl,
              border: Border.all(color: HI.rule),
            ),
            child: Column(
              children: [
                const SizedBox(
                  height: 90,
                  width: 70,
                  child: HiArt(HiArtKind.labs),
                ),
                const SizedBox(height: S.x4),
                Text('No results to show', style: HI.h1.copyWith(color: p.ink)),
                const SizedBox(height: S.x2),
                Text(
                  'Please change your filters and try again.',
                  textAlign: TextAlign.center,
                  style: HI.body.copyWith(color: p.ink2),
                ),
              ],
            ),
          ),
        ],
        for (final (title, list) in groups) ...[
          const SizedBox(height: S.x8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(title, style: HI.big.copyWith(color: p.ink)),
              ),
              Text(
                '${list.length} ${list.length == 1 ? 'Biomarker' : 'Biomarkers'}',
                style: F.stNote.copyWith(color: p.ink),
              ),
            ],
          ),
          const SizedBox(height: S.x3),
          for (final m in list) ...[
            LabMarkerCard(
              marker: m,
              value: widget.values[m.key],
              sex: widget.sex,
            ),
            const SizedBox(height: S.x3),
          ],
        ],
      ],
    );
  }
}

/// Latest value per marker, with the newest day.
Future<(Map<String, double>, String?)> latestLabValues() async {
  final out = <String, double>{};
  String? newest;
  for (final r in await LocalDb.labResults()) {
    final k = r['marker'] as String;
    if (out.containsKey(k)) continue; // newest first
    out[k] = (r['value'] as num).toDouble();
    final d = r['taken_on'] as String;
    if (newest == null || d.compareTo(newest) > 0) newest = d;
  }
  return (out, newest);
}

Map<LabStatus, int> labCounts(Map<String, double> values, String? sex) {
  final out = {for (final s in LabStatus.values) s: 0};
  for (final m in kLabMarkers) {
    final v = values[m.key];
    if (v == null) continue;
    final s = m.status(v, sex: sex);
    out[s] = out[s]! + 1;
  }
  return out;
}

// ─────────────────────────────── the screens ───────────────────────────────

/// A test row: the clipboard, name (count), state, date and a chevron.
class LabTestRow extends StatelessWidget {
  final LabTest test;
  final VoidCallback? onTap;
  final Widget? trailing;
  const LabTestRow({super.key, required this.test, this.onTap, this.trailing});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final t = test;
    final count = t.status == 'done' ? t.markers.length : t.pending.length;
    final state = switch (t.status) {
      'analyzing' =>
        LabAnalyzer.running(t.id)
            ? 'Analyzing your upload'
            : 'Analysis stopped',
      'review' => 'Ready to review',
      _ => null,
    };
    return Pressable(
      onTap: onTap,
      semanticLabel: t.name,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x3),
        child: Row(
          children: [
            Icon(LucideIcons.clipboardList, size: I.lg, color: p.ink2),
            const SizedBox(width: S.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${t.name} ($count)',
                    style: HI.rowText.copyWith(color: p.ink),
                  ),
                  if (state != null)
                    Text(state, style: HI.rowSub.copyWith(color: HI.ovulatory)),
                ],
              ),
            ),
            Flexible(
              child: Text(
                _dmy(t.takenOn),
                textAlign: TextAlign.right,
                style: HI.rowSub.copyWith(color: p.ink),
              ),
            ),
            const SizedBox(width: S.x2),
            trailing ??
                Icon(LucideIcons.chevronRight, size: I.md, color: p.ink),
          ],
        ),
      ),
    );
  }
}

class LabsSummaryScreen extends StatefulWidget {
  const LabsSummaryScreen({super.key});

  @override
  State<LabsSummaryScreen> createState() => _LabsSummaryScreenState();
}

class _LabsSummaryScreenState extends State<LabsSummaryScreen> {
  Map<String, double> _values = const {};
  String? _updated;
  List<LabTest> _tests = const [];

  @override
  void initState() {
    super.initState();
    _load();
    hormonalRevision.addListener(_load);
  }

  @override
  void dispose() {
    hormonalRevision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final (v, u) = await latestLabValues();
    final t = await HormonalStore.labTests();
    if (!mounted) return;
    setState(() {
      _values = v;
      _updated = u;
      _tests = t;
    });
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final sex = labSex(c);
    final pending = [
      for (final t in _tests)
        if (t.status != 'done') t,
    ];
    return HiPage(
      title: 'Labs Summary',
      wash: HI.trim3,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(S.x4, S.x4, S.x4, S.x12),
        children: [
          LabSummaryHeader(
            counts: labCounts(_values, sex),
            updated: _updated == null ? null : _dmy(_updated!),
          ),
          const SizedBox(height: S.x8),
          if (_tests.isEmpty)
            HiCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Already Have Labs Results?',
                    style: HI.rowText.copyWith(color: p.ink),
                  ),
                  const SizedBox(height: S.x2),
                  Text(
                    'Upload past lab results to track how your biomarkers '
                    'change over time.',
                    style: F.stNote.copyWith(color: p.ink2),
                  ),
                  const SizedBox(height: S.x5),
                  HiButton(
                    'Upload external labs',
                    filled: true,
                    rim: HI.row,
                    square: true,
                    onTap: () => openLabUpload(c),
                  ),
                ],
              ),
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Test History',
                    style: HI.big.copyWith(color: p.ink),
                  ),
                ),
                HiLink(
                  'View all',
                  onTap: () => go(c, const LabHistoryScreen()),
                ),
              ],
            ),
            if (pending.isNotEmpty) ...[
              const SizedBox(height: S.x5),
              Text('PENDING TESTS', style: HI.sec.copyWith(color: p.ink)),
              const SizedBox(height: S.x3),
              for (final t in pending) ...[
                HiCard(
                  padding: const EdgeInsets.symmetric(horizontal: S.x4),
                  child: LabTestRow(
                    test: t,
                    onTap: () => go(c, LabTestResultsScreen(testId: t.id)),
                  ),
                ),
                const SizedBox(height: S.x3),
              ],
            ],
            const SizedBox(height: S.x3),
            HiCard(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Have other tests?',
                          style: HI.rowText.copyWith(color: p.ink),
                        ),
                        const SizedBox(height: S.x2),
                        Text(
                          'Add more tests to track your biomarker progress '
                          'over time.',
                          style: F.stNote.copyWith(color: p.ink2),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: S.x3),
                  SizedBox(
                    width: 128,
                    child: HiButton(
                      'Upload tests',
                      filled: true,
                      rim: HI.row,
                      square: true,
                      onTap: () => openLabUpload(c),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: S.x6),
          LabMarkerList(values: _values, sex: sex),
        ],
      ),
    );
  }
}

class LabHistoryScreen extends StatefulWidget {
  const LabHistoryScreen({super.key});

  @override
  State<LabHistoryScreen> createState() => _LabHistoryScreenState();
}

class _LabHistoryScreenState extends State<LabHistoryScreen> {
  List<LabTest> _tests = const [];

  @override
  void initState() {
    super.initState();
    _load();
    hormonalRevision.addListener(_load);
  }

  @override
  void dispose() {
    hormonalRevision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final t = await HormonalStore.labTests();
    if (mounted) setState(() => _tests = t);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final years = <int, List<LabTest>>{};
    for (final t in _tests) {
      (years[dayOf(t.takenOn).year] ??= []).add(t);
    }
    return HiPage(
      title: 'Lab History',
      trailing: SwBarButton(
        LucideIcons.plus,
        'Upload',
        onTap: () => openLabUpload(c),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x10),
        children: [
          Text('Lab History', style: HI.h1.copyWith(color: p.ink)),
          const SizedBox(height: S.x2),
          Text(
            'See your full lab test history, including every lab upload.',
            style: HI.body.copyWith(color: p.ink2),
          ),
          for (final e in years.entries) ...[
            const SizedBox(height: S.x6),
            HiSection('${e.key}'),
            for (final t in e.value) ...[
              HiCard(
                padding: const EdgeInsets.symmetric(horizontal: S.x4),
                child: LabTestRow(
                  test: t,
                  onTap: () => go(c, LabTestResultsScreen(testId: t.id)),
                ),
              ),
              const SizedBox(height: S.x3),
            ],
          ],
          const SizedBox(height: S.x4),
          Container(
            padding: const EdgeInsets.all(S.x6),
            decoration: BoxDecoration(
              borderRadius: R.rXl,
              border: Border.all(color: HI.rule),
            ),
            child: Column(
              children: [
                const SizedBox(
                  height: 90,
                  width: 70,
                  child: HiArt(HiArtKind.labs),
                ),
                const SizedBox(height: S.x3),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: S.x2,
                    vertical: S.half,
                  ),
                  decoration: const BoxDecoration(
                    color: HI.beta,
                    borderRadius: R.rSm,
                  ),
                  child: Text('BETA', style: HI.sec.copyWith(color: p.ink)),
                ),
                const SizedBox(height: S.x2),
                Text(
                  'Have other labs?',
                  style: HI.cardHead.copyWith(color: p.ink),
                ),
                const SizedBox(height: S.x2),
                Text(
                  'Upload lab results from past doctor visits to track your '
                  'progress over time.',
                  textAlign: TextAlign.center,
                  style: HI.body.copyWith(color: p.ink2),
                ),
                const SizedBox(height: S.x5),
                HiButton(
                  'Upload external labs',
                  filled: true,
                  fill: HI.row,
                  square: true,
                  onTap: () => openLabUpload(c),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class LabTestResultsScreen extends StatefulWidget {
  final String testId;
  const LabTestResultsScreen({super.key, required this.testId});

  @override
  State<LabTestResultsScreen> createState() => _LabTestResultsScreenState();
}

class _LabTestResultsScreenState extends State<LabTestResultsScreen> {
  late String _id = widget.testId;
  LabTest? _t;
  List<LabTest> _all = const [];
  Map<String, double> _values = const {};
  var _open = false;

  @override
  void initState() {
    super.initState();
    _load();
    hormonalRevision.addListener(_load);
  }

  @override
  void dispose() {
    hormonalRevision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final all = await HormonalStore.labTests();
    final t = all.where((x) => x.id == _id).firstOrNull;
    final values = <String, double>{};
    if (t != null && t.status == 'done') {
      for (final r in await LocalDb.labResults()) {
        if (r['taken_on'] == t.takenOn && t.markers.contains(r['marker'])) {
          values[r['marker'] as String] = (r['value'] as num).toDouble();
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _all = all;
      _t = t;
      _values = values;
    });
  }

  Future<void> _review() async {
    final t = _t;
    if (t == null) return;
    await Navigator.of(context).push(
      themedRoute(
        (_) => LabEditBiomarkersScreen(test: t),
        name: 'LabEditBiomarkersScreen',
      ),
    );
    _load();
  }

  Future<void> _menu() async {
    final t = _t;
    if (t == null) return;
    final i = await showHiActions(
      context,
      rows: const [
        (LucideIcons.pencil, 'Edit biomarkers'),
        (LucideIcons.minus, 'Delete test'),
      ],
    );
    if (!mounted || i == null) return;
    if (i == 0) {
      if (t.status == 'analyzing' && LabAnalyzer.running(t.id)) return;
      return _review();
    }
    final yes = await showHiConfirm(
      context,
      title: 'Delete test',
      body:
          'This test and the values it added will be removed. This '
          'cannot be undone.',
      confirm: 'Yes, delete',
    );
    if (!yes) return;
    await HormonalStore.deleteLabTest(t);
    bumpHormonal();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final t = _t;
    final sex = labSex(c);
    Widget status(String title, String body, {Widget? action}) => Container(
      padding: const EdgeInsets.fromLTRB(S.x6, S.x8, S.x6, S.x8),
      decoration: BoxDecoration(
        borderRadius: R.rXl,
        border: Border.all(color: HI.rule),
      ),
      child: Column(
        children: [
          const SizedBox(height: 96, width: 76, child: HiArt(HiArtKind.labs)),
          const SizedBox(height: S.x4),
          Text(
            title,
            textAlign: TextAlign.center,
            style: HI.h1.copyWith(color: p.ink),
          ),
          const SizedBox(height: S.x2),
          Text(
            body,
            textAlign: TextAlign.center,
            style: HI.body.copyWith(color: p.ink2),
          ),
          if (action != null) ...[const SizedBox(height: S.x6), action],
        ],
      ),
    );
    return HiPage(
      title: 'Test Results',
      trailing: SwBarButton(
        LucideIcons.ellipsis,
        'More',
        onTap: t == null ? null : _menu,
      ),
      body: t == null
          ? const SizedBox()
          : ListView(
              padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x12),
              children: [
                HiCard(
                  padding: const EdgeInsets.symmetric(horizontal: S.x4),
                  child: LabTestRow(
                    test: t,
                    onTap: () => setState(() => _open = !_open),
                    trailing: Icon(
                      _open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                      size: I.md,
                      color: p.ink,
                    ),
                  ),
                ),
                if (_open) ...[
                  const SizedBox(height: S.x2),
                  Container(
                    padding: const EdgeInsets.fromLTRB(S.x6, S.x4, S.x6, S.x4),
                    decoration: const BoxDecoration(
                      color: HI.floor,
                      borderRadius: R.rXl,
                    ),
                    child: Column(
                      children: [
                        for (final y in {
                          for (final x in _all) dayOf(x.takenOn).year,
                        }) ...[
                          HiSection('$y'),
                          for (final x in _all)
                            if (dayOf(x.takenOn).year == y)
                              LabTestRow(
                                test: x,
                                onTap: () {
                                  setState(() {
                                    _id = x.id;
                                    _open = false;
                                  });
                                  _load();
                                },
                              ),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: S.x6),
                if (t.status == 'analyzing')
                  LabAnalyzer.running(t.id)
                      ? status(
                          'Analyzing your upload...',
                          'Extracting biomarkers from your uploaded lab '
                              'results and matching them to the biomarkers '
                              'Locus tracks.\n\nThis can take a minute. You '
                              'can leave this page; the test waits here when '
                              'it is ready.',
                        )
                      : status(
                          'Analysis stopped',
                          'The app closed before your upload was read. '
                              'Enter the values from your report instead.',
                          action: HiButton(
                            'Enter values',
                            filled: true,
                            onTap: _review,
                          ),
                        )
                else if (t.status == 'review')
                  status(
                    'Ready to review',
                    t.pending.isEmpty
                        ? labReviewNote(t) ?? 'Add the values from your report.'
                        : '${t.pending.length} biomarkers were found. '
                              'Confirm them before they are saved.',
                    action: HiButton(
                      'Review biomarkers',
                      filled: true,
                      onTap: _review,
                    ),
                  )
                else ...[
                  LabSummaryHeader(
                    counts: labCounts(_values, sex),
                    updated: _dmy(t.takenOn),
                  ),
                  const SizedBox(height: S.x6),
                  LabMarkerList(
                    values: _values,
                    sex: sex,
                    only: t.markers.toSet(),
                  ),
                ],
              ],
            ),
    );
  }
}

class BiomarkerDetailsScreen extends StatefulWidget {
  final String markerKey;
  const BiomarkerDetailsScreen({super.key, required this.markerKey});

  @override
  State<BiomarkerDetailsScreen> createState() => _BiomarkerDetailsScreenState();
}

class _BiomarkerDetailsScreenState extends State<BiomarkerDetailsScreen> {
  List<(String, double)> _history = const [];
  final _open = <int>{0};

  @override
  void initState() {
    super.initState();
    LocalDb.labResults(marker: widget.markerKey).then((rows) {
      if (!mounted) return;
      setState(
        () => _history = [
          for (final r in rows)
            (r['taken_on'] as String, (r['value'] as num).toDouble()),
        ],
      );
    });
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final m = kLabMarkersByKey[widget.markerKey];
    if (m == null) {
      return const HiPage(title: 'Biomarker Details', body: SizedBox());
    }
    final sex = labSex(c);
    final about = kLabAbout[m.key];
    final ref = m.rangeFor(sex), opt = m.optimalFor(sex);
    return HiPage(
      title: 'Biomarker Details',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x12),
        children: [
          Text(m.label, style: HI.h1.copyWith(color: p.ink)),
          if (about != null) ...[
            const SizedBox(height: S.x2),
            Text(
              '${about.$2.split('. ').first.replaceAll(RegExp(r'\.$'), '')}.',
              style: HI.body.copyWith(color: p.ink2),
            ),
          ],
          const SizedBox(height: S.x4),
          Align(
            alignment: Alignment.centerLeft,
            child: HiChip(m.category.label, on: false),
          ),
          const SizedBox(height: S.x5),
          if (_history.isEmpty)
            Container(
              padding: const EdgeInsets.all(S.x8),
              decoration: BoxDecoration(
                borderRadius: R.rXl,
                border: Border.all(color: HI.rule),
              ),
              child: Column(
                children: [
                  const SizedBox(
                    height: 96,
                    width: 76,
                    child: HiArt(HiArtKind.labs),
                  ),
                  const SizedBox(height: S.x4),
                  Text(
                    'No Labs Results Here Yet',
                    style: HI.h1.copyWith(color: p.ink),
                  ),
                  const SizedBox(height: S.x2),
                  Text(
                    'To see data for this biomarker, upload past lab results.',
                    textAlign: TextAlign.center,
                    style: HI.body.copyWith(color: p.ink2),
                  ),
                  const SizedBox(height: S.x5),
                  HiButton(
                    'Upload external labs',
                    filled: true,
                    rim: HI.row,
                    square: true,
                    onTap: () => openLabUpload(c),
                  ),
                ],
              ),
            )
          else ...[
            LabMarkerCard(marker: m, value: _history.first.$2, sex: sex),
            if (ref != null) ...[
              const SizedBox(height: S.x3),
              Text(
                'Reference range ${m.format(ref.low)}–${m.format(ref.high)} '
                '${m.unit}'
                '${opt == null ? '' : ' · optimal ${m.format(opt.low)}–${m.format(opt.high)}'}',
                style: F.stNote.copyWith(color: p.ink2),
              ),
            ],
            const SizedBox(height: S.x6),
            const HiSection('History'),
            for (final (d, v) in _history)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: S.x2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _dmy(d),
                        style: HI.rowText.copyWith(color: p.ink),
                      ),
                    ),
                    Text(
                      m.formatWithUnit(v),
                      style: HI.rowText.copyWith(color: p.ink),
                    ),
                    const SizedBox(width: S.x3),
                    LabStatusPill(m.status(v, sex: sex)),
                  ],
                ),
              ),
          ],
          if (about != null) ...[
            const SizedBox(height: S.x8),
            Text('Learn about ${m.label}', style: HI.h1.copyWith(color: p.ink)),
            const SizedBox(height: S.x4),
            Container(
              decoration: const BoxDecoration(
                color: HI.card,
                borderRadius: R.rXl,
              ),
              child: Column(
                children: [
                  for (final (i, (q, a)) in [
                    ('What is ${m.label}?', about.$1),
                    ('Why it matters', about.$2),
                  ].indexed) ...[
                    if (i > 0) Container(height: S.hair, color: HI.rule),
                    Pressable(
                      onTap: () => setState(
                        () =>
                            _open.contains(i) ? _open.remove(i) : _open.add(i),
                      ),
                      semanticLabel: q,
                      child: Padding(
                        padding: const EdgeInsets.all(S.x4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    q,
                                    style: HI.rowText.copyWith(color: p.ink),
                                  ),
                                ),
                                Icon(
                                  _open.contains(i)
                                      ? LucideIcons.chevronUp
                                      : LucideIcons.chevronDown,
                                  size: I.md,
                                  color: p.ink2,
                                ),
                              ],
                            ),
                            if (_open.contains(i)) ...[
                              const SizedBox(height: S.x2),
                              Text(a, style: F.stNote.copyWith(color: p.ink2)),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
