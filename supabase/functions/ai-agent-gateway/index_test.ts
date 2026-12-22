import type {
  AgentAuthority,
  AgentProviderRequest,
  AgentProviderTurn,
} from "../_shared/ai_agent/contracts.ts";
import type { AgentAuthorityDataSource } from "../_shared/ai_agent/authority.ts";
import {
  AgentApprovalActionError,
  type AgentApprovalActionExecutor,
} from "../_shared/ai_agent/action_endpoint.ts";
import { createDefaultAgentToolRegistry } from "../_shared/ai_agent/tool_registry.ts";
import type { AgentModelProvider } from "../_shared/ai_agent/providers/provider.ts";
import { AgentProviderRouter, ProviderError } from "../_shared/ai_agent/providers/provider.ts";
import {
  type AgentRunLease,
  type AgentRunStore,
  createSupabaseAgentRunStore,
  RunBeginError,
} from "../_shared/ai_agent/run_store.ts";
import { createSupabaseUserDataClient } from "../_shared/ai_agent/supabase_user_data.ts";
import type { AgentToolExecutor } from "../_shared/ai_agent/tool_executor.ts";
import {
  createProductionOptions,
  handler,
  isAllowedCorsOrigin,
  parseGatewayRequest,
  resolveSupabasePublishableKey,
} from "./index.ts";
import { AgentPricingCatalog } from "../_shared/ai_agent/pricing.ts";
import { type ClaudeRoute, claudeRoutes } from "../_shared/claude_models.ts";

const endpoint = "https://project.supabase.co/functions/v1/ai-agent-gateway";
const origin = "https://erp.example.test";
const userId = "11111111-1111-4111-8111-111111111111";
const tenantId = "22222222-2222-4222-8222-222222222222";
const threadId = "33333333-3333-4333-8333-333333333333";
const runId = "44444444-4444-4444-8444-444444444444";
const requestId = "55555555-5555-4555-8555-555555555555";
const leaseToken = "66666666-6666-4666-8666-666666666666";
const hmacKey = "unit-test-hmac-key-".repeat(2);
const authorityFingerprint = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
const pricingCatalog = AgentPricingCatalog.parse(JSON.stringify({
  "test-model": {
    inputMicrousdPerMillionTokens: 1_000_000,
    outputMicrousdPerMillionTokens: 2_000_000,
  },
}));

function assert(condition: unknown, message: string): asserts condition {
  if (!condition) throw new Error(message);
}
function assertEquals(actual: unknown, expected: unknown, message: string): void {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    throw new Error(`${message}: ${JSON.stringify(actual)} != ${JSON.stringify(expected)}`);
  }
}
function body(extra: Record<string, unknown> = {}) {
  return {
    version: 1,
    clientRequestId: requestId,
    threadId: null,
    modelRole: "fast",
    message: "¿Qué debo priorizar hoy?",
    viewContext: { kind: "none", jobIds: [], truncated: false },
    ...extra,
  };
}
/// El mapa que contesta `claude_models_v1`.
function modelMap(overrides: Partial<Record<ClaudeRoute, string>> = {}) {
  const byDefault = (route: ClaudeRoute) =>
    route === "assistant_fast" || route === "assistant_vision" || route === "task_read"
      ? "claude-sonnet-5-5"
      : route === "assistant_deep" || route === "chat_review" || route === "chat_after_hours"
      ? "claude-opus-5-5"
      : route === "assistant_frontier"
      ? "claude-fable-5-2"
      : "claude-haiku-5-5";
  return {
    version: 1,
    models: {
      ...Object.fromEntries(claudeRoutes.map((route) => [route, byDefault(route)])),
      ...overrides,
    },
    prices: {},
  };
}
function httpRequest(
  value: unknown,
  options: { origin?: string; raw?: string; signal?: AbortSignal } = {},
) {
  return new Request(endpoint, {
    method: "POST",
    headers: {
      origin: options.origin ?? origin,
      authorization: "Bearer opaque-jwt",
      "content-type": "application/json",
    },
    body: options.raw ?? JSON.stringify(value),
    signal: options.signal,
  });
}

class MemoryRunStore implements AgentRunStore {
  lease: AgentRunLease = {
    authorityTenantId: tenantId,
    actorUserId: userId,
    authorityFingerprint,
    threadId,
    runId,
    runStatus: "running",
    runDisposition: "claimed",
    terminalErrorCode: null,
    replayed: false,
    leaseToken,
    fenceToken: 1,
    canonicalSummary: null,
    canonicalMessages: [{ role: "user", content: "¿Qué debo priorizar hoy?" }],
    terminalResponse: null,
    nextProviderAttemptNo: 1,
    nextToolOrdinal: 1,
  };
  beginCalls = 0;
  beginError: Error | null = null;
  completionBlock: Promise<void> | null = null;
  completionStarted: (() => void) | null = null;
  completionStatus: "succeeded" | "failed" | "cancelled" | "timed_out" | null = null;
  begin(): Promise<AgentRunLease> {
    this.beginCalls++;
    if (this.beginError) return Promise.reject(this.beginError);
    return Promise.resolve(this.lease);
  }
  heartbeat() {
    return Promise.resolve({ cancelRequested: false });
  }
  recordProviderAttempt() {
    return Promise.resolve();
  }
  recordToolReceipt() {
    return Promise.resolve();
  }
  async complete(input: Parameters<AgentRunStore["complete"]>[0]) {
    this.completionStarted?.();
    if (this.completionBlock) await this.completionBlock;
    const status = this.completionStatus ?? input.status;
    return Promise.resolve({
      threadId,
      runId,
      runStatus: status,
      terminalErrorCode: status === "succeeded"
        ? null
        : this.completionStatus === "cancelled"
        ? "run_cancelled"
        : input.errorCode ?? "assistant_unavailable",
      response: status === "succeeded"
        ? { content: input.content!, cards: input.cards ?? [] }
        : null,
    });
  }
}

function options(turn: AgentProviderTurn = {
  text: "Respuesta verificada",
  toolCalls: [],
  usage: { inputTokens: 3, outputTokens: 2, totalTokens: 5 },
  finishReason: "stop",
}) {
  const authority: AgentAuthority = {
    userId,
    tenantId,
    role: "admin",
    permissions: {},
    capabilities: [
      "ai.read.operational",
      "ai.read.sales",
      "ai.read.purchases",
      "ai.read.accounting",
    ],
    authorityFingerprint,
  };
  const source: AgentAuthorityDataSource = { resolve: () => Promise.resolve(authority) };
  const store = new MemoryRunStore();
  const executor: AgentToolExecutor = {
    execute: () => Promise.reject(new Error("unexpected tool")),
    workshopViewContext: () => Promise.reject(new Error("unexpected view context")),
  };
  const provider: AgentModelProvider = {
    id: "openai",
    modelFor: () => "test-model",
    generate: () => Promise.resolve(turn),
  };
  return {
    value: {
      providerRouter: new AgentProviderRouter({
        providers: [provider],
        routes: {
          fast: { provider: "openai" },
          deep: { provider: "openai" },
          vision: { provider: "openai" },
          light: { provider: "openai" },
          frontier: { provider: "openai" },
        },
      }),
      requestServices: (_request: Request) => ({
        authoritySource: source,
        runStore: store,
        toolExecutor: executor,
      }),
      toolRegistry: createDefaultAgentToolRegistry(),
      allowedOrigins: [origin],
      auditHmacKey: hmacKey,
      pricingCatalog,
    },
    store,
  };
}

Deno.test("missing bearer is rejected before production transports are constructed", async () => {
  const setup = options();
  setup.value.requestServices = () => {
    throw new Error("request-scoped transport must not be constructed");
  };
  const request = new Request(endpoint, {
    method: "POST",
    headers: { origin, "content-type": "application/json" },
    body: JSON.stringify(body()),
  });
  const response = await handler(request, setup.value);
  assertEquals(response.status, 401, "missing bearer keeps the session boundary");
  assertEquals((await response.json()).code, "invalid_session", "missing bearer is sanitized");
});

Deno.test("CORS preflight permits negotiated card capability headers", async () => {
  const setup = options();
  const response = await handler(
    new Request(endpoint, {
      method: "OPTIONS",
      headers: { origin },
    }),
    setup.value,
  );
  assertEquals(response.status, 204, "preflight succeeds");
  assert(
    response.headers.get("access-control-allow-headers")?.includes(
      "x-vinabike-ai-result-lists",
    ),
    "web clients may negotiate typed result lists",
  );
  assert(
    response.headers.get("access-control-allow-headers")?.includes(
      "x-vinabike-ai-structured-clarifications",
    ),
    "web clients may negotiate structured clarification prompts",
  );
});

Deno.test("v1 request parser accepts only the closed client contract", () => {
  const parsed = parseGatewayRequest(body());
  assertEquals(parsed.version, 1, "version remains fixed");
  assertEquals(parsed.threadId, null, "nullable thread is normalized");
});

