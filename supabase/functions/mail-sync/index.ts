// mail-sync: trae el correo de las casillas de la empresa al servidor.
//
// Entradas:
// - El despacho de pg_cron (`dispatch_mail_sync_v1`): `{run_id, token}` con un
//   token de un solo uso que sólo `claim_mail_sync_run_v1` acepta. Sin JWT.
// - Una persona del equipo con su JWT: `sync` (traer ahora), `prepare`
//   (casillas conectadas y directorio), `body` (el original para leerlo) y
//   `attachment` (un adjunto).
//
// Sólo lee las casillas encendidas (`mail_mailboxes.is_active`). Nunca guarda
// ni devuelve llaves, y nunca registra el contenido de un correo en los logs.

import Anthropic from "npm:@anthropic-ai/sdk@1.16.0";
import { readReceipt, type ReceiptWork } from "./transfer_receipt.ts";
import {
  type ClaudeModelsRpc,
  loadClaudeModels,
  noteClaudeCall,
} from "../_shared/claude_models.ts";
import { claudeCallError, claudeStopReasonError } from "../_shared/claude_stop.ts";
import { recordClaudeUsage } from "../_shared/claude_usage.ts";
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  accessTokenFor,
  downloadMailAttachment,
  type EmailAccount,
  env,
  gmailFetch,
  gmailMessage,
  HttpError,
  loadAccountFor,
  loadMailMessage,
  type Mailbox,
  ProviderError,
  providerMessage,
  UUID,
  zohoBase,
  zohoFetch,
} from "../_shared/mail_attachment.ts";
import {
  gmailBodies,
  gmailIgnored,
  type GmailMessage,
  gmailMessageToRecord,
  gmailSenderProof,
  htmlToText,
  type MailAttachment,
  type MailRecord,
  orderedHeaders,
  parseZohoRead,
  type SenderProof,
  senderProof,
  zohoAttachments,
  zohoFolderLabels,
  zohoHasAttachment,
  type ZohoListItem,
  zohoMessageToRecord,
  type ZohoSyncFolder,
  zohoSyncFolders,
} from "../_shared/mail_sync_parse.ts";
import { readTaxFiles } from "../_shared/mail_tax_file.ts";

declare const EdgeRuntime: { waitUntil(promise: Promise<unknown>): void } | undefined;

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const zohoMailOrigin = Deno.env.get("ZOHO_MAIL_ORIGIN") ?? "https://mail.zoho.com";

/** Cuánto correo hacia atrás entra la primera vez. */
const BACKFILL_DAYS = 120;
/**
 * La cartola del banco se trae completa, sin ese límite: la de hace un año
 * explica el saldo de hoy igual que la de ayer. El dueño creía que tenía que
 * bajarlas y subirlas a mano, y estaban en el correo (2026-12-17).
 */
const STATEMENTS_QUERY = `subject:cartola has:attachment older_than:${
  BACKFILL_DAYS - 1
}d -in:chats -in:drafts`;
/** Una corrida del despacho deja margen bajo el límite de 150 s de la función. */
const RUN_BUDGET_MS = 110_000;
const USER_SYNC_BUDGET_MS = 40_000;
const USER_SYNC_MIN_GAP_MS = 20_000;
const PREPARE_EVERY_MS = 60 * 60 * 1000;
const UPSERT_CHUNK = 20;
const GMAIL_CONCURRENCY = 4;
const ZOHO_CONCURRENCY = 2;
const ZOHO_PAGE = 100;
const ZOHO_NEW_PAGE = 50;

type Admin = ReturnType<typeof adminClient>;
type Json = Record<string, unknown>;

type AuthContext = { userId: string; tenantId: string; role: string };
type Stats = { new: number; updated: number };

class Deadline {
  constructor(readonly at: number) {}
  passed(marginMs = 0) {
    return Date.now() + marginMs >= this.at;
  }
}

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const raw = await req.text();
  if (raw.length > 4096) return json({ error: "Invalid request" }, 400);
  let body: Json;
  try {
    const parsed = raw ? JSON.parse(raw) : {};
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) throw new Error("bad");
    body = parsed as Json;
  } catch (_) {
    return json({ error: "Invalid request" }, 400);
  }

  const admin = adminClient();
  if (isDispatch(body)) return await handleDispatch(admin, body);

  let auth: AuthContext;
  try {
    auth = await requireStaff(req, admin);
  } catch (error) {
    if (error instanceof HttpError) return json({ error: error.message }, error.status);
    return json({ error: "Unauthorized" }, 401);
  }

  try {
    switch (body.action) {
      case "sync":
        return json(
          await syncMailboxes(
            admin,
            auth.tenantId,
            new Deadline(Date.now() + USER_SYNC_BUDGET_MS),
            USER_SYNC_MIN_GAP_MS,
          ),
        );
      case "prepare":
        return json(await handlePrepare(admin, auth));
      case "body":
        return json(await handleBody(admin, auth, body));
      case "attachment":
        return json(
          await downloadMailAttachment(
            admin,
            auth.tenantId,
            body.message_id,
            body.attachment_id ?? body.part_id,
          ),
        );
      default:
        return json({ error: "Unknown action" }, 400);
    }
  } catch (error) {
    const status = error instanceof HttpError ? error.status : 500;
    console.error("[mail-sync] action failed", body.action, safeMessage(error));
    return json({ error: safeMessage(error) }, status);
  }
});

