// The shell.
//
// Home · Health · (+) · Strength · More. Home is today; Health is the longer-term
// picture; More is the profile, devices and settings. Between them sit two
// buttons that are NOT destinations: the Action (+) button, the quickest way
// to start an activity, write the journal or go live, and the coach. A button
// opens something over the shell and leaves the selected tab where it was.
//
// The bar is a frosted Glass pill that FLOATS over the tabs, which run
// full-bleed behind it; the active tab is a volt pill with dark ink. Every
// tab's scroll view ends in `S.navClear(context)` of padding so its last row
// can be lifted clear of it.
//
// The bar is the user's: a long press on a tab opens a sheet to reorder the
// tabs and hide the ones they never use (Home and More always stay: Home is the
// way back into the app, More is where Settings and the way to undo this live).
// The choice is kept in [Prefs.navTabs]; a hidden tab is still built and kept
// alive the same way, it just has no button.
//
// There is no fourth tab, and the type system is what says so — [ShellDomain]
// is a closed enum and [AppShell] takes a builder keyed by it, so "just add a
// tab for X" is a change to this file with a reviewer attached, not something
// a screen can do on its own. Anything that feels like another destination is
// a section or a pushed screen inside the domain that owns it — Sleep and
// Strain are the deep dives behind their dials on Home.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../community/community_service.dart';
import '../state/ai_button_prefs.dart';
import 'lucide.dart';
import 'logo.dart' show LocusMarkPainter;

import '../l10n/app_localizations.dart';
import '../state/prefs.dart';
import '../updater/update_service.dart';
import 'activity_icons.dart';
import 'grammar.dart';
import 'theme.dart';
import 'wide.dart';

/// The four destinations. The order is stored (a tab's index): the bar's own
/// order is [kDefaultTabs].
enum ShellDomain {
  today('Home', ActIcons.tabHome, C.dialStrain),
  strength('Strength', ActIcons.tabStrength, C.dialStrain),
  health('Health', ActIcons.tabHealth, C.dialStrain),
  more('More', ActIcons.tabMore, C.stressLow),

  /// Teams, leaderboards, chat and the feed. Off the bar until the person
  /// adds it under Customise tabs; always behind a door in More.
  community('Community', ActIcons.tabHumans, C.dialStrain);

  const ShellDomain(this.label, this.icon, this.accent);

  final String label;
  final IconData icon;

  /// The tab's mark, traced off the reference's bar.
  Widget glyph(double size, Color color) =>
      Icon(icon, size: size, color: color);

  /// [label] in the user's language. Own keys rather than the screen titles,
  /// so two tabs can never end up with the same translated word.
  String title(BuildContext c) {
    final l = AppLocalizations.of(c);
    return switch (this) {
          ShellDomain.today => l?.tabHome,
          ShellDomain.strength => 'Strength',
          ShellDomain.health => 'Health',
          ShellDomain.more => l?.tabMore,
          ShellDomain.community => 'Community',
        } ??
        label;
  }

  /// The domain's pigment — the hue of its hero glow, NOT of the tab bar.
  /// Use `P.of(context).on(accent)` for text and `.fill(accent)` for a filled
  /// surface — the raw value is not AA-safe.
  final Color accent;
}

// There is no `Domain` InheritedWidget. Screens take their accent as a
// parameter, which is honest about where it comes from.

/// The bar as it ships, and as "Reset" restores it.
const List<ShellDomain> kDefaultTabs = [
  ShellDomain.today,
  ShellDomain.health,
  ShellDomain.strength,
  ShellDomain.more,
];

/// Tabs that cannot be hidden.
const Set<ShellDomain> kPinnedTabs = {ShellDomain.today, ShellDomain.more};

/// The bar a saved string describes. Anything unreadable, empty or repeated
/// falls back toward the default, and a pinned tab missing from a stored list
/// is put back: a bar with no More has no way to be undone.
List<ShellDomain> tabsFromPref(String raw) {
  final out = <ShellDomain>[];
  for (final name in raw.split(',')) {
    // Macros was this tab's name before the meal tracker went.
    final wanted = name.trim() == 'macros' ? ShellDomain.health.name : name.trim();
    for (final d in ShellDomain.values) {
      if (d.name == wanted && !out.contains(d)) out.add(d);
    }
  }
  if (out.isEmpty) return [...kDefaultTabs];
  if (!out.contains(ShellDomain.today)) out.insert(0, ShellDomain.today);
  if (!out.contains(ShellDomain.more)) out.add(ShellDomain.more);
  return out;
}

