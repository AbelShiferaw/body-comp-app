import 'dart:math';

import 'package:app_core/app_core.dart';
import 'package:app_scans/src/data/map_db_error.dart';
import 'package:app_scans/src/domain/manual_scan.dart';
import 'package:meta/meta.dart';
import 'package:supabase/supabase.dart' as sb;

final _log = AppLogger('scans');

final class SupabaseManualScanRepository implements ManualScanRepository {
  new(this._client, {Random? random}) : _random = random ?? Random.secure();

  final sb.SupabaseClient _client;
  final Random _random;

  @override
  Future<String> addManualScan(ManualScanEntry entry) => guard(() async {
    final res = await _client.functions.invoke(
      'ingest-scan',
      body: {
        'source': 'manual',
        // Each entry is its own scan; the id only has to be unique per user.
        'provider_scan_id': _newId(),
        'fetched_at': DateTime.now().toUtc().toIso8601String(),
        'sections': entry.toSections(),
      },
    );
    final data = res.data;
    if (data is! Map || data['scan_id'] is! String) {
      throw const FormatException('ingest-scan: unexpected answer');
    }
    final id = data['scan_id'] as String;
    _log.info('Saved manual scan $id');
    return id;
  }, map: mapManualScanError);

  String _newId() =>
      List.generate(32, (_) => _random.nextInt(16).toRadixString(16)).join();
}

/// ingest-scan answers `{error: <code>}`; the codes the form acts on become
/// [ManualScanErrors]. Everything else maps as any database call.
@visibleForTesting
AppException? mapManualScanError(Object error, StackTrace stackTrace) {
  if (error is sb.FunctionException) {
    final details = error.details;
    final code = details is Map ? details['error'] as String? : null;
    return switch ((error.status, code)) {
      (422, ManualScanErrors.invalidEntry) ||
      (403, ManualScanErrors.consentRequired) ||
      (429, ManualScanErrors.tooManyRequests) => ValidationException(
        'ingest-scan refused the entry',
        code: code,
        cause: error,
        stackTrace: stackTrace,
      ),
      (401, _) => UnauthorizedException(
        'Not signed in',
        cause: error,
        stackTrace: stackTrace,
      ),
      _ => UnexpectedException(
        'ingest-scan failed (${error.status})',
        cause: error,
        stackTrace: stackTrace,
      ),
    };
  }
  return mapDbError(error, stackTrace);
}
