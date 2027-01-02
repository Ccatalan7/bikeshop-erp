import { isPartialRead } from "./read_scope.ts";
import type {
  AgentAuthority,
  AgentMessage,
  AgentToolCall,
  AgentToolDefinition,
  AgentToolResultEnvelope,
  JsonObject,
  JsonValue,
} from "./contracts.ts";
import { checkDataQuery, MAX_DATA_QUERY_BYTES } from "./data_query.ts";
import type { AgentRpcClient } from "./supabase_user_data.ts";
import type { AgentToolExecution, AgentToolExecutionContext } from "./tool_executor.ts";

/// Averiguar en la base, por su cuenta (R-137).
///
/// Las demás herramientas contestan la pregunta que alguien previó. Estas dos no: una muestra qué
/// tablas y qué cálculos hay sobre un tema, y la otra corre el `select` que escriba el modelo. El
/// 2026-12-19 el asistente no supo cuál era el consumible más comprado, cuántos diagnósticos
/// faltaban ni cuántos presupuestos; la base tenía las tres respuestas.
///
/// Cómo se cierra: `data_query.ts` lee la consulta antes de mandarla, y la base la corre como la
/// persona que pregunta, en sólo lectura (20261219054000_the_assistant_reads_the_shop.sql).

export const EXPLORE_DATA_TOOL_NAME = "explore_data";
export const QUERY_DATA_TOOL_NAME = "query_data";

/// La da la base a quien tiene las cuatro lecturas, en un taller que la prendió
/// (`company_settings.assistant_data_reads`).
export const DATA_READ_CAPABILITY = "ai.read.data";

const MAX_ROWS = 200;

export const dataToolDefinitions: readonly AgentToolDefinition[] = [
  {
    name: EXPLORE_DATA_TOOL_NAME,
    description:
      "Qué hay guardado en el ERP sobre un tema, para consultarlo después con query_data: las tablas, con sus columnas, los valores que acepta cada una y a qué apunta (→), y los cálculos que el ERP ya hace. Un cálculo da lo mismo que la persona ve en la pantalla: si contesta la pregunta, va antes que rehacer la cuenta con tablas. En `words` van palabras sueltas del tema, en español y en inglés, porque los nombres están en inglés («pago», «payment», «pedido», «order»). En `names` van nombres exactos que quieras ver completos.",
    parameters: {
      type: "object",
      properties: {
        words: {
          type: "array",
          minItems: 0,
          maxItems: 12,
          items: { type: "string", minLength: 2, maxLength: 40 },
          description: "Palabras sueltas del tema, en español y en inglés. [] si vas por nombres.",
        },
        names: {
          type: "array",
          minItems: 0,
          maxItems: 8,
          items: { type: "string", minLength: 1, maxLength: 63 },
          description: "Nombres exactos de tablas o cálculos. [] si buscas por tema.",
        },
      },
      required: ["words", "names"],
      additionalProperties: false,
    },
    requiredPermissions: [DATA_READ_CAPABILITY],
  },
  {
    name: QUERY_DATA_TOOL_NAME,
    description:
      "Corre un `select` de PostgreSQL 17 en la base del taller y devuelve las filas. Sirve para cualquier pregunta del negocio: contar, sumar, agrupar, comparar o cruzar datos. Es de sólo lectura, y ya viene filtrada a este taller y a lo que puede ver quien pregunta. Nombra las tablas y los cálculos como los muestra explore_data, sin esquema; si un cálculo pide p_tenant_id, va user_tenant_id(). Un solo select, con `with` si hace falta, sin comentarios ni punto y coma; las horas salen en hora de Chile. Cuenta y suma en la consulta, nunca sobre las filas que vuelven. Si vuelve `retry`, lee el motivo, corrígela y pruébala de nuevo.",
    parameters: {
      type: "object",
      properties: {
        purpose: {
          type: "string",
          minLength: 4,
          maxLength: 120,
          description:
            "Qué estás averiguando, para mostrarlo mientras corre: «Comparando los últimos meses».",
        },
        sql: {
          type: "string",
          minLength: 8,
          maxLength: MAX_DATA_QUERY_BYTES,
          description: "El select.",
        },
        limit: {
          type: "integer",
          minimum: 1,
          maximum: MAX_ROWS,
          description: "Cuántas filas como máximo. Usa 50.",
        },
      },
      required: ["purpose", "sql", "limit"],
      additionalProperties: false,
    },
    requiredPermissions: [DATA_READ_CAPABILITY],
  },
];

