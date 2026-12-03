// Shared by every source's normalizer: the normalized scan that
// ingest_normalized_scan writes, review reasons, and small numeric helpers.
// Bounds mirror the checks in the scans migration.

const REGION_KEYS = [
  "left_arm",
  "right_arm",
  "left_leg",
  "right_leg",
  "trunk",
  "android",
  "gynoid",
] as const;

/** Arms, legs and trunk: together with the head they make up the total. */
const LIMB_AND_TRUNK = [
  "left_arm",
  "right_arm",
  "left_leg",
  "right_leg",
  "trunk",
] as const;

export interface NormalizedRegion {
  region: string;
  lean_g: number;
  fat_g: number;
  bone_g?: number;
  fat_pct?: number;
  derived?: boolean;
}

export interface NormalizedScan {
  source: string;
  provider_scan_id: string;
  scanned_at: string;
  normalizer_version: string;
  status: "ok" | "needs_review";
  height_cm?: number;
  weight_g?: number;
  fat_g?: number;
  lean_g?: number;
  bone_g?: number;
  body_fat_pct?: number;
  vat_g?: number;
  android_gynoid_ratio?: number;
  rmr?: unknown;
  regions: NormalizedRegion[];
  bone_density: {
    site: string;
    bmd_g_cm2?: number;
    t_score?: number;
    z_score?: number;
  }[];
  percentiles: {
    metric: string;
    percentile?: number;
    band?: string;
    reference_group?: string;
  }[];
}

/** Why a scan needs review. Stable codes, safe to log. */
export type ReviewReason =
  | "missing_scan_time"
  | "missing_totals"
  | "missing_region"
  | "negative_mass"
  | "regions_do_not_sum"
  | "body_fat_out_of_range"
  | "height_out_of_range"
  | "scanned_in_future"
  | "value_dropped"
  | "weight_out_of_range"
  | "totals_do_not_add_up";

export interface NormalizeResult {
  scan: NormalizedScan;
  reasons: ReviewReason[];
}

export type Json = Record<string, unknown>;

export const obj = (v: unknown): Json | undefined =>
  v !== null && typeof v === "object" && !Array.isArray(v)
    ? (v as Json)
    : undefined;

export const num = (v: unknown): number | undefined =>
  typeof v === "number" && Number.isFinite(v) ? v : undefined;

/** The first key of [o] that holds a finite number. */
export const firstNum = (o: Json | undefined, ...keys: string[]) => {
  for (const k of keys) {
    const n = num(o?.[k]);
    if (n !== undefined) return n;
  }
  return undefined;
};

export const grams = (kg: number | undefined) =>
  kg === undefined ? undefined : Math.round(kg * 1000);

export const round1 = (x: number) => Math.round(x * 10) / 10;
export const round2 = (x: number) => Math.round(x * 100) / 100;

/**
 * [x] when it lies in [lo, hi], else undefined with "value_dropped" noted.
 * Undefined in is undefined out, with nothing noted.
 */
export function within(
  reasons: ReviewReason[],
  x: number | undefined,
  lo: number,
  hi: number,
): number | undefined {
  if (x === undefined) return undefined;
  if (x >= lo && x <= hi) return x;
  reasons.push("value_dropped");
  return undefined;
}

/**
 * The seven DEXA regions in `{lean_mass_kg, fat_mass_kg, bone_mass_kg?,
 * region_fat_pct?}` form, plus the head, derived as the total minus arms,
 * legs and trunk (no provider reports it). Problems are noted in [reasons].
 */
export function parseRegions(
  regionsIn: Json | undefined,
  leanKg: number | undefined,
  fatKg: number | undefined,
  reasons: ReviewReason[],
): NormalizedRegion[] {
  const regions: NormalizedRegion[] = [];
  for (const key of REGION_KEYS) {
    const r = obj(regionsIn?.[key]);
    const lean = firstNum(r, "lean_mass_kg");
    const fat = firstNum(r, "fat_mass_kg");
    if (lean === undefined || fat === undefined) {
      reasons.push("missing_region");
      continue;
    }
    if (lean < 0 || fat < 0) reasons.push("negative_mass");
    if (lean > 1000 || fat > 1000) {
      reasons.push("value_dropped");
      continue;
    }
    const bone = firstNum(r, "bone_mass_kg");
    const pct = within(reasons, firstNum(r, "region_fat_pct"), 0, 100);
    regions.push({
      region: key,
      lean_g: Math.max(0, grams(lean)!),
      fat_g: Math.max(0, grams(fat)!),
      ...(bone !== undefined && bone >= 0 && bone <= 1000
        ? { bone_g: grams(bone) }
        : {}),
      ...(pct !== undefined ? { fat_pct: round1(pct) } : {}),
    });
  }

  // No provider reports a head region: head = total minus arms, legs, trunk.
  // The head must come out non-negative and plausible: the parts may exceed
  // the total by at most 2% (rounding), and the head may not take more than
  // a quarter of the total (a sign that a region went missing or changed).
  const parts = regions.filter((r) =>
    (LIMB_AND_TRUNK as readonly string[]).includes(r.region)
  );
  if (
    parts.length === LIMB_AND_TRUNK.length &&
    fatKg !== undefined &&
    leanKg !== undefined
  ) {
    const totalLeanG = grams(leanKg)!;
    const totalFatG = grams(fatKg)!;
    const partsLean = parts.reduce((s, r) => s + r.lean_g, 0);
    const partsFat = parts.reduce((s, r) => s + r.fat_g, 0);
    const headLean = totalLeanG - partsLean;
    const headFat = totalFatG - partsFat;
    const offBy = (parts: number, total: number) =>
      parts > total * 1.02 || parts < total * 0.75;
    if (
      headLean < 0 || headFat < 0 ||
      offBy(partsLean, totalLeanG) || offBy(partsFat, totalFatG)
    ) {
      reasons.push("regions_do_not_sum");
    } else {
      regions.push({
        region: "head",
        lean_g: headLean,
        fat_g: headFat,
        derived: true,
      });
    }
  }
  return regions;
}

export function dropUndefined<T extends object>(o: T): T {
  return Object.fromEntries(
    Object.entries(o).filter(([, v]) => v !== undefined),
  ) as T;
}
