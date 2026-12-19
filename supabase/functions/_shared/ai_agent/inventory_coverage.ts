import { type AgentToolResultEnvelope, isJsonObject, type JsonObject } from "./contracts.ts";

const counters = [
  "inStock",
  "omittedInStock",
  "units",
  "sheet",
  "nameOnly",
  "unverified",
  "untracked",
] as const;
type Coverage = JsonObject & Record<typeof counters[number], number> & {
  mode: "text" | "family" | "tube";
  examples: string[];
};
const encoder = new TextEncoder();

function coverage(value: unknown): value is Coverage {
  return isJsonObject(value) && Object.keys(value).length === counters.length + 2 &&
    (value.mode === "text" || value.mode === "family" || value.mode === "tube") &&
    counters.every((key) => {
      const n = value[key];
      return typeof n === "number" && Number.isSafeInteger(n) && n >= 0;
    }) &&
    Array.isArray(value.examples) && value.examples.length <= 3 &&
    value.examples.every((name) =>
      typeof name === "string" && name.trim() !== "" && encoder.encode(name).length <= 160
    );
}

// tubeFitForModel ya validó los grupos. La proyección común debe decir lo
// mismo, incluso si no hay una sola coincidencia para mostrar.
function checkTube(c: Coverage, tube: JsonObject) {
  const { sheet, nameOnly, unverified } = tube;
  if (
    !isJsonObject(sheet) || !isJsonObject(nameOnly) || !isJsonObject(unverified) ||
    typeof tube.canRuleOut !== "boolean" ||
    c.sheet !== sheet.count || c.nameOnly !== nameOnly.count ||
    c.inStock !== Number(sheet.inStock) + Number(nameOnly.inStock) ||
    c.units !== Number(sheet.units) + Number(nameOnly.units) ||
    c.unverified !== unverified.inStock ||
    c.untracked !==
      Number(sheet.untracked) + Number(nameOnly.untracked) + Number(unverified.untracked)
  ) throw new Error("inconsistent tube coverage");
}

export function inventoryCoverageForModel(
  value: unknown,
  result: AgentToolResultEnvelope,
  args: JsonObject,
  tubeFit?: JsonObject,
): JsonObject {
  if (!coverage(value) || (value.mode === "tube") !== Boolean(tubeFit)) {
    throw new Error("invalid inventory coverage");
  }
  if (tubeFit) checkTube(value, tubeFit);

  // El sobre describe la página, incluso cuando top_n oculta hasMore.
  // Los totales vienen en la primera fila y excluyen los casos por confirmar.
  const { items } = result;
  const matched = Number(items[0]?.matchedCount ?? 0);
  const tracked = Number(items[0]?.trackedCount ?? 0);
  const available = items.filter((item) => item.tracksInventory && Number(item.stock) > 0);
  const units = available.reduce((n, item) => n + Number(item.stock), 0);
  const trackedHere = items.filter((item) => item.tracksInventory).length;
  const sheet = items.filter((item) => item.technicalMatch === "product_spec").length;
  const nameOnly = items.filter((item) => item.technicalMatch === "identity_fallback").length;
  if (
    value.examples.length > value.unverified ||
    value.sheet < sheet || value.nameOnly < nameOnly ||
    matched - value.sheet - value.nameOnly < items.length - sheet - nameOnly ||
    value.untracked < matched - tracked || matched - tracked < items.length - trackedHere ||
    value.inStock !== available.length + value.omittedInStock ||
    value.omittedInStock > tracked - trackedHere ||
    value.units < units + value.omittedInStock ||
    (value.omittedInStock === 0 && value.units !== units) ||
    // inventory_available_quantity_v1 descuenta reservas y nunca resta
    // faltantes de una referencia a las unidades disponibles de otra.
    (items[0]?.totalStock !== undefined && value.units !== items[0].totalStock) ||
    (args.availability === "out_of_stock" && value.inStock !== 0) ||
    ((args.availability === "in_stock" || args.availability === "low_stock") &&
      value.inStock !== matched)
  ) throw new Error("inconsistent inventory coverage");

  const filtered = args.availability !== "any" || Boolean(args.category) ||
    [args.technicalPredicates, args.operationalPredicates].some((p) =>
      Array.isArray(p) && p.length > 0
    );
  const canRuleOut = tubeFit
    ? tubeFit.canRuleOut
    : value.mode === "family" && !filtered && !value.inStock && !value.unverified &&
      !value.untracked;
  const scope = [
    "inStock cuenta todos los modelos disponibles y units suma sus unidades.",
    value.omittedInStock &&
    "omittedInStock cuenta los disponibles fuera de items. Si necesitas identificarlos, usa in_stock o consulta el detalle.",
    !tubeFit && value.nameOnly &&
    "sheet según ficha. nameOnly por nombre. Confirma el calce.",
    !tubeFit && value.unverified &&
    "unverified cuenta otros modelos con stock por confirmar. Consulta medidas alternativas por separado.",
    !tubeFit && value.untracked && "untracked tiene precio sin control de stock.",
    value.mode === "text" &&
    "Busca por familia y medida antes de afirmar que no hay más. Evita adivinar un modelo.",
    value.mode === "family" && filtered && !value.inStock &&
    "Para descartar existencias repite sin filtros.",
  ].filter(Boolean).join(" ");
  return { ...value, canRuleOut, scope };
}
