// Descarga común para Correo y Conciliación. El llamador resuelve el taller
// desde una sesión de equipo o un boleto canjeado, nunca desde el cuerpo HTTP.
import type { SupabaseClient as Admin } from "https://esm.sh/@supabase/supabase-js@2";
import {
  base64UrlToBase64,
  bytesToBase64,
  gmailAttachments,
  type GmailMessage,
  gmailPartData,
  type MailAttachment,
} from "./mail_sync_parse.ts";

type Json = Record<string, unknown>;

const GMAIL_API = "https://gmail.googleapis.com/gmail/v1/users/me";

const MAX_ATTACHMENT_BYTES = 15 * 1024 * 1024;
export const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export type Mailbox = {
  id: string;
  tenant_id: string;
  provider: "gmail" | "zoho";
  address: string;
  is_active: boolean;
  sync_state: Json | null;
  last_synced_at: string | null;
  backfilled_at: string | null;
  last_sync_error?: string | null;
};

export type EmailAccount = {
  id: string;
  tenant_id: string;
  provider: string;
  account_email: string;
  provider_account_id?: string | null;
  access_token?: string | null;
  refresh_token?: string | null;
  token_type?: string | null;
  scope?: string | null;
  token_expires_at?: string | null;
};

export class HttpError extends Error {
  constructor(readonly status: number, message: string) {
    super(message);
  }
}

export class ProviderError extends Error {
  constructor(message: string, readonly status: number) {
    super(message);
  }
}

export async function loadAccountFor(admin: Admin, mailbox: Mailbox): Promise<EmailAccount | null> {
  const { data, error } = await admin
    .from("email_accounts")
    .select(
      "id, tenant_id, provider, account_email, provider_account_id, access_token, refresh_token, token_type, scope, token_expires_at",
    )
    .eq("tenant_id", mailbox.tenant_id)
    .eq("provider", mailbox.provider)
    .eq("is_active", true);
  if (error) throw error;
  const candidates = ((data ?? []) as EmailAccount[]).filter((account) =>
    (account.account_email ?? "").trim().toLowerCase() === mailbox.address &&
    (account.refresh_token ?? "").trim() !== ""
  );
  candidates.sort((a, b) =>
    (Date.parse(b.token_expires_at ?? "") || 0) - (Date.parse(a.token_expires_at ?? "") || 0)
  );
  return candidates[0] ?? null;
}

export async function loadMailMessage(admin: Admin, tenantId: string, messageId: unknown) {
  if (typeof messageId !== "string" || !UUID.test(messageId)) {
    throw new HttpError(400, "Correo inválido");
  }
  const { data, error } = await admin
    .from("mail_messages")
    .select("id, tenant_id, mailbox_id, provider_message_id, provider_folder_id, attachments")
    .eq("id", messageId)
    .eq("tenant_id", tenantId)
    .maybeSingle();
  if (error) throw error;
  if (!data) throw new HttpError(404, "Correo no encontrado");
  const { data: mailbox, error: mailboxError } = await admin
    .from("mail_mailboxes")
    .select(
      "id, tenant_id, provider, address, is_active, sync_state, last_synced_at, backfilled_at",
    )
    .eq("id", data.mailbox_id)
    .eq("tenant_id", tenantId)
    .maybeSingle();
  if (mailboxError) throw mailboxError;
  if (!mailbox) throw new HttpError(404, "Casilla no encontrada");
  // El correo de una casilla apagada no se le muestra al equipo
  // (20261106240000): tampoco su original ni sus adjuntos.
  if (!(mailbox as Mailbox).is_active) throw new HttpError(404, "Correo no encontrado");
  const account = await loadAccountFor(admin, mailbox as Mailbox);
  if (!account) {
    throw new HttpError(409, "Nadie del equipo tiene esta casilla conectada en el ERP.");
  }
  return {
    message: data as {
      id: string;
      provider_message_id: string;
      provider_folder_id: string | null;
      attachments: MailAttachment[] | null;
    },
    mailbox: mailbox as Mailbox,
    account,
  };
}

