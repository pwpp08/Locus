// Holding a Home section hides it; the link at the foot brings it back.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/screens/home/home_hidden.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('hold to hide, then bring it back', (t) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: Column(children: [
          HideableSection(HomeSection.plan,
              // The card under it is tappable, as My Plan's is.
              child: Pressable(
                  onTap: () {},
                  child: const SizedBox(
                      width: 300, height: 100, child: Text('the plan')))),
          const HiddenSectionsLink(),
        ]),
      ),
    ));
    expect(find.textContaining(RegExp('hidden from home', caseSensitive: false)), findsNothing);

    await t.longPress(find.text('the plan'));
    await t.pumpAndSettle();
    await t.tap(find.textContaining(RegExp('hide from home', caseSensitive: false)));
    await t.pumpAndSettle();
    expect(find.text('the plan'), findsNothing);
    expect(HomeHidden.has(HomeSection.plan), isTrue);

    await t.tap(find.textContaining(RegExp('hidden from home', caseSensitive: false)));
    await t.pumpAndSettle();
    await t.tap(find.textContaining(RegExp('my plan', caseSensitive: false)));
    await t.pumpAndSettle();
    expect(find.text('the plan'), findsOneWidget);
    expect(HomeHidden.all, isEmpty);
  });
}
