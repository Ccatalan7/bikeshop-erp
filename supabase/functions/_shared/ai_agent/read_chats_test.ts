import { assert, assertEquals } from "jsr:@std/assert@1";
import { cardsForToolResult } from "./cards.ts";
import type { AgentAuthority, JsonObject } from "./contracts.ts";
import { InvestigationEvidence } from "./data_tools.ts";
import { SearchPrivacy } from "./search_privacy.ts";
import { createSupabaseAgentToolExecutor } from "./tool_executor.ts";

// Lo que se acuerda con un cliente está en su chat. Hasta el 2026-12-29 el
// asistente veía la lista de chats y el último mensaje, y a «¿qué quedamos?»
// respondía que lo abriera una persona. Todo lo de aquí es inventado.

const tenantId = "22222222-2222-4222-8222-222222222222";
const authority: AgentAuthority = {
  userId: "11111111-1111-4111-8111-111111111111",
  tenantId,
  role: "admin",
  permissions: {},
  capabilities: ["ai.read.operational"],
  authorityFingerprint: "a".repeat(64),
};

const chat = (overrides: JsonObject = {}): JsonObject => ({
  entityId: "33333333-3333-4333-8333-333333333333",
  channel: "whatsapp",
  counterpartyType: "customer",
  status: "active",
  contact: "Berta Rivas",
  supplierName: null,
  contextType: "customer",
  contextEntityId: null,
  contextLabel: null,
  lastMessageAt: "2026-12-28T14:15:14.049154+00:00",
  messages: [
    "28-12-2026 11:12 · Cliente (audio): ¿Cuánto podría costar cambiar el piñón?",
    "28-12-2026 11:13 · Ada: Tráigala y la revisamos",
  ],
  ...overrides,
});

async function read(args: JsonObject, items: JsonObject[], found = items.length) {
  const calls: { name: string; parameters: JsonObject }[] = [];
  const execution = await createSupabaseAgentToolExecutor({
    rpc: (name, parameters) => {
      calls.push({ name, parameters });
      return Promise.resolve({
        authorityTenantId: tenantId,
        asOf: "2026-12-29T12:00:00Z",
        status: items.length ? "success" : "verifiedEmpty",
        items,
        resultCount: items.length,
        hasMore: found > items.length,
        totalMatches: found,
      });
    },
  }).execute(
    { id: "1", name: "read_chats", arguments: args },
    authority,
    new AbortController().signal,
  );
  return { calls, execution };
}

Deno.test("lee lo que se dijo, con quién y qué se contestó", async () => {
  const { calls, execution } = await read(
    { person: " ", words: ["piñón", "costar"], days: 90, limit: 3 },
    [chat()],
  );
  assert(execution.succeeded);
  assertEquals(calls, [{
    name: "assistant_read_chats_v1",
    parameters: { p_person: null, p_words: ["piñón", "costar"], p_days: 90, p_limit: 3 },
  }]);
  assert(execution.outputText.includes("Tráigala y la revisamos"));
});

Deno.test("un mensaje larguísimo se corta y no bota los demás chats", async () => {
  const long = `28-12-2026 11:12 · Cliente: ${"Ñandú ".repeat(200)}`;
  const { execution } = await read(
    { person: null, words: ["ñandú"], days: 90, limit: 3 },
    [chat({ messages: [long, "28-12-2026 11:13 · Ada: Listo"] }), chat()],
  );
  assert(execution.succeeded);
  assertEquals(execution.result.items.length, 2);
  const [first, second] = execution.result.items[0].messages as string[];
  assert(new TextEncoder().encode(first).byteLength <= 512);
  assert(first.endsWith(" …"));
  assertEquals(second, "28-12-2026 11:13 · Ada: Listo");
});

Deno.test("contar lo que se dijo no promete ningún total", async () => {
  const args = { person: null, words: ["piñón"], days: 90, limit: 1 };
  const { execution } = await read(
    args,
    [chat({ messages: ["28-12 11:13 · Ada: Son $18.000"] })],
    17,
  );
  const evidence = new InvestigationEvidence([], null);
  evidence.record({ id: "1", name: "read_chats", arguments: args }, execution);
  assertEquals(evidence.review("Le dijeron $18.000 el 28 de diciembre."), undefined);
});

Deno.test("sin persona ni palabras no sale a leer, y dice qué falta", async () => {
  const { calls, execution } = await read({ person: null, words: [], days: 90, limit: 3 }, []);
  assertEquals([calls.length, execution.succeeded], [0, false]);
  assert(execution.outputText.includes("de quién es el chat"), execution.outputText);
});

Deno.test("la tarjeta abre el chat por con quién se habló", async () => {
  const seller = chat({
    entityId: "44444444-4444-4444-8444-444444444444",
    counterpartyType: "supplier",
    contact: "Bruno",
    supplierName: "Tienda Inventada",
  });
  const { execution } = await read({ person: "a", words: [], days: 30, limit: 5 }, [
    chat(),
    seller,
  ]);
  const cards = cardsForToolResult("read_chats", execution.result);
  assertEquals(cards.map((card) => [card.kind, card.title, card.destination]), [
    ["conversation", "Berta Rivas", "conversations"],
    ["conversation", "Tienda Inventada", "conversations"],
  ]);
  assertEquals(cards[0].entityRef?.id, "33333333-3333-4333-8333-333333333333");
});

Deno.test("con quién se habló no sale a una búsqueda en internet", async () => {
  const { execution } = await read({ person: "Berta", words: [], days: 30, limit: 1 }, [chat()]);
  const privacy = new SearchPrivacy();
  privacy.remember("read_chats", execution.result.items);
  assert(privacy.rejection("opiniones de Berta Rivas", "web") !== undefined);
  assertEquals(privacy.rejection("medidas de un piñón de 7 velocidades", "web"), undefined);
});
