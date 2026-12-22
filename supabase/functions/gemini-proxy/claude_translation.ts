/// Traduce un pedido `generate-content` de `gemini-proxy` a la API de
/// mensajes de Claude, y la respuesta de Claude de vuelta a la forma de
/// Gemini que la app ya sabe leer.
///
/// **Por qué existe (2026-12-04).** El dueño pidió pasar a Claude todo lo que
/// usa Gemini. Los llamadores de `gemini-proxy` están en apps ya instaladas:
/// si el servidor traduce detrás del mismo contrato, quedan migradas sin
/// publicar nada. Esto es sólo la traducción, sin red: quién la usa y cuándo
/// lo decide `index.ts`.
///
/// Lo que no sabe traducir lanza [UnsupportedGeminiRequest]: el llamador
/// decide si ese pedido sigue yendo a Gemini.

export class UnsupportedGeminiRequest extends Error {
  constructor(readonly reason: string) {
    super(`gemini request not translatable: ${reason}`);
    this.name = "UnsupportedGeminiRequest";
  }
}

type Json = Record<string, unknown>;

/// Quién atiende lo que pide la app con un nombre de Gemini: los `lite` son
/// texto simple; el resto incluye visión y salida JSON. Con qué modelo de Claude
/// contesta cada uno lo dice la base (`claude_models.ts`).
export type TaskRoute = "task_text" | "task_read";

export function claudeRouteFor(geminiModel: string): TaskRoute {
  return geminiModel === "gemini-2.5-flash-lite" ? "task_text" : "task_read";
}

/// Cuánto piensa. Se dice siempre: el que viene por omisión cambió de Sonnet 5.5
/// («high») a 5.6 («medium»), y un modelo nuevo no debe cambiar esto solo.
const effortByRoute: Readonly<Record<TaskRoute, "medium" | "high">> = {
  task_text: "medium",
  task_read: "high",
};

const imageTypes = new Set([
  "image/jpeg",
  "image/png",
  "image/gif",
  "image/webp",
]);

/// El margen que se suma al tope de salida que pidió la app: en estos
/// modelos el pensamiento va encendido y gasta del mismo tope.
const thinkingHeadroomTokens = 4096;
const defaultOutputTokens = 4096;
// Tope total: sobre unos 21.000 el SDK exige transmitir la respuesta, y esta
// función responde de una vez.
const maxOutputTokens = 16000;

/// El pedido entero salvo el modelo, que lo pone quien llama.
export interface ClaudeMessagesRequest {
  max_tokens: number;
  system?: string;
  output_config: { effort: "medium" | "high" };
  messages: { role: "user" | "assistant"; content: Json[] }[];
}

export function geminiRequestToClaude(body: Json): ClaudeMessagesRequest {
  if (Array.isArray(body.tools) && body.tools.length > 0) {
    throw new UnsupportedGeminiRequest("tools");
  }
  const contents = Array.isArray(body.contents) ? body.contents : [];
  if (contents.length === 0) {
    throw new UnsupportedGeminiRequest("empty_contents");
  }

  const messages: ClaudeMessagesRequest["messages"] = [];
  for (const entry of contents) {
    if (!isRecord(entry)) throw new UnsupportedGeminiRequest("content_shape");
    const role = entry.role === "model" ? "assistant" : "user";
    const parts = Array.isArray(entry.parts) ? entry.parts : [];
    const content = parts.map(partToBlock);
    if (content.length === 0) throw new UnsupportedGeminiRequest("empty_parts");
    const last = messages[messages.length - 1];
    // Claude exige turnos alternados: dos seguidos del mismo rol se juntan.
    if (last && last.role === role) last.content.push(...content);
    else messages.push({ role, content });
  }
  if (messages[0].role !== "user") {
    throw new UnsupportedGeminiRequest("first_turn_not_user");
  }

  const config = isRecord(body.generationConfig) ? body.generationConfig : {};
  const requested = Number(config.maxOutputTokens);
  const outputTokens = Number.isFinite(requested) && requested > 0
    ? Math.floor(requested)
    : defaultOutputTokens;

  const system = [systemText(body.systemInstruction), jsonInstruction(config)]
    .filter((text) => text.length > 0)
    .join("\n\n");

  return {
    max_tokens: Math.min(
      maxOutputTokens,
      outputTokens + thinkingHeadroomTokens,
    ),
    ...(system ? { system } : {}),
    output_config: { effort: effortByRoute[claudeRouteFor(String(body.model ?? ""))] },
    messages,
  };
}

