import { assertEquals } from "@std/assert";
import { normalizeManual } from "./normalize_manual.ts";

const now = new Date("2026-11-19T00:00:00Z");
const id = "3b7f0a52-9c1e-4d8b-a6f2-5e0c9d1b7a43";
const entry = (e: Record<string, unknown>) => ({
  entry: {
    scanned_on: "2026-11-08",
    weight_kg: 70,
    body_fat_pct: 10,
    lean_kg: 63.5,
    ...e,
  },
});

Deno.test("totals only: grams, bone from what the weight leaves, no regions", () => {
  const { scan, reasons } = normalizeManual(id, entry({}), now);
  assertEquals(reasons, []);
  assertEquals(scan, {
    source: "manual",
    provider_scan_id: id,
    scanned_at: "2026-11-08T12:00:00.000Z",
    normalizer_version: "manual-n1",
    status: "ok",
    weight_g: 70000,
    fat_g: 7000,
    lean_g: 63500,
    // 70 - 7 - 63.5 = -0.5 kg: no bone mass to keep.
    body_fat_pct: 10,
    regions: [],
    bone_density: [],
    percentiles: [],
  });
});

Deno.test("bone: typed wins; an implausible leftover is left out", () => {
  assertEquals(
    normalizeManual(id, entry({ lean_kg: 60, bone_kg: 2.9 }), now).scan.bone_g,
    2900,
  );
  // 70 - 7 - 60 = 3 kg: plausible.
  assertEquals(
    normalizeManual(id, entry({ lean_kg: 60 }), now).scan.bone_g,
    3000,
  );
  // 70 - 7 - 63 = 0 kg: not a bone mass.
  assertEquals(
    normalizeManual(id, entry({ lean_kg: 63 }), now).scan.bone_g,
    undefined,
  );
});

Deno.test("regions: all seven plus a derived head", () => {
  const r = (lean: number, fat: number) => ({
    lean_mass_kg: lean,
    fat_mass_kg: fat,
  });
  const { scan, reasons } = normalizeManual(
    id,
    entry({
      lean_kg: 60,
      regions: {
        left_arm: r(3.5, 0.6),
        right_arm: r(3.6, 0.6),
        left_leg: r(10, 1.6),
        right_leg: r(10.1, 1.6),
        trunk: r(28.5, 2.1),
        android: r(4, 0.3),
        gynoid: r(9, 1),
      },
    }),
    now,
  );
  assertEquals(reasons, []);
  assertEquals(scan.regions.length, 8);
  assertEquals(scan.regions.at(-1), {
    region: "head",
    lean_g: 4300,
    fat_g: 500,
    derived: true,
  });
});

for (
  const [name, e, reason] of [
    ["no date", { scanned_on: undefined }, "missing_scan_time"],
    ["a bad date", { scanned_on: "8 Nov" }, "missing_scan_time"],
    ["a future date", { scanned_on: "2026-11-21" }, "scanned_in_future"],
    ["no lean", { lean_kg: undefined }, "missing_totals"],
    ["a tiny weight", { weight_kg: 7, lean_kg: 5 }, "weight_out_of_range"],
    ["1% body fat", { body_fat_pct: 1 }, "body_fat_out_of_range"],
    ["lean over the weight", { lean_kg: 66 }, "totals_do_not_add_up"],
    ["some regions", {
      regions: { trunk: { lean_mass_kg: 28, fat_mass_kg: 2 } },
    }, "missing_region"],
  ] as const
) {
  Deno.test(`refuses ${name}`, () => {
    const { scan, reasons } = normalizeManual(id, entry(e), now);
    assertEquals(reasons.includes(reason), true, reasons.join());
    assertEquals(scan.status, "needs_review");
  });
}

Deno.test("tomorrow's date is still today somewhere in the US", () => {
  const late = new Date("2026-11-19T04:00:00Z"); // Nov 18, 8 PM Pacific
  assertEquals(
    normalizeManual(id, entry({ scanned_on: "2026-11-19" }), late).reasons,
    [],
  );
});
