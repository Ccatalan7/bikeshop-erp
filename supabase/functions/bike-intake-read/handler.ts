/// Lo que hace `bike-intake-read` con un pedido, separado de Supabase y de Claude
/// para poder probarlo. Ver ../_shared/bike_intake_read.ts.

import {
  type BikePhoto,
  type BikePhotoName,
  bikePhotoNames,
  type BikePhotoReading,
  type BikeReadStage,
  type BikeSheetPage,
  MAX_INTAKE_REQUEST_BYTES,
  MAX_PHOTO_BYTES,
  onlySeen,
  parseBikeIntakeRequest,
  readBikePhotos,
  storedReading,
} from "../_shared/bike_intake_read.ts";
import { claudeCallError } from "../_shared/claude_stop.ts";

type Json = Record<string, unknown>;

/// El juego de fotos como lo contesta `bike_photo_set_v1` a esa persona.
export interface BikePhotoSet {
  id: string;
  tenantId: string;
  files: BikePhotoName[];
  reading: unknown;
  readingStatus: string;
}

export interface BikeIntakeResult {
  reading: unknown;
  page: BikeSheetPage | null;
  error: string | null;
}

export interface IntakePorts {
  /// El juego con la sesión de quien pregunta. Null: no es de su taller.
  photoSet(setId: string): Promise<BikePhotoSet | null>;
  /// Aparta una lectura. Un código si ya no corresponde leer: `already_searching` es que
  /// la ficha ya se está buscando.
  begin(set: BikePhotoSet, stage: BikeReadStage): Promise<string | null>;
  /// Guarda lo leído y, si se encontró, la ficha del modelo en el catálogo. Contesta
  /// la lectura como quedó, con esa ficha, o null si no se guardó. `set.files` son las
  /// fotos que había al partir: si después llegó otra, la base lo deja pendiente.
  finish(set: BikePhotoSet, stage: BikeReadStage, result: BikeIntakeResult): Promise<unknown>;
  download(path: string): Promise<Uint8Array | null>;
  /// Un pedido a Claude. Null cuando falta la llave o el modelo.
  ask: ((request: Json, stage: BikeReadStage) => Promise<Json>) | null;
  /// Cómo salió, para el registro: códigos y tiempos, nunca lo leído.
  note(outcome: { stage: BikeReadStage; error: string | null; ms: number; facts: number }): void;
  /// Lo que sigue después de contestar.
  background(work: Promise<unknown>): void;
}

/// La puerta de Supabase corta a los 150 s una respuesta que no llega. Antes de
/// eso se contesta «sigue», y la app lee el resultado del juego.
export const ANSWER_BY_MS = 135_000;

const headers = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-region",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
};
const json = (body: unknown, status = 200) => Response.json(body, { status, headers });
const refusals: Readonly<Record<string, number>> = {
  off: 409,
  too_many_readings: 429,
  not_configured: 503,
};

export async function handleBikeIntake(
  request: Request,
  portsFor: (authorization: string) => IntakePorts,
  answerByMs = ANSWER_BY_MS,
): Promise<Response> {
  if (request.method === "OPTIONS") return new Response("ok", { headers });
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const authorization = request.headers.get("authorization") ?? "";
  if (!/^Bearer \S+$/i.test(authorization)) return json({ error: "unauthorized" }, 401);
  const asked = parseBikeIntakeRequest(await smallJson(request));
  if (!asked) return json({ error: "invalid_request" }, 400);

  const ports = portsFor(authorization);
  const set = await ports.photoSet(asked.setId).catch(() => null);
  if (!set) return json({ error: "set_not_found" }, 404);
  // Con una foto nueva, lo anterior ya no vale.
  const stored = set.readingStatus === "pending" ? null : storedReading(set.reading);
  // Pedir otra vez lo que ya se leyó no gasta de nuevo. Una búsqueda que falló sí
  // se repite; lo que se vio sigue sirviendo.
  if (stored && (asked.stage === "see" || set.readingStatus === "done")) return json(stored);
  if (!ports.ask) return json({ error: "not_configured" }, 503);
  const refusal = await ports.begin(set, asked.stage);
  // El resultado se recoge del juego, igual que el de una búsqueda larga.
  if (refusal === "already_searching") return json({ pending: true }, 202);
  if (refusal) return json({ error: refusal }, refusals[refusal] ?? 409);

  const ask = ports.ask;
  const read = async (stage: BikeReadStage, seen: BikePhotoReading | null) => {
    const started = Date.now();
    let result: BikeIntakeResult;
    let facts = 0;
    try {
      const photos = await loadPhotos(ports, set);
      if (!photos) {
        result = { reading: null, page: null, error: "fotos_no_disponibles" };
      } else {
        const read = await readBikePhotos({ ask: (body) => ask(body, stage) }, {
          stage,
          photos,
          facts: asked.facts,
          seen: onlySeen(seen),
        });
        facts = Object.keys(read.reading?.facts ?? {}).length;
        result = { reading: read.reading, page: read.page, error: read.failure };
      }
    } catch (error) {
      result = { reading: null, page: null, error: claudeCallError(error) };
    }
    ports.note({ stage, error: result.error, ms: Date.now() - started, facts });
    const kept = await ports.finish(set, stage, result);
    return { error: result.error, reading: kept ?? result.reading };
  };
  const work = (async () => {
    const answer = await read(asked.stage, stored);
    const seen = asked.stage === "see" && !answer.error ? storedReading(answer.reading) : null;
    // La ficha se busca sin que la pidan: el 2026-12-28 el celular que la iba a pedir ya
    // estaba en un bolsillo. Se aparta antes de contestar, para que la app que la pida
    // enseguida espere esta y no parta otra.
    if (seen?.clear && !await ports.begin(set, "lookup").catch(() => "unavailable")) {
      ports.background(read("lookup", seen).catch(() => {}));
    }
    return answer;
  })();
  // Si la app se va o el reloj gana, la lectura igual termina y queda guardada.
  ports.background(work.catch(() => {}));

  let timer: ReturnType<typeof setTimeout> | undefined;
  const late = new Promise<null>((resolve) => {
    timer = setTimeout(() => resolve(null), answerByMs);
  });
  const result = await Promise.race([
    work.catch(() => ({ reading: null, error: "sin_respuesta" })),
    late,
  ]);
  clearTimeout(timer);
  if (!result) return json({ pending: true }, 202);
  return result.error ? json({ error: result.error }, 502) : json(result.reading);
}

/// La completa es obligatoria; un recorte que no baja no detiene la lectura.
async function loadPhotos(ports: IntakePorts, set: BikePhotoSet): Promise<BikePhoto[] | null> {
  const names = bikePhotoNames.filter((name) => set.files.includes(name));
  const loaded = await Promise.all(names.map(async (name) => {
    const bytes = await ports.download(`${set.tenantId}/bike-intake/${set.id}/${name}.jpg`)
      .catch(() => null);
    // Un JPEG de verdad, y que quepa en el pedido.
    return bytes && bytes.length <= MAX_PHOTO_BYTES && bytes[0] === 0xff && bytes[1] === 0xd8
      ? { name, bytes }
      : null;
  }));
  const photos = loaded.filter((photo): photo is BikePhoto => photo !== null);
  return photos.some((photo) => photo.name === "full") ? photos : null;
}

async function smallJson(request: Request): Promise<unknown> {
  try {
    const raw = await request.text();
    return raw.length <= MAX_INTAKE_REQUEST_BYTES ? JSON.parse(raw) : null;
  } catch (_) {
    return null;
  }
}