String tabsToPref(List<ShellDomain> tabs) => tabs.map((d) => d.name).join(',');

class AppShell extends StatefulWidget {
  /// Builds the body of one domain. Called lazily — a tab is not built until
  /// it is first selected, then kept alive by the [IndexedStack].
  final Widget Function(BuildContext context, ShellDomain domain) builder;

  final ShellDomain initial;

  /// Notified on every tab change, including a re-tap of the current tab
  /// (which domains conventionally use to scroll to top) and a return via Back.
  final void Function(ShellDomain domain)? onSelect;

  /// The Action (+) button. Null hides it (unless [onActionAt] is given).
  final void Function(BuildContext context)? onAction;

  /// The Action (+) button with its global rectangle, for anchored menus.
  /// Takes precedence over [onAction] when both are supplied.
  final void Function(BuildContext context, Rect anchor)? onActionAt;

  /// The floating coach button. Null hides it; so does the user, in
  /// [AiButtonPrefs], which also sets its size, spot and strength.
  final void Function(BuildContext context)? onAi;

  /// A long press on the floating coach button: its own settings.
  final void Function(BuildContext context)? onAiHold;

  /// Pinned between the domain and the tab bar, above every tab. This is not
  /// a general slot — it exists for state that is RUNNING and is not on
  /// screen, which today means a minimised workout. A domain's own content
  /// belongs inside the domain.
  final Widget? banner;

  const AppShell({
    super.key,
    required this.builder,
    this.initial = ShellDomain.today,
    this.onSelect,
    this.onAction,
    this.onActionAt,
    this.onAi,
    this.onAiHold,
    this.banner,
  });

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  /// The tabs on the bar, in order. A tab that is not here is hidden.
  late List<ShellDomain> _tabs =
      tabsFromPref(Prefs.getString(Prefs.navTabs, ''));
  late ShellDomain _current = widget.initial;
  late final Set<ShellDomain> _built = {widget.initial};
  // Tabs are kept alive, not pushed onto the Navigator. Keep their history
  // here so Android Back can return to the previous tab. A restored tab or
  // cold-launch deep link has Home as its way back into the app.
  late final List<ShellDomain> _history = [
    if (widget.initial != ShellDomain.today) ShellDomain.today,
  ];

  void _select(ShellDomain d) {
    setState(() {
      // Each tab at most once, most recent last, so switching back and forth
      // between two tabs does not add a Back press per switch. Home stays in
      // as the way back into the app even while it is the tab on screen.
      if (d != _current) {
        _history.remove(_current);
        // Leaving Home puts it back at the bottom, never on top: it is the
        // last stop before Back leaves the app.
        if (_current == ShellDomain.today) {
          _history.insert(0, _current);
        } else {
          _history.add(_current);
        }
        if (d != ShellDomain.today) _history.remove(d);
      }
      _current = d;
      _built.add(d);
    });
    widget.onSelect?.call(d);
  }

  /// The sheet behind a long press on any tab.
  Future<void> _customise(BuildContext c) async {
    final next = await AppSheet.open<List<ShellDomain>>(c,
        scroll: true, builder: (_) => NavBarEditor(tabs: _tabs));
    if (next == null || !mounted) return;
    setState(() => _tabs = next);
    Prefs.setString(Prefs.navTabs, tabsToPref(next));
    // Hiding the tab you are standing on would leave the bar with nothing lit.
    if (!next.contains(_current)) _select(ShellDomain.today);
  }

  void _back() {
    if (_history.isEmpty) return;
    setState(() {
      _current = _history.removeLast();
      _built.add(_current);
    });
    widget.onSelect?.call(_current);
  }

