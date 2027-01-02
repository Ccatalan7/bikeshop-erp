/// Qué modelo de Claude usa cada función. Lo dice la base y nadie más
/// (`claude_model_routes`, 20261222070000): cuando sale uno nuevo, el vigilante
/// `claude-model-watch` lo prueba y lo cambia ahí, sin publicar nada (dueño,
/// 2026-12-21: «sin tener que estar diciéndote manualmente cada vez»).
///
/// Antes el modelo estaba repartido entre secretos y constantes de seis
/// funciones, y cambiarlo era buscarlo en todas. Una función nueva agrega su
/// ruta aquí y en la tabla. Ver «El modelo de cada función» en
/// docs/architecture/claude-en-la-operacion.md.

import { registerClaudePrices } from "./claude_pricing.ts";

export const claudeRoutes = [
  "assistant_fast",
  "assistant_deep",
  "assistant_vision",
  "assistant_light",
  "assistant_frontier",
  "assistant_research",
  "chat_review",
  "open_checks",
  "chat_after_hours",
  "search_interpret",
  "task_text",
  "task_read",
  "transfer_receipt",
  "bike_photo_read",
  "bike_camera_look",
  "product_sheet_read",
  "purchase_plan",
  "supplier_chat_read",
  "today_prepare",
  "today_say",
] as const;
export type ClaudeRoute = typeof claudeRoutes[number];
export type ClaudeModels = Readonly<Record<ClaudeRoute, string>>;

/// Una RPC cualquiera de supabase-js. El mapa no dice nada del taller: lo lee
/// el servidor y también la sesión de una persona.
export type ClaudeModelsRpc = (
  fn: string,
  args: Record<string, unknown>,
) => PromiseLike<{ data: unknown; error: unknown }>;

const MODEL_ID = /^claude-[a-z0-9-]{1,60}$/u;
/// Un cambio llega en a lo más un minuto; entre medio no se vuelve a preguntar.
const FRESH_MS = 60_000;

export class ClaudeModelsUnavailableError extends Error {
  constructor() {
    super("Claude model map is unavailable");
    this.name = "ClaudeModelsUnavailableError";
  }
}

export function isClaudeModelId(value: unknown): value is string {
  return typeof value === "string" && MODEL_ID.test(value);
}

/// El mapa que contesta `claude_models_v1`. Una ruta que la base todavía no trae
/// falla al usarla, y sólo a quien la usa: publicar una función antes que la
/// migración de su ruta no bota a las demás. De paso anota los precios de los
/// modelos que el código todavía no trae.
export function parseClaudeModels(value: unknown): ClaudeModels | null {
  if (!isRecord(value) || value.version !== 1 || !isRecord(value.models)) return null;
  const models = value.models;
  if (!claudeRoutes.some((route) => isClaudeModelId(models[route]))) return null;
  registerClaudePrices(value.prices);
  return Object.freeze(Object.defineProperties(
    {},
    Object.fromEntries(claudeRoutes.map((route) => [route, {
      enumerable: true,
      get: () => {
        const model = models[route];
        if (isClaudeModelId(model)) return model;
        console.error(`[CLAUDE-MODELS] ${route} is not in claude_model_routes`);
        throw new ClaudeModelsUnavailableError();
      },
    }])),
  )) as ClaudeModels;
}

/// Quien lee el mapa. Recuerda la última respuesta un minuto y, si la base no
/// contesta, sigue con lo último que dijo.
export function createClaudeModelsReader(
  now: () => number = Date.now,
): (rpc: ClaudeModelsRpc) => Promise<ClaudeModels> {
  let seen: { models: ClaudeModels; at: number } | null = null;
  return async (rpc) => {
    if (seen && now() - seen.at < FRESH_MS) return seen.models;
    for (let attempt = 1; attempt <= 2; attempt++) {
      try {
        const { data, error } = await rpc("claude_models_v1", {});
        const models = error ? null : parseClaudeModels(data);
        if (models) {
          seen = { models, at: now() };
          return models;
        }
      } catch (_) {
        // Sin conexión: se intenta una vez más.
      }
    }
    if (seen) return seen.models;
    throw new ClaudeModelsUnavailableError();
  };
}

/// El de cada función: uno por proceso.
export const loadClaudeModels = createClaudeModelsReader();

/// El boleto de una prueba trae con qué modelo contestar. Se saca del contexto:
/// Claude no tiene por qué leer cuál es. Sin eso, la función usa el que rige.
export function splitAskedModel(
  context: unknown,
): { asked: string | null; context: unknown } {
  if (!isRecord(context) || !("modelo" in context)) return { asked: null, context };
  const { modelo, ...rest } = context;
  return { asked: isClaudeModelId(modelo) ? modelo : null, context: rest };
}

/// Cómo salió una llamada de las funciones que no guardan su corrida: con eso
/// la base ve si un modelo nuevo empezó a fallar y vuelve al anterior. Nunca
/// falla hacia afuera.
export async function noteClaudeCall(
  rpc: ClaudeModelsRpc,
  call: { route: ClaudeRoute; model: string; error?: string | null },
): Promise<void> {
  try {
    const { error } = await rpc("claude_call_noted_v1", {
      p_route: call.route,
      p_model: call.model,
      p_ok: !call.error,
      p_code: call.error ?? null,
    });
    if (error) console.warn("[CLAUDE-MODELS] The call was not noted");
  } catch (_) {
    console.warn("[CLAUDE-MODELS] The call was not noted");
  }
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return Boolean(value) && typeof value === "object" && !Array.isArray(value);
}
