import 'package:app_scans/app_scans.dart';
import 'package:body_comp/home/home_summary.dart';
import 'package:body_comp/profile/domain/profile.dart';
import 'package:body_mapping/body_mapping.dart' show Mass;

/// How a mass in grams is shown in [units]: pounds (the default) or
/// kilograms, to one decimal. Pure, so it is unit tested without widgets.
String formatMass(num grams, Units units, {int digits = 1}) =>
    (grams / 1000 * _perKg(units)).toStringAsFixed(digits);

/// Visceral fat is small, so it gets more precision: hundredths of a pound,
/// or whole grams in metric.
String formatVisceral(num grams, Units units) => units == Units.imperial
    ? formatMass(grams, units, digits: 2)
    : grams.toStringAsFixed(0);

double _perKg(Units units) => units == Units.imperial ? Mass.lbPerKg : 1;

/// The scan's weight: its DEXA total mass (fat + lean + bone), which is what
/// the scanner measured that day. The stored weight is the fallback: scans
/// imported before Dec 1 hold the BodySpec account's intake weight there,
/// the same number on every scan.
int? totalMassG(Scan scan) {
  if (scan case Scan(:final fatG?, :final leanG?, :final boneG?)) {
    return fatG + leanG + boneG;
  }
  return scan.weightG;
}

/// The scan just before [scan] that can be compared with it: the newest
/// readable scan older than it, or null. [scans] in any order.
Scan? previousScan(List<Scan> scans, Scan scan) {
  Scan? best;
  for (final s in scans) {
    if (!s.drawable || !s.scannedAt.isBefore(scan.scannedAt)) continue;
    if (best == null || s.scannedAt.isAfter(best.scannedAt)) best = s;
  }
  return best;
}

/// One number of a scan with its change since [previous], judged by what it
/// means (less fat is better, more lean is better).
HeadlineStat compareStat(
  Scan scan,
  Scan? previous,
  num? Function(Scan) read, {
  required bool lowerIsBetter,
}) {
  final value = read(scan)?.toDouble();
  final before = previous == null ? null : read(previous)?.toDouble();
  return HeadlineStat(
    value: value,
    lowerIsBetter: lowerIsBetter,
    change: value != null && before != null ? value - before : null,
  );
}

/// Regions in the order a DEXA report lists them: arms, trunk, legs, then
/// the android/gynoid split, then the derived head.
const List<BodyRegion> regionOrder = [
  BodyRegion.leftArm,
  BodyRegion.rightArm,
  BodyRegion.trunk,
  BodyRegion.leftLeg,
  BodyRegion.rightLeg,
  BodyRegion.android,
  BodyRegion.gynoid,
  BodyRegion.head,
];

/// A provider key such as `lean_mass_index` as words ("Lean mass index"),
/// for keys the app has no translation for yet.
String humanizeKey(String key) {
  final words = key.replaceAll(RegExp('[_-]+'), ' ').trim();
  if (words.isEmpty) return key;
  return words[0].toUpperCase() + words.substring(1);
}

/// Resting metabolic rate estimates as (formula, kcal per day), skipping
/// anything that is not a number. Sorted by formula so the list is stable.
List<(String, int)> rmrEstimates(Map<String, Object?>? rmr) {
  final entries = [...?rmr?.entries]..sort((a, b) => a.key.compareTo(b.key));
  return [
    for (final MapEntry(:key, :value) in entries)
      if (value is num && value > 0) (key, value.round()),
  ];
}
