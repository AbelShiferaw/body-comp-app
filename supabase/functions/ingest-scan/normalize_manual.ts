// Manual entry normalizer, version manual-n1 (sync LLD "Multi-provider
// design"). The user types the numbers from a DEXA report into the app, which
// posts them as one `entry` section. Pure: sections in, NormalizedScan out.
//
// Unlike a provider import, a typed entry that fails a check is refused
// (the handler answers 422 with the reasons) so the user can fix it on the
// spot, instead of being stored for review.
//
// Entry, in kilograms:
//   {scanned_on: "YYYY-MM-DD", weight_kg, body_fat_pct, lean_kg,
//    bone_kg?, vat_kg?,
//    regions?: {left_arm: {lean_mass_kg, fat_mass_kg}, right_arm, left_leg,
//               right_leg, trunk, android, gynoid}}
// Without regions the scan has totals only; the app draws it from a
// population split and labels it an estimate.

import {
  dropUndefined,
  firstNum,
  grams,
  type Json,
  type NormalizedScan,
  type NormalizeResult,
  obj,
  parseRegions,
  type ReviewReason,
  round1,
  within,
} from "./normalized.ts";

export const MANUAL_NORMALIZER = "manual-n1";

/** Bone mass derived from weight - fat - lean is kept only in this range. */
const PLAUSIBLE_BONE_KG = [0.5, 8] as const;

export function normalizeManual(
  providerScanId: string,
  sections: Json,
  now: Date = new Date(),
): NormalizeResult {
  const reasons: ReviewReason[] = [];
  const entry = obj(sections["entry"]);

  // A date, not a time: noon UTC keeps the same calendar day in US zones.
  const day = typeof entry?.["scanned_on"] === "string" &&
      /^\d{4}-\d{2}-\d{2}$/.test(entry["scanned_on"] as string)
    ? new Date(`${entry["scanned_on"]}T12:00:00Z`)
    : undefined;
  const scannedAt = day && !isNaN(day.getTime()) ? day : undefined;
  if (!scannedAt) reasons.push("missing_scan_time");
  // A day ahead of the server's clock is still "today" somewhere in the US.
  else if (scannedAt.getTime() > now.getTime() + 36 * 3600_000) {
    reasons.push("scanned_in_future");
  }

  const weightKg = firstNum(entry, "weight_kg");
  const pct = firstNum(entry, "body_fat_pct");
  const leanKg = firstNum(entry, "lean_kg");
  if (weightKg === undefined || pct === undefined || leanKg === undefined) {
    reasons.push("missing_totals");
  }
  if (weightKg !== undefined && (weightKg < 20 || weightKg > 350)) {
    reasons.push("weight_out_of_range");
  }
  if (pct !== undefined && (pct < 2 || pct > 70)) {
    reasons.push("body_fat_out_of_range");
  }

  const fatKg = weightKg !== undefined && pct !== undefined
    ? (weightKg * pct) / 100
    : undefined;
  // Fat and lean must fit inside the weight (2% slack for rounding on the
  // report), and lean cannot be a sliver of it.
  if (fatKg !== undefined && leanKg !== undefined && weightKg !== undefined) {
    if (fatKg + leanKg > weightKg * 1.02 || leanKg < weightKg * 0.2) {
      reasons.push("totals_do_not_add_up");
    }
  }

  // Bone: as typed, else what the weight leaves after fat and lean (DEXA
  // total mass is fat + lean + bone) when that is a plausible amount.
  const typedBone = within(reasons, firstNum(entry, "bone_kg"), 0, 50);
  const leftover = fatKg !== undefined && leanKg !== undefined &&
      weightKg !== undefined
    ? weightKg - fatKg - leanKg
    : undefined;
  const boneKg = typedBone ??
    (leftover !== undefined &&
        leftover >= PLAUSIBLE_BONE_KG[0] &&
        leftover <= PLAUSIBLE_BONE_KG[1]
      ? leftover
      : undefined);

  const regionsIn = obj(entry?.["regions"]);
  const regions = regionsIn
    ? parseRegions(regionsIn, leanKg, fatKg, reasons)
    : [];

  const scan: NormalizedScan = {
    source: "manual",
    provider_scan_id: providerScanId,
    scanned_at: (scannedAt ?? now).toISOString(),
    normalizer_version: MANUAL_NORMALIZER,
    status: "ok",
    weight_g: grams(within(reasons, weightKg, 0.001, 1000)),
    fat_g: grams(fatKg),
    lean_g: grams(within(reasons, leanKg, 0, 1000)),
    bone_g: grams(boneKg),
    body_fat_pct: pct === undefined ? undefined : round1(pct),
    vat_g: grams(within(reasons, firstNum(entry, "vat_kg"), 0, 50)),
    regions,
    bone_density: [],
    percentiles: [],
  };
  if (reasons.length > 0) scan.status = "needs_review";
  return { scan: dropUndefined(scan), reasons: [...new Set(reasons)] };
}
