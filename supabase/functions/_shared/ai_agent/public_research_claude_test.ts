import {
  createClaudeWebSearchPublicResearchClient,
  createPublicResearchRequest,
  PublicResearchError,
} from "./public_research.ts";

// La búsqueda en internet del asistente con la búsqueda web de Claude. La
// forma de la respuesta sale de la documentación oficial de la herramienta
// (platform.claude.com/docs/en/agents-and-tools/tool-use/web-search-tool,
// leída el 2026-12-05).

const redditQuestion = "segun reddit, cual es la mejor forma de prevenir un pinchazo?";
const tubelessUrl = "https://www.reddit.com/r/MTB/comments/def/tubeless/";
const flatsUrl = "https://www.reddit.com/r/bicycling/comments/abc/flats/";

function assert(condition: unknown, message: string): asserts condition {
  if (!condition) throw new Error(message);
}

function assertEquals(actual: unknown, expected: unknown, message: string): void {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    throw new Error(`${message}: ${JSON.stringify(actual)} != ${JSON.stringify(expected)}`);
  }
}

interface CapturedRequest {
  url: string;
  headers: Headers;
  body: Record<string, unknown>;
}

function scriptedFetch(
  responses: readonly Response[],
  captured: CapturedRequest[],
): typeof fetch {
  let index = 0;
  return ((input: RequestInfo | URL, init?: RequestInit) => {
    captured.push({
      url: String(input),
      headers: new Headers(init?.headers),
      body: JSON.parse(String(init?.body)),
    });
    const response = responses[index++];
    if (!response) throw new Error("unexpected extra request");
    return Promise.resolve(response);
  }) as typeof fetch;
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });
}

const searchUse = {
  type: "server_tool_use",
  id: "srvtoolu_01",
  name: "web_search",
  input: { query: "reddit prevenir pinchazo bicicleta" },
};
const searchResults = {
  type: "web_search_tool_result",
  tool_use_id: "srvtoolu_01",
  content: [
    {
      type: "web_search_result",
      url: flatsUrl,
      title: "How do you avoid flats?",
      encrypted_content: "opaque-1",
      page_age: "November 1, 2025",
    },
    {
      type: "web_search_result",
      url: tubelessUrl,
      title: "Is tubeless worth it?",
      encrypted_content: "opaque-2",
    },
  ],
};
const citedAnswer = [
  { type: "text", text: "Busqué en Reddit." },
  {
    type: "text",
    text: "Lo más recomendado es pasar a tubeless con líquido sellante.",
    citations: [{
      type: "web_search_result_location",
      url: tubelessUrl,
      title: "Is tubeless worth it?",
      encrypted_index: "idx-1",
      cited_text: "Go tubeless with sealant, flats basically disappear.",
    }],
  },
  {
    type: "text",
    text: "También piden revisar la presión antes de cada salida.",
    citations: [{
      type: "web_search_result_location",
      url: flatsUrl,
      title: "How do you avoid flats?",
      encrypted_index: "idx-2",
      cited_text: "Check your pressure before every ride.",
    }],
  },
];

