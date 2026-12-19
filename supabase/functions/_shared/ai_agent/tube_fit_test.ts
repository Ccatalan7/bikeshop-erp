import { assert, assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import type { AgentAuthority, JsonObject } from "./contracts.ts";
import { createSupabaseAgentToolExecutor } from "./tool_executor.ts";
import { cardsForToolResult } from "./cards.ts";

const authority: AgentAuthority = {
  userId: "11111111-1111-4111-8111-111111111111",
  tenantId: "22222222-2222-4222-8222-222222222222",
  role: "employee",
  permissions: {},
  capabilities: ["ai.read.operational"],
  authorityFingerprint: "a".repeat(64),
};
const zero = { count: 0, inStock: 0, units: 0, untracked: 0 };
const sheet = { count: 1, inStock: 1, units: 8, untracked: 0 };
const unknown = { count: 1, inStock: 1, units: 10, untracked: 0 };
const size = { bsd: 622, lo: 28, hi: 28 };
const row = {
  entityId: "33333333-3333-4333-8333-333333333333",
  name: "Cámara de muestra",
  sku: "TUBE-1",
  brand: null,
  category: "Cámaras",
  price: 100,
  cost: 25,
  marginPercent: 75,
  soldRecently: 0,
  stock: 8,
  minimumStock: 1,
  availability: "in_stock",
  tracksInventory: true,
  location: null,
  technicalMatch: "product_spec",
  technicalSpecs: "Ficha: BSD 622, ancho 25–38 mm",
  matchedCount: 2,
  trackedCount: 2,
  totalStock: 14,
  inventoryRetailValue: 1400,
  inventoryCostValue: 350,
  costedCount: 2,
  averagePrice: 100,
  minimumPrice: 100,
  maximumPrice: 100,
};
const measured = {
  requested: size,
  sheet,
  nameOnly: { ...sheet, units: 6 },
  unverified: unknown,
  examples: ["Cámara pendiente"],
};

async function search(
  message: string,
  query: string,
  tubeFit: JsonObject,
  items: JsonObject[] = [row],
) {
  const calls: { name: string; params: JsonObject }[] = [];
  const executor = createSupabaseAgentToolExecutor({
    rpc(name, params) {
      calls.push({ name, params });
      return Promise.resolve({
        authorityTenantId: authority.tenantId,
        asOf: "2026-12-19T08:00:00Z",
        status: items.length ? "success" : "verifiedEmpty",
        items,
        resultCount: items.length,
        hasMore: !!items.length,
        tubeFit,
        inventoryCoverage: {
          mode: "tube",
          inStock: items.length ? 2 : 0,
          omittedInStock: items.length ? 1 : 0,
          units: items.length ? 14 : 0,
          sheet: items.length ? 1 : 0,
          nameOnly: items.length ? 1 : 0,
          unverified: (tubeFit.unverified as JsonObject).inStock,
          untracked: (tubeFit.unverified as JsonObject).untracked,
          examples: tubeFit.examples,
        },
      });
    },
  });
  const args = {
    query,
    category: null,
    availability: "any",
    presentation: "open_list",
    sort: { field: "relevance", direction: "desc" },
    selectionMode: "all_matches",
    limit: 1,
    operationalPredicates: [],
    technicalPredicates: [],
  };
  const result = await executor.execute(
    { name: "search_inventory", id: "t", arguments: args },
    authority,
    new AbortController().signal,
    {
      currentUserMessage: message,
      runId: authority.userId,
      providerAttemptNo: 1,
      providerCallHash: "b".repeat(64),
      argumentsHash: "c".repeat(64),
    },
  );
  assertEquals(calls.length, 1);
  assertEquals(calls[0].name, "assistant_search_inventory_v10");
  assertEquals(calls[0].params.p_request, message);
  assertEquals(calls[0].params.p_query, query);
  return { result, args };
}

Deno.test("el inventario contrasta la medida en una llamada y conserva los grupos aunque se vea una fila", async () => {
  for (
    const [message, query] of [
      ["¿Tenemos cámara para 700x28?", "700x28"],
      ["Busco una cámara para 28-622", "cámara"],
      ["¿Qué cámaras sirven para 700 × 28C?", "cámaras 700x28"],
    ]
  ) {
    const { result, args } = await search(message, query, measured);
    assert(result.succeeded);
    const visible = JSON.parse(result.outputText);
    assertEquals(visible.tubeFit.sheet, sheet);
    assertEquals(visible.tubeFit.nameOnly.units, 6);
    assertEquals(visible.tubeFit.unverified, unknown);
    assertEquals(visible.tubeFit.canRuleOut, false);
    assertEquals(visible.inventoryCoverage.canRuleOut, false);
    assertEquals(visible.inventoryCoverage.omittedInStock, 1);
    assertStringIncludes(visible.tubeFit.scope, "confirma en la caja");
    assertEquals(visible.items.length, 1);
    assert(!result.outputText.includes(row.entityId));
    const cards = cardsForToolResult("search_inventory", result.result, args);
    assertEquals(cards[0]?.listRef?.entityIds, [row.entityId]);
    assertStringIncludes(cards[0].subtitle ?? "", "ficha técnica");
  }
});

Deno.test("un vacío con stock por verificar no permite descartar la medida", async () => {
  for (const unverified of [unknown, { ...zero, count: 1, untracked: 1 }, zero]) {
    const { result } = await search("¿Hay cámara?", "cámara 700x28", {
      requested: size,
      sheet: zero,
      nameOnly: zero,
      unverified,
      examples: [],
    }, []);
    assert(result.succeeded);
    const visible = JSON.parse(result.outputText);
    assertEquals(visible.tubeFit.canRuleOut, unverified === zero);
    assertEquals(visible.status, unverified === zero ? "verifiedEmpty" : "partial");
    assertEquals(result.result.status, "verifiedEmpty");
  }
});

Deno.test("un aro sin diámetro inequívoco no descarta cámaras", async () => {
  const { result } = await search("Cámara aro 26", "cámara 26", {
    requested: { wheel: "26" },
    sheet: zero,
    nameOnly: zero,
    unverified: zero,
    examples: [],
  }, []);
  assert(result.succeeded);
  assertEquals(JSON.parse(result.outputText).tubeFit.canRuleOut, false);
});
Deno.test("no se publican grupos inconsistentes ni texto fuera del contrato", async () => {
  for (
    const change of [{ sheet: zero }, { requested: { ...size, other: "x" } }, {
      examples: [{}, {}],
    }, { sheet: { ...sheet, units: 1 } }]
  ) {
    const { result } = await search("Cámaras", "700x28", { ...measured, ...change });
    assert(!result.succeeded);
  }
});
