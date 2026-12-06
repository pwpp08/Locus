import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/expenditure.dart';
import 'package:openstrap_edge/data/day_label.dart';

String _d(DateTime end, int back) =>
    dayLabelOf(DateTime(end.year, end.month, end.day - back));

void main() {
  final end = DateTime(2026, 12, 5);
  const profile = {'age': 30, 'sex': 'm', 'height_cm': 180, 'weight_kg': 80};

  test('adaptive: stable weight means expenditure equals intake', () {
    final intake = {for (var i = 0; i < 20; i++) _d(end, i): 2600.0};
    final weights = {for (var i = 0; i < 20; i += 3) _d(end, i): 80.0};
    final e = computeExpenditure(
        intakeByDay: intake, weightByDay: weights, strapByDay: const {}, until: end);
    expect(e!.source, ExpenditureSource.adaptive);
    expect(e.kcal, closeTo(2600, 1));
    expect(e.days, 20);
  });

  test('adaptive: losing weight means burning more than eaten', () {
    final intake = {for (var i = 0; i < 28; i++) _d(end, i): 2000.0};
    // 80 kg 27 days ago down to 79 kg (raw, trend lags but still falls)
    final weights = {
      for (var i = 0; i <= 27; i += 3) _d(end, 27 - i): 80.0 - i / 27.0,
    };
    final e = computeExpenditure(
        intakeByDay: intake, weightByDay: weights, strapByDay: const {}, until: end);
    expect(e!.source, ExpenditureSource.adaptive);
    expect(e.kcal, greaterThan(2000));
    expect(e.kcal, lessThan(2400));
  });

  test('too few complete days falls back to the strap mean', () {
    final intake = {for (var i = 0; i < 10; i++) _d(end, i): 2000.0};
    final weights = {_d(end, 20): 80.0, _d(end, 0): 79.0};
    final strap = {for (var i = 0; i < 10; i++) _d(end, i): 2400.0 + i};
    final e = computeExpenditure(
        intakeByDay: intake, weightByDay: weights, strapByDay: strap, until: end);
    expect(e!.source, ExpenditureSource.strap);
    expect(e.kcal, closeTo(2404.5, 0.01));
    expect(e.days, 10);
  });

  test('a day the band was off for hours does not drag the strap mean down', () {
    final strap = {
      for (var i = 0; i < 6; i++) _d(end, i): 2500.0,
      _d(end, 6): 1300.0, // worn half the day
    };
    final e = computeExpenditure(
        intakeByDay: const {}, weightByDay: const {}, strapByDay: strap, until: end);
    expect(e!.source, ExpenditureSource.strap);
    expect(e.kcal, 2500);
    expect(e.days, 6);
  });

  test('weight span under 10 days is not enough for adaptive', () {
    final intake = {for (var i = 0; i < 20; i++) _d(end, i): 2000.0};
    final weights = {_d(end, 5): 80.0, _d(end, 0): 79.0};
    final e = computeExpenditure(
        intakeByDay: intake, weightByDay: weights, strapByDay: const {}, until: end,
        profile: profile);
    expect(e!.source, ExpenditureSource.formula);
  });

  test('implausible adaptive result is rejected', () {
    final intake = {for (var i = 0; i < 20; i++) _d(end, i): 900.0};
    final weights = {_d(end, 18): 80.0, _d(end, 0): 80.0};
    final e = computeExpenditure(
        intakeByDay: intake, weightByDay: weights, strapByDay: const {}, until: end);
    expect(e, isNull, reason: '900 kcal burn is not plausible; no profile');
  });

  test('formula is Mifflin x 1.4 and needs the whole profile', () {
    final e = computeExpenditure(
        intakeByDay: const {}, weightByDay: const {}, strapByDay: const {},
        until: end, profile: profile);
    expect(e!.source, ExpenditureSource.formula);
    expect(e.kcal, closeTo((10 * 80 + 6.25 * 180 - 150 + 5) * 1.4, 0.01));
    expect(
        computeExpenditure(
            intakeByDay: const {}, weightByDay: const {}, strapByDay: const {},
            until: end, profile: const {'age': 30}),
        isNull);
  });
}