Deno.test("v1 request parser rejects provider, tenant, tools and history", () => {
  for (const key of ["provider", "tenantId", "tools", "messages", "permissions", "canQueryData"]) {
    let rejected = false;
    try {
      parseGatewayRequest(body({ [key]: "attacker" }));
    } catch (_) {
      rejected = true;
    }
    assert(rejected, `${key} must be forbidden`);
  }
});

Deno.test("v1 request parser accepts fast/deep but never client-selected vision", () => {
  assertEquals(parseGatewayRequest(body({ modelRole: "deep" })).modelRole, "deep", "deep allowed");
  let rejected = false;
  try {
    parseGatewayRequest(body({ modelRole: "vision" }));
  } catch (_) {
    rejected = true;
  }
  assert(rejected, "vision is server-owned in v1");
});

Deno.test("message limit is measured as UTF-8 bytes", () => {
  const accepted = "á".repeat(4_096);
  assertEquals(
    parseGatewayRequest(body({ message: accepted })).message,
    accepted,
    "8192 bytes accepted",
  );
  let rejected = false;
  try {
    parseGatewayRequest(body({ message: `${accepted}á` }));
  } catch (_) {
    rejected = true;
  }
  assert(rejected, "8194 byte message rejected");
  assertEquals(
    parseGatewayRequest(body({ message: "  hola  " })).message,
    "hola",
    "message canonicalized",
  );
});

Deno.test("view context is closed, UUID-only and bounded", () => {
  const parsed = parseGatewayRequest(body({
    viewContext: { kind: "workshop_jobs", jobIds: [runId], truncated: true },
  }));
  assertEquals(parsed.viewContext.kind, "workshop_jobs", "trusted kind accepted");
  assertEquals(
    parseGatewayRequest(body({
      viewContext: { kind: "intelligent_purchasing", jobIds: [], truncated: false },
    })).viewContext.kind,
    "intelligent_purchasing",
    "purchasing workspace context is closed and carries no client-authored rows",
  );
  for (
    const invalid of [
      { kind: "workshop_jobs", jobIds: ["folio-visible"], truncated: false },
      { kind: "none", jobIds: [runId], truncated: false },
      { kind: "rejected", jobIds: [], truncated: true },
      { kind: "intelligent_purchasing", jobIds: [runId], truncated: false },
      { kind: "intelligent_purchasing", jobIds: [], truncated: true },
    ]
  ) {
    let rejected = false;
    try {
      parseGatewayRequest(body({ viewContext: invalid }));
    } catch (_) {
      rejected = true;
    }
    assert(rejected, "invalid visible context is rejected");
  }
});

Deno.test("a problem report carries only where the reporter was, closed and bounded", () => {
  const report = {
    screen: "Taller › Calendario",
    route: "/bikeshop/calendar",
    appVersion: "1.0.74+613",
    platform: "macos",
  };
  const parsed = parseGatewayRequest(body({
    viewContext: { kind: "problem_report", jobIds: [], truncated: false, report },
  }));
  assertEquals(parsed.viewContext.kind, "problem_report", "report mode accepted");
  assertEquals(
    parsed.viewContext.kind === "problem_report" ? parsed.viewContext.report.route : null,
    "/bikeshop/calendar",
    "the context travels as the app sent it",
  );
  for (
    const invalid of [
      { kind: "problem_report", jobIds: [], truncated: false },
      { kind: "problem_report", jobIds: [runId], truncated: false, report },
      { kind: "problem_report", jobIds: [], truncated: true, report },
      {
        kind: "problem_report",
        jobIds: [],
        truncated: false,
        report: { ...report, route: "calendar" },
      },
      {
        kind: "problem_report",
        jobIds: [],
        truncated: false,
        report: { ...report, platform: "amiga" },
      },
      {
        kind: "problem_report",
        jobIds: [],
        truncated: false,
        report: { ...report, appVersion: "latest" },
      },
      { kind: "problem_report", jobIds: [], truncated: false, report: { ...report, screen: "" } },
      { kind: "problem_report", jobIds: [], truncated: false, report: { ...report, extra: "x" } },
      { kind: "problem_report", jobIds: [], truncated: false, report, extra: true },
    ]
  ) {
    let rejected = false;
    try {
      parseGatewayRequest(body({ viewContext: invalid }));
    } catch (_) {
      rejected = true;
    }
    assert(rejected, `invalid report context is rejected: ${JSON.stringify(invalid)}`);
  }
});

Deno.test("approval action dispatches without provider, run store or tool execution", async () => {
  const setup = options();
  let applyCalls = 0;
  const approvalExecutor: AgentApprovalActionExecutor = {
    apply: (request, authority) => {
      applyCalls++;
      assertEquals(authority.tenantId, tenantId, "action retains resolved authority");
      return Promise.resolve({
        version: 1,
        operation: "approval_action",
        approvalId: request.approvalId,
        clientActionId: request.clientActionId,
        approvalState: "discarded",
        text: "No se creó la tarea.",
        cards: [],
        status: "completed",
      });
    },
  };
  const originalServices = setup.value.requestServices;
  setup.value.requestServices = (request: Request) => ({
    ...originalServices(request),
    approvalActionExecutor: approvalExecutor,
  });
  let providerCalls = 0;
  setup.value.providerRouter = new AgentProviderRouter({
    providers: [{
      id: "openai",
      modelFor: () => "test-model",
      generate: () => {
        providerCalls++;
        throw new Error("provider must not run for approval action");
      },
    }],
    routes: {
      fast: { provider: "openai" },
      deep: { provider: "openai" },
      vision: { provider: "openai" },
      light: { provider: "openai" },
      frontier: { provider: "openai" },
    },
  });
  const action = {
    version: 1,
    operation: "approval_action",
    approvalId: "77777777-7777-4777-8777-777777777777",
    approvalAction: "discard",
    clientActionId: "88888888-8888-4888-8888-888888888888",
  };
  const response = await handler(httpRequest(action), setup.value);
  assertEquals(response.status, 200, "approval action completes");
  assertEquals(applyCalls, 1, "only the action executor runs");
  assertEquals(setup.store.beginCalls, 0, "action allocates no assistant run");
  assertEquals(providerCalls, 0, "action performs no model request");
});

Deno.test("the model picker reads which model answers each role and its price", async () => {
  const setup = options();
  let providerCalls = 0;
  setup.value.providerRouter = new AgentProviderRouter({
    providers: [{
      id: "anthropic",
      modelFor: (role) => role === "fast" ? "claude-sonnet-5-5" : "claude-opus-5-5",
      generate: () => {
        providerCalls++;
        throw new Error("the picker must not call a model");
      },
    }],
    routes: {
      fast: { provider: "anthropic" },
      deep: { provider: "anthropic" },
      vision: { provider: "anthropic" },
      light: { provider: "anthropic" },
      frontier: { provider: "anthropic" },
    },
  });
  const response = await handler(httpRequest({ version: 1, operation: "models" }), setup.value);
  assertEquals(response.status, 200, "the picker answers");
  assertEquals(
    await response.json(),
    {
      version: 1,
      models: [
        {
          role: "deep",
          model: "claude-opus-5-5",
          inputMicrousdPerMTok: 4_000_000,
          outputMicrousdPerMTok: 20_000_000,
        },
        {
          role: "fast",
          model: "claude-sonnet-5-5",
          inputMicrousdPerMTok: 2_000_000,
          outputMicrousdPerMTok: 10_000_000,
        },
      ],
    },
    "each role, its model and its published price",
  );
  assertEquals(setup.store.beginCalls, 0, "the picker allocates no run");
  assertEquals(providerCalls, 0, "the picker performs no model request");
  const extra = await handler(
    httpRequest({ version: 1, operation: "models", tenantId }),
    setup.value,
  );
  assertEquals(extra.status, 400, "the picker request is closed");
});

