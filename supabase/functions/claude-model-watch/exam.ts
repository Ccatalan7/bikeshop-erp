/// Una respuesta de la prueba de un modelo (20261222070000). La base elige la
/// pregunta y sabe la respuesta correcta; esta pieza sólo la contesta con el
/// modelo que dice el boleto, igual que lo haría la función de verdad, y le
/// devuelve lo que dijo, con qué consultas, a qué costo y en cuánto tiempo.
///
/// Nada de esto escribe: el asistente de la prueba lee la base por
/// `claude_exam_call_v1`, que deshace cada llamada, y guarda su corrida en
/// memoria. Tampoco sale a ninguna parte que no sea la API de Claude.

import { decodeBase64 } from "https://deno.land/std@0.224.0/encoding/base64.ts";
import { createProductionOptions } from "../ai-agent-gateway/index.ts";
import { answerPieces } from "../_shared/ai_agent/answer_pieces.ts";
import type { AgentUsage, LogicalModelRole } from "../_shared/ai_agent/contracts.ts";
import {
  type AgentPublicResearchClient,
  createClaudeWebSearchPublicResearchClient,
  createPublicResearchRequest,
  PublicResearchError,
} from "../_shared/ai_agent/public_research.ts";
import type { AgentRunLease, AgentRunStore } from "../_shared/ai_agent/run_store.ts";
import { AgentRuntimeError, executeAgentRun } from "../_shared/ai_agent/runtime.ts";
import { createDefaultAgentToolRegistry } from "../_shared/ai_agent/tool_registry.ts";
import { readBikePhotos } from "../_shared/bike_intake_read.ts";
import {
  type ClaudeModelsRpc,
  isClaudeModelId,
  loadClaudeModels,
} from "../_shared/claude_models.ts";
import {
  claudeCostMicrousd,
  claudePromptTokens,
  claudeTokenUsage,
} from "../_shared/claude_pricing.ts";
import { claudeCallError, claudeStopReasonError } from "../_shared/claude_stop.ts";
import {
  chileToday,
  GLOBAL_SEARCH_INTERPRET_DEFAULT_EFFORT,
  type InterpretMessage,
  runGlobalSearchInterpret,
} from "../_shared/global_search_interpret.ts";
import {
  runTodaySay,
  type SayMessage,
  type SayRequest,
  TODAY_SAY_DEFAULT_EFFORT,
} from "../_shared/today_say.ts";
import {
  claudeResponseToGemini,
  geminiRequestToClaude,
  wantsJson,
} from "../gemini-proxy/claude_translation.ts";
import { readReceipt } from "../mail-sync/transfer_receipt.ts";
import { sampleBikePhotos } from "./bike_photos.ts";
import { sampleDestinations, sampleDocuments } from "./fixtures.ts";

type Json = Record<string, unknown>;

/// Lo mismo que espera el asistente de verdad.
const ANSWER_BUDGET_MS = 90_000;
const NOBODY = "00000000-0000-4000-8000-000000000000";

/// Un taller inventado para probar cómo se lee una frase dicha en «Hoy».
const sayTeam = [
  { id: "00000000-0000-4000-8000-0000000000a1", name: "Ana Soto" },
  { id: "00000000-0000-4000-8000-0000000000b1", name: "Beto Rojas" },
];
const sayExample = (text: string): SayRequest => ({
  tenantId: NOBODY,
  text,
  team: sayTeam,
  me: sayTeam[0].id,
  rows: [
    {
      key: "job:1:job_quote",
      title: "Presupuesto para Elena Vidal",
      detail: "Trek Marlin 5 · PG-1",
    },
    { key: "job:2:job_workshop", title: "Diego Paz · Giant Talon", detail: "Por reanudar · PG-2" },
    { key: "stock:3:stock_buy", title: "Pedir a Proveedor Uno", detail: "14 productos" },
  ],
});

export interface ExamTicket {
  answerId: string;
  token: string;
}

export interface ExamDependencies {
  /// Con la llave de servicio.
  rpc: ClaudeModelsRpc;
  getEnv(name: string): string | undefined;
  fetchImpl: typeof fetch;
  /// `null` cuando falta la clave de API.
  createMessage: ((params: Json) => Promise<Json>) | null;
  now?: () => number;
}

