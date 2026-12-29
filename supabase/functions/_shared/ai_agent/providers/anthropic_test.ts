import type {
  AgentMessage,
  AgentProviderRequest,
  AgentToolDefinition,
  LogicalModelRole,
} from "../contracts.ts";
import { createAnthropicMessagesProvider } from "./anthropic.ts";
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
  code: ProviderError["code"],
  message: string,
): Promise<ProviderError> {
  try {
    await operation;
  } catch (error) {
    assert(error instanceof ProviderError, `${message}: expected ProviderError`);
    assertEquals(error.code, code, message);
    return error;
  }
  throw new Error(`${message}: operation unexpectedly succeeded`);
}

const inventoryTool: AgentToolDefinition = {
  name: "search_inventory",
  description: "Searches the authorized tenant inventory using a bounded query.",
  parameters: {
    type: "object",
    properties: {
      query: { type: "string", minLength: 1, maxLength: 240 },
      filters: {
        type: "object",
        properties: {
          lowStockOnly: { type: "boolean" },
        },
        additionalProperties: false,
      },
    },
    required: ["query"],
    additionalProperties: false,
  },
  requiredPermissions: ["inventory.read"],
};

const tasksTool: AgentToolDefinition = {
  name: "search_tasks",
  description: "Searches authorized tasks with bounded status filters.",
  parameters: {
    type: "object",
    properties: {
      status: { type: "string", enum: ["pending", "completed"] },
    },
    additionalProperties: false,
  },
  requiredPermissions: ["tasks.read"],
};

function request(
  messages: readonly AgentMessage[],
  options: {
    continuationToken?: string;
    modelRole?: LogicalModelRole;
    tools?: readonly AgentToolDefinition[];
    answerOnly?: boolean;
  } = {},
): AgentProviderRequest {
  return {
    modelRole: options.modelRole ?? "fast",
    systemInstruction: "Server-owned policy",
    messages,
    tools: options.tools ?? [],
    ...(options.answerOnly ? { answerOnly: true } : {}),
    maxOutputTokens: 512,
    continuationToken: options.continuationToken,
  };
}

function anthropicResponse(options: {
  content: readonly Record<string, unknown>[];
  stopReason: string;
  model?: string;
  usage?: Record<string, unknown>;
}): Response {
  return new Response(
    JSON.stringify({
      id: "msg_test",
      type: "message",
      role: "assistant",
      model: options.model ?? "claude-sonnet-5",
      content: options.content,
      stop_reason: options.stopReason,
      stop_sequence: null,
      usage: options.usage ?? { input_tokens: 10, output_tokens: 4 },
    }),
    { status: 200 },
  );
}

