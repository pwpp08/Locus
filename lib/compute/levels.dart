// LEVELS: thirty steps up a person's recoveries. One recovery is one day that
// has a recovery score; level 1 is where everyone starts, and each level asks
// for a fixed count of recoveries. The levels are named for ten materials,
// from carbon at the bottom to diamond at the top. Pure: the screens read it
// (the count itself is read in ui2/profile/levels_screen.dart).

/// The recoveries each level asks for; index 0 is level 1.
const kLevelThresholds = <int>[
  0, 4, 7, 14, 21, 30, 40, 50, 65, 80, 100, 125, 150, 200, 250, //
  300, 400, 500, 650, 800, 1000, 1200, 1400, 1600, 1800, 2000, 2250, 2500,
  2750, 3000,
];

/// The top level.
const kMaxLevel = 30;

/// The ten materials, in the order a person climbs them.
enum LevelMaterial {
  carbon('Carbon', 0),
  iron('Iron', 0),
  steel('Steel', 0),
  gunmetal('Gunmetal', 0),
  titanium('Titanium', 0),
  bronze('Bronze', 1),
  silver('Silver', 2),
  gold('Gold', 3),
  platinum('Platinum', 4),
  diamond('Diamond', 5);

  const LevelMaterial(this.label, this.stars);

  /// "Bronze".
  final String label;

  /// The stars a level of this material carries on its ring; none for the
  /// first five materials, which have no ring.
  final int stars;

  /// Whether the badge is drawn in a ring.
  bool get ringed => stars > 0;
}

/// The material of [level] (1 to 30; out of range is clamped).
LevelMaterial materialOf(int level) {
  final l = level.clamp(1, kMaxLevel);
  if (l <= 5) return LevelMaterial.values[l - 1];
  if (l <= 10) return LevelMaterial.bronze;
  if (l <= 15) return LevelMaterial.silver;
  if (l <= 20) return LevelMaterial.gold;
  if (l <= 25) return LevelMaterial.platinum;
  return LevelMaterial.diamond;
}

/// The stars on [level]'s ring: 0 for levels 1 to 5, then 1 bronze, 2 silver,
/// 3 gold, 4 platinum and 5 diamond.
int starsOf(int level) => materialOf(level).stars;

/// The recoveries [level] asks for.
int thresholdOf(int level) => kLevelThresholds[level.clamp(1, kMaxLevel) - 1];

/// The level a person with [recoveries] recoveries is on.
int levelFor(int recoveries) {
  var level = 1;
  for (var i = 1; i < kMaxLevel; i++) {
    if (recoveries >= kLevelThresholds[i]) level = i + 1;
  }
  return level;
}

/// The recoveries the next level asks for; null on the top level.
int? nextThreshold(int recoveries) {
  final l = levelFor(recoveries);
  return l >= kMaxLevel ? null : thresholdOf(l + 1);
}

/// How far from this level to the next, 0 to 1; 1 on the top level.
double levelProgress(int recoveries) {
  final l = levelFor(recoveries);
  if (l >= kMaxLevel) return 1;
  final from = thresholdOf(l), to = thresholdOf(l + 1);
  return ((recoveries - from) / (to - from)).clamp(0.0, 1.0);
}

/// Where a person stands.
class LevelStanding {
  const LevelStanding(this.recoveries);

  final int recoveries;

  int get level => levelFor(recoveries);
  LevelMaterial get material => materialOf(level);
  double get progress => levelProgress(recoveries);
  int? get next => nextThreshold(recoveries);
  bool get isTop => level >= kMaxLevel;

  /// Recoveries still needed for the next level; 0 on the top level.
  int get toNext => next == null ? 0 : next! - recoveries;
}
