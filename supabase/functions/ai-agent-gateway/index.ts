import {
  type AgentGatewayRequest,
  type AgentGatewayResponse,
  type AgentImageInput,
  type AgentImageMediaType,
  agentImageMediaTypes,
  type AgentRecordReference,
  type AgentReportContext,
  agentReportPlatforms,
  type JsonObject,
  type LogicalModelRole,
} from "../_shared/ai_agent/contracts.ts";
import {
  type AgentAuthorityDataSource,
  AuthorityError,
  createSupabaseAuthorityDataSource,
  resolveAgentAuthority,
} from "../_shared/ai_agent/authority.ts";
import {
  AgentToolRegistry,
  createDefaultAgentToolRegistry,
  ToolRegistryError,
} from "../_shared/ai_agent/tool_registry.ts";
import {
  AgentApprovalActionError,
  type AgentApprovalActionExecutor,
  createSupabaseAgentApprovalActionExecutor,
  parseApprovalActionRequest,
} from "../_shared/ai_agent/action_endpoint.ts";
import { createOpenAIResponsesProvider } from "../_shared/ai_agent/providers/openai_responses.ts";
import { createAnthropicMessagesProvider } from "../_shared/ai_agent/providers/anthropic.ts";
import {
  type AgentModelProvider,
  type AgentProviderId,
  AgentProviderRouter,
  ProviderError,
} from "../_shared/ai_agent/providers/provider.ts";
import { AgentRuntimeError, executeAgentRun } from "../_shared/ai_agent/runtime.ts";
import { isRecordReferenceKind, MAX_TURN_REFERENCES } from "../_shared/ai_agent/cited_records.ts";
import type { AgentRunEvents } from "../_shared/ai_agent/run_events.ts";
import { parsePiecesHeader } from "../_shared/ai_agent/answer_pieces.ts";
import { parseClientToolsHeader } from "../_shared/ai_agent/client_tools.ts";
import { type AgentRunStore, createSupabaseAgentRunStore } from "../_shared/ai_agent/run_store.ts";
import {
  type AgentToolExecutor,
  createSupabaseAgentToolExecutor,
} from "../_shared/ai_agent/tool_executor.ts";
import {
  type AgentRpcClient,
  createSupabaseRuntimeStoreClient,
  createSupabaseUserDataClient,
} from "../_shared/ai_agent/supabase_user_data.ts";
import { AgentPricingCatalog } from "../_shared/ai_agent/pricing.ts";
import {
  type AgentPublicResearchClient,
  createClaudeWebSearchPublicResearchClient,
} from "../_shared/ai_agent/public_research.ts";
import { createSupplierStoreReader } from "../_shared/supplier_catalog/store_reader.ts";
import {
  type ClaudeModels,
  type ClaudeModelsRpc,
  createClaudeModelsReader,
} from "../_shared/claude_models.ts";
import { claudePriceFor } from "../_shared/claude_pricing.ts";

const DEFAULT_ALLOWED_ORIGINS = [
  "https://project-vinabike.web.app",
  "https://project-vinabike.firebaseapp.com",
  "http://localhost:54330",
  "http://127.0.0.1:54330",
] as const;
const DEFAULT_MAX_REQUEST_BYTES = 32 * 1024;
const DEFAULT_TIMEOUT_MS = 90_000;
const RESULT_LISTS_CAPABILITY_HEADER = "x-vinabike-ai-result-lists";
const STRUCTURED_CLARIFICATIONS_CAPABILITY_HEADER = "x-vinabike-ai-structured-clarifications";
/// La app que sabe leer la respuesta por partes lo pide con este encabezado
/// (2026-12-05). Sin él, la respuesta es el JSON entero de siempre.
const STREAM_CAPABILITY_HEADER = "x-vinabike-ai-stream";
/// La app que adjunta pantallazos y dibuja el bloque «Revisado» lo dice con
/// este encabezado (20261213010000). Sin él, el turno es el de siempre: sin
/// imágenes y con el tope de 32 KB.
const SCREENSHOTS_CAPABILITY_HEADER = "x-vinabike-ai-screenshots";
/// Lo que la app sabe hacer por su cuenta y el servidor no (2026-12-13): leer
/// el portal de un proveedor en el navegador del ERP. Viene como una lista de
/// nombres; sólo vale con la respuesta por partes, que es por donde se le pide.
const CLIENT_TOOLS_CAPABILITY_HEADER = "x-vinabike-ai-client-tools";
/// La app que dibuja una tabla Markdown en el chat lo dice con este encabezado
/// (2026-12-14). Sin él, el modelo no las usa: las versiones anteriores
/// reparten el ancho en partes iguales y dejan una letra por línea.
const TABLES_CAPABILITY_HEADER = "x-vinabike-ai-tables";
/// Lo que la app sabe dibujar dentro de una respuesta (2026-12-16): opciones
/// para tocar, un gráfico, el pedido por proveedor y la lista de «Hoy». Viene
/// como una lista de nombres; a la que no lo manda le llega sólo el texto.
const PIECES_CAPABILITY_HEADER = "x-vinabike-ai-pieces";
/// Cuatro imágenes de hasta 1 MiB en base64, más el resto del turno.
const SCREENSHOTS_MAX_REQUEST_BYTES = 6 * 1024 * 1024;
const MAX_TURN_IMAGES = 4;
const MAX_IMAGE_BYTES = 1024 * 1024;
/// Un comentario cada tanto para que ningún intermediario cierre la conexión
/// mientras corre una herramienta lenta.
const STREAM_KEEPALIVE_MS = 10_000;

type EnvReader = (name: string) => string | undefined;

export interface AgentRequestServices {
  authoritySource: AgentAuthorityDataSource;
  runStore: AgentRunStore;
  toolExecutor: AgentToolExecutor;
  approvalActionExecutor?: AgentApprovalActionExecutor;
  /// Con qué modelo contesta cada opción en este momento, según la base. Queda
  /// fijo mientras dura la respuesta.
  providerRouter?(signal: AbortSignal): Promise<AgentProviderRouter>;
}

