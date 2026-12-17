import type { AgentToolResultEnvelope, JsonObject, JsonValue } from "./contracts.ts";

/// El negocio cortado por donde haga falta (2026-12-16): una medida por una
/// dimensión, en unas fechas, con filtros y contra lo anterior.
///
/// `assistant_cut_business_v1` devuelve el corte entero, con todo lo que la app
/// necesita para dibujarlo y para abrir una barra sin volver a preguntar. Al
/// modelo le llegan sólo sus filas y un nombre: con ese nombre lo dibuja, y las
/// cifras las pone el servidor.
export const CUT_BUSINESS_TOOL_NAME = "cut_business";

export const cutMeasures = [
  "sold",
  "net",
  "margin",
  "goods",
  "units",
  "tickets",
  "collected",
  "spent",
  "bought",
  "jobs",
  "delivered",
  "hours",
  "wages",
  "result",
] as const;

export const cutDimensions = [
  "day",
  "week",
  "month",
  "weekday",
  "hour",
  "group",
  "category",
  "subcategory",
  "product",
  "customer",
  "channel",
  "method",
  "expense_type",
  "supplier",
  "brand",
  "status",
  "person",
  "part",
  "detail",
  "record",
] as const;

/// El permiso que pide cada medida (la misma tabla que
/// `business_cut_capability_internal`, que es la que manda).
const capabilityOf: Readonly<Record<string, string>> = {
  sold: "ai.read.sales",
  net: "ai.read.sales",
  units: "ai.read.sales",
  tickets: "ai.read.sales",
  collected: "ai.read.sales",
  bought: "ai.read.purchases",
  jobs: "ai.read.operational",
  delivered: "ai.read.operational",
};

export function cutCapability(measure: JsonValue): string {
  return capabilityOf[String(measure)] ?? "ai.read.accounting";
}

export type BusinessCut = JsonObject & {
  readonly measure: string;
  readonly by: string;
  readonly start: string;
  readonly end: string;
  readonly unit: string;
  readonly rows: readonly JsonObject[];
  readonly series: readonly JsonObject[];
  readonly records: readonly JsonObject[];
};

const MAX_ROWS = 62;
const DATE = /^\d{4}-\d{2}-\d{2}$/;

/// El corte tal como vino, si es uno de verdad.
export function businessCut(value: unknown): BusinessCut {
  const cut = value as BusinessCut;
  const text = (one: unknown, max: number) => typeof one === "string" && one.length <= max;
  const number = (one: unknown) => typeof one === "number" && Number.isFinite(one);
  const list = (one: unknown, max: number) =>
    Array.isArray(one) && one.length <= max &&
    one.every((row) => row && typeof row === "object" && !Array.isArray(row));
  if (
    !cut || typeof cut !== "object" || !(cutMeasures as readonly string[]).includes(cut.measure) ||
    !(cutDimensions as readonly string[]).includes(cut.by) || !DATE.test(String(cut.start)) ||
    !DATE.test(String(cut.end)) || !["clp", "count", "units", "hours"].includes(cut.unit) ||
    !text(cut.measureLabel, 60) || !text(cut.byLabel, 80) || !text(cut.period, 60) ||
    !number(cut.total) || !list(cut.rows, MAX_ROWS) || !list(cut.series, 7) ||
    !list(cut.records, MAX_ROWS) || !list(cut.filters, 6)
  ) throw new Error("invalid business cut");
  for (const row of cut.rows) {
    if (
      !text(row.key, 200) || !text(row.label, 200) || !number(row.value) ||
      (row.parts !== undefined &&
        (!Array.isArray(row.parts) || row.parts.length !== cut.series.length ||
          !row.parts.every(number)))
    ) throw new Error("invalid business cut row");
  }
  for (const record of cut.records) {
    if (!text(record.title, 300) || !text(record.kind, 40)) {
      throw new Error("invalid business cut record");
    }
  }
  return cut;
}

/// Cómo nombra el modelo este corte para dibujarlo: se lee qué es.
export function cutName(cut: BusinessCut): string {
  const filters = cut.filters as readonly JsonObject[];
  return [
    cut.measure,
    cut.by,
    cut.split,
    cut.start,
    cut.end,
    cut.compare === "previous" || cut.compare === "year" ? `vs-${cut.compare}` : null,
    ...filters.map((filter) => slug(String(filter.label))),
  ].filter(Boolean).join("-").slice(0, 120);
}

function slug(text: string): string {
  return text.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase()
    .replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "").slice(0, 32);
}

