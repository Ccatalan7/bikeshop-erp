// Citar registros (20261223010000): lo citado llega resuelto, sin ids, con las
// referencias opacas de siempre, y un fallo no bota la pregunta.
import type {
  AgentAuthority,
  AgentGatewayRequest,
  AgentProviderRequest,
  AgentProviderTurn,
  AgentToolCall,
} from "./contracts.ts";
import { citedContext, parseCitedRecords } from "./cited_records.ts";
import { InvestigationEvidence } from "./data_tools.ts";
import { AgentPricingCatalog } from "./pricing.ts";
import { AgentProviderRouter } from "./providers/provider.ts";
import {
  type AgentRunLease,
  type AgentRunStore,
  createSupabaseAgentRunStore,
} from "./run_store.ts";
import type { AgentRpcClient } from "./supabase_user_data.ts";
import { executeAgentRun } from "./runtime.ts";
import { SearchPrivacy } from "./search_privacy.ts";
import type { AgentToolExecutor } from "./tool_executor.ts";
import { createDefaultAgentToolRegistry } from "./tool_registry.ts";
import { parseGatewayRequest } from "../../ai-agent-gateway/index.ts";

const tenantId = "22222222-2222-4222-8222-222222222222";
const jobId = "99999999-9999-4999-8999-999999999991";
const invoiceId = "99999999-9999-4999-8999-999999999992";
const requestId = "55555555-5555-4555-8555-555555555555";

function assert(condition: unknown, message: string): asserts condition {
  if (!condition) throw new Error(message);
}

const item = (source: string, kind: string, id: string, label: string, facts: object) => ({
  kind,
  id,
  source,
  available: true,
  label,
  facts,
});
const job = item("cited", "workshopJob", jobId, "Trabajo PG-00764", {
  number: "PG-00764",
  customer: "Rosalía Inventada",
});
const invoice = item("earlier", "salesInvoice", invoiceId, "Factura FV-00012", {
  number: "FV-00012",
  total: 45990,
  balance: 45990,
});
const answer = (...items: object[]) => ({ authorityTenantId: tenantId, items });

const base = {
  version: 1,
  clientRequestId: requestId,
  modelRole: "fast",
  message: "revisa el Trabajo PG-00764",
  viewContext: { kind: "none", jobIds: [], truncated: false },
};

Deno.test("references are optional, closed and never repeated", () => {
  assert(!("references" in parseGatewayRequest(base)), "an older app sends nothing new");
  const parsed = parseGatewayRequest({
    ...base,
    references: [{ kind: "workshopJob", id: jobId.toUpperCase() }],
  });
  assert(parsed.references?.[0].id === jobId, "the id is normalized");
  for (
    const references of [
      [],
      "PG-764",
      [{ kind: "payroll", id: jobId }],
      [{ kind: "workshopJob", id: "PG-764" }],
      [{ kind: "workshopJob", id: jobId, label: "Trabajo" }],
      [{ kind: "workshopJob", id: jobId }, { kind: "workshopJob", id: jobId }],
      Array.from({ length: 9 }, () => ({ kind: "customer", id: crypto.randomUUID() })),
    ]
  ) {
    let refused = false;
    try {
      parseGatewayRequest({ ...base, references });
    } catch (_) {
      refused = true;
    }
    assert(refused, `refused: ${JSON.stringify(references)}`);
  }
});

Deno.test("the database answer is closed and belongs to the shop", () => {
  assert(parseCitedRecords(answer(job), tenantId)?.length === 1, "valid");
  assert(parseCitedRecords(answer(job), crypto.randomUUID()) === null, "another shop");
  assert(parseCitedRecords(answer({ ...job, facts: null }), tenantId) === null, "no facts");
  assert(parseCitedRecords(answer({ ...job, kind: "payroll" }), tenantId) === null, "kind");
});

Deno.test("the model sees the record and an opaque reference, never an id", () => {
  const records = parseCitedRecords(
    answer(job, invoice, { ...job, id: invoiceId, available: false, label: null, facts: null }),
    tenantId,
  );
  const context = citedContext(records);
  const text = context.messages[0].text;
  assert(!text.includes(jobId) && !text.includes(invoiceId), "no business id");
  assert(context.entityReferences.length === 1, "only the job has a tool reference");
  assert(text.includes(`"jobRef":"${context.entityReferences[0].ref}"`), "its jobRef is shown");
  assert(context.entityReferences[0].entityId === jobId, "and it resolves on the server");
  assert(text.includes('"available":false'), "a record out of reach says so");
});

