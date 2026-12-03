import 'package:body_comp/home/home_summary.dart';
import 'package:body_mapping/body_mapping.dart';
import 'package:flutter/foundation.dart';

/// The change cards on Progress: each number on the later scan of the
/// compared pair, with its change since the earlier one. Pure, so it is
/// unit tested without widgets.
@immutable
class PairChanges {
  const new({
    required this.bodyFat,
    required this.leanKg,
    required this.fatKg,
    required this.visceralG,
    required this.from,
    required this.to,
  });

  factory of(BodyScan from, BodyScan to) {
    HeadlineStat stat(
      double? Function(BodyScan) read, {
      required bool lowerIsBetter,
    }) {
      final after = read(to);
      final before = read(from);
      return HeadlineStat(
        value: after,
        lowerIsBetter: lowerIsBetter,
        change: after != null && before != null ? after - before : null,
      );
    }

    return PairChanges(
      from: from,
      to: to,
      bodyFat: stat((s) => s.bodyFatPct, lowerIsBetter: true),
      leanKg: stat((s) => s.totalLeanKg, lowerIsBetter: false),
      fatKg: stat((s) => s.totalFatKg, lowerIsBetter: true),
      visceralG: stat((s) => s.visceralFatG, lowerIsBetter: true),
    );
  }

  final BodyScan from;
  final BodyScan to;
  final HeadlineStat bodyFat;
  final HeadlineStat leanKg;
  final HeadlineStat fatKg;
  final HeadlineStat visceralG;
}

/// What a game-mode milestone asks for. Every one is a real change between
/// the user's first and latest DEXA scans, never a made-up score.
enum MilestoneKind {
  /// Lean mass up by `amount` (kg or lb).
  leanUp,

  /// Body fat down by `amount` percentage points.
  bodyFatDown,

  /// Visceral fat down by `amount` (g or lb).
  visceralDown,

  /// `amount` DEXA scans in total.
  scans,
}

/// One milestone, in the user's units, and whether it is reached.
typedef Milestone = ({MilestoneKind kind, double amount, bool reached});

/// The milestones game mode shows on Progress, in the order they are
/// listed. Thresholds are round numbers in the user's units (2 lb, not
/// 0.9 kg). Photo estimates do not count: milestones are DEXA results.
List<Milestone> milestonesFor(List<BodyScan> scans, {required bool imperial}) {
  final dexa = scans.where((s) => !s.isEstimate).toList();
  final first = dexa.firstOrNull;
  final latest = dexa.lastOrNull;
  final compare = dexa.length > 1;

  double? change(double? Function(BodyScan) read) {
    if (!compare) return null;
    final a = read(first!);
    final b = read(latest!);
    return a == null || b == null ? null : b - a;
  }

  // In display units: lb or kg, and lb or g for visceral fat.
  final massScale = imperial ? Mass.lbPerKg : 1.0;
  final visceralScale = imperial ? Mass.lbPerKg / 1000 : 1.0;
  final lean = change((s) => s.totalLeanKg);
  final fat = change((s) => s.bodyFatPct);
  final visceral = change((s) => s.visceralFatG);

  Milestone up(MilestoneKind kind, double amount, double? shown) =>
      (kind: kind, amount: amount, reached: shown != null && shown >= amount);

  return [
    for (final a in imperial ? const [2.0, 5.0] : const [1.0, 2.0])
      up(MilestoneKind.leanUp, a, lean == null ? null : lean * massScale),
    for (final a in const [1.0, 3.0])
      up(MilestoneKind.bodyFatDown, a, fat == null ? null : -fat),
    up(
      MilestoneKind.visceralDown,
      imperial ? 0.25 : 100,
      visceral == null ? null : -visceral * visceralScale,
    ),
    up(MilestoneKind.scans, 4, dexa.length.toDouble()),
  ];
}