Deno.test("the picker v2 lists the four choices, most capable first, and turns accept them", async () => {
  const setup = options();
  const modelOf: Record<string, string> = {
    frontier: "claude-fable-5-2",
    deep: "claude-opus-5-5",
    fast: "claude-sonnet-5-5",
    light: "claude-haiku-5-5",
    vision: "claude-sonnet-5-5",
  };
  setup.value.providerRouter = new AgentProviderRouter({
    providers: [{
      id: "anthropic",
      modelFor: (role) => modelOf[role],
      generate: () => Promise.reject(new Error("the picker must not call a model")),
    }],
    routes: {
      fast: { provider: "anthropic" },
      deep: { provider: "anthropic" },
      vision: { provider: "anthropic" },
      light: { provider: "anthropic" },
      frontier: { provider: "anthropic" },
    },
  });
  const response = await handler(httpRequest({ version: 2, operation: "models" }), setup.value);
  const payload = await response.json();
  assertEquals(payload.version, 2, "the answer keeps the asked version");
  assertEquals(
    payload.models.map((entry: { role: string; model: string }) => `${entry.role}:${entry.model}`),
    [
      "frontier:claude-fable-5-2",
      "deep:claude-opus-5-5",
      "fast:claude-sonnet-5-5",
      "light:claude-haiku-5-5",
    ],
    "the four choices, most capable first; vision is never a choice",
  );
  assertEquals(
    payload.models[3].inputMicrousdPerMTok,
    100_000,
    "Haiku is priced from the one list, at its short-prompt rate",
  );
  for (const modelRole of ["light", "frontier"]) {
    assertEquals(
      parseGatewayRequest({ ...body(), modelRole }).modelRole,
      modelRole,
      `a turn may ask for ${modelRole}`,
    );
  }
  let visionRejected = false;
  try {
    parseGatewayRequest({ ...body(), modelRole: "vision" });
  } catch (_) {
    visionRejected = true;
  }
  assert(visionRejected, "vision is not a choice a turn can ask for");
});

Deno.test("approval action keeps exact parsing, executor and authority failures closed", async () => {
  const action = {
    version: 1,
    operation: "approval_action",
    approvalId: "77777777-7777-4777-8777-777777777777",
    approvalAction: "approve",
    clientActionId: "88888888-8888-4888-8888-888888888888",
  };
  const invalid = options();
  const invalidResponse = await handler(
    httpRequest({ ...action, tenantId }),
    invalid.value,
  );
  assertEquals(invalidResponse.status, 400, "extra action key is rejected");
  assertEquals((await invalidResponse.json()).code, "approval_invalid", "parse code is closed");

  const missing = options();
  const missingResponse = await handler(httpRequest(action), missing.value);
  assertEquals(missingResponse.status, 503, "missing action executor fails closed");
  assertEquals((await missingResponse.json()).code, "approval_unavailable", "missing code fixed");

  const deniedAuthority = options();
  deniedAuthority.value.requestServices = () => ({
    authoritySource: { resolve: () => Promise.reject(new Error("private")) },
    runStore: deniedAuthority.store,
    toolExecutor: {
      execute: () => Promise.reject(new Error("unexpected")),
      workshopViewContext: () => Promise.reject(new Error("unexpected")),
    },
  });
  const authorityResponse = await handler(httpRequest(action), deniedAuthority.value);
  assertEquals(authorityResponse.status, 503, "authority resolves before action dispatch");
  assertEquals(
    (await authorityResponse.json()).code,
    "authorization_unavailable",
    "authority error remains generic",
  );

  for (
    const [status, code] of [[403, "approval_forbidden"], [
      409,
      "approval_idempotency_conflict",
    ]] as const
  ) {
    const mapped = options();
    const originalServices = mapped.value.requestServices;
    mapped.value.requestServices = (request: Request) => ({
      ...originalServices(request),
      approvalActionExecutor: {
        apply: () =>
          Promise.reject(
            new AgentApprovalActionError(
              status,
              code,
              status === 403 ? "Approval is unavailable" : "Approval was already used differently",
            ),
          ),
      },
    });
    const response = await handler(httpRequest(action), mapped.value);
    assertEquals(response.status, status, `${code} status is stable`);
    assertEquals((await response.json()).code, code, `${code} maps without upstream details`);
  }
});

Deno.test("gateway returns exact v1 response and no provider internals", async () => {
  const setup = options();
  const response = await handler(httpRequest(body()), setup.value);
  const raw = await response.text();
  assertEquals(response.status, 200, "request completes");
  assertEquals(JSON.parse(raw), {
    version: 1,
    threadId,
    runId,
    text: "Respuesta verificada",
    cards: [],
    status: "completed",
  }, "response is closed");
  assert(!raw.includes("openai"), "provider id is private");
  assert(!raw.includes("toolCalls"), "tool calls are private");
});

Deno.test("gateway returns terminal replay without provider execution", async () => {
  let providerCalls = 0;
  const setup = options();
  setup.store.lease = {
    ...setup.store.lease,
    runDisposition: "terminal",
    replayed: true,
    leaseToken: null,
    fenceToken: null,
    terminalResponse: { content: "Respuesta previa", cards: [] },
  };
  setup.value.providerRouter = new AgentProviderRouter({
    providers: [{
      id: "openai",
      modelFor: () => "test-model",
      generate: () => {
        providerCalls++;
        throw new Error();
      },
    }],
    routes: {
      fast: { provider: "openai" },
      deep: { provider: "openai" },
      vision: { provider: "openai" },
      light: { provider: "openai" },
      frontier: { provider: "openai" },
    },
  });
  const response = await handler(httpRequest(body()), setup.value);
  assertEquals(response.status, 200, "terminal replay succeeds");
  assertEquals(providerCalls, 0, "replay consumes no model resources");
});

Deno.test("active duplicate request is a stable conflict", async () => {
  const setup = options();
  setup.store.lease = {
    ...setup.store.lease,
    runDisposition: "in_progress",
    replayed: true,
    leaseToken: null,
    fenceToken: null,
  };
  const response = await handler(httpRequest(body()), setup.value);
  assertEquals(response.status, 409, "active duplicate conflicts");
  assertEquals((await response.json()).code, "run_in_progress", "machine code is fixed");
});

Deno.test("caller-owned admission outcomes keep exact sanitized HTTP mappings", async () => {
  const cases = [
    ["idempotency_conflict", 409, "idempotency_conflict"],
    ["forbidden", 403, "assistant_forbidden"],
    ["quota_exceeded", 429, "assistant_quota_exceeded"],
  ] as const;
  for (const [outcome, status, code] of cases) {
    const setup = options();
    setup.store.beginError = new RunBeginError(outcome);
    const response = await handler(httpRequest(body()), setup.value);
    assertEquals(response.status, status, `${outcome} status is stable`);
    assertEquals((await response.json()).code, code, `${outcome} code is closed`);
  }
});

Deno.test("la cuota de admisión conserva el reinicio del bloque en JSON y por partes", async () => {
  const end = (Math.floor(Date.now() / 300_000) + 1) * 300;
  const retryAt = new Date(end * 1000).toISOString();
  for (
    const [message, details, expected] of [
      ["Assistant request quota exceeded", `retry_at=${end}`, {
        scope: "user",
        kind: "requests",
        retryAt,
      }],
      ["Assistant tenant quota exceeded", `retry_at=${end}`, {
        scope: "tenant",
        kind: "requests",
        retryAt,
      }],
      ["Assistant request quota exceeded", null, { scope: "user", kind: "requests" }],
      ["Assistant tenant quota exceeded", "dato ajeno", { scope: "tenant", kind: "requests" }],
      ["Assistant request quota exceeded", `retry_at=${end + 600}`, {
        scope: "user",
        kind: "requests",
      }],
      ["Assistant user concurrency limit reached", `retry_at=${end}`, {
        scope: "user",
        kind: "concurrency",
      }],
      ["Assistant tenant concurrency limit reached", null, {
        scope: "tenant",
        kind: "concurrency",
      }],
    ] as const
  ) {
    const setup = options();
    const rpc = createSupabaseUserDataClient({
      supabaseUrl: "https://project.supabase.co",
      publishableKey: "sb_publishable_test",
      authorization: "Bearer caller.jwt.value",
      fetchImpl: () =>
        Promise.resolve(Response.json({
          code: "P0001",
          message,
          details,
          hint: "dato ajeno",
        }, { status: 400 })),
    });
    const runStore = createSupabaseAgentRunStore(rpc, rpc);
    const configured = {
      ...setup.value,
      requestServices: (request: Request) => ({
        ...setup.value.requestServices(request),
        runStore,
      }),
    };
    const response = await handler(httpRequest(body()), configured);
    assertEquals(response.status, 429, "límite de admisión");
    const error = { error: "Assistant limit reached", code: "assistant_quota_exceeded" };
    assertEquals(await response.json(), { ...error, quota: expected }, "JSON sin texto de la RPC");
    const stream = await handler(streamingRequest(body()), configured);
    assertEquals(parseServerSentEvents(await stream.text()), [{
      event: "error",
      data: { ...error, status: 429, quota: expected },
    }], "el aviso llega también al chat");
  }
});

Deno.test("failed, cancelled and timed-out terminal replays keep typed outcomes", async () => {
  const cases = [
    ["failed", "provider_unavailable", 502, "provider_unavailable"],
    ["failed", "provider_credit_exhausted", 402, "provider_credit_exhausted"],
    ["failed", "provider_spend_limit_reached", 402, "provider_spend_limit_reached"],
    ["cancelled", "run_cancelled", 409, "run_cancelled"],
    ["timed_out", "request_timeout", 504, "request_timeout"],
  ] as const;
  for (const [runStatus, terminalErrorCode, status, code] of cases) {
    const setup = options();
    setup.store.lease = {
      ...setup.store.lease,
      runStatus,
      runDisposition: "terminal",
      replayed: true,
      leaseToken: null,
      fenceToken: null,
      terminalErrorCode,
    };
    const response = await handler(httpRequest(body()), setup.value);
    assertEquals(response.status, status, `${runStatus} HTTP status`);
    assertEquals((await response.json()).code, code, `${runStatus} stable code`);
  }
});

