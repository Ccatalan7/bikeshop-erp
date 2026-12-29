import {
  type AgentFinishReason,
  type AgentMessage,
  type AgentProviderTurn,
  type AgentToolCall,
  type AgentToolDefinition,
  type AgentUsage,
  emptyUsage,
  isJsonObject,
  type JsonObject,
  type JsonValue,
  type LogicalModelRole,
  logicalModelRoles,
  type StrictJsonSchema,
} from "../contracts.ts";
import {
  type AgentModelProvider,
  type AgentProviderObserver,
  CREDIT_EXHAUSTED_REASON,
  ProviderError,
  requiredToolNameFor,
  SPEND_LIMIT_REASON,
} from "./provider.ts";
import { discardProviderBody, readProviderJson } from "./http.ts";
import { readAnthropicMessageStream } from "./anthropic_stream.ts";
import { isClaudeModelId } from "../../claude_models.ts";
import { claudeErrorFactsFromBody, claudeStopFor } from "../../claude_stop.ts";

const DEFAULT_ANTHROPIC_ENDPOINT = "https://api.anthropic.com/v1/messages";
const ANTHROPIC_API_VERSION = "2023-06-01";
const MAX_CONTINUATION_TOKEN_LENGTH = 512 * 1024;
const TOOL_NAME_PATTERN = /^[a-zA-Z0-9_-]{1,64}$/;

export type AnthropicEffort = "low" | "medium" | "high" | "xhigh" | "max";

const defaultEffort: Readonly<Record<LogicalModelRole, AnthropicEffort>> = {
  fast: "low",
  deep: "high",
  vision: "medium",
  light: "medium",
  frontier: "high",
};

export interface AnthropicMessagesProviderConfig {
  apiKey: string;
  fetchImpl?: typeof fetch;
  endpoint?: string;
  /// Qué modelo atiende cada opción: lo dice la base (`claude_models.ts`).
  modelByRole: Readonly<Record<LogicalModelRole, string>>;
  effortByRole?: Readonly<Record<LogicalModelRole, AnthropicEffort>>;
}

interface AnthropicContinuationGroup {
  readonly callIds: readonly string[];
  readonly callNames: readonly string[];
  readonly text: string;
  readonly blocks: readonly JsonObject[];
}

interface AnthropicContinuationState {
  readonly version: 1;
  readonly model: string;
  readonly groups: readonly AnthropicContinuationGroup[];
}

