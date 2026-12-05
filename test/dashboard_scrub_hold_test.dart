// A long press on a card enters My Dashboard's edit mode, except while the
// finger is scrubbing a chart inside the card.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/home/home_dashboard_edit.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

void main() {
  testWidgets('hold on a chart scrubs; hold on the header edits', (t) async {
    var started = 0;
    double? scrubbed;
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: DashboardGrid(
          onStartEdit: () => started++,
          items: [
            DashItem(
              'stress',
              Column(children: [
                const SizedBox(height: 40, child: Text('HEADER')),
                SizedBox(
                  height: 80,
                  child: Scrubber(
                    value: scrubbed,
                    onChanged: (v) => scrubbed = v,
                    label: 'chart',
                    describe: (v) => '$v',
                    child: const SizedBox.expand(key: Key('chart')),
                  ),
                ),
              ]),
            ),
          ],
        ),
      ),
    ));

    Future<void> hold(Finder f) async {
      final g = await t.startGesture(t.getCenter(f));
      await t.pump(const Duration(seconds: 1));
      await g.up();
      await t.pump();
    }

    await hold(find.byKey(const Key('chart')));
    expect(started, 0);
    expect(scrubbed, isNotNull);

    await hold(find.text('HEADER'));
    expect(started, 1);
  });
}
