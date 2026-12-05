// Post-deploy smoke test: drives the deployed API the way the app and the
// website do, with two throwaway users, then deletes everything it made.
//
//   SUPABASE_URL=https://<ref>.supabase.co \
//   SUPABASE_PUBLISHABLE_KEY=sb_publishable_... \
//   SUPABASE_SECRET_KEY=sb_secret_... \
//   deno run --allow-env --allow-net tool/smoke/smoke_test.ts
//
// The secret key only creates and deletes the test users and the test
// waitlist row; every check runs as a user or with the publishable key.
// Prints one line per check and exits 1 if any check fails. Logs no emails,
// tokens or body numbers.

const url = requireEnv("SUPABASE_URL").replace(/\/$/, "");
const publishableKey = requireEnv("SUPABASE_PUBLISHABLE_KEY");
const secretKey = requireEnv("SUPABASE_SECRET_KEY");

const HEALTH_CONSENT = "health-data-2026-11";
/** SMOKE_RATE_LIMITS=1 also checks the rate limits (about 70 calls more). */
const checkRateLimits = Deno.env.get("SMOKE_RATE_LIMITS") === "1";
// As in the ingest-scan and join-waitlist handlers.
const INGEST_LIMIT_PER_HOUR = 60;
const WAITLIST_PER_VISITOR_PER_HOUR = 5;
const runId = crypto.randomUUID().slice(0, 8);
const results: { name: string; ok: boolean; detail: string }[] = [];

function requireEnv(name: string): string {
  const value = Deno.env.get(name);
  if (!value) {
    console.error(`Missing ${name}.`);
    Deno.exit(2);
  }
  return value;
}

function check(name: string, ok: boolean, detail = "") {
  results.push({ name, ok, detail });
  console.log(
    `${ok ? "PASS" : "FAIL"}  ${name}${detail ? `  (${detail})` : ""}`,
  );
}

/** Headers for a key. New-style keys (sb_...) go in apikey only; the gateway
 * turns them into a role. Legacy JWT keys also go in Authorization. */
function keyHeaders(key: string): Record<string, string> {
  return key.startsWith("eyJ")
    ? { apikey: key, authorization: `Bearer ${key}` }
    : { apikey: key };
}

interface Reply {
  status: number;
  body: unknown;
}

async function call(
  method: string,
  path: string,
  opts: {
    key?: string;
    jwt?: string;
    body?: unknown;
    prefer?: string;
    headers?: Record<string, string>;
  } = {},
): Promise<Reply> {
  const headers: Record<string, string> = {
    ...keyHeaders(opts.key ?? publishableKey),
    "content-type": "application/json",
    ...opts.headers,
  };
  if (opts.jwt) headers.authorization = `Bearer ${opts.jwt}`;
  if (opts.prefer) headers.prefer = opts.prefer;
  const res = await fetch(`${url}${path}`, {
    method,
    headers,
    body: opts.body === undefined ? undefined : JSON.stringify(opts.body),
  });
  const text = await res.text();
  let body: unknown = text;
  try {
    body = text ? JSON.parse(text) : null;
  } catch { /* keep the text */ }
  return { status: res.status, body };
}

const errorCode = (r: Reply) =>
  (r.body as Record<string, unknown> | null)?.["error"] ??
    (r.body as Record<string, unknown> | null)?.["error_code"] ?? "";

interface TestUser {
  id: string;
  jwt: string;
}

const createdUsers: { id: string; jwt?: string }[] = [];

async function createUser(label: string): Promise<TestUser> {
  const email = `smoke-${runId}-${label}@example.com`;
  const password = crypto.randomUUID() + "Aa1!";
  const created = await call("POST", "/auth/v1/admin/users", {
    key: secretKey,
    body: { email, password, email_confirm: true },
  });
  const id = (created.body as Record<string, unknown> | null)?.["id"];
  if (created.status !== 200 || typeof id !== "string") {
    throw new Error(`create user ${label}: HTTP ${created.status}`);
  }
  const record: { id: string; jwt?: string } = { id };
  createdUsers.push(record);

  let session = await call("POST", "/auth/v1/token?grant_type=password", {
    body: { email, password },
  });
  if (session.status !== 200) {
    // Auth CAPTCHA blocks password sign-in without a token; a magic link
    // minted with the secret key and verified directly needs none.
    const link = await call("POST", "/auth/v1/admin/generate_link", {
      key: secretKey,
      body: { type: "magiclink", email },
    });
    const tokenHash = (link.body as Record<string, unknown> | null)?.[
      "hashed_token"
    ] ??
      ((link.body as Record<string, unknown> | null)?.["properties"] as
        | Record<string, unknown>
        | undefined)?.["hashed_token"];
    session = await call("POST", "/auth/v1/verify", {
      body: { type: "magiclink", token_hash: tokenHash },
    });
  }
  const jwt = (session.body as Record<string, unknown> | null)?.[
    "access_token"
  ];
  if (session.status !== 200 || typeof jwt !== "string") {
    throw new Error(`sign in ${label}: HTTP ${session.status}`);
  }
  record.jwt = jwt;
  return { id, jwt };
}

