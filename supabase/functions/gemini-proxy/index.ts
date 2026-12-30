import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk@1.16.0";
import {
  claudeResponseToGemini,
  claudeRouteFor,
  geminiRequestToClaude,
  UnsupportedGeminiRequest,
  wantsJson,
} from "./claude_translation.ts";
import {
  appTask,
  recordStop,
  recordUsage,
  usageLedgerArgs,
  type UsageRpc,
} from "./usage_ledger.ts";
import {
  type ClaudeModelsRpc,
  loadClaudeModels,
  noteClaudeCall,
} from "../_shared/claude_models.ts";
import {
  claudeCallError,
  claudeErrorFactsFromSdkError,
  type ClaudeStop,
  claudeStopFor,
  claudeStopReasonError,
} from "../_shared/claude_stop.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const allowedGenerateModels = new Set([
  "gemini-2.5-flash-lite",
  "gemini-2.5-flash",
  "gemini-3.6-flash",
]);

export function isAllowedGenerateModel(model: string): boolean {
  return allowedGenerateModels.has(model);
}

class ProxyError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    readonly publicMessage: string,
    readonly metadata: Record<string, unknown> = {},
  ) {
    super(publicMessage);
    this.name = "ProxyError";
  }
}

function jsonResponse(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}

function errorResponse(
  status: number,
  code: string,
  message: string,
  metadata: Record<string, unknown> = {},
): Response {
  return jsonResponse({ error: message, code, ...metadata }, status);
}

function requireEnv(name: string): string {
  const value = Deno.env.get(name)?.trim();
  if (!value) throw new ProxyError(500, "proxy_not_configured", "AI service is unavailable");
  return value;
}

async function requireAuthenticatedUser(request: Request): Promise<string> {
  const authorization = request.headers.get("Authorization");
  if (!authorization) {
    throw new ProxyError(401, "invalid_session", "Authentication required");
  }
  const authClient = createClient(
    requireEnv("SUPABASE_URL"),
    requireEnv("SUPABASE_ANON_KEY"),
    { global: { headers: { Authorization: authorization } } },
  );
  const { data, error } = await authClient.auth.getUser();
  if (error || !data.user) {
    throw new ProxyError(401, "invalid_session", "Authentication required");
  }
  return data.user.id;
}

let anthropicClient: Anthropic | undefined;
let ledgerClient: ReturnType<typeof createClient> | undefined;

/// Anota el costo de la llamada después de responder: la persona no espera
/// a la base, y si anotar falla la respuesta ya salió.
function scheduleUsage(
  userId: string,
  requestedModel: string,
  message: Record<string, unknown>,
  task: string,
) {
  const args = usageLedgerArgs(userId, requestedModel, message, task);
  if (!args) {
    console.warn("[GEMINI-PROXY] Claude model without a published price; usage not recorded");
    return;
  }
  const client = ledger();
  if (!client) return;
  afterResponse(recordUsage((fn, rpcArgs) => client.rpc(fn, rpcArgs), args));
}

/// Claude se detuvo por plata: la base avisa al dueño, una vez al día por
/// motivo, aunque el asistente o los chats ya lo hayan dicho.
function scheduleStop(userId: string, stop: ClaudeStop) {
  const client = ledger();
  if (!client) return;
  afterResponse(recordStop((fn, rpcArgs) => client.rpc(fn, rpcArgs), userId, stop));
}

