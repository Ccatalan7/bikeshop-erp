// Busca en AliExpress lo que el taller tiene que comprar: qué marcas calzan en cada
// concepto (20270102100000), la misma cosa en otra tienda (20261229100000) y dónde está lo
// que se compró sin que quedara en qué publicación (20261231238000). La llama la base con un boleto de un solo uso, al
// terminar la lectura de precios: primero lo que nunca se buscó, de a seis, y al
// terminar la base pide las que siguen, hasta donde alcanza el tope del día. De cada
// cosa, una vez por semana, y antes si no hay ninguna que se pueda comprar. Qué es lo
// mismo y qué se comprueba está en `_shared/aliexpress_search.ts`; si conviene lo
// decide la base. Lo de los conceptos está en `_shared/purchase_concepts.ts`.

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk@1.16.0";
import { each, type Place } from "../_shared/aliexpress_catalog.ts";
import { aliExpressApp, AliExpressError, aliExpressReader } from "../_shared/aliexpress_client.ts";
import { type Found, parseThings, searchThing } from "../_shared/aliexpress_search.ts";
import { base64Of } from "../_shared/base64.ts";
import {
  type ClaudeModelsRpc,
  loadClaudeModels,
  noteClaudeCall,
} from "../_shared/claude_models.ts";
import { claudeCallError } from "../_shared/claude_stop.ts";
import { type ClaudeTask, recordClaudeUsage } from "../_shared/claude_usage.ts";
import { downloadPhoto } from "../_shared/product_photo_copy.ts";
import { type Compared, parseConcepts, searchConcept } from "../_shared/purchase_concepts.ts";

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
// La función tiene 150 segundos. Lo que no alcanza a empezar va en la que sigue.
const LAST_START_MS = 65_000;
const CLAUDE_MS = 60_000;

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