  @override
  Widget build(BuildContext c) {
    // The bar is a phone's bar at every width, on one side of a hinge.
    final bar = columnMargins(MediaQuery.of(c), max: S.navBarMax);
    // With room beside the bar the coach button stands there, in the corner
    // of the window, instead of over the page above the bar.
    final beside =
        math.min(bar.left, bar.right) >= AiButtonPrefs.side + S.x4 * 2;
    final barFoot = (S.x2 + 2.0) + MediaQuery.paddingOf(c).bottom;
    return PopScope<Object?>(
      canPop: _history.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        // The ground is the route's own (`PageBackdrop`, laid under every
        // page by the theme's page transition), fixed to the screen.
        // The tabs run behind the bar; each one clears it with S.navClear.
        body: Stack(
          children: [
            Positioned.fill(
              child: SafeArea(
                bottom: false,
                // The Health and More tabs paint up behind the status bar.
                top: _current != ShellDomain.health &&
                    _current != ShellDomain.more,
                child: IndexedStack(
                  index: _current.index,
                  children: [
                    // An unvisited tab is an empty box, not a built screen.
                    for (final d in ShellDomain.values)
                      if (_built.contains(d))
                        // A tab kept alive off screen stops its animations.
                        TickerMode(
                          enabled: d == _current,
                          // Home and Health have enough for two columns.
                          child: PageColumn(
                            panes: d == ShellDomain.today ||
                                d == ShellDomain.health,
                            child: Builder(
                                builder: (c) => widget.builder(c, d)),
                          ),
                        )
                      else
                        const SizedBox.shrink(),
                  ],
                ),
              ),
            ),
            Positioned(
              left: math.max(S.x4, bar.left),
              right: math.max(S.x4, bar.right),
              bottom: barFoot,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // The minimised workout floats just above the bar as its
                  // own glass pill. Two blurs on screen, the glass budget in DESIGN.md.
                  // A bottom-spot coach button rides above the pill and the
                  // bar, so neither ever covers it.
                  if (!beside) ?_ai(c, bottom: true),
                  if (widget.banner != null) ...[
                    Glass(radius: R.rPill, child: widget.banner!),
                    const SizedBox(height: S.x2),
                  ],
                  _TabBar(
                    tabs: _tabs,
                    current: _current,
                    onTap: _select,
                    onLongPress: () => _customise(c),
                    onAction: widget.onAction == null
                        ? null
                        : () => widget.onAction!(c),
                    onActionAt: widget.onActionAt == null
                        ? null
                        : (at) => widget.onActionAt!(c, at),
                  ),
                ],
              ),
            ),
            if (beside)
              Positioned(
                left: S.x4,
                right: S.x4,
                bottom: barFoot,
                child: _ai(c, bottom: true, gap: 0) ?? const SizedBox.shrink(),
              ),
            if (_ai(c, bottom: false) case final ai?)
              Positioned.fill(child: ai),
          ],
        ),
      ),
    );
  }

  /// The floating coach button for the spots on one row ([bottom]: above the
  /// bar; otherwise halfway down an edge), or null when it is not wanted there.
  Widget? _ai(BuildContext c, {required bool bottom, double gap = S.x3}) {
    final onAi = widget.onAi;
    if (onAi == null) return null;
    return ValueListenableBuilder<int>(
      valueListenable: AiButtonPrefs.changed,
      builder: (c, _, _) {
        final spot = AiButtonPrefs.spot;
        final isBottom = spot == AiButtonSpot.bottomRight ||
            spot == AiButtonSpot.bottomLeft;
        if (!AiButtonPrefs.on || isBottom != bottom) {
          return const SizedBox.shrink();
        }
        final right = spot == AiButtonSpot.bottomRight ||
            spot == AiButtonSpot.middleRight;
        final button = Opacity(
          opacity: AiButtonPrefs.opacity,
          child: Pressable(
            onTap: () => onAi(c),
            onLongPress:
                widget.onAiHold == null ? null : () => widget.onAiHold!(c),
            semanticLabel: 'Ask the AI coach',
            child: AiOrb(
                key: kCoachOrbKey, size: AiButtonPrefs.side, framed: true),
          ),
        );
        final placed = Align(
          alignment: bottom
              ? (right ? Alignment.centerRight : Alignment.centerLeft)
              : Alignment(right ? 1 : -1, .15),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: bottom ? 0 : S.x4),
            child: button,
          ),
        );
        return bottom
            ? Padding(
                padding: EdgeInsets.only(bottom: gap), child: placed)
            : placed;
      },
    );
  }
}

