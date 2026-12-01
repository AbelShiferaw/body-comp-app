import 'package:app_core/app_core.dart';
import 'package:app_scans/app_scans.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase/supabase.dart' as sb;

void main() {
  group('ManualScanEntry.toSections', () {
    test('totals only: a date and kilograms', () {
      final entry = ManualScanEntry(
        scannedOn: DateTime(2026, 3, 7, 23, 30),
        weightKg: 70.2,
        bodyFatPct: 9.6,
        leanKg: 60.4,
      );
      expect(entry.toSections(), {
        'entry': {
          'scanned_on': '2026-03-07',
          'weight_kg': 70.2,
          'body_fat_pct': 9.6,
          'lean_kg': 60.4,
        },
      });
    });

    test('optional values and regions by their database keys', () {
      final entry = ManualScanEntry(
        scannedOn: DateTime(2026, 11, 8),
        weightKg: 70,
        bodyFatPct: 10,
        leanKg: 60,
        boneKg: 3,
        visceralFatKg: 0.2,
        regions: const {BodyRegion.leftArm: (leanKg: 3.5, fatKg: 0.6)},
      );
      final e = entry.toSections()['entry']! as Map;
      expect(e['bone_kg'], 3);
      expect(e['vat_kg'], 0.2);
      expect(e['regions'], {
        'left_arm': {'lean_mass_kg': 3.5, 'fat_mass_kg': 0.6},
      });
    });
  });

  group('mapManualScanError', () {
    AppException? map(int status, Object? details) => mapManualScanError(
      sb.FunctionException(status: status, details: details),
      StackTrace.empty,
    );

    test('refusals the form acts on keep their code', () {
      expect(
        map(422, {'error': 'invalid_entry', 'reasons': <String>[]}),
        isA<ValidationException>().having(
          (e) => e.code,
          'code',
          ManualScanErrors.invalidEntry,
        ),
      );
      expect(
        map(429, {'error': 'too_many_requests'}),
        isA<ValidationException>().having(
          (e) => e.code,
          'code',
          ManualScanErrors.tooManyRequests,
        ),
      );
      expect(
        map(403, {'error': 'consent_required'}),
        isA<ValidationException>().having(
          (e) => e.code,
          'code',
          ManualScanErrors.consentRequired,
        ),
      );
    });

    test('a signed-out call and a server failure', () {
      expect(map(401, null), isA<UnauthorizedException>());
      expect(map(500, {'error': 'ingest_failed'}), isA<UnexpectedException>());
    });
  });
}