/// Cuándo se averigua y qué se revisa antes de contestar. Sólo va en las instrucciones de quien
/// tiene las herramientas.
export const INVESTIGATE_RULE =
  " AVERIGUAR POR TU CUENTA. El hilo aporta contexto y filtros. Verifica las cifras con datos" +
  " de este turno, incluso al repreguntar. Usa la herramienta que responda la pregunta completa." +
  " Si no alcanza, falla o vuelve vacía, usa explore_data y query_data antes de dar un dato por" +
  " perdido. report_capability_gap es para acciones. Prefiere el cálculo de la pantalla. Para" +
  " trabajos activos, workshopBoard trae condiciones y folios de workshop_board_v1() incluso con" +
  " items vacío. Para otros cortes cuenta en SQL. Distingue etapas y comprueba superposiciones," +
  " fechas, anulaciones, borradores, pruebas, IVA y duplicados al unir tablas." +
  " Para ordenar o comparar, reúne equivalentes por función y características aunque cambien" +
  " los nombres, marcas o presentaciones, salvo que pidan un código o marca. Antes de limitar," +
  " contrasta en SQL el detalle original, importes y cantidades. Usa una unidad común. Convierte" +
  " envases y juegos sólo con factor documentado, una vez y sin multiplicar la plata. Cuenta" +
  " documentos distintos. Si more es true y lo omitido podría cambiar la respuesta, filtra o" +
  " reagrupa. Distingue unidades, monto y frecuencia cuando cambie el ganador." +
  // «Hay algún registro bancario de que nos hayan hecho una transferencia por 44 mil ayer?» (dueño,
  // 2026-12-30): dijo hasta qué día llegaba la cartola sin mirar los avisos del correo, y el
  // comprobante del cliente, titulado «transferencia», era de una compra con débito.
  " Si preguntan si llegó una transferencia, usa transfers_received_v1: junta la cartola con los" +
  " avisos que mandan los bancos por correo. Di cuál lo prueba. Sin aviso no se sabe; no digas" +
  " que no llegó. Lo que escribe el cliente, el título de su comprobante y el pago anotado no" +
  " prueban con qué pagó: si se contradicen, dilo y di dónde se mira, la app del banco o la de" +
  " Transbank.";

/// Una segunda oportunidad si intenta cerrar con una fuente parcial o una cifra
/// del hilo. Miramos qué leyó y qué pretende afirmar, sin clasificar la pregunta.
/// Dos consultas diferentes son una señal de contraste, no una prueba de equivalencia.
export class InvestigationEvidence {
  readonly #previous: Set<string>;
  readonly #reads = new Map<
    string,
    NonNullable<AgentToolExecution["dataRead"]> & { complete: boolean }
  >();
  #partial = false;
  #hasBoard = false;
  #discovered = false;
  #emptyTextSearch = false;
  #current = false;

  /// [current] es lo que el servidor leyó para este turno sin que el modelo lo
  /// pida: lo que la persona citó, lo que tiene en pantalla y el horario. Una
  /// cifra de ahí está al día aunque también se haya dicho antes.
  constructor(
    messages: readonly AgentMessage[],
    summary: string | null,
    current: readonly unknown[] = [],
  ) {
    this.#previous = new Set(quantities(summary ?? ""));
    for (const message of messages) {
      if (message.role !== "assistant") continue;
      for (const n of quantities(message.text)) this.#previous.add(n);
    }
    // Con espacio después de los dos puntos: pegada a ellos, una cifra se lee como hora.
    if (current.length > 0) this.#refresh(JSON.stringify(current, null, 1));
  }

  /// Lo que trae [text] se leyó en este turno: repetirlo no es repetir el historial.
  #refresh(text: string): void {
    const fresh = new Set(quantities(text).map(digits));
    for (const n of this.#previous) if (fresh.has(digits(n))) this.#previous.delete(n);
  }