export interface ExamOutcome {
  state: "ignored" | "done" | "failed";
  route?: string;
  code?: string;
  ms?: number;
}

interface Asked {
  answerId: string;
  route: string;
  exam: string;
  model: string;
  question: string;
  input: Json;
}

interface Answered {
  answer: string | null;
  output?: unknown;
  tools?: { name: string; status: string; code: string | null }[];
  usage: Json;
  /// Null si el modelo no tiene precio.
  costMicrousd: number | null;
  error: string | null;
}

export async function runExamAnswer(
  deps: ExamDependencies,
  ticket: ExamTicket,
): Promise<ExamOutcome> {
  const redeemed = await deps.rpc("redeem_claude_exam_answer", {
    p_answer_id: ticket.answerId,
    p_token: ticket.token,
  });
  const asked = redeemed.error ? null : askedFrom(ticket.answerId, redeemed.data);
  if (!asked) return { state: "ignored" };
  const now = deps.now ?? (() => Date.now());
  const started = now();
  let answered: Answered;
  try {
    // De paso quedan anotados los precios que el código todavía no trae.
    await loadClaudeModels(deps.rpc);
    answered = !deps.createMessage
      ? failed("sin_configuracion")
      : asked.exam === "assistant"
      ? await answerAsAssistant(deps, asked)
      : await answerSample(deps, deps.createMessage, asked);
  } catch (error) {
    answered = failed(claudeCallError(error));
  }
  const ms = Math.round(now() - started);
  await deps.rpc("finish_claude_exam_answer", {
    p_answer_id: asked.answerId,
    p_answer: answered.answer,
    p_output: answered.output ?? null,
    p_tools: answered.tools ?? [],
    p_usage: answered.usage,
    p_cost_usd: answered.costMicrousd === null ? null : answered.costMicrousd / 1_000_000,
    p_took_ms: ms,
    p_error_code: answered.error,
  });
  return {
    state: answered.error ? "failed" : "done",
    route: asked.route,
    ...(answered.error ? { code: answered.error } : {}),
    ms,
  };
}

function askedFrom(answerId: string, data: unknown): Asked | null {
  if (!isRecord(data)) return null;
  const { ruta, prueba, modelo, pregunta, entrada } = data;
  if (typeof ruta !== "string" || typeof prueba !== "string" || !isClaudeModelId(modelo)) {
    return null;
  }
  return {
    answerId,
    route: ruta,
    exam: prueba,
    model: modelo,
    question: typeof pregunta === "string" ? pregunta : "",
    input: isRecord(entrada) ? entrada : {},
  };
}

function failed(error: string): Answered {
  return { answer: null, usage: {}, costMicrousd: 0, error };
}

// ---------------------------------------------------------------------------
// El asistente: el mismo de siempre, con la base en sólo lectura
// ---------------------------------------------------------------------------

async function answerAsAssistant(deps: ExamDependencies, asked: Asked): Promise<Answered> {
  const supabaseUrl = deps.getEnv("SUPABASE_URL") ?? "";
  const options = createProductionOptions(deps.getEnv, examFetch(deps, asked, supabaseUrl));
  const services = options.requestServices(
    new Request(`${supabaseUrl}/functions/v1/ai-agent-gateway`, {
      headers: { authorization: "Bearer prueba-de-un-modelo" },
    }),
  );
  const store = new ExamRunStore(asked.question);
  const signal = AbortSignal.timeout(ANSWER_BUDGET_MS);
  const deadlineAt = Date.now() + ANSWER_BUDGET_MS;
  try {
    const authority = await services.authoritySource.resolve(signal);
    const providerRouter = await services.providerRouter?.(signal) ?? options.providerRouter;
    if (!providerRouter) return failed("sin_configuracion");
    const response = await executeAgentRun(
      {
        version: 1,
        clientRequestId: crypto.randomUUID(),
        threadId: null,
        modelRole: asked.route.replace(/^assistant_/, "") as LogicalModelRole,
        message: asked.question,
        viewContext: { kind: "none", jobIds: [], truncated: false },
      },
      authority,
      {
        providerRouter,
        toolRegistry: options.toolRegistry ?? createDefaultAgentToolRegistry(),
        toolExecutor: services.toolExecutor,
        runStore: store,
        auditHmacKey: options.auditHmacKey,
        systemInstruction: options.systemInstruction,
        maxOutputTokens: options.maxOutputTokens,
        pricingCatalog: options.pricingCatalog,
        // Lo que dice que sabe dibujar la app de hoy: cambia las instrucciones.
        supportsResultLists: true,
        supportsStructuredClarifications: true,
        supportsTables: true,
        pieces: new Set(answerPieces),
        deadlineAt,
      },
      signal,
    );
    return { answer: response.text, error: null, ...store.facts() };
  } catch (error) {
    return {
      answer: null,
      error: store.providerError ??
        (error instanceof AgentRuntimeError ? error.code : "assistant_unavailable"),
      ...store.facts(),
    };
  }
}

