import { assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import {
  type AnswerPiece,
  AnswerPieceEvidence,
  answerPiecesRule,
  finishAnswerPieces,
  withoutPieceData,
} from "./answer_pieces.ts";
import type {
  AgentAuthority,
  AgentToolResultEnvelope,
  JsonObject,
  JsonValue,
} from "./contracts.ts";
import { agentToolStatusLabel } from "./run_events.ts";
import { createSupabaseAgentToolExecutor } from "./tool_executor.ts";
import { createDefaultAgentToolRegistry } from "./tool_registry.ts";

// «¿Puedo comprar esto?» (2026-12-17). El asistente sólo tenía el saldo de los
// libros, que no sabe del IVA ni de los sueldos del lunes. Todo aquí es inventado.

const tenantId = "22222222-2222-4222-8222-222222222222";
const authority: AgentAuthority = {
  userId: "11111111-1111-4111-8111-111111111111",
  tenantId,
  role: "admin",
  permissions: {},
  capabilities: ["ai.read.operational", "ai.read.accounting"],
  authorityFingerprint: "a".repeat(64),
};

function funds(overrides: JsonObject = {}): JsonObject {
  return {
    total: 429000,
    cash: 100000,
    cashCountedOn: "2026-12-16",
    bank: 280000,
    bankStatementThrough: "2026-12-16",
    cardsToArrive: 49000,
    takenToBankNotArrived: 30000,
    weeklyPurchases: 41000,
    through: "2027-01-10",
    usualWeeklyPurchases: 90000,
    usualWeeklySales: 510000,
    weeklyWages: 100000,
    shortBy: null,
    season: ["2027-01|-20"],
    coming: ["2026-12-20|Contador|10000", "2026-12-21|Sueldos, cada lunes|100000|estimado"],
    notSeenPaid: ["2026-11-20|IVA de octubre|20000|estimado"],
    spend: null,
    spendState: null,
    spendLeaves: null,
    spendLeavesOn: null,
    weeklyPurchasesAfterSpend: null,
    ...overrides,
  };
}
const afterBuying = (spend: number, more: JsonObject = {}) =>
  funds({
    spend,
    spendState: "enough",
    spendLeaves: 197000,
    spendLeavesOn: "2027-01-10",
    weeklyPurchasesAfterSpend: 32000,
    ...more,
  });

async function ask(item: JsonObject, spend: JsonValue = null) {
  const calls: { name: string; parameters: JsonObject }[] = [];
  const execution = await createSupabaseAgentToolExecutor({
    rpc: (name: string, parameters: JsonObject) => {
      calls.push({ name, parameters });
      return Promise.resolve({
        authorityTenantId: tenantId,
        asOf: "2026-12-17T14:00:00Z",
        status: "success",
        items: [item],
        resultCount: 1,
        hasMore: false,
        totalMatches: 1,
      });
    },
    // deno-lint-ignore no-explicit-any
  } as any).execute(
    { id: "1", name: "check_available_funds", arguments: { spend } as JsonObject },
    authority,
    new AbortController().signal,
  );
  return { execution, calls };
}

Deno.test("what there is, what is coming and whether a purchase fits reach the model", async () => {
  const { execution, calls } = await ask(afterBuying(50000), 50000);
  assertEquals(calls, [{ name: "assistant_available_funds_v1", parameters: { p_spend: 50000 } }]);
  assertEquals(execution.succeeded, true);
  const seen = JSON.parse(execution.outputText).items[0];
  assertEquals([seen.spendState, seen.weeklyPurchasesAfterSpend], ["enough", 32000]);
  assertEquals(seen.coming[1], "2026-12-21|Sueldos, cada lunes|100000|estimado");
  assertEquals((await ask(funds())).execution.succeeded, true, "without an amount");
  assertEquals(
    (await ask(funds({ cashCountedOn: null, bankStatementThrough: null }))).execution.succeeded,
    true,
    "a shop that never counted its cash nor loaded a statement",
  );
});

Deno.test("a figure that does not add up, or that answers another amount, is refused", async () => {
  const refused = async (item: JsonObject, spend: JsonValue = null) =>
    (await ask(item, spend)).execution.succeeded === false;
  assertEquals(await refused(funds({ total: 500000 })), true, "the parts make the total");
  assertEquals(await refused(afterBuying(60000), 50000), true, "judged with another amount");
  assertEquals(await refused(funds(), 50000), true, "asked about a purchase and got no answer");
  assertEquals(await refused(afterBuying(50000)), true, "answered one nobody asked about");
  assertEquals(
    await refused(afterBuying(50000, { spendState: "tight" }), 50000),
    true,
    "what is left each week only exists when it fits",
  );
  assertEquals(await refused(funds({ coming: "2026-12-20|Contador|10000" })), true, "not a list");
});

Deno.test("the amount is a whole number of pesos, and nothing else reaches the base", async () => {
  for (const spend of [0, -5, 1.5, 100_000_000, "50000"] as JsonValue[]) {
    const { execution, calls } = await ask(afterBuying(50000), spend);
    assertEquals([execution.succeeded, calls.length], [false, 0], String(spend));
  }
});

Deno.test("only who reads the books is offered it, and it says when to use it", () => {
  const registry = createDefaultAgentToolRegistry();
  const offered = (capabilities: AgentAuthority["capabilities"]) =>
    registry.advertisedFor({ ...authority, role: "employee", capabilities });
  const tool = offered(["ai.read.operational", "ai.read.accounting"])
    .find((one) => one.name === "check_available_funds")!;
  assertStringIncludes(tool.description, "puedo comprar esto");
  assertStringIncludes(tool.description, "no lo des por deuda");
  assertEquals(
    offered(["ai.read.operational"]).some((one) => one.name === "check_available_funds"),
    false,
  );
  assertEquals(agentToolStatusLabel("check_available_funds"), "Viendo cuánto hay y qué viene…");
});

function evidence(spend: number | null): AnswerPieceEvidence {
  const found = new AnswerPieceEvidence();
  const items = [spend === null ? funds() : afterBuying(spend)];
  found.record(
    "check_available_funds",
    { status: "success", items } as unknown as AgentToolResultEnvelope,
    { spend },
    JSON.stringify(items),
  );
  return found;
}

Deno.test("the app draws the account under the answer, with the amount asked about", () => {
  const knows = new Set<AnswerPiece>(["opciones", "disponible"]);
  assertEquals(
    finishAnswerPieces("Alcanza.", knows, evidence(50000)),
    "Alcanza.\n\n```disponible\n50000\n```",
  );
  assertEquals(
    finishAnswerPieces("Hay $429.000.", knows, evidence(null)),
    "Hay $429.000.\n\n```disponible\n```",
  );
  assertEquals(
    finishAnswerPieces("Alcanza.", new Set<AnswerPiece>(["opciones"]), evidence(50000)),
    "Alcanza.",
    "an app that does not know it gets only the words",
  );
  assertEquals(
    finishAnswerPieces("Hola.\n```disponible\n999\n```", knows, new AnswerPieceEvidence()),
    "Hola.",
    "the model cannot put one by itself",
  );
  assertEquals(withoutPieceData("Alcanza.\n\n```disponible\n50000\n```"), "Alcanza.");
  assertStringIncludes(answerPiecesRule(knows), "check_available_funds");
  assertEquals(answerPiecesRule(new Set(["opciones"])).includes("check_available_funds"), false);
});
