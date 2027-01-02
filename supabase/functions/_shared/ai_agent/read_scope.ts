import type { AgentToolCall, AgentToolResultEnvelope, JsonObject } from "./contracts.ts";
import type { cutMeasures } from "./business_cut.ts";
import type { RpcRead } from "./tool_executor.ts";

// El alcance viaja con el dato (también con cero filas), sólo para la lectura
// usada. La lista de RPC tipa este contrato. Una nueva lectura debe declarar
// qué población cuenta, en qué fecha y qué parte recorta.
const sales = "Ventas asentadas por emisión, sin borradores, enviadas ni anuladas.";
const payments =
  "Pagos positivos vigentes por fecha de cobro, incluso de anuladas. Excluye borradores y enviadas.";
const monthly =
  "Resultado mensual sobre asientos contabilizados. El mes actual llega hasta hoy. Puede estimar sueldos y arriendo.";
const shifts = "Marcaciones con horas positivas por fecha de entrada.";
const measures = {
  sold: sales,
  net: sales,
  goods: sales,
  margin: sales,
  units: sales,
  tickets: sales,
  collected: payments,
  spent: "Sólo gastos contabilizados por fecha de emisión.",
  bought: "Montos por fecha de factura de compra confirmada, recibida o pagada.",
  jobs:
    "Entradas por creación, sin eliminados ni ventas de mostrador. Los pendientes actuales están en workshopBoard.",
  delivered: "Por entrega, sin eliminados ni ventas de mostrador.",
  hours: shifts,
  wages: shifts + " Horas por tarifa, sin otros costos laborales.",
  result: monthly,
} satisfies Record<typeof cutMeasures[number], string>;

const contacts = "Activos e inactivos por coincidencia de texto, más recientes por actualización.";
const deadline =
  "Por vencimiento y prioridad. week incluye hoy y seis días más. Sin fecha sólo en any.";
