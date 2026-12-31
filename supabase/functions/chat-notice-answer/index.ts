// «Responder» y «Marcar como leído» en el aviso de un chat, sin abrir la app
// (R-354). La llama el teléfono con la clave de ese aviso (`ChatNotice.kt`); lo
// que hace está en ../_shared/chat_notice_answer.ts.
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { answerChatNotice, parseNoticeAnswer } from "../_shared/chat_notice_answer.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const configuredVersion = Deno.env.get("META_GRAPH_VERSION") ?? "v25.0";
const META_GRAPH_VERSION = /^v\d+\.\d+$/.test(configuredVersion) ? configuredVersion : "v25.0";

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });

serve(async (request) => {
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const answer = parseNoticeAnswer(await request.text());
  if (!answer) return json({ error: "invalid_answer" }, 400);
  if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY) {
    return json({ error: "server_not_configured" }, 503);
  }
  const client = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const runtime = (globalThis as {
    EdgeRuntime?: { waitUntil?: (work: Promise<unknown>) => void };
  }).EdgeRuntime;
  const outcome = await answerChatNotice({
    rpc: (name, args) => client.rpc(name, args),
    answer,
    graphVersion: META_GRAPH_VERSION,
    keepWorking: (work) => runtime?.waitUntil?.(work),
  });
  return outcome ? json(outcome) : json({ error: "not_answered" }, 503);
});