Deno.test("an internal link written in a note does not carry its id to the model", () => {
  const noted = {
    ...job,
    facts: { clientRequest: `ver https://erp.example/taller/pegas/${invoiceId} y llamar` },
  };
  const context = citedContext(parseCitedRecords(answer(noted), tenantId));
  const [shown] = JSON.parse(context.messages[0].text.split("\n")[1]).data;
  assert(
    shown.facts.clientRequest === "ver https://erp.example/taller/pegas/… y llamar",
    "the note without the id",
  );
  assert(shown.jobRef === context.entityReferences[0].ref, "its own reference is untouched");
});

Deno.test("what does not fit loses its details from the oldest", () => {
  const long = "x".repeat(20_000);
  const context = citedContext(
    parseCitedRecords(
      answer(
        { ...job, facts: { clientRequest: long } },
        { ...invoice, facts: { notes: long } },
      ),
      tenantId,
    ),
  );
  const data = JSON.parse(context.messages[0].text.split("\n")[1]).data;
  assert(data[0].facts.clientRequest === long, "what was just cited stays whole");
  assert(
    data[1].facts === null && data[1].label === "Factura FV-00012",
    "the old one keeps its name",
  );
});

Deno.test("a cited person and a cited balance never leave to a public search", () => {
  const privacy = new SearchPrivacy();
  const person = item("cited", "customer", jobId, "Cliente Rosalía Inventada", {
    name: "Rosalía Inventada",
  });
  privacy.remember(
    "cited_records",
    citedContext(parseCitedRecords(answer(person, invoice), tenantId)).facts,
  );
  assert(privacy.rejection("neumático Rosalía", "web"), "the name is private");
  assert(privacy.rejection("cadena 45990", "web"), "the balance is private");
  assert(!privacy.rejection("cadena 11 velocidades", "web"), "a public search still goes out");
});

Deno.test("a figure read now is not an old figure of the thread", () => {
  const messages = [{ role: "assistant" as const, text: "La factura es de $45.990." }];
  assert(new InvestigationEvidence(messages, null).review("Son $45.990."), "without citing it");
  assert(
    !new InvestigationEvidence(messages, null, [{ total: 45990 }]).review("Son $45.990."),
    "citing it, it was read in this turn",
  );
});

const lease: AgentRunLease = {
  authorityTenantId: tenantId,
  actorUserId: "11111111-1111-4111-8111-111111111111",
  authorityFingerprint: "a".repeat(64),
  threadId: "33333333-3333-4333-8333-333333333333",
  runId: "44444444-4444-4444-8444-444444444444",
  runStatus: "running",
  runDisposition: "claimed",
  terminalErrorCode: null,
  replayed: false,
  leaseToken: "66666666-6666-4666-8666-666666666666",
  fenceToken: 1,
  canonicalSummary: null,
  canonicalMessages: [{ role: "user", content: base.message }],
  terminalResponse: null,
  nextProviderAttemptNo: 1,
  nextToolOrdinal: 1,
};

