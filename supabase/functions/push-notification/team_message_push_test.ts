import { assertEquals } from "jsr:@std/assert@1";
import { fakeBase } from "./fake_base.ts";
import {
  buildTeamMessagesPush,
  chatAfterListening,
  isVoiceNote,
  TEAM_MESSAGE_LENGTH,
  teamMessageDevices,
  tellWhoHeard,
  voiceNoteWords,
  withWhatItIsAbout,
} from "./team_message_push.ts";
import { messagePushBody } from "./recipient_policy.ts";

type Call = { name: string; args?: Record<string, unknown> };

function base(answers: Record<string, { data?: unknown; error?: unknown }>) {
  const calls: Call[] = [];
  return {
    calls,
    rpc: (name: string, args?: Record<string, unknown>) => {
      calls.push({ name, args });
      const answer = answers[name] ?? {};
      return Promise.resolve({
        data: answer.data ?? null,
        error: answer.error ?? null,
      });
    },
  };
}

const waited = {
  tenant_id: "taller",
  user_id: "benito",
  message_ids: ["uno", "dos"],
  title: "Aurora · 2 mensajes",
  body: "Mañana llega una caja\nRevísala apenas llegue",
  route: "/chat?conversation=chat",
  tag: "chat",
};

Deno.test("lo que esperaba llega junto y abre su chat", () => {
  const push = buildTeamMessagesPush(waited)!;
  assertEquals(push.messageIds, ["uno", "dos"]);
  assertEquals(push.data, {
    id: "dos",
    message_id: "dos",
    conversation_id: "chat",
    sender_id: "team",
    sender_name: waited.title,
    title: waited.title,
    body: waited.body,
    type: "text",
    route: `${waited.route}&counterparty=internal`,
    counterparty_type: "internal",
    click_action: "FLUTTER_NOTIFICATION_CLICK",
  });
});

Deno.test("incompleto, o hacia otra parte, no suena", () => {
  for (
    const changes of [
      { tenant_id: undefined },
      { user_id: "" },
      { message_ids: [] },
      { title: " " },
      { body: "" },
      { tag: "" },
      { route: "/chat?conversation=otro" },
      { route: "https://otra.example/chat?conversation=chat" },
    ]
  ) assertEquals(buildTeamMessagesPush({ ...waited, ...changes }), null);
  assertEquals(buildTeamMessagesPush(undefined), null);
});

Deno.test("un mensaje del equipo pregunta por quien está trabajando", async () => {
  const phone = { user_id: "benito", kind: "app", address: "a" };
  const today = base({ team_message_devices_v1: { data: [phone] } });
  assertEquals(await teamMessageDevices(today, "taller", ["benito"]), [
    phone as never,
  ]);
  assertEquals(today.calls.map((call) => call.name), [
    "team_message_devices_v1",
  ]);
  // Con la base de antes suena donde sonaba.
  const before = base({
    team_message_devices_v1: { error: { code: "PGRST202" } },
    notice_devices_v1: { data: [phone] },
  });
  assertEquals(
    (await teamMessageDevices(before, "taller", ["benito"])).length,
    1,
  );
  // Y dice que es de un chat, por quien los apagó en su teléfono.
  assertEquals(before.calls[1], {
    name: "notice_devices_v1",
    args: { p_tenant_id: "taller", p_user_ids: ["benito"], p_route: "/chat" },
  });
});

Deno.test("a quien no le llegó, le espera", async () => {
  const database = base({ team_message_rang_v1: { error: "sin red" } });
  await tellWhoHeard(
    database,
    ["uno"],
    ["benito", "camila"],
    new Set(["camila"]),
  );
  assertEquals(database.calls, [{
    name: "team_message_rang_v1",
    args: { p_message_ids: ["uno"], p_rang: ["camila"], p_missed: ["benito"] },
  }]);
});

/** Lo que contesta la base cada vez que se le pregunta; la última se repite. */
function listens(...answers: ({ state: string; text?: string } | null)[]) {
  let asked = 0;
  return Object.assign(
    () =>
      Promise.resolve({
        data: answers[Math.min(asked++, answers.length - 1)],
        error: null,
      }),
    { asked: () => asked },
  );
}
const atOnce = () => Promise.resolve();