Deno.test("Anthropic keeps model routing, effort, strict tools, and abort ownership on server", async () => {
  let capturedInput: URL | Request | string | undefined;
  let capturedInit: RequestInit | undefined;
  const provider = createAnthropicMessagesProvider({
    modelByRole,
    apiKey: "anthropic-test-key",
    fetchImpl: (input, init) => {
      capturedInput = input;
      capturedInit = init;
      return Promise.resolve(
        anthropicResponse({
          model: "claude-opus-5",
          content: [{ type: "text", text: "Análisis listo." }],
          stopReason: "end_turn",
          usage: {
            input_tokens: 10,
            cache_creation_input_tokens: 3,
            cache_read_input_tokens: 2,
            output_tokens: 5,
          },
        }),
      );
    },
  });
  const controller = new AbortController();
  const turn = await provider.generate(
    request([{ role: "user", text: "Analiza" }], {
      modelRole: "deep",
      tools: [inventoryTool],
    }),
    controller.signal,
  );

  assertEquals(
    String(capturedInput),
    "https://api.anthropic.com/v1/messages",
    "the endpoint is server-owned",
  );
  assert(capturedInit?.signal === controller.signal, "the caller abort signal reaches fetch");
  const headers = new Headers(capturedInit?.headers);
  assertEquals(headers.get("anthropic-version"), "2023-06-01", "API version is pinned");
  assertEquals(headers.get("x-api-key"), "anthropic-test-key", "server key uses its header");
  const payload = JSON.parse(capturedInit?.body as string);
  assert(
    !(capturedInit?.body as string).includes("anthropic-test-key"),
    "the provider key never enters the serialized request body",
  );
  assertEquals(payload.model, "claude-opus-5", "deep role selects the fixed Opus route");
  assertEquals(payload.output_config, { effort: "high" }, "deep effort is server-owned");
  assertEquals(
    payload.thinking,
    { type: "adaptive", display: "omitted" },
    "private thinking stays omitted while signatures remain available",
  );
  // The API's strict mode rejected the assistant's real tool catalogue with a
  // 400 at `tools.N.custom` (2026-12-04); arguments are validated by the
  // server gates instead.
  assertEquals(
    "strict" in payload.tools[0],
    false,
    "tools are not sent in the API's strict mode",
  );
  assertEquals(
    payload.tools[0].input_schema.additionalProperties,
    false,
    "the closed neutral schema is forwarded unchanged",
  );
  assertEquals(
    turn.usage,
    {
      inputTokens: 15,
      outputTokens: 5,
      totalTokens: 20,
      cachedInputTokens: 2,
      cacheWriteInputTokens: 3,
      cacheWrite1hInputTokens: 0,
    },
    "cache tokens count as input usage; reads and writes are reported so each pays its rate",
  );
  assertEquals(turn.finishReason, "stop", "end_turn is normalized");
});

Deno.test("Anthropic raises fast effort only while the run can query ERP data", async () => {
  const efforts: string[] = [];
  const provider = createAnthropicMessagesProvider({
    modelByRole,
    apiKey: "anthropic-test-key",
    fetchImpl: (_input, init) => {
      const payload = JSON.parse(String(init?.body));
      efforts.push(payload.output_config.effort);
      return Promise.resolve(anthropicResponse({
        model: payload.model,
        content: [{ type: "text", text: "Listo." }],
        stopReason: "end_turn",
      }));
    },
  });
  const signal = new AbortController().signal;
  for (
    const [modelRole, withData, withoutData] of [
      ["fast", "medium", "low"],
      ["deep", "high", "high"],
      ["vision", "medium", "medium"],
      ["light", "medium", "medium"],
      ["frontier", "high", "high"],
    ] as const
  ) {
    const base = request([{ role: "user", text: "Revisa" }], { modelRole });
    await provider.generate({ ...base, canQueryData: true }, signal);
    await provider.generate({ ...base, canQueryData: false }, signal);
    assertEquals(efforts.splice(0), [withData, withoutData], `effort by run for ${modelRole}`);
  }
});

Deno.test("Anthropic keeps the policy cached for an hour and screenshots for five minutes", async () => {
  let payload: Record<string, unknown> | undefined;
  const provider = createAnthropicMessagesProvider({
    modelByRole,
    apiKey: "anthropic-test-key",
    fetchImpl: (_input, init) => {
      payload = JSON.parse(init?.body as string);
      return Promise.resolve(
        anthropicResponse({
          content: [{ type: "text", text: "Listo." }],
          stopReason: "end_turn",
          usage: {
            input_tokens: 10,
            cache_creation_input_tokens: 900,
            cache_creation: {
              ephemeral_1h_input_tokens: 700,
              ephemeral_5m_input_tokens: 200,
            },
            cache_read_input_tokens: 0,
            output_tokens: 4,
          },
        }),
      );
    },
  });
  const turn = await provider.generate(
    request([{
      role: "user",
      text: "mira",
      images: [{ label: "Pantallazo 1", mediaType: "image/png", data: "UE5H" }],
    }], { tools: [inventoryTool] }),
    new AbortController().signal,
  );

  assertEquals(
    payload?.system,
    [{
      type: "text",
      text: "Server-owned policy",
      cache_control: { type: "ephemeral", ttl: "1h" },
    }],
    "tools render before the policy, so this one mark keeps both for an hour",
  );
  // La API rechaza una marca de una hora puesta después de una de cinco
  // minutos: ninguna marca de los mensajes puede durar más que la de arriba.
  const marks = (payload?.messages as { content: Record<string, unknown>[] }[])
    .flatMap((message) => message.content)
    .flatMap((block) => block.cache_control ? [block.cache_control] : []);
  assertEquals(marks, [{ type: "ephemeral" }], "the screenshot mark stays at five minutes");
  assertEquals(
    [turn.usage.cacheWriteInputTokens, turn.usage.cacheWrite1hInputTokens],
    [900, 700],
    "the hour-long write is reported apart because it pays a different rate",
  );
});

