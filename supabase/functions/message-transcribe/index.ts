// Lo que el cliente dijo en un audio: la base pide la transcripción con un
// boleto de un solo uso cuando un audio entrante queda guardado, y nadie más.
// Qué se baja, qué se le manda al proveedor y qué se guarda lo decide
// `runMessageTranscribe` (../_shared/message_transcribe.ts); si reintentar lo
// decide la base al recibir el resultado.
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  openAiTranscriber,
  parseMessageTranscriptTicket,
  runMessageTranscribe,
} from "../_shared/message_transcribe.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const OPENAI_API_KEY = Deno.env.get("OPENAI_API_KEY") ?? "";

// Un boleto es un uuid y 64 caracteres hexadecimales.
const MAX_REQUEST_BYTES = 512;

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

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
  const ticket = parseMessageTranscriptTicket(payload);
  if (!ticket) return jsonResponse({ ok: false, error: "invalid_ticket" }, 400);
  if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY) {
    console.error("[MESSAGE-TRANSCRIBE] Required server configuration is absent");
    return jsonResponse({ ok: false, error: "server_not_configured" }, 503);
  }

  const client = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const work = runMessageTranscribe({
    rpc: (fn, args) => client.rpc(fn, args),
    download: async (bucket, path) => {
      const { data, error } = await client.storage.from(bucket).download(path);
      if (error || !data) return null;
      return new Uint8Array(await data.arrayBuffer());
    },
    transcribe: OPENAI_API_KEY ? openAiTranscriber(OPENAI_API_KEY) : null,
  }, ticket).then((outcome) => {
    // Estados y códigos solamente: nunca el texto, el audio ni un id.
    console.log("[MESSAGE-TRANSCRIBE] Transcript", JSON.stringify(outcome));
  }).catch((_) => {
    console.error("[MESSAGE-TRANSCRIBE] Transcript crashed");
  });

  // El proveedor puede tardar más que la espera de la base: se responde al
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