Deno.test("una nota de voz avisa con lo que dice", async () => {
  const soon = listens(null, { state: "running" }, {
    state: "done",
    text: " Hay que pedir dos cámaras ",
  });
  assertEquals(
    await voiceNoteWords(soon, "uno", atOnce),
    "Hay que pedir dos cámaras",
  );
  assertEquals(soon.asked(), 3);
});

Deno.test("si no se pidió, no se entendió o se demora, avisa igual", async () => {
  const never = listens(null);
  assertEquals(await voiceNoteWords(never, "uno", atOnce), null);
  assertEquals(never.asked(), 5, "no se espera lo que nadie pidió");
  assertEquals(
    await voiceNoteWords(listens({ state: "failed" }), "uno", atOnce),
    null,
  );
  assertEquals(
    await voiceNoteWords(listens({ state: "done", text: " " }), "uno", atOnce),
    null,
  );
  const slow = listens({ state: "running" });
  assertEquals(await voiceNoteWords(slow, "uno", atOnce), null);
  assertEquals(slow.asked(), 11, "quince segundos");
});

Deno.test("después de oírla, el aviso muestra lo último y no suena a quien ya la leyó", async () => {
  const said = (id: string, n: number, more = {}) => ({
    id,
    conversation_id: "chat",
    tenant_id: "taller",
    sender_id: "aurora",
    content: "…",
    type: "text",
    metadata: {},
    created_at: "2026-12-31T20:00:00Z",
    message_sequence: n,
    ...more,
  });
  const about = { about: { label: "Crown verde" } };
  const note = said("nota", 7, { type: "file" });
  const known = said("nota", 7, { type: "file", metadata: about });
  const database = fakeBase({
    messages: {
      data: [known, said("texto", 8), said("sistema", 9, { type: "system" })],
    },
    conversation_participants: { data: [{ user_id: "camila" }] },
  }, 2);
  const after = await chatAfterListening(database, "taller", note);
  assertEquals(after.note, known);
  assertEquals(after.last.id, "texto");
  assertEquals([...after.readBy], ["camila"]);
  assertEquals(
    database.asked.map((read) => read.filters.includes("tenant_id taller")),
    [true, true],
  );
  // Sin respuesta de la base sale con lo que se sabía.
  const alone = await chatAfterListening(
    fakeBase({ messages: { error: "sin red" } }),
    "taller",
    note,
  );
  assertEquals([alone.note, alone.last, alone.readBy.size], [note, note, 0]);
});

Deno.test("sabe qué es una nota de voz", () => {
  const file = (content_type?: string) =>
    isVoiceNote({ type: "file", metadata: { content_type } });
  assertEquals([file("audio/mp4"), file("application/pdf"), file()], [
    true,
    false,
    false,
  ]);
  assertEquals(isVoiceNote({ type: "text", metadata: null }), false);
});

Deno.test("un mensaje dictado va casi entero, y el de un cliente como siempre", () => {
  const long = {
    id: "uno",
    conversation_id: "chat",
    sender_id: "aurora",
    type: "text",
    content: "Revisa la caja que llega mañana. ".repeat(30),
    created_at: "2026-12-29T17:00:00Z",
  };
  const team = messagePushBody(long, TEAM_MESSAGE_LENGTH);
  assertEquals(team.length <= TEAM_MESSAGE_LENGTH, true);
  assertEquals(team.endsWith("…"), true);
  assertEquals(messagePushBody(long).length, 120);
  assertEquals(messagePushBody({ ...long, content: "Listo" }, 500), "Listo");
});

Deno.test("el aviso dice de cuál bici habla", () => {
  const about = { kind: "workshopJob", id: "x", label: " Crown  verde " };
  assertEquals(
    withWhatItIsAbout("¿Quedó lista?", { about }),
    "Crown verde · ¿Quedó lista?",
  );
  for (const none of [null, {}, { about: null }, { about: { label: 3 } }]) {
    assertEquals(withWhatItIsAbout("Listo", none), "Listo");
  }
});
