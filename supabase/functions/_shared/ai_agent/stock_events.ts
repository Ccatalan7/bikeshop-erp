import type { JsonObject, JsonValue } from "./contracts.ts";

// La ventana es inclusiva y sus tres fechas son días del taller, nunca instantes.
function date(value: unknown): value is string {
  if (typeof value !== "string" || !/^\d{4}-\d\d-\d\d$/.test(value)) return false;
  const day = new Date(value + "T00:00:00Z");
  return Number.isFinite(day.getTime()) && day.toISOString().slice(0, 10) === value;
}

function text(value: unknown, limit: number): value is string {
  return typeof value === "string" && !!value.trim() && [...value.trim()].length <= limit;
}

function windowValid({ day, startsOn, endsOn, annual }: JsonObject): boolean {
  return date(day) && date(startsOn) && date(endsOn) &&
    startsOn <= endsOn &&
    Math.max(Date.parse(endsOn), Date.parse(day)) -
          Math.min(Date.parse(startsOn), Date.parse(day)) < 90 * 86400000 &&
    typeof annual === "boolean";
}

export function validStockEvent(value: JsonObject): boolean {
  const { name, source } = value;
  const encoder = new TextEncoder();
  return windowValid(value) && String(value.day) >= "2000-01-01" &&
    String(value.day) <= "2100-12-31" &&
    text(name, 80) && encoder.encode(name.trim()).length <= 160 &&
    text(source, 200) && encoder.encode(source.trim()).length <= 500;
}

function fields(value: unknown, names: string[]): value is JsonObject {
  return value !== null && typeof value === "object" && !Array.isArray(value) &&
    Object.keys(value).length === names.length && names.every((name) => Object.hasOwn(value, name));
}

function count(value: JsonValue): value is number {
  return typeof value === "number" && Number.isSafeInteger(value) && value >= 0;
}

function page(items: JsonValue, total: number, valid: (row: JsonValue) => boolean): boolean {
  return Array.isArray(items) && items.length === Math.min(10, total) && items.every(valid);
}

// El carro de un proveedor, como sale en Compras. Sin el costo de algo, `total` va nulo.
function cartValid(row: JsonValue): boolean {
  return fields(row, [
    "supplier",
    "things",
    "units",
    "total",
    "soldOut",
    "forJobs",
    "due",
    "waitsForSale",
    "lines",
  ]) && text(row.supplier, 80) && count(row.things) && row.things > 0 && count(row.units) &&
    (row.total === null ||
      (typeof row.total === "number" && Number.isFinite(row.total) && row.total > 0)) &&
    count(row.soldOut) && count(row.forJobs) && typeof row.due === "boolean" &&
    typeof row.waitsForSale === "boolean" && text(row.lines, 2000);
}

// Una proyección separada de las filas: ni identificadores ni fuentes libres
// del calendario entran en el contexto que el modelo puede reutilizar.
export function stockCalendarForModel(raw: unknown) {
  const names = [
    "priority",
    "upcoming",
    "upcomingCount",
    "orders",
    "orderCount",
    "unexplained",
    "unexplainedCount",
  ];
  // La base sin la migración de los carros todavía manda el calendario solo.
  const carts = raw !== null && typeof raw === "object" && "carts" in raw;
  if (
    !fields(raw, carts ? [...names, "carts", "cartCount"] : names) || (carts && !(
      count(raw.cartCount) && page(raw.carts, raw.cartCount, cartValid)
    )) || !(raw.priority === "legacy" || raw.priority === "worth_desc") ||
    !count(raw.upcomingCount) || !count(raw.orderCount) || !count(raw.unexplainedCount) ||
    !page(
      raw.upcoming,
      raw.upcomingCount,
      (row) =>
        fields(row, ["event", "day", "startsOn", "endsOn", "annual"]) &&
        text(row.event, 80) && windowValid(row),
    ) ||
    !page(
      raw.orders,
      raw.orderCount,
      (row) =>
        fields(row, ["event", "day", "need", "orderBy", "units", "due"]) &&
        text(row.event, 80) && text(row.need, 120) && date(row.day) && date(row.orderBy) &&
        count(row.units) && row.units > 0 && typeof row.due === "boolean",
    ) ||
    !page(
      raw.unexplained,
      raw.unexplainedCount,
      (row) =>
        fields(row, ["need", "startsOn", "units", "receipts"]) &&
        text(row.need, 120) && date(row.startsOn) && count(row.receipts) && row.receipts >= 4 &&
        typeof row.units === "number" && Number.isFinite(row.units) && row.units > 0,
    )
  ) throw new Error("invalid stock calendar");
  return raw;
}
