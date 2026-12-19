// The Home sections a person can put away: hold one to hide it, and bring it
// back from "Hidden from Home" at the foot of the page. Hiding only takes the
// card off Home; nothing it shows is turned off or deleted.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../../state/prefs.dart';
import '../../ui2.dart';

/// The sections that can be hidden, with the name each goes by.
enum HomeSection {
  journal('My Journal'),
  sleep('Tonight’s Sleep'),
  energy('Energy Reserve'),
  plan('My Plan');

  const HomeSection(this.title);
  final String title;
}

/// Which sections are hidden. Kept in [Prefs]; [changed] tells Home.
class HomeHidden {
  HomeHidden._();
  static const pref = 'home.hidden_sections';
  static final ValueNotifier<int> changed = ValueNotifier(0);

  static List<HomeSection> get all {
    final ids = Prefs.getString(pref, '').split(',');
    return [for (final s in HomeSection.values) if (ids.contains(s.name)) s];
  }

  static bool has(HomeSection s) => all.contains(s);

  static void set(HomeSection s, {required bool hidden}) {
    final now = {...all};
    hidden ? now.add(s) : now.remove(s);
    Prefs.setString(pref, [for (final x in now) x.name].join(','));
    changed.value++;
  }
}

/// A section of Home that can be hidden with a long press. Draws nothing,
/// [gap] included, while it is hidden.
class HideableSection extends StatelessWidget {
  const HideableSection(this.section,
      {super.key, required this.child, this.gap = S.x4, this.hold = true});
  final HomeSection section;
  final Widget child;

  /// The space over it.
  final double gap;

  /// False when [child] answers the long press itself.
  final bool hold;

  Future<void> _ask(BuildContext c) async {
    HapticFeedback.selectionClick();
    final hide = await showSheetActions<bool>(c,
        title: section.title, actions: const [(true, 'Hide from Home')]);
    if (hide == true) HomeHidden.set(section, hidden: true);
  }

  @override
  Widget build(BuildContext c) => ValueListenableBuilder<int>(
        valueListenable: HomeHidden.changed,
        child: child,
        builder: (c, _, child) {
          if (HomeHidden.has(section)) return const SizedBox.shrink();
          return Padding(
            padding: EdgeInsets.only(top: gap),
            child: hold
                ? Pressable(
                    onLongPress: () => _ask(c), pressScale: 1, child: child!)
                : child,
          );
        },
      );
}

/// The way back, at the foot of Home: shown only while something is hidden.
class HiddenSectionsLink extends StatelessWidget {
  const HiddenSectionsLink({super.key});

  Future<void> _open(BuildContext c) async {
    final pick = await showSheetActions<HomeSection>(c,
        title: 'Show on Home again',
        actions: [for (final s in HomeHidden.all) (s, s.title)]);
    if (pick != null) HomeHidden.set(pick, hidden: false);
  }

  @override
  Widget build(BuildContext c) => ValueListenableBuilder<int>(
        valueListenable: HomeHidden.changed,
        builder: (c, _, _) {
          final n = HomeHidden.all.length;
          if (n == 0) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: S.x4),
            child: Center(
              child: TextAction('Hidden from Home ($n)', () => _open(c),
                  icon: LucideIcons.eyeOff),
            ),
          );
        },
      );
}
