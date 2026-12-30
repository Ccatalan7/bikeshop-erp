import type { AgentToolResultEnvelope, JsonObject } from "./contracts.ts";
import { type BusinessCut, cutName, resultCuts } from "./business_cut.ts";
import { drawing, drawingAsWritten, type Drawn, drawnCut, simulator } from "./drawings.ts";

/// Las piezas que la app sabe dibujar dentro de una respuesta (2026-12-16).
///
/// El dueño: «en el reactivo… te debería responder con CTAs también… puede
/// presentar gráficos interactivos». Una pieza es un bloque cercado dentro del
/// texto. La app dice cuáles conoce con `x-vinabike-ai-pieces`; a una app que no
/// las conoce no se le manda ninguna.
///
/// - `opciones`: de una a cuatro cosas cortas para tocar en vez de escribir.
/// - `dibujo` y `simulador`: lo que el modelo elige dibujar y la cuenta con
///   supuestos que se mueven. Van donde él los escribe (`drawings.ts`).
/// - `grafico`: el de las apps anteriores a la 1.0.123. El modelo nombra la
///   serie que trajo una herramienta y el servidor pone las cifras. Si escribe las suyas, cada una tiene que haber
///   salido de una herramienta de este turno; si no, quedan en una tabla: una
///   cifra inventada en un gráfico se cree más que en una lista.
/// - `mensaje`: lo que el cliente va a leer. El servidor le pone de quién es el
///   chat; la app lo deja escrito ahí y lo manda una persona.
/// - `pedido`: el modelo indica el alcance. Sólo el pedido entero abre el
///   panel editable. Para una selección, el servidor arma la tabla de lo leído.
/// - `hoy` y `disponible`: las pone el servidor. No llevan cifras: la
///   app las lee en vivo y las dibuja como en su pantalla. `disponible` lleva el
///   monto por el que preguntaron, si preguntaron por uno.
/// - `documentos`: no es un bloque. Cada número de documento de la respuesta se
///   toca y abre su registro, así que un «acceso directo» es escribir el número.
export const answerPieces = [
  "opciones",
  "grafico",
  "dibujo",
  "simulador",
  "mensaje",
  "pedido",
  "hoy",
  "disponible",
  "documentos",
  "stock_event", // Tarjeta de confirmación, no un bloque de texto.
] as const;
export type AnswerPiece = (typeof answerPieces)[number];

export function parsePiecesHeader(value: string | null): ReadonlySet<AnswerPiece> {
  if (!value || value.length > 200) return new Set();
  const known = new Set<string>(answerPieces);
  return new Set(
    value.split(",").map((piece) => piece.trim())
      .filter((piece): piece is AnswerPiece => known.has(piece)),
  );
}

