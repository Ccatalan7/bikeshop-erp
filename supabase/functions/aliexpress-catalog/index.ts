// Lee por la vía oficial lo que el taller ya compró en AliExpress
// (20261228080000). La llama la base con un boleto de un solo uso: cada
// madrugada, cuando alguien pide los precios de hoy y al autorizar la cuenta. Al
// terminar reconoce lo que se compró por primera vez (20261228230000).

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk@1.16.0";
import { readAliExpress, type ReadingList } from "../_shared/aliexpress_catalog.ts";
import { aliExpressApp, AliExpressError } from "../_shared/aliexpress_client.ts";
import { nameBoughtItems } from "../_shared/aliexpress_names.ts";
import { base64Of } from "../_shared/base64.ts";
import {
  type ClaudeModelsRpc,
  loadClaudeModels,
  noteClaudeCall,
} from "../_shared/claude_models.ts";
import { claudeCostMicrousd, claudeTokenUsage } from "../_shared/claude_pricing.ts";
import { claudeCallError } from "../_shared/claude_stop.ts";
import { downloadPhoto } from "../_shared/product_photo_copy.ts";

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
    const names = await recognize(db, tenantId);
    // Cuentas y códigos: nunca una llave ni lo que dice una publicación.
    console.log("[ALIEXPRESS-CATALOG]", JSON.stringify({ ...tally, names }));
    return json({ ok: true, ...tally });
  } catch (error) {
    const code = error instanceof AliExpressError ? error.code : "unexpected";
    console.error("[ALIEXPRESS-CATALOG]", code);
    await save([], [], true, code).catch(() => {});
    return json({ ok: false, error: code }, 502);
  }
});

/// Lo comprado que el taller nunca había comprado: qué producto es. Si Claude no
/// contesta, la compra queda igual y lo elige una persona.
// deno-lint-ignore no-explicit-any
async function recognize(db: ReturnType<typeof createClient<any>>, tenantId: string) {
  const key = Deno.env.get("ANTHROPIC_API_KEY") ?? "";
  if (!key) return { asked: 0, named: 0, failure: "claude_key_missing" };
  const rpc: ClaudeModelsRpc = (fn, args) => db.rpc(fn, args);
  const anthropic = new Anthropic({ apiKey: key, timeout: 90_000, maxRetries: 1 });
  let model = "";
  let asked = false;
  let failure: string | null = null;
  try {
    model = (await loadClaudeModels(rpc)).product_sheet_read;
    const outcome = await nameBoughtItems({
      rpc,
      model,
      ask: async (request) => {
        asked = true;
        const message = await anthropic.messages.create(
          { ...request, model } as unknown as Parameters<typeof anthropic.messages.create>[0],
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
        return message;
      },
      photo: async (url) => {
        const got = await downloadPhoto(fetch, url);
        return "bytes" in got
          ? { media_type: got.type.contentType, data: base64Of(got.bytes) }
          : null;
      },
    }, tenantId);
    failure = outcome.failure;
    return outcome;
  } catch (thrown) {
    failure = claudeCallError(thrown);
    return { asked: 0, named: 0, failure };
  } finally {
    if (asked) await noteClaudeCall(rpc, { route: "product_sheet_read", model, error: failure });
  }
}
