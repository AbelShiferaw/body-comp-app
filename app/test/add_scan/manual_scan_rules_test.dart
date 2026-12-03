import 'package:app_scans/app_scans.dart';
import 'package:body_comp/add_scan/manual_scan_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final today = DateTime(2026, 11, 30, 20);
  ManualScanEntry entry({
    DateTime? on,
    double weight = 70,
    double pct = 10,
    double lean = 60,
    Map<BodyRegion, RegionEntry> regions = const {},
  }) => ManualScanEntry(
    scannedOn: on ?? DateTime(2026, 11, 8),
    weightKg: weight,
    bodyFatPct: pct,
    leanKg: lean,
    regions: regions,
  );

  test('a plausible entry has no problems', () {
    expect(ManualScanRules.check(entry(), today: today), isEmpty);
    expect(ManualScanRules.check(entry(on: today), today: today), isEmpty);
  });

  test('each check, as the server makes it', () {
    Set<ManualScanProblem> problems(ManualScanEntry e) =>
        ManualScanRules.check(e, today: today);
    expect(
      problems(entry(weight: 15, lean: 10)),
      contains(ManualScanProblem.weightOutOfRange),
    );
    expect(
      problems(entry(pct: 1)),
      contains(ManualScanProblem.bodyFatOutOfRange),
    );
    expect(problems(entry(lean: 66)), {ManualScanProblem.leanDoesNotFit});
    expect(problems(entry(lean: 10)), {ManualScanProblem.leanDoesNotFit});
    expect(
      problems(
        entry(regions: const {BodyRegion.trunk: (leanKg: 28, fatKg: 2)}),
      ),
      {ManualScanProblem.someRegionsMissing},
    );
    expect(problems(entry(on: DateTime(2026, 12))), {
      ManualScanProblem.inTheFuture,
    });
  });
}
