/// Cada llamada a Claude que atiende este traductor (borradores de correo,
/// documentos, fichas de proveedor, cartola) se anota con su costo exacto en
/// `ai_usage_events`. Así el medidor de créditos del asistente cuenta todo lo
/// que gasta el ERP y no sólo el chat: hasta el 2026-12-04 estas llamadas no
/// quedaban en ninguna parte.
///
/// Anotar nunca rompe la respuesta: si la base no contesta, queda un aviso en
/// la bitácora de la función y la persona recibe su resultado igual.
import {
  claudeCostMicrousd,
  claudeTokenUsage,
  isPricedClaudeModel,
} from "../_shared/claude_pricing.ts";

/// La fuente con que el medidor separa este gasto del chat y de los chats de
/// WhatsApp («Correos, documentos y fichas» en la app).
export const USAGE_SOURCE = "erp_tasks";

/// Qué parte de la app preguntó: los mismos códigos de `AiTask`
/// (`lib/shared/services/gemini_proxy_service.dart`). Lo cuida `usage_ledger_test.ts`.
export const appTasks = [
  "aliexpress_listing",
  "app_assistant",
  "bank_statement",
  "job_text",
  "mail_reply",
  "order_shipment",
  "product_match",
  "product_name",
  "product_photo",
  "product_text",
  "supplier_specs",
] as const;

/// La tarea que manda la app, o `app_other` si es una versión que todavía no la dice
/// (hasta la 1.27.0) o no se reconoce.
export function appTask(value: unknown): string {
  return appTasks.find((task) => task === value) ?? "app_other";
}

export interface UsageLedgerArgs {
  p_user_id: string;
  p_source: string;
  p_model: string;
  p_input_tokens: number;
  p_cache_read_tokens: number;
  p_cache_write_5m_tokens: number;
  p_cache_write_1h_tokens: number;
  p_output_tokens: number;
  p_cost_microusd: number;
  p_task: string;
}

/// Lo que se anota de una respuesta de Claude, o null si su modelo no tiene
/// precio publicado (un costo no se inventa).
export function usageLedgerArgs(
  userId: string,
  requestedModel: string,
  message: Record<string, unknown>,
  task: string,
): UsageLedgerArgs | null {
  const model = typeof message.model === "string" && isPricedClaudeModel(message.model)
    ? message.model
    : requestedModel;
  const tokens = claudeTokenUsage(message.usage);
  const cost = claudeCostMicrousd(model, tokens);
  if (cost === null) return null;
  return {
    p_user_id: userId,
    p_source: USAGE_SOURCE,
    p_model: model,
    p_input_tokens: tokens.inputTokens,
    p_cache_read_tokens: tokens.cacheReadTokens,
    p_cache_write_5m_tokens: tokens.cacheWrite5mTokens,
    p_cache_write_1h_tokens: tokens.cacheWrite1hTokens,
    p_output_tokens: tokens.outputTokens,
    p_cost_microusd: cost,
    p_task: task,
  };
}

export type UsageRpc = (
  fn: string,
  args: Record<string, unknown>,
) => PromiseLike<{ error: unknown }>;

/// Anota y nunca lanza.
export async function recordUsage(rpc: UsageRpc, args: UsageLedgerArgs): Promise<boolean> {
  try {
    const { error } = await rpc("ai_usage_record_v1", { ...args });
    if (!error) return true;
  } catch (_) {
    // Cae al aviso de abajo.
  }
  console.warn("[GEMINI-PROXY] Claude usage was not recorded");
  return false;
}

/// Claude se detuvo por plata en una tarea del ERP: la base avisa al dueño
/// (`ai_claude_stopped_v1`, una vez al día por motivo). Anota y nunca lanza:
/// la persona ya recibe su mensaje con el código.
export async function recordStop(
  rpc: UsageRpc,
  userId: string,
  stop: "credit_exhausted" | "spend_limit_reached",
): Promise<boolean> {
  try {
    const { error } = await rpc("ai_claude_stopped_v1", {
      p_user_id: userId,
      p_stop: stop,
    });
    if (!error) return true;
  } catch (_) {
    // Cae al aviso de abajo.
  }
  console.warn("[GEMINI-PROXY] Claude stop was not recorded");
  return false;
}
