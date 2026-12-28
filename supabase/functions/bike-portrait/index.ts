// La imagen de catálogo de una bici (20261222120000). La base la pide con un boleto de un
// solo uso y nadie más: cada imagen cuesta plata. Qué se baja, qué se manda y qué se
// guarda lo decide `runBikePortrait` (../_shared/bike_portrait.ts); si se reintenta, la
// base.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk@1.16.0";
import {
  type BikePortraitDependencies,
  googlePortrait,
  parseBikePortraitTicket,
  runBikePortrait,
} from "../_shared/bike_portrait.ts";
import { lookRequest, partLooks } from "../_shared/bike_portrait_look.ts";
import {
  type ClaudeModelsRpc,
  loadClaudeModels,
  noteClaudeCall,
} from "../_shared/claude_models.ts";
import { claudeCostMicrousd, claudeTokenUsage } from "../_shared/claude_pricing.ts";
import { claudeCallError, claudeStopReasonError } from "../_shared/claude_stop.ts";
import { lighten } from "./lighten.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const GOOGLE_IMAGES_API_KEY = Deno.env.get("GOOGLE_IMAGES_API_KEY") ?? "";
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
  const ticket = parseBikePortraitTicket(payload);
  if (!ticket) return reply({ error: "invalid_ticket" }, 400);
  if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY) {
    return reply({ error: "server_not_configured" }, 503);
  }

  const client = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const started = Date.now();
  const serviceRpc: ClaudeModelsRpc = (fn, args) => client.rpc(fn, args);
  // Con qué piezas viene la bici. La misma ruta que lee la foto en el ingreso.
  const look: BikePortraitDependencies["look"] = ANTHROPIC_API_KEY
    ? async (photos, tenant) => {
      const { bike_photo_read: model } = await loadClaudeModels(serviceRpc);
      const claude = new Anthropic({ apiKey: ANTHROPIC_API_KEY, timeout: 60_000, maxRetries: 1 });
      let failure: string | null = null;
      try {
        const message = await claude.messages.create(
          { ...lookRequest(photos), model } as unknown as Parameters<
            typeof claude.messages.create
          >[0],
        ) as unknown as Record<string, unknown>;
        failure = claudeStopReasonError(message.stop_reason);
        const tokens = claudeTokenUsage(message.usage);
        const { error } = await client.from("ai_usage_events").insert({
          tenant_id: tenant,
          source: "erp_tasks",
          model,
          input_tokens: tokens.inputTokens,
          output_tokens: tokens.outputTokens,
          cache_write_1h_tokens: tokens.cacheWrite1hTokens,
          cache_write_5m_tokens: tokens.cacheWrite5mTokens,
          cache_read_tokens: tokens.cacheReadTokens,
          cost_microusd: claudeCostMicrousd(model, tokens) ?? 0,
        });
        if (error) console.warn("[BIKE-PORTRAIT] The usage was not recorded");
        return partLooks(message);
      } catch (error) {
        failure = claudeCallError(error);
        throw error;
      } finally {
        await noteClaudeCall(serviceRpc, { route: "bike_photo_read", model, error: failure });
      }
    }
    : null;
  const work = runBikePortrait({
    rpc: (fn, args) => client.rpc(fn, args),
    download: async (path) => {
      const { data, error } = await client.storage.from("vinabike-files").download(path);
      return error || !data ? null : new Uint8Array(await data.arrayBuffer());
    },
    store: async (path, jpeg) => {
      const { error } = await client.storage.from("bike-images").upload(path, jpeg, {
        contentType: "image/jpeg",
        cacheControl: "31536000",
        upsert: true,
      });
      return !error;
    },
    look,
    draw: GOOGLE_IMAGES_API_KEY ? googlePortrait(GOOGLE_IMAGES_API_KEY) : null,
    lighten,
  }, ticket).then((outcome) => {
    console.log(
      "[BIKE-PORTRAIT]",
      JSON.stringify({ ...outcome, seconds: Math.round((Date.now() - started) / 1000) }),
    );
  }).catch(() => console.error("[BIKE-PORTRAIT] crashed"));

  // La base no espera la imagen: se contesta al tiro y el trabajo sigue por detrás.
  const runtime = (globalThis as {
    EdgeRuntime?: { waitUntil?: (work: Promise<unknown>) => void };
  }).EdgeRuntime;
  if (runtime?.waitUntil) runtime.waitUntil(work);
  else await work;
  return reply({ ok: true }, 202);
});
