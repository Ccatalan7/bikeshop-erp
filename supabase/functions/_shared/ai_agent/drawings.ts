import { type BusinessCut, businessCut, cutName, narrowedCut } from "./business_cut.ts";
import type { JsonObject, JsonValue } from "./contracts.ts";

/// Los dibujos de una respuesta (2026-12-16).
///
/// El dueño: «cada vez que le pregunté por un análisis financiero me mostraba
/// el mismo gráfico… que fuera un poco más independiente y tuviera las
/// herramientas para crear de acuerdo a la necesidad del momento» y «que las
/// barras son cliqueables y te muestran detalles». El modelo elige la forma, los
/// datos, cuántos van y dónde; la app los dibuja y deja abrir cada barra, mirar
/// lo mismo de otra forma y mover los supuestos de una cuenta.
///
/// Lo único fijo: una cifra dibujada salió del ERP o de una cuenta entre cifras
/// que salieron del ERP. Un corte (`cut_business`) se dibuja por su nombre y el
/// servidor pone sus cifras; lo que el modelo escribe se revisa una por una.

export const drawingKinds = [
  "barras",
  "lineas",
  "ranking",
  "cascada",
  "partes",
  "mapa",
  "meta",
] as const;
export type DrawingKind = (typeof drawingKinds)[number];

/// Lo que se puede dibujar y lo que se vio en el turno.
export interface DrawingEvidence {
  cut(name: string): BusinessCut | undefined;
  cuts(): Iterable<BusinessCut>;
  saw(value: number): boolean;
}

export type Drawn =
  | { readonly body: string }
  /// No se puede dibujar, y por qué: el modelo lo corrige una vez.
  | { readonly problem: string; readonly table?: string };

const MAX_TITLE = 90;
const MAX_NAME = 48;
const MAX_WRITTEN_ROWS = 24;

// ---------------------------------------------------------------------------
// Un dibujo
// ---------------------------------------------------------------------------

export function drawing(body: string, evidence: DrawingEvidence): Drawn {
  const written = parsedObject(body);
  if (!written) return { problem: "el bloque dibujo no es un JSON válido en una línea" };
  const { tipo, titulo } = written;
  if (!(drawingKinds as readonly unknown[]).includes(tipo)) {
    return { problem: `tipo tiene que ser uno de: ${drawingKinds.join(", ")}` };
  }
  if (!shortText(titulo, MAX_TITLE)) return { problem: `titulo: una frase de hasta ${MAX_TITLE}` };
  const kind = tipo as DrawingKind;
  const common = {
    tipo: kind,
    titulo: (titulo as string).trim(),
    ...(shortText(written.nota, 140) ? { nota: (written.nota as string).trim() } : {}),
  };
  if (kind === "meta") return goal(common, written, evidence);
  if (typeof written.corte !== "string") return writtenDrawing(common, written, evidence);

  const cut = evidence.cut(written.corte);
  if (!cut) return { problem: `no hay ningún corte «${written.corte}»: pídelo con cut_business` };
  const unfit = misfit(kind, cut);
  if (unfit) return { problem: unfit };
  return cutDrawing(common, written, cut);
}

function cutDrawing(common: JsonObject, written: JsonObject, cut: BusinessCut): Drawn {
  const series = chosenSeries(written.series, cut);
  if (series instanceof Error) return { problem: series.message };
  const rest = rowKey(written.destaca, cut);
  return {
    body: JSON.stringify({
      ...common,
      ...(series ? { series } : {}),
      ...(rest !== undefined ? { destaca: rest } : {}),
      ...(written.acumulado === true && common.tipo === "lineas" && timeCuts.has(cut.by)
        ? { acumulado: true }
        : {}),
      corte: { ...cut, nombre: cutName(cut) },
    }),
  };
}

const timeCuts: ReadonlySet<string> = new Set(["day", "week", "month"]);
const orderedCuts: ReadonlySet<string> = new Set(["day", "week", "month", "weekday", "hour"]);

