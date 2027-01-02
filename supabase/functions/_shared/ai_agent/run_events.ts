import type { JsonObject } from "./contracts.ts";
import { dataQueryLabel, QUERY_DATA_TOOL_NAME } from "./data_tools.ts";

/// Lo que la respuesta va contando mientras se arma (2026-12-05).
///
/// El dueño: «no se siente como usar cualquier agente de IA». Hasta ese día la
/// app esperaba en silencio hasta la respuesta entera —a veces medio minuto
/// con una búsqueda en internet—. Ahora el servidor cuenta qué está haciendo y
/// manda el texto a medida que el modelo lo escribe. Nada de esto se guarda ni
/// manda sobre la respuesta: la respuesta final, la misma de siempre, la
/// reemplaza entera al llegar.
export interface AgentRunEvents {
  /// Qué está haciendo ahora, en palabras del taller.
  status(label: string): void;
  /// Un trozo del texto que el modelo está escribiendo.
  text(delta: string): void;
  /// El texto mandado hasta aquí ya no sirve: un reintento, o un turno que
  /// terminó pidiendo herramientas en vez de contestar.
  reset(): void;
  /// Un pedido a la app (2026-12-13): algo que sólo ella puede hacer, como
  /// leer el portal de un proveedor en el navegador del ERP. No espera
  /// respuesta: quien pide recoge el resultado donde la app lo deja.
  clientTool?(request: AgentClientToolRequest): void;
}

export interface AgentClientToolRequest {
  id: string;
  tool: string;
  input: Record<string, unknown>;
}

export const THINKING_STATUS = "Pensando…";
const DEFAULT_TOOL_STATUS = "Revisando el ERP…";

/// Qué decir mientras corre cada herramienta. Lo escribe el servidor: es texto
/// fijo, sin datos de nadie.
const TOOL_STATUS: Readonly<Record<string, string>> = Object.freeze({
  research_public_web: "Buscando en internet…",
  search_inventory: "Revisando el inventario…",
  inspect_inventory_schema: "Revisando el inventario…",
  read_fitment_guide: "Consultando la guía de compatibilidad…",
  what_fits: "Viendo qué repuestos le sirven a la bici…",
  list_stock_needs: "Revisando lo que no puede faltar…",
  analyze_sales_period: "Revisando las ventas…",
  search_sales_invoices: "Revisando las ventas…",
  analyze_business_result: "Sacando la cuenta del mes…",
  cut_business: "Sacando las cuentas…",
  check_available_funds: "Viendo cuánto hay y qué viene…",
  analyze_cash_and_receivables: "Revisando la caja y lo por cobrar…",
  search_purchase_invoices: "Revisando compras y gastos…",
  list_incoming_orders: "Revisando lo que viene en camino…",
  list_recent_expenses: "Revisando compras y gastos…",
  search_customers: "Buscando clientes…",
  search_suppliers: "Buscando proveedores…",
  search_workshop_jobs: "Revisando el taller…",
  get_workshop_job_context: "Revisando el taller…",
  inspect_diagnosis_schema: "Revisando el taller…",
  search_tasks: "Revisando las tareas…",
  search_conversations: "Revisando las conversaciones…",
  read_chats: "Leyendo los chats…",
  get_business_snapshot: "Revisando el negocio…",
  list_today: "Revisando lo de hoy…",
  search_shop_manual: "Revisando el manual del taller…",
  rank_purchase_suppliers: "Comparando proveedores…",
  check_supplier_stock: "Revisando el stock de los proveedores…",
  rank_purchase_candidates: "Comparando proveedores…",
  rank_basket_suppliers: "Comparando proveedores…",
  build_purchase_scenarios: "Comparando proveedores…",
  prepare_supply_request: "Preparando el pedido…",
  prepare_task: "Preparando la tarea…",
  prepare_customer_contact: "Preparando el mensaje…",
  prepare_workshop_item: "Preparando el trabajo…",
  prepare_diagnosis_update: "Preparando el diagnóstico…",
  prepare_problem_report: "Preparando el reporte…",
  prepare_stock_event: "Preparando el evento…",
  explore_data: "Viendo qué hay guardado…",
  query_data: "Buscando en los datos…",
});

/// Al averiguar en la base se dice qué se está averiguando, con las palabras del modelo: es lo que
/// deja seguirle el hilo.
export function agentToolStatusLabel(toolName: string, args?: JsonObject): string {
  return (toolName === QUERY_DATA_TOOL_NAME ? dataQueryLabel(args?.purpose) : undefined) ??
    TOOL_STATUS[toolName] ?? DEFAULT_TOOL_STATUS;
}

/// Un aviso nunca puede romper la respuesta: si quien escucha falla, se deja
/// de avisar y la respuesta sigue.
export function safeRunEvents(events: AgentRunEvents | undefined): AgentRunEvents | undefined {
  if (!events) return undefined;
  let broken = false;
  const guard = (send: () => void) => {
    if (broken) return;
    try {
      send();
    } catch (_) {
      broken = true;
    }
  };
  const clientTool = events.clientTool?.bind(events);
  return {
    status: (label) => guard(() => events.status(label)),
    text: (delta) => guard(() => events.text(delta)),
    reset: () => guard(() => events.reset()),
    ...(clientTool ? { clientTool: (request) => guard(() => clientTool(request)) } : {}),
  };
}
