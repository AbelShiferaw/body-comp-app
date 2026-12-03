import 'dart:async';

import 'package:app_core/app_core.dart';
import 'package:app_ui/app_ui.dart';
import 'package:body_comp/l10n/l10n.dart';
import 'package:body_comp/profile/domain/profile.dart';
import 'package:body_comp/profile/domain/profile_rules.dart';
import 'package:body_comp/profile/presentation/profile_providers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Sex, birth year and height, with a metric/imperial switch. Used by profile
/// setup and by settings. Calls [onSaved] after a successful save.
///
/// With [autosave] (settings) there is no Save button: picking a sex saves at
/// once, and a typed birth year or height saves when its field loses focus
/// or the keyboard is done, like the Units and body style switches.
class ProfileForm extends ConsumerStatefulWidget {
  const new({
    required this.initial,
    required this.submitLabel,
    this.onSaved,
    this.now,
    this.showUnits = true,
    this.autosave = false,
    super.key,
  });

  final Profile initial;
  final String submitLabel;
  final VoidCallback? onSaved;

  /// Today's date, for the age check. Tests pass a fixed date.
  final DateTime? now;

  /// Shows the cm / ft-in switch next to height. Settings hides it because
  /// its own Units switch sets the same thing.
  final bool showUnits;

  /// Saves each change as it is made instead of on a Save button.
  final bool autosave;

  @override
  ConsumerState<ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends ConsumerState<ProfileForm> {
  final _formKey = GlobalKey<FormState>();
  late Sex? _sex = widget.initial.sex;
  late Units _units = widget.initial.units;
  late final _birthYear = TextEditingController(
    text: widget.initial.birthYear?.toString() ?? '',
  );
  final _cm = TextEditingController();
  final _feet = TextEditingController();
  final _inches = TextEditingController();
  bool _saving = false;
  bool _showSexError = false;
  bool _submitted = false;
  AppException? _error;

  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _fillHeight(widget.initial.heightCm);
  }

  @override
  void dispose() {
    _birthYear.dispose();
    _cm.dispose();
    _feet.dispose();
    _inches.dispose();
    super.dispose();
  }

  void _fillHeight(double? cm) {
    if (cm == null) return;
    _cm.text = cm.toStringAsFixed(cm.truncateToDouble() == cm ? 0 : 1);
    final imperial = Height.toFeetInches(cm);
    _feet.text = '${imperial.feet}';
    _inches.text = '${imperial.inches}';
  }

  /// The height as typed, in cm, or null if it is not a number yet.
  double? _heightCm() {
    if (_units == Units.metric) {
      final cm = double.tryParse(_cm.text.trim().replaceAll(',', '.'));
      return cm == null ? null : Height.roundCm(cm);
    }
    final feet = int.tryParse(_feet.text.trim());
    final inches = double.tryParse(_inches.text.trim().ifEmpty('0'));
    if (feet == null || inches == null || inches < 0 || inches >= 12) {
      return null;
    }
    return Height.fromFeetInches(feet, inches);
  }

  @override
  void didUpdateWidget(ProfileForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Settings changes Units outside the form: convert the typed height in
    // place, so the rest of the unsaved edits stay.
    final units = widget.initial.units;
    if (units != oldWidget.initial.units && units != _units) {
      final cm = _heightCm();
      _units = units;
      _fillHeight(cm);
    }
  }

  void _switchUnits(Units units) {
    // Carry the typed height across, so switching never loses it.
    final cm = _heightCm();
    setState(() => _units = units);
    _fillHeight(cm);
  }

  String? _validateHeight() {
    final cm = _heightCm();
    if (cm == null || !ProfileRules.isValidHeightCm(cm)) {
      final l10n = context.l10n;
      return _units == Units.metric
          ? l10n.profileHeightInvalid
          : l10n.profileHeightInvalidImperial;
    }
    return null;
  }

  /// Saves when `autosave` is on and the form differs from what is saved.
  void _autosave() {
    if (!widget.autosave || _saving) return;
    final initial = widget.initial;
    final changed =
        _sex != initial.sex ||
        int.tryParse(_birthYear.text.trim()) != initial.birthYear ||
        _heightCm() != initial.heightCm;
    if (changed) unawaited(_submit());
  }

