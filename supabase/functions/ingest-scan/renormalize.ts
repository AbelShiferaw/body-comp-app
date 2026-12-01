// Re-reads stored scans through the current normalizers (sync LLD
// "Re-normalizing"). Run by us after a normalizer version bump, never on a
// schedule. Each stored raw payload is normalized again and written through
// ingest_normalized_scan, which rewrites the scan rows when the normalizer
// version is new and leaves them alone otherwise.
//
//   SUPABASE_URL=... SUPABASE_SERVICE_ROLE_KEY=... \
//     deno run --allow-env --allow-net --allow-read renormalize.ts          # dry run
//     deno run --allow-env --allow-net --allow-read renormalize.ts --apply  # write
//
// On the hosted project, run the "Re-read stored scans" workflow instead.
//
// Logs counts, sources and versions only: never ids in the clear or body
// numbers.

import { SOURCES } from "./handler.ts";
import type { NormalizedScan } from "./normalized.ts";

export interface StoredScan {
  id: string;
  user_id: string;
  source: string;
  provider_scan_id: string;
  normalizer_version: string;
  raw: { fetched_at: string; payload: unknown; content_sha256: string } | null;
}

export interface RenormalizeDeps {
  /** One page of scans with their current raw payload, oldest first. */
  page(offset: number, limit: number): Promise<StoredScan[]>;
  ingest(
    userId: string,
    raw: StoredScan["raw"],
    scan: NormalizedScan,
  ): Promise<{ status: string }>;
  log(event: Record<string, unknown>): void;
  now(): Date;
}

export interface RenormalizeSummary {
  seen: number;
  current: number;
  noRaw: number;
  unknownSource: number;
  rewritten: number;
  needsReview: number;
  failed: number;
  /** "bodyspec-n1 -> bodyspec-n2": count. */
  changes: Record<string, number>;
}

export async function renormalize(
  deps: RenormalizeDeps,
  { apply = false, pageSize = 500 } = {},
): Promise<RenormalizeSummary> {
  const s: RenormalizeSummary = {
    seen: 0,
    current: 0,
    noRaw: 0,
    unknownSource: 0,
    rewritten: 0,
    needsReview: 0,
    failed: 0,
    changes: {},
  };
  for (let offset = 0;; offset += pageSize) {
    const rows = await deps.page(offset, pageSize);
    for (const row of rows) {
      s.seen++;
      const source = Object.hasOwn(SOURCES, row.source)
        ? SOURCES[row.source]
        : undefined;
      if (!source) {
        s.unknownSource++;
        continue;
      }
      if (!row.raw || row.raw.payload === null) {
        s.noRaw++;
        continue;
      }
      const { scan } = source.normalize(
        row.provider_scan_id,
        row.raw.payload as Record<string, unknown>,
        deps.now(),
      );
      if (scan.normalizer_version === row.normalizer_version) {
        s.current++;
        continue;
      }
      const change = `${row.normalizer_version} -> ${scan.normalizer_version}`;
      s.changes[change] = (s.changes[change] ?? 0) + 1;
      if (scan.status === "needs_review") s.needsReview++;
      if (!apply) continue;
      try {
        await deps.ingest(row.user_id, row.raw, scan);
        s.rewritten++;
      } catch (e) {
        s.failed++;
        deps.log({
          event: "renormalize_failed",
          source: row.source,
          error: e instanceof Error ? e.name : "unknown",
        });
      }
    }
    if (rows.length < pageSize) break;
  }
  deps.log({ event: "renormalize_done", apply, ...s });
  return s;
}

if (import.meta.main) {
  const { createClient } = await import("@supabase/supabase-js");
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ??
    Deno.env.get("SUPABASE_SECRET_KEY");
  if (!url || !key) {
    console.error("Set SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY");
    Deno.exit(2);
  }
  const admin = createClient(url, key, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const apply = Deno.args.includes("--apply");
  const summary = await renormalize({
    async page(offset, limit) {
      const { data, error } = await admin
        .from("scans")
        .select(
          "id, user_id, source, provider_scan_id, normalizer_version, raw_payload_id",
        )
        .order("created_at")
        .order("id")
        .range(offset, offset + limit - 1);
      if (error) throw new Error(`list scans: ${error.code}`);
      const ids = data.map((r) => r.raw_payload_id).filter((x) => x);
      const raws = new Map<string, StoredScan["raw"]>();
      if (ids.length > 0) {
        const { data: rd, error: re } = await admin
          .from("raw_payloads")
          .select("id, fetched_at, payload, content_sha256")
          .in("id", ids);
        if (re) throw new Error(`list raw payloads: ${re.code}`);
        for (const r of rd) raws.set(r.id, r);
      }
      return data.map((r) => ({
        ...r,
        raw: r.raw_payload_id ? raws.get(r.raw_payload_id) ?? null : null,
      }));
    },
    async ingest(userId, raw, scan) {
      const { data, error } = await admin.rpc("ingest_normalized_scan", {
        p_user_id: userId,
        p_raw: raw,
        p_scan: scan,
      });
      if (error) throw new Error(`ingest: ${error.code}`);
      return data;
    },
    log: (e) => console.log(JSON.stringify(e)),
    now: () => new Date(),
  }, { apply });
  if (!apply) console.log("Dry run. Add --apply to rewrite the scans.");
  Deno.exit(summary.failed > 0 ? 1 : 0);
}