Deno.test("Claude web search returns the cited pages and the exact cost", async () => {
  const captured: CapturedRequest[] = [];
  const client = createClaudeWebSearchPublicResearchClient({
    apiKey: "claude-key",
    model: "claude-sonnet-5-5",
    fetchImpl: scriptedFetch([
      json({
        content: [searchUse, searchResults, ...citedAnswer],
        usage: {
          input_tokens: 12_000,
          output_tokens: 400,
          server_tool_use: { web_search_requests: 2 },
        },
        stop_reason: "end_turn",
      }),
    ], captured),
  });
  const result = await client.research(
    createPublicResearchRequest(redditQuestion),
    new AbortController().signal,
  );

  assertEquals(captured.length, 1, "one call answers a single-turn search");
  const request = captured[0];
  assertEquals(request.url, "https://api.anthropic.com/v1/messages", "Messages API");
  assertEquals(request.headers.get("x-api-key"), "claude-key", "the Claude key");
  assert(request.headers.get("anthropic-version"), "the API version travels");
  assertEquals(request.body.model, "claude-sonnet-5-5", "the configured research model");
  const tools = request.body.tools as Array<Record<string, unknown>>;
  assertEquals(tools.length, 1, "web search is the only tool");
  assertEquals(tools[0].type, "web_search_20250305", "the web search tool");
  assertEquals(tools[0].max_uses, 5, "at most five searches");
  // La API rechaza `allowed_domains: ["reddit.com"]` con un 400 (medido el
  // 2026-12-05): nunca se fija un dominio, se le dice al modelo que Reddit
  // no está y que busque la conversación en otros foros.
  assertEquals(tools[0].allowed_domains, undefined, "Reddit is never pinned as a domain");
  assert(
    String(request.body.system).includes("Reddit no está al alcance"),
    "the research model knows Reddit is out of reach and where to look instead",
  );
  const messages = request.body.messages as Array<Record<string, unknown>>;
  assertEquals(messages.length, 1, "only the operator's topic");
  assert(
    String(messages[0].content).includes(redditQuestion),
    "the topic is the operator's message",
  );

  assertEquals(result.status, "success", "cited pages are evidence");
  assertEquals(
    result.sources.map((source) => source.url),
    [tubelessUrl, flatsUrl],
    "sources come from the citations, in the order they were cited",
  );
  assert(
    String(result.sources[0].snippet).includes("tubeless") &&
      String(result.sources[0].snippet).includes("flats basically disappear"),
    "each source carries the sentence and the page text that backs it",
  );
  assertEquals(result.accounting.provider, "anthropic", "billed to Claude");
  assertEquals(result.accounting.meter, "web_search_request", "searches are the meter");
  assertEquals(result.accounting.meterUnits, 2, "two searches");
  assertEquals(result.accounting.inputTokens, 12_000, "input tokens");
  assertEquals(result.accounting.outputTokens, 400, "output tokens");
  // Sonnet 5.5: US$2 / US$10 por millón; US$10 por 1.000 búsquedas.
  assertEquals(
    result.accounting.costMicrousd,
    12_000 * 2 + 400 * 10 + 2 * 10_000,
    "tokens plus searches, to the microdollar",
  );
});

Deno.test("a paused search resumes with the paused content and bills both calls", async () => {
  const captured: CapturedRequest[] = [];
  const paused = [searchUse, searchResults];
  const client = createClaudeWebSearchPublicResearchClient({
    apiKey: "claude-key",
    model: "claude-sonnet-5-5",
    fetchImpl: scriptedFetch([
      json({
        content: paused,
        usage: {
          input_tokens: 5_000,
          output_tokens: 100,
          server_tool_use: { web_search_requests: 1 },
        },
        stop_reason: "pause_turn",
      }),
      json({
        content: citedAnswer,
        usage: { input_tokens: 6_000, output_tokens: 200 },
        stop_reason: "end_turn",
      }),
    ], captured),
  });
  const result = await client.research(
    createPublicResearchRequest(redditQuestion),
    new AbortController().signal,
  );

  assertEquals(captured.length, 2, "a paused turn is sent back once");
  const resumed = captured[1].body.messages as Array<Record<string, unknown>>;
  assertEquals(resumed.length, 2, "topic plus the paused assistant turn");
  assertEquals(resumed[1].role, "assistant", "the paused turn goes back as assistant");
  assertEquals(resumed[1].content, paused, "unchanged, encrypted content included");
  assertEquals(result.sources.length, 2, "the resumed answer is used");
  assertEquals(result.accounting.meterUnits, 1, "one search in total");
  assertEquals(result.accounting.inputTokens, 11_000, "both calls' input");
  assertEquals(
    result.accounting.costMicrousd,
    (5_000 * 2 + 100 * 10) + (6_000 * 2 + 200 * 10) + 10_000,
    "both calls and the search are billed",
  );
});

Deno.test("a rejected call is unavailable and its body is never used", async () => {
  const client = createClaudeWebSearchPublicResearchClient({
    apiKey: "claude-key",
    model: "claude-haiku-5-5",
    fetchImpl: scriptedFetch([json({ error: { message: "echo" } }, 429)], []),
  });
  try {
    await client.research(
      createPublicResearchRequest(redditQuestion),
      new AbortController().signal,
    );
    throw new Error("expected a failure");
  } catch (error) {
    assert(error instanceof PublicResearchError, "a typed research failure");
    assertEquals(error.code, "unavailable", "the source is unavailable");
    assertEquals(error.accounting, undefined, "nothing was billed");
  }
});

