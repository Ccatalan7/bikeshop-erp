// Contestar un chat, o marcarlo leído, desde su aviso en el teléfono (R-354).
//
// El teléfono no usa la sesión de la persona: trae la clave de ese aviso, y la
// base sabe de quién es, para qué chat y si todavía sirve (20261231480000). La
// respuesta sale por el camino de siempre: WhatsApp por su cola y un chat del
// equipo o de la página como un mensaje más, los dos en la base; Instagram y
// Messenger por `deliverPreparedMetaSend`, igual que `meta-send`.
//
// Nunca lanza ni anota un texto, un nombre o una clave.

import {
  deliverPreparedMetaSend,
  type MetaDeliveryInput,
  type MetaDeliveryResult,
  type MetaDeliveryRpc,
} from "./meta_send_delivery.ts";

export interface NoticeAnswer {
  key: string;
  /** Sin respuesta, sólo se marca leído. */
  reply: { id: string; text: string } | null;
}

/**
 * `sent` y `read`: quedó hecho. `closed`: ese chat ya no recibe texto. `gone`:
 * la clave no sirve. `unsure`: pudo haber salido, y repetirlo lo mandaría dos
 * veces. `failed`: no salió, y se puede repetir. [words] lo dice en el aviso.
 */
export interface NoticeOutcome {
  state: "read" | "sent" | "closed" | "gone" | "unsure" | "failed";
  words?: string;
}

/** Una clave, un uuid y lo que alguien alcanza a escribir en un aviso. */
export const NOTICE_ANSWER_BYTES = 20_000;

/** El teléfono espera cuatro segundos y medio en total. */
const PATIENCE_MS = 2_800;

const NOT_SENT: NoticeOutcome = { state: "failed", words: "No se envió" };

export function parseNoticeAnswer(raw: string): NoticeAnswer | null {
  if (raw.length > NOTICE_ANSWER_BYTES) return null;
  let value: unknown;
  try {
    value = JSON.parse(raw);
  } catch {
    return null;
  }
  if (!value || typeof value !== "object") return null;
  const { key, reply_id: id, text } = value as Record<string, unknown>;
  if (typeof key !== "string" || !/^[0-9a-f]{64}$/.test(key)) return null;
  if (id == null && text == null) return { key, reply: null };
  if (
    typeof id !== "string" || typeof text !== "string" || !text.trim() ||
    !/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(id)
  ) return null;
  return { key, reply: { id, text } };
}

async function sha256Hex(value: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(value),
  );
  return Array.from(
    new Uint8Array(digest),
    (byte) => byte.toString(16).padStart(2, "0"),
  ).join("");
}

interface Work {
  rpc: MetaDeliveryRpc;
  answer: NoticeAnswer;
  graphVersion: string;
  /** Lo que sigue después de contestarle al teléfono. */
  keepWorking: (work: Promise<unknown>) => void;
  deliver?: (input: MetaDeliveryInput) => Promise<MetaDeliveryResult>;
  patienceMs?: number;
}

/** Nulo si la base no contestó: el teléfono lo repite con la misma respuesta. */
export async function answerChatNotice(
  work: Work,
): Promise<NoticeOutcome | null> {
  const { rpc, answer } = work;
  const ask = async (name: string, args: Record<string, unknown>) => {
    const { data, error } = await rpc(name, args);
    if (error) console.error("[CHAT-NOTICE]", name, error.code ?? "");
    return error ? null : data as Record<string, unknown> | null;
  };
  if (!answer.reply) {
    return await ask("chat_notice_read_v1", {
      p_key: answer.key,
    }) as NoticeOutcome | null;
  }
  const said = await ask("chat_notice_reply_v1", {
    p_key: answer.key,
    p_reply_id: answer.reply.id,
    p_text: answer.reply.text,
  });
  if (said?.state !== "meta") return said as NoticeOutcome | null;
  const outcome = await sendByMeta(work, said);
  // Contestar es haberlo leído, igual que al abrir el chat.
  if (outcome.state === "sent") {
    await ask("chat_notice_read_v1", { p_key: answer.key });
  }
  return outcome;
}

async function sendByMeta(
  { rpc, graphVersion, keepWorking, deliver = deliverPreparedMetaSend, patienceMs = PATIENCE_MS }:
    Work,
  said: Record<string, unknown>,
): Promise<NoticeOutcome> {
  const conversationId = String(said.conversation_id);
  const text = String(said.text);
  const { data: prepared, error } = await rpc("begin_meta_outbound_send", {
    p_actor_id: said.actor_id,
    p_conversation_id: conversationId,
    p_idempotency_key: said.client_message_id,
    p_request_fingerprint: await sha256Hex(`${conversationId}\n${text}`),
    p_message_text: text,
  });
  if (error || !prepared) {
    // Instagram no tiene plantillas: hasta que escriba de nuevo no hay cómo.
    if ((error as { hint?: string } | null)?.hint === "reply_window_closed") {
      return {
        state: "closed",
        words: "Cerrado hasta que vuelva a escribir",
      };
    }
    console.error("[CHAT-NOTICE] send not prepared", error?.code ?? "");
    return NOT_SENT;
  }
  const delivery = deliver({
    rpc,
    prepared: prepared as Record<string, unknown>,
    message: text,
    graphVersion,
  }).then(({ body }): NoticeOutcome =>
    body.ok === true
      ? { state: "sent" }
      : body.outcome_unknown === true
      ? { state: "unsure", words: "No se sabe si salió: míralo en el chat" }
      : NOT_SENT
  );
  keepWorking(delivery.catch(() => {}));
  // Meta suele contestar en un segundo. Si se demora, el envío sigue solo y el
  // chat dice cómo terminó.
  let timer: ReturnType<typeof setTimeout> | undefined;
  const late = new Promise<NoticeOutcome>((resolve) => {
    timer = setTimeout(() => resolve({ state: "sent" }), patienceMs);
  });
  try {
    return await Promise.race([delivery, late]);
  } catch {
    return { state: "unsure", words: "No se sabe si salió: míralo en el chat" };
  } finally {
    clearTimeout(timer);
  }
}
