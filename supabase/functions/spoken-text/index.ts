// Escribe lo que alguien del taller dijo. La llama la app con la sesión de esa persona y
// el audio como cuerpo: `POST /spoken-text?place=manual`. Contesta `{text, quality}`.
//
// Qué se acepta, qué se manda al proveedor y qué queda anotado, en
// ../_shared/spoken_text.ts. Aquí nunca se escribe el texto ni el audio en un registro.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { openAiTranscriber } from "../_shared/message_transcribe.ts";
import { runSpokenText, SPOKEN_TEXT_MAX_BYTES } from "../_shared/spoken_text.ts";

const env = (name: string) => Deno.env.get(name) ?? "";
const quiet = { auth: { autoRefreshToken: false, persistSession: false } };

const headers = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-region, x-vinabike-trying",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
};
const json = (body: unknown, status = 200) => Response.json(body, { status, headers });

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers });
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const authorization = request.headers.get("authorization") ?? "";
  if (!/^Bearer \S+$/i.test(authorization)) return json({ error: "unauthorized" }, 401);
  if (Number(request.headers.get("content-length") ?? 0) > SPOKEN_TEXT_MAX_BYTES) {
    return json({ error: "too_large" }, 413);
  }

  const started = Date.now();
  const url = env("SUPABASE_URL");
  const person = createClient(url, env("SUPABASE_ANON_KEY"), {
    ...quiet,
    global: { headers: { Authorization: authorization } },
  });
  const key = env("OPENAI_API_KEY");
  const answer = await runSpokenText(
    {
      begin: async (place) => {
        const { data, error } = await person.rpc("spoken_text_begin_v1", { p_place: place });
        if (error) throw error;
        return data ?? {};
      },
      transcribe: key ? openAiTranscriber(key) : null,
      finish: (id, outcome, seconds) => {
        const service = createClient(url, env("SUPABASE_SERVICE_ROLE_KEY"), quiet);
        const work = Promise.resolve(
          service.rpc("spoken_text_finish_v1", {
            p_id: id,
            p_outcome: outcome,
            p_seconds: seconds,
          }),
        ).then(({ error }) => {
          if (error) console.warn("[SPOKEN-TEXT] no se anotó", error.code);
        }, () => console.warn("[SPOKEN-TEXT] no se anotó"));
        (globalThis as { EdgeRuntime?: { waitUntil?: (work: Promise<unknown>) => void } })
          .EdgeRuntime?.waitUntil?.(work);
      },
    },
    new URL(request.url).searchParams.get("place") ?? "",
    new Uint8Array(await request.arrayBuffer()),
  );
  // Cómo salió y cuánto demoró. Nunca lo que se dijo.
  console.log("[SPOKEN-TEXT]", answer.body.quality ?? answer.body.error, Date.now() - started);
  return json(answer.body, answer.status);
});