// ---------------------------------------------------------------------------
// Despacho de pg_cron
// ---------------------------------------------------------------------------

function isDispatch(body: Json): body is { run_id: string; token: string } {
  return typeof body.run_id === "string" && UUID.test(body.run_id) &&
    typeof body.token === "string" && /^[0-9a-f]{64}$/.test(body.token);
}

async function handleDispatch(admin: Admin, body: { run_id: string; token: string }) {
  const { data: claimed, error } = await admin.rpc("claim_mail_sync_run_v1", {
    p_run_id: body.run_id,
    p_token: body.token,
  });
  if (error) return json({ error: "Unable to claim dispatch" }, 503);
  if (claimed !== true) return json({ error: "Invalid or consumed dispatch" }, 403);

  const work = (async () => {
    let result: unknown = null;
    let failure: string | null = null;
    try {
      const deadline = new Deadline(Date.now() + RUN_BUDGET_MS);
      result = await syncMailboxes(admin, null, deadline);
      // Sólo en el despacho del servidor, nunca a pedido de una sesión.
      await proveNotices(admin, deadline).catch(() =>
        console.warn("[mail-sync] sender proof unavailable")
      );
      await transferReceipts(admin, deadline).catch(() =>
        console.warn("[mail-sync] transfer receipt worker unavailable")
      );
      await electronicInvoices(admin, deadline).catch(() =>
        console.warn("[mail-sync] electronic invoice worker unavailable")
      );
    } catch (error) {
      failure = safeMessage(error);
    }
    const finished = await admin.rpc("finish_mail_sync_run_v1", {
      p_run_id: body.run_id,
      p_result: result,
      p_error: failure,
    });
    if (finished.error) console.error("[mail-sync] finish failed", finished.error.message);
  })();

  if (typeof EdgeRuntime !== "undefined" && EdgeRuntime?.waitUntil) {
    EdgeRuntime.waitUntil(work);
    return json({ accepted: true }, 202);
  }
  await work;
  return json({ ok: true });
}

// ---------------------------------------------------------------------------
// Los avisos de transferencia guardados antes de que se copiara quién comprobó
// al remitente (20261231390000): se les lee la cabecera una vez. Al terminar la
// corrida, la base decide con eso si el aviso anota el pago.
async function proveNotices(admin: Admin, deadline: Deadline) {
  const { data, error } = await admin.rpc("mail_notices_without_proof_v1", { p_limit: 20 });
  if (error) throw error;
  const pending = (data ?? []) as {
    message_id: string;
    mailbox_id: string;
    provider_message_id: string;
    provider_folder_id: string | null;
  }[];
  for (const boxId of new Set(pending.map((notice) => notice.mailbox_id))) {
    const { data: box, error: missing } = await admin.from("mail_mailboxes")
      .select(
        "id, tenant_id, provider, address, is_active, sync_state, last_synced_at, backfilled_at",
      )
      .eq("id", boxId).single();
    if (missing) throw missing;
    const account = await loadAccountFor(admin, box as Mailbox);
    if (!account) continue;
    const token = await accessTokenFor(admin, account);
    for (const notice of pending.filter((each) => each.mailbox_id === boxId)) {
      if (deadline.passed(20_000)) return;
      let proof: SenderProof = { by: null };
      if (box.provider === "gmail") {
        const message = await gmailMessage(token, notice.provider_message_id);
        if (message) proof = gmailSenderProof(message);
      } else {
        const header = await zohoOptional(
          token,
          `${zohoBase(account)}/folders/${encodeURIComponent(notice.provider_folder_id ?? "")}` +
            `/messages/${encodeURIComponent(notice.provider_message_id)}/header`,
        );
        const raw = (header?.data as Json | undefined)?.headerContent;
        if (typeof raw === "string") proof = senderProof(orderedHeaders(raw), "zoho");
      }
      const saved = await admin.rpc("mail_sender_proof_v1", {
        p_message_id: notice.message_id,
        p_proof: proof,
      });
      if (saved.error) throw saved.error;
    }
  }
}