class _TabBar extends StatelessWidget {
  final List<ShellDomain> tabs;
  final ShellDomain current;
  final ValueChanged<ShellDomain> onTap;
  final VoidCallback? onAction, onLongPress;
  final ValueChanged<Rect>? onActionAt;

  const _TabBar(
      {required this.tabs,
      required this.current,
      required this.onTap,
      this.onLongPress,
      this.onAction,
      this.onActionAt});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    Widget tab(ShellDomain d) => Expanded(
          child: _Tab(
              domain: d,
              on: d == current,
              onTap: () => onTap(d),
              onLongPress: onLongPress),
        );
    // The (+) sits in the middle of whatever is left.
    final plusAt = (tabs.length + 1) ~/ 2;
    final plus = (onAction == null && onActionAt == null)
        ? null
        : Expanded(
            child: Center(
              child: Builder(
                builder: (b) => Pressable(
                  onTap: () {
                    if (onActionAt != null) {
                      final box = b.findRenderObject() as RenderBox?;
                      if (box != null) {
                        onActionAt!(box.localToGlobal(Offset.zero) & box.size);
                        return;
                      }
                    }
                    onAction?.call();
                  },
                  onLongPress: onLongPress,
                  semanticLabel: l?.workoutStartWorkoutFix ?? 'Actions',
                  child: Container(
                    width: S.x10,
                    height: S.x10,
                    decoration:
                        BoxDecoration(color: p.card2, shape: BoxShape.circle),
                    child: Icon(LucideIcons.plus, size: I.lg, color: p.ink),
                  ),
                ),
              ),
            ),
          );
    // A dark rounded rectangle floating over the tabs. Its only decoration is
    // the rim: a hairline lit at the top-left corner and gone by a third of
    // the way round, as if one light sat above and to the left, and dark
    // everywhere past it. No glow, no
    // shadow. The selected tab carries a soft pool of light at its foot.
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: R.rXxl,
        // An ellipse centred on the corner: long along the top, gone before
        // the foot of the left side.
        gradient: RadialGradient(
          center: Alignment.topLeft,
          radius: 1,
          transform: const _RimLight(),
          colors: [
            C.white.withValues(alpha: .34),
            C.white.withValues(alpha: .13),
            C.white.withValues(alpha: 0),
          ],
          stops: const [0.0, 0.42, 0.8],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(S.hair),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: R.rXxl,
            color: Color.alphaBlend(C.slate.withValues(alpha: .4), C.char),
          ),
          child: ClipRRect(
            borderRadius: R.rXxl,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: S.navBar),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: S.x2, vertical: S.x1),
                child: Row(
                  children: [
                    for (var i = 0; i < tabs.length; i++) ...[
                      if (i == plusAt) ?plus,
                      tab(tabs[i]),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Stretches the rim's light sideways from the bar's top-left corner.
class _RimLight extends GradientTransform {
  const _RimLight();

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.identity()
        ..translateByDouble(bounds.left, bounds.top, 0, 1)
        ..scaleByDouble(2.4, 1, 1, 1)
        ..translateByDouble(-bounds.left, -bounds.top, 0, 1);
}

/// The floating coach button, so the coach panel can grow out of it and
/// shrink back into it wherever it is on screen.
final GlobalKey kCoachOrbKey = GlobalKey(debugLabel: 'coachOrb');

/// The coach's orb: a dark core in a violet-to-blue ring that glows into it,
/// with the Locus mark inside. [framed], it sits in a rounded square, the
/// floating AI button; [size] is then the square's side.
class AiOrb extends StatelessWidget {
  final double size;
  final bool framed;
  const AiOrb({super.key, this.size = S.x12, this.framed = false});

  @override
  Widget build(BuildContext c) {
    final d = framed ? size * .45 : size;
    final ring = math.max(S.hair, d / 28);
    final orb = Container(
      width: d,
      height: d,
      padding: EdgeInsets.all(ring),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment(-1, -.4),
          end: Alignment(1, .4),
          colors: [C.aiRingA, C.aiRingB],
        ),
      ),
      child: DecoratedBox(
        // The ring's light, inside its edge: violet at the left, blue at the
        // right, the middle dark.
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: const Alignment(-1, -.4),
            end: const Alignment(1, .4),
            colors: [
              Color.alphaBlend(C.aiRingA.withValues(alpha: .35), C.aiCore),
              Color.alphaBlend(C.aiRingB.withValues(alpha: .45), C.aiCore),
            ],
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [C.aiCore, C.aiCore, C.aiCore.withValues(alpha: 0)],
              stops: const [0, .55, 1],
            ),
          ),
          child: Center(
            child: SizedBox.square(
              dimension: d * .6,
              child: const CustomPaint(painter: LocusMarkPainter()),
            ),
          ),
        ),
      ),
    );
    if (!framed) return orb;
    // The frame: lit at the top left, a little teal at the right.
    final radius = BorderRadius.circular(size * .31);
    return CoachOrbAnchor(
        child: Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(math.max(S.hair, size / 64)),
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            C.aiRingA.withValues(alpha: .4),
            C.aiFrame,
            C.aiRingB.withValues(alpha: .14),
          ],
          stops: const [0, .45, 1],
        ),
      ),
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
            color: C.aiFrame.withValues(alpha: .88), borderRadius: radius),
        child: orb,
      ),
    ));
  }
}