/// Por qué esa forma no le queda a esos datos. Lo demás lo elige el modelo.
function misfit(kind: DrawingKind, cut: BusinessCut): string | undefined {
  if (cut.by === "record") return "los documentos van en una tabla, no en un dibujo";
  if (cut.rows.length < 2 && kind !== "cascada") {
    return "con un solo valor no hay dibujo: dilo en el texto";
  }
  if (kind === "cascada" && !(cut.measure === "result" && cut.by === "part")) {
    return "cascada es para un total que termina en otro: result cortado por part, o datos escritos";
  }
  if (kind === "mapa" && !(orderedCuts.has(cut.by) && cut.split && cut.series.length > 1)) {
    return "mapa necesita un corte con split, como hour con weekday";
  }
  if ((kind === "barras" || kind === "lineas") && !orderedCuts.has(cut.by)) {
    return `${kind} es para fechas u horas; para grupos usa ranking o partes`;
  }
  if (kind === "lineas" && !cut.split && cut.compare === "none") {
    return "lineas compara dos o más a la vez: usa split o compare, o dibújalo en barras";
  }
  // Un mes en partes resta todo menos lo vendido: la app dibuja en qué se fue.
  if (
    kind === "partes" && !isMonthInParts(cut) &&
    cut.rows.some((row) => (row.value as number) < 0)
  ) {
    return "partes no admite valores negativos";
  }
  return undefined;
}

function isMonthInParts(cut: BusinessCut): boolean {
  return cut.measure === "result" && cut.by === "part";
}

function chosenSeries(
  value: JsonValue | undefined,
  cut: BusinessCut,
): string[] | Error | undefined {
  if (value === undefined || value === null) return undefined;
  if (!Array.isArray(value) || !value.length) return new Error("series es una lista de nombres");
  const keys = value.map((name) =>
    cut.series.find((one) => same(String(one.label), String(name)))?.key as string | undefined
  );
  if (keys.some((key) => key === undefined)) {
    return new Error(
      `series: los nombres de este corte son ${cut.series.map((one) => one.label).join(", ")}`,
    );
  }
  return keys as string[];
}

function rowKey(value: JsonValue | undefined, cut: BusinessCut): string | undefined {
  if (typeof value !== "string") return undefined;
  return cut.rows.find((row) => same(String(row.label), value) || row.key === value)?.key as
    | string
    | undefined;
}

const plain = (text: string) =>
  text.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().trim();

function same(one: string, other: string): boolean {
  return plain(one) === plain(other);
}

// ---------------------------------------------------------------------------
// Cifras que escribió el modelo
// ---------------------------------------------------------------------------

const units: Readonly<Record<string, string>> = { "$": "clp", "%": "percent", h: "hours" };

function unitOf(value: JsonValue | undefined): string | undefined {
  if (value === undefined || value === null || value === "") return "count";
  return typeof value === "string"
    ? units[value.trim()] ?? (value.length <= 16 ? value.trim() : undefined)
    : undefined;
}