// ---------------------------------------------------------------------------
// Una falla de lectura queda para revisar y nunca invalida la sincronización.
// Ni el adjunto, ni el correo, ni el error del proveedor pasan a la bitácora.
async function transferReceipts(admin: Admin, deadline: Deadline) {
  const rpc: ClaudeModelsRpc = (fn, args) => admin.rpc(fn, args);
  while (!deadline.passed(25_000)) {
    const { data, error } = await admin.rpc("claim_online_transfer_receipt_v1");
    if (error) throw error;
    if (!data) return;
    const work = data as ReceiptWork;
    let model = "";
    const observation = await readReceipt(work, {
      download: (id) => downloadMailAttachment(admin, work.tenant_id, work.message_id, id),
      // El modelo se pregunta sólo cuando hay algo que leer. Anotar cómo salió
      // es lo que deja volver al anterior si uno nuevo empieza a fallar.
      read: async (request) => {
        ({ transfer_receipt: model } = await loadClaudeModels(rpc));
        const client = new Anthropic({
          apiKey: env("ANTHROPIC_API_KEY"),
          timeout: 15_000,
          maxRetries: 0,
        });
        let failure: string | null = null;
        try {
          const message = await client.messages.create(
            { ...request, model } as unknown as Parameters<typeof client.messages.create>[0],
          ) as unknown as Json;
          failure = claudeStopReasonError(message.stop_reason);
          return message;
        } catch (error) {
          failure = claudeCallError(error);
          throw error;
        } finally {
          await noteClaudeCall(rpc, { route: "transfer_receipt", model, error: failure });
        }
      },
      usage: async (tokens) => {
        await recordClaudeUsage(admin, {
          task: "mail_receipt_read",
          tenantId: work.tenant_id,
          askedBy: null,
          model,
          tokens,
        });
      },
    }).catch(() => ({}));
    const finished = await admin.rpc("finish_online_transfer_receipt_v1", {
      p_lease: work.lease,
      p_observation: observation,
    });
    if (finished.error) throw finished.error;
  }
}

// Las facturas electrónicas que llegaron (20261229000000): se bajan tal como
// vienen y la base las lee.
async function electronicInvoices(admin: Admin, deadline: Deadline) {
  await readTaxFiles({
    goesOn: () => !deadline.passed(20_000),
    claim: async () => {
      const { data, error } = await admin.rpc("claim_mail_tax_file_v1");
      if (error) throw error;
      return data as { tenant_id: string; message_id: string; part: string } | null;
    },
    download: (file) => downloadMailAttachment(admin, file.tenant_id, file.message_id, file.part),
    save: async (file, xml, failure) => {
      const { error } = await admin.rpc("save_mail_tax_file_v1", {
        p_message_id: file.message_id,
        p_part: file.part,
        p_xml: xml,
        p_error: failure,
      });
      if (error) throw error;
    },
  });
}

// ---------------------------------------------------------------------------
// Sincronización
// ---------------------------------------------------------------------------

async function syncMailboxes(
  admin: Admin,
  tenantId: string | null,
  deadline: Deadline,
  minGapMs = 0,
) {
  let query = admin
    .from("mail_mailboxes")
    .select(
      "id, tenant_id, provider, address, is_active, sync_state, last_synced_at, backfilled_at",
    )
    .eq("is_active", true)
    .order("last_synced_at", { ascending: true, nullsFirst: true });
  if (tenantId) query = query.eq("tenant_id", tenantId);
  const { data, error } = await query;
  if (error) throw error;
  const mailboxes = (data ?? []) as Mailbox[];
  await prepareTenantsIfStale(admin, mailboxes);

  const report: Json[] = [];
  for (const mailbox of mailboxes) {
    if (deadline.passed(10_000)) {
      report.push({ mailbox: mailbox.id, skipped: "deadline" });
      continue;
    }
    if (
      minGapMs && mailbox.last_synced_at &&
      Date.now() - Date.parse(mailbox.last_synced_at) < minGapMs
    ) {
      report.push({ mailbox: mailbox.id, skipped: "recent" });
      continue;
    }
    try {
      const account = await loadAccountFor(admin, mailbox);
      if (!account) {
        await updateMailbox(admin, mailbox, {
          last_sync_error: "Nadie del equipo tiene esta casilla conectada en el ERP.",
        });
        report.push({ mailbox: mailbox.id, error: "no_connection" });
        continue;
      }
      const stats = mailbox.provider === "gmail"
        ? await syncGmail(admin, mailbox, account, deadline)
        : await syncZoho(admin, mailbox, account, deadline);
      report.push({ mailbox: mailbox.id, provider: mailbox.provider, ...stats });
    } catch (error) {
      const message = safeMessage(error);
      console.error("[mail-sync] mailbox failed", mailbox.provider, message);
      await updateMailbox(admin, mailbox, { last_sync_error: message.slice(0, 500) }).catch(
        () => {},
      );
      report.push({ mailbox: mailbox.id, error: message.slice(0, 200) });
    }
  }
  return { mailboxes: report };
}

