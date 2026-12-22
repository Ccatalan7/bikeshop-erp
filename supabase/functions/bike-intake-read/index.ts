// Llena los datos de una bici con las fotos del ingreso. La llama la app con la
// sesión de quien recibe: esa sesión decide si el juego de fotos es de su taller.
// Las fotos se bajan del depósito privado aquí, en el servidor.
//
// Qué se lee y cómo está en ../_shared/bike_intake_read.ts; el pedido y sus
// respuestas, en ./handler.ts.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk@1.16.0";
import { bikePhotoNames } from "../_shared/bike_intake_read.ts";
import {
  type ClaudeModelsRpc,
  loadClaudeModels,
  noteClaudeCall,
} from "../_shared/claude_models.ts";
import { claudeCostMicrousd, claudeTokenUsage } from "../_shared/claude_pricing.ts";
import { claudeCallError, claudeStopReasonError } from "../_shared/claude_stop.ts";
import { type BikePhotoSet, handleBikeIntake, type IntakePorts } from "./handler.ts";

type Json = Record<string, unknown>;

const env = (name: string) => Deno.env.get(name) ?? "";
const SUPABASE_URL = env("SUPABASE_URL");
const ANTHROPIC_API_KEY = env("ANTHROPIC_API_KEY");
const BUCKET = "vinabike-files";
/// Cada búsqueda en internet se cobra aparte de los tokens.
const SEARCH_MICROUSD = 10_000;

const quiet = { auth: { autoRefreshToken: false, persistSession: false } };
const service = createClient(SUPABASE_URL, env("SUPABASE_SERVICE_ROLE_KEY"), quiet);
const serviceRpc: ClaudeModelsRpc = (fn, args) => service.rpc(fn, args);
// `see` tiene a alguien mirando la pantalla. `lookup` demora unos 15 segundos: si
// una búsqueda se queda pegada, la segunda todavía alcanza a contestar a tiempo.
const anthropic = ANTHROPIC_API_KEY ? new Anthropic({ apiKey: ANTHROPIC_API_KEY }) : null;
const limits = {
  see: { timeout: 40_000, maxRetries: 1 },
  lookup: { timeout: 100_000, maxRetries: 1 },
};

function background(work: Promise<unknown>) {
  (globalThis as { EdgeRuntime?: { waitUntil?: (work: Promise<unknown>) => void } })
    .EdgeRuntime?.waitUntil?.(work);
}

function portsFor(authorization: string): IntakePorts {
  const person = createClient(SUPABASE_URL, env("SUPABASE_ANON_KEY"), {
    ...quiet,
    global: { headers: { Authorization: authorization } },
  });
  let set: BikePhotoSet | null = null;
  return {
    photoSet: async (setId) => {
      const { data, error } = await person.rpc("bike_photo_set_v1", { p_set_id: setId });
      if (error || !data || typeof data !== "object") return null;
      const row = data as Json;
      set = {
        id: setId,
        tenantId: String(row.tenantId),
        files: bikePhotoNames.filter((name) => (row.files as unknown[] ?? []).includes(name)),
        reading: row.reading,
        readingStatus: String(row.readingStatus),
      };
      return set;
    },
    begin: async (set, stage) => {
      const { data, error } = await service.rpc("bike_photo_read_begin_v1", {
        p_tenant_id: set.tenantId,
        p_set_id: set.id,
        p_stage: stage,
      });
      return error ? "unavailable" : typeof data === "string" ? data : null;
    },
    finish: async (set, stage, result) => {
      const { data, error } = await service.rpc("bike_photo_read_finish_v2", {
        p_tenant_id: set.tenantId,
        p_set_id: set.id,
        p_stage: stage,
        p_files: set.files,
        p_reading: result.reading,
        p_error: result.error,
        p_page: result.page,
      });
      if (error) console.warn("[BIKE-INTAKE-READ] The reading was not saved");
      return error ? null : data;
    },
    download: async (path) => {
      const { data, error } = await service.storage.from(BUCKET).download(path);
      return error || !data ? null : new Uint8Array(await data.arrayBuffer());
    },
    ask: anthropic
      ? async (request, stage) => {
        const { bike_photo_read: model } = await loadClaudeModels(serviceRpc);
        let failure: string | null = null;
        try {
          const message = await anthropic.messages.create(
            { ...request, model } as unknown as Parameters<typeof anthropic.messages.create>[0],
            limits[stage],
          ) as unknown as Json;
          failure = claudeStopReasonError(message.stop_reason);
          background(recordUsage(set, model, message.usage));
          return message;
        } catch (error) {
          failure = claudeCallError(error);
          throw error;
        } finally {
          background(
            noteClaudeCall(serviceRpc, { route: "bike_photo_read", model, error: failure }),
          );
        }
      }
      : null,
    // Códigos, cuentas y tiempo. Nunca lo leído, una ruta ni un id.
    note: (outcome) => console.log("[BIKE-INTAKE-READ]", JSON.stringify(outcome)),
    background,
  };
}

async function recordUsage(set: BikePhotoSet | null, model: string, usage: unknown) {
  if (!set) return;
  const tokens = claudeTokenUsage(usage);
  const cost = claudeCostMicrousd(model, tokens);
  if (cost === null) return;
  const searches = Number(
    ((usage as Json | null)?.server_tool_use as Json | undefined)?.web_search_requests ?? 0,
  );
  const { error } = await service.from("ai_usage_events").insert({
    tenant_id: set.tenantId,
    source: "erp_tasks",
    model,
    input_tokens: tokens.inputTokens,
    output_tokens: tokens.outputTokens,
    cache_write_1h_tokens: tokens.cacheWrite1hTokens,
    cache_write_5m_tokens: tokens.cacheWrite5mTokens,
    cache_read_tokens: tokens.cacheReadTokens,
    cost_microusd: cost + searches * SEARCH_MICROUSD,
  });
  if (error) console.warn("[BIKE-INTAKE-READ] The usage was not recorded");
}

Deno.serve((request) => handleBikeIntake(request, portsFor));