  record(call: AgentToolCall, execution: AgentToolExecution): void {
    // La guía no actualiza cifras del taller ni completa una consulta parcial.
    if (!execution.succeeded || call.name === "read_fitment_guide") return;
    // El manual dice cómo se hace, un chat qué se dijo y what_fits qué le sirve a una bici con
    // sus propias existencias: ninguno es parte de un total. «Hay seis cámaras de 26» terminaba
    // en «El total sigue sin confirmar» (2027-01-02). Lo que traen está al día aunque ya se haya
    // dicho.
    if (["search_shop_manual", "read_chats", "what_fits"].includes(call.name)) {
      return this.#refresh(execution.outputText);
    }
    if (call.name === EXPLORE_DATA_TOOL_NAME) {
      this.#discovered = true;
    } else if (
      execution.inventoryCoverage?.mode === "text" && !execution.result.resultCount &&
      call.arguments.presentation === "answer"
    ) {
      this.#emptyTextSearch = true;
    } else if (isPartialRead(call.name, execution.result)) {
      this.#partial = true;
      this.#hasBoard ||= Boolean(execution.workshopBoard);
    } else {
      this.#current = true;
    }
    if (execution.dataRead && execution.result.resultCount > 0) {
      const sql = String(call.arguments.sql).trim().replace(/;$/, "").trim();
      this.#reads.set(sql, { ...execution.dataRead, complete: !execution.result.hasMore });
    }
  }

  get #unconfirmedGroups(): boolean {
    const reads = [...this.#reads.values()];
    return reads.some((read) =>
      read.orderedGroups && read.sources.length > 0 &&
      !reads.some((other) =>
        other !== read && other.complete &&
        other.sources.some((source) => read.sources.includes(source))
      )
    );
  }

