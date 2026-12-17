import type { BusinessCut } from "./business_cut.ts";
import type { JsonObject } from "./contracts.ts";

/// Un corte inventado, para las pruebas.
export function cut(overrides: JsonObject = {}): BusinessCut {
  return {
    measure: "sold",
    by: "month",
    split: null,
    start: "2026-08-01",
    end: "2026-10-16",
    today: "2026-10-16",
    compare: "none",
    previousStart: null,
    previousEnd: null,
    previousPeriod: null,
    filters: [],
    total: 600000,
    previousTotal: null,
    count: 30,
    series: [],
    rows: [
      { key: "2026-08", label: "ago", value: 200000, count: 10, opens: true },
      { key: "2026-09", label: "sept", value: 300000, count: 15, opens: true },
      { key: "2026-10", label: "oct", value: 100000, count: 5, opens: true, partial: true },
    ],
    restGroups: 0,
    restValue: 0,
    records: [],
    next: [{ by: "category", label: "Categorías" }],
    measureLabel: "Vendido",
    byLabel: "por mes",
    period: "ago – oct",
    unit: "clp",
    recordUnit: "clp",
    views: [{ by: "week", label: "por semana" }],
    measures: [{ key: "sold", label: "Vendido" }],
    periods: [{ label: "Este mes", start: "2026-10-01", end: "2026-10-16" }],
    ...overrides,
  } as BusinessCut;
}
