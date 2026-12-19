import type { AgentToolResultEnvelope, JsonObject } from "./contracts.ts";

// Los totales son anteriores al límite. Los productos sin evidencia suficiente
// nunca forman parte de items, de las tarjetas ni del valor del inventario.
type Counts = JsonObject & { count: number; inStock: number; units: number; untracked: number };
function record(value: unknown): value is JsonObject {
  return !!value && typeof value === "object" && !Array.isArray(value);
}
function count(value: unknown): value is number {
  return typeof value === "number" && Number.isSafeInteger(value) && value >= 0;
}
function group(value: unknown): value is Counts {
  return record(value) && Object.keys(value).length === 4 &&
    count(value.count) && count(value.inStock) && count(value.units) && count(value.untracked) &&
    value.inStock + value.untracked <= value.count && value.inStock <= value.units &&
    (value.units === 0) === (value.inStock === 0);
}

function measure(value: unknown): value is JsonObject {
  if (!record(value) || !Object.keys(value).length) return false;
  for (const [key, v] of Object.entries(value)) {
    if (key === "wheel") {
      if (typeof v !== "string" || !/^\d{2,3}(?:\.5|b|c)?$/.test(v)) return false;
    } else if (key === "valve") {
      if (v !== "presta" && v !== "schrader" && v !== "dunlop") return false;
    } else if (
      !["bsd", "lo", "hi", "stem"].includes(key) || typeof v !== "number" || !(v > 0 && v < 1000)
    ) return false;
  }
  return (value.lo === undefined && value.hi === undefined) ||
    (typeof value.lo === "number" && typeof value.hi === "number" && value.lo <= value.hi &&
      (value.bsd !== undefined || value.wheel !== undefined));
}

export function tubeFitForModel(
  value: unknown,
  result: AgentToolResultEnvelope,
  args: JsonObject,
): JsonObject {
  if (
    !record(value) || Object.keys(value).length !== 5 || !measure(value.requested) ||
    !group(value.sheet) || !group(value.nameOnly) || !group(value.unverified) ||
    !Array.isArray(value.examples) ||
    value.examples.length > Math.min(3, value.unverified.inStock) ||
    !value.examples.every((item) =>
      typeof item === "string" && new TextEncoder().encode(item).length <= 160
    )
  ) throw new Error("invalid tube evidence");
  const { sheet, nameOnly, unverified } = value;
  const first = result.items[0];
  if (
    sheet.count + nameOnly.count !== (first?.matchedCount ?? 0) ||
    sheet.count + nameOnly.count - sheet.untracked - nameOnly.untracked !==
      (first?.trackedCount ?? 0) ||
    result.items.some((item) => item.technicalMatch === "not_applicable")
  ) throw new Error("inconsistent tube totals");
  for (
    const [source, totals] of [["product_spec", sheet], ["identity_fallback", nameOnly]] as const
  ) {
    const page = result.items.filter((item) => item.technicalMatch === source);
    const available = page.filter((row) => row.tracksInventory && Number(row.stock) > 0);
    const units = available.reduce((sum, row) => sum + Number(row.stock), 0);
    const untracked = page.filter((row) => !row.tracksInventory).length;
    if (
      page.length > totals.count || available.length > totals.inStock || units > totals.units ||
      untracked > totals.untracked ||
      (page.length === totals.count &&
        (available.length !== totals.inStock || units !== totals.units ||
          untracked !== totals.untracked))
    ) throw new Error("inconsistent tube page");
  }
  // in_stock oculta los productos sin control de existencias. Un aro
  // ambiguo sin BSD tampoco permite descartar lo que hay en la bodega.
  const ambiguous = value.requested.wheel !== undefined && value.requested.bsd === undefined;
  const canRuleOut = args.availability === "any" && !ambiguous &&
    ![args.technicalPredicates, args.operationalPredicates].some((x) =>
      Array.isArray(x) && x.length
    ) &&
    [sheet, nameOnly, unverified].every((g) => g.inStock === 0 && g.untracked === 0);
  return {
    ...value,
    canRuleOut,
    scope:
      "Cámaras. Ficha y nombre revisados antes del límite. Medidas en mm, stem es largo de válvula. " +
      "inStock cuenta modelos disponibles y units sus unidades. sheet calza por ficha. " +
      "nameOnly depende del nombre, confirma en la caja. unverified queda fuera de items y de sus totales. " +
      "Separa estos grupos y distingue las válvulas. El calce sólo cubre lo pedido. " +
      (ambiguous ? "El aro no fija el diámetro. Confirma el BSD del neumático. " : "") +
      (args.availability !== "any"
        ? "Para descartar existencias revisa también availability=any. "
        : "") +
      (canRuleOut
        ? "Sin existencias para estos filtros."
        : "No digas que no hay. Informa el stock por grupo o lo que falta comprobar."),
  };
}