export function createAnthropicMessagesProvider(
  config: AnthropicMessagesProviderConfig,
): AgentModelProvider {
  const apiKey = requireValue(config.apiKey, "Anthropic API key");
  const fetchImpl = config.fetchImpl ?? fetch;
  const endpoint = validateEndpoint(config.endpoint ?? DEFAULT_ANTHROPIC_ENDPOINT);
  const modelByRole = Object.freeze({ ...config.modelByRole });
  const effortByRole = Object.freeze({
    ...(config.effortByRole ?? defaultEffort),
  });
  assertServerModelConfiguration(modelByRole);
  assertServerEffortConfiguration(effortByRole);

  return {
    id: "anthropic",
    modelFor: (role) => modelByRole[role],
    async generate(request, signal, observer) {
      if (signal.aborted) {
        throw new ProviderError("provider_unavailable", 503, false);
      }
      const model = modelByRole[request.modelRole];
      const continuation = decodeAnthropicContinuation(
        request.continuationToken,
        model,
      );
      const hasToolContinuation = request.messages.some((message) =>
        message.role === "assistant" && (message.toolCalls?.length ?? 0) > 0
      );
      if (hasToolContinuation !== (continuation.groups.length > 0)) {
        throw invalidProviderResponse();
      }
      const requiredToolName = requiredToolNameFor(request);
      const tools = anthropicTools(request.tools);
      const toolNames = new Set(request.tools.map((tool) => tool.name));
      const payload = {
        model,
        max_tokens: request.maxOutputTokens,
        // Las instrucciones estables van en un bloque con caché: las
        // herramientas se rinden antes que `system`, así que esa marca cachea
        // las dos cosas juntas. Sin caché cada turno reenviaba unos 22.000
        // tokens: la primera pregunta real costó US$0,16 en tres turnos
        // (2026-12-04).
        //
        // Dura una hora y no los cinco minutos de siempre (2026-12-16): en el
        // taller se pregunta cada tanto, y en 14 días 45 de 161 llamadas
        // volvieron a escribir lo mismo, más de la mitad del gasto. Escribir
        // por una hora cuesta 2× la entrada y por cinco minutos 1,25×; leerlo
        // reinicia el plazo. Las marcas de los pantallazos siguen en cinco
        // minutos: van después, y la API exige la más larga primero.
        //
        // Una herramienta exigida no se pide con `tool_choice: {type:
        // "tool"}` (con el pensamiento encendido la API lo rechaza, y en los
        // modelos 5.5 siempre) ni cambiando este `system`: el runtime la pide
        // con un mensaje que queda en el historial, porque un comienzo de
        // conversación que cambia invalida el razonamiento ya hecho
        // (2026-12-05).
        system: [
          {
            type: "text",
            text: request.systemInstruction,
            cache_control: { type: "ephemeral", ttl: "1h" },
          },
        ],
        messages: anthropicMessages(
          request.messages,
          continuation.groups,
          toolNames,
          // Al cerrar no hay otro paso que lo aproveche.
          request.answerOnly !== true,
        ),
        tools: tools.length > 0 ? tools : undefined,
        // `none` lo aceptan todos los modelos (sólo `any` y `tool` dan 400) y
        // conserva guardadas las herramientas y las instrucciones.
        tool_choice: request.answerOnly && tools.length > 0
          ? { type: "none" }
          : requiredToolName
          ? { type: "auto", disable_parallel_tool_use: true }
          : undefined,
        thinking: { type: "adaptive", display: "omitted" },
        // Desde la primera vuelta hay que decidir qué fuente sirve y cómo contrastarla.
        // El mismo rol en el borrador de compras conserva el esfuerzo habitual.
        output_config: {
          effort: request.modelRole === "fast" && request.canQueryData
            ? "medium"
            : effortByRole[request.modelRole],
        },
        // Por partes sólo cuando alguien mira (2026-12-05): el mensaje que se
        // arma al final es el mismo que la API entrega entero.
        stream: observer ? true : undefined,
      };

      let response: Response;
      try {
        response = await fetchImpl(endpoint, {
          method: "POST",
          headers: {
            "anthropic-version": ANTHROPIC_API_VERSION,
            "Content-Type": "application/json",
            "x-api-key": apiKey,
          },
          body: JSON.stringify(payload),
          signal,
        });
      } catch (_) {
        throw new ProviderError("provider_unavailable", 503, !signal.aborted);
      }

      if (!response.ok) {
        const status = response.status;
        // El cuerpo se lee una sola vez: primero el motivo tipado, después
        // se descarta el resto. Un 429 también se lee: el tope de gasto del
        // nivel de uso llega como 429 y reintentarlo no sirve hasta el día 1.
        const reason = status >= 400 && status < 500 && status !== 408
          ? await anthropicRejectionReason(response)
          : undefined;
        await discardProviderBody(response);
        const stopped = reason === CREDIT_EXHAUSTED_REASON ||
          reason === SPEND_LIMIT_REASON;
        const retryable = !stopped &&
          (status === 408 || status === 429 || status >= 500);
        throw new ProviderError(
          retryable ? "provider_unavailable" : "provider_rejected",
          status,
          retryable,
          retryable ? undefined : reason,
        );
      }

      const body = observer
        ? await readStreamedBody(response, signal, observer)
        : await readProviderJson(response, signal);
      return normalizeAnthropicResponse(body, continuation, model, toolNames);
    },
  };
}

async function readStreamedBody(
  response: Response,
  signal: AbortSignal,
  observer: AgentProviderObserver,
): Promise<Record<string, unknown>> {
  const contentType = response.headers.get("content-type") ?? "";
  if (!contentType.toLowerCase().startsWith("text/event-stream")) {
    await discardProviderBody(response);
    throw invalidProviderResponse();
  }
  return await readAnthropicMessageStream(
    response,
    signal,
    (delta) => observer.onTextDelta(delta),
  );
}

function anthropicTools(tools: readonly AgentToolDefinition[]): JsonObject[] {
  const names = new Set<string>();
  return tools.map((tool) => {
    if (
      !TOOL_NAME_PATTERN.test(tool.name) || names.has(tool.name) ||
      !tool.description.trim() || !isClosedObjectSchema(tool.parameters)
    ) {
      throw invalidProviderResponse();
    }
    names.add(tool.name);
    return {
      name: tool.name,
      description: tool.description,
      input_schema: tool.parameters as unknown as JsonObject,
      // Sin `strict: true`. La validación estricta de la API rechazó el
      // catálogo real del asistente con un 400 en `tools.N.custom`
      // (2026-12-04): sus esquemas cerrados usan más de lo que ese modo
      // admite. Los argumentos ya pasan por las compuertas del servidor antes
      // de ejecutar nada, así que el contrato no depende de ese modo.
    };
  });
}

