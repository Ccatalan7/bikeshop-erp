import { isJsonObject, type JsonObject } from "../contracts.ts";
import { ProviderError } from "./provider.ts";

/// Tope de bytes de una respuesta por partes. Cada trocito de texto viaja con
/// su propio marco (`event:`/`data:`), así que la misma respuesta pesa varias
/// veces lo que pesaría entera; el tope del cuerpo entero es 2 MB.
const DEFAULT_MAX_STREAM_BYTES = 8 * 1024 * 1024;

/// Lee la respuesta por partes de la API de mensajes de Anthropic
/// (`stream: true`) y devuelve **el mismo mensaje que la API habría devuelto
/// entero**, para que lo valide el mismo normalizador de siempre.
///
/// Mientras tanto entrega cada trozo de texto a `onTextDelta`. Ese aviso es
/// sólo para mostrar: el turno que cuenta —el que se guarda, se cobra y se
/// repite en la conversación— es el que sale de aquí al final (2026-12-05).
export async function readAnthropicMessageStream(
  response: Response,
  signal: AbortSignal,
  onTextDelta: (delta: string) => void,
  maxBytes = DEFAULT_MAX_STREAM_BYTES,
): Promise<Record<string, unknown>> {
  const reader = response.body?.getReader();
  if (!reader) throw invalidStream();
  const abortReader = () => {
    void reader.cancel("provider_timeout").catch(() => {});
  };
  signal.addEventListener("abort", abortReader, { once: true });
  const decoder = new TextDecoder("utf-8", { fatal: true });
  const assembler = new AnthropicStreamAssembler(onTextDelta);
  let buffer = "";
  let totalBytes = 0;
  try {
    while (!assembler.finished) {
      if (signal.aborted) throw new ProviderError("provider_unavailable", 503, false);
      const { done, value } = await reader.read();
      if (done) break;
      totalBytes += value.byteLength;
      if (totalBytes > maxBytes) {
        await reader.cancel("provider_response_too_large").catch(() => {});
        throw invalidStream();
      }
      buffer = drainEvents(buffer + decoder.decode(value, { stream: true }), assembler);
    }
    if (assembler.finished) {
      // Lo que venga después de `message_stop` no se espera.
      await reader.cancel("message_complete").catch(() => {});
    } else {
      drainEvents(`${buffer}${decoder.decode()}\n\n`, assembler);
    }
  } catch (error) {
    if (error instanceof ProviderError) throw error;
    throw new ProviderError(
      signal.aborted ? "provider_unavailable" : "provider_invalid_response",
      signal.aborted ? 503 : 502,
      false,
    );
  } finally {
    signal.removeEventListener("abort", abortReader);
    try {
      reader.releaseLock();
    } catch (_) {
      // Ya liberado por cancel().
    }
  }
  return assembler.message();
}

/// Separa los eventos completos (terminados en una línea en blanco) y
/// devuelve lo que quedó a medias para el próximo trozo.
function drainEvents(buffer: string, assembler: AnthropicStreamAssembler): string {
  const normalized = buffer.replaceAll("\r\n", "\n");
  let start = 0;
  while (true) {
    const end = normalized.indexOf("\n\n", start);
    if (end < 0) break;
    const event = parseEventBlock(normalized.slice(start, end));
    start = end + 2;
    if (event) assembler.accept(event);
    if (assembler.finished) return "";
  }
  return normalized.slice(start);
}

function parseEventBlock(block: string): Record<string, unknown> | undefined {
  const data: string[] = [];
  for (const line of block.split("\n")) {
    if (!line || line.startsWith(":")) continue;
    if (line.startsWith("data:")) {
      data.push(line.slice(5).replace(/^ /, ""));
    }
    // `event:` repite el `type` del JSON; `id:` y `retry:` no se usan.
  }
  if (!data.length) return undefined;
  let value: unknown;
  try {
    value = JSON.parse(data.join("\n"));
  } catch (_) {
    throw invalidStream();
  }
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw invalidStream();
  }
  return value as Record<string, unknown>;
}

/// Arma el mensaje a partir de los eventos, igual que lo hace el SDK oficial:
/// cada bloque empieza con `content_block_start`, crece con sus deltas y se
/// cierra con `content_block_stop`; el uso se va reemplazando con los totales
/// acumulados de `message_delta`.
export class AnthropicStreamAssembler {
  #message: Record<string, unknown> | null = null;
  readonly #blocks: JsonObject[] = [];
  readonly #open = new Set<number>();
  readonly #partialJson = new Map<number, string>();
  #stopReason: unknown = null;
  #stopSequence: unknown = null;
  #usage: Record<string, unknown> = {};
  finished = false;

  constructor(private readonly onTextDelta: (delta: string) => void) {}