serve(async (req) => {
  if (req.method !== "POST") return json({ ok: false, error: "method_not_allowed" }, 405);
  const started = Date.now();
  const raw = await req.text();
  let body: Record<string, unknown> = {};
  try {
    if (raw.length <= 1024) body = JSON.parse(raw) ?? {};
  } catch (_) {
    body = {};
  }
  const tenantId = String(body.tenant_id ?? "");
  const ticket = String(body.ticket ?? "");
  if (!uuid.test(tenantId) || !ticket) return json({ ok: false, error: "invalid_request" }, 400);
  const db = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { autoRefreshToken: false, persistSession: false } },
  );
  const { data } = await db.rpc("redeem_aliexpress_search", {
    p_tenant_id: tenantId,
    p_ticket: ticket,
  });
  if (!data) return json({ ok: false, error: "ticket_not_valid" }, 401);
  const list = data as Place & { run: string; things: unknown; concepts?: unknown };
  let model = "";
  const save = async (
    productId: string | null,
    found: Found,
    finished = false,
  ) => {
    const { error } = await db.rpc("save_aliexpress_search", {
      p_tenant_id: tenantId,
      p_run: list.run,
      p_product_id: productId,
      p_looked: found.looked,
      p_finds: found.finds,
      p_quotes: found.quotes,
      p_model: model || null,
      p_error: found.error,
      p_finished: finished,
    });
    if (error) throw new AliExpressError("store_failed");
  };
  const empty = (error: string | null): Found => ({ looked: 0, finds: [], quotes: [], error });
  const tally = {
    things: 0,
    looked: 0,
    same: 0,
    unsure: 0,
    concepts: 0,
    compared: 0,
    fits: 0,
    late: 0,
    error: null as string | null,
  };
  try {
    const app = aliExpressApp();
    if (!app) throw new AliExpressError("app_key_missing");
    const key = Deno.env.get("ANTHROPIC_API_KEY") ?? "";
    if (!key) throw new AliExpressError("claude_key_missing");
    const { data: token } = await db.rpc("get_aliexpress_access_token", { p_tenant_id: tenantId });
    if (!token) throw new AliExpressError("not_connected");
    const rpc: ClaudeModelsRpc = (fn, args) => db.rpc(fn, args);
    model = (await loadClaudeModels(rpc)).product_sheet_read;
    const anthropic = new Anthropic({ apiKey: key, timeout: CLAUDE_MS, maxRetries: 0 });
    const reader = aliExpressReader(app, String(token), fetch, { deadline: started + 125_000 });

    const claudeFor = (task: ClaudeTask) => async (request: Record<string, unknown>) => {
      let failure: string | null = null;
      try {
        const message = await anthropic.messages.create(
          { ...request, model } as unknown as Parameters<typeof anthropic.messages.create>[0],
        ) as unknown as Record<string, unknown>;
        // Con esto la base sabe cuánto lleva gastado hoy cada búsqueda (20261231239000).
        const spent = { tenantId, askedBy: null, model, usage: message.usage };
        if (task === "purchase_concepts") {
          await recordClaudeUsage(db, { task: "purchase_concepts", ...spent });
        } else {
          await recordClaudeUsage(db, { task: "aliexpress_search", ...spent });
        }
        return message;
      } catch (thrown) {
        failure = claudeCallError(thrown);
        throw new AliExpressError(`claude_${failure}`.slice(0, 60));
      } finally {
        await noteClaudeCall(rpc, { route: "product_sheet_read", model, error: failure });
      }
    };

    const photo = async (url: string) => {
      const got = await downloadPhoto(fetch, url);
      return "bytes" in got
        ? { media_type: got.type.contentType, data: base64Of(got.bytes) }
        : null;
    };
    // Un concepto nuevo son dos preguntas seguidas: se parte con ellos.
    await each(parseConcepts(list.concepts), 3, async (concept) => {
      let found: Compared;
      try {
        found = await searchConcept(concept, {
          place: list,
          ask: reader.ask,
          claude: claudeFor("purchase_concepts"),
          photo,
        });
      } catch (thrown) {
        const error = thrown instanceof AliExpressError ? thrown.code : "unexpected";
        if (!(thrown instanceof AliExpressError)) console.error("[CONCEPT]", String(thrown));
        found = { card: null, looked: 0, options: [], quotes: [], error };
        if (thrown instanceof AliExpressError && thrown.reconnect) reader.stop();
      }
      tally.concepts += 1;
      tally.compared += found.looked;
      tally.fits += found.options.filter((option) => option.fits === "yes").length;
      tally.error ??= found.error;
      const { error } = await db.rpc("save_purchase_concept", {
        p_tenant_id: tenantId,
        p_run: list.run,
        p_need_key: concept.need,
        p_card: found.card,
        p_looked: found.looked,
        p_options: found.options,
        p_quotes: found.quotes,
        p_model: model || null,
        p_error: found.error,
      });
      if (error) throw new AliExpressError("store_failed");
    });
    await each(parseThings(list.things), 3, async (thing) => {
      if (Date.now() - started > LAST_START_MS) {
        tally.late += 1;
        return;
      }
      let found: Found;
      try {
        found = await searchThing(thing, {
          place: list,
          ask: reader.ask,
          claude: claudeFor("aliexpress_search"),
          photo,
        });
      } catch (thrown) {
        // Una cosa que no se pudo buscar no deja a las otras sin buscar.
        found = empty(thrown instanceof AliExpressError ? thrown.code : "unexpected");
        if (thrown instanceof AliExpressError && thrown.reconnect) reader.stop();
      }
      tally.things += 1;
      tally.looked += found.looked;
      tally.same += found.finds.filter((find) => find.verdict === "same").length;
      tally.unsure += found.finds.filter((find) => find.verdict === "unsure").length;
      tally.error ??= found.error;
      await save(thing.product_id, found);
    });
    await save(null, empty(tally.error), true);
    // Cuentas y códigos: nunca una llave ni lo que dice una publicación.
    console.log("[ALIEXPRESS-SEARCH]", JSON.stringify({ ...tally, ms: Date.now() - started }));
    return json({ ok: true, ...tally });
  } catch (error) {
    const code = error instanceof AliExpressError ? error.code : "unexpected";
    console.error("[ALIEXPRESS-SEARCH]", code);
    await save(null, empty(code), true).catch(() => {});
    return json({ ok: false, error: code }, 502);
  }
});