/// Lo que el asistente le pide a la base pasa por la lectura que se deshace; el
/// mapa de modelos dice el de la prueba, y lo demás que no sea Claude no sale.
function examFetch(deps: ExamDependencies, asked: Asked, supabaseUrl: string): typeof fetch {
  const rpcRoot = new URL("/rest/v1/rpc/", supabaseUrl).toString();
  return async (input, init = {}) => {
    const url = input instanceof Request ? input.url : String(input);
    if (url.startsWith("https://api.anthropic.com/")) return await deps.fetchImpl(input, init);
    if (!url.startsWith(rpcRoot)) return json({ message: "unavailable" }, 503);
    const name = url.slice(rpcRoot.length);
    if (name === "claude_models_v1") {
      const { data, error } = await deps.rpc("claude_models_v1", {});
      if (error || !isRecord(data) || !isRecord(data.models)) {
        return json({ message: "unavailable" }, 503);
      }
      const tested = asked.route === "assistant_fast"
        ? { assistant_fast: asked.model, assistant_vision: asked.model }
        : { [asked.route]: asked.model };
      return json({ version: 1, models: { ...data.models, ...tested }, prices: {} });
    }
    const { data, error } = await deps.rpc("claude_exam_call_v1", {
      p_answer_id: asked.answerId,
      p_schema: new Headers(init.headers).get("content-profile") ?? "public",
      p_name: name,
      p_args: JSON.parse(String(init.body ?? "{}")),
    });
    if (error || !isRecord(data)) return json({ message: "unavailable" }, 503);
    if (!isRecord(data.error)) return json(data.data ?? null, 200);
    // Los estados con que contesta PostgREST.
    const status = { "42501": 403, "PGRST202": 404, "57014": 500 }[String(data.error.code)] ?? 400;
    return json(data.error, status);
  };
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });
}

/// La corrida de la prueba, en memoria: nadie la ve y no gasta el cupo de la
/// persona. Suma lo que costó cada llamada, también la búsqueda en internet.
class ExamRunStore implements AgentRunStore {
  providerError: string | null = null;
  #costMicrousd = 0;
  #calls = 0;
  #tokens = { input: 0, cached: 0, written: 0, output: 0 };
  #tools: { name: string; status: string; code: string | null }[] = [];

  constructor(readonly question: string) {}

  begin(input: Parameters<AgentRunStore["begin"]>[0]): Promise<AgentRunLease> {
    return Promise.resolve({
      authorityTenantId: input.authority.tenantId,
      actorUserId: input.authority.userId,
      authorityFingerprint: input.authority.authorityFingerprint,
      threadId: crypto.randomUUID(),
      runId: crypto.randomUUID(),
      runStatus: "running",
      runDisposition: "claimed",
      terminalErrorCode: null,
      replayed: false,
      leaseToken: crypto.randomUUID(),
      fenceToken: 1,
      canonicalSummary: null,
      canonicalMessages: [{ role: "user", content: this.question }],
      terminalResponse: null,
      nextProviderAttemptNo: 1,
      nextToolOrdinal: 1,
    });
  }

  heartbeat() {
    return Promise.resolve({ cancelRequested: false });
  }

  recordProviderAttempt(input: Parameters<AgentRunStore["recordProviderAttempt"]>[0]) {
    this.#calls += 1;
    this.#costMicrousd += input.estimatedCostMicrousd;
    this.#add(input.usage);
    this.providerError = input.status === "succeeded" ? null : input.errorCode ?? input.status;
    return Promise.resolve();
  }

