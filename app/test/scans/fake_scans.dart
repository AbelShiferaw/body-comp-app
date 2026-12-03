import 'package:app_scans/app_scans.dart';

/// Three made-up scans, newest first, never real health data: body fat
/// falls and lean mass rises from one to the next, and the newest has every
/// section the detail screen shows.
List<Scan> sampleScans() => [
  _scan(
    'scan-3',
    DateTime.utc(2026, 11, 9),
    bodyFatPct: 12.5,
    fatG: 10000,
    leanG: 66000,
    full: true,
  ),
  _scan(
    'scan-2',
    DateTime.utc(2026, 8, 20),
    bodyFatPct: 13.8,
    fatG: 11000,
    leanG: 65000,
  ),
  _scan(
    'scan-1',
    DateTime.utc(2026, 5, 18),
    bodyFatPct: 15.4,
    fatG: 12400,
    leanG: 64000,
  ),
];

Scan _scan(
  String id,
  DateTime at, {
  required double bodyFatPct,
  required int fatG,
  required int leanG,
  bool full = false,
  ScanStatus status = ScanStatus.ok,
}) => Scan(
  id: id,
  source: ScanSource.bodyspec,
  providerScanId: 'r-$id',
  scannedAt: at,
  status: status,
  normalizerVersion: 'bodyspec-n1',
  photoPairStatus: PhotoPairStatus.done,
  heightCm: 180,
  fatG: fatG,
  leanG: leanG,
  boneG: 3500,
  bodyFatPct: bodyFatPct,
  vatG: 300,
  androidGynoidRatio: full ? 0.92 : null,
  rmr: full ? const {'cunningham': 1928, 'katch_mcardle': 1772.4} : null,
  regions: const {
    BodyRegion.leftArm: ScanRegion(
      region: BodyRegion.leftArm,
      leanG: 4000,
      fatG: 600,
      boneG: 200,
      fatPct: 12.5,
    ),
    BodyRegion.trunk: ScanRegion(
      region: BodyRegion.trunk,
      leanG: 30000,
      fatG: 5000,
      boneG: 900,
    ),
    BodyRegion.head: ScanRegion(
      region: BodyRegion.head,
      leanG: 3500,
      fatG: 900,
      derived: true,
    ),
  },
  boneDensity: full
      ? const [
          BoneDensity(
            site: 'total',
            bmdGPerCm2: 1.312,
            tScore: 1.4,
            zScore: 1.2,
          ),
        ]
      : const [],
  percentiles: full
      ? const [
          Percentile(
            metric: 'body_fat_pct',
            percentile: 82,
            referenceGroup: 'male 30-39',
          ),
        ]
      : const [],
);

/// A scan that failed validation on ingest.
Scan unreadableScan() => _scan(
  'scan-bad',
  DateTime.utc(2026, 10, 2),
  bodyFatPct: 0,
  fatG: 0,
  leanG: 0,
  status: ScanStatus.needsReview,
);
