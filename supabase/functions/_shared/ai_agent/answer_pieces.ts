import type { AgentToolResultEnvelope, JsonObject } from "./contracts.ts";

/// Las piezas que la app sabe dibujar dentro de una respuesta (2026-12-16).
///
/// El dueño: «en el reactivo… te debería responder con CTAs también… puede
/// presentar gráficos interactivos». Una pieza es un bloque cercado dentro del
/// texto. La app dice cuáles conoce con `x-vinabike-ai-pieces`; a una app que no
/// las conoce no se le manda ninguna.
///
/// - `opciones`: de una a cuatro cosas cortas para tocar en vez de escribir.
/// - `grafico`: el modelo nombra la serie que trajo una herramienta y el
///   servidor pone las cifras. Si escribe las suyas, cada una tiene que haber
///   salido de una herramienta de este turno; si no, quedan en una tabla: una
///   cifra inventada en un gráfico se cree más que en una lista.
/// - `mensaje`: lo que el cliente va a leer. El servidor le pone de quién es el
///   chat; la app lo deja escrito ahí y lo manda una persona.
/// - `pedido` y `hoy`: las pone el servidor. No llevan datos: la app los lee en
///   vivo y los dibuja con los mismos botones de su pantalla.
export const answerPieces = ["opciones", "grafico", "mensaje", "pedido", "hoy"] as const;
export type AnswerPiece = (typeof answerPieces)[number];

export function parsePiecesHeader(value: string | null): ReadonlySet<AnswerPiece> {
  if (!value || value.length > 200) return new Set();
  const known = new Set<string>(answerPieces);
  return new Set(
    value.split(",").map((piece) => piece.trim())
      .filter((piece): piece is AnswerPiece => known.has(piece)),
  );
}

/// Lo que se le dice al modelo: sólo de lo que esa app sabe dibujar.
export function answerPiecesRule(pieces: ReadonlySet<AnswerPiece>): string {
  let rule = "";
  if (pieces.has("opciones")) {
    rule += " OPCIONES: la app convierte en botones un bloque final ```opciones con una a" +
      " cuatro líneas de a lo más cinco palabras. Ponlo siempre que preguntes algo con" +
      " respuestas cerradas (cada línea es una respuesta) y cuando haya un paso siguiente que" +
      " tú puedas dar ahora mismo; escríbelas como las diría quien te habla («Comparar con" +
      " noviembre», «Avisarle al cliente»). Reemplazan a la pregunta con que ofrecías seguir:" +
      " no la escribas además en prosa. Si no hay nada útil que ofrecer, no lo pongas." +
      " PROPUESTAS: cuando dejas algo por confirmar (una tarea, una línea, un diagnóstico), la" +
      " app muestra qué va a quedar, cuánto vale y sus botones: no lo describas ni expliques" +
      " cómo confirmarlo. Una frase con lo que falte decidir, si falta algo.";
  }
  if (pieces.has("grafico")) {
    rule += " GRÁFICO: cuando pregunten cómo va o cómo cambió algo y una herramienta haya" +
      " traído `chart`, pon un bloque ```grafico que lleve sólo ese nombre y la app lo dibuja;" +
      " para comparar dos períodos, los dos nombres, uno por línea (sirve también el de un" +
      " gráfico que ya dibujaste en esta conversación). Para comparar otra cosa" +
      " escribe adentro un JSON en una sola línea:" +
      ' {"titulo":"…","tipo":"barras","unidad":"$","etiquetas":["…"],"series":[{"nombre":"…",' +
      '"valores":[1,2]}]}, con las cifras exactas que leíste y de 2 a 12 etiquetas cortas. A lo' +
      " más uno por respuesta y nunca para una sola cifra; lo que el gráfico ya muestra no lo" +
      " repitas en prosa ni en una tabla.";
  }
  if (pieces.has("mensaje")) {
    rule += " MENSAJE: cuando pidan escribirle a un cliente y prepare_customer_contact traiga" +
      " windowOpen=true, escribe el mensaje en un bloque ```mensaje con sólo lo que va a leer el" +
      " cliente: la app lo deja listo para revisarlo y enviarlo. De usted, cercano y breve, sin" +
      " órdenes, sin promesas ni fechas que no leíste, y sin nombrar trabajadores ni" +
      " proveedores. Afuera del bloque, una frase o nada.";
  }
  if (pieces.has("hoy")) {
    rule += " Con list_today la app muestra debajo de tu respuesta la lista del día con sus" +
      " botones: no la copies, di en una o dos frases qué va primero y por qué.";
  }
  if (pieces.has("pedido")) {
    rule += " Con list_stock_needs y scope=to_order la app muestra debajo el pedido por" +
      " proveedor, con sus cantidades y botones: no lo copies, di cuánto es y qué es lo más" +
      " urgente.";
  }
  return rule;
}