function isClosedObjectSchema(schema: StrictJsonSchema): boolean {
  if (schema.type !== "object" || schema.additionalProperties !== false) return false;
  const properties = schema.properties ?? {};
  if (
    schema.required?.some((name, index, required) =>
      !Object.hasOwn(properties, name) || required.indexOf(name) !== index
    )
  ) {
    return false;
  }
  return Object.values(properties).every(isClosedNestedSchema);
}

function isClosedNestedSchema(schema: StrictJsonSchema): boolean {
  const types = Array.isArray(schema.type) ? schema.type : [schema.type];
  if (types.includes("object")) {
    if (schema.additionalProperties !== false) return false;
    const properties = schema.properties ?? {};
    if (
      schema.required?.some((name, index, required) =>
        !Object.hasOwn(properties, name) || required.indexOf(name) !== index
      )
    ) {
      return false;
    }
    if (!Object.values(properties).every(isClosedNestedSchema)) return false;
  }
  if (types.includes("array") && (!schema.items || !isClosedNestedSchema(schema.items))) {
    return false;
  }
  return true;
}

function anthropicMessages(
  messages: readonly AgentMessage[],
  continuationGroups: readonly AnthropicContinuationGroup[],
  availableToolNames: ReadonlySet<string>,
  keepsReading: boolean,
): JsonObject[] {
  const output: JsonObject[] = [];
  let continuationIndex = 0;
  let index = 0;
  while (index < messages.length) {
    const message = messages[index];
    if (message.role === "tool") {
      throw invalidProviderResponse();
    }

    if (message.role === "assistant" && (message.toolCalls?.length ?? 0) > 0) {
      const calls = message.toolCalls ?? [];
      if (calls.some((call) => !availableToolNames.has(call.name))) {
        throw invalidProviderResponse();
      }
      const continuation = continuationGroups[continuationIndex++];
      const continuationCalls = continuation?.blocks.filter((block) => block.type === "tool_use") ??
        [];
      if (
        !continuation || continuation.text !== message.text.trim() ||
        !sameStrings(continuation.callIds, calls.map((call) => call.id)) ||
        !sameStrings(continuation.callNames, calls.map((call) => call.name)) ||
        !calls.every((call, callIndex) =>
          sameJsonValue(call.arguments, continuationCalls[callIndex]?.input)
        )
      ) {
        throw invalidProviderResponse();
      }
      output.push({ role: "assistant", content: [...continuation.blocks] });
      const toolResults: JsonObject[] = [];
      for (let callIndex = 0; callIndex < calls.length; callIndex++) {
        const result = messages[++index];
        if (
          !result || result.role !== "tool" ||
          result.toolCallId !== calls[callIndex].id ||
          result.toolName !== calls[callIndex].name
        ) {
          throw invalidProviderResponse();
        }
        toolResults.push({
          type: "tool_result",
          tool_use_id: result.toolCallId,
          content: result.text,
        });
      }
      output.push({ role: "user", content: toolResults });
      index++;
      continue;
    }

    // Cada pantallazo va precedido de su número («Pantallazo 2»): así el
    // modelo los nombra igual que la persona y que el reporte.
    const content: JsonObject[] = [];
    if (message.role === "user") {
      for (const image of message.images ?? []) {
        content.push({ type: "text", text: image.label });
        content.push({
          type: "image",
          source: { type: "base64", media_type: image.mediaType, data: image.data },
        });
      }
    }
    if (message.text) content.push({ type: "text", text: message.text });
    output.push({
      role: message.role === "assistant" ? "assistant" : "user",
      content,
    });
    index++;
  }

  if (continuationIndex !== continuationGroups.length) {
    throw invalidProviderResponse();
  }
  markLastImageForCache(output);
  if (keepsReading) markLastReadingForCache(output);
  if (output.at(-1)?.role === "assistant") {
    // Current server-owned routes do not support assistant prefills.
    throw invalidProviderResponse();
  }
  return output;
}