Deno.test("CORS rejects arbitrary origins before runtime work", async () => {
  const setup = options();
  const response = await handler(
    httpRequest(body(), { origin: "https://attacker.test" }),
    setup.value,
  );
  assertEquals(response.status, 403, "origin denied");
  assertEquals(setup.store.beginCalls, 0, "no run allocated");
  assert(isAllowedCorsOrigin(origin, [origin]), "exact origin allowed");
  assert(!isAllowedCorsOrigin("https://sub.erp.example.test", [origin]), "subdomain denied");
});

Deno.test("malformed and oversized bodies never allocate runs", async () => {
  const setup = options();
  const malformed = await handler(httpRequest({}, { raw: "{" }), setup.value);
  assertEquals(malformed.status, 400, "bad JSON rejected");
  const oversized = await handler(httpRequest(body({ message: "x".repeat(40_000) })), {
    ...setup.value,
    maxRequestBytes: 1024,
  });
  assertEquals(oversized.status, 413, "oversized request rejected");
  assertEquals(setup.store.beginCalls, 0, "no run allocation");
});

Deno.test("provider errors are fixed and sanitized", async () => {
  const setup = options();
  setup.value.providerRouter = new AgentProviderRouter({
    providers: [{
      id: "openai",
      modelFor: () => "test-model",
      generate: () => Promise.reject(new ProviderError("provider_rejected", 401, false)),
    }],
    routes: {
      fast: { provider: "openai" },
      deep: { provider: "openai" },
      vision: { provider: "openai" },
      light: { provider: "openai" },
      frontier: { provider: "openai" },
    },
  });
  const response = await handler(httpRequest(body()), setup.value);
  const raw = await response.text();
  assertEquals(response.status, 502, "provider failure contained");
  assert(raw.includes("provider_rejected"), "fixed code returned");
  assert(!raw.includes("401"), "upstream detail hidden");
});

Deno.test("an exhausted Claude credit says so instead of asking to retry", async () => {
  const setup = options();
  setup.value.providerRouter = new AgentProviderRouter({
    providers: [{
      id: "anthropic",
      modelFor: () => "claude-opus-5-5",
      generate: () =>
        Promise.reject(
          new ProviderError("provider_rejected", 400, false, "credit_balance_too_low"),
        ),
    }],
    routes: {
      fast: { provider: "anthropic" },
      deep: { provider: "anthropic" },
      vision: { provider: "anthropic" },
      light: { provider: "anthropic" },
      frontier: { provider: "anthropic" },
    },
  });
  const response = await handler(httpRequest(body()), setup.value);
  const payload = await response.json();
  assertEquals(response.status, 402, "the credit is not a passing failure");
  assertEquals(payload.code, "provider_credit_exhausted", "its own code reaches the app");
});

Deno.test("a reached monthly spend limit says so instead of asking to retry", async () => {
  const setup = options();
  setup.value.providerRouter = new AgentProviderRouter({
    providers: [{
      id: "anthropic",
      modelFor: () => "claude-opus-5-5",
      generate: () =>
        Promise.reject(
          new ProviderError("provider_rejected", 400, false, "spend_limit_reached"),
        ),
    }],
    routes: {
      fast: { provider: "anthropic" },
      deep: { provider: "anthropic" },
      vision: { provider: "anthropic" },
      light: { provider: "anthropic" },
      frontier: { provider: "anthropic" },
    },
  });
  const response = await handler(httpRequest(body()), setup.value);
  const payload = await response.json();
  assertEquals(response.status, 402, "the cap is not a passing failure");
  assertEquals(payload.code, "provider_spend_limit_reached", "its own code reaches the app");
});

Deno.test("client abort is relayed and does not become a provider retry", async () => {
  const client = new AbortController();
  let calls = 0;
  let markStarted!: () => void;
  const started = new Promise<void>((resolve) => markStarted = resolve);
  const setup = options();
  setup.value.providerRouter = new AgentProviderRouter({
    providers: [{
      id: "openai",
      modelFor: () => "test-model",
      generate: (_request: AgentProviderRequest, signal: AbortSignal) => {
        calls++;
        markStarted();
        return new Promise((_resolve, reject) => {
          signal.addEventListener(
            "abort",
            () => reject(new ProviderError("provider_unavailable", 503, true)),
            { once: true },
          );
        });
      },
    }],
    routes: {
      fast: { provider: "openai" },
      deep: { provider: "openai" },
      vision: { provider: "openai" },
      light: { provider: "openai" },
      frontier: { provider: "openai" },
    },
  });
  const pending = handler(httpRequest(body(), { signal: client.signal }), setup.value);
  await started;
  client.abort();
  const response = await pending;
  assertEquals(response.status, 499, "abort is explicit");
  assertEquals(calls, 1, "aborted provider is never retried");
});

Deno.test("client abort waits for durable cleanup before handler completion", async () => {
  const client = new AbortController();
  let providerCalls = 0;
  let markProviderStarted!: () => void;
  const providerStarted = new Promise<void>((resolve) => markProviderStarted = resolve);
  let releaseCompletion!: () => void;
  const completionBlock = new Promise<void>((resolve) => releaseCompletion = resolve);
  let markCompletionStarted!: () => void;
  const completionStarted = new Promise<void>((resolve) => markCompletionStarted = resolve);
  const setup = options();
  setup.store.completionBlock = completionBlock;
  setup.store.completionStarted = markCompletionStarted;
  setup.value.providerRouter = new AgentProviderRouter({
    providers: [{
      id: "openai",
      modelFor: () => "test-model",
      generate: (_request: AgentProviderRequest, signal: AbortSignal) => {
        providerCalls++;
        markProviderStarted();
        return new Promise((_resolve, reject) => {
          signal.addEventListener(
            "abort",
            () => reject(new ProviderError("provider_unavailable", 503, false)),
            { once: true },
          );
        });
      },
    }],
    routes: {
      fast: { provider: "openai" },
      deep: { provider: "openai" },
      vision: { provider: "openai" },
      light: { provider: "openai" },
      frontier: { provider: "openai" },
    },
  });
  let settled = false;
  const pending = handler(httpRequest(body(), { signal: client.signal }), setup.value)
    .finally(() => settled = true);
  await providerStarted;
  client.abort();
  await completionStarted;
  await Promise.resolve();
  assertEquals(settled, false, "HTTP response waits for the durable terminal write");
  assertEquals(providerCalls, 1, "abort starts no later provider call");
  releaseCompletion();
  const response = await pending;
  assertEquals(response.status, 499, "cleanup preserves the typed abort response");
  assertEquals(settled, true, "handler settles only after cleanup returns");
});

