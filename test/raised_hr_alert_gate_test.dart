// "Raised Heart Rate" every morning about nights inside the usual range (the
// user, 2026-12-17). The illness CUSUM adds up nights a little over the
// median and can stay red for days; the alert now also needs the night it is
// about to sit above the usual range the Health Monitor shows.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/findings.dart';

const _today = '2026-10-31';

/// 30 nights alternating 50/52/54 bpm, then [night] on the alert's night;
/// the illness detector says red about that night.
Map<String, dynamic> _cd(double night) {
  final recent = <Map<String, dynamic>>[];
  for (var i = 1; i <= 30; i++) {
    recent.add({
      'date': '2026-10-${i.toString().padLeft(2, '0')}',
      'rhr': 50.0 + (i % 3) * 2,
      'unsettled': false,
    });
  }
  recent.add({'date': _today, 'rhr': night, 'unsettled': false, 'illness': true});
  return {
    'recent': recent,
    'illness': {'date': _today, 'state': 'red'},
  };
}

bool _raised(List<ExceptionNotice> n) => n.any(
    (x) => x.findings.any((f) => f.kind == FindingKind.illness));

void main() {
  test('a red verdict about a night inside the usual range is not sent', () {
    expect(rhrAboveUsual(_cd(53), _today), isFalse);
    expect(_raised(planExceptionNotices(_cd(53), today: _today)), isFalse);
  });

  test('a red verdict about a night above it is', () {
    expect(rhrAboveUsual(_cd(60), _today), isTrue);
    expect(_raised(planExceptionNotices(_cd(60), today: _today)), isTrue);
  });

  test('with too few nights to know the range, the alert stands', () {
    final cd = {
      'recent': [
        {'date': '2026-10-30', 'rhr': 50.0, 'unsettled': false},
        {'date': _today, 'rhr': 51.0, 'unsettled': false, 'illness': true},
      ],
      'illness': {'date': _today, 'state': 'red'},
    };
    expect(rhrAboveUsual(cd, _today), isNull);
    expect(_raised(planExceptionNotices(cd, today: _today)), isTrue);
  });

  test('the findings log says the same', () {
    expect(
        findingsHistory(_cd(53)).any((f) => f.kind == FindingKind.illness),
        isFalse);
    expect(
        findingsHistory(_cd(60)).any((f) => f.kind == FindingKind.illness),
        isTrue);
  });
}
