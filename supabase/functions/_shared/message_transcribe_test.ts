import { assert, assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  MESSAGE_TRANSCRIBE_MAX_BYTES,
  MESSAGE_TRANSCRIBE_MODEL,
  openAiTranscriber,
  parseMessageTranscriptTicket,
  runMessageTranscribe,
  type TranscribeRequest,
  type TranscribeResult,
  transcriptQuality,
} from "./message_transcribe.ts";
import { agentOpenCheckSystemPrompt } from "./agent_open_check.ts";
import { chatAfterHoursSystemPrompt } from "./chat_after_hours.ts";
import { chatReviewSystemPrompt } from "./chat_review.ts";

const TICKET = { transcriptId: "7a100000-0000-4000-8000-000000000001", token: "b".repeat(64) };
const JOB = {
  attempt: 2,
  bucket: "messaging-attachments",
  path: "tenant/conversation/audio.ogg",
  content_type: "audio/ogg; codecs=opus",
  extension: "ogg",
  size_bytes: 26_000,
  keywords: ["maza", "pata de cambio", 7, "Shimano"],
};

type Call = { fn: string; args: Record<string, unknown> };

function deps(options: {
  redeemed?: unknown;
  redeemError?: unknown;
  bytes?: Uint8Array | null;
  downloadThrows?: boolean;
  heard?: TranscribeResult;
  transcribeThrows?: boolean;
  noKey?: boolean;
} = {}) {
  const calls: Call[] = [];
  const sent: TranscribeRequest[] = [];
  const downloads: string[] = [];
  return {
    calls,
    sent,
    downloads,
    deps: {
      rpc: (fn: string, args: Record<string, unknown>) => {
        calls.push({ fn, args });
        if (fn === "redeem_message_transcript") {
          return Promise.resolve({
            data: "redeemed" in options ? options.redeemed : JOB,
            error: options.redeemError ?? null,
          });
        }
        return Promise.resolve({ data: { ok: true }, error: null });
      },
      download: (bucket: string, path: string) => {
        downloads.push(`${bucket}/${path}`);
        if (options.downloadThrows) return Promise.reject(new Error("storage"));
        return Promise.resolve("bytes" in options ? options.bytes! : new Uint8Array([1, 2, 3]));
      },
      transcribe: options.noKey ? null : (request: TranscribeRequest) => {
        sent.push(request);
        if (options.transcribeThrows) return Promise.reject(new Error("socket"));
        return Promise.resolve(
          options.heard ?? { text: " Hola, la maza suena. ", seconds: 12, meanLogprob: -0.2 },
        );
      },
    },
  };
}

function finished(calls: Call[]) {
  const finish = calls.filter((call) => call.fn === "finish_message_transcript");
  assertEquals(finish.length, 1);
  return finish[0].args;
}

Deno.test("el boleto es un uuid y 64 hexadecimales, nada más", () => {
  assertEquals(
    parseMessageTranscriptTicket({ transcript_id: TICKET.transcriptId, token: TICKET.token }),
    TICKET,
  );
  assertEquals(parseMessageTranscriptTicket({ transcript_id: "x", token: TICKET.token }), null);
  assertEquals(
    parseMessageTranscriptTicket({ transcript_id: TICKET.transcriptId, token: "z".repeat(64) }),
    null,
  );
  assertEquals(parseMessageTranscriptTicket([TICKET.transcriptId, TICKET.token]), null);
  assertEquals(parseMessageTranscriptTicket(null), null);
});

Deno.test("un audio bien oído se guarda con su intento, su duración y el modelo", async () => {
  const run = deps();
  const outcome = await runMessageTranscribe(run.deps, TICKET);
  assertEquals(outcome, { state: "done" });
  assertEquals(run.downloads, ["messaging-attachments/tenant/conversation/audio.ogg"]);
  assertEquals(run.sent.length, 1);
  assertEquals(run.sent[0].filename, "audio.ogg");
  assertEquals(run.sent[0].contentType, "audio/ogg");
  // Sólo las palabras del taller: lo que no es texto no viaja.
  assertEquals(run.sent[0].keywords, ["maza", "pata de cambio", "Shimano"]);
  const args = finished(run.calls);
  assertEquals(args.p_id, TICKET.transcriptId);
  assertEquals(args.p_attempt, 2);
  assertEquals(args.p_text, "Hola, la maza suena.");
  assertEquals(args.p_seconds, 12);
  assertEquals(args.p_quality, "usable");
  assertEquals(args.p_model, MESSAGE_TRANSCRIBE_MODEL);
  assertEquals(args.p_error_code, null);
  assertEquals(args.p_retry, false);
});

