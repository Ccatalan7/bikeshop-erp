// Lee por la vía oficial lo que el taller ya compró en AliExpress
// (20261228080000). La llama la base con un boleto de un solo uso: cada
// madrugada, cuando alguien pide los precios de hoy y al autorizar la cuenta.

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { readAliExpress, type ReadingList } from "../_shared/aliexpress_catalog.ts";
import { aliExpressApp, AliExpressError } from "../_shared/aliexpress_client.ts";

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

serve(async (req) => {
  if (req.method !== "POST") return json({ ok: false, error: "method_not_allowed" }, 405);
  const raw = await req.text();
  let body: Record<string, unknown> = {};
  try {
    if (raw.length <= 1024) body = JSON.parse(raw) ?? {};
  } catch (_) {
    body = {};
  }
  const tenantId = String(body.tenant_id ?? "");
  const ticket = String(body.ticket ?? "");
  if (!uuid.test(tenantId) || !ticket) return json({ ok: false, error: "invalid_request" }, 400);
  const db = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { autoRefreshToken: false, persistSession: false } },
  );
  const { data: list } = await db.rpc("redeem_aliexpress_reading", {
    p_tenant_id: tenantId,
    p_ticket: ticket,
  });
  if (!list) return json({ ok: false, error: "ticket_not_valid" }, 401);
  const reading = list as ReadingList;
  const save = async (
    quotes: unknown[],
    orders: unknown[],
    finished = false,
    error: string | null = null,
  ) => {
    const { error: failed } = await db.rpc("store_aliexpress_reading", {
      p_tenant_id: tenantId,
      p_run: reading.run,
      p_quotes: quotes,
      p_orders: orders,
      p_finished: finished,
      p_error: error,
    });
    if (failed) throw new AliExpressError("store_failed");
  };
  try {
    const app = aliExpressApp();
    if (!app) throw new AliExpressError("app_key_missing");
    const { data: token } = await db.rpc("get_aliexpress_access_token", { p_tenant_id: tenantId });
    if (!token) throw new AliExpressError("not_connected");
    const tally = await readAliExpress(reading, app, String(token), save, fetch, {
      look: (method, shape) =>
        console.log("[ALIEXPRESS-CATALOG] shape", method, JSON.stringify(shape).slice(0, 9_000)),
    });
    await save([], [], true, tally.error);
    // Cuentas y códigos: nunca una llave ni lo que dice una publicación.
    console.log("[ALIEXPRESS-CATALOG]", JSON.stringify(tally));
    return json({ ok: true, ...tally });
  } catch (error) {
    const code = error instanceof AliExpressError ? error.code : "unexpected";
    console.error("[ALIEXPRESS-CATALOG]", code);
    await save([], [], true, code).catch(() => {});
    return json({ ok: false, error: code }, 502);
  }
});
