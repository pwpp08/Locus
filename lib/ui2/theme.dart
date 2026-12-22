// The token boundary. Nothing below this file defines a colour, a size, a
// radius or a duration — everything else in lib/ui2 spends what is declared
// here, and `test/ui2_tokens_test.dart` fails the build if it doesn't.
//
// Three things this file owns that the previous design system did not:
//
//   1. CONTRAST IS SOLVED, NOT ASSERTED. Muted ink and every accent used as
//      text or as a fill are pushed to a WCAG AA (4.5:1) floor by `P.on` /
//      `P.fill`, against the worst surface they can legally land on. The old
//      caption token measured 2.20–2.71:1 across 223 call sites; a token that
//      *can* be misused eventually is. `test/ui2_contrast_test.dart` proves
//      the floor holds for every accent.
//   2. MOTION IS GATED ONCE. `motion()` and `animate()` are the only way to
//      get a non-zero duration, and they return `Duration.zero` when the
//      platform asks for reduced motion. No call site can opt out, and the
//      tokens test forbids `.repeat(` anywhere in lib/ui2 so an infinite loop
//      can never survive the gate. That gate reaches the NAVIGATOR too:
//      `buildTheme` installs a `pageTransitionsTheme` that returns the page
//      unanimated (22 routes were sliding at full duration under Reduce
//      Motion), and `sheetMotion()` does the same for the four modal sheets,
//      which do not consult a theme at all. Dialogs still use Flutter's own
//      fade-and-scale — small, centred, and the least nauseogenic of the
//      three — so they are deliberately left alone.
//   3. ONE THEME. Locus is dark only. There is no light palette, no
//      brightness switch and no per-subtree theme override: every colour here
//      is the one that is painted.

import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'wide.dart';

/// ── COLOUR ────────────────────────────────────────────────────────────────
///
/// Raw pigment. These are *not* safe to paint text with directly — most of
/// them fail AA on white. Run them through [P.on] (accent as text) or
/// [P.fill] (accent as a filled surface under [P.inkOn]) first.
class C {
  // ── Brand ── (DESIGN.md §2)
  //
  // One action colour. Replaced neon lime/volt with clean white to fit the design system.
  static const volt = Color(0xFFFFFFFF);

  /// Signal, not brand. NOT a red any more: red text and red lines on a dark
  /// card were lightened to a salmon pink nobody wanted. Destructive actions
  /// are a solid [danger] fill; the only other red is the recovery dial's.

  /// Secondary dark chips and inactive controls on cream.
  static const slate = Color(0xFF3A444B);

  /// The two ends of the monochrome system. `char` is the dark ink on every
  /// light fill; `cream` is the ScallopBadge disc and the inverse chrome.
  static const char = Color(0xFF0F1014);
  static const cream = Color(0xFFF2F1EC);

  // Start Activity, measured off its reference screens: a near-black ground
  // with a little blue in it, the target card and squares a step up, the
  // disc's navy and the map's ground before tiles arrive.
  static const startGround = Color(0xFF111619);
  static const startCard = Color(0xFF1E2326);
  static const startSquare = Color(0xFF2A2F33);
  static const startBox = Color(0xFF2F3438);
  static const startGridTop = Color(0xFF0D3752);
  static const startGridMid = Color(0xFF0C2738);
  static const startDisc = Color(0xFF0F2C40);
  static const startDiscEdge = Color(0xFF0B1F2D);
  static const startMap = Color(0xFF1A1F23);

  /// A dark map's lightest ink (its roads); its darkest is [startMap].
  static const mapInk = Color(0xFF4A535B);

  // ── the data palette ── domain hues for charts, aurora, hero glow.
  // Every one clears 4.5:1 as text on card2 and as a fill under dark ink.
  /// The Total sleep hero's aurora (the one aurora left in the app) and the
  /// hypnogram's light-sleep step. Nothing else is lavender.
  static const lavender = Color(0xFFA99BFF);

  /// Cycle tracking's own hue.
  static const rose = Color(0xFFFF7A9A);

  /// The sync arrow.
  static const amber = Color(0xFFFFB547);

  /// Food: the Macros tab's one accent, and every control on it.
  static const foodRed = Color(0xFFE61C24);

  /// The one red for destructive actions and errors: a SOLID fill under white
  /// ink (4.6:1) or a small mark, never text. Red text on a dark card has to be
  /// lightened to stay readable, and lightened it is salmon pink, which is why
  /// nothing sets words in red any more.
  static const danger = foodRed;

  /// A strength set ticked off: a bright green tick box under a white tick
  /// (the row itself stays as it was). A fill only, never words.
  static const setDoneTick = Color(0xFF55BB23);

  /// A "new in Locus" card on Home: its rim runs peach to purple, and its
  /// one link is set in the purple (a link, not body text).
  static const newsRimFrom = Color(0xFFEFA582);
  static const newsRimTo = Color(0xFFB45FE6);
  static const newsLink = Color(0xFFC77DEB);

  // Former Volt domain hues, now the redesign's.

  /// The hypnogram's lavender ramp, palest to deepest: awake, REM,
  /// light, deep. `lavender` is the light-sleep step; these are the other
  /// three. The painter solves each against the surface, so they are the HUE,
  /// not the lightness that is finally drawn.
  static const sleepAwake = Color(0xFFE6E1FF);
  static const sleepRem = Color(0xFFC7BDFF);
  static const sleepDeep = Color(0xFF6F5CF0);

  /// The bottom of the HR-zone ramp (slate-blue → sky → volt → amber →
  /// coral). The one hue here that is not a domain colour: zone 1 has to sit
  /// below [dialStrain] without being grey, and nothing else needs it.
  static const blueSoft = Color(0xFF93A9C9);

  /// The route ramp, and only the route ramp.
  ///
  /// Brighter and more saturated than the UI accents on purpose: this is the
  /// one mark in the app that is drawn over an arbitrary photograph and a
  /// darkened basemap rather than over a known surface, and the UI greens and
  /// reds — tuned to clear 4.5:1 as TEXT on a card — go muddy there.
  ///
  /// Deliberately NOT in [all]. `all` is the set the contrast sweep measures
  /// as ink and as fill, and these are neither: they are a line on a picture.
  /// Putting them in would be asking the wrong question of them.
  ///
  /// Slow to fast it runs blue, sky, amber, orange: the same direction as the
  /// in-app route (blue slower, orange faster), and no red against green for
  /// a colour-blind reader to lose.
  static const routeFast = Color(0xFFFF8A30);
  static const routeMid = Color(0xFFFFC83D);
  static const routeHard = Color(0xFF7DD3FC);
  static const routeSlow = Color(0xFF3D9BFF);

  /// The basemap's two ends, which is the whole of the map's styling: every
  /// tile pixel is mapped onto the line between them by `_themeFilter`.
  ///
  /// What makes the map READABLE is the distance between these two, not how
  /// low either one is. Both ends have been wrong once:
  ///
  ///   · ceiling `#4A5568` — OSM's land polygon is near-white and lands on
  ///     the ceiling, so the whole card became a mid-grey slab.
  ///   · ceiling `#232B39` — dark enough that land, water and roads all
  ///     collapsed into each other and the map vanished entirely. On a card
  ///     with no photo the map IS the content, so that is worse.
  ///
  /// This pair keeps the card unmistakably dark while leaving enough range
  /// between water, land and roads to read as a place. It is also the only
  /// lever there is on the labels and street names, which are rendered into
  /// the raster and cannot be asked for separately — they sit near the
  /// ceiling, so a ceiling this far down leaves them as texture, not type.
  static const mapFloor = Color(0xFF0A1018);
  static const mapCeil = Color(0xFF44536D);

  // neutrals — warm greys between char and cream, matching the surfaces. Only
  // the steps something still names; the rest went with the aliases.
  static const n900 = char;
  static const n500 = Color(0xFF5F646D);
  static const n400 = Color(0xFF8B9099);

  static const white = Color(0xFFFFFFFF);


  // ── the three dials ── the Home screen's score hues, one per dial. Sleep is
  // a steel blue, strain a saturated blue, and recovery is the traffic light
  // its own colour coding asks for: green 67–99, yellow 34–66, red 1–33.
  static const dialSleep = Color(0xFF7BA1BB);
  static const dialStrain = Color(0xFF0093E7);

  // Home's reference measures: the date pager's slate track and its lighter
  // centre pill, and the dials' track.
  static const homeDateTrack = Color(0xFF313840);
  static const homeDatePill = Color(0xFF454C54);
  static const homeRingTrack = Color(0xFF363E41);

  // The strain screen's own set, read off its reference: the three strain
  // bands Trend View counts days into (the top band is [dialStrain]), the
  // down-arrow orange, and the five HR zones as the stacked cards draw them.
  static const strainStrenuous = Color(0xFF0480CA);
  static const strainModerate = Color(0xFF066DA7);
  static const strainLight = Color(0xFF0A5A8B);
  static const strainDown = Color(0xFFFFA624);
  static const refZone1 = Color(0xFFAEC2CD);
  static const refZone2 = Color(0xFF479AC2);
  static const refZone3 = Color(0xFF59B896);
  static const refZone4 = Color(0xFFFBAC5D);
  static const refZone5 = Color(0xFFFF6422);

  // Stress Monitor: the three levels, and the warm stop the line and gauge pass
  // through between green and orange.
  static const stressLow = Color(0xFF70AADA);
  static const stressMedium = Color(0xFF02C986);
  static const stressWarm = Color(0xFFC9BC3A);
  static const stressHigh = Color(0xFFFFA624);

  // Sleep trends: deep (SWS) and REM as they stack, and the grey the bars that
  // are not the one in focus go.
  static const trendSws = Color(0xFFFA96F9);
  static const trendRem = Color(0xFFAC5AED);
  static const barGrey = Color(0xFF63676A);

  /// The cardio fitness scale, lowest band first: grey, pale blue, blue,
  /// lavender, purple, as the reference's bar draws them.
  static const fitBands = [
    Color(0xFF959796),
    Color(0xFFAEC1CB),
    Color(0xFF6BAEE2),
    Color(0xFFA7A7DE),
    Color(0xFFA564D7),
  ];
  static const recGreen = Color(0xFF16EC06);
  static const recYellow = Color(0xFFFFDE00);
  static const recRed = Color(0xFFFF0026);

  // The strength session's phase rings, read off the reference: warm-up is a
  // pink to orange sweep, active runs blue through to the mint, rest is grey,
  // cool-down a pale blue. Marks, never text.
  static const ringWarmA = Color(0xFFEB6C8A);
  static const ringWarmB = Color(0xFFF36C52);
  static const ringWarmC = Color(0xFFF6A382);
  static const ringActiveDeep = Color(0xFF1B4B72);
  static const ringActiveCyan = Color(0xFF01C3CC);
  static const ringRestDark = Color(0xFF4D5356);
  static const ringRestLight = Color(0xFFA5A9AD);
  static const ringCoolA = Color(0xFF55A3C4);
  static const ringCoolB = Color(0xFFA6C4DB);
  static const ringCoolC = Color(0xFF74B2E3);

  /// The three-two-one countdown's ground, top to foot.
  static const countTop = Color(0xFF77ABE2);
  static const countMid = Color(0xFF4293E2);
  static const countFoot = Color(0xFF1A2D60);

  /// Calibration: progress through the first nights while Locus learns your
  /// normal (the timeline ring, the sleeps-logged pips, the milestone and
  /// "more nights to calibrate" segments). A mark, never text or a fill, so
  /// it is not in [all]; a word in it goes through `p.on`.
  static const calibrate = Color(0xFFC452D6);

  /// A sleep-contributor bar: poor / sufficient / optimal.
  static const optimal = Color(0xFF00F19F);
  static const poor = Color(0xFFFFA733);

  /// The activity blocks in My Day: the night, and a session.
  static const blockSleep = Color(0xFF7F9DB5);
  static const blockSession = Color(0xFF3B8DE0);

  /// The coach card's border runs lavender into teal.
  static const coachEdgeA = Color(0xFF7E57C2);
  static const coachEdgeB = Color(0xFF3FA7B5);

  /// The coach's ground, top to bottom over [coachDusk] points: a warm
  /// taupe under the header through grey and slate into navy, settling on
  /// [coachFloor] for the rest of the sheet.
  static const coachNight = [
    Color(0xFF7E7161),
    Color(0xFF575958),
    Color(0xFF3C4751),
    Color(0xFF243440),
    Color(0xFF161F25),
    coachFloor,
  ];
  static const coachNightStops = [0.0, 0.3, 0.5, 0.68, 0.86, 1.0];
  static const coachFloor = Color(0xFF101518);

  /// How far down the coach's ground keeps changing before it is all
  /// [coachFloor].
  static const coachDusk = 420.0;

  /// The composer's field and the coach's cards: one step above the ground.
  static const coachField = Color(0xFF12141D);

  /// The composer's (+) square.
  static const coachPlus = Color(0xFF25272E);

  /// A coach card's primary button runs violet into sky blue.
  static const coachGoA = Color(0xFF8B5CF6);
  static const coachGoB = Color(0xFF52C6F5);

  /// The AI button: a violet-to-blue ring round a dark core, in a frame one
  /// step above the ground.
  static const aiRingA = Color(0xFF7D83F3);
  static const aiRingB = Color(0xFF6CB4EF);
  static const aiCore = Color(0xFF1A2127);
  // The coach button's pill and bar (off the reference video, 2026-12-04):
  // violet-navy at the orb's end going to slate, a hairline edge, and one
  // short comet of blue-violet light running round it while it analyses.
  static const aiPillA = Color(0xFF363C62);
  static const aiPillB = Color(0xFF292D42);
  static const aiBarA = Color(0xFF383E6E);
  static const aiBarB = Color(0xFF282C3C);
  static const aiEdge = Color(0x1FFFFFFF);
  static const aiGlowA = Color(0xFF6F8CFF);
  static const aiGlowB = Color(0xFFA48BFF);
  static const aiWordDim = Color(0xFF8F93A8);
  static const aiFrame = Color(0xFF181F25);

  /// The sleep recommendation's panel: a pale mint ground on the white sheet,
  /// inked in [char]. A ground, not an accent, so it is not in [all].
  static const mint = Color(0xFFDFF8EF);

  /// Every accent the contrast test sweeps. Adding a colour above without
  /// adding it here means it ships unverified.
  static const all = <Color>[
    volt, slate, lavender, rose, amber, foodRed, blueSoft,
    sleepAwake, sleepRem, sleepDeep,
    dialSleep, dialStrain, recGreen, recYellow, recRed, optimal, poor,
    strainDown, stressLow, blockSleep, blockSession,
  ];
}

/// ── NUTRITION ── the macro hues and the camera's own chrome ────────────────
///
/// One colour per nutrient, used everywhere a macro appears (rings, dots, bars,
/// legends) so protein is the same coral on every screen. Muted enough to sit
/// on the dark ground; none of them is ever used for words (design rule: no
/// coloured text, the hue goes on rings, dots and bars only).
/// ── NUTRITION DAY ── the reference food log's layout, kept dark: the date
/// over a large title, a strip of day pills, a calories card with an open
/// gauge, three macro cards, then "Today's food" as one card of rows with a
/// food picture in a rounded tile. Measured at 1.51 px a point; each text's
/// size, weight and tracking fitted by rendering the reference's own words in
/// Figtree at every weight and keeping the one whose strokes and ink cover
/// match. The greys are the reference's ink as an opacity: secondary words at
/// 55% of white, tertiary (grams left, times, "cal") at 32%.
class NU {
  NU._();

  // ── the head ──
  static const ink2 = Color(0x8CFFFFFF);
  static const ink3 = Color(0x52FFFFFF);
  static const chipInk = Color(0x78FFFFFF);
  static final date = F.cap.copyWith(
      fontSize: 10.2, fontWeight: FontWeight.w500, letterSpacing: .7);
  static final title = F.t2.copyWith(
      fontSize: 27.6, fontWeight: FontWeight.w800, letterSpacing: -.25,
      height: 1.15);

  // ── the day strip ──
  static const pill = 40.0;
  static const pillR = BorderRadius.all(Radius.circular(11));
  static const pillFill = Color(0x14FFFFFF);
  static const pillEdge = Color(0x1FFFFFFF);
  static const pillOn = Color(0xFFFFFFFF);
  static const pillOnInk = Color(0xFF0E1215);
  static const mark = Size(18, 3);
  static final dayName = F.cap.copyWith(
      fontSize: 10.6, fontWeight: FontWeight.w600, letterSpacing: .5);
  static final dayNameOn = dayName.copyWith(fontWeight: FontWeight.w700);
  static final dayNum = F.cap.copyWith(
      fontSize: 14.3, fontWeight: FontWeight.w600, letterSpacing: 0);

  // ── cards ──
  static const r = BorderRadius.all(Radius.circular(14));

  static const pad = 16.0;

  /// Every nutrition card: slate at the top left falling to near black at the
  /// bottom right, the app's dark card gradient.
  static const cardA = Color(0xFF2E3A41), cardB = Color(0xFF181E22);
  static const card = BoxDecoration(
    borderRadius: r,
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [cardA, cardB],
    ),
  );

  /// The picked one of a set of cards: the same fall, lifted.
  static const cardOn = BoxDecoration(
    borderRadius: r,
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF55626A), Color(0xFF333D43)],
    ),
  );

  // ── the day page (2026-12-19): calories with a macro-split ring, three
  //    macro rings, a card per meal ──
  static const ring = 108.0, ringStroke = 10.0;
  static const macroRing = 60.0, macroStroke = 6.0;
  static const dayRing = 32.0, dayStroke = 3.0;
  static const week = 72.0;
  static final big = F.t2.copyWith(
      fontSize: 42, fontWeight: FontWeight.w700, letterSpacing: -1.2,
      height: 1.05);
  static final stat = F.t2.copyWith(
      fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: -.2,
      height: 1.2);
  static const gap = 9.0;
  static final kicker = F.cap.copyWith(
      fontSize: 10.4, fontWeight: FontWeight.w600, letterSpacing: 1.05,
      height: 1.2);

  // ── calories ──
  static final kcal = F.t2.copyWith(
      fontSize: 44.7, fontWeight: FontWeight.w800, letterSpacing: 0,
      height: 1.05);
  static final of = F.cap.copyWith(
      fontSize: 14.7, fontWeight: FontWeight.w400, letterSpacing: .6);
  static const ofLine = 20.0;
  static const gauge = 104.0;
  static const gaugeStroke = 9.0;
  static const gaugeSweep = 250.0;
  static final gaugeNum = F.t2.copyWith(
      fontSize: 23.1, fontWeight: FontWeight.w800, letterSpacing: .66,
      height: 1.1);
  static final gaugeCap = F.cap.copyWith(
      fontSize: 9.3, fontWeight: FontWeight.w600, letterSpacing: 1.1);

  // ── macro cards ──
  static final macroNum = F.t2.copyWith(
      fontSize: 21.4, fontWeight: FontWeight.w800, letterSpacing: -.66,
      height: 1.1);
  static final macroOf = F.cap.copyWith(
      fontSize: 12, fontWeight: FontWeight.w400, letterSpacing: 0);
  static final macroLeft = F.cap.copyWith(
      fontSize: 8.9, fontWeight: FontWeight.w500, letterSpacing: .28);
  static const bar = 5.0;
  static const macroIcon = 13.0;

  // ── today's food ──
  static final h2 = F.t2.copyWith(
      fontSize: 20.1, fontWeight: FontWeight.w700, letterSpacing: .42);
  static const tile = 42.0;
  static const tileR = BorderRadius.all(Radius.circular(10));
  static const tileFill = Color(0x17FFFFFF);
  static const tileInk = Color(0xFFD9DCDF);
  static const tileGlyph = 23.0;
  static const rowPad = 12.0;
  static final name = F.body.copyWith(
      fontSize: 14.65, fontWeight: FontWeight.w600, letterSpacing: .18,
      height: 1.25);
  static const chipFill = Color(0x14FFFFFF);
  static final chip = F.cap.copyWith(
      fontSize: 8.6, fontWeight: FontWeight.w600, letterSpacing: .9,
      height: 1.2);
  static final time = F.cap.copyWith(
      fontSize: 9.85, fontWeight: FontWeight.w500, letterSpacing: .55);
  static final rowKcal = F.t2.copyWith(
      fontSize: 14.3, fontWeight: FontWeight.w700, letterSpacing: .66,
      height: 1.1);
  static final cal = F.cap.copyWith(
      fontSize: 8.5, fontWeight: FontWeight.w500, letterSpacing: 0,
      height: 1.1);
  static const line = Color(0x14FFFFFF);

  // ── the money-app pass (2026-12-17): a centred balance-style hero, one
  //    macro split card, transaction-style rows ──
  static final heroLabel = F.cap.copyWith(
      fontSize: 13.5, fontWeight: FontWeight.w500, letterSpacing: 0);
  static final heroKcal = F.t2.copyWith(
      fontSize: 52, fontWeight: FontWeight.w700, letterSpacing: -1.6,
      height: 1.05);
  static final heroUnit = F.t2.copyWith(
      fontSize: 22, fontWeight: FontWeight.w600, letterSpacing: -.4,
      height: 1.05);
  static final heroPill = F.cap.copyWith(
      fontSize: 13.5, fontWeight: FontWeight.w600, letterSpacing: 0);
  static const heroPillFill = Color(0x1FFFFFFF);
  static final cardTitle = F.cap.copyWith(
      fontSize: 13.5, fontWeight: FontWeight.w500, letterSpacing: 0);
  static final cardFigure = F.t2.copyWith(
      fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -.6,
      height: 1.15);
  static const split = 8.0;
  static const splitGap = 3.0;
  static const dot = 8.0;
  static final legend = F.cap.copyWith(
      fontSize: 12.5, fontWeight: FontWeight.w500, letterSpacing: 0);
  static final macroName = F.body.copyWith(
      fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: -.1);
  static final macroVal = F.body.copyWith(
      fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: -.1);
  static final macroSub = F.cap.copyWith(
      fontSize: 12.5, fontWeight: FontWeight.w500, letterSpacing: 0);
  static const thin = 4.0;
  /// Bar ends squared with soft corners, as the Home dials end (not pills).
  static const barR = BorderRadius.all(Radius.circular(2));
  static const avatar = 44.0;
  static final rowName = F.body.copyWith(
      fontSize: 15.5, fontWeight: FontWeight.w600, letterSpacing: -.15,
      height: 1.25);
  static final rowSub = F.cap.copyWith(
      fontSize: 12.5, fontWeight: FontWeight.w500, letterSpacing: 0);
  static final rowAmount = F.body.copyWith(
      fontSize: 15.5, fontWeight: FontWeight.w600, letterSpacing: -.15);
}

class NC {
  NC._();

  static const protein = Color(0xFFFF7A6B);
  static const carbs = C.amber;
  static const fat = Color(0xFF7FA8FF);
  static const fibre = C.lavender;
  static const sugar = C.rose;
  static const sodium = C.blueSoft;

  /// The empty part of every macro ring and bar.
  static const track = C.homeRingTrack;

  // ── the add sheet's tiles ── one tone each, worn as a glowing disc behind
  // the glyph (the fill only; the words stay in ink).
  static const tileScan = Color(0xFFFF8E5B);
  static const tileBarcode = Color(0xFF5BC4F0);
  static const tileDescribe = C.lavender;
  static const tileSearch = Color(0xFF45C7B0);

  /// The food glyph disc on a result with no photo, and on a search row.
  static const food = C.amber;

  // ── the camera page ── always dark, whatever the theme: a viewfinder is
  // not a card. Every colour here sits over a live picture, so the fills are
  // translucent and the ink is solid.

  /// Behind the preview while the camera starts, and when it cannot.
  static const camGround = Color(0xFF080B0D);

  /// The round buttons in the top bar, over the picture.
  static const camShade = Color(0x66000000);

  /// A mode chip that is not selected: dark glass.
  static const chipOff = Color(0x99101518);

  /// The selected mode chip and its ink.
  static const chipOn = C.cream;
  static const chipOnInk = C.char;

  /// The viewfinder's corner brackets.
  static const frame = Color(0xE6FFFFFF);

  /// The dim outside the viewfinder.
  static const dim = Color(0x59000000);

  /// The grabber on top of the camera sheet.
  static const grabber = Color(0x99FFFFFF);

  /// The translucent grey ring round the shutter, and the white disc in it
  /// (the same white floods the picture for a moment when a shot is taken).
  static const shutterRing = Color(0x80B4B4B4);
  static const shutterDisc = Color(0xFFFFFFFF);

  /// The dimmed picture under a mode's first-time intro.
  static const introScrim = Color(0xE6080B0D);
}

/// ── SURFACES + LEGIBLE INK ────────────────────────────────────────────────
///
/// `P.of(context)` in every build method. One palette: the app is dark only,
/// so this is a plain set of tokens; `of` stays so call sites read the same.
class P {
  const P();

