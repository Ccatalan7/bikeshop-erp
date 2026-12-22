import type { AgentMessage, AgentProviderRequest, AgentToolDefinition } from "../contracts.ts";
import { createAnthropicMessagesProvider } from "./anthropic.ts";
import { readAnthropicMessageStream } from "./anthropic_stream.ts";
import { ProviderError } from "./provider.ts";

const modelByRole = {
  fast: "claude-sonnet-5",
  deep: "claude-opus-5",
  vision: "claude-sonnet-5",
  light: "claude-haiku-5-5",
  frontier: "claude-fable-5-2",
} as const;

function assert(condition: unknown, message: string): asserts condition {
  if (!condition) throw new Error(message);
}

function assertEquals(actual: unknown, expected: unknown, message: string): void {
  const actualJson = JSON.stringify(actual);
  const expectedJson = JSON.stringify(expected);
  if (actualJson !== expectedJson) {
    throw new Error(`${message}: expected ${expectedJson}, received ${actualJson}`);
  }
}

async function assertProviderError(
  operation: Promise<unknown>,
  message: string,
): Promise<ProviderError> {
  try {
    await operation;
  } catch (error) {
    assert(error instanceof ProviderError, `${message}: expected ProviderError, got ${error}`);
    return error;
  }
  throw new Error(`${message}: operation unexpectedly succeeded`);
}

type StreamEvent = Record<string, unknown>;

function sse(events: readonly StreamEvent[]): string {
  return events.map((event) => `event: ${event.type}\ndata: ${JSON.stringify(event)}\n\n`)
    .join("");
}

/// La misma respuesta partida en trozos del tamaño que se pida, para probar
/// que un evento —o una letra con tilde— cortado a la mitad se arma bien.
function streamResponse(body: string, chunkBytes = 7): Response {
  const bytes = new TextEncoder().encode(body);
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      for (let offset = 0; offset < bytes.length; offset += chunkBytes) {
        controller.enqueue(bytes.slice(offset, offset + chunkBytes));
      }
      controller.close();
    },
  });
  return new Response(stream, {
    status: 200,
    headers: { "content-type": "text/event-stream; charset=utf-8" },
  });
}

const messageStart: StreamEvent = {
  type: "message_start",
  message: {
    id: "msg_stream",
    type: "message",
    role: "assistant",
    model: "claude-sonnet-5",
    content: [],
    stop_reason: null,
    stop_sequence: null,
    usage: {
      input_tokens: 10,
      cache_creation_input_tokens: 3,
      cache_read_input_tokens: 2,
      output_tokens: 1,
    },
  },
};

function textAnswerEvents(): StreamEvent[] {
  return [
    messageStart,
    {
      type: "content_block_start",
      index: 0,
      content_block: { type: "thinking", thinking: "", signature: "" },
    },
    {
      type: "content_block_delta",
      index: 0,
      delta: { type: "signature_delta", signature: "sig-" },
    },
    { type: "content_block_delta", index: 0, delta: { type: "signature_delta", signature: "123" } },
    { type: "content_block_stop", index: 0 },
    { type: "ping" },
    { type: "content_block_start", index: 1, content_block: { type: "text", text: "" } },
    { type: "content_block_delta", index: 1, delta: { type: "text_delta", text: "Vendimos " } },
    {
      type: "content_block_delta",
      index: 1,
      delta: { type: "text_delta", text: "$450.000 ñandú." },
    },
    { type: "content_block_stop", index: 1 },
    {
      type: "message_delta",
      delta: { stop_reason: "end_turn", stop_sequence: null },
      usage: { output_tokens: 15 },
    },
    { type: "message_stop" },
  ];
}

Deno.test("el mensaje por partes se arma igual que el entero", async () => {
  const deltas: string[] = [];
  const body = await readAnthropicMessageStream(
    streamResponse(sse(textAnswerEvents()), 5),
    new AbortController().signal,
    (delta) => deltas.push(delta),
  );
  assertEquals(deltas, ["Vendimos ", "$450.000 ñandú."], "text arrives as it is written");
  assertEquals(body, {
    id: "msg_stream",
    type: "message",
    role: "assistant",
    model: "claude-sonnet-5",
    content: [
      { type: "thinking", thinking: "", signature: "sig-123" },
      { type: "text", text: "Vendimos $450.000 ñandú." },
    ],
    stop_reason: "end_turn",
    stop_sequence: null,
    usage: {
      input_tokens: 10,
      cache_creation_input_tokens: 3,
      cache_read_input_tokens: 2,
      output_tokens: 15,
    },
  }, "the assembled message is the whole message");
});