  recordToolReceipt(input: Parameters<AgentRunStore["recordToolReceipt"]>[0]) {
    this.#costMicrousd += input.externalAccounting?.costMicrousd ?? 0;
    this.#tools.push({
      name: input.toolName,
      status: input.status,
      code: input.failureCode ?? null,
    });
    return Promise.resolve();
  }

  complete(input: Parameters<AgentRunStore["complete"]>[0]) {
    return Promise.resolve({
      threadId: input.lease.threadId,
      runId: input.lease.runId,
      runStatus: input.status,
      terminalErrorCode: input.status === "succeeded" ? null : input.errorCode ?? "failed",
      response: input.status === "succeeded"
        ? { content: input.content ?? "", cards: input.cards ?? [] }
        : null,
    });
  }

  facts(): Pick<Answered, "tools" | "usage" | "costMicrousd"> {
    return {
      tools: this.#tools,
      usage: { ...this.#tokens, calls: this.#calls },
      costMicrousd: this.#costMicrousd,
    };
  }

  #add(usage: AgentUsage | undefined) {
    if (!usage) return;
    this.#tokens.input += usage.inputTokens;
    this.#tokens.cached += usage.cachedInputTokens ?? 0;
    this.#tokens.written += usage.cacheWriteInputTokens ?? 0;
    this.#tokens.output += usage.outputTokens;
  }
}

// ---------------------------------------------------------------------------
// Lo que no usa datos del taller: ejemplos inventados por la función de verdad
// ---------------------------------------------------------------------------

async function answerSample(
  deps: ExamDependencies,
  createMessage: (params: Json) => Promise<Json>,
  asked: Asked,
): Promise<Answered> {
  if (asked.route === "assistant_research") return await searchTheWeb(deps, asked);
  const spent = { usage: {} as Json, costMicrousd: 0 as number | null, stop: null as unknown };
  // Las funciones arman su propio pedido; aquí sólo se mide y se fija el modelo.
  const ask = async (params: Json): Promise<Json> => {
    const message = await createMessage({ ...params, model: asked.model });
    const tokens = claudeTokenUsage(message.usage);
    spent.usage = { input: claudePromptTokens(tokens), output: tokens.outputTokens, calls: 1 };
    spent.costMicrousd = claudeCostMicrousd(asked.model, tokens);
    spent.stop = message.stop_reason;
    return message;
  };
  let output: unknown;
  let error: string | null = null;
  switch (asked.route) {
    case "search_interpret": {
      const result = await runGlobalSearchInterpret(
        {
          createMessage: ask as unknown as (params: Json) => Promise<InterpretMessage>,
          model: asked.model,
          effort: GLOBAL_SEARCH_INTERPRET_DEFAULT_EFFORT,
          today: chileToday(),
        },
        {
          tenantId: NOBODY,
          query: String(asked.input.consulta ?? ""),
          destinations: sampleDestinations,
        },
        true,
      );
      const read = isRecord(result.body.interpretation) ? result.body.interpretation : null;
      output = { ...read, nothing: read === null };
      error = result.failure;
      break;
    }
    case "today_say": {
      const result = await runTodaySay(
        {
          createMessage: ask as unknown as (params: Json) => Promise<SayMessage>,
          model: asked.model,
          effort: TODAY_SAY_DEFAULT_EFFORT,
          today: String(asked.input.hoy ?? chileToday()),
          find: () => Promise.resolve(null),
        },
        sayExample(String(asked.input.frase ?? "")),
      );
      const items = Array.isArray(result.body.items) ? result.body.items as Json[] : [];
      output = {
        question: result.body.question === true,
        count: items.length,
        rows: items.map((item) => item.key ?? "nueva").join(","),
        people: items.map((item) => sayTeam.find((one) => one.id === item.person)?.name ?? "nadie")
          .join(","),
        days: items.map((item) => item.day ?? "sin día").join(","),
      };
      error = result.failure;
      break;
    }
    case "task_text":
    case "task_read":
      output = await translated(ask, asked);
      break;
    case "transfer_receipt":
      output = await transferReceipt(ask, asked);
      break;
    case "bike_photo_read": {
      const read = await bikePhoto(ask, asked);
      output = read.output;
      error = read.failure;
      break;
    }
    default:
      return failed("sin_prueba");
  }
  return {
    answer: null,
    output,
    usage: spent.usage,
    costMicrousd: spent.costMicrousd,
    error: error ?? claudeStopReasonError(spent.stop),
  };
}