/// Los pantallazos se reenvían en cada turno de la conversación: el último
/// lleva la marca de caché, así el turno siguiente lee del caché todo lo que
/// va hasta ahí en vez de volver a pagarlo entero.
function markLastImageForCache(messages: JsonObject[]): void {
  for (let index = messages.length - 1; index >= 0; index--) {
    const content = messages[index].content;
    if (messages[index].role !== "user" || !Array.isArray(content)) continue;
    for (let block = content.length - 1; block >= 0; block--) {
      const item = content[block] as JsonObject;
      if (item?.type === "image") {
        content[block] = { ...item, cache_control: { type: "ephemeral" } };
        return;
      }
    }
  }
}

/// Lo que ya leyó en esta respuesta se reenvía en cada paso. Con la marca en la
/// última lectura, el paso siguiente la lee del caché en vez de pagarla entera:
/// medido el 2026-12-29 en 44 pasos reales, 12 % menos por pregunta y cerca de
/// 40 % en las largas. Con las instrucciones y el pantallazo son tres marcas de
/// las cuatro que admite la API.
function markLastReadingForCache(messages: JsonObject[]): void {
  for (let index = messages.length - 1; index >= 0; index--) {
    const content = messages[index].content;
    if (messages[index].role !== "user" || !Array.isArray(content)) continue;
    const last = content.length - 1;
    const item = content[last] as JsonObject | undefined;
    if (item?.type !== "tool_result") continue;
    content[last] = { ...item, cache_control: { type: "ephemeral" } };
    return;
  }
}

function normalizeAnthropicResponse(
  value: unknown,
  continuation: AnthropicContinuationState,
  expectedModel: string,
  availableToolNames: ReadonlySet<string>,
): AgentProviderTurn {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw invalidProviderResponse();
  }
  const body = value as Record<string, unknown>;
  if (
    body.type !== "message" || body.role !== "assistant" ||
    body.model !== expectedModel || !Array.isArray(body.content)
  ) {
    throw invalidProviderResponse();
  }

  const text: string[] = [];
  const toolCalls: AgentToolCall[] = [];
  const continuationBlocks: JsonObject[] = [];
  for (const rawBlock of body.content) {
    if (!isJsonObject(rawBlock)) throw invalidProviderResponse();
    const block = rawBlock as JsonObject;
    assertValidAnthropicBlock(block);
    continuationBlocks.push(block);
    if (block.type === "text") text.push(block.text as string);
    if (block.type === "tool_use") {
      if (!availableToolNames.has(block.name as string)) {
        throw invalidProviderResponse();
      }
      toolCalls.push({
        id: block.id as string,
        name: block.name as string,
        arguments: block.input as JsonObject,
      });
    }
  }

  if (body.stop_reason === "tool_use" && toolCalls.length === 0) {
    throw invalidProviderResponse();
  }
  if (body.stop_reason !== "tool_use" && toolCalls.length > 0) {
    throw invalidProviderResponse();
  }
  const priorCallIds = new Set(
    continuation.groups.flatMap((group) => group.callIds),
  );
  if (
    new Set(toolCalls.map((call) => call.id)).size !== toolCalls.length ||
    toolCalls.some((call) => priorCallIds.has(call.id))
  ) {
    throw invalidProviderResponse();
  }
  const normalizedText = text.join("").trim();
  const nextContinuation: AnthropicContinuationState = {
    version: 1,
    model: expectedModel,
    groups: toolCalls.length > 0
      ? [
        ...continuation.groups,
        {
          callIds: toolCalls.map((call) => call.id),
          callNames: toolCalls.map((call) => call.name),
          text: normalizedText,
          blocks: continuationBlocks,
        },
      ]
      : continuation.groups,
  };
  const continuationToken = toolCalls.length > 0 ? encodeContinuation(nextContinuation) : undefined;

  return {
    text: normalizedText,
    toolCalls,
    usage: parseAnthropicUsage(body.usage),
    finishReason: anthropicFinishReason(body.stop_reason, toolCalls),
    continuationToken,
  };
}

function assertValidAnthropicBlock(block: JsonObject): void {
  switch (block.type) {
    case "text":
      if (typeof block.text !== "string") throw invalidProviderResponse();
      return;
    case "thinking":
      if (
        typeof block.thinking !== "string" ||
        typeof block.signature !== "string" || !block.signature
      ) {
        throw invalidProviderResponse();
      }
      return;
    case "redacted_thinking":
      if (typeof block.data !== "string" || !block.data) {
        throw invalidProviderResponse();
      }
      return;
    case "tool_use":
      if (
        typeof block.id !== "string" || !block.id ||
        typeof block.name !== "string" || !block.name ||
        !isJsonObject(block.input)
      ) {
        throw invalidProviderResponse();
      }
      return;
    default:
      throw invalidProviderResponse();
  }
}

