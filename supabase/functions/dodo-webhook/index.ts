// CrownBot - Dodo Payments webhook (Supabase Edge Function).
// Deploy: Supabase dashboard -> Edge Functions -> Deploy a new function -> Via Editor, name "dodo-webhook",
// paste this file, then turn OFF "Verify JWT" (Dodo does not send a Supabase token; the Dodo signature
// below is the check). Add the secret DODO_WEBHOOK_KEY (the whsec_... signing secret from Dodo ->
// Developer -> Webhooks). SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided by Supabase.
// Webhook URL to give Dodo: https://<project>.supabase.co/functions/v1/dodo-webhook

const SECRET = Deno.env.get("DODO_WEBHOOK_KEY") ?? "";
const SB_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SR_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

const unb64 = (s: string) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0));
const b64 = (u: Uint8Array) => btoa(String.fromCharCode(...u));
function same(a: string, b: string): boolean {            // constant-time compare
  if (a.length !== b.length) return false;
  let r = 0;
  for (let i = 0; i < a.length; i++) r |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return r === 0;
}
const reply = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method !== "POST") return reply(200, { ok: true, service: "crownbot-dodo-webhook" });
  if (!SECRET || !SB_URL || !SR_KEY) return reply(500, { error: "not configured" });

  const id = req.headers.get("webhook-id") ?? "";
  const ts = req.headers.get("webhook-timestamp") ?? "";
  const sig = req.headers.get("webhook-signature") ?? "";
  const body = await req.text();                              // the raw body: the signature covers it exactly
  if (!id || !ts || !sig) return reply(400, { error: "missing headers" });
  if (!/^\d+$/.test(ts) || Math.abs(Date.now() / 1000 - Number(ts)) > 300) return reply(400, { error: "old timestamp" });

  const key = await crypto.subtle.importKey("raw", unb64(SECRET.replace(/^whsec_/, "")),
    { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const mac = b64(new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(`${id}.${ts}.${body}`))));
  const ok = sig.split(" ").some((p) => { const [v, s] = p.split(","); return v === "v1" && !!s && same(s, mac); });
  if (!ok) return reply(401, { error: "bad signature" });

  let evt: unknown;
  try { evt = JSON.parse(body); } catch { return reply(400, { error: "bad json" }); }

  const r = await fetch(`${SB_URL}/rest/v1/rpc/kb_pay_apply`, {
    method: "POST",
    headers: { apikey: SR_KEY, Authorization: `Bearer ${SR_KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify({ p_id: id, p_evt: evt }),
  });
  const out = await r.text();
  if (!r.ok) { console.error("kb_pay_apply", r.status, out); return reply(500, { error: "db", status: r.status }); }
  console.log("dodo", (evt as { type?: string }).type, out);
  return new Response(out, { status: 200, headers: { "Content-Type": "application/json" } });   // no_account is logged, not retried
});
