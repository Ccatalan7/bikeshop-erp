// Una frase dicha en «Hoy» queda como cosas con persona y día. La llama la app
// con la sesión de quien habla; la lógica y sus límites están en
// ../_shared/today_say.ts.
//
// No guarda nada. Quién puede: la misma `global_search_v1` que contesta el
// buscador decide si esa sesión es del taller, y es la que busca la ficha de lo
// que se nombró, así que nadie enlaza algo que no puede ver.
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk@1.16.0";
import { loadClaudeModels, noteClaudeCall } from "../_shared/claude_models.ts";
import { chileToday } from "../_shared/global_search_interpret.ts";
import {
  linkFromSearch,
  MAX_REQUEST_BYTES,
  namesOneRecord,
  parseSayRequest,
  runTodaySay,
  type SayMessage,
  TODAY_SAY_DEFAULT_EFFORT,
} from "../_shared/today_say.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const ANTHROPIC_API_KEY = Deno.env.get("ANTHROPIC_API_KEY") ?? "";
const EFFORT = Deno.env.get("TODAY_SAY_EFFORT") || TODAY_SAY_DEFAULT_EFFORT;

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-region, x-vinabike-trying",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

const anthropic = ANTHROPIC_API_KEY
  ? new Anthropic({ apiKey: ANTHROPIC_API_KEY, maxRetries: 1, timeout: 20_000 })
  : null;

serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json({ ok: false, error: "method_not_allowed" }, 405);

  const raw = await request.text();
  let payload: unknown = null;
  if (raw.length <= MAX_REQUEST_BYTES) {
    try {
      payload = JSON.parse(raw);
    } catch (_) {
      payload = null;
    }
  }
  const parsed = parseSayRequest(payload);
  if (!parsed) return json({ ok: false, error: "invalid_request" }, 400);
  if (!SUPABASE_URL || !SUPABASE_ANON_KEY) {
    console.error("[TODAY-SAY] Required server configuration is absent");
    return json({ ok: false, error: "server_not_configured" }, 503);
  }
  const authorization = request.headers.get("Authorization") ?? "";
  if (!/^Bearer\s+\S+/u.test(authorization)) {
    return json({ ok: false, error: "unauthorized" }, 401);
  }
  const userClient = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
    auth: { autoRefreshToken: false, persistSession: false },
    global: { headers: { Authorization: authorization } },
  });
  const search = (query: string, limit: number, kinds: string[]) =>
    userClient.rpc("global_search_v1", {
      p_tenant_id: parsed.tenantId,
      p_query: query,
      p_limit: limit,
      p_kinds: kinds,
    });
  const [{ data: scope, error: scopeError }, models] = await Promise.all([
    search("facturas", 1, []),
    loadClaudeModels((fn, args) => userClient.rpc(fn, args)).catch(() => null),
  ]);
  if (scopeError || !scope || typeof scope !== "object") {
    return json({ ok: false, error: "forbidden" }, 403);
  }
  if (!models) return json({ ok: false, error: "sin_respuesta" }, 503);
  let model: string;
  try {
    model = models.today_say;
  } catch (_) {
    return json({ ok: false, error: "sin_respuesta" }, 503);
  }

  const service = SUPABASE_SERVICE_ROLE_KEY
    ? createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
      auth: { autoRefreshToken: false, persistSession: false },
    })
    : null;
  // Después de contestar: quien habla no espera estas anotaciones.
  const later = (work: PromiseLike<unknown>) =>
    (globalThis as { EdgeRuntime?: { waitUntil?: (work: Promise<unknown>) => void } })
      .EdgeRuntime?.waitUntil?.(Promise.resolve(work));
  const answer = await runTodaySay(
    {
      createMessage: anthropic
        ? (params) =>
          anthropic.messages.create(
            params as unknown as Parameters<typeof anthropic.messages.create>[0],
          ) as unknown as Promise<SayMessage>
        : null,
      model,
      effort: EFFORT,
      today: chileToday(),
      find: async (about) => {
        if (!namesOneRecord(about)) return null;
        const { data, error } = await search(about, 6, ["job", "customer"]);
        return error ? null : linkFromSearch(data);
      },
      // El taller ya está comprobado: `global_search_v1` contestó por él.
      spent: (usage, microusd) =>
        service && later(
          service.from("ai_usage_events").insert({
            tenant_id: parsed.tenantId,
            source: "erp_tasks",
            model,
            input_tokens: usage.inputTokens,
            output_tokens: usage.outputTokens,
            cache_write_1h_tokens: usage.cacheWrite1hTokens,
            cache_write_5m_tokens: usage.cacheWrite5mTokens,
            cache_read_tokens: usage.cacheReadTokens,
            cost_microusd: microusd,
          }).then(({ error }) => {
            if (error) console.warn("[TODAY-SAY] The usage was not recorded");
          }),
        ),
    },
    parsed,
  );
  // Conteos, costo y estado: nunca lo que se dijo.
  console.log("[TODAY-SAY]", JSON.stringify(answer.log));
  if (service) {
    later(noteClaudeCall((fn, args) => service.rpc(fn, args), {
      route: "today_say",
      model,
      error: answer.failure,
    }));
  }
  return json(answer.body, answer.status);
});