Deno.test("an answer written without searching is not evidence, but is billed", async () => {
  const client = createClaudeWebSearchPublicResearchClient({
    apiKey: "claude-key",
    model: "claude-sonnet-5-5",
    fetchImpl: scriptedFetch([
      json({
        content: [{ type: "text", text: "Usa tubeless." }],
        usage: { input_tokens: 900, output_tokens: 30 },
        stop_reason: "end_turn",
      }),
    ], []),
  });
  try {
    await client.research(
      createPublicResearchRequest(redditQuestion),
      new AbortController().signal,
    );
    throw new Error("expected a failure");
  } catch (error) {
    assert(error instanceof PublicResearchError, "a typed research failure");
    assertEquals(error.code, "invalid_response", "memory is not a web result");
    assertEquals(
      error.accounting?.costMicrousd,
      900 * 2 + 30 * 10,
      "the call that happened is still recorded",
    );
  }
});

Deno.test("searches that find nothing are a verified empty answer", async () => {
  const client = createClaudeWebSearchPublicResearchClient({
    apiKey: "claude-key",
    model: "claude-haiku-5-5",
    fetchImpl: scriptedFetch([
      json({
        content: [
          searchUse,
          { type: "web_search_tool_result", tool_use_id: "srvtoolu_01", content: [] },
          { type: "text", text: "No encontré nada sobre eso." },
        ],
        usage: {
          input_tokens: 1_000,
          output_tokens: 20,
          server_tool_use: { web_search_requests: 1 },
        },
        stop_reason: "end_turn",
      }),
    ], []),
  });
  const result = await client.research(
    createPublicResearchRequest(redditQuestion),
    new AbortController().signal,
  );
  assertEquals(result.status, "verifiedEmpty", "zero results is an answer");
  assertEquals(result.resultCount, 0, "no sources");
  assertEquals(result.accounting.meterUnits, 1, "the search is billed");
});

Deno.test("pages found but never cited are returned as partial, without backing", async () => {
  const client = createClaudeWebSearchPublicResearchClient({
    apiKey: "claude-key",
    model: "claude-haiku-5-5",
    fetchImpl: scriptedFetch([
      json({
        content: [searchUse, searchResults, { type: "text", text: "Hay opiniones." }],
        usage: {
          input_tokens: 3_000,
          output_tokens: 50,
          server_tool_use: { web_search_requests: 1 },
        },
        stop_reason: "end_turn",
      }),
    ], []),
  });
  const result = await client.research(
    createPublicResearchRequest(redditQuestion),
    new AbortController().signal,
  );
  assertEquals(result.status, "partial", "uncited pages are not a full answer");
  assertEquals(
    result.sources.map((source) => source.url),
    [flatsUrl, tubelessUrl],
    "the pages the search found",
  );
  assert(
    String(result.sources[0].snippet).includes("sin cita"),
    "the snippet says it has no backing",
  );
});

Deno.test("a research model without a published price is refused at startup", () => {
  let refused = false;
  try {
    createClaudeWebSearchPublicResearchClient({
      apiKey: "claude-key",
      model: "claude-unpriced-9",
    });
  } catch (_) {
    refused = true;
  }
  assert(refused, "an unpriced model cannot be billed, so it is not used");
});

Deno.test("a topic that names no site searches the whole web", async () => {
  const captured: CapturedRequest[] = [];
  const client = createClaudeWebSearchPublicResearchClient({
    apiKey: "claude-key",
    model: "claude-haiku-5-5",
    fetchImpl: scriptedFetch([
      json({
        content: [searchUse, searchResults, ...citedAnswer],
        usage: {
          input_tokens: 1_000,
          output_tokens: 10,
          server_tool_use: { web_search_requests: 1 },
        },
        stop_reason: "end_turn",
      }),
    ], captured),
  });
  await client.research(
    createPublicResearchRequest(
      "cual es la presion recomendada para un neumatico tubeless 29 x 2.4?",
    ),
    new AbortController().signal,
  );
  const tools = captured[0].body.tools as Array<Record<string, unknown>>;
  assertEquals(tools[0].allowed_domains, undefined, "no domain restriction");
  assertEquals(
    captured[0].body.model,
    "claude-haiku-5-5",
    "Haiku searches by default: reading results is almost all input",
  );
});
