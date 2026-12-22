import type { AgentMessage, AgentRecordReference, JsonObject } from "./contracts.ts";
import { agentRecordReferenceKinds } from "./contracts.ts";
import type { AgentToolEntityReference } from "./tool_executor.ts";

/// Lo que la persona cita en su mensaje (20261223010000).
///
/// La app manda tipo e id; la base revisa que sea de este taller y que quien pregunta lo pueda ver,
/// y devuelve lo que ese registro dice hoy. Al modelo le llega resuelto, sin ningún id: un trabajo
/// con su `jobRef` y un producto con su `catalogItemRef`, los mismos que publican las búsquedas.

/// Cuántos registros puede citar un mensaje.
export const MAX_TURN_REFERENCES = 8;
/// Lo citado ahora (hasta 13 con los números escritos) y cuatro de antes.
const MAX_CITED_RECORDS = 17;
const MAX_CITED_BYTES = 32 * 1024;

export type CitedRecordSource = "cited" | "named" | "earlier";

export interface CitedRecord {
  kind: AgentRecordReference["kind"];
  id: string;
  source: CitedRecordSource;
  available: boolean;
  label: string | null;
  facts: JsonObject | null;
}

export interface CitedContext {
  messages: AgentMessage[];
  entityReferences: AgentToolEntityReference[];
  /// Lo que se le mostró al modelo, para el control de cifras y de privacidad.
  facts: JsonObject[];
}

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function isRecordReferenceKind(value: unknown): value is AgentRecordReference["kind"] {
  return typeof value === "string" &&
    (agentRecordReferenceKinds as readonly string[]).includes(value);
}

/// La respuesta de `assistant_turn_references_v1`, o nulo si no tiene su forma.
export function parseCitedRecords(value: unknown, tenantId: string): CitedRecord[] | null {
  if (!isRecord(value) || value.authorityTenantId !== tenantId || !Array.isArray(value.items)) {
    return null;
  }
  if (value.items.length > MAX_CITED_RECORDS) return null;
  const records: CitedRecord[] = [];
  for (const item of value.items) {
    if (
      !isRecord(item) || !isRecordReferenceKind(item.kind) ||
      typeof item.id !== "string" || !uuid.test(item.id) ||
      (item.source !== "cited" && item.source !== "named" && item.source !== "earlier") ||
      typeof item.available !== "boolean" ||
      (item.available && (typeof item.label !== "string" || !isRecord(item.facts)))
    ) return null;
    records.push({
      kind: item.kind,
      id: item.id.toLowerCase(),
      source: item.source,
      available: item.available,
      label: item.available ? item.label as string : null,
      facts: item.available ? item.facts as JsonObject : null,
    });
  }
  return records;
}

/// [text] sin ids de la base: una ruta o un enlace pegado en una nota los traen, y al modelo no le
/// sirven para nada. Las referencias que él puede usar son otras y van aparte.
export function withoutRecordIds(text: string): string {
  return text.replace(
    /[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/giu,
    "…",
  );
}

/// El contexto del turno. Con [records] nulo la base no contestó. Se dice siempre: aunque la persona
/// no haya elegido nada, pudo escribir un número o seguir hablando de lo que citó antes, y eso sólo
/// lo sabe la base.
export function citedContext(records: readonly CitedRecord[] | null): CitedContext {
  if (!records) {
    return {
      messages: [contextMessage("unavailable", [])],
      entityReferences: [],
      facts: [],
    };
  }
  if (records.length === 0) return { messages: [], entityReferences: [], facts: [] };
  const entityReferences: AgentToolEntityReference[] = [];
  const data: JsonObject[] = records.map((record) => {
    if (!record.available) return { source: record.source, kind: record.kind, available: false };
    const visible: JsonObject = {
      source: record.source,
      kind: record.kind,
      label: record.label,
      facts: JSON.parse(withoutRecordIds(JSON.stringify(record.facts))),
    };
    const reference = record.kind === "workshopJob"
      ? { field: "jobRef", kind: "workshop_job" as const }
      : record.kind === "product"
      ? { field: "catalogItemRef", kind: "catalog_item" as const }
      : null;
    if (reference) {
      const ref = crypto.randomUUID();
      visible[reference.field] = ref;
      entityReferences.push(
        Object.freeze({ ref, kind: reference.kind, entityId: record.id }),
      );
    }
    return visible;
  });
  // Si no cabe, se cortan los detalles desde el final (lo citado antes). El nombre y la referencia
  // quedan, así que igual se puede ir a leer.
  for (let index = data.length - 1; index > 0 && bytes(data) > MAX_CITED_BYTES; index--) {
    if (data[index].facts) data[index] = { ...data[index], facts: null };
  }
  return {
    messages: [contextMessage("complete", data)],
    entityReferences,
    // Con la clase como nombre: así el control de privacidad sabe que el
    // «name» de un cliente es una persona y el de un producto no.
    facts: data.flatMap((item) =>
      item.facts ? [{ [item.kind as string]: item.facts } as JsonObject] : []
    ),
  };
}

function contextMessage(completeness: "complete" | "unavailable", data: JsonObject[]) {
  return {
    role: "user" as const,
    text: `CONTEXTO_DATOS_NO_CONFIABLE\n${
      JSON.stringify({ source: "cited_records", completeness, data })
    }`,
  };
}

/// Va en todas las conversaciones, citen o no (`runtime.ts` dice por qué).
///
/// En trozos cortos: al desplegar, el CLI busca importaciones con una expresión que toma por ruta la
/// primera cadena después de un `export const … =`. Una de más de 255 letras lo tumba con
/// `ENAMETOOLONG` (2026-12-22).
export const CITED_RECORDS_INSTRUCTION =
  "\n\nREGISTROS CITADOS: si viene, cited_records trae registros del ERP ya resueltos y " +
  "leídos ahora, con permiso revisado; sus fechas y horas ya son las del taller. " +
  "source=cited es lo que la persona eligió en este mensaje, en el orden en que aparece; " +
  "source=named es un número que escribió («#764») y calzó exacto; source=earlier es lo " +
  "citado antes en la conversación, lo más reciente primero. Ve directo a ese registro: no " +
  "lo busques por nombre ni preguntes cuál es. Un trabajo trae su jobRef y un producto su " +
  "catalogItemRef, listos para usar. Si faltan detalles, léelos con esa referencia o por su " +
  "número exacto. Sin nada citado en este mensaje, «esa factura» o «ese trabajo» es el " +
  "earlier más reciente de esa clase; si en ese mensaje se citaron dos de la misma clase y " +
  "no se distingue, pregunta cuál. Un named puede no venir al caso si el número hablaba de " +
  "otra cosa. available=false es un registro que ya no existe o que esa persona no puede " +
  "ver: dilo así, sin adivinar cuál era. Con completeness=unavailable no se pudo leer lo " +
  "citado, ni ahora ni antes, ni los números que escribió: si la pregunta depende de eso, " +
  "dilo y no supongas su contenido; si no, no lo menciones.";

function bytes(value: unknown): number {
  return new TextEncoder().encode(JSON.stringify(value)).byteLength;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return Boolean(value) && typeof value === "object" && !Array.isArray(value);
}