function parseAnthropicUsage(value: unknown): AgentUsage {
  if (!value || typeof value !== "object" || Array.isArray(value)) return emptyUsage();
  const usage = value as Record<string, unknown>;
  const written = safeTokenCount(usage.cache_creation_input_tokens);
  const creation = usage.cache_creation && typeof usage.cache_creation === "object" &&
      !Array.isArray(usage.cache_creation)
    ? usage.cache_creation as Record<string, unknown>
    : {};
  const written1h = Math.min(written, safeTokenCount(creation.ephemeral_1h_input_tokens));
  const inputTokens = safeTokenCount(usage.input_tokens) + written +
    safeTokenCount(usage.cache_read_input_tokens);
  const outputTokens = safeTokenCount(usage.output_tokens);
  return {
    inputTokens,
    outputTokens,
    totalTokens: inputTokens + outputTokens,
    // Lo que la API sirvió desde su caché de prompt: es lo que dice si la
    // marca de caché de `system` está sirviendo.
    cachedInputTokens: safeTokenCount(usage.cache_read_input_tokens),
    // Lo escrito al caché se cobra distinto según cuánto dura: sin esto todo
    // se cobraba como entrada nueva (2026-12-04, `claude_pricing.ts`).
    cacheWriteInputTokens: written,
    cacheWrite1hInputTokens: written1h,
  };
}

function anthropicFinishReason(
  value: unknown,
  calls: readonly AgentToolCall[],
): AgentFinishReason {
  if (calls.length > 0) return "tool_calls";
  switch (value) {
    case "end_turn":
    case "stop_sequence":
      return "stop";
    case "max_tokens":
    case "model_context_window_exceeded":
      return "length";
    case "refusal":
      return "blocked";
    default:
      return "unknown";
  }
}

function encodeContinuation(value: AnthropicContinuationState): string {
  const token = encodeBase64Url(new TextEncoder().encode(JSON.stringify(value)));
  if (token.length > MAX_CONTINUATION_TOKEN_LENGTH) {
    // The caller must never execute calls whose exact thinking/tool stream can
    // no longer be replayed under the decoder's hard limit.
    throw invalidProviderResponse();
  }
  return token;
}

function decodeAnthropicContinuation(
  token: string | undefined,
  expectedModel: string,
): AnthropicContinuationState {
  if (!token) return { version: 1, model: expectedModel, groups: [] };
  if (token.length > MAX_CONTINUATION_TOKEN_LENGTH) {
    throw invalidProviderResponse();
  }
  try {
    const decoded = new TextDecoder("utf-8", { fatal: true }).decode(decodeBase64Url(token));
    const value = JSON.parse(decoded);
    if (!isAnthropicContinuationState(value, expectedModel)) throw new Error();
    return value;
  } catch (_) {
    throw invalidProviderResponse();
  }
}

function isAnthropicContinuationState(
  value: unknown,
  expectedModel: string,
): value is AnthropicContinuationState {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const state = value as Record<string, unknown>;
  if (state.version !== 1 || state.model !== expectedModel || !Array.isArray(state.groups)) {
    return false;
  }
  const seenCallIds = new Set<string>();
  return state.groups.every((rawGroup) => {
    if (!rawGroup || typeof rawGroup !== "object" || Array.isArray(rawGroup)) return false;
    const group = rawGroup as Record<string, unknown>;
    if (
      !Array.isArray(group.callIds) || group.callIds.length === 0 ||
      !group.callIds.every((id) => typeof id === "string" && id.length > 0) ||
      new Set(group.callIds).size !== group.callIds.length ||
      group.callIds.some((id) => seenCallIds.has(id as string)) ||
      !Array.isArray(group.callNames) ||
      !group.callNames.every((name) => typeof name === "string" && name.length > 0) ||
      group.callNames.length !== group.callIds.length || typeof group.text !== "string" ||
      !Array.isArray(group.blocks) || group.blocks.length === 0 ||
      !group.blocks.every(isJsonObject)
    ) {
      return false;
    }
    const blocks = group.blocks as JsonObject[];
    try {
      blocks.forEach(assertValidAnthropicBlock);
    } catch (_) {
      return false;
    }
    const calls = blocks.flatMap((block) =>
      block.type === "tool_use" ? [{ id: block.id as string, name: block.name as string }] : []
    );
    const text = blocks
      .filter((block) => block.type === "text")
      .map((block) => block.text as string)
      .join("")
      .trim();
    const valid = text === group.text &&
      sameStrings(calls.map((call) => call.id), group.callIds as string[]) &&
      sameStrings(calls.map((call) => call.name), group.callNames as string[]);
    if (valid) {
      for (const callId of group.callIds as string[]) seenCallIds.add(callId);
    }
    return valid;
  });
}