interface ChartSeries {
  readonly name: string;
  readonly what: string;
  readonly unit: string;
  /// El del primer punto: distingue un diciembre del anterior.
  readonly year: number;
  readonly labels: readonly string[];
  readonly values: readonly number[];
}

/// Lo que se junta durante el turno para poder dibujar al final.
export class AnswerPieceEvidence {
  readonly #series = new Map<string, ChartSeries>();
  readonly #numbers = new Set<number>();
  #contacts: readonly { readonly name: string; readonly conversationId: string }[] = [];
  #order = false;
  #today = false;

  record(
    toolName: string,
    result: AgentToolResultEnvelope,
    args: JsonObject,
    outputText: string,
  ): void {
    for (const number of numbersIn(outputText)) this.#numbers.add(number);
    if (result.status !== "success" && result.status !== "partial") return;
    if (toolName === "analyze_sales_period") {
      const series = salesSeries(result.items[0]);
      if (series) this.#series.set(series.name, series);
    }
    if (toolName === "list_stock_needs" && args.scope === "to_order" && args.query === null) {
      this.#order = true;
    }
    if (toolName === "list_today") this.#today = true;
    if (toolName === "prepare_customer_contact") {
      this.#contacts = result.items.flatMap((item) =>
        item.windowOpen === true && typeof item.customerName === "string" &&
          /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(String(item.conversationId))
          ? [{ name: item.customerName, conversationId: String(item.conversationId) }]
          : []
      );
    }
  }

  /// Las series que ya se dibujaron en la conversación. «Compáralo con el año
  /// pasado» lee sólo la otra: ésta viene con las cifras que puso el servidor.
  remember(answer: string): void {
    if (!answer.includes("```")) return;
    for (const block of splitPieces(answer).blocks) {
      if (block.piece !== "grafico") continue;
      for (const series of drawnSeries(parsedObject(block.body))) {
        this.#series.set(series.name, series);
      }
    }
  }

  /// A quién va el mensaje: sólo cuando no hay dos posibles.
  get contact(): { readonly name: string; readonly conversationId: string } | undefined {
    return this.#contacts.length === 1 ? this.#contacts[0] : undefined;
  }

  get shows(): { readonly order: boolean; readonly today: boolean } {
    return { order: this.#order, today: this.#today };
  }

  series(name: string): ChartSeries | undefined {
    const exact = this.#series.get(name);
    if (exact) return exact;
    // «ventas» a secas sólo es claro cuando hay una.
    const alike = [...this.#series.values()].filter((one) => one.name.startsWith(`${name}-`));
    return alike.length === 1 ? alike[0] : undefined;
  }

  saw(value: number): boolean {
    return this.#numbers.has(value);
  }
}

/// Cierra la respuesta: pone las cifras del gráfico, agrega lo que la app
/// dibuja en vivo y deja las opciones al final. Lo que esa app no sabe dibujar
/// no sale.
export function finishAnswerPieces(
  text: string,
  pieces: ReadonlySet<AnswerPiece>,
  evidence: AnswerPieceEvidence,
): string {
  const { prose, blocks } = splitPieces(text);
  const parts = [prose];
  const chart = blocks.find((block) => block.piece === "grafico");
  if (chart && pieces.has("grafico")) parts.push(chartPart(chart.body, evidence));
  const message = blocks.filter((block) => block.piece === "mensaje").at(-1);
  if (message) parts.push(messagePart(message.body, pieces, evidence));
  if (pieces.has("hoy") && evidence.shows.today) parts.push(fenced("hoy"));
  if (pieces.has("pedido") && evidence.shows.order) parts.push(fenced("pedido"));
  const options = blocks.filter((block) => block.piece === "opciones").at(-1);
  if (options && pieces.has("opciones")) {
    const labels = optionLabels(options.body);
    if (labels.length) parts.push(fenced("opciones", labels.join("\n")));
  }
  return parts.filter((part) => part.trim()).join("\n\n");
}

/// Lo que el modelo vuelve a leer de sus respuestas: tal como él lo escribió,
/// sin las cifras que puso el servidor ni las piezas que no son suyas.
export function withoutPieceData(text: string): string {
  if (!text.includes("```")) return text;
  const { prose, blocks } = splitPieces(text);
  const own = blocks.flatMap((block) => {
    if (block.piece === "opciones") return [fenced("opciones", block.body)];
    if (block.piece === "mensaje") {
      return [fenced("mensaje", String(parsedObject(block.body)?.texto ?? block.body))];
    }
    if (block.piece !== "grafico") return [];
    const source = parsedObject(block.body)?.fuente;
    return [fenced("grafico", Array.isArray(source) ? source.join("\n") : block.body)];
  });
  return [prose, ...own].filter((part) => part.trim()).join("\n\n");
}

const FENCE = /^[ \t]*```[ \t]*(opciones|grafico|gráfico|mensaje|pedido|hoy)[ \t]*$/i;

function splitPieces(
  text: string,
): { prose: string; blocks: { piece: AnswerPiece; body: string }[] } {
  const prose: string[] = [];
  const blocks: { piece: AnswerPiece; body: string }[] = [];
  let open: { piece: AnswerPiece; lines: string[] } | undefined;
  for (const line of text.replaceAll("\r\n", "\n").split("\n")) {
    if (open) {
      if (/^[ \t]*```[ \t]*$/.test(line)) {
        blocks.push({ piece: open.piece, body: open.lines.join("\n").trim() });
        open = undefined;
      } else {
        open.lines.push(line);
      }
      continue;
    }
    const fence = FENCE.exec(line);
    if (fence) {
      open = { piece: fence[1].toLowerCase().replace("á", "a") as AnswerPiece, lines: [] };
    } else {
      prose.push(line);
    }
  }
  // El modelo se quedó sin cerrar la última cerca: igual es una pieza.
  if (open) blocks.push({ piece: open.piece, body: open.lines.join("\n").trim() });
  return { prose: prose.join("\n").replace(/\n{3,}/g, "\n\n").trim(), blocks };
}