function partToBlock(part: unknown): Json {
  if (!isRecord(part)) throw new UnsupportedGeminiRequest("part_shape");
  if (typeof part.text === "string") return { type: "text", text: part.text };
  const inline = isRecord(part.inlineData)
    ? part.inlineData
    : isRecord(part.inline_data)
    ? part.inline_data
    : undefined;
  if (inline) {
    const mediaType = String(inline.mimeType ?? inline.mime_type ?? "")
      .toLowerCase();
    const data = inline.data;
    if (typeof data !== "string" || !data) {
      throw new UnsupportedGeminiRequest("inline_data");
    }
    if (imageTypes.has(mediaType)) {
      return {
        type: "image",
        source: { type: "base64", media_type: mediaType, data },
      };
    }
    if (mediaType === "application/pdf") {
      return {
        type: "document",
        source: { type: "base64", media_type: "application/pdf", data },
      };
    }
    throw new UnsupportedGeminiRequest(`inline_type_${mediaType || "missing"}`);
  }
  throw new UnsupportedGeminiRequest("part_kind");
}

function systemText(value: unknown): string {
  if (!isRecord(value) || !Array.isArray(value.parts)) return "";
  return value.parts
    .map((
      part,
    ) => (isRecord(part) && typeof part.text === "string" ? part.text : ""))
    .filter((text) => text.length > 0)
    .join("\n");
}

/// Gemini recibe `responseMimeType: application/json` (y a veces un
/// `responseSchema` en su notación, con los tipos en mayúsculas). A Claude se
/// le pide lo mismo por instrucción; la app ya interpreta el texto como JSON.
function jsonInstruction(config: Json): string {
  if (String(config.responseMimeType ?? "") !== "application/json") return "";
  const lines = [
    "Respond with one valid JSON value and nothing else: no prose before or after, no Markdown fences.",
  ];
  if (isRecord(config.responseSchema)) {
    lines.push(
      "It must conform to this schema (types are written in upper case):",
      JSON.stringify(config.responseSchema),
    );
  }
  return lines.join("\n");
}

export function wantsJson(body: Json): boolean {
  const config = isRecord(body.generationConfig) ? body.generationConfig : {};
  return String(config.responseMimeType ?? "") === "application/json";
}

/// La respuesta de Claude con la forma de `generateContent` de Gemini.
export function claudeResponseToGemini(
  response: Json,
  options: { json: boolean },
): Json {
  const blocks = Array.isArray(response.content) ? response.content : [];
  let text = blocks
    .map((
      block,
    ) => (isRecord(block) && block.type === "text" &&
        typeof block.text === "string"
      ? block.text
      : "")
    )
    .join("");
  if (options.json) text = stripJsonFences(text);

  const usage = isRecord(response.usage) ? response.usage : {};
  const promptTokens = tokens(usage.input_tokens) +
    tokens(usage.cache_creation_input_tokens) +
    tokens(usage.cache_read_input_tokens);
  const outputTokens = tokens(usage.output_tokens);

  return {
    candidates: [{
      content: { role: "model", parts: [{ text }] },
      finishReason: finishReasonFor(response.stop_reason),
      index: 0,
    }],
    usageMetadata: {
      promptTokenCount: promptTokens,
      candidatesTokenCount: outputTokens,
      totalTokenCount: promptTokens + outputTokens,
    },
    modelVersion: typeof response.model === "string" ? response.model : undefined,
  };
}

function finishReasonFor(stopReason: unknown): string {
  switch (stopReason) {
    case "end_turn":
    case "stop_sequence":
      return "STOP";
    case "max_tokens":
      return "MAX_TOKENS";
    case "refusal":
      return "SAFETY";
    default:
      return "OTHER";
  }
}

/// Quita un cerco ```json … ``` si el modelo lo puso igual.
export function stripJsonFences(text: string): string {
  const trimmed = text.trim();
  const fenced = /^```(?:json)?\s*\n?([\s\S]*?)\n?```$/i.exec(trimmed);
  return fenced ? fenced[1].trim() : trimmed;
}

function tokens(value: unknown): number {
  return typeof value === "number" && Number.isSafeInteger(value) && value >= 0 ? value : 0;
}

function isRecord(value: unknown): value is Json {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}
