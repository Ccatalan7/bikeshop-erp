/**
 * Los mensajes del equipo (20261231044000). Se diferencian de los demás avisos
 * en dos cosas: a quien marcó su entrada le suenan aunque el taller no haya
 * abierto, y el que no pudo sonar espera.
 *
 * El que espera llega después, junto con los otros de esa persona y con las
 * palabras que armó la base (`TEAM_MESSAGES`).
 */
import {
  CHAT_ROUTE,
  type NoticeDevice,
  noticeDevices,
} from "./notice_devices.ts";

/** Lo que se usa del cliente de Supabase. */
interface Database {
  rpc(
    name: string,
    args?: Record<string, unknown>,
  ): PromiseLike<{ data: unknown; error: unknown }>;
}

/** Con la base de antes, los de siempre: el mensaje suena igual. */
export async function teamMessageDevices(
  supabase: Database,
  tenantId: string,
  userIds: string[],
): Promise<NoticeDevice[]> {
  const { data, error } = await supabase.rpc("team_message_devices_v1", {
    p_tenant_id: tenantId,
    p_user_ids: userIds,
  });
  if (!error) return (data ?? []) as NoticeDevice[];
  console.error("Team message devices lookup failed", error);
  return await noticeDevices(supabase, tenantId, userIds, CHAT_ROUTE);
}

/**
 * Le dice a la base a quién se le avisó. A quien no, el mensaje le espera. Si
 * esto falla, el aviso ya salió: sólo se anota.
 */
export async function tellWhoHeard(
  supabase: Database,
  messageIds: string[],
  recipients: string[],
  heard: Set<string>,
): Promise<void> {
  const { error } = await supabase.rpc("team_message_rang_v1", {
    p_message_ids: messageIds,
    p_rang: recipients.filter((person) => heard.has(person)),
    p_missed: recipients.filter((person) => !heard.has(person)),
  });
  if (error) console.error("Team message not noted", error);
}

/** Lo que cabe de un mensaje del equipo: el dueño los dicta, y son largos. */
export const TEAM_MESSAGE_LENGTH = 500;

/** Lee la transcripción de una nota de voz: `state` y `text`. */
export type ReadTranscript = (
  messageId: string,
) => PromiseLike<{ data: unknown; error: unknown }>;

const heardEvery = 1500;

/**
 * Lo que dice una nota de voz, escrito. Queda a los cinco segundos, así que el
 * aviso la espera un poco: quien está con las manos en una bici la lee sin
 * ponerla a sonar. `null` si no se pide, no se entendió o se demora.
 */
export async function voiceNoteWords(
  read: ReadTranscript,
  messageId: string,
  wait: (ms: number) => Promise<unknown> = (ms) =>
    new Promise((resolve) => setTimeout(resolve, ms)),
): Promise<string | null> {
  for (let waited = 0; waited <= 15_000; waited += heardEvery) {
    if (waited > 0) await wait(heardEvery);
    const { data, error } = await read(messageId);
    if (error) return null;
    const heard = data as { state?: string; text?: string | null } | null;
    if (heard?.state === "done") return heard.text?.trim() || null;
    if (heard?.state === "failed" || heard?.state === "skipped") return null;
    // El archivo se guarda después que el mensaje: se le da un momento.
    if (heard == null && waited >= 4 * heardEvery) return null;
  }
  return null;
}

/**
 * «Crown verde · ¿Quedó lista?»: el aviso dice de cuál se habla, como la lista
 * de mensajes. A una nota de voz se le anota apenas sale, así que se vuelve a
 * leer ([metadataNow]) después de oírla.
 */
export function withWhatItIsAbout(said: string, metadata: unknown): string {
  const about = (metadata as { about?: { label?: unknown } } | null)?.about;
  const label = typeof about?.label === "string"
    ? about.label.replaceAll(/\s+/g, " ").trim().slice(0, 80)
    : "";
  return label ? `${label} · ${said}` : said;
}

export function isVoiceNote(record: {
  type?: string | null;
  metadata?: Record<string, unknown> | null;
}): boolean {
  const kind = record.metadata?.content_type ?? record.metadata?.mime_type;
  return ["file", "audio"].includes(record.type ?? "") &&
    typeof kind === "string" && kind.toLowerCase().startsWith("audio/");
}

export interface TeamMessagesRecord {
  tenant_id?: string;
  user_id?: string;
  message_ids?: string[];
  title?: string;
  body?: string;
  route?: string;
  tag?: string;
  /** Por qué vuelve a sonar: «espera respuesta» (20261231430000). */
  note?: string | null;
}

export interface TeamMessagesPush {
  tenantId: string;
  userId: string;
  messageIds: string[];
  title: string;
  body: string;
  route: string;
  tag: string;
  data: Record<string, string>;
}

const chatRoute = "/chat?conversation=";

/** Ese chat, en la bandeja del equipo aunque la app todavía no tenga la lista. */
export const teamChatRoute = (conversationId: string) =>
  `${chatRoute}${conversationId}&counterparty=internal`;

/** Lo que esperaba, en un aviso. `null` si no viene completo. */
export function buildTeamMessagesPush(
  record: TeamMessagesRecord | undefined,
): TeamMessagesPush | null {
  const { tenant_id, user_id, message_ids, title, body, route, tag } = record ??
    {};
  if (
    !tenant_id || !user_id || !Array.isArray(message_ids) ||
    message_ids.length === 0 || !title?.trim() || !body?.trim() || !tag ||
    route !== chatRoute + tag
  ) return null;
  const last = message_ids[message_ids.length - 1];
  return {
    tenantId: tenant_id,
    userId: user_id,
    messageIds: message_ids,
    title,
    body,
    route: teamChatRoute(tag),
    tag,
    // La app lo muestra y lo abre como cualquier mensaje de ese chat.
    data: {
      id: last,
      message_id: last,
      conversation_id: tag,
      sender_id: "team",
      sender_name: title,
      title,
      body,
      type: "text",
      route: teamChatRoute(tag),
      counterparty_type: "internal",
      click_action: "FLUTTER_NOTIFICATION_CLICK",
    },
  };
}
