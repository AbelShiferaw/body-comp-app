// BodySpec normalizer, version bodyspec-n2 (LLD "Mapping BodySpec to the
// normalized scan"). Pure: sections in, NormalizedScan out.
//
// Field names read by the BodySpec spike (Nov 14) are relied on directly.
// Fields the spike never printed (weight, A/G ratio, bone density,
// percentiles) are read from the likely keys and left out when absent, so a
// different shape degrades to a missing number, never a failed import.
//
// Values the database would reject (its range checks, numeric precision and
// primary keys) are dropped here and the scan flagged for review, so one odd
// value costs that number, never the import. The bounds below mirror the
// checks in the scans migration.

import {
  dropUndefined,
  firstNum,
  grams,
  type Json,
  type NormalizedScan,
  type NormalizeResult,
  num,
  obj,
  parseRegions,
  type ReviewReason,
  round1,
  round2,
  within,
} from "./normalized.ts";

export type {
  NormalizedRegion,
  NormalizedScan,
  NormalizeResult,
  ReviewReason,
} from "./normalized.ts";

// n2 (Dec 1): weight is the DEXA total mass, not the account intake weight.
export const BODYSPEC_NORMALIZER = "bodyspec-n2";
/**
 * Maps one BodySpec result (its detail plus six DEXA sections) to the
 * normalized scan. [now] is injected so tests can pin "not in the future".
 */
export function normalizeBodySpec(
  providerScanId: string,
  sections: Json,
  now: Date = new Date(),
): NormalizeResult {
  const reasons: ReviewReason[] = [];
  const detail = obj(sections["detail"]);
  const scanInfo = obj(sections["scan-info"]);
  const composition = obj(sections["composition"]);
  const visceral = obj(sections["visceral-fat"]);
  const intake = obj(scanInfo?.["patient_intake"]);
  const total = obj(composition?.["total"]);
  const regionsIn = obj(composition?.["regions"]);

  const startTime = typeof detail?.["start_time"] === "string"
    ? new Date(detail["start_time"] as string)
    : undefined;
  const scannedAt = startTime && !isNaN(startTime.getTime())
    ? startTime
    : undefined;
  if (!scannedAt) reasons.push("missing_scan_time");
  else if (scannedAt.getTime() > now.getTime() + 5 * 60_000) {
    reasons.push("scanned_in_future");
  }

  const kg = (k: string) => within(reasons, firstNum(total, k), 0, 1000);
  const fatKg = kg("fat_mass_kg");
  const leanKg = kg("lean_mass_kg");
  const boneKg = kg("bone_mass_kg");
  if (fatKg === undefined || leanKg === undefined) {
    reasons.push("missing_totals");
  }
  const bodyFatPct = within(
    reasons,
    firstNum(total, "region_fat_pct"),
    0,
    100,
  );
  if (bodyFatPct !== undefined && (bodyFatPct < 2 || bodyFatPct > 70)) {
    reasons.push("body_fat_out_of_range");
  }

  const heightCm = within(reasons, firstNum(intake, "height_cm"), 1, 300);
  if (heightCm !== undefined && (heightCm < 120 || heightCm > 230)) {
    reasons.push("height_out_of_range");
  }

  // Weight at scan: the DEXA total mass (fat + lean + bone), which is what
  // the scanner measured that day. The intake weight is the one on the
  // BodySpec account, the same on every scan, so it is only a last resort.
  const weightKg = within(
    reasons,
    firstNum(total, "total_mass_kg") ??
      (fatKg !== undefined && leanKg !== undefined && boneKg !== undefined
        ? fatKg + leanKg + boneKg
        : undefined) ??
      firstNum(intake, "weight_kg"),
    0.001,
    1000,
  );

  const regions = parseRegions(regionsIn, leanKg, fatKg, reasons);

  const scan: NormalizedScan = {
    source: "bodyspec",
    provider_scan_id: providerScanId,
    scanned_at: (scannedAt ?? now).toISOString(),
    normalizer_version: BODYSPEC_NORMALIZER,
    status: "ok", // set below, once every value has been checked
    height_cm: heightCm === undefined ? undefined : round1(heightCm),
    weight_g: grams(weightKg),
    fat_g: grams(fatKg),
    lean_g: grams(leanKg),
    bone_g: grams(boneKg),
    body_fat_pct: bodyFatPct === undefined ? undefined : round1(bodyFatPct),
    vat_g: grams(within(reasons, firstNum(visceral, "vat_mass_kg"), 0, 1000)),
    android_gynoid_ratio: within(
      reasons,
      androidGynoidRatio(composition),
      0,
      99.99,
    ),
    rmr: obj(sections["rmr"]) ?? undefined,
    regions,
    bone_density: boneDensity(sections["bone-density"], reasons),
    percentiles: percentiles(sections["percentiles"]),
  };
  if (reasons.length > 0) scan.status = "needs_review";
  return { scan: dropUndefined(scan), reasons: [...new Set(reasons)] };
}