  accept(event: Record<string, unknown>): void {
    switch (event.type) {
      case "message_start":
        return this.#start(event.message);
      case "content_block_start":
        return this.#startBlock(event.index, event.content_block);
      case "content_block_delta":
        return this.#delta(event.index, event.delta);
      case "content_block_stop":
        return this.#stopBlock(event.index);
      case "message_delta":
        return this.#messageDelta(event);
      case "message_stop":
        if (!this.#message || this.#open.size) throw invalidStream();
        this.finished = true;
        return;
      case "error":
        throw streamError(event.error);
      default:
        // `ping` y cualquier evento nuevo que la API agregue: la guía de la
        // API pide ignorar los que no se conocen.
        return;
    }
  }

  message(): Record<string, unknown> {
    if (!this.#message || !this.finished || this.#open.size) {
      throw invalidStream();
    }
    return {
      ...this.#message,
      content: this.#blocks,
      stop_reason: this.#stopReason,
      stop_sequence: this.#stopSequence,
      usage: this.#usage,
    };
  }

  #start(message: unknown): void {
    if (this.#message || !isJsonObject(message) || !Array.isArray(message.content)) {
      throw invalidStream();
    }
    this.#message = { ...message };
    for (const block of message.content) {
      if (!isJsonObject(block)) throw invalidStream();
      this.#blocks.push(structuredClone(block));
    }
    if (isJsonObject(message.usage)) this.#usage = { ...message.usage };
    if (message.stop_reason !== undefined) this.#stopReason = message.stop_reason;
    if (message.stop_sequence !== undefined) this.#stopSequence = message.stop_sequence;
  }

  #startBlock(index: unknown, block: unknown): void {
    if (
      !this.#message || index !== this.#blocks.length || !isJsonObject(block) ||
      typeof block.type !== "string"
    ) {
      throw invalidStream();
    }
    const copy = structuredClone(block);
    this.#blocks.push(copy);
    this.#open.add(index);
    if (copy.type === "tool_use") this.#partialJson.set(index, "");
    if (copy.type === "text" && typeof copy.text === "string" && copy.text) {
      this.#emit(copy.text);
    }
  }

  #delta(index: unknown, delta: unknown): void {
    if (typeof index !== "number" || !this.#open.has(index) || !isJsonObject(delta)) {
      throw invalidStream();
    }
    const block = this.#blocks[index];
    switch (delta.type) {
      case "text_delta":
        if (block.type !== "text" || typeof delta.text !== "string") throw invalidStream();
        block.text = `${typeof block.text === "string" ? block.text : ""}${delta.text}`;
        this.#emit(delta.text);
        return;
      case "input_json_delta": {
        const partial = this.#partialJson.get(index);
        if (partial === undefined || typeof delta.partial_json !== "string") {
          throw invalidStream();
        }
        this.#partialJson.set(index, partial + delta.partial_json);
        return;
      }
      case "thinking_delta":
        if (block.type !== "thinking" || typeof delta.thinking !== "string") {
          throw invalidStream();
        }
        block.thinking = `${
          typeof block.thinking === "string" ? block.thinking : ""
        }${delta.thinking}`;
        return;
      case "signature_delta":
        if (block.type !== "thinking" || typeof delta.signature !== "string") {
          throw invalidStream();
        }
        block.signature = `${
          typeof block.signature === "string" ? block.signature : ""
        }${delta.signature}`;
        return;
      case "citations_delta":
        if (block.type !== "text" || !isJsonObject(delta.citation)) throw invalidStream();
        block.citations = [
          ...(Array.isArray(block.citations) ? block.citations : []),
          delta.citation,
        ];
        return;
      default:
        // Un delta desconocido cambiaría un bloque que después se repite en
        // la conversación: mejor fallar que guardar uno a medias.
        throw invalidStream();
    }
  }

  #stopBlock(index: unknown): void {
    if (typeof index !== "number" || !this.#open.has(index)) throw invalidStream();
    this.#open.delete(index);
    const partial = this.#partialJson.get(index);
    if (partial === undefined) return;
    this.#partialJson.delete(index);
    // Una llamada sin argumentos no manda deltas y conserva el `{}` inicial.
    if (!partial.length) return;
    let input: unknown;
    try {
      input = JSON.parse(partial);
    } catch (_) {
      throw invalidStream();
    }
    this.#blocks[index].input = input as JsonObject;
  }

  #messageDelta(event: Record<string, unknown>): void {
    if (!this.#message) throw invalidStream();
    const delta = event.delta;
    if (isJsonObject(delta)) {
      if (delta.stop_reason !== undefined) this.#stopReason = delta.stop_reason;
      if (delta.stop_sequence !== undefined) this.#stopSequence = delta.stop_sequence;
    }
    // Los totales de `message_delta` son acumulados: reemplazan, no suman.
    if (isJsonObject(event.usage)) {
      for (const [key, value] of Object.entries(event.usage)) {
        if (value !== null && value !== undefined) this.#usage[key] = value;
      }
    }
  }

  #emit(text: string): void {
    try {
      this.onTextDelta(text);
    } catch (_) {
      // Mostrar el avance nunca puede romper la respuesta.
    }
  }
}

/// Un error a mitad de la respuesta llega como evento, no como estado HTTP.
/// Se trata igual que el mismo error con la respuesta entera: saturación y
/// fallas internas se reintentan una vez; lo demás no.
function streamError(error: unknown): ProviderError {
  const type = isJsonObject(error) && typeof error.type === "string" ? error.type : "";
  switch (type) {
    case "overloaded_error":
      return new ProviderError("provider_unavailable", 529, true);
    case "api_error":
      return new ProviderError("provider_unavailable", 500, true);
    case "rate_limit_error":
      return new ProviderError("provider_unavailable", 429, true);
    default:
      return new ProviderError(
        "provider_rejected",
        400,
        false,
        /^[a-z_]{1,40}$/.test(type) ? type : undefined,
      );
  }
}

function invalidStream(): ProviderError {
  return new ProviderError("provider_invalid_response", 502, false);
}
