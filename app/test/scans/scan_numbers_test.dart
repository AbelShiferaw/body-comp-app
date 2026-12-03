import 'package:app_scans/app_scans.dart';
import 'package:body_comp/home/home_summary.dart';
import 'package:body_comp/profile/domain/profile.dart';
import 'package:body_comp/scans/scan_numbers.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_scans.dart';

void main() {
  test('masses show in pounds by default and kilograms in metric', () {
    expect(formatMass(66000, Units.imperial), '145.5');
    expect(formatMass(66000, Units.metric), '66.0');
    expect(formatVisceral(300, Units.imperial), '0.66');
    expect(formatVisceral(300, Units.metric), '300');
  });

  test('weight is the DEXA total mass, not the stored intake weight', () {
    final scan = sampleScans().first;
    expect(totalMassG(scan), 10000 + 66000 + 3500);
    // The same account weight on every scan must not hide the real change.
    final withIntake = Scan(
      id: scan.id,
      source: scan.source,
      providerScanId: scan.providerScanId,
      scannedAt: scan.scannedAt,
      status: scan.status,
      normalizerVersion: scan.normalizerVersion,
      photoPairStatus: scan.photoPairStatus,
      weightG: 68000,
      fatG: 10000,
      leanG: 66000,
      boneG: 3500,
    );
    expect(totalMassG(withIntake), 79500);
    final noMasses = Scan(
      id: scan.id,
      source: scan.source,
      providerScanId: scan.providerScanId,
      scannedAt: scan.scannedAt,
      status: scan.status,
      normalizerVersion: scan.normalizerVersion,
      photoPairStatus: scan.photoPairStatus,
      weightG: 68000,
    );
    expect(totalMassG(noMasses), 68000);
  });

  test('the previous scan is the newest readable one before it', () {
    final scans = [...sampleScans(), unreadableScan()];
    final latest = scans.firstWhere((s) => s.id == 'scan-3');
    // The unreadable Oct scan sits between Nov and Aug and is skipped.
    expect(previousScan(scans, latest)?.id, 'scan-2');
    expect(
      previousScan(scans, scans.firstWhere((s) => s.id == 'scan-1')),
      isNull,
    );
  });

  test('changes are judged by meaning', () {
    final [latest, previous, _] = sampleScans();
    final fat = compareStat(
      latest,
      previous,
      (s) => s.bodyFatPct,
      lowerIsBetter: true,
    );
    expect(fat.change, closeTo(-1.3, 1e-9));
    expect(fat.trend(digits: 1), Trend.better);
    final lean = compareStat(
      latest,
      previous,
      (s) => s.leanG,
      lowerIsBetter: false,
    );
    expect(lean.trend(digits: 1), Trend.better);
    final first = compareStat(
      latest,
      null,
      (s) => s.leanG,
      lowerIsBetter: false,
    );
    expect(first.change, isNull);
  });

  test('provider keys read as words', () {
    expect(humanizeKey('lean_mass_index'), 'Lean mass index');
    expect(humanizeKey('left-hip'), 'Left hip');
  });

  test('RMR keeps numbers only, sorted by formula', () {
    expect(
      rmrEstimates({
        'mifflin': 1810,
        'cunningham': 1928.4,
        'note': 'x',
        'z': 0,
      }),
      [('cunningham', 1928), ('mifflin', 1810)],
    );
    expect(rmrEstimates(null), isEmpty);
  });
}
