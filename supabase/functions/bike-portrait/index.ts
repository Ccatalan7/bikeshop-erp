// La imagen de catálogo de una bici (20261222120000). La base la pide con un boleto de un
// solo uso y nadie más: cada imagen cuesta plata. Qué se baja, qué se manda y qué se
// guarda lo decide `runBikePortrait` (../_shared/bike_portrait.ts); si se reintenta, la
// base.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  googlePortrait,
  parseBikePortraitTicket,
  runBikePortrait,
} from "../_shared/bike_portrait.ts";
import { lighten } from "./lighten.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const GOOGLE_IMAGES_API_KEY = Deno.env.get("GOOGLE_IMAGES_API_KEY") ?? "";

// Un boleto es un uuid y 64 caracteres hexadecimales.
const MAX_REQUEST_BYTES = 512;

const reply = (body: unknown, status: number) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });

Deno.serve(async (request) => {
  if (request.method !== "POST") return reply({ error: "method_not_allowed" }, 405);
  const raw = await request.text();
  let payload: unknown = null;
  if (raw.length <= MAX_REQUEST_BYTES) {
    try {
      payload = JSON.parse(raw);
    } catch (_) {
      payload = null;
    }
  }
  const ticket = parseBikePortraitTicket(payload);
  if (!ticket) return reply({ error: "invalid_ticket" }, 400);
  if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY) {
    return reply({ error: "server_not_configured" }, 503);
  }

  const client = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const started = Date.now();
  const work = runBikePortrait({
    rpc: (fn, args) => client.rpc(fn, args),
    download: async (path) => {
      const { data, error } = await client.storage.from("vinabike-files").download(path);
      return error || !data ? null : new Uint8Array(await data.arrayBuffer());
    },
    store: async (path, jpeg) => {
      const { error } = await client.storage.from("bike-images").upload(path, jpeg, {
        contentType: "image/jpeg",
        cacheControl: "31536000",
        upsert: true,
      });
      return !error;
    },
    draw: GOOGLE_IMAGES_API_KEY ? googlePortrait(GOOGLE_IMAGES_API_KEY) : null,
    lighten,
  }, ticket).then((outcome) => {
    console.log(
      "[BIKE-PORTRAIT]",
      JSON.stringify({ ...outcome, seconds: Math.round((Date.now() - started) / 1000) }),
    );
  }).catch(() => console.error("[BIKE-PORTRAIT] crashed"));

  // La base no espera la imagen: se contesta al tiro y el trabajo sigue por detrás.
  const runtime = (globalThis as {
    EdgeRuntime?: { waitUntil?: (work: Promise<unknown>) => void };
  }).EdgeRuntime;
  if (runtime?.waitUntil) runtime.waitUntil(work);
  else await work;
  return reply({ ok: true }, 202);
});
