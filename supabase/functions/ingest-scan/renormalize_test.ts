// deno-lint-ignore-file no-explicit-any -- fixtures are untyped JSON
import { assertEquals } from "@std/assert";
import { renormalize, type StoredScan } from "./renormalize.ts";

const bodyspec = JSON.parse(
  Deno.readTextFileSync(
    new URL("./fixtures/bodyspec_result.json", import.meta.url),
  ),
);

const row = (o: Partial<StoredScan>): StoredScan => ({
  id: "s",
  user_id: "u1",
  source: "bodyspec",
  provider_scan_id: "0f3c9a7e5b2d4c8a9e1f6b3d7a2c5e90",
  normalizer_version: "bodyspec-n0",
  raw: {
    fetched_at: "2026-11-18T12:00:00Z",
    payload: bodyspec,
    content_sha256: "a".repeat(64),
  },
  ...o,
});

function deps(rows: StoredScan[], fail = false) {
  const writes: { userId: string; raw: any; scan: any }[] = [];
  const logs: Record<string, unknown>[] = [];
  return {
    writes,
    logs,
    deps: {
      page: (offset: number, limit: number) =>
        Promise.resolve(rows.slice(offset, offset + limit)),
      ingest: (userId: string, raw: any, scan: any) => {
        if (fail) return Promise.reject(new Error("boom 12400"));
        writes.push({ userId, raw, scan });
        return Promise.resolve({ status: "updated" });
      },
      log: (e: Record<string, unknown>) => logs.push(e),
      now: () => new Date("2026-11-19T00:00:00Z"),
    },
  };
}

Deno.test("a dry run counts what would change and writes nothing", async () => {
  const d = deps([row({}), row({ id: "t" })]);
  const s = await renormalize(d.deps);
  assertEquals(d.writes.length, 0);
  assertEquals(s.seen, 2);
  assertEquals(s.changes, { "bodyspec-n0 -> bodyspec-n1": 2 });
});

Deno.test("--apply rewrites old versions from the same raw payload", async () => {
  const r = row({});
  const d = deps([r]);
  const s = await renormalize(d.deps, { apply: true });
  assertEquals(s.rewritten, 1);
  assertEquals(d.writes[0].raw, r.raw);
  assertEquals(d.writes[0].userId, "u1");
  assertEquals(d.writes[0].scan.normalizer_version, "bodyspec-n1");
});

Deno.test("skips current versions, missing raw data and unknown sources", async () => {
  const d = deps([
    row({ normalizer_version: "bodyspec-n1" }),
    row({ raw: null }),
    row({ source: "pdf" }),
  ]);
  const s = await renormalize(d.deps, { apply: true });
  assertEquals([s.current, s.noRaw, s.unknownSource, s.rewritten], [
    1,
    1,
    1,
    0,
  ]);
});

Deno.test("pages through every scan", async () => {
  const rows = Array.from({ length: 5 }, (_, i) => row({ id: `s${i}` }));
  const d = deps(rows);
  const s = await renormalize(d.deps, { pageSize: 2 });
  assertEquals(s.seen, 5);
});

Deno.test("a failed write is counted and logs no detail", async () => {
  const d = deps([row({})], true);
  const s = await renormalize(d.deps, { apply: true });
  assertEquals(s.failed, 1);
  assertEquals(JSON.stringify(d.logs).includes("12400"), false);
  assertEquals(JSON.stringify(d.logs).includes("u1"), false);
});
