/// La imagen de catálogo de una bici, hecha por Google con la foto de su ingreso
/// (20261222120000). El dueño (2026-12-21): «quiero que con esa foto la pasen a como
/// el tipo de imágenes que ya están subidos». La primera que eligió era de GPT, pero la
/// había hecho mirando y corrigiendo; de una sola pasada, como trabaja esto, prefirió la
/// de Google: «a million times better than gpt» (2026-12-22, 20261222160000).
///
/// La base la pide con un boleto de un solo uso (`dispatch_bike_portraits`). Esta pieza
/// canjea el boleto, baja las fotos, anota con Claude cómo es cada pieza y cuáles no trae
/// (`bike_portrait_look.ts`), le pide la imagen a Google, la deja en el depósito público y
/// entrega el resultado a `finish_bike_portrait_v1`, que decide si reintentar y se la pone
/// a la bici.
///
/// A Google van la foto completa, esas piezas y, si se leyeron sin duda en ella, la marca,
/// el modelo y el color. Ni el cliente, ni el trabajo, ni el taller, y con el encargo de no
/// guardarlo (`store: false`). En los registros quedan códigos y tiempos.

import { decodeBase64 } from "https://deno.land/std@0.224.0/encoding/base64.ts";
import { base64Of } from "./base64.ts";
import type { PartLook } from "./bike_portrait_look.ts";
import { portraitStyles } from "./bike_portrait_styles.ts";

export const BIKE_PORTRAIT_MODEL = "gemini-nano-banana-3";
const ENDPOINT = "https://generativelanguage.googleapis.com/v1beta/interactions";
const API_REVISION = "2026-05-20";
/// 1.264 por 848: más de lo que muestra cualquier pantalla del ERP.
const IMAGE_SIZE = "1K";
/// Una imagen toma unos 25 segundos. La función vive hasta 400 por detrás.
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

/// Lo leído sin duda en la foto, para que las letras salgan bien escritas.
export type BikePortraitFacts = Partial<Record<typeof portraitFields[number], string>>;
const portraitFields = [
  "brand",
  "model",
  "color",
  "fork",
  "rear_derailleur",
  "crankset",
  "tires",
] as const;

/// Lo que contestó Google: la imagen, o un código de por qué no.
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
  /// Cómo es cada pieza, con la foto completa y los acercamientos. Nula sin la llave de
  /// Claude; si falla o contesta nulo, la imagen se hace sin eso.
  look: ((photos: Uint8Array[], tenant: string) => Promise<PartLook[] | null>) | null;
  /// Nula cuando falta la llave de Google.
  draw:
    | ((
      photo: Uint8Array,
      facts: BikePortraitFacts,
      looks: readonly PartLook[],
    ) => Promise<PortraitAnswer>)
    | null;
  /// La misma imagen con menos peso. Si falla o no ahorra, se guarda la original.
  lighten(jpeg: Uint8Array): Promise<Uint8Array>;
}

export interface BikePortraitOutcome {
  state: string;
  code?: string;
  /// Cuántas piezas se le describieron a quien dibuja. Cero: se hizo sólo con la foto.
  parts?: number;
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

  let looks: readonly PartLook[] = [];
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
    return code ? { state, code } : { state, parts: looks.length };
  };

  if (!deps.draw) return await finish("not_configured");
  try {
    const photo = await deps.download(String(job.photo));
    if (!photo || photo.byteLength === 0 || photo.byteLength > MAX_PHOTO_BYTES) {
      return await finish("photo_missing");
    }
    looks = await closeLook(deps, job, photo).catch(() => null) ?? [];
    const drawn = await deps.draw(photo, portraitFacts(job.facts), looks);
    if (drawn.error || !drawn.jpeg) {
      return await finish(drawn.error ?? "empty_answer", null, drawn.usd ?? null);
    }
    if (!isJpeg(drawn.jpeg)) return await finish("not_an_image", null, drawn.usd ?? null);
    const path = String(job.path);
    const light = await deps.lighten(drawn.jpeg).catch(() => null);
    const jpeg = light && isJpeg(light) && light.byteLength < drawn.jpeg.byteLength
      ? light
      : drawn.jpeg;
    if (!await deps.store(path, jpeg)) {
      return await finish("not_stored", null, drawn.usd ?? null);
    }
    return await finish(null, path, drawn.usd ?? null);
  } catch (_) {
    return await finish("crashed");
  }
}