  static P of(BuildContext c) => const P();

  // ── surfaces ── Slate: a blue-grey page with lifted grey cards, the way a
  // wearable's companion app reads at night.
  Color get bg => const Color(0xFF101518);
  Color get card => const Color(0xFF2B3136);
  Color get card2 => const Color(0xFF353B41);
  Color get line => const Color(0xFF3D444A);
  Color get track => const Color(0xFF3A4046);

  /// The top of the page gradient, above [bg].
  Color get bgTop => const Color(0xFF283339);

  Color get ink => const Color(0xFFFFFFFF);
  Color get ink2 => const Color(0xFFC6CBD0);

  /// The muted caption ink. Hand-solved to clear 4.5:1 on [card2], the
  /// lightest surface it can sit on — so it is legible on every surface, not
  /// just the one it was eyeballed against.
  Color get ink3 => const Color(0xFFAAB0B6);

  /// The frosted-glass tint: the card at 72%, under a 24 px blur. Its solid
  /// fallback (high contrast, `Perf.lowGlass`) is this blended over [bg].
  Color get glass => card.withValues(alpha: .72);

  /// Cream chrome on char — the round icon buttons, the active SubTabs pill,
  /// snackbars. Monochrome on purpose: volt is spent on action, not on
  /// "selected".
  Color get inverse => const Color(0xFFF4F4F1);
  Color get onInverse => C.char;

  /// The ink that goes on top of a [fill] — whichever of dark ink or white
  /// clears 4.5:1 on it, dark preferred. Volt, coral and every data hue take
  /// dark ink; only a fill dark enough to have been solved for white gets it.
  Color inkOn(Color fill) =>
      contrast(C.char, fill) >= _aa ? C.char : C.white;


  /// [accent] rendered as TEXT on one of the surfaces, nudged
  /// toward the page ink until it clears [_aa] against the worst legal
  /// surface ([card2]). `C.volt` on cream measures 1.3:1 raw; `on(C.volt)`
  /// clears 4.5:1 and still reads as a green.
  ///
  /// Solved TWICE, against the two worst surfaces it can land on. `card2` is
  /// the flat one; the other is `wash(accent)` over it — the Pill and the
  /// active SubTabs chip put this ink on a tinted background nothing was
  /// solving against, and five of six accents measured 4.30–4.49 there. The
  /// solver only ever nudges toward the page ink, so clearing the second
  /// surface cannot un-clear the first.
  Color on(Color accent) {
    final flat = _solve(accent, ink, card2);
    return _solve(flat, ink, Color.alphaBlend(wash(accent), card2));
  }

  /// [accent] rendered as a FILLED surface under [inkOn]. Buttons, chips,
  /// CTA badges.
  ///
  /// The pure pigment whenever dark ink clears [_aa] on it — volt stays volt
  /// instead of being darkened into olive for white text. Only a pigment too
  /// dark for dark ink (slate, say) falls back to the old solve: darkened
  /// until WHITE clears [_aa], and [inkOn] then picks white.
  Color fill(Color accent) => contrast(C.char, accent) >= _aa
      ? accent
      : _solve(accent, const Color(0xFF000000), C.white);

  /// A tinted wash of [accent] — the InsightCard / Pill / active-tab
  /// background. Never carries text of its own colour; pair it with [on].
  ///
  /// [strength] is capped at 1: full strength is the tint [on] and [ink3] were
  /// solved against, and a caller asking for 1.6 was pushing muted ink to
  /// 2.99:1 on its own card. A wash darker than a wash is a fill.
  Color wash(Color accent, {double strength = 1}) =>
      accent.withValues(alpha: .18 * strength.clamp(0.0, 1.0));

  /// The brightest point of an AuroraTile's gradient of [hue], already
  /// blended over the card: the surface the tile's text has to clear 4.5:1
  /// on. Solved, not chosen — the hue's alpha is the most the page [ink] can
  /// take, capped where a colour field stops being a wash and becomes a fill.
  Color aurora(Color hue) {
    final key = Object.hash(hue.toARGB32(), 'aurora');
    final hit = _cache[key];
    if (hit != null) return hit;
    Color at(double a) => Color.alphaBlend(hue.withValues(alpha: a), card);
    var lo = 0.0, hi = .55;
    if (contrast(ink, at(hi)) < _aa) {
      for (var i = 0; i < 24; i++) {
        final mid = (lo + hi) / 2;
        if (contrast(ink, at(mid)) >= _aa) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      hi = lo;
    }
    return _cache[key] = at(hi);
  }

  /// Elevation. No shadow and no outline: depth is the tonal grading in
  /// DESIGN.md §2.2. Kept as a method so a card states its level.
  List<BoxShadow> el(int level) => const [];

  // ── the solver ──────────────────────────────────────────────────────────
  // WCAG 2.1 AA for body text. Non-text UI is allowed 3:1, but a caption that
  // is "technically an indicator" is how the 2.20:1 tokens got shipped, so
  // there is one floor here and it is the strict one.
  static const _aa = 4.5;

  static final _cache = <int, Color>{};

  /// Binary-search the lerp from [c] toward [toward] for the first colour that
  /// clears [_aa] against [against]. 24 steps is well past 8-bit resolution.
  static Color _solve(Color c, Color toward, Color against) {
    final key = Object.hash(c.toARGB32(), toward.toARGB32(),
        against.toARGB32());
    final hit = _cache[key];
    if (hit != null) return hit;
    var out = c;
    if (contrast(c, against) < _aa) {
      var lo = 0.0, hi = 1.0;
      for (var i = 0; i < 24; i++) {
        final mid = (lo + hi) / 2;
        if (contrast(Color.lerp(c, toward, mid)!, against) >= _aa) {
          hi = mid;
        } else {
          lo = mid;
        }
      }
      out = Color.lerp(c, toward, hi)!;
    }
    // Bounded: one entry per accent actually used, and the
    // accent set is a compile-time constant.
    _cache[key] = out;
    return out;
  }

  /// WCAG 2.1 contrast ratio, 1.0 … 21.0. Public so the contrast test and any
  /// future palette work measure with exactly the same function the tokens do.
  /// Luminance is `Color.computeLuminance()` — same WCAG formula, no need to
  /// carry our own copy of it.
  static double contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    final hi = math.max(la, lb), lo = math.min(la, lb);
    return (hi + 0.05) / (lo + 0.05);
  }
}

/// ── TYPE ── 7 steps + 5 numerals, tabular figures on anything that changes ─
///
/// Words are Figtree, numbers are D-DIN, both bundled (SIL OFL,
/// assets/fonts) so iOS, Android and the golden tests render the same design.
/// D-DIN is bundled as a digits-only face, [numerals]. Only a number that
/// stands on its own uses it (a dial's score, a card's figure, a chart's
/// labels): the numeral steps below, and [num] for a word style that holds
/// nothing but a number. A digit inside a sentence stays in Figtree, where it
/// sits with the words around it. Figtree has no Cyrillic: Russian falls
/// through to the bundled Manrope, and anything past that to the platform's
/// Helvetica Neue / Helvetica / Arial.
///
/// Headlines are short, uppercase and set close, tracked at about 3 % ([caps]); body text is
/// Figtree semibold; numerals are D-DIN bold.
class F {
  static const family = 'Figtree';
  static const numerals = 'DDINNums';
  static const _f = family;
  static const _n = numerals;
  static const _nb = [
    family,
    'Manrope',
    'Helvetica Neue',
    'Helvetica',
    'Arial',
  ];
  static const _fb = [
    'Manrope',
    'Helvetica Neue',
    'Helvetica',
    'Arial',
  ];
  static const _tab = [FontFeature.tabularFigures()];

  // The 7 steps.
  static const display = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 36,
      height: 42 / 36,
      fontWeight: FontWeight.w500,
      letterSpacing: -1.0);
  static const t1 = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 28,
      height: 34 / 28,
      fontWeight: FontWeight.w500,
      letterSpacing: -.7);
  /// Home's "My Day" head: measured off the reference, 22 pt.
  static const homeTitle = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 22,
      height: 28 / 22,
      fontWeight: FontWeight.w500,
      letterSpacing: -.5);
  /// Home's dial figure (32 pt) and the times on an activity row (11 pt).
  static const homeDial = TextStyle(
      fontFamily: _n,
      fontFamilyFallback: _nb,
      fontSize: 32,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: -.3,
      fontFeatures: _tab);
  /// The date pager's label: 10.5 pt heavy tracked caps, as the reference's.
  static const homeDate = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 10,
      height: 1,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.1);
  /// The Strain page's section heads (Today's Activities, Weekly Trends).
  static const homeHead = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 21,
      height: 28 / 21,
      fontWeight: FontWeight.w600,
      letterSpacing: -.4);
  static const homeStamp = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 11,
      height: 16 / 11,
      fontWeight: FontWeight.w500);
  static const t2 = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 22,
      height: 28 / 22,
      fontWeight: FontWeight.w600,
      letterSpacing: -.5);
  static const head = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 17,
      height: 24 / 17,
      fontWeight: FontWeight.w600,
      letterSpacing: -.4);
  static const body = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 15,
      height: 22 / 15,
      fontWeight: FontWeight.w600,
      letterSpacing: -.25);
  static const cap = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 13,
      height: 18 / 13,
      fontWeight: FontWeight.w600,
      letterSpacing: -.15);
  /// Callers uppercase it.
  static const over = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 11,
      height: 14 / 11,
      fontWeight: FontWeight.w700,
      letterSpacing: .3);

  /// Widely tracked capitals: card titles, dial names, section kickers.
  /// Callers uppercase it.
  static const caps = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 12,
      height: 16 / 12,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.2); // 10% of 12, the guide's headline tracking

  // Trend View's own sizes, measured off its reference screens.
  /// The readout's small caption: a size down from [over], tracked wider.
  static final trendCaption = over.copyWith(fontSize: 10, letterSpacing: 1.6);

  /// The unit after the readout's figure.
  static final trendUnit = head.copyWith(fontSize: 15);
  /// A small caps chip under a trend chart (the Steps BAND MOTION button).
  static final trendChip = caps.copyWith(
      fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 1.2);
  /// The release notes' headline on the update sheet.
  static const dTextHead = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 14,
      height: 1.35,
      fontWeight: FontWeight.w700,
      letterSpacing: 0);

  /// The range switch's labels.
  static final trendSwitch = caps.copyWith(fontSize: 10.5);

  /// The small grey note under a chart.
  static final trendNote = cap.copyWith(fontSize: 11);

  // Start Activity, measured off its reference screens (411 pt wide).
  static final saTitle = caps.copyWith(
      fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 2.2);
  static final saLabel = caps.copyWith(
      fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 1.8);
  static final saName = t1.copyWith(
      fontSize: 27, fontWeight: FontWeight.w600, letterSpacing: -.3);
  static final saCardHead =
      head.copyWith(fontSize: 18, fontWeight: FontWeight.w500);
  static final saRow =
      head.copyWith(fontSize: 17.5, fontWeight: FontWeight.w500);
  static final saValue =
      num(head).copyWith(fontSize: 21, fontWeight: FontWeight.w700);
  static final saBpm =
      n64.copyWith(fontSize: 56, fontWeight: FontWeight.w700, height: 1.05);
  static final saBpmSide =
      n48.copyWith(fontSize: 46, fontWeight: FontWeight.w700, height: 1.05);
  static final saButton = body.copyWith(
      fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 2);

  // The Strength Trainer hub, measured off its reference screens
  // (480 px = 393 pt, so 1 pt = 1.22 px).
  static final stTitle = caps.copyWith(fontSize: 12.3, letterSpacing: 1.5);
  static final stTab = caps.copyWith(fontSize: 10.7, letterSpacing: 1.1);
  static final stHead = t2.copyWith(
      fontSize: 21, fontWeight: FontWeight.w500, letterSpacing: -.3);
  static final stCaption = over.copyWith(fontSize: 10.4, letterSpacing: 1.1);
  static final stFigure = n34.copyWith(fontSize: 36.5);
  static final stRow = body.copyWith(
      fontSize: 13, fontWeight: FontWeight.w500, letterSpacing: -.1);
  static final stCardHead = head.copyWith(fontSize: 17.5, letterSpacing: -.2);
  static final stBody = body.copyWith(
      fontSize: 14.5,
      fontWeight: FontWeight.w500,
      height: 20.5 / 14.5,
      letterSpacing: -.1);
  static final stNote = body.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      height: 18 / 13,
      letterSpacing: -.1);
  static final stCaps = caps.copyWith(
      fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 1.2);
  static final stTag = over.copyWith(fontSize: 9.5, letterSpacing: .6);
  static final stName = caps.copyWith(
      fontSize: 12.5, fontWeight: FontWeight.w800, letterSpacing: 1.0);
  static final stAxis = cap.copyWith(fontSize: 9, fontWeight: FontWeight.w500);
  static final stIntroHead = t2.copyWith(
      fontSize: 24.5, fontWeight: FontWeight.w500, letterSpacing: -.5);
  static final stBig = homeDial.copyWith(fontSize: 52, letterSpacing: 5.5);
  static final stValue = n24.copyWith(fontSize: 28);

  // The strength workout flow, measured off its reference screens.
  /// A field's text (the workout name, a rep count) and the numbers on the
  /// set tables.
  static final swField = body.copyWith(
      fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: -.1);
  /// The phase timer inside the ring.
  static final swRing = n48.copyWith(fontSize: 42, letterSpacing: -.5);
  // The strain figure inside a finished session's ring.
  static final summaryStrain = n48.copyWith(fontSize: 54);
  /// The phase's name above the timer (WARMUP, ACTIVE), a zone's name under
  /// the strip, the figures in the set card and the keypad's digits.
  static final swRingName = caps.copyWith(
      fontSize: 12.5, fontWeight: FontWeight.w700, letterSpacing: 1.6);
  static final swZone = cap.copyWith(
      fontSize: 10.5, fontWeight: FontWeight.w600, letterSpacing: 0);
  static final swSetFig = n24.copyWith(fontSize: 16.5);
  static final swKey = body.copyWith(
      fontSize: 24, fontWeight: FontWeight.w400, letterSpacing: 0);
  /// A coach mark's heading and its body.
  static final swMarkHead = t2.copyWith(
      fontSize: 21, fontWeight: FontWeight.w500, letterSpacing: -.3);
  /// A section's heading on the exercise page and the custom-exercise form.
  static final swSection = t2.copyWith(
      fontSize: 21, fontWeight: FontWeight.w500, letterSpacing: -.3);

  /// The cardio fitness band's name, and the line under it.
  static final trendBand = head.copyWith(fontSize: 16);
  static final trendBandNote = cap.copyWith(fontSize: 12);

  /// The LOCUS wordmark, in Super Bubble: the one place the app's words are
  /// not Figtree. Only the word LOCUS is ever set in it, so no fallback.
  static const wordmark = TextStyle(
      fontFamily: 'SuperBubble',
      fontSize: 24,
      height: 1,
      fontWeight: FontWeight.w400,
      letterSpacing: 1.5);

  // Numerals — a parallel display ramp. Tabular, so a live value never jitters
  // its own layout as digits change. Units sit beside them in cap/body, ink3.
  /// The figure inside a dial.
  static const n80 = TextStyle(
      fontFamily: _n,
      fontFamilyFallback: _nb,
      fontSize: 80,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: -.8,
      fontFeatures: _tab);
  static const n64 = TextStyle(
      fontFamily: _n,
      fontFamilyFallback: _nb,
      fontSize: 64,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: -.6,
      fontFeatures: _tab);
  static const n48 = TextStyle(
      fontFamily: _n,
      fontFamilyFallback: _nb,
      fontSize: 48,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: -.5,
      fontFeatures: _tab);
  static const n34 = TextStyle(
      fontFamily: _n,
      fontFamilyFallback: _nb,
      fontSize: 34,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: -.3,
      fontFeatures: _tab);
  static const n24 = TextStyle(
      fontFamily: _n,
      fontFamilyFallback: _nb,
      fontSize: 24,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: -.1,
      fontFeatures: _tab);
  static const n17 = TextStyle(
      fontFamily: _n,
      fontFamilyFallback: _nb,
      fontSize: 17,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: -.1,
      fontFeatures: _tab);

  // ── The dial detail screens' measured steps (see [DC]). ──
  static const dNav = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 13,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.3);
  static const dLabel = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 11,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.1);
  static const dHero = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 14,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.4);
  static const dTitle = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 21,
      height: 1.2,
      fontWeight: FontWeight.w500,
      letterSpacing: -0.1);
  static const dText = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 13,
      height: 1.25,
      fontWeight: FontWeight.w500,
      letterSpacing: 0);
  static const dBody = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 15,
      height: 1.3,
      fontWeight: FontWeight.w500,
      letterSpacing: 0);

  /// The Daily Outlook strip's words: 17 medium, a touch tight.
  static const dOutlook = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 17,
      height: 1,
      fontWeight: FontWeight.w500,
      letterSpacing: -.25);
  static const dHead = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 24,
      height: 1.2,
      fontWeight: FontWeight.w500,
      letterSpacing: -.1);
  static const dInsight = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 12,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.05);
  static const dLegend = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 11.5,
      height: 1.2,
      fontWeight: FontWeight.w500,
      letterSpacing: 0);
  static const dTiny = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 11,
      height: 1.2,
      fontWeight: FontWeight.w500,
      letterSpacing: 0);
  static const nDial = TextStyle(
      fontFamily: _n,
      fontFamilyFallback: _nb,
      fontSize: 80,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.5,
      fontFeatures: _tab);
  static const nDialPct = TextStyle(
      fontFamily: _n,
      fontFamilyFallback: _nb,
      fontSize: 48,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: 0,
      fontFeatures: _tab);
  static const nCard = TextStyle(
      fontFamily: _n,
      fontFamilyFallback: _nb,
      fontSize: 28,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.2,
      fontFeatures: _tab);
  static const nRow = TextStyle(
      fontFamily: _n,
      fontFamilyFallback: _nb,
      fontSize: 18,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.1,
      fontFeatures: _tab);
  static const nWeek = TextStyle(
      fontFamily: _n,
      fontFamilyFallback: _nb,
      fontSize: 15.5,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: 0,
      fontFeatures: _tab);
  static const nImpact = TextStyle(
      fontFamily: _n,
      fontFamilyFallback: _nb,
      fontSize: 22,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: 0,
      fontFeatures: _tab);
  static const nSmall = TextStyle(
      fontFamily: _n,
      fontFamilyFallback: _nb,
      fontSize: 14,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: 0,
      fontFeatures: _tab);
  static const nTiny = TextStyle(
      fontFamily: _n,
      fontFamilyFallback: _nb,
      fontSize: 12,
      height: 1,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
      fontFeatures: _tab);

  /// [style] (a word style) for a number that stands alone: D-DIN digits, with
  /// everything else as it was.
  static TextStyle num(TextStyle style) =>
      style.copyWith(fontFamily: _n, fontFamilyFallback: _nb);
}

/// ── THE LIVE SCREEN ── read off its reference (480 px = 393 pt, so 1 pt =
/// 1.22 px): the blue header, the three pages, the paused bar, the dialog.
class LVA {
  LVA._();

  /// The page's ground, top to foot.
  static const ground = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [groundTop, Color(0xFF1B2428), Color(0xFF0F1317), Color(0xFF182022)],
    stops: [0, .29, .66, 1],
  );
  static const groundTop = Color(0xFF2E3840);

  /// The strain ring: its arc from the top round to its end, and its track.
  static const arcA = Color(0xFF122B5B);
  static const arcB = Color(0xFF0263AC);
  static const track = Color(0xFF141A1D);

  /// The heart-rate page's wide halo behind the black disc.
  static const halo = Color(0x33101619);

  /// Labels, stat icons and the names of the other pages.
  static const soft = Color(0xFF969C9F);
  static const icon = Color(0xFF606467);
  static const rule = Color(0xFF32383B);

  /// The dialog: white, black type, a grey body and a grey Cancel.
  static const black = Color(0xFF000000);
  static const card = Color(0xFFFFFFFF);
  static const cardInk = Color(0xFF0B0D0E);
  static const cardSoft = Color(0xFF7E8285);

  /// The header under the status bar; the black bar at its foot when paused.
  static const headH = 81.0;
  static const pausedH = 33.0;
  static const statH = 97.0;
  static const barH = 5.0;
  static const knob = 11.0;
  static const line = 1.4;
  static const statIcon = 28.0;
  static const cardW = 353.0;
  static const cardR = 4.0;
  static const buttonH = 40.0;

  static final clock = F.num(F.head).copyWith(
      fontSize: 21, height: 1.1, fontWeight: FontWeight.w700, letterSpacing: .3);
  static final action = F.body.copyWith(
      fontSize: 15, height: 1.2, fontWeight: FontWeight.w600);
  static final title = F.caps.copyWith(
      fontSize: 14.5, fontWeight: FontWeight.w700, letterSpacing: 1.4);
  static final sub = F.caps.copyWith(
      fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.4);
  static final hero = F.n64.copyWith(fontSize: 76, fontWeight: FontWeight.w700);
  static final zone =
      F.num(F.head).copyWith(fontSize: 17.5, fontWeight: FontWeight.w700);
  static final zoneTick = F.num(F.over).copyWith(
      fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .1);
  static final label = F.caps.copyWith(
      fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 1.1);
  static final value = F.n34.copyWith(fontSize: 37, fontWeight: FontWeight.w700);
  static final unit = F.num(F.head).copyWith(
      fontSize: 19, height: 1, fontWeight: FontWeight.w700);
  static final nav = F.body.copyWith(
      fontSize: 14.5, height: 1.2, fontWeight: FontWeight.w500);
  static final cardTitle = F.caps.copyWith(
      fontSize: 18.5, height: 1.2, fontWeight: FontWeight.w700, letterSpacing: 1.9);
  static final cardBody = F.body.copyWith(
      fontSize: 15.5, height: 1.34, fontWeight: FontWeight.w500);
  static final cardButton = F.caps.copyWith(
      fontSize: 13.5, fontWeight: FontWeight.w700, letterSpacing: 1.3);
}

/// ── THE DIAL DETAIL SCREENS ── (Sleep, Recovery, Behavior Insights)
///
/// Measured off the reference recordings (590 px across = 393 dp, so 1.5 px to
/// the dp). The page ground and its cards are fixed colours, not
/// [P]'s. A card is a veil of
/// white over the page, which is why it darkens toward the foot of the screen.
/// Locus Age: the blob's tones by how the age compares, and the page's type.
/// Community's sizes, measured off its reference (a 402 pt wide phone): the
/// page title, the section title, the spaced caps on its doors, rows and
/// pills, and the boxes themselves.
/// A team's boards (STRAIN / RECOVERY / SLEEP), measured off the user's
/// own phone screenshots (refs/team_board_hu): the solid bar with the back
/// arrow, the name and the tabs, the banner under it with the filter and the
/// window pills over its foot, the board's name and average, then the rows.
class TB {
  TB._();

  static const page = Color(0xFF0D1114);
  static const pageClear = Color(0x000D1114);
  static const bar = Color(0xFF111619);
  static const barShade = Color(0x59000000);
  /// Laid over the whole banner: the reference's picture sits dim.
  static const bannerDim = Color(0x400D1114);
  static const tabInk = Color(0xFFB8B9BB);
  static const lineInk = Color(0xFF969696);
  static const updatedInk = Color(0xFFB4B6B8);
  static const ringInk = Color(0x8CFFFFFF);
  static const pillEdge = Color(0x66FFFFFF);
  static const pillOff = Color(0x73FFFFFF);
  static const sleep = Color(0xFF6A899B);

  // ── the bar ──
  static const headH = 44.0;
  static const tabsH = 62.0;
  static const tabW = 90.0;
  static const underline = 4.0;
  static const backLeft = 22.0;
  static const dotsRight = 33.0;
  static const icon = 24.0;

  // ── the banner and what sits over its foot ──
  static const banner = 330.0;
  static const toFilter = 212.0;
  static const filter = 44.0;
  static const filterLeft = 12.0;
  static const filterGap = 14.0;
  static const pillsRight = 24.0;
  static const pillPad = 6.0;
  static const pillEdgeW = 2.0;
  /// The white ring round the chosen pill, and the filter's ring.
  static const ringW = 2.5;
  /// The filter's three bars: widths, thickness, the gap between centres.
  static const filterBars = [21.0, 15.0, 8.0];
  static const filterBar = 2.7;
  static const filterBarGap = 6.7;
  static const pillOn = 108.0;
  static const toHead = 20.0;
  static const headX = 30.0;
  static const toRows = 42.0;

  // ── a row ──
  static const row = 101.5;
  static const avatar = 71.0;
  static const avatarLeft = 10.0;
  static const textLeft = 91.5;

