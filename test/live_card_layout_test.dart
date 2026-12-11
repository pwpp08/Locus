// The live workout card is a RemoteViews layout. Android inflates it in the
// system UI and refuses any class outside RemoteViews' allowed set; a refused
// notification crashes the app that posted it, and the resumed workout posts
// it again on every relaunch. A plain <View> spacer did exactly that.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _allowed = {
  'FrameLayout', 'LinearLayout', 'RelativeLayout', 'GridLayout',
  'AnalogClock', 'Button', 'Chronometer', 'ImageButton', 'ImageView',
  'ProgressBar', 'TextClock', 'TextView', 'ViewFlipper', 'ListView',
  'GridView', 'StackView', 'AdapterViewFlipper', 'ViewStub',
};

void main() {
  for (final name in ['live_card.xml', 'live_card_small.xml']) {
    test('$name uses only views a notification may inflate', () {
      final xml = File('android/app/src/main/res/layout/$name')
          .readAsStringSync()
          .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
      final tags = RegExp(r'<([A-Za-z][\w.]*)')
          .allMatches(xml)
          .map((m) => m.group(1)!)
          .where((t) => t != 'xml')
          .toSet();
      expect(tags.difference(_allowed), isEmpty);
    });
  }
}