Deno.test("una llamada a herramienta por partes trae sus argumentos completos", async () => {
  const body = await readAnthropicMessageStream(
    streamResponse(
      sse([
        messageStart,
        { type: "content_block_start", index: 0, content_block: { type: "text", text: "" } },
        { type: "content_block_delta", index: 0, delta: { type: "text_delta", text: "Reviso." } },
        { type: "content_block_stop", index: 0 },
        {
          type: "content_block_start",
          index: 1,
          content_block: { type: "tool_use", id: "toolu_1", name: "search_inventory", input: {} },
        },
        {
          type: "content_block_delta",
          index: 1,
          delta: { type: "input_json_delta", partial_json: '{"query": "cad' },
        },
        {
          type: "content_block_delta",
          index: 1,
          delta: { type: "input_json_delta", partial_json: 'ena 11v"}' },
        },
        { type: "content_block_stop", index: 1 },
        {
          type: "content_block_start",
          index: 2,
          content_block: { type: "tool_use", id: "toolu_2", name: "search_tasks", input: {} },
        },
        { type: "content_block_stop", index: 2 },
        { type: "message_delta", delta: { stop_reason: "tool_use" }, usage: { output_tokens: 30 } },
        { type: "message_stop" },
      ]).replaceAll("\n", "\r\n"),
      3,
    ),
    new AbortController().signal,
    () => {},
  );
  assertEquals(body.content, [
    { type: "text", text: "Reviso." },
    { type: "tool_use", id: "toolu_1", name: "search_inventory", input: { query: "cadena 11v" } },
    { type: "tool_use", id: "toolu_2", name: "search_tasks", input: {} },
  ], "tool input is parsed when its block closes; a call without arguments keeps {}");
  assertEquals(body.stop_reason, "tool_use", "stop reason from message_delta");
});

Deno.test("un error a mitad de la respuesta se reintenta como el mismo error entero", async () => {
  const deltas: string[] = [];
  const error = await assertProviderError(
    readAnthropicMessageStream(
      streamResponse(sse([
        messageStart,
        { type: "content_block_start", index: 0, content_block: { type: "text", text: "" } },
        { type: "content_block_delta", index: 0, delta: { type: "text_delta", text: "Hola" } },
        { type: "error", error: { type: "overloaded_error", message: "Overloaded" } },
      ])),
      new AbortController().signal,
      (delta) => deltas.push(delta),
    ),
    "overloaded mid-stream",
  );
  assertEquals(
    [error.code, error.status, error.retryable],
    ["provider_unavailable", 529, true],
    "retryable",
  );
  assertEquals(deltas, ["Hola"], "what was shown before the error was only shown");

  const rejected = await assertProviderError(
    readAnthropicMessageStream(
      streamResponse(sse([
        messageStart,
        { type: "error", error: { type: "invalid_request_error", message: "prompt echo" } },
      ])),
      new AbortController().signal,
      () => {},
    ),
    "invalid request mid-stream",
  );
  assertEquals(
    [rejected.code, rejected.retryable, rejected.upstreamReason],
    ["provider_rejected", false, "invalid_request_error"],
    "a rejection keeps only its typed reason, never the free text",
  );
});

Deno.test("una respuesta cortada o con piezas desconocidas no se acepta", async () => {
  const truncated = textAnswerEvents().slice(0, 9);
  await assertProviderError(
    readAnthropicMessageStream(
      streamResponse(sse(truncated)),
      new AbortController().signal,
      () => {},
    ),
    "a stream without message_stop is not a message",
  );
  const unknownDelta = textAnswerEvents();
  unknownDelta.splice(7, 1, {
    type: "content_block_delta",
    index: 1,
    delta: { type: "future_delta", text: "?" },
  });
  await assertProviderError(
    readAnthropicMessageStream(
      streamResponse(sse(unknownDelta)),
      new AbortController().signal,
      () => {},
    ),
    "an unknown delta would corrupt a replayed block",
  );
  const brokenJson = [
    messageStart,
    {
      type: "content_block_start",
      index: 0,
      content_block: { type: "tool_use", id: "toolu_1", name: "search_tasks", input: {} },
    },
    {
      type: "content_block_delta",
      index: 0,
      delta: { type: "input_json_delta", partial_json: '{"status": ' },
    },
    { type: "content_block_stop", index: 0 },
  ];
  await assertProviderError(
    readAnthropicMessageStream(
      streamResponse(sse(brokenJson)),
      new AbortController().signal,
      () => {},
    ),
    "unparseable tool input",
  );
  // Eventos nuevos que la API agregue se ignoran.
  const withFutureEvent = textAnswerEvents();
  withFutureEvent.splice(1, 0, { type: "future_event", anything: true });
  const body = await readAnthropicMessageStream(
    streamResponse(sse(withFutureEvent)),
    new AbortController().signal,
    () => {},
  );
  assertEquals(body.stop_reason, "end_turn", "unknown events are ignored");
});

