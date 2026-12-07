// Edit profile, laid out on its reference: the picture with a pencil on it,
// the name, then one labelled field after another (names, city, birthday,
// country, gender, units, height and weight) and Save pinned at the foot,
// dimmed until something has changed.
//
// What the profile keeps is unchanged: metric height and weight, the sex code
// ('m' or 'f'), the birthday as a day label. What was typed is stored only
// when it can be read: a typo stops the save and says so, it never wipes a
// stored value.

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../compute/profile.dart' show birthDateOf, wholeYearsOn;
import '../../data/countries.dart' show countryName;
import '../../data/day_label.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/display_text.dart';
import '../../state/units_controller.dart';
import '../onboarding/profile_setup.dart'
    show BirthdayPage, nameFields, namesOf;
import '../screens/dial_parts.dart' show kDialMargin;
import '../screens/weight_trend_screen.dart' show WeightTrendScreen;
import '../ui2.dart';
import 'my_profile.dart' show PfAvatar;
import 'profile.dart' show goto;
import 'profile_sheets.dart'
    show PfButton, changeProfilePhoto, genderWord, pickCountry, pickGender;

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];

class EditProfileView extends StatefulWidget {
  final Map<String, dynamic> initial;
  final Future<void> Function(Map<String, dynamic> fields) onSave;

  /// Display units for the height and weight fields. Null is metric, which is
  /// also what the storage is: the conversion only exists for imperial.
  final UnitsController? units;

  /// The page's name; My account opens this form as itself.
  final String? title;

  /// Drawn under the form: My account's sign-in group.
  final List<Widget> extra;

  const EditProfileView({
    super.key,
    required this.onSave,
    this.initial = const {},
    this.units,
    this.title,
    this.extra = const [],
  });

  @override
  State<EditProfileView> createState() => _EditProfileViewState();
}

class _EditProfileViewState extends State<EditProfileView> {
  late final UnitsController _u =
      widget.units ?? UnitsController.seed(UnitSystem.metric);
  late final _names = namesOf(widget.initial);
  late final _first = TextEditingController(text: _names.first);
  late final _last = TextEditingController(text: _names.last);
  late final _city =
      TextEditingController(text: _s(widget.initial['city']).trim());
  late final _age = TextEditingController(text: _s(widget.initial['age']));
  late final _height = TextEditingController(text: _u.heightField(_hCm));
  late final _weight = TextEditingController(text: _u.weightField(_wKg));
  late DateTime? _birth = birthDateOf(widget.initial);
  late String? _sex = (widget.initial['sex'] as String?)?.toLowerCase();
  late String? _country = _codeOf(widget.initial['country']);

  /// Height and weight as stored, metric. The text boxes show them in the
  /// chosen units; these are what the form compares and saves, so changing
  /// units back and forth never drifts them.
  late double? _hCm = (widget.initial['height_cm'] as num?)?.toDouble();
  late double? _wKg = (widget.initial['weight_kg'] as num?)?.toDouble();
  late final List<Object?> _base = _snap();

  static String _s(Object? v) => v == null ? '' : '$v';

  static String? _codeOf(Object? v) {
    final s = _s(v).trim();
    return s.isEmpty ? null : s.toUpperCase();
  }

  static double? _tenth(double? v) =>
      v == null ? null : (v * 10).roundToDouble() / 10;

  List<Object?> _snap() => [
        _first.text.trim(),
        _last.text.trim(),
        _city.text.trim(),
        _country,
        _birth == null ? null : dayLabelOf(_birth!),
        _sex,
        _tenth(_hCm),
        _tenth(_wKg),
        _birth == null ? _age.text.trim() : null,
      ];

  bool get _dirty => !listEquals(_snap(), _base);

  @override
  void initState() {
    super.initState();
    for (final t in [_first, _last, _city, _age]) {
      t.addListener(_again);
    }
  }