export interface AgentGatewayOptions {
  /// Sólo si ninguna opción la atiende Claude, o en las pruebas.
  providerRouter?: AgentProviderRouter;
  requestServices(request: Request): AgentRequestServices;
  toolRegistry?: AgentToolRegistry;
  allowedOrigins?: readonly string[];
  systemInstruction?: string;
  auditHmacKey: string;
  maxRequestBytes?: number;
  timeoutMs?: number;
  maxOutputTokens?: number;
  pricingCatalog: AgentPricingCatalog;
}

class GatewayError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    readonly publicMessage: string,
    readonly quota?: AgentRuntimeError["quota"],
  ) {
    super(publicMessage);
    this.name = "GatewayError";
  }
}

export async function handler(
  request: Request,
  options: AgentGatewayOptions,
): Promise<Response> {
  const allowedOrigins = normalizeAllowedOrigins(
    options.allowedOrigins ?? DEFAULT_ALLOWED_ORIGINS,
  );
  const origin = request.headers.get("origin");
  if (origin && !allowedOrigins.has(normalizeOrigin(origin))) {
    return json(request, allowedOrigins, 403, {
      error: "Origin not allowed",
      code: "origin_not_allowed",
    });
  }
  if (request.method === "OPTIONS") {
    return new Response(null, {
      status: 204,
      headers: corsHeaders(request, allowedOrigins),
    });
  }
  if (request.method !== "POST") {
    return json(request, allowedOrigins, 405, {
      error: "Method not allowed",
      code: "method_not_allowed",
    });
  }

  const controller = new AbortController();
  const timeoutMs = boundedInteger(
    options.timeoutMs,
    DEFAULT_TIMEOUT_MS,
    1,
    90_000,
  );
  let timeoutId: ReturnType<typeof setTimeout> | undefined;
  const abortFromClient = () => {
    if (!controller.signal.aborted) controller.abort(request.signal.reason);
  };
  if (request.signal.aborted) controller.abort(request.signal.reason);
  else {request.signal.addEventListener("abort", abortFromClient, {
      once: true,
    });}
  const release = () => {
    if (timeoutId !== undefined) clearTimeout(timeoutId);
    request.signal.removeEventListener("abort", abortFromClient);
  };
  // La respuesta por partes sigue viva después de `return`: suelta el plazo y
  // el aviso de desconexión recién cuando termina.
  let streaming = false;

  try {
    if (request.signal.aborted) {
      throw new GatewayError(
        499,
        "request_aborted",
        "Assistant request was cancelled",
      );
    }
    const deadlineAt = Date.now() + timeoutMs;
    timeoutId = setTimeout(() => {
      controller.abort(
        new DOMException("AI gateway deadline exceeded", "TimeoutError"),
      );
    }, timeoutMs);
    // Sesión, cuerpo y permisos se resuelven antes de abrir nada: un rechazo
    // sigue saliendo con su estado HTTP, igual en las dos formas.
    const prepared = await prepareGatewayTurn(
      request,
      options,
      controller.signal,
      deadlineAt,
    );
    if (prepared.kind === "done") {
      return json(
        request,
        allowedOrigins,
        200,
        prepared.result as Record<string, unknown>,
      );
    }
    if (request.headers.get(STREAM_CAPABILITY_HEADER) !== "1") {
      const result = await prepared.run();
      return json(
        request,
        allowedOrigins,
        200,
        result as unknown as Record<string, unknown>,
      );
    }
    streaming = true;
    return streamGatewayRun(
      request,
      allowedOrigins,
      prepared.run,
      controller,
      release,
    );
  } catch (error) {
    streaming = false;
    const safe = safeGatewayError(error);
    return json(request, allowedOrigins, safe.status, {
      error: safe.publicMessage,
      code: safe.code,
      quota: safe.quota,
    });
  } finally {
    if (!streaming) release();
  }
}

type PreparedGatewayTurn =
  | { kind: "done"; result: unknown }
  | {
    kind: "run";
    run(events?: AgentRunEvents): Promise<AgentGatewayResponse>;
  };

/// La respuesta por partes (`text/event-stream`). Cada evento es una línea
/// `event:` con su `data:` en JSON:
///
/// - `status` `{label}`: qué está haciendo, en palabras del taller.
/// - `text` `{delta}`: un trozo del texto que se está escribiendo.
/// - `reset` `{}`: el texto mandado hasta ahí ya no sirve.
/// - `client_tool` `{id, tool, input}`: un pedido a la app (leer un portal en
///   el navegador del ERP). La app deja el resultado en la base con ese id.
/// - `result`: la respuesta final, idéntica al JSON de la forma entera.
/// - `error` `{error, code, status}`: lo mismo que la forma entera habría
///   devuelto con ese estado HTTP.
///
/// Siempre termina con `result` o `error`. Si la app cierra la conexión, la
/// corrida se cancela igual que cuando se corta la forma entera.
function streamGatewayRun(
  request: Request,
  origins: ReadonlySet<string>,
  run: (events: AgentRunEvents) => Promise<AgentGatewayResponse>,
  controller: AbortController,
  release: () => void,
): Response {
  const encoder = new TextEncoder();
  let closed = false;
  let keepAlive: ReturnType<typeof setInterval> | undefined;
  const body = new ReadableStream<Uint8Array>({
    start(stream) {
      const write = (chunk: string) => {
        if (closed) return;
        try {
          stream.enqueue(encoder.encode(chunk));
        } catch (_) {
          closed = true;
        }
      };
      const send = (event: string, data: unknown) =>
        write(`event: ${event}\ndata: ${JSON.stringify(data)}\n\n`);
      keepAlive = setInterval(() => write(": sigue\n\n"), STREAM_KEEPALIVE_MS);
      run({
        status: (label) => send("status", { label }),
        text: (delta) => send("text", { delta }),
        reset: () => send("reset", {}),
        clientTool: (clientRequest) => send("client_tool", clientRequest),
      }).then(
        (result) => send("result", result),
        (error) => {
          const safe = safeGatewayError(error);
          send("error", {
            error: safe.publicMessage,
            code: safe.code,
            status: safe.status,
            quota: safe.quota,
          });
        },
      ).finally(() => {
        clearInterval(keepAlive);
        release();
        if (closed) return;
        closed = true;
        try {
          stream.close();
        } catch (_) {
          // La app ya cerró.
        }
      });
    },
    cancel() {
      closed = true;
      clearInterval(keepAlive);
      if (!controller.signal.aborted) {
        controller.abort(
          new DOMException("Assistant stream was closed", "AbortError"),
        );
      }
    },
  });
  return new Response(body, {
    status: 200,
    headers: {
      ...corsHeaders(request, origins),
      "Content-Type": "text/event-stream; charset=utf-8",
      "Cache-Control": "no-store",
      "X-Accel-Buffering": "no",
    },
  });
}