/// El motivo tipado de un rechazo de Anthropic, y nada más.
///
/// El 2026-12-04 las tres primeras consultas reales del asistente a Claude
/// volvieron 400 y el ledger sólo decía `provider_rejected_400`: sin saldo y
/// un campo inválido eran el mismo hecho. Se rescata el `error.type` (dominio
/// cerrado) y, de un pedido inválido, sólo **qué campo** objetó la API o si
/// fue el saldo. El texto libre se sigue descartando: puede llevar eco del
/// prompt.
async function anthropicRejectionReason(
  response: Response,
): Promise<string | undefined> {
  try {
    const facts = claudeErrorFactsFromBody(response.status, await response.text());
    // Sin crédito o con el tope del mes alcanzado (2026-12-05): el motivo es
    // el mismo venga del 400, del 402 o del 429 del tope del nivel.
    const stop = claudeStopFor(facts);
    if (stop === "credit_exhausted") return CREDIT_EXHAUSTED_REASON;
    if (stop === "spend_limit_reached") return SPEND_LIMIT_REASON;
    const type = facts.type;
    if (typeof type !== "string" || !/^[a-z_]{1,40}$/.test(type)) {
      return undefined;
    }
    // En minúsculas: el ledger exige `^[a-z][a-z0-9_]{0,63}$` para el código.
    const message = facts.message ?? "";
    const field = /^([A-Za-z0-9_.\[\]]{1,60}):/.exec(message)?.[1];
    const reason = field ? field.replace(/[^A-Za-z]+/g, "_") : type;
    return reason.toLowerCase().replace(/^_+|_+$/g, "").slice(0, 40) || undefined;
  } catch (_) {
    return undefined;
  }
}

function assertServerModelConfiguration(
  models: Readonly<Record<LogicalModelRole, string>>,
): void {
  for (const role of logicalModelRoles) {
    if (!isClaudeModelId(models[role])) {
      throw new Error("Anthropic model route is not a Claude model");
    }
  }
}

function assertServerEffortConfiguration(
  efforts: Readonly<Record<LogicalModelRole, AnthropicEffort>>,
): void {
  const allowed = new Set<AnthropicEffort>(["low", "medium", "high", "xhigh", "max"]);
  for (const role of logicalModelRoles) {
    if (!allowed.has(efforts[role])) {
      throw new Error("Anthropic effort route is outside the server allowlist");
    }
  }
}

function validateEndpoint(value: string): string {
  const url = new URL(value);
  if (url.protocol !== "https:" || url.username || url.password || url.hash) {
    throw new Error("Anthropic endpoint must use credential-free HTTPS");
  }
  return url.toString();
}

function requireValue(value: string, label: string): string {
  if (!value.trim()) throw new Error(`${label} is not configured`);
  return value.trim();
}

function safeTokenCount(value: unknown): number {
  return typeof value === "number" && Number.isSafeInteger(value) && value >= 0 ? value : 0;
}

function sameStrings(left: readonly string[], right: readonly string[]): boolean {
  return left.length === right.length && left.every((value, index) => value === right[index]);
}

function sameJsonValue(left: JsonValue, right: JsonValue | undefined): boolean {
  if (left === null || right === null || typeof left !== "object" || typeof right !== "object") {
    return left === right;
  }
  if (Array.isArray(left) || Array.isArray(right)) {
    return Array.isArray(left) && Array.isArray(right) && left.length === right.length &&
      left.every((value, index) => sameJsonValue(value, right[index]));
  }
  const leftKeys = Object.keys(left).sort();
  const rightKeys = Object.keys(right).sort();
  return sameStrings(leftKeys, rightKeys) &&
    leftKeys.every((key) => sameJsonValue(left[key], right[key]));
}

function invalidProviderResponse(): ProviderError {
  return new ProviderError("provider_invalid_response", 502, false);
}

function encodeBase64Url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}

function decodeBase64Url(value: string): Uint8Array {
  const normalized = value.replaceAll("-", "+").replaceAll("_", "/");
  const padded = normalized + "=".repeat((4 - normalized.length % 4) % 4);
  const binary = atob(padded);
  return Uint8Array.from(binary, (character) => character.charCodeAt(0));
}
