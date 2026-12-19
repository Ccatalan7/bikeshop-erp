import type {
  AgentAuthority,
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
      "Qué hay guardado en el ERP sobre un tema, para consultarlo después con query_data: las tablas, con sus columnas, los valores que acepta cada una y a qué apunta (→), y los cálculos que el ERP ya hace. Un cálculo da lo mismo que la persona ve en la pantalla: si contesta la pregunta, va antes que rehacer la cuenta con tablas. En `words` van palabras sueltas del tema, en español y en inglés, porque los nombres están en inglés («consumible», «consumable», «compra», «purchase»). En `names` van nombres exactos que quieras ver completos.",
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
            "Qué estás averiguando, para mostrarlo mientras corre: «Contando los diagnósticos pendientes».",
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
  " AVERIGUAR POR TU CUENTA: con explore_data y query_data puedes contestar cualquier pregunta" +
  " sobre los datos del taller. Si otra herramienta contesta exacto lo que preguntaron, úsala. Si" +
  " ninguna calza, o la que probaste falló, volvió vacía o cuenta otra cosa, averígualo en la" +
  " base: mira qué hay sobre el tema, consulta, lee el resultado y vuelve a consultar hasta" +
  " tener la respuesta. Nunca digas que el taller no lleva un dato, que no lo tienes o que no se" +
  " puede sin haberlo buscado así; report_capability_gap es para una acción que no existe, no" +
  " para un dato que falta encontrar. Contesta lo que sirve para actuar: si son pocos, cuáles" +
  " son —número, de quién, cuánto—, y si te falta saberlo, consúltalo en esta misma respuesta;" +
  " no digas que no pudiste ver algo que no buscaste." +
  " Antes de contestar comprueba que la cuenta sea la que" +
  " pidieron: documentos anulados o en borrador, trabajos de prueba, con o sin IVA, el período, y" +
  " filas repetidas al juntar tablas. Si el número sorprende, contrástalo con otra consulta. Una" +
  " palabra con más de un sentido («el que más compramos»: en unidades, en plata o en veces) se" +
  " contesta con el sentido más probable, dicho en la respuesta, y con el otro si cambia el" +
  " resultado. Los nombres de tablas, columnas y códigos son tuyos: en la respuesta van las" +
  " palabras del taller.";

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
  return execution(authority, found, count, false);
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
          p_limit: typeof limit === "number" ? Math.min(Math.max(1, limit), MAX_ROWS) : 50,
        },
        AbortSignal.any([signal, AbortSignal.timeout(12_000)]),
      ),
    signal,
  );
  switch (value?.status) {
    case "ok": {
      const rows = listOf(value.rows).filter(isObject);
      return execution(
        authority,
        { status: "ok", ...compact(rows), more: value.more === true },
        rows.length,
        value.more === true,
      );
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
function retry(authority: AgentAuthority, reason: string): AgentToolExecution {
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