  static const title = TextStyle(
      fontFamily: F.family,
      fontSize: 15,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: 2.2);
  static const tab = TextStyle(
      fontFamily: F.family,
      fontSize: 10.5,
      height: 1.2,
      fontWeight: FontWeight.w600,
      letterSpacing: 1.0);
  static const pill = TextStyle(
      fontFamily: F.family,
      fontSize: 13.5,
      height: 1.2,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.3);
  static const head = TextStyle(
      fontFamily: F.family,
      fontSize: 15.5,
      height: 1.4,
      fontWeight: FontWeight.w500,
      letterSpacing: 0);
  static const sub = TextStyle(
      fontFamily: F.family,
      fontSize: 14.5,
      height: 1.4,
      fontWeight: FontWeight.w400,
      letterSpacing: 0);
  static const name = TextStyle(
      fontFamily: F.family,
      fontSize: 16,
      height: 1.3,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.2);
  static const line = TextStyle(
      fontFamily: F.family,
      fontSize: 16,
      height: 1.32,
      fontWeight: FontWeight.w400,
      letterSpacing: 0.7);
}

class CM {
  static const title = TextStyle(
      fontFamily: F.family,
      fontSize: 21,
      height: 1.2,
      fontWeight: FontWeight.w500,
      letterSpacing: -.3);
  static const section = TextStyle(
      fontFamily: F.family,
      fontSize: 19,
      height: 1.2,
      fontWeight: FontWeight.w500,
      letterSpacing: -.2);

  /// A team row's name, caps (WOMEN 30-40) and its rank beside it.
  static const rowName = TextStyle(
      fontFamily: F.family,
      fontSize: 12.5,
      height: 1.3,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.1);
  static const rank = TextStyle(
      fontFamily: F.family,
      fontSize: 14,
      height: 1.3,
      fontWeight: FontWeight.w800,
      letterSpacing: -.1);

  /// A board row: "1. Josh Atkins 20.6", then its lines.
  static const boardName = TextStyle(
      fontFamily: F.family,
      fontSize: 16,
      height: 1.3,
      fontWeight: FontWeight.w700,
      letterSpacing: -.2);
  static const boardLine = TextStyle(
      fontFamily: F.family,
      fontSize: 15,
      height: 1.4,
      fontWeight: FontWeight.w400,
      letterSpacing: -.1);

  /// A team page's tabs (INFO, CHAT, STRAIN) and its heading.
  static const tab = TextStyle(
      fontFamily: F.family,
      fontSize: 10,
      height: 1.3,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.4);
  static const head = TextStyle(
      fontFamily: F.family,
      fontSize: 13,
      height: 1.3,
      fontWeight: FontWeight.w800,
      letterSpacing: 2.2);

  /// A team page's words (about, data sharing) and its name.
  static const info = TextStyle(
      fontFamily: F.family,
      fontSize: 13.5,
      height: 1.4,
      fontWeight: FontWeight.w500,
      letterSpacing: -.1);
  static const teamName = TextStyle(
      fontFamily: F.family,
      fontSize: 19,
      height: 1.2,
      fontWeight: FontWeight.w800,
      letterSpacing: 2);

  /// A door's caps title (CREATE A TEAM).
  static const doorCaps = TextStyle(
      fontFamily: F.family,
      fontSize: 11,
      height: 1.3,
      fontWeight: FontWeight.w800,
      letterSpacing: 2.2);

  /// The small caps: MY TEAMS, the rank pill, DISCOVER MORE.
  static const caps = TextStyle(
      fontFamily: F.family,
      fontSize: 10,
      height: 1.3,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.6);

  /// A door's line and a row's second line.
  static const line = TextStyle(
      fontFamily: F.family,
      fontSize: 11.5,
      height: 1.3,
      fontWeight: FontWeight.w500,
      letterSpacing: 0);

  /// A row's name.
  static const name = TextStyle(
      fontFamily: F.family,
      fontSize: 15,
      height: 1.3,
      fontWeight: FontWeight.w600,
      letterSpacing: -.1);

  static const page = 16.0; // the rows' margin
  static const doorInset = 4.0; // the doors sit this much further in
  static const door = 62.0; // a door's and a team row's height
  static const gap = 10.0; // between doors, between rows
  static const pill = 28.0; // the rank pill
  static const button = 44.0; // DISCOVER MORE
  static const privacy = 60.0;
  static const avatar = 36.0;
  static const dots = 38.0;
  static const back = 36.0; // the round back and more buttons
  static const board = 54.0; // a board row's avatar
  static const teamRow = 54.0; // a my-teams row
  static const card = 176.0; // a recommended team's card, tall
  static const cardWide = 158.0; // and wide
  static const search = 44.0;
}

class AC {
  static const page = Color(0xFF07090B);
  static const card = Color(0xFF1C2024);
  static const cardOpen = Color(0xFF16191D);
  static const banner = Color(0xFF17283A);
  static const chip = Color(0xFF17283A);
  static const coach = Color(0xFF9B8CFF);

  static const olderTop = Color(0xFF4F93C9);
  static const olderBottom = Color(0xFF86DCC4);
  static const olderText = Color(0xFF79C4F0);
  static const tealTop = Color(0xFF3AA3A0);
  static const tealBottom = Color(0xFF5ACBB6);
  static const tealText = Color(0xFF7FE0D0);
  static const greenTop = Color(0xFF1FAE63);
  static const greenBottom = Color(0xFF39D987);
  static const greenText = Color(0xFF5BE79A);

  // The blob older (amber) and about even (blue into cyan), sampled off the
  // reference blobs.
  static const blobOldTop = Color(0xFFD9822B);
  static const blobOldBottom = Color(0xFFF0B04A);
  static const blobOldText = Color(0xFFF0A63C);
  static const blobEvenTop = Color(0xFF3A8EE6);
  static const blobEvenBottom = Color(0xFF3CCFC2);
  static const blobEvenText = Color(0xFF62C9EC);
  // A little younger: green over blue, as the reference's 1.2-years blob.
  static const blobYoungTop = Color(0xFF3CC79B);
  static const blobYoungBottom = Color(0xFF4A8EDC);
  static const blobYoungText = Color(0xFF5FD6A8);
  static const lockedTop = Color(0xFF5E7280);
  static const lockedBottom = Color(0xFF85A0A2);

  static const blobGlow = Color(0x38000000);
  /// The tone's strength under the specks: a haze, not a solid band.
  static const blobHaze = Color(0xB0000000);

  /// The light just inside the rim: soft, as the reference's thin edge is.
  static const blobRimGlow = Color(0xA6000000);
  static const blobCore = Color(0xFF040506);
  static const blobCore86 = Color(0xDB040506);
  static const blobCore40 = Color(0x66040506);
  static const blobCore0 = Color(0x00040506);
  static const blobSpeck = Color(0xFFEFFFFA);

  // Community's pastel band, left to right (sage, sea-glass, sand, lilac),
  // sampled off the reference's create-a-team card; the join and humans
  // cards wear it as their rim. Dark ink on it.
  static const glowSage = Color(0xFFBCC3B1);
  static const glowSea = Color(0xFFC6E3DF);
  static const glowSand = Color(0xFFD5C5B6);
  static const glowLilac = Color(0xFFBAACBD);
  static const glow = [glowSage, glowSea, glowSand, glowLilac];
  static const glowStops = [0.0, .35, .7, 1.0];
  static const onGlow = Color(0xFF0B1013);
  static const onGlow2 = Color(0xFF2F2A24);

  // A bar segment's coloured edge and the wash under it, sampled off the
  // reference: full amber and green at the far ends, dim by the target.
  static const segAmber = Color(0xFFFFA824);
  static const segAmberDim = Color(0xFF6E522D);
  static const segAmberFill = Color(0xFF3F3323);
  static const segAmberFillDim = Color(0xFF28261F);
  static const segGreen = Color(0xFF00F09E);
  static const segGreenDim = Color(0xFF0F5F46);
  static const segGreenFill = Color(0xFF183E33);
  static const segGreenFillDim = Color(0xFF1A2926);
  static const segGrey = Color(0xFF959597);
  static const segGreyFill = Color(0xFF2A2B2D);

  /// The Locus Age trend line while it sits above the real age: the
  /// reference's dim olive. Younger it is drawn in [tealText].
  static const ageOlderLine = Color(0xFF7D7457);

  /// The ground under the trend's end value.
  static const chipDark = Color(0xFF14231F);

  /// A contributor row closed, and open: the open one sits darker.
  static const row = Color(0xFF272C2F);
  static const rowOpen = Color(0xFF1D1E20);

  static final ageNum = F.n48.copyWith(fontSize: 40);
  static final ageNumSmall = F.n24.copyWith(fontSize: 24);
  static final ageLabel = F.dLabel.copyWith(fontSize: 13);
  static final ageLabelSmall = F.dLabel.copyWith(fontSize: 9);
  static final ageDelta = F.dBody.copyWith(fontSize: 13, fontWeight: FontWeight.w600);
  static final sideNum = F.n17.copyWith(fontSize: 18);
  static final section = F.dTitle.copyWith(fontSize: 24, fontWeight: FontWeight.w500);
  static final rowTitle = F.dBody.copyWith(fontSize: 15, fontWeight: FontWeight.w500);
  static final rowValue = F.nTiny.copyWith(fontSize: 13);
  static final rowYears = F.n17.copyWith(fontSize: 20);
  static final body = F.dBody.copyWith(fontSize: 13, height: 1.35);
  static final barLabel = F.dLabel.copyWith(fontSize: 9, letterSpacing: .4);
  static final barLabelMid = F.dBody.copyWith(fontSize: 11, height: 1.2);
}

class DC {
  /// The deck's put-away badge as a swipe fills it (and the done tick of the
  /// all-set mark): violet into cyan, top-left to bottom-right.
  static const swipeA = Color(0xFF867EF8);
  static const swipeB = Color(0xFF5ACCFF);

  static const bgTop = Color(0xFF283238);
  static const bgMid = Color(0xFF15181F);
  static const bgFoot = Color(0xFF0F1317);

  static const ink = Color(0xFFEBECEF);
  static const ink2 = Color(0xFFA6AAAE);
  static const ink3 = Color(0xFF85898D);

  static const card = Color(0x10FFFFFF);
  static const weekCard = Color(0x1AFFFFFF);
  static const edge = Color(0x1FFFFFFF);
  static const line = Color(0x1CFFFFFF);
  static const grid = Color(0x12FFFFFF);
  static const well = Color(0xFF090A0D);
  static const inset = Color(0x66000000);
  static const track = Color(0xFF32373D);
  static const tierOff = Color(0xFF383C40);
  static const tierMid = Color(0xFF8F8E93);
  static const hatchBase = Color(0x0AFFFFFF);
  static const hatchLine = Color(0x1CFFFFFF);
  static const typical = Color(0x2EFFFFFF);
  static const pressGlow = Color(0xFF2C3034);
  static const column = Color(0x14FFFFFF);
  static const columnFoot = Color(0x24FFFFFF);
  static const pastBar = Color(0xFF636669);
  static const needMin = Color(0xFF4A5053);
  static const weekHole = Color(0xFF2A2E32);
  static const dim = Color(0xFF465058);
  static const shade = Color(0x8C0B0D10);

  /// The purple-gradient strips (Daily Outlook, Your Day In Review), sampled
  /// off the reference: a ground of violet-navy going to deep teal-navy, a
  /// rim from violet to ice blue, a white glyph and a blue chevron. The review
  /// strip's ground is a shade lighter.
  static const stripRimA = Color(0xFF8174CC);
  static const stripRimB = Color(0xFF7F93C4);
  static const stripRimC = Color(0xFF93C1D9);
  static const outlookFillA = Color(0xFF262247);
  static const outlookFillB = Color(0xFF283043);
  static const outlookFillC = Color(0xFF1E4556);
  static const reviewFillA = Color(0xFF302B53);
  static const reviewFillB = Color(0xFF2F344A);
  static const reviewFillC = Color(0xFF254552);
  // The Locus Age insight card and its coach link.
  static const insightTop = Color(0xFF2A2D32);
  static const insightBottom = Color(0xFF1C1F23);
  static const linkViolet = Color(0xFF9B8CFF);
  static const linkBlue = Color(0xFF6FA6EE);
  // The coach strip (after the outlook is read): the original beige ground.
  static const coachWarm = Color(0xFF8F8574);
  static const coachMid = Color(0xFF6A6B6C);
  static const coachSlate = Color(0xFF46586A);
  static const coachChevron = Color(0xFFE6D3A8);
  static const outlookGlyph = Color(0xE6FFFFFF);
  static const outlookChevron = Color(0xFF6FA6EE);

  static const stageAwake = Color(0xFFC8C8C8);
  static const stageLight = Color(0xFFA4A2F2);
  static const stageDeep = Color(0xFFFB96F6);
  static const stageRem = Color(0xFFAE58EB);
  static const line2 = Color(0xFF64A8E8);

  static const body = Color(0xFFC4C6C9);
  static const pure = Color(0xFFFFFFFF);
  static const scrim = Color(0xFF000000);

  /// Home's sync bar, sampled off the reference: pure black, and the track
  /// of its catching-up ring.
  static const syncBar = Color(0xFF000000);
  static const syncTrack = Color(0xFF333334);
  /// The one sheet ground, sampled off the Set your gender reference.
  static const sheetTop = Color(0xFF283339);
  static const sheetFoot = Color(0xFF101518);
  static const chip = Color(0xFF3A4249);
  static const field = Color(0xFF2E353B);
  static const grab = Color(0xFF56616A);

  /// The daily cards: the halo round a card, and the coin's ink.
  static const cardHalo = Color(0x4D000000);
  static const coinEdgeLo = Color(0xFF2B2D30);
  static const coinInk = Color(0xFF2F3134);
  static const coinShine = Color(0x38FFFFFF);

  /// The week's bars on a recovery card, lit down the left edge.
  static const barEdge = Color(0xFF696A6E);
  static const barFace = Color(0xFF595A5E);
  static const barSide = Color(0xFF514F54);

  static const hurtChip = Color(0x33FFA733);
  static const helpChip = Color(0x3300F19F);
  static const sparkChip = Color(0xFF263B50);
  static const adviceTop = Color(0xFF1E3040);
  static const adviceFoot = Color(0xFF16222C);
  static const heroGlow = Color(0xFF3A3F49);
  static const journalBody = Color(0xFF5B6065);
  static const journalEdge = Color(0xFF3B3F44);
}

/// ── PROFILE ── the Data Highlights page, measured off its reference at
/// 1.5 px to the dp. The ground and cards are the dial screens' ([DC]).
class PH {
  static const gold = Color(0xFFF4D694);
  static const well = Color(0xFF1C2024);
  static const pill = Color(0xFF33373B);
  static const hatch = Color(0x3DFFFFFF);

  // The page.
  static const barHeight = 68.0;
  static const toHeading = 21.0;
  static const headingGap = 15.0;
  static const cardGap = 27.0;
  static const hair = 2 / 3;
  static const cardFoot = 9.33;

  // The period switch.
  static const periodHeight = 44.67;
  static const periodInset = 4.67;

  // The circles, the streaks and the rows, top to bottom.
  static const toRings = 28.0;
  static const ring = 81.33;
  static const ringStroke = 5.33;
  static const ringToLabel = 8.0;
  static const toStreaks = 27.0;
  static const kickerGap = 9.33;
  static const toBadges = 19.0;
  static const streakNudge = 2.67;
  static const badge = 38.67;
  static const badgeStroke = 1.1;
  static const badgeToDays = 9.67;
  static const toNotable = 26.67;
  static const toFirstRow = .67;
  static const rowHeight = 78.0;
  static const badgeToTitle = 15.33;
  static const unitGap = 5.0;
  static const pctGap = 1.0;

  // The detected-activity list.
  static const pickTop = Color(0xFF1F242A);
  static const pickGround = Color(0xFF15181D);
  static const pickHandle = 57.33;
  static const pickSearch = 43.67;
  static const pickRow = 50.67;
  static const pickGap = 7.0;
  static const pickPad = 14.67;
  static const ruleToPick = 14.0;

  // The activity list (Add Activity, Start Activity), measured off the
  // reference at a 400 wide screen: row 64.5 tall, 9.2 apart, 18.4 in from
  // the sides, 16.4 round; the search box 53 tall.
  static const chooseRow = 64.5;
  static const chooseGap = 9.2;
  static const chooseMargin = 18.4;
  static const chooseRadius = 16.4;
  static const chooseSearch = 53.0;
  /// A metric's line icon on a row or card, and its grey: measured off the
  /// reference's dashboard rows.
  static const metricIcon = 19.5;
  static const metricInk = Color(0xFF9E9FA3);
  /// The row's name: the reference's capitals are 8% taller than our
  /// caption caps and set tighter, filling the same width.
  static final metricLabel =
      F.caps.copyWith(fontSize: 13, letterSpacing: .55);
  static const chooseIcon = 34.0;
  static const chooseIconGap = 19.8;
  static const chooseRowFill = Color(0xFF31383E);
  static const chooseTop = Color(0xFF2B3A41);
  static const chooseBottom = Color(0xFF1A2225);
  static const pickToRule = 18.0;

  // Activity Summary.
  static const toTotal = 22.67;
  static const totalGap = 2.67;
  static const toHeader = 18.67;
  static const toFirstActivity = 27.33;
  static const activityLine = 24.0;
  static const activityIcon = 20.67;
  static const activityIconGap = 8.67;
  static const lineToBar = 7.67;
  static const bar = 9.33;
  static const barToRule = 27.33;
  static const ruleToRow = 26.67;
  static const collapsedRows = 3;

  static const period = TextStyle(
      fontFamily: F.family,
      fontFamilyFallback: F._fb,
      fontSize: 11,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.05);
  static const kicker = TextStyle(
      fontFamily: F.family,
      fontFamilyFallback: F._fb,
      fontSize: 11,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.05);
  static const figure = TextStyle(
      fontFamily: F.numerals,
      fontFamilyFallback: F._nb,
      fontSize: 23,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: .3,
      fontFeatures: [FontFeature.tabularFigures()]);
  /// A daily card's sentence, set small enough to leave its coin room.
  static const cardBody = TextStyle(
      fontFamily: F.family,
      fontFamilyFallback: F._fb,
      fontSize: 12.5,
      height: 16.2 / 12.5,
      fontWeight: FontWeight.w500);

  /// The sentence of a card that is only words.
  static const cardWords = TextStyle(
      fontFamily: F.family,
      fontFamilyFallback: F._fb,
      fontSize: 14.5,
      height: 19.5 / 14.5,
      fontWeight: FontWeight.w500);

  /// The detected-activity sheet: its title, search box, line and rules.
  static const pickTitle = TextStyle(
      fontFamily: F.family,
      fontFamilyFallback: F._fb,
      fontSize: 12,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.2);
  static const pickField = TextStyle(
      fontFamily: F.family,
      fontFamilyFallback: F._fb,
      fontSize: 12.5,
      height: 1.2,
      fontWeight: FontWeight.w500);
  static const pickNote = TextStyle(
      fontFamily: F.family,
      fontFamilyFallback: F._fb,
      fontSize: 11.5,
      height: 14.5 / 11.5,
      fontWeight: FontWeight.w500);
  static const pickRule = TextStyle(
      fontFamily: F.family,
      fontFamilyFallback: F._fb,
      fontSize: 10,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: .8);
  static const figureUnit = TextStyle(
      fontFamily: F.numerals,
      fontFamilyFallback: F._nb,
      fontSize: 15,
      height: 1,
      fontWeight: FontWeight.w700);
  static const sub = TextStyle(
      fontFamily: F.family,
      fontFamilyFallback: F._fb,
      fontSize: 12,
      height: 1.25,
      fontWeight: FontWeight.w500);
  static const total = TextStyle(
      fontFamily: F.numerals,
      fontFamilyFallback: F._nb,
      fontSize: 25,
      height: 1,
      fontWeight: FontWeight.w700,
      fontFeatures: [FontFeature.tabularFigures()]);
  static const count = TextStyle(
      fontFamily: F.numerals,
      fontFamilyFallback: F._nb,
      fontSize: 18,
      height: 1,
      fontWeight: FontWeight.w700,
      fontFeatures: [FontFeature.tabularFigures()]);
  static const avg = TextStyle(
      fontFamily: F.numerals,
      fontFamilyFallback: F._nb,
      fontSize: 14,
      height: 1,
      fontWeight: FontWeight.w700,
      fontFeatures: [FontFeature.tabularFigures()]);
}

/// ── SETTINGS ROWS ── measured off the reference's settings screen (1216 px
/// across, 3.5 px a point): every row a card of its own, 56 tall and 10
/// apart, a 12 pt corner, a tenth of white over the page (so the cards dim
/// with it down the list) and a little more along the top edge, a 24 pt
/// glyph centred 27 in, the name 57 in at 13.5 pt, 20 in from the page's
/// edges. The page fades from slate to near-black by half its height.
class ST {
  static const rowH = 56.0;
  static const gap = 10.0;
  static const r = BorderRadius.all(Radius.circular(12));
  static const face = Color(0xFF30363A);
  static const lit = Color(0xFF3A4045);

  /// A card's face: white at 10% over the page, 11% along its top edge.
  static const wash = Color(0x1AFFFFFF);
  static const washLit = Color(0x1DFFFFFF);

  /// The gap between the glyph's box and the name.
  static const textGap = 13.5;

  /// A row's outline glyph: a dim grey, quieter than the name beside it.
  static const glyph = Color(0xFF9E9FA3);
  static const inset = 14.0;
  static const margin = 20.0;

  /// The page behind a settings list, sampled down the reference's left edge
  /// from the top of the screen: a pale slate-blue at the status bar, falling
  /// to near-black by the middle and a little darker still at the foot.
  static const ground = [
    Color(0xFF343D46), Color(0xFF2F383F), Color(0xFF2A333A),
    Color(0xFF242A30), Color(0xFF1F2428), Color(0xFF1B1E23),
    Color(0xFF111518), Color(0xFF0F1316), Color(0xFF0E1215),
    Color(0xFF0C1013),
  ];
  static const groundStops = [
    0.0, .06, .12, .21, .30, .36, .48, .61, .79, 1.0,
  ];

  /// The name in spaced caps, its line under it, a group's heading.
  static final title = F.caps.copyWith(
      fontSize: 13.5, fontWeight: FontWeight.w700, letterSpacing: 1.15);
  static final sub =
      F.over.copyWith(fontWeight: FontWeight.w500, letterSpacing: 0);
  static final head = F.caps.copyWith(
      fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 1.45);

  /// A group heading's grey, lighter than ink2.
  static const headInk = Color(0xFFE0E1E4);

  /// From a group heading's foot to its first card.
  static const headGap = 14.5;

  /// What a row does, said under its card in grey, as the reference's
  /// Advanced tab does ("Pair a device" over its line).
  static const noteInk = Color(0xFF909799);
  static final note = F.cap.copyWith(color: noteInk, height: 1.4);

  /// A connection page's paragraphs (Strava): a size under body.
  static final prose = F.body.copyWith(fontSize: 14, height: 1.45);

  /// The Strava page's ground: slate falling to the foot (no photo).
  static const connectTop = Color(0xFF2C3439);
  static const connectMid = Color(0xFF1A2024);
}

/// The reference's info strip: a blue-tinted ground, an "i" and the words in
/// the same blue. Sampled off its Trend view and Pairing mode screens.
class IB {
  static const groundTop = Color(0xFF2B3940);
  static const ground = Color(0xFF1F272B);
}

/// ── DEVICE SETTINGS ── measured off its reference screenshot, scaled to
/// 390 across. Always char: slate under the header fading to near-black
/// behind the band, small tracked capitals, and a neutral grey banner.
class DS {
  static const page = [
    Color(0xFF2E373E), Color(0xFF23282E), Color(0xFF14171C), Color(0xFF0D1114),
  ];
  static const pageStops = [0.0, .25, .45, 1.0];
  static const foot = Color(0xFF0D1114);

  /// The lime of CONNECTED TO.
  static const connected = Color(0xFF4CC015);

  /// SYNCED TO, an unlit tab, the pencil, the model under the battery.
  static const syncLabel = Color(0xFFDEDFE3);
  static const tabOff = Color(0xFF909497);
  static const pencil = Color(0xFF93979A);
  static const model = Color(0xFF5F6265);

  /// The battery bar's empty track.
  static const track = Color(0xFF2D3236);

  /// The sync cloud's outline while a lap of light runs round it, and the
  /// lap's length in seconds (the reference's, timed off its recording).
  static const cloudIdle = Color(0xFF7C8084);
  static const cloudLap = 2.0;

  /// The banner at the foot: its card, the disc behind its glyph, its line.
  static const card = Color(0xFF28292B);
  static const disc = Color(0xFF3C3D41);
  static const sub = Color(0xFF939496);

