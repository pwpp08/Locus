import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/activity_classifier.dart';
import 'package:openstrap_edge/compute/personal_learning.dart';

BoutFeatures bout({
  required double mean,
  required double peak,
  required double sd,
  double? still,
  double? motion,
  double? cadence,
  int minutes = 50,
  DateTime? at,
}) {
  final start = (at ?? DateTime(2026, 12, 8, 18, 0)).millisecondsSinceEpoch ~/ 1000;
  return BoutFeatures(
    startSec: start,
    endSec: start + minutes * 60,
    hrrMean: mean,
    hrrPeak: peak,
    hrrSd: sd,
    stillShare: still,
    motionMedian: motion,
    cadenceSpm: cadence,
    cadenceCover: cadence == null ? 0 : 1,
  );
}

BoutExample ex(String id, String label, BoutFeatures f) =>
    BoutExample(id, label, boutVector(f), f.startSec);

void main() {
  group('PersonalBoutModel', () {
    // This person's weights session: heart up and wandering, wrist half still.
    List<BoutExample> lifting(int n) => [
          for (var i = 0; i < n; i++)
            ex('l$i', 'weightlifting',
                bout(mean: .45 + i * .01, peak: .75, sd: .13, still: .35, motion: .16, minutes: 55 + i * 3)),
        ];
    // And their volleyball: higher, steadier heart and a restless wrist.
    List<BoutExample> volley(int n) => [
          for (var i = 0; i < n; i++)
            ex('v$i', 'volleyball',
                bout(mean: .62 + i * .01, peak: .9, sd: .08, still: .05, motion: .32, minutes: 80 + i * 4)),
        ];

    test('names a bout after the examples it sits beside', () {
      final m = PersonalBoutModel([...lifting(4), ...volley(4)]);
      final half = bout(mean: .47, peak: .76, sd: .12, still: .33, motion: .17, minutes: 60);
      expect(m.predict(half), 'weightlifting');
    });

    test('keeps the two apart: the bout that looked like volleyball is not', () {
      // The reported mistake: a lifting session read as volleyball.
      final m = PersonalBoutModel([...lifting(5), ...volley(5)]);
      final liftish = bout(mean: .5, peak: .78, sd: .14, still: .3, motion: .18, minutes: 62);
      expect(m.predict(liftish), isNot('volleyball'));
    });

    test('says nothing with too few examples', () {
      final m = PersonalBoutModel([...lifting(3), ...volley(2)]);
      expect(m.predict(bout(mean: .47, peak: .76, sd: .12, still: .33, motion: .17)),
          isNull);
    });

    test('says nothing for a sport it has only two examples of', () {
      final m = PersonalBoutModel([...lifting(5), ...volley(2)]);
      final volleyish = bout(mean: .63, peak: .9, sd: .08, still: .05, motion: .32, minutes: 82);
      expect(m.predict(volleyish), isNot('volleyball'));
    });

    test('says nothing for a bout unlike anything it has seen', () {
      final m = PersonalBoutModel([...lifting(5), ...volley(5)]);
      final odd = bout(mean: .95, peak: 1.1, sd: .02, still: .9, motion: .01, cadence: 190, minutes: 8);
      expect(m.predict(odd), isNull);
    });

    test('abstains when its neighbours disagree', () {
      final m = PersonalBoutModel([
        for (var i = 0; i < 3; i++)
          ex('a$i', 'tennis', bout(mean: .55, peak: .8, sd: .1, still: .2, motion: .22)),
        for (var i = 0; i < 3; i++)
          ex('b$i', 'padel', bout(mean: .55, peak: .8, sd: .1, still: .2, motion: .22)),
      ]);
      expect(m.predict(bout(mean: .55, peak: .8, sd: .1, still: .2, motion: .22)),
          isNull);
    });

    test('a bout with no wrist reading is compared on what it has', () {
      final m = PersonalBoutModel([...lifting(5), ...volley(5)]);
      final noWrist = bout(mean: .62, peak: .9, sd: .08, minutes: 82);
      // Eight of ten dimensions are there; the heart and length still decide.
      expect(m.predict(noWrist), 'volleyball');
    });
  });

  test('mergeBoutExamples keeps one example per session, newest first', () {
    final a = BoutExample('s1', 'tennis', List.filled(kBoutDims, .5), 100);
    final a2 = BoutExample('s1', 'padel', List.filled(kBoutDims, .5), 100);
    final b = BoutExample('s2', 'tennis', List.filled(kBoutDims, .5), 200);
    final merged = mergeBoutExamples([a], [a2, b], cap: 10);
    expect([for (final e in merged) e.id], ['s2', 's1']);
    expect(merged.last.label, 'padel');
    expect(mergeBoutExamples([a, b], const [], cap: 1).single.id, 's2');
  });

  test('an example survives the ledger', () {
    final e = ex('s', 'tennis', bout(mean: .5, peak: .8, sd: .1, still: .2));
    final back = BoutExample.fromJson(e.toJson())!;
    expect(back.id, 's');
    expect(back.label, 'tennis');
    expect(back.v, e.v);
  });

  group('learnSleepShift', () {
    const now = 1800000000;
    SleepCorrection night(int i, int onDiff, int offDiff, {bool edited = true}) {
      final off = now - i * 86400;
      return SleepCorrection(
        day: 'd$i',
        autoOn: off - 8 * 3600,
        autoOff: off,
        userOn: off - 8 * 3600 + onDiff,
        userOff: off + offDiff,
        edited: edited,
      );
    }

    test('moves nothing until five nights are on record', () {
      final c = [for (var i = 0; i < 4; i++) night(i, -1800, 600)];
      expect(learnSleepShift(c, nowSec: now), isNull);
    });

    test('learns an onset the person keeps pulling earlier', () {
      final c = [for (var i = 0; i < 6; i++) night(i, -25 * 60, 0)];
      final s = learnSleepShift(c, nowSec: now)!;
      expect(s.onsetSec, lessThan(-15 * 60));
      expect(s.onsetSec, greaterThanOrEqualTo(-25 * 60));
      expect(s.wakeSec, 0);
    });

    test('does not move on corrections that point both ways', () {
      final c = [
        for (var i = 0; i < 8; i++) night(i, i.isEven ? -30 * 60 : 30 * 60, 0),
      ];
      expect(learnSleepShift(c, nowSec: now), isNull);
    });

    test('ignores a shift too small to be a habit', () {
      final c = [for (var i = 0; i < 8; i++) night(i, -120, 90)];
      expect(learnSleepShift(c, nowSec: now), isNull);
    });

    test('nights confirmed untouched pull the shift back toward nothing', () {
      final edited = [for (var i = 0; i < 4; i++) night(i, -30 * 60, 0)];
      final kept = [
        for (var i = 4; i < 12; i++) night(i, 0, 0, edited: false),
      ];
      expect(learnSleepShift([...edited, ...kept], nowSec: now), isNull);
    });

    test('needs three edited nights, not only confirmations', () {
      final c = [
        night(0, -30 * 60, 0),
        night(1, -30 * 60, 0),
        for (var i = 2; i < 8; i++) night(i, -30 * 60, 0, edited: false),
      ];
      expect(learnSleepShift(c, nowSec: now), isNull);
    });

    test('never moves a night by more than 45 minutes', () {
      final c = [for (var i = 0; i < 30; i++) night(i, -3 * 3600, 3 * 3600)];
      final s = learnSleepShift(c, nowSec: now)!;
      expect(s.onsetSec, -SleepShift.maxSec);
      expect(s.wakeSec, SleepShift.maxSec);
    });

    test('nights older than ninety days are forgotten', () {
      final c = [for (var i = 100; i < 110; i++) night(i, -30 * 60, 0)];
      expect(learnSleepShift(c, nowSec: now), isNull);
    });
  });

  group('SleepShift.apply', () {
    test('moves both edges', () {
      const s = SleepShift(-1200, 600, 6);
      final w = s.apply(1000000, 1000000 + 8 * 3600)!;
      expect(w.onsetSec, 1000000 - 1200);
      expect(w.offsetSec, 1000000 + 8 * 3600 + 600);
    });

    test('leaves an implausible night alone', () {
      const s = SleepShift(0, -3 * 3600, 6);
      expect(s.apply(1000000, 1000000 + 4 * 3600), isNull);
    });
  });

  group('recordCorrection', () {
    SleepCorrection c(String d, int auto, int user, {bool edited = true}) =>
        SleepCorrection(
            day: d,
            autoOn: auto,
            autoOff: auto + 28800,
            userOn: user,
            userOff: user + 28800,
            edited: edited);

    test('a night edited twice keeps its first detection', () {
      final first = recordCorrection(const [], c('d', 1000, 400));
      final again = recordCorrection(first, c('d', 700, 100));
      expect(again.single.autoOn, 1000);
      expect(again.single.userOn, 100);
    });

    test('an edit after a confirmation still counts as edited', () {
      final first = recordCorrection(const [], c('d', 1000, 1000, edited: false));
      final again = recordCorrection(first, c('d', 1000, 500));
      expect(again.single.edited, isTrue);
    });
  });
}
