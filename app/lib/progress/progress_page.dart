import 'package:app_body/app_body.dart';
import 'package:app_ui/app_ui.dart';
import 'package:body_comp/home/home_page.dart' show LevelBadge;
import 'package:body_comp/home/home_summary.dart';
import 'package:body_comp/l10n/l10n.dart';
import 'package:body_comp/profile/domain/profile.dart';
import 'package:body_comp/profile/presentation/profile_providers.dart';
import 'package:body_comp/progress/progress_summary.dart';
import 'package:body_comp/router/router.dart';
import 'package:body_mapping/body_mapping.dart' show BodyScan, Mass;
import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Progress: pick any two scans and watch the 3D body morph between them,
/// with what changed underneath and body fat over every scan.
///
/// Layout follows "3 · Progress (compare scans)" on the design canvas, the
/// basic look. Game mode adds the milestones card ("Launch mix · Progress").
class ProgressPage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<ProgressPage> createState() => _ProgressPageState();
}

class _ProgressPageState extends ConsumerState<ProgressPage>
    with SingleTickerProviderStateMixin {
  static const BodyScope _scope = BodyScope.progress;

  /// Share time-lapse stays hidden until the video export exists (beta bug
  /// bash, Dec 1). Flip to true to show the button again.
  static const _shareTimeLapse = false;

  late final AnimationController _play =
      AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 3000),
        )
        ..addListener(_onPlayTick)
        // Back to the play icon when the morph ends.
        ..addStatusListener((_) => setState(() {}));

  BodyViewController get _controller =>
      ref.read(bodyViewControllerProvider(_scope).notifier);

  @override
  void dispose() {
    _play.dispose();
    super.dispose();
  }

  void _onPlayTick() =>
      _controller.setT(Curves.easeInOut.transform(_play.value));

  void _togglePlay() {
    if (_play.isAnimating) {
      _play.stop();
    } else {
      final t = ref.read(bodyViewControllerProvider(_scope)).t;
      // Starts again from the earlier scan when it is at the end.
      _play.forward(from: t >= 1 ? 0 : _play.value);
    }
    setState(() {});
  }

  void _scrub(double t) {
    _play
      ..stop()
      // Play carries on from where the slider was left.
      ..value = t;
    _controller.setT(t);
    setState(() {});
  }

  void _compare(BodyScan from, BodyScan to) {
    _play.stop();
    _controller.compare(fromId: from.id, toId: to.id);
    _play.value = 1;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scans = ref.watch(bodyScansProvider);
    final list = scans.value ?? const <BodyScan>[];
    final view = ref.watch(bodyViewControllerProvider(_scope));
    final pair = list.isEmpty ? null : resolvePair(list, view);
    final imperial = ref.watch(unitsProvider) == Units.imperial;
    final gameMode = ref.watch(gameModeProvider);
    final midnight = ref.watch(bodyStyleSettingProvider) == BodyStyle.midnight;
    final empty = scans.hasValue && list.isEmpty && !scans.hasError;
    final compare = pair != null && list.length > 1;

    const body = BodyView(scope: _scope);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Header(
              level: gameMode ? list.where((s) => !s.isEstimate).length : null,
              onShare: compare && _shareTimeLapse
                  ? () => ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(content: Text(l10n.progressShareSoon)),
                      )
                  : null,
            ),
            Expanded(
              child: empty
                  ? const _EmptyState()
                  // Not a lazy list: the 3D body stays alive while scrolled
                  // off.
                  : SingleChildScrollView(
                      key: const Key('progress_list'),
                      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (compare)
                            _Pickers(
                              scans: list,
                              from: pair.from,
                              to: pair.to,
                              onCompare: _compare,
                            ),
                          SizedBox(
                            height: 440,
                            // Midnight darkens only the body area, as on Home.
                            child: midnight
                                ? Theme(data: AppTheme.dark, child: body)
                                : body,
                          ),
                          if (compare) ...[
                            _Scrubber(
                              from: pair.from,
                              to: pair.to,
                              t: view.t,
                              playing: _play.isAnimating,
                              onPlay: _togglePlay,
                              onT: _scrub,
                            ),
                            _ChangeCards(
                              changes: PairChanges.of(pair.from, pair.to),
                              imperial: imperial,
                            ),
                            if (gameMode)
                              _Milestones(
                                milestones: milestonesFor(
                                  list,
                                  imperial: imperial,
                                ),
                                imperial: imperial,
                              ),
                            _Trend(scans: list, from: pair.from, to: pair.to),
                          ] else if (pair != null)
                            const _OneScan(),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const new({required this.level, required this.onShare});

  /// The game-mode level badge, or null outside game mode.
  final int? level;

  /// Null until there are two scans to share.
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final level = this.level;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      child: Row(
        children: [
          if (level != null && level > 0) ...[
            LevelBadge(level: level),
            const SizedBox(width: AppSpacing.sm),
          ],
          Expanded(
            child: Text(
              l10n.tabProgress,
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(color: tokens.textPrimary),
            ),
          ),
          if (onShare != null)
            OutlinedButton.icon(
              key: const Key('progress_share'),
              onPressed: onShare,
              // A pill beside the title, not the theme's full-width button.
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 40),
                shape: const StadiumBorder(),
              ),
              icon: const Icon(Icons.ios_share, size: 18),
              label: Text(l10n.progressShare),
            ),
        ],
      ),
    );
  }
}

