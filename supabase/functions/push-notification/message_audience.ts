/**
 * De qué chat es un mensaje y quiénes son su gente, leído de una vez.
 *
 * El chat manda: dice de qué taller es, y sólo a los de ese taller se les
 * avisa. El mensaje también trae su taller, así que la gente se pide al mismo
 * tiempo que el chat; si no es el mismo, nada de eso se usa. Antes era una
 * lectura después de la otra, y el aviso las esperaba todas (2026-12-31).
 */
import type {
  PushConversation,
  PushMessageRecord,
  PushParticipant,
} from "./recipient_policy.ts";

interface MemberRow {
  user_id?: string | null;
  auth_user_id?: string | null;
  name?: string | null;
}

export type MessageAudience =
  | {
    is: "found";
    conversation: PushConversation;
    participants: PushParticipant[];
    staffIds: string[];
    /** Los clientes con cuenta: su usuario y su nombre. */
    customers: Map<string, string | null>;
  }
  /** No es un chat del equipo ni de atención, o ya no está. */
  | { is: "not_a_chat" }
  /** El mensaje dice un taller y el chat es de otro. */
  | { is: "another_shop" }
  | { is: "failed"; what: "chat" | "people"; error: unknown };

/** Lo que se usa del cliente de Supabase. */
interface Read extends PromiseLike<{ data: unknown; error: unknown }> {
  select(columns: string): Read;
  eq(column: string, value: string): Read;
  or(filters: string): Read;
  not(column: string, operator: string, value: unknown): Read;
  maybeSingle(): Read;
}
interface Database {
  from(table: string): unknown;
}

// Una cuenta de antes de la marca no la trae: sigue activa.
const isActive = "is_active.eq.true,is_active.is.null";

export async function messageAudience(
  supabase: Database,
  record: Pick<PushMessageRecord, "conversation_id" | "tenant_id">,
): Promise<MessageAudience> {
  const from = (table: string) => supabase.from(table) as Read;
  const people = (tenantId: string) =>
    Promise.all([
      from("conversation_participants")
        .select("user_id, tenant_id")
        .eq("conversation_id", record.conversation_id)
        .eq("tenant_id", tenantId),
      from("user_profiles")
        .select("user_id")
        .eq("tenant_id", tenantId)
        .or(isActive),
      from("customers")
        .select("auth_user_id, name")
        .eq("tenant_id", tenantId)
        .or(isActive)
        .not("auth_user_id", "is", null),
    ]);

  const [chat, together] = await Promise.all([
    from("conversations")
      .select("id, tenant_id, type, channel, counterparty_type, title")
      .eq("id", record.conversation_id)
      .maybeSingle(),
    record.tenant_id ? people(record.tenant_id) : null,
  ]);
  if (chat.error) return { is: "failed", what: "chat", error: chat.error };
  const conversation = chat.data as PushConversation | null;
  if (
    !conversation?.tenant_id ||
    !["internal", "support"].includes(conversation.type)
  ) return { is: "not_a_chat" };
  if (
    record.tenant_id != null && record.tenant_id !== conversation.tenant_id
  ) return { is: "another_shop" };

  const [participants, staff, customers] = together ??
    await people(conversation.tenant_id);
  const error = participants.error ?? staff.error ?? customers.error;
  if (error) return { is: "failed", what: "people", error };
  return {
    is: "found",
    conversation,
    participants: (participants.data ?? []) as PushParticipant[],
    staffIds: ((staff.data ?? []) as MemberRow[])
      .flatMap((row) => row.user_id ? [row.user_id] : []),
    customers: new Map(
      ((customers.data ?? []) as MemberRow[]).flatMap((row) =>
        row.auth_user_id ? [[row.auth_user_id, row.name || null] as const] : []
      ),
    ),
  };
}