export async function downloadMailAttachment(
  admin: Admin,
  tenantId: string,
  messageId: unknown,
  attachmentId: unknown,
  options: { persistRefresh?: boolean } = {},
) {
  const { message, mailbox, account } = await loadMailMessage(admin, tenantId, messageId);
  const wanted = String(attachmentId ?? "").trim();
  const attachments = Array.isArray(message.attachments) ? message.attachments : [];
  const attachment = attachments.find((item) =>
    item.attachment_id === wanted || item.part_id === wanted
  );
  if (!wanted || !attachment) throw new HttpError(404, "Adjunto no encontrado");
  if (attachment.size > MAX_ATTACHMENT_BYTES) {
    throw new HttpError(413, "El adjunto es demasiado grande para abrirlo aquí.");
  }
  const token = await accessTokenFor(admin, account, options.persistRefresh);

  let base64: string | null = null;
  if (mailbox.provider === "gmail") {
    base64 = await gmailAttachmentData(token, message.provider_message_id, attachment);
  } else {
    const base = zohoBase(account);
    const url = `${base}/folders/${encodeURIComponent(message.provider_folder_id ?? "")}/messages/${
      encodeURIComponent(message.provider_message_id)
    }/attachments/${encodeURIComponent(attachment.attachment_id ?? "")}`;
    const response = await zohoFetch(token, url, "*/*");
    if (!response.ok) {
      await response.body?.cancel();
      throw new HttpError(response.status === 404 ? 404 : 502, "Zoho no entregó el adjunto.");
    }
    const bytes = new Uint8Array(await response.arrayBuffer());
    if (bytes.length > MAX_ATTACHMENT_BYTES) {
      throw new HttpError(413, "El adjunto es demasiado grande para abrirlo aquí.");
    }
    base64 = bytesToBase64(bytes);
  }
  if (base64 === null) throw new HttpError(404, "Adjunto no encontrado");
  return {
    filename: attachment.filename,
    mime_type: attachment.mime_type,
    size: attachment.size,
    data_base64: base64,
  };
}

async function gmailAttachmentData(
  token: string,
  messageId: string,
  attachment: MailAttachment,
): Promise<string | null> {
  const byId = async (attachmentId: string) => {
    const response = await gmailFetch(
      token,
      `/messages/${encodeURIComponent(messageId)}/attachments/${encodeURIComponent(attachmentId)}`,
    );
    if (!response.ok) {
      await response.body?.cancel();
      return null;
    }
    const payload = await response.json().catch(() => ({})) as Json;
    return typeof payload.data === "string" ? base64UrlToBase64(payload.data) : null;
  };
  if (attachment.attachment_id) {
    const data = await byId(attachment.attachment_id);
    if (data !== null) return data;
  }
  // Gmail puede renovar el id del adjunto: se busca la parte de nuevo.
  const full = await gmailMessage(token, messageId);
  if (!full) return null;
  if (attachment.part_id) {
    const inline = gmailPartData(full, attachment.part_id);
    if (inline) return base64UrlToBase64(inline);
    const fresh = gmailAttachments(full).find((item) => item.part_id === attachment.part_id);
    if (fresh?.attachment_id) return await byId(fresh.attachment_id);
  }
  return null;
}

export function zohoBase(account: EmailAccount) {
  const accountId = (account.provider_account_id ?? "").trim();
  if (!accountId) throw new HttpError(409, "La conexión de Zoho no tiene el id de su cuenta.");
  const zohoMailOrigin = Deno.env.get("ZOHO_MAIL_ORIGIN") ?? "https://mail.zoho.com";
  return `${zohoMailOrigin}/api/accounts/${encodeURIComponent(accountId)}`;
}

// ---------------------------------------------------------------------------
// Llaves de acceso (se guardan donde ya vivían: email_accounts)
// ---------------------------------------------------------------------------

