import 'dart:async';

import 'package:app_core/app_core.dart';
import 'package:app_scans/app_scans.dart';
import 'package:app_ui/app_ui.dart';
import 'package:body_comp/add_scan/manual_scan_rules.dart';
import 'package:body_comp/l10n/l10n.dart';
import 'package:body_comp/onboarding/onboarding_controller.dart'
    show healthDataConsentVersion;
import 'package:body_comp/profile/domain/profile.dart';
import 'package:body_comp/profile/presentation/profile_providers.dart';
import 'package:body_mapping/body_mapping.dart' show Mass;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

final _log = AppLogger('add_scan');

/// Type in a DEXA scan from a report (any provider). Saves through
/// ingest-scan as source `manual`, then goes back with the body redrawn.
class AddScanPage extends ConsumerStatefulWidget {
  const new({super.key, this.clock = DateTime.now});

  final DateTime Function() clock;

  @override
  ConsumerState<AddScanPage> createState() => _AddScanPageState();
}

class _AddScanPageState extends ConsumerState<AddScanPage> {
  final _formKey = GlobalKey<FormState>();
  final _weight = TextEditingController();
  final _bodyFat = TextEditingController();
  final _lean = TextEditingController();
  final _bone = TextEditingController();
  final Map<
    BodyRegion,
    ({TextEditingController lean, TextEditingController fat})
  >
  _regions = {
    for (final r in manualRegions)
      r: (lean: TextEditingController(), fat: TextEditingController()),
  };
  late DateTime _date = widget.clock();
  bool _consented = false;
  bool _showConsentError = false;
  bool _saving = false;

  /// A problem the form shows above Save (cross-field or from the server).
  String? _error;

  @override
  void dispose() {
    for (final c in [_weight, _bodyFat, _lean, _bone]) {
      c.dispose();
    }
    for (final r in _regions.values) {
      r.lean.dispose();
      r.fat.dispose();
    }
    super.dispose();
  }

  static double? _parse(String text) =>
      double.tryParse(text.trim().replaceAll(',', '.'));

  /// A mass field in kg, from the unit the user types in.
  double? _kg(TextEditingController c, {required bool lb}) =>
      switch (_parse(c.text)) {
        final v? => lb ? v / Mass.lbPerKg : v,
        null => null,
      };

