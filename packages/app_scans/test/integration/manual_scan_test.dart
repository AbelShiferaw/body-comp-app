@Tags(['integration'])
library;

import 'dart:io';
import 'dart:math';

import 'package:app_core/app_core.dart';
import 'package:app_scans/app_scans.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase/supabase.dart';

/// Typed-in scans through the real ingest-scan function on the local stack
/// (`supabase start` serves it). Reads SUPABASE_URL and
/// SUPABASE_PUBLISHABLE_KEY from the environment (`source tool/local_env.sh`).
void main() {
  final env = Platform.environment;
  final url = env['SUPABASE_URL'];
  final publishableKey = env['SUPABASE_PUBLISHABLE_KEY'];
  if ([url, publishableKey].any((v) => v == null || v.isEmpty)) {
    test('local Supabase env', () {
      fail('Set SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY (tool/local_env.sh)');
    });
    return;
  }

  final runId = Random().nextInt(1 << 32);
  late SupabaseClient user;

  setUpAll(() async {
    user = SupabaseClient(
      url!,
      publishableKey!,
      authOptions: const AuthClientOptions(
        autoRefreshToken: false,
        authFlowType: AuthFlowType.implicit,
      ),
    );
    await user.auth.signUp(
      email: 'manual-$runId@example.test',
      password: 'pw-$runId',
    );
  });
  tearDownAll(() => user.dispose());

  final entry = ManualScanEntry(
    scannedOn: DateTime(2026, 11, 8),
    weightKg: 70,
    bodyFatPct: 10,
    leanKg: 60,
  );

  test('without health-data consent the entry is refused', () async {
    await expectLater(
      SupabaseManualScanRepository(user).addManualScan(entry),
      throwsA(
        isA<ValidationException>().having(
          (e) => e.code,
          'code',
          ManualScanErrors.consentRequired,
        ),
      ),
    );
  });

  test('a saved entry reads back as a manual scan, no beta needed', () async {
    await SupabaseConsentsRepository(user)
        .grant(ConsentKind.healthData, documentVersion: 'test');
    final id = await SupabaseManualScanRepository(user).addManualScan(entry);
    final scan = await SupabaseScanRepository(user).getScan(id);
    expect(scan.source, ScanSource.manual);
    expect(scan.status, ScanStatus.ok);
    expect(scan.scannedAt, DateTime.utc(2026, 11, 8, 12));
    expect(
      (scan.weightG, scan.fatG, scan.leanG, scan.boneG),
      (70000, 7000, 60000, 3000),
    );
    expect(scan.regions, isEmpty);
  });

  test('numbers that do not add up are refused', () async {
    await expectLater(
      SupabaseManualScanRepository(user).addManualScan(
        ManualScanEntry(
          scannedOn: DateTime(2026, 11, 8),
          weightKg: 70,
          bodyFatPct: 10,
          leanKg: 69,
        ),
      ),
      throwsA(
        isA<ValidationException>().having(
          (e) => e.code,
          'code',
          ManualScanErrors.invalidEntry,
        ),
      ),
    );
  });
}
