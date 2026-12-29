// Lee qué cupones de AliExpress rigen hoy en Chile (20261229210000). La llama la
// base con un boleto de un solo uso: cada tres horas cuando está por empezar una
// campaña y una vez al día el resto del tiempo.

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk@1.16.0";
import {
  couponDigest,
  couponsRequest,
  downloadCouponPage,
  readCoupons,
  type SeenSale,
} from "../_shared/aliexpress_coupons.ts";
import {
  type ClaudeModelsRpc,
  loadClaudeModels,
  noteClaudeCall,
} from "../_shared/claude_models.ts";
import { claudeCostMicrousd, claudeTokenUsage } from "../_shared/claude_pricing.ts";
import { claudeCallError } from "../_shared/claude_stop.ts";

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
  const { data } = await db.rpc("redeem_aliexpress_coupons", {
    p_tenant_id: tenantId,
    p_ticket: ticket,
  });
  const asked = data as { today?: string; digest?: string } | null;
  if (!asked?.today) return json({ ok: false, error: "ticket_not_valid" }, 401);
  const store = async (digest: string | null, sales: SeenSale[] | null, error: string | null) => {
    const { data: kept, error: failed } = await db.rpc("store_aliexpress_coupons", {
      p_digest: digest,
      p_sales: sales,
      p_error: error,
    });
    return failed ? null : Number(kept);
  };
  const text = await downloadCouponPage();
  if (!text) {
    await store(null, null, "page_not_read");
    return json({ ok: false, error: "page_not_read" }, 502);
  }
  const digest = await couponDigest(text);
  if (digest === asked.digest) {
    await store(digest, null, null);
    return json({ ok: true, same: true });
  }
  const rpc: ClaudeModelsRpc = (fn, args) => db.rpc(fn, args);
  let model = "";
  let failure: string | null = null;
  try {
    const key = Deno.env.get("ANTHROPIC_API_KEY") ?? "";
    if (!key) throw new Error("claude_key_missing");
    model = (await loadClaudeModels(rpc)).task_text;
    const anthropic = new Anthropic({ apiKey: key, timeout: 60_000, maxRetries: 1 });
    const message = await anthropic.messages.create(
      { ...couponsRequest(text, asked.today), model } as unknown as Parameters<
        typeof anthropic.messages.create
      >[0],
    ) as unknown as Record<string, unknown>;
    const tokens = claudeTokenUsage(message.usage);
    const cost = claudeCostMicrousd(model, tokens);
    if (cost !== null) {
      await db.from("ai_usage_events").insert({
        tenant_id: tenantId,
        source: "erp_tasks",
        model,
        input_tokens: tokens.inputTokens,
        output_tokens: tokens.outputTokens,
        cache_write_1h_tokens: tokens.cacheWrite1hTokens,
        cache_write_5m_tokens: tokens.cacheWrite5mTokens,
        cache_read_tokens: tokens.cacheReadTokens,
        cost_microusd: cost,
      });
    }
    const read = readCoupons(message, text);
    failure = read.failure;
    const kept = await store(digest, failure ? null : read.sales, failure);
    // Cuentas y códigos públicos: nada del taller.
    console.log("[ALIEXPRESS-COUPONS]", JSON.stringify({ sales: read.sales, kept, failure }));
    return json({ ok: !failure, kept });
  } catch (thrown) {
    failure = claudeCallError(thrown);
    console.error("[ALIEXPRESS-COUPONS]", failure);
    await store(null, null, failure);
    return json({ ok: false, error: failure }, 502);
  } finally {
    if (model) await noteClaudeCall(rpc, { route: "task_text", model, error: failure });
  }
});
