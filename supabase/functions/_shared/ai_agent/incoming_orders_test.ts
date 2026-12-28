import { assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import type { AgentAuthority, JsonObject, JsonValue } from "./contracts.ts";
import { agentToolStatusLabel } from "./run_events.ts";
import { createSupabaseAgentToolExecutor } from "./tool_executor.ts";
import { createDefaultAgentToolRegistry } from "./tool_registry.ts";

// Lo que viene en camino (2026-12-16). El asistente recomendaba pedir 23
// cadenas con 13 ya en el transporte: la compra se había hecho en el portal del
// proveedor y para el ERP no existía. Todo lo de aquí es inventado.

const tenantId = "22222222-2222-4222-8222-222222222222";
const authority: AgentAuthority = {
  userId: "11111111-1111-4111-8111-111111111111",
  tenantId,
  role: "admin",
  permissions: {},
  capabilities: ["ai.read.operational", "ai.read.purchases"],
  authorityFingerprint: "a".repeat(64),
};

function order(overrides: JsonObject = {}): JsonObject {
  return {
    entityId: "33333333-3333-4333-8333-333333333333",
    supplierName: "Distribuidora Valle",
    orderNumber: "9001",
    state: "shipping",
    orderedOn: "2026-12-10",
    shippedOn: "2026-12-15",
    arrivedOn: null,
    expectedOn: "2026-12-18",
    expectedBy: "2026-12-21",
    carrier: "Transporte Prueba",
    freightNumber: "285000001",
    freightDue: 9000,
    total: 50000,
    purchaseRegistered: false,
    noNewsForAMonth: false,
    linesComplete: true,
    lineCount: 2,
    lines: [
      "10 × Cadena 6 vel · stock hoy -1 · $2.990 neto c/u",
      "50 × Cable de cambio · sin ficha en el ERP · $120 neto c/u",
    ],
    ...overrides,
  };
}

async function list(items: JsonValue[], limit = 10) {
  const calls: { name: string; parameters: JsonObject }[] = [];
  const execution = await createSupabaseAgentToolExecutor({
    rpc: (name: string, parameters: JsonObject) => {
      calls.push({ name, parameters });
      return Promise.resolve({
        authorityTenantId: tenantId,
        asOf: "2026-12-16T12:00:00Z",
        status: items.length ? "success" : "verifiedEmpty",
        items,
        resultCount: items.length,
        hasMore: false,
        totalMatches: items.length,
      });
    },
    // deno-lint-ignore no-explicit-any
  } as any).execute(
    { id: "1", name: "list_incoming_orders", arguments: { limit } },
    authority,
    new AbortController().signal,
  );
  return { execution, calls };
}

Deno.test("what is on its way reaches the model with its lines and without internal ids", async () => {
  const { execution, calls } = await list([
    order({ state: "arrived", arrivedOn: "2026-12-15" }),
    order({
      entityId: "44444444-4444-4444-8444-444444444444",
      orderNumber: null,
      orderedOn: null,
      total: null,
      linesComplete: false,
      lineCount: 0,
      lines: [],
    }),
  ]);
  assertEquals(execution.succeeded, true);
  assertEquals(calls, [{
    name: "assistant_list_incoming_orders_v1",
    parameters: { p_limit: 10 },
  }]);
  const visible = JSON.parse(execution.outputText);
  assertEquals(visible.items[0].lines.length, 2);
  assertEquals(visible.items[0].state, "arrived");
  assertEquals("entityId" in visible.items[0], false);
  assertEquals(execution.outputText.includes("33333333"), false);
});

Deno.test("a long order keeps its lines and one past the ceiling is refused", async () => {
  const lines = Array.from({ length: 40 }, (_, i) => `${i + 1} × Pieza ${i + 1}`);
  const whole = await list([order({ lineCount: 55, lines })]);
  assertEquals(whole.execution.succeeded, true);
  const over = await list([order({ lineCount: 55, lines: [...lines, "1 × Otra"] })]);
  assertEquals(over.execution.succeeded, false);
});

Deno.test("a state or a date the tool does not know is not shown as if it were fine", async () => {
  for (
    const broken of <JsonObject[]> [
      { state: "lost" },
      { state: "arrived", arrivedOn: null },
      { orderedOn: "10 de diciembre" },
      { lineCount: 1 },
    ]
  ) {
    assertEquals((await list([order(broken)])).execution.succeeded, false, JSON.stringify(broken));
  }
});

Deno.test("only who reads purchases gets the tool, and it is the one to call before buying", () => {
  const registry = createDefaultAgentToolRegistry();
  const names = (capabilities: AgentAuthority["capabilities"]) =>
    registry.advertisedFor({ ...authority, role: "employee", capabilities })
      .map((tool) => tool.name);
  assertEquals(
    names(["ai.read.operational", "ai.read.purchases"]).includes("list_incoming_orders"),
    true,
  );
  assertEquals(names(["ai.read.operational"]).includes("list_incoming_orders"), false);
  const tool = registry.advertisedFor(authority).find((t) => t.name === "list_incoming_orders")!;
  assertStringIncludes(tool.description, "antes de recomendar comprar algo");
  assertStringIncludes(tool.description, "menos con list_stock_needs, que ya lo descuenta");
  assertStringIncludes(tool.description, "no se vuelve a pedir");
  assertEquals(agentToolStatusLabel("list_incoming_orders"), "Revisando lo que viene en camino…");
});