const history = "Sólo compras recibidas o pagadas con producto y proveedor identificados.";
const coverage = {
  what_fits:
    "Catálogo del taller hoy, por pieza y lado. matches incluye confirmados y condicionales. in_stock cuenta productos de ese grupo, sin sumar unidades. El resumen omite piezas sin datos ni coincidencias. De hasta 60 por lado se muestran los que hay en stock y hasta 12 más. omitted cuenta opciones sin mostrar. Con productIds también salen los que no van. Una ausencia no descarta el calce.",
  inspect_inventory_schema:
    "Categorías activas. Hasta ocho raíces con descendientes y 40 filas de esquema.",
  search_inventory:
    "Productos activos. Los filtros de stock excluyen los sin control. Totales de todas las coincidencias, incluso en top_n. El costo cubre costedCount y soldRecently son unidades enteras de ventas asentadas en 90 días.",
  rank_purchase_suppliers: history +
    " Por gasto neto. Hasta cinco marcas. Revisa scopeRelaxed y los filtros descartados.",
  rank_basket_suppliers: history +
    " Hasta cinco candidatos por línea. La comparación se limita a esa selección.",
  rank_purchase_candidates:
    "Historial de inventario y consumibles con producto, cantidad positiva y neto no negativo en compras confirmadas, recibidas o pagadas.",
  build_purchase_scenarios:
    "Hasta cinco candidatos por línea, doce proveedores candidatos y tres escenarios. Usa existencias primero salvo external_only.",
  list_stock_needs:
    "Grupos de reposición. to_order incluye sugerencias y complementos. mustOrderCount y mustOrderNet sólo sugerencias positivas. running_out exige consumo habitual y stock bajo o agotado. shelf es revisión visual. surplus es exceso. stockCalendar es del taller entero, sin el filtro. Hasta 10 eventos activos o próximos en el año, 10 pedidos por evento en total y 10 semanas atípicas. due=true ya entra en la sugerencia.",
  list_today:
    "Agenda visible por prioridad. Omite lo postergado, lo reservado a otra persona y avisos de fuentes caídas. Cuenta entradas de agenda, no todos los pendientes del taller.",
  search_shop_manual:
    "Entradas vigentes por relevancia, incluso sin confirmar. Hasta 50 coincidencias y ocho líneas de 500 bytes por entrada.",
  get_business_snapshot:
    "Trabajos activos de la tabla, tareas visibles sin completadas ni canceladas. El horizonte sólo acota próximos vencimientos desde hoy, con atrasos aparte. Stock de inventario activo controlado, sin servicios ni consumibles. Importes de trabajos sólo con acceso a ventas. Verifica el estado de cada fuente y separa cotizaciones.",
  search_workshop_jobs:
    "Con cliente, sin eliminados. active usa la tabla, open el ciclo y any incluye cerrados y anulados. " +
    deadline,
  get_workshop_job_context:
    "Un trabajo sin eliminar con cliente. Una fila por bicicleta vinculada o una sin bicicleta.",
  inspect_diagnosis_schema:
    "Campos de diagnóstico habilitados para la sección. No son diagnósticos de trabajos.",
  search_tasks:
    "Sólo tareas visibles. overdue filtra la fecha, no el estado. status=any incluye completadas y canceladas. " +
    deadline,
  search_customers: contacts,
  search_suppliers: contacts,
  search_sales_invoices:
    "Todas las situaciones por emisión reciente, incluso borradores, enviadas, anuladas y sin saldo. Búsqueda por folio, cliente o estado, sin totales de cobro.",
  search_purchase_invoices:
    "Por fecha de factura. La lista admite todos los estados. matchedCount y matchedTotal cubren el filtro completo, incluidas enviadas, salvo borradores y anuladas si no se buscan expresamente. matchedBalance sólo de confirmadas, recibidas o pagadas.",
  list_incoming_orders:
    "Pedidos abiertos sin recibir y envíos sueltos de los últimos 30 días. Excluye entregas de hace tres días o más. Hasta 40 líneas por pedido aun con captura completa.",
  list_recent_expenses:
    "Por emisión, días del taller hasta hoy inclusive. Los estados de registro, pago y aprobación filtran por separado.",
  analyze_business_result: monthly +
    " Ventas asentadas por emisión. Cobros positivos no eliminados sin filtrar estado de factura. Costos sin registrar de los últimos seis meses. Saldos sólo en primera fila. quotesAwaiting cuenta enviados al día a la espera del cliente. workshopBoard trae los pendientes actuales del taller por separado.",
  cut_business:
    "Total de todo el filtro. El desglose puede agruparse o cortarse. Revisa grupos restantes y período efectivo.",
  check_available_funds:
    "El presupuesto es del mes que corre: compras entre cobros de los meses cerrados y completos de los últimos doce, por lo que entra este mes, menos lo comprado y lo pedido sin factura. No mira el saldo. Lo que viene por pagar, desde hoy hasta el domingo de la quinta semana siguiente. Banco de transferencias y tarjetas recientes. Hasta 40 posiciones de vencimientos compartidas entre listas. Lo que venció y la última cartola todavía no puede traer va descontado en available y nombrado en notOnStatement. Lo no visto pagar se muestra aparte.",
  analyze_cash_and_receivables:
    "Sin borradores ni anuladas. receivablesTotal y openInvoiceCount cubren toda la deuda asentada con saldo positivo reconstruido con pagos, notas de crédito y devoluciones. Vencidas antes de hoy. El horizonte clasifica desde hoy hasta la fecha indicada inclusive. El límite recorta el detalle, primero vencidas. Por cobrar en Facturas sin filtros usa saldos guardados positivos (invoiceListBalance) e incluye sentBalance de enviadas sin confirmar. Muestra ese grupo aparte aunque receivablesSourceStatus sea verifiedEmpty. No sumes estos saldos entre sí.",
  analyze_sales_period:
    "Período inclusivo. Sin borradores ni enviadas. En any, emisión excluye anuladas y cobros incluye sus pagos positivos vigentes. paid incluye saldo no positivo. Totales del filtro completo, sólo cinco clientes destacados.",
  prepare_customer_contact:
    "Por nombre o correo, entre los clientes actualizados más recientemente. Una conversación vinculada por cliente y hasta tres tarjetas para elegir.",
  search_conversations:
    "Hilos visibles con actividad en los días indicados incluido hoy. Busca en metadatos y último mensaje no automático, no en todo el historial. needsReply en clientes de WhatsApp, Instagram y Messenger es la misma regla de Hoy (preguntas de los últimos 6 días sin contestar). En el resto estima por última dirección. Sólo active/pending.",
  read_chats:
    "Mensajes de los chats que puede abrir quien pregunta, en los días indicados. Sin palabras, los últimos 30. Con palabras, los tres que más calzan, con dos antes y seis después. Se busca la palabra, no la idea: prueba otras antes de decir que no se habló. Las fotos y los archivos sólo se nombran. Una nota de voz viene transcrita y puede traer errores.",
  check_supplier_stock:
    "Fuentes habilitadas de proveedores activos seleccionados por historial, tienda o filtro de nombres, hasta cinco archivos y diez fuentes en total. Hasta ocho ofertas por fuente. Una fuente sin respuesta no implica falta de stock.",
  research_public_web:
    "Hasta cinco fuentes públicas seleccionadas. No es un censo. Respeta las limitaciones de la evidencia.",
} satisfies Record<RpcRead | "check_supplier_stock" | "research_public_web", string>;

