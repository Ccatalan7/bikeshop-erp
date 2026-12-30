// Arma el presupuesto que alguien le pasó a Claude desde «Hoy» (20261231218000).
// La base lo pide con un boleto de un solo uso y nadie más: cada uno cuesta
// plata. Qué se manda y qué se acepta está en ../_shared/today_prepare.ts; los
// nombres y los precios los pone la base.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk@1.16.0";
import {
  type ClaudeModelsRpc,
  loadClaudeModels,
  noteClaudeCall,
} from "../_shared/claude_models.ts";
import { claudeCostMicrousd, claudeTokenUsage } from "../_shared/claude_pricing.ts";
import { claudeCallError } from "../_shared/claude_stop.ts";
import { parseTodayTicket, prepareQuote } from "../_shared/today_prepare.ts";

type Json = Record<string, unknown>;

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const ANTHROPIC_API_KEY = Deno.env.get("ANTHROPIC_API_KEY") ?? "";
// Un boleto es un uuid y 64 caracteres hexadecimales.
const MAX_REQUEST_BYTES = 512;

const reply = (body: unknown, status: number) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });

Deno.serve(async (request) => {
  if (request.method !== "POST") return reply({ error: "method_not_allowed" }, 405);
  const raw = await request.text();
  let payload: unknown = null;
  if (raw.length <= MAX_REQUEST_BYTES) {
    try {
      payload = JSON.parse(raw);
    } catch (_) {
      payload = null;
    }
  }
  const ticket = parseTodayTicket(payload);
  if (!ticket) return reply({ error: "invalid_ticket" }, 400);
  if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY || !ANTHROPIC_API_KEY) {
    return reply({ error: "server_not_configured" }, 503);
  }

  const work = prepare(ticket.workId, ticket.token)
    // Códigos, cuentas y tiempo. Nunca lo leído ni un id.
    .then((outcome) => console.log("[TODAY-PREPARE]", JSON.stringify(outcome)))
    .catch(() => console.error("[TODAY-PREPARE] crashed"));
  // La base no espera: se contesta al tiro y el trabajo sigue por detrás.
  const runtime = (globalThis as {
    EdgeRuntime?: { waitUntil?: (work: Promise<unknown>) => void };
  }).EdgeRuntime;
  if (runtime?.waitUntil) runtime.waitUntil(work);
  else await work;
  return reply({ ok: true }, 202);
});

async function prepare(workId: string, token: string): Promise<Json> {
  const started = Date.now();
  const client = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const rpc: ClaudeModelsRpc = (fn, args) => client.rpc(fn, args);
  const { data, error } = await client.rpc("today_claude_redeem_v1", {
    p_work_id: workId,
    p_token: token,
  });
  const context = error ? null : (data as { context?: Json } | null)?.context;
  const tenant = (data as { tenant?: string } | null)?.tenant;
  if (!context || !tenant) return { outcome: "nothing_to_prepare" };

  const model = (await loadClaudeModels(rpc)).today_prepare;
  const anthropic = new Anthropic({ apiKey: ANTHROPIC_API_KEY, timeout: 90_000, maxRetries: 1 });
  let result: Json | null = null;
  let failure: string | null = null;
  let cost: number | null = null;
  try {
    const outcome = await prepareQuote(async (request) => {
      const message = await anthropic.messages.create(
        { ...request, model } as unknown as Parameters<typeof anthropic.messages.create>[0],
      ) as unknown as Json;
      const tokens = claudeTokenUsage(message.usage);
      cost = claudeCostMicrousd(model, tokens);
      if (cost !== null) {
        const { error: unrecorded } = await client.from("ai_usage_events").insert({
          tenant_id: tenant,
          source: "erp_tasks",
          model,
          input_tokens: tokens.inputTokens,
          output_tokens: tokens.outputTokens,
          cache_write_1h_tokens: tokens.cacheWrite1hTokens,
          cache_write_5m_tokens: tokens.cacheWrite5mTokens,
          cache_read_tokens: tokens.cacheReadTokens,
          cost_microusd: cost,
        });
        if (unrecorded) console.warn("[TODAY-PREPARE] The usage was not recorded");
      }
      return message;
    }, context);
    ({ result, failure } = outcome);
  } catch (thrown) {
    failure = claudeCallError(thrown);
  }
  await noteClaudeCall(rpc, { route: "today_prepare", model, error: failure });
  const { data: saved, error: notSaved } = await client.rpc("today_claude_finish_v1", {
    p_work_id: workId,
    p_model: model,
    p_result: result,
    p_error: failure,
    p_cost_usd: cost === null ? null : cost / 1_000_000,
  });
  return {
    outcome: failure ?? (notSaved ? "not_saved" : saved),
    model,
    lines: Array.isArray(result?.lineas) ? result.lineas.length : 0,
    seconds: Math.round((Date.now() - started) / 1000),
  };
}