async function run(turnReferences: AgentRunStore["turnReferences"], cites = true) {
  const requests: AgentProviderRequest[] = [];
  const executed: AgentToolCall[] = [];
  const store: AgentRunStore = {
    begin: () => Promise.resolve(lease),
    heartbeat: () => Promise.resolve({ cancelRequested: false }),
    turnReferences,
    recordProviderAttempt: () => Promise.resolve(),
    recordToolReceipt: () => Promise.resolve(),
    complete: (input) =>
      Promise.resolve({
        threadId: lease.threadId,
        runId: lease.runId,
        runStatus: input.status,
        terminalErrorCode: null,
        response: { content: input.content!, cards: [] },
      }),
  };
  const request: AgentGatewayRequest = {
    ...parseGatewayRequest({
      ...base,
      ...(cites ? { references: [{ kind: "workshopJob", id: jobId }] } : {}),
    }),
  };
  const authority: AgentAuthority = {
    userId: lease.actorUserId,
    tenantId,
    role: "admin",
    permissions: {},
    capabilities: ["ai.read.operational"],
    authorityFingerprint: lease.authorityFingerprint,
  };
  await executeAgentRun(request, authority, {
    providerRouter: new AgentProviderRouter({
      providers: [{
        id: "openai",
        modelFor: () => "gpt-test-exact",
        generate(input: AgentProviderRequest): Promise<AgentProviderTurn> {
          requests.push({ ...input, messages: [...input.messages] });
          const usage = { inputTokens: 1, outputTokens: 1, totalTokens: 2 };
          const cited = input.messages.find((one) => one.text.includes("cited_records"));
          const jobRef = /"jobRef":"([^"]+)"/.exec(cited?.text ?? "")?.[1];
          return Promise.resolve(
            jobRef && requests.length === 1
              ? {
                text: "",
                toolCalls: [{
                  id: "call-1",
                  name: "get_workshop_job_context",
                  arguments: { jobRef },
                }],
                usage,
                finishReason: "tool_calls",
                continuationToken: "next",
              }
              : { text: "Listo.", toolCalls: [], usage, finishReason: "stop" },
          );
        },
      }],
      routes: Object.fromEntries(
        ["fast", "deep", "vision", "light", "frontier"].map((role) => [role, {
          provider: "openai",
        }]),
      ) as never,
    }),
    toolRegistry: createDefaultAgentToolRegistry(),
    toolExecutor: {
      execute(call: AgentToolCall) {
        executed.push(call);
        const result = {
          authorityTenantId: tenantId,
          asOf: "2026-12-23T00:00:00Z",
          status: "verifiedEmpty" as const,
          items: [],
          resultCount: 0,
          hasMore: false,
          totalMatches: 0,
        };
        return Promise.resolve({ result, outputText: "{}", outputBytes: 2, succeeded: true });
      },
      workshopViewContext: () => Promise.reject(new Error("unused")),
    } as AgentToolExecutor,
    runStore: store,
    auditHmacKey: "k".repeat(64),
    pricingCatalog: AgentPricingCatalog.parse(JSON.stringify({
      "gpt-test-exact": {
        inputMicrousdPerMillionTokens: 1,
        outputMicrousdPerMillionTokens: 1,
      },
    })),
  }, new AbortController().signal);
  return { requests, executed };
}

Deno.test("the assistant goes straight to the cited job", async () => {
  const { requests, executed } = await run(() =>
    Promise.resolve(parseCitedRecords(answer(job), tenantId)!)
  );
  assert(executed.length === 1 && executed[0].arguments.jobId === jobId, "read by its real id");
  assert(!JSON.stringify(requests).includes(jobId), "the id never reaches the model");
  assert(requests[0].systemInstruction.includes("REGISTROS CITADOS"), "and it knows what they are");
});

Deno.test("if the citation cannot be read the question goes on and says so", async () => {
  const failed = () => Promise.reject(new Error("down"));
  const cited = await run(failed);
  assert(
    cited.requests[0].messages.some((one) =>
      one.text.includes('"source":"cited_records","completeness":"unavailable"')
    ),
    "the model knows it was not opened",
  );
  // «#764» escrito a mano o «¿y esa factura?» no traen nada elegido, y dependen
  // de lo mismo.
  const written = await run(failed, false);
  assert(
    written.requests[0].messages.some((one) =>
      one.text.includes('"source":"cited_records","completeness":"unavailable"')
    ),
    "also when nothing was chosen",
  );
  const plain = await run(() => Promise.resolve([]), false);
  assert(
    !JSON.stringify(plain.requests[0].messages).includes("cited_records"),
    "a message that cites nothing carries nothing new",
  );
});

Deno.test("citing does not change the beginning Claude keeps cached", async () => {
  const cited = await run(() => Promise.resolve(parseCitedRecords(answer(job), tenantId)!));
  const plain = await run(() => Promise.resolve([]), false);
  assert(
    cited.requests[0].systemInstruction === plain.requests[0].systemInstruction,
    "one set of instructions for every conversation",
  );
});

Deno.test("a base that never answers does not hold the question", async () => {
  let aborted = false;
  const never = {
    rpc: (_name: string, _args: unknown, signal: AbortSignal) =>
      new Promise((_, reject) =>
        signal.addEventListener("abort", () => {
          aborted = true;
          reject(signal.reason);
        })
      ),
  } as unknown as AgentRpcClient;
  const store = createSupabaseAgentRunStore(never, never);
  let failed = false;
  try {
    await store.turnReferences!({ lease, references: [] }, new AbortController().signal);
  } catch (_) {
    failed = true;
  }
  assert(failed && aborted, "it gives up on its own");
});
