// join-waitlist: the marketing website's waitlist form posts here (server to
// server, from its Next.js action). Checks a Cloudflare Turnstile token, then
// limits signups per visitor and in total, then adds the email through
// join_waitlist(). Answers the same way whether or not the email was already
// listed, and never logs the email or the visitor's IP.

export const MAX_BODY_BYTES = 4 * 1024;
/** Signups one visitor (one IP) may send per hour. */
export const PER_VISITOR_PER_HOUR = 5;
/** Signups across everyone per hour: a ceiling on a spam flood. */
export const TOTAL_PER_HOUR = 1000;

export interface WaitlistEntry {
  email: string;
  platform: "ios" | "android" | null;
  dexa: "bodyspec" | "other" | "none" | null;
  consent_version: string;
}

export interface Deps {
  /** Null while TURNSTILE_SECRET_KEY is unset: the check is skipped. */
  verifyCaptcha:
    | ((token: string, ip: string | null) => Promise<boolean>)
    | null;
  /** Counts one hit for subject in the join_waitlist bucket. */
  withinRateLimit(subject: string, limit: number): Promise<boolean>;
  /** A keyed hash of the IP, so rate-limit rows hold no raw address. */
  hashIp(ip: string): Promise<string>;
  join(entry: WaitlistEntry): Promise<void>;
  log(event: Record<string, unknown>): void;
}

const fail = (status: number, error: string) =>
  Response.json({ error }, { status });

const EMAIL = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method !== "POST") return fail(405, "method_not_allowed");

  const text = await req.text();
  if (new TextEncoder().encode(text).length > MAX_BODY_BYTES) {
    return fail(413, "payload_too_large");
  }
  let body: Record<string, unknown>;
  try {
    const parsed = JSON.parse(text);
    if (
      parsed === null || typeof parsed !== "object" || Array.isArray(parsed)
    ) {
      throw new Error("not an object");
    }
    body = parsed;
  } catch {
    return fail(400, "invalid_json");
  }

  const entry = parseEntry(body);
  if (!entry) return fail(400, "invalid_request");

  const ip = visitorIp(req);
  if (deps.verifyCaptcha) {
    const token = body["captcha_token"];
    const passed = typeof token === "string" && token.length > 0 &&
      token.length <= 2048 && (await deps.verifyCaptcha(token, ip));
    if (!passed) {
      deps.log({ event: "waitlist_refused", reason: "captcha" });
      return fail(403, "captcha_failed");
    }
  } else {
    deps.log({ event: "waitlist_captcha_not_configured" });
  }

  const visitor = ip ? `ip:${await deps.hashIp(ip)}` : "ip:unknown";
  if (
    !(await deps.withinRateLimit(visitor, PER_VISITOR_PER_HOUR)) ||
    !(await deps.withinRateLimit("all", TOTAL_PER_HOUR))
  ) {
    deps.log({ event: "waitlist_refused", reason: "rate_limited" });
    return Response.json({ error: "too_many_requests" }, {
      status: 429,
      headers: { "retry-after": "3600" },
    });
  }

  await deps.join(entry);
  deps.log({ event: "waitlist_joined" });
  return Response.json({ status: "ok" });
}

function parseEntry(body: Record<string, unknown>): WaitlistEntry | null {
  const email = body["email"];
  const platform = body["platform"] ?? null;
  const dexa = body["dexa"] ?? null;
  const consent = body["consent_version"];
  if (
    typeof email !== "string" || email.length > 254 ||
    !EMAIL.test(email.trim())
  ) return null;
  if (platform !== null && platform !== "ios" && platform !== "android") {
    return null;
  }
  if (
    dexa !== null && dexa !== "bodyspec" && dexa !== "other" && dexa !== "none"
  ) return null;
  if (
    typeof consent !== "string" || consent.length < 1 || consent.length > 32
  ) {
    return null;
  }
  return {
    email: email.trim().toLowerCase(),
    platform,
    dexa,
    consent_version: consent,
  };
}

/** The website forwards its visitor's address in x-visitor-ip; anything else
 * calling directly is keyed by the address it connects from. Either can be
 * forged, so the CAPTCHA, not this, is the real gate. */
function visitorIp(req: Request): string | null {
  const forwarded = req.headers.get("x-visitor-ip") ??
    req.headers.get("x-forwarded-for")?.split(",")[0];
  const ip = forwarded?.trim() ?? "";
  return ip.length > 0 && ip.length <= 64 ? ip : null;
}
