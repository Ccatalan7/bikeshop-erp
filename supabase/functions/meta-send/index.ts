import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { deliverPreparedMetaSend } from "../_shared/meta_send_delivery.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  // `x-region` pins the function next to the database
  // (`kSupabaseFunctionsRegionHeaders`). Without it the browser blocks the POST
  // after the OPTIONS, so the web ERP could not reply on Instagram or Messenger
  // while the macOS app, which has no CORS, could (2026-11-09).
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-region",
};

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const configuredVersion = Deno.env.get("META_GRAPH_VERSION") ?? "v25.0";
const META_GRAPH_VERSION = /^v\d+\.\d+$/.test(configuredVersion) ? configuredVersion : "v25.0";

type JsonRecord = Record<string, unknown>;

interface MetaSendRequest {
  conversationId?: unknown;
  message?: unknown;
  /** A reserved, uploaded photo to send instead of `message` (2026-11-26). */
  attachmentId?: unknown;
  clientMessageId?: unknown;
  metadata?: unknown;
}

const PRIVATE_MESSAGING_BUCKET = "chat-attachments";
// Meta downloads the photo while it accepts the send; ten minutes covers a
// slow upload on its side and nothing more.
const PHOTO_LINK_SECONDS = 600;
const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** The preparation errors a photo can raise, in the words the chat shows. */
function photoPreparationError(hint: string | undefined) {
  switch (hint) {
    case "attachment_type_not_supported":
      return {
        status: 415,
        code: hint,
        message: "Instagram y Messenger sólo reciben fotos JPG, PNG o GIF.",
      };
    case "attachment_too_large":
      return {
        status: 413,
        code: hint,
        message: "La foto pesa más de 8 MB, lo máximo que acepta Meta.",
      };
    case "attachment_not_sendable":
    case "attachment_not_uploaded":
      return {
        status: 409,
        code: hint,
        message: "La foto no terminó de subirse. Vuelve a adjuntarla.",
      };
    default:
      return null;
  }
}

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function stringValue(value: unknown, maxLength = Number.MAX_SAFE_INTEGER) {
  if (typeof value !== "string") return null;
  const result = value.trim();
  return result && result.length <= maxLength ? result : null;
}

async function sha256Hex(value: string) {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(value),
  );
  return [...new Uint8Array(digest)]
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") {
    return jsonResponse({ ok: false, error: { code: "method_not_allowed" } }, 405);
  }
  if (!SUPABASE_URL || !SUPABASE_ANON_KEY || !SUPABASE_SERVICE_ROLE_KEY) {
    console.error("[META-SEND] Required Supabase configuration is absent");
    return jsonResponse({ ok: false, error: { code: "server_not_configured" } }, 503);
  }

  const authorization = request.headers.get("authorization") ?? "";
  const jwt = authorization.replace(/^Bearer\s+/i, "").trim();
  if (!jwt) return jsonResponse({ ok: false, error: { code: "unauthorized" } }, 401);

  const userClient = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
    auth: { autoRefreshToken: false, persistSession: false },
    global: { headers: { Authorization: `Bearer ${jwt}` } },
  });
  const { data: userData, error: userError } = await userClient.auth.getUser(jwt);
  if (userError || !userData.user) {
    return jsonResponse({ ok: false, error: { code: "unauthorized" } }, 401);
  }

  let input: MetaSendRequest;
  try {
    input = await request.json() as MetaSendRequest;
  } catch {
    return jsonResponse({ ok: false, error: { code: "invalid_json" } }, 400);
  }
  const conversationId = stringValue(input.conversationId, 100);
  const message = stringValue(input.message, 2000);
  const rawAttachmentId = stringValue(input.attachmentId, 100);
  const attachmentId = rawAttachmentId && UUID_PATTERN.test(rawAttachmentId)
    ? rawAttachmentId.toLowerCase()
    : null;
  const clientMessageId = stringValue(input.clientMessageId, 200);
  // Exactly one of a text and a photo per send.
  if (
    !conversationId || !clientMessageId ||
    (input.attachmentId !== undefined && !attachmentId) ||
    (!message) === (!attachmentId)
  ) {
    return jsonResponse({
      ok: false,
      error: {
        code: "invalid_request",
        message:
          "conversationId, clientMessageId y un texto (message) o una foto (attachmentId) son obligatorios.",
      },
    }, 400);
  }

  const adminClient = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: beginData, error: beginError } = attachmentId
    ? await adminClient.rpc("begin_meta_outbound_media_send", {
      p_actor_id: userData.user.id,
      p_conversation_id: conversationId,
      p_idempotency_key: clientMessageId,
      p_request_fingerprint: await sha256Hex(
        `${conversationId}\nattachment:${attachmentId}`,
      ),
      p_attachment_id: attachmentId,
    })
    : await adminClient.rpc("begin_meta_outbound_send", {
      p_actor_id: userData.user.id,
      p_conversation_id: conversationId,
      p_idempotency_key: clientMessageId,
      p_request_fingerprint: await sha256Hex(`${conversationId}\n${message}`),
      p_message_text: message,
    });
  if (beginError || !beginData) {
    const replyWindowClosed = beginError?.hint === "reply_window_closed" ||
      beginError?.message?.includes("24-hour reply window");
    const forbidden = beginError?.code === "42501";
    const photoError = attachmentId ? photoPreparationError(beginError?.hint) : null;
    if (photoError) {
      return jsonResponse({
        ok: false,
        accepted: false,
        provider_accepted: false,
        outcome_unknown: false,
        retry_safe: true,
        error: { code: photoError.code, message: photoError.message },
      }, photoError.status);
    }
    return jsonResponse({
      ok: false,
      accepted: false,
      provider_accepted: false,
      outcome_unknown: false,
      retry_safe: true,
      error: {
        code: replyWindowClosed
          ? "reply_window_closed"
          : forbidden
          ? "forbidden"
          : "send_not_prepared",
        message: replyWindowClosed
          ? "La ventana de respuesta de 24 horas está cerrada."
          : "No fue posible preparar el envío.",
      },
    }, replyWindowClosed ? 409 : forbidden ? 403 : 400);
  }

  const prepared = beginData as JsonRecord;
  // From here the send is the same for every caller that prepared one:
  // `_shared/meta_send_delivery.ts` reads the channel credential, asks Graph
  // and closes the attempt (2026-12-11, shared with chat-after-hours).
  const delivered = await deliverPreparedMetaSend({
    rpc: (fn, args) => adminClient.rpc(fn, args),
    prepared,
    message,
    resolveImageUrl: attachmentId
      ? async (receipt) => {
        // A photo reaches Meta as a short-lived signed link to its private
        // object; the link is never logged nor stored.
        const storagePath = stringValue(receipt.storage_path, 1024);
        const signed = storagePath
          ? await adminClient.storage
            .from(PRIVATE_MESSAGING_BUCKET)
            .createSignedUrl(storagePath, PHOTO_LINK_SECONDS)
          : null;
        const imageUrl = stringValue(signed?.data?.signedUrl, 4096);
        return !signed || signed.error || !imageUrl ? null : imageUrl;
      }
      : undefined,
    graphVersion: META_GRAPH_VERSION,
  });
  return jsonResponse(delivered.body, delivered.status);
});
