import 'dart:async';

import 'package:app_dexa_sync/app_dexa_sync.dart';
import 'package:app_scans/app_scans.dart';
import 'package:app_ui/app_ui.dart';
import 'package:body_comp/l10n/l10n.dart';
import 'package:body_comp/profile/domain/profile.dart';
import 'package:body_comp/profile/presentation/profile_providers.dart';
import 'package:body_comp/router/router.dart';
import 'package:body_comp/scans/scan_labels.dart';
import 'package:body_comp/scans/scan_numbers.dart';
import 'package:body_comp/sync/refresh_scans.dart';
import 'package:body_mapping/body_mapping.dart' show Mass;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The Scans tab: every scan the user has imported, newest first, with its
/// headline numbers and the change since the scan before. Tapping one opens
/// its full numbers. Refresh imports new scans from the DEXA provider.
class ScansPage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<ScansPage> createState() => _ScansPageState();
}

class _ScansPageState extends ConsumerState<ScansPage> {
  bool _refreshing = false;

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    try {
      await refreshScans(
        context,
        ref,
        reloaded: () => ref.read(scansProvider.future),
      );
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Kept alive so Refresh knows at once whether this phone can sync.
    ref.watch(dexaSyncProvider);
    final l10n = context.l10n;
    final scans = ref.watch(scansProvider);
    final units = ref.watch(unitsProvider);
    final refreshing = _refreshing || ref.watch(syncRunProvider) is SyncRunning;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.tabScans,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        actions: [
          IconButton(
            key: const Key('scans_refresh'),
            tooltip: l10n.homeRefresh,
            onPressed: refreshing ? null : () => unawaited(_refresh()),
            icon: refreshing
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      body: switch (scans) {
        AsyncValue(value: final list?) when list.isEmpty => const _Empty(),
        AsyncValue(value: final list?) => RefreshIndicator(
          onRefresh: _refresh,
          child: _ScanList(scans: list, units: units),
        ),
        AsyncValue(hasError: true) => ErrorView(
          message: l10n.errorGeneric,
          retryLabel: l10n.retry,
          onRetry: () => ref.invalidate(scansProvider),
        ),
        _ => const LoadingView(),
      },
    );
  }
}

class _ScanList extends StatelessWidget {
  const new({required this.scans, required this.units});

  /// Newest first.
  final List<Scan> scans;
  final Units units;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return ListView.separated(
      // Pull to refresh works even when the list is short.
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.lg,
      ),
      itemCount: scans.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.smd),
      itemBuilder: (context, i) {
        if (i == 0) {
          return Text(
            context.l10n.scansCount(scans.length).toUpperCase(),
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: tokens.textSecondary),
          );
        }
        final scan = scans[i - 1];
        return _ScanCard(
          key: Key('scan_${scan.id}'),
          scan: scan,
          previous: previousScan(scans, scan),
          units: units,
        );
      },
    );
  }
}

/// One scan in the list: its date and source, then body fat, lean mass and
/// weight with their change since the scan before.
class _ScanCard extends StatelessWidget {
  const new({
    required this.scan,
    required this.previous,
    required this.units,
    super.key,
  });

  final Scan scan;
  final Scan? previous;
  final Units units;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final readable = scan.drawable;

    return Material(
      color: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: BorderSide(color: tokens.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push(Routes.scan(scan.id)),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.scanDate(scan.scannedAt),
                          style: textTheme.titleMedium?.copyWith(
                            color: tokens.textPrimary,
                          ),
                        ),
                        Text(
                          l10n.scanSource(scan.source),
                          style: textTheme.bodySmall?.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: tokens.textFaint),
                ],
              ),
              const SizedBox(height: AppSpacing.smd),
              if (readable)
                _Numbers(scan: scan, previous: previous, units: units)
              else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 18,
                      color: tokens.textSecondary,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        l10n.scanNeedsReviewTitle,
                        style: textTheme.bodyMedium?.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Numbers extends StatelessWidget {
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
    Widget number(
      String key,
      String label,
      num? Function(Scan) read, {
      required bool? lowerIsBetter,
      required String unit,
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
      final good = lowerIsBetter == null
          ? null
          : changeIsGood(stat, digits: 1, scale: scale);
      return Expanded(
        child: _Number(
          key: Key('${key}_${scan.id}'),
          label: label,
          value: value == null ? null : (value * scale).toStringAsFixed(1),
          unit: unit,
          change: l10n.change(stat, digits: 1, scale: scale, unit: changeUnit),
          changeColor: changeColor(context, good),
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.sm,
      children: [
        number(
          'bodyFat',
          l10n.metricBodyFat,
          (s) => s.bodyFatPct,
          lowerIsBetter: true,
          unit: l10n.unitPercent,
        ),
        number(
          'lean',
          l10n.metricLeanMass,
          (s) => s.leanG,
          lowerIsBetter: false,
          unit: massUnit,
          changeUnit: massUnit,
          scale: perGram,
        ),
        // Weight going up or down is neither good nor bad on its own.
        number(
          'weight',
          l10n.metricWeight,
          totalMassG,
          lowerIsBetter: null,
          unit: massUnit,
          changeUnit: massUnit,
          scale: perGram,
        ),
      ],
    );
  }
}

/// A small labelled number with its change underneath.
class _Number extends StatelessWidget {
  const new({
    required this.label,
    required this.value,
    required this.unit,
    required this.change,
    required this.changeColor,
    super.key,
  });

  final String label;

  /// Already formatted, or null when the scan has no such number.
  final String? value;
  final String unit;
  final String? change;
  final Color changeColor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final v = value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: textTheme.labelSmall?.copyWith(color: tokens.textSecondary),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text.rich(
            TextSpan(
              text: v ?? '–',
              style: AppTheme.display(size: 20)
                  .copyWith(color: tokens.textPrimary),
              children: [
                if (v != null)
                  TextSpan(
                    text: ' $unit',
                    style: textTheme.bodySmall?.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (change case final c?)
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              c,
              maxLines: 1,
              style: textTheme.labelSmall?.copyWith(color: changeColor),
            ),
          ),
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.article_outlined, size: 56, color: tokens.lean),
            const SizedBox(height: AppSpacing.md),
            Text(
              l10n.scansEmptyTitle,
              textAlign: TextAlign.center,
              style: textTheme.titleLarge?.copyWith(color: tokens.textPrimary),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              l10n.scansEmptyBody,
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: tokens.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              key: const Key('scans_connect'),
              label: l10n.homeEmptyAction,
              onPressed: () => context.push(Routes.onboarding),
            ),
          ],
        ),
      ),
    );
  }
}