function writtenDrawing(
  common: JsonObject,
  written: JsonObject,
  evidence: DrawingEvidence,
): Drawn {
  const unit = unitOf(written.unidad);
  const rows = written.datos;
  if (!unit || !Array.isArray(rows) || rows.length < 2 || rows.length > MAX_WRITTEN_ROWS) {
    return {
      problem:
        `sin corte, un dibujo lleva unidad ("$", "%" o vacío) y datos: de 2 a ${MAX_WRITTEN_ROWS} {"nombre","valor"}`,
    };
  }
  if (common.tipo === "mapa") return { problem: "mapa sólo se dibuja con un corte" };
  const names = written.series;
  const several = Array.isArray(names);
  if (
    several &&
    (names.length < 2 || names.length > 3 || !names.every((one) => shortText(one, MAX_NAME)))
  ) return { problem: "series: dos o tres nombres, y en cada dato `valores` en ese orden" };
  const unseen: string[] = [];
  const clean: { label: string; values: number[] }[] = [];
  for (const row of rows) {
    const { nombre, valor, valores } = (row ?? {}) as JsonObject;
    if (!shortText(nombre, MAX_NAME)) return { problem: "cada dato lleva un nombre corto" };
    const list = several ? valores : [valor];
    if (!Array.isArray(list) || list.length !== (several ? (names as JsonValue[]).length : 1)) {
      return { problem: `«${nombre}» no trae sus valores` };
    }
    const values: number[] = [];
    for (const one of list) {
      const amount = figure(one as JsonValue, evidence, unseen);
      if (amount === undefined) return { problem: `no entiendo el valor de «${nombre}»` };
      values.push(amount);
    }
    clean.push({ label: (nombre as string).trim(), values });
  }
  if (!several) {
    const known = knownCut(
      common.tipo as DrawingKind,
      clean.map((row) => ({ label: row.label, value: row.values[0] })),
      unit,
      evidence,
    );
    if (known) return cutDrawing(common, written, known);
  }
  if (common.tipo === "partes" && clean.some((row) => row.values[0] < 0)) {
    return { problem: "partes no admite valores negativos" };
  }
  if (unseen.length) {
    return {
      problem: `estas cifras no salieron de ninguna herramienta: ${unseen.slice(0, 4).join(", ")}`,
      table: asTable(String(common.titulo), several ? names as string[] : [], clean, unit),
    };
  }
  return {
    body: JSON.stringify({
      ...common,
      corte: {
        unit,
        rows: clean.map((row, index) => ({
          key: String(index),
          label: row.label,
          value: round(row.values.reduce((sum, value) => sum + value, 0)),
          ...(several ? { parts: row.values } : {}),
        })),
        series: several
          ? (names as string[]).map((label, index) => ({ key: String(index), label }))
          : [],
      },
    }),
  };
}

/// Las mismas cifras de un corte que ya se leyó: se dibuja el corte, porque ése
/// se abre al tocarlo y lo escrito a mano no. La primera respuesta en vivo
/// (2026-12-16) copió los meses uno por uno y sus barras no llevaban a nada.
function knownCut(
  kind: DrawingKind,
  rows: readonly { label: string; value: number }[],
  unit: string,
  evidence: DrawingEvidence,
): BusinessCut | undefined {
  const close = (one: number, other: number) => Math.abs(one - other) < 1;
  for (const cut of evidence.cuts()) {
    if (cut.unit !== unit || cut.by === "record" || cut.split) continue;
    const parts = isMonthInParts(cut);
    if (parts && kind !== "partes" && kind !== "cascada") continue;
    // Al final de una cascada suele ir escrito lo que quedó: la app lo calcula.
    const steps = kind === "cascada" && close(rows[rows.length - 1].value, cut.total as number)
      ? rows.slice(0, -1)
      : rows;
    const found: number[] = [];
    for (const row of steps) {
      const at = cut.rows.findIndex((one, index) => {
        const value = parts && kind === "partes" ? -(one.value as number) : one.value as number;
        // $282.215 no se repite por casualidad; $50.000, sí.
        return !found.includes(index) && close(value, row.value) &&
          (Math.abs(value) >= 10000 && value % 1000 !== 0 || alike(String(one.label), row.label));
      });
      if (at < 0) break;
      found.push(at);
    }
    if (!found.length || found.length !== steps.length) continue;
    if (parts) {
      // Falta algo de lo que se gastó: no es ese mes entero, es otra cosa.
      const spent = cut.rows.filter((row) => (row.value as number) < 0).length;
      if (found.length === (kind === "partes" ? spent : cut.rows.length)) return cut;
      continue;
    }
    const narrowed = narrowedCut(cut, found);
    if (narrowed && !misfit(kind, narrowed)) return narrowed;
  }
  return undefined;
}

/// «Diciembre, al 16» y «dic»; «Transmisión» y «Repuestos de transmisión».
function alike(one: string, other: string): boolean {
  const [a, b] = [plain(one), plain(other)];
  if (Math.min(a.length, b.length) < 3) return a === b;
  return a.startsWith(b.slice(0, 3)) || a.includes(b) || b.includes(a);
}