Deno.test("Anthropic protocol-forces one named tool with adaptive thinking", async () => {
  const payloads: Array<Record<string, unknown>> = [];
  const provider = createAnthropicMessagesProvider({
    modelByRole,
    apiKey: "anthropic-test-key",
    fetchImpl: (_input, init) => {
      payloads.push(JSON.parse(String(init?.body)));
      return Promise.resolve(anthropicResponse({
        content: [{
          type: "tool_use",
          id: "toolu_required",
          name: "search_inventory",
          input: { query: "cadena" },
        }],
        stopReason: "tool_use",
      }));
    },
  });
  const base = request([{ role: "user", text: "Busca" }], {
    tools: [inventoryTool],
  });

  await provider.generate(
    { ...base, requiredToolName: "search_inventory" },
    new AbortController().signal,
  );

  // Forcing a tool together with thinking is a 400 from the API (and always
  // a 400 on the 5.5 models): the required tool travels as an instruction.
  assertEquals(payloads[0].tool_choice, {
    type: "auto",
    disable_parallel_tool_use: true,
  }, "a required tool is never forced through tool_choice");
  assertEquals(
    JSON.stringify(payloads[0].system).includes("search_inventory"),
    false,
    "the system prefix never changes for a required tool: the runtime asks in the history",
  );
  assertEquals(
    payloads[0].thinking,
    { type: "adaptive", display: "omitted" },
    "forced dispatch preserves supported adaptive thinking",
  );

  await assertProviderError(
    provider.generate(
      { ...base, requiredToolName: "missing_tool" },
      new AbortController().signal,
    ),
    "provider_invalid_response",
    "Anthropic rejects a required tool outside the advertised set",
  );
  assertEquals(payloads.length, 1, "invalid required tools fail before network egress");
});

