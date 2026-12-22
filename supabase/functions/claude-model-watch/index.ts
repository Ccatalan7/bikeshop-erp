// Cuando sale un modelo de Claude, el ERP se entera, lo prueba y se cambia solo
// (dueño, 2026-12-21). Esta función hace las dos cosas que la base no puede:
// pedir la lista de modelos (`catalog.ts`) y contestar una pregunta de la prueba
// con el modelo que se le diga (`exam.ts`). Qué se pregunta, si está bien, cuánto
// se puede gastar y cuándo cambiar lo decide la base, que la empieza con un
// boleto de un solo uso (el trabajador `claude_models` del reloj). Ver «El modelo
// de cada función» en docs/architecture/claude-en-la-operacion.md.
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk@1.16.0";
import { runCatalog } from "./catalog.ts";
import { runExamAnswer } from "./exam.ts";
import { parseWatchTicket } from "./ticket.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const ANTHROPIC_API_KEY = Deno.env.get("ANTHROPIC_API_KEY") ?? "";

// Un boleto es un uuid y 64 caracteres hexadecimales.
const MAX_REQUEST_BYTES = 512;

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

const anthropic = ANTHROPIC_API_KEY
  ? new Anthropic({ apiKey: ANTHROPIC_API_KEY, maxRetries: 2, timeout: 120_000 })
  : null;

async function listModels(): Promise<Record<string, unknown>[]> {
  if (!anthropic) throw new Error("ANTHROPIC_API_KEY is absent");
  const models: Record<string, unknown>[] = [];
  for await (const model of anthropic.models.list({ limit: 100 })) {
    models.push(model as unknown as Record<string, unknown>);
  }
  return models;
}

async function fetchPage(url: string): Promise<string> {
  const response = await fetch(url, { signal: AbortSignal.timeout(20_000) });
  if (!response.ok) throw new Error(`pricing page ${response.status}`);
  return await response.text();
}

serve(async (request) => {
  if (request.method !== "POST") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  const raw = await request.text();
  const ticket = raw.length <= MAX_REQUEST_BYTES ? parseWatchTicket(raw) : null;
  if (!ticket) return jsonResponse({ ok: false, error: "invalid_ticket" }, 400);
  if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY) {
    console.error("[CLAUDE-MODEL-WATCH] Required server configuration is absent");
    return jsonResponse({ ok: false, error: "server_not_configured" }, 503);
  }

  const client = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const rpc = (fn: string, args: Record<string, unknown>) => client.rpc(fn, args);
  const work = (ticket.kind === "catalog"
    ? runCatalog({ rpc, listModels, fetchPage }, ticket.token)
    : runExamAnswer({
      rpc,
      getEnv: (name) =>
        Deno.env.get(name),
      fetchImpl: fetch,
      createMessage: anthropic
        ? (params) =>
          anthropic.messages.create(
            params as unknown as Parameters<typeof anthropic.messages.create>[0],
          ) as unknown as Promise<Record<string, unknown>>
        : null,
    }, ticket)).then((outcome) => {
      // Estados y conteos solamente: nunca una pregunta ni una respuesta.
      console.log(`[CLAUDE-MODEL-WATCH] ${ticket.kind}`, JSON.stringify(outcome));
    }).catch((_) => {
      console.error(`[CLAUDE-MODEL-WATCH] ${ticket.kind} crashed`);
    });

  // Contestar tarda más que la espera de la base: se responde al tiro y el
  // trabajo sigue en segundo plano.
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