/// Lo que lee el modelo: primero qué es y cuánto suma, después las filas. Sin
/// claves vacías: un mes por día son treinta filas.
export function cutForTheModel(cut: BusinessCut): JsonObject[] {
  const named = (value: JsonObject) =>
    Object.fromEntries(
      Object.entries(value).filter(([, one]) => one !== null && one !== undefined && one !== false),
    ) as JsonObject;
  const filters = cut.filters as readonly JsonObject[];
  const series = cut.series.map((one) => String(one.label));
  const head = named({
    cut: cutName(cut),
    what: `${cut.measureLabel} ${cut.byLabel}, ${cut.period}`,
    unit: cut.unit,
    total: cut.total,
    count: cut.count,
    previousTotal: cut.previousTotal,
    previousPeriod: cut.previousPeriod,
    restGroups: (cut.restGroups as number) > 0 ? cut.restGroups : null,
    restValue: cut.restValue !== 0 ? cut.restValue : null,
    filters: filters.map((one) => `${one.label}${one.found === false ? " (no aparece)" : ""}`)
      .join(", ") || null,
  });
  const rows = cut.rows.map((row) =>
    named({
      label: row.label,
      value: row.value,
      count: cut.unit === "count" || cut.by === "part" || cut.measure === "result"
        ? null
        : row.count,
      previous: row.previous,
      partial: row.partial,
      estimated: row.estimated,
      parts: Array.isArray(row.parts)
        ? Object.fromEntries(
          series.map((label, index) =>
            [label, (row.parts as readonly JsonValue[])[index]] as const
          ),
        ) as JsonObject
        : null,
    })
  );
  const records = cut.records.map((record) =>
    named({ label: record.title, detail: record.detail, at: record.at, value: record.value })
  );
  return [head, ...rows, ...records];
}

/// El sobre para el modelo, con el corte aparte.
export function cutResult(
  envelope: AgentToolResultEnvelope,
): { result: AgentToolResultEnvelope; cut: BusinessCut } {
  const cut = businessCut(envelope.items[0]);
  const found = cut.rows.length + cut.records.length;
  return {
    cut,
    result: Object.freeze({
      ...envelope,
      items: cutForTheModel(cut),
      resultCount: found,
      totalMatches: found,
      hasMore: (cut.restGroups as number) > 0,
    }),
  };
}

// ---------------------------------------------------------------------------
// Lo que otra lectura ya trajo
// ---------------------------------------------------------------------------

const MONTHS = [
  "enero",
  "febrero",
  "marzo",
  "abril",
  "mayo",
  "junio",
  "julio",
  "agosto",
  "septiembre",
  "octubre",
  "noviembre",
  "diciembre",
];

/// `dic`, o `dic 25` si hay que decir el año. «sept» es la única de cuatro.
function shortMonth(key: string, withYear: boolean): string {
  const name = MONTHS[Number(key.slice(5, 7)) - 1];
  return `${name.slice(0, name === "septiembre" ? 4 : 3)}${withYear ? ` ${key.slice(2, 4)}` : ""}`;
}

/// Unas fechas, como las dice `business_cut_period_internal`.
export function periodLabel(start: string, end: string, today: string): string {
  const month = start.slice(0, 7);
  const years = start.slice(0, 4) !== end.slice(0, 4);
  const closes = end === lastDayOf(end.slice(0, 7));
  if (start.endsWith("-01") && (closes || end === today)) {
    if (month !== end.slice(0, 7)) {
      return `${shortMonth(start, years)} – ${shortMonth(end, years)}`;
    }
    const year = start.slice(0, 4) === today.slice(0, 4) ? "" : ` ${start.slice(0, 4)}`;
    return `${MONTHS[Number(month.slice(5)) - 1]}${year}${closes ? "" : `, al ${dayOf(end)}`}`;
  }
  const day = (date: string) => `${dayOf(date)} ${shortMonth(date, years)}`;
  return start === end ? day(start) : `${day(start)} – ${day(end)}`;
}

const dayOf = (date: string) => Number(date.slice(8));

function lastDayOf(month: string): string {
  const [year, number] = month.split("-").map(Number);
  return `${month}-${String(new Date(Date.UTC(year, number, 0)).getUTCDate()).padStart(2, "0")}`;
}

