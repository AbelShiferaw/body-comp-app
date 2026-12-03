import 'package:body_comp/home/home_summary.dart';
import 'package:body_comp/progress/progress_summary.dart';
import 'package:body_mapping/body_mapping.dart';
import 'package:body_mapping/fixtures.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final first = sampleTimeline.first;
  final latest = sampleTimeline.last;

  group('PairChanges', () {
    test('changes run from the earlier scan to the later one', () {
      final c = PairChanges.of(first, latest);
      expect(c.bodyFat.value, latest.bodyFatPct);
      expect(
        c.bodyFat.change,
        closeTo(latest.bodyFatPct - first.bodyFatPct, 1e-9),
      );
      expect(
        c.fatKg.change,
        closeTo(latest.totalFatKg - first.totalFatKg, 1e-9),
      );
      expect(c.visceralG.change, -280);
    });

    test('colors by meaning: less fat and more lean are both better', () {
      final c = PairChanges.of(first, latest);
      expect(c.bodyFat.trend(digits: 1), Trend.better);
      expect(c.fatKg.trend(digits: 1), Trend.better);
      expect(c.visceralG.trend(digits: 0), Trend.better);
      expect(c.leanKg.trend(digits: 1), Trend.better);
      // Backwards in time, the same changes are bad news.
      final back = PairChanges.of(latest, first);
      expect(back.fatKg.trend(digits: 1), Trend.worse);
      expect(back.leanKg.trend(digits: 1), Trend.worse);
    });

    test('a missing visceral number has no change', () {
      final noVisceral = syntheticScan(
        id: 'x',
        scannedAt: DateTime.utc(2026, 12),
        sex: Sex.male,
        heightCm: 178,
        arm: (4, 0.7),
        leg: (11, 2.4),
        trunk: (31, 6),
        android: (3.3, 1),
        gynoid: (8, 2.2),
        visceralFatG: null,
      );
      expect(PairChanges.of(latest, noVisceral).visceralG.change, isNull);
    });
  });

  group('milestonesFor', () {
    bool reached(List<Milestone> ms, MilestoneKind kind, double amount) =>
        ms.firstWhere((m) => m.kind == kind && m.amount == amount).reached;

    test('counts real changes between the first and latest DEXA scans', () {
      // Sample: about −7 pts body fat, +2.9 kg lean, −280 g visceral, 3 scans.
      final ms = milestonesFor(sampleTimeline, imperial: false);
      expect(ms, hasLength(6));
      expect(reached(ms, MilestoneKind.leanUp, 1), isTrue);
      expect(reached(ms, MilestoneKind.bodyFatDown, 1), isTrue);
      expect(reached(ms, MilestoneKind.bodyFatDown, 3), isTrue);
      expect(reached(ms, MilestoneKind.visceralDown, 100), isTrue);
      expect(reached(ms, MilestoneKind.scans, 4), isFalse);
    });

    test('pounds get round pound thresholds', () {
      final ms = milestonesFor(sampleTimeline, imperial: true);
      expect(
        ms.where((m) => m.kind == MilestoneKind.leanUp).map((m) => m.amount),
        [2, 5],
      );
      expect(
        ms.firstWhere((m) => m.kind == MilestoneKind.visceralDown).amount,
        0.25,
      );
    });

    test('one scan reaches nothing that needs a change', () {
      final ms = milestonesFor([first], imperial: false);
      expect(ms.where((m) => m.reached), isEmpty);
    });

    test('photo estimates do not count', () {
      final estimate = syntheticScan(
        id: 'est',
        scannedAt: DateTime.utc(2026, 12),
        sex: Sex.male,
        heightCm: 178,
        arm: (5, 0.2),
        leg: (13, 1),
        trunk: (35, 2),
        android: (3.5, 0.3),
        gynoid: (8.5, 1),
        visceralFatG: 50,
      ).copyWith(isEstimate: true);
      final withEstimate = milestonesFor([first, estimate], imperial: false);
      expect(withEstimate.where((m) => m.reached), isEmpty);
    });
  });
}
