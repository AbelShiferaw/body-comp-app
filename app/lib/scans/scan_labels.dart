import 'package:app_scans/app_scans.dart';
import 'package:app_ui/app_ui.dart';
import 'package:body_comp/home/home_summary.dart';
import 'package:body_comp/l10n/l10n.dart';
import 'package:body_comp/scans/scan_numbers.dart';
import 'package:material_ui/material_ui.dart';

/// Localized names for scan parts the Scans screens show.
extension ScanLabels on AppLocalizations {
  String scanSource(ScanSource source) => switch (source) {
    ScanSource.bodyspec => scanSourceBodyspec,
    ScanSource.fitnescity => scanSourceFitnescity,
    ScanSource.pdf => scanSourcePdf,
    ScanSource.manual => scanSourceManual,
  };

  String region(BodyRegion region) => switch (region) {
    BodyRegion.leftArm => regionLeftArm,
    BodyRegion.rightArm => regionRightArm,
    BodyRegion.trunk => regionTrunk,
    BodyRegion.leftLeg => regionLeftLeg,
    BodyRegion.rightLeg => regionRightLeg,
    BodyRegion.android => regionAndroid,
    BodyRegion.gynoid => regionGynoid,
    BodyRegion.head => regionHead,
  };

  String boneSite(String site) => switch (site) {
    'total' => boneSiteTotal,
    'spine' => boneSiteSpine,
    _ => humanizeKey(site),
  };

  String percentileMetric(String metric) => switch (metric) {
    'body_fat_pct' => percentileBodyFat,
    'lean_mass_index' => percentileLeanMassIndex,
    _ => humanizeKey(metric),
  };

  String rmrFormula(String formula) => switch (formula) {
    'cunningham' => rmrCunningham,
    'katch_mcardle' => rmrKatchMcArdle,
    'mifflin_st_jeor' => rmrMifflinStJeor,
    'harris_benedict' => rmrHarrisBenedict,
    _ => humanizeKey(formula),
  };

  /// "▼ 1.3 pts", "▲ 2.1 lb" or "no change" at the shown precision, or null
  /// when there is nothing to compare with.
  String? change(
    HeadlineStat stat, {
    required int digits,
    double scale = 1,
    String? unit,
  }) {
    final shown = stat.shownChange(digits: digits, scale: scale);
    if (shown == null) return null;
    if (shown == 0) return scanNoChange;
    final sign = shown < 0 ? '▼ ' : '▲ ';
    final value = shown.abs().toStringAsFixed(digits);
    return unit == null
        ? scanChangePoints(sign, value)
        : scanChangeUnit(sign, value, unit);
  }
}

/// Whether a change is good news, for MetricTile: true (lean colour), false
/// (fat colour) or null (no change, or nothing to judge).
bool? changeIsGood(
  HeadlineStat stat, {
  required int digits,
  double scale = 1,
}) => switch (stat.trend(digits: digits, scale: scale)) {
  Trend.better => true,
  Trend.worse => false,
  Trend.flat => null,
};

/// The colour of a change, by meaning.
Color changeColor(BuildContext context, bool? good) {
  final tokens = context.tokens;
  return switch (good) {
    true => tokens.lean,
    false => tokens.fat,
    null => tokens.textSecondary,
  };
}
