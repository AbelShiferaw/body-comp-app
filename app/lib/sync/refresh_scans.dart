import 'package:app_core/app_core.dart';
import 'package:app_dexa_sync/app_dexa_sync.dart';
import 'package:app_scans/app_scans.dart';
import 'package:body_comp/l10n/l10n.dart';
import 'package:body_comp/router/router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// What Refresh does on Home and Scans: imports new scans from the linked
/// DEXA provider when this phone can, otherwise reloads what is stored, then
/// says how it went in a snack bar. DEXA sync is always user-triggered.
///
/// [reloaded] waits for the screen's own data to load again, so the caller's
/// spinner stays up until the new numbers are on screen.
Future<void> refreshScans(
  BuildContext context,
  WidgetRef ref, {
  required Future<Object?> Function() reloaded,
}) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  void say(String text, {SnackBarAction? action}) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), action: action));
  try {
    final link = await ref.read(dexaSyncProvider.future);
    if (link.canRefresh) {
      // A run that changed scans reloads them app-wide (sync wiring).
      final result = await ref.read(dexaSyncProvider.notifier).refresh();
      say(
        result.added > 0
            ? l10n.homeNewScans(result.added)
            : l10n.homeNoNewScans,
      );
    } else {
      ref
        ..invalidate(scansProvider)
        ..invalidate(currentMeasurementsProvider);
    }
    await reloaded();
  } on AppException catch (e) {
    if (!context.mounted) return;
    final signIn =
        e.code == SyncErrorCodes.providerReauth ||
        e.code == SyncErrorCodes.notLinkedOnThisPhone;
    if (signIn) {
      say(
        l10n.homeSignInAgain,
        action: SnackBarAction(
          label: l10n.homeSignInAction,
          onPressed: () => context.push(Routes.onboarding),
        ),
      );
    } else {
      say(e is NetworkException ? l10n.errorNetwork : l10n.errorGeneric);
    }
  }
}
