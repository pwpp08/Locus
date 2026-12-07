import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/custom_activities.dart';
import 'package:openstrap_edge/ui2/screens/add_activity.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
    Prefs.setString(kCustomActivitiesPref, '[]');
    resetCustomActivityCache();
  });

  test('a custom type joins the catalogue and resolves by its stored key', () {
    final a = addCustomActivity(
        (name: 'Climbing gym', icon: 'bolt', track: 'sets'));
    expect(a.typeKey, 'climbing_gym');
    expect(activityByName('climbing_gym')?.name, 'Climbing gym');
    expect(allActivities.map((x) => x.name), contains('Climbing gym'));
    // No MET: a guessed one would be a made-up calorie figure.
    expect(a.met, isNull);
    // Survives a reload from Prefs.
    resetCustomActivityCache();
    expect(activityByName('Climbing gym')?.track, Track.sets);
  });

  test('a name already taken is refused', () {
    expect(customActivityNameProblem('Running'), isNotNull);
    expect(customActivityNameProblem('  '), isNotNull);
    expect(customActivityNameProblem('Climbing gym'), isNull);
  });

  test('removing it takes it out of the list', () {
    addCustomActivity((name: 'Padel night', icon: 'tennis', track: 'duration'));
    removeCustomActivity('padel_night');
    expect(activityByName('padel_night'), isNull);
  });

  testWidgets('the chooser makes one and picks it', (t) async {
    ActivityChoice? picked;
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: ActivityChooser(onPick: (c) => picked = c, onBack: () {}),
      ),
    ));
    await t.tap(find.bySemanticsLabel('Create activity type'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField).last, 'Climbing gym');
    await t.ensureVisible(find.text('CREATE'));
    await t.tap(find.text('CREATE'));
    await t.pumpAndSettle();
    expect(picked?.activity?.name, 'Climbing gym');
  });
}