/// Un pedido como los que manda la app a `gemini-proxy`.
async function translated(ask: (params: Json) => Promise<Json>, asked: Asked): Promise<unknown> {
  const document = sampleDocuments[String(asked.input.image ?? "")];
  const schema = document?.schema ?? asked.input.schema;
  const body = {
    model: asked.route === "task_text" ? "gemini-2.5-flash-lite" : "gemini-3.6-flash",
    systemInstruction: { parts: [{ text: document?.ask ?? String(asked.input.system ?? "") }] },
    contents: [{
      role: "user",
      parts: document
        ? [{ inlineData: { mimeType: "image/png", data: document.data } }]
        : [{ text: String(asked.input.text ?? "") }],
    }],
    generationConfig: {
      maxOutputTokens: 1024,
      ...(schema ? { responseMimeType: "application/json", responseSchema: schema } : {}),
    },
  };
  const message = await ask(geminiRequestToClaude(body) as unknown as Json);
  const answer = claudeResponseToGemini(message, { json: wantsJson(body) });
  const [candidate] = answer.candidates as { content: { parts: { text: string }[] } }[];
  const text = candidate.content.parts[0].text;
  if (!schema) return { text };
  try {
    return JSON.parse(text);
  } catch (_) {
    return { text };
  }
}

async function transferReceipt(ask: (params: Json) => Promise<Json>, asked: Asked) {
  const document = sampleDocuments[String(asked.input.image ?? "")];
  const read = await readReceipt({
    tenant_id: NOBODY,
    message_id: NOBODY,
    lease: NOBODY,
    mode: "live",
    subject: "Transferencia del pedido",
    body_text: String(asked.input.text ?? "Adjunto el comprobante de la transferencia."),
    attachments: document
      ? [{
        attachment_id: "1",
        part_id: "1",
        filename: "comprobante.png",
        mime_type: "image/png",
        size: document.data.length,
        inline: false,
      }]
      : [],
    recheck: false,
    eligible: true,
  }, {
    download: () => Promise.resolve({ mime_type: "image/png", data_base64: document?.data ?? "" }),
    read: ask,
    usage: () => Promise.resolve(),
  });
  // La función no devuelve nada cuando no hay una transferencia hecha.
  return { completed: false, ...read };
}

/// Lo que se anota al mirar la foto, sin buscar la ficha en internet: ahí es
/// donde un dato inventado hace buscar la ficha de otra bici.
async function bikePhoto(ask: (params: Json) => Promise<Json>, asked: Asked) {
  const bytes = decodeBase64(sampleBikePhotos[String(asked.input.image ?? "")] ?? "");
  const { reading, failure } = await readBikePhotos({ ask }, {
    stage: "see",
    photos: [{ name: "full", bytes }],
    facts: {},
    seen: null,
  });
  const facts = Object.entries(reading?.facts ?? {});
  return {
    output: reading && {
      clear: reading.clear,
      facts: Object.fromEntries(facts.map(([field, fact]) => [field, fact.value])),
      probable: facts.filter(([, fact]) => fact.confidence === "low").map(([field]) => field),
    },
    failure,
  };
}

async function searchTheWeb(deps: ExamDependencies, asked: Asked): Promise<Answered> {
  const client: AgentPublicResearchClient = createClaudeWebSearchPublicResearchClient({
    apiKey: deps.getEnv("ANTHROPIC_API_KEY") ?? "",
    model: asked.model,
    fetchImpl: deps.fetchImpl,
  });
  try {
    const found = await client.research(
      createPublicResearchRequest(String(asked.input.task ?? "")),
      AbortSignal.timeout(ANSWER_BUDGET_MS),
    );
    return {
      answer: null,
      output: { has_sources: found.sources.length > 0, sources: found.sources },
      usage: { input: found.accounting.inputTokens, output: found.accounting.outputTokens },
      costMicrousd: found.accounting.costMicrousd,
      error: null,
    };
  } catch (error) {
    return error instanceof PublicResearchError
      ? { ...failed("busqueda_fallida"), costMicrousd: error.accounting?.costMicrousd ?? 0 }
      : failed(claudeCallError(error));
  }
}

function isRecord(value: unknown): value is Json {
  return Boolean(value) && typeof value === "object" && !Array.isArray(value);
}
