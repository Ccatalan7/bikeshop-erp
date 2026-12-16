import { assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import type { AgentAuthority, JsonObject, JsonValue } from "./contracts.ts";
import { agentToolStatusLabel } from "./run_events.ts";
import { createSupabaseAgentToolExecutor } from "./tool_executor.ts";
import { createDefaultAgentToolRegistry } from "./tool_registry.ts";

// Si el negocio gana o pierde (2026-12-16). Un análisis financiero con todas las
// cifras bien decía que la caja estaba sana: nada restaba el arriendo ni los
// sueldos, ni decía hasta qué día llegaban los libros. Todo aquí es inventado.

const tenantId = "22222222-2222-4222-8222-222222222222";
const authority: AgentAuthority = {
  userId: "11111111-1111-4111-8111-111111111111",
  tenantId,
  role: "admin",
  permissions: {},
  capabilities: ["ai.read.operational", "ai.read.accounting"],
  authorityFingerprint: "a".repeat(64),
};

const books: JsonObject = {
  invoicedSamePointLastMonth: 900000,
  collectedSamePointLastMonth: 1200000,
  unbookedCosts: 2400000,
  bankStatementThrough: "2026-07-31",
  lastCardDepositOn: "2026-07-20",
  cardDepositsPending: 3000000,
  owedByBikesInWorkshop: 150000,
  quotesAwaiting: 1,
  quotesAwaitingAmount: 80000,
  idleStockProducts: 40,
  idleStockCost: 500000,
};
const blank = Object.fromEntries(Object.keys(books).map((key) => [key, null])) as JsonObject;

function month(overrides: JsonObject = {}, first = true): JsonObject {
  return {
    month: "2026-10",
    through: "2026-10-16",
    partial: true,
    invoiced: 1000000,
    collected: 900000,
    netSales: 900000,
    goodsCost: 300000,
    rent: 150000,
    rentSource: "estimated",
    wages: 400000,
    wagesSource: "estimated",
    otherExpenses: 70000,
    result: -20000,
    stockCorrections: -600000,
    ...(first ? books : blank),
    ...overrides,
  };
}
const september = month({ month: "2026-09", through: "2026-09-30", partial: false }, false);

async function ask(items: JsonValue[], months: JsonValue = 4) {
  const calls: { name: string; parameters: JsonObject }[] = [];
  const execution = await createSupabaseAgentToolExecutor({
    rpc: (name: string, parameters: JsonObject) => {
      calls.push({ name, parameters });
      return Promise.resolve({
        authorityTenantId: tenantId,
        asOf: "2026-10-16T18:00:00Z",
        status: items.length ? "success" : "verifiedEmpty",
        items,
        resultCount: items.length,
        hasMore: false,
        totalMatches: items.length,
      });
    },
    // deno-lint-ignore no-explicit-any
  } as any).execute(
    { id: "1", name: "analyze_business_result", arguments: { months } as JsonObject },
    authority,
    new AbortController().signal,
  );
  return { execution, calls };
}

Deno.test("the result of each month reaches the model with where its parts come from", async () => {
  const { execution, calls } = await ask([month(), september]);
  assertEquals(execution.succeeded, true);
  assertEquals(calls, [{ name: "assistant_business_result_v1", parameters: { p_months: 4 } }]);
  const visible = JSON.parse(execution.outputText);
  assertEquals(
    visible.items.map((item: JsonObject) => [item.month, item.result, item.rentSource]),
    [
      ["2026-10", -20000, "estimated"],
      ["2026-09", -20000, "estimated"],
    ],
  );
  assertEquals(visible.items[0].bankStatementThrough, "2026-07-31");
  // Un taller que nunca cargó una cartola ni tiene máquina de tarjetas.
  const bare = month({ bankStatementThrough: null, lastCardDepositOn: null });
  assertEquals((await ask([bare])).execution.succeeded, true);
});

Deno.test("a result that does not add up, or a date it cannot read, is never shown", async () => {
  for (
    const broken of <JsonObject[]> [
      { result: 280000 },
      { rentSource: "guess" },
      { month: "octubre" },
      { through: "16 de octubre" },
      { bankStatementThrough: "julio" },
      { unbookedCosts: null },
    ]
  ) {
    assertEquals((await ask([month(broken)])).execution.succeeded, false, JSON.stringify(broken));
  }
  // Los libros van una sola vez, y sólo el primero puede ir a medias.
  assertEquals((await ask([month(), month({ month: "2026-09" })])).execution.succeeded, false);
  assertEquals(
    (await ask([month(), month({ month: "2026-09" }, false)])).execution.succeeded,
    false,
  );
});

Deno.test("only whole months within reach are asked", async () => {
  for (const months of [0, 7, 2.5, "4"]) {
    const { execution, calls } = await ask([month()], months);
    assertEquals([execution.succeeded, calls.length], [false, 0], String(months));
  }
});

Deno.test("only who reads the books gets it, and it is where a financial analysis starts", () => {
  const registry = createDefaultAgentToolRegistry();
  const tools = (capabilities: AgentAuthority["capabilities"]) =>
    registry.advertisedFor({ ...authority, role: "employee", capabilities });
  const named = (name: string) =>
    tools(["ai.read.operational", "ai.read.sales", "ai.read.accounting"])
      .find((tool) => tool.name === name)!.description;
  assertEquals(
    tools(["ai.read.operational", "ai.read.sales"]).some((tool) =>
      tool.name === "analyze_business_result"
    ),
    false,
  );
  assertStringIncludes(named("analyze_business_result"), "PRIMERO para un análisis financiero");
  assertStringIncludes(named("analyze_business_result"), "nadie puede decir cuánta plata hay");
  // Las otras dos dicen qué no se puede concluir con lo que traen.
  assertStringIncludes(named("analyze_cash_and_receivables"), "si la caja está bien ni mal");
  assertStringIncludes(named("analyze_cash_and_receivables"), "no lo sumes aparte");
  assertStringIncludes(
    named("get_business_snapshot"),
    "no los llames «esperando que el cliente apruebe»",
  );
  assertEquals(agentToolStatusLabel("analyze_business_result"), "Sacando la cuenta del mes…");
});