async function prepareGatewayTurn(
  request: Request,
  options: AgentGatewayOptions,
  signal: AbortSignal,
  deadlineAt: number,
): Promise<PreparedGatewayTurn> {
  // Validate the caller session before constructing any request-scoped
  // transport. The production transport intentionally rejects a missing
  // bearer header at construction time; doing this first preserves the public
  // 401 contract instead of collapsing that safe rejection into a generic 500.
  const authorization = request.headers.get("authorization") ?? "";
  const bearer = /^Bearer\s+(\S+)$/i.exec(authorization);
  if (!bearer || bearer[1].length > 8_192) {
    throw new AuthorityError(401, "invalid_session", "Authentication required");
  }
  const services = options.requestServices(request);
  // Se pide junto con los permisos, para no alargar la respuesta. Si la sesión
  // no vale, lo que se contesta es eso.
  const routing = services.providerRouter?.(signal);
  routing?.catch(() => {});
  const authority = await resolveAgentAuthority(
    request,
    services.authoritySource,
    signal,
  );
  const providerRouter = async () => {
    const router = await routing ?? options.providerRouter;
    if (!router) throw new Error("AI provider routes are not configured");
    return router;
  };
  const acceptsScreenshots = request.headers.get(SCREENSHOTS_CAPABILITY_HEADER) === "1";
  const body = await readBoundedJson(
    request,
    acceptsScreenshots ? SCREENSHOTS_MAX_REQUEST_BYTES : boundedInteger(
      options.maxRequestBytes,
      DEFAULT_MAX_REQUEST_BYTES,
      1024,
      128 * 1024,
    ),
    signal,
  );
  if (isRecord(body) && body.operation === "models") {
    return {
      kind: "done",
      result: describeAssistantModels(body, await providerRouter()),
    };
  }
  if (isRecord(body) && body.operation === "approval_action") {
    const action = parseApprovalActionRequest(body);
    if (!services.approvalActionExecutor) {
      throw new GatewayError(
        503,
        "approval_unavailable",
        "Approval could not be completed",
      );
    }
    return {
      kind: "done",
      result: await services.approvalActionExecutor.apply(
        action,
        authority,
        signal,
      ),
    };
  }
  const parsed = parseGatewayRequest(body, { acceptsScreenshots });
  const digested = await digestGatewayImages(parsed);
  const router = await providerRouter();
  return {
    kind: "run",
    run: (events) =>
      runAgent(digested, authority, services, router, request, options, signal, events, deadlineAt),
  };
}

function runAgent(
  parsed: AgentGatewayRequest,
  authority: Awaited<ReturnType<typeof resolveAgentAuthority>>,
  services: AgentRequestServices,
  providerRouter: AgentProviderRouter,
  request: Request,
  options: AgentGatewayOptions,
  signal: AbortSignal,
  events: AgentRunEvents | undefined,
  deadlineAt: number,
): Promise<AgentGatewayResponse> {
  return executeAgentRun(parsed, authority, {
    providerRouter,
    toolRegistry: options.toolRegistry ?? createDefaultAgentToolRegistry(),
    toolExecutor: services.toolExecutor,
    runStore: services.runStore,
    auditHmacKey: options.auditHmacKey,
    systemInstruction: options.systemInstruction,
    maxOutputTokens: options.maxOutputTokens,
    pricingCatalog: options.pricingCatalog,
    supportsResultLists: request.headers.get(RESULT_LISTS_CAPABILITY_HEADER) === "1",
    supportsStructuredClarifications:
      request.headers.get(STRUCTURED_CLARIFICATIONS_CAPABILITY_HEADER) === "1",
    supportsTables: request.headers.get(TABLES_CAPABILITY_HEADER) === "1",
    pieces: parsePiecesHeader(request.headers.get(PIECES_CAPABILITY_HEADER)),
    events,
    clientTools: parseClientToolsHeader(request.headers.get(CLIENT_TOOLS_CAPABILITY_HEADER)),
    deadlineAt,
  }, signal);
}