Deno.test("Anthropic replays exact thinking, signatures, redactions, calls, and results across three rounds", async () => {
  const firstBlocks = [
    { type: "thinking", thinking: "", signature: "signature-round-1" },
    { type: "text", text: "Revisaré inventario. " },
    {
      type: "tool_use",
      id: "toolu_inventory",
      name: "search_inventory",
      input: { query: "cadena" },
    },
  ];
  const secondBlocks = [
    { type: "redacted_thinking", data: "encrypted-redaction-round-2" },
    { type: "thinking", thinking: "", signature: "signature-round-2" },
    {
      type: "tool_use",
      id: "toolu_tasks",
      name: "search_tasks",
      input: { status: "pending" },
    },
  ];
  const payloads: Array<Record<string, unknown>> = [];
  const provider = createAnthropicMessagesProvider({
    modelByRole,
    apiKey: "anthropic-test-key",
    fetchImpl: (_input, init) => {
      payloads.push(JSON.parse(init?.body as string));
      if (payloads.length === 1) {
        return Promise.resolve(anthropicResponse({ content: firstBlocks, stopReason: "tool_use" }));
      }
      if (payloads.length === 2) {
        return Promise.resolve(
          anthropicResponse({ content: secondBlocks, stopReason: "tool_use" }),
        );
      }
      return Promise.resolve(
        anthropicResponse({
          content: [{ type: "text", text: "Inventario y tareas revisados." }],
          stopReason: "end_turn",
        }),
      );
    },
  });
  const signal = new AbortController().signal;
  const tools = [inventoryTool, tasksTool];
  const initial: AgentMessage[] = [{ role: "user", text: "Organiza el día" }];

  const first = await provider.generate(request(initial, { tools }), signal);
  assert(first.continuationToken, "the first tool round returns opaque continuation state");
  assertEquals(first.text, "Revisaré inventario.", "thinking is never exposed as text");
  const afterFirst: AgentMessage[] = [
    ...initial,
    { role: "assistant", text: first.text, toolCalls: first.toolCalls },
    {
      role: "tool",
      text: JSON.stringify({ products: [{ name: "Cadena 10v" }] }),
      toolCallId: first.toolCalls[0].id,
      toolName: first.toolCalls[0].name,
    },
  ];

  const second = await provider.generate(
    request(afterFirst, { continuationToken: first.continuationToken, tools }),
    signal,
  );
  assert(second.continuationToken, "the second round accumulates continuation state");
  const afterSecond: AgentMessage[] = [
    ...afterFirst,
    { role: "assistant", text: second.text, toolCalls: second.toolCalls },
    {
      role: "tool",
      text: JSON.stringify({ tasks: [{ title: "Llamar proveedor" }] }),
      toolCallId: second.toolCalls[0].id,
      toolName: second.toolCalls[0].name,
    },
  ];

  const third = await provider.generate(
    request(afterSecond, { continuationToken: second.continuationToken, tools }),
    signal,
  );
  const thirdMessages = payloads[2].messages as Array<Record<string, unknown>>;
  assertEquals(
    (thirdMessages[1] as Record<string, unknown>).content,
    firstBlocks,
    "round three replays the first assistant block stream exactly",
  );
  assertEquals(
    (thirdMessages[3] as Record<string, unknown>).content,
    secondBlocks,
    "round three keeps every later thinking and redacted block in place",
  );
  assertEquals(
    (thirdMessages[2] as Record<string, unknown>).content,
    [{
      type: "tool_result",
      tool_use_id: "toolu_inventory",
      content: JSON.stringify({ products: [{ name: "Cadena 10v" }] }),
    }],
    "the first result immediately follows its exact tool-use turn",
  );
  assertEquals(third.text, "Inventario y tareas revisados.", "final text remains normalized");
  assertEquals(third.toolCalls, [], "the final answer releases no stale calls");
});

Deno.test("Anthropic groups parallel tool results first and preserves thinking-off calls", async () => {
  const originalBlocks = [
    {
      type: "tool_use",
      id: "toolu_inventory",
      name: "search_inventory",
      input: { query: "freno" },
    },
    { type: "text", text: "También revisaré tareas." },
    {
      type: "tool_use",
      id: "toolu_tasks",
      name: "search_tasks",
      input: { status: "pending" },
    },
  ];
  const payloads: Array<Record<string, unknown>> = [];
  const provider = createAnthropicMessagesProvider({
    modelByRole,
    apiKey: "anthropic-test-key",
    fetchImpl: (_input, init) => {
      payloads.push(JSON.parse(init?.body as string));
      return Promise.resolve(
        payloads.length === 1
          ? anthropicResponse({ content: originalBlocks, stopReason: "tool_use" })
          : anthropicResponse({
            content: [{ type: "text", text: "Listo." }],
            stopReason: "end_turn",
          }),
      );
    },
  });
  const tools = [inventoryTool, tasksTool];
  const initial: AgentMessage[] = [{ role: "user", text: "Busca" }];
  const first = await provider.generate(
    request(initial, { tools }),
    new AbortController().signal,
  );

  await provider.generate(
    request([
      ...initial,
      { role: "assistant", text: first.text, toolCalls: first.toolCalls },
      ...first.toolCalls.map((call): AgentMessage => ({
        role: "tool",
        text: `result-${call.id}`,
        toolCallId: call.id,
        toolName: call.name,
      })),
    ], { continuationToken: first.continuationToken, tools }),
    new AbortController().signal,
  );

  const messages = payloads[1].messages as Array<Record<string, unknown>>;
  assertEquals(messages[1].content, originalBlocks, "thinking-off assistant blocks replay exactly");
  assertEquals(
    messages[2].content,
    [
      {
        type: "tool_result",
        tool_use_id: "toolu_inventory",
        content: "result-toolu_inventory",
      },
      // La marca va en la última lectura: el paso siguiente la lee guardada.
      {
        type: "tool_result",
        tool_use_id: "toolu_tasks",
        content: "result-toolu_tasks",
        cache_control: { type: "ephemeral" },
      },
    ],
    "all tool_result blocks share the immediate user turn and precede later text",
  );

  // El último paso, cuando ya no quedan consultas.
  await provider.generate(
    request([
      { role: "user", text: "Revisa stock y tareas" },
      { role: "assistant", text: first.text, toolCalls: first.toolCalls },
      ...first.toolCalls.map((call): AgentMessage => ({
        role: "tool",
        text: `result-${call.id}`,
        toolCallId: call.id,
        toolName: call.name,
      })),
      { role: "user", text: "Contesta ahora" },
    ], { continuationToken: first.continuationToken, tools, answerOnly: true }),
    new AbortController().signal,
  );
  assertEquals(payloads[2].tool_choice, { type: "none" }, "it can only answer");
  assertEquals(payloads[2].tools, payloads[1].tools, "with the tools and the policy as they were");
  assertEquals(payloads[2].system, payloads[1].system, "so both are read from the cache");
  assert(
    !JSON.stringify(payloads[2].messages).includes("cache_control"),
    "nothing comes after, so nothing is kept",
  );
});