function goal(common: JsonObject, written: JsonObject, evidence: DrawingEvidence): Drawn {
  const unit = unitOf(written.unidad);
  const unseen: string[] = [];
  const value = figure(written.valor, evidence, unseen);
  const target = figure(written.meta, evidence, unseen);
  if (
    !unit || value === undefined || target === undefined || target <= 0 ||
    !shortText(written.nombreValor, MAX_NAME) || !shortText(written.nombreMeta, MAX_NAME)
  ) {
    return { problem: "meta lleva unidad, valor, meta, nombreValor y nombreMeta" };
  }
  if (unseen.length) {
    return {
      problem: `estas cifras no salieron de ninguna herramienta: ${unseen.slice(0, 4).join(", ")}`,
    };
  }
  return {
    body: JSON.stringify({
      ...common,
      unidad: unit,
      valor: value,
      meta: target,
      nombreValor: (written.nombreValor as string).trim(),
      nombreMeta: (written.nombreMeta as string).trim(),
    }),
  };
}

/// Una cifra, o una cuenta entre cifras escrita como texto: «1155829-282215».
function figure(
  value: JsonValue | undefined,
  evidence: DrawingEvidence,
  unseen: string[],
): number | undefined {
  if (typeof value === "number") {
    if (!Number.isFinite(value)) return undefined;
    if (!evidence.saw(value)) unseen.push(String(value));
    return value;
  }
  if (typeof value !== "string" || value.length > 240) return undefined;
  const formula = parseFormula(value, [], evidence);
  if (!formula) return undefined;
  unseen.push(...formula.unseen);
  const result = formula.evaluate({});
  return Number.isFinite(result) ? round(result) : undefined;
}

function round(value: number): number {
  return Math.abs(value) >= 1000 ? Math.round(value) : Math.round(value * 100) / 100;
}

/// Una cifra sin respaldo en un gráfico se cree más que en una lista.
function asTable(
  title: string,
  names: readonly string[],
  rows: readonly { label: string; values: readonly number[] }[],
  unit: string,
): string {
  const cell = (text: string) => text.replaceAll("|", "/").trim();
  const amount = (value: number) =>
    `${unit === "clp" ? "$" : ""}${value.toLocaleString("es-CL")}${unit === "percent" ? " %" : ""}`;
  const heads = names.length ? names : ["Valor"];
  return [
    `| ${[title, ...heads].map(cell).join(" | ")} |`,
    `|${" --- |".repeat(heads.length + 1)}`,
    ...rows.map((row) => `| ${cell(row.label)} | ${row.values.map(amount).join(" | ")} |`),
  ].join("\n");
}

// ---------------------------------------------------------------------------
// «¿Y si…?»
// ---------------------------------------------------------------------------