Deno.test("si quien mira falla, el mensaje igual se arma", async () => {
  const body = await readAnthropicMessageStream(
    streamResponse(sse(textAnswerEvents())),
    new AbortController().signal,
    () => {
      throw new Error("app closed");
    },
  );
  assertEquals(
    (body.content as Array<Record<string, unknown>>)[1].text,
    "Vendimos $450.000 ñandú.",
    "the listener cannot break the message",
  );
});

const inventoryTool: AgentToolDefinition = {
  name: "search_inventory",
  description: "Searches the authorized tenant inventory using a bounded query.",
  parameters: {
    type: "object",
    properties: { query: { type: "string", minLength: 1, maxLength: 240 } },
    required: ["query"],
    additionalProperties: false,
  },
  requiredPermissions: ["inventory.read"],
};

function providerRequest(messages: readonly AgentMessage[]): AgentProviderRequest {
  return {
    modelRole: "fast",
    systemInstruction: "Server-owned policy",
    messages,
    tools: [inventoryTool],
    maxOutputTokens: 512,
  };
}

Deno.test("el proveedor pide por partes sólo cuando alguien mira, y el turno es el mismo", async () => {
  const payloads: Record<string, unknown>[] = [];
  const wholeMessage = {
    id: "msg_stream",
    type: "message",
    role: "assistant",
    model: "claude-sonnet-5",
    content: [
      { type: "thinking", thinking: "", signature: "sig-123" },
      { type: "text", text: "Vendimos $450.000 ñandú." },
    ],
    stop_reason: "end_turn",
    stop_sequence: null,
    usage: {
      input_tokens: 10,
      cache_creation_input_tokens: 3,
      cache_read_input_tokens: 2,
      output_tokens: 15,
    },
  };
  const provider = createAnthropicMessagesProvider({
    modelByRole,
    apiKey: "anthropic-test-key",
    fetchImpl: (_input, init) => {
      const payload = JSON.parse(String(init?.body)) as Record<string, unknown>;
      payloads.push(payload);
      return Promise.resolve(
        payload.stream === true
          ? streamResponse(sse(textAnswerEvents()))
          : new Response(JSON.stringify(wholeMessage), { status: 200 }),
      );
    },
  });
  const messages: AgentMessage[] = [{ role: "user", text: "¿Cuánto vendimos?" }];
  const whole = await provider.generate(providerRequest(messages), new AbortController().signal);
  const deltas: string[] = [];
  const streamed = await provider.generate(
    providerRequest(messages),
    new AbortController().signal,
    { onTextDelta: (delta) => deltas.push(delta) },
  );
  assert(!("stream" in payloads[0]), "without a listener the request is byte-for-byte the old one");
  assertEquals(payloads[1].stream, true, "with a listener it asks for the stream");
  assertEquals(
    { ...payloads[1], stream: undefined },
    { ...payloads[0], stream: undefined },
    "nothing else changes in the request",
  );
  assertEquals(streamed, whole, "the streamed turn equals the whole turn");
  assertEquals(deltas.join(""), "Vendimos $450.000 ñandú.", "and the listener saw the text");
});

Deno.test("una respuesta que no viene por partes cuando se pidió así no se acepta", async () => {
  const provider = createAnthropicMessagesProvider({
    modelByRole,
    apiKey: "anthropic-test-key",
    fetchImpl: () =>
      Promise.resolve(
        new Response(JSON.stringify({ unexpected: true }), {
          status: 200,
          headers: { "content-type": "application/json" },
        }),
      ),
  });
  await assertProviderError(
    provider.generate(
      providerRequest([{ role: "user", text: "Hola" }]),
      new AbortController().signal,
      { onTextDelta: () => {} },
    ),
    "a JSON body where a stream was asked",
  );
});