/** Casillas recién conectadas y directorio de remitentes, como mucho una vez por hora. */
async function prepareTenantsIfStale(admin: Admin, mailboxes: Mailbox[]) {
  const byTenant = new Map<string, Mailbox[]>();
  for (const mailbox of mailboxes) {
    byTenant.set(mailbox.tenant_id, [...(byTenant.get(mailbox.tenant_id) ?? []), mailbox]);
  }
  for (const [tenant, list] of byTenant) {
    const oldest = Math.min(
      ...list.map((m) => Date.parse(String(m.sync_state?.prepared_at ?? "")) || 0),
    );
    if (Date.now() - oldest < PREPARE_EVERY_MS) continue;
    const { error } = await admin.rpc("mail_prepare_tenant_v1", { p_tenant_id: tenant });
    if (error) {
      console.error("[mail-sync] prepare failed", error.message);
      continue;
    }
    const preparedAt = new Date().toISOString();
    for (const mailbox of list) {
      await saveState(admin, mailbox, { ...(mailbox.sync_state ?? {}), prepared_at: preparedAt });
    }
  }
}

async function saveState(admin: Admin, mailbox: Mailbox, state: Json, extra: Json = {}) {
  mailbox.sync_state = state;
  await updateMailbox(admin, mailbox, { sync_state: state, ...extra });
}

async function updateMailbox(admin: Admin, mailbox: Mailbox, patch: Json) {
  const { error } = await admin
    .from("mail_mailboxes")
    .update(patch)
    .eq("id", mailbox.id)
    .eq("tenant_id", mailbox.tenant_id);
  if (error) throw error;
}

/** Ids del proveedor que ya están guardados, con su estado de leído. */
async function knownMessages(admin: Admin, mailboxId: string, ids: string[]) {
  const known = new Map<string, { read: boolean; labels: string[] }>();
  const unique = [...new Set(ids.filter(Boolean))];
  for (let i = 0; i < unique.length; i += 100) {
    const { data, error } = await admin
      .from("mail_messages")
      .select("provider_message_id, provider_read, labels")
      .eq("mailbox_id", mailboxId)
      .in("provider_message_id", unique.slice(i, i + 100));
    if (error) throw error;
    for (const row of data ?? []) {
      known.set(String(row.provider_message_id), {
        read: row.provider_read === true,
        labels: Array.isArray(row.labels) ? row.labels.map(String) : [],
      });
    }
  }
  return known;
}

async function upsert(admin: Admin, mailboxId: string, records: MailRecord[], stats: Stats) {
  for (let i = 0; i < records.length; i += UPSERT_CHUNK) {
    const chunk = records.slice(i, i + UPSERT_CHUNK);
    if (!chunk.length) continue;
    const { data, error } = await admin.rpc("mail_upsert_messages_v1", {
      p_mailbox_id: mailboxId,
      p_messages: chunk,
    });
    if (error) throw error;
    const result = (data ?? {}) as Json;
    stats.new += Number(result.new ?? 0);
    stats.updated += Number(result.updated ?? 0);
  }
}

// ---------------------------------------------------------------------------
// Gmail
// ---------------------------------------------------------------------------

async function syncGmail(
  admin: Admin,
  mailbox: Mailbox,
  account: EmailAccount,
  deadline: Deadline,
) {
  const token = await accessTokenFor(admin, account);
  const state: Json = { ...(mailbox.sync_state ?? {}) };
  const stats: Stats = { new: 0, updated: 0 };

  if (typeof state.history_id !== "string" || !state.history_id) {
    // Primera vez: desde aquí lo nuevo llega por el historial; lo de antes, por
    // el relleno de abajo.
    const profile = await gmailJson(token, "/profile");
    state.history_id = String(profile.historyId ?? "");
    state.backfill_page_token = null;
    await saveState(admin, mailbox, state);
  } else {
    const changes = await gmailHistory(token, String(state.history_id), deadline);
    if (changes.expired) {
      const profile = await gmailJson(token, "/profile");
      state.history_id = String(profile.historyId ?? "");
      const recent = await gmailListIds(token, "newer_than:3d -in:chats -in:drafts", null, 500);
      await gmailStore(admin, mailbox, token, recent.ids, stats, deadline);
    } else {
      await gmailStore(admin, mailbox, token, changes.added, stats, deadline);
      await gmailRelabel(admin, mailbox, token, changes.relabeled, stats, deadline);
      if (changes.historyId) state.history_id = changes.historyId;
    }
    await saveState(admin, mailbox, state);
  }

  let backfilled = Boolean(mailbox.backfilled_at);
  while (!backfilled && !deadline.passed(15_000)) {
    const pageToken = typeof state.backfill_page_token === "string"
      ? state.backfill_page_token
      : null;
    const page = await gmailListIds(
      token,
      `newer_than:${BACKFILL_DAYS}d -in:chats -in:drafts`,
      pageToken,
      100,
    );
    const complete = await gmailStore(admin, mailbox, token, page.ids, stats, deadline);
    if (!complete) break; // se repite la misma página la próxima vez
    state.backfill_page_token = page.nextPageToken;
    backfilled = !page.nextPageToken;
    await saveState(
      admin,
      mailbox,
      state,
      backfilled ? { backfilled_at: new Date().toISOString() } : {},
    );
  }

  while (backfilled && !state.statements_backfilled_at && !deadline.passed(15_000)) {
    const pageToken = typeof state.statements_page_token === "string"
      ? state.statements_page_token
      : null;
    const page = await gmailListIds(token, STATEMENTS_QUERY, pageToken, 100);
    const complete = await gmailStore(admin, mailbox, token, page.ids, stats, deadline);
    if (!complete) break;
    state.statements_page_token = page.nextPageToken;
    if (!page.nextPageToken) state.statements_backfilled_at = new Date().toISOString();
    await saveState(admin, mailbox, state);
  }

  await updateMailbox(admin, mailbox, {
    last_synced_at: new Date().toISOString(),
    last_sync_error: null,
  });
  return { ...stats, backfilled };
}

