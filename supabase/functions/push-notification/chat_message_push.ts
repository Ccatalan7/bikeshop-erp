/**
 * El aviso de un chat, como el de WhatsApp (dueño, 2026-12-30: «que siempre la
 * notificación muestre el último mensaje, pero si uno aprieta el drop down que
 * muestre toda la historia de los mensajes nuevos hacia atrás»): uno por
 * conversación, con todo lo que esa persona tiene sin leer.
 *
 * En Android lo dibuja el teléfono (`ChatNotice.kt`), así que a él le llegan
 * sólo los datos, y cada aviso trae todo lo que hay que mostrar: el teléfono no
 * junta mensajes ni pide nada. Un navegador recibe lo mismo en palabras. La app
 * que no dice su versión recibe el aviso de siempre.
 *
 * Reglas puras, con su prueba en `chat_message_push_test.ts`.
 */
import { hasButtons, newButtonKey } from "./bank_transfer_push.ts";
import {
  buildMessagingPushData,
  isSilentMessagingRow,
  messagePushBody,
  type PushMessageRecord,
} from "./recipient_policy.ts";
import {
  TEAM_MESSAGE_LENGTH,
  teamChatRoute,
  withWhatItIsAbout,
} from "./team_message_push.ts";

/** La app que dice qué versión es dibuja ella sus avisos, también los del chat. */
export const drawsChats = hasButtons;

/** Un mensaje como lo entrega `chat_notice_v1` (20261231430000). */
export interface UnreadMessage {
  id: string;
  message_sequence: number;
  created_at: string;
  sender_id: string | null;
  /** Quién lo escribió, en un chat del equipo. */
  who?: string | null;
  type: string | null;
  content: string | null;
  metadata?: Record<string, unknown> | null;
}

export interface UnreadChat {
  group: boolean;
  /** El proveedor o el grupo. Vacío: se llama como quien escribe. */
  title: string | null;
  /** Su logo o su foto, si tiene. */
  photo: string | null;
  people: { user_id: string; unread: number; messages: UnreadMessage[] }[];
}

/** Una línea del aviso: qué dice, cuándo y, en un grupo, quién. */
export interface ChatLine {
  t: string;
  at: number;
  w?: string;
}

export interface UnreadWords {
  title: string;
  /** Del más antiguo al último. */
  lines: ChatLine[];
  unread: number;
  photo: string | null;
  group: boolean;
}

/** Los que se ven al abrir el aviso. Android muestra a lo más siete. */
export const CHAT_NOTICE_LINES = 7;

/** Lo que cabe de un mensaje: abierto, el aviso muestra varias líneas de cada uno. */
const lineLength = TEAM_MESSAGE_LENGTH;

/** Firebase rechaza un aviso de más de 4.096 bytes, y entonces no suena nada. */
export const PUSH_DATA_BYTES = 3_800;

/** Lo que se usa del cliente de Supabase. */
interface Database {
  rpc(
    name: string,
    args?: Record<string, unknown>,
  ): PromiseLike<{ data: unknown; error: unknown }>;
}

/** `null` con la base de antes: el aviso sale con el mensaje solo. */
export async function unreadChat(
  supabase: Database,
  messageId: string,
  userIds: string[],
): Promise<UnreadChat | null> {
  const { data, error } = await supabase.rpc("chat_notice_v1", {
    p_message_id: messageId,
    p_user_ids: userIds,
  });
  if (!error) return data as UnreadChat | null;
  console.error("Unread messages lookup failed", error);
  return null;
}

/** Quién escribió ese mensaje, si vino con lo sin leer: en los chats del equipo. */
export function writerOf(
  chat: UnreadChat | null,
  messageId: string,
): string | null {
  const said = chat?.people.flatMap((person) => person.messages)
    .find((message) => message.id === messageId);
  return said?.who?.trim() || null;
}