function ledger(): { rpc: UsageRpc } | null {
  const url = Deno.env.get("SUPABASE_URL")?.trim();
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")?.trim();
  if (!url || !serviceKey) {
    console.warn("[GEMINI-PROXY] Usage ledger is not configured");
    return null;
  }
  ledgerClient ??= createClient(url, serviceKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  return ledgerClient as unknown as { rpc: UsageRpc };
}

function afterResponse(work: Promise<unknown>) {
  const runtime = (globalThis as {
    EdgeRuntime?: { waitUntil?: (work: Promise<unknown>) => void };
  }).EdgeRuntime;
  runtime?.waitUntil?.(work);
}

/// Con qué modelo contestar, según la base.
async function modelFor(route: "task_text" | "task_read"): Promise<string> {
  const client = ledger();
  if (!client) throw new ProxyError(500, "proxy_not_configured", "AI service is unavailable");
  try {
    return (await loadClaudeModels(serviceRpc(client)))[route];
  } catch (_) {
    throw new ProxyError(502, "provider_unavailable", "AI provider is unavailable");
  }
}

function serviceRpc(client: { rpc: UsageRpc }): ClaudeModelsRpc {
  return client.rpc.bind(client) as unknown as ClaudeModelsRpc;
}

async function callClaude(body: Record<string, unknown>, userId: string) {
  // Lanza `UnsupportedGeminiRequest` antes de tocar la red.
  const translated = geminiRequestToClaude(body);
  const route = claudeRouteFor(String(body.model ?? ""));
  const model = await modelFor(route);
  const params = { model, ...translated };
  // Cómo salió, para notar si un modelo nuevo empezó a fallar.
  const note = (error: string | null) => {
    const client = ledger();
    if (client) afterResponse(noteClaudeCall(serviceRpc(client), { route, model, error }));
  };
  anthropicClient ??= new Anthropic({
    apiKey: requireEnv("ANTHROPIC_API_KEY"),
    maxRetries: 2,
    timeout: 140_000,
  });
  let message: unknown;
  try {
    message = await anthropicClient.messages.create(
      params as unknown as Parameters<typeof anthropicClient.messages.create>[0],
    );
  } catch (error) {
    note(claudeCallError(error));
    // Sin crédito o con el tope del mes alcanzado no hay reintento que sirva:
    // se dice con su código y se avisa al dueño. Va sin `upstreamStatus` a
    // propósito: la app 1.0.73 leía un 402 de arriba como «sin saldo en
    // Google», y así cae en «La IA no pudo responder» sin reintentar.
    const stop = claudeStopFor(claudeErrorFactsFromSdkError(error));
    if (stop) {
      scheduleStop(userId, stop);
      throw stop === "credit_exhausted"
        ? new ProxyError(402, "provider_credit_exhausted", "Claude credit is exhausted")
        : new ProxyError(402, "provider_spend_limit_reached", "Claude spend limit reached");
    }
    const upstream = error instanceof Anthropic.APIError && typeof error.status === "number"
      ? error.status
      : 0;
    throw new ProxyError(
      upstream === 400 ? 400 : upstream === 429 ? 429 : 502,
      upstream === 400 ? "provider_rejected_request" : "provider_unavailable",
      upstream === 400 ? "AI provider rejected the request" : "AI provider is unavailable",
      // Sólo el estado: el mensaje del proveedor puede traer eco del pedido.
      {
        upstreamStatus: upstream || null,
        upstreamStatusText: null,
        upstreamCode: upstream || null,
        providerFieldPaths: [],
      },
    );
  }
  if (!message || typeof message !== "object" || Array.isArray(message)) {
    note("respuesta_invalida");
    throw new ProxyError(502, "provider_invalid_response", "AI provider response is invalid");
  }
  note(claudeStopReasonError((message as Record<string, unknown>).stop_reason));
  scheduleUsage(userId, params.model, message as Record<string, unknown>, appTask(body.task));
  return claudeResponseToGemini(message as Record<string, unknown>, { json: wantsJson(body) });
}

export function normalizeGenerateResponse(data: Record<string, unknown>) {
  const candidates = Array.isArray(data.candidates) ? data.candidates : [];
  const firstCandidate = candidates[0] as Record<string, unknown> | undefined;
  const content = firstCandidate?.content as Record<string, unknown> | undefined;
  const parts = Array.isArray(content?.parts)
    ? content.parts as Array<Record<string, unknown>>
    : [];
  let text = "";
  const functionCalls: Array<Record<string, unknown>> = [];
  for (const part of parts) {
    if (typeof part.text === "string") text += part.text;
    if (typeof part.functionCall === "object" && part.functionCall !== null) {
      const functionCall = part.functionCall as Record<string, unknown>;
      functionCalls.push({
        name: (functionCall.name ?? "").toString(),
        args: typeof functionCall.args === "object" && functionCall.args !== null
          ? functionCall.args as Record<string, unknown>
          : {},
      });
    }
  }
  const rawFinishReason = firstCandidate?.finishReason;
  const finishReason = typeof rawFinishReason === "string" &&
      /^[A-Z][A-Z0-9_]{0,63}$/.test(rawFinishReason)
    ? rawFinishReason
    : null;
  return {
    text: text.trim(),
    functionCalls,
    finishReason,
    candidateCount: candidates.length,
  };
}

/// Redacts an upstream error to stable provider status/code/field pointers.
/// Provider messages and descriptions are deliberately discarded because they
/// may echo request content or schema values.
export async function safeProviderFailure(
  response: Response,
): Promise<Record<string, unknown>> {
  let payload: unknown;
  try {
    payload = await response.json();
  } catch (_) {
    payload = null;
  }
  const root = payload && typeof payload === "object" && !Array.isArray(payload)
    ? payload as Record<string, unknown>
    : {};
  const error = root.error && typeof root.error === "object" && !Array.isArray(root.error)
    ? root.error as Record<string, unknown>
    : {};
  const providerStatus = typeof error.status === "string" &&
      /^[A-Z][A-Z0-9_]{0,63}$/.test(error.status)
    ? error.status
    : null;
  const providerCode = typeof error.code === "number" && Number.isFinite(error.code)
    ? Math.trunc(error.code)
    : response.status;
  const fieldPaths: string[] = [];
  const details = Array.isArray(error.details) ? error.details : [];
  for (const detail of details) {
    if (!detail || typeof detail !== "object" || Array.isArray(detail)) continue;
    const violations = Array.isArray((detail as Record<string, unknown>).fieldViolations)
      ? (detail as Record<string, unknown>).fieldViolations as unknown[]
      : [];
    for (const violation of violations) {
      if (!violation || typeof violation !== "object" || Array.isArray(violation)) continue;
      const field = (violation as Record<string, unknown>).field;
      if (
        typeof field === "string" &&
        field.length <= 160 &&
        /^[A-Za-z0-9_.\[\]-]+$/.test(field) &&
        !fieldPaths.includes(field)
      ) {
        fieldPaths.push(field);
      }
      if (fieldPaths.length >= 10) break;
    }
    if (fieldPaths.length >= 10) break;
  }
  return {
    upstreamStatus: response.status,
    upstreamStatusText: providerStatus,
    upstreamCode: providerCode,
    providerFieldPaths: fieldPaths,
  };
}

export async function handler(request: Request): Promise<Response> {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  try {
    if (request.method !== "POST") {
      return errorResponse(405, "method_not_allowed", "Method not allowed");
    }
    const userId = await requireAuthenticatedUser(request);
    const body = await request.json() as Record<string, unknown>;
    const action = (body.action ?? "").toString();
    if (action === "generate-content") {
      const model = (body.model ?? "").toString();
      if (!isAllowedGenerateModel(model)) {
        return errorResponse(400, "model_not_allowed", "Model not allowed");
      }
      const contents = Array.isArray(body.contents) ? body.contents : [];
      if (!contents.length) return errorResponse(400, "invalid_request", "Invalid request");
      // Desde el 2026-12-04 todo `generate-content` lo atiende Claude: el
      // dueño pidió dejar Gemini en ninguna parte. Lo que la traducción no
      // cubre se rechaza; no hay vuelta a Gemini.
      try {
        return jsonResponse(normalizeGenerateResponse(await callClaude(body, userId)));
      } catch (error) {
        if (error instanceof UnsupportedGeminiRequest) {
          return errorResponse(400, "unsupported_request", "Request not supported");
        }
        throw error;
      }
    }
    if (action === "embed-text") {
      // Retirado el 2026-12-04: las huellas de búsqueda por parecido salían de
      // Gemini, que el dueño no quiere en ninguna parte, y sólo servían contra
      // preguntas hechas con ese mismo modelo. Pesaban 15,7 MB de los 21,7 MB
      // de la lista de productos. La app ya tolera que falle: guarda el
      // producto sin huella y busca por palabras.
      return errorResponse(410, "embeddings_retired", "Embeddings are no longer available");
    }
    return errorResponse(400, "invalid_action", "Invalid action");
  } catch (error) {
    if (error instanceof ProxyError) {
      return errorResponse(
        error.status,
        error.code,
        error.publicMessage,
        error.metadata,
      );
    }
    return errorResponse(400, "invalid_request", "Invalid request");
  }
}

if (import.meta.main) serve(handler);
