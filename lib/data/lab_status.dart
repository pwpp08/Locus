// WHOOP-style rating of a lab value: Optimal / Sufficient / Out of Range.
//
// The reference interval in lab_catalogue.dart is "typical"; inside it, a
// narrower band is commonly cited as the target ("optimal"). A value in that
// band reads Optimal, one in the reference interval but outside the band reads
// Sufficient, and one outside the reference interval reads Out of Range.
//
// The bands are the commonly published targets for each marker (lipid,
// glycaemic and thyroid targets from the usual clinical guidance; vitamin D,
// ferritin and B12 from the deficiency literature). They are a display aid,
// exactly like the reference interval, and never a diagnosis: the interval on
// the person's own report is the one that applies to them.

import 'lab_catalogue.dart';

enum LabStatus { optimal, sufficient, outOfRange, noData }

extension LabStatusLabel on LabStatus {
  String get label => switch (this) {
        LabStatus.optimal => 'Optimal',
        LabStatus.sufficient => 'Sufficient',
        LabStatus.outOfRange => 'Out of Range',
        LabStatus.noData => 'No Data Available',
      };
}

/// The commonly cited target band per marker, in the marker's own unit.
/// Sex-specific entries win over an `any` entry, as for [LabMarker.rangeFor].
const kLabOptimal = <String, List<LabRefRange>>{
  'hemoglobin': [
    LabRefRange(low: 14.0, high: 17.0, scope: LabRefScope.male),
    LabRefRange(low: 12.5, high: 15.0, scope: LabRefScope.female),
  ],
  'hematocrit': [
    LabRefRange(low: 41.0, high: 48.0, scope: LabRefScope.male),
    LabRefRange(low: 37.0, high: 44.0, scope: LabRefScope.female),
  ],
  'ferritin': [
    LabRefRange(low: 50, high: 150, scope: LabRefScope.male),
    LabRefRange(low: 40, high: 150, scope: LabRefScope.female),
  ],
  'transferrin_saturation': [LabRefRange(low: 25, high: 45)],
  'hba1c': [LabRefRange(low: 4.0, high: 5.3)],
  'glucose_fasting': [LabRefRange(low: 72, high: 90)],
  'insulin_fasting': [LabRefRange(low: 2.6, high: 8.0)],
  'cholesterol_total': [LabRefRange(low: 0, high: 180)],
  'ldl': [LabRefRange(low: 0, high: 100)],
  'hdl': [
    LabRefRange(low: 50, high: 200, scope: LabRefScope.male),
    LabRefRange(low: 60, high: 200, scope: LabRefScope.female),
  ],
  'triglycerides': [LabRefRange(low: 0, high: 100)],
  'apob': [LabRefRange(low: 0, high: 80)],
  'tsh': [LabRefRange(low: 0.5, high: 2.5)],
  'free_t4': [LabRefRange(low: 1.0, high: 1.6)],
  'testosterone_total': [
    LabRefRange(low: 500, high: 900, scope: LabRefScope.male),
    LabRefRange(low: 25, high: 60, scope: LabRefScope.female),
  ],
  'cortisol_am': [LabRefRange(low: 10, high: 20)],
  'vitamin_d': [LabRefRange(low: 40, high: 60)],
  'vitamin_b12': [LabRefRange(low: 400, high: 900)],
  'folate': [LabRefRange(low: 5.4, high: 20.0)],
  'magnesium': [LabRefRange(low: 2.0, high: 2.2)],
  'crp_hs': [LabRefRange(low: 0, high: 1.0)],
  'alt': [
    LabRefRange(low: 7, high: 33, scope: LabRefScope.male),
    LabRefRange(low: 7, high: 25, scope: LabRefScope.female),
  ],
  'ast': [LabRefRange(low: 8, high: 30)],
  'creatinine': [
    LabRefRange(low: 0.74, high: 1.35, scope: LabRefScope.male),
    LabRefRange(low: 0.59, high: 1.04, scope: LabRefScope.female),
  ],
  'egfr': [LabRefRange(low: 90, high: 200)],
};

LabRefRange? _pick(List<LabRefRange> ranges, String? sex) {
  LabRefRange? fallback;
  for (final r in ranges) {
    if (r.scope == LabRefScope.any) {
      fallback ??= r;
    } else if (r.appliesTo(sex)) {
      return r;
    }
  }
  return fallback;
}

extension LabMarkerStatus on LabMarker {
  /// The target band for [sex]; for a marker with none (a custom one), the
  /// reference interval itself, so in range reads Optimal.
  LabRefRange? optimalFor(String? sex) =>
      _pick(kLabOptimal[key] ?? const [], sex) ?? rangeFor(sex);

  /// Where [value] sits. A marker with no reference interval has no opinion:
  /// [LabStatus.noData] rather than a guess.
  LabStatus status(double? value, {String? sex}) {
    if (value == null) return LabStatus.noData;
    final ref = rangeFor(sex);
    if (ref == null) return LabStatus.noData;
    if (optimalFor(sex)?.contains(value) ?? false) return LabStatus.optimal;
    if (ref.contains(value)) return LabStatus.sufficient;
    return LabStatus.outOfRange;
  }
}