  void _again() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final t in [_first, _last, _city, _age, _height, _weight]) {
      t.dispose();
    }
    super.dispose();
  }

  /// A field that cannot be read is NOT a cleared field: blank still clears,
  /// a typo stops the save and says so.
  void _save() {
    final l = AppLocalizations.of(context);
    final age = Typed.of(_age.text);
    final height = Typed.of(_height.text);
    final weight = Typed.of(_weight.text);
    final birth = _birth;
    final bad = [
      if (birth == null && age.bad) (l?.settingsAgeFieldLabel ?? 'Age'),
      if (height.bad) uiText(context, _u.heightLabel),
      if (weight.bad) uiText(context, _u.weightLabel),
    ];
    if (bad.isNotEmpty) {
      sayUnreadable(context, bad);
      return;
    }
    final city = _city.text.trim();
    widget.onSave({
      ...nameFields(_first.text, _last.text),
      // Never written here, so passed through: the community's name for them.
      'username': widget.initial['username'],
      'sex': _sex,
      'city': city.isEmpty ? null : city,
      'country': _country,
      // The birth date decides the age when there is one.
      'age': birth == null
          ? age.value?.round()
          : wholeYearsOn(birth, DateTime.now()),
      'birth_date': birth == null ? null : dayLabelOf(birth),
      'height_cm': height.blank ? null : _hCm,
      'weight_kg': weight.blank ? null : _wKg,
    });
  }

  Future<void> _pickBirthday() async {
    final f = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (r) => BirthdayPage(
          initial: {
            'birth_date': _birth == null ? null : dayLabelOf(_birth!),
          },
          action: 'SAVE',
          progress: 1,
          onBack: () => Navigator.of(r).pop(),
          onDone: (f) => Navigator.of(r).pop(f),
        ),
      ),
    );
    if (f != null && mounted) {
      setState(() => _birth = DateTime.parse(f['birth_date'] as String));
    }
  }

  Future<void> _pickGender() async {
    final g = await pickGender(context, current: _sex);
    if (g != null && mounted) setState(() => _sex = g);
  }

  Future<void> _pickCountry() async {
    final k = await pickCountry(context, current: _country);
    if (k != null && mounted) setState(() => _country = k);
  }

  /// Switches the units and rewrites the two boxes in them.
  Future<void> _units(UnitSystem s) async {
    if (_u.system == s) return;
    final done = _u.setSystem(s);
    setState(() {
      _height.text = _u.heightField(_hCm);
      _weight.text = _u.weightField(_wKg);
    });
    await done;
  }

  String _birthText() {
    final b = _birth;
    return b == null ? '' : '${b.day} ${_months[b.month - 1]} ${b.year}';
  }

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    final whole = [_first.text.trim(), _last.text.trim()]
        .where((e) => e.isNotEmpty)
        .join(' ');
    final now = <String, dynamic>{
      'first_name': _first.text.trim(),
      'last_name': _last.text.trim(),
    };
    final imperial = _u.isImperial;
    return Scaffold(
      backgroundColor: PF.editFoot,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [PF.editTop, PF.editMid, PF.editFoot],
            stops: [0, PF.editMidAt, 1],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Column(children: [
            _Bar(widget.title ?? l?.settingsEditProfileNavTitle ?? 'Edit profile'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                    kDialMargin, 0, kDialMargin, S.x6),
                children: [
                  const SizedBox(height: PF.editToPhoto),
                  Padding(
                    padding: const EdgeInsets.only(left: S.x1 + S.hair),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _PhotoWithPen(user: now),
                    ),
                  ),
                  const SizedBox(height: PF.toName),
                  Padding(
                    padding: const EdgeInsets.only(left: S.x1 + S.hair),
                    child: Text(whole.isEmpty ? 'Your name' : whole,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: PF.name.copyWith(
                            color: whole.isEmpty ? PF.label : DC.pure)),
                  ),
                  const SizedBox(height: PF.toFirst),
                  _Labelled('First name',
                      _Text(_first, hint: 'First name', caps: true)),
                  _Labelled('Last name',
                      _Text(_last, hint: 'Last name', caps: true)),
                  _Labelled('City', _Text(_city, hint: 'City', caps: true)),
                  _Labelled(
                      'Birthday',
                      _Pick(_birthText(),
                          hint: 'Select', onTap: _pickBirthday)),
                  if (_birth == null)
                    _Labelled(
                        l?.settingsAgeFieldLabel ?? 'Age',
                        _Text(_age,
                            hint: 'Years', number: true, unit: 'years')),
                  _Labelled(
                      'Country',
                      _Pick(countryName(_country) ?? _country ?? '',
                          hint: 'Select', onTap: _pickCountry)),
                  _Labelled(
                      'Gender',
                      _Pick(genderWord(_sex),
                          hint: 'Select', onTap: _pickGender)),
                  _Labelled(
                    'Units',
                    _Segments(
                      imperial: imperial,
                      onPick: (i) => _units(
                          i ? UnitSystem.imperial : UnitSystem.metric),
                    ),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _Labelled(
                          'Height',
                          _Text(
                            _height,
                            hint: '--',
                            number: true,
                            unit: imperial ? 'in' : 'cm',
                            tall: true,
                            onChanged: (t) => setState(() {
                              _hCm = Typed.of(t).bad ? _hCm : _u.heightToCm(t);
                            }),
                          ),
                        ),
                      ),
                      const SizedBox(width: PF.bodyGap),
                      Expanded(
                        child: _Labelled(
                          'Weight',
                          _Text(
                            _weight,
                            hint: '--',
                            number: true,
                            unit: imperial ? 'lb' : 'kg',
                            tall: true,
                            onChanged: (t) => setState(() {
                              _wKg = Typed.of(t).bad ? _wKg : _u.weightToKg(t);
                            }),
                          ),
                        ),
                      ),
                    ],
                  ),
                  _Link('Weight over time',
                      onTap: () => goto(c, const WeightTrendScreen())),
                  const SizedBox(height: S.x3),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: S.x4),
                    child: Text(
                      'Your strain, calories, heart rate zones and Locus Age '
                      'are worked out from these.',
                      textAlign: TextAlign.center,
                      style: F.cap.copyWith(color: PF.label, height: 1.4),
                    ),
                  ),
                  ...widget.extra,
                ],
              ),
            ),
            ColoredBox(
              color: PF.editFoot,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                    PF.inset,
                    S.x3,
                    PF.inset,
                    PF.toEnd - S.x3 + MediaQuery.paddingOf(c).bottom / 2),
                child: PfButton('Save', onTap: _dirty ? _save : null),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