async function gmailHistory(token: string, startHistoryId: string, deadline: Deadline) {
  const added = new Set<string>();
  const relabeled = new Map<string, string[]>();
  let pageToken: string | null = null;
  let historyId: string | null = null;
  do {
    const params = new URLSearchParams({ startHistoryId, maxResults: "500" });
    for (const type of ["messageAdded", "labelAdded", "labelRemoved"]) {
      params.append("historyTypes", type);
    }
    if (pageToken) params.set("pageToken", pageToken);
    const response = await gmailFetch(token, `/history?${params}`);
    if (response.status === 404) {
      await response.body?.cancel();
      return { expired: true, added: [] as string[], relabeled, historyId: null };
    }
    const payload = await response.json().catch(() => ({})) as Json;
    if (!response.ok) {
      throw new ProviderError(
        `Gmail ${response.status}: ${providerMessage(payload)}`,
        response.status,
      );
    }
    for (const entry of (payload.history ?? []) as Json[]) {
      for (const item of (entry.messagesAdded ?? []) as Json[]) {
        const message = (item.message ?? {}) as GmailMessage;
        if (message.id && !gmailIgnored(message.labelIds)) added.add(message.id);
      }
      for (
        const item of [
          ...((entry.labelsAdded ?? []) as Json[]),
          ...((entry.labelsRemoved ?? []) as Json[]),
        ]
      ) {
        const message = (item.message ?? {}) as GmailMessage;
        if (message.id) relabeled.set(message.id, message.labelIds ?? []);
      }
    }
    if (payload.historyId) historyId = String(payload.historyId);
    pageToken = typeof payload.nextPageToken === "string" ? payload.nextPageToken : null;
  } while (pageToken && !deadline.passed(20_000));
  // Si quedó una página sin leer, el historial se retoma desde el mismo punto.
  return { expired: false, added: [...added], relabeled, historyId: pageToken ? null : historyId };
}

async function gmailListIds(token: string, q: string, pageToken: string | null, max: number) {
  const params = new URLSearchParams({ q, maxResults: String(max) });
  if (pageToken) params.set("pageToken", pageToken);
  const payload = await gmailJson(token, `/messages?${params}`);
  const ids = ((payload.messages ?? []) as Json[]).map((m) => String(m.id ?? "")).filter(Boolean);
  return {
    ids,
    nextPageToken: typeof payload.nextPageToken === "string" ? payload.nextPageToken : null,
  };
}

/** Guarda los mensajes que faltan. Devuelve false si se acabó el tiempo a mitad. */
async function gmailStore(
  admin: Admin,
  mailbox: Mailbox,
  token: string,
  ids: string[],
  stats: Stats,
  deadline: Deadline,
): Promise<boolean> {
  const known = await knownMessages(admin, mailbox.id, ids);
  const missing = [...new Set(ids)].filter((id) => !known.has(id));
  for (let i = 0; i < missing.length; i += UPSERT_CHUNK) {
    if (deadline.passed(8_000)) return false;
    const messages = await mapLimit(
      missing.slice(i, i + UPSERT_CHUNK),
      GMAIL_CONCURRENCY,
      (id) => gmailMessage(token, id),
    );
    const records = messages
      .filter((message): message is GmailMessage =>
        message !== null && !gmailIgnored(message.labelIds)
      )
      .map(gmailMessageToRecord)
      .filter((record): record is MailRecord => record !== null);
    await upsert(admin, mailbox.id, records, stats);
  }
  return true;
}