export function createProductionOptions(
  getEnv: EnvReader = (name) => Deno.env.get(name),
  fetchImpl: typeof fetch = fetch,
): AgentGatewayOptions {
  const providerRoutes: Record<
    LogicalModelRole,
    { provider: AgentProviderId }
  > = {
    fast: { provider: configuredProvider(getEnv("AI_AGENT_FAST_PROVIDER")) },
    deep: { provider: configuredProvider(getEnv("AI_AGENT_DEEP_PROVIDER")) },
    vision: {
      provider: configuredProvider(getEnv("AI_AGENT_VISION_PROVIDER")),
    },
    // Sin variable propia, las dos opciones nuevas siguen al proveedor del
    // rol profundo: quien configuró uno no recibe otro de sorpresa.
    light: {
      provider: configuredProvider(
        getEnv("AI_AGENT_LIGHT_PROVIDER") || getEnv("AI_AGENT_DEEP_PROVIDER"),
      ),
    },
    frontier: {
      provider: configuredProvider(
        getEnv("AI_AGENT_FRONTIER_PROVIDER") || getEnv("AI_AGENT_DEEP_PROVIDER"),
      ),
    },
  };
  const selectedProviders = new Set(
    Object.values(providerRoutes).map((route) => route.provider),
  );
  const providers: AgentModelProvider[] = [];
  if (selectedProviders.has("openai")) {
    const allowedModels = csvValues(getEnv("AI_AGENT_OPENAI_MODEL_ALLOWLIST"));
    providers.push(createOpenAIResponsesProvider({
      apiKey: requiredEnv(getEnv, "OPENAI_API_KEY"),
      fetchImpl,
      allowedModels: allowedModels.length ? allowedModels : undefined,
      modelByRole: {
        fast: getEnv("AI_AGENT_OPENAI_FAST_MODEL")?.trim() || "gpt-5.6-sol",
        deep: getEnv("AI_AGENT_OPENAI_DEEP_MODEL")?.trim() || "gpt-5.6-sol",
        vision: getEnv("AI_AGENT_OPENAI_VISION_MODEL")?.trim() || "gpt-5.6-sol",
        light: getEnv("AI_AGENT_OPENAI_LIGHT_MODEL")?.trim() || "gpt-5.6-sol",
        frontier: getEnv("AI_AGENT_OPENAI_FRONTIER_MODEL")?.trim() || "gpt-5.6-sol",
      },
      reasoningEffortByRole: {
        fast: configuredOpenAIEffort(
          getEnv("AI_AGENT_OPENAI_FAST_EFFORT"),
          "medium",
        ),
        deep: configuredOpenAIEffort(
          getEnv("AI_AGENT_OPENAI_DEEP_EFFORT"),
          "high",
        ),
        vision: configuredOpenAIEffort(
          getEnv("AI_AGENT_OPENAI_VISION_EFFORT"),
          "medium",
        ),
        light: configuredOpenAIEffort(
          getEnv("AI_AGENT_OPENAI_LIGHT_EFFORT"),
          "medium",
        ),
        frontier: configuredOpenAIEffort(
          getEnv("AI_AGENT_OPENAI_FRONTIER_EFFORT"),
          "high",
        ),
      },
    }));
  }
  // El modelo de cada opción lo dice la base (`claude_models.ts`), así que el de
  // Claude se arma con el mapa que rige y se guarda mientras no cambie.
  const claudeKey = selectedProviders.has("anthropic")
    ? requiredEnv(getEnv, "ANTHROPIC_API_KEY")
    : undefined;
  const effortByRole = {
    fast: configuredProviderEffort(getEnv("AI_AGENT_ANTHROPIC_FAST_EFFORT"), "low"),
    deep: configuredProviderEffort(getEnv("AI_AGENT_ANTHROPIC_DEEP_EFFORT"), "high"),
    vision: configuredProviderEffort(getEnv("AI_AGENT_ANTHROPIC_VISION_EFFORT"), "medium"),
    light: configuredProviderEffort(getEnv("AI_AGENT_ANTHROPIC_LIGHT_EFFORT"), "medium"),
    frontier: configuredProviderEffort(getEnv("AI_AGENT_ANTHROPIC_FRONTIER_EFFORT"), "high"),
  };
  const readClaudeModels = createClaudeModelsReader();
  let routed: { models: ClaudeModels; router: AgentProviderRouter } | undefined;
  const routerWith = (models: ClaudeModels, apiKey: string): AgentProviderRouter => {
    if (routed?.models !== models) {
      routed = {
        models,
        router: new AgentProviderRouter({
          providers: [
            ...providers,
            createAnthropicMessagesProvider({
              apiKey,
              fetchImpl,
              modelByRole: {
                fast: models.assistant_fast,
                deep: models.assistant_deep,
                vision: models.assistant_vision,
                light: models.assistant_light,
                frontier: models.assistant_frontier,
              },
              effortByRole,
            }),
          ],
          routes: providerRoutes,
        }),
      };
    }
    return routed.router;
  };
  const supabaseUrl = requiredEnv(getEnv, "SUPABASE_URL");
  const publishableKey = resolveSupabasePublishableKey(getEnv, supabaseUrl);
  const runtimeAttestationKeyId = requiredEnv(
    getEnv,
    "AI_AGENT_RUNTIME_ATTESTATION_KID",
  );
  const runtimeAttestationKeyHex = requiredEnv(
    getEnv,
    "AI_AGENT_RUNTIME_ATTESTATION_KEY_HEX",
  );
  const runtimeAttestationAudience = requiredEnv(
    getEnv,
    "AI_AGENT_RUNTIME_ATTESTATION_AUDIENCE",
  );
  const timeoutMs = optionalInteger(getEnv("AI_AGENT_TIMEOUT_MS"));
  if (timeoutMs !== undefined) {
    boundedInteger(timeoutMs, DEFAULT_TIMEOUT_MS, 1, 90_000);
  }
  const maxOutputTokens = optionalInteger(getEnv("AI_AGENT_MAX_OUTPUT_TOKENS"));
  if (maxOutputTokens !== undefined) boundedOutputTokens(maxOutputTokens);
  const pricingCatalog = AgentPricingCatalog.parse(
    requiredEnv(getEnv, "AI_AGENT_MODEL_PRICING_JSON"),
  );
  // La búsqueda pública en internet la hace Claude con su búsqueda web desde
  // el 2026-12-05. Corría sobre Gemini con Google Search y se perdió con
  // Gemini el 2026-12-04, sin reemplazo: «la idea de hacer la transición es
  // que no se perdiera ninguna función» (el dueño). Basta la llave de Claude
  // que ya usa el asistente; Browser Use sigue dormido a propósito.
  // El stock que los proveedores publican en sus tiendas (R-81): sólo habla
  // con el sitio guardado en la ficha de cada uno.
  const supplierStore = createSupplierStoreReader({ fetchImpl });
  const anthropicResearchKey = getEnv("ANTHROPIC_API_KEY")?.trim();
  const researchTimeoutMs = optionalInteger(getEnv("AI_AGENT_RESEARCH_TIMEOUT_MS"));
  const publicResearchFor = (client: AgentRpcClient): AgentPublicResearchClient | undefined =>
    anthropicResearchKey
      ? {
        research: async (researchRequest, signal) =>
          await createClaudeWebSearchPublicResearchClient({
            apiKey: anthropicResearchKey,
            fetchImpl,
            model: (await readClaudeModels(modelsRpc(client, signal))).assistant_research,
            timeoutMs: researchTimeoutMs,
          }).research(researchRequest, signal),
      }
      : undefined;
  return {
    providerRouter: claudeKey
      ? undefined
      : new AgentProviderRouter({ providers, routes: providerRoutes }),
    requestServices(request) {
      const authorization = request.headers.get("authorization") ?? "";
      const client = createSupabaseUserDataClient({
        supabaseUrl,
        publishableKey,
        authorization,
        fetchImpl,
      });
      const runtimeClient = createSupabaseRuntimeStoreClient({
        supabaseUrl,
        publishableKey,
        authorization,
        attestationKeyId: runtimeAttestationKeyId,
        attestationKeyHex: runtimeAttestationKeyHex,
        attestationAudience: runtimeAttestationAudience,
        fetchImpl,
      });
      return {
        authoritySource: createSupabaseAuthorityDataSource(client),
        runStore: createSupabaseAgentRunStore(client, runtimeClient),
        toolExecutor: createSupabaseAgentToolExecutor(client, {
          publicResearch: publicResearchFor(client),
          supplierStore,
          signedClient: runtimeClient,
        }),
        approvalActionExecutor: createSupabaseAgentApprovalActionExecutor(
          client,
        ),
        providerRouter: claudeKey
          ? async (signal) =>
            routerWith(await readClaudeModels(modelsRpc(client, signal)), claudeKey)
          : undefined,
      };
    },
    toolRegistry: createDefaultAgentToolRegistry({
      publicResearch: Boolean(anthropicResearchKey),
    }),
    allowedOrigins: [
      ...DEFAULT_ALLOWED_ORIGINS,
      ...csvValues(getEnv("AI_AGENT_CORS_ALLOWED_ORIGINS")),
    ],
    systemInstruction: getEnv("AI_AGENT_SYSTEM_INSTRUCTION")?.trim(),
    auditHmacKey: requiredEnv(getEnv, "AI_AGENT_AUDIT_HMAC_KEY"),
    pricingCatalog,
    maxRequestBytes: optionalInteger(getEnv("AI_AGENT_MAX_REQUEST_BYTES")),
    timeoutMs,
    maxOutputTokens,
  };
}