  /// CONNECTED TO / SYNCED TO and the banner's second line.
  static const kicker = TextStyle(
      fontFamily: F.family,
      fontSize: 9.5,
      height: 1.3,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.4);

  /// STATUS / ADVANCED.
  static const tab = TextStyle(
      fontFamily: F.family,
      fontSize: 9.5,
      height: 1.3,
      fontWeight: FontWeight.w700,
      letterSpacing: .35);
}

/// ── COACH MEMORY ── the memory page, measured off its reference (1179 px
/// across = 393 dp, 3 px to the dp).
class MEM {
  MEM._();

  /// The add-a-note card: a navy veil with a faint violet edge.
  static const shareA = Color(0xFF2B2F4A);
  static const shareB = Color(0xFF24303A);
  static const shareEdge = Color(0x557C7FE0);

  /// Its button: a grey veil, its edge a little lighter.
  static const button = Color(0x24FFFFFF);
  static const buttonEdge = Color(0x1FFFFFFF);

  /// A door row and a note card: navy into slate.
  static const rowA = Color(0xFF262B44);
  static const rowB = Color(0xFF232C34);

  /// The violet of the arrows and the date.
  static const violet = Color(0xFF7E86F2);

  /// The kind chip: an outline, as the reference draws a category.
  static const chipEdge = Color(0x66FFFFFF);
  static const chipInk = Color(0xFFC9CBD0);

  /// An unchosen tab, and the chosen one.
  static const tabOff = Color(0xFF2A2D33);
  static const tabOn = Color(0xFFFFFFFF);
  static const tabOnInk = Color(0xFF101215);

  static const sub = Color(0xFFA9ACB1);

  /// The person's mark, a grey puck read off the reference: its edge (lit
  /// top right, shaded bottom left), its face, the recess in the face, the
  /// two lights round the recess, and the raised head and shoulders.
  static const markSideA = Color(0xFF4C5355);
  static const markSideB = Color(0xFF2F3336);
  static const markFaceA = Color(0xFF6B6F71);
  static const markFaceB = Color(0xFF50565A);
  static const markWellA = Color(0xFF4D5152);
  static const markWellB = Color(0xFF424647);
  static const markViolet = Color(0xFF8088F2);
  static const markBlue = Color(0xFF7FB4EE);
  static const markFigA = Color(0xFF64696A);
  static const markFigB = Color(0xFF545959);
  static const markFigShade = Color(0xFF3E4243);

  /// The two-line headline, the line under it, a row's words, the chip and
  /// the date.
  static const headline = TextStyle(
      fontFamily: F.family,
      fontSize: 24,
      height: 1.36,
      fontWeight: FontWeight.w600,
      letterSpacing: -.2);
  static const lede = TextStyle(
      fontFamily: F.family, fontSize: 14, fontWeight: FontWeight.w500);
  static const row = TextStyle(
      fontFamily: F.family, fontSize: 16, height: 1.3, letterSpacing: -.2);
  static const chip = TextStyle(
      fontFamily: F.family, fontSize: 14, fontWeight: FontWeight.w500);
  static const date = TextStyle(
      fontFamily: F.family, fontSize: 15, fontWeight: FontWeight.w500);
}

/// ── COACH HISTORY ── the past-chats sheet, off the same reference.
class HIST {
  HIST._();
  static const top = Color(0xFF2A3238);
  static const mid = Color(0xFF181E21);
  static const foot = Color(0xFF0E1213);
  static const row = Color(0x14FFFFFF);
  static const label = Color(0xFF8E9399);
  static const rule = Color(0x24FFFFFF);
  static const grab = Color(0x4DFFFFFF);

  /// CONVERSATION HISTORY.
  static const title = TextStyle(
      fontFamily: F.family,
      fontSize: 14.5,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.6);
}

/// ── SETUP ── the onboarding pages and the profile editors that share them,
/// read off their reference (480 px across = 393 dp).
class OB {
  OB._();

  /// A typed field: a well darker than the page, its edge a shade lighter.
  static const field = Color(0xFF0D1114);
  static const fieldEdge = Color(0xFF1E2327);

  /// A field's name over it, and the line under a page's headline.
  static const label = Color(0xFF9B9FA2);
  static const sub = Color(0xFFB4B8BB);

  /// The NEXT ring: its track, the setup's progress round it, and the arrow
  /// and word while the page cannot go on yet.
  static const track = Color(0xFF2A3033);
  static const progress = Color(0xFF80C2F9);
  static const off = Color(0xFF41484A);

  /// A choice: grey, and white with dark words when it is the one.
  static const choice = Color(0xFF2B2F33);
  static const chosen = Color(0xFFFFFFFF);
  static const chosenInk = Color(0xFF101215);

  /// A wheel's band behind the chosen row; the units switch's well and its
  /// chosen half.
  static const band = Color(0xFF2A2E31);
  static const well = Color(0xFF0D1114);
  static const wellOn = Color(0xFF25292B);
  static const wheelInk = Color(0xFF9A9EA1);

  /// A wheel's mask: clear at its edges, solid through the middle.
  static const fadeOut = Color(0x00000000);
  static const fadeIn = Color(0xFF000000);

  /// FINISH: the mint disc and its dark tick.
  static const finish = Color(0xFF00F0A2);
  static const finishInk = Color(0xFF06120D);

  /// The first week's ring: nights to come, nights lit, the lit pips' rim.
  static const ringOff = Color(0xFF24282B);
  static const ringOffEdge = Color(0xFF33373A);
  static const ringA = Color(0xFF8A24C2);
  static const ringB = Color(0xFFB234EE);
  static const pipOff = Color(0xFF45494D);
  static const pipOn = Color(0xFF5A1888);
  static const pipOffInk = Color(0xFFB9BDC0);

  /// The pictures' metal and the blue lit on it.
  static const metal = Color(0xFF6A6E71);
  static const metalLit = Color(0xFF85898C);
  static const metalDark = Color(0xFF44484B);
  static const metalDeep = Color(0xFF2F3336);
  static const lit = Color(0xFF4FA8F0);

  static const title = TextStyle(
      fontFamily: F.family,
      fontSize: 24,
      height: 1.25,
      fontWeight: FontWeight.w500,
      letterSpacing: -.3);
  static const body = TextStyle(
      fontFamily: F.family,
      fontSize: 15,
      height: 1.45,
      fontWeight: FontWeight.w500);
  static const caps = TextStyle(
      fontFamily: F.family,
      fontSize: 11,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.3);
  static const button = TextStyle(
      fontFamily: F.family,
      fontSize: 11.5,
      height: 1.2,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.4);
  static const input = TextStyle(
      fontFamily: F.family,
      fontSize: 15,
      height: 1.2,
      fontWeight: FontWeight.w500);
  static const wheelOn = TextStyle(
      fontFamily: F.family,
      fontSize: 22,
      height: 1.1,
      fontWeight: FontWeight.w500);
  static const wheel = TextStyle(
      fontFamily: F.family,
      fontSize: 19,
      height: 1.1,
      fontWeight: FontWeight.w400);
  static const measure = TextStyle(
      fontFamily: F.family,
      fontSize: 14.5,
      height: 1.1,
      fontWeight: FontWeight.w700);
  static const pip = TextStyle(
      fontFamily: F.family,
      fontSize: 12.5,
      height: 1,
      fontWeight: FontWeight.w700);
}

/// ── GET STARTED ── the new person's cards on Home, off their reference.
/// ── CALIBRATING ── Home while Locus is still learning you, read off its
/// reference: the timeline ring, the CUSTOMIZE pill, the card before the
/// first night.
class CB {
  CB._();

  /// The timeline ring's nights so far, pink into violet.
  static const ringA = Color(0xFFF29AC6);
  static const ringB = Color(0xFFB24CF0);

  /// CUSTOMIZE: salmon into violet.
  static const pillA = Color(0xFFF59A8F);
  static const pillB = Color(0xFFB331F6);

  /// The first-night card: a well darker than the cards, a faint edge, and
  /// the pulse through its picture.
  static const well = Color(0xFF192024);
  static const wellEdge = Color(0xFF262C31);
  static const pulse = Color(0xFF5AA9E6);
}

/// ── TREND VIEW ── read off its reference: the amber chip of a change for
/// the worse, and the white tag on the average line. Recovery's columns use
/// the ring's own colours (C.recGreen and the rest).
class TV {
  TV._();

  /// A change for the worse: an amber chip with its figure in amber.
  static const worse = Color(0xFF4A3516);
  static const worseInk = Color(0xFFEAB149);

  /// AVG. on the average line: dark caps on a white tag.
  static const tagInk = Color(0xFF15191C);
}

class GS {
  GS._();

  /// A card's ground, and the first card's warm-to-violet ground and rim.
  static const card = Color(0xFF1F2327);
  static const warmA = Color(0xFF363035);
  static const warmB = Color(0xFF231C31);
  static const rimA = Color(0xFFE48D6C);
  static const rimB = Color(0xFFC44FA0);
  static const rimC = Color(0xFFA94BE0);

  /// The words: a card's line under its title, and the violet way in.
  static const body = Color(0xFFBAB6BA);
  static const link = Color(0xFFCF67DF);

  /// The pictures' pink.
  static const pink = Color(0xFFE04FD0);

  static const title = TextStyle(
      fontFamily: F.family,
      fontSize: 15.5,
      height: 1.3,
      fontWeight: FontWeight.w600,
      letterSpacing: -.1);
  static const text = TextStyle(
      fontFamily: F.family,
      fontSize: 13.5,
      height: 1.3,
      fontWeight: FontWeight.w500);
  static const cta = TextStyle(
      fontFamily: F.family,
      fontSize: 11,
      height: 1.2,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.5);
  static const head = TextStyle(
      fontFamily: F.family,
      fontSize: 22,
      height: 1.2,
      fontWeight: FontWeight.w600,
      letterSpacing: -.3);
  static const digits = TextStyle(
      fontFamily: F.numerals,
      fontSize: 20,
      height: 1,
      fontWeight: FontWeight.w400);
}

/// ── HEALTH MONITOR ── measured off its reference (1180 px across = 393 dp,
/// so 3 px to the dp). Always char: the page runs from slate at the top to
/// near-black at the foot, and every card is a veil of white over it, which is
/// why the cards darken down the page with it.
class HM {
  static const page = [
    Color(0xFF282F37), Color(0xFF1E2327), Color(0xFF15181D), Color(0xFF0E1215),
  ];
  static const pageStops = [0.0, .26, .47, 1.0];
  static const foot = Color(0xFF0E1215);

  /// The heart-rate line, its heart and the light it throws down the grid.
  static const line = Color(0xFF4A8DD1);
  static const heart = Color(0xFF3F90E0);
  static const glow = Color(0x214A8DD1);
  static const grid = Color(0x0BFFFFFF);
  static const dash = Color(0xFF9CA1A5);

  /// BPM and the zone line under the number.
  static const caption = Color(0xFFC4C8CB);

  /// An unlit zone segment: a veil over the page.
  static const segment = Color(0x17FFFFFF);

  /// A card's veil.
  static const card = Color(0x1AFFFFFF);
  static const label = Color(0xFFC6C8CC);
  static const icon = Color(0xFF9EA2A5);

  /// The verdict pill inside the usual range, and with no range to read.
  static const withinChip = Color(0xFF334C46);
  static const within = Color(0xFF72E2A8);
  static const noneChip = Color(0x14FFFFFF);

  static const shareIcon = Color(0xFF6E6F71);

  /// The card a held tile opens: teal-slate, lighter at the top.
  static const sheetTop = Color(0xFF2E3D43);
  static const sheetBottom = Color(0xFF20282C);
  static const sheetScrim = Color(0xB3000000);
  static const footnote = Color(0xFF626669);

  static const title = TextStyle(
      fontFamily: F.family,
      fontSize: 13,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: 2);
  static const kicker = TextStyle(
      fontFamily: F.family,
      fontSize: 12.5,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.9);
  static const caps = TextStyle(
      fontFamily: F.family,
      fontSize: 10,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.4);
  static const zone = TextStyle(
      fontFamily: F.family,
      fontSize: 13,
      height: 1.2,
      fontWeight: FontWeight.w500,
      letterSpacing: .2);
  static const name = TextStyle(
      fontFamily: F.family,
      fontSize: 10,
      height: 1.5,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.5);
  static const unit = TextStyle(
      fontFamily: F.family,
      fontSize: 15,
      height: 1,
      fontWeight: FontWeight.w600,
      letterSpacing: 0);
  static const percent = TextStyle(
      fontFamily: F.numerals,
      fontFamilyFallback: [F.family],
      fontSize: 24,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: 0);
  static const verdict = TextStyle(
      fontFamily: F.family,
      fontSize: 11,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: .1);
  static const share = TextStyle(
      fontFamily: F.family,
      fontSize: 13,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: 2);
  static const note = TextStyle(
      fontFamily: F.family,
      fontSize: 13,
      height: 1.3,
      fontWeight: FontWeight.w400,
      letterSpacing: 0);
  static const value = TextStyle(
      fontFamily: F.numerals,
      fontFamilyFallback: [F.family],
      fontSize: 34,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: .4,
      fontFeatures: [FontFeature.tabularFigures()]);
}

/// ── THE HEALTH TAB ── its four cards, measured off the reference (1079 px
/// across = 390 dp, 2.77 px to the dp). Each card is HM's veil over HM's page;
/// the strip at a card's foot is a shade of black over the card.
class HT {
  static const radius = 13.0;
  static const padX = 15.5, padTop = 12.0, padBottom = 15.0;

  /// The page, sampled off the reference: slate under the title, darkening
  /// to near-black by the cards, at fixed depths (dp) rather than a share of
  /// the screen, so a tall phone shades exactly as the reference does.
  static const page = [
    Color(0xFF252F35), Color(0xFF172024), Color(0xFF12171C), Color(0xFF101618),
  ];
  static const pageDepths = [0.0, 225.0, 440.0, 620.0];
  static const foot = Color(0xFF101618);

  /// The bright mint of a tick, an arrow and the strip's check box.
  static const mint = Color(0xFF08ECA0);

  /// The strip under the Health Monitor's and Locus Age's columns.
  static const strip = Color(0x4D000000);
  static const stripH = 30.4, stripRadius = 6.0;

  /// The rules between the vitals and the chart's grid.
  static const divider = Color(0x10FFFFFF);
  static const grid = Color(0x1AFFFFFF);

  /// A good pill and a vital's square inside its range; a bad one's wash.
  static const good = Color(0xFF264B42);
  static const bad = DC.hurtChip;

  /// Gaps, top to bottom, in each card (see the measurements in health_tab).
  static const vitalIcon = 22.0, vitalSquare = 19.0, checkBox = 15.0;
  static const check = 12.0;
  static const rSquare = BorderRadius.all(Radius.circular(3));
  static const pillH = 16.6;
  static const chartH = 94.0;
  static const blob = 108.6;

  /// TODAY'S HIGH STRESS, PACE OF AGING.
  static const kicker = TextStyle(
      fontFamily: F.family,
      fontSize: 11.5,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.5);

  /// RESP, SPO₂, RHR …
  static const vital = TextStyle(
      fontFamily: F.family,
      fontSize: 12,
      height: 1.2,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.5);

  /// "5/5 metrics within range".
  static const stripText = TextStyle(
      fontFamily: F.family,
      fontSize: 14.5,
      height: 1.2,
      fontWeight: FontWeight.w600,
      letterSpacing: 0);

  /// "2.6 Years Younger vs. Actual Age".
  static const stripSmall = TextStyle(
      fontFamily: F.family,
      fontSize: 11.5,
      height: 1.2,
      fontWeight: FontWeight.w600,
      letterSpacing: 0);

  /// "vs. typical day".
  static const pill = TextStyle(
      fontFamily: F.family,
      fontSize: 12,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: 0);

  /// 0:24 and 0.8x.
  static const big = TextStyle(
      fontFamily: F.numerals,
      fontFamilyFallback: [F.family],
      fontSize: 23,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: 0,
      fontFeatures: [FontFeature.tabularFigures()]);
  static const pace = TextStyle(
      fontFamily: F.numerals,
      fontFamilyFallback: [F.family],
      fontSize: 20,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: 0);

  /// "hrs" after the stress time.
  static const unit = TextStyle(
      fontFamily: F.family,
      fontSize: 16,
      height: 1,
      fontWeight: FontWeight.w500,
      letterSpacing: 0);

  /// The age in the blob, and LOCUS AGE under it.
  static const blobNum = TextStyle(
      fontFamily: F.numerals,
      fontFamilyFallback: [F.family],
      fontSize: 24,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: 0);
  static const blobLabel = TextStyle(
      fontFamily: F.family,
      fontSize: 8,
      height: 1.2,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.2);
}

/// ── THE JOURNAL ── (`journal_compose.dart`, `select_behaviors_sheet.dart`)
///
/// Measured off the reference screenshots: 921 px across = 393 dp, so 2.34 px
/// to the dp. The journal is always char, so its page and its rows are fixed
/// colours: the page runs from a warm tan at the top through grey into the
/// app's near-black, and every row, button and day pill is a veil of white
/// over it, which is why they warm and cool with the page behind them.
class JC {
  // ── the page ──
  static const pageColors = [
    Color(0xFFCAAD8D), Color(0xFFCAAD8D), Color(0xFFA2917D), Color(0xFF76736C),
    Color(0xFF555D60), Color(0xFF384A56), Color(0xFF293946), Color(0xFF1E2B33),
    Color(0xFF141B21), Color(0xFF111619), Color(0xFF101518),
  ];
  static const pageStops = [
    0.0, .13, .20, .32, .40, .48, .56, .64, .72, .76, 1.0,
  ];
  static const foot = Color(0xFF101518);

  /// A day that is not today: the same page in violet, sampled off the
  /// reference. Eleven stops like [pageColors], so the two cross-fade.
  static const pastPageColors = [
    Color(0xFF442E80), Color(0xFF442E80), Color(0xFF3A2970), Color(0xFF2F2559),
    Color(0xFF2A214C), Color(0xFF1E1C34), Color(0xFF161824), Color(0xFF13181E),
    Color(0xFF111619), Color(0xFF101518), Color(0xFF101518),
  ];
  static const pastPageStops = [
    0.0, .12, .19, .34, .42, .57, .68, .72, .76, .91, 1.0,
  ];

  /// On the violet page: the section label's lilac, and the TODAY button's rim.
  static const pastLabel = Color(0xFFBDBBC9);
  static const pastEdge = Color(0xFF665695);

  /// A logged day's dot: mint with a dark tick.
  static const logged = C.optimal;
  static const onLogged = Color(0xFF000000);
  static const pillCheck = 11.0;
  static const todayW = 64.0;
  static const todayH = 28.0;

  static const ink = Color(0xFFFFFFFF);
  static const label = Color(0xFFBCC1C7);
  static const dim = Color(0x73FFFFFF);
  static const hairline = Color(0x1FFFFFFF);

  /// A row card, and a ✕ / ✓ button on it: each a tenth of white.
  static const card = Color(0x1AFFFFFF);
  static const button = Color(0x1AFFFFFF);
  static const chosen = Color(0xFFFFFFFF);
  static const onChosen = Color(0xFF101518);

  /// The day pills: a veil, a brighter dot, and a white rim on the chosen day.
  static const pill = Color(0x1FFFFFFF);
  static const dot = Color(0x57FFFFFF);
  static const dotLogged = Color(0xE6FFFFFF);

  // ── the SELECT BEHAVIORS sheet ──
  static const sheetColors = [
    Color(0xFF2F3D46), Color(0xFF28353D), Color(0xFF222B32), Color(0xFF1B2228),
    Color(0xFF1A2127),
  ];
  static const sheetStops = [0.0, .30, .53, .66, 1.0];
  static const scrim = Color(0xE6000000);
  static const grab = Color(0xFF576268);
  static const search = Color(0xFF131B1E);
  static const searchEdge = Color(0x0FFFFFFF);
  static const placeholder = Color(0xFF8C8D91);
  static const tabOff = Color(0xFFBEC3C7);
  static const sectionInk = Color(0xFF959AA0);
  static const question = Color(0xFFBDC2C6);
  static const box = Color(0xFF67AEE6);
  static const tickOn = Color(0xFF000000);

  // ── sizes (dp) ──
  static const gutter = 18.0;
  static const header = 60.0;
  static const closeIcon = 36.0;
  static const editIcon = 28.0;
  static const pillW = 49.4;
  static const pillH = 79.0;
  static const pillGap = 14.0;
  static const pillDot = 18.0;
  static const pillRim = 1.5;
  static const rowH = 63.0;
  static const rowGap = 10.0;
  static const rowPad = 14.0;
  static const answer = 36.0;
  static const doneH = 52.0;
  static const doneFoot = 18.0;
  static const listFoot = 25.0;
  static const sheetTop = 16.0;
  static const grabW = 73.4;
  static const grabH = 5.2;
  static const searchH = 51.0;
  static const boxSide = 24.2;
  static const boxRim = 2.0;
  static const tick = 26.0;
  static const tabMin = 96.0;
  static const tabPad = 20.5;
  static const tabLine = 2.0;
  static const pickRowH = 54.4;
  static const rRow = BorderRadius.all(Radius.circular(13));
  static const rAnswer = BorderRadius.all(Radius.circular(7));
  static const rSearch = BorderRadius.all(Radius.circular(13));
  static const rBox = BorderRadius.all(Radius.circular(3));

  // ── type ──
  static const _f = F.family;
  static const _fb = ['Manrope', 'Helvetica Neue', 'Helvetica', 'Arial'];

  /// JOURNAL, SELECT BEHAVIORS, DONE: 13 bold, tracked wide.
  static const title = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 13, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: 1.0);

  /// TODAY.
  static const day = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 12, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: 1.8);
  static const pillDay = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 11.5, height: 1.2,
      fontWeight: FontWeight.w500, letterSpacing: 0);
  static const pillDate = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 15.5, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: 0);

  /// "What's happening today, November 7?"
  static const heading = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 20.5, height: 1.4,
      fontWeight: FontWeight.w600, letterSpacing: 0);

  /// BEHAVIORS, CURRENTLY SELECTED.
  static const sectionText = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 10, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: 1.6);

  /// The question on a row, and a behavior's name on the sheet.
  static const row = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 15, height: 1.25,
      fontWeight: FontWeight.w500, letterSpacing: 0);

  /// The question under a name on the sheet, and a row's small print.
  static const sub = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 14, height: 1.25,
      fontWeight: FontWeight.w500, letterSpacing: 0);
  static const searchText = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 15.5, height: 1.2,
      fontWeight: FontWeight.w400, letterSpacing: 0);
  static const tab = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 11, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: 1.2);
  static const value = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 14, height: 1.2,
      fontWeight: FontWeight.w600, letterSpacing: 0);
}

/// ── HOME: MY JOURNAL card ── measured off the reference ───────────────────
class HJ {
  /// The week's circles: an outlined ring, or filled mint with a dark tick.
  static const ring = Color(0xFF575A5F);
  static const mint = C.optimal;
  static const tick = Color(0xFF000000);
  static const dayDim = Color(0xFF999A9E);
  static const dayToday = Color(0xFFEBECEE);
  static const circle = 23.0;
  static const ringStroke = 1.3;
  static const tickSize = 13.0;
  static const labelGap = 12.0;
  static final label =
      F.caps.copyWith(fontSize: 10, height: 1.2, letterSpacing: 1.4);
}

/// ── WEEKLY PLANS ── Select a Weekly Plan, Plan Details, Behavior Goal, Plan
/// Overview, the weekly results and Home's My Plan card, measured off the
/// user's reference at 1.23 px to the dp (a 480 px wide capture of a 390 pt
/// phone). Colours are sampled; sizes are the measured px divided by 1.23.
class PL {
  PL._();

  // ── the page: slate teal at the top falling to near black ──
  static const pageColors = [
    Color(0xFF26333A), Color(0xFF1E292E), Color(0xFF181E23),
    Color(0xFF13191B), Color(0xFF101617), Color(0xFF0E1313),
  ];
  static const pageStops = [0.0, .2, .4, .6, .8, 1.0];
  static const foot = Color(0xFF0E1313);

  // ── ink ──
  static const ink = Color(0xFFFFFFFF);
  static const lead = Color(0xFFB9C1C5);
  static const body = Color(0xFFCBD3D6);
  static const label = Color(0xFF9CA2A6);
  static const dim = Color(0xFF8D9396);
  static const hairline = Color(0xFF272E32);
  static const onLight = Color(0xFF000000);

  // ── Select a Weekly Plan: a tint per plan, bright corner to dark corner ──
  static const boostHi = Color(0xFF512615);
  static const boostLo = Color(0xFF1D1916);
  static const boostInk = Color(0xFFEE7B45);
  static const feelHi = Color(0xFF213E38);
  static const feelLo = Color(0xFF131A1C);
  static const feelInk = Color(0xFF7BC6AC);
  /// A pale teal-white for the Feel Better title: green is not set in words.
  static const feelTitle = Color(0xFFC9DDD6);
  static const sleepHi = Color(0xFF2F3941);
  static const sleepLo = Color(0xFF151B1E);
  static const sleepInk = Color(0xFF98B2C2);
  static const customCard = Color(0xFF282C2F);