/** Cambios de etiquetas (leído, archivado en Gmail): sólo se tocan los que cambiaron. */
async function gmailRelabel(
  admin: Admin,
  mailbox: Mailbox,
  token: string,
  relabeled: Map<string, string[]>,
  stats: Stats,
  deadline: Deadline,
) {
  if (!relabeled.size) return;
  const known = await knownMessages(admin, mailbox.id, [...relabeled.keys()]);
  const unknown: string[] = [];
  const updates: MailRecord[] = [];
  for (const [id, labels] of relabeled) {
    const stored = known.get(id);
    if (!stored) {
      if (!gmailIgnored(labels)) unknown.push(id);
      continue;
    }
    const same = stored.labels.length === labels.length &&
      stored.labels.every((label) => labels.includes(label));
    if (same) continue;
    updates.push(minimalRecord(id, labels, !labels.includes("UNREAD"), labels.includes("INBOX")));
  }
  await upsert(admin, mailbox.id, updates, stats);
  if (unknown.length) await gmailStore(admin, mailbox, token, unknown, stats, deadline);
}

function minimalRecord(id: string, labels: string[], read: boolean, inInbox: boolean): MailRecord {
  return {
    provider_message_id: id,
    provider_thread_id: null,
    provider_folder_id: null,
    rfc_message_id: null,
    in_reply_to: null,
    reference_ids: [],
    direction: labels.includes("SENT") ? "out" : "in",
    from_address: "",
    from_name: null,
    to_addresses: [],
    cc_addresses: [],
    subject: "",
    snippet: null,
    body_text: null,
    has_attachments: false,
    attachments: [],
    labels,
    provider_read: read,
    in_inbox: inInbox,
    is_bulk: false,
    received_at: new Date().toISOString(),
  };
}

async function gmailJson(token: string, path: string): Promise<Json> {
  const response = await gmailFetch(token, path);
  const payload = await response.json().catch(() => ({})) as Json;
  if (!response.ok) {
    throw new ProviderError(
      `Gmail ${response.status}: ${providerMessage(payload)}`,
      response.status,
    );
  }
  return payload;
}

// ---------------------------------------------------------------------------
// Zoho
// ---------------------------------------------------------------------------

type ZohoFolder = ZohoSyncFolder;

/** Cada cuánto se vuelve a pedir la lista de carpetas (el usuario crea nuevas). */
const ZOHO_FOLDERS_TTL_MS = 6 * 60 * 60 * 1000;

async function syncZoho(admin: Admin, mailbox: Mailbox, account: EmailAccount, deadline: Deadline) {
  const token = await accessTokenFor(admin, account);
  const accountId = (account.provider_account_id ?? "").trim();
  if (!accountId) throw new Error("La conexión de Zoho no tiene el id de su cuenta.");
  const base = `${zohoMailOrigin}/api/accounts/${encodeURIComponent(accountId)}`;
  const state: Json = { ...(mailbox.sync_state ?? {}) };
  const stats: Stats = { new: 0, updated: 0 };

  const folders = await zohoFoldersFor(token, base, state);
  await saveState(admin, mailbox, state);

  const horizon = Date.now() - BACKFILL_DAYS * 24 * 60 * 60 * 1000;
  const backfill = {
    ...((state.backfill ?? {}) as Record<string, { start: number; done: boolean }>),
  };

  for (const folder of folders) {
    if (deadline.passed(15_000)) break;
    const key = zohoBackfillKey(folder);

    // Lo nuevo: desde arriba mientras aparezcan correos que no tenemos.
    for (
      let page = 0, start = 1;
      page < 3 && !deadline.passed(15_000);
      page++, start += ZOHO_NEW_PAGE
    ) {
      const items = await zohoList(token, base, folder.id, start, ZOHO_NEW_PAGE);
      const result = await zohoStore(
        admin,
        mailbox,
        token,
        base,
        items,
        folder,
        stats,
        deadline,
        page === 0,
      );
      if (!result.complete || result.unknown === 0 || items.length < ZOHO_NEW_PAGE) break;
    }

    // Lo de antes: se retoma donde quedó, hasta el horizonte.
    const progress = backfill[key] ?? { start: 1, done: false };
    while (!progress.done && !deadline.passed(15_000)) {
      const items = await zohoList(token, base, folder.id, progress.start, ZOHO_PAGE);
      const inHorizon = items.filter((item) => Number(item.receivedTime ?? 0) >= horizon);
      const result = await zohoStore(
        admin,
        mailbox,
        token,
        base,
        inHorizon,
        folder,
        stats,
        deadline,
        false,
      );
      if (!result.complete) break;
      progress.start += items.length;
      if (items.length < ZOHO_PAGE || inHorizon.length < items.length) progress.done = true;
      backfill[key] = progress;
      state.backfill = backfill;
      await saveState(admin, mailbox, state);
    }
  }

  const done = folders.every((folder) => backfill[zohoBackfillKey(folder)]?.done === true);
  const now = new Date().toISOString();
  await updateMailbox(admin, mailbox, {
    last_synced_at: now,
    last_sync_error: null,
    ...(done && !mailbox.backfilled_at ? { backfilled_at: now } : {}),
  });
  return { ...stats, backfilled: done };
}

