// Lee la ficha técnica de un producto (20261223530000). La base la pide con un
// boleto de un solo uso y nadie más: cada lectura cuesta plata. Qué se manda y
// qué se acepta está en ../_shared/product_sheet_read.ts; qué se guarda y cuándo
// se reintenta, en la base.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk@1.16.0";
import {
  type ClaudeModelsRpc,
  isClaudeModelId,
  loadClaudeModels,
  noteClaudeCall,
} from "../_shared/claude_models.ts";
import { claudeCostMicrousd, claudeTokenUsage } from "../_shared/claude_pricing.ts";
import { claudeCallError } from "../_shared/claude_stop.ts";
import {
  parseSheetInput,
  parseSheetTicket,
  readProductSheet,
  type SheetReading,
} from "../_shared/product_sheet_read.ts";

type Json = Record<string, unknown>;
// deno-lint-ignore no-explicit-any
type Client = ReturnType<typeof createClient<any>>;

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
  const ticket = parseSheetTicket(payload);
  if (!ticket) return reply({ error: "invalid_ticket" }, 400);
  if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY || !ANTHROPIC_API_KEY) {
    return reply({ error: "server_not_configured" }, 503);
  }

  const work = read(ticket.readId, ticket.token)
    // Códigos, cuentas y tiempo. Nunca lo leído ni un id.
    .then((outcome) => console.log("[PRODUCT-SHEET-READ]", JSON.stringify(outcome)))
    .catch(() => console.error("[PRODUCT-SHEET-READ] crashed"));
  // La base no espera la lectura: se contesta al tiro y el trabajo sigue por detrás.
  const runtime = (globalThis as {
    EdgeRuntime?: { waitUntil?: (work: Promise<unknown>) => void };
  }).EdgeRuntime;
  if (runtime?.waitUntil) runtime.waitUntil(work);
  else await work;
  return reply({ ok: true }, 202);
});

async function read(readId: string, token: string): Promise<Json> {
  const started = Date.now();
  const client = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const rpc: ClaudeModelsRpc = (fn, args) => client.rpc(fn, args);
  const { data, error } = await client.rpc("product_sheet_read_take_v1", {
    p_read_id: readId,
    p_token: token,
  });
  const input = error ? null : parseSheetInput(data);
  if (!input) return { outcome: "nothing_to_read" };

  const model = isClaudeModelId(input.askedModel)
    ? input.askedModel
    : (await loadClaudeModels(rpc)).product_sheet_read;
  // Nadie espera: una lectura larga vale más que una a medias.
  const anthropic = new Anthropic({ apiKey: ANTHROPIC_API_KEY, timeout: 150_000, maxRetries: 1 });
  let reading: SheetReading | null = null;
  let failure: string | null = null;
  try {
    const outcome = await readProductSheet(async (request) => {
      const message = await anthropic.messages.create(
        { ...request, model } as unknown as Parameters<typeof anthropic.messages.create>[0],
      ) as unknown as Json;
      await recordUsage(client, input.tenantId, model, message.usage);
      return message;
    }, input);
    ({ reading, failure } = outcome);
  } catch (thrown) {
    failure = claudeCallError(thrown);
  }
  await noteClaudeCall(rpc, { route: "product_sheet_read", model, error: failure });
  const { data: saved, error: notSaved } = await client.rpc("product_sheet_read_finish_v1", {
    p_read_id: readId,
    p_model: model,
    p_reading: reading,
    p_error: failure,
  });
  return {
    outcome: failure ?? (notSaved ? "not_saved" : "read"),
    model,
    photos: input.photos.length,
    facts: reading?.facts.length ?? 0,
    saved,
    seconds: Math.round((Date.now() - started) / 1000),
  };
}

async function recordUsage(
  client: Client,
  tenantId: string,
  model: string,
  usage: unknown,
) {
  const tokens = claudeTokenUsage(usage);
  const cost = claudeCostMicrousd(model, tokens);
  if (cost === null) return;
  const { error } = await client.from("ai_usage_events").insert({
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
  if (error) console.warn("[PRODUCT-SHEET-READ] The usage was not recorded");
}