/// El mapa de modelos leído con la sesión de quien pregunta.
function modelsRpc(client: AgentRpcClient, signal: AbortSignal): ClaudeModelsRpc {
  return async (fn, args) => {
    try {
      return { data: await client.rpc(fn, args as JsonObject, signal), error: null };
    } catch (error) {
      return { data: null, error };
    }
  };
}

/// Las opciones del selector del asistente, del más capaz al más barato.
export const pickerModelRoles = ["frontier", "deep", "fast", "light"] as const;
type PickerModelRole = (typeof pickerModelRoles)[number];

/// Qué modelo atiende cada opción del selector del asistente y cuánto cuesta.
/// La app lo pide al abrir el panel para rotular «Opus 5.5» o «Sonnet 5.5»
/// con lo que el servidor de verdad usa, no con un nombre escrito en la app; el
/// precio sale de la única lista (`claude_pricing.ts`).
export function describeAssistantModels(
  value: Record<string, unknown>,
  router: AgentProviderRouter,
) {
  if (
    !hasExactKeys(value, ["version", "operation"]) ||
    (value.version !== 1 && value.version !== 2)
  ) {
    return invalidRequest();
  }
  // La versión 1 es la de la app 1.0.74, que sólo conoce Opus y Sonnet y
  // rechaza un rol que no conoce; la 2 trae las cuatro opciones.
  const roles = value.version === 1 ? (["deep", "fast"] as const) : pickerModelRoles;
  return {
    version: value.version,
    models: roles.map((role) => {
      const model = router.providerFor(role).modelFor(role);
      const price = claudePriceFor(model);
      return {
        role,
        model,
        inputMicrousdPerMTok: price?.input ?? null,
        outputMicrousdPerMTok: price?.output ?? null,
      };
    }),
  };
}

export function parseGatewayRequest(
  value: unknown,
  options: { acceptsScreenshots?: boolean } = {},
): AgentGatewayRequest {
  if (!isRecord(value)) return invalidRequest();
  const allowedKeys = [
    "version",
    "clientRequestId",
    ...(value.threadId === undefined ? [] : ["threadId"]),
    "modelRole",
    "message",
    "viewContext",
    // Las imágenes sólo las trae una app que avisó que sabe adjuntarlas.
    ...(options.acceptsScreenshots === true && value.images !== undefined ? ["images"] : []),
    ...(value.references === undefined ? [] : ["references"]),
  ];
  if (!hasExactKeys(value, allowedKeys) || value.version !== 1) {
    return invalidRequest();
  }
  if (
    !validUuid(value.clientRequestId) ||
    (value.threadId !== undefined && value.threadId !== null &&
      !validUuid(value.threadId))
  ) {
    return invalidRequest();
  }
  // `vision` no se elige: lee imágenes por dentro del servidor.
  if (!pickerModelRoles.includes(value.modelRole as PickerModelRole)) {
    return invalidRequest();
  }
  if (typeof value.message !== "string") return invalidRequest();
  const message = value.message.trim();
  if (!message || new TextEncoder().encode(message).byteLength > 8192) {
    return invalidRequest();
  }
  const viewContext = parseViewContext(value.viewContext);
  const images = value.images === undefined ? undefined : parseGatewayImages(value.images);
  const references = value.references === undefined
    ? undefined
    : parseRecordReferences(value.references);
  return {
    version: 1,
    clientRequestId: value.clientRequestId,
    threadId: value.threadId ?? null,
    modelRole: value.modelRole as PickerModelRole,
    message,
    viewContext,
    ...(images ? { images } : {}),
    ...(references ? { references } : {}),
  };
}