Deno.test("production wiring isolates caller data and assistant_runtime ledger transports", async () => {
  const requests: Array<{ path: string; headers: Headers }> = [];
  const env: Record<string, string> = {
    AI_AGENT_FAST_PROVIDER: "anthropic",
    AI_AGENT_DEEP_PROVIDER: "anthropic",
    AI_AGENT_VISION_PROVIDER: "anthropic",
    ANTHROPIC_API_KEY: "provider-key",
    SUPABASE_URL: "https://project.supabase.co",
    SUPABASE_PUBLISHABLE_KEYS: JSON.stringify({
      default: "sb_publishable_hosted_test",
    }),
    AI_AGENT_RUNTIME_ATTESTATION_KID: "runtime-test",
    AI_AGENT_RUNTIME_ATTESTATION_KEY_HEX: "11".repeat(32),
    AI_AGENT_RUNTIME_ATTESTATION_AUDIENCE: "supabase:projectref:assistant-runtime",
    AI_AGENT_AUDIT_HMAC_KEY: hmacKey,
    AI_AGENT_MODEL_PRICING_JSON: JSON.stringify({
      "claude-sonnet-5": {
        inputMicrousdPerMillionTokens: 1,
        outputMicrousdPerMillionTokens: 2,
      },
      "claude-opus-5": {
        inputMicrousdPerMillionTokens: 3,
        outputMicrousdPerMillionTokens: 4,
      },
    }),
  };
  const fetchImpl: typeof fetch = (input, init) => {
    const url = new URL(input instanceof Request ? input.url : input.toString());
    requests.push({ path: url.pathname, headers: new Headers(init?.headers) });
    const rpc = url.pathname.split("/").at(-1);
    if (rpc === "assistant_get_authority_v1") {
      return Promise.resolve(
        new Response(JSON.stringify({
          authorityTenantId: tenantId,
          actorUserId: userId,
          role: "admin",
          permissions: {},
          capabilities: [
            "ai.read.operational",
            "ai.read.sales",
            "ai.read.purchases",
            "ai.read.accounting",
          ],
          authorityFingerprint,
          asOf: "2026-08-11T12:00:00Z",
        })),
      );
    }
    if (rpc === "assistant_search_inventory_v10") {
      return Promise.resolve(
        new Response(JSON.stringify({
          authorityTenantId: tenantId,
          inventoryCoverage: {
            mode: "text",
            inStock: 0,
            omittedInStock: 0,
            units: 0,
            sheet: 0,
            nameOnly: 0,
            unverified: 0,
            untracked: 0,
            examples: [],
          },
          asOf: "2026-08-11T12:00:00Z",
          status: "verifiedEmpty",
          items: [],
          resultCount: 0,
          hasMore: false,
        })),
      );
    }
    if (rpc === "assistant_begin_run_v1") {
      return Promise.resolve(
        new Response(JSON.stringify({
          authorityTenantId: tenantId,
          actorUserId: userId,
          authorityFingerprint,
          threadId,
          runId,
          runStatus: "running",
          runDisposition: "claimed",
          replayed: false,
          leaseToken,
          fenceToken: 1,
          canonicalSummary: null,
          canonicalMessages: [{ role: "user", content: "Hola" }],
          response: null,
          terminalErrorCode: null,
          nextProviderAttemptNo: 1,
          nextToolOrdinal: 1,
        })),
      );
    }
    if (rpc === "assistant_heartbeat_run_v2") {
      return Promise.resolve(
        new Response(JSON.stringify({
          authorityTenantId: tenantId,
          runId,
          cancelRequested: false,
        })),
      );
    }
    return Promise.reject(new Error(`unexpected RPC ${rpc}`));
  };
  const production = createProductionOptions((name) => env[name], fetchImpl);
  const services = production.requestServices(
    new Request(endpoint, {
      headers: { authorization: "Bearer caller.jwt.value" },
    }),
  );
  const signal = new AbortController().signal;
  const resolved = await services.authoritySource.resolve(signal);
  const inventory = await services.toolExecutor.execute(
    {
      id: "call-1",
      name: "search_inventory",
      arguments: {
        query: "cadena",
        category: null,
        availability: "any",
        presentation: "answer",
        sort: { field: "relevance", direction: "desc" },
        limit: 10,
        selectionMode: "all_matches",
        operationalPredicates: [],
        technicalPredicates: [],
      },
    },
    resolved,
    signal,
  );
  assertEquals(inventory.succeeded, true, "the v10 response is valid");
  assertEquals(
    JSON.parse(inventory.outputText).status,
    "partial",
    "a text search cannot prove absence",
  );
  const runLease = await services.runStore.begin({
    authority: resolved,
    clientRequestId: requestId,
    requestHash: "request-hmac",
    userContent: "Hola",
    modelRole: "fast",
    threadId: null,
    maxOutputTokens: 2048,
  }, signal);
  await services.runStore.heartbeat(runLease, signal);

  assertEquals(requests.map((entry) => entry.path), [
    "/rest/v1/rpc/assistant_get_authority_v1",
    "/rest/v1/rpc/assistant_search_inventory_v10",
    "/rest/v1/rpc/assistant_begin_run_v1",
    "/rest/v1/rpc/assistant_heartbeat_run_v2",
  ], "only fixed transports are reached");
  for (const entry of requests.slice(0, 3)) {
    assertEquals(
      entry.headers.get("apikey"),
      "sb_publishable_hosted_test",
      "caller apikey comes from hosted JSON map",
    );
    assertEquals(
      entry.headers.get("authorization"),
      "Bearer caller.jwt.value",
      "caller JWT retained",
    );
    assertEquals(entry.headers.get("content-profile"), null, "caller remains in public schema");
  }
  const runtime = requests[3].headers;
  assertEquals(
    runtime.get("apikey"),
    "sb_publishable_hosted_test",
    "runtime reuses the selected hosted publishable key",
  );
  assertEquals(
    runtime.get("authorization"),
    "Bearer caller.jwt.value",
    "runtime mutation retains caller JWT",
  );
  assertEquals(runtime.get("content-profile"), "assistant_runtime", "runtime schema is isolated");
  assertEquals(
    runtime.get("accept-profile"),
    "assistant_runtime",
    "runtime response schema isolated",
  );
});

Deno.test("production offers public research through Claude's web search, never Browser Use", () => {
  const baseEnv: Record<string, string> = {
    SUPABASE_URL: "https://project.supabase.co",
    SUPABASE_PUBLISHABLE_KEYS: JSON.stringify({ default: "sb_publishable_hosted_test" }),
    AI_AGENT_RUNTIME_ATTESTATION_KID: "runtime-test",
    AI_AGENT_RUNTIME_ATTESTATION_KEY_HEX: "11".repeat(32),
    AI_AGENT_RUNTIME_ATTESTATION_AUDIENCE: "supabase:projectref:assistant-runtime",
    AI_AGENT_AUDIT_HMAC_KEY: hmacKey,
    AI_AGENT_MODEL_PRICING_JSON: JSON.stringify({
      "claude-sonnet-5": {
        inputMicrousdPerMillionTokens: 1,
        outputMicrousdPerMillionTokens: 2,
      },
      "claude-opus-5": {
        inputMicrousdPerMillionTokens: 3,
        outputMicrousdPerMillionTokens: 4,
      },
      "gpt-5.6-sol": {
        inputMicrousdPerMillionTokens: 5,
        outputMicrousdPerMillionTokens: 6,
      },
    }),
    BROWSER_USE_API_KEY: "browser-use-dedicated-key",
  };
  const offersResearch = (env: Record<string, string>) =>
    createProductionOptions((name) => env[name], fetch).toolRegistry
      ?.advertisedFor({
        userId,
        tenantId,
        role: "admin",
        permissions: {},
        capabilities: ["ai.read.operational"],
        authorityFingerprint,
      }).some((tool) => tool.name === "research_public_web");
  assertEquals(
    offersResearch({
      ...baseEnv,
      AI_AGENT_FAST_PROVIDER: "anthropic",
      AI_AGENT_DEEP_PROVIDER: "anthropic",
      AI_AGENT_VISION_PROVIDER: "anthropic",
      ANTHROPIC_API_KEY: "provider-key",
    }),
    true,
    "the Claude key the assistant already uses brings web search back",
  );
  assertEquals(
    offersResearch({
      ...baseEnv,
      AI_AGENT_FAST_PROVIDER: "openai",
      AI_AGENT_DEEP_PROVIDER: "openai",
      AI_AGENT_VISION_PROVIDER: "openai",
      OPENAI_API_KEY: "provider-key",
    }),
    false,
    "a Browser Use key alone never activates public research",
  );
});

Deno.test("an unset provider route defaults to Claude and a Gemini route is refused", () => {
  const env: Record<string, string> = {
    ANTHROPIC_API_KEY: "provider-key",
    SUPABASE_URL: "https://project.supabase.co",
    SUPABASE_PUBLISHABLE_KEYS: JSON.stringify({ default: "sb_publishable_hosted_test" }),
    AI_AGENT_RUNTIME_ATTESTATION_KID: "runtime-test",
    AI_AGENT_RUNTIME_ATTESTATION_KEY_HEX: "11".repeat(32),
    AI_AGENT_RUNTIME_ATTESTATION_AUDIENCE: "supabase:projectref:assistant-runtime",
    AI_AGENT_AUDIT_HMAC_KEY: hmacKey,
    AI_AGENT_MODEL_PRICING_JSON: JSON.stringify({
      "claude-sonnet-5": { inputMicrousdPerMillionTokens: 1, outputMicrousdPerMillionTokens: 2 },
      "claude-opus-5": { inputMicrousdPerMillionTokens: 3, outputMicrousdPerMillionTokens: 4 },
    }),
  };
  createProductionOptions((name) => env[name], fetch);
  env.AI_AGENT_DEEP_PROVIDER = "gemini";
  let refused = false;
  try {
    createProductionOptions((name) => env[name], fetch);
  } catch (_) {
    refused = true;
  }
  assert(refused, "a route to Gemini is refused at startup");
});

