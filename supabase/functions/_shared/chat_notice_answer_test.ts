import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { answerChatNotice, parseNoticeAnswer } from "./chat_notice_answer.ts";

const key = "ab".repeat(32);
const reply = { id: "4f580000-0000-4000-8000-000000000501", text: "Sí, a las cinco" };

type Call = [string, Record<string, unknown>];

/** Una base que contesta lo que se le dice, y anota lo que le pidieron. */
function base(answers: Record<string, unknown>) {
  const calls: Call[] = [];
  const rpc = (name: string, args: Record<string, unknown>) => {
    calls.push([name, args]);
    const said = answers[name];
    return Promise.resolve(
      said instanceof Error
        ? { data: null, error: { code: said.message, hint: said.cause as string } }
        : { data: said ?? null, error: null },
    );
  };
  return { rpc, calls, asked: () => calls.map(([name]) => name).join(", ") };
}

const byMeta = {
  state: "meta",
  actor_id: "persona-11",
  conversation_id: "chat-24",
  client_message_id: "temp-meta-501",
  text: "Sí, a las cinco",
};

Deno.test("Sólo pasa una clave entera, con su respuesta o sin ella", () => {
  assertEquals(parseNoticeAnswer(JSON.stringify({ key })), { key, reply: null });
  assertEquals(
    parseNoticeAnswer(JSON.stringify({ key, reply_id: reply.id, text: reply.text })),
    { key, reply },
  );
  for (
    const wrong of [
      "",
      "no es json",
      "[]",
      JSON.stringify({ key: "corta" }),
      JSON.stringify({ key: key.toUpperCase() }),
      JSON.stringify({ key, text: "sin su número" }),
      JSON.stringify({ key, reply_id: "501", text: "Hola" }),
      JSON.stringify({ key, reply_id: reply.id, text: "  " }),
      JSON.stringify({ key, reply_id: reply.id, text: "a".repeat(30_000) }),
    ]
  ) assertEquals(parseNoticeAnswer(wrong), null, wrong.slice(0, 40));
});

Deno.test("Marcar leído y contestar por WhatsApp los hace la base", async () => {
  const read = base({ chat_notice_read_v1: { state: "read" } });
  assertEquals(
    await answerChatNotice({
      rpc: read.rpc,
      answer: { key, reply: null },
      graphVersion: "v25.0",
      keepWorking: () => {},
    }),
    { state: "read" },
  );
  const sent = base({ chat_notice_reply_v1: { state: "sent" } });
  assertEquals(
    await answerChatNotice({
      rpc: sent.rpc,
      answer: { key, reply },
      graphVersion: "v25.0",
      keepWorking: () => {},
    }),
    { state: "sent" },
  );
  assertEquals(sent.calls, [[
    "chat_notice_reply_v1",
    { p_key: key, p_reply_id: reply.id, p_text: reply.text },
  ]]);
});

Deno.test("Si la base no contesta, el teléfono no recibe un «sí»", async () => {
  const down = base({ chat_notice_reply_v1: new Error("57014") });
  assertEquals(
    await answerChatNotice({
      rpc: down.rpc,
      answer: { key, reply },
      graphVersion: "v25.0",
      keepWorking: () => {},
    }),
    null,
  );
});

Deno.test("Instagram sale como desde el chat, y después queda leído", async () => {
  const shop = base({
    chat_notice_reply_v1: byMeta,
    begin_meta_outbound_send: { attempt_id: "intento-1" },
    chat_notice_read_v1: { state: "read" },
  });
  const delivered: unknown[] = [];
  assertEquals(
    await answerChatNotice({
      rpc: shop.rpc,
      answer: { key, reply },
      graphVersion: "v25.0",
      keepWorking: () => {},
      deliver: (input) => {
        delivered.push([input.prepared, input.message, input.graphVersion]);
        return Promise.resolve({ status: 200, body: { ok: true } });
      },
    }),
    { state: "sent" },
  );
  assertEquals(shop.asked(), "chat_notice_reply_v1, begin_meta_outbound_send, chat_notice_read_v1");
  assertEquals(delivered, [[{ attempt_id: "intento-1" }, reply.text, "v25.0"]]);
  const [, prepared] = shop.calls[1];
  assertEquals(
    [
      prepared.p_actor_id,
      prepared.p_conversation_id,
      prepared.p_idempotency_key,
      prepared.p_message_text,
    ],
    ["persona-11", "chat-24", "temp-meta-501", reply.text],
  );
  // La misma cuenta que hace `begin_meta_outbound_send`.
  assertEquals(
    prepared.p_request_fingerprint,
    Array.from(
      new Uint8Array(
        await crypto.subtle.digest("SHA-256", new TextEncoder().encode(`chat-24\n${reply.text}`)),
      ),
      (byte) => byte.toString(16).padStart(2, "0"),
    ).join(""),
  );
});

Deno.test("Lo que Instagram no manda se dice, y el chat no queda leído", async () => {
  const cases: [Error | null, Record<string, unknown>, unknown][] = [
    [
      new Error("P0001", { cause: "reply_window_closed" }),
      {},
      {
        state: "closed",
        words: "Cerrado hasta que vuelva a escribir",
      },
    ],
    [new Error("42501"), {}, { state: "failed", words: "No se envió" }],
    [null, { ok: false, retry_safe: true }, { state: "failed", words: "No se envió" }],
    [
      null,
      { ok: false, outcome_unknown: true },
      { state: "unsure", words: "No se sabe si salió: míralo en el chat" },
    ],
  ];
  for (const [refused, body, outcome] of cases) {
    const shop = base({
      chat_notice_reply_v1: byMeta,
      begin_meta_outbound_send: refused ?? { attempt_id: "intento-1" },
    });
    assertEquals(
      await answerChatNotice({
        rpc: shop.rpc,
        answer: { key, reply },
        graphVersion: "v25.0",
        keepWorking: () => {},
        deliver: () => Promise.resolve({ status: 200, body }),
      }),
      outcome as Awaited<ReturnType<typeof answerChatNotice>>,
    );
    assertEquals(shop.asked().includes("chat_notice_read_v1"), false);
  }
});

Deno.test("Si Instagram se demora, el teléfono no espera y el envío sigue", async () => {
  const shop = base({
    chat_notice_reply_v1: byMeta,
    begin_meta_outbound_send: { attempt_id: "intento-1" },
  });
  const kept: Promise<unknown>[] = [];
  let finish = () => {};
  const outcome = await answerChatNotice({
    rpc: shop.rpc,
    answer: { key, reply },
    graphVersion: "v25.0",
    keepWorking: (work) => kept.push(work),
    patienceMs: 5,
    deliver: () =>
      new Promise((resolve) => {
        finish = () => resolve({ status: 200, body: { ok: true } });
      }),
  });
  assertEquals(outcome, { state: "sent" });
  assertEquals(kept.length, 1);
  finish();
  await Promise.all(kept);
});