/// Every floating coach button on screen, newest last. The coach panel grows
/// out of the one on the page it was opened from and shrinks back into that
/// same one, not into the tab bar's button that a pushed page covers (the
/// 2026-12-08 report: on Profile the close ended above the page's own button).
class CoachOrbAnchor extends StatefulWidget {
  final Widget child;
  const CoachOrbAnchor({super.key, required this.child});

  static final List<_CoachOrbAnchorState> _all = [];

  /// The button on the page in front (its route is the current one), newest
  /// first; null when the page in front has none. Call before the panel's own
  /// route goes up, while the page is still current.
  static CoachOrbTarget? front() {
    for (final a in _all.reversed) {
      if (!a.mounted) continue;
      final route = ModalRoute.of(a.context);
      if (route != null && !route.isCurrent) continue;
      if (a.rect == null) continue;
      return CoachOrbTarget._(a);
    }
    return null;
  }

  @override
  State<CoachOrbAnchor> createState() => _CoachOrbAnchorState();
}

class _CoachOrbAnchorState extends State<CoachOrbAnchor> {
  @override
  void initState() {
    super.initState();
    CoachOrbAnchor._all.add(this);
  }

  @override
  void dispose() {
    CoachOrbAnchor._all.remove(this);
    super.dispose();
  }

  /// Where the button is on screen, or null before it is laid out.
  Rect? get rect {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  Widget build(BuildContext c) => widget.child;
}

/// One floating coach button, followed while it is on screen; once it is gone
/// (its page closed under the panel), the last place it stood.
class CoachOrbTarget {
  final _CoachOrbAnchorState _a;
  Rect _last;
  CoachOrbTarget._(this._a) : _last = _a.rect!;

  Rect get rect {
    if (_a.mounted) {
      final r = _a.rect;
      if (r != null) _last = r;
    }
    return _last;
  }
}

/// One destination: icon over label. The active one has a subtle upward-fading
/// white spotlight glow and white icon/text; inactive tabs use muted grey.
class _Tab extends StatelessWidget {
  final ShellDomain domain;
  final bool on;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _Tab(
      {required this.domain,
      required this.on,
      required this.onTap,
      this.onLongPress});