/// La base manda qué acercamientos hay (`closeUps`). Uno que no baja no detiene nada.
async function closeLook(
  deps: BikePortraitDependencies,
  job: Record<string, unknown>,
  photo: Uint8Array,
): Promise<PartLook[] | null> {
  if (!deps.look || typeof job.tenant !== "string") return null;
  const paths = Array.isArray(job.closeUps) ? job.closeUps.map(String) : [];
  const closer = await Promise.all(paths.map((path) => deps.download(path).catch(() => null)));
  const usable = closer.filter((one): one is Uint8Array =>
    one !== null && one.byteLength > 0 && one.byteLength <= MAX_PHOTO_BYTES
  );
  return await deps.look([photo, ...usable], job.tenant);
}

function portraitFacts(raw: unknown): BikePortraitFacts {
  if (!raw || typeof raw !== "object") return {};
  const facts: BikePortraitFacts = {};
  for (const field of portraitFields) {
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

/// Nadie mira la imagen antes de guardarla: por eso lo ilegible se deja fuera en vez de
/// inventarlo. Sin la lista de piezas, a una bici con SRAM le escribió «XT» en la biela, y a
/// una sin frenos le puso uno.
export function portraitPrompt(
  facts: BikePortraitFacts,
  looks: readonly PartLook[] = [],
): string {
  const lettering = [facts.brand, facts.model].filter(Boolean).join(", ");
  const parts = ([
    ["fork", facts.fork],
    ["rear derailleur", facts.rear_derailleur],
    ["crankset", facts.crankset],
    ["tires", facts.tires],
  ] as const).filter(([, name]) => name).map(([part, name]) => `${part} ${name}`).join(", ");
  const seen = looks.filter((one) => one.look && one.part !== "lettering")
    .map((one) => `${one.part}: ${one.look}`).join("; ");
  // Palabra por palabra y con su lugar: a una Oxford que en el tirante dice «ALUMINUM» le
  // escribió ahí una palabra que no existe, y «ALUMINUM» donde no va (2026-12-28). Pedirle
  // que deje fuera la letra chica no sirve: dibuja la que ve en la foto.
  const words = looks.find((one) => one.part === "lettering")?.look;
  const missing = looks.filter((one) => one.look === null).map((one) => one.part);
  // Sólo si falta un freno: a una bici de un plato no le falta ninguna piola de freno.
  const unbraked = missing.some((part) => part.includes("brake"))
    ? ", nor any brake lever, caliper, rotor or cable that would go with them"
    : "";
  return [
    "Turn the bicycle in the FIRST image, a phone photo taken at a workshop, into one catalog product photograph.",
    "The other two images show only the target style: framing, white ground, light and shadow. Never copy anything from their bicycles.",
    "It must be the same bicycle as in the first image: frame shape with every tube starting and ending where it does there, every painted area and its exact place and color, brand and model lettering, rim decals, fork, stem, handlebar, saddle, seatpost, crank, chainrings, derailleurs, brakes, tires, pedals, and any rack, basket or mudguards it carries.",
    words
      ? `The words on its frame and fork, each exactly as written, once, and only where it says: ${words}. No other word, letter or number goes on the frame or the fork.`
      : lettering
      ? `The lettering on the frame reads: ${lettering}.`
      : "",
    facts.color ? `Its colors, in Spanish: ${facts.color}.` : "",
    "Remove the whole background, also between the spokes, and anything that is not part of the bicycle: stand, lock, bag, bottle, tag, person. Clean, without mud or dust.",
    "Exact perpendicular lateral view of the side the photo shows: with the drivetrain toward the viewer the front wheel is at right, otherwise at left. Both wheels perfectly round on the same baseline, the whole bicycle centered and filling 93 percent of the image width in a landscape 3:2 frame.",
    "Soft studio light, a small soft contact shadow under each tire, seamless white ground. No captions, labels or overlays.",
    "Never add a part that the photo does not show: a bicycle without brakes, pedals, saddle or a wheel stays without them.",
    missing.length
      ? `This bicycle has ${
        missing.map((part) => `NO ${part}`).join(", ")
      }. Do not draw them${unbraked}.`
      : "",
    seen ? `How each of its parts looks, as inspected on the real bicycle: ${seen}.` : "",
    parts ? `Its parts, as read in the photo: ${parts}.` : "",
    "A brand or model name on any part must be legible in the photo or be written here. Otherwise leave that part plain, with no name or logo on it: never guess one.",
    "If small print is not legible in the photo, leave it out instead of inventing it.",
  ].filter(Boolean).join(" ");
}

export function googlePortrait(
  key: string,
  fetcher: typeof fetch = fetch,
): NonNullable<BikePortraitDependencies["draw"]> {
  const image = (data: string) => ({ type: "image", mime_type: "image/jpeg", data });
  return async (photo, facts, looks) => {
    let response: Response;
    try {
      response = await fetcher(ENDPOINT, {
        method: "POST",
        headers: {
          "x-goog-api-key": key,
          "Content-Type": "application/json",
          "Api-Revision": API_REVISION,
        },
        body: JSON.stringify({
          model: BIKE_PORTRAIT_MODEL,
          input: [
            image(base64Of(photo)),
            ...portraitStyles.map(image),
            { type: "text", text: portraitPrompt(facts, looks) },
          ],
          response_format: {
            type: "image",
            mime_type: "image/jpeg",
            aspect_ratio: "3:2",
            image_size: IMAGE_SIZE,
          },
          store: false,
        }),
        signal: AbortSignal.timeout(PATIENCE_MS),
      });
    } catch (_) {
      return { error: "provider_unreachable" };
    }
    const body = await response.json().catch(() => null) as Record<string, unknown> | null;
    if (!response.ok) return { error: portraitFailure(response.status, body) };
    const usd = portraitCost(body?.usage);
    const drawn = drawnImage(body);
    return drawn ? { jpeg: decodeBase64(drawn), usd } : { error: "empty_answer", usd };
  };
}

/// La última imagen de la respuesta: antes puede venir un borrador.
function drawnImage(body: Record<string, unknown> | null): string | null {
  const steps = Array.isArray(body?.steps) ? body.steps as Record<string, unknown>[] : [];
  const images = steps.filter((step) => step?.type === "model_output")
    .flatMap((step) => Array.isArray(step.content) ? step.content as Record<string, unknown>[] : [])
    .filter((block) => block?.type === "image" && typeof block.data === "string");
  return images.at(-1)?.data as string | undefined ?? null;
}

/// El código con que la base decide: sin saldo espera, rechazada termina, lo demás se
/// intenta de nuevo. El texto del proveedor no se guarda.
export function portraitFailure(status: number, body: Record<string, unknown> | null): string {
  const error = (body?.error ?? {}) as Record<string, unknown>;
  const about = `${String(error.status ?? error.code ?? "")} ${String(error.message ?? "")}`;
  if (status === 401 || status === 403 || /API_KEY_INVALID|API key not valid/i.test(about)) {
    return "not_configured";
  }
  // Prepago: sin saldo contesta 402. Si a la llave le sacan la facturación, 429 con
  // «limit: 0 requests per day on Free Tier» (2026-12-22): tampoco es estar ocupado.
  if (status === 402 || (status === 429 && /free tier|billing|credit|prepay/i.test(about))) {
    return "no_credit";
  }
  if (status === 429) return "provider_busy";
  if (status === 400 && /safety|policy|blocked|prohibited/i.test(about)) return "refused";
  return status >= 500 ? "provider_down" : "bad_request";
}

/// En dólares, por millón: 30 la imagen que sale, 1,5 lo que entra y 7,5 el texto y lo
/// que piensa (aistudio.google.com/docs/pricing, 2026-12-22).
export function portraitCost(usage: unknown): number | null {
  if (!usage || typeof usage !== "object") return null;
  const {
    total_input_tokens: input,
    total_output_tokens: output,
    total_thought_tokens: thought,
    output_tokens_by_modality: outputs,
  } = usage as {
    total_input_tokens?: number;
    total_output_tokens?: number;
    total_thought_tokens?: number;
    output_tokens_by_modality?: { modality?: string; tokens?: number }[];
  };
  const drawn = (Array.isArray(outputs) ? outputs : [])
    .filter((part) => part?.modality === "image")
    .reduce((sum, part) => sum + (part.tokens ?? 0), 0);
  const written = Math.max(0, (output ?? 0) - drawn) + (thought ?? 0);
  const usd = ((input ?? 0) * 1.5 + drawn * 30 + written * 7.5) / 1e6;
  return Number.isFinite(usd) ? Math.round(usd * 1e4) / 1e4 : null;
}