/** Entrada y Enviados conservan su clave de relleno de antes; las demás, su id. */
function zohoBackfillKey(folder: ZohoFolder): string {
  return folder.kind === "inbox" || folder.kind === "sent" ? folder.kind : folder.id;
}

/**
 * Las carpetas que se sincronizan. Antes eran sólo Entrada y Enviados, y lo
 * que el filtro inteligente de Zoho archiva en Notification o Newsletter —un
 * código de verificación de Meta, por ejemplo— nunca llegaba al ERP
 * (2026-11-08). La lista se guarda en el estado y se renueva cada 6 horas.
 */
async function zohoFoldersFor(token: string, base: string, state: Json): Promise<ZohoFolder[]> {
  const checkedAt = Date.parse(String(state.folders_checked_at ?? ""));
  const cached = Array.isArray(state.folder_list) ? state.folder_list as ZohoFolder[] : null;
  if (
    cached && cached.length > 0 && Number.isFinite(checkedAt) &&
    Date.now() - checkedAt < ZOHO_FOLDERS_TTL_MS
  ) {
    return cached;
  }
  const payload = await zohoJson(token, `${base}/folders`);
  const folders = zohoSyncFolders(
    (Array.isArray(payload.data) ? payload.data : []) as Json[],
  );
  if (!folders.some((folder) => folder.kind === "inbox")) {
    throw new Error("Zoho no devolvió la bandeja de entrada.");
  }
  state.folder_list = folders;
  state.folders_checked_at = new Date().toISOString();
  state.folders = {
    inbox: folders.find((folder) => folder.kind === "inbox")?.id,
    sent: folders.find((folder) => folder.kind === "sent")?.id,
  };
  return folders;
}

async function zohoList(
  token: string,
  base: string,
  folderId: string,
  start: number,
  limit: number,
) {
  const payload = await zohoJson(
    token,
    `${base}/messages/view?folderId=${encodeURIComponent(folderId)}&start=${start}&limit=${limit}`,
  );
  const root = payload.data;
  if (Array.isArray(root)) return root as ZohoListItem[];
  if (root && typeof root === "object") {
    for (const key of ["messages", "messageList"]) {
      const value = (root as Json)[key];
      if (Array.isArray(value)) return value as ZohoListItem[];
    }
  }
  return [];
}

async function zohoStore(
  admin: Admin,
  mailbox: Mailbox,
  token: string,
  base: string,
  items: ZohoListItem[],
  folder: ZohoFolder,
  stats: Stats,
  deadline: Deadline,
  refreshKnown: boolean,
): Promise<{ complete: boolean; unknown: number }> {
  const known = await knownMessages(
    admin,
    mailbox.id,
    items.map((item) => String(item.messageId ?? "")),
  );
  const unknown = items.filter((item) => item.messageId && !known.has(String(item.messageId)));

  if (refreshKnown) {
    // Leído en Zoho, o movido de carpeta (archivado, sacado de Notification):
    // sólo se escriben los que cambiaron.
    const folderLabels = zohoFolderLabels(folder.kind).join("|");
    const changed = items
      .filter((item) => {
        const stored = known.get(String(item.messageId ?? ""));
        return stored !== undefined && (
          stored.read !== parseZohoRead(item.isRead ?? item.status) ||
          stored.labels.join("|") !== folderLabels
        );
      })
      .map((item) => zohoMessageToRecord(item, folder))
      .filter((record): record is MailRecord => record !== null);
    await upsert(admin, mailbox.id, changed, stats);
  }

  for (let i = 0; i < unknown.length; i += 10) {
    if (deadline.passed(8_000)) return { complete: false, unknown: unknown.length };
    const records = await mapLimit(
      unknown.slice(i, i + 10),
      ZOHO_CONCURRENCY,
      (item) => zohoDetails(token, base, item, folder),
    );
    await upsert(
      admin,
      mailbox.id,
      records.filter((record): record is MailRecord => record !== null),
      stats,
    );
  }
  return { complete: true, unknown: unknown.length };
}

async function zohoDetails(
  token: string,
  base: string,
  item: ZohoListItem,
  folder: ZohoFolder,
): Promise<MailRecord | null> {
  const messageId = String(item.messageId ?? "").trim();
  if (!messageId) return null;
  const folderId = String(item.folderId ?? folder.id);
  const path = `${base}/folders/${encodeURIComponent(folderId)}/messages/${
    encodeURIComponent(messageId)
  }`;

  const content = await zohoOptional(token, `${path}/content`);
  const html = typeof (content?.data as Json | undefined)?.content === "string"
    ? String((content?.data as Json).content)
    : null;
  let rawHeaders: string | null = null;
  if (folder.kind !== "sent") {
    const header = await zohoOptional(token, `${path}/header`);
    const value = (header?.data as Json | undefined)?.headerContent;
    rawHeaders = typeof value === "string" ? value : null;
  }
  let attachments: MailAttachment[] = [];
  if (zohoHasAttachment(item)) {
    const info = await zohoOptional(token, `${path}/attachmentinfo?includeInline=false`);
    attachments = info ? zohoAttachments(info) : [];
  }
  return zohoMessageToRecord(item, { id: folderId, kind: folder.kind }, {
    html,
    rawHeaders,
    attachments,
  });
}

