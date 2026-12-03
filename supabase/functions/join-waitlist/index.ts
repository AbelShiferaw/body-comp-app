// Edge function entry point. SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY come
// from the edge runtime; TURNSTILE_SECRET_KEY is an edge-function secret
// (`supabase secrets set`). Deployed without JWT checks (config.toml): the
// website calls it with only the publishable key.

import { createClient } from "@supabase/supabase-js";
import { type Deps, handle } from "./handler.ts";

const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const admin = createClient(Deno.env.get("SUPABASE_URL")!, serviceKey, {
  auth: { persistSession: false, autoRefreshToken: false },
});
const turnstileSecret = Deno.env.get("TURNSTILE_SECRET_KEY") ?? "";

const hmacKey = crypto.subtle.importKey(
  "raw",
  new TextEncoder().encode(serviceKey),
  { name: "HMAC", hash: "SHA-256" },
  false,
  ["sign"],
);

const deps: Deps = {
  verifyCaptcha: turnstileSecret
    ? async (token, ip) => {
      const form = new FormData();
      form.append("secret", turnstileSecret);
      form.append("response", token);
      if (ip) form.append("remoteip", ip);
      const res = await fetch(
        "https://challenges.cloudflare.com/turnstile/v0/siteverify",
        { method: "POST", body: form },
      );
      if (!res.ok) throw new Error(`siteverify answered ${res.status}`);
      const result = await res.json();
      return result?.success === true;
    }
    : null,
  async withinRateLimit(subject, limit) {
    const { data, error } = await admin.rpc("take_rate_limit", {
      p_subject: subject,
      p_bucket: "join_waitlist",
      p_limit: limit,
      p_window_seconds: 3600,
    });
    if (error) throw new Error(`rate limit check failed: ${error.code}`);
    return data === true;
  },
  async hashIp(ip) {
    const mac = await crypto.subtle.sign(
      "HMAC",
      await hmacKey,
      new TextEncoder().encode(ip),
    );
    return Array.from(new Uint8Array(mac).slice(0, 16))
      .map((b) => b.toString(16).padStart(2, "0")).join("");
  },
  async join(entry) {
    const { error } = await admin.rpc("join_waitlist", {
      p_email: entry.email,
      p_platform: entry.platform,
      p_dexa: entry.dexa,
      p_consent_version: entry.consent_version,
    });
    if (error) throw new Error(`join_waitlist failed: ${error.code}`);
  },
  log: (event) => console.log(JSON.stringify(event)),
};

Deno.serve(async (req) => {
  try {
    return await handle(req, deps);
  } catch (e) {
    console.log(JSON.stringify({
      event: "waitlist_error",
      error: e instanceof Error ? e.message : "unknown",
    }));
    return Response.json({ error: "internal" }, { status: 500 });
  }
});