Deno.test("un boleto que la base no canjea no baja nada ni le avisa a nadie", async () => {
  for (const options of [{ redeemed: null }, { redeemError: { message: "invalid" } }]) {
    const run = deps(options);
    const outcome = await runMessageTranscribe(run.deps, TICKET);
    assertEquals(outcome, { state: "ignored" });
    assertEquals(run.downloads.length, 0);
    assertEquals(run.sent.length, 0);
    assertEquals(run.calls.filter((call) => call.fn === "finish_message_transcript").length, 0);
  }
});

Deno.test("un formato que OpenAI no lee termina sin bajarlo y sin reintento", async () => {
  const run = deps({ redeemed: { ...JOB, content_type: "audio/aac" } });
  const outcome = await runMessageTranscribe(run.deps, TICKET);
  assertEquals(outcome, { state: "failed", code: "unsupported_format" });
  assertEquals(run.downloads.length, 0);
  assertEquals(finished(run.calls).p_retry, false);
});

Deno.test("mp3 y m4a viajan con su extensión", async () => {
  for (const [type, filename] of [["audio/mpeg", "audio.mp3"], ["audio/mp4", "audio.m4a"]]) {
    const run = deps({ redeemed: { ...JOB, content_type: type } });
    await runMessageTranscribe(run.deps, TICKET);
    assertEquals(run.sent[0].filename, filename);
  }
});

Deno.test("un archivo demasiado grande no se manda, lo diga la base o lo bajado", async () => {
  const declared = deps({ redeemed: { ...JOB, size_bytes: MESSAGE_TRANSCRIBE_MAX_BYTES + 1 } });
  assertEquals(await runMessageTranscribe(declared.deps, TICKET), {
    state: "failed",
    code: "too_large",
  });
  assertEquals(declared.downloads.length, 0);
  const real = deps({ bytes: new Uint8Array(MESSAGE_TRANSCRIBE_MAX_BYTES + 1) });
  assertEquals(await runMessageTranscribe(real.deps, TICKET), {
    state: "failed",
    code: "too_large",
  });
  assertEquals(real.sent.length, 0);
});

Deno.test("sin la llave termina como falta de configuración, sin bajar el audio", async () => {
  const run = deps({ noKey: true });
  assertEquals(await runMessageTranscribe(run.deps, TICKET), {
    state: "failed",
    code: "sin_configuracion",
  });
  assertEquals(run.downloads.length, 0);
  assertEquals(finished(run.calls).p_retry, false);
});

Deno.test("lo que falla por la red se reintenta; lo que el proveedor rechaza, no", async () => {
  const lost = deps({ bytes: null });
  assertEquals(await runMessageTranscribe(lost.deps, TICKET), {
    state: "failed",
    code: "download_failed",
  });
  assertEquals(finished(lost.calls).p_retry, true);

  const broken = deps({ downloadThrows: true });
  assertEquals(await runMessageTranscribe(broken.deps, TICKET), {
    state: "failed",
    code: "download_failed",
  });

  const socket = deps({ transcribeThrows: true });
  assertEquals(await runMessageTranscribe(socket.deps, TICKET), {
    state: "failed",
    code: "network",
  });
  assertEquals(finished(socket.calls).p_retry, true);

  const busy = deps({ heard: { error: "http_429", retry: true } });
  assertEquals(await runMessageTranscribe(busy.deps, TICKET), {
    state: "failed",
    code: "http_429",
  });
  assertEquals(finished(busy.calls).p_retry, true);

  const refused = deps({ heard: { error: "http_400", retry: false } });
  assertEquals(await runMessageTranscribe(refused.deps, TICKET), {
    state: "failed",
    code: "http_400",
  });
  assertEquals(finished(refused.calls).p_retry, false);
});

