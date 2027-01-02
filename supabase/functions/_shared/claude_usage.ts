/// Cada llamada a Claude queda anotada con lo que costó y con la tarea que la hizo.
/// Es el único que escribe `ai_usage_events`: antes eran once copias y ninguna decía de
/// quién era el gasto (2026-12-30: con el tope del mes encima hubo que preguntar quién
/// había hecho 18 llamadas en una hora).
///
/// Las que guardan su corrida en una tabla propia (el asistente, Claude en los chats, las
/// pruebas de un modelo) anotan ahí su costo, y el traductor de la app lo hace por
/// `ai_usage_record_v1`. `private.ai_claude_calls` (20261231340000) las junta todas: de ahí
/// salen el medidor del mes y el gasto por tarea y por día (`just db-claude`).
///
/// Una función nueva que llama a Claude agrega aquí su tarea. Lo cuida
/// `claude_usage_test.ts`: falla si una función no dice dónde anota lo que gasta.

import { claudeCostMicrousd, type ClaudeTokenUsage, claudeTokenUsage } from "./claude_pricing.ts";

export const claudeTasks = [
  /// Dónde está en AliExpress lo que falta comprar.
  "aliexpress_search",
  /// Qué producto es cada cosa que llegó de una compra.
  "aliexpress_names",
  /// Los cupones de la campaña.
  "aliexpress_coupons",
  /// Qué ve la cámara al ingresar una bici.
  "bike_camera_look",
  /// Los datos de una bici, de sus fotos.
  "bike_intake_read",
  /// Con qué piezas viene, para su imagen de catálogo.
  "bike_portrait",
  /// El comprobante que llega por correo con un pedido de la tienda.
  "mail_receipt_read",
  /// La ficha técnica de un producto.
  "product_sheet_read",
  /// Qué marcas calzan en cada cosa que falta, y cómo se busca.
  "purchase_concepts",
  /// La compra de AliExpress decidida entera.
  "purchase_plan",
  /// Una búsqueda que el buscador no entendió.
  "search_interpret",
  /// Un presupuesto que «Hoy» deja preparado.
  "today_prepare",
  /// Lo que se le dice a «Hoy».
  "today_say",
  /// El comprobante que se comparte desde el teléfono.
  "transfer_receipt_read",
] as const;
export type ClaudeTask = typeof claudeTasks[number];

/// Un cliente de Supabase con la llave de servicio: nadie más puede escribir ahí.
export interface ClaudeUsageDb {
  // deno-lint-ignore no-explicit-any
  from(table: string): any;
}

export interface ClaudeUsage {
  task: ClaudeTask;
  tenantId: string;
  /// La persona que la pidió, o `null` si partió sola. Con eso se separa lo que gasta el
  /// taller de lo que se prueba desde su cuenta general (20261231341000).
  askedBy: string | null;
  model: string;
  /// El `usage` de la respuesta tal como llega.
  usage?: unknown;
  /// O los tokens ya contados.
  tokens?: ClaudeTokenUsage;
  /// El costo ya sumado, cuando una fila junta varias llamadas.
  microusd?: number;
  /// Lo que se paga aparte de los tokens, como las búsquedas en internet.
  extraMicrousd?: number;
}

/// De quién es una sesión. Sólo con una que la base ya aceptó: aquí se lee, no se comprueba.
export function sessionPerson(authorization: string): string | null {
  const claims = /^Bearer\s+[\w-]+\.([\w-]+)\./iu.exec(authorization)?.[1] ?? "";
  try {
    const { sub } = JSON.parse(atob(claims.replaceAll("-", "+").replaceAll("_", "/")));
    return typeof sub === "string" && /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/iu.test(sub)
      ? sub
      : null;
  } catch (_) {
    return null;
  }
}

/// Anota y nunca lanza: si la base no contesta queda un aviso en el registro de la función
/// y quien pidió la tarea recibe su resultado igual. Falso si no quedó anotada.
export async function recordClaudeUsage(db: ClaudeUsageDb, call: ClaudeUsage): Promise<boolean> {
  const tokens = call.tokens ?? claudeTokenUsage(call.usage);
  const cost = call.microusd ?? claudeCostMicrousd(call.model, tokens);
  // Un modelo sin precio publicado: un costo no se inventa.
  if (cost === null) return missing(call.task, "without_price");
  try {
    const { error } = await db.from("ai_usage_events").insert({
      tenant_id: call.tenantId,
      actor_user_id: call.askedBy,
      source: "erp_tasks",
      task: call.task,
      model: call.model,
      input_tokens: tokens.inputTokens,
      cache_read_tokens: tokens.cacheReadTokens,
      cache_write_5m_tokens: tokens.cacheWrite5mTokens,
      cache_write_1h_tokens: tokens.cacheWrite1hTokens,
      output_tokens: tokens.outputTokens,
      cost_microusd: cost + (call.extraMicrousd ?? 0),
    });
    return error ? missing(call.task, error.code ?? "rejected") : true;
  } catch (_) {
    return missing(call.task, "unreachable");
  }
}

function missing(task: ClaudeTask, why: string): false {
  console.warn(`[CLAUDE-USAGE] ${task} was not recorded: ${why}`);
  return false;
}