  Future<void> _pickDate() async {
    final now = widget.clock();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: now,
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save({required bool lb, required bool needsConsent}) async {
    final l10n = context.l10n;
    setState(() {
      _error = null;
      _showConsentError = needsConsent && !_consented;
    });
    if (!_formKey.currentState!.validate() || _showConsentError) return;

    final regions = <BodyRegion, RegionEntry>{
      for (final MapEntry(key: r, value: c) in _regions.entries)
        if (_kg(c.lean, lb: lb) case final lean?)
          if (_kg(c.fat, lb: lb) case final fat?) r: (leanKg: lean, fatKg: fat),
    };
    final anyRegionTyped = _regions.values.any(
      (c) => c.lean.text.trim().isNotEmpty || c.fat.text.trim().isNotEmpty,
    );
    final entry = ManualScanEntry(
      scannedOn: _date,
      weightKg: _kg(_weight, lb: lb)!,
      bodyFatPct: _parse(_bodyFat.text)!,
      leanKg: _kg(_lean, lb: lb)!,
      boneKg: _kg(_bone, lb: lb),
      regions: regions,
    );
    final problems = ManualScanRules.check(entry, today: widget.clock());
    if (anyRegionTyped && regions.length < manualRegions.length) {
      problems.add(ManualScanProblem.someRegionsMissing);
    }
    if (problems.isNotEmpty) {
      setState(() => _error = _problemText(l10n, problems.first));
      return;
    }

    setState(() => _saving = true);
    try {
      if (needsConsent) {
        await ref
            .read(consentsRepositoryProvider)
            .grant(
              ConsentKind.healthData,
              documentVersion: healthDataConsentVersion,
            );
        ref.invalidate(_healthConsentProvider);
      }
      await ref.read(manualScanRepositoryProvider).addManualScan(entry);
      ref.invalidate(scansProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.addScanSaved)));
      context.pop();
    } on AppException catch (e) {
      _log.warning('Saving a manual scan failed: ${e.kind} ${e.code ?? ''}');
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = switch (e.code) {
          ManualScanErrors.invalidEntry => l10n.addScanInvalid,
          ManualScanErrors.tooManyRequests => l10n.errorTooManyRequests,
          _ => e is NetworkException ? l10n.errorNetwork : l10n.errorGeneric,
        };
      });
    }
  }

  static String _problemText(AppLocalizations l10n, ManualScanProblem p) =>
      switch (p) {
        ManualScanProblem.weightOutOfRange => l10n.addScanWeightRange,
        ManualScanProblem.bodyFatOutOfRange => l10n.addScanBodyFatRange,
        ManualScanProblem.leanDoesNotFit => l10n.addScanLeanDoesNotFit,
        ManualScanProblem.someRegionsMissing => l10n.addScanRegionsIncomplete,
        ManualScanProblem.inTheFuture => l10n.addScanFuture,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final lb = ref.watch(unitsProvider) == Units.imperial;
    final unit = lb ? l10n.unitLb : l10n.unitKg;
    final consent = ref.watch(_healthConsentProvider);
    final needsConsent = consent.value == false;
    final locale = Localizations.localeOf(context).toLanguageTag();

    String? required(String? v) =>
        _parse(v ?? '') == null ? l10n.addScanRequired : null;
    String? optional(String? v) =>
        (v ?? '').trim().isEmpty || _parse(v!) != null
        ? null
        : l10n.addScanRequired;

    Widget number(
      String key,
      TextEditingController c, {
      required String label,
      required String suffix,
      String? help,
      String? Function(String?)? validator,
    }) => TextFormField(
      key: Key(key),
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9.,]'))],
      style: text.titleLarge,
      decoration: InputDecoration(
        labelText: label,
        suffixText: suffix,
        helperText: help,
        helperMaxLines: 3,
        errorMaxLines: 2,
      ),
      validator: validator,
    );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.addScanTitle)),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.gutter,
              AppSpacing.md,
              AppSpacing.gutter,
              AppSpacing.xl,
            ),
            children: [
              Text(
                l10n.addScanLead,
                style: text.bodyLarge?.copyWith(color: tokens.textSecondary),
              ),
              const SizedBox(height: AppSpacing.lg),
              ListTile(
                key: const Key('add_scan_date'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.addScanDate),
                subtitle: Text(
                  DateFormat.yMMMd(locale).format(_date),
                  style: text.titleLarge?.copyWith(color: tokens.textPrimary),
                ),
                trailing: const Icon(Icons.calendar_today_outlined),
                onTap: _saving ? null : _pickDate,
              ),
              const SizedBox(height: AppSpacing.md),
              number(
                'add_scan_weight',
                _weight,
                label: l10n.addScanWeight,
                suffix: unit,
                validator: required,
              ),
              const SizedBox(height: AppSpacing.md),
              number(
                'add_scan_body_fat',
                _bodyFat,
                label: l10n.addScanBodyFat,
                suffix: l10n.unitPercent,
                validator: required,
              ),
              const SizedBox(height: AppSpacing.md),
              number(
                'add_scan_lean',
                _lean,
                label: l10n.addScanLean,
                suffix: unit,
                help: l10n.addScanLeanHelp,
                validator: required,
              ),
              const SizedBox(height: AppSpacing.md),
              number(
                'add_scan_bone',
                _bone,
                label: l10n.addScanBone,
                suffix: unit,
                validator: optional,
              ),
              const SizedBox(height: AppSpacing.lg),
              ExpansionTile(
                key: const Key('add_scan_regions'),
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: AppSpacing.md),
                shape: const Border(),
                title: Text(l10n.addScanRegionsTitle, style: text.titleMedium),
                subtitle: Text(
                  l10n.addScanRegionsHelp,
                  style: text.bodySmall?.copyWith(color: tokens.textSecondary),
                ),
                children: [
                  for (final MapEntry(key: r, value: c) in _regions.entries)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.smd),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: AppSpacing.smd,
                        children: [
                          Expanded(
                            flex: 4,
                            child: Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.md,
                              ),
                              child: Text(
                                _regionLabel(l10n, r),
                                style: text.bodyLarge,
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 3,
                            child: number(
                              'add_scan_${r.key}_lean',
                              c.lean,
                              label: l10n.addScanRegionLean,
                              suffix: unit,
                              validator: optional,
                            ),
                          ),
                          Expanded(
                            flex: 3,
                            child: number(
                              'add_scan_${r.key}_fat',
                              c.fat,
                              label: l10n.addScanRegionFat,
                              suffix: unit,
                              validator: optional,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              if (needsConsent) ...[
                const SizedBox(height: AppSpacing.md),
                CheckboxListTile(
                  key: const Key('add_scan_consent'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _consented,
                  onChanged: _saving
                      ? null
                      : (v) => setState(() {
                          _consented = v ?? false;
                          _showConsentError = false;
                        }),
                  title: Text(l10n.addScanConsent, style: text.bodyMedium),
                  subtitle: _showConsentError
                      ? Text(
                          l10n.consentRequired,
                          style: TextStyle(color: tokens.danger),
                        )
                      : null,
                ),
              ],
              if (_error case final error?) ...[
                const SizedBox(height: AppSpacing.md),
                Text(
                  error,
                  key: const Key('add_scan_error'),
                  style: text.bodyMedium?.copyWith(color: tokens.danger),
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              AppButton(
                key: const Key('add_scan_save'),
                label: l10n.addScanSave,
                loading: _saving,
                onPressed: consent.isLoading
                    ? null
                    : () =>
                          unawaited(_save(lb: lb, needsConsent: needsConsent)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _regionLabel(AppLocalizations l10n, BodyRegion r) =>
      switch (r) {
        BodyRegion.leftArm => l10n.addScanRegionLeftArm,
        BodyRegion.rightArm => l10n.addScanRegionRightArm,
        BodyRegion.trunk => l10n.addScanRegionTrunk,
        BodyRegion.leftLeg => l10n.addScanRegionLeftLeg,
        BodyRegion.rightLeg => l10n.addScanRegionRightLeg,
        BodyRegion.android => l10n.addScanRegionAndroid,
        BodyRegion.gynoid => l10n.addScanRegionGynoid,
        BodyRegion.head => r.key,
      };
}

/// Whether health-data consent is on record. Saving asks for it when not.
final FutureProvider<bool> _healthConsentProvider =
    FutureProvider.autoDispose<bool>(
      (ref) async =>
          (await ref.watch(consentsRepositoryProvider).activeConsents())
              .containsKey(ConsentKind.healthData),
    );