// ══════════════════ pieces ══════════════════

/// The bar: back at the left, the page's name in the middle.
class _Bar extends StatelessWidget {
  final String title;
  const _Bar(this.title);

  @override
  Widget build(BuildContext c) => SizedBox(
        height: S.x16 + S.x2,
        child: Stack(alignment: Alignment.center, children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: S.x4),
              child: Pressable(
                onTap: () => Navigator.of(c).maybePop(),
                semanticLabel:
                    AppLocalizations.of(c)?.supplementNavBack ?? 'Back',
                child: const SizedBox(
                  width: S.x12,
                  height: S.x12,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: CustomPaint(
                        size: Size(S.x3 + S.hair, S.x6), painter: _Back()),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x16),
            child: Text(title.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PF.bar.copyWith(color: DC.pure)),
          ),
        ]),
      );
}

/// The back chevron, a size heavier than the icon set's.
class _Back extends CustomPainter {
  const _Back();

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
      Path()
        ..moveTo(size.width - S.hair, S.hair)
        ..lineTo(S.hair, size.height / 2)
        ..lineTo(size.width - S.hair, size.height - S.hair),
      Paint()
        ..color = DC.pure
        ..style = PaintingStyle.stroke
        ..strokeWidth = S.half
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round);

  @override
  bool shouldRepaint(_Back old) => false;
}

/// The picture with a small pencil on its lower right corner.
class _PhotoWithPen extends StatelessWidget {
  final Map<String, dynamic> user;
  const _PhotoWithPen({required this.user});

  @override
  Widget build(BuildContext c) => SizedBox(
        width: PF.editPhoto + PF.penOutX,
        height: PF.editPhoto,
        child: Stack(clipBehavior: Clip.none, children: [
          PfAvatar(
              size: PF.editPhoto, user: user, onTap: () => changeProfilePhoto(c)),
          Positioned(
            right: 0,
            bottom: -PF.penOutY,
            child: Pressable(
              onTap: () => changeProfilePhoto(c),
              semanticLabel: 'Change profile photo',
              child: Container(
                width: PF.penW + PF.penHalo * 2,
                height: PF.penW + PF.penHalo * 2,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                    color: PF.penHaloInk,
                    borderRadius: BorderRadius.all(
                        Radius.circular(PF.penRadius + PF.penHalo))),
                child: Container(
                  width: PF.penW,
                  height: PF.penW,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                      color: PF.penFill,
                      borderRadius:
                          BorderRadius.all(Radius.circular(PF.penRadius))),
                  child: const Icon(LucideIcons.pencil,
                      size: I.md, color: DC.pure),
                ),
              ),
            ),
          ),
        ]),
      );
}

