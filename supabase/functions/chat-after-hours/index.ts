// Claude responde lo que nadie contestó, de noche y de día. La empieza la base con un boleto de un
// solo uso (el trabajador `chat_after_hours` de la pasada de cada minuto), y
// nadie más; mientras escribe puede buscar en el catálogo en sólo lectura, y
// qué sale lo decide la base al recibir la respuesta: ver
// `runChatAfterHours` en ../_shared/chat_after_hours.ts.
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk@1.16.0";
import {
  CHAT_AFTER_HOURS_DEFAULT_EFFORT,
  type ChatAfterHoursMessage,
  parseChatAfterHoursTicket,
  runChatAfterHours,
} from "../_shared/chat_after_hours.ts";
import { loadClaudeModels } from "../_shared/claude_models.ts";
import { deliverPreparedMetaSend } from "../_shared/meta_send_delivery.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const ANTHROPIC_API_KEY = Deno.env.get("ANTHROPIC_API_KEY") ?? "";
const EFFORT = Deno.env.get("CHAT_AFTER_HOURS_EFFORT") || CHAT_AFTER_HOURS_DEFAULT_EFFORT;
const configuredVersion = Deno.env.get("META_GRAPH_VERSION") ?? "v25.0";
const META_GRAPH_VERSION = /^v\d+\.\d+$/.test(configuredVersion) ? configuredVersion : "v25.0";

// Un boleto es un uuid y 64 caracteres hexadecimales.
const MAX_REQUEST_BYTES = 512;

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

const anthropic = ANTHROPIC_API_KEY
  ? new Anthropic({ apiKey: ANTHROPIC_API_KEY, maxRetries: 2, timeout: 60_000 })
  : null;

serve(async (request) => {
  if (request.method !== "POST") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  const raw = await request.text();
  let payload: unknown = null;
  if (raw.length <= MAX_REQUEST_BYTES) {
    try {
      payload = JSON.parse(raw);
    } catch (_) {
      payload = null;
    }
  }
  const ticket = parseChatAfterHoursTicket(payload);
  if (!ticket) return jsonResponse({ ok: false, error: "invalid_ticket" }, 400);
  if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY) {
    console.error("[CHAT-AFTER-HOURS] Required server configuration is absent");
    return jsonResponse({ ok: false, error: "server_not_configured" }, 503);
  }

  const client = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const rpc = (fn: string, args: Record<string, unknown>) => client.rpc(fn, args);
  const work = loadClaudeModels(rpc).then((models) =>
    runChatAfterHours({
      rpc,
      createMessage: anthropic
        ? (params) =>
          anthropic.messages.create(
            params as unknown as Parameters<typeof anthropic.messages.create>[0],
          ) as unknown as Promise<ChatAfterHoursMessage>
        : null,
      deliverMeta: async ({ prepared, text }) => {
        const delivered = await deliverPreparedMetaSend({
          rpc,
          prepared,
          message: text,
          graphVersion: META_GRAPH_VERSION,
        });
        const body = delivered.body;
        const error = body.error && typeof body.error === "object"
          ? body.error as Record<string, unknown>
          : {};
        return {
          ok: body.ok === true && delivered.status < 300,
          message_id: body.message_id ?? null,
          outcome_unknown: body.outcome_unknown === true,
          error_code: typeof error.code === "string" ? error.code : null,
        };
      },
      model: models.chat_after_hours,
      effort: EFFORT,
    }, ticket)
  ).then((outcome) => {
    // Estados y conteos solamente: nunca un nombre, un mensaje ni un id.
    console.log("[CHAT-AFTER-HOURS] Reply", JSON.stringify(outcome));
  }).catch((_) => {
    console.error("[CHAT-AFTER-HOURS] Reply crashed");
  });

  // Responder puede tardar más que la espera de la base: se contesta al tiro
  // y el trabajo sigue en segundo plano.
  const runtime = (globalThis as {
    EdgeRuntime?: { waitUntil?: (work: Promise<unknown>) => void };
  }).EdgeRuntime;
  if (runtime?.waitUntil) {
    runtime.waitUntil(work);
  } else {
    await work;
  }
  return jsonResponse({ ok: true }, 202);
});
