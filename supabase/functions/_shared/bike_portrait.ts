/// La imagen de catálogo de una bici, hecha por GPT con la foto de su ingreso
/// (20261222120000). El dueño (2026-12-21): «quiero que con esa foto la pasen a como
/// el tipo de imágenes que ya están subidos», y comparando dos: «hizo un mejor trabajo
/// GPT con la imagen, nos quedamos con GPT».
///
/// La base la pide con un boleto de un solo uso (`dispatch_bike_portraits`). Esta pieza
/// canjea el boleto, baja la foto completa, le pide la imagen a OpenAI, la deja en el
/// depósito público y entrega el resultado a `finish_bike_portrait_v1`, que decide si
/// reintentar y se la pone a la bici.
///
/// A OpenAI van la foto y, si se leyeron sin duda, la marca, el modelo y el color. Ni el
/// cliente, ni el trabajo, ni el taller. En los registros quedan códigos y tiempos.

import { decodeBase64 } from "https://deno.land/std@0.224.0/encoding/base64.ts";
import { portraitStyles } from "./bike_portrait_styles.ts";

export const BIKE_PORTRAIT_MODEL = "gpt-image-2.6-sunburst";
const ENDPOINT = "https://api.openai.com/v1/images/edits";
/// Una imagen toma entre 30 y 90 segundos. La función vive hasta 400 por detrás.
const PATIENCE_MS = 200_000;
const MAX_PHOTO_BYTES = 7_000_000;

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const TOKEN = /^[0-9a-f]{64}$/;

export interface BikePortraitTicket {
  setId: string;
  token: string;
}

export function parseBikePortraitTicket(payload: unknown): BikePortraitTicket | null {
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) return null;
  const { set_id: setId, token } = payload as Record<string, unknown>;
  if (typeof setId !== "string" || !UUID.test(setId)) return null;
  if (typeof token !== "string" || !TOKEN.test(token)) return null;
  return { setId, token };
}

export type BikePortraitFacts = Partial<Record<"brand" | "model" | "color", string>>;

/// Lo que contestó OpenAI: la imagen, o un código de por qué no.
export interface PortraitAnswer {
  jpeg?: Uint8Array;
  usd?: number | null;
  error?: string;
}

export interface BikePortraitDependencies {
  rpc(
    fn: string,
    args: Record<string, unknown>,
  ): PromiseLike<{ data: unknown; error: unknown }>;
  download(path: string): Promise<Uint8Array | null>;
  store(path: string, jpeg: Uint8Array): Promise<boolean>;
  /// Nula cuando falta la llave de OpenAI.
  draw: ((photo: Uint8Array, facts: BikePortraitFacts) => Promise<PortraitAnswer>) | null;
}

export interface BikePortraitOutcome {
  state: string;
  code?: string;
}

export async function runBikePortrait(
  deps: BikePortraitDependencies,
  ticket: BikePortraitTicket,
): Promise<BikePortraitOutcome> {
  const redeemed = await deps.rpc("redeem_bike_portrait_v1", {
    p_set_id: ticket.setId,
    p_token: ticket.token,
  });
  const job = redeemed.data as Record<string, unknown> | null;
  if (redeemed.error || !job) return { state: "ignored" };

  const finish = async (
    code: string | null,
    path: string | null = null,
    usd: number | null = null,
  ): Promise<BikePortraitOutcome> => {
    const done = await deps.rpc("finish_bike_portrait_v1", {
      p_set_id: ticket.setId,
      p_attempt: job.attempt,
      p_path: path,
      p_usd: usd,
      p_error: code,
    });
    const state = typeof done.data === "string" ? done.data : "unsaved";
    return code ? { state, code } : { state };
  };

  if (!deps.draw) return await finish("not_configured");
  try {
    const photo = await deps.download(String(job.photo));
    if (!photo || photo.byteLength === 0 || photo.byteLength > MAX_PHOTO_BYTES) {
      return await finish("photo_missing");
    }
    const drawn = await deps.draw(photo, portraitFacts(job.facts));
    if (drawn.error || !drawn.jpeg) return await finish(drawn.error ?? "empty_answer");
    if (!isJpeg(drawn.jpeg)) return await finish("not_an_image", null, drawn.usd ?? null);
    const path = String(job.path);
    if (!await deps.store(path, drawn.jpeg)) {
      return await finish("not_stored", null, drawn.usd ?? null);
    }
    return await finish(null, path, drawn.usd ?? null);
  } catch (_) {
    return await finish("crashed");
  }
}