export async function accessTokenFor(
  admin: Admin,
  account: EmailAccount,
  persistRefresh = true,
): Promise<string> {
  const current = (account.access_token ?? "").trim();
  const expiresAt = account.token_expires_at ? Date.parse(account.token_expires_at) : 0;
  if (current && expiresAt > Date.now() + 5 * 60 * 1000) return current;

  const refreshToken = (account.refresh_token ?? "").trim();
  if (!refreshToken) {
    throw new Error("La conexión no tiene cómo renovarse; hay que conectarla de nuevo.");
  }
  const isGmail = account.provider === "gmail";
  const zohoAccountsOrigin = Deno.env.get("ZOHO_ACCOUNTS_ORIGIN") ?? "https://accounts.zoho.com";
  const response = await fetch(
    isGmail ? "https://oauth2.googleapis.com/token" : `${zohoAccountsOrigin}/oauth/v2/token`,
    {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        client_id: env(isGmail ? "GMAIL_CLIENT_ID" : "ZOHO_CLIENT_ID"),
        client_secret: env(isGmail ? "GMAIL_CLIENT_SECRET" : "ZOHO_CLIENT_SECRET"),
        refresh_token: refreshToken,
        grant_type: "refresh_token",
      }),
    },
  );
  const payload = await response.json().catch(() => ({})) as Json;
  const accessToken = String(payload.access_token ?? "").trim();
  if (!response.ok || payload.error || !accessToken) {
    throw new Error(
      `No se pudo renovar la conexión de ${isGmail ? "Gmail" : "Zoho"}: ${
        String(payload.error ?? response.status)
      }`,
    );
  }
  // Los trabajos del banco, incluso la comprobación y la sombra, sólo leen correo.
  if (!persistRefresh) return accessToken;
  const expires = new Date(Date.now() + Number(payload.expires_in || 3600) * 1000).toISOString();
  const now = new Date().toISOString();
  const { error } = await admin
    .from("email_accounts")
    .update({
      access_token: accessToken,
      token_type: String(payload.token_type ?? "") || account.token_type,
      scope: String(payload.scope ?? "") || account.scope,
      token_expires_at: expires,
      last_token_refresh_at: now,
      last_error: null,
      updated_at: now,
    })
    .eq("id", account.id)
    .eq("tenant_id", account.tenant_id);
  if (error) throw error;
  account.access_token = accessToken;
  account.token_expires_at = expires;
  return accessToken;
}

export async function gmailMessage(token: string, id: string): Promise<GmailMessage | null> {
  const response = await gmailFetch(token, `/messages/${encodeURIComponent(id)}?format=full`);
  if (response.status === 404) {
    await response.body?.cancel();
    return null;
  }
  const payload = await response.json().catch(() => ({})) as Json;
  if (!response.ok) {
    throw new ProviderError(
      `Gmail ${response.status}: ${providerMessage(payload)}`,
      response.status,
    );
  }
  return payload as GmailMessage;
}

export async function gmailFetch(token: string, path: string): Promise<Response> {
  for (let attempt = 0;; attempt++) {
    const response = await fetch(`${GMAIL_API}${path}`, {
      headers: { Authorization: `Bearer ${token}` },
    });
    if (response.status === 429 || response.status >= 500) {
      const wait = retryAfterMs(response) ?? (attempt + 1) * 1500;
      await response.body?.cancel();
      if (attempt < 2 && wait <= 10_000) {
        await sleep(wait);
        continue;
      }
      throw new ProviderError(`Gmail ${response.status}`, response.status);
    }
    return response;
  }
}

export async function zohoFetch(
  token: string,
  url: string,
  accept = "application/json",
): Promise<Response> {
  for (let attempt = 0;; attempt++) {
    const response = await fetch(url, {
      headers: { Authorization: `Zoho-oauthtoken ${token}`, Accept: accept },
    });
    if (response.status === 429 || response.status >= 500) {
      const wait = retryAfterMs(response) ?? (attempt + 1) * 2000;
      await response.body?.cancel();
      if (attempt < 2 && wait <= 10_000) {
        await sleep(wait);
        continue;
      }
      throw new ProviderError(`Zoho ${response.status}`, response.status);
    }
    return response;
  }
}

function retryAfterMs(response: Response): number | null {
  const header = response.headers.get("Retry-After");
  if (!header) return null;
  const seconds = Number(header);
  if (Number.isFinite(seconds)) return Math.max(0, seconds * 1000);
  const at = Date.parse(header);
  return Number.isFinite(at) ? Math.max(0, at - Date.now()) : null;
}

export function providerMessage(payload: Json): string {
  const error = payload.error;
  if (error && typeof error === "object") {
    return String((error as Json).message ?? "").slice(0, 200);
  }
  const data = payload.data;
  if (data && typeof data === "object") {
    return String((data as Json).moreInfo ?? (data as Json).errorCode ?? "").slice(0, 200);
  }
  return String(error ?? "").slice(0, 200);
}

function sleep(ms: number) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

export function env(name: string): string {
  const value = Deno.env.get(name) ?? "";
  if (!value) throw new Error(`Missing ${name}`);
  return value;
}