/// Lo citado en el mensaje: sólo tipo e id. Si es de este taller y si quien
/// pregunta lo puede ver lo revisa la base al resolverlo.
function parseRecordReferences(value: unknown): readonly AgentRecordReference[] {
  if (!Array.isArray(value) || value.length < 1 || value.length > MAX_TURN_REFERENCES) {
    return invalidRequest();
  }
  const seen = new Set<string>();
  return value.map((item) => {
    if (
      !isRecord(item) || !hasExactKeys(item, ["kind", "id"]) ||
      !isRecordReferenceKind(item.kind) || !validUuid(item.id)
    ) return invalidRequest();
    const id = item.id.toLowerCase();
    if (seen.has(`${item.kind}:${id}`)) return invalidRequest();
    seen.add(`${item.kind}:${id}`);
    return { kind: item.kind, id };
  });
}

/// Los pantallazos del turno, revisados antes de tocar la base: tipo por sus
/// primeros bytes (no por lo que dice la app), tamaño leído de la cabecera y
/// un tope de 1 MiB. El sha256 lo agrega `digestGatewayImages`.
function parseGatewayImages(value: unknown): readonly AgentImageInput[] {
  if (!Array.isArray(value) || value.length < 1 || value.length > MAX_TURN_IMAGES) {
    return invalidRequest();
  }
  return value.map((item) => {
    if (!isRecord(item) || !hasExactKeys(item, ["mediaType", "data"])) {
      return invalidRequest();
    }
    const mediaType = item.mediaType;
    const data = item.data;
    if (
      typeof mediaType !== "string" ||
      !(agentImageMediaTypes as readonly string[]).includes(mediaType) ||
      typeof data !== "string" ||
      data.length < 88 || data.length > Math.ceil(MAX_IMAGE_BYTES / 3) * 4 ||
      data.length % 4 !== 0 || !/^[A-Za-z0-9+/]+={0,2}$/.test(data)
    ) {
      return invalidRequest();
    }
    let bytes: Uint8Array;
    try {
      bytes = decodeBase64(data);
    } catch (_) {
      return invalidRequest();
    }
    if (bytes.byteLength < 64 || bytes.byteLength > MAX_IMAGE_BYTES) {
      return invalidRequest();
    }
    const size = imageSize(bytes, mediaType as AgentImageMediaType);
    if (!size) return invalidRequest();
    return {
      mediaType: mediaType as AgentImageMediaType,
      data,
      width: size.width,
      height: size.height,
      sha256: "",
    };
  });
}

/// El sha256 de cada pantallazo: entra al hash del turno (un reintento con
/// otras imágenes es otro pedido) y la base lo devuelve para confirmar que
/// guardó esos mismos bytes.
export async function digestGatewayImages(
  request: AgentGatewayRequest,
): Promise<AgentGatewayRequest> {
  if (!request.images) return request;
  const images = await Promise.all(request.images.map(async (image) => ({
    ...image,
    sha256: hexDigest(
      new Uint8Array(await crypto.subtle.digest("SHA-256", decodeBase64(image.data))),
    ),
  })));
  return { ...request, images };
}

function decodeBase64(value: string): Uint8Array<ArrayBuffer> {
  const binary = atob(value);
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index++) {
    bytes[index] = binary.charCodeAt(index);
  }
  return bytes;
}