function portraitFacts(raw: unknown): BikePortraitFacts {
  if (!raw || typeof raw !== "object") return {};
  const facts: BikePortraitFacts = {};
  for (const field of ["brand", "model", "color"] as const) {
    const value = (raw as Record<string, unknown>)[field];
    if (typeof value !== "string") continue;
    // Va dentro de la instrucción: sólo letras, números y puntuación corriente.
    const plain = value.replace(/[^\p{L}\p{N} .,'"/+-]/gu, " ").replace(/\s+/gu, " ").trim();
    if (plain) facts[field] = plain.slice(0, 60);
  }
  return facts;
}

const isJpeg = (bytes: Uint8Array) =>
  bytes.byteLength > 10_000 && bytes[0] === 0xff && bytes[1] === 0xd8;

/// La misma instrucción con que GPT hizo la imagen que eligió el dueño, sin alguien que
/// la mire después: por eso lo ilegible se deja fuera en vez de inventarlo.
export function portraitPrompt(facts: BikePortraitFacts): string {
  const lettering = [facts.brand, facts.model].filter(Boolean).join(", ");
  return [
    "Turn the bicycle in the FIRST image, a phone photo taken at a workshop, into one catalog product photograph.",
    "The other two images show only the target style: framing, white ground, light and shadow. Never copy anything from their bicycles.",
    "It must be the same bicycle as in the first image: frame shape, every painted area and its exact place and color, brand and model lettering, rim decals, fork, stem, handlebar, saddle, seatpost, crank, chainrings, derailleurs, brakes, tires, pedals, and any rack, basket or mudguards it carries.",
    lettering ? `The lettering on the frame reads: ${lettering}.` : "",
    facts.color ? `Its colors, in Spanish: ${facts.color}.` : "",
    "Remove the whole background, also between the spokes, and anything that is not part of the bicycle: stand, lock, bag, bottle, tag, person. Clean, without mud or dust.",
    "Exact perpendicular lateral view of the side the photo shows: with the drivetrain toward the viewer the front wheel is at right, otherwise at left. Both wheels perfectly round on the same baseline, the whole bicycle centered and filling 93 percent of the image width in a landscape 3:2 frame.",
    "Soft studio light, a small soft contact shadow under each tire, seamless white ground. No captions, labels or overlays.",
    "If small print is not legible in the photo, leave it out instead of inventing it.",
  ].filter(Boolean).join(" ");
}

export function openAiPortrait(
  key: string,
  fetcher: typeof fetch = fetch,
): NonNullable<BikePortraitDependencies["draw"]> {
  return async (photo, facts) => {
    const form = new FormData();
    form.set("model", BIKE_PORTRAIT_MODEL);
    form.set("prompt", portraitPrompt(facts));
    form.set("size", "1536x1024");
    form.set("quality", "high");
    form.set("output_format", "jpeg");
    form.set("output_compression", "88");
    form.set("background", "opaque");
    for (const [i, image] of [photo, ...portraitStyles.map(decodeBase64)].entries()) {
      form.append("image[]", new Blob([image as BlobPart], { type: "image/jpeg" }), `${i}.jpg`);
    }
    let response: Response;
    try {
      response = await fetcher(ENDPOINT, {
        method: "POST",
        headers: { Authorization: `Bearer ${key}` },
        body: form,
        signal: AbortSignal.timeout(PATIENCE_MS),
      });
    } catch (_) {
      return { error: "provider_unreachable" };
    }
    const body = await response.json().catch(() => null) as Record<string, unknown> | null;
    if (!response.ok) return { error: portraitFailure(response.status, body) };
    const image = (body?.data as { b64_json?: unknown }[] | undefined)?.[0]?.b64_json;
    const usd = portraitCost(body?.usage);
    if (typeof image !== "string") return { error: "empty_answer", usd };
    return { jpeg: decodeBase64(image), usd };
  };
}

/// El código con que la base decide: sin saldo espera, rechazada termina, lo demás se
/// intenta de nuevo. El texto del proveedor no se guarda.
export function portraitFailure(status: number, body: Record<string, unknown> | null): string {
  const error = (body?.error ?? {}) as Record<string, unknown>;
  const code = String(error.code ?? error.type ?? "");
  if (status === 401 || status === 403) return "not_configured";
  if (status === 429 || status === 402) {
    const about = `${code} ${String(error.message ?? "")}`;
    return /quota|credit|billing/i.test(about) ? "no_credit" : "provider_busy";
  }
  if (status === 400 && /moderation|safety|policy/i.test(code)) return "refused";
  return status >= 500 ? "provider_down" : "bad_request";
}

/// En dólares, por millón: 30 la imagen que sale, 8 las que entran y 5 el texto
/// (developers.openai.com/api/docs/models/gpt-image-2.6-sunburst, 2026-12-21).
export function portraitCost(usage: unknown): number | null {
  if (!usage || typeof usage !== "object") return null;
  const { output_tokens: out, input_tokens_details: input } = usage as {
    output_tokens?: number;
    input_tokens_details?: { image_tokens?: number; text_tokens?: number };
  };
  const usd = ((out ?? 0) * 30 + (input?.image_tokens ?? 0) * 8 + (input?.text_tokens ?? 0) * 5) /
    1e6;
  return Number.isFinite(usd) ? Math.round(usd * 1e4) / 1e4 : null;
}
