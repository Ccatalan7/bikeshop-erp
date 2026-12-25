// El horario de atención que manda el ERP, fuera del ERP (20261225090000).
//
//   sync         — la llama la base con un boleto de un solo uso: cuando el
//                  horario o los días cerrados cambian y cada seis horas.
//   google_start — la dirección con que una persona conecta la cuenta que
//                  administra la ficha de Google Maps. Con su sesión: el
//                  permiso lo revisa la base.

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { runBusinessHoursSync } from "../_shared/business_hours_sync.ts";
import { googleBusinessAuthorizationUrl } from "../_shared/google_business_connection.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-region",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const configuredVersion = Deno.env.get("META_GRAPH_VERSION") ?? "v25.0";
const graphVersion = /^v\d+\.\d+$/.test(configuredVersion) ? configuredVersion : "v25.0";
const stateless = { auth: { autoRefreshToken: false, persistSession: false } };

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ ok: false, error: "method_not_allowed" }, 405);
  const raw = await req.text();
  let body: Record<string, unknown> = {};
  try {
    if (raw.length <= 1024) body = JSON.parse(raw) ?? {};
  } catch (_) {
    body = {};
  }
  const url = Deno.env.get("SUPABASE_URL") ?? "";

  if (body.action === "google_start") {
    const authorization = req.headers.get("Authorization") ?? "";
    const person = createClient(url, Deno.env.get("SUPABASE_ANON_KEY") ?? "", {
      ...stateless,
      global: { headers: { Authorization: authorization } },
    });
    const { data, error } = await person.rpc("start_google_business_connection_v1");
    if (error || !data) return json({ ok: false, error: "not_allowed" }, 403);
    return json({ ok: true, url: googleBusinessAuthorizationUrl(String(data)) });
  }

  if (body.action === "sync") {
    const answer = await runBusinessHoursSync({
      db: createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "", stateless),
      tenantId: String(body.tenant_id ?? ""),
      token: String(body.token ?? ""),
      graphVersion,
      whatsappToken: Deno.env.get("META_ACCESS_TOKEN") ?? Deno.env.get("WHATSAPP_ACCESS_TOKEN") ??
        "",
    });
    // Estados y códigos: nunca una llave ni lo que dice un texto.
    console.log("[BUSINESS-HOURS-SYNC]", JSON.stringify(answer.body));
    return json(answer.body, answer.status);
  }
  return json({ ok: false, error: "unknown_action" }, 400);
});