function hexDigest(bytes: Uint8Array): string {
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

/// Ancho y alto desde la cabecera: el IHDR de un PNG, el primer SOF de un
/// JPEG. Null si los primeros bytes no son del tipo declarado o la cabecera
/// no se puede leer.
export function imageSize(
  bytes: Uint8Array,
  mediaType: AgentImageMediaType,
): { width: number; height: number } | null {
  const valid = (width: number, height: number) =>
    width >= 1 && width <= 8000 && height >= 1 && height <= 8000 ? { width, height } : null;
  if (mediaType === "image/png") {
    const signature = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
    if (bytes.byteLength < 24 || signature.some((byte, index) => bytes[index] !== byte)) {
      return null;
    }
    // Lo primero después de la firma es el IHDR: largo (4), «IHDR», ancho y alto.
    if (String.fromCharCode(bytes[12], bytes[13], bytes[14], bytes[15]) !== "IHDR") return null;
    const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
    return valid(view.getUint32(16), view.getUint32(20));
  }
  if (bytes[0] !== 0xff || bytes[1] !== 0xd8 || bytes[2] !== 0xff) return null;
  let offset = 2;
  while (offset + 4 <= bytes.byteLength) {
    if (bytes[offset] !== 0xff) return null;
    const marker = bytes[offset + 1];
    if (marker === 0xff) {
      offset++;
      continue;
    }
    if (marker === 0xd8 || marker === 0x01 || (marker >= 0xd0 && marker <= 0xd7)) {
      offset += 2;
      continue;
    }
    const length = (bytes[offset + 2] << 8) | bytes[offset + 3];
    if (length < 2) return null;
    const isFrame = marker >= 0xc0 && marker <= 0xcf &&
      marker !== 0xc4 && marker !== 0xc8 && marker !== 0xcc;
    if (isFrame) {
      if (offset + 9 > bytes.byteLength) return null;
      const height = (bytes[offset + 5] << 8) | bytes[offset + 6];
      const width = (bytes[offset + 7] << 8) | bytes[offset + 8];
      return valid(width, height);
    }
    offset += 2 + length;
  }
  return null;
}

function parseViewContext(value: unknown): AgentGatewayRequest["viewContext"] {
  if (isRecord(value) && value.kind === "problem_report") {
    return parseProblemReportContext(value);
  }
  if (
    !isRecord(value) || !hasExactKeys(value, ["kind", "jobIds", "truncated"])
  ) {
    return invalidRequest();
  }
  if (!Array.isArray(value.jobIds) || typeof value.truncated !== "boolean") {
    return invalidRequest();
  }
  if (
    value.kind === "none" || value.kind === "rejected" ||
    value.kind === "intelligent_purchasing"
  ) {
    if (value.jobIds.length || value.truncated) return invalidRequest();
    return { kind: value.kind, jobIds: [], truncated: false };
  }
  if (
    value.kind !== "workshop_jobs" || value.jobIds.length > 20 ||
    value.jobIds.length < 1
  ) {
    return invalidRequest();
  }
  if (
    !value.jobIds.every(validUuid) ||
    new Set(value.jobIds).size !== value.jobIds.length
  ) {
    return invalidRequest();
  }
  return {
    kind: "workshop_jobs",
    jobIds: value.jobIds,
    truncated: value.truncated,
  };
}

/// «Reportar un problema»: dónde estaba quien reporta, con los mismos límites
/// que la base aplica al reporte (`private.problem_report_context_valid`).
function parseProblemReportContext(
  value: Record<string, unknown>,
): AgentGatewayRequest["viewContext"] {
  if (
    !hasExactKeys(value, ["kind", "jobIds", "truncated", "report"]) ||
    !Array.isArray(value.jobIds) || value.jobIds.length ||
    value.truncated !== false || !isRecord(value.report) ||
    !hasExactKeys(value.report, ["screen", "route", "appVersion", "platform"])
  ) {
    return invalidRequest();
  }
  const { screen, route, appVersion, platform } = value.report;
  const bytes = (text: string) => new TextEncoder().encode(text).byteLength;
  if (
    typeof screen !== "string" || bytes(screen) < 1 || bytes(screen) > 120 ||
    typeof route !== "string" || !route.startsWith("/") || bytes(route) > 200 ||
    typeof appVersion !== "string" ||
    !/^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,4}([+][0-9]{1,6})?$/.test(appVersion) ||
    typeof platform !== "string" ||
    !(agentReportPlatforms as readonly string[]).includes(platform)
  ) {
    return invalidRequest();
  }
  return {
    kind: "problem_report",
    jobIds: [],
    truncated: false,
    report: {
      screen,
      route,
      appVersion,
      platform: platform as AgentReportContext["platform"],
    },
  };
}

export function isAllowedCorsOrigin(
  origin: string,
  configured: readonly string[] = DEFAULT_ALLOWED_ORIGINS,
): boolean {
  return normalizeAllowedOrigins(configured).has(normalizeOrigin(origin));
}

async function readBoundedJson(
  request: Request,
  maxBytes: number,
  signal: AbortSignal,
): Promise<unknown> {
  const contentLength = Number(request.headers.get("content-length"));
  if (Number.isFinite(contentLength) && contentLength > maxBytes) {
    throw new GatewayError(
      413,
      "request_too_large",
      "Assistant request is too large",
    );
  }
  const reader = request.body?.getReader();
  if (!reader) {
    throw new GatewayError(
      400,
      "invalid_json",
      "Assistant request must be valid JSON",
    );
  }
  const abortReader = () => void reader.cancel("request_aborted").catch(() => {});
  signal.addEventListener("abort", abortReader, { once: true });
  const chunks: Uint8Array[] = [];
  let total = 0;
  try {
    while (true) {
      if (signal.aborted) {
        throw new GatewayError(
          504,
          "request_timeout",
          "Assistant request timed out",
        );
      }
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > maxBytes) {
        await reader.cancel("request_too_large");
        throw new GatewayError(
          413,
          "request_too_large",
          "Assistant request is too large",
        );
      }
      chunks.push(value);
    }
  } catch (error) {
    if (error instanceof GatewayError) throw error;
    throw new GatewayError(
      400,
      "invalid_json",
      "Assistant request must be valid JSON",
    );
  } finally {
    signal.removeEventListener("abort", abortReader);
    reader.releaseLock();
  }
  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  try {
    return JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
  } catch (_) {
    throw new GatewayError(
      400,
      "invalid_json",
      "Assistant request must be valid JSON",
    );
  }
}

function safeGatewayError(error: unknown): GatewayError {
  if (error instanceof GatewayError) return error;
  if (error instanceof AgentApprovalActionError) {
    return new GatewayError(error.status, error.code, error.publicMessage);
  }
  if (error instanceof AgentRuntimeError) {
    return new GatewayError(error.status, error.code, error.publicMessage, error.quota);
  }
  if (error instanceof AuthorityError || error instanceof ToolRegistryError) {
    return new GatewayError(error.status, error.code, error.publicMessage);
  }
  if (error instanceof ProviderError) {
    return new GatewayError(
      502,
      error.code,
      "AI provider is temporarily unavailable",
    );
  }
  return new GatewayError(
    500,
    "assistant_unavailable",
    "Assistant is temporarily unavailable",
  );
}

function json(
  request: Request,
  origins: ReadonlySet<string>,
  status: number,
  body: Record<string, unknown>,
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...corsHeaders(request, origins),
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
    },
  });
}

