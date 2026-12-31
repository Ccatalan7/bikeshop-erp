import { assert, assertEquals } from "jsr:@std/assert@1";
import {
  answerKeys,
  buildChatNoticeData,
  CHAT_NOTICE_LINES,
  type ChatLine,
  drawsChats,
  PUSH_DATA_BYTES,
  type UnreadChat,
  unreadChat,
  unreadInOneText,
  type UnreadMessage,
  unreadWords,
  waitedNotice,
} from "./chat_message_push.ts";
import type { PushMessageRecord } from "./recipient_policy.ts";

const at = (minute: number) =>
  new Date(Date.UTC(2026, 11, 30, 15, minute)).toISOString();

function message(
  n: number,
  content: string,
  more: Partial<UnreadMessage> = {},
): UnreadMessage {
  return {
    id: `m${n}`,
    message_sequence: n,
    created_at: at(n),
    sender_id: null,
    type: "text",
    content,
    metadata: {},
    ...more,
  };
}

function chat(
  messages: UnreadMessage[],
  more: Partial<UnreadChat> = {},
  unread = messages.length,
): UnreadChat {
  return {
    group: false,
    title: "",
    photo: null,
    people: [{ user_id: "aurora", unread, messages }],
    ...more,
  };
}

const record = (n: number, content: string): PushMessageRecord => ({
  id: `m${n}`,
  conversation_id: "chat",
  tenant_id: "taller",
  sender_id: null,
  content,
  type: "text",
  metadata: {},
  external_provider: "whatsapp",
  message_direction: "inbound",
  message_sequence: n,
  created_at: at(n),
});

const now = (n: number, body: string) => ({
  id: `m${n}`,
  created_at: at(n),
  title: "Cliente Inventado",
  body,
});

const said = (lines: ChatLine[]) => lines.map((line) => line.t);
const size = (data: Record<string, string>) =>
  Object.entries(data).reduce(
    (all, [key, value]) => all + new TextEncoder().encode(key + value).length,
    0,
  );

Deno.test("el aviso trae lo que falta por leer, con el último al final", () => {
  const words = unreadWords(
    chat([message(1, "Hola"), message(2, "¿Tienen cámaras 29?")]),
    "aurora",
    now(2, "¿Tienen cámaras 29?"),
    false,
  );
  assertEquals(said(words.lines), ["Hola", "¿Tienen cámaras 29?"]);
  assertEquals(words.unread, 2);
  assertEquals(words.title, "Cliente Inventado");
  const data = buildChatNoticeData(
    record(2, "¿Tienen cámaras 29?"),
    words,
    "/chat?conversation=chat&counterparty=customer",
    { counterpartyType: "customer" },
  );
  assertEquals(JSON.parse(data.messages), [
    { t: "Hola", at: Date.parse(at(1)) },
    { t: "¿Tienen cámaras 29?", at: Date.parse(at(2)) },
  ]);
  assertEquals(
    [data.kind, data.conversation_id, data.message_sequence, data.unread],
    ["chat_message", "chat", "2", "2"],
  );
  assertEquals(data.route, "/chat?conversation=chat&counterparty=customer");
  // Con la app abierta se usan estas mismas llaves.
  assertEquals(
    [data.id, data.title, data.body, data.content, data.created_at],
    [
      "m2",
      "Cliente Inventado",
      "¿Tienen cámaras 29?",
      "¿Tienen cámaras 29?",
      at(2),
    ],
  );
  assert(Object.values(data).every((value) => typeof value === "string"));
});

Deno.test("sin la base nueva, o si alguien lo leyó recién, va el mensaje solo", () => {
  for (const nothing of [null, chat([]), chat([message(1, "Hola")], {}, 1)]) {
    const words = unreadWords(nothing, "otra", now(2, "¿Está lista?"), false);
    assertEquals(said(words.lines), ["¿Está lista?"]);
    assertEquals(words.unread, 1);
  }
});

Deno.test("lo que no es un mensaje no se muestra ni se cuenta", () => {
  const words = unreadWords(
    chat(
      [
        message(1, "", { metadata: { message_type: "unsupported" } }),
        message(2, "Hola"),
        message(3, "x", { metadata: { is_companion: true } }),
        message(4, "¿Está lista?"),
      ],
      {},
      9,
    ),
    "aurora",
    now(4, "¿Está lista?"),
    false,
  );
  assertEquals(said(words.lines), ["Hola", "¿Está lista?"]);
  assertEquals(words.unread, 7);
});