/// Una cuenta con supuestos que la persona mueve. La app la recalcula sola.
export function simulator(body: string, evidence: DrawingEvidence): Drawn {
  const written = parsedObject(body);
  if (!written) return { problem: "el bloque simulador no es un JSON válido en una línea" };
  const { titulo, controles, resultados } = written;
  if (!shortText(titulo, MAX_TITLE)) return { problem: `titulo: una frase de hasta ${MAX_TITLE}` };
  if (!Array.isArray(controles) || controles.length < 1 || controles.length > 4) {
    return { problem: "controles: de uno a cuatro" };
  }
  if (!Array.isArray(resultados) || resultados.length < 1 || resultados.length > 4) {
    return { problem: "resultados: de uno a cuatro" };
  }
  const controls: JsonObject[] = [];
  for (const one of controles) {
    const { id, nombre, valor, min, max, paso, unidad } = (one ?? {}) as JsonObject;
    const unit = unitOf(unidad);
    const numbers = [valor, min, max, paso];
    if (
      typeof id !== "string" || !/^[a-z][a-z0-9_]{0,23}$/.test(id) || reserved.has(id) ||
      controls.some((known) => known.id === id) || !shortText(nombre, MAX_NAME) || !unit ||
      !numbers.every((number) => typeof number === "number" && Number.isFinite(number)) ||
      (min as number) >= (max as number) || (paso as number) <= 0 ||
      (valor as number) < (min as number) || (valor as number) > (max as number) ||
      ((max as number) - (min as number)) / (paso as number) > 400
    ) {
      return {
        problem:
          "cada control lleva id (minúsculas), nombre, unidad y valor, min, max, paso en números, con el valor entre min y max",
      };
    }
    controls.push(
      { id, nombre: (nombre as string).trim(), valor, min, max, paso, unidad: unit } as JsonObject,
    );
  }
  const ids = controls.map((control) => control.id as string);
  const start = Object.fromEntries(controls.map((one) => [one.id as string, one.valor as number]));
  const results: JsonObject[] = [];
  const unseen: string[] = [];
  for (const one of resultados) {
    const { nombre, formula, unidad, antes } = (one ?? {}) as JsonObject;
    const unit = unitOf(unidad);
    if (
      !shortText(nombre, MAX_NAME) || !unit || typeof formula !== "string" || formula.length > 600
    ) {
      return { problem: "cada resultado lleva nombre, unidad y formula" };
    }
    const parsed = parseFormula(formula, ids, evidence);
    if (!parsed || !Number.isFinite(parsed.evaluate(start))) {
      return {
        problem:
          `no entiendo la fórmula de «${nombre}»: usa los id de los controles, + - * / y paréntesis`,
      };
    }
    unseen.push(...parsed.unseen);
    const before = antes === undefined || antes === null
      ? undefined
      : figure(antes, evidence, unseen);
    if (antes !== undefined && antes !== null && before === undefined) {
      return { problem: `no entiendo \`antes\` de «${nombre}»` };
    }
    results.push({
      nombre: (nombre as string).trim(),
      formula: parsed.text,
      unidad: unit,
      ...(before === undefined ? {} : { antes: before }),
    });
  }
  if (unseen.length) {
    return {
      problem: `estas cifras no salieron de ninguna herramienta: ${unseen.slice(0, 4).join(", ")}`,
    };
  }
  return {
    body: JSON.stringify({
      titulo: (titulo as string).trim(),
      controles: controls,
      resultados: results,
    }),
  };
}

const reserved: ReadonlySet<string> = new Set(["min", "max"]);

interface Formula {
  /// Como la recibe la app: números sin puntos de miles y signos simples.
  readonly text: string;
  readonly unseen: readonly string[];
  evaluate(values: Readonly<Record<string, number>>): number;
}

type Node = (values: Readonly<Record<string, number>>) => number;