  // ── cards on the details page ──
  static const cardTop = Color(0xFF30363A);
  static const cardFoot = Color(0xFF2B3134);
  static const rowCard = Color(0xFF292D2E);
  static const slot = Color(0xFF3E4243);
  static const chevDim = Color(0xFF626769);
  static const chevBright = Color(0xFFCACED1);
  static const info = Color(0xFF8CB0CA);

  // ── the legend, and the 30-day average's tiers ──
  static const poor = Color(0xFFF5B043);
  static const sufficient = Color(0xFF8D9396);
  static const optimal = C.optimal;
  static const avgPoor = Color(0xFFF5B043);
  static const avgSufficient = Color(0xFFB4B9BC);
  static const avgOptimal = Color(0xFFFFFFFF);

  // ── Behavior Goal ──
  static const behTop = Color(0xFF1F2628);
  static const behFoot = Color(0xFF262C31);
  static const avoid = Color(0xFFFFA822);
  static const doIt = Color(0xFF67AEE6);
  static const dayChip = Color(0xFF383D3D);
  static const onAccent = Color(0xFF14181A);
  static const harmChip = Color(0xFF463D2C);
  static const harmInk = Color(0xFFEBBC70);
  static const helpChip = Color(0xFF19433A);
  static const helpInk = Color(0xFFD3DDD9);
  static const addBox = Color(0xFF2B3031);
  static const footnote = Color(0xFF949899);

  // ── Plan Overview ──
  static const curTop = Color(0xFF353D41);
  static const curFoot = Color(0xFF30373B);
  static const goalTop = Color(0xFF1F2628);
  static const goalFoot = Color(0xFF1D1F20);
  static const track = Color(0xFF30363A);
  static const column = Color(0xFF35393C);
  static const barPast = Color(0xFF4D626F);
  static const barToday = Color(0xFF7FA8C0);
  static const barLabel = Color(0xFF7FA3BA);
  static const grid = Color(0xFF2A2F2F);
  static const goalLine = Color(0xFFFFFFFF);
  static const goalTag = Color(0xFFFFFFFF);
  static const cellRing = Color(0xFF575B5E);
  static const cellMiss = Color(0xFF8A9094);
  static const cellToday = Color(0xFFFFFFFF);
  static const cellHitFill = Color(0xFF6D8FA3);
  static const ringTrack = Color(0xFF454B50);
  static const ringDone = C.optimal;

  // ── Home: My Plan ──
  static const homeCardTop = Color(0xFF30363A);
  static const homeCardFoot = Color(0xFF2A2E31);
  static const homeButton = Color(0xFF404448);
  static const homeBar = Color(0xFF464C51);
  static const artDisc = Color(0xFF3D4447);
  static const artTrack = Color(0xFF3F464A);
  static const emptyTop = Color(0xFF343C40);
  static const emptyFoot = Color(0xFF2E3539);
  static const link = DC.linkBlue;

  // ── the results gauge ──
  static const gaugeDone = Color(0xFF1AE6A6);
  static const gaugeRest = Color(0xFF8D9396);

  // ── sizes (dp) ──
  static const gutter = 16.0;
  static const gutterDetails = 20.0;
  static const barH = 51.0;
  static const rCard = BorderRadius.all(Radius.circular(11));
  static const rSlot = BorderRadius.all(Radius.circular(8));
  static const rChip = BorderRadius.all(Radius.circular(6));
  static const buttonH = 49.0;
  static const ringSize = 36.0;
  static const ringStroke = 2.6;
  static const cell = 32.0;
  static const footerSpace = 112.0;
  static const keyW = 11.0;
  static const choiceIcon = 26.0;
  static const cardPad = 16.0;
  static const rowH = 55.0;
  static const slotH = 39.0;
  static const stepSize = 36.0;
  static const planCardH = 58.0;
  static const barThick = 4.0;
  static const colInset = 7.0;
  static const colW = 31.0;
  static const chartH = 150.0;
  static const goalTagH = 20.0;
  static const goalTagW = 46.0;
  static const barW = 15.0;
  static const metricCell = 26.0;
  static const dayCell = 34.0;
  static const addH = 54.0;
  static const impactKeyW = 34.0;
  static const impactKeyH = 17.0;
  static const dayChipH = 32.0;
  static const boxSide = 30.0;
  static const toggleW = 58.0;
  static const toggleH = 30.0;
  static const gaugeSize = 290.0;
  static const gaugeTick = 3.2;
  static const artW = 104.0;
  static const artH = 96.0;
  static const artBig = 48.0;
  static const artSmall = 29.0;
  static const artMid = 39.0;
  static const homeButtonH = 39.0;
  static const navOff = Color(0xFF4A5155);
  static const barLabelToday = Color(0xFFA9C7DA);
  static const chevW = 31.0;
  static const chevH = 16.0;
  static const rowValue = Color(0xFFB8BDBF);
  static const labelOnCard = Color(0xFFB0B5B8);

  // ── more colours: buttons, rings, legend ──
  static const outlineFill = Color(0xFF151A1C);
  static const outlineEdge = Color(0xFF3A4044);
  static const ringInk = Color(0xFFD2D6DA);
  static const cellMissFill = Color(0xFF2D3132);

  // ── type ──
  static const _f = F.family;
  static const _fb = ['Manrope', 'Helvetica Neue', 'Helvetica', 'Arial'];
  static const _n = F.numerals;
  static const _nb = [
    F.family, 'Manrope', 'Helvetica Neue', 'Helvetica', 'Arial',
  ];

  /// A page's own title: "Select a Weekly Plan", "Sleep Deeper".
  static const title = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 22, height: 1.25,
      fontWeight: FontWeight.w500, letterSpacing: -.3);

  /// The line under it, and the card words on Select a Weekly Plan.
  static const lede = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 15, height: 1.34,
      fontWeight: FontWeight.w400, letterSpacing: 0);
  static const cardName = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 14.5, height: 1.3,
      fontWeight: FontWeight.w500, letterSpacing: 0);
  static const cardText = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 12.5, height: 1.4,
      fontWeight: FontWeight.w400, letterSpacing: 0);

  /// CHOOSE A PLAN, CUSTOM, "30-DAY AVG.", RECOMMENDED BEHAVIORS.
  static const kicker = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 9.5, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: 1.3);

  /// Metrics (2), My Progress: a section's head.
  static const head = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 20, height: 1.25,
      fontWeight: FontWeight.w500, letterSpacing: -.2);

  /// The caption under a chart.
  static const caption = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 11, height: 1.65,
      fontWeight: FontWeight.w400, letterSpacing: 0);

  /// The impact chip's words.
  static const chip = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 10, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: 0);

  /// 11% in "11% ACCOMPLISHED".
  static const progressFigure = TextStyle(
      fontFamily: _n, fontFamilyFallback: _nb, fontSize: 17, height: 1.1,
      fontWeight: FontWeight.w700, letterSpacing: 0);

  /// Poor, Sufficient, Optimal.
  static const legend = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 11, height: 1.2,
      fontWeight: FontWeight.w400, letterSpacing: 0);

  /// EDIT, SLEEP CONSISTENCY, LATE MEAL: tracked caps on a card.
  static const caps = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 11, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: 1.4);
  static const capsSmall = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 10, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: 1.3);

  /// START PLAN, CONTINUE PLAN: the button's caps.
  static const button = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 12.5, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: 1.6);

  /// The number on a metric card: 75 and 80.
  static const figure = TextStyle(
      fontFamily: _n, fontFamilyFallback: _nb, fontSize: 24, height: 1,
      fontWeight: FontWeight.w700, letterSpacing: 0,
      fontFeatures: [FontFeature.tabularFigures()]);
  static const figureUnit = TextStyle(
      fontFamily: _n, fontFamilyFallback: _nb, fontSize: 14, height: 1,
      fontWeight: FontWeight.w700, letterSpacing: 0);

  /// A goal on Home and on the results screen.
  static const goal = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 14.5, height: 1.25,
      fontWeight: FontWeight.w500, letterSpacing: 0);

  /// 1/3 in a ring, and a bar's value.
  static const ringText = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 10, height: 1,
      fontWeight: FontWeight.w600, letterSpacing: 0);

  /// The weekday names over a chart (Mon…) and over the dots (MON…).
  static const weekday = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 10, height: 1.2,
      fontWeight: FontWeight.w500, letterSpacing: 0);
  static const weekdayCaps = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 10, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: 1.1);

  /// The value above a bar.
  static const barValue = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 11.5, height: 1,
      fontWeight: FontWeight.w700, letterSpacing: 0);

  /// The weekly gauge's figure.
  static const gaugeFigure = TextStyle(
      fontFamily: _n, fontFamilyFallback: _nb, fontSize: 68, height: 1,
      fontWeight: FontWeight.w700, letterSpacing: 0);
  static const gaugePct = TextStyle(
      fontFamily: _n, fontFamilyFallback: _nb, fontSize: 28, height: 1,
      fontWeight: FontWeight.w700, letterSpacing: 0);
}

/// One material of the Levels badges: its metal, strip, ring and stars, lit
/// and locked. Colours only; the shapes are in ui2/profile/level_badge.dart.
class LVTone {
  const LVTone({
    required this.body,
    required this.strip,
    required this.sheen,
    required this.outline,
    required this.flapLift,
    required this.locked,
    required this.ring,
    required this.arcFrom,
    required this.arcTo,
    required this.star,
    required this.starLocked,
    this.ringFaint,
    this.gem,
  });

  /// The strap's metal at [LV.bodyStops], top to foot.
  final List<Color> body;

  /// The strip across the foot, and how bright the glint over it is.
  final Color strip;
  final double sheen;

  /// The edge round the number.
  final Color outline;

  /// How far the side flaps are lifted toward white.
  final double flapLift;

  /// A locked tile: top, upper third, foot.
  final List<Color> locked;

  /// The ring, dim; the lit arc along its foot from [arcFrom] (at the ends)
  /// to [arcTo] (at the bottom); the star lit and locked.
  final Color ring, arcFrom, arcTo, star, starLocked;

  /// The faint outer ring of diamond.
  final Color? ringFaint;

  /// Diamond only: the gem, light to deep.
  final List<Color>? gem;
}

/// ── LEVELS ── the Levels page and its badges, measured off the reference ──
class LV {
  LV._();

  // ── ground ──
  static const hero = Color(0xFF1A2127);
  static const grid = Color(0xFF111619);
  static const ink = Color(0xFFFFFFFF);
  static const matInk = Color(0xFF5B5C60);
  static const heroMat = Color(0xFF61666C);
  static const recInk = Color(0xFF888C8F);
  static const lockedInk = Color(0xFF5B5C60);
  static const track = Color(0xFF31393C);
  static const fill = Color(0xFFFFFFFF);
  static const helpInk = Color(0xFF60656B);
  static const glyph = Color(0xFFC5C9CC);
  static const shade = Color(0x26000000);
  static const engrave = Color(0x40000000);
  static const glint = Color(0xFFFFFFFF);
  static const sheetInk = Color(0xFFB9C1C5);
  static const toNextInk = Color(0xFF9AA0A4);

  // ── the strap, in tenths of its height ──
  /// Where [LVTone.body]'s colours sit down the strap.
  static const bodyStops = [0.0, .26, .5, .74, .92, 1.0];

  // ── sizes (dp) ──
  static const barH = 66.0;
  static const barLeft = 22.0;
  static const titleLeft = 78.6;
  static const helpSize = 28.0;
  static const helpRight = 14.5;
  static const helpStroke = 1.7;
  static const heroBadge = 110.8;
  static const heroTop = 3.4;
  static const heroGapTop = 32.8;
  static const heroGapMid = 8.4;
  static const heroGapBar = 16.4;
  static const heroFoot = 19.0;
  static const toNextGap = 3.0;
  static const progressInset = 55.0;
  static const progressGap = 15.6;
  static const progressBadge = 24.4;
  static const glyphBadge = 14.2;
  static const progressEnd = 14.6;
  static const trackH = 9.5;
  static const fillH = 4.7;
  static const fillInset = 2.4;
  static const gridBadge = 51.8;
  static const gridTop = 9.6;
  static const gridGap = 8.0;
  static const gridRow = 20.0;
  static const gridFoot = 20.0;
  static const cellGapA = 2.4;
  static const cellGapB = 5.3;

  /// The badge's own square, as a multiple of the strap's height: wide enough
  /// for the outermost ring of diamond.
  static const box = 1.92;

  // ── the badge, in units of the strap's height ──
  static const strapW = .627;
  static const bodyW = .566;
  static const lockInk = Color(0xFFFFFFFF);

  // ── type ──
  static const _f = F.family;
  static const _fb = ['Manrope', 'Helvetica Neue', 'Helvetica', 'Arial'];
  static const _n = F.numerals;
  static const _nb = [F.family, 'Manrope', 'Helvetica Neue', 'Helvetica', 'Arial'];

  static const title = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 14, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: .8);
  static const help = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 15, height: 1,
      fontWeight: FontWeight.w700, letterSpacing: 0);
  static const heroMatStyle = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 14.5, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: 1.3);
  static const heroLevelStyle = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 19.5, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: 2.3);
  static const cellMat = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 11, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: .8);
  static const cellLevel = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 14.5, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: .7);
  static const cellRec = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 13.5, height: 1.2,
      fontWeight: FontWeight.w500, letterSpacing: .25);
  static const toNext = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 14, height: 1.2,
      fontWeight: FontWeight.w400, letterSpacing: .3);
  static const sheetBody = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 15, height: 1.4,
      fontWeight: FontWeight.w400, letterSpacing: 0);

  /// The numeral on a badge: [size] is the font size, [paint] the edge when
  /// the numeral is drawn as an outline.
  static TextStyle numeral(double size, {Color? color, Paint? paint}) =>
      TextStyle(
        fontFamily: _n,
        fontFamilyFallback: _nb,
        fontSize: size,
        height: 1,
        fontWeight: FontWeight.w700,
        letterSpacing: 0,
        color: paint == null ? color : null,
        foreground: paint,
      );

  // ── the ten materials, in the order they are climbed ──
  static const tones = <LVTone>[
    // carbon
    LVTone(
      body: [Color(0xFF2A2A2A), Color(0xFF3A3A38), Color(0xFF333332),
        Color(0xFF242424), Color(0xFF2F2F2D), Color(0xFF2F2F2F)],
      strip: Color(0xFF232323), sheen: .10, outline: Color(0xFF161616),
      flapLift: .16,
      locked: [Color(0xFF1B1E20), Color(0xFF202427), Color(0xFF181B1D)],
      ring: Color(0xFF2A2F32), arcFrom: Color(0xFF8A9094),
      arcTo: Color(0xFF5E6468), star: Color(0xFF8A9094),
      starLocked: Color(0xFF2A2F32),
    ),
    // iron
    LVTone(
      body: [Color(0xFF323433), Color(0xFF3D3F41), Color(0xFF393E41),
        Color(0xFF383D41), Color(0xFF404447), Color(0xFF404447)],
      strip: Color(0xFF777777), sheen: .35, outline: Color(0xFF25282A),
      flapLift: .5,
      locked: [Color(0xFF1B2023), Color(0xFF1F2427), Color(0xFF191E21)],
      ring: Color(0xFF2A2F32), arcFrom: Color(0xFF8A9094),
      arcTo: Color(0xFF5E6468), star: Color(0xFF8A9094),
      starLocked: Color(0xFF2A2F32),
    ),
    // steel
    LVTone(
      body: [Color(0xFF353535), Color(0xFF454545), Color(0xFF504C4D),
        Color(0xFF54504F), Color(0xFF605655), Color(0xFF605655)],
      strip: Color(0xFF777777), sheen: .35, outline: Color(0xFF2A2828),
      flapLift: .5,
      locked: [Color(0xFF1E2020), Color(0xFF232526), Color(0xFF1B1D1D)],
      ring: Color(0xFF2A2F32), arcFrom: Color(0xFF8A9094),
      arcTo: Color(0xFF5E6468), star: Color(0xFF8A9094),
      starLocked: Color(0xFF2A2F32),
    ),
    // gunmetal
    LVTone(
      body: [Color(0xFF3D3E40), Color(0xFF525252), Color(0xFF5E5A5B),
        Color(0xFF625E5F), Color(0xFF6D6563), Color(0xFF6D6563)],
      strip: Color(0xFF7C7C7C), sheen: .35, outline: Color(0xFF353334),
      flapLift: .45,
      locked: [Color(0xFF212324), Color(0xFF272A2B), Color(0xFF1D1F20)],
      ring: Color(0xFF2A2F32), arcFrom: Color(0xFF8A9094),
      arcTo: Color(0xFF5E6468), star: Color(0xFF8A9094),
      starLocked: Color(0xFF2A2F32),
    ),
    // titanium
    LVTone(
      body: [Color(0xFF535353), Color(0xFF656565), Color(0xFF686465),
        Color(0xFF6A6667), Color(0xFF706464), Color(0xFF706464)],
      strip: Color(0xFF858585), sheen: .38, outline: Color(0xFF3E3C3C),
      flapLift: .4,
      locked: [Color(0xFF26292A), Color(0xFF2D3031), Color(0xFF222526)],
      ring: Color(0xFF2A2F32), arcFrom: Color(0xFF8A9094),
      arcTo: Color(0xFF5E6468), star: Color(0xFF8A9094),
      starLocked: Color(0xFF2A2F32),
    ),
    // bronze
    LVTone(
      body: [Color(0xFFA47552), Color(0xFFEEB580), Color(0xFFD39468),
        Color(0xFFA36943), Color(0xFF8F5432), Color(0xFF8C502E)],
      strip: Color(0xFFC78354), sheen: .62, outline: Color(0xFFC0916C),
      flapLift: .04,
      locked: [Color(0xFF382F26), Color(0xFF3E372D), Color(0xFF34271F)],
      ring: Color(0xFF3E3935), arcFrom: Color(0xFFCB885D),
      arcTo: Color(0xFFAE6942), star: Color(0xFFE6BA95),
      starLocked: Color(0xFF3B3833),
    ),
    // silver
    LVTone(
      body: [Color(0xFF8E979D), Color(0xFFDDE2E5), Color(0xFFB5BCC1),
        Color(0xFF8D969C), Color(0xFF737C82), Color(0xFF6F787E)],
      strip: Color(0xFFA9B1B6), sheen: .62, outline: Color(0xFF9AA3A9),
      flapLift: .06,
      locked: [Color(0xFF2A2E31), Color(0xFF2C3033), Color(0xFF3C4043)],
      ring: Color(0xFF2F3336), arcFrom: Color(0xFFC9CFD3),
      arcTo: Color(0xFF8E979D), star: Color(0xFFDDE2E6),
      starLocked: Color(0xFF2C3134),
    ),
    // gold
    LVTone(
      body: [Color(0xFF9A7424), Color(0xFFF2D27A), Color(0xFFD6AE48),
        Color(0xFFA67C28), Color(0xFF86601C), Color(0xFF7F5A18)],
      strip: Color(0xFFC49A3A), sheen: .6, outline: Color(0xFFB8903A),
      flapLift: .05,
      locked: [Color(0xFF332C19), Color(0xFF3B3623), Color(0xFF332C19)],
      ring: Color(0xFF383320), arcFrom: Color(0xFFF0CB6E),
      arcTo: Color(0xFFB98A2E), star: Color(0xFFF2D27A),
      starLocked: Color(0xFF393627),
    ),
    // platinum
    LVTone(
      body: [Color(0xFF7F8E9A), Color(0xFFE6F0F7), Color(0xFFB9C8D3),
        Color(0xFF8FA1AE), Color(0xFF6F808D), Color(0xFF687987)],
      strip: Color(0xFFA2B3BF), sheen: .62, outline: Color(0xFF8FA0AC),
      flapLift: .06,
      locked: [Color(0xFF3B3D3C), Color(0xFF3E4243), Color(0xFF38383A)],
      ring: Color(0xFF3D4142), arcFrom: Color(0xFFE4EAEE),
      arcTo: Color(0xFF9AA3A8), star: Color(0xFFE6ECF0),
      starLocked: Color(0xFF3A3F42),
    ),
    // diamond
    LVTone(
      body: [Color(0xFF2E8CA8), Color(0xFFBDEFF8), Color(0xFF7FD2E6),
        Color(0xFF4FB0CC), Color(0xFF2E8CA8), Color(0xFF287E98)],
      strip: Color(0xFF4FB0CC), sheen: .5, outline: Color(0xFF2E8CA8),
      flapLift: .05,
      locked: [Color(0xFF2C4047), Color(0xFF2C4047), Color(0xFF2C4047)],
      ring: Color(0xFF2D4047), arcFrom: Color(0xFFA7E7F3),
      arcTo: Color(0xFF4FB0CC), star: Color(0xFFBDEFF8),
      starLocked: Color(0xFF3B5560), ringFaint: Color(0xFF26343A),
      gem: [Color(0xFFD5F6FB), Color(0xFF8BDCEC), Color(0xFF4FB0CC),
        Color(0xFF2E8CA8)],
    ),
  ];
}

/// ── PROFILE ── the profile page, Edit profile, the gender and photo sheets
/// and the saved screen, measured off their references (about 2.95 px to the
/// dp at a 412 wide phone). The ground, bar and cards of Data Highlights
/// underneath are [PH] and [DC].
class PF {
  PF._();

  // ── ground ──
  static const page = Color(0xFF14191D);
  static const washFoot = Color(0x00000000);
  /// The wash behind the top of the profile with no photo to blur: neutral
  /// slate, lightest at the top.
  static const slateTop = Color(0xFF50565A);
  static const slateMid = Color(0xFF292F33);
  /// What darkens a blurred photo, top and foot, so any picture sits as the
  /// reference's does: dim and soft.
  static const washShadeTop = Color(0x66101417);
  static const washShadeFoot = Color(0xE614191D);
  static const washHeight = 440.0;
  static const washBlur = 38.0;
  /// Edit profile's page: slate at the top, going to near black.
  static const editTop = Color(0xFF283339);
  static const editMid = Color(0xFF171F22);
  static const editFoot = Color(0xFF12171A);
  static const editMidAt = .24;

  // ── the profile page (dp) ──
  static const photo = 118.0;
  /// Someone else's picture on their member page.
  static const memberPhoto = 98.0;
  static const levelRowH = 102.0;
  static const levelRowBadge = 70.0;
  static const toPhoto = 30.0;
  static const photoToName = 20.0;
  static const nameToSub = 3.0;
  static const editW = 105.0;
  static const editH = 47.0;
  static const editRadius = 14.0;
  static const editGap = 12.0;
  static const toSince = 19.0;
  static const sinceH = 43.0;
  static const sinceRadius = 14.0;
  static const sincePadX = 15.0;
  static const sinceMark = 20.0;
  static const toCards = 21.0;
  static const cardH = 182.0;
  static const cardGap = 14.0;
  static const cardRadius = 19.0;
  static const rowH = 66.0;
  static const cardPadX = 19.0;
  static const chevronRight = 16.0;
  static const chevronTop = 16.0;
  static const artTop = 32.0;
  static const artBox = 70.0;
  static const badge = 45.0;
  static const orb = 68.0;
  static const artToTitle = 27.0;
  static const titleToSub = 1.0;
  static const toHeading = 28.0;
  static const bulb = 24.0;
  static const bulbToTitle = 16.0;
  static const flame = 20.0;

  static const cardTop = Color(0xFF2E3235);
  static const cardFoot = Color(0xFF2A2F32);
  static const edit = Color(0x24FFFFFF);
  static const since = Color(0x59000000);
  static const sinceRing = Color(0xFFFFFFFF);
  static const soft = Color(0xFFB8BBBE);
  static const chevron = Color(0xFF8B8E91);
  static const memoryA = Color(0xFF2A2A46);
  static const memoryB = Color(0xFF263346);
  static const memoryC = Color(0xFF223A46);
  static const avatarA = Color(0xFF4DB8EA);
  static const avatarB = Color(0xFF6DF1CF);
  static const avatarInk = Color(0xFF0B0F12);
  static const bulbA = Color(0xFF8E7BFA);
  static const bulbB = Color(0xFF5FAAFF);
  static const spark = Color(0xFF6C9DFF);