  get pending(): boolean {
    return this.#unconfirmedGroups ||
      (!this.#current &&
        (this.#emptyTextSearch || this.#partial || this.#discovered || this.#previous.size > 0));
  }

  review(answer: string): { reason: string; echo?: boolean; limitation?: string } | undefined {
    if (this.#unconfirmedGroups) {
      return {
        limitation: RANKING.test(answer) ? "El primer lugar aún no está confirmado." : undefined,
        reason:
          "Verifica con otra consulta a los mismos datos el detalle original y las presentaciones." +
          " Agrupa equivalentes en una unidad común antes del límite y separa los importes.",
      };
    }
    if (this.#current) return;
    if (this.#emptyTextSearch) {
      return {
        reason: "Sólo se descartó un texto. Comprueba la familia y la medida sin agregar modelos.",
      };
    }
    const numbers = quantities(answer);
    const repeated = numbers.some((n) => this.#previous.has(n));
    if (!this.#discovered && !(this.#partial && numbers.length) && !repeated) return;
    return {
      // La agenda es parcial, pero puede acompañar a un tablero completo.
      // El recordatorio es interno. Nunca invalida lo que sí trae la tabla.
      echo: repeated && !this.#partial && numbers.every((n) => this.#previous.has(n)),
      limitation: this.#partial && !this.#hasBoard && COUNTING.test(answer)
        ? "El total sigue sin confirmar."
        : undefined,
      reason:
        (this.#hasBoard
          ? "Para las prioridades basta la agenda. Para pendientes usa las condiciones de workshopBoard."
          : "El historial, el catálogo y una página de resultados no acreditan totales.") +
        " Si falta una cifra decisiva, verifica el conjunto completo con el cálculo de la pantalla" +
        " o query_data. Limita la respuesta a lo confirmado.",
    };
  }
}

/// La advertencia va sólo si la respuesta afirma eso. Suelta al final de «¿cómo
/// cobro mitad y mitad?» decía «El primer lugar aún no está confirmado», y en
/// «¿quién preguntó en un audio?», «El total sigue sin confirmar» (2026-12-29).
const RANKING =
  /(?<!\p{L})(?:más|menos|mayor(?:es)?|menor(?:es)?|mejor(?:es)?|peor(?:es)?|primer(?:o|a|os|as)?|principal(?:es)?|lideran?|encabezan?|ganan?|top)(?!\p{L})/iu;
const COUNTING =
  /(?<!\p{L})(?:total(?:es)?|suman?|son|hay|había|hubo|quedan?|van|llevan?|llevamos|tenemos|tienen?|fueron|vend\p{L}*|cobr\p{L}*)(?!\p{L})[^.\n]{0,60}\d|\d[^.\n]{0,40}(?<!\p{L})(?:en total|por todo)(?!\p{L})/iu;

const digits = (quantity: string) => quantity.replace(/[.,]/g, "");

const DAY_NAMES = "lunes|martes|miércoles|jueves|viernes|sábado|domingo";
const MONTH_NAMES =
  "ene(?:ro)?|feb(?:rero)?|mar(?:zo)?|abr(?:il)?|may(?:o)?|jun(?:io)?|jul(?:io)?|" +
  "ago(?:sto)?|sept?(?:iembre)?|oct(?:ubre)?|nov(?:iembre)?|dic(?:iembre)?";

/// «viernes 1», «1 de enero de 2027», «29 dic», «29/12»: un día del calendario
/// no es una cifra del negocio. A «¿se abre el 1 de enero?» el asistente contestó
/// «No pude comprobar la cifra» (2026-12-29).
const CALENDAR_DAYS = new RegExp(
  `(?<!\\p{L})(?:${DAY_NAMES}) \\d{1,2}(?![\\p{L}\\d])` +
    `|(?<![\\p{L}\\d])\\d{1,2}(?:º|°)? (?:de )?(?:${MONTH_NAMES})(?!\\p{L})(?: (?:de|del) \\d{4})?` +
    `|(?<!\\d)\\d{1,2}/\\d{1,2}(?:/\\d{2,4})?(?!\\d)`,
  "giu",
);

// Excluye folios con guion, horas, días del calendario, medidas pegadas a una
// unidad y el número de cada paso de una lista.
function quantities(text: string): string[] {
  return text.replace(/^\s*\d{1,2}[.)]\s/gm, "").replace(CALENDAR_DAYS, " ")
    .match(/(?<![\p{L}\d:-])\d+(?:[.,]\d+)*(?![\p{L}\d:-])/gu) ?? [];
}

/// La app no muestra una etiqueta de más de 80 letras.
const MAX_LABEL_LENGTH = 78;

/// Lo que se ve mientras corre. Lo escribe el modelo, así que se limpia como texto plano.
export function dataQueryLabel(purpose: unknown): string | undefined {
  if (typeof purpose !== "string") return undefined;
  const text = purpose.replace(/[\p{C}\s]+/gu, " ").trim().replace(/[.…\s]+$/u, "");
  if (text.length < 4) return undefined;
  const short = text.length > MAX_LABEL_LENGTH
    ? text.slice(0, MAX_LABEL_LENGTH).replace(/\s+\S*$/u, "")
    : text;
  return `${short}…`;
}

export async function executeExploreData(
  call: AgentToolCall,
  authority: AgentAuthority,
  client: AgentRpcClient,
  signal: AbortSignal,
): Promise<AgentToolExecution> {
  const words = textList(call.arguments.words);
  const names = textList(call.arguments.names);
  if (words.length === 0 && names.length === 0) {
    return retry(authority, "escribe al menos una palabra del tema o un nombre");
  }
  const value = await answered(
    () =>
      client.rpc(
        "assistant_explore_data_v1",
        { p_words: words, p_names: names },
        AbortSignal.any([signal, AbortSignal.timeout(8_000)]),
      ),
    signal,
  );
  if (!value || value.authorityTenantId !== authority.tenantId) return unanswered(authority);
  const { authorityTenantId: _tenant, asOf: _asOf, ...found } = value;
  const count = listOf(found.tables).length + listOf(found.calculations).length;
  return execution(
    authority,
    {
      ...found,
      scope: names.length
        ? "Sólo nombres pedidos y autorizados."
        : "Catálogo parcial por relevancia. Describe hasta cinco tablas y seis cálculos. Los demás nombres llegan hasta las posiciones 35 y 30.",
    },
    count,
    false,
  );
}

export async function executeQueryData(
  call: AgentToolCall,
  authority: AgentAuthority,
  signedClient: AgentRpcClient | undefined,
  signal: AbortSignal,
  context: AgentToolExecutionContext | undefined,
): Promise<AgentToolExecution> {
  if (!signedClient || !context?.lease) return unanswered(authority);
  const { sql, limit } = call.arguments;
  const pageSize = typeof limit === "number" ? Math.min(Math.max(1, limit), MAX_ROWS) : 50;
  const check = await checkDataQuery(typeof sql === "string" ? sql : "");
  if (!check.ok) return retry(authority, check.reason);

  const value = await answered(
    () =>
      signedClient.rpc(
        "assistant_query_data_v2",
        {
          p_tenant_id: authority.tenantId,
          p_actor_user_id: authority.userId,
          p_authority_fingerprint: authority.authorityFingerprint,
          p_run_id: context.runId,
          p_lease_token: context.lease!.leaseToken,
          p_fence_token: context.lease!.fenceToken,
          p_query: check.sql,
          p_tables: check.relations,
          p_calculations: check.calculations,
          p_limit: pageSize,
        },
        AbortSignal.any([signal, AbortSignal.timeout(12_000)]),
      ),
    signal,
  );
  switch (value?.status) {
    case "ok": {
      const rows = listOf(value.rows).filter(isObject);
      // Después de compactar ya no hay claves en cada fila.
      context?.searchPrivacy?.rememberQuery(rows, check);
      return {
        ...execution(
          authority,
          {
            status: "ok",
            ...compact(rows),
            more: value.more === true,
            scope: {
              limit: pageSize,
              maxBytes: 24000,
              covers: "Resultado del SELECT. more sólo detecta recortes posteriores al propio SQL.",
            },
          },
          rows.length,
          value.more === true,
        ),
        dataRead: {
          sources: [...check.relations, ...check.calculations],
          orderedGroups: check.orderedGroups,
        },
      };
    }
    case "unknown_name":
      return retry(
        authority,
        `no existe o no se puede consultar: ${
          textList(value.names).join(", ")
        }. Busca el nombre con explore_data`,
      );
    case "sql_error":
      return retry(
        authority,
        [value.message, value.hint].filter((part) => typeof part === "string" && part).join(". "),
      );
    case "too_big":
      return retry(
        authority,
        "pide demasiado trabajo: filtra por fecha, junta las tablas por su llave o cuenta en vez de listar",
      );
    case "too_wide":
      return retry(
        authority,
        "una sola fila pesa demasiado: elige menos columnas o resume el texto",
      );
    case "too_slow":
      return retry(authority, "se pasó de los 8 segundos: filtra más o pártela en dos");
    default:
      return unanswered(authority);
  }
}

/// Las columnas una vez y las filas como listas: con 50 filas pesa menos de la mitad.
function compact(rows: readonly JsonObject[]): JsonObject {
  const columns = [...new Set(rows.flatMap((row) => Object.keys(row)))];
  return {
    columns,
    rows: rows.map((row) => columns.map((column) => row[column] ?? null)),
  };
}

async function answered(
  ask: () => Promise<unknown>,
  signal: AbortSignal,
): Promise<JsonObject | undefined> {
  try {
    const value = await ask();
    return isObject(value) ? value : undefined;
  } catch (error) {
    if (signal.aborted) throw signal.reason ?? error;
    return undefined;
  }
}

/// Algo que el modelo puede corregir. No es una fuente caída: la respuesta sigue.
export function retry(authority: AgentAuthority, reason: string): AgentToolExecution {
  return {
    ...execution(authority, { status: "retry", reason }, 0, false, "unavailable"),
    succeeded: false,
    failureCode: "tool_arguments_invalid",
  };
}

function unanswered(authority: AgentAuthority): AgentToolExecution {
  return {
    ...execution(
      authority,
      {
        status: "unavailable",
        reason: "la base no respondió esta consulta: prueba una más simple u otra herramienta",
      },
      0,
      false,
      "unavailable",
    ),
    succeeded: false,
    failureCode: "tool_source_unavailable",
  };
}

function execution(
  authority: AgentAuthority,
  output: JsonObject,
  resultCount: number,
  hasMore: boolean,
  status?: AgentToolResultEnvelope["status"],
): AgentToolExecution {
  const outputText = JSON.stringify(output);
  return {
    result: {
      authorityTenantId: authority.tenantId,
      asOf: new Date().toISOString(),
      status: status ?? (resultCount > 0 ? "success" : "verifiedEmpty"),
      // Las filas las lee el modelo; las tarjetas salen de las herramientas que traen referencias.
      items: [],
      resultCount,
      hasMore,
      totalMatches: resultCount,
    },
    outputText,
    outputBytes: new TextEncoder().encode(outputText).byteLength,
    succeeded: true,
  };
}

function textList(value: JsonValue | undefined): string[] {
  return listOf(value).filter((item): item is string => typeof item === "string" && !!item.trim())
    .map((item) => item.trim());
}

function listOf(value: JsonValue | undefined): readonly JsonValue[] {
  return Array.isArray(value) ? value : [];
}

function isObject(value: unknown): value is JsonObject {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}