Deno.test("cada adjunto dice qué es, y de un audio lo que se oye", () => {
  const words = unreadWords(
    chat([
      message(1, "Audio recibido", {
        type: "file",
        metadata: {
          message_type: "audio",
          transcript: { text: "que si está lista" },
        },
      }),
      message(2, "Imagen recibida", { type: "image" }),
      message(3, "Audio recibido", {
        type: "file",
        metadata: { message_type: "audio" },
      }),
    ]),
    "aurora",
    now(3, "🎤 Audio"),
    false,
  );
  assertEquals(said(words.lines), [
    "🎤 que si está lista",
    "📷 Foto",
    "🎤 Audio",
  ]);
});

Deno.test("un proveedor se llama como en la bandeja y va con su logo", () => {
  const words = unreadWords(
    chat([message(1, "Ya salió")], {
      title: "Repuestos Inventados · Dora",
      photo: "https://fotos.example.invalid/logo.png",
    }),
    "aurora",
    now(1, "Ya salió"),
    false,
  );
  assertEquals(words.title, "Repuestos Inventados · Dora");
  const data = buildChatNoticeData(record(1, "Ya salió"), words, "/chat");
  assertEquals(data.photo, "https://fotos.example.invalid/logo.png");
  assertEquals(data.group, undefined);
});

Deno.test("en un grupo, cada línea dice de quién es", () => {
  const words = unreadWords(
    chat([
      message(1, "Llegó la caja", { who: "Benito Inventado" }),
      message(2, "Faltan dos", { who: "Camila Inventada" }),
    ], { group: true, title: "El taller" }),
    "aurora",
    { ...now(2, "Faltan dos"), who: "Camila Inventada" },
    true,
  );
  assertEquals(words.lines.map((line) => `${line.w}: ${line.t}`), [
    "Benito: Llegó la caja",
    "Camila: Faltan dos",
  ]);
  assertEquals(
    buildChatNoticeData(record(2, "Faltan dos"), words, "/chat").group,
    "1",
  );
});

Deno.test("muestra siete y dice cuántos son", () => {
  const many = Array.from(
    { length: 20 },
    (_, index) => message(index + 1, `Mensaje ${index + 1}`),
  );
  const words = unreadWords(
    chat(many, {}, 25),
    "aurora",
    now(20, "Mensaje 20"),
    false,
  );
  assertEquals(words.lines.length, CHAT_NOTICE_LINES);
  assertEquals(said(words.lines).at(-1), "Mensaje 20");
  assertEquals(words.unread, 25);
});

Deno.test("siempre cabe en lo que acepta Firebase, y el último se lee", () => {
  const long = "ñandú 🚲 y así, ".repeat(80);
  for (const howMany of [1, 3, 7]) {
    const many = Array.from(
      { length: howMany },
      (_, index) => message(index + 1, `${index + 1} ${long}`),
    );
    const words = unreadWords(
      chat(many, {
        title: "Proveedor de nombre bien largo ".repeat(4),
        photo: `https://fotos.example.invalid/${"x".repeat(300)}.png`,
      }),
      "aurora",
      // Como lo arma la función: ya recortado a lo que muestra el teléfono.
      now(howMany, Array.from(`${howMany} ${long}`).slice(0, 500).join("")),
      false,
    );
    const data = buildChatNoticeData(
      { ...record(howMany, long), metadata: { raw: long } },
      words,
      "/chat?conversation=chat&counterparty=customer",
    );
    assert(size(data) <= PUSH_DATA_BYTES, `${howMany}: ${size(data)}`);
    const lines = JSON.parse(data.messages) as ChatLine[];
    assert(lines.at(-1)!.t.startsWith(`${howMany} ñandú`));
    assertEquals(data.unread, String(howMany));
    // Ningún emoji quedó partido.
    assert(!/[\ud800-\udfff]/u.test(data.messages + data.body));
  }
});

Deno.test("lo que esperaba en un chat del equipo llega con lo demás sin leer", () => {
  const unread = chat([
    message(1, "Mañana llega una caja", { who: "Benito Inventado" }),
    message(2, "Revísala", { who: "Benito Inventado" }),
  ]);
  const data = waitedNotice(
    { userId: "aurora", title: "Benito · 2 mensajes" },
    [record(1, "Mañana llega una caja"), record(2, "Revísala")],
    record(2, "Revísala"),
    unread,
    null,
  );
  assertEquals(data.title, "Benito Inventado");
  assertEquals(said(JSON.parse(data.messages)), [
    "Mañana llega una caja",
    "Revísala",
  ]);
  assertEquals(data.again, undefined);
  assertEquals(data.route, "/chat?conversation=chat&counterparty=internal");
});

