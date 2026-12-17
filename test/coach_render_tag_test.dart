// A fast model sometimes writes the render call as text instead of making
// it; the coach reads that tag back into the call's arguments.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/coach/coach_engine.dart';

void main() {
  test('a written render call reads back as its arguments', () {
    final a = CoachEngine.parseRenderTag(
        '[render:line{title: "Recovery, last 7 days", unit: "%", data: '
        '{query: 3, x: "date", y: ["recovery"], names: ["Recovery"]}}]');
    expect(a, isNotNull);
    expect(a!['type'], 'line');
    expect(a['title'], 'Recovery, last 7 days');
    expect((a['data'] as Map)['query'], 3);
    expect((a['data'] as Map)['y'], ['recovery']);
  });

  test("single quotes and an apostrophe survive", () {
    final a = CoachEngine.parseRenderTag(
        "[render:bar{title: 'Today\"s sleep', note: \"Today's\"}]");
    expect(a!['title'], 'Today"s sleep');
    expect(a['note'], "Today's");
  });

  test('not a tag is null', () {
    expect(CoachEngine.parseRenderTag('[render:line{oops]'), isNull);
  });
}