/// "Mar 14, 2026", in the phone's locale.
String _date(BuildContext context, DateTime d) =>
    DateFormat.yMMMd(Localizations.localeOf(context).toLanguageTag()).format(d);

/// From and To: the two compared scans. Each opens a sheet of the scans it
/// may pick, so From always stays before To.
class _Pickers extends StatelessWidget {
  const new({
    required this.scans,
    required this.from,
    required this.to,
    required this.onCompare,
  });

  final List<BodyScan> scans;
  final BodyScan from;
  final BodyScan to;
  final void Function(BodyScan from, BodyScan to) onCompare;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final fromAt = scans.indexOf(from);
    final toAt = scans.indexOf(to);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        0,
      ),
      child: Row(
        spacing: AppSpacing.sm,
        children: [
          Expanded(
            child: _PickerButton(
              key: const Key('progress_from'),
              label: l10n.progressFrom,
              scan: from,
              onTap: () async {
                final s = await _pick(
                  context,
                  l10n.progressPickFrom,
                  scans.sublist(0, toAt),
                  from,
                );
                if (s != null) onCompare(s, to);
              },
            ),
          ),
          Icon(Icons.arrow_forward, size: 18, color: tokens.textFaint),
          Expanded(
            child: _PickerButton(
              key: const Key('progress_to'),
              label: l10n.progressTo,
              scan: to,
              onTap: () async {
                final s = await _pick(
                  context,
                  l10n.progressPickTo,
                  scans.sublist(fromAt + 1),
                  to,
                );
                if (s != null) onCompare(from, s);
              },
            ),
          ),
        ],
      ),
    );
  }

  static Future<BodyScan?> _pick(
    BuildContext context,
    String title,
    List<BodyScan> options,
    BodyScan current,
  ) => showModalBottomSheet<BodyScan>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) {
      final l10n = context.l10n;
      final tokens = context.tokens;
      final textTheme = Theme.of(context).textTheme;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.6,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  0,
                  AppSpacing.md,
                  AppSpacing.sm,
                ),
                child: Text(
                  title,
                  style: textTheme.titleMedium?.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    // Newest first, like a history.
                    for (final s in options.reversed)
                      ListTile(
                        key: Key('progress_pick_${s.id}'),
                        title: Text(_date(context, s.scannedAt)),
                        subtitle: Text(
                          [
                            if (s.isEstimate)
                              l10n.progressKindEstimate
                            else
                              l10n.progressKindDexa,
                            '${s.bodyFatPct.toStringAsFixed(1)}%',
                          ].join(' · '),
                        ),
                        selected: s.id == current.id,
                        trailing: s.id == current.id
                            ? Icon(Icons.check, color: tokens.lean)
                            : null,
                        onTap: () => Navigator.pop(context, s),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _PickerButton extends StatelessWidget {
  const new({
    required this.label,
    required this.scan,
    required this.onTap,
    super.key,
  });

  final String label;
  final BodyScan scan;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    return Material(
      color: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: BorderSide(color: tokens.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  label.toUpperCase(),
                  style: textTheme.labelSmall?.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
                Text(
                  _date(context, scan.scannedAt),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleSmall?.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Play and the morph slider, with the two scan dates under its ends. The
/// nearer end is the one in bold: the body in between is a blend of the
/// two scans, not a scan of its own, so it gets no date or numbers.
class _Scrubber extends StatelessWidget {
  const new({
    required this.from,
    required this.to,
    required this.t,
    required this.playing,
    required this.onPlay,
    required this.onT,
  });

  final BodyScan from;
  final BodyScan to;
  final double t;
  final bool playing;
  final VoidCallback onPlay;
  final ValueChanged<double> onT;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    TextStyle? end({required bool near}) => textTheme.labelMedium?.copyWith(
      color: near ? tokens.textPrimary : tokens.textFaint,
      fontWeight: near ? FontWeight.w600 : null,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        0,
      ),
      child: Row(
        children: [
          IconButton.filled(
            key: const Key('progress_play'),
            tooltip: playing ? l10n.progressPause : l10n.progressPlay,
            onPressed: onPlay,
            icon: Icon(playing ? Icons.pause : Icons.play_arrow),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Column(
              children: [
                Semantics(
                  label: l10n.progressSlider,
                  child: Slider(
                    key: const Key('progress_slider'),
                    value: t,
                    onChanged: onT,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    spacing: AppSpacing.sm,
                    children: [
                      Flexible(
                        child: Text(
                          _date(context, from.scannedAt),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: end(near: t < 0.5),
                        ),
                      ),
                      Flexible(
                        child: Text(
                          _date(context, to.scannedAt),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: end(near: t >= 0.5),
                        ),
                      ),
                    ],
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

/// Body fat, lean mass, fat mass and visceral fat: the change between the
/// two scans, colored by what it means (as on Home), over before → after.
class _ChangeCards extends StatelessWidget {
  const new({required this.changes, required this.imperial});

  final PairChanges changes;
  final bool imperial;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final c = changes;
    final mass = imperial ? l10n.unitLb : l10n.unitKg;
    final massScale = imperial ? Mass.lbPerKg : 1.0;
    Widget card(
      String key,
      String label,
      HeadlineStat stat,
      double? before, {
      required int digits,
      required String unit,
      String? changeUnit,
      double scale = 1,
    }) => _ChangeCard(
      key: Key(key),
      label: label,
      stat: stat,
      before: before,
      digits: digits,
      scale: scale,
      unit: unit,
      changeUnit: changeUnit ?? unit,
    );

    final cards = [
      card(
        'progress_bodyFat',
        l10n.metricBodyFat,
        c.bodyFat,
        c.from.bodyFatPct,
        digits: 1,
        unit: l10n.unitPercent,
        changeUnit: ' ${l10n.unitPoints}',
      ),
      card(
        'progress_lean',
        l10n.metricLeanMass,
        c.leanKg,
        c.from.totalLeanKg,
        digits: 1,
        scale: massScale,
        unit: ' $mass',
      ),
      card(
        'progress_fat',
        l10n.metricFatMass,
        c.fatKg,
        c.from.totalFatKg,
        digits: 1,
        scale: massScale,
        unit: ' $mass',
      ),
      card(
        'progress_visceral',
        l10n.metricVisceralFat,
        c.visceralG,
        c.from.visceralFatG,
        digits: imperial ? 2 : 0,
        scale: imperial ? Mass.lbPerKg / 1000 : 1,
        unit: ' ${imperial ? l10n.unitLb : l10n.unitG}',
      ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.md,
        0,
      ),
      child: Column(
        spacing: AppSpacing.sm,
        children: [
          for (var i = 0; i < cards.length; i += 2)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpacing.sm,
                children: [
                  Expanded(child: cards[i]),
                  Expanded(child: cards[i + 1]),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ChangeCard extends StatelessWidget {
  const new({
    required this.label,
    required this.stat,
    required this.before,
    required this.digits,
    required this.scale,
    required this.unit,
    required this.changeUnit,
    super.key,
  });

  final String label;
  final HeadlineStat stat;
  final double? before;
  final int digits;
  final double scale;
  final String unit;
  final String changeUnit;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final shown = stat.shownChange(digits: digits, scale: scale);
    final color = switch (stat.trend(digits: digits, scale: scale)) {
      Trend.better => tokens.lean,
      Trend.worse => tokens.fat,
      Trend.flat => tokens.textSecondary,
    };
    String fmt(double v) => (v * scale).toStringAsFixed(digits);
    final after = stat.value;
    final b = before;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border.all(color: tokens.border),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.labelMedium?.copyWith(color: tokens.textSecondary),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              shown == null
                  ? '–'
                  : '${shown < 0
                            ? '−'
                            : shown > 0
                            ? '+'
                            : '±'}'
                        '${shown.abs().toStringAsFixed(digits)}$changeUnit',
              style: textTheme.headlineSmall?.copyWith(color: color),
            ),
          ),
          if (after != null && b != null)
            Text(
              '${fmt(b)} → ${fmt(after)}$unit',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelSmall?.copyWith(color: tokens.textFaint),
            ),
        ],
      ),
    );
  }
}

/// Game mode: milestones from real changes between the first and latest
/// DEXA scans, reached ones lit in the lean color.
class _Milestones extends StatelessWidget {
  const new({required this.milestones, required this.imperial});

  final List<Milestone> milestones;
  final bool imperial;

  String _label(AppLocalizations l10n, Milestone m) {
    String n(double v) =>
        v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();
    return switch (m.kind) {
      MilestoneKind.leanUp => l10n.milestoneLeanUp(
        n(m.amount),
        imperial ? l10n.unitLb : l10n.unitKg,
      ),
      MilestoneKind.bodyFatDown => l10n.milestoneBodyFatDown(m.amount.round()),
      MilestoneKind.visceralDown => l10n.milestoneVisceralDown(
        n(m.amount),
        imperial ? l10n.unitLb : l10n.unitG,
      ),
      MilestoneKind.scans => l10n.milestoneScans(m.amount.round()),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final reached = milestones.where((m) => m.reached).length;
    return _Card(
      key: const Key('progress_milestones'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.progressMilestones,
                  style: textTheme.titleSmall?.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
              ),
              Text(
                l10n.progressMilestonesReached(reached, milestones.length),
                style: textTheme.labelMedium?.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: AppSpacing.sm,
            crossAxisSpacing: AppSpacing.sm,
            childAspectRatio: 1.3,
            children: [
              for (final m in milestones)
                Semantics(
                  label: [
                    _label(l10n, m),
                    if (m.reached)
                      l10n.milestoneReached
                    else
                      l10n.milestoneNotYet,
                  ].join(', '),
                  excludeSemantics: true,
                  child: Column(
                    children: [
                      CustomPaint(
                        painter: _HexFill(
                          m.reached ? tokens.lean : tokens.surfaceRaised,
                        ),
                        child: SizedBox(
                          width: 36,
                          height: 31,
                          child: Icon(
                            m.reached ? Icons.check : Icons.lock_outline,
                            size: 16,
                            color: m.reached
                                ? tokens.onAccent
                                : tokens.textFaint,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        _label(l10n, m),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        style: textTheme.labelSmall?.copyWith(
                          color: m.reached
                              ? tokens.textPrimary
                              : tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HexFill extends CustomPainter {
  const new(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.25, 0)
        ..lineTo(w * 0.75, 0)
        ..lineTo(w, h / 2)
        ..lineTo(w * 0.75, h)
        ..lineTo(w * 0.25, h)
        ..lineTo(0, h / 2)
        ..close(),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_HexFill old) => old.color != color;
}

/// Body fat on every scan as a line, the compared pair's points ringed.
class _Trend extends StatelessWidget {
  const new({required this.scans, required this.from, required this.to});

  final List<BodyScan> scans;
  final BodyScan from;
  final BodyScan to;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final month = DateFormat.MMM(
      Localizations.localeOf(context).toLanguageTag(),
    );
    String point(BodyScan s) =>
        '${month.format(s.scannedAt)} ${s.bodyFatPct.toStringAsFixed(1)}%';
    return _Card(
      key: const Key('progress_trend'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.progressTrend(scans.length),
            style: textTheme.labelMedium?.copyWith(color: tokens.textSecondary),
          ),
          const SizedBox(height: AppSpacing.sm),
          Semantics(
            label: l10n.progressTrendSemantics(
              point(scans.first),
              point(scans.last),
            ),
            excludeSemantics: true,
            child: SizedBox(
              height: 64,
              child: CustomPaint(
                painter: TrendPainter(
                  values: [for (final s in scans) s.bodyFatPct],
                  marked: {scans.indexOf(from), scans.indexOf(to)},
                  line: tokens.lean,
                  mark: tokens.textPrimary,
                  background: tokens.surface,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                point(scans.first),
                style: textTheme.labelSmall?.copyWith(color: tokens.textFaint),
              ),
              Text(
                point(scans.last),
                style: textTheme.labelSmall?.copyWith(color: tokens.textFaint),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A line through [values], evenly spaced, higher values drawn higher, with
/// the points in [marked] drawn as rings.
@visibleForTesting
class TrendPainter extends CustomPainter {
  const new({
    required this.values,
    required this.marked,
    required this.line,
    required this.mark,
    required this.background,
  });

  final List<double> values;
  final Set<int> marked;
  final Color line;
  final Color mark;
  final Color background;

  /// Where each value is drawn in a chart of [size].
  @visibleForTesting
  List<Offset> pointsIn(Size size) {
    if (values.isEmpty) return const [];
    const pad = 6.0;
    final lo = values.reduce((a, b) => a < b ? a : b);
    final hi = values.reduce((a, b) => a > b ? a : b);
    final span = hi - lo;
    final step = values.length > 1
        ? (size.width - 2 * pad) / (values.length - 1)
        : 0.0;
    return [
      for (final (i, v) in values.indexed)
        Offset(
          values.length > 1 ? pad + i * step : size.width / 2,
          span == 0
              ? size.height / 2
              : pad + (hi - v) / span * (size.height - 2 * pad),
        ),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final points = pointsIn(size);
    if (points.isEmpty) return;
    canvas.drawPath(
      Path()..addPolygon(points, false),
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );
    for (final (i, p) in points.indexed) {
      if (marked.contains(i)) {
        canvas
          ..drawCircle(p, 5, Paint()..color = background)
          ..drawCircle(
            p,
            5,
            Paint()
              ..color = mark
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2,
          );
      } else {
        canvas.drawCircle(p, 3.5, Paint()..color = line);
      }
    }
  }

  @override
  bool shouldRepaint(TrendPainter old) =>
      !listEquals(old.values, values) ||
      !setEquals(old.marked, marked) ||
      old.line != line ||
      old.mark != mark ||
      old.background != background;
}

class _Card extends StatelessWidget {
  const new({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      margin: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        0,
      ),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border.all(color: tokens.border),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: child,
    );
  }
}

class _OneScan extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => _Card(
    key: const Key('progress_oneScan'),
    child: Text(
      context.l10n.progressOneScan,
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(color: context.tokens.textSecondary),
    ),
  );
}

class _EmptyState extends StatelessWidget {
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
            Icon(Icons.trending_up, size: 72, color: tokens.lean),
            const SizedBox(height: AppSpacing.md),
            Text(
              l10n.progressEmptyTitle,
              textAlign: TextAlign.center,
              style: textTheme.titleLarge?.copyWith(color: tokens.textPrimary),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              l10n.progressEmptyBody,
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: tokens.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              key: const Key('progress_connect'),
              label: l10n.homeEmptyAction,
              onPressed: () => context.push(Routes.onboarding),
            ),
          ],
        ),
      ),
    );
  }
}
