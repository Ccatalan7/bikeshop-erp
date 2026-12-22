import { cardsForToolResult } from "./cards.ts";
import type { AgentAuthority, JsonObject } from "./contracts.ts";
import { inShopTime } from "./shop_time.ts";
import {
  type AgentToolExecutionContext,
  createSupabaseAgentToolExecutor,
} from "./tool_executor.ts";

const tenantId = "11111111-1111-4111-8111-111111111111";
const id = "77777777-7777-4777-8777-777777777777";
const zone = "America/Santiago";

function assertEquals(actual: unknown, expected: unknown, message: string): void {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    throw new Error(`${message}: ${JSON.stringify(actual)} != ${JSON.stringify(expected)}`);
  }
}

Deno.test("an hour of the base is told with the shop's clock", () => {
  assertEquals(
    inShopTime({
      summer: "2026-12-23T02:59:00+00:00",
      winter: "2026-07-01T03:30:12.345678+00:00",
      zulu: "2026-12-22T15:00:00Z",
      list: [{ at: "2026-12-22T23:10:00.5+00:00" }],
    }, zone),
    {
      summer: "2026-12-22T23:59:00-03:00",
      winter: "2026-06-30T23:30:12-04:00",
      zulu: "2026-12-22T12:00:00-03:00",
      list: [{ at: "2026-12-22T20:10:00-03:00" }],
    },
    "the day and the hour somebody at the shop would say",
  );
});

Deno.test("a day without an hour is that day, not the night before", () => {
  assertEquals(
    inShopTime([
      "2026-12-22T00:00:00+00:00",
      "2026-12-22T00:00:00.000Z",
      // Medianoche del taller: tampoco es una hora que alguien haya escrito.
      "2026-12-22T03:00:00+00:00",
      "2026-12-22",
    ], zone),
    ["2026-12-22", "2026-12-22", "2026-12-22", "2026-12-22"],
    "only the day",
  );
});

Deno.test("a message that arrived at midnight keeps its hour", () => {
  assertEquals(
    inShopTime([
      { lastMessageAt: "2026-12-23T00:00:00+00:00", dueDate: "2026-12-23T00:00:00+00:00" },
      { lastMessageAt: "2026-12-23T03:00:00+00:00" },
    ], zone),
    [
      { lastMessageAt: "2026-12-22T21:00:00-03:00", dueDate: "2026-12-23" },
      { lastMessageAt: "2026-12-23T00:00:00-03:00" },
    ],
    "it happened then; only the date of a document is a day",
  );
});

Deno.test("what goes back to the base, and what is not a stamp, stays as it came", () => {
  const same: JsonObject = {
    asOf: "2026-12-22T15:00:00.123456+00:00",
    updatedAt: "2026-12-22T15:00:00.123456+00:00",
    jobUpdatedAt: "2026-12-22T15:00:00.123456+00:00",
    expiresAt: "2026-12-22T15:00:00Z",
    note: "llegó el 2026-12-22T15:00:00Z y quedó",
    already: "2026-12-22T12:00:00-03:00",
    impossible: "2026-13-45T15:00:00Z",
    number: 7,
    empty: null,
  };
  assertEquals(inShopTime(same, zone), same, "nothing to tell");
  const mark = { at: "2026-12-22T15:00:00Z" };
  assertEquals(inShopTime(mark, undefined), mark, "without the clock it says what the base said");
  assertEquals(inShopTime(mark, "Marte/Olimpo"), mark, "nor with a zone that does not exist");
});

const context: AgentToolExecutionContext = {
  runId: "22222222-2222-4222-8222-222222222222",
  providerAttemptNo: 1,
  providerCallHash: "a".repeat(64),
  argumentsHash: "b".repeat(64),
  currentUserMessage: "¿quién me escribió?",
  shopZone: zone,
};
const authority = {
  tenantId,
  actorUserId: "33333333-3333-4333-8333-333333333333",
  role: "admin",
  permissions: new Set(["ai.read.operational"]),
} as unknown as AgentAuthority;

function answering(item: JsonObject) {
  return createSupabaseAgentToolExecutor({
    rpc: () =>
      Promise.resolve({
        authorityTenantId: tenantId,
        asOf: "2026-12-22T23:30:00+00:00",
        status: "success",
        items: [item],
        resultCount: 1,
        hasMore: false,
      }),
  });
}

Deno.test("the card and the answer tell the same hour of the last message", async () => {
  const execution = await answering({
    entityId: id,
    channel: "whatsapp",
    counterpartyType: "customer",
    status: "active",
    isGroup: false,
    contextType: "job",
    contextEntityId: id,
    contextLabel: "Persona Inventada - PG-99999",
    lastMessageAt: "2026-12-22T23:10:00+00:00",
    lastMessageType: "text",
    lastMessageDirection: "inbound",
    unreadCount: 1,
    needsReply: true,
  }).execute(
    {
      id: "conversation",
      name: "search_conversations",
      arguments: {
        query: null,
        channel: "whatsapp",
        status: "active",
        contextType: "job",
        unreadOnly: true,
        needsReplyOnly: true,
        days: 7,
        limit: 3,
      },
    },
    authority,
    new AbortController().signal,
    context,
  );
  assertEquals(execution.succeeded, true, "the result is still valid");
  assertEquals(
    execution.outputText.includes("2026-12-22T20:10:00-03:00"),
    true,
    "what the model reads",
  );
  const [card] = cardsForToolResult("search_conversations", execution.result);
  assertEquals(
    card.subtitle?.includes("Último mensaje el martes 22-12 a las 20:10"),
    true,
    `what the person reads: ${card.subtitle}`,
  );
});