function fenced(piece: AnswerPiece, body = ""): string {
  return body ? `\`\`\`${piece}\n${body}\n\`\`\`` : `\`\`\`${piece}\n\`\`\``;
}

const MAX_OPTIONS = 4;
const MAX_OPTION_LENGTH = 48;

function optionLabels(body: string): string[] {
  const labels: string[] = [];
  for (const line of body.split("\n")) {
    const label = line.trim()
      .replace(/^(?:[-*•]|\d{1,2}[.)])\s+/, "")
      .replace(/^[«"'“]|[»"'”]$/g, "")
      .replaceAll("**", "")
      .trim();
    if (!label || label.length > MAX_OPTION_LENGTH) continue;
    if (labels.some((known) => known.toLowerCase() === label.toLowerCase())) continue;
    labels.push(label);
    if (labels.length === MAX_OPTIONS) break;
  }
  return labels;
}

const MAX_MESSAGE_LENGTH = 1_200;

/// Sin saber de quién es el chat, el mensaje no se pierde: queda citado.
function messagePart(
  body: string,
  pieces: ReadonlySet<AnswerPiece>,
  evidence: AnswerPieceEvidence,
): string {
  const text = body.replaceAll("**", "").trim();
  if (!text) return "";
  const contact = evidence.contact;
  if (!contact || !pieces.has("mensaje") || text.length > MAX_MESSAGE_LENGTH) {
    return text.split("\n").map((line) => `> ${line}`.trimEnd()).join("\n");
  }
  return fenced(
    "mensaje",
    JSON.stringify({ para: contact.name, conversacion: contact.conversationId, texto: text }),
  );
}

// ---------------------------------------------------------------------------
// El gráfico
// ---------------------------------------------------------------------------

const MAX_POINTS = 60;
const MAX_WRITTEN_LABELS = 24;
const MONTHS = [
  "ene",
  "feb",
  "mar",
  "abr",
  "may",
  "jun",
  "jul",
  "ago",
  "sept",
  "oct",
  "nov",
  "dic",
];

function salesSeries(item: JsonObject | undefined): ChartSeries | undefined {
  if (
    !item || typeof item.chart !== "string" || !Array.isArray(item.chartPoints) ||
    item.chartPoints.length < 2 || item.chartPoints.length > MAX_POINTS
  ) return undefined;
  const labels: string[] = [];
  const values: number[] = [];
  let year: number | undefined;
  for (const point of item.chartPoints) {
    const match = /^(\d{4})-(\d{2})-(\d{2})\|(-?\d+(?:\.\d+)?)$/.exec(String(point));
    const month = match && MONTHS[Number(match[2]) - 1];
    if (!month) return undefined;
    year ??= Number(match[1]);
    labels.push(item.chartUnit === "month" ? month : `${Number(match[3])} ${month}`);
    values.push(Number(match[4]));
  }
  return {
    name: item.chart,
    what: item.basis === "collected" ? "Cobrado" : "Vendido",
    unit: item.chartUnit === "month" ? "mes" : item.chartUnit === "week" ? "semana" : "día",
    year: year!,
    labels,
    values,
  };
}

/// Las series de un gráfico de barras que el servidor ya había puesto. Las
/// líneas van acumuladas y sin fechas: de ésas no se vuelve.
function drawnSeries(chart: JsonObject | undefined): ChartSeries[] {
  if (
    chart?.tipo !== "barras" || typeof chart.por !== "string" || !Array.isArray(chart.fuente) ||
    !Array.isArray(chart.etiquetas) || !Array.isArray(chart.series)
  ) return [];
  const labels = chart.etiquetas.map(String);
  const drawn = chart.series as readonly JsonObject[];
  return chart.fuente.flatMap((name, index) => {
    const match = /^(ventas|cobros)-(\d{4})-\d{2}-\d{2}$/.exec(String(name));
    const values = drawn[index]?.valores;
    if (
      !match || !Array.isArray(values) || values.length !== labels.length ||
      !values.every((value) => typeof value === "number")
    ) return [];
    return [{
      name: String(name),
      what: match[1] === "cobros" ? "Cobrado" : "Vendido",
      unit: chart.por as string,
      year: Number(match[2]),
      labels,
      values: values as number[],
    }];
  });
}

function chartPart(body: string, evidence: AnswerPieceEvidence): string {
  if (body.startsWith("{")) return writtenChart(body, evidence);
  const names = body.split("\n").map((line) => line.trim().replace(/^[-*•]\s+/, "")).filter(
    Boolean,
  );
  const found = [...new Set(names)].map((name) => evidence.series(name));
  if (!found.length || found.length > 2 || found.some((series) => !series)) return "";
  const [one, other] = found as ChartSeries[];
  const chart = !other
    ? {
      titulo: `${one.what} por ${one.unit}`,
      tipo: "barras",
      por: one.unit,
      etiquetas: one.labels,
      series: [{ nombre: spanOf(one), valores: one.values }],
    }
    : comparedChart(one, other);
  if (!chart) return "";
  return fenced(
    "grafico",
    JSON.stringify({ ...chart, unidad: "$", fuente: found.map((series) => series!.name) }),
  );
}

/// Dos períodos se comparan acumulados y por posición —el día 16 contra el día
/// 16—, que es lo que dice si el mes va mejor o peor; día contra día es ruido.
/// Lo vendido contra lo cobrado del mismo período, barra contra barra.
function comparedChart(one: ChartSeries, other: ChartSeries): JsonObject | undefined {
  if (one.unit !== other.unit) return undefined;
  const years = one.year !== other.year;
  if (one.what !== other.what) {
    if (years || one.labels.join() !== other.labels.join()) return undefined;
    return {
      titulo: `${one.what} y ${other.what.toLowerCase()} por ${one.unit}`,
      tipo: "barras",
      por: one.unit,
      etiquetas: [...one.labels],
      series: [one, other].map((series) => ({ nombre: series.what, valores: [...series.values] })),
    };
  }
  const longest = Math.max(one.values.length, other.values.length);
  return {
    titulo: `${one.what} acumulado por ${one.unit}`,
    tipo: "lineas",
    por: one.unit,
    etiquetas: Array.from({ length: longest }, (_, index) => String(index + 1)),
    series: [one, other].map((series) => {
      let sum = 0;
      const running = series.values.map((value) => sum += value);
      return {
        nombre: years ? `${spanOf(series)} ${series.year}` : spanOf(series),
        valores: Array.from({ length: longest }, (_, index) => running[index] ?? null),
      };
    }),
  };
}

function spanOf(series: ChartSeries): string {
  return `${series.labels[0]} a ${series.labels[series.labels.length - 1]}`;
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

/// Un gráfico que escribió el modelo: se entiende entero o no sale.
function writtenChart(body: string, evidence: AnswerPieceEvidence): string {
  const { titulo, tipo, unidad, etiquetas, series } = parsedObject(body) ?? {};
  if (
    !shortText(titulo, 60) || (tipo !== "barras" && tipo !== "lineas") ||
    typeof unidad !== "string" || unidad.length > 8 || !Array.isArray(etiquetas) ||
    etiquetas.length < 2 || etiquetas.length > MAX_WRITTEN_LABELS ||
    !etiquetas.every((label) => shortText(label, 28)) || !Array.isArray(series) ||
    series.length < 1 || series.length > 2
  ) return "";
  let seen = true;
  const clean: { nombre: string; valores: (number | null)[] }[] = [];
  for (const one of series) {
    const { nombre, valores } = (one ?? {}) as JsonObject;
    if (
      typeof nombre !== "string" || nombre.length > 40 || !Array.isArray(valores) ||
      valores.length !== etiquetas.length || !valores.some((value) => value !== null) ||
      !valores.every((value) =>
        value === null || (typeof value === "number" && Number.isFinite(value))
      )
    ) return "";
    seen &&= valores.every((value) => value === null || evidence.saw(value as number));
    clean.push({ nombre, valores: valores as (number | null)[] });
  }
  if (seen) {
    return fenced("grafico", JSON.stringify({ titulo, tipo, unidad, etiquetas, series: clean }));
  }
  const cell = (value: string) => value.replaceAll("|", "/").trim();
  const number = (value: number | null) =>
    value === null
      ? "—"
      : `${unidad === "$" ? "$" : ""}${value.toLocaleString("es-CL")}${
        unidad && unidad !== "$" ? ` ${unidad}` : ""
      }`;
  return [
    `| ${[titulo as string, ...clean.map((one) => one.nombre)].map(cell).join(" | ")} |`,
    `|${" --- |".repeat(clean.length + 1)}`,
    ...etiquetas.map((label, index) =>
      `| ${cell(label as string)} | ${
        clean.map((one) => cell(number(one.valores[index]))).join(" | ")
      } |`
    ),
  ].join("\n");
}

function shortText(value: unknown, max: number): boolean {
  return typeof value === "string" && value.trim() !== "" && value.length <= max;
}

/// Las cifras de un resultado, como vienen y como se dicen: «1.234.567» es un
/// millón y fracción, y 1234.6 se escribe 1.235.
function numbersIn(text: string): number[] {
  const found: number[] = [];
  for (const [raw] of text.matchAll(/-?\d+(?:[.,]\d+)*/g)) {
    const plain = Number(raw);
    if (Number.isFinite(plain)) found.push(plain, Math.round(plain));
    if (/^-?\d{1,3}(?:\.\d{3})+(?:,\d+)?$/.test(raw)) {
      found.push(Number(raw.replaceAll(".", "").replace(",", ".")));
    } else if (/^-?\d+,\d+$/.test(raw)) {
      found.push(Number(raw.replace(",", ".")));
    }
    // «356,700» sale así del ranking de clientes: son trescientos cincuenta mil.
    if (/^-?\d{1,3}(?:,\d{3})+$/.test(raw)) found.push(Number(raw.replaceAll(",", "")));
  }
  return found;
}