  // ── Edit profile ──
  static const gutter = 20.0;
  static const inset = 24.0;
  static const barTitleTop = 46.0;
  static const editPhoto = 118.0;
  static const penW = 50.0;
  static const penRadius = 15.0;
  static const penHalo = 3.0;
  static const penOutX = 25.0;
  static const penOutY = 2.0;
  static const penFill = Color(0xFF31393C);
  static const penHaloInk = Color(0xFF1A2127);
  static const toName = 24.0;
  static const toFirst = 38.5;
  static const labelToField = 10.0;
  static const editToPhoto = 35.0;
  static const fieldH = 52.0;
  static const bodyFieldH = 65.0;
  static const fieldGap = 28.5;
  static const fieldPad = 19.0;
  static const fieldBorder = .75;
  static const fieldFill = Color(0xFF0A0D10);
  static const fieldEdge = Color(0xFF222627);
  static const label = Color(0xFFA9ADB0);
  static const unit = Color(0xFFB8B9BB);
  static const segH = 43.0;
  static const segPad = 4.5;
  static const segFill = Color(0xFF0C1013);
  static const segEdge = Color(0xFF0A0B0D);
  static const segOn = Color(0xFF27282A);
  static const segOff = Color(0xFF9C9FA3);
  static const bodyGap = 20.0;
  static const toSave = 38.0;
  static const saveH = 54.0;
  static const saveOff = Color(0xFF282D30);
  static const saveOffInk = Color(0xFF54585B);
  static const toEnd = 36.0;

  // ── sheets (the shared ones live in SH) ──
  static const hintH = 50.0;
  static const hintRadius = 12.0;
  static const hintFill = Color(0xFF232B30);
  static const hintInk = Color(0xFFB8BCC0);
  static const cropRatio = .64;
  static const cropMax = 300.0;
  static const cropOut = 768.0;
  static const cropZoom = 5.0;
  static const toCrop = 28.0;
  static const toHint = 24.0;
  static const toActions = 20.0;
  static const removeInk = Color(0xFFB8BBBE);

  // ── saved screen ──
  static const savedRing = 100.0;
  static const savedStroke = 3.5;
  static const savedMark = 38.0;
  static const savedToTitle = 26.0;
  static const savedGap = 8.0;
  static const savedSub = Color(0xFF9A9A9A);
  static const savedGround = Color(0xFF000000);

  // ── type ──
  static const _f = F.family;
  static const _fb = ['Manrope', 'Helvetica Neue', 'Helvetica', 'Arial'];

  static const initials = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 34, height: 1,
      fontWeight: FontWeight.w700, letterSpacing: 0);
  static const name = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 26, height: 1.15,
      fontWeight: FontWeight.w500, letterSpacing: -.2);
  static const sub = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 15, height: 1.2,
      fontWeight: FontWeight.w500, letterSpacing: 0);
  static final orbNum = F.n24.copyWith(fontSize: 19, fontWeight: FontWeight.w700);
  static const editBtn = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 11.5, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: 1.5);
  static const sinceText = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 13, height: 1.2,
      fontWeight: FontWeight.w500, letterSpacing: 0);
  static const cardTitle = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 12.5, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: 1.8);
  static const cardSub = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 13.5, height: 1.2,
      fontWeight: FontWeight.w500, letterSpacing: 0);
  static const streakValue = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 15.5, height: 1.2,
      fontWeight: FontWeight.w500, letterSpacing: 0);
  static const bar = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 13, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: 1.6);
  static const fieldLabel = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 12.5, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: 1.6);
  static const fieldText = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 16, height: 1.25,
      fontWeight: FontWeight.w500, letterSpacing: 0);
  static const segText = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 13.5, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: .2);
  static const hint = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 14, height: 1.25,
      fontWeight: FontWeight.w500, letterSpacing: 0);
  static const saved = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 15, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: 2.2);
  static const savedLine = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 16, height: 1.25,
      fontWeight: FontWeight.w500, letterSpacing: 0);
}

/// ── SPACING ── 4pt base ───────────────────────────────────────────────────
class S {
  /// Half a step: the 2 pt optical nudge (a text baseline against an icon).
  static const half = 2.0;
  /// One device-independent pixel: a rim or hairline's width.
  static const hair = 1.0;
  static const x1 = 4.0;
  static const x2 = 8.0;
  static const x3 = 12.0;
  static const x4 = 16.0;
  static const x5 = 20.0;
  static const x6 = 24.0;
  static const x8 = 32.0;
  static const x10 = 40.0;
  static const x12 = 48.0;
  static const x16 = 64.0;

  /// The minimum comfortable target, enforced inside `Pressable`. Apple HIG
  /// and WCAG 2.5.5 both land here.
  static const tap = 44.0;

  /// Screen side padding, one value for every screen.
  static const gutter = 20.0;

  /// The floating tab bar's height.
  static const navBar = 64.0;

  /// The widest it gets, on a tablet or an unfolded foldable.
  static const navBarMax = 480.0;

  /// Bottom padding for a tab's scroll view so its last row clears the
  /// floating bar: the bar, its gap above the safe area, and air above it.
  /// A function, not a constant — the safe area is the phone's.
  static double navClear(BuildContext c) =>
      MediaQuery.paddingOf(c).bottom + x4 + navBar + x4;
}

/// ── RADII ─────────────────────────────────────────────────────────────────
///
/// The corner scale (DESIGN.md §5): every `Surface` card is [xl] (14), hero tiles and
/// sheet tops [xxl], inner blocks and buttons [md]/[sm]; chips, toggles and
/// the floating nav stay a [pill].
class R {
  static const sm = 6.0;
  static const md = 8.0;
  static const lg = 12.0;
  static const xl = 14.0;
  static const xxl = 18.0;
  static const pill = 999.0;

  /// A `Surface` card's corner: 3 % of the screen's width, as the reference
  /// draws every card (28 px on a 921 px screen, 32 on 1080), 12 on a phone.
  static const card = 12.0;
  static const rCard = BorderRadius.all(Radius.circular(card));

  /// Every sheet's top corners (the Set your gender reference).
  static const sheet = 30.0;
  static const rSheetTop = BorderRadius.vertical(top: Radius.circular(sheet));

  static const rSm = BorderRadius.all(Radius.circular(sm));
  static const rMd = BorderRadius.all(Radius.circular(md));
  static const rLg = BorderRadius.all(Radius.circular(lg));
  static const rXl = BorderRadius.all(Radius.circular(xl));
  static const rXxl = BorderRadius.all(Radius.circular(xxl));
  static const rPill = BorderRadius.all(Radius.circular(pill));

  /// Every full-size button: a rounded rectangle, not a pill (the reference's
  /// Save button, 2026-12-03). The radius is about 0.3 of a 56 tall button.
  static const button = 17.0;
  static const rButton = BorderRadius.all(Radius.circular(button));

  /// The camera sheet's top corners: much rounder than [xxl], because the
  /// picture fills the sheet edge to edge and shows the curve.
  static const camSheet = 44.0;
  static const rCamSheet = BorderRadius.vertical(top: Radius.circular(camSheet));
}

/// ── ICON SIZES ── five steps; every `Icon(size:)` in lib/ui2 uses one ────
class I {
  static const sm = 16.0;
  static const md = 20.0;
  static const lg = 24.0;
  static const xl = 32.0;
  static const hero = 48.0;
}

/// ── EFFECTS ── the numbers behind Glass and the one AuroraTile ─────────────
class Fx {
  /// Glass blur radius (both axes), under a [P.glass] tint.
  static const glassBlur = 24.0;

  /// The AuroraTile grain (assets/images/grain.png), tiled, at this opacity.
  static const grainOpacity = .04;
  static const grainAsset = 'assets/images/grain.png';

}

/// ── PERFORMANCE ── escape hatches ─────────────────────────────────
class Perf {
  /// When true every `Glass` renders solid, with no BackdropFilter. Wired to
  /// nothing yet: it is the switch to throw if Android jank shows up.
  static const lowGlass = false;
}

/// ── MOTION ── one gate, no exceptions ─────────────────────────────────────
///
/// The audit found zero reduced-motion support and 13 infinite `.repeat()`
/// loops. Both are structural problems, so both get structural answers: these
/// are the only durations in the system, and `test/ui2_tokens_test.dart`
/// forbids `.repeat(` in lib/ui2 outright. Ambient motion that genuinely needs
/// to loop takes its phase from a caller-owned value (see `BreathRing.t`), so
/// the screen owns the ticker and the same gate stops it.
class Motion {
  /// True when the platform is NOT asking for reduced motion.
  static bool enabled(BuildContext c) =>
      MediaQuery.maybeDisableAnimationsOf(c) != true;

  static const fast = Duration(milliseconds: 120);
  static const base = Duration(milliseconds: 180);
  static const slow = Duration(milliseconds: 280);

  /// One-time hero draw-ins only — a ring filling, the scallop arriving.
  /// Never on layout, never looped.
  static const hero = Duration(milliseconds: 420);

  /// A figure rolling to its new value ([RollingNumber]), and how long the
  /// result then stays before the sheet that showed it closes.
  static const roll = Duration(milliseconds: 1100);

  /// One writing of the Locus mark ([LocusMark]): the pen's run and a hold,
  /// and when it loops, the ink lifting back off.
  static const logo = Duration(milliseconds: 2400);

  /// One pass of the three dots while the coach is thinking (the coach thinking dots).
  static const typing = Duration(milliseconds: 1200);

  /// One sweep of light round the coach button's rim while it analyses.
  static const sweep = Duration(milliseconds: 1800);

  /// One lap of the coach pill's light round its edge.
  static const lap = Duration(milliseconds: 1500);

  /// One band of light across Home's loading blocks ([HomeSkeleton]).
  static const skeleton = Duration(milliseconds: 1200);

  /// How long one page of the year in review stands before it turns: a
  /// reading time, not an animation, so reduced motion leaves it alone.
  static const story = Duration(seconds: 7);

  /// The least time "Analyzing…" shows on an opened review, even when the
  /// answer is already kept: long enough to be read as the coach working.
  static const analyzeMin = Duration(milliseconds: 2600);
  static const linger = Duration(milliseconds: 1300);

  /// White filling the word LOCUS on the pull to refresh ([WordmarkFill]).
  static const write = Duration(milliseconds: 1500);

  /// The longest the pull to refresh holds the page open for the work itself,
  /// so the word always goes back up ([LocusPullRefresh]).
  static const refreshCap = Duration(seconds: 8);

  /// The least time between two haptic ticks of a rolling figure, so a long
  /// roll reads as a smooth run of taps and not a buzz.
  static const tickGap = Duration(milliseconds: 80);

  /// One pass of the Health Connect setup animation ([HcSetupMotion]).
  static const setupLoop = Duration(milliseconds: 7000);

  /// The session clock. A live workout counts REAL seconds, so this is the one
  /// duration that must NOT pass through [motion] — reduced motion silences
  /// animation, it does not stop time. It lives here because theme.dart is the
  /// only file allowed to write a `Duration(…)`, and a screen inventing its own
  /// tick is how thirteen ungated tickers happened last time.
  static const tick = Duration(seconds: 1);

  /// One full breath cycle for the paced-breathing ring — 5 s in, 5 s out is
  /// the pace the breathing session already uses. The PHASE is still owned by
  /// the screen (see `BreathRing.t`); this is only how long a cycle lasts, and
  /// the screen must not start it at all when [enabled] is false.
  static const breath = Duration(seconds: 5);

  /// One pulse of the ECG capture screen's contact rings. Phase is owned by
  /// the screen (like [breath]); nothing runs when [enabled] is false.
  static const ecgPulse = Duration(seconds: 2);

  /// How long a Copy button reads Copied before it turns back.
  static const copied = Duration(seconds: 2);

  /// The ECG live-preview repaint cadence: incoming packets only mark the
  /// ring dirty, and the screen's clock repaints at most this often.
  static const ecgPreviewTick = Duration(milliseconds: 100);
}

/// The two curves. [emphasized] overshoots, so it is for SCALE only — on a
/// layout property the overshoot would push its neighbours around.
class Ease {
  static const standard = Curves.easeOutCubic;
  static const emphasized = Curves.easeOutBack;
}

/// Collapse [d] to zero when the user has asked for reduced motion. Every
/// `AnimatedFoo`, `AnimationController` and implicit transition in lib/ui2
/// takes its duration from here.
Duration motion(BuildContext c, Duration d) =>
    Motion.enabled(c) ? d : Duration.zero;

/// The animated-progress form: returns `1` (finished) instead of `t` when
/// motion is off, so a chart that draws itself in still ends up fully drawn.
double animate(BuildContext c, double t) => Motion.enabled(c) ? t : 1;

/// The motion gate for `showModalBottomSheet`, which takes an [AnimationStyle]
/// rather than reading [ThemeData.pageTransitionsTheme] like a route does.
/// Null keeps the platform default; [AnimationStyle.noAnimation] cuts straight
/// to the open sheet.
AnimationStyle? sheetMotion(BuildContext c) =>
    Motion.enabled(c) ? null : AnimationStyle.noAnimation;

/// True once the user's text scale has passed the point where a card's header
/// can no longer be one line. The number is not a device class — it is where
/// `label · value · unit` stops fitting a phone's width — and it is shared so
/// that every card that has to restack does it at the same moment.
bool bigText(BuildContext c) => MediaQuery.textScalerOf(c).scale(1) > 1.3;

/// Reduced motion has to reach the NAVIGATOR, not only the widgets inside it.
/// `TransitionRoute` builds its controller straight from `transitionDuration`
/// and never asks whether animations are disabled, so before this every push
/// slid at full duration for exactly the people who turned the setting on —
/// and a full-screen slide is the most nauseogenic thing the app does.
///
/// Sheets and dialogs do not consult a theme at all; those pass
/// `AnimationStyle.noAnimation` at their call sites.
class _Gated extends PageTransitionsBuilder {
  /// Whatever the SDK ships for this platform — taken from the default theme
  /// rather than named here, so the app keeps the native transition and this
  /// gate does not quietly become a second opinion about what it should be.
  final PageTransitionsBuilder inner;
  const _Gated(this.inner);

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext c,
      Animation<double> animation, Animation<double> secondary, Widget child) {
    // The backdrop travels with the page (inside the transition), so a push
    // slides a whole page, ground and all, over the old one.
    // On a wide window the page is a centred column over it (wide.dart). The
    // app's root lays its own out: the tabs share the window with the bar.
    final whole = route is WidePageRoute ||
        route.settings.name == Navigator.defaultRouteName;
    final page = _PageBackdrop(child: whole ? child : PageColumn(child: child));
    if (!Motion.enabled(c)) return page;
    return inner.buildTransitions(route, c, animation, secondary, page);
  }
}

/// ── THE PAGE BACKDROP ── measured off the recorded reference (1080 × 2344
/// frames, every screen, scrolling and still): one vertical gradient that is
/// fixed to the SCREEN, not to the content. A page scrolls over it and cards
/// are a translucent white veil on top of it (`Surface`: 5 % white, a raised
/// row 10 %), so the cards darken down the screen with the ground and no
/// card is graded of its own. It is `#283238` at the top, falls quickly to
/// `#14181D` by the middle (48 % of the height) and settles to `#0F1317` at
/// the foot. There is no band or spot: what reads as one is this fall-off.
class PageBackdrop {
  PageBackdrop._();

  static const gradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Color(0xFF283238),
      Color(0xFF212B31),
      Color(0xFF1A2227),
      Color(0xFF14181D),
      Color(0xFF12161A),
      Color(0xFF0F1317),
    ],
    stops: [0, .13, .29, .48, .70, 1],
  );

  /// The ground as a widget: drawn once in its own layer (so a scrolling page
  /// above it never repaints it) behind [child].
  static Widget under({Key? key, required Widget child}) =>
      _PageBackdrop(key: key, child: child);
}

class _PageBackdrop extends StatelessWidget {
  final Widget child;
  const _PageBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext c) => Stack(
        fit: StackFit.expand,
        children: [
          const RepaintBoundary(
            child: DecoratedBox(
              decoration: BoxDecoration(gradient: PageBackdrop.gradient),
            ),
          ),
          child,
        ],
      );
}

/// The Material theme. ui2 components never read it — they spend `P` and `F`
/// directly — so this exists for the Material widgets screens still use
/// (pickers, snackbars, dividers, progress, dialogs, sheets).
/// Each gets a sub-theme here instead of an edit at ~180 call
/// sites.
///
/// `primary` is the colour Material spends on TEXT (dialog actions, the
/// selected day in a picker's header): volt, which is legible as text on the
/// dark surfaces.
/// The system bars, set once at launch: light glyphs over the dark app, and
/// the Android nav bar in the page colour so it is one surface with it.
void applySystemChrome() =>
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
      statusBarColor: const Color(0x00000000),
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: const P().bg,
      systemNavigationBarIconBrightness: Brightness.light,
    ));

ThemeData buildTheme() {
  const p = P();
  const primary = C.volt;
  final scheme = ColorScheme.fromSeed(
    seedColor: C.volt,
    brightness: Brightness.dark,
    surface: p.card,
  ).copyWith(
    primary: primary,
    onPrimary: p.inkOn(primary),
    primaryContainer: p.fill(C.volt),
    onPrimaryContainer: p.inkOn(p.fill(C.volt)),
    secondary: p.inverse,
    onSecondary: p.onInverse,
    surface: p.card,
    onSurface: p.ink,
    onSurfaceVariant: p.ink2,
    surfaceContainerHighest: p.card2,
    surfaceContainerHigh: p.card2,
    surfaceContainer: p.card,
    surfaceContainerLow: p.card,
    outline: p.line,
    outlineVariant: p.line,
    error: p.on(C.dialStrain),
    onError: p.card,
  );
  const sheetTop = BorderRadius.vertical(top: Radius.circular(R.xxl));
  return ThemeData(
    brightness: Brightness.dark,
    // Clear: every page route stands on the screen-space backdrop
    // (`PageBackdrop`, laid under it by `_Gated`), so a page's scaffold must
    // not paint over it.
    scaffoldBackgroundColor: const Color(0x00000000),
    colorScheme: scheme,
    fontFamily: F.family,
    fontFamilyFallback: const ['Manrope'],
    splashFactory: NoSplash.splashFactory,
    highlightColor: const Color(0x00000000),
    dividerTheme: DividerThemeData(color: p.line, thickness: 1, space: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: p.ink,
      linearTrackColor: p.track,
      circularTrackColor: const Color(0x00000000),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: p.inverse,
      contentTextStyle: F.body.copyWith(color: p.onInverse),
      actionTextColor: p.onInverse,
      shape: const RoundedRectangleBorder(borderRadius: R.rLg),
      elevation: 0,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.card,
      surfaceTintColor: const Color(0x00000000),
      shape: const RoundedRectangleBorder(borderRadius: R.rXl),
      titleTextStyle: F.t2.copyWith(color: p.ink),
      contentTextStyle: F.body.copyWith(color: p.ink2),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.card,
      modalBackgroundColor: p.card,
      constraints: const BoxConstraints(maxWidth: kPageWidth),
      surfaceTintColor: const Color(0x00000000),
      shape: const RoundedRectangleBorder(borderRadius: sheetTop),
      dragHandleColor: p.line,
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: p.card,
      surfaceTintColor: const Color(0x00000000),
      shape: const RoundedRectangleBorder(borderRadius: R.rXl),
      headerForegroundColor: p.ink,
      dividerColor: p.line,
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: p.card,
      shape: const RoundedRectangleBorder(borderRadius: R.rXl),
      dialBackgroundColor: p.card2,
      hourMinuteShape: const RoundedRectangleBorder(borderRadius: R.rMd),
      dayPeriodShape: const RoundedRectangleBorder(borderRadius: R.rMd),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.card,
      surfaceTintColor: const Color(0x00000000),
      shape: const RoundedRectangleBorder(borderRadius: R.rLg),
      textStyle: F.body.copyWith(color: p.ink),
    ),
    dropdownMenuTheme: DropdownMenuThemeData(
      textStyle: F.body.copyWith(color: p.ink),
      menuStyle: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(p.card),
        shape: const WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: R.rLg)),
      ),
    ),
    pageTransitionsTheme: PageTransitionsTheme(builders: {
      for (final e in const PageTransitionsTheme().builders.entries)
        e.key: _Gated(e.value),
    }),
  );
}

/// ── THE NEW SETUP ── read off the recorded reference (592 px across =
/// 393 dp): account pages anchored low, the device pages set from the top, a
/// blue disc to go on, a white pill for a page's one action.
class OV {
  OV._();

  /// The page: lit at the top, near black at the foot.
  static const top = Color(0xFF1D252C);
  static const mid = Color(0xFF14191F);
  static const foot = Color(0xFF0F1317);
  static const ground = BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: [0, .5, 1],
      colors: [top, mid, foot],
    ),
  );

  /// The go-on disc, and the words beside it while it cannot go on.
  static const blue = Color(0xFF0091E7);
  static const quiet = Color(0xFF4A4F54);

  /// A typed field: a well near black, a hairline, a light rim when typing.
  static const field = Color(0xFF090A0D);
  static const fieldEdge = Color(0xFF16191D);
  static const fieldFocus = Color(0xFF70737A);

  /// Words under a headline; a row's quieter line.
  static const sub = Color(0xFFB4B8BB);
  static const faint = Color(0xFF8C9196);

  /// A list's rule, the device cards and their rim, the heart on them.
  static const line = Color(0xFF2F343A);
  static const card = Color(0xFF25292D);
  static const cardEdge = Color(0xFF35383F);
  static const heart = Color(0xFFBABBC0);

  /// The band cards, their rim, and the rim of the one chosen.
  static const band = Color(0xFF192126);
  static const bandEdge = Color(0xFF283037);
  static const chosen = Color(0xFF03EEA2);

  /// "Select all" on the terms; a pill that cannot be pressed yet.
  static const select = Color(0xFF2E363B);
  static const pillOff = Color(0xFF3A3F44);
  static const pillOffInk = Color(0xFF7A7F84);

  /// A wrong password: a dark red ground, a red rim.
  static const errorGround = Color(0xFF3A1519);
  static const errorEdge = Color(0xFFB0353F);

  /// A warning set on the band page.
  static const amber = Color(0xFFE8A93A);
  static const amberEdge = Color(0xFF6E5427);

  /// The three step dashes at the top: walked and not yet.
  static const dashOff = Color(0xFF4A5056);

  /// The drawings: steel, its light side and its shadow side.
  static const steel = Color(0xFF5C646B);
  static const steelLit = Color(0xFF8D959C);
  static const steelDark = Color(0xFF2E3338);
  static const steelDeep = Color(0xFF1C2024);
  static const glass = Color(0xFF15191D);
  static const shadow = Color(0x99000000);
  static const softShadow = Color(0x59000000);

  /// The envelope's face, its flap, its folds and the light along its top.
  static const envTop = Color(0xFF6E7073);
  static const envFoot = Color(0xFF5D5F62);
  static const flapLit = Color(0xFF727477);
  static const flap = Color(0xFF66686B);
  static const crease = Color(0x33000000);
  static const sheen = Color(0x40FFFFFF);

  /// The phone: its face, its side, the rim lit along it, its keys.
  static const phone = Color(0xFF46494D);
  static const phoneSide = Color(0xFF5C6065);
  static const phoneRim = Color(0xFF55585C);
  static const phoneKey = Color(0xFF4A4E52);

  /// The notifications: the two behind, the top one and its lines.
  static const ghostBack = Color(0xF03A3E43);
  static const ghostMid = Color(0xF0404449);
  static const notice = Color(0xFF283035);
  static const noticeLit = Color(0xFF2F383E);
  static const noticeHead = Color(0xFFADB0B3);
  static const noticeLine = Color(0xFFD9DBDC);
  static const noticeDim = Color(0xFF8F9295);
  static const noticeFaint = Color(0xFF6F7376);

  static const margin = 22.0;
  static const accountMargin = 26.0;
  static const fieldH = 60.0;
  static const disc = 66.0;
  static const pillH = 56.0;
  static const rowH = 49.0;
  static const bandCardH = 96.0;
  static const r = BorderRadius.all(Radius.circular(8));
  static const rCard = BorderRadius.all(Radius.circular(12));

  // The story pages' headline: "You sleep."
  static final storyTitle = title.copyWith(fontSize: 34);
  static const _f = F.family;
  static const title = TextStyle(
      fontFamily: _f,
      fontSize: 24,
      height: 30 / 24,
      fontWeight: FontWeight.w500,
      letterSpacing: -.3,
      color: Color(0xFFFFFFFF));
  static const body = TextStyle(
      fontFamily: _f,
      fontSize: 15,
      height: 20 / 15,
      fontWeight: FontWeight.w400,
      color: sub);
  static const label = TextStyle(
      fontFamily: _f,
      fontSize: 10,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.6,
      color: Color(0xFFD5D8DB));
  static const input = TextStyle(
      fontFamily: _f,
      fontSize: 15,
      fontWeight: FontWeight.w500,
      color: Color(0xFFFFFFFF));
  static const hint = TextStyle(
      fontFamily: _f,
      fontSize: 10,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.6,
      color: quiet);
  static const pill = TextStyle(
      fontFamily: _f,
      fontSize: 13,
      fontWeight: FontWeight.w800,
      letterSpacing: 2,
      color: Color(0xFF111316));
  static const caps = TextStyle(
      fontFamily: _f,
      fontSize: 11.5,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.6,
      color: Color(0xFFFFFFFF));
  static const capsSub = TextStyle(
      fontFamily: _f,
      fontSize: 10,
      height: 14 / 10,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.1,
      color: faint);
  static const row = TextStyle(
      fontFamily: _f,
      fontSize: 14,
      height: 19 / 14,
      fontWeight: FontWeight.w500,
      color: Color(0xFFFFFFFF));
  static const rowBig = TextStyle(
      fontFamily: _f,
      fontSize: 15,
      height: 20 / 15,
      fontWeight: FontWeight.w500,
      color: Color(0xFFFFFFFF));
  static const capsSmall = TextStyle(
      fontFamily: _f,
      fontSize: 13,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.6,
      color: Color(0xFFFFFFFF));
  static const small = TextStyle(
      fontFamily: _f,
      fontSize: 13,
      height: 18 / 13,
      fontWeight: FontWeight.w400,
      color: sub);
  static const cardTitle = TextStyle(
      fontFamily: _f,
      fontSize: 16,
      height: 21 / 16,
      fontWeight: FontWeight.w500,
      color: Color(0xFFFFFFFF));
  static const bandTitle = TextStyle(
      fontFamily: _f,
      fontSize: 21,
      height: 26 / 21,
      fontWeight: FontWeight.w500,
      letterSpacing: -.2,
      color: Color(0xFFFFFFFF));
  static const connecting = TextStyle(
      fontFamily: _f,
      fontSize: 22,
      fontWeight: FontWeight.w500,
      color: Color(0xFFFFFFFF));
  static const corner = TextStyle(
      fontFamily: _f,
      fontSize: 13,
      fontWeight: FontWeight.w500,
      color: faint);

  /// The disc's step; the indeterminate bar's lap.
  static const fade = Duration(milliseconds: 180);

  /// One page giving way to the next: a short slide under a cross-fade.
  static const page = Duration(milliseconds: 260);
  static const settle = Duration(milliseconds: 700);
  static const lap = Duration(milliseconds: 1400);
}