// Sólo parámetros cerrados, fechas y topes efectivos tras la reparación del
// registro. Nunca reenviar texto libre, referencias traducidas a UUID ni SQL.
const facets = [
  "part",
  "limit",
  "scope",
  "availability",
  "selectionMode",
  "horizon",
  "status",
  "priority",
  "assignee",
  "section",
  "profile",
  "maxSuppliers",
  "relativePeriod",
  "days",
  "months",
  "postingStatus",
  "paymentStatus",
  "approvalStatus",
  "basis",
  "rangeMode",
  "invoiceStatus",
  "startDate",
  "endDate",
  "measure",
  "by",
  "split",
  "start",
  "end",
  "compare",
  "channel",
  "contextType",
  "unreadOnly",
  "needsReplyOnly",
];

export function readScope({ name, arguments: args }: AgentToolCall): JsonObject | undefined {
  if (!Object.hasOwn(coverage, name)) return;
  let covers = coverage[name as keyof typeof coverage];
  if (name === "cut_business") {
    covers = measures[args.measure as keyof typeof measures] + " " + covers;
  }
  const scope: JsonObject = { covers };
  for (const key of facets) {
    if (args[key] != null) scope[key] = args[key];
  }
  if (name === "search_inventory" && args.sort) scope.sort = args.sort;
  if (typeof args.query === "string" && args.query.trim()) scope.textFilter = true;
  for (
    const key of [
      "brand",
      "productIds",
      "category",
      "suppliers",
      "filters",
      "technicalPredicates",
      "operationalPredicates",
    ]
  ) {
    const value = args[key];
    if (Array.isArray(value) ? value.length : value) {
      scope[key] = Array.isArray(value) ? value.length : true;
    }
  }
  return scope;
}

export function isPartialRead(name: string, result: AgentToolResultEnvelope): boolean {
  // Un detalle recortado puede acompañar un verdadero total de la fuente.
  if (
    name === "list_today" || name === "search_workshop_jobs" || name === "get_workshop_job_context"
  ) return true;
  return (result.hasMore || result.totalMatches > result.resultCount) &&
    ![
      "search_inventory",
      "search_purchase_invoices",
      "analyze_cash_and_receivables",
      "cut_business",
      "list_stock_needs",
    ].includes(name);
}
