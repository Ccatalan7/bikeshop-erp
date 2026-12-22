/// La lista de modelos de Claude y lo que cuestan.
///
/// La API de modelos no dice precios, y un modelo sin precio no se puede usar: el
/// ERP no sabría cuánto gasta. Los que trae `claude_pricing.ts` mandan; el de un
/// modelo que salió después se lee en la página oficial, que se publica también
/// en texto. Ahí no se adivina: la fila tiene que llamarse igual que el modelo y
/// sus cinco tarifas tienen que calzar entre sí. Si no, queda sin precio y el
/// ERP avisa en vez de cambiar.

import { type ClaudePriceJson, knownClaudePrice } from "../_shared/claude_pricing.ts";
import { claudeCallError } from "../_shared/claude_stop.ts";

export const PRICING_PAGE = "https://platform.claude.com/docs/en/about-claude/pricing.md";
const COLUMNS = [
  "model",
  "base input tokens",
  "5m cache writes",
  "1h cache writes",
  "cache hits and refreshes",
  "output tokens",
];

export interface ListedModel {
  id: string;
  display_name: string;
  line: string;
  lifecycle: string;
  created_at: string;
  retires_at: string | null;
}

type Rpc = (
  fn: string,
  args: Record<string, unknown>,
) => PromiseLike<{ data: unknown; error: unknown }>;

export interface CatalogDependencies {
  rpc: Rpc;
  /// Lo que contesta `GET /v1/models`, tal cual.
  listModels(): Promise<Record<string, unknown>[]>;
  fetchPage(url: string): Promise<string>;
}

export interface CatalogOutcome {
  state: "ignored" | "done" | "failed";
  code?: string;
  models?: number;
  unpriced?: number;
  opened?: number;
}

/// Un modelo de la lista, o null si le falta algo de lo que se usa. La familia
/// (`line`) viene de la API: no se deduce del nombre.
export function listedModel(raw: Record<string, unknown>): ListedModel | null {
  const text = (key: string) => typeof raw[key] === "string" ? raw[key] as string : null;
  const id = text("id");
  const line = text("line");
  const lifecycle = text("lifecycle");
  const created = text("created_at");
  if (!id || !line || !lifecycle || !created || !Number.isFinite(Date.parse(created))) return null;
  return {
    id,
    display_name: text("display_name") ?? id,
    line,
    lifecycle,
    created_at: created,
    retires_at: text("retires_at"),
  };
}

/// Los precios de la tabla «Model pricing» de la página, por nombre de modelo.
export function pricesFromPage(page: string): Map<string, ClaudePriceJson> {
  const prices = new Map<string, ClaudePriceJson>();
  const lines = page.split("\n").map((line) => line.trim());
  const header = lines.findIndex((line) =>
    line.startsWith("|") &&
    JSON.stringify(cells(line).map((cell) => cell.toLowerCase())) === JSON.stringify(COLUMNS)
  );
  if (header < 0) return prices;
  const long = new Map<string, { aboveTokens: number; price: ClaudePriceJson }>();
  for (const line of lines.slice(header + 2)) {
    if (!line.startsWith("|")) break;
    const row = cells(line);
    if (row.length !== COLUMNS.length) continue;
    const price = consistentPrice(row.slice(1).map(microusd));
    if (!price) continue;
    const tier = /^(.*?)\s*\(for prompts (up to|over) ([\d,]+) tokens\)$/.exec(row[0]);
    if (tier && tier[2] === "over") {
      long.set(tier[1], { aboveTokens: Number(tier[3].replaceAll(",", "")), price });
    } else {
      prices.set(tier ? tier[1] : row[0], price);
    }
  }
  for (const [name, longPrompt] of long) {
    const base = prices.get(name);
    if (base) prices.set(name, { ...base, longPrompt });
  }
  return prices;
}

function cells(line: string): string[] {
  return line.replace(/^\||\|$/g, "").split("|").map((cell) =>
    cell.replace(/<sup>.*?<\/sup>/g, "")
      // «([retirado](https://…))»: una nota pegada al nombre no es el nombre.
      .replace(/\s*\(\[[^\]]*\]\([^)]*\)\)/g, "")
      .replace(/\*/g, "")
      .trim()
  );
}

function microusd(cell: string): number {
  const found = /^\$(\d+(?:\.\d+)?)\s*\/\s*MTok$/.exec(cell);
  return found ? Math.round(Number(found[1]) * 1_000_000) : NaN;
}

/// Escribir al caché cuesta 1,25× y 2× la entrada, leerlo a lo más un décimo, y
/// la salida más que la entrada. Si algo no calza se leyó otra cosa.
function consistentPrice(
  [input, cacheWrite5m, cacheWrite1h, cacheRead, output]: number[],
): ClaudePriceJson | null {
  const all = [input, cacheWrite5m, cacheWrite1h, cacheRead, output];
  return all.every((value) => Number.isSafeInteger(value) && value > 0) &&
      cacheWrite5m === Math.round(input * 1.25) && cacheWrite1h === input * 2 &&
      cacheRead <= input / 10 && output > input
    ? { input, cacheWrite5m, cacheWrite1h, cacheRead, output }
    : null;
}

export async function runCatalog(
  deps: CatalogDependencies,
  token: string,
): Promise<CatalogOutcome> {
  const redeemed = await deps.rpc("redeem_claude_catalog", { p_token: token });
  const lines = (redeemed.data as { lines?: unknown } | null)?.lines;
  if (redeemed.error || !Array.isArray(lines)) return { state: "ignored" };

  let listed: ListedModel[];
  try {
    listed = (await deps.listModels()).map(listedModel)
      .filter((model): model is ListedModel => model !== null && lines.includes(model.line));
  } catch (error) {
    const code = claudeCallError(error);
    await deps.rpc("finish_claude_catalog", { p_models: null, p_error_code: code });
    return { state: "failed", code };
  }

  // La página sólo hace falta si salió uno que el código no trae.
  let page = new Map<string, ClaudePriceJson>();
  if (listed.some((model) => model.lifecycle === "active" && !knownClaudePrice(model.id))) {
    try {
      page = pricesFromPage(await deps.fetchPage(PRICING_PAGE));
    } catch (_) {
      // Sin la página, el modelo nuevo queda sin precio hasta la noche siguiente.
    }
  }
  let unpriced = 0;
  const models = listed.map((model) => {
    const known = knownClaudePrice(model.id);
    const price = known ?? page.get(model.display_name) ?? null;
    if (!price && model.lifecycle === "active") unpriced += 1;
    return {
      ...model,
      ...(price ? { price, price_source: known ? "codigo" : "pagina" } : {}),
    };
  });
  const finished = await deps.rpc("finish_claude_catalog", { p_models: models });
  const body = finished.data as { ok?: unknown; opened?: unknown } | null;
  return {
    state: !finished.error && body?.ok === true ? "done" : "failed",
    models: models.length,
    unpriced,
    opened: typeof body?.opened === "number" ? body.opened : undefined,
  };
}
