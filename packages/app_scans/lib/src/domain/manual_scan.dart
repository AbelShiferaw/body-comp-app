import 'package:app_scans/src/domain/scan.dart';
import 'package:meta/meta.dart';

/// Lean and fat mass of one region, as a DEXA report prints them.
typedef RegionEntry = ({double leanKg, double fatKg});

/// A DEXA scan the user types in from a report (source `manual`). Masses in
/// kilograms, as the server's `manual-n1` normalizer reads them.
@immutable
class ManualScanEntry {
  const new({
    required this.scannedOn,
    required this.weightKg,
    required this.bodyFatPct,
    required this.leanKg,
    this.boneKg,
    this.visceralFatKg,
    this.regions = const {},
  });

  /// The scan's calendar day; the time of day is ignored.
  final DateTime scannedOn;
  final double weightKg;
  final double bodyFatPct;
  final double leanKg;
  final double? boneKg;
  final double? visceralFatKg;

  /// Empty, or every region but the head (the server derives it).
  final Map<BodyRegion, RegionEntry> regions;

  /// The `sections` body ingest-scan takes for source `manual`.
  Map<String, Object?> toSections() {
    String two(int n) => n.toString().padLeft(2, '0');
    final d = scannedOn;
    return {
      'entry': {
        'scanned_on': '${d.year}-${two(d.month)}-${two(d.day)}',
        'weight_kg': weightKg,
        'body_fat_pct': bodyFatPct,
        'lean_kg': leanKg,
        'bone_kg': ?boneKg,
        'vat_kg': ?visceralFatKg,
        if (regions.isNotEmpty)
          'regions': {
            for (final MapEntry(:key, :value) in regions.entries)
              key.key: {
                'lean_mass_kg': value.leanKg,
                'fat_mass_kg': value.fatKg,
              },
          },
      },
    };
  }
}

/// Error codes on the `ValidationException`s [ManualScanRepository] throws.
abstract final class ManualScanErrors {
  /// The numbers failed a server check (they do not add up, or are out of
  /// range). The form checks the same rules, so this is a backstop.
  static const invalidEntry = 'invalid_entry';

  /// No health-data consent on record: ask for it, then save again.
  static const consentRequired = 'consent_required';

  /// Over the server's hourly limit on scan uploads; try again later.
  static const tooManyRequests = 'too_many_requests';
}

/// Saves typed-in scans through the ingest-scan edge function, the only
/// writer of scans. Implementations throw only `AppException`s.
abstract interface class ManualScanRepository {
  /// Saves [entry] and returns the new scan's id.
  Future<String> addManualScan(ManualScanEntry entry);
}