Deno.test("production provider effort remains a closed server-owned route", async () => {
  const baseEnv: Record<string, string> = {
    SUPABASE_URL: "https://project.supabase.co",
    SUPABASE_PUBLISHABLE_KEYS: JSON.stringify({ default: "sb_publishable_hosted_test" }),
    AI_AGENT_RUNTIME_ATTESTATION_KID: "runtime-test",
    AI_AGENT_RUNTIME_ATTESTATION_KEY_HEX: "11".repeat(32),
    AI_AGENT_RUNTIME_ATTESTATION_AUDIENCE: "supabase:projectref:assistant-runtime",
    AI_AGENT_AUDIT_HMAC_KEY: hmacKey,
  };
  for (const providerId of ["openai", "anthropic"] as const) {
    const bodies: Array<Record<string, unknown>> = [];
    const env: Record<string, string> = {
      ...baseEnv,
      AI_AGENT_FAST_PROVIDER: providerId,
      AI_AGENT_DEEP_PROVIDER: providerId,
      AI_AGENT_VISION_PROVIDER: providerId,
      AI_AGENT_MODEL_PRICING_JSON: providerId === "openai"
        ? JSON.stringify({
          "gpt-5.6-sol": { inputMicrousdPerMillionTokens: 1, outputMicrousdPerMillionTokens: 2 },
        })
        : JSON.stringify({
          "claude-sonnet-5": {
            inputMicrousdPerMillionTokens: 1,
            outputMicrousdPerMillionTokens: 2,
          },
          "claude-opus-5": { inputMicrousdPerMillionTokens: 3, outputMicrousdPerMillionTokens: 4 },
        }),
      ...(providerId === "openai"
        ? { OPENAI_API_KEY: "provider-key", AI_AGENT_OPENAI_DEEP_EFFORT: "max" }
        : { ANTHROPIC_API_KEY: "provider-key", AI_AGENT_ANTHROPIC_DEEP_EFFORT: "max" }),
    };
    const fetchImpl: typeof fetch = (input, init = {}) => {
      if (String(input).endsWith("/rpc/claude_models_v1")) {
        return Promise.resolve(new Response(JSON.stringify(modelMap())));
      }
      const request = JSON.parse(String(init.body));
      bodies.push(request);
      return Promise.resolve(
        new Response(JSON.stringify(
          providerId === "openai"
            ? {
              status: "completed",
              output: [{ type: "message", content: [{ type: "output_text", text: "Listo." }] }],
              usage: { input_tokens: 1, output_tokens: 1, total_tokens: 2 },
            }
            : {
              type: "message",
              role: "assistant",
              model: request.model,
              content: [{ type: "text", text: "Listo." }],
              stop_reason: "end_turn",
              usage: { input_tokens: 1, output_tokens: 1 },
            },
        )),
      );
    };
    const production = createProductionOptions((name) => env[name], fetchImpl);
    const request: AgentProviderRequest = {
      modelRole: "deep",
      systemInstruction: "Server policy",
      messages: [{ role: "user", text: "Analiza" }],
      tools: [],
      maxOutputTokens: 256,
      canQueryData: true,
    };
    const signal = new AbortController().signal;
    const services = production.requestServices(
      new Request(endpoint, { headers: { authorization: "Bearer caller.jwt.value" } }),
    );
    const router = await services.providerRouter?.(signal) ?? production.providerRouter!;
    await router.providerFor("deep").generate(request, signal);
    assertEquals(
      providerId === "openai" ? bodies[0].reasoning : bodies[0].output_config,
      { effort: "max" },
      `${providerId} deep effort is selected only from server configuration`,
    );
    const fast = router.providerFor("fast");
    await fast.generate({ ...request, modelRole: "fast" }, signal);
    await fast.generate({ ...request, modelRole: "fast", canQueryData: false }, signal);
    assertEquals(
      bodies.slice(1).map((body) => providerId === "openai" ? body.reasoning : body.output_config),
      [{ effort: "medium" }, { effort: providerId === "anthropic" ? "low" : "medium" }],
      `${providerId} fast effort with and without a database investigation`,
    );
  }
});

Deno.test("each question is answered by the model the base names at that moment", async () => {
  const env: Record<string, string> = {
    ANTHROPIC_API_KEY: "provider-key",
    SUPABASE_URL: "https://project.supabase.co",
    SUPABASE_PUBLISHABLE_KEYS: JSON.stringify({ default: "sb_publishable_hosted_test" }),
    AI_AGENT_RUNTIME_ATTESTATION_KID: "runtime-test",
    AI_AGENT_RUNTIME_ATTESTATION_KEY_HEX: "11".repeat(32),
    AI_AGENT_RUNTIME_ATTESTATION_AUDIENCE: "supabase:projectref:assistant-runtime",
    AI_AGENT_AUDIT_HMAC_KEY: hmacKey,
    AI_AGENT_MODEL_PRICING_JSON: JSON.stringify({
      "claude-sonnet-5": { inputMicrousdPerMillionTokens: 1, outputMicrousdPerMillionTokens: 2 },
    }),
    // Lo que quedara de antes en el entorno ya no manda.
    AI_AGENT_ANTHROPIC_FAST_MODEL: "claude-sonnet-5",
  };
  let served: unknown = modelMap({ assistant_fast: "claude-sonnet-5-6" });
  const authorizations: (string | null)[] = [];
  const fetchImpl: typeof fetch = (input, init = {}) => {
    const path = new URL(String(input)).pathname;
    if (path.endsWith("/rpc/claude_models_v1")) {
      authorizations.push(new Headers(init.headers).get("authorization"));
      return Promise.resolve(
        served ? new Response(JSON.stringify(served)) : new Response("{}", { status: 503 }),
      );
    }
    if (path.endsWith("/rpc/assistant_get_authority_v1")) {
      return Promise.resolve(
        new Response(JSON.stringify({
          authorityTenantId: tenantId,
          actorUserId: userId,
          role: "admin",
          permissions: {},
          capabilities: ["ai.read.operational"],
          authorityFingerprint,
          asOf: "2026-12-22T12:00:00Z",
        })),
      );
    }
    return Promise.reject(new Error(`unexpected ${path}`));
  };
  const ask = async () => {
    const response = await handler(
      new Request(endpoint, {
        method: "POST",
        headers: { authorization: "Bearer caller.jwt.value", "content-type": "application/json" },
        body: JSON.stringify({ version: 1, operation: "models" }),
      }),
      createProductionOptions((name) => env[name], fetchImpl),
    );
    return { status: response.status, body: await response.json() };
  };
  const named = await ask();
  assertEquals(named.status, 200, "the picker is answered");
  assertEquals(
    named.body.models.map((option: { role: string; model: string }) => [option.role, option.model]),
    [["deep", "claude-opus-5-5"], ["fast", "claude-sonnet-5-6"]],
    "with the models of the base, never those of the environment",
  );
  assertEquals(
    named.body.models[1].inputMicrousdPerMTok,
    2_000_000,
    "and the price of the new one",
  );
  assertEquals(authorizations, ["Bearer caller.jwt.value"], "read as the person who asks");
  served = null;
  assertEquals((await ask()).status, 500, "without a map there is no model to guess");
});

Deno.test("hosted publishable JSON map supports an explicit safe key name", () => {
  const env: Record<string, string> = {
    SUPABASE_PUBLISHABLE_KEYS: JSON.stringify({
      default: "sb_publishable_default_test",
      ai_agent: "sb_publishable_agent_test",
    }),
    AI_AGENT_SUPABASE_PUBLISHABLE_KEY_NAME: "ai_agent",
  };
  assertEquals(
    resolveSupabasePublishableKey((name) => env[name], "https://project.supabase.co"),
    "sb_publishable_agent_test",
    "configured hosted key is selected from the map",
  );
});

Deno.test("local Supabase alone may use the singular compatibility fallback", () => {
  const env: Record<string, string> = {
    SUPABASE_PUBLISHABLE_KEY: "sb_publishable_local_test",
  };
  assertEquals(
    resolveSupabasePublishableKey((name) => env[name], "http://127.0.0.1:54321"),
    "sb_publishable_local_test",
    "local fallback remains available",
  );
});

Deno.test("publishable key resolution fails closed for hosted fallback and invalid maps", () => {
  const cases: Array<[Record<string, string>, string]> = [
    [{ SUPABASE_PUBLISHABLE_KEY: "sb_publishable_legacy_test" }, "https://project.supabase.co"],
    [{
      SUPABASE_PUBLISHABLE_KEYS: "{",
      SUPABASE_PUBLISHABLE_KEY: "sb_publishable_local_test",
    }, "http://127.0.0.1:54321"],
    [{
      SUPABASE_PUBLISHABLE_KEYS: JSON.stringify({ default: "not-a-publishable-key" }),
    }, "https://project.supabase.co"],
    [{
      SUPABASE_PUBLISHABLE_KEYS: JSON.stringify({ named: "sb_publishable_named_test" }),
    }, "https://project.supabase.co"],
  ];
  for (const [env, url] of cases) {
    let rejected = false;
    try {
      resolveSupabasePublishableKey((name) => env[name], url);
    } catch (_) {
      rejected = true;
    }
    assert(rejected, "invalid or unavailable hosted key configuration is rejected");
  }
});