  Future<void> _submit() async {
    setState(() {
      _submitted = true;
      _showSexError = _sex == null;
      _error = null;
    });
    final formValid = _formKey.currentState!.validate();
    if (!formValid || _sex == null) return;

    setState(() => _saving = true);
    try {
      await ref
          .read(profileProvider.notifier)
          .save(
            // copyWith keeps what this form does not edit (onboarding).
            widget.initial.copyWith(
              sex: _sex,
              birthYear: int.parse(_birthYear.text.trim()),
              heightCm: _heightCm(),
              units: _units,
            ),
          );
      widget.onSaved?.call();
      // A change made while this save ran is saved next, once the form has
      // the new profile.
      if (widget.autosave) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _autosave();
        });
      }
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final digitsOnly = [FilteringTextInputFormatter.digitsOnly];
    // Numbers use the display face, as on the canvas.
    final numberStyle = textTheme.headlineSmall;

    return Form(
      key: _formKey,
      // After the first submit, errors clear as soon as the field is fixed.
      autovalidateMode: _submitted
          ? AutovalidateMode.onUserInteraction
          : AutovalidateMode.disabled,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Label(l10n.profileSexLabel),
          Row(
            key: const Key('profile_sex'),
            spacing: AppSpacing.smd,
            children: [
              for (final (sex, label) in [
                (Sex.male, l10n.profileSexMale),
                (Sex.female, l10n.profileSexFemale),
              ])
                Expanded(
                  child: _OptionTile(
                    label: label,
                    selected: _sex == sex,
                    onTap: () {
                      setState(() {
                        _sex = sex;
                        _showSexError = false;
                      });
                      _autosave();
                    },
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            _showSexError ? l10n.profileSexRequired : l10n.profileSexHelp,
            style: textTheme.bodySmall?.copyWith(
              color: _showSexError ? tokens.danger : tokens.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          _Label(l10n.profileBirthYearLabel),
          _SaveOnLeave(
            onLeave: _autosave,
            child: TextFormField(
              key: const Key('profile_birthYear'),
              controller: _birthYear,
              keyboardType: TextInputType.number,
              style: numberStyle,
              inputFormatters: [
                ...digitsOnly,
                LengthLimitingTextInputFormatter(4),
              ],
              decoration: const InputDecoration(errorMaxLines: 2),
              validator: (value) {
                final year = int.tryParse(value?.trim() ?? '');
                if (year == null ||
                    !ProfileRules.isValidBirthYear(year, _now)) {
                  return l10n.profileBirthYearInvalid(ProfileRules.minAge);
                }
                return null;
              },
              onFieldSubmitted: (_) => _autosave(),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: _Label(l10n.profileHeightLabel)),
              if (widget.showUnits)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: _UnitToggle(
                    key: const Key('profile_units'),
                    options: [
                      (Units.metric, l10n.unitCm),
                      (Units.imperial, l10n.unitFtIn),
                    ],
                    selected: _units,
                    onChanged: _switchUnits,
                  ),
                ),
            ],
          ),
          _SaveOnLeave(
            onLeave: _autosave,
            child: _units == Units.metric
                ? TextFormField(
                    key: const Key('profile_heightCm'),
                    controller: _cm,
                    style: numberStyle,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      suffixText: l10n.unitCm,
                      errorMaxLines: 2,
                    ),
                    validator: (_) => _validateHeight(),
                    onFieldSubmitted: (_) => _autosave(),
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpacing.smd,
                    children: [
                      Expanded(
                        child: TextFormField(
                          key: const Key('profile_heightFeet'),
                          controller: _feet,
                          style: numberStyle,
                          keyboardType: TextInputType.number,
                          inputFormatters: digitsOnly,
                          decoration: InputDecoration(
                            suffixText: l10n.unitFt,
                            errorMaxLines: 3,
                          ),
                          validator: (_) => _validateHeight(),
                        ),
                      ),
                      Expanded(
                        child: TextFormField(
                          key: const Key('profile_heightInches'),
                          controller: _inches,
                          style: numberStyle,
                          keyboardType: TextInputType.number,
                          inputFormatters: digitsOnly,
                          decoration: InputDecoration(suffixText: l10n.unitIn),
                          onFieldSubmitted: (_) => _autosave(),
                        ),
                      ),
                    ],
                  ),
          ),
          if (_error case final error?) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              switch (error) {
                NetworkException() => l10n.errorNetwork,
                _ => l10n.errorGeneric,
              },
              key: const Key('profile_error'),
              style: TextStyle(color: tokens.danger),
            ),
          ],
          if (!widget.autosave) ...[
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              key: const Key('profile_submit'),
              label: widget.submitLabel,
              loading: _saving,
              onPressed: _submit,
            ),
          ],
        ],
      ),
    );
  }
}

/// Calls [onLeave] when focus leaves [child] (any field inside it).
class _SaveOnLeave extends StatelessWidget {
  const new({required this.onLeave, required this.child});

  final VoidCallback onLeave;
  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: (focused) {
      if (!focused) onLeave();
    },
    child: child,
  );
}

/// A small caps section label above a field.
class _Label extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Text(
      text.toUpperCase(),
      style: Theme.of(context).textTheme.labelSmall
          ?.copyWith(color: context.tokens.textSecondary),
    ),
  );
}

/// A large tappable choice, outlined in the accent color when selected.
class _OptionTile extends StatelessWidget {
  const new({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? tokens.accentSoft : tokens.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: BorderSide(
            color: selected ? tokens.accent : tokens.border,
            width: 2,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 64,
            child: Center(
              child: Text(
                label,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: selected ? tokens.accent : tokens.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A compact pill switch between two or more values.
class _UnitToggle<T> extends StatelessWidget {
  const new({
    required this.options,
    required this.selected,
    required this.onChanged,
    super.key,
  });

  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.surfaceRaised,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xs),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (value, label) in options)
              Semantics(
                button: true,
                selected: value == selected,
                child: GestureDetector(
                  onTap: () => onChanged(value),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.smd,
                      vertical: AppSpacing.xs + 2,
                    ),
                    decoration: BoxDecoration(
                      color: value == selected ? tokens.surface : null,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                    child: Text(
                      label,
                      style: text.titleSmall?.copyWith(
                        color: value == selected
                            ? tokens.textPrimary
                            : tokens.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