Deno.test("Anthropic rejects mismatched or incomplete tool-result chronology before fetch", async () => {
  let fetchCount = 0;
  const provider = createAnthropicMessagesProvider({
    modelByRole,
    apiKey: "anthropic-test-key",
    fetchImpl: () => {
      fetchCount++;
      return Promise.resolve(
        anthropicResponse({
          content: [{
            type: "tool_use",
            id: "toolu_inventory",
            name: "search_inventory",
            input: { query: "cadena" },
          }],
          stopReason: "tool_use",
        }),
      );
    },
  });
  const initial: AgentMessage[] = [{ role: "user", text: "Busca" }];
  const first = await provider.generate(
    request(initial, { tools: [inventoryTool] }),
    new AbortController().signal,
  );

  await assertProviderError(
    provider.generate(
      request([
        ...initial,
        { role: "assistant", text: first.text, toolCalls: first.toolCalls },
        {
          role: "tool",
          text: "{}",
          toolCallId: "wrong-call-id",
          toolName: "search_inventory",
        },
      ], { continuationToken: first.continuationToken, tools: [inventoryTool] }),
      new AbortController().signal,
    ),
    "provider_invalid_response",
    "a mismatched tool result fails closed",
  );
  assertEquals(fetchCount, 1, "invalid continuation never reaches Anthropic");

  await assertProviderError(
    provider.generate(
      request([
        ...initial,
        {
          role: "assistant",
          text: first.text,
          toolCalls: [{
            ...first.toolCalls[0],
            arguments: { query: "tampered-after-execution" },
          }],
        },
        {
          role: "tool",
          text: "{}",
          toolCallId: first.toolCalls[0].id,
          toolName: first.toolCalls[0].name,
        },
      ], { continuationToken: first.continuationToken, tools: [inventoryTool] }),
      new AbortController().signal,
    ),
    "provider_invalid_response",
    "tool arguments cannot drift after execution",
  );
  assertEquals(fetchCount, 1, "argument tampering also fails before fetch");
});

Deno.test("Anthropic rejects oversized private continuation before releasing tool calls", async () => {
  const provider = createAnthropicMessagesProvider({
    modelByRole,
    apiKey: "anthropic-test-key",
    fetchImpl: () =>
      Promise.resolve(
        anthropicResponse({
          content: [
            { type: "thinking", thinking: "", signature: "s".repeat(400_000) },
            {
              type: "tool_use",
              id: "toolu_inventory",
              name: "search_inventory",
              input: { query: "cadena" },
            },
          ],
          stopReason: "tool_use",
        }),
      ),
  });

  await assertProviderError(
    provider.generate(
      request([{ role: "user", text: "Busca" }], { tools: [inventoryTool] }),
      new AbortController().signal,
    ),
    "provider_invalid_response",
    "an oversized signature makes the originating round non-executable",
  );
});

