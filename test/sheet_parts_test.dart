import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/profile/profile_sheets.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/fonts.dart';

final _key = GlobalKey();

Widget _app(Widget home) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      builder: (_, w) => RepaintBoundary(key: _key, child: w),
      home: home,
    );

/// Opens [open] from a button, settles, and shoots the page when SHEET_SHOTS
/// names a folder.
Future<void> _show(WidgetTester t, Future<void> Function(BuildContext) open,
    String name) async {
  t.view.physicalSize = const Size(412 * 2, 892 * 2);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  await t.pumpWidget(_app(Builder(
    builder: (c) => Scaffold(
      body: Center(
        child: Pressable(onTap: () => open(c), child: const Text('open')),
      ),
    ),
  )));
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
  final dir = Platform.environment['SHEET_SHOTS'];
  if (dir == null) return;
  final b = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final png = await t.runAsync(() async {
    final i = await b.toImage(pixelRatio: 1);
    final bytes = await i.toByteData(format: ui.ImageByteFormat.png);
    i.dispose();
    return bytes!.buffer.asUint8List();
  });
  File('$dir/$name.png').writeAsBytesSync(png!);
}

Color? _fill(WidgetTester t, Finder label) {
  final box = t.widget<Container>(find
      .ancestor(of: label, matching: find.byType(Container))
      .first);
  return (box.decoration as BoxDecoration?)?.color;
}

void main() {
  setUpAll(loadAppFonts);

  testWidgets('the gender sheet: chosen tile white, Cancel and Confirm',
      (t) async {
    String? got;
    await _show(t, (c) async => got = await pickGender(c, current: 'm'),
        'gender');
    expect(find.text('Set your gender'), findsOneWidget);
    expect(_fill(t, find.text('MAN')), DC.pure);
    expect(_fill(t, find.text('WOMAN')), SH.optionFill);
    expect(find.text('CANCEL'), findsOneWidget);
    expect(find.text('CONFIRM'), findsOneWidget);
    await t.tap(find.text('WOMAN'));
    await t.pump();
    expect(_fill(t, find.text('WOMAN')), DC.pure);
    await t.tap(find.text('CONFIRM'));
    await t.pumpAndSettle();
    expect(got, 'f');
  });

  testWidgets('a confirm is a centred card: white action over outlined Cancel',
      (t) async {
    bool? got;
    await _show(
        t,
        (c) async => got = await confirmRemove(c,
            title: 'Delete everything?',
            body: 'This permanently deletes this app\'s data on this device.',
            remove: 'Delete',
            keep: 'Cancel'),
        'confirm');
    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(CardDialog), findsOneWidget);
    expect(find.text('DELETE EVERYTHING?'), findsOneWidget);
    expect(find.text('CANCEL'), findsOneWidget);
    final go = t.widget<Text>(find.text('DELETE'));
    expect(go.style!.color, DC.scrim);
    expect(
      t.getTopLeft(find.text('DELETE')).dy,
      lessThan(t.getTopLeft(find.text('CANCEL')).dy),
    );
    await t.tap(find.text('DELETE'));
    await t.pumpAndSettle();
    expect(got, isTrue);
  });

  testWidgets('a text entry sheet returns what was typed', (t) async {
    String? got;
    await _show(
        t,
        (c) async => got = await showAppDialog<String>(c, builder: (d) {
              final ctl = TextEditingController(text: 'Locus 4');
              return AppDialog(
                title: 'Name this band',
                content: AppField(controller: ctl, maxLength: 20),
                actions: [
                  SheetActions(
                    cancel: 'Cancel',
                    go: 'Save',
                    onGo: () => Navigator.of(d).pop(ctl.text),
                  ),
                ],
              );
            }),
        'text_entry');
    await t.tap(find.text('SAVE'));
    await t.pumpAndSettle();
    expect(got, 'Locus 4');
  });

  testWidgets('a one-button popup gets one full-width button', (t) async {
    await _show(
        t,
        (c) => AppDialog.show(c, title: 'Saved', body: 'Done.', primary: 'OK'),
        'single');
    expect(find.text('OK'), findsOneWidget);
    expect(find.text('CANCEL'), findsNothing);
  });

  testWidgets('a dropdown opens as tiles and confirms the index', (t) async {
    int? got;
    await _show(
        t,
        (c) async => got = await showChoiceMenu(
            c, const ['Google Gemini', 'Ollama', 'LM Studio'], 0,
            title: 'Where the model runs'),
        'choice');
    await t.tap(find.text('OLLAMA'));
    await t.pump();
    await t.tap(find.text('CONFIRM'));
    await t.pumpAndSettle();
    expect(got, 1);
  });

  testWidgets('a sheet of actions returns the value tapped', (t) async {
    String? got;
    await _show(
        t,
        (c) async => got = await showSheetActions<String>(c,
            title: 'Workout',
            actions: const [('share', 'Share'), ('edit', 'Edit')]),
        'actions');
    await t.tap(find.text('EDIT'));
    await t.pumpAndSettle();
    expect(got, 'edit');
  });

  testWidgets('a time picker stands on the shared ground', (t) async {
    await _show(
        t,
        (c) => pickTime(c, initial: const TimeOfDay(hour: 7, minute: 30))
            .then((_) {}),
        'time');
    expect(find.byType(SheetGround), findsOneWidget);
    expect(find.byType(SheetHandle), findsOneWidget);
  });

  testWidgets('the country sheet', (t) async {
    await _show(t, (c) => pickCountry(c, current: 'HU').then((_) {}),
        'country');
    expect(find.byType(SheetFrame), findsOneWidget);
  });
}
