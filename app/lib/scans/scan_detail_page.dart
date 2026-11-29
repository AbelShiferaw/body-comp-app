import 'dart:async';

import 'package:app_core/app_core.dart';
import 'package:app_scans/app_scans.dart';
import 'package:app_ui/app_ui.dart';
import 'package:body_comp/l10n/l10n.dart';
import 'package:body_comp/profile/domain/profile.dart';
import 'package:body_comp/profile/presentation/profile_providers.dart';
import 'package:body_comp/scans/scan_labels.dart';
import 'package:body_comp/scans/scan_numbers.dart';
import 'package:body_mapping/body_mapping.dart' show Mass;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// One scan's full numbers: totals with their change since the scan before,
/// each region, bone density, percentiles and resting metabolic rate, as the
/// provider reported them. The user can delete the scan here.
class ScanDetailPage extends ConsumerStatefulWidget {
  const new({required this.scanId, super.key});

  final String scanId;

  @override
  ConsumerState<ScanDetailPage> createState() => _ScanDetailPageState();
}

class _ScanDetailPageState extends ConsumerState<ScanDetailPage> {
  bool _deleting = false;

  Future<void> _confirmDelete() async {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.scanDeleteTitle),
        content: Text(l10n.scanDeleteBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            key: const Key('scan_confirmDelete'),
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: tokens.danger),
            child: Text(l10n.scanDeleteConfirm),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false) || !mounted) return;

    setState(() => _deleting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(scanRepositoryProvider).deleteScan(widget.scanId);
      ref.invalidate(scansProvider);
      messenger.showSnackBar(SnackBar(content: Text(l10n.scanDeleted)));
      if (mounted) context.pop();
    } on NotFoundException {
      ref.invalidate(scansProvider);
      if (mounted) context.pop();
    } on AppException catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e is NetworkException ? l10n.errorNetwork : l10n.errorGeneric,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scans = ref.watch(scansProvider);
    final units = ref.watch(unitsProvider);
    final list = scans.value;
    final scan = list?.where((s) => s.id == widget.scanId).firstOrNull;

    final Widget body;
    if (list == null) {
      body = scans.hasError
          ? ErrorView(
              message: l10n.errorGeneric,
              retryLabel: l10n.retry,
              onRetry: () => ref.invalidate(scansProvider),
            )
          : const LoadingView();
    } else if (scan == null) {
      body = ErrorView(message: l10n.scanNotFound);
    } else {
      body = ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          AppSpacing.xl,
        ),
        children: [
          _Intro(scan: scan, previous: previousScan(list, scan)),
          if (scan.drawable)
            ..._sections(scan, previousScan(list, scan), units)
          else
            const _NeedsReview(),
          const SizedBox(height: AppSpacing.lg),
          Center(
            child: TextButton.icon(
              key: const Key('scan_delete'),
              onPressed: _deleting ? null : () => unawaited(_confirmDelete()),
              style: TextButton.styleFrom(
                foregroundColor: context.tokens.danger,
              ),
              icon: const Icon(Icons.delete_outline),
              label: Text(l10n.scanDelete),
            ),
          ),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: scan == null
            ? null
            : Text(
                l10n.scanDate(scan.scannedAt),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
      ),
      body: body,
    );
  }

  List<Widget> _sections(Scan scan, Scan? previous, Units units) => [
    _Section(
      title: context.l10n.scanTotalsSection,
      child: _Totals(scan: scan, previous: previous, units: units),
    ),
    if (scan.regions.isNotEmpty)
      _Section(
        title: context.l10n.scanRegionsSection,
        child: _Regions(scan: scan, units: units),
      ),
    if (scan.boneDensity.isNotEmpty)
      _Section(
        title: context.l10n.scanBoneSection,
        child: _Bone(sites: scan.boneDensity),
      ),
    if (scan.percentiles.any((p) => p.percentile != null))
      _Section(
        title: context.l10n.scanPercentilesSection,
        child: _Percentiles(percentiles: scan.percentiles),
      ),
    if (rmrEstimates(scan.rmr) case final rmr when rmr.isNotEmpty)
      _Section(
        title: context.l10n.scanRmrSection,
        child: _Rmr(estimates: rmr),
      ),
  ];
}

class _Intro extends StatelessWidget {
  const new({required this.scan, required this.previous});

