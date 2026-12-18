// Claude traduce una búsqueda que el buscador del ERP no entendió. La llama la
// app con la sesión de quien escribe; la lógica y sus límites están en
// ../_shared/global_search_interpret.ts.
//
// Quién puede: la misma `global_search_v1` que contesta el buscador decide si
// esa sesión es del taller y si ve las finanzas. Una palabra de clase sola
// («facturas») la hace volver al tiro, sin leer registros.
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk@1.16.0";
import {
  chileToday,
  GLOBAL_SEARCH_INTERPRET_DEFAULT_EFFORT,
  GLOBAL_SEARCH_INTERPRET_DEFAULT_MODEL,
  type InterpretMessage,
  MAX_REQUEST_BYTES,
  parseInterpretRequest,
  runGlobalSearchInterpret,
} from "../_shared/global_search_interpret.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const ANTHROPIC_API_KEY = Deno.env.get("ANTHROPIC_API_KEY") ?? "";
const MODEL = Deno.env.get("GLOBAL_SEARCH_INTERPRET_MODEL") ||
  GLOBAL_SEARCH_INTERPRET_DEFAULT_MODEL;
const EFFORT = Deno.env.get("GLOBAL_SEARCH_INTERPRET_EFFORT") ||
  GLOBAL_SEARCH_INTERPRET_DEFAULT_EFFORT;

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-region",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

// Una ayuda para buscar no puede hacer esperar: si Claude tarda, el buscador
// sigue con lo suyo.
const anthropic = ANTHROPIC_API_KEY
  ? new Anthropic({ apiKey: ANTHROPIC_API_KEY, maxRetries: 1, timeout: 8_000 })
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
  const parsed = parseInterpretRequest(payload);
  if (!parsed) return json({ ok: false, error: "invalid_request" }, 400);
  if (!SUPABASE_URL || !SUPABASE_ANON_KEY) {
    console.error("[GLOBAL-SEARCH-INTERPRET] Required server configuration is absent");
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
  const { data: scope, error: scopeError } = await userClient.rpc("global_search_v1", {
    p_tenant_id: parsed.tenantId,
    p_query: "facturas",
    p_limit: 1,
    p_kinds: [],
  });
  if (scopeError || !scope || typeof scope !== "object") {
    return json({ ok: false, error: "forbidden" }, 403);
  }
  const finance = (scope as Record<string, unknown>).finance === true;

  const createMessage = anthropic
    ? (params: Record<string, unknown>) =>
      anthropic.messages.create(
        params as unknown as Parameters<typeof anthropic.messages.create>[0],
      ) as unknown as Promise<InterpretMessage>
    : null;
  const answer = await runGlobalSearchInterpret(
    { createMessage, model: MODEL, effort: EFFORT, today: chileToday() },
    parsed,
    finance,
  );
  // Conteos, costo y estado: nunca lo que se escribió.
  console.log("[GLOBAL-SEARCH-INTERPRET]", JSON.stringify(answer.log));
  return json(answer.body, answer.status);
});