/// Qué hay para dibujar y cómo se escribe. Qué dibujar, cuándo, cuánto y dónde
/// lo decide el modelo: una regla de «para tal pregunta, tal gráfico» es lo que
/// el dueño llamó «hardcodeado» (2026-12-16).
const DRAWING_RULE =
  " DIBUJOS: tú decides si un dibujo ayuda a entender, cuál, cuántos (hasta tres) y en qué parte" +
  " de la respuesta va; ninguna pregunta tiene un gráfico fijo. Elige por lo que hay que ver:" +
  " `barras`, un valor por fecha u hora, también bajo cero; `lineas`, cómo avanzan dos o tres" +
  ' cosas a la vez, con split o compare (y "acumulado":true dice si el mes va mejor o peor);' +
  " `ranking`, quién pesa más; `partes`, de qué se compone un total (result cortado por part:" +
  " en qué se fue lo vendido y lo que quedó); `cascada`, cómo lo vendido termina en lo que" +
  " quedó (el mismo corte); `mapa`, qué día y a qué hora (hour con split weekday); `meta`," +
  " cuánto falta para llegar. Escríbelo en el lugar donde va, en un" +
  ' bloque ```dibujo con un JSON en una sola línea: {"tipo":"barras","corte":"<el `cut` que' +
  ' trajo cut_business>","titulo":"<la conclusión, como la dirías tú>"}; las cifras las pone la' +
  " app. El título tiene que ser cierto para todo lo que se ve: «sube parejo» sólo si ningún punto" +
  " baja, «la mayor parte» sólo si pasa de la mitad. analyze_business_result ya deja" +
  " listos los cortes `result-month`, lo que quedó cada mes, y `result-part-2026-11`, ese mes en" +
  ' partes. Si ayuda: "series":["Servicios","Repuestos"] dibuja sólo ésas, "destaca":"nov" parte' +
  ' en esa barra, "nota" es algo que haya que saber para leerlo. Un corte se abre al tocarlo; lo' +
  " escrito a mano, no: escribe las cifras sólo si ningún corte las trae. Entonces, en vez de" +
  ' corte: {"tipo":"partes","titulo":"…","unidad":"$",' +
  '"datos":[{"nombre":"…","valor":1234},{"nombre":"…","valor":"5000-1200"}]}; una cuenta va' +
  ' como texto y la hace el servidor. Para dos o tres series escritas: "series":["…","…"] y en' +
  ' cada dato "valores":[1,2]. Y {"tipo":"meta","titulo":"…","unidad":"$","valor":1,"meta":2,' +
  '"nombreValor":"…","nombreMeta":"…"}. Al tocar una barra la app abre lo que hay adentro y deja' +
  " cambiar la medida, el corte y las fechas: no lo expliques ni lo ofrezcas. Las cifras que el" +
  " dibujo muestra no las repitas, ni en prosa ni en una lista o una tabla: escribe qué" +
  " significan. Para una sola cifra no dibujes.";