/// + − × ÷, paréntesis, min(…) y max(…). Nada más: no es código.
/// `AssistantFormula` en la app entiende exactamente lo mismo.
export function parseFormula(
  source: string,
  names: readonly string[],
  evidence: Pick<DrawingEvidence, "saw">,
): Formula | undefined {
  const tokens: string[] = [];
  const plain = source.replaceAll("−", "-").replaceAll("×", "*").replaceAll("÷", "/")
    .replaceAll("$", "").replace(/(\d[\d.]*|[a-z][a-z0-9_]*)\s*%/g, "($1/100)");
  const pattern = /\s*(?:(\d[\d.]*)|([a-z][a-z0-9_]*)|([-+*/(),]))/gy;
  let at = 0;
  const unseen: string[] = [];
  while (at < plain.trimEnd().length) {
    pattern.lastIndex = at;
    const match = pattern.exec(plain);
    if (!match) return undefined;
    at = pattern.lastIndex;
    if (match[1]) {
      const number = written(match[1], evidence);
      if (number === undefined) return undefined;
      // Un 100 o un 1,19 son parte de la cuenta; una cifra del negocio se lee.
      if (number > 100 && !evidence.saw(number)) unseen.push(match[1]);
      tokens.push(String(number));
    } else if (match[2]) {
      if (!names.includes(match[2]) && !reserved.has(match[2])) return undefined;
      tokens.push(match[2]);
    } else {
      tokens.push(match[3]);
    }
  }
  if (!tokens.length || tokens.length > 200) return undefined;
  let next = 0;
  const take = (token: string) => tokens[next] === token && ++next > 0;

  const expression = (): Node | undefined => {
    let left = term();
    while (left && (tokens[next] === "+" || tokens[next] === "-")) {
      const plus = tokens[next++] === "+";
      const one: Node = left;
      const other = term();
      if (!other) return undefined;
      left = plus ? (v) => one(v) + other(v) : (v) => one(v) - other(v);
    }
    return left;
  };
  const term = (): Node | undefined => {
    let left = factor();
    while (left && (tokens[next] === "*" || tokens[next] === "/")) {
      const times = tokens[next++] === "*";
      const one: Node = left;
      const other = factor();
      if (!other) return undefined;
      left = times ? (v) => one(v) * other(v) : (v) => one(v) / other(v);
    }
    return left;
  };
  const factor = (): Node | undefined => {
    const token = tokens[next];
    if (token === undefined) return undefined;
    if (take("-")) {
      const one = factor();
      return one && ((v) => -one(v));
    }
    if (take("(")) {
      const one = expression();
      return one && take(")") ? one : undefined;
    }
    if (/^\d/.test(token)) {
      next++;
      const number = Number(token);
      return () => number;
    }
    if (reserved.has(token)) {
      next++;
      if (!take("(")) return undefined;
      const all: Node[] = [];
      do {
        const one = expression();
        if (!one) return undefined;
        all.push(one);
      } while (take(","));
      if (!take(")")) return undefined;
      const pick = token === "min" ? Math.min : Math.max;
      return (v) => pick(...all.map((one) => one(v)));
    }
    if (names.includes(token)) {
      next++;
      return (v) => v[token];
    }
    return undefined;
  };
  const tree = expression();
  if (!tree || next !== tokens.length) return undefined;
  return { text: tokens.join(""), unseen, evaluate: tree };
}

/// «125.400» son ciento veinticinco mil; «1.19», uno coma diecinueve.
function written(text: string, evidence: Pick<DrawingEvidence, "saw">): number | undefined {
  const thousands = /^\d{1,3}(?:\.\d{3})+$/.test(text)
    ? Number(text.replaceAll(".", ""))
    : undefined;
  const plain = Number(text);
  if (
    thousands !== undefined &&
    (evidence.saw(thousands) || !Number.isFinite(plain) || !evidence.saw(plain))
  ) {
    return thousands;
  }
  return Number.isFinite(plain) ? plain : undefined;
}

// ---------------------------------------------------------------------------
// Lo ya dibujado, para seguir conversando
// ---------------------------------------------------------------------------

/// Los cortes que ya se dibujaron en la conversación.
export function drawnCut(body: string): { name: string; cut: BusinessCut } | undefined {
  const cut = parsedObject(body)?.corte as JsonObject | undefined;
  if (!cut || typeof cut.nombre !== "string") return undefined;
  try {
    return { name: cut.nombre, cut: businessCut(cut) };
  } catch {
    return undefined;
  }
}

/// Lo que el modelo vuelve a leer de un dibujo suyo: sin las cifras que puso el
/// servidor.
export function drawingAsWritten(body: string): string {
  const drawn = parsedObject(body);
  if (!drawn) return body;
  const cut = drawn.corte as JsonObject | undefined;
  if (!cut) return body;
  if (typeof cut.nombre === "string") return JSON.stringify({ ...drawn, corte: cut.nombre });
  const rows = (cut.rows ?? []) as readonly JsonObject[];
  const { corte: _cut, ...rest } = drawn;
  return JSON.stringify({
    ...rest,
    datos: rows.map((row) => ({ nombre: row.label, valor: row.value })),
  });
}

function parsedObject(body: string): JsonObject | undefined {
  try {
    const value = JSON.parse(body);
    return value && typeof value === "object" && !Array.isArray(value)
      ? value as JsonObject
      : undefined;
  } catch {
    return undefined;
  }
}

function shortText(value: unknown, max: number): boolean {
  return typeof value === "string" && value.trim() !== "" && value.length <= max;
}