/** Un detalle que puede faltar (borrado, sin permiso): null. Un límite de uso corta la corrida. */
async function zohoOptional(token: string, url: string): Promise<Json | null> {
  try {
    return await zohoJson(token, url);
  } catch (error) {
    if (error instanceof ProviderError && (error.status === 400 || error.status === 404)) {
      return null;
    }
    throw error;
  }
}

async function zohoJson(token: string, url: string): Promise<Json> {
  const response = await zohoFetch(token, url);
  const payload = await response.json().catch(() => ({})) as Json;
  if (!response.ok) {
    throw new ProviderError(
      `Zoho ${response.status}: ${providerMessage(payload)}`,
      response.status,
    );
  }
  return payload;
}

// ---------------------------------------------------------------------------
// Acciones de la app
// ---------------------------------------------------------------------------

async function handlePrepare(admin: Admin, auth: AuthContext) {
  const { error } = await admin.rpc("mail_prepare_tenant_v1", { p_tenant_id: auth.tenantId });
  if (error) throw error;
  const { data, error: listError } = await admin
    .from("mail_mailboxes")
    .select("id, provider, address, is_active, last_synced_at, last_sync_error, backfilled_at")
    .eq("tenant_id", auth.tenantId)
    .order("address");
  if (listError) throw listError;
  return { mailboxes: data ?? [] };
}

async function handleBody(admin: Admin, auth: AuthContext, body: Json) {
  const { message, mailbox, account } = await loadMailMessage(
    admin,
    auth.tenantId,
    body.message_id,
  );
  const token = await accessTokenFor(admin, account);
  if (mailbox.provider === "gmail") {
    const full = await gmailMessage(token, message.provider_message_id);
    if (!full) throw new HttpError(404, "El correo ya no está en Gmail.");
    const { text, html } = gmailBodies(full);
    return { html, text };
  }
  const base = zohoBase(account);
  const folderId = message.provider_folder_id ?? "";
  const content = await zohoOptional(
    token,
    `${base}/folders/${encodeURIComponent(folderId)}/messages/${
      encodeURIComponent(message.provider_message_id)
    }/content`,
  );
  const html = typeof (content?.data as Json | undefined)?.content === "string"
    ? String((content?.data as Json).content)
    : null;
  if (html === null) throw new HttpError(404, "El correo ya no está en Zoho.");
  return { html, text: htmlToText(html) };
}

// ---------------------------------------------------------------------------
// Utilidades
// ---------------------------------------------------------------------------

async function requireStaff(req: Request, admin: Admin): Promise<AuthContext> {
  const authHeader = req.headers.get("Authorization");
  if (!authHeader) throw new Error("Unauthorized");
  const userClient = createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data, error } = await userClient.auth.getUser();
  if (error || !data.user) throw new Error("Unauthorized");
  const { data: profile, error: profileError } = await admin
    .from("user_profiles")
    .select("tenant_id, role, is_active")
    .eq("user_id", data.user.id)
    .maybeSingle();
  if (profileError || !profile?.tenant_id || profile.is_active === false) {
    throw new Error("Unauthorized");
  }
  // Un correo entero o un adjunto se bajan con las llaves del servidor: quién puede leerlos lo dice la
  // base, con la misma regla de la bandeja.
  const { data: reads, error: readsError } = await userClient.rpc("mail_can_read_v1");
  if (readsError) throw readsError;
  if (reads !== true) throw new HttpError(403, "Tu cuenta no abre el correo del negocio.");
  return {
    userId: data.user.id,
    tenantId: String(profile.tenant_id),
    role: String(profile.role ?? ""),
  };
}

async function mapLimit<T, R>(
  items: T[],
  limit: number,
  task: (item: T) => Promise<R>,
): Promise<R[]> {
  const results = new Array<R>(items.length);
  let next = 0;
  const worker = async () => {
    while (next < items.length) {
      const index = next++;
      results[index] = await task(items[index]);
    }
  };
  await Promise.all(Array.from({ length: Math.min(limit, items.length) }, worker));
  return results;
}

function safeMessage(error: unknown): string {
  if (error instanceof Error) return error.message;
  if (error && typeof error === "object" && "message" in error) {
    return String((error as Json).message);
  }
  return String(error);
}

function adminClient() {
  return createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

function json(payload: unknown, status = 200) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}