const SIMULATOR_RULE =
  " «¿Y SI…?»: cuando pregunten qué pasa si cambia algo, cuánto hay que vender o si alcanza," +
  " pon además un bloque ```simulador, la cuenta con los supuestos que la persona mueve:" +
  ' {"titulo":"…","controles":[{"id":"alza","nombre":"Alza de los servicios","unidad":"%",' +
  '"valor":10,"min":0,"max":30,"paso":1}],"resultados":[{"nombre":"Quedaría al mes","unidad":"$",' +
  '"antes":150000,"formula":"150000+600000*alza/100"}]}. La fórmula usa los id, + - * /,' +
  " paréntesis, min() y max(), y las cifras que leíste, sin puntos de miles; `antes` es cómo está" +
  " hoy, y no va si hoy no existe. Incluye el control de lo que puede salir mal (si suben los precios, cuántos trabajos se" +
  " pierden, con lo que esos trabajos dejaban) y, si se puede, el resultado que dice hasta dónde" +
  " aguanta. Va apenas contestas, antes de las razones, y no repitas lo que muestran sus" +
  " controles. Uno por respuesta.";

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
  if (pieces.has("documentos")) {
    rule += " DOCUMENTOS: la app convierte en enlace cada número de documento que escribes" +
      " («PG-00764», «FV-01376», «GTO-01171», «compra 13394»), también en una tabla: al tocarlo" +
      " se abre ese registro. Nombra siempre así el que haya que revisar o cambiar («Compra" +
      " 13394» al empezar una frase o una celda). Si piden un" +
      " enlace, un acceso directo o abrirlo, escribe su número y di que lo toque; nunca que no" +
      " puedes.";
  }
  if (pieces.has("dibujo")) rule += DRAWING_RULE;
  if (pieces.has("simulador")) rule += SIMULATOR_RULE;
  if (pieces.has("grafico") && !pieces.has("dibujo")) {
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
    rule += " Al recomendar compras con list_stock_needs, pon un bloque ```pedido con los" +
      " `need` exactos que responden la pregunta, uno por línea. El servidor pone la tabla." +
      " Sólo si piden el pedido completo usa scope=to_order sin filtro y escribe dentro del" +
      " bloque únicamente `todo` para abrirlo por proveedor.";
  }
  if (pieces.has("disponible")) {
    rule += " Con check_available_funds la app muestra debajo cuánto queda para comprar este mes," +
      " lo comprado cada mes y si cabe: no lo copies ni pongas un dibujo o un simulador de lo" +
      " mismo. Contesta corto: primero lo que preguntaron, en una frase; después, lo que lo" +
      " explica y, si lo hay, qué falta que aparezca en el banco y qué no aparece pagado. Varios" +
      " pagos van en una lista, uno por línea, con su fecha y su monto.";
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
  readonly #cuts = new Map<string, BusinessCut>();
  readonly #numbers = new Set<number>();
  #contacts: readonly { readonly name: string; readonly conversationId: string }[] = [];
  #wholeOrder = false;
  #focusedNeeds?: Set<string>;
  readonly #orderRows = new Map<string, string | null>();
  #today = false;
  #funds: { readonly spend: number | null } | undefined;

  record(
    toolName: string,
    result: AgentToolResultEnvelope,
    args: JsonObject,
    outputText: string,
    cut?: BusinessCut,
  ): void {
    this.#see(outputText);
    if (cut) this.#cuts.set(cutName(cut), cut);
    if (toolName === "list_stock_needs") this.#readOrder(result, args);
    if (result.status !== "success" && result.status !== "partial") return;
    if (toolName === "analyze_sales_period") {
      const series = salesSeries(result.items[0]);
      if (series) this.#series.set(series.name, series);
    }
    if (toolName === "analyze_business_result") {
      for (const one of resultCuts(result.items)) this.#cuts.set(cutName(one), one);
    }
    if (toolName === "list_today") this.#today = true;
    if (toolName === "check_available_funds") {
      this.#funds = { spend: typeof args.spend === "number" ? args.spend : null };
    }
    if (toolName === "prepare_customer_contact") {
      this.#contacts = result.items.flatMap((item) =>
        item.windowOpen === true && typeof item.customerName === "string" &&
          /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(String(item.conversationId))
          ? [{ name: item.customerName, conversationId: String(item.conversationId) }]
          : []
      );
    }
  }

  /// Lo que ya se dijo y se dibujó en la conversación. «Compáralo con el año
  /// pasado» lee sólo la otra serie: ésta viene con las cifras que puso el
  /// servidor. Y «¿y si pago 500.000 de arriendo?» trae la suya.
  remember(message: string, includeNumbers = true): void {
    // Los gráficos guardados se pueden comparar aunque la prosa ya no sea evidencia.
    if (includeNumbers) this.#see(message);
    if (!message.includes("```")) return;
    for (const block of splitPieces(message).blocks) {
      if (block.piece === "dibujo") {
        const drawn = drawnCut(block.body);
        if (drawn) this.#cuts.set(drawn.name, drawn.cut);
      }
      if (block.piece !== "grafico") continue;
      for (const series of drawnSeries(parsedObject(block.body))) {
        this.#series.set(series.name, series);
      }
    }
  }

  #see(text: string): void {
    // Un gasto se lee restando (−350.000) y se nombra en positivo.
    for (const number of numbersIn(text)) this.#numbers.add(number).add(Math.abs(number));
  }

  // Consultar el conjunto como contexto no pide dibujarlo. Una consulta
  // puntual acota la selección en ambos órdenes, incluso si no encontró nada.
  #readOrder(result: AgentToolResultEnvelope, args: JsonObject): void {
    const whole = args.scope === "to_order" && args.query === null;
    if (!whole) this.#focusedNeeds ??= new Set();
    if (result.status !== "success" && result.status !== "partial") return;
    if (whole && result.items.length) this.#wholeOrder = true;
    const cell = (text: string) => text.replaceAll("|", "/").replace(/\s+/g, " ").trim();
    for (const item of result.items) {
      if (typeof item.need !== "string") continue;
      const name = item.need.trim();
      if (!whole) this.#focusedNeeds!.add(name);
      const supplier = typeof item.supplierName === "string" ? cell(item.supplierName) : "—";
      const row = typeof item.orderUnits === "number" && item.orderUnits > 0 &&
          typeof item.group === "string"
        ? `| ${cell(name)} | ${supplier} | ${item.orderUnits} · ${cell(item.group)} |`
        : null;
      // No elegir entre homónimos ni cifras que cambiaron durante la respuesta.
      const prior = this.#orderRows.get(name);
      this.#orderRows.set(name, prior === undefined || prior === row ? row : null);
    }
  }

  orderPart(body: string): string {
    if (body === "todo") {
      return this.#wholeOrder && !this.#focusedNeeds ? fenced("pedido") : "";
    }
    const rows: string[] = [];
    for (const name of new Set(body.split("\n").map((s) => s.trim()))) {
      if (this.#focusedNeeds && !this.#focusedNeeds.has(name)) continue;
      const row = this.#orderRows.get(name);
      if (row) rows.push(row);
    }
    return rows.length
      ? ["| Necesidad | Proveedor | Sugerencia |", "| --- | --- | --- |", ...rows].join("\n")
      : "";
  }

  /// A quién va el mensaje: sólo cuando no hay dos posibles.
  get contact(): { readonly name: string; readonly conversationId: string } | undefined {
    return this.#contacts.length === 1 ? this.#contacts[0] : undefined;
  }

  get shows(): {
    readonly today: boolean;
    readonly funds: { readonly spend: number | null } | undefined;
  } {
    return { today: this.#today, funds: this.#funds };
  }

  series(name: string): ChartSeries | undefined {
    const exact = this.#series.get(name);
    if (exact) return exact;
    // «ventas» a secas sólo es claro cuando hay una.
    const alike = [...this.#series.values()].filter((one) => one.name.startsWith(`${name}-`));
    return alike.length === 1 ? alike[0] : undefined;
  }

  /// Un corte por su nombre. Si lo escribió a medias y sólo calza uno, es ése.
  cut(name: string): BusinessCut | undefined {
    const exact = this.#cuts.get(name);
    if (exact) return exact;
    const alike = [...this.#cuts.entries()].filter(([known]) => known.startsWith(name));
    return name.length >= 8 && alike.length === 1 ? alike[0][1] : undefined;
  }

  cuts(): Iterable<BusinessCut> {
    return this.#cuts.values();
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
  const parts = pieces.has("dibujo") ? inPlace(text, pieces, evidence) : [prose];
  const chart = blocks.find((block) => block.piece === "grafico");
  if (chart && pieces.has("grafico") && !pieces.has("dibujo")) {
    parts.push(chartPart(chart.body, evidence));
  }
  const message = blocks.filter((block) => block.piece === "mensaje").at(-1);
  if (message) parts.push(messagePart(message.body, pieces, evidence));
  if (pieces.has("hoy") && evidence.shows.today) parts.push(fenced("hoy"));
  const order = blocks.filter((block) => block.piece === "pedido");
  if (pieces.has("pedido") && order.length === 1) parts.push(evidence.orderPart(order[0].body));
  const funds = evidence.shows.funds;
  if (pieces.has("disponible") && funds) {
    parts.push(fenced("disponible", funds.spend === null ? "" : String(funds.spend)));
  }
  const options = blocks.filter((block) => block.piece === "opciones").at(-1);
  if (options && pieces.has("opciones")) {
    const labels = optionLabels(options.body);
    if (labels.length) parts.push(fenced("opciones", labels.join("\n")));
  }
  return parts.filter((part) => part.trim()).join("\n\n");
}

const MAX_DRAWINGS = 3;

/// La prosa y los dibujos, en el orden en que se escribieron.
function inPlace(
  text: string,
  pieces: ReadonlySet<AnswerPiece>,
  evidence: AnswerPieceEvidence,
): string[] {
  let drawings = 0;
  let simulators = 0;
  return segmentsOf(text).flatMap((segment) => {
    if (segment.piece === undefined) return [segment.body];
    if (segment.piece === "dibujo" && ++drawings <= MAX_DRAWINGS) {
      return drawnPart("dibujo", drawing(segment.body, evidence));
    }
    if (segment.piece === "simulador" && pieces.has("simulador") && ++simulators === 1) {
      return drawnPart("simulador", simulator(segment.body, evidence));
    }
    return [];
  });
}

function drawnPart(piece: AnswerPiece, drawn: Drawn): string[] {
  return "body" in drawn ? [fenced(piece, drawn.body)] : drawn.table ? [drawn.table] : [];
}

/// Lo que no se puede dibujar y por qué, para que el modelo lo corrija antes de
/// que la respuesta salga con un hueco.
export function drawingProblems(
  text: string,
  pieces: ReadonlySet<AnswerPiece>,
  evidence: AnswerPieceEvidence,
): string[] {
  if (!pieces.has("dibujo")) return [];
  return segmentsOf(text).flatMap((segment) => {
    const drawn = segment.piece === "dibujo"
      ? drawing(segment.body, evidence)
      : segment.piece === "simulador" && pieces.has("simulador")
      ? simulator(segment.body, evidence)
      : undefined;
    return drawn && "problem" in drawn ? [drawn.problem] : [];
  });
}

/// Lo que el modelo vuelve a leer de sus respuestas: tal como él lo escribió,
/// sin las cifras que puso el servidor ni las piezas que no son suyas.
export function withoutPieceData(text: string): string {
  if (!text.includes("```")) return text;
  return segmentsOf(text).map(asWritten).filter((part) => part.trim()).join("\n\n");
}

function asWritten({ piece, body }: Segment): string {
  switch (piece) {
    case undefined:
      return body;
    case "opciones":
    case "simulador":
      return fenced(piece, body);
    case "dibujo":
      return fenced(piece, drawingAsWritten(body));
    case "mensaje":
      return fenced(piece, String(parsedObject(body)?.texto ?? body));
    case "grafico": {
      const source = parsedObject(body)?.fuente;
      return fenced(piece, Array.isArray(source) ? source.join("\n") : body);
    }
    default:
      return "";
  }
}

const FENCE =
  /^[ \t]*```[ \t]*(opciones|grafico|gráfico|dibujo|simulador|mensaje|pedido|hoy|disponible)[ \t]*$/i;

interface Segment {
  /// Falta cuando es prosa.
  readonly piece?: AnswerPiece;
  readonly body: string;
}

/// La respuesta partida en prosa y piezas, en orden.
function segmentsOf(text: string): Segment[] {
  const segments: Segment[] = [];
  let lines: string[] = [];
  let piece: AnswerPiece | undefined;
  const close = () => {
    const body = lines.join("\n").replace(/\n{3,}/g, "\n\n").trim();
    if (piece !== undefined || body) {
      segments.push(piece === undefined ? { body } : { piece, body });
    }
    lines = [];
    piece = undefined;
  };
  for (const line of text.replaceAll("\r\n", "\n").split("\n")) {
    // Una pieza que empieza cierra la anterior, aunque el modelo no lo haya hecho.
    const fence = FENCE.exec(line);
    if (fence) {
      close();
      piece = fence[1].toLowerCase().replace("á", "a") as AnswerPiece;
    } else if (piece !== undefined && /^[ \t]*```[ \t]*$/.test(line)) {
      close();
    } else {
      lines.push(line);
    }
  }
  // El modelo se quedó sin cerrar la última cerca: igual es una pieza.
  close();
  return segments;
}

function splitPieces(
  text: string,
): { prose: string; blocks: { piece: AnswerPiece; body: string }[] } {
  const segments = segmentsOf(text);
  return {
    prose: segments.filter((one) => one.piece === undefined).map((one) => one.body).join("\n\n"),
    blocks: segments.filter((one) => one.piece !== undefined) as {
      piece: AnswerPiece;
      body: string;
    }[],
  };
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