function androidGynoidRatio(composition: Json | undefined) {
  const direct = firstNum(
    composition,
    "android_gynoid_ratio",
    "ag_ratio",
    "a_g_ratio",
  );
  if (direct !== undefined) return round2(direct);
  const regions = obj(composition?.["regions"]);
  const a = firstNum(obj(regions?.["android"]), "region_fat_pct");
  const g = firstNum(obj(regions?.["gynoid"]), "region_fat_pct");
  return a !== undefined && g !== undefined && g > 0
    ? round2(a / g)
    : undefined;
}

/** Bone density per site, from either `{regions: {site: {...}}}` or a list. */
function boneDensity(
  section: unknown,
  reasons: ReviewReason[],
): NormalizedScan["bone_density"] {
  const s = obj(section);
  const entries: [string, Json][] = [];
  const fromMap = obj(s?.["regions"]) ?? obj(s?.["sites"]);
  if (fromMap) {
    for (const [site, v] of Object.entries(fromMap)) {
      const o = obj(v);
      if (o) entries.push([site, o]);
    }
  }
  const list = Array.isArray(section)
    ? section
    : Array.isArray(s?.["regions"])
    ? s!["regions"] as unknown[]
    : [];
  for (const v of list) {
    const o = obj(v);
    const site = o?.["site"] ?? o?.["region"];
    if (o && typeof site === "string") entries.push([site, o]);
  }
  const total = obj(s?.["total"]);
  if (total) entries.push(["total", total]);

  const round3 = (x: number | undefined) =>
    x === undefined ? undefined : Math.round(x * 1000) / 1000;
  const score = (o: Json, k: string) => {
    const x = within(reasons, firstNum(o, k), -99.9, 99.9);
    return x === undefined ? undefined : round1(x);
  };
  return firstPerKey(entries, 40).map(([site, o]) =>
    dropUndefined({
      site,
      bmd_g_cm2: round3(
        within(reasons, firstNum(o, "bmd_g_cm2", "bmd"), 0, 99.99),
      ),
      t_score: score(o, "t_score"),
      z_score: score(o, "z_score"),
    })
  );
}

const BANDS = new Set(["green", "yellow", "red"]);

/** Percentiles per metric, from either a map of metrics or a list. */
function percentiles(section: unknown): NormalizedScan["percentiles"] {
  const s = obj(section);
  const entries: [string, Json][] = [];
  const list = Array.isArray(section)
    ? section
    : Array.isArray(s?.["percentiles"])
    ? s!["percentiles"] as unknown[]
    : undefined;
  if (list) {
    for (const v of list) {
      const o = obj(v);
      const metric = o?.["metric"];
      if (o && typeof metric === "string") entries.push([metric, o]);
    }
  } else if (s) {
    for (const [metric, v] of Object.entries(s)) {
      const o = obj(v);
      if (o && num(o["percentile"]) !== undefined) entries.push([metric, o]);
    }
  }
  const referenceGroup = typeof s?.["reference_group"] === "string"
    ? (s["reference_group"] as string).slice(0, 80)
    : undefined;

  return firstPerKey(entries, 60).map(([metric, o]) => {
    const p = firstNum(o, "percentile");
    const band = typeof o["band"] === "string"
      ? (o["band"] as string).toLowerCase()
      : undefined;
    return dropUndefined({
      metric,
      percentile: p !== undefined && p >= 0 && p <= 100 ? round1(p) : undefined,
      band: band && BANDS.has(band) ? band : undefined,
      reference_group: referenceGroup,
    });
  });
}

/**
 * Entries whose key is 1 to [maxLength] characters, the first per key: the
 * key is part of the table's primary key, so a repeat would fail the insert.
 */
function firstPerKey(
  entries: [string, Json][],
  maxLength: number,
): [string, Json][] {
  const seen = new Set<string>();
  return entries.filter(([key]) => {
    if (key.length < 1 || key.length > maxLength || seen.has(key)) {
      return false;
    }
    seen.add(key);
    return true;
  });
}