/// `analyze_business_result` trae lo mismo que `cut_business` con el resultado:
/// queda como corte, para dibujarlo sin pedirlo otra vez y que cada barra se
/// abra. El primero es el de los meses; después, cada mes en sus partes.
export function resultCuts(items: readonly JsonObject[]): BusinessCut[] {
  const months = [...items].reverse();
  if (!months.length) return [];
  const today = String(months[months.length - 1].through);
  const common = {
    measure: "result",
    split: null,
    today,
    compare: "none",
    previousStart: null,
    previousEnd: null,
    previousPeriod: null,
    previousTotal: null,
    filters: [],
    series: [],
    restGroups: 0,
    restValue: 0,
    records: [],
    measureLabel: "Resultado",
    unit: "clp",
    recordUnit: "clp",
    views: [],
    measures: [],
    periods: [],
  };
  const start = `${months[0].month}-01`;
  const years = start.slice(0, 4) !== today.slice(0, 4);
  return [
    {
      ...common,
      by: "month",
      byLabel: "por mes",
      start,
      end: today,
      period: periodLabel(start, today, today),
      total: months.reduce((sum, month) => sum + (month.result as number), 0),
      count: months.length,
      next: [{ by: "part", label: "En partes" }],
      rows: months.map((month) => ({
        key: String(month.month),
        label: shortMonth(String(month.month), years),
        value: month.result,
        count: 1,
        opens: true,
        ...(month.partial === true ? { partial: true } : {}),
        ...(month.rentSource !== "booked" || month.wagesSource !== "booked"
          ? { estimated: true }
          : {}),
      })),
    },
    ...months.map((month) => {
      const first = `${month.month}-01`;
      const through = String(month.through);
      const guessed = (source: JsonValue | undefined) =>
        source === "estimated" ? { estimated: true } : {};
      const rows = [
        { key: "sales", label: "Vendido sin IVA", value: month.netSales as number },
        { key: "goods", label: "Mercadería", value: -(month.goodsCost as number) },
        {
          key: "wages",
          label: "Sueldos",
          value: -(month.wages as number),
          ...guessed(month.wagesSource),
        },
        {
          key: "rent",
          label: "Arriendo",
          value: -(month.rent as number),
          ...guessed(month.rentSource),
        },
        { key: "other", label: "Otros gastos", value: -(month.otherExpenses as number) },
      ].filter((row) => row.value !== 0 || row.key === "sales")
        .map((row) => ({ ...row, count: 1, opens: true }));
      return {
        ...common,
        by: "part",
        byLabel: "en partes",
        start: first,
        end: through,
        period: periodLabel(first, through, today),
        total: month.result,
        count: rows.length,
        next: [{ by: "detail", label: "Detalle" }],
        rows,
      };
    }),
  ].map(businessCut);
}

const timeCuts: ReadonlySet<string> = new Set(["day", "week", "month"]);

/// El mismo corte con sólo las filas [at], si eso tiene sentido: unas fechas
/// seguidas, o algunos grupos y el resto contado aparte.
export function narrowedCut(cut: BusinessCut, at: readonly number[]): BusinessCut | undefined {
  const wanted = [...at].sort((one, other) => one - other);
  if (wanted.length === cut.rows.length) return cut;
  const rows = wanted.map((index) => cut.rows[index]);
  const sum = (list: readonly JsonObject[], field: string) =>
    list.reduce((total, row) => total + ((row[field] as number) ?? 0), 0);
  if (!timeCuts.has(cut.by)) {
    if (cut.by === "weekday" || cut.by === "hour" || cut.measure === "result") return undefined;
    const left = cut.rows.filter((_, index) => !wanted.includes(index));
    return businessCut({
      ...cut,
      rows,
      restGroups: (cut.restGroups as number) + left.length,
      restValue: (cut.restValue as number) + sum(left, "value"),
    });
  }
  const first = wanted[0];
  const last = wanted[wanted.length - 1];
  if (last - first !== wanted.length - 1) return undefined;
  const opens = (key: string) => cut.by === "month" ? `${key}-01` : key;
  const closes = (key: string) => {
    if (cut.by === "month") return lastDayOf(key);
    const date = new Date(`${key}T00:00:00Z`);
    if (cut.by === "week") date.setUTCDate(date.getUTCDate() + 6);
    return date.toISOString().slice(0, 10);
  };
  const start = first === 0 ? cut.start : opens(String(rows[0].key));
  const end = last === cut.rows.length - 1 ? cut.end : closes(String(rows[rows.length - 1].key));
  return businessCut({
    ...cut,
    start,
    end,
    period: periodLabel(start, end, String(cut.today)),
    compare: "none",
    previousStart: null,
    previousEnd: null,
    previousPeriod: null,
    previousTotal: null,
    total: sum(rows, "value"),
    count: sum(rows, "count"),
    rows: rows.map(({ previous: _previous, ...row }) => row),
  });
}
