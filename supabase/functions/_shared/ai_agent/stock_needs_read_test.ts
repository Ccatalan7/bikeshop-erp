import { assert, assertEquals } from "jsr:@std/assert@1";
import type { AgentAuthority, JsonObject } from "./contracts.ts";
import { createSupabaseAgentToolExecutor } from "./tool_executor.ts";

// El detalle de una necesidad suma el ritmo, la demora, la medida que manda y
// las fichas. El 2026-12-20 pasó de 512 bytes y el asistente botaba la lectura
// entera: preguntar por pastillas terminaba en «la herramienta falló». Todo lo
// de aquí es inventado.

const tenantId = "22222222-2222-4222-8222-222222222222";
const authority: AgentAuthority = {
  userId: "11111111-1111-4111-8111-111111111111",
  tenantId,
  role: "admin",
  permissions: {},
  capabilities: ["ai.read.operational"],
  authorityFingerprint: "a".repeat(64),
};
const bytes = (text: unknown) => new TextEncoder().encode(String(text)).byteLength;

function need(index: number, overrides: JsonObject = {}): JsonObject {
  return {
    need: "Pieza " + index,
    group: "falta pedir",
    detail: "Se van 5 al mes. Hay 2.",
    orderUnits: 4,
    orderNet: 4000,
    product: "Ficha " + index,
    supplierName: "Tienda",
    mustOrderCount: index === 0 ? 2 : null,
    mustOrderNet: index === 0 ? 8000 : null,
    ...overrides,
  };
}

async function read(items: JsonObject[]) {
  const execution = await createSupabaseAgentToolExecutor({
    rpc: () =>
      Promise.resolve({
        authorityTenantId: tenantId,
        asOf: "2026-12-20T12:00:00Z",
        status: "success",
        items,
        resultCount: items.length,
        hasMore: false,
        totalMatches: items.length,
      }),
  }).execute(
    { id: "1", name: "list_stock_needs", arguments: { query: "pieza", scope: "all", limit: 20 } },
    authority,
    new AbortController().signal,
  );
  return execution;
}

Deno.test("una necesidad con todas sus medidas y fichas se lee completa", async () => {
  const detail = "Medida que manda: forma A. ".repeat(66).trim();
  assert(bytes(detail) > 1536 && bytes(detail) < 2048);
  const execution = await read([need(0, { detail }), need(1)]);
  assert(execution.succeeded);
  assertEquals(execution.result.items.map((item) => item.detail), [
    detail,
    "Se van 5 al mes. Hay 2.",
  ]);
  assert(execution.outputText.includes(detail));
});

Deno.test("un detalle desmedido se corta en una frase y no bota a las demás", async () => {
  const sentence = "Válvula francesa de 48 mm en la ficha número uno.";
  const execution = await read([need(0, { detail: (sentence + " ").repeat(90) }), need(1)]);
  assert(execution.succeeded);
  const [long, other] = execution.result.items;
  assert(bytes(long.detail) <= 2048);
  assert(String(long.detail).endsWith(sentence + " …"));
  assertEquals(other.detail, "Se van 5 al mes. Hay 2.");
});

Deno.test("un texto largo se corta y no bota a los demás", async () => {
  const execution = await read([need(0, { product: "x".repeat(600) }), need(1)]);
  assert(execution.succeeded);
  assertEquals(execution.result.items.length, 2);
  assert(bytes(execution.result.items[0].product) <= 512);
  assert(String(execution.result.items[0].product).endsWith("x …"));
});