function corsHeaders(
  request: Request,
  origins: ReadonlySet<string>,
): HeadersInit {
  const headers: Record<string, string> = {
    "Access-Control-Allow-Headers":
      `authorization, x-client-info, apikey, content-type, ${RESULT_LISTS_CAPABILITY_HEADER}, ${STRUCTURED_CLARIFICATIONS_CAPABILITY_HEADER}, ${STREAM_CAPABILITY_HEADER}, ${SCREENSHOTS_CAPABILITY_HEADER}, ${CLIENT_TOOLS_CAPABILITY_HEADER}, ${TABLES_CAPABILITY_HEADER}, ${PIECES_CAPABILITY_HEADER}`,
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Max-Age": "86400",
    Vary: "Origin",
  };
  const origin = normalizeOrigin(request.headers.get("origin") ?? "");
  if (origins.has(origin)) headers["Access-Control-Allow-Origin"] = origin;
  return headers;
}

function normalizeAllowedOrigins(
  values: readonly string[],
): ReadonlySet<string> {
  const result = new Set<string>();
  for (const value of values) {
    if (value.trim() === "*") {
      throw new Error("Wildcard CORS origins are forbidden");
    }
    const origin = normalizeOrigin(value);
    if (origin) result.add(origin);
  }
  return result;
}

function normalizeOrigin(value: string): string {
  try {
    const url = new URL(value);
    return url.origin === "null" ? "" : url.origin;
  } catch (_) {
    return "";
  }
}

function configuredProvider(value: string | undefined): AgentProviderId {
  // Claude por defecto desde el 2026-12-04: Gemini se retiró del ERP y
  // ninguna ruta puede volver a apuntarle.
  const provider = value?.trim().toLowerCase() || "anthropic";
  if (provider !== "openai" && provider !== "anthropic") {
    throw new Error("AI provider route is not allowed");
  }
  return provider;
}

function configuredOpenAIEffort(
  value: string | undefined,
  fallback: "medium" | "high",
): "low" | "medium" | "high" | "xhigh" | "max" {
  return configuredProviderEffort(value, fallback);
}

function configuredProviderEffort(
  value: string | undefined,
  fallback: "low" | "medium" | "high",
): "low" | "medium" | "high" | "xhigh" | "max" {
  const effort = value?.trim().toLowerCase() || fallback;
  if (
    effort !== "low" && effort !== "medium" && effort !== "high" &&
    effort !== "xhigh" &&
    effort !== "max"
  ) {
    throw new Error("AI reasoning effort is not allowed");
  }
  return effort;
}

export function resolveSupabasePublishableKey(
  getEnv: EnvReader,
  supabaseUrl: string,
): string {
  const rawMap = getEnv("SUPABASE_PUBLISHABLE_KEYS")?.trim();
  if (rawMap) {
    let parsed: unknown;
    try {
      parsed = JSON.parse(rawMap);
    } catch (_) {
      throw new Error("Supabase publishable key map is invalid");
    }
    if (!isRecord(parsed) || Object.keys(parsed).length === 0) {
      throw new Error("Supabase publishable key map is invalid");
    }
    const validated = new Map<string, string>();
    for (const [name, value] of Object.entries(parsed)) {
      if (!validPublishableKeyName(name) || !validPublishableKey(value)) {
        throw new Error("Supabase publishable key map is invalid");
      }
      validated.set(name, value);
    }
    const selectedName = getEnv("AI_AGENT_SUPABASE_PUBLISHABLE_KEY_NAME")?.trim() || "default";
    if (!validPublishableKeyName(selectedName)) {
      throw new Error("Supabase publishable key name is invalid");
    }
    const selected = validated.get(selectedName);
    if (!selected) {
      throw new Error("Supabase publishable key is not configured");
    }
    return selected;
  }

  if (isLocalSupabaseUrl(supabaseUrl)) {
    const fallback = getEnv("SUPABASE_PUBLISHABLE_KEY")?.trim();
    if (validPublishableKey(fallback)) return fallback;
  }
  throw new Error("Supabase publishable key is not configured");
}

function validPublishableKeyName(value: string): boolean {
  return /^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$/.test(value);
}

function validPublishableKey(value: unknown): value is string {
  return typeof value === "string" &&
    /^sb_publishable_[A-Za-z0-9_-]{4,512}$/.test(value);
}

function isLocalSupabaseUrl(value: string): boolean {
  try {
    return ["localhost", "127.0.0.1", "::1"].includes(new URL(value).hostname);
  } catch (_) {
    return false;
  }
}

function requiredEnv(getEnv: EnvReader, name: string): string {
  const value = getEnv(name)?.trim();
  if (!value) throw new Error(`${name} is not configured`);
  return value;
}
function csvValues(value: string | undefined): string[] {
  return (value ?? "").split(",").map((item) => item.trim()).filter(Boolean);
}
function optionalInteger(value: string | undefined): number | undefined {
  if (!value?.trim()) return undefined;
  const parsed = Number(value);
  if (!Number.isSafeInteger(parsed)) {
    throw new Error("AI gateway limit is invalid");
  }
  return parsed;
}
function boundedOutputTokens(value: number): number {
  if (value < 64 || value > 8192) {
    throw new Error("AI gateway output limit is invalid");
  }
  return value;
}
function boundedInteger(
  value: number | undefined,
  fallback: number,
  min: number,
  max: number,
): number {
  const result = value ?? fallback;
  if (!Number.isSafeInteger(result) || result < min || result > max) {
    throw new Error("AI gateway limit is invalid");
  }
  return result;
}
function invalidRequest(): never {
  throw new GatewayError(400, "invalid_request", "Invalid assistant request");
}
function isRecord(value: unknown): value is Record<string, unknown> {
  return Boolean(value) && typeof value === "object" && !Array.isArray(value);
}
function hasExactKeys(
  value: Record<string, unknown>,
  expected: readonly string[],
): boolean {
  return JSON.stringify(Object.keys(value).sort()) ===
    JSON.stringify([...expected].sort());
}
function validUuid(value: unknown): value is string {
  return typeof value === "string" &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i
      .test(value);
}

if (import.meta.main) {
  const options = createProductionOptions();
  Deno.serve((request) => handler(request, options));
}
