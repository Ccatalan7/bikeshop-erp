// Le dice a la cámara guiada si en el cuadro está la pieza que busca. La llama la app
// un par de veces por segundo mientras alguien apunta, con la sesión de esa persona.
// El cuadro no se guarda ni se anota.
//
// Qué se pregunta y cómo se entiende, en ../_shared/bike_camera_look.ts.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk@1.16.0";
import {
  cameraLookRequest,
  cameraView,
  parseCameraLook,
} from "../_shared/bike_camera_look.ts";
import {
  type ClaudeModelsRpc,
  loadClaudeModels,
  noteClaudeCall,
} from "../_shared/claude_models.ts";
import { claudeCostMicrousd, claudeTokenUsage } from "../_shared/claude_pricing.ts";
import { claudeCallError } from "../_shared/claude_stop.ts";
import { recordClaudeUsage, sessionPerson } from "../_shared/claude_usage.ts";

type Json = Record<string, unknown>;

const env = (name: string) => Deno.env.get(name) ?? "";
const SUPABASE_URL = env("SUPABASE_URL");
const quiet = { auth: { autoRefreshToken: false, persistSession: false } };
const service = createClient(SUPABASE_URL, env("SUPABASE_SERVICE_ROLE_KEY"), quiet);
const serviceRpc: ClaudeModelsRpc = (fn, args) => service.rpc(fn, args);
// Una respuesta tarde no sirve: la persona ya se movió, y viene otro cuadro.
const anthropic = env("ANTHROPIC_API_KEY")
  ? new Anthropic({ apiKey: env("ANTHROPIC_API_KEY"), timeout: 6_000, maxRetries: 0 })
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

/// Quien pregunta, por diez minutos: comprobar su sesión en cada cuadro demoraba
/// tanto como mirarlo. De paso le pone un tope a una app que pregunte en círculos.
interface Visit {
  shop: string;
  who: string | null;
  until: number;
  looks: number;
  spent: { input: number; output: number; microusd: number };
}
const visits = new Map<string, Visit>();
const VISIT_MS = 10 * 60_000;
const MAX_LOOKS = 400;

async function visitOf(authorization: string): Promise<Visit | string> {
  const known = visits.get(authorization);
  if (known && known.until > Date.now()) return known;
  const person = createClient(SUPABASE_URL, env("SUPABASE_ANON_KEY"), {
    ...quiet,
    global: { headers: { Authorization: authorization } },
  });
  const { data, error } = await person.rpc("bike_camera_shop_v1");
  if (error) return "forbidden";
  if (typeof data !== "string") return "off";
  if (visits.size > 200) visits.clear();
  const visit: Visit = {
    shop: data,
    who: sessionPerson(authorization),
    until: Date.now() + VISIT_MS,
    looks: 0,
    spent: { input: 0, output: 0, microusd: 0 },
  };
  visits.set(authorization, visit);
  return visit;
}

/// Una fila por pieza encontrada, con lo que costó buscarla: cada mirada vale
/// US$0,00005 y una fila por cada una serían miles al mes.
async function recordUsage(visit: Visit, model: string) {
  const { input, output, microusd } = visit.spent;
  visit.spent = { input: 0, output: 0, microusd: 0 };
  if (!input) return;
  await recordClaudeUsage(service, {
    task: "bike_camera_look",
    tenantId: visit.shop,
    askedBy: visit.who,
    model,
    tokens: {
      inputTokens: input,
      cacheReadTokens: 0,
      cacheWrite5mTokens: 0,
      cacheWrite1hTokens: 0,
      outputTokens: output,
    },
    microusd,
  });
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers });
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const authorization = request.headers.get("authorization") ?? "";
  if (!/^Bearer \S+$/i.test(authorization)) return json({ error: "unauthorized" }, 401);
  const asked = parseCameraLook(await request.text());
  if (!asked) return json({ error: "invalid_request" }, 400);
  if (!anthropic) return json({ error: "not_configured" }, 503);

  let model: string;
  let visit: Visit | string;
  try {
    [{ bike_camera_look: model }, visit] = await Promise.all([
      loadClaudeModels(serviceRpc),
      visitOf(authorization),
    ]);
  } catch (_) {
    return json({ error: "not_configured" }, 503);
  }
  if (typeof visit === "string") return json({ error: visit }, visit === "off" ? 409 : 403);
  if (!asked.photo) return json({ ready: true });
  if (++visit.looks > MAX_LOOKS) return json({ error: "too_many_looks" }, 429);

  const started = Date.now();
  try {
    const message = await anthropic.messages.create(
      { ...cameraLookRequest(asked.shot, asked.photo), model } as unknown as Parameters<
        typeof anthropic.messages.create
      >[0],
    ) as unknown as Json;
    const tokens = claudeTokenUsage(message.usage);
    visit.spent.input += tokens.inputTokens;
    visit.spent.output += tokens.outputTokens;
    visit.spent.microusd += claudeCostMicrousd(model, tokens) ?? 0;
    const view = cameraView(message);
    if (view === "part" || visit.looks % 40 === 0) {
      background(recordUsage(visit, model));
      background(noteClaudeCall(serviceRpc, { route: "bike_camera_look", model }));
    }
    // La palabra y el tiempo. Nunca el cuadro.
    console.log("[BIKE-CAMERA-LOOK]", asked.shot, view ?? "nada", Date.now() - started);
    return view ? json({ view }) : json({ error: "no_answer" }, 502);
  } catch (error) {
    const code = claudeCallError(error);
    background(noteClaudeCall(serviceRpc, { route: "bike_camera_look", model, error: code }));
    console.warn("[BIKE-CAMERA-LOOK]", asked.shot, code, Date.now() - started);
    return json({ error: code }, 502);
  }
});