/// What each marker is and why it is worth knowing, for the biomarker page's
/// "Learn about" section.
const kLabAbout = <String, (String, String)>{
  'hemoglobin': (
    'Haemoglobin is the protein in red blood cells that carries oxygen from your lungs to your muscles and organs.',
    'Low haemoglobin limits how much oxygen reaches working muscle, so it shows up as fatigue and a lower ceiling in hard efforts.'
  ),
  'hematocrit': (
    'Haematocrit is the share of your blood volume made up of red blood cells.',
    'It moves with hydration and altitude, and together with haemoglobin it shows how much oxygen your blood can carry.'
  ),
  'ferritin': (
    'Ferritin is the protein that stores iron; its level in the blood reflects how much iron your body has in reserve.',
    'Iron stores run down before haemoglobin falls, so ferritin is the early sign of low iron, common in endurance athletes and people who menstruate.'
  ),
  'transferrin_saturation': (
    'Transferrin saturation is how full the iron-carrying protein transferrin is with iron.',
    'It shows how much iron is available to your tissues right now, alongside the picture of the stores that ferritin gives.'
  ),
  'hba1c': (
    'HbA1c measures how much sugar is attached to your haemoglobin: an average of your blood sugar over the last two to three months.',
    'It is the steadiest picture of how your body handles carbohydrate, and it changes slowly with diet, training and sleep.'
  ),
  'glucose_fasting': (
    'Fasting glucose is the amount of sugar in your blood after at least eight hours without food.',
    'It is a snapshot of how well your body keeps blood sugar steady at rest.'
  ),
  'insulin_fasting': (
    'Fasting insulin is the level of the hormone that moves sugar from your blood into your cells, measured after a fast.',
    'A high fasting insulin can show your body working harder to keep blood sugar normal, before glucose itself changes.'
  ),
  'cholesterol_total': (
    'Total cholesterol is the sum of the cholesterol carried in all your lipoproteins.',
    'It is a broad view of your lipids; the split between LDL and HDL says more than the total.'
  ),
  'ldl': (
    'LDL cholesterol is the cholesterol carried by low-density lipoproteins.',
    'LDL particles can build up in artery walls over years, so it is the main lipid tracked for heart health.'
  ),
  'hdl': (
    'HDL cholesterol is the cholesterol carried by high-density lipoproteins, which move cholesterol back to the liver.',
    'Higher HDL goes with lower cardiovascular risk, and regular aerobic training tends to raise it.'
  ),
  'triglycerides': (
    'Triglycerides are the main form of fat in your blood, an energy store your body draws on.',
    'They rise with refined carbohydrate, alcohol and inactivity, and fall with training.'
  ),
  'apob': (
    'Apolipoprotein B is the protein on every LDL-type particle, so it counts the particles rather than the cholesterol in them.',
    'Particle number tracks heart risk more closely than LDL cholesterol alone.'
  ),
  'tsh': (
    'TSH is the pituitary hormone that tells your thyroid how much hormone to make.',
    'Your thyroid sets your metabolic rate, so it shapes energy, body temperature and recovery.'
  ),
  'free_t4': (
    'Free T4 is the thyroid hormone circulating unbound in your blood, ready to be used.',
    'Read with TSH, it shows whether your thyroid is producing what your body asks for.'
  ),
  'testosterone_total': (
    'Total testosterone is all the testosterone in your blood, bound and free.',
    'It supports muscle, bone, mood and libido in every body, and dips with overtraining and short sleep.'
  ),
  'cortisol_am': (
    'Morning cortisol is the stress hormone measured near its daily peak, shortly after waking.',
    'Cortisol rises to get you going in the morning; a level far from typical can reflect stress, sleep or training load.'
  ),
  'vitamin_d': (
    'Vitamin D (25-hydroxy) is the stored form of the vitamin D your body makes from sunlight and gets from food.',
    'It supports bone, muscle function and immunity, and runs low in winter and indoors.'
  ),
  'vitamin_b12': (
    'Vitamin B12 is a vitamin needed to make red blood cells and keep nerves healthy.',
    'Low B12 can cause fatigue, and it is more likely on a plant-based diet.'
  ),
  'folate': (
    'Folate is a B vitamin needed to make DNA and red blood cells.',
    'It matters for energy, and especially before and during pregnancy.'
  ),
  'magnesium': (
    'Magnesium is a mineral used in hundreds of reactions, from muscle contraction to energy production.',
    'Low magnesium can show up as cramps, poor sleep and fatigue; sweat losses raise what athletes need.'
  ),
  'crp_hs': (
    'High-sensitivity CRP is a protein the liver releases when there is inflammation in the body.',
    'A raised CRP after an illness or a hard block of training is common; a lasting one is worth knowing about.'
  ),
  'alt': (
    'ALT is an enzyme found mostly in the liver.',
    'It rises when liver cells are stressed; hard training can lift it for a few days too.'
  ),
  'ast': (
    'AST is an enzyme found in the liver and in muscle.',
    'Because muscle holds it as well, a hard workout can raise AST for a few days.'
  ),
  'creatinine': (
    'Creatinine is a waste product of muscle metabolism, cleared by the kidneys.',
    'It is used to estimate kidney function, and reads higher in people with more muscle.'
  ),
  'egfr': (
    'eGFR is an estimate of how much blood your kidneys filter each minute, worked out from creatinine.',
    'It is the standard measure of kidney function.'
  ),
};
