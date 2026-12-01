import { assertEquals } from "@std/assert";
import {
  type Deps,
  handle,
  PER_VISITOR_PER_HOUR,
  type WaitlistEntry,
} from "./handler.ts";

function fakeDeps(overrides: Partial<Deps> = {}) {
  const joined: WaitlistEntry[] = [];
  const hits: { subject: string; limit: number }[] = [];
  const logs: Record<string, unknown>[] = [];
  const deps: Deps = {
    verifyCaptcha: (token) => Promise.resolve(token === "good"),
    withinRateLimit: (subject, limit) => {
      hits.push({ subject, limit });
      return Promise.resolve(true);
    },
    hashIp: (ip) => Promise.resolve(`h(${ip})`),
    join: (entry) => {
      joined.push(entry);
      return Promise.resolve();
    },
    log: (e) => logs.push(e),
    ...overrides,
  };
  return { deps, joined, hits, logs };
}

const valid = {
  email: "  Someone@Example.test ",
  platform: "ios",
  dexa: "bodyspec",
  consent_version: "2026-11-20",
  captcha_token: "good",
};

const post = (body: unknown, ip = "203.0.113.7") =>
  new Request("http://localhost/join-waitlist", {
    method: "POST",
    headers: { "content-type": "application/json", "x-visitor-ip": ip },
    body: typeof body === "string" ? body : JSON.stringify(body),
  });

Deno.test("adds a checked entry, lower-cased and trimmed", async () => {
  const { deps, joined, hits, logs } = fakeDeps();
  const res = await handle(post(valid), deps);
  assertEquals(res.status, 200);
  assertEquals(joined, [{
    email: "someone@example.test",
    platform: "ios",
    dexa: "bodyspec",
    consent_version: "2026-11-20",
  }]);
  assertEquals(hits[0], {
    subject: "ip:h(203.0.113.7)",
    limit: PER_VISITOR_PER_HOUR,
  });
  assertEquals(hits[1].subject, "all");
  // No email or IP in the logs.
  const text = JSON.stringify(logs);
  assertEquals(text.includes("example.test"), false);
  assertEquals(text.includes("203.0.113.7"), false);
});

Deno.test("refuses a missing or failed CAPTCHA before counting", async () => {
  for (const token of [undefined, "bad", ""]) {
    const { deps, joined, hits } = fakeDeps();
    const res = await handle(post({ ...valid, captcha_token: token }), deps);
    assertEquals(res.status, 403);
    assertEquals(await res.json(), { error: "captcha_failed" });
    assertEquals(joined.length, 0);
    assertEquals(hits.length, 0);
  }
});

Deno.test("skips the CAPTCHA while no secret is set", async () => {
  const { deps, joined, logs } = fakeDeps({ verifyCaptcha: null });
  const res = await handle(post({ ...valid, captcha_token: undefined }), deps);
  assertEquals(res.status, 200);
  assertEquals(joined.length, 1);
  assertEquals(logs[0].event, "waitlist_captcha_not_configured");
});

Deno.test("a visitor or the whole site over the limit gets 429", async () => {
  for (const blocked of ["ip:h(203.0.113.7)", "all"]) {
    const { deps, joined } = fakeDeps({
      withinRateLimit: (subject) => Promise.resolve(subject !== blocked),
    });
    const res = await handle(post(valid), deps);
    assertEquals(res.status, 429);
    assertEquals(res.headers.get("retry-after"), "3600");
    assertEquals(joined.length, 0);
  }
});

Deno.test("rejects bad input", async () => {
  const { deps, joined } = fakeDeps();
  const cases: [unknown, number][] = [
    ["not json", 400],
    [[], 400],
    [{ ...valid, email: "nope" }, 400],
    [{ ...valid, email: `${"a".repeat(250)}@x.io` }, 400],
    [{ ...valid, platform: "windows" }, 400],
    [{ ...valid, dexa: "fit3d" }, 400],
    [{ ...valid, consent_version: "" }, 400],
    [{ ...valid, pad: "x".repeat(5000) }, 413],
  ];
  for (const [body, status] of cases) {
    assertEquals((await handle(post(body), deps)).status, status);
  }
  assertEquals(joined.length, 0);
  const get = new Request("http://localhost/join-waitlist");
  assertEquals((await handle(get, deps)).status, 405);
});

Deno.test("optional fields may be left out", async () => {
  const { deps, joined } = fakeDeps();
  const { platform: _p, dexa: _d, ...rest } = valid;
  assertEquals((await handle(post(rest), deps)).status, 200);
  assertEquals(joined[0].platform, null);
  assertEquals(joined[0].dexa, null);
});