/// ── HEALTHSPAN UPDATE ── the Home card that says a new Locus Age week is
/// ready, read off its reference: grey gauge bars, the pace bar in violet
/// fading to blue with its marker, and the blue link.
/// The coach's highlight and callout colours, one per CoachMarkColor.
class CMK {
  CMK._();

  static const violet = Color(0xFF9B8CFF);
  static const blue = Color(0xFF5FA5EE);
  static const teal = Color(0xFF3CCFC2);
  static const amber = Color(0xFFF0B04A);
  static const rose = Color(0xFFF08CB4);
}

class HS {
  HS._();

  static const bar = Color(0xFF6E7273);
  static const paceTop = Color(0xFF7A83FA);
  static const paceFoot = Color(0xFF5FA5EE);
  static const marker = Color(0xFF6FA6EE);
  static const link = Color(0xFF64ACE6);
  static const outline = Color(0xFF15181A);
}

/// ── DASHBOARD CARDS ── My Dashboard's 1×1 and 2×1 tiles. Proportions come
/// from the reference's own grid (a 172 × 139 dp card, a numeral 19.5 dp tall,
/// a bar 10.7 dp thick with a 26 dp knob in a 36 dp cut-out), held smaller:
/// ours stay compact. The picture under each figure is the metric's own.
class DW {
  DW._();

  /// The card's figure: between `F.n24` and `F.n34`, as the reference's is.
  static final figure = F.n24.copyWith(fontSize: 28);

  /// The range bar: track thickness, the knob's outer size, the ring round
  /// it, the cut-out the knob leaves in the track, and the dot at its middle.
  static const track = 8.0;
  static const knob = 22.0;
  static const ring = 4.0;
  static const cut = 3.0;
  static const dot = 6.0;

  /// The flat arc (steps, recovery, sleep): its stroke and the height it
  /// takes under the figure.
  static const arc = 7.0;
  static const arcHeight = 34.0;

  /// A segmented scale (VO₂ max against its target): segment thickness and
  /// the gap between segments.
  static const seg = 6.0;
  static const segGap = 3.0;

  /// A paired bar (today against yesterday): its thickness.
  static const pair = 6.0;
}

/// ── DEVICES ── My sources and the device picker: the cards, the icon wells
/// and one tint per kind of device (2026-12-04, "nothing like our design").
class DV {
  static const cardTop = Color(0xFF2B3940);
  static const cardBottom = Color(0xFF192024);
  static const edge = Color(0x17FFFFFF);
  static const wellTop = Color(0xFF3B4B53);
  static const wellBottom = Color(0xFF232C31);
  static const track = Color(0x24FFFFFF);
  static const radius = 18.0;
  static const rCard = BorderRadius.all(Radius.circular(radius));
  static const well = 56.0;

  /// A category's tint pair, top-left to bottom-right.
  static const bandA = Color(0xFF2F4E56), bandB = Color(0xFF1A2629);
  static const ringA = Color(0xFF443B63), ringB = Color(0xFF1F1D2C);
  static const strapA = Color(0xFF5A3438), strapB = Color(0xFF261A1C);
  static const watchA = Color(0xFF2E4566), watchB = Color(0xFF1A202C);
  static const scaleA = Color(0xFF574A30), scaleB = Color(0xFF25211A);
  static const hcA = Color(0xFF2F5249), hcB = Color(0xFF1A2522);
}

/// ── PRIVACY PAGES ── both privacy pages, measured off the reference screenshot
/// (1216 px across, 2.95 px per dp): a slate page falling to near black, one
/// rounded row card per setting lit by a faint white over the page, big
/// sentence headings, grey paragraphs and a hairline between sections.
class PV {
  PV._();

  /// The page: the top of the reference's slate down to its near-black.
  static const pageColors = [
    Color(0xFF283339), Color(0xFF1B2228), Color(0xFF13181C), Color(0xFF101518),
  ];
  static const pageStops = [0.0, .30, .53, 1.0];

  /// A row card: white at 10.5% over the page, which is how the reference's
  /// cards pick up the page's fall from slate to black.
  static const card = Color(0x1AFFFFFF);

  /// The rule between sections.
  static const rule = Color(0x1AFFFFFF);
  static const ruleH = 1.5;

  /// Paragraph and value grey, and the chevron's.
  static const lead = Color(0xFFBFC1C5);
  static const chevron = Color(0xFF999A9E);

  // ── measure (dp) ──
  static const margin = 19.0;
  static const rowH = 71.0;
  static const gap = 19.0;
  static const radius = 14.0;
  static const rRow = BorderRadius.all(Radius.circular(radius));
  static const inset = 19.0;

  /// Space around a rule, and from a rule down to the next heading.
  static const ruleAbove = 38.0;
  static const ruleBelow = 19.0;

  /// Between two paragraphs, and from the last line down to the cards.
  static const paraGap = 9.0;
  static const toCards = 19.0;

  /// The first card under the intro, whose paragraph runs closer to it.
  static const toFirstCard = 16.0;
  static const headToBody = 5.0;

  /// The foot paragraph's distance below the last card, and the page's foot.
  static const footGap = 56.0;
  static const bottom = 90.0;

  // ── type ──
  static const heading = TextStyle(
      fontFamily: F.family,
      fontFamilyFallback: ['Manrope', 'Helvetica Neue', 'Helvetica', 'Arial'],
      fontSize: 25.6,
      height: 30 / 25.6,
      fontWeight: FontWeight.w500,
      letterSpacing: -.3);
  static const body = TextStyle(
      fontFamily: F.family,
      fontFamilyFallback: ['Manrope', 'Helvetica Neue', 'Helvetica', 'Arial'],
      fontSize: 16,
      height: 20.3 / 16,
      fontWeight: FontWeight.w500,
      letterSpacing: -.1,
      color: lead);
  static const bullet = TextStyle(
      fontFamily: F.family,
      fontFamilyFallback: ['Manrope', 'Helvetica Neue', 'Helvetica', 'Arial'],
      fontSize: 16,
      height: 19.3 / 16,
      fontWeight: FontWeight.w500,
      letterSpacing: -.1,
      color: lead);
  static const rowTitle = TextStyle(
      fontFamily: F.family,
      fontFamilyFallback: ['Manrope', 'Helvetica Neue', 'Helvetica', 'Arial'],
      fontSize: 16,
      height: 22 / 16,
      fontWeight: FontWeight.w600,
      letterSpacing: -.1,
      color: Color(0xFFFFFFFF));
  static const rowValue = TextStyle(
      fontFamily: F.family,
      fontFamilyFallback: ['Manrope', 'Helvetica Neue', 'Helvetica', 'Arial'],
      fontSize: 16,
      height: 22 / 16,
      fontWeight: FontWeight.w500,
      letterSpacing: -.1,
      color: Color(0xFFC1C2C6));
  /// A row's second line, under its title.
  static const rowSub = TextStyle(
      fontFamily: F.family,
      fontFamilyFallback: ['Manrope', 'Helvetica Neue', 'Helvetica', 'Arial'],
      fontSize: 14,
      height: 20 / 14,
      fontWeight: FontWeight.w500,
      letterSpacing: -.1,
      color: lead);
}

/// ── DAY STREAK ── the streak page, its explainer and its share sheet ───────
///
/// Measured off the reference screens (393 pt wide, 3 px to the pt).
class SK {
  SK._();

  // ── ground and cards ──
  static const ground = Color(0xFF0F1518);
  /// Page glows per streak look, sampled off the references.
  static const skyOrange = Color(0xFF283339);
  static const skyOrangeLow = Color(0xFF0E1215);
  static const skyIce = Color(0xFF466673);
  static const skyIceLow = Color(0xFF101518);
  static const groundBloom = Color(0xFF111518);
  static const orangeGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [skyOrange, skyOrangeLow],
    stops: [0, .6],
  );
  static const iceGradient = RadialGradient(
    center: Alignment.topRight,
    radius: 1.15,
    colors: [skyIce, skyIceLow],
  );
  static const card = Color(0xFF1F2628);
  static const raised = Color(0xFF292D30);
  static const shadow = Color(0x59000000);
  static const hairline = Color(0xFF272E32);

  // ── ink ──
  static const ink = Color(0xFFFFFFFF);
  static const sub = Color(0xFF9EA4A8);
  static const body = Color(0xFFB4BABD);
  static const label = Color(0xFF8A9094);
  static const link = DC.linkBlue;

  // ── the week row ──
  static const missRing = Color(0xFF383C3F);
  static const missCross = Color(0xFF8A9094);
  static const dash = Color(0xFF4D5154);

  // ── the milestone card ──
  static const bar = Color(0xFFFF6324);
  static const track = Color(0xFF494D50);
  static const ringHi = Color(0xFFF2762F);
  static const ringLo = Color(0xFFC9501C);
  static const ringGreyHi = Color(0xFF6A6C6D);
  static const ringGreyLo = Color(0xFF2E3233);
  static const medalTop = Color(0xFF16191B);
  static const medalFoot = Color(0xFF050606);
  static const medalWarm = Color(0xFF2A1C14);

  // ── the flames: a gold small one, an orange large one, a grey locked one ──
  static const goldTop = Color(0xFFF5CD64);
  static const goldMid = Color(0xFFE9B95A);
  static const goldLow = Color(0xFFD9A850);
  static const goldInner = Color(0xFFF1D7A4);
  static const fireTip = Color(0xFFF38246);
  static const fireHi = Color(0xFFFC6C2A);
  static const fireMid = Color(0xFFF56329);
  static const fireDeep = Color(0xFFE24F21);
  static const fireLow = Color(0xFFC4501F);
  static const fireInner = Color(0xFFED924B);
  static const fireCore = Color(0xFFF7C27A);
  static const greyTop = Color(0xFFB4B7B9);
  static const greyLow = Color(0xFF5A5E61);
  static const greyCore = Color(0xFF8E9295);
  static const shade = Color(0xFF3A1206);
  static const shine = Color(0xFFFFF1C9);
  static const spark = Color(0xFFE9A94E);
  static const sparkDim = Color(0xFF6B6F72);

  // ── the blue and gold flames (1000 and 3000 days) and the ice one ──
  static const blueTop = Color(0xFFA9D6FA);
  static const blueMid = Color(0xFF5E9CF1);
  static const blueLow = Color(0xFF5848D2);
  static const blueInner = Color(0xFF7FD4F7);
  static const blueCore = Color(0xFFD6F4FF);
  static const blueEdge = Color(0xFF3E4FB5);
  static const goldCream = Color(0xFFFBEDBF);
  static const goldCore = Color(0xFFFFF8DE);
  static const goldEdge = Color(0xFF9C7230);
  static const iceNum = Color(0xFF3F9BCB);
  static const iceRim = Color(0xFFEAF4F7);
  static const iceTop = Color(0xFF9ED8F0);
  static const iceMid = Color(0xFF6BB6E4);
  static const iceLow = Color(0xFF7A93DD);
  static const iceFacet = Color(0xFFF4FAFC);
  static const iceSmoke = Color(0xFF8FA6A5);
  static const icePeach = Color(0xFFFBC4A4);
  static const iceCore = Color(0xFFBDE7F6);
  static const iceGlow = Color(0xFF6EC8D8);
  static const iceSeg = Color(0xFF3A4044);
  static const iceSegOn = Color(0xFF6BB6E4);
  static const badgeFill = Color(0xFF050505);
  static const badgeRim = Color(0xFF8A5E2E);
  static const badgeNum = Color(0xFFF08A3C);

  // ── the share sheet ──
  static const cardFlat = Color(0xFF1C2227);
  static const warmTop = Color(0xFFC98A4E);
  static const warmMid = Color(0xFF8D673D);
  static const warmLow = Color(0xFF705432);
  static const warmFade = Color(0xFF2A241D);
  static const tile = Color(0xFFFFFFFF);
  static const tileInk = Color(0xFF11181A);
  static const tileDark = Color(0xFF2B2F33);
  static const tileDarkInk = Color(0xFFE6E9EA);
  static const rule = Color(0xFF43474A);
  static const toast = Color(0xFF263138);
  static const check = Color(0xFF0EC28C);

  // ── the explainer's art ──
  static const artTop = Color(0xFF353D43);
  static const artFoot = Color(0xFF161C1F);
  static const strap = Color(0xFF9AA3A8);
  static const strapGlow = Color(0xFFFF6324);
  static const calBody = Color(0xFF4A5156);
  static const calFoot = Color(0xFF353B3F);
  static const calDot = Color(0xFF5E9BDB);
  static const studyTop = Color(0xFF232A44);
  static const studyFoot = Color(0xFF1B3036);
  static const warmPanelTop = Color(0xFF6A4A2B);
  static const warmPanelFoot = Color(0xFF1C1A18);

  // ── type ──
  static TextStyle _t(double size, FontWeight w,
          {double h = 1.25, double ls = 0, bool num = false}) =>
      TextStyle(
        fontFamily: num ? F.numerals : F.family,
        fontFamilyFallback:
            num ? const [F.family, 'Helvetica Neue', 'Arial'] : F._fb,
        fontSize: size,
        height: h,
        fontWeight: w,
        letterSpacing: ls,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  static final title = _t(24, FontWeight.w500, h: 1.2, ls: -.4);
  static final tagline = _t(16, FontWeight.w400, h: 1.25);
  static final statValue = _t(14, FontWeight.w700, h: 1.2);
  static final statLabel = _t(13, FontWeight.w400, h: 1.15);
  static final heroNum = _t(66, FontWeight.w700, h: 1, num: true);
  static final badgeText = _t(13, FontWeight.w700, h: 1, num: true);
  static final heroCap = _t(13, FontWeight.w700, h: 1.2, ls: 1.9);
  static final restoreBody = _t(12.5, FontWeight.w400, h: 1.3);
  static final cardCap = _t(11.5, FontWeight.w800, h: 1.15, ls: 1.3);
  static final dayCap = _t(11, FontWeight.w700, h: 1.15, ls: 1.0);
  static final medalNum = _t(27, FontWeight.w700, h: 1, num: true);
  static final toGo = _t(12.5, FontWeight.w500, h: 1.2);
  static final toGoSub = _t(12.5, FontWeight.w400, h: 1.3);
  static final msgTitle = _t(15, FontWeight.w500, h: 1.2);
  static final msgBody = _t(13.2, FontWeight.w400, h: 1.38);
  static final button = _t(11, FontWeight.w800, h: 1.15, ls: 1.4);
  static final cardTitle = _t(16, FontWeight.w500, h: 1.2);
  static final cardBody = _t(13.5, FontWeight.w400, h: 1.28);
  static final linkCap = _t(10.5, FontWeight.w800, h: 1.15, ls: 1.4);
  static final howHead = _t(22.5, FontWeight.w500, h: 1.3, ls: -.3);
  static final howH2 = _t(22, FontWeight.w500, h: 1.3, ls: -.3);
  static final howBody = _t(14, FontWeight.w400, h: 1.4);
  static final miniCap = _t(10, FontWeight.w800, h: 1.15, ls: 1.1);
  static final miniDay = _t(9, FontWeight.w800, h: 1.15, ls: .8);
  static final sheetTitle = _t(21.5, FontWeight.w500, h: 1.2, ls: -.2);
  static final shareNum = _t(52, FontWeight.w700, h: 1, num: true);
  static final shareTitle = _t(24, FontWeight.w500, h: 1.2, ls: -.3);
  static final shareDate = _t(12, FontWeight.w700, h: 1.2);
  static final shareSub = _t(13, FontWeight.w400, h: 1.2);
  static final toggleLabel = _t(13, FontWeight.w500, h: 1.2);
  static final via = _t(11, FontWeight.w800, h: 1.2, ls: 1.2);
  static final tileLabel = _t(13, FontWeight.w500, h: 1.2);
  static final toastText = _t(15, FontWeight.w500, h: 1.2);

  // ── sizes (dp) ──
  static const barH = 52.0;
  static const barTop = 0.0;
  static const barBox = 44.0;
  static const barSide = 16.0;
  static const chevW = 12.3;
  static const chevH = 22.6;
  static const chevStroke = 2.4;
  static const infoIcon = 34.0;
  static const leadIce = 37.5;
  static const leadBloom = 26.2;
  static const leadFire = 108.5;
  static const fireStage = 31.3;
  static const afterCap = 23.0;
  static const restoreStroke = 1.2;
  static const restoreLeft = 32.8;
  static const restoreRight = 39.1;
  static const restoreGap = 34.0;
  static const restoreTitleGap = 5.0;
  static const restoreSegGap = 14.0;
  static const textMinH = 120.7;
  static const stageH = 345.0;
  static const flameFoot = 42.0;
  static const smallW = 79.0;
  static const smallH = 140.0;
  static const midW = 100.0;
  static const midH = 152.5;
  static const bigW = 124.0;
  static const bigH = 177.0;
  static const heroNumTop = 272.0;
  static const glowW = 300.0;
  static const glowH = 150.0;
  static const titleGap = 23.0;
  static const taglineGap = 5.0;
  static const statGap = 25.5;
  static const statInner = 5.3;
  static const medalBig = 61.5;
  static const milestoneTop = 20.7;
  static const statDivH = 32.0;
  static const afterStats = 35.0;
  static const gap = 16.0;
  static const rCard = BorderRadius.all(Radius.circular(14));
  static const weekH = 116.0;
  static const dayCell = 32.0;
  static const dayFlame = 28.0;
  static const dashStroke = 1.8;
  static const missStroke = 1.8;
  static const milestoneH = 120.3;
  static const medal = 59.0;
  static const medalStroke = 2.6;
  static const medalRow = 87.0;
  static const barW = 153.0;
  static const barThick = 4.0;
  static const buttonH = 40.0;
  static const learnH = 124.0;
  static const calW = 55.0;
  static const calH = 60.0;
  static const artH = 190.0;
  static const strapH = 130.0;
  static const sheetCardW = 283.0;
  static const sheetCardH = 400.0;
  static const sheetCardR = 24.0;
  static const shareFlameTop = 133.0;
  static const shareTitleTop = 261.0;
  static const shareDateTop = 308.0;
  static const shareSubTop = 328.0;
  static const shareFlameH = 92.0;
  static const tileSide = 40.0;
  static const tileR = 10.0;
  static const tilesGap = 22.0;
  static const toastH = 40.0;
  static const grabW = 64.0;
  static const bloomW = 118.0;
  static const bloomH = 137.0;
  static const iceW = 177.0;
  static const iceH = 234.0;
  static const numTop = 18.0;
  static const restoreH = 122.0;
  static const restoreInfo = 17.5;
  static const weekTop = 16.2;
  static const weekTitleGap = 16.2;
  static const dayIce = 33.6;
  static const segH = 3.5;
  static const segGap = 4.7;
  static const restoreFlame = 62.7;
  static const badgeH = 36.0;
  static const badgeLap = 12.0;
}

/// The streak page's type, in two sets: the orange, blue and gold pages as
/// the older references draw them, and the frozen page as the newer one does
/// (smaller, in the app's own face). Measured at 3 px to the pt.
class SKType {
  const SKType({
    required this.navTitle,
    required this.heroNum,
    required this.heroCap,
    required this.cardCap,
    required this.dayCap,
    required this.msgTitle,
    required this.msgBody,
    required this.restoreTitle,
    required this.restoreBody,
    required this.numTop,
    required this.capGap,
    required this.msgGap,
  });

  final TextStyle navTitle, heroNum, heroCap, cardCap, dayCap;
  final TextStyle msgTitle, msgBody, restoreTitle, restoreBody;

  /// Flame to count, count to caption, and a card's title to its body.
  final double numTop, capGap, msgGap;

  static final gold = SKType(
    navTitle: SK._t(11.8, FontWeight.w700, h: 1.2, ls: 1.9),
    heroNum: SK._t(69.6, FontWeight.w700, h: 1, ls: 2, num: true),
    heroCap: SK._t(14, FontWeight.w700, h: 1.2, ls: 1.9),
    cardCap: SK._t(11.5, FontWeight.w800, h: 1.15, ls: 1.3),
    dayCap: SK._t(11, FontWeight.w700, h: 1.15, ls: 1.0),
    msgTitle: SK._t(15.5, FontWeight.w500, h: 1.2),
    msgBody: SK._t(13.6, FontWeight.w400, h: 1.38),
    restoreTitle: SK._t(15, FontWeight.w500, h: 1.2),
    restoreBody: SK._t(12.5, FontWeight.w400, h: 1.3),
    numTop: 20.1,
    capGap: 8.3,
    msgGap: 1,
  );

  static final ice = SKType(
    navTitle: SK._t(9.9, FontWeight.w700, h: 1.2, ls: 1.8),
    heroNum: SK._t(61.5, FontWeight.w700, h: 1, ls: 5.5, num: true),
    heroCap: SK._t(12.2, FontWeight.w700, h: 1.2, ls: 1.8),
    cardCap: SK._t(9.1, FontWeight.w700, h: 1.15, ls: 1.5),
    dayCap: SK._t(9.4, FontWeight.w700, h: 1.15, ls: 1.0),
    msgTitle: SK._t(12.4, FontWeight.w500, h: 1.2),
    msgBody: SK._t(12.5, FontWeight.w400, h: 1.34),
    restoreTitle: SK._t(12.6, FontWeight.w500, h: 1.2),
    restoreBody: SK._t(10.3, FontWeight.w400, h: 1.33),
    numTop: 10.9,
    capGap: 6.4,
    msgGap: 2.3,
  );
}

/// ── STREAK FLAMES ── the palettes of the layered gold and blue flames and of
/// the ice crystal (lib/ui2/profile/streak_flame_art.dart), sampled off the
/// reference art.
class FlamePal {
  const FlamePal({
    required this.shellTop,
    required this.shellMid,
    required this.shellDeep,
    required this.shellLow,
    required this.hi,
    required this.rim,
    required this.rimDim,
    required this.petal,
    required this.dropTop,
    required this.dropLow,
    required this.core,
    required this.edge,
    required this.glow,
  });

  final Color shellTop, shellMid, shellDeep, shellLow, hi, rim, rimDim, petal;
  final Color dropTop, dropLow, core, edge, glow;

  static const gold = FlamePal(
    shellTop: Color(0xFFD9BC7C),
    shellMid: Color(0xFFC4A35F),
    shellDeep: Color(0xFF93753F),
    shellLow: Color(0xFFD0AC68),
    hi: Color(0xFFEBD7A0),
    rim: Color(0xFFF6E4A2),
    rimDim: Color(0xFFB98F45),
    petal: Color(0xFFD5B06A),
    dropTop: Color(0xFFFAF0AE),
    dropLow: Color(0xFFE8CF80),
    core: Color(0xFFFFFFEA),
    edge: Color(0xFF7A5A2A),
    glow: Color(0xFFE2B552),
  );

