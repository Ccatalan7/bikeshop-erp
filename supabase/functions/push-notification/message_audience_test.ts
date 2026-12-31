import { assertEquals } from "jsr:@std/assert@1";
import { fakeBase as base } from "./fake_base.ts";
import { messageAudience } from "./message_audience.ts";

const chat = {
  id: "chat",
  tenant_id: "taller",
  type: "internal",
  channel: "app",
};
const answers = {
  conversations: { data: chat },
  conversation_participants: {
    data: [{ user_id: "aurora", tenant_id: "taller" }],
  },
  user_profiles: { data: [{ user_id: "aurora" }, { user_id: null }] },
  customers: {
    data: [{ auth_user_id: "cliente", name: "Cliente Inventado" }, {
      auth_user_id: "otro",
      name: "",
    }],
  },
};
const message = { conversation_id: "chat", tenant_id: "taller" };

Deno.test("el chat y su gente se leen a la vez", async () => {
  const database = base(answers, 4);
  assertEquals(await messageAudience(database, message), {
    is: "found",
    conversation: chat as never,
    participants: [{ user_id: "aurora", tenant_id: "taller" }],
    staffIds: ["aurora"],
    customers: new Map([["cliente", "Cliente Inventado"], ["otro", null]]),
  });
  assertEquals(database.asked.length, 4);
  // Lo de un taller nunca se pide sin decir de cuál.
  for (const read of database.asked.slice(1)) {
    assertEquals(read.filters.includes("tenant_id taller"), true, read.table);
  }
});

Deno.test("si el chat es de otro taller, no se usa nada de lo leído", async () => {
  assertEquals(
    await messageAudience(base(answers), { ...message, tenant_id: "otro" }),
    { is: "another_shop" },
  );
});

Deno.test("un mensaje que no dice su taller usa el del chat", async () => {
  const database = base(answers);
  const found = await messageAudience(database, {
    ...message,
    tenant_id: null,
  });
  assertEquals(found.is, "found");
  assertEquals(database.asked.map((read) => read.table), [
    "conversations",
    "conversation_participants",
    "user_profiles",
    "customers",
  ]);
  assertEquals(
    database.asked.slice(1).every((read) =>
      read.filters.includes("tenant_id taller")
    ),
    true,
  );
});

Deno.test("sin chat, o si la base no contesta, no se inventa a quién avisar", async () => {
  assertEquals(
    await messageAudience(
      base({ ...answers, conversations: { data: null } }),
      message,
    ),
    { is: "not_a_chat" },
  );
  assertEquals(
    await messageAudience(
      base({ ...answers, conversations: { data: { ...chat, type: "x" } } }),
      message,
    ),
    { is: "not_a_chat" },
  );
  assertEquals(
    await messageAudience(
      base({ ...answers, conversations: { error: "sin red" } }),
      message,
    ),
    { is: "failed", what: "chat", error: "sin red" },
  );
  assertEquals(
    await messageAudience(
      base({ ...answers, user_profiles: { error: "sin red" } }),
      message,
    ),
    { is: "failed", what: "people", error: "sin red" },
  );
});
