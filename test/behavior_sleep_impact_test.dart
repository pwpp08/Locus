import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/behavior_impact.dart';
import 'package:openstrap_edge/ui2/screens/behavior_insights.dart';

void main() {
  test('a behavior read against sleep says minutes, not points', () {
    final days = [for (var i = 1; i <= 20; i++) '2026-11-${i.toString().padLeft(2, '0')}'];
    // Nights after reading: 7 h 40; the rest 7 h 18 (22 minutes more).
    final tst = {for (var i = 0; i < 20; i++) days[i]: i.isEven ? 460.0 : 438.0};
    final b = impactOf(BehaviorKind.journalTag, 'Read before bed', tst,
            yes: [for (var i = 0; i < 20; i += 2) days[i]],
            no: [for (var i = 1; i < 20; i += 2) days[i]])
        .asMinutes();
    expect(b.minutes, isTrue);
    expect(b.impact, 22);
    expect(impactText(b.impact!, minutes: true), '+22 min');
    expect(impactText(-4), '-4%');
  });
}