Deno.test("una pregunta que vuelve a sonar va al final y dice por qué", () => {
  const asks = message(1, "¿Quedó lista?", { who: "Benito Inventado" });
  const later = message(2, "Avísame", { who: "Benito Inventado" });
  const data = waitedNotice(
    { userId: "aurora", title: "Benito · espera respuesta" },
    [record(1, "¿Quedó lista?")],
    record(2, "Avísame"),
    chat([asks, later]),
    "espera respuesta",
  );
  assertEquals(said(JSON.parse(data.messages)), [
    "Avísame",
    "Espera respuesta · ¿Quedó lista?",
  ]);
  assertEquals([data.again, data.message_sequence], ["1", "2"]);
  // Ya la leyó y no la ha contestado: se le recuerda igual.
  const read = waitedNotice(
    { userId: "aurora", title: "Benito" },
    [record(1, "¿Quedó lista?")],
    record(1, "¿Quedó lista?"),
    null,
    "espera respuesta",
  );
  assertEquals(said(JSON.parse(read.messages)), [
    "Espera respuesta · ¿Quedó lista?",
  ]);
  assertEquals([read.title, read.unread], ["Benito", "1"]);
});

Deno.test("un navegador lo recibe en un texto, con lo nuevo arriba", () => {
  const words = (messages: UnreadMessage[], total?: number) =>
    unreadWords(
      chat(messages, {}, total),
      "aurora",
      now(messages.length, messages.at(-1)!.content!),
      false,
    );
  assertEquals(unreadInOneText(words([message(1, "Hola")])), "Hola");
  assertEquals(
    unreadInOneText(words([
      message(1, "Hola"),
      message(2, "¿Tienen cámaras 29?"),
      message(3, "Paso a las cinco"),
    ])),
    "Paso a las cinco\nAntes: Hola · ¿Tienen cámaras 29?",
  );
  assertEquals(
    unreadInOneText(words([message(1, "Hola"), message(2, "¿Y?")], 6)),
    "¿Y?\nAntes: (4 más) Hola",
  );
});

Deno.test("sólo la app de Android que dice su versión dibuja sus avisos", () => {
  const phone = { kind: "app", device_type: "android" } as const;
  assert(drawsChats({ ...phone, app_build: 2300 }));
  assert(!drawsChats({ ...phone, app_build: null }));
  assert(!drawsChats({ kind: "browser", device_type: "web", app_build: null }));
});

Deno.test("si la base no contesta, el aviso sale igual", async () => {
  const asked: unknown[] = [];
  const answer = await unreadChat(
    {
      rpc: (name, args) => {
        asked.push([name, args]);
        return Promise.resolve({ data: null, error: { code: "PGRST202" } });
      },
    },
    "m1",
    ["aurora"],
  );
  assertEquals(answer, null);
  assertEquals(asked, [["chat_notice_v1", {
    p_message_id: "m1",
    p_user_ids: ["aurora"],
  }]]);
});

Deno.test("Con su clave, cada persona contesta desde el aviso", async () => {
  const asked: Record<string, unknown>[] = [];
  const keys = await answerKeys(
    {
      rpc: (name, args) => {
        asked.push({ name, ...args });
        // A Benito la base no se la guarda: no está en ese chat.
        return Promise.resolve({
          data: args?.p_user_id !== "benito",
          error: null,
        });
      },
    },
    "m2",
    ["aurora", "benito", "aurora"],
  );
  assertEquals([...keys.keys()], ["aurora"]);
  const key = keys.get("aurora")!;
  assertEquals(
    asked.map((
      { name, p_message_id, p_user_id },
    ) => [name, p_message_id, p_user_id]),
    [
      ["chat_notice_key_v1", "m2", "aurora"],
      ["chat_notice_key_v1", "m2", "benito"],
    ],
  );
  // Lo que se guarda es la huella, nunca la clave.
  assert(/^[0-9a-f]{64}$/.test(key) && asked[0].p_hash !== key);

  const words = unreadWords(
    chat([message(2, "¿Está lista?")]),
    "aurora",
    { id: "m2", created_at: at(2), title: "Rosa", body: "¿Está lista?" },
    false,
  );
  assertEquals(
    buildChatNoticeData(record(2, "¿Está lista?"), words, "/chat", { key }).key,
    key,
  );
  assertEquals(
    "key" in buildChatNoticeData(record(2, "¿Está lista?"), words, "/chat"),
    false,
  );
});

Deno.test("Si la base no guarda la clave, el aviso sale sin botones", async () => {
  const keys = await answerKeys(
    {
      rpc: () =>
        Promise.resolve({ data: null, error: { message: "no existe" } }),
    },
    "m2",
    ["aurora"],
  );
  assertEquals(keys.size, 0);
});
