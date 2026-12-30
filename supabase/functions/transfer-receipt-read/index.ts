// Lee el comprobante de una transferencia que alguien del taller comparte para dejar el pago
// anotado. La llama la app con la sesión de esa persona: la base dice si puede. La imagen se
// lee una vez y no se guarda; lo que dice nunca se escribe en un registro.
//
// Qué se pregunta y qué sale de aquí, en ../_shared/transfer_receipt_read.ts.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk@1.16.0";
import {
  parseReceiptFile,
  receiptReading,
  receiptRequest,
} from "../_shared/transfer_receipt_read.ts";
import {
  type ClaudeModelsRpc,
  loadClaudeModels,
  noteClaudeCall,
} from "../_shared/claude_models.ts";
import { claudeCostMicrousd, claudeTokenUsage } from "../_shared/claude_pricing.ts";
import { claudeCallError } from "../_shared/claude_stop.ts";

type Json = Record<string, unknown>;

const env = (name: string) => Deno.env.get(name) ?? "";
const SUPABASE_URL = env("SUPABASE_URL");
const quiet = { auth: { autoRefreshToken: false, persistSession: false } };
const service = createClient(SUPABASE_URL, env("SUPABASE_SERVICE_ROLE_KEY"), quiet);
const serviceRpc: ClaudeModelsRpc = (fn, args) => service.rpc(fn, args);
const anthropic = env("ANTHROPIC_API_KEY")
  ? new Anthropic({ apiKey: env("ANTHROPIC_API_KEY"), timeout: 25_000, maxRetries: 1 })
  : null;

const headers = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-region",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
};
const json = (body: unknown, status = 200) => Response.json(body, { status, headers });

function background(work: Promise<unknown>) {
  (globalThis as { EdgeRuntime?: { waitUntil?: (work: Promise<unknown>) => void } })
    .EdgeRuntime?.waitUntil?.(work);
}

/// Un tope a una app que pregunte en círculos: nadie comparte sesenta comprobantes en diez
/// minutos.
const reads = new Map<string, { until: number; count: number }>();
function tooMany(person: string): boolean {
  const known = reads.get(person);
  if (known && known.until > Date.now()) return ++known.count > 60;
  if (reads.size > 200) reads.clear();
  reads.set(person, { until: Date.now() + 10 * 60_000, count: 1 });
  return false;
}

async function recordUsage(shop: string, model: string, usage: unknown) {
  const tokens = claudeTokenUsage(usage);
  const { error } = await service.from("ai_usage_events").insert({
    tenant_id: shop,
    source: "erp_tasks",
    model,
    input_tokens: tokens.inputTokens,
    output_tokens: tokens.outputTokens,
    cache_write_1h_tokens: 0,
    cache_write_5m_tokens: 0,
    cache_read_tokens: 0,
    cost_microusd: claudeCostMicrousd(model, tokens) ?? 0,
  });
  if (error) console.warn("[TRANSFER-RECEIPT-READ] The usage was not recorded");
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers });
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const authorization = request.headers.get("authorization") ?? "";
  if (!/^Bearer \S+$/i.test(authorization)) return json({ error: "unauthorized" }, 401);
  const file = parseReceiptFile(await request.text());
  if (!file) return json({ error: "invalid_request" }, 400);
  if (!anthropic) return json({ error: "not_configured" }, 503);

  // La app de prueba lo ve aunque en el taller siga apagado: la base decide (20261231210000).
  const trying = request.headers.get("x-vinabike-trying");
  const person = createClient(SUPABASE_URL, env("SUPABASE_ANON_KEY"), {
    ...quiet,
    global: {
      headers: {
        Authorization: authorization,
        ...(trying ? { "x-vinabike-trying": trying } : {}),
      },
    },
  });
  let model: string;
  let open: { on?: boolean; shop?: string; endings?: string[] };
  try {
    const [models, { data, error }] = await Promise.all([
      loadClaudeModels(serviceRpc),
      person.rpc("transfer_receipt_open_v1"),
    ]);
    if (error) return json({ error: "forbidden" }, 403);
    model = models.transfer_receipt;
    open = data ?? {};
  } catch (_) {
    return json({ error: "not_configured" }, 503);
  }
  if (open.on !== true || typeof open.shop !== "string") return json({ error: "off" }, 409);
  if (tooMany(authorization)) return json({ error: "too_many_reads" }, 429);

  const started = Date.now();
  try {
    const message = await anthropic.messages.create(
      { ...receiptRequest(file), model } as unknown as Parameters<
        typeof anthropic.messages.create
      >[0],
    ) as unknown as Json;
    background(recordUsage(open.shop, model, message.usage));
    background(noteClaudeCall(serviceRpc, { route: "transfer_receipt", model }));
    const receipt = receiptReading(message, open.endings ?? []);
    // Si se leyó y cuánto se demoró. Nunca qué dice.
    console.log("[TRANSFER-RECEIPT-READ]", receipt ? "leído" : "no", Date.now() - started);
    return json({ receipt });
  } catch (error) {
    const code = claudeCallError(error);
    background(noteClaudeCall(serviceRpc, { route: "transfer_receipt", model, error: code }));
    console.warn("[TRANSFER-RECEIPT-READ]", code, Date.now() - started);
    return json({ error: code }, 502);
  }
});