/// A small caps label over a field, and the gap after it.
class _Labelled extends StatelessWidget {
  final String label;
  final Widget field;
  const _Labelled(this.label, this.field);

  @override
  Widget build(BuildContext c) => Padding(
        padding: const EdgeInsets.only(bottom: PF.fieldGap),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: S.x1 + S.hair),
              child: Text(label.toUpperCase(),
                  style: PF.fieldLabel.copyWith(color: PF.label)),
            ),
            const SizedBox(height: PF.labelToField),
            field,
          ],
        ),
      );
}

/// The dark rounded box every field sits in.
BoxDecoration _box() => BoxDecoration(
      color: PF.fieldFill,
      borderRadius: R.rButton,
      border: Border.all(color: PF.fieldEdge, width: PF.fieldBorder),
    );

/// A field you type in.
class _Text extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final bool caps, number, tall;
  final String? unit;
  final ValueChanged<String>? onChanged;
  const _Text(
    this.controller, {
    required this.hint,
    this.caps = false,
    this.number = false,
    this.tall = false,
    this.unit,
    this.onChanged,
  });

  @override
  Widget build(BuildContext c) => Container(
        constraints:
            BoxConstraints(minHeight: tall ? PF.bodyFieldH : PF.fieldH),
        padding: const EdgeInsets.symmetric(horizontal: PF.fieldPad),
        alignment: Alignment.center,
        decoration: _box(),
        child: Row(children: [
          Expanded(
            child: AppField(
              bare: true,
              controller: controller,
              semanticLabel: hint,
              hint: hint,
              onChanged: onChanged,
              textStyle: PF.fieldText,
              keyboardType: number
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : TextInputType.name,
              textCapitalization:
                  caps ? TextCapitalization.words : TextCapitalization.none,
            ),
          ),
          if (unit != null) ...[
            const SizedBox(width: S.x2),
            Text(unit!, style: PF.fieldText.copyWith(color: PF.unit)),
          ],
        ]),
      );
}

/// A field that opens a picker: the value, or a dim hint.
class _Pick extends StatelessWidget {
  final String value, hint;
  final VoidCallback onTap;
  const _Pick(this.value, {required this.hint, required this.onTap});

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        semanticLabel: value.isEmpty ? hint : value,
        child: Container(
          constraints: const BoxConstraints(minHeight: PF.fieldH),
          padding: const EdgeInsets.symmetric(
              horizontal: PF.fieldPad, vertical: S.x2),
          alignment: Alignment.centerLeft,
          decoration: _box(),
          child: Text(value.isEmpty ? hint : value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PF.fieldText
                  .copyWith(color: value.isEmpty ? PF.label : DC.pure)),
        ),
      );
}

/// Imperial and Metric: one rounded track, the chosen half lifted.
class _Segments extends StatelessWidget {
  final bool imperial;
  final ValueChanged<bool> onPick;
  const _Segments({required this.imperial, required this.onPick});

  Widget _half(String label, bool on, bool value) => Expanded(
        child: Semantics(
          selected: on,
          child: Pressable(
            onTap: () => onPick(value),
            semanticLabel: label,
            child: Container(
              constraints: const BoxConstraints(
                  minHeight: PF.segH - PF.segPad * 2),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? PF.segOn : null,
                borderRadius: R.rLg,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(label.toUpperCase(),
                    style: PF.segText
                        .copyWith(color: on ? DC.pure : PF.segOff)),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext c) => Container(
        padding: const EdgeInsets.all(PF.segPad),
        decoration: BoxDecoration(
          color: PF.segFill,
          borderRadius: R.rButton,
          border: Border.all(color: PF.segEdge, width: PF.fieldBorder),
        ),
        child: Row(children: [
          _half('Imperial', imperial, true),
          _half('Metric', !imperial, false),
        ]),
      );
}

/// A line that opens another page, in the field's own box.
class _Link extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _Link(this.label, {required this.onTap});

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        semanticLabel: label,
        child: Container(
          constraints: const BoxConstraints(minHeight: PF.fieldH),
          padding: const EdgeInsets.symmetric(
              horizontal: PF.fieldPad, vertical: S.x2),
          decoration: _box(),
          child: Row(children: [
            Expanded(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PF.fieldText.copyWith(color: DC.pure)),
            ),
            const Icon(LucideIcons.chevronRight, size: I.md, color: PF.unit),
          ]),
        ),
      );
}