Deno.test("Anthropic rejects open schemas and unadvertised calls before execution", async () => {
  let fetchCount = 0;
  const provider = createAnthropicMessagesProvider({
    modelByRole,
    apiKey: "anthropic-test-key",
    fetchImpl: () => {
      fetchCount++;
      return Promise.resolve(
        anthropicResponse({
          content: [{
            type: "tool_use",
            id: "toolu_unknown",
            name: "unadvertised_tool",
            input: {},
          }],
          stopReason: "tool_use",
        }),
      );
    },
  });
  const openTool: AgentToolDefinition = {
    ...inventoryTool,
    parameters: {
      type: "object",
      properties: { query: { type: "string" } },
      required: ["query"],
    },
  };

  await assertProviderError(
    provider.generate(
      request([{ role: "user", text: "Busca" }], { tools: [openTool] }),
      new AbortController().signal,
    ),
    "provider_invalid_response",
    "an open schema is never sent",
  );
  assertEquals(fetchCount, 0, "open schema rejection happens before fetch");

  await assertProviderError(
    provider.generate(
      request([{ role: "user", text: "Busca" }], { tools: [inventoryTool] }),
      new AbortController().signal,
    ),
    "provider_invalid_response",
    "an unadvertised response call is never released",
  );
  assertEquals(fetchCount, 1, "the malformed provider response was fetched only once");
});

Deno.test("Anthropic rejects duplicate tool-use ids before releasing ambiguous calls", async () => {
  const provider = createAnthropicMessagesProvider({
    modelByRole,
    apiKey: "anthropic-test-key",
    fetchImpl: () =>
      Promise.resolve(
        anthropicResponse({
          content: [
            {
              type: "tool_use",
              id: "toolu_duplicate",
              name: "search_inventory",
              input: { query: "cadena" },
            },
            {
              type: "tool_use",
              id: "toolu_duplicate",
              name: "search_tasks",
              input: { status: "pending" },
            },
          ],
          stopReason: "tool_use",
        }),
      ),
  });

  await assertProviderError(
    provider.generate(
      request([{ role: "user", text: "Organiza" }], {
        tools: [inventoryTool, tasksTool],
      }),
      new AbortController().signal,
    ),
    "provider_invalid_response",
    "duplicate call ids cannot create ambiguous result ownership",
  );
});

Deno.test("Anthropic binds private continuation to its server-selected model", async () => {
  let fetchCount = 0;
  const provider = createAnthropicMessagesProvider({
    modelByRole,
    apiKey: "anthropic-test-key",
    fetchImpl: () => {
      fetchCount++;
      return Promise.resolve(
        anthropicResponse({
          content: [{
            type: "tool_use",
            id: "toolu_inventory",
            name: "search_inventory",
            input: { query: "cadena" },
          }],
          stopReason: "tool_use",
        }),
      );
    },
  });
  const initial: AgentMessage[] = [{ role: "user", text: "Busca" }];
  const first = await provider.generate(
    request(initial, { tools: [inventoryTool] }),
    new AbortController().signal,
  );

  await assertProviderError(
    provider.generate(
      request([
        ...initial,
        { role: "assistant", text: first.text, toolCalls: first.toolCalls },
        {
          role: "tool",
          text: "{}",
          toolCallId: first.toolCalls[0].id,
          toolName: first.toolCalls[0].name,
        },
      ], {
        modelRole: "deep",
        continuationToken: first.continuationToken,
        tools: [inventoryTool],
      }),
      new AbortController().signal,
    ),
    "provider_invalid_response",
    "Sonnet thinking signatures cannot cross into the Opus route",
  );
  assertEquals(fetchCount, 1, "cross-model continuation fails before a second request");
});

