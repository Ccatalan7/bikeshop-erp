// Lo que alguien del taller dijo en vez de escribirlo (20261231600000).
//
// La app manda el audio con la sesión de la persona; la base dice si puede y cuántas van
// hoy (`spoken_text_begin_v1`), OpenAI lo escribe, y el texto vuelve a la pantalla para
// que ella lo revise y lo guarde donde lo iba a escribir.
//
// No se guarda el audio ni el texto: queda dónde se habló, cuánto duró y cómo salió. Al
// proveedor van sólo el audio y las palabras del taller.
import {
  type TranscribeRequest,
  type TranscribeResult,
  transcriptQuality,
} from "./message_transcribe.ts";

/// Cinco minutos de la app pesan 3,6 MB.
export const SPOKEN_TEXT_MAX_BYTES = 10 * 1024 * 1024;

/// Las palabras que un dictado escribe mal: piezas, marcas y el local.
export const SPOKEN_TEXT_KEYWORDS = [
  "Viñabike", "boleta", "mesón", "atril", "maza", "pata de cambio", "piola", "funda",
  "caliper", "pastillas", "patines", "piñón", "cassette", "biela", "pedalier", "horquilla",
  "tija", "cámara", "tubeless", "aro", "rayos", "centrado", "purgado", "Shimano", "SRAM",
  "Maxxis", "Transbank",
];

const PLACE = /^[a-z_]{2,40}$/;

/// Qué audio es, por cómo empieza: el nombre y la cabecera los pone quien llama.
export function audioKind(
  bytes: Uint8Array,
): { extension: string; contentType: string } | null {
  const at = (offset: number, text: string) =>
    bytes.length >= offset + text.length &&
    [...text].every((letter, index) => bytes[offset + index] === letter.charCodeAt(0));
  if (at(4, "ftyp")) return { extension: "m4a", contentType: "audio/mp4" };
  if (at(0, "OggS")) return { extension: "ogg", contentType: "audio/ogg" };
  if (at(0, "RIFF") && at(8, "WAVE")) return { extension: "wav", contentType: "audio/wav" };
  if (bytes[0] === 0x1a && bytes[1] === 0x45 && bytes[2] === 0xdf && bytes[3] === 0xa3) {
    return { extension: "webm", contentType: "audio/webm" };
  }
  if (at(0, "ID3")) return { extension: "mp3", contentType: "audio/mpeg" };
  return null;
}

export interface SpokenTextDependencies {
  /// Pide permiso con la sesión de la persona. Falla si no es del taller.
  begin: (place: string) => Promise<{ id?: string; error?: string }>;
  /// `null` cuando falta la llave de OpenAI.
  transcribe: ((request: TranscribeRequest) => Promise<TranscribeResult>) | null;
  /// Anota cómo salió. No detiene la respuesta.
  finish: (id: string, outcome: string, seconds: number | null) => void;
}

export interface SpokenTextAnswer {
  status: number;
  body: { text?: string; quality?: string; error?: string };
}

const refused = (status: number, error: string): SpokenTextAnswer => ({
  status,
  body: { error },
});

export async function runSpokenText(
  deps: SpokenTextDependencies,
  place: string,
  bytes: Uint8Array,
): Promise<SpokenTextAnswer> {
  if (!PLACE.test(place)) return refused(400, "bad_place");
  if (!bytes.byteLength) return refused(400, "empty_audio");
  if (bytes.byteLength > SPOKEN_TEXT_MAX_BYTES) return refused(413, "too_large");
  const kind = audioKind(bytes);
  if (!kind) return refused(415, "unsupported_format");
  if (!deps.transcribe) return refused(503, "not_configured");

  let allowed: { id?: string; error?: string };
  try {
    allowed = await deps.begin(place);
  } catch (_) {
    return refused(403, "forbidden");
  }
  if (allowed.error === "too_many") return refused(429, "too_many");
  if (!allowed.id) return refused(409, allowed.error ?? "off");

  let heard: TranscribeResult;
  try {
    heard = await deps.transcribe({
      bytes,
      filename: `audio.${kind.extension}`,
      contentType: kind.contentType,
      keywords: SPOKEN_TEXT_KEYWORDS,
    });
  } catch (_) {
    heard = { error: "network" };
  }
  if (heard.error) {
    deps.finish(allowed.id, heard.error, null);
    return refused(502, heard.error);
  }
  const text = (heard.text ?? "").trim();
  const quality = transcriptQuality(text, heard.meanLogprob);
  deps.finish(allowed.id, quality, heard.seconds ?? null);
  return { status: 200, body: { text, quality } };
}
