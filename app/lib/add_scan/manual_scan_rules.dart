import 'package:app_scans/app_scans.dart';

/// What can be wrong with a typed-in scan. Mirrors the server's `manual-n1`
/// checks so the form catches them before saving.
enum ManualScanProblem {
  weightOutOfRange,
  bodyFatOutOfRange,
  leanDoesNotFit,
  someRegionsMissing,
  inTheFuture,
}

/// The regions a report prints, in the order the form shows them. The head
/// is derived on the server.
const List<BodyRegion> manualRegions = [
  BodyRegion.leftArm,
  BodyRegion.rightArm,
  BodyRegion.trunk,
  BodyRegion.leftLeg,
  BodyRegion.rightLeg,
  BodyRegion.android,
  BodyRegion.gynoid,
];

abstract final class ManualScanRules {
  static const minWeightKg = 20.0;
  static const maxWeightKg = 350.0;
  static const minBodyFatPct = 2.0;
  static const maxBodyFatPct = 70.0;

  static bool weightOk(double kg) => kg >= minWeightKg && kg <= maxWeightKg;

  static bool bodyFatOk(double pct) =>
      pct >= minBodyFatPct && pct <= maxBodyFatPct;

  /// Fat and lean fit inside the weight (2% slack for rounding on the
  /// report), and lean is more than a sliver of it.
  static bool leanFits({
    required double weightKg,
    required double bodyFatPct,
    required double leanKg,
  }) {
    final fat = weightKg * bodyFatPct / 100;
    return fat + leanKg <= weightKg * 1.02 && leanKg >= weightKg * 0.2;
  }

  /// Every problem with [entry], none when it can be saved. [today] is the
  /// user's calendar day.
  static Set<ManualScanProblem> check(
    ManualScanEntry entry, {
    required DateTime today,
  }) => {
    if (!weightOk(entry.weightKg)) ManualScanProblem.weightOutOfRange,
    if (!bodyFatOk(entry.bodyFatPct)) ManualScanProblem.bodyFatOutOfRange,
    if (!leanFits(
      weightKg: entry.weightKg,
      bodyFatPct: entry.bodyFatPct,
      leanKg: entry.leanKg,
    ))
      ManualScanProblem.leanDoesNotFit,
    if (entry.regions.isNotEmpty &&
        !manualRegions.every(entry.regions.containsKey))
      ManualScanProblem.someRegionsMissing,
    if (DateTime(
      entry.scannedOn.year,
      entry.scannedOn.month,
      entry.scannedOn.day,
    ).isAfter(DateTime(today.year, today.month, today.day)))
      ManualScanProblem.inTheFuture,
  };
}