  final Scan scan;
  final Scan? previous;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final before = previous;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.scanSource(scan.source),
            style: textTheme.titleSmall?.copyWith(color: tokens.textPrimary),
          ),
          if (scan.drawable)
            Text(
              before == null
                  ? l10n.scanFirst
                  : l10n.scanChangeSince(before.scannedAt),
              style: textTheme.bodySmall?.copyWith(color: tokens.textSecondary),
            ),
        ],
      ),
    );
  }
}

class _NeedsReview extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    return _Card(
      key: const Key('scan_needsReview'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, color: tokens.textSecondary),
          const SizedBox(width: AppSpacing.smd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.scanNeedsReviewTitle,
                  style: textTheme.titleSmall?.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  l10n.scanNeedsReviewBody,
                  style: textTheme.bodyMedium?.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const new({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.lg),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title.toUpperCase(),
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: context.tokens.textSecondary),
        ),
        const SizedBox(height: AppSpacing.sm),
        child,
      ],
    ),
  );
}

class _Card extends StatelessWidget {
  const new({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: tokens.border),
      ),
      child: child,
    );
  }
}

/// Body fat, weight, fat, lean and bone mass, visceral fat and the A/G
/// ratio, two to a row.
class _Totals extends StatelessWidget {
  const new({required this.scan, required this.previous, required this.units});

  final Scan scan;
  final Scan? previous;
  final Units units;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final imperial = units == Units.imperial;
    final massUnit = imperial ? l10n.unitLb : l10n.unitKg;
    final perGram = (imperial ? Mass.lbPerKg : 1) / 1000;

    /// [lowerIsBetter] null: a change that is neither good nor bad news.
    Widget? tile(
      String key,
      String label,
      num? Function(Scan) read, {
      required bool? lowerIsBetter,
      required String unit,
      int digits = 1,
      double scale = 1,
      String? changeUnit,
    }) {
      final stat = compareStat(
        scan,
        previous,
        read,
        lowerIsBetter: lowerIsBetter ?? true,
      );
      final value = stat.value;
      if (value == null) return null;
      return MetricTile(
        key: Key('scan_$key'),
        label: label,
        value: (value * scale).toStringAsFixed(digits),
        unit: unit.isEmpty ? null : unit,
        delta: l10n.change(
          stat,
          digits: digits,
          scale: scale,
          unit: changeUnit,
        ),
        deltaIsGood: lowerIsBetter == null
            ? null
            : changeIsGood(stat, digits: digits, scale: scale),
      );
    }

    final tiles = [
      tile(
        'bodyFat',
        l10n.metricBodyFat,
        (s) => s.bodyFatPct,
        lowerIsBetter: true,
        unit: l10n.unitPercent,
      ),
      tile(
        'weight',
        l10n.metricWeight,
        totalMassG,
        lowerIsBetter: null,
        unit: massUnit,
        changeUnit: massUnit,
        scale: perGram,
      ),
      tile(
        'fat',
        l10n.metricFatMass,
        (s) => s.fatG,
        lowerIsBetter: true,
        unit: massUnit,
        changeUnit: massUnit,
        scale: perGram,
      ),
      tile(
        'lean',
        l10n.metricLeanMass,
        (s) => s.leanG,
        lowerIsBetter: false,
        unit: massUnit,
        changeUnit: massUnit,
        scale: perGram,
      ),
      tile(
        'bone',
        l10n.metricBoneMass,
        (s) => s.boneG,
        lowerIsBetter: null,
        unit: massUnit,
        changeUnit: massUnit,
        scale: perGram,
        digits: imperial ? 1 : 2,
      ),
      tile(
        'visceral',
        l10n.metricVisceralFat,
        (s) => s.vatG,
        lowerIsBetter: true,
        unit: imperial ? l10n.unitLb : l10n.unitG,
        changeUnit: imperial ? l10n.unitLb : l10n.unitG,
        scale: imperial ? perGram : 1,
        digits: imperial ? 2 : 0,
      ),
      tile(
        'agRatio',
        l10n.metricAgRatio,
        (s) => s.androidGynoidRatio,
        lowerIsBetter: null,
        unit: '',
        digits: 2,
      ),
    ].nonNulls.toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = AppSpacing.sm;
        final width = (constraints.maxWidth - gap) / 2;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [for (final t in tiles) SizedBox(width: width, child: t)],
        );
      },
    );
  }
}

/// Fat %, fat and lean mass of each region, as a table.
class _Regions extends StatelessWidget {
  const new({required this.scan, required this.units});

