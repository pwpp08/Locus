import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ai/food_ai.dart';
import 'package:openstrap_edge/ai/food_jobs.dart';
import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:openstrap_edge/coach/coach_engine.dart' show CoachException;

void main() {
  final config = CoachConfig();

  test('analyzing -> ready with the estimate; retry after failure', () async {
    var calls = 0;
    final jobs = FoodJobs(
      downscale: false,
      photoSaver: (id, b) async => '/tmp/$id.jpg',
      analyzer: (c, {String text = '', List<Uint8List> photos = const []}) async {
        calls++;
        if (calls == 1) throw CoachException('quota exceeded');
        return const FoodEstimate(
            title: 'Toast', items: [FoodGuess(name: 'Toast', grams: 40)]);
      },
    );
    final j = jobs.start(
        config: config, date: '2026-12-05', photo: Uint8List.fromList([1, 2]));
    expect(j.state, FoodJobState.analyzing);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(j.state, FoodJobState.failed);
    expect(j.error, 'quota exceeded');
    expect(j.photoPath, startsWith('/tmp/'));
    jobs.retry(j.id);
    expect(j.state, FoodJobState.analyzing);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(j.state, FoodJobState.ready);
    expect(j.result!.title, 'Toast');
    expect(jobs.jobsFor('2026-12-05'), [j]);
    jobs.dismiss(j.id, deletePhoto: false);
    expect(jobs.jobs, isEmpty);
  });

  test('an empty estimate is a failure, not a ready empty meal', () async {
    final jobs = FoodJobs(
      analyzer: (c, {String text = '', List<Uint8List> photos = const []}) async =>
          const FoodEstimate(title: '', items: []),
    );
    final j = jobs.start(config: config, date: 'd', text: 'nothing');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(j.state, FoodJobState.failed);
  });
}