Deno.test("un audio sin palabras se guarda como ininteligible, no como error", async () => {
  const run = deps({ heard: { text: "   ", seconds: 4, meanLogprob: null } });
  assertEquals(await runMessageTranscribe(run.deps, TICKET), { state: "done" });
  const args = finished(run.calls);
  assertEquals(args.p_text, "");
  assertEquals(args.p_quality, "unintelligible");
});

Deno.test("la calidad sale de la seguridad media del proveedor", () => {
  assertEquals(transcriptQuality("", -0.1), "unintelligible");
  assertEquals(transcriptQuality("hola", -0.3), "usable");
  assertEquals(transcriptQuality("hola", -1.4), "uncertain");
  assertEquals(transcriptQuality("hola", null), "usable");
  assertEquals(transcriptQuality("hola", Number.NaN), "usable");
});

Deno.test("la llamada a OpenAI manda el archivo, el idioma y las palabras, y lee la seguridad", async () => {
  let seen: { url: string; init: RequestInit } | null = null;
  const fetcher = ((url: string, init: RequestInit) => {
    seen = { url, init };
    return Promise.resolve(
      new Response(
        JSON.stringify({
          text: "la pata de cambio",
          logprobs: [{ token: "la", logprob: -0.1 }, { token: " pata", logprob: -0.3 }],
          usage: { type: "duration", seconds: 9 },
        }),
        { status: 200 },
      ),
    );
  }) as unknown as typeof fetch;
  const heard = await openAiTranscriber("k", fetcher)({
    bytes: new Uint8Array([1, 2]),
    filename: "audio.ogg",
    contentType: "audio/ogg",
    keywords: ["pata de cambio"],
  });
  assert(seen);
  const { url, init } = seen as { url: string; init: RequestInit };
  assertEquals(url, "https://api.openai.com/v1/audio/transcriptions");
  assertEquals((init.headers as Record<string, string>).Authorization, "Bearer k");
  const form = init.body as FormData;
  assertEquals(form.get("model"), MESSAGE_TRANSCRIBE_MODEL);
  assertEquals(form.getAll("languages[]"), ["es"]);
  assertEquals(form.getAll("keywords[]"), ["pata de cambio"]);
  assertEquals(form.getAll("include[]"), ["logprobs"]);
  assertEquals((form.get("file") as File).name, "audio.ogg");
  assertEquals(heard.text, "la pata de cambio");
  assertEquals(heard.seconds, 9);
  assertEquals(Math.round((heard.meanLogprob ?? 0) * 100), -20);
});

Deno.test("un 429 o un 5xx de OpenAI se reintenta; un 400 no", async () => {
  for (const [status, retry] of [[429, true], [503, true], [400, false], [401, false]] as const) {
    const fetcher = (() =>
      Promise.resolve(new Response("{}", { status }))) as unknown as typeof fetch;
    const heard = await openAiTranscriber("k", fetcher)({
      bytes: new Uint8Array([1]),
      filename: "audio.ogg",
      contentType: "audio/ogg",
      keywords: [],
    });
    assertEquals(heard, { error: `http_${status}`, retry });
  }
});

Deno.test("los tres que leen el chat saben que la transcripción es automática", async () => {
  const migration = await Deno.readTextFile(
    new URL("../../migrations/20261218187000_what_the_customer_said_in_audio.sql", import.meta.url),
  );
  for (const key of ["transcripcion", "automatica", "calidad"]) {
    assertEquals(migration.includes(`'${key}'`), true, `la base manda ${key}`);
  }
  for (
    const prompt of [chatReviewSystemPrompt, chatAfterHoursSystemPrompt, agentOpenCheckSystemPrompt]
  ) {
    assertEquals(prompt.includes('"transcripcion"'), true);
    assertEquals(prompt.includes("transcrito automáticamente"), true);
  }
  // Quien decide o le contesta al cliente sabe qué no autoriza un audio.
  for (const prompt of [chatReviewSystemPrompt, chatAfterHoursSystemPrompt]) {
    assertEquals(prompt.includes('"calidad"'), true);
    assertEquals(prompt.includes("negación, un monto o una medida"), true);
  }
});
