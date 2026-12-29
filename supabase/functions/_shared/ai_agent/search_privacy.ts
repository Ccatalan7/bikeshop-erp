import type { BusinessCut } from "./business_cut.ts";
import type { JsonObject } from "./contracts.ts";
import type { DataQueryCheck } from "./data_query.ts";
import { isSafePublicResearchTask, publicSearchCorrection } from "./public_research.ts";

const personSource =
  /(?:^|_)(?:customers?|clients?|employees?|workers?|people|persons?|staff|technicians?|profiles?|users?|clientes?|trabajadores?)(?:_|$)/;
const personField =
  /(?:^|_)(?:(?:customer|client|employee|worker|person|technician|mechanic|assignee|sales_rep|contact|user|cliente|tecnico|mecanico|trabajador)(?:_(?:full_|display_)?name)?|first_name|last_name|full_name|nombre_cliente|nombre_trabajador)$/;
const financialField =
  /(?:^|_)(?:costs?|costos?|purchase_price|balances?|saldos?|margins?|margen(?:es)?|profit|utility|utilidad|receivables?|outstanding_amount|order_net|landed_spend|landed_subtotal|allocated_freight|wages|rent|other_expenses|card_deposits_pending|owed_by_bikes)(?:_|$)/;
const personalDimension = (key: unknown) => key === "customer" || key === "person";

function fold(value: string): string {
  return value.normalize("NFKD").replace(/\p{M}/gu, "").toLowerCase();
}

function words(value: string): string[] {
  return fold(value).match(/[\p{L}\d]+/gu) ?? [];
}

function field(key: string): string {
  return fold(key.replace(/([a-z])([A-Z])/g, "$1_$2")).replace(/\W+/g, "_");
}

// Acepta cifras sin formato, miles chilenos o decimales. No busca fragmentos
// dentro de códigos alfanuméricos ni convierte «29 x 2.1» en un solo importe.
function* numbers(text: string): Generator<{ value: number; marked: boolean }> {
  for (
    const match of text.matchAll(
      /(?:^|[^\p{L}\d])(\$\s*|clp\s*)?(\d{1,3}(?:[., ]\d{3})+(?:[.,]\d+)?|\d+(?:[.,]\d+)?)(?![\p{L}\d])(\s*%)?/giu,
    )
  ) {
    const digits = match[2].replaceAll(" ", "");
    const marked = Boolean(match[1] || match[3]);
    if (!marked && /[\p{L}\d]-$/u.test(text.slice(0, match.index + 1))) continue;
    if (/^\d+[.,]\d+$/.test(digits)) yield { value: Number(digits.replace(",", ".")), marked };
    yield {
      value: Number(digits.replace(/[.,](?=\d{3}(?:[.,]|$))/g, "").replace(",", ".")),
      marked,
    };
  }
}

/// Sólo vive en memoria durante una corrida. Se coteja el texto exacto que
/// saldrá a una tienda o al buscador. Los motivos nunca repiten los valores.
export class SearchPrivacy {
  readonly #people = new Set<string>();
  readonly #amounts = new Set<number>();

  rejection(raw: string, destination: "web" | "supplier"): string | undefined {
    if (!isSafePublicResearchTask(raw, destination)) {
      return publicSearchCorrection(raw);
    }
    const text = fold(raw);
    const tokens = words(text);
    if (
      tokens.some((word, i) =>
        this.#people.has(word) || this.#people.has(word + " " + tokens[i + 1])
      )
    ) {
      return "Quita el nombre del cliente o trabajador. Usa sólo la referencia pública.";
    }
    if (
      /\b(?:costos?|saldos?|margen(?:es)?|balances?|margins?|costs?)\b(?:\s+(?:de|del|es|interno|neto|bruto|clp|compra|nuestro|taller))*\s*[:=$+-]*\s*\d/
        .test(text)
    ) {
      return "Quita los costos, saldos y márgenes internos de la búsqueda.";
    }
    for (const { value, marked } of numbers(text)) {
      // Un número corto sin unidad monetaria ni % suele ser una medida.
      if ((marked || value >= 100 || !Number.isInteger(value)) && this.#amounts.has(value)) {
        return "Quita los costos, saldos y márgenes internos de la búsqueda.";
      }
    }
  }

