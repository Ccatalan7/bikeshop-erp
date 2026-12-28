// La cuenta de AliExpress del taller, por la vía oficial (20261228070000).
//
//   GET    — la vuelta de AliExpress, sin sesión: la autoriza el `state` de un
//            solo uso que creó la base.
//   start  — la dirección donde una persona autoriza. Con su sesión: el permiso
//            lo revisa la base.
//   renew  — la pide la base cada hora con un boleto de un solo uso, cuando
//            pasó la mitad del plazo.

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { aliExpressApp, AliExpressError } from "../_shared/aliexpress_client.ts";
import {
  aliExpressAuthorizationUrl,
  aliExpressKeyWorks,
  completeAliExpressConnection,
  renewAliExpressConnection,
} from "../_shared/aliexpress_connection.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-region",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};
const stateless = { auth: { autoRefreshToken: false, persistSession: false } };
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

/** Supabase entrega como texto lo que sale de su propio dominio. */
function words(text: string, status: number) {
  return new Response(text, {
    status,
    headers: { "Content-Type": "text/plain; charset=utf-8", "Cache-Control": "no-store" },
  });
}

const codeOf = (error: unknown) => error instanceof AliExpressError ? error.code : "unexpected";

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  const url = Deno.env.get("SUPABASE_URL") ?? "";
  const app = aliExpressApp();
  const server = () =>
    createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "", stateless);

  if (req.method === "GET") {
    if (!app) return words("Falta cargar la clave de la aplicación de AliExpress.", 503);
    try {
      const answer = await completeAliExpressConnection(new URL(req.url), server(), app);
      console.log("[ALIEXPRESS-OAUTH] return", answer.status);
      return words(answer.text, answer.status);
    } catch (error) {
      const requestId = error instanceof AliExpressError ? error.requestId : "";
      console.error("[ALIEXPRESS-OAUTH] return", codeOf(error), requestId);
      if (error instanceof AliExpressError && error.wrongKey) {
        return words(
          "La clave de la aplicación de AliExpress no calza. Hay que pegarla de nuevo y conectar otra vez desde el ERP.",
          502,
        );
      }
      return words(
        `AliExpress no quedó conectado (${codeOf(error)}). Conectar de nuevo desde el ERP.`,
        502,
      );
    }
  }
  if (req.method !== "POST") return json({ ok: false, error: "method_not_allowed" }, 405);

  const raw = await req.text();
  let body: Record<string, unknown> = {};
  try {
    if (raw.length <= 1024) body = JSON.parse(raw) ?? {};
  } catch (_) {
    body = {};
  }

  if (body.action === "start") {
    const person = createClient(url, Deno.env.get("SUPABASE_ANON_KEY") ?? "", {
      ...stateless,
      global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
    });
    // Sin la clave se autorizaría en vano: se dice antes de mandar a nadie. No
    // es un 503: la app lo reintentaría, y falta que una persona la cargue.
    if (!app) return json({ ok: false, error: "app_key_missing" }, 409);
    const { data, error } = await person.rpc("start_aliexpress_connection_v1");
    if (error || !data) return json({ ok: false, error: "not_allowed" }, 403);
    if (!await aliExpressKeyWorks(app)) {
      console.error("[ALIEXPRESS-OAUTH] start app_secret_wrong");
      return json({ ok: false, error: "app_secret_wrong" }, 409);
    }
    return json({ ok: true, url: aliExpressAuthorizationUrl(String(data), app) });
  }

  if (body.action === "renew") {
    const tenantId = String(body.tenant_id ?? "");
    const ticket = String(body.ticket ?? "");
    if (!app) return json({ ok: false, error: "app_key_missing" }, 503);
    if (!uuid.test(tenantId) || !ticket) return json({ ok: false, error: "invalid_request" }, 400);
    const answer = await renewAliExpressConnection(tenantId, ticket, server(), app);
    // Estados y códigos: nunca una llave.
    console.log("[ALIEXPRESS-OAUTH] renew", JSON.stringify(answer.body));
    return json(answer.body, answer.status);
  }
  return json({ ok: false, error: "unknown_action" }, 400);
});