function manualScan(providerScanId: string) {
  return {
    source: "manual",
    provider_scan_id: providerScanId,
    fetched_at: new Date().toISOString(),
    sections: {
      entry: {
        scanned_on: "2026-01-15",
        weight_kg: 80,
        body_fat_pct: 20,
        lean_kg: 60.8,
      },
    },
  };
}

async function run() {
  const health = await call("GET", "/auth/v1/health");
  check("auth is up", health.status === 200, `HTTP ${health.status}`);

  const a = await createUser("a");
  const b = await createUser("b");
  secondUser = b;
  check("test users created and signed in", true);

  const profile = await call("GET", `/rest/v1/profiles?select=id`, {
    jwt: a.jwt,
  });
  check(
    "profile row made on sign-up",
    profile.status === 200 && (profile.body as unknown[]).length === 1,
    `HTTP ${profile.status}`,
  );

  const unauth = await call("POST", "/functions/v1/ingest-scan", {
    body: manualScan(`smoke-${runId}`),
  });
  check(
    "ingest-scan refuses a call without a user",
    unauth.status === 401,
    `HTTP ${unauth.status}`,
  );

  const noConsent = await call("POST", "/functions/v1/ingest-scan", {
    jwt: a.jwt,
    body: manualScan(`smoke-${runId}`),
  });
  check(
    "ingest-scan refuses a user without health consent",
    noConsent.status === 403 && errorCode(noConsent) === "consent_required",
    `HTTP ${noConsent.status} ${errorCode(noConsent)}`,
  );

  const consent = await call("POST", "/rest/v1/consents", {
    jwt: a.jwt,
    body: {
      user_id: a.id,
      kind: "health_data",
      document_version: HEALTH_CONSENT,
    },
    prefer: "return=minimal",
  });
  check(
    "health consent recorded",
    consent.status === 201,
    `HTTP ${consent.status}`,
  );

  const ingest = await call("POST", "/functions/v1/ingest-scan", {
    jwt: a.jwt,
    body: manualScan(`smoke-${runId}`),
  });
  const outcome = ingest.body as Record<string, unknown> | null;
  const scanId = outcome?.["scan_id"];
  check(
    "ingest-scan stores a manual scan",
    ingest.status === 200 && outcome?.["status"] === "created" &&
      typeof scanId === "string",
    `HTTP ${ingest.status} ${outcome?.["status"] ?? errorCode(ingest)}`,
  );

  const again = await call("POST", "/functions/v1/ingest-scan", {
    jwt: a.jwt,
    body: manualScan(`smoke-${runId}`),
  });
  check(
    "ingest-scan is idempotent",
    again.status === 200 &&
      (again.body as Record<string, unknown>)?.["status"] === "unchanged",
    `HTTP ${again.status} ${
      (again.body as Record<string, unknown>)?.["status"]
    }`,
  );

  const invalid = await call("POST", "/functions/v1/ingest-scan", {
    jwt: a.jwt,
    body: {
      ...manualScan(`smoke-${runId}-bad`),
      sections: { entry: { scanned_on: "2026-01-15", weight_kg: 80 } },
    },
  });
  check(
    "ingest-scan refuses an incomplete entry",
    invalid.status === 422 && errorCode(invalid) === "invalid_entry",
    `HTTP ${invalid.status} ${errorCode(invalid)}`,
  );

  const read = await call(
    "GET",
    `/rest/v1/scans?id=eq.${scanId}&select=id,source,status,weight_g,lean_g`,
    { jwt: a.jwt },
  );
  const row = (read.body as Record<string, unknown>[] | null)?.[0];
  check(
    "owner reads the scan back",
    read.status === 200 && row?.["source"] === "manual" &&
      row?.["status"] === "ok" && row?.["weight_g"] === 80000 &&
      row?.["lean_g"] === 60800,
    `HTTP ${read.status}`,
  );

  const exported = await call("POST", "/rest/v1/rpc/export_my_data", {
    jwt: a.jwt,
    body: {},
  });
  const exportedScans = (exported.body as Record<string, unknown> | null)?.[
    "scans"
  ];
  check(
    "export_my_data includes the scan",
    exported.status === 200 && Array.isArray(exportedScans) &&
      exportedScans.length === 1,
    `HTTP ${exported.status}`,
  );

  // Row-level security: B sees and changes nothing of A's.
  const bScan = await call("GET", `/rest/v1/scans?id=eq.${scanId}&select=id`, {
    jwt: b.jwt,
  });
  check(
    "another user cannot read the scan",
    bScan.status === 200 && (bScan.body as unknown[]).length === 0,
    `HTTP ${bScan.status}`,
  );
  const bRegions = await call(
    "GET",
    `/rest/v1/scan_regions?scan_id=eq.${scanId}&select=scan_id`,
    { jwt: b.jwt },
  );
  check(
    "another user cannot read the scan's regions",
    bRegions.status === 200 && (bRegions.body as unknown[]).length === 0,
    `HTTP ${bRegions.status}`,
  );
  const bConsents = await call(
    "GET",
    `/rest/v1/consents?user_id=eq.${a.id}&select=id`,
    { jwt: b.jwt },
  );
  check(
    "another user cannot read consents",
    bConsents.status === 200 && (bConsents.body as unknown[]).length === 0,
    `HTTP ${bConsents.status}`,
  );
  const bUpdate = await call("PATCH", `/rest/v1/scans?id=eq.${scanId}`, {
    jwt: b.jwt,
    body: { photo_pair_status: "skipped" },
    prefer: "return=representation",
  });
  check(
    "another user cannot change the scan",
    bUpdate.status === 200 && (bUpdate.body as unknown[]).length === 0,
    `HTTP ${bUpdate.status}`,
  );
  const bDelete = await call("DELETE", `/rest/v1/scans?id=eq.${scanId}`, {
    jwt: b.jwt,
    prefer: "return=representation",
  });
  check(
    "another user cannot delete the scan",
    bDelete.status === 200 && (bDelete.body as unknown[]).length === 0,
    `HTTP ${bDelete.status}`,
  );
  const anonScans = await call("GET", "/rest/v1/scans?select=id");
  check(
    "signed-out callers read no scans",
    anonScans.status === 401 || anonScans.status === 403 ||
      (anonScans.status === 200 && (anonScans.body as unknown[]).length === 0),
    `HTTP ${anonScans.status}`,
  );
  const anonWaitlist = await call("GET", "/rest/v1/waitlist?select=email");
  check(
    "signed-out callers cannot read the waitlist",
    anonWaitlist.status === 401 || anonWaitlist.status === 403 ||
      (anonWaitlist.status === 200 &&
        (anonWaitlist.body as unknown[]).length === 0),
    `HTTP ${anonWaitlist.status}`,
  );

  // Waitlist, as the website calls it. With Turnstile configured the call
  // has no token and is refused; that still shows the function is deployed.
  const waitlistEmail = `smoke-${runId}-waitlist@example.com`;
  const joined = await call("POST", "/functions/v1/join-waitlist", {
    body: { email: waitlistEmail, consent_version: "smoke-test" },
  });
  const code = errorCode(joined);
  const captchaOn = joined.status === 403 && code === "captcha_failed";
  const rateLimited = joined.status === 429;
  check(
    "join-waitlist answers",
    joined.status === 200 || captchaOn || rateLimited,
    captchaOn
      ? "Turnstile on: refused without a token, as expected"
      : rateLimited
      ? "rate limited for this IP"
      : `HTTP ${joined.status} ${code}`,
  );
  if (joined.status === 200) {
    const removed = await call(
      "DELETE",
      `/rest/v1/waitlist?email=eq.${encodeURIComponent(waitlistEmail)}`,
      { key: secretKey, prefer: "return=representation" },
    );
    check(
      "waitlist row stored (then removed)",
      removed.status === 200 && (removed.body as unknown[]).length === 1,
      `HTTP ${removed.status}`,
    );
  }
}