Deno.test("gateway timeout cannot outlive its 110 second durable lease", () => {
  let rejected = false;
  try {
    const env: Record<string, string> = {
      AI_AGENT_FAST_PROVIDER: "anthropic",
      AI_AGENT_DEEP_PROVIDER: "anthropic",
      AI_AGENT_VISION_PROVIDER: "anthropic",
      ANTHROPIC_API_KEY: "provider-key",
      SUPABASE_URL: "https://project.supabase.co",
      SUPABASE_PUBLISHABLE_KEYS: JSON.stringify({
        default: "sb_publishable_hosted_test",
      }),
      AI_AGENT_RUNTIME_ATTESTATION_KID: "runtime-test",
      AI_AGENT_RUNTIME_ATTESTATION_KEY_HEX: "11".repeat(32),
      AI_AGENT_RUNTIME_ATTESTATION_AUDIENCE: "supabase:projectref:assistant-runtime",
      AI_AGENT_AUDIT_HMAC_KEY: hmacKey,
      AI_AGENT_MODEL_PRICING_JSON: JSON.stringify({
        "claude-sonnet-5": {
          inputMicrousdPerMillionTokens: 1,
          outputMicrousdPerMillionTokens: 2,
        },
        "claude-opus-5": {
          inputMicrousdPerMillionTokens: 3,
          outputMicrousdPerMillionTokens: 4,
        },
      }),
      AI_AGENT_TIMEOUT_MS: "90001",
    };
    createProductionOptions((name) => env[name], fetch);
  } catch (_) {
    rejected = true;
  }
  assert(rejected, "timeout above the 90 second pilot ceiling fails at startup");
});

Deno.test("production output budget accepts 8192 and rejects 8193 at startup", () => {
  const env: Record<string, string> = {
    AI_AGENT_FAST_PROVIDER: "anthropic",
    AI_AGENT_DEEP_PROVIDER: "anthropic",
    AI_AGENT_VISION_PROVIDER: "anthropic",
    ANTHROPIC_API_KEY: "provider-key",
    SUPABASE_URL: "https://project.supabase.co",
    SUPABASE_PUBLISHABLE_KEYS: JSON.stringify({
      default: "sb_publishable_hosted_test",
    }),
    AI_AGENT_RUNTIME_ATTESTATION_KID: "runtime-test",
    AI_AGENT_RUNTIME_ATTESTATION_KEY_HEX: "11".repeat(32),
    AI_AGENT_RUNTIME_ATTESTATION_AUDIENCE: "supabase:projectref:assistant-runtime",
    AI_AGENT_AUDIT_HMAC_KEY: hmacKey,
    AI_AGENT_MODEL_PRICING_JSON: JSON.stringify({
      "claude-sonnet-5": {
        inputMicrousdPerMillionTokens: 1,
        outputMicrousdPerMillionTokens: 2,
      },
      "claude-opus-5": {
        inputMicrousdPerMillionTokens: 3,
        outputMicrousdPerMillionTokens: 4,
      },
    }),
    AI_AGENT_MAX_OUTPUT_TOKENS: "8192",
  };
  const accepted = createProductionOptions((name) => env[name], fetch);
  assertEquals(accepted.maxOutputTokens, 8192, "8192 remains the exact shared ceiling");
  env.AI_AGENT_MAX_OUTPUT_TOKENS = "8193";
  let rejected = false;
  try {
    createProductionOptions((name) => env[name], fetch);
  } catch (_) {
    rejected = true;
  }
  assert(rejected, "8193 fails before serving requests");
});

// ---------------------------------------------------------------------------
// La respuesta por partes (2026-12-05).

function streamingRequest(value: unknown, signal?: AbortSignal) {
  return new Request(endpoint, {
    method: "POST",
    headers: {
      origin,
      authorization: "Bearer opaque-jwt",
      "content-type": "application/json",
      "x-vinabike-ai-stream": "1",
    },
    body: JSON.stringify(value),
    signal,
  });
}

function parseServerSentEvents(raw: string): Array<{ event: string; data: unknown }> {
  return raw.split("\n\n").flatMap((block) => {
    const lines = block.split("\n").filter((line) => line && !line.startsWith(":"));
    const event = lines.find((line) => line.startsWith("event: "))?.slice(7);
    const data = lines.find((line) => line.startsWith("data: "))?.slice(6);
    return event && data ? [{ event, data: JSON.parse(data) as unknown }] : [];
  });
}

function streamingRouter(generate: AgentModelProvider["generate"]) {
  return new AgentProviderRouter({
    providers: [{ id: "openai", modelFor: () => "test-model", generate }],
    routes: {
      fast: { provider: "openai" },
      deep: { provider: "openai" },
      vision: { provider: "openai" },
      light: { provider: "openai" },
      frontier: { provider: "openai" },
    },
  });
}

Deno.test("CORS preflight permits asking for the streamed answer", async () => {
  const response = await handler(
    new Request(endpoint, { method: "OPTIONS", headers: { origin } }),
    options().value,
  );
  assert(
    response.headers.get("access-control-allow-headers")?.includes("x-vinabike-ai-stream"),
    "web clients may ask for the streamed answer",
  );
});

Deno.test("la respuesta por partes cuenta, escribe y termina con la misma respuesta", async () => {
  const setup = options();
  setup.value.providerRouter = streamingRouter((_request, _signal, observer) => {
    observer?.onTextDelta("Respuesta ");
    observer?.onTextDelta("verificada");
    return Promise.resolve({
      text: "Respuesta verificada",
      toolCalls: [],
      usage: { inputTokens: 3, outputTokens: 2, totalTokens: 5 },
      finishReason: "stop",
    });
  });
  const response = await handler(streamingRequest(body()), setup.value);
  assertEquals(response.status, 200, "the stream opens");
  assertEquals(
    response.headers.get("content-type"),
    "text/event-stream; charset=utf-8",
    "server-sent events",
  );
  assertEquals(response.headers.get("access-control-allow-origin"), origin, "CORS still applies");
  const raw = await response.text();
  assertEquals(parseServerSentEvents(raw), [
    { event: "status", data: { label: "Pensando…" } },
    { event: "reset", data: {} },
    { event: "text", data: { delta: "Respuesta " } },
    { event: "text", data: { delta: "verificada" } },
    {
      event: "result",
      data: {
        version: 1,
        threadId,
        runId,
        text: "Respuesta verificada",
        cards: [],
        status: "completed",
      },
    },
  ], "status, text, then the exact v1 response");
  assert(!raw.includes("openai"), "provider id stays private");
});

Deno.test("sin pedirla, la respuesta sigue siendo el JSON entero", async () => {
  const setup = options();
  let observed: unknown = "unset";
  setup.value.providerRouter = streamingRouter((_request, _signal, observer) => {
    observed = observer;
    return Promise.resolve({
      text: "Respuesta verificada",
      toolCalls: [],
      usage: { inputTokens: 3, outputTokens: 2, totalTokens: 5 },
      finishReason: "stop",
    });
  });
  const response = await handler(httpRequest(body()), setup.value);
  assertEquals(response.headers.get("content-type"), "application/json", "whole JSON");
  assertEquals((await response.json()).text, "Respuesta verificada", "same answer");
  assertEquals(observed, undefined, "nobody asks the provider to stream");
});

Deno.test("un rechazo antes de empezar sale con su estado HTTP aunque se pida por partes", async () => {
  const setup = options();
  const response = await handler(
    new Request(endpoint, {
      method: "POST",
      headers: { origin, "content-type": "application/json", "x-vinabike-ai-stream": "1" },
      body: JSON.stringify(body()),
    }),
    setup.value,
  );
  assertEquals(response.status, 401, "the session boundary keeps its status");
  assertEquals((await response.json()).code, "invalid_session", "and its JSON body");
  const duplicate = options();
  duplicate.store.lease = {
    ...duplicate.store.lease,
    runDisposition: "in_progress",
    replayed: true,
    leaseToken: null,
    fenceToken: null,
  };
  const conflict = await handler(streamingRequest(body()), duplicate.value);
  const events = parseServerSentEvents(await conflict.text());
  assertEquals(events, [{
    event: "error",
    data: {
      error: "Assistant request is already running",
      code: "run_in_progress",
      status: 409,
    },
  }], "a run-level failure is the same error, carried as the last event");
});

Deno.test("un error del proveedor por partes llega saneado", async () => {
  const setup = options();
  setup.value.providerRouter = streamingRouter((_request, _signal, observer) => {
    observer?.onTextDelta("Hola");
    return Promise.reject(
      new ProviderError("provider_rejected", 401, false, "authentication_error"),
    );
  });
  const raw = await (await handler(streamingRequest(body()), setup.value)).text();
  const events = parseServerSentEvents(raw);
  assertEquals(events.at(-1), {
    event: "error",
    data: {
      error: "AI provider is temporarily unavailable",
      code: "provider_rejected",
      status: 502,
    },
  }, "fixed code and message");
  assert(!raw.includes("401") && !raw.includes("authentication_error"), "upstream detail hidden");
});