  static const blue = FlamePal(
    shellTop: Color(0xFF8ED3F2),
    shellMid: Color(0xFF9AA6EA),
    shellDeep: Color(0xFF6A64D6),
    shellLow: Color(0xFF8FA6EE),
    hi: Color(0xFFC4E8FA),
    rim: Color(0xFFB4DCF8),
    rimDim: Color(0xFF5E7FDF),
    petal: Color(0xFFA9B4F0),
    dropTop: Color(0xFF63C6EE),
    dropLow: Color(0xFF55A8EA),
    core: Color(0xFFEAF8FF),
    edge: Color(0xFF3A3FA8),
    glow: Color(0xFF5E9CF1),
  );

  static const grey = FlamePal(
    shellTop: Color(0xFF6A6D70),
    shellMid: Color(0xFF55595C),
    shellDeep: Color(0xFF3C4043),
    shellLow: Color(0xFF4A4E51),
    hi: Color(0xFF8A8D90),
    rim: Color(0xFF7A7D80),
    rimDim: Color(0xFF3A3D40),
    petal: Color(0xFF606467),
    dropTop: Color(0xFF6E7275),
    dropLow: Color(0xFF585C5F),
    core: Color(0xFF8E9295),
    edge: Color(0xFF2A2D2F),
    glow: Color(0xFF55595C),
  );

  // The ice crystal.
  static const iceRim = Color(0xFFE6F1F4);
  static const iceBodyTop = Color(0xFF6CC0E4);
  static const iceBodyLow = Color(0xFFA4D4EE);
  static const iceWhite = Color(0xFFE9F4F6);
  static const icePeach = Color(0xFFFCC8A8);
  static const icePink = Color(0xFFEBBFD9);
  static const iceSmokeTop = Color(0xFF889FA0);
  static const iceSmokeLow = Color(0xFFA89A98);
  static const iceSpike = Color(0xFF5CA3D8);
  static const iceSpikeSmall = Color(0xFF7DC3E4);
  static const iceTongue = Color(0xFF8A9BE4);
  static const iceTongueDeep = Color(0xFF6C70D2);
  static const iceDrop = Color(0xFFA8DAF2);
  static const iceCore = Color(0xFFB4E0F6);
  static const iceRimLow = Color(0xFFB7D4DA);
  static const iceBowl = Color(0xFF9DAECA);
  static const iceBowlLight = Color(0xFF9EC0E6);
  static const iceTear = Color(0xFF6F7C86);
  static const iceSeam = Color(0xFF5A62BE);
  static const iceGlow = Color(0xFF6EC8D8);
}

/// The shared sheet: every popup in the app is built from these (see
/// `sheet_parts.dart`). Sampled off the Set your gender reference.
class SH {
  SH._();
  static const _f = F.family;
  static const _fb = ['Manrope', 'Helvetica Neue', 'Helvetica', 'Arial'];

  static const handleW = 72.0;
  static const handleH = 5.0;
  static const handle = Color(0xFF52595F);
  static const padX = 24.0;
  static const toHandle = 16.0;
  static const toTitle = 28.0;
  static const titleToBody = 5.0;
  static const toOptions = 28.0;
  static const optionH = 54.0;
  static const optionGap = 14.0;
  static const optionPad = 19.0;
  static const optionFill = Color(0xFF2C3235);
  static const toButtons = 32.0;
  static const buttonH = 54.0;
  static const buttonGap = 14.0;
  static const outline = Color(0xFF414548);
  static const outlineW = 2.0;
  static const soft = Color(0xFFB8BBBE);
  static const offFill = Color(0xFF282D30);
  static const offInk = Color(0xFF54585B);

  static const button = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 14, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: 1.7);
  static const title = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 23, height: 1.2,
      fontWeight: FontWeight.w500, letterSpacing: -.1);
  static const body = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 16, height: 1.27,
      fontWeight: FontWeight.w500, letterSpacing: 0);
}

/// ── POPUP CARDS ── the action sheet behind a ••• button and the centred
/// question card ("How was your workout?", "Discard workout"), measured off
/// the strength trainer's reference screens (480 px = 393 pt). The general
/// guide for these two popups: DESIGN.md §popups.
class PC {
  PC._();
  static const _f = F.family;
  static const _fb = ['Manrope', 'Helvetica Neue', 'Helvetica', 'Arial'];

  // Action sheet: a diagonal slate ground, lighter at the top left.
  static const sheetA = Color(0xFF263136);
  static const sheetB = Color(0xFF12171A);
  static const sheetRadius = 16.0;
  static const handleW = 63.0;
  static const handleH = 3.5;
  static const handle = Color(0xFF3E4448);
  static const toHandle = 16.0;
  static const handleToTiles = 20.0;
  static const padX = 20.0;
  static const tileH = 56.0;
  static const tileGap = 8.0;
  static const tileRadius = 12.0;
  static const tilePad = 20.0;
  static const iconToLabel = 16.0;
  // Each tile: a slate field fading darker to the right.
  static const tileA = Color(0xFF384145);
  static const tileB = Color(0xFF262D2F);
  // Icons stay dim; the words carry the white.
  static const icon = Color(0xFF8E9498);
  static const foot = 24.0;

  // Centred card: 314 pt wide, a soft slate fade top to foot, on a near-black
  // scrim.
  static const cardW = 314.0;
  static const cardA = Color(0xFF29363D);
  static const cardB = Color(0xFF1B2428);
  static const cardRadius = 10.0;
  static const cardPadX = 20.0;
  static const cardPadTop = 26.0;
  static const cardPadFoot = 14.0;
  static const titleToBody = 16.0;
  static const toButtons = 20.0;
  static const buttonH = 41.0;
  static const buttonGap = 10.0;
  static const scrim = Color(0xD9000000);
  static const outline = Color(0xFF4A5357);

  static const label = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 13, height: 1.2,
      fontWeight: FontWeight.w800, letterSpacing: 1.8);
  static const title = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 14, height: 1.2,
      fontWeight: FontWeight.w800, letterSpacing: 1.8);
  static const body = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 12.5,
      height: 17.5 / 12.5, fontWeight: FontWeight.w500, letterSpacing: 0);
  static const tag = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 10.5, height: 1.2,
      fontWeight: FontWeight.w800, letterSpacing: 1.5);
  static const button = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 11, height: 1.2,
      fontWeight: FontWeight.w800, letterSpacing: 1.4);
}

/// ── HEART SCREENER (ECG) ── the hub, the report, the capture and the Health
/// card, measured off the reference screens (1064 px = 393 dp, 2.7 px to the dp;
/// the capture ref 800 px = 393 dp). Purple is the trace and the action; green
/// is only ever a tick inside a tile, never a word.
class EG {
  EG._();
  static const page = [
    Color(0xFF2A3238), Color(0xFF1F252A), Color(0xFF15191D), Color(0xFF101417),
  ];
  static const pageStops = [0.0, .22, .5, 1.0];
  static const foot = Color(0xFF101417);

  static const card = Color(0xFF2A3036);
  static const cardOlder = Color(0xFF23292D);
  static const panel = Color(0xFF1B1F23);
  static const rowCard = Color(0xFF2B3035);

  /// The "take a new reading" row: a purple wash over the card.
  static const action = Color(0xFF3B3050);
  static const purple = Color(0xFFA95CF0);
  static const purpleDim = Color(0xFF6A4B8E);
  static const fade = Color(0x00A95CF0);

  /// Details: the ECG paper and the capture page.
  static const paper = Color(0xFF1F2529);
  static const paperLine = Color(0xFF2E353A);
  static const paperFaint = Color(0x0DFFFFFF);
  static const gridMinor = Color(0x08FFFFFF);
  static const gridMajor = Color(0x14FFFFFF);
  static const captureBg = Color(0xFF20282B);
  static const track = Color(0xFF15191C);

  /// A result's tile: tick on dark green, bang on dark amber, dash on grey.
  static const okTile = Color(0xFF163A31);
  static const ok = Color(0xFF38D39A);
  static const warnTile = Color(0xFF4B3718);
  static const warn = Color(0xFFF2A93B);
  static const mutedTile = Color(0xFF353B40);
  static const mutedMark = Color(0xFFB4BABD);

  static const ink = Color(0xFFFFFFFF);
  static const sub = Color(0xFF9FA5A9);
  static const body = Color(0xFFC4C9CC);
  static const chevron = Color(0xFFE6E8EA);
  static const pill = Color(0x1FFFFFFF);
  static const divider = Color(0xFF3A4146);

  /// The grey heart on the Health card.
  static const heartLight = Color(0xFF8A8F93);
  static const heartDark = Color(0xFF3F4346);

  static const title = TextStyle(
      fontFamily: F.family, fontSize: 14.8, height: 1.2,
      fontWeight: FontWeight.w700, letterSpacing: 2.4);
  static const heading = TextStyle(
      fontFamily: F.family, fontSize: 23, height: 1.3,
      fontWeight: FontWeight.w500, letterSpacing: -.2);
  static const actionCaps = TextStyle(
      fontFamily: F.family, fontSize: 14.8, height: 1.2,
      fontWeight: FontWeight.w800, letterSpacing: 2.3);
  static const cardTitle = TextStyle(
      fontFamily: F.family, fontSize: 18.5, height: 1.25,
      fontWeight: FontWeight.w500, letterSpacing: -.2);
  static const cardSub = TextStyle(
      fontFamily: F.family, fontSize: 14, height: 1.25,
      fontWeight: FontWeight.w500, letterSpacing: 0);
  static const rowText = TextStyle(
      fontFamily: F.family, fontSize: 16, height: 1.25,
      fontWeight: FontWeight.w500, letterSpacing: -.1);
  static const rowCaps = TextStyle(
      fontFamily: F.family, fontSize: 17, height: 1.2,
      fontWeight: FontWeight.w600, letterSpacing: -.1);
  static const bodyText = TextStyle(
      fontFamily: F.family, fontSize: 16.5, height: 1.3,
      fontWeight: FontWeight.w500, letterSpacing: 0);
  static const note = TextStyle(
      fontFamily: F.family, fontSize: 13, height: 1.3,
      fontWeight: FontWeight.w500, letterSpacing: 0);
  static const axis = TextStyle(
      fontFamily: F.family, fontSize: 13, height: 1.2,
      fontWeight: FontWeight.w600, letterSpacing: 0);
  static const kicker = TextStyle(
      fontFamily: F.family, fontSize: 11.5, height: 1.2,
      fontWeight: FontWeight.w800, letterSpacing: 1.6);
  static const pillText = TextStyle(
      fontFamily: F.family, fontSize: 10, height: 1.2,
      fontWeight: FontWeight.w800, letterSpacing: .4);
  static const count = TextStyle(
      fontFamily: F.numerals, fontFamilyFallback: [F.family], fontSize: 52,
      height: 1, fontWeight: FontWeight.w700, letterSpacing: 0,
      fontFeatures: [FontFeature.tabularFigures()]);
  static const bpm = TextStyle(
      fontFamily: F.numerals, fontFamilyFallback: [F.family], fontSize: 26,
      height: 1, fontWeight: FontWeight.w700, letterSpacing: 0);
  static const unit = TextStyle(
      fontFamily: F.family, fontSize: 14, height: 1,
      fontWeight: FontWeight.w700, letterSpacing: 2);
}

/// Hormonal insights: the cycle, pregnancy and lab screens, measured off the
/// reference (480 px = 393 pt).
class HI {
  HI._();

  /// The page: slate at the top fading to near black.
  static const page = [Color(0xFF2B3238), Color(0xFF1C2125), Color(0xFF14181B)];
  static const pageStops = [0.0, .35, 1.0];

  /// The cycle screens' purple wash at the top.
  static const cycleTop = Color(0xFF4A4A78);
  static const cycleMid = Color(0xFF262838);

  /// The pregnancy screens' green wash, and postpartum's blue one.
  static const pregTop = Color(0xFF2D5246);
  static const pregMid = Color(0xFF1C2A27);
  static const postTop = Color(0xFF2E4A60);
  static const postMid = Color(0xFF1C2630);

  /// Phase guidance washes per phase.
  static const menstrualTop = Color(0xFF6A3A34);
  static const ovulatoryTop = Color(0xFF2F4B5E);

  static const floor = Color(0xFF121518);
  static const card = Color(0xFF2A2F34);
  static const cardSoft = Color(0xFF23282C);
  static const row = Color(0xFF2E3338);
  static const dialog = Color(0xFF2C3338);
  static const field = Color(0xFF15181B);
  static const rule = Color(0x24FFFFFF);
  static const label = Color(0xFF9BA0A5);
  static const dim = Color(0xFF6E7378);
  // The grey of the illustrations (key, calendar, book, clipboard).
  static const art = Color(0xFF5C6063);
  static const artDeep = Color(0xFF45494C);
  static const artLit = Color(0xFF6E7275);
  // The Health Connect card's slate.
  static const connect = Color(0xFF1E2731);

  /// The four phases.
  static const menstrual = Color(0xFFF2735F);
  static const follicular = Color(0xFFA4A2F0);
  static const ovulatory = Color(0xFF74A7DE);
  static const luteal = Color(0xFFAE5FE0);

  /// A chosen option, and the outlined buttons' rim.
  static const lavender = Color(0xFFA4A2F0);
  static const onLavender = Color(0xFF15181B);

  /// Light Flow chosen: a coral rim on a dark brown fill.
  static const flowFill = Color(0xFF3B2622);

  /// A ticked box.
  static const tick = Color(0xFF6FA6EE);

  /// The switch's green.
  static const switchOn = Color(0xFF16D69A);

  /// Pregnancy: the trimester bands and the mint accents.
  static const mint = Color(0xFF22D18B);
  static const mintSoft = Color(0xFF5DC6A0);
  static const trim1 = Color(0xFF3B3B63);
  static const trim2 = Color(0xFF45305F);
  static const trim3 = Color(0xFF2E5446);
  static const post = Color(0xFF3A3F44);
  static const trim1Bar = Color(0xFF9E9CF0);
  static const trim2Bar = Color(0xFFAE5FE0);
  static const trim3Bar = Color(0xFF5DC6A0);
  static const postBar = Color(0xFF4B5A73);
  static const postBlue = Color(0xFF6FA6EE);
  static const pink = Color(0xFFF07AB0);
  static const purple = Color(0xFFB45FE6);

  /// Labs: the three statuses.
  // Measured off the reference's labs card: a bright mint, a steel teal
  // and an amber.
  static const optimal = Color(0xFF22E19A);
  static const sufficient = Color(0xFF6FB3C5);
  static const outOfRange = Color(0xFFF2A83A);
  /// The labs empty card's picture: the tube's glass across its width, its
  /// cap, its shine, the dark well inside the ring, and the pale flecks.
  static const tubeGlass = [
    Color(0xFF4C5155), Color(0xFF6A6F73), Color(0xFF3E4246),
  ];
  static const tubeCap = Color(0xFF26292C);
  static const tubeShine = Color(0x38FFFFFF);
  static const labWell = Color(0x38000000);
  static const fleckPale = Color(0xFFB9D9E6);
  static const fleckWhite = Color(0xFFDDE7EC);
  /// Room the empty card's words leave for its picture.
  static const labsArtRoom = 108.0;

  /// The labs empty card, measured off the reference card at 3.06 px to the
  /// dp (361 across): 23 in at the left, 22 at the right, the title's caps
  /// 26 under the top, the words 164 wide, the ring 93 by 111 sitting 53
  /// under the top and 39 in from the right, 36 under the link.
  static const labsPadL = 23.0;
  static const labsPadR = 15.0;
  static const labsPadTop = 16.0;
  /// The Journal card's height above it on Health, so the two read as a
  /// pair: the words run three lines and the ring is a size smaller than the
  /// reference to fit.
  static const labsMinH = 161.0;
  static const labsPadFoot = 18.0;
  static const labsWords = 205.0;
  static const labsTitleToBody = 12.0;
  static const labsBodyToLink = 10.0;
  static const labsArtTop = 40.0;
  static const labsArtRight = 39.0;
  static const labsArtH = 92.0;
  static const labsArtW = 70.4;
  static const labsArtSrcH = 83.0;
  static const labsRadius = 20.0;
  static const labsBodyInk = Color(0xFFBDC0C3);
  static const labsLink = DC.linkBlue;
  /// The card's ground: dark grey at the left going to slate, with a green
  /// glow from its top right corner.
  static const labsGround = [Color(0xFF2A2D30), Color(0xFF323C45), Color(0xFF2F3840)];
  static const labsGlow = [Color(0xFF1E7B5B), Color(0x661E7B5B), Color(0x001E7B5B)];
  static const pending = Color(0xFF4F555A);
  static const beta = Color(0xFF3A3F44);
  // ── type ──
  static final h1 = F.t2.copyWith(
      fontSize: 20, fontWeight: FontWeight.w500, letterSpacing: -.2);
  static final q = F.t2.copyWith(
      fontSize: 27, fontWeight: FontWeight.w500, height: 1.3,
      letterSpacing: -.4);
  static final body = F.stBody.copyWith(fontSize: 15.2, height: 1.33);
  static final tour = F.t2.copyWith(
      fontSize: 24, fontWeight: FontWeight.w500, letterSpacing: -.3);
  static final big = F.t2.copyWith(
      fontSize: 27, fontWeight: FontWeight.w500, letterSpacing: -.4);
  static final sec = F.caps.copyWith(
      fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1.5);
  static final opt = F.caps.copyWith(
      fontSize: 12.5, fontWeight: FontWeight.w700, letterSpacing: 1.6);
  static final toggle = opt.copyWith(fontSize: 11.2);
  static final cardHead = tour.copyWith(fontSize: 17, letterSpacing: -.2);
  /// The labs empty card's own type, off the reference: a bold caps title,
  /// the words on a tight pitch, and a widely tracked link.
  static final labsTitle = F.caps.copyWith(
      fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: .3, height: 1.2);
  static final labsBody = F.dBody.copyWith(
      fontSize: 14.5, height: 1.33, fontWeight: FontWeight.w500, letterSpacing: 0);
  static final labsLinkText = F.caps.copyWith(
      fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 1.3, height: 1.2);
  static final cardBody = F.dBody.copyWith(fontSize: 14.5, height: 1.25);
  // The Health tab labs card: bold status chips, condensed counts and ring.
  static final pill = F.body.copyWith(
      fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.2);
  static final labCount = HM.value.copyWith(fontSize: 28);
  static final labRing = HM.value.copyWith(fontSize: 36);
  static final labRingCaps = F.caps.copyWith(
      fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.4);
  static final chipCaps = opt.copyWith(fontSize: 10.8, letterSpacing: 1.2);
  static final axis = F.stAxis.copyWith(fontSize: 10.5, fontWeight: FontWeight.w500);
  static final axisLg = F.stAxis.copyWith(fontSize: 11.5, fontWeight: FontWeight.w600);
  static final btn = F.caps.copyWith(
      fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 2);
  static final chip = F.body.copyWith(
      fontSize: 14, fontWeight: FontWeight.w500, letterSpacing: -.1);
  static final rowText = F.body.copyWith(
      fontSize: 14.5, fontWeight: FontWeight.w500, height: 1.25);
  static final rowSub = F.body.copyWith(
      fontSize: 12.5, fontWeight: FontWeight.w500, height: 1.3);
  static final day = F.body.copyWith(
      fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: -.2);
  static final tiny = F.body.copyWith(
      fontSize: 10, fontWeight: FontWeight.w600, height: 1.2);
  static final value = F.t2.copyWith(
      fontSize: 22, fontWeight: FontWeight.w600, letterSpacing: -.3);
  static final count = F.t2.copyWith(
      fontSize: 30, fontWeight: FontWeight.w600, letterSpacing: -.5);
}

/// ── ACHIEVEMENTS ── the badges, their grid and their page (lib/ui2/profile/
/// achievements.dart, achievement_badge.dart). Each badge tone is three
/// colours: the rim's light, the body's middle and the deep inside.
class ACH {
  /// A badge's glyph: the icon font's character at the badge's own size,
  /// painted with [fg].
  static TextStyle glyphStyle(IconData g, double size, Paint fg) => TextStyle(
    fontFamily: g.fontFamily,
    package: g.fontPackage,
    fontSize: size,
    height: 1,
    foreground: fg,
  );

  ACH._();

  // ── badge tones ──
  static const sleep = [Color(0xFFD5E0F7), Color(0xFF8496C8), Color(0xFF161D2C)];
  static const recovery = [Color(0xFF7DFF8C), Color(0xFF1FC23E), Color(0xFF07260F)];
  static const strain = [Color(0xFF7FD0FF), Color(0xFF1F8DFF), Color(0xFF081C36)];
  static const healthspan = [Color(0xFF9CF2E2), Color(0xFF26A893), Color(0xFF07231F)];
  static const other = [Color(0xFFCFC4FF), Color(0xFF7D69F2), Color(0xFF181236)];
  static const activity = [Color(0xFFA8C4FF), Color(0xFF5A78FF), Color(0xFF101839)];
  static const red = [Color(0xFFFF8A80), Color(0xFFE5312F), Color(0xFF2E0707)];
  static const bronze = [Color(0xFFF6CDB0), Color(0xFFB8775A), Color(0xFF2A1810)];
  static const silver = [Color(0xFFF4F7FA), Color(0xFF9BA6B2), Color(0xFF1C2126)];
  static const gold = [Color(0xFFFFE7A8), Color(0xFFD4A13C), Color(0xFF2E2008)];
  static const prism = [Color(0xFFF1EBFF), Color(0xFFB09BFF), Color(0xFF1F1838)];
  static const locked = [Color(0xFF4A5056), Color(0xFF24282C), Color(0xFF080A0C)];

  // ── the badge's own colours ──
  static const glyph = Color(0xFFFFFFFF);
  static const glyphShade = Color(0xFF9AA3AD);
  static const lockTop = Color(0xFF7B8187);
  static const lockFoot = Color(0xFF41464B);
  static const lockKey = Color(0xFF26292D);
  static const shadow = Color(0xCC000000);
  static const hole = Color(0xFF040506);

  // ── rarity pyramid ──
  static const pyramidStep = Color(0xFF545B62);
  static const pyramidStepLow = Color(0xFF383E44);
  static const rare = Color(0xFFE8ECF0);
  static const epic = Color(0xFFA48BFF);
  static const legendary = Color(0xFFC6B5FF);
  static const legendaryGlow = Color(0x997C5CFF);

  // ── page ──
  static const page = Color(0xFF14191D);
  static const pageTop = Color(0xFF263038);
  static const chip = Color(0xFF2A3136);
  static const chipOn = Color(0xFFFFFFFF);
  static const chipInk = Color(0xFFFFFFFF);
  static const chipOnInk = Color(0xFF0F1014);
  static const rule = Color(0xFF2C3338);
  static const statRule = Color(0xFF353C42);
  static const sub = Color(0xFFA2A9AF);
  static const lockedNum = Color(0xFF5E6368);
  static const card = Color(0xFF1E252A);
  static const track = Color(0xFF353D43);

  // ── sizes (dp) ──
  /// The badge in the grid, the profile row, the milestones and the page.
  static const grid = 76.0;
  static const row = 60.0;
  static const mile = 44.0;
  static const hero = 224.0;
  /// The count's height as a share of the badge, and how far it climbs onto it.
  static const numShare = .42;
  static const numLift = .26;
  static const chipH = 34.0;
  static const statH = 64.0;

  // ── type ──
  static final stat = LV.numeral(32, color: DC.pure);
  static final statLabel = F.body.copyWith(fontSize: 14, fontWeight: FontWeight.w500);
  static final chipText = F.body.copyWith(fontSize: 14.5, fontWeight: FontWeight.w600);
  static final section = F.caps.copyWith(
      fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.8);
  static final name = F.body.copyWith(
      fontSize: 14, fontWeight: FontWeight.w600, height: 1.2);
  static final under = F.body.copyWith(
      fontSize: 12.5, fontWeight: FontWeight.w500, height: 1.25);
  static final heroName = F.body.copyWith(
      fontSize: 26, fontWeight: FontWeight.w700, height: 1.15, letterSpacing: -.3);
  static final heroLine = F.body.copyWith(
      fontSize: 15.5, fontWeight: FontWeight.w500, height: 1.35);
  static final rarity = F.body.copyWith(
      fontSize: 17, fontWeight: FontWeight.w700, height: 1.1);
  static final rarityCaps = F.caps.copyWith(
      fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 1.6);
  static final heading = F.body.copyWith(
      fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -.2);
  static final toNext = F.body.copyWith(
      fontSize: 12.5, fontWeight: FontWeight.w500, height: 1.3);
  static final toNextBold = F.body.copyWith(
      fontSize: 12.5, fontWeight: FontWeight.w700, height: 1.3);
  static final date = F.body.copyWith(fontSize: 12.5, fontWeight: FontWeight.w500);
}