async function rateLimits(user: TestUser) {
  // ingest-scan counts a call before reading its body, so empty bodies
  // (400 invalid_json) use up the hour without writing anything.
  const statuses: number[] = [];
  for (let i = 0; i <= INGEST_LIMIT_PER_HOUR; i++) {
    const res = await fetch(`${url}/functions/v1/ingest-scan`, {
      method: "POST",
      headers: {
        ...keyHeaders(publishableKey),
        authorization: `Bearer ${user.jwt}`,
      },
      body: "",
    });
    statuses.push(res.status);
    const retryAfter = res.headers.get("retry-after");
    await res.body?.cancel();
    if (res.status === 429) {
      check(
        `ingest-scan answers 429 after ${INGEST_LIMIT_PER_HOUR} calls an hour`,
        i === INGEST_LIMIT_PER_HOUR && retryAfter === "3600",
        `429 on call ${i + 1}, retry-after ${retryAfter}`,
      );
      break;
    }
  }
  if (!statuses.includes(429)) {
    check(
      `ingest-scan answers 429 after ${INGEST_LIMIT_PER_HOUR} calls an hour`,
      false,
      `no 429 in ${statuses.length} calls`,
    );
  }

  // join-waitlist, per visitor. A made-up visitor address (TEST-NET-3,
  // never a real visitor) keeps real IPs out of it.
  const visitor = `203.0.113.${1 + Math.floor(Math.random() * 254)}`;
  const emails: string[] = [];
  let refusedAt = 0;
  for (let i = 1; i <= WAITLIST_PER_VISITOR_PER_HOUR + 1; i++) {
    const email = `smoke-${runId}-rl${i}@example.com`;
    const res = await call("POST", "/functions/v1/join-waitlist", {
      body: { email, consent_version: "smoke-test" },
      headers: { "x-visitor-ip": visitor },
    });
    if (res.status === 200) emails.push(email);
    if (res.status === 403 && errorCode(res) === "captcha_failed") {
      console.log(
        "SKIP  join-waitlist rate limit  (Turnstile is on; calls need a token)",
      );
      refusedAt = -1;
      break;
    }
    if (res.status === 429) {
      refusedAt = i;
      break;
    }
  }
  if (refusedAt !== -1) {
    check(
      `join-waitlist answers 429 after ${WAITLIST_PER_VISITOR_PER_HOUR} signups per visitor an hour`,
      refusedAt === WAITLIST_PER_VISITOR_PER_HOUR + 1,
      refusedAt ? `429 on call ${refusedAt}` : "no 429",
    );
  }
  for (const email of emails) {
    await call(
      "DELETE",
      `/rest/v1/waitlist?email=eq.${encodeURIComponent(email)}`,
      { key: secretKey },
    );
  }
}

