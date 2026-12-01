import 'package:body_mapping/body_mapping.dart';
import 'package:test/test.dart';

void main() {
  group('ShapeReference.splitTotals', () {
    for (final ref in [ShapeReference.male, ShapeReference.female]) {
      test('keeps the totals, less the head, in proportion', () {
        final regions = ref.splitTotals(leanKg: 60, fatKg: 12);
        final lean = regions.values.fold<double>(0, (s, m) => s + m.leanKg);
        final fat = regions.values.fold<double>(0, (s, m) => s + m.fatKg);
        expect(lean, closeTo(60 * 0.93, 1e-9));
        expect(fat, closeTo(12 * 0.92, 1e-9));
        expect(regions.keys, BodyRegion.values);
        final trunkToLeg =
            regions[BodyRegion.trunk]!.leanKg /
            regions[BodyRegion.leftLeg]!.leanKg;
        expect(trunkToLeg, closeTo(ref.trunk.leanKg / ref.leg.leanKg, 1e-9));
      });
    }

    test("the reference's own totals give back its regions", () {
      const ref = ShapeReference.male;
      final regionsLean = BodyRegion.values.fold<double>(
        0,
        (s, r) => s + ref.massFor(r).leanKg,
      );
      final regionsFat = BodyRegion.values.fold<double>(
        0,
        (s, r) => s + ref.massFor(r).fatKg,
      );
      final regions = ref.splitTotals(
        leanKg: regionsLean / (1 - ShapeReference.headLeanShare),
        fatKg: regionsFat / (1 - ShapeReference.headFatShare),
      );
      expect(
        regions[BodyRegion.leftArm]!.leanKg,
        closeTo(ref.arm.leanKg, 1e-9),
      );
      expect(regions[BodyRegion.trunk]!.fatKg, closeTo(ref.trunk.fatKg, 1e-9));
    });
  });
}
