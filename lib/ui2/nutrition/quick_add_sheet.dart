// Quick add: just numbers. Energy (kcal or kJ), protein / fat / carbs in
// grams, and a name. A macro-only entry keeps its energy empty (unknown, not
// zero); the hint says what the macros add up to and offers to use it.

import 'package:flutter/material.dart';

import '../../data/db.dart' show LocalDb;
import '../../data/nutrition_store.dart';
import '../ui2.dart';
import 'food_parts.dart';

const double _kJPerKcal = 4.184;

/// Opens the quick add sheet. True when something was logged.
Future<bool> openQuickAdd(
  BuildContext c, {
  required String date,
  String? meal,
}) async =>
    await AppSheet.show<bool>(
      c,
      title: 'Quick add',
      child: QuickAddForm(
        date: date,
        meal: meal,
        onLogged: () => Navigator.of(c).pop(true),
      ),
    ) ??
    false;

/// The quick add fields and its Log button, usable in a sheet or a tab.
class QuickAddForm extends StatefulWidget {
  final String date;
  final String? meal;
  final VoidCallback onLogged;
  const QuickAddForm({
    super.key,
    required this.date,
    this.meal,
    required this.onLogged,
  });

  @override
  State<QuickAddForm> createState() => _QuickAddFormState();
}

class _QuickAddFormState extends State<QuickAddForm> {
  final _energy = TextEditingController();
  final _protein = TextEditingController();
  final _fat = TextEditingController();
  final _carbs = TextEditingController();
  final _name = TextEditingController();
  bool _kj = false;
  bool _busy = false;
  late String _meal = widget.meal ?? mealForHour(DateTime.now().hour);

  @override
  void dispose() {
    for (final c in [_energy, _protein, _fat, _carbs, _name]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _num(TextEditingController c) {
    final v = double.tryParse(c.text.trim().replaceAll(',', '.'));
    return v == null || !v.isFinite || v < 0 ? null : v;
  }

  /// Energy in kcal, whatever unit the field is in.
  double? get _kcal {
    final v = _num(_energy);
    return v == null ? null : (_kj ? v / _kJPerKcal : v);
  }

  double? get _macroKcal {
    final p = _num(_protein), f = _num(_fat), c = _num(_carbs);
    if (p == null && f == null && c == null) return null;
    return 4 * (p ?? 0) + 9 * (f ?? 0) + 4 * (c ?? 0);
  }

  bool get _valid =>
      _kcal != null || _num(_protein) != null || _num(_fat) != null ||
      _num(_carbs) != null;

  Future<void> _log() async {
    if (!_valid || _busy) return;
    setState(() => _busy = true);
    final db = await LocalDb.instance;
    final name = _name.text.trim();
    await NutritionDb.put(
      db,
      FoodEntry(
        id: NutritionDb.newId(),
        date: widget.date,
        meal: _meal,
        label: name.isEmpty ? 'Quick add' : name,
        atTs: stampFor(widget.date),
        kcal: _kcal,
        proteinG: _num(_protein),
        fatG: _num(_fat),
        carbsG: _num(_carbs),
        source: FoodSource.manual,
        confirmed: true,
      ),
    );
    if (mounted) {
      foodToast(context, 'Logged to ${mealName(_meal)}');
      widget.onLogged();
    }
  }

  void _useMacroSum() {
    final k = _macroKcal;
    if (k == null) return;
    setState(() => _energy.text = fmtNum(_kj ? k * _kJPerKcal : k));
  }

  Widget _num3(String label, TextEditingController c) => Expanded(
        child: AppField(
          controller: c,
          label: label,
          hint: 'g',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
      );

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final sum = _macroKcal;
    final fields = [
      _num3('Protein', _protein),
      _num3('Fat', _fat),
      _num3('Carbs', _carbs),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          child: AppField(
            controller: _energy,
            label: 'Energy',
            hint: _kj ? 'kJ' : 'kcal',
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
          ),
        ),
        const SizedBox(width: S.x2),
        FoodChip('kcal', on: !_kj, onTap: () => setState(() => _kj = false)),
        const SizedBox(width: S.x1),
        FoodChip('kJ', on: _kj, onTap: () => setState(() => _kj = true)),
      ]),
      if (sum != null) ...[
        const SizedBox(height: S.x2),
        Row(children: [
          Expanded(
            child: Text('Macro sum is ${fmtNum(_kj ? sum * _kJPerKcal : sum)} ${_kj ? 'kJ' : 'kcal'}',
                style: F.cap.copyWith(color: p.ink3)),
          ),
          if (_num(_energy) == null)
            TextAction('Use', _useMacroSum),
        ]),
      ],
      const SizedBox(height: S.x3),
      if (bigText(c))
        Column(children: [
          for (final f in fields) ...[
            Row(children: [f]),
            const SizedBox(height: S.x2),
          ],
        ])
      else
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < fields.length; i++) ...[
            if (i > 0) const SizedBox(width: S.x2),
            fields[i],
          ],
        ]),
      const SizedBox(height: S.x3),
      AppField(
        controller: _name,
        label: 'Name',
        hint: 'Quick add',
        textCapitalization: TextCapitalization.sentences,
      ),
      const SizedBox(height: S.x3),
      FoodMealChips(meal: _meal, onPick: (m) => setState(() => _meal = m)),
      const SizedBox(height: S.x4),
      BigButton('Log', busy: _busy, onTap: _valid && !_busy ? _log : null),
    ]);
  }
}