  final Scan scan;
  final Units units;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final unit = units == Units.imperial ? l10n.unitLb : l10n.unitKg;
    final rows = [for (final r in regionOrder) ?scan.regions[r]];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Card(
          child: _Table(
            key: const Key('scan_regions'),
            header: [
              l10n.scanRegionColumn,
              l10n.scanFatPctColumn,
              l10n.scanFatColumn,
              l10n.scanLeanColumn,
            ],
            rows: [
              for (final r in rows)
                [
                  l10n.region(r.region),
                  _fatPct(r)?.toStringAsFixed(1) ?? '–',
                  formatMass(r.fatG, units),
                  formatMass(r.leanG, units),
                ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          l10n.scanRegionsHelp(unit),
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: context.tokens.textSecondary),
        ),
      ],
    );
  }

  /// The reported fat %, or fat over fat + lean + bone when none was sent.
  static double? _fatPct(ScanRegion r) {
    if (r.fatPct case final pct?) return pct;
    final total = r.fatG + r.leanG + (r.boneG ?? 0);
    return total > 0 ? r.fatG / total * 100 : null;
  }
}

class _Bone extends StatelessWidget {
  const new({required this.sites});

  final List<BoneDensity> sites;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    String n(double? v, int digits) => v?.toStringAsFixed(digits) ?? '–';
    return _Card(
      child: _Table(
        key: const Key('scan_bone'),
        header: [
          l10n.scanBoneSiteColumn,
          l10n.scanBmdColumn,
          l10n.scanTScoreColumn,
          l10n.scanZScoreColumn,
        ],
        rows: [
          for (final s in sites)
            [
              l10n.boneSite(s.site),
              n(s.bmdGPerCm2, 3),
              n(s.tScore, 1),
              n(s.zScore, 1),
            ],
        ],
      ),
    );
  }
}

class _Percentiles extends StatelessWidget {
  const new({required this.percentiles});

  final List<Percentile> percentiles;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final shown = percentiles.where((p) => p.percentile != null).toList();
    final group = shown.map((p) => p.referenceGroup).nonNulls.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Card(
          child: Column(
            spacing: AppSpacing.smd,
            children: [
              for (final p in shown)
                _Row(
                  label: l10n.percentileMetric(p.metric),
                  value: l10n.scanPercentile(p.percentile!.round()),
                ),
            ],
          ),
        ),
        if (group != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            l10n.scanReferenceGroup(group),
            style: textTheme.bodySmall?.copyWith(color: tokens.textSecondary),
          ),
        ],
      ],
    );
  }
}

class _Rmr extends StatelessWidget {
  const new({required this.estimates});

  final List<(String, int)> estimates;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Card(
          child: Column(
            spacing: AppSpacing.smd,
            children: [
              for (final (formula, kcal) in estimates)
                _Row(
                  label: l10n.rmrFormula(formula),
                  value: l10n.scanKcalPerDay(kcal),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          l10n.scanRmrHelp,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: context.tokens.textSecondary),
        ),
      ],
    );
  }
}

/// A label on the left and its value on the right.
class _Row extends StatelessWidget {
  const new({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: textTheme.bodyMedium?.copyWith(color: tokens.textPrimary),
          ),
        ),
        Text(
          value,
          style: AppTheme.display(size: 15).copyWith(color: tokens.textPrimary),
        ),
      ],
    );
  }
}

/// A small table: the first column is a label, the rest are numbers,
/// right-aligned so digits line up.
class _Table extends StatelessWidget {
  const new({required this.header, required this.rows, super.key});

  final List<String> header;
  final List<List<String>> rows;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final headStyle = textTheme.labelSmall?.copyWith(
      color: tokens.textSecondary,
    );
    final labelStyle = textTheme.bodyMedium?.copyWith(
      color: tokens.textPrimary,
    );
    final numberStyle = AppTheme.display(size: 15)
        .copyWith(color: tokens.textPrimary);

    Widget cell(String text, int column, TextStyle? style) => Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Text(
        text,
        textAlign: column == 0 ? TextAlign.start : TextAlign.end,
        style: style,
      ),
    );

    return Table(
      columnWidths: const {0: FlexColumnWidth(1.6)},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: tokens.border)),
          ),
          children: [
            for (final (i, h) in header.indexed) cell(h, i, headStyle),
          ],
        ),
        for (final row in rows)
          TableRow(
            children: [
              for (final (i, v) in row.indexed)
                cell(v, i, i == 0 ? labelStyle : numberStyle),
            ],
          ),
      ],
    );
  }
}
