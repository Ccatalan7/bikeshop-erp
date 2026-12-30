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

// «¿Puedo comprar esto?» (2026-12-17). Lo que hay y lo que viene por pagar es una cosa; cuánto comprar sale
// del registro de compras y de lo que entra este mes (2026-12-29). Lo que la cartola todavía no puede traer va
// descontado y con su nombre. Todo aquí es inventado.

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
    notOnStatementTotal: 60000,
    available: 369000,
    weeklyWages: 100000,
    month: "2026-12",
    monthIncome: 1400000,
    monthIncomeExpected: 2700000,
    monthBought: 230000,
    monthOrdered: 97000,
    purchaseShare: 25,
    monthBudget: 675000,
    monthLeft: 348000,
    nextMonthBudget: 650000,
    purchasesByMonth: ["2026-11|2500000|650000|26", "2026-12|1400000|230000|16"],
    season: ["2027-01|-20"],
    coming: ["2026-12-20|Contador|10000", "2026-12-21|Sueldos, cada lunes|100000|estimado"],
    notOnStatement: ["2026-12-13|Seguro|60000"],
    notSeenPaid: ["2026-11-20|IVA de octubre|20000|estimado"],
    spend: null,
    spendState: null,
    spendLeaves: null,
    ...overrides,
  };
}
const afterBuying = (spend: number, more: JsonObject = {}) =>
  funds({
    spend,
    spendState: spend <= 348000 ? "fits" : "over",
    spendLeaves: 348000 - spend,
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
  assertEquals(calls, [{ name: "assistant_available_funds_v3", parameters: { p_spend: 50000 } }]);
  assertEquals(execution.succeeded, true);
  const seen = JSON.parse(execution.outputText).items[0];
  assertEquals([seen.spendState, seen.spendLeaves], ["fits", 298000]);
  assertEquals(seen.purchasesByMonth[0], "2026-11|2500000|650000|26");
  assertEquals(seen.coming[1], "2026-12-21|Sueldos, cada lunes|100000|estimado");
  assertEquals(
    [seen.available, seen.notOnStatement],
    [369000, ["2026-12-13|Seguro|60000"]],
    "what the statement cannot show yet is taken off, by name",
  );
  assertEquals((await ask(funds())).execution.succeeded, true, "without an amount");
  assertEquals(
    (await ask(funds({ cashCountedOn: null, bankStatementThrough: null }))).execution.succeeded,
    true,
    "a shop that never counted its cash nor loaded a statement",
  );
  const over = (await ask(afterBuying(400000), 400000)).execution;
  assertEquals(
    [over.succeeded, JSON.parse(over.outputText).items[0].spendLeaves],
    [true, -52000],
    "over the budget by that much",
  );
  const noHistory = {
    purchaseShare: null,
    monthBudget: null,
    monthLeft: null,
    nextMonthBudget: null,
  };
  assertEquals(
    (await ask(funds({ ...noHistory, purchasesByMonth: [], spend: 50000 }), 50000)).execution
      .succeeded,
    true,
    "without a history of purchases there is nothing to judge it with",
  );
});

Deno.test("a figure that does not add up, or that answers another amount, is refused", async () => {
  const refused = async (item: JsonObject, spend: JsonValue = null) =>
    (await ask(item, spend)).execution.succeeded === false;
  assertEquals(await refused(funds({ total: 500000 })), true, "the parts make the total");
  assertEquals(
    await refused(funds({ available: 429000 })),
    true,
    "what has not shown is taken off",
  );
  assertEquals(await refused(afterBuying(60000), 50000), true, "judged with another amount");
  assertEquals(await refused(funds(), 50000), true, "asked about a purchase and got no answer");
  assertEquals(await refused(afterBuying(50000)), true, "answered one nobody asked about");
  assertEquals(
    await refused(afterBuying(50000, { spendState: "over" }), 50000),
    true,
    "a purchase that fits is not over the budget",
  );
  assertEquals(await refused(afterBuying(50000, { spendLeaves: 1 }), 50000), true, "what is left");
  assertEquals(await refused(funds({ monthLeft: 400000 })), true, "bought and ordered are spent");
  assertEquals(await refused(funds({ purchaseShare: null })), true, "half a budget");
  assertEquals(await refused(funds({ month: "2026-13" })), true, "not a month");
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
  assertStringIncludes(tool.description, "di `available`");
  assertStringIncludes(tool.description, "sin preguntar si se pagaron");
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
    finishAnswerPieces("Hay $369.000.", knows, evidence(null)),
    "Hay $369.000.\n\n```disponible\n```",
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
