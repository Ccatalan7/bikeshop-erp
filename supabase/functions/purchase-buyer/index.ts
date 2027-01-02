// El boleto autoriza preparar y guardar una propuesta. No se modifica el carro de AliExpress.
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk@1.16.0";
import { type Place } from "../_shared/aliexpress_catalog.ts";
import { aliExpressApp, AliExpressError, aliExpressReader } from "../_shared/aliexpress_client.ts";
import { base64Of } from "../_shared/base64.ts";
import {
  type ClaudeModelsRpc,
  loadClaudeModels,
  noteClaudeCall,
} from "../_shared/claude_models.ts";
import { claudeCallError, claudeStopReasonError } from "../_shared/claude_stop.ts";
import { recordClaudeUsage } from "../_shared/claude_usage.ts";
import { downloadPhoto } from "../_shared/product_photo_copy.ts";
import {
  cardRequest,
  type Concept,
  readCard,
  searchConcept,
} from "../_shared/purchase_concepts.ts";
import {
  type Brief,
  buy,
  conceptFor,
  FINISH_MS,
  foundOptions,
  LAST_START_MS,
  type Need,
  optimize,
  type Plan,
} from "../_shared/purchase_buyer.ts";

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
type Row = Record<string, unknown>;

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

serve(async (req) => {
  if (req.method !== "POST") return json({ ok: false, error: "method_not_allowed" }, 405);
  const started = Date.now();
  const elapsed = () => Date.now() - started;
  let body: Row = {};
  try {
    const raw = await req.text();
    if (raw.length <= 1024) body = JSON.parse(raw) ?? {};
  } catch (_) {
    body = {};
  }
  const tenantId = String(body.tenant_id ?? "");
  const ticket = typeof body.ticket === "string" ? body.ticket.trim() : "";
  if (!uuid.test(tenantId) || !ticket) return json({ ok: false, error: "invalid_request" }, 400);
  const db = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { autoRefreshToken: false, persistSession: false } },
  );
  const { data, error } = await db.rpc("redeem_purchase_plan", {
    p_tenant_id: tenantId,
    p_ticket: ticket,
  });
  if (error) return json({ ok: false, error: "redeem_failed" }, 502);
  if (!data) return json({ ok: false, error: "ticket_not_valid" }, 401);
  const place = data as Place & { run: string; brief: Brief };
  const { run, brief } = place;
  const ids = { p_tenant_id: tenantId, p_run: run };
  let model = "";
  let reader: ReturnType<typeof aliExpressReader> | undefined;
  const controller = new AbortController();
  // El mismo plazo para toda la red. Si se vence, buy conserva el óptimo ya calculado.
  const timer = setTimeout(() => controller.abort(), Math.max(0, FINISH_MS - elapsed()));
  const cutoff = new Promise<never>((_, reject) => {
    controller.signal.addEventListener("abort", () => reject(new AliExpressError("out_of_time")));
  });
  const onTime = <T>(work: Promise<T>) => Promise.race([work, cutoff]);

  async function review() {
    if (!brief.needs.length) return { plan: optimize(brief), error: null };
    const key = Deno.env.get("ANTHROPIC_API_KEY");
    if (!key) throw new AliExpressError("claude_key_missing");
    const rpc: ClaudeModelsRpc = (fn, args) => db.rpc(fn, args);
    model = (await onTime(loadClaudeModels(rpc))).purchase_plan;
    const anthropic = new Anthropic({ apiKey: key, maxRetries: 0 });
    const claude = async (request: Row) => {
      if (elapsed() >= LAST_START_MS) throw new AliExpressError("out_of_time");
      let failure: string | null = null;
      try {
        const message = await anthropic.messages.create(
          { thinking: { type: "adaptive" }, ...request, model } as unknown as Parameters<
            typeof anthropic.messages.create
          >[0],
          { timeout: Math.min(60_000, FINISH_MS - elapsed()), signal: controller.signal },
        ) as unknown as Row;
        await recordClaudeUsage(db, {
          task: "purchase_plan",
          tenantId,
          askedBy: null,
          model,
          usage: message.usage,
        });
        return message;
      } catch (thrown) {
        failure = claudeCallError(thrown);
        throw new AliExpressError(`claude_${failure}`.slice(0, 60));
      } finally {
        await noteClaudeCall(rpc, { route: "purchase_plan", model, error: failure });
      }
    };

    async function search(n: Need, words: string) {
      if (!reader) {
        const app = aliExpressApp();
        if (!app) throw new AliExpressError("app_key_missing");
        const { data: token } = await db.rpc("get_aliexpress_access_token", {
          p_tenant_id: tenantId,
        });
        if (!token) throw new AliExpressError("not_connected");
        reader = aliExpressReader(app, String(token), fetch, { deadline: started + FINISH_MS });
      }
      const concept: Concept = conceptFor(n, words);
      if (!concept.card) {
        // searchConcept buscaría las cuatro frases de la ficha. Esta llamada vale sólo una.
        const msg = await claude(cardRequest(concept));
        const failed = claudeStopReasonError(msg.stop_reason);
        if (failed) throw new AliExpressError(failed);
        const text = (msg.content as Row[]).filter((part) => part.type === "text").at(-1)?.text;
        const card = readCard(JSON.parse(String(text)));
        if (!card) throw new AliExpressError("ficha_incompleta");
        concept.card = { ...card, words: [words] };
      }
      if (elapsed() >= LAST_START_MS) throw new AliExpressError("out_of_time");
      const found = await searchConcept(concept, {
        place,
        ask: reader.ask,
        claude,
        photo: async (url) => {
          const got = await downloadPhoto(fetch, url);
          return "bytes" in got
            ? { media_type: got.type.contentType, data: base64Of(got.bytes) }
            : null;
        },
      });
      if (found.error) throw new AliExpressError(found.error);
      if (controller.signal.aborted) throw new AliExpressError("out_of_time");
      const { data, error } = await db.rpc("keep_purchase_options", {
        ...ids,
        p_need_key: n.need,
        // Se conserva la búsqueda hecha, incluso si no encontró opciones.
        p_options: { words, options: found.options.map((o) => ({ ...o, product_id: null })) },
        p_quotes: found.quotes,
        p_model: model,
      });
      if (error || data === null) throw new AliExpressError("store_failed");
      return foundOptions(data, found.options, found.quotes, brief.tax);
    }

    return await buy(brief, {
      claude: (request) => onTime(claude(request)),
      search: (n, words) => onTime(search(n, words)),
      elapsed,
    });
  }

  let result: { plan: Plan; error: string | null };
  try {
    result = await review();
  } catch (thrown) {
    result = {
      plan: optimize(brief),
      error: thrown instanceof AliExpressError ? thrown.code : "unexpected",
    };
  } finally {
    clearTimeout(timer);
    reader?.stop();
  }
  const { data: saved, error: saveError } = await db.rpc("save_purchase_plan", {
    ...ids,
    p_plan: result.plan,
    p_model: model || null,
    p_error: result.error,
  });
  if (saveError || saved !== true) return json({ ok: false, error: "store_failed" }, 502);
  const tally = {
    reviewed: result.plan.reviewed,
    picks: result.plan.picks.length,
    left: result.plan.left.length,
    alerts: result.plan.alerts.length,
    error: result.error,
    ms: elapsed(),
  };
  console.log("[PURCHASE-BUYER]", JSON.stringify(tally));
  return json({ ok: true, ...tally });
});