/**
 * La clave con que cada persona contesta desde el aviso de ese mensaje, sin
 * abrir la app (20261231480000). La base guarda sólo su huella. Quien no la
 * recibe ve el aviso sin botones.
 */
export async function answerKeys(
  supabase: Database,
  messageId: string,
  userIds: string[],
): Promise<Map<string, string>> {
  const kept = await Promise.all(
    [...new Set(userIds)].map(async (userId) => {
      const { key, hash } = await newButtonKey();
      const { data, error } = await supabase.rpc("chat_notice_key_v1", {
        p_message_id: messageId,
        p_user_id: userId,
        p_hash: hash,
      });
      if (error) console.error("Chat notice key not kept", error);
      return data === true ? [userId, key] as const : null;
    }),
  );
  return new Map(kept.filter((one) => one !== null));
}

/** Lo que dice un mensaje en el aviso. */
export function saidInNotice(
  message: Pick<UnreadMessage, "type" | "content" | "metadata">,
  betweenTeammates: boolean,
): string {
  const said = messagePushBody(message as PushMessageRecord, lineLength);
  return betweenTeammates ? withWhatItIsAbout(said, message.metadata) : said;
}

function firstName(who: string | null | undefined): string | undefined {
  return who?.trim().split(/\s+/)[0] || undefined;
}

function inWords(
  chat: UnreadChat | null,
  title: string,
  messages: UnreadMessage[],
  total: number,
  say: (message: UnreadMessage) => string,
): UnreadWords {
  const group = chat?.group === true;
  const spoken = messages.filter((message) =>
    !isSilentMessagingRow(message as unknown as PushMessageRecord)
  );
  return {
    title: chat?.title?.trim() || title,
    lines: spoken.slice(-CHAT_NOTICE_LINES).map((message) => {
      const who = group ? firstName(message.who) : undefined;
      return {
        t: say(message),
        at: Date.parse(message.created_at),
        ...(who ? { w: who } : {}),
      };
    }),
    unread: Math.max(
      spoken.length,
      total - (messages.length - spoken.length),
    ),
    photo: chat?.photo ?? null,
    group,
  };
}

/**
 * Lo que le falta por leer a [userId], en palabras. El que se avisa ([now]) va
 * siempre y con sus palabras, que ya esperaron lo que se oye en un audio.
 */
export function unreadWords(
  chat: UnreadChat | null,
  userId: string,
  now: {
    id: string;
    created_at: string;
    title: string;
    body: string;
    who?: string | null;
  },
  betweenTeammates: boolean,
): UnreadWords {
  const mine = chat?.people.find((person) => person.user_id === userId);
  const known = mine?.messages ?? [];
  const messages = known.some((message) => message.id === now.id)
    ? known
    : [...known, {
      id: now.id,
      message_sequence: 0,
      created_at: now.created_at,
      sender_id: null,
      who: now.who,
      type: "text",
      content: now.body,
    }];
  return inWords(
    chat,
    now.title,
    messages,
    mine?.unread ?? 1,
    (message) =>
      message.id === now.id
        ? now.body
        : saidInNotice(message, betweenTeammates),
  );
}

/**
 * Lo que esperaba en un chat del equipo ([asked]), con lo demás sin leer hasta
 * [last]. Una pregunta que vuelve a sonar dice por qué ([note]) y va al final,
 * que es lo que se ve sin abrir el aviso: puede que ya la haya leído, y lo que
 * falta es contestarla.
 */
