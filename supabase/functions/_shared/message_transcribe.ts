// Lo que el cliente dijo en un audio (20261218187000).
//
// La base pide la transcripción cuando el audio de un cliente queda guardado, con un
// boleto de un solo uso (`dispatch_message_transcripts`). Esta pieza canjea el boleto,
// baja el archivo, se lo manda a OpenAI `gpt-transcribe` y le entrega el texto a
// `finish_message_transcript`, que decide si reintentar.
//
// Al proveedor va sólo el archivo y las palabras del taller: ni el nombre del cliente
// ni la conversación. El texto, el audio y los enlaces nunca se escriben en un
// registro.

export const MESSAGE_TRANSCRIBE_MODEL = "gpt-transcribe";
/// Lo que se manda como máximo: más largo lo revisa una persona.
export const MESSAGE_TRANSCRIBE_MAX_BYTES = 10 * 1024 * 1024;

const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const TOKEN_PATTERN = /^[0-9a-f]{64}$/;

/// Lo que OpenAI lee, por formato guardado.
const EXTENSION_BY_TYPE: Record<string, string> = {
  "audio/ogg": "ogg",
  "audio/mpeg": "mp3",
  "audio/mp4": "m4a",
};

export interface MessageTranscriptTicket {
  transcriptId: string;
  token: string;
}

export function parseMessageTranscriptTicket(payload: unknown): MessageTranscriptTicket | null {
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) return null;
  const record = payload as Record<string, unknown>;
  const transcriptId = record.transcript_id;
  const token = record.token;
  if (typeof transcriptId !== "string" || !UUID_PATTERN.test(transcriptId)) return null;
  if (typeof token !== "string" || !TOKEN_PATTERN.test(token)) return null;
  return { transcriptId, token };
}

type RpcCall = (
  fn: string,
  args: Record<string, unknown>,
) => PromiseLike<{ data: unknown; error: unknown }>;

export interface TranscribeRequest {
  bytes: Uint8Array;
  filename: string;
  contentType: string;
  keywords: string[];
}

/// Lo que contesta el proveedor, o por qué no.
export interface TranscribeResult {
  text?: string;
  seconds?: number | null;
  meanLogprob?: number | null;
  error?: string;
  retry?: boolean;
}

export interface MessageTranscribeDependencies {
  rpc: RpcCall;
  download: (bucket: string, path: string) => Promise<Uint8Array | null>;
  /// `null` cuando falta la llave de OpenAI.
  transcribe: ((request: TranscribeRequest) => Promise<TranscribeResult>) | null;
}

export interface MessageTranscribeOutcome {
  state: "ignored" | "done" | "failed";
  code?: string;
}

/// Una transcripción con poca seguridad se marca: lo que dice puede estar mal en una
/// negación, un monto o una medida.
export function transcriptQuality(text: string, meanLogprob: number | null | undefined): string {
  if (!text.trim()) return "unintelligible";
  if (typeof meanLogprob === "number" && Number.isFinite(meanLogprob) && meanLogprob < -1) {
    return "uncertain";
  }
  return "usable";
}

export async function runMessageTranscribe(
  deps: MessageTranscribeDependencies,
  ticket: MessageTranscriptTicket,
): Promise<MessageTranscribeOutcome> {
  const redeemed = await deps.rpc("redeem_message_transcript", {
    p_id: ticket.transcriptId,
    p_token: ticket.token,
  });
  if (redeemed.error || !redeemed.data || typeof redeemed.data !== "object") {
    return { state: "ignored" };
  }
  const job = redeemed.data as Record<string, unknown>;
  const attempt = typeof job.attempt === "number" ? job.attempt : null;

  const finish = async (
    result: { text: string; seconds: number | null; quality: string } | null,
    code: string | null,
    retry = false,
  ): Promise<MessageTranscribeOutcome> => {
    await deps.rpc("finish_message_transcript", {
      p_id: ticket.transcriptId,
      p_attempt: attempt,
      p_text: result?.text ?? null,
      p_seconds: result?.seconds ?? null,
      p_quality: result?.quality ?? null,
      p_model: MESSAGE_TRANSCRIBE_MODEL,
      p_error_code: code,
      p_retry: retry,
    });
    return code ? { state: "failed", code } : { state: "done" };
  };

  const contentType = typeof job.content_type === "string" ? job.content_type.toLowerCase() : "";
  const extension = EXTENSION_BY_TYPE[contentType.split(";")[0].trim()];
  if (!extension) return await finish(null, "unsupported_format");
  const size = typeof job.size_bytes === "number" ? job.size_bytes : null;
  if (size !== null && size > MESSAGE_TRANSCRIBE_MAX_BYTES) return await finish(null, "too_large");
  if (!deps.transcribe) return await finish(null, "sin_configuracion");
  if (typeof job.bucket !== "string" || typeof job.path !== "string") {
    return await finish(null, "attachment_missing");
  }

  let bytes: Uint8Array | null = null;
  try {
    bytes = await deps.download(job.bucket, job.path);
  } catch (_) {
    bytes = null;
  }
  if (!bytes) return await finish(null, "download_failed", true);
  if (bytes.byteLength > MESSAGE_TRANSCRIBE_MAX_BYTES) return await finish(null, "too_large");

  const keywords = Array.isArray(job.keywords)
    ? job.keywords.filter((word): word is string => typeof word === "string").slice(0, 60)
    : [];
  let heard: TranscribeResult;
  try {
    heard = await deps.transcribe({
      bytes,
      filename: `audio.${extension}`,
      contentType: contentType.split(";")[0].trim(),
      keywords,
    });
  } catch (_) {
    return await finish(null, "network", true);
  }
  if (heard.error) return await finish(null, heard.error, heard.retry === true);
  const text = (heard.text ?? "").trim();
  return await finish(
    { text, seconds: heard.seconds ?? null, quality: transcriptQuality(text, heard.meanLogprob) },
    null,
  );
}

/// La llamada a OpenAI, separada para poder probar lo demás sin red.
export function openAiTranscriber(apiKey: string, fetcher: typeof fetch = fetch) {
  return async (request: TranscribeRequest): Promise<TranscribeResult> => {
    const form = new FormData();
    form.append("model", MESSAGE_TRANSCRIBE_MODEL);
    form.append(
      "file",
      new Blob([new Uint8Array(request.bytes)], { type: request.contentType }),
      request.filename,
    );
    form.append("languages[]", "es");
    for (const word of request.keywords) form.append("keywords[]", word);
    form.append("response_format", "json");
    form.append("include[]", "logprobs");
    const response = await fetcher("https://api.openai.com/v1/audio/transcriptions", {
      method: "POST",
      headers: { Authorization: `Bearer ${apiKey}` },
      body: form,
      signal: AbortSignal.timeout(90_000),
    });
    if (!response.ok) {
      const retry = response.status === 429 || response.status >= 500;
      return { error: `http_${response.status}`, retry };
    }
    const body = await response.json() as Record<string, unknown>;
    const usage = body.usage && typeof body.usage === "object"
      ? body.usage as Record<string, unknown>
      : {};
    const logprobs = Array.isArray(body.logprobs) ? body.logprobs : [];
    const values = logprobs
      .map((entry) =>
        entry && typeof entry === "object" ? (entry as Record<string, unknown>).logprob : null
      )
      .filter((value): value is number => typeof value === "number" && Number.isFinite(value));
    return {
      text: typeof body.text === "string" ? body.text : "",
      seconds: typeof usage.seconds === "number" ? usage.seconds : null,
      meanLogprob: values.length
        ? values.reduce((sum, value) => sum + value, 0) / values.length
        : null,
    };
  };
}
