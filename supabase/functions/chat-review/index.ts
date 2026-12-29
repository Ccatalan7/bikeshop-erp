// Claude revisa una conversación de WhatsApp y deja lo que quedó acordado en
// el chat y el ERP todavía no refleja. La empieza la base con un boleto de un
// solo uso, y nadie más; mientras revisa consulta el ERP en sólo lectura
// (otro trabajo, el cliente, el catálogo, un adjunto del chat), y qué se
// aplica solo lo decide la base al recibir el resultado: ver `runChatReview`
// en ../_shared/chat_review.ts.
//
// Con un `check_id` en vez de un `review_id` hace la otra mitad del trabajo:
// volver a mirar lo que quedó pendiente cuando algo se movió
// (../_shared/agent_open_check.ts). Con un `supplier_read_id` lee el chat con un
// proveedor y dice qué quedó debiendo y qué contestó a lo que se le pidió
// (../_shared/supplier_chat_read.ts).
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk@1.16.0";
import {
  AGENT_OPEN_CHECK_DEFAULT_EFFORT,
  parseAgentOpenCheckTicket,
  runAgentOpenCheck,
} from "../_shared/agent_open_check.ts";
import {
  CHAT_REVIEW_DEFAULT_EFFORT,
  type ChatReviewMessage,
  parseChatReviewTicket,
  runChatReview,
} from "../_shared/chat_review.ts";
import { loadClaudeModels } from "../_shared/claude_models.ts";
import {
  parseSupplierChatReadTicket,
  runSupplierChatRead,
  SUPPLIER_CHAT_READ_DEFAULT_EFFORT,
} from "../_shared/supplier_chat_read.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const ANTHROPIC_API_KEY = Deno.env.get("ANTHROPIC_API_KEY") ?? "";
const EFFORT = Deno.env.get("CHAT_REVIEW_EFFORT") || CHAT_REVIEW_DEFAULT_EFFORT;
const CHECK_EFFORT = Deno.env.get("AGENT_OPEN_CHECK_EFFORT") || AGENT_OPEN_CHECK_DEFAULT_EFFORT;
const SUPPLIER_EFFORT = Deno.env.get("SUPPLIER_CHAT_READ_EFFORT") ||
  SUPPLIER_CHAT_READ_DEFAULT_EFFORT;

// Un boleto es un uuid y 64 caracteres hexadecimales.
const MAX_REQUEST_BYTES = 512;

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

const anthropic = ANTHROPIC_API_KEY
  ? new Anthropic({ apiKey: ANTHROPIC_API_KEY, maxRetries: 2, timeout: 120_000 })
  : null;

serve(async (request) => {
  if (request.method !== "POST") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  const raw = await request.text();
  let payload: unknown = null;
  if (raw.length <= MAX_REQUEST_BYTES) {
    try {
      payload = JSON.parse(raw);
    } catch (_) {
      payload = null;
    }
  }
  const ticket = parseChatReviewTicket(payload);
  const check = ticket ? null : parseAgentOpenCheckTicket(payload);
  const supplier = ticket || check ? null : parseSupplierChatReadTicket(payload);
  if (!ticket && !check && !supplier) {
    return jsonResponse({ ok: false, error: "invalid_ticket" }, 400);
  }
  if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY) {
    console.error("[CHAT-REVIEW] Required server configuration is absent");
    return jsonResponse({ ok: false, error: "server_not_configured" }, 503);
  }

  const client = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const rpc = (fn: string, args: Record<string, unknown>) => client.rpc(fn, args);
  const createMessage = anthropic
    ? (params: Record<string, unknown>) =>
      anthropic.messages.create(
        params as unknown as Parameters<typeof anthropic.messages.create>[0],
      ) as unknown as Promise<ChatReviewMessage>
    : null;
  const downloadAttachment = async (bucket: string, path: string) => {
    const { data, error } = await client.storage.from(bucket).download(path);
    if (error || !data) return null;
    return new Uint8Array(await data.arrayBuffer());
  };
  const review = async () =>
    await runChatReview({
      rpc,
      createMessage,
      downloadAttachment,
      model: (await loadClaudeModels(rpc)).chat_review,
      effort: EFFORT,
    }, ticket!);
  const openCheck = async () =>
    await runAgentOpenCheck({
      rpc,
      createMessage,
      model: (await loadClaudeModels(rpc)).open_checks,
      effort: CHECK_EFFORT,
    }, check!);
  const supplierRead = async () =>
    await runSupplierChatRead({
      rpc,
      createMessage,
      downloadAttachment,
      model: (await loadClaudeModels(rpc)).supplier_chat_read,
      effort: SUPPLIER_EFFORT,
    }, supplier!);
  const label = ticket ? "Review" : check ? "Open check" : "Supplier chat";
  const work = (ticket ? review() : check ? openCheck() : supplierRead()).then((outcome) => {
    // Estados y conteos solamente: nunca un nombre, un mensaje ni un id.
    console.log(`[CHAT-REVIEW] ${label}`, JSON.stringify(outcome));
  }).catch((_) => {
    console.error(`[CHAT-REVIEW] ${label} crashed`);
  });

  // La revisión puede tardar más que la espera de la agenda: se responde al
  // tiro y el trabajo sigue en segundo plano.
  const runtime = (globalThis as {
    EdgeRuntime?: { waitUntil?: (work: Promise<unknown>) => void };
  }).EdgeRuntime;
  if (runtime?.waitUntil) {
    runtime.waitUntil(work);
  } else {
    await work;
  }
  return jsonResponse({ ok: true }, 202);
});