Deno.test("si la app cierra la respuesta por partes, la corrida se cancela", async () => {
  const setup = options();
  let providerAborted = false;
  let markStarted!: () => void;
  const started = new Promise<void>((resolve) => markStarted = resolve);
  setup.value.providerRouter = streamingRouter((_request, signal) => {
    markStarted();
    return new Promise((_resolve, reject) => {
      signal.addEventListener("abort", () => {
        providerAborted = true;
        reject(new ProviderError("provider_unavailable", 503, false));
      }, { once: true });
    });
  });
  const completions: string[] = [];
  const complete = setup.store.complete.bind(setup.store);
  setup.store.complete = (input) => {
    completions.push(input.status);
    return complete(input);
  };
  const response = await handler(streamingRequest(body()), setup.value);
  const reader = response.body!.getReader();
  await started;
  await reader.cancel();
  for (let tick = 0; tick < 50 && completions.length === 0; tick++) {
    await new Promise((resolve) => setTimeout(resolve, 1));
  }
  assert(providerAborted, "the provider call is aborted");
  assertEquals(completions, ["cancelled"], "the run is closed as cancelled");
});

// ---------------------------------------------------------------------------
// Un pedido a la app en medio de la respuesta (2026-12-13).

function clientToolTurns(): AgentModelProvider["generate"] {
  let round = 0;
  return () => {
    round++;
    return Promise.resolve(
      round === 1
        ? {
          text: "",
          toolCalls: [{
            id: "call-1",
            name: "check_supplier_stock",
            arguments: { query: "motor sellado 118", suppliers: null },
          }],
          usage: { inputTokens: 3, outputTokens: 2, totalTokens: 5 },
          finishReason: "tool_calls" as const,
          continuationToken: "continuation-1",
        }
        : {
          text: "Respuesta verificada",
          toolCalls: [],
          usage: { inputTokens: 3, outputTokens: 2, totalTokens: 5 },
          finishReason: "stop" as const,
        },
    );
  };
}

function clientToolSetup() {
  const setup = options();
  setup.value.providerRouter = streamingRouter(clientToolTurns());
  const seen: Array<{ asked: string | null; deadlineAt: number | undefined }> = [];
  const services = setup.value.requestServices;
  setup.value.requestServices = (request: Request) => ({
    ...services(request),
    toolExecutor: {
      execute: (_call, _authority, _signal, context) => {
        const asked = context?.clientTools?.supports("supplier_store_browser")
          ? context.clientTools.request("supplier_store_browser", { query: "motor sellado 118" })
          : null;
        seen.push({ asked, deadlineAt: context?.deadlineAt });
        const outputText = JSON.stringify({ status: "verifiedEmpty", items: [] });
        return Promise.resolve({
          result: {
            authorityTenantId: tenantId,
            asOf: new Date().toISOString(),
            status: "verifiedEmpty" as const,
            items: [],
            resultCount: 0,
            hasMore: false,
            totalMatches: 0,
          },
          outputText,
          outputBytes: outputText.length,
          succeeded: true,
        });
      },
      workshopViewContext: () => Promise.reject(new Error("unexpected view context")),
    },
  });
  return { setup, seen };
}

Deno.test("la app que sabe leer portales recibe el pedido por la respuesta abierta", async () => {
  const { setup, seen } = clientToolSetup();
  const request = streamingRequest(body());
  request.headers.set("x-vinabike-ai-client-tools", "supplier_store_browser, otra_cosa");
  const before = Date.now();
  const response = await handler(request, setup.value);
  const events = parseServerSentEvents(await response.text());
  const asked = events.filter((event) => event.event === "client_tool");
  assertEquals(asked.length, 1, "one request to the app");
  const data = asked[0].data as { id: string; tool: string; input: unknown };
  assertEquals(data.tool, "supplier_store_browser", "the tool the app declared");
  assertEquals(data.input, { query: "motor sellado 118" }, "its input travels as is");
  assert(/^[0-9a-f-]{36}$/.test(data.id), "each request has its own id");
  assertEquals(seen[0].asked, data.id, "whoever asked knows the id to collect by");
  assert(
    seen[0].deadlineAt !== undefined && seen[0].deadlineAt >= before + 89_000 &&
      seen[0].deadlineAt <= Date.now() + 90_000,
    "the tool knows until when the whole answer may last",
  );
  assertEquals(events[events.length - 1].event, "result", "the answer still ends with its result");
});

Deno.test("sin declararlo, o sin la respuesta por partes, a la app no se le pide nada", async () => {
  const silent = clientToolSetup();
  const response = await handler(streamingRequest(body()), silent.setup.value);
  const events = parseServerSentEvents(await response.text());
  assertEquals(
    events.some((event) => event.event === "client_tool"),
    false,
    "an app that did not declare the tool is never asked",
  );
  assertEquals(silent.seen[0].asked, null, "the tool sees no bridge");

  const whole = clientToolSetup();
  const request = httpRequest(body());
  request.headers.set("x-vinabike-ai-client-tools", "supplier_store_browser");
  const entire = await handler(request, whole.setup.value);
  assertEquals(entire.status, 200, "the whole answer still works");
  assertEquals(whole.seen[0].asked, null, "without the stream there is nowhere to ask");
});

Deno.test("CORS preflight permits declaring the app tools", async () => {
  const response = await handler(
    new Request(endpoint, { method: "OPTIONS", headers: { origin } }),
    options().value,
  );
  assert(
    response.headers.get("access-control-allow-headers")?.includes("x-vinabike-ai-client-tools"),
    "a client may declare what it can do",
  );
});

Deno.test("sólo la app que dibuja tablas recibe una comparación en tabla", async () => {
  // 2026-12-14: las versiones anteriores dejaban una letra por línea, así que
  // al modelo se le prohibían; la nueva lo declara y ahí sí las usa.
  const instructionFor = async (
    headers: Record<string, string>,
    extra: Record<string, unknown> = {},
  ) => {
    const setup = options();
    let instruction = "";
    const provider: AgentModelProvider = {
      id: "openai",
      modelFor: () => "test-model",
      generate: (request) => {
        instruction = request.systemInstruction;
        return Promise.resolve({
          text: "Respuesta verificada",
          toolCalls: [],
          usage: { inputTokens: 3, outputTokens: 2, totalTokens: 5 },
          finishReason: "stop",
        });
      },
    };
    setup.value.providerRouter = new AgentProviderRouter({
      providers: [provider],
      routes: {
        fast: { provider: "openai" },
        deep: { provider: "openai" },
        vision: { provider: "openai" },
        light: { provider: "openai" },
        frontier: { provider: "openai" },
      },
    });
    const request = httpRequest(body(extra));
    for (const [name, value] of Object.entries(headers)) request.headers.set(name, value);
    const response = await handler(request, setup.value);
    assertEquals(response.status, 200, "the turn completes");
    return instruction;
  };
  const allows = (instruction: string) => instruction.includes("usa UNA tabla Markdown");
  const forbids = (instruction: string) => instruction.includes("NUNCA uses tablas Markdown");

  const before = await instructionFor({});
  assert(forbids(before) && !allows(before), "an app that cannot draw one never gets one");
  const now = await instructionFor({ "x-vinabike-ai-tables": "1" });
  assert(allows(now) && !forbids(now), "the app that draws them may get one");
  // El Asistente de compras dibuja su respuesta en otra parte.
  const purchasing = await instructionFor({ "x-vinabike-ai-tables": "1" }, {
    viewContext: { kind: "intelligent_purchasing", jobIds: [], truncated: false },
  });
  assert(forbids(purchasing) && !allows(purchasing), "the purchasing workspace stays in prose");

  const preflight = await handler(
    new Request(endpoint, { method: "OPTIONS", headers: { origin } }),
    options().value,
  );
  for (const header of ["x-vinabike-ai-tables", "x-vinabike-ai-pieces"]) {
    assert(
      preflight.headers.get("access-control-allow-headers")?.includes(header),
      `the web app may send ${header}`,
    );
  }

  // Las piezas: sólo las que esa app dice que dibuja, y nunca en Compras.
  const pieces = { "x-vinabike-ai-pieces": "opciones, grafico, desconocida" };
  const drawn = await instructionFor(pieces);
  assert(drawn.includes("```opciones") && drawn.includes("```grafico"), "it offers what it draws");
  assert(!drawn.includes("scope=to_order la app muestra"), "and nothing it did not name");
  assert(!before.includes("```opciones"), "an older app is never told about them");
  assert(
    ![drawn, before].some((instruction) => instruction.includes("termina con UNA pregunta corta")),
    "neither client requires an extra closing question",
  );
  assert(
    !(await instructionFor(pieces, {
      viewContext: { kind: "intelligent_purchasing", jobIds: [], truncated: false },
    })).includes("```opciones"),
    "the purchasing workspace draws its own cards",
  );
});