  #person(value: unknown) {
    if (typeof value !== "string") return;
    const tokens = words(value).filter((word) => /^\p{L}+$/u.test(word));
    for (const [i, word] of tokens.entries()) {
      if (
        word.length >= 2 &&
        !["de", "la", "el", "del", "las", "los", "una", "con", "para", "por", "un", "cliente"]
          .includes(word)
      ) this.#people.add(word);
      if (i) this.#people.add(tokens[i - 1] + " " + word);
    }
  }

  #amount(value: unknown, ratio = false) {
    if (Array.isArray(value)) {
      for (const item of value) this.#amount(item, ratio);
    } else if (typeof value === "number" && Number.isFinite(value)) {
      this.#amounts.add(Math.abs(value));
      if (ratio && Math.abs(value) <= 1) {
        for (const digits of [0, 1, 2]) {
          this.#amounts.add(Number((Math.abs(value) * 100).toFixed(digits)));
        }
      }
    } else if (typeof value === "string") {
      for (const n of numbers(value)) this.#amount(n.value, ratio);
    }
  }

  rememberQuery(rows: readonly JsonObject[], query: Extract<DataQueryCheck, { ok: true }>) {
    const sources = [...query.relations, ...query.calculations];
    const hasPeople = sources.some((s) => personSource.test(s));
    for (const row of rows) {
      for (const [key, value] of Object.entries(row)) {
        const origins = query.origins.get(key) ?? [];
        this.#read(key, value, !origins.length && hasPeople);
        for (const origin of origins) {
          const [table, column] = origin.split(".");
          this.#read(column ?? table, value, column ? personSource.test(table) : hasPeople);
        }
      }
    }
  }

  #read(key: string, value: unknown, personal: boolean) {
    const name = field(key);
    if (Array.isArray(value)) {
      for (const item of value) this.#read(key, item, personal);
    } else if (value && typeof value === "object") {
      for (const [k, v] of Object.entries(value)) {
        this.#read(k, v, personSource.test(name) || personField.test(name));
      }
    } else if (
      personField.test(name) || (personal && /^(?:name|display_name|nombre)$/.test(name))
    ) {
      this.#person(value);
    } else if (financialField.test(name)) {
      this.#amount(value, /margin|margen/.test(name));
    }
  }

  remember(tool: string, items: readonly JsonObject[]) {
    if (tool === "research_public_web" || tool === "explore_data") return;
    for (const item of items) {
      for (const [key, value] of Object.entries(item)) {
        this.#read(key, value, personSource.test(tool));
        if (tool === "check_available_funds") {
          if (Array.isArray(value)) {
            // «fecha|pago|monto» y «mes|entró|se compró|por ciento».
            for (const part of value) this.#amount(String(part).split("|").slice(1, 3));
          } else if (typeof value === "number") this.#amount(value);
        }
      }
      if (tool === "analyze_business_result") this.#amount(item.result);
      if (typeof item.topCustomers === "string") this.#person(item.topCustomers);
      if (tool === "list_today" && typeof item.what === "string") {
        // agent_today_line_internal separa la bicicleta y el folio con « · ».
        // Sólo la primera palabra del cliente va en la acción o tras «Falta…».
        const [action, next] = item.what.split(" · ");
        const who = action.match(
          /(?:la de|presupuesto (?:a|de)|Responderle a|aceptó|Viene|Registrar que|sin cerrar de|pedido web de|precio a) (\S+)$|^(\S+) (?:retira|trae|no ha retirado|no contesta) |^Registrar que (\S+) aprobó$/,
        );
        if (who) this.#person(who[1] ?? who[2] ?? who[3]);
        if (action.startsWith("Falta ") && next && !next.includes(" ")) this.#person(next);
        for (const amount of item.what.matchAll(/\$[\d.]+/g)) this.#amount(amount[0]);
      }
    }
  }

  rememberCut(cut: BusinessCut) {
    if (personalDimension(cut.by)) { for (const row of cut.rows) this.#person(row.label); }
    if (personalDimension(cut.split)) { for (const row of cut.series) this.#person(row.label); }
    for (const filter of cut.filters as readonly JsonObject[]) {
      if (personalDimension(filter.by)) this.#person(filter.label);
    }
    for (const record of cut.records) {
      if (record.kind === "shift") this.#person(record.title);
      if (record.kind === "sales_invoice" || record.kind === "workshop_job") {
        this.#person(String(record.detail ?? "").split(" · ")[0]);
      }
    }
    if (["margin", "goods", "wages", "result", "spent", "bought"].includes(cut.measure)) {
      this.#amount([cut.total, cut.previousTotal, cut.restValue]);
      for (const row of [...cut.rows, ...cut.series, ...cut.records]) {
        this.#amount([row.value, row.previous, row.parts]);
      }
    }
  }
}