async function cleanUp() {
  for (const user of createdUsers) {
    // Deleting the user cascades to profile, consents, scans and regions.
    let res = await deleteUser(user.id);
    const why = res.status === 200
      ? ""
      : ` ${(res.body as Record<string, unknown> | null)?.["msg"] ?? ""}`;
    check("test user deleted", res.status === 200, `HTTP ${res.status}${why}`);
    if (res.status !== 200 && user.jwt) {
      // Never leave a test user behind: remove its scans as the user, then
      // try again.
      await call("DELETE", `/rest/v1/scans?user_id=eq.${user.id}`, {
        jwt: user.jwt,
      });
      res = await deleteUser(user.id);
      console.log(
        `      cleanup after deleting its scans first: HTTP ${res.status}`,
      );
    }
  }
}

const deleteUser = (id: string) =>
  call("DELETE", `/auth/v1/admin/users/${id}`, { key: secretKey });

let secondUser: TestUser | undefined;

try {
  await run();
  if (checkRateLimits && secondUser) await rateLimits(secondUser);
} catch (e) {
  check("smoke test ran to the end", false, (e as Error).message);
} finally {
  await cleanUp();
}

const failed = results.filter((r) => !r.ok).length;
console.log(`\n${results.length - failed} passed, ${failed} failed.`);
Deno.exit(failed > 0 ? 1 : 0);