  @override
  Widget build(BuildContext c) {
    final label = domain.title(c);
    final p = P.of(c);
    final tabColor = on ? C.white : p.ink3;
    return Semantics(
      selected: on,
      child: Pressable(
        onTap: onTap,
        onLongPress: onLongPress,
        semanticLabel: label,
        child: SizedBox(
          height: S.navBar - S.x2,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              if (on)
                // A round pool of light centred on the tab's foot. The
                // gradient is zero at the circle's own edge, so nothing in it
                // has a boundary to see; the bar clips what falls below.
                Positioned(
                  bottom: -S.x12,
                  child: IgnorePointer(
                    child: SizedBox(
                      width: S.x12 * 2,
                      height: S.x12 * 2,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            colors: [
                              C.white.withValues(alpha: .26),
                              C.white.withValues(alpha: .16),
                              C.white.withValues(alpha: .07),
                              C.white.withValues(alpha: .02),
                              C.white.withValues(alpha: 0),
                            ],
                            stops: const [0.0, 0.25, 0.5, 0.75, 1.0],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: S.x1, vertical: S.x1),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (domain == ShellDomain.community)
                      // The in-app badge: a dot while anything is unread.
                      ListenableBuilder(
                        listenable: CommunityService.instance,
                        builder: (c, _) => Badge(
                          isLabelVisible: CommunityService.instance.unread > 0,
                          smallSize: S.x2,
                          backgroundColor: C.dialStrain,
                          child: domain.glyph(I.lg, tabColor),
                        ),
                      )
                    else if (domain == ShellDomain.more)
                      // A newer build is ready: a dot until its bar is closed.
                      ListenableBuilder(
                        listenable: UpdateService.instance,
                        builder: (c, _) => Badge(
                          isLabelVisible: UpdateService.instance.showNotice,
                          smallSize: S.x2,
                          backgroundColor: C.recGreen,
                          child: domain.glyph(I.lg, tabColor),
                        ),
                      )
                    else
                      domain.glyph(I.lg, tabColor),
                    const SizedBox(height: S.half),
                    MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.3,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          style: F.over.copyWith(
                            color: tabColor,
                            fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The sheet a long press on the bar opens: drag to reorder, switch a tab off
/// to hide it. Home and More cannot be switched off. Pops the new bar.
class NavBarEditor extends StatefulWidget {
  final List<ShellDomain> tabs;
  const NavBarEditor({super.key, required this.tabs});

  @override
  State<NavBarEditor> createState() => _NavBarEditorState();
}

class _NavBarEditorState extends State<NavBarEditor> {
  // Hidden tabs ride along at the foot, in their usual order, so switching one
  // back on puts it somewhere sensible.
  late final List<ShellDomain> _order = [
    ...widget.tabs,
    for (final d in kDefaultTabs)
      if (!widget.tabs.contains(d)) d,
  ];
  late final Set<ShellDomain> _on = {...widget.tabs};

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    // Scrolls: a phone on its side is shorter than the list.
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(S.gutter, S.x5, S.gutter, S.x4),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Customise tabs', style: F.head.copyWith(color: p.ink)),
          const SizedBox(height: S.x1),
          Text('Drag to reorder. Switch off the ones you do not use.',
              textAlign: TextAlign.center,
              style: F.cap.copyWith(color: p.ink3)),
          const SizedBox(height: S.x3),
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: _order.length,
            onReorder: (from, to) => setState(() {
              if (to > from) to--;
              _order.insert(to, _order.removeAt(from));
            }),
            itemBuilder: (c, i) {
              final d = _order[i];
              final pinned = kPinnedTabs.contains(d);
              return Padding(
                key: ValueKey(d),
                padding: const EdgeInsets.symmetric(vertical: S.x1),
                child: Row(children: [
                  ReorderableDragStartListener(
                    index: i,
                    child: SizedBox(
                      width: S.tap,
                      height: S.tap,
                      child: Icon(LucideIcons.gripVertical,
                          size: I.md, color: p.ink3),
                    ),
                  ),
                  d.glyph(I.md, p.ink2),
                  const SizedBox(width: S.x3),
                  Expanded(
                    child: Text(d.title(c),
                        style: F.body.copyWith(
                            color: _on.contains(d) ? p.ink : p.ink3)),
                  ),
                  if (pinned)
                    Text('Always on', style: F.cap.copyWith(color: p.ink3))
                  else
                    AppSwitch(
                      _on.contains(d),
                      (v) => setState(() => v ? _on.add(d) : _on.remove(d)),
                      semanticLabel: d.title(c),
                    ),
                ]),
              );
            },
          ),
          const SizedBox(height: S.x3),
          BigButton(
            l?.actionSave ?? 'Save',
            color: C.white,
            onTap: () => Navigator.of(c).pop<List<ShellDomain>>([
              for (final d in _order)
                if (_on.contains(d)) d,
            ]),
          ),
          const SizedBox(height: S.x2),
          BigButton(
            'Reset to default',
            soft: true,
            onTap: () =>
                Navigator.of(c).pop<List<ShellDomain>>([...kDefaultTabs]),
          ),
        ]),
      ),
    );
  }
}