export function waitedNotice(
  waited: { userId: string; title: string },
  asked: PushMessageRecord[],
  last: PushMessageRecord,
  chat: UnreadChat | null,
  note: string | null,
  key?: string | null,
): Record<string, string> {
  const mine = chat?.people.find((person) => person.user_id === waited.userId);
  const unread = mine?.messages ?? [];
  const waiting = asked.map((message) =>
    unread.find((one) => one.id === message.id) ?? message as UnreadMessage
  );
  const isWaiting = new Set(waiting.map((message) => message.id));
  const rest = unread.filter((message) => !isWaiting.has(message.id));
  const why = note?.trim();
  const messages = why
    ? [...rest, ...waiting]
    : [...rest, ...waiting].sort((a, b) =>
      Number(a.message_sequence) - Number(b.message_sequence)
    );
  const words = inWords(
    chat,
    messages.findLast((message) => message.who)?.who?.trim() || waited.title,
    messages,
    mine?.unread ?? messages.length,
    (message) => {
      const said = saidInNotice(message, true);
      return why && isWaiting.has(message.id)
        ? `${why[0].toUpperCase()}${why.slice(1)} · ${said}`
        : said;
    },
  );
  return buildChatNoticeData(
    last,
    words,
    teamChatRoute(last.conversation_id),
    { counterpartyType: "internal", again: Boolean(why), key },
  );
}

function bytes(data: Record<string, string>): number {
  const text = new TextEncoder();
  return Object.entries(data).reduce(
    (size, [key, value]) =>
      size + text.encode(key).length + text.encode(value).length,
    0,
  );
}

function shorten(text: string, most: number): string {
  // Por letras enteras: un emoji cortado por la mitad se ve como un cuadro.
  const letters = Array.from(text);
  return letters.length <= most
    ? text
    : `${letters.slice(0, most - 1).join("").trimEnd()}…`;
}

/**
 * Los datos del aviso para `ChatNotice.kt`. Trae también lo que la app usa con
 * la pantalla abierta (`_handleChatPush`), con las mismas llaves de siempre.
 *
 * Si no cabe, primero se acortan los anteriores y después se van los más
 * antiguos: el último siempre se lee, y [UnreadWords.unread] dice cuántos son.
 */
export function buildChatNoticeData(
  record: PushMessageRecord,
  words: UnreadWords,
  route: string,
  options: {
    counterpartyType?: string | null;
    again?: boolean;
    /** Con ella el aviso trae «Responder» y «Marcar como leído». */
    key?: string | null;
  } = {},
): Record<string, string> {
  const last = words.lines[words.lines.length - 1];
  const { click_action: _, ...known } = buildMessagingPushData(
    record,
    words.title,
    shorten(last.t, 200),
    options.counterpartyType ?? null,
  );
  const about = {
    ...known,
    kind: "chat_message",
    content: shorten(known.content, 200),
    route,
    unread: String(words.unread),
    ...(words.photo ? { photo: words.photo } : {}),
    ...(words.group ? { group: "1" } : {}),
    ...(options.again ? { again: "1" } : {}),
    ...(options.key ? { key: options.key } : {}),
  };
  let lines = words.lines;
  const written = () => ({ ...about, messages: JSON.stringify(lines) });
  const fits = () => bytes(written()) <= PUSH_DATA_BYTES;
  if (!fits()) {
    lines = lines.map((line, index) =>
      index === lines.length - 1 ? line : { ...line, t: shorten(line.t, 160) }
    );
  }
  while (!fits() && lines.length > 1) lines = lines.slice(1);
  for (let most = lineLength; !fits() && most > 60; most -= 40) {
    lines = [{ ...lines[0], t: shorten(lines[0].t, most) }];
  }
  return written();
}

/**
 * Lo mismo para un navegador, que muestra un texto: primero el último y debajo
 * los que faltan, en el orden en que llegaron. Un iPhone corta a las cuatro
 * líneas, así que lo nuevo va arriba.
 */
export function unreadInOneText(words: UnreadWords): string {
  const said = (line: ChatLine) => line.w ? `${line.w}: ${line.t}` : line.t;
  const last = said(words.lines[words.lines.length - 1]);
  const before = words.lines.slice(0, -1);
  if (before.length === 0) return last;
  const hidden = words.unread - words.lines.length;
  return `${last}\nAntes: ${hidden > 0 ? `(${hidden} más) ` : ""}${
    before.map((line) => shorten(said(line), 90)).join(" · ")
  }`;
}
