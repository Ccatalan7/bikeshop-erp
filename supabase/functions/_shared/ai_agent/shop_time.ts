import type { JsonValue } from "./contracts.ts";

const UTC_MARK = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|\+00:00)$/u;
const WRITTEN_DAY = /T00:00:00(?:\.0+)?(?:Z|\+00:00)$/u;

/// Las que no se dicen: vuelven a la base para comprobar que nada cambió, o miden
/// qué tan viejo es un dato.
const NOT_TOLD = /^(?:asOf|expiresAt|updatedAt|.+UpdatedAt)$/u;

/// Lo que ocurrió a una hora, y no la fecha que alguien le puso a un documento: a
/// medianoche también es esa hora.
const HAPPENED = /^lastMessageAt$/u;

/// Lo que la base escribe en UTC, con la hora del taller.
///
/// Es el único punto donde pasa, para el modelo y para las tarjetas: una tarjeta decía «Último
/// mensaje a las 23:10» y era a las 20:10 (2026-12-22). Un día sin hora se guarda a medianoche UTC
/// y es ese día, no la noche anterior: la misma regla de `accounting_day_internal`.
export function inShopTime<T extends JsonValue | readonly JsonValue[]>(
  value: T,
  zone: string | undefined,
): T {
  const told = zone ? shopMark(zone) : undefined;
  return told ? walk(value as JsonValue, told) as T : value;
}

type Told = (mark: string, happened: boolean) => string;

function walk(value: JsonValue, told: Told, happened = false): JsonValue {
  if (typeof value === "string") return UTC_MARK.test(value) ? told(value, happened) : value;
  if (Array.isArray(value)) return value.map((item) => walk(item, told, happened));
  if (value === null || typeof value !== "object") return value;
  return Object.fromEntries(
    Object.entries(value).map(([key, item]) => [
      key,
      NOT_TOLD.test(key) ? item : walk(item as JsonValue, told, HAPPENED.test(key)),
    ]),
  );
}

function shopMark(zone: string): Told | undefined {
  let clock: Intl.DateTimeFormat;
  try {
    clock = new Intl.DateTimeFormat("en-CA", {
      timeZone: zone,
      hourCycle: "h23",
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
      second: "2-digit",
      timeZoneName: "longOffset",
    });
  } catch (_) {
    return undefined;
  }
  return (mark, happened) => {
    if (!happened && WRITTEN_DAY.test(mark)) return mark.slice(0, 10);
    const at = new Date(mark);
    if (Number.isNaN(at.getTime())) return mark;
    const part = Object.fromEntries(
      clock.formatToParts(at).map(({ type, value }) => [type, value]),
    );
    const day = `${part.year}-${part.month}-${part.day}`;
    const time = `${part.hour}:${part.minute}:${part.second}`;
    if (!happened && time === "00:00:00") return day;
    return `${day}T${time}${part.timeZoneName.slice(3) || "+00:00"}`;
  };
}