Deno.test("Anthropic turns aborted fetches into a fixed sanitized provider failure", async () => {
  let seenSignal: AbortSignal | null = null;
  const provider = createAnthropicMessagesProvider({
    modelByRole,
    apiKey: "anthropic-test-key",
    fetchImpl: (_input, init) => {
      seenSignal = init?.signal as AbortSignal;
      return new Promise((_resolve, reject) => {
        seenSignal?.addEventListener(
          "abort",
          () => reject(new Error("upstream-secret-and-request-body")),
          { once: true },
        );
      });
    },
  });
  const controller = new AbortController();
  const operation = provider.generate(
    request([{ role: "user", text: "Hola" }]),
    controller.signal,
  );
  controller.abort("gateway_timeout");
  const error = await assertProviderError(
    operation,
    "provider_unavailable",
    "an abort is normalized",
  );

  assert(seenSignal === controller.signal, "timeout cancellation reaches the exact fetch signal");
  assertEquals(error.message, "AI provider request failed", "upstream details never escape");
  assertEquals(error.retryable, false, "aborted transport is never retryable");
});

Deno.test("Anthropic discards upstream rejection bodies and exposes only fixed metadata", async () => {
  const provider = createAnthropicMessagesProvider({
    modelByRole,
    apiKey: "anthropic-test-key",
    fetchImpl: () =>
      Promise.resolve(
        new Response(
          JSON.stringify({
            error: {
              message: "customer-prompt-and-provider-internals-must-never-escape",
            },
          }),
          { status: 400 },
        ),
      ),
  });

  const error = await assertProviderError(
    provider.generate(
      request([{ role: "user", text: "Hola" }]),
      new AbortController().signal,
    ),
    "provider_rejected",
    "a provider rejection is sanitized",
  );
  assertEquals(error.message, "AI provider request failed", "upstream body is never echoed");
  assertEquals(error.status, 400, "only fixed transport metadata remains available");
  assertEquals(error.retryable, false, "a validation rejection is not retried");
});

Deno.test("Anthropic names a money stop and never retries it, even as a 429", async () => {
  const cases = [
    [400, {
      type: "invalid_request_error",
      message: "Your credit balance is too low to access the Anthropic API.",
    }, "credit_balance_too_low"],
    [400, {
      type: "invalid_request_error",
      message:
        "You have reached your specified workspace API usage limits. You will regain access on 2027-01-01 at 00:00 UTC.",
    }, "spend_limit_reached"],
    [429, {
      type: "rate_limit_error",
      message: "You have reached your API usage limits.",
      details: { error_code: "enforced_spend_limit_reached" },
    }, "spend_limit_reached"],
  ] as const;
  for (const [status, error, reason] of cases) {
    const provider = createAnthropicMessagesProvider({
      modelByRole,
      apiKey: "anthropic-test-key",
      fetchImpl: () =>
        Promise.resolve(new Response(JSON.stringify({ type: "error", error }), { status })),
    });
    const failure = await assertProviderError(
      provider.generate(
        request([{ role: "user", text: "Hola" }]),
        new AbortController().signal,
      ),
      "provider_rejected",
      `a ${status} money stop is a rejection`,
    );
    assertEquals(failure.retryable, false, `a ${reason} is not retried`);
    assertEquals(failure.upstreamReason, reason, "the stop keeps its typed reason");
    assertEquals(failure.message, "AI provider request failed", "the API text never escapes");
  }
});

Deno.test("Anthropic still retries a per-minute 429 without a reason", async () => {
  const provider = createAnthropicMessagesProvider({
    modelByRole,
    apiKey: "anthropic-test-key",
    fetchImpl: () =>
      Promise.resolve(
        new Response(
          JSON.stringify({
            type: "error",
            error: { type: "rate_limit_error", message: "per-minute rate limit" },
          }),
          { status: 429 },
        ),
      ),
  });
  const failure = await assertProviderError(
    provider.generate(
      request([{ role: "user", text: "Hola" }]),
      new AbortController().signal,
    ),
    "provider_unavailable",
    "a rate limit stays a passing failure",
  );
  assertEquals(failure.retryable, true, "a per-minute limit is retried");
  assertEquals(failure.upstreamReason, undefined, "a retryable failure carries no reason");
});
