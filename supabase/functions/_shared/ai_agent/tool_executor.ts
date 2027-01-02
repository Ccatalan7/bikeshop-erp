import { stockCalendarForModel, validStockEvent } from "./stock_events.ts";
import { workshopBoardResult } from "./workshop_board.ts";
import { inventoryCoverageForModel } from "./inventory_coverage.ts";
import { tubeFitForModel } from "./tube_fit.ts";
import { SearchPrivacy } from "./search_privacy.ts";
import { inShopTime } from "./shop_time.ts";
import { readScope } from "./read_scope.ts";
import { fitmentGuide } from "./fitment_guide_data.ts";
import {
  fitArgumentError,
  fitCodes,
  type FitFact,
  fitFamilies,
  MAX_FIT_ROWS,
} from "./tool_registry.ts";
import type {
  AgentAuthority,
  AgentReportContext,
  AgentToolCall,
  AgentToolResultEnvelope,
  JsonObject,
  JsonValue,
} from "./contracts.ts";
import { type AgentRpcClient, SupabaseUserDataError } from "./supabase_user_data.ts";
import {
  type BusinessCut,
  CUT_BUSINESS_TOOL_NAME,
  cutCapability,
  cutDimensions,
  cutMeasures,
  cutResult,
} from "./business_cut.ts";
import {
  executeExploreData,
  executeQueryData,
  EXPLORE_DATA_TOOL_NAME,
  QUERY_DATA_TOOL_NAME,
  retry as retryArguments,
} from "./data_tools.ts";
import {
  type AgentClientToolBridge,
  SUPPLIER_ACCOUNT_SESSION_CAPABILITY,
  SUPPLIER_STORE_BROWSER_TOOL,
} from "./client_tools.ts";
import {
  type AgentPublicResearchClient,
  createPublicResearchRequest,
  type PublicResearchAccounting,
  PublicResearchError,
  type PublicResearchEvidenceCompleteness,
  publicResearchTopic,
  validatePublicResearchArguments,
} from "./public_research.ts";
import {
  canonicalStoreOrigin,
  cleanStoreText,
  isPublicStoreMethod,
  type SupplierStoreOffer,
  type SupplierStoreReader,
  type SupplierStoreReading,
} from "../supplier_catalog/store_reader.ts";

const MAX_TOOL_OUTPUT_BYTES = 48 * 1024;

const workshopViewFields = [
  "jobNumber",
  "customerName",
  "status",
  "priority",
  "arrivalDate",
  "deliveryDeadline",
  "clientRequest",
  "assignedTechnicianName",
] as const;

const businessResultAmountFields = [
  "invoiced",
  "collected",
  "netSales",
  "goodsCost",
  "rent",
  "wages",
  "otherExpenses",
  "result",
  "stockCorrections",
] as const;
const businessResultMonthFields = [
  "month",
  "through",
  "partial",
  "rentSource",
  "wagesSource",
  ...businessResultAmountFields,
] as const;
/// Lo que siempre trae la cuenta de lo disponible, aunque sea cero.
const availableFundsAmountFields = [
  "total",
  "cash",
  "bank",
  "cardsToArrive",
  "takenToBankNotArrived",
  "notOnStatementTotal",
  "available",
  "weeklyWages",
  "monthIncome",
  "monthIncomeExpected",
  "monthBought",
  "monthOrdered",
] as const;
/// El presupuesto del mes: van todos, o ninguno si el taller no tiene historia de compras.
const purchaseBudgetFields = [
  "purchaseShare",
  "monthBudget",
  "monthLeft",
  "nextMonthBudget",
] as const;
/// El estado de los libros: lo trae sólo la primera fila, el mes que corre.
const businessResultBookFields = [
  "invoicedSamePointLastMonth",
  "collectedSamePointLastMonth",
  "unbookedCosts",
  "bankStatementThrough",
  "lastCardDepositOn",
  "cardDepositsPending",
  "owedByBikesInWorkshop",
  "quotesAwaiting",
  "quotesAwaitingAmount",
  "idleStockProducts",
  "idleStockCost",
] as const;
export type RpcRead = Exclude<
  keyof typeof toolContracts,
  | "prepare_task"
  | "prepare_stock_event"
  | "prepare_problem_report"
  | "prepare_diagnosis_update"
  | "prepare_workshop_item"
  | "prepare_supply_request"
>;
const toolContracts = {
  what_fits: {
    rpc: "bike_fit_board_v1",
    parameters: fitParameters,
    fields: [], // La lectura devuelve un tablero anidado, no filas de assistant_*.
  },
  inspect_inventory_schema: {
    // v3 publica `entityId` con la identidad de la categoría que el inspector
    // ya resolvía. El proyector la convierte en una `categoryRef` opaca del
    // turno y quita el UUID: el modelo nunca lo ve.
    rpc: "assistant_inspect_inventory_schema_v3",
    parameters: inventorySchemaInspectionParameters,
    fields: [
      "entityId",
      "kind",
      "category",
      "categoryPath",
      "technicalFamily",
      "field",
      "label",
      "dataType",
      "unit",
      "operators",
      "allowedValues",
      "productCount",
      "populatedCount",
    ],
    maxItems: 40,
  },
  search_inventory: {
    rpc: "assistant_search_inventory_v10",
    parameters: inventorySearchParameters,
    fields: [
      "entityId",
      "name",
      "sku",
      "brand",
      "category",
      "price",
      // Costo y margen: sin ellos «¿cuál me deja más margen?» era una carencia
      // declarada teniendo el dato en la misma fila.
      "cost",
      "marginPercent",
      // Cuánto se movió en 90 días: lo que separa el stock que rota del que
      // lleva meses parado.
      "soldRecently",
      "stock",
      "minimumStock",
      "availability",
      "tracksInventory",
      "location",
      "technicalMatch",
      "technicalSpecs",
      "matchedCount",
      "trackedCount",
      "totalStock",
      "inventoryRetailValue",
      // A precio de venta y a costo son dos preguntas distintas: lo que vale
      // si se vende todo, y la plata que está inmovilizada.
      "inventoryCostValue",
      "costedCount",
      "averagePrice",
      "minimumPrice",
      "maximumPrice",
    ],
  },
  rank_basket_suppliers: {
    rpc: "assistant_rank_basket_suppliers_v1",
    parameters: basketSupplierParameters,
    fields: [
      "entityId",
      "rank",
      "supplierName",
      // Cuántas líneas de la lista cubre: es la respuesta a «¿a uno solo o lo
      // reparto?», y no se deduce de los porcentajes por línea.
      "coveredNeeds",
      "totalNeeds",
      "coveredList",
      // Las coincidencias ampliadas son sugerencias, no cobertura. Viajan en
      // campos propios para que el modelo no complete una línea exacta con una
      // medida o especificación distinta.
      "approximateNeeds",
      "approximateList",
      "coverageSemantics",
      // La decisión de repartir, ya calculada en la base. Sólo la fila de
      // rango 1 la trae poblada.
      "missingList",
      "complementSupplierName",
      "complementCoversList",
      "averageSharePercent",
      "landedSpendNet",
      "lastPurchaseAt",
      "daysSinceLastPurchase",
      "brands",
      "supplierWebsite",
      "hasPortalAccount",
      "supplierCity",
      "salesRepPhone",
      "salesRepEmail",
      "supplierAvailability",
    ],
  },
  rank_purchase_suppliers: {
    rpc: "assistant_rank_purchase_suppliers_v1",
    parameters: supplierRankingParameters,
    fields: [
      "entityId",
      "rank",
      "supplierName",
      // La respuesta a «a quién le compramos esto»: la concentración del
      // gasto, no la cobertura del catálogo.
      "spendSharePercent",
      "landedSpendNet",
      "purchaseLines",
      "purchaseInvoices",
      "distinctProducts",
      "purchasedUnits",
      // **Las dos, y la base primero.** Desde que el eje por defecto es «sin
      // flete», el costo comparable entre proveedores es el base; el aterrizado
      // queda para explicar la diferencia. La RPC ya publicaba `base` y esta
      // lista no lo declaraba, y como `validateEnvelope` exige claves EXACTAS,
      // una clave de más no se ignora: bota cada fila y descarta el sobre
      // entero. Resultado medido el 2026-08-24: `rank_purchase_suppliers`
      // —la herramienta de «a quién le compramos X»— fallaba SIEMPRE con
      // `tool_source_unavailable` con la base respondiendo `status: success`,
      // y el asistente sólo contestaba porque el modelo se replegaba a
      // `rank_basket_suppliers`. Al agregar un campo a una RPC del asistente,
      // se agrega aquí en la misma tarea.
      "averageBaseUnitCostNet",
      "averageLandedUnitCostNet",
      "lastPurchaseAt",
      "daysSinceLastPurchase",
      "brands",
      "gamaMix",
      "requestedGamaLines",
      "supplierWebsite",
      "hasPortalAccount",
      "supplierCity",
      "salesRepName",
      "salesRepPhone",
      "salesRepEmail",
      // Qué se soltó para poder contestar. El servidor baja escalones cuando
      // la frase no calza literalmente —suelta el texto que no reconoce, la
      // medida sin cobertura, o la exigencia de que estén TODAS las palabras—.
      // Sin estos campos el modelo presentaría como literal una respuesta que
      // se ensanchó, que es la forma más silenciosa de mentir.
      "scopeRelaxed",
      "droppedWords",
      "droppedFilters",
      // Cuánta historia sostiene el porcentaje. Sin esto el modelo presenta
      // un 100% de tres líneas con la misma seguridad que uno de trescientas.
      "evidencePurchaseLines",
      "evidenceSuppliers",
      "evidenceProductsMatched",
      "concentrationScore",
      "supplierAvailability",
    ],
  },
  rank_purchase_candidates: {
    rpc: "assistant_rank_purchase_candidates_v1",
    parameters: purchaseRankingParameters,
    fields: [
      "entityId",
      "rank",
      "rankingProfile",
      "rankingVersion",
      "rankingScore",
      "productName",
      "productSku",
      "brand",
      "category",
      "supplierName",
      "supplierWebsite",
      "supplierLocation",
      "isConfirmedLocal",
      "supplierAvailability",
      "currency",
      "latestBaseUnitCostNet",
      "latestAllocatedFreightNet",
      "latestLandedUnitCostNet",
      "catalogSalePriceGross",
      "catalogSalePriceNet",
      "projectedUnitGrossProfit",
      "projectedGrossMarginRatio",
      "purchaseCount",
      "purchasedUnits",
      "lastPurchaseAt",
      "evidenceAgeDays",
      "evidenceQuality",
      "freightEvidence",
      "economyScore",
      "historyScore",
      "recencyScore",
      "stabilityScore",
      "evidenceScore",
    ],
  },
  build_purchase_scenarios: {
    rpc: "assistant_build_purchase_scenarios_v1",
    parameters: purchaseScenarioParameters,
    fields: [
      "scenarioKey",
      "kind",
      "label",
      "coverageLineCount",
      "externalCoverageLineCount",
      "totalLineCount",
      "externalLineCount",
      "complete",
      "supplierCount",
      "historicalSubtotals",
      "supplierAvailability",
      "freightAssumption",
      "lines",
      "explanationCodes",
    ],
    maxItems: 3,
  },
  prepare_supply_request: {
    rpc: "assistant_prepare_supply_request_v3",
    parameters: supplyRequestParameters,
    fields: [
      "entityId",
      "lineRef",
      "description",
      "productName",
      "productSku",
      "identityState",
      "quantity",
      "unit",
      "technicalPredicates",
      "preference",
      "clarification",
      "clarificationRequired",
      "clarificationPrompts",
      "profile",
    ],
    maxItems: 8,
  },
  list_stock_needs: {
    rpc: "assistant_list_stock_needs_v1",
    parameters: (args: JsonObject) => ({
      p_query: normalizedOptionalQuery(args.query),
      p_scope: args.scope,
      p_limit: args.limit,
    }),
    fields: [
      "need",
      "group",
      "detail",
      "orderUnits",
      "orderNet",
      "product",
      "supplierName",
      "mustOrderCount",
      "mustOrderNet",
    ],
    maxItems: 20,
  },
  list_today: {
    rpc: "assistant_list_today_v2",
    parameters: (args: JsonObject) => ({ p_limit: args.limit }),
    fields: ["part", "what"],
    maxItems: 20,
  },
  search_shop_manual: {
    rpc: "assistant_search_shop_manual_v1",
    parameters: (args: JsonObject) => ({ p_query: args.query, p_limit: args.limit }),
    fields: ["entityId", "area", "title", "body", "why", "saidBy", "saidOn", "confirmed"],
  },
  get_business_snapshot: {
    rpc: "assistant_get_business_snapshot_v3",
    parameters: (args: JsonObject) => ({ p_horizon: args.horizon }),
    // Cada fuente trae sus propias claves: las valida
    // validateBusinessSnapshotEnvelope, no la lista común.
    fields: [],
    maxItems: 3,
  },
  search_workshop_jobs: {
    rpc: "assistant_query_workshop_jobs_v5",
    parameters: workshopQueryParameters,
    fields: [
      "entityId",
      "jobNumber",
      "customerName",
      "status",
      "priority",
      "arrivalDate",
      "deliveryDeadline",
      "clientRequest",
      "assignedTechnicianName",
      "invoiceNumber",
      "bikeSummary",
      "bikeCount",
      "waitingFor",
    ],
  },
  get_workshop_job_context: {
    rpc: "assistant_get_workshop_job_context_v2",
    parameters: (args: JsonObject) => ({ p_job_id: args.jobId }),
    fields: [
      "entityId",
      "jobBikeId",
      "jobNumber",
      "customerName",
      "bikeLabel",
      "jobType",
      "jobStatus",
      "jobUpdatedAt",
      "invoiceId",
      "invoiceNumber",
      "invoiceStatus",
      "diagnosisUpdatedAt",
      "canUpdateDiagnosis",
      "canAddWorkshopItem",
    ],
    maxItems: 10,
  },
  inspect_diagnosis_schema: {
    rpc: "assistant_inspect_diagnosis_schema_v1",
    parameters: (args: JsonObject) => ({ p_section: args.section }),
    fields: [
      "section",
      "field",
      "label",
      "valueType",
      "storedUnit",
      "inputUnits",
      "allowedValues",
      "minimumValue",
      "maximumValue",
    ],
    maxItems: 40,
  },
  search_tasks: {
    rpc: "assistant_query_tasks_v2",
    parameters: taskQueryParameters,
    fields: [
      "entityId",
      "title",
      "status",
      "priority",
      "dueDate",
      "assigneeName",
      "linkedContext",
    ],
  },
  search_customers: {
    rpc: "assistant_search_customers_v1",
    parameters: boundedSearchParameters,
    fields: ["entityId", "name", "isActive", "updatedAt"],
  },
  search_suppliers: {
    rpc: "assistant_search_suppliers_v1",
    parameters: boundedSearchParameters,
    fields: ["entityId", "name", "isActive", "updatedAt"],
  },
  search_sales_invoices: {
    rpc: "assistant_search_sales_invoices_v1",
    parameters: boundedSearchParameters,
    fields: [
      "entityId",
      "invoiceNumber",
      "customerName",
      "status",
      "date",
      "dueDate",
      "total",
      "balance",
    ],
  },
  search_purchase_invoices: {
    rpc: "assistant_search_purchase_invoices_v1",
    parameters: (args: JsonObject) => ({
      p_query: args.query,
      p_limit: args.limit,
      p_relative_period: args.relativePeriod,
    }),
    fields: [
      "entityId",
      "invoiceNumber",
      "supplierName",
      "status",
      "date",
      "dueDate",
      "total",
      "balance",
      "matchedCount",
      "matchedTotal",
      "matchedBalance",
      "periodStart",
      "periodEnd",
    ],
  },
  list_incoming_orders: {
    rpc: "assistant_list_incoming_orders_v1",
    parameters: (args: JsonObject) => ({ p_limit: args.limit }),
    fields: [
      "entityId",
      "supplierName",
      "orderNumber",
      "state",
      "orderedOn",
      "shippedOn",
      "arrivedOn",
      "expectedOn",
      "expectedBy",
      "carrier",
      "freightNumber",
      "freightDue",
      "total",
      "purchaseRegistered",
      "noNewsForAMonth",
      "linesComplete",
      "lineCount",
      "lines",
    ],
  },
  list_recent_expenses: {
    rpc: "assistant_list_recent_expenses_v1",
    parameters: (args: JsonObject) => ({
      p_query: normalizedOptionalQuery(args.query),
      p_days: args.days,
      p_posting_status: args.postingStatus,
      p_payment_status: args.paymentStatus,
      p_approval_status: args.approvalStatus,
      p_limit: args.limit,
    }),
    fields: [
      "entityId",
      "expenseNumber",
      "category",
      "issueDate",
      "dueDate",
      "postingStatus",
      "paymentStatus",
      "approvalStatus",
      "currency",
      "totalAmount",
      "amountPaid",
      "balance",
    ],
  },
  analyze_business_result: {
    rpc: "assistant_business_result_v2",
    parameters: (args: JsonObject) => ({ p_months: args.months }),
    fields: [...businessResultMonthFields, ...businessResultBookFields],
    maxItems: 6,
  },
  cut_business: {
    rpc: "assistant_cut_business_v1",
    parameters: (args: JsonObject) => ({
      p_measure: args.measure,
      p_by: args.by,
      p_split: args.split,
      p_start: args.start,
      p_end: args.end,
      p_filters: args.filters,
      p_compare: args.compare,
      p_limit: args.limit,
    }),
    fields: [],
    maxItems: 1,
  },
  check_available_funds: {
    // v2 (2026-12-29): una compra se juzga con el presupuesto del mes, no con el saldo.
    // v3 (2026-12-29): lo que la cartola todavía no puede traer va descontado, como en la app.
    rpc: "assistant_available_funds_v3",
    parameters: (args: JsonObject) => ({ p_spend: args.spend }),
    fields: [
      ...availableFundsAmountFields,
      ...purchaseBudgetFields,
      "cashCountedOn",
      "bankStatementThrough",
      "month",
      "purchasesByMonth",
      "season",
      "coming",
      "notOnStatement",
      "notSeenPaid",
      "spend",
      "spendState",
      "spendLeaves",
    ],
    maxItems: 1,
  },
  analyze_cash_and_receivables: {
    // v3 (2026-12-15): lo que la máquina de tarjetas aún no deposita va aparte.
    rpc: "assistant_analyze_cash_and_receivables_v4",
    parameters: (args: JsonObject) => ({
      p_horizon: args.horizon,
      p_limit: args.limit,
    }),
    fields: [],
    maxItems: 9,
  },
  analyze_sales_period: {
    // v2 (2026-12-05): trae también la otra base del período, `otherBasis*`.
    // v3 (2026-12-16): la forma del período para dibujarlo y el anterior a la
    // misma altura.
    rpc: "assistant_analyze_sales_period_v3",
    parameters: (args: JsonObject) => ({
      p_basis: args.basis,
      p_range_mode: args.rangeMode,
      p_relative_period: args.relativePeriod,
      p_start_date: args.startDate,
      p_end_date: args.endDate,
      p_invoice_status: args.invoiceStatus,
    }),
    fields: [
      "basis",
      "startDate",
      "endDate",
      "invoiceStatus",
      "invoiceCount",
      "eventCount",
      "totalAmount",
      "averagePerInvoice",
      "highestInvoiceId",
      "highestInvoiceNumber",
      "highestInvoiceCustomerName",
      "customerCount",
      "topCustomerName",
      "topCustomerAmount",
      "topCustomerInvoiceCount",
      "topCustomers",
      "highestInvoiceTotal",
      "highestPeriodAmount",
      "otherBasis",
      "otherBasisInvoiceCount",
      "otherBasisEventCount",
      "otherBasisTotalAmount",
      "previousStartDate",
      "previousEndDate",
      "previousTotalAmount",
      "chart",
      "chartUnit",
      "chartPoints",
    ],
    maxItems: 1,
  },
  prepare_customer_contact: {
    rpc: "assistant_prepare_customer_contact_v1",
    parameters: (args: JsonObject) => ({
      p_query: args.query,
      p_limit: args.limit,
    }),
    fields: [
      "entityId",
      "customerName",
      "conversationId",
      "channel",
      "lastInboundAt",
      "windowOpen",
      "hasContactPhone",
      "contactMode",
      "businessName",
    ],
    maxItems: 5,
  },
  search_conversations: {
    rpc: "assistant_search_conversations_v1",
    parameters: (args: JsonObject) => ({
      p_query: normalizedOptionalQuery(args.query),
      p_channel: args.channel,
      p_status: args.status,
      p_context_type: args.contextType,
      p_unread_only: args.unreadOnly,
      p_needs_reply_only: args.needsReplyOnly,
      p_days: args.days,
      p_limit: args.limit,
    }),
    fields: [
      "entityId",
      "channel",
      "counterpartyType",
      "status",
      "isGroup",
      "contextType",
      "contextEntityId",
      "contextLabel",
      "lastMessageAt",
      "lastMessageType",
      "lastMessageDirection",
      "unreadCount",
      "needsReply",
    ],
  },
  read_chats: {
    rpc: "assistant_read_chats_v1",
    parameters: (args: JsonObject) => ({
      p_person: normalizedOptionalQuery(args.person),
      p_words: args.words,
      p_days: args.days,
      p_limit: args.limit,
    }),
    fields: [
      "entityId",
      "channel",
      "counterpartyType",
      "status",
      "contact",
      "supplierName",
      "contextType",
      "contextEntityId",
      "contextLabel",
      "lastMessageAt",
      "messages",
    ],
    maxItems: 5,
  },
  prepare_task: {
    rpc: "assistant_prepare_task_v1",
    parameters: (args: JsonObject, context?: AgentToolExecutionContext) => {
      if (!context) throw new InvalidToolArguments();
      return {
        p_title: args.title,
        p_description: args.description,
        p_priority: args.priority,
        p_due_at: args.dueAt,
        p_assignee_mode: args.assigneeMode,
        p_assignee_name: args.assigneeName,
        p_run_id: context.runId,
        p_provider_attempt_no: context.providerAttemptNo,
        p_provider_call_hash: context.providerCallHash,
        p_arguments_hash: context.argumentsHash,
      };
    },
    fields: [
      "approvalId",
      "action",
      "state",
      "title",
      "description",
      "priority",
      "dueAt",
      "assigneeMode",
      "assigneeName",
      "expiresAt",
    ],
    maxItems: 1,
  },
  prepare_stock_event: {
    rpc: "assistant_prepare_stock_event_v1",
    parameters: (args: JsonObject, context?: AgentToolExecutionContext) => {
      if (!context || !validStockEvent(args)) {
        throw new InvalidToolArguments(
          "El evento requiere nombre y fuente breves, annual y tres fechas AAAA-MM-DD: startsOn ≤ endsOn y las tres fechas dentro de 90 días.",
        );
      }
      return {
        p_name: String(args.name).trim(),
        p_day: args.day,
        p_starts_on: args.startsOn,
        p_ends_on: args.endsOn,
        p_annual: args.annual,
        p_source: String(args.source).trim(),
        p_run_id: context.runId,
        p_provider_attempt_no: context.providerAttemptNo,
        p_provider_call_hash: context.providerCallHash,
        p_arguments_hash: context.argumentsHash,
      };
    },
    fields: [
      "approvalId",
      "action",
      "state",
      "name",
      "day",
      "startsOn",
      "endsOn",
      "annual",
      "source",
      "expiresAt",
    ],
    maxItems: 1,
  },
  prepare_problem_report: {
    rpc: "assistant_prepare_problem_report_v1",
    parameters: (args: JsonObject, context?: AgentToolExecutionContext) => {
      if (!context?.reportContext) throw new InvalidToolArguments("report mode only");
      return {
        p_kind: args.kind,
        p_title: args.title,
        p_statement: args.statement,
        p_evidence: args.evidence,
        p_context: { ...context.reportContext } as unknown as JsonObject,
        p_run_id: context.runId,
        p_provider_attempt_no: context.providerAttemptNo,
        p_provider_call_hash: context.providerCallHash,
        p_arguments_hash: context.argumentsHash,
      };
    },
    fields: [
      "approvalId",
      "action",
      "state",
      "kind",
      "title",
      "statement",
      "evidence",
      "expiresAt",
    ],
    maxItems: 1,
  },
  prepare_diagnosis_update: {
    rpc: "assistant_prepare_diagnosis_update_v1",
    parameters: (args: JsonObject, context?: AgentToolExecutionContext) => {
      if (!context) throw new InvalidToolArguments();
      return {
        p_job_id: args.jobId,
        p_job_bike_id: args.jobBikeId,
        p_field: args.field,
        p_number_value: args.numberValue,
        p_text_value: args.textValue,
        p_unit: args.unit,
        p_expected_updated_at: args.expectedUpdatedAt,
        p_run_id: context.runId,
        p_provider_attempt_no: context.providerAttemptNo,
        p_provider_call_hash: context.providerCallHash,
        p_arguments_hash: context.argumentsHash,
      };
    },
    fields: [
      "approvalId",
      "action",
      "state",
      "jobId",
      "jobBikeId",
      "jobNumber",
      "bikeLabel",
      "field",
      "fieldLabel",
      "previousValue",
      "newValue",
      "expiresAt",
    ],
    maxItems: 1,
  },
  prepare_workshop_item: {
    rpc: "assistant_prepare_workshop_item_v1",
    parameters: (args: JsonObject, context?: AgentToolExecutionContext) => {
      if (!context) throw new InvalidToolArguments();
      return {
        p_job_id: args.jobId,
        p_job_bike_id: args.jobBikeId,
        p_catalog_item_id: args.catalogItemId,
        p_quantity: args.quantity,
        p_notes: args.notes,
        p_expected_job_updated_at: args.expectedJobUpdatedAt,
        p_run_id: context.runId,
        p_provider_attempt_no: context.providerAttemptNo,
        p_provider_call_hash: context.providerCallHash,
        p_arguments_hash: context.argumentsHash,
      };
    },
    fields: [
      "approvalId",
      "action",
      "state",
      "jobId",
      "jobBikeId",
      "jobNumber",
      "bikeLabel",
      "catalogItemId",
      "itemName",
      "itemType",
      "quantity",
      "unitPrice",
      "lineTotal",
      "invoiceNumber",
      "expiresAt",
    ],
    maxItems: 1,
  },
} as const;

export interface AgentToolExecution {
  result: AgentToolResultEnvelope;
  outputText: string;
  outputBytes: number;
  succeeded: boolean;
  /// La selección de cámaras separa las coincidencias de las que quedan por verificar.
  tubeFit?: JsonObject;
  /// Existencias y evidencia de todo el conjunto antes de paginar.
  inventoryCoverage?: JsonObject;
  /// Totales del taller independientes de los filtros de la lista.
  workshopBoard?: JsonObject;
  failureCode?: string;
  entityReferences?: readonly AgentToolEntityReference[];
  externalAccounting?: PublicResearchAccounting;
  publicResearchCompleteness?: PublicResearchEvidenceCompleteness;
  /// El corte entero, para dibujarlo: al modelo le llegan sólo sus filas.
  cut?: BusinessCut;
  /// Sólo para el control de evidencia del turno. Nunca viene del resultado de la base.
  dataRead?: { sources: readonly string[]; orderedGroups: boolean };
}

export interface AgentToolEntityReference {
  ref: string;
  kind: "workshop_job" | "catalog_item" | "product_category";
  entityId: string;
}

export interface AgentToolExecutor {
  execute(
    call: AgentToolCall,
    authority: AgentAuthority,
    signal: AbortSignal,
    context?: AgentToolExecutionContext,
  ): Promise<AgentToolExecution>;
  workshopViewContext(
    jobIds: readonly string[],
    authority: AgentAuthority,
    signal: AbortSignal,
  ): Promise<AgentToolResultEnvelope>;
  /// Qué día y hora es en el taller y cuándo abre. Sin él se contesta igual.
  shopClock?(signal: AbortSignal): Promise<ShopClock | undefined>;
}

export interface ShopClock {
  readonly today: string;
  readonly time: string;
  readonly zone: string;
  readonly open: readonly string[];
}

export interface AgentToolExecutionContext {
  searchPrivacy?: SearchPrivacy;
  runId: string;
  providerAttemptNo: number;
  providerCallHash: string;
  argumentsHash: string;
  currentUserMessage: string;
  /// Dónde estaba quien reporta (modo «Reportar un problema»). Lo pone el
  /// servidor con lo que dijo la app; el modelo no lo escribe.
  reportContext?: AgentReportContext;
  /// Por dónde pedirle algo a la app (leer un portal en el navegador del
  /// ERP). Falta cuando la app no lo sabe hacer o no hay respuesta por partes.
  clientTools?: AgentClientToolBridge;
  /// Con qué corrida se firma una consulta a la base.
  lease?: { leaseToken: string; fenceToken: number };
  /// Hasta cuándo puede durar la respuesta entera (reloj, en milisegundos).
  deadlineAt?: number;
  /// La zona del taller (`shopClock`), para decir las horas de la base.
  shopZone?: string;
}

/// El reloj de las esperas, para probarlas sin esperar.
export interface AgentToolClock {
  now(): number;
  sleep(ms: number, signal: AbortSignal): Promise<void>;
}

const systemToolClock: AgentToolClock = {
  now: () => Date.now(),
  sleep: (ms, signal) =>
    new Promise((resolve, reject) => {
      if (signal.aborted) {
        reject(signal.reason);
        return;
      }
      const onAbort = () => {
        clearTimeout(timer);
        reject(signal.reason);
      };
      const timer = setTimeout(() => {
        signal.removeEventListener("abort", onAbort);
        resolve();
      }, Math.max(0, ms));
      signal.addEventListener("abort", onAbort, { once: true });
    }),
};

export function createSupabaseAgentToolExecutor(
  client: AgentRpcClient,
  options: {
    publicResearch?: AgentPublicResearchClient;
    supplierStore?: SupplierStoreReader;
    /// El cliente que firma: la base no corre una consulta del modelo sin la firma del servidor.
    signedClient?: AgentRpcClient;
    clock?: AgentToolClock;
  } = {},
): AgentToolExecutor {
  return {
    async execute(call, authority, signal, context) {
      if (call.name === SUPPLIER_STOCK_TOOL_NAME) {
        return await executeSupplierStock(
          call,
          authority,
          client,
          options.supplierStore,
          signal,
          context,
          options.clock ?? systemToolClock,
        );
      }
      if (call.name === "read_fitment_guide") {
        throwIfAborted(signal);
        const { topics } = call.arguments;
        if (!Array.isArray(topics) || topics.length < 1 || topics.length > 3) {
          return unavailable(authority.tenantId, "tool_arguments_invalid");
        }
        const items: JsonObject[] = [];
        for (const topic of new Set(topics)) {
          if (typeof topic !== "string" || !Object.hasOwn(fitmentGuide, topic)) {
            return unavailable(authority.tenantId, "tool_arguments_invalid");
          }
          items.push({ topic, guide: fitmentGuide[topic as keyof typeof fitmentGuide] });
        }
        const content = {
          status: "success" as const,
          items,
          resultCount: items.length,
          totalMatches: items.length,
          hasMore: false,
        };
        const outputText = JSON.stringify({
          ...content,
          scope:
            "Guía general de compatibilidad. La ficha exacta tiene prioridad. La falta de datos no demuestra incompatibilidad.",
        });
        const outputBytes = new TextEncoder().encode(outputText).byteLength;
        if (outputBytes > MAX_TOOL_OUTPUT_BYTES) {
          return unavailable(authority.tenantId, "tool_output_too_large");
        }
        return {
          result: {
            ...content,
            authorityTenantId: authority.tenantId,
            asOf: new Date().toISOString(),
          },
          outputText,
          outputBytes,
          succeeded: true,
        };
      }
      if (call.name === EXPLORE_DATA_TOOL_NAME) {
        return await executeExploreData(call, authority, client, signal);
      }
      if (call.name === QUERY_DATA_TOOL_NAME) {
        return await executeQueryData(call, authority, options.signedClient, signal, context);
      }
      if (call.name === "research_public_web") {
        return await executePublicResearch(
          call,
          authority,
          options.publicResearch,
          signal,
          context,
        );
      }
      if (call.name === "report_capability_gap") {
        return capabilityGapExecution(call.arguments, authority.tenantId);
      }
      const contract = toolContracts[call.name as keyof typeof toolContracts];
      if (!contract) return unavailable(authority.tenantId, "unknown_tool");
      try {
        throwIfAborted(signal);
        const toolSignal = AbortSignal.any([signal, AbortSignal.timeout(5_000)]);
        if (call.name === "what_fits" && !authority.capabilities.includes("ai.read.operational")) {
          return unavailable(authority.tenantId, "unauthorized_tool");
        }
        // Los argumentos llegan YA reparados desde el registro, que es el único
        // punto donde se completan. Repararlos otra vez aquí metía claves que
        // este lado —que traduce nombres y valida claves exactas— rechaza.
        const parameters = contract.parameters(call.arguments, context) as JsonObject;
        validateRpcParameters(call.name, parameters);
        if (
          call.name === CUT_BUSINESS_TOOL_NAME && authority.capabilities &&
          !authority.capabilities.includes(cutCapability(call.arguments.measure) as never)
        ) {
          return unavailableBecause(
            authority.tenantId,
            "quien pregunta no tiene permiso para ver esa cifra",
          );
        }
        const answer = await client.rpc(
          contract.rpc,
          parameters,
          toolSignal,
        );
        // Lo que se prepara vuelve como se pidió, porque se compara con lo pedido.
        const raw = call.name.startsWith("prepare_")
          ? answer
          : inShopTime(answer as JsonValue, context?.shopZone);
        const fit = call.name === "what_fits" ? fitBoard(raw, parameters, authority) : undefined;
        const inventory = call.name === "search_inventory";
        const { inventoryCoverage: coverage, tubeFit: measured, ...rest } =
          inventory && isRecord(raw) ? raw : {};
        // El calendario pertenece al taller entero, incluso sin filas en esta página.
        const stock = call.name === "list_stock_needs" && isRecord(raw) && "stockCalendar" in raw;
        const { stockCalendar: calendar, ...stockRows } = stock ? raw : {};
        const stockCalendar = stock ? stockCalendarForModel(calendar) : undefined;
        const { envelope: value, workshopBoard } = workshopBoardResult(
          call.name,
          inventory ? rest : stock ? stockRows : raw,
          authority,
        );
        const requestedLimit = typeof call.arguments.limit === "number"
          ? call.arguments.limit
          : null;
        const maxItems = call.name === "get_business_snapshot"
          ? 3
          : requestedLimit ?? ("maxItems" in contract ? contract.maxItems : 10);
        const drawn = call.name === CUT_BUSINESS_TOOL_NAME
          ? cutResult(validateEnvelopeBase(value, authority, 1))
          : undefined;
        const result = fit
          ? fit.result
          : drawn
          ? drawn.result
          : call.name === "analyze_cash_and_receivables"
          ? validateCashAndReceivablesEnvelope(value, authority, call.arguments)
          : call.name === "get_business_snapshot"
          ? validateBusinessSnapshotEnvelope(value, authority, call.arguments)
          : call.name === "build_purchase_scenarios"
          ? validatePurchaseScenarioEnvelope(value, authority, call.arguments)
          : call.name === "prepare_supply_request"
          ? validateSupplyRequestEnvelope(value, authority, {
            items: parameters.p_items,
            profile: parameters.p_profile,
          }, call.arguments)
          : validateEnvelope(
            value,
            authority,
            stock ? [...contract.fields, "worth"] : contract.fields,
            maxItems,
            call.name === "inspect_inventory_schema",
            stringListFields[call.name] ?? {},
            longTextFields[call.name] ?? {},
          );
        const normalized = inventory
          ? inventorySearchWithoutDroppedFilter(result, call.arguments)
          : result;
        validateSpecializedResult(call.name, normalized, call.arguments);
        const tubeFit = measured === undefined
          ? undefined
          : tubeFitForModel(measured, result, call.arguments);
        let inventoryCoverage = inventory
          ? inventoryCoverageForModel(coverage, result, call.arguments, tubeFit)
          : undefined;
        const projection = modelVisibleResult(call.name, normalized);
        const scope = readScope(call);
        if (normalized !== result) {
          // Los totales recibidos describen otra búsqueda. Tampoco prueban cero.
          inventoryCoverage = { canRuleOut: false };
          projection.value.totalMatches = null;
          if (scope) {
            scope.excluded =
              "Faltó aplicar el filtro técnico. Vuelve a buscar con la familia y la medida en query.";
          }
        }
        // El estado del recibo sigue describiendo las filas de la RPC. Un
        // detalle vacío no implica que el tablero o el stock estén vacíos.
        if (normalized.status === "verifiedEmpty") {
          if (inventoryCoverage?.canRuleOut === false) projection.value.status = "partial";
          if (
            workshopBoard?.activeCount || stockCalendar?.upcomingCount ||
            stockCalendar?.orderCount || stockCalendar?.unexplainedCount
          ) {
            projection.value.itemsStatus = normalized.status;
            projection.value.status = "success";
          }
        }
        const outputText = JSON.stringify({
          ...projection.value,
          bike: fit?.bike,
          workshopBoard,
          stockCalendar,
          tubeFit,
          inventoryCoverage,
          scope,
        });
        const outputBytes = new TextEncoder().encode(outputText).byteLength;
        if (outputBytes > MAX_TOOL_OUTPUT_BYTES) {
          return unavailable(authority.tenantId, "tool_output_too_large");
        }
        return {
          result: normalized,
          outputText,
          outputBytes,
          succeeded: true,
          entityReferences: projection.entityReferences,
          ...(workshopBoard ? { workshopBoard } : {}),
          ...(tubeFit ? { tubeFit } : {}),
          ...(inventoryCoverage ? { inventoryCoverage } : {}),
          ...(drawn ? { cut: drawn.cut } : {}),
        };
      } catch (error) {
        throwIfAborted(signal);
        if (call.name === "what_fits") {
          const correction = fitCorrection(error);
          if (correction) return retryArguments(authority, correction);
          return unavailable(authority.tenantId, "tool_source_unavailable");
        }
        // Una regla del negocio que dice «no» NO es una fuente caída. Al
        // aplanar las dos cosas en `tool_source_unavailable`, el operador que
        // pedía agregar una línea a un trabajo ya facturado leía «intenta de
        // nuevo en unos segundos» —y reintentar no iba a funcionar nunca—, en
        // vez de «esa bicicleta ya tiene factura confirmada». La base sí lo
        // distingue; lo perdíamos acá.
        const refusal = businessRefusalCode(error);
        if (refusal) return unavailable(authority.tenantId, refusal);
        // Cuando la base explica el rechazo con una frase fija, esa frase llega
        // al modelo para que se la diga al operador. «No tengo una herramienta
        // autorizada» ante «los filtros técnicos necesitan una categoría» es
        // una respuesta que no ayuda a nadie y esconde el defecto.
        // Dos fuentes de motivo, y las dos son frases fijas nuestras: la que
        // manda la base y la que lanza esta misma capa al revisar el resultado
        // («invalid supply request draft»). Sin ninguna de las dos, un rechazo
        // de forma se ve igual que una caída, y depurarlo es adivinar.
        const detail = (error as { detail?: unknown }).detail ??
          (error instanceof Error && /^[a-z][a-z ]{4,60}$/.test(error.message)
            ? error.message
            : undefined);
        if (typeof detail === "string" && detail) {
          return unavailableBecause(authority.tenantId, detail);
        }
        // OJO con el nombre: el outcome `idempotency_conflict` NO es un choque
        // de idempotencia — es el SQLSTATE 22023, o sea la RPC rechazando sus
        // argumentos. Por eso mapea a `tool_arguments_invalid` y es correcto.
        // Perseguir el nombre en vez del código costó una ronda entera el
        // 2026-08-23; el defecto real vivía en el guard de la RPC, más estricto
        // que el del ejecutor.
        return unavailable(
          authority.tenantId,
          error instanceof InvalidToolArguments ||
            (error instanceof SupabaseUserDataError &&
              error.outcome === "idempotency_conflict")
            ? "tool_arguments_invalid"
            : "tool_source_unavailable",
        );
      }
    },

    async shopClock(signal) {
      try {
        const value = await client.rpc(
          "assistant_shop_clock_v1",
          {},
          AbortSignal.any([signal, AbortSignal.timeout(2_000)]),
        ) as JsonObject | null;
        const { today, time, zone, open } = value ?? {};
        if (
          typeof today !== "string" || typeof time !== "string" || typeof zone !== "string" ||
          !Array.isArray(open) || !open.every((day) => typeof day === "string")
        ) return undefined;
        return { today, time, zone, open: open.slice(0, 10) as string[] };
      } catch (_) {
        throwIfAborted(signal);
        return undefined;
      }
    },

    async workshopViewContext(jobIds, authority, signal) {
      try {
        throwIfAborted(signal);
        const value = await client.rpc("assistant_get_workshop_view_context_v1", {
          p_job_ids: [...jobIds],
        }, AbortSignal.any([signal, AbortSignal.timeout(5_000)]));
        return validateEnvelope(
          value,
          authority,
          workshopViewFields,
          20,
        );
      } catch (error) {
        throwIfAborted(signal);
        throw error;
      }
    },
  };
}

async function executePublicResearch(
  call: AgentToolCall,
  authority: AgentAuthority,
  client: AgentPublicResearchClient | undefined,
  signal: AbortSignal,
  context: AgentToolExecutionContext | undefined,
): Promise<AgentToolExecution> {
  if (!client) return unavailable(authority.tenantId, "tool_not_activated");
  try {
    validatePublicResearchArguments(call.arguments);
    if (!context) throw new PublicResearchError("invalid_response");
  } catch (_) {
    return unavailable(authority.tenantId, "tool_arguments_invalid");
  }
  let incurredAccounting: PublicResearchAccounting | undefined;
  try {
    throwIfAborted(signal);
    const research = await client.research(
      createPublicResearchRequest(
        publicResearchTopic(call.arguments, context.currentUserMessage),
      ),
      AbortSignal.any([signal, AbortSignal.timeout(70_000)]),
    );
    incurredAccounting = research.accounting;
    const publicSources = modelVisiblePublicResearchSources(
      research.sources,
      research.accounting,
    );
    const result: AgentToolResultEnvelope = Object.freeze({
      authorityTenantId: authority.tenantId,
      asOf: research.asOf,
      status: research.status,
      items: publicSources,
      resultCount: publicSources.length,
      hasMore: research.hasMore,
      totalMatches: publicSources.length,
    });
    const visibleResult = modelVisibleResult("research_public_web", result);
    const outputText = JSON.stringify({
      ...visibleResult.value,
      scope: readScope(call),
      ...(research.evidenceCompleteness.targets.length
        ? {
          evidenceCompleteness: {
            targets: modelVisiblePublicResearchTargets(research.evidenceCompleteness),
          },
        }
        : {}),
    });
    const outputBytes = new TextEncoder().encode(outputText).byteLength;
    if (outputBytes > MAX_TOOL_OUTPUT_BYTES) {
      return {
        ...unavailable(authority.tenantId, "tool_output_too_large"),
        externalAccounting: research.accounting,
      };
    }
    return {
      result,
      outputText,
      outputBytes,
      succeeded: research.status !== "unavailable",
      failureCode: research.status === "unavailable" ? "tool_source_unavailable" : undefined,
      externalAccounting: research.accounting,
      publicResearchCompleteness: research.evidenceCompleteness,
    };
  } catch (error) {
    return {
      ...unavailable(authority.tenantId, "tool_source_unavailable"),
      ...(error instanceof PublicResearchError && error.accounting
        ? { externalAccounting: error.accounting }
        : incurredAccounting
        ? { externalAccounting: incurredAccounting }
        : {}),
    };
  }
}

/// El stock del proveedor (R-81, 2026-12-13). La base contesta qué dice el
/// archivo de cada proveedor que lo entrega (MKR, cada 30 minutos) y a quién
/// leer por su tienda; las tiendas se leen aquí, en paralelo y con plazo, y
/// cada lectura se anota para reutilizarla y para saber cuándo una tienda
/// dejó de contestar.
const SUPPLIER_STOCK_TOOL_NAME = "check_supplier_stock";
/// Un portal con clave o una tienda sin conexión pública no cambian de un día
/// para otro: se vuelven a probar a la semana, no en cada pregunta.
const SUPPLIER_STORE_DETECTION_TTL_MS = 7 * 24 * 60 * 60 * 1000;
// Lo medido de un proveedor que no vende en línea vale un mes sin volver a
// abrir su sitio. Después se vuelve a leer: lo que no la contradice la
// renueva otro mes, y la respuesta lleva la nota igual (`withCatalogNote`).
const SUPPLIER_CATALOG_NOTE_TTL_MS = 30 * 24 * 60 * 60 * 1000;
/// Lo que admite el recibo de la herramienta en la base, archivos y tiendas
/// juntos.
const SUPPLIER_STOCK_MAX_ANSWERS = 10;
const SUPPLIER_STORE_FAILURES_BEFORE_REST = 3;
const SUPPLIER_STORE_FAILURE_REST_MS = 6 * 60 * 60 * 1000;
const SUPPLIER_STORE_READ_TIMEOUT_MS = 12_000;
/// Cuánto espera el servidor la lectura del navegador del ERP y cuánto deja
/// para escribir la respuesta: la respuesta entera tiene un plazo. Una
/// lectura que no alcanza se dice («se está leyendo») y queda anotada para la
/// pregunta siguiente; nunca se cuenta como sin stock.
const SUPPLIER_BROWSER_MAX_WAIT_MS = 40_000;
const SUPPLIER_BROWSER_ANSWER_RESERVE_MS = 30_000;
const SUPPLIER_BROWSER_MIN_WAIT_MS = 8_000;
/// La app deja de leer un poco antes de que el servidor deje de esperar,
/// para alcanzar a anotar lo que vio.
const SUPPLIER_BROWSER_APP_MARGIN_MS = 2_500;
const SUPPLIER_BROWSER_FIRST_POLL_MS = 1_500;
const SUPPLIER_BROWSER_POLL_MS = 900;
/// La app corre un pedido de a lo más cinco tiendas y descarta entero uno más
/// largo, sin anotar nada (`SupplierStoreBrowserRequest.maxStores`, igual en
/// la 1.0.104 instalada). Con más tiendas van varios pedidos a la vez: el
/// 2026-12-13 seis tiendas en un pedido dejaron al asistente esperando 40 s
/// lecturas que nunca empezaron. `supplier_browser_request_limit_test.dart`
/// compara los dos números.
const SUPPLIER_BROWSER_MAX_STORES_PER_REQUEST = 5;
/// Cuánto se espera a que otro equipo de la tienda tome un sitio que no abre
/// desde el de quien pregunta. Lo toma el que sí lo alcanza, en uno o dos
/// segundos; si nadie lo tomó, no hay otro equipo abierto que pueda.
const SUPPLIER_ELSEWHERE_CLAIM_WAIT_MS = 9_000;
/// Con cuántos otros nombres se vuelve a preguntar: cada uno es otra vuelta
/// completa en la tienda de cada proveedor.
const SUPPLIER_OTHER_NAMES = 2;
const SUPPLIER_BROWSER_STATUSES: ReadonlySet<string> = new Set([
  "ok",
  "no_matches",
  "login_required",
  "blocked",
  "unreachable",
  "unreadable",
  "site_down",
]);
/// Desde qué versión del lector de la app un «no tiene» está comprobado. La
/// anterior sólo preguntaba la frase tal cual, y hay buscadores que la calzan
/// letra por letra: el 2026-12-14 el asistente dijo que el proveedor al que más
/// cámaras le compra el taller «no tiene cámaras 29» por la lectura de un
/// computador que todavía corría la versión anterior.
const SUPPLIER_READER_THAT_CHECKS = [1, 3, 0] as const;
/// Y desde cuál pregunta también con los otros nombres de la pieza: con una
/// anterior, el «no tiene» de «cassette» no dice nada de «piñón».
const SUPPLIER_READER_WITH_OTHER_NAMES = [1, 4, 0] as const;
/// Con qué sesión leyó la app la tienda de un proveedor donde el taller
/// tiene cuenta: con la de la cuenta, sin ninguna, o tras un ingreso que no
/// resultó.
const SUPPLIER_ACCOUNT_SESSIONS: ReadonlySet<string> = new Set([
  "signed_in",
  "signed_out",
  "sign_in_failed",
]);

async function executeSupplierStock(
  call: AgentToolCall,
  authority: AgentAuthority,
  client: AgentRpcClient,
  reader: SupplierStoreReader | undefined,
  signal: AbortSignal,
  context: AgentToolExecutionContext | undefined,
  clock: AgentToolClock,
): Promise<AgentToolExecution> {
  const args = call.arguments as Record<string, unknown>;
  const names = args.suppliers;
  if (
    !hasExactKeys(args, ["query", "suppliers"]) ||
    typeof args.query !== "string" ||
    args.query.trim().length < 2 ||
    utf8Bytes(args.query.trim()) > 120 ||
    !(names === null || (
      Array.isArray(names) && names.length >= 1 && names.length <= 5 &&
      names.every((name) =>
        typeof name === "string" && name.trim().length > 0 && utf8Bytes(name.trim()) <= 80
      )
    ))
  ) {
    return unavailable(authority.tenantId, "tool_arguments_invalid");
  }
  const query = args.query.trim();
  let targets: JsonObject[];
  let otherNames: readonly string[];
  let canDelegate: boolean;
  try {
    throwIfAborted(signal);
    const value = await client.rpc(
      "assistant_supplier_stock_v1",
      {
        p_query: query,
        p_supplier_names: names === null ? null : (names as string[]).map((name) => name.trim()),
        p_limit: 8,
      },
      AbortSignal.any([signal, AbortSignal.timeout(5_000)]),
    );
    targets = supplierStockTargets(value, authority.tenantId);
    ({ otherNames, canDelegate } = supplierOtherNames(value, context?.searchPrivacy));
  } catch (_) {
    return unavailable(authority.tenantId, "tool_source_unavailable");
  }

  const now = clock.now();
  // El tope de 10 del recibo en la base
  // (assistant_tool_receipt_contract_internal_v1): hasta 5 archivos, y las
  // tiendas usan lo que dejan. «Todas las opciones» son todos los
  // proveedores con cuenta, no cinco (2026-12-13).
  const feeds = targets
    .filter((target) => target.source === "feed")
    .slice(0, 5)
    .map((target) => visibleFeedStock(target, now));

  // El navegador del ERP, si la app de quien pregunta lo tiene y queda tiempo.
  const bridge = context?.clientTools?.supports(SUPPLIER_STORE_BROWSER_TOOL)
    ? context.clientTools
    : undefined;
  const browserEndsAt = Math.min(
    now + SUPPLIER_BROWSER_MAX_WAIT_MS,
    (context?.deadlineAt ??
      now + SUPPLIER_BROWSER_MAX_WAIT_MS + SUPPLIER_BROWSER_ANSWER_RESERVE_MS) -
      SUPPLIER_BROWSER_ANSWER_RESERVE_MS,
  );
  const browser = bridge && browserEndsAt - now >= SUPPLIER_BROWSER_MIN_WAIT_MS
    ? new SupplierBrowserReadings(
      bridge,
      client,
      authority.tenantId,
      query,
      signal,
      browserEndsAt,
      clock,
      context?.runId ?? null,
      otherNames,
      canDelegate,
    )
    : undefined;

  // Por qué no hay navegador en esta llamada, si no lo hay: la app no lo
  // tiene, o lo tiene y no queda tiempo para esperarlo.
  const withoutBrowser = bridge ? "no_time_left" : "not_on_this_device";
  // Una app que inicia la sesión de la cuenta del taller lee primero a los
  // proveedores con cuenta: el precio que importa es el de la cuenta.
  const accountBrowser = browser !== undefined &&
    bridge?.supports(SUPPLIER_ACCOUNT_SESSION_CAPABILITY) === true;
  const storeTargets = targets
    .filter((target) => target.source === "store")
    .slice(0, SUPPLIER_STOCK_MAX_ANSWERS - feeds.length);
  const hasOtherNames = otherNames.length > 0;
  const plans = storeTargets.map((target) =>
    planStoreRead(
      target,
      now,
      browser !== undefined,
      withoutBrowser,
      accountBrowser,
      hasOtherNames,
    )
  );
  // Lo que ya se sabe que es del navegador sale al tiro, mientras el servidor
  // lee las demás tiendas.
  browser?.request(plans.filter((plan) => plan.kind === "browser"));
  const serverItems = await Promise.all(
    plans.map((plan) =>
      plan.kind === "server"
        ? readStoreFromServer(plan, query, otherNames, client, reader, signal, context, now)
        : Promise.resolve(null)
    ),
  );
  // Y lo que el servidor no pudo leer (clave, protección, no contestó) pasa
  // al navegador en la misma respuesta.
  const escalated = new Set<number>();
  if (browser) {
    const second: BrowserStorePlan[] = [];
    plans.forEach((plan, index) => {
      const read = serverItems[index];
      if (plan.kind === "server" && read && !read.good && !browserIsResting(plan.target, now)) {
        escalated.add(index);
        second.push({ kind: "browser", target: plan.target, origin: plan.origin });
      }
    });
    browser.request(second);
  }
  const browserReadings = browser ? await browser.collect() : new Map<string, JsonObject>();

  const stores = plans.map((plan, index) => {
    const item = ((): JsonObject => {
      if (plan.kind === "final") return plan.item;
      const supplierId = plan.target.entityId as string;
      const wentToBrowser = plan.kind === "browser" || escalated.has(index);
      if (wentToBrowser && browser?.asked(supplierId)) {
        const reading = browserReadings.get(supplierId);
        return reading
          ? visibleBrowserReading(plan.target, reading, now, hasOtherNames)
          : visibleStoreReading(
            plan.target.supplierName,
            { method: "erp_browser", status: "reading", offers: [] },
            null,
            false,
          );
      }
      const read = serverItems[index];
      if (read) return read.item;
      // Era del navegador y no alcanzó el tiempo para pedírselo.
      return browserOnlyReading(plan.target, "no_time_left");
    })();
    return withCatalogNote(item, storeTargets[index]);
  });
  const items = [...feeds, ...stores];
  const asOf = new Date(now).toISOString();
  const result: AgentToolResultEnvelope = Object.freeze({
    authorityTenantId: authority.tenantId,
    asOf,
    status: items.length > 0 ? "success" : "verifiedEmpty",
    items,
    resultCount: items.length,
    hasMore: false,
    totalMatches: items.length,
  });
  const outputText = JSON.stringify({
    asOf,
    status: result.status,
    scope: { ...readScope(call), limit: SUPPLIER_STOCK_MAX_ANSWERS },
    query,
    ...(otherNames.length > 0 ? { alsoSearchedAs: otherNames } : {}),
    items,
  });
  const outputBytes = new TextEncoder().encode(outputText).byteLength;
  if (outputBytes > MAX_TOOL_OUTPUT_BYTES) {
    return unavailable(authority.tenantId, "tool_output_too_large");
  }
  return { result, outputText, outputBytes, succeeded: true };
}

/// La misma pregunta con los otros nombres de la pieza, del vocabulario del
/// taller (`private.supplier_query_other_names_v1`). Probados el 2026-12-14 los
/// cinco proveedores con cuenta, tres decían «no tiene» a «cassette 11v»: en
/// sus catálogos es «piñón».
function supplierOtherNames(value: unknown, privacy = new SearchPrivacy()) {
  const names = (value as Record<string, unknown> | null)?.otherNames;
  const all = Array.isArray(names) ? names : [];
  const safe = all.filter((name): name is string =>
    typeof name === "string" && utf8Bytes(name) <= 120 &&
    !privacy.rejection(name, "supplier")
  );
  // Al reclamar la tarea, otro equipo regeneraría los alias desde la base.
  return {
    otherNames: safe.slice(0, SUPPLIER_OTHER_NAMES),
    canDelegate: safe.length === all.length,
  };
}

/// Lo que contestó la base, comprobado: el taller de quien pregunta y filas
/// con la forma que el ejecutor sabe leer. Lo demás no se usa.
function supplierStockTargets(value: unknown, tenantId: string): JsonObject[] {
  const envelope = value as Record<string, unknown> | null;
  if (
    !envelope || typeof envelope !== "object" ||
    envelope.authorityTenantId !== tenantId ||
    envelope.status !== "success" ||
    !Array.isArray(envelope.items)
  ) {
    throw new Error("supplier_stock_envelope_invalid");
  }
  return (envelope.items as unknown[]).filter((item): item is JsonObject =>
    item !== null && typeof item === "object" && !Array.isArray(item) &&
    ((item as JsonObject).source === "feed" || (item as JsonObject).source === "store") &&
    typeof (item as JsonObject).supplierName === "string" &&
    typeof (item as JsonObject).entityId === "string" &&
    validUuid((item as JsonObject).entityId as string)
  );
}

function minutesSince(value: JsonValue | undefined, now: number): number | null {
  if (typeof value !== "string") return null;
  const at = Date.parse(value);
  return Number.isFinite(at) ? Math.max(0, Math.round((now - at) / 60_000)) : null;
}

function finiteNumberOrNull(value: JsonValue | undefined): number | null {
  const number = typeof value === "number"
    ? value
    : typeof value === "string"
    ? Number(value)
    : NaN;
  return Number.isFinite(number) ? number : null;
}

function visibleFeedStock(target: JsonObject, now: number): JsonObject {
  const offers = Array.isArray(target.offers) ? target.offers : [];
  return {
    supplierName: target.supplierName,
    source: "supplier_feed",
    status: target.feedStatus === "ok" ? "ok" : "stale",
    readAt: typeof target.readAt === "string" ? target.readAt : null,
    minutesSinceRead: minutesSince(target.readAt, now),
    accountDiscountPercent: finiteNumberOrNull(target.accountDiscountPercent),
    totalMatches: finiteNumberOrNull(target.totalMatches) ?? offers.length,
    ...(typeof target.searchedAs === "string" ? { searchedAs: target.searchedAs } : {}),
    offers: offers.slice(0, 8).flatMap((raw) => {
      if (raw === null || typeof raw !== "object" || Array.isArray(raw)) return [];
      const offer = raw as JsonObject;
      if (typeof offer.name !== "string") return [];
      return [{
        name: offer.name,
        brand: typeof offer.brand === "string" ? offer.brand : null,
        sku: typeof offer.sku === "string" ? offer.sku : null,
        stock: finiteNumberOrNull(offer.stock),
        listNet: finiteNumberOrNull(offer.listNet),
        offerNet: finiteNumberOrNull(offer.offerNet),
      }];
    }),
  };
}

function visibleStoreOffers(offers: readonly SupplierStoreOffer[] | JsonValue): JsonObject[] {
  if (!Array.isArray(offers)) return [];
  return (offers as unknown[]).slice(0, 8).flatMap((raw) => {
    if (raw === null || typeof raw !== "object" || Array.isArray(raw)) return [];
    const offer = raw as Record<string, unknown>;
    if (typeof offer.name !== "string") return [];
    // Lo que sólo trae el navegador del ERP: la marca de la fila, cómo dice el
    // portal su precio, si a la fila le falta alguna palabra de la búsqueda y
    // lo que la página dice del stock cuando no se pudo clasificar.
    const brand = cleanStoreText(offer.brand, 60);
    const priceNote = cleanStoreText(offer.priceNote, 40);
    const stockText = cleanStoreText(offer.stockText, 80);
    return [{
      name: offer.name,
      sku: typeof offer.sku === "string" ? offer.sku : null,
      price: typeof offer.price === "number" ? offer.price : null,
      currency: typeof offer.currency === "string" ? offer.currency : null,
      inStock: typeof offer.inStock === "boolean" ? offer.inStock : null,
      quantity: typeof offer.quantity === "number" ? offer.quantity : null,
      url: typeof offer.url === "string" ? offer.url : null,
      ...(brand ? { brand } : {}),
      ...(priceNote ? { priceNote } : {}),
      ...(stockText ? { stockText } : {}),
      ...(offer.partial === true ? { partial: true } : {}),
    }];
  });
}

/// Si el lector que hizo una lectura comprueba lo que no encuentra: mira la
/// lista completa y prueba otras formas de nombrarlo antes de decir que no hay.
function readerChecksAbsence(version: JsonValue | undefined, hasOtherNames: boolean): boolean {
  if (typeof version !== "string") return false;
  const parts = version.split(".").map(Number);
  if (parts.length !== 3 || !parts.every(Number.isInteger)) return false;
  const least = hasOtherNames ? SUPPLIER_READER_WITH_OTHER_NAMES : SUPPLIER_READER_THAT_CHECKS;
  const differs = parts.findIndex((part, index) => part !== least[index]);
  return differs === -1 || parts[differs] > least[differs];
}

/// El estado de una lectura del navegador, como se le dice al modelo: un «no
/// tiene» que nadie comprobó no es un «no tiene».
function provenBrowserStatus(
  status: string,
  readerVersion: JsonValue | undefined,
  hasOtherNames: boolean,
): string {
  return status === "no_matches" && !readerChecksAbsence(readerVersion, hasOtherNames)
    ? "not_confirmed"
    : status;
}

function visibleStoreReading(
  supplierName: JsonValue | undefined,
  reading: { method: string; status: string; offers: readonly SupplierStoreOffer[] | JsonValue },
  checkedAt: string | null,
  reused: boolean,
): JsonObject {
  return {
    supplierName: supplierName ?? null,
    source: "supplier_store",
    readVia: reading.method,
    status: reading.status,
    checkedAt,
    reused,
    offers: visibleStoreOffers(reading.offers),
  };
}

/// Lo medido de un proveedor que no vende en línea (`quote_only`) o que es un
/// mercado de muchos vendedores (`marketplace`), o null.
function catalogNoteOf(target: JsonObject): "quote_only" | "marketplace" | null {
  return target.catalogNote === "quote_only" || target.catalogNote === "marketplace"
    ? target.catalogNote
    : null;
}

/// Si la nota está al día, el sitio no se vuelve a abrir: la respuesta es la
/// nota misma.
function catalogNoteIsFresh(target: JsonObject, now: number): boolean {
  const at = typeof target.catalogNoteAt === "string" ? Date.parse(target.catalogNoteAt) : NaN;
  return catalogNoteOf(target) !== null && Number.isFinite(at) &&
    now - at < SUPPLIER_CATALOG_NOTE_TTL_MS;
}

/// Lo que se lea de un proveedor con nota viaja con la nota: «no vende en
/// línea» y no «no contestó» ni «no lo tiene». Sólo precios publicados
/// contradicen «se cotiza» (y con esa lectura la base borra la nota); un
/// mercado sigue siendo un mercado aunque se deje leer.
function withCatalogNote(item: JsonObject, target: JsonObject | undefined): JsonObject {
  const note = target ? catalogNoteOf(target) : null;
  if (note === null) return item;
  if (note === "quote_only" && item.status === "ok" && hasPublishedPrice(item)) return item;
  return { ...item, catalogNote: note };
}

function hasPublishedPrice(item: JsonObject): boolean {
  return Array.isArray(item.offers) &&
    item.offers.some((offer) =>
      offer !== null && typeof offer === "object" && !Array.isArray(offer) &&
      typeof (offer as JsonObject).price === "number"
    );
}

/// Lo que anotó el navegador del ERP para este pedido.
function visibleBrowserReading(
  target: JsonObject,
  reading: JsonObject,
  now: number,
  hasOtherNames: boolean,
): JsonObject {
  const status = typeof reading.status === "string" &&
      SUPPLIER_BROWSER_STATUSES.has(reading.status)
    ? reading.status
    : "unreadable";
  return {
    ...visibleStoreReading(
      target.supplierName,
      {
        method: "erp_browser",
        status: provenBrowserStatus(status, reading.readerVersion, hasOtherNames),
        offers: reading.offers ?? [],
      },
      typeof reading.checkedAt === "string" ? reading.checkedAt : null,
      false,
    ),
    ...accountOfReading(target, {
      readBy: "erp_browser",
      browserMethod: reading.browserMethod,
      accountSession: reading.accountSession,
      status,
    }, now),
    // El sitio no abrió desde el equipo de quien pregunta: lo leyó otro de la
    // tienda, todavía lo está intentando, o no había ninguno que pudiera.
    ...(reading.readFrom === "other_device" ? { readFrom: "other_device" } : {}),
    ...(reading.otherDevice === "none" || reading.otherDevice === "reading"
      ? { otherDevice: reading.otherDevice }
      : {}),
  };
}

/// De quién es el precio leído cuando el taller tiene cuenta con ese
/// proveedor: de la cuenta (`signed_in`) o el público de la tienda. Sin
/// cuenta no hay nada que advertir y el campo no viaja.
///
/// El dueño lo pidió el 2026-12-13, con una respuesta que mostraba los
/// precios públicos de un proveedor donde el taller compra con cuenta, sin
/// decirlo: «al agente debió haberme advertido eso».
function accountOfReading(
  target: JsonObject,
  reading: {
    readBy: "server" | "erp_browser";
    browserMethod?: JsonValue;
    accountSession?: JsonValue;
    status: string;
  },
  now: number,
): JsonObject {
  if (target.hasAccount !== true) return {};
  const answered = reading.status === "ok" || reading.status === "no_matches";
  const said = reading.accountSession;
  let account: string;
  if (typeof said === "string" && SUPPLIER_ACCOUNT_SESSIONS.has(said)) {
    account = said;
  } else if (reading.readBy === "server") {
    // El servidor nunca tiene la sesión de la cuenta: lo suyo es el precio
    // público.
    account = "signed_out";
  } else if (reading.browserMethod === "portal_table" && answered) {
    // La tabla de un portal sólo se ve con la sesión iniciada.
    account = "signed_in";
  } else {
    // Una app anterior, que no dice con qué sesión leyó.
    account = "unknown";
  }
  // Un ingreso que falló hace poco no se repite en cada pregunta, pero la
  // advertencia sigue valiendo mientras nadie cambie la clave.
  const failedAt = typeof target.accountSignInFailedAt === "string"
    ? Date.parse(target.accountSignInFailedAt)
    : NaN;
  if (
    (account === "signed_out" || account === "unknown") &&
    target.accountSignInMayBeTried === false &&
    Number.isFinite(failedAt) && now - failedAt < SUPPLIER_STORE_FAILURE_REST_MS
  ) {
    account = "sign_in_failed";
  }
  // Sin precios leídos, sólo importa saber que el ingreso falló.
  if (!answered && account !== "sign_in_failed") return {};
  return { account };
}

/// Un proveedor que se lee por el navegador del ERP, preguntado desde un
/// dispositivo que no lo tiene (la web) o sin tiempo para pedírselo.
function browserOnlyReading(
  target: JsonObject,
  why: "not_on_this_device" | "no_time_left",
): JsonObject {
  const lastStatus = target.lastStatus;
  return {
    ...visibleStoreReading(
      target.supplierName,
      {
        method: "erp_browser",
        status: lastStatus === "login_required" || lastStatus === "blocked"
          ? lastStatus
          : "no_public_catalog",
        offers: [],
      },
      typeof target.detectedAt === "string" ? target.detectedAt : null,
      true,
    ),
    browser: why,
  };
}

/// Tres lecturas seguidas que el navegador del ERP no pudo hacer (la página
/// no se entiende o está protegida) descansan unas horas: abrir un navegador
/// en cada pregunta para llegar a lo mismo gasta el tiempo de la respuesta.
/// Un ingreso pendiente no descansa: la persona puede entrar en cualquier
/// momento. Un sitio que no abre desde aquí tampoco (2026-12-14): la app lo
/// dice en segundos, sin abrir el navegador, y lo lee otro equipo.
function browserIsResting(target: JsonObject, now: number): boolean {
  const status = target.browserLastStatus;
  const failedAt = typeof target.browserLastFailureAt === "string"
    ? Date.parse(target.browserLastFailureAt)
    : NaN;
  return (status === "unreadable" || status === "blocked") &&
    typeof target.browserConsecutiveFailures === "number" &&
    target.browserConsecutiveFailures >= SUPPLIER_STORE_FAILURES_BEFORE_REST &&
    Number.isFinite(failedAt) && now - failedAt < SUPPLIER_STORE_FAILURE_REST_MS;
}

/// Lo último que el navegador no pudo hacer, dicho sin volver a abrirlo.
function restingBrowserReading(target: JsonObject): JsonObject {
  return visibleStoreReading(
    target.supplierName,
    { method: "erp_browser", status: target.browserLastStatus as string, offers: [] },
    target.browserLastFailureAt as string,
    true,
  );
}

interface ServerStorePlan {
  kind: "server";
  target: JsonObject;
  origin: string;
  knownMethod: string | null;
}
interface BrowserStorePlan {
  kind: "browser";
  target: JsonObject;
  origin: string;
}
type StorePlan = { kind: "final"; item: JsonObject } | ServerStorePlan | BrowserStorePlan;

/// Por dónde se lee cada tienda en esta pregunta: lo leído hace poco se
/// reutiliza; lo que se sabe del navegador va al navegador; lo demás lo
/// intenta el servidor.
function planStoreRead(
  target: JsonObject,
  now: number,
  browserAvailable: boolean,
  withoutBrowser: "not_on_this_device" | "no_time_left",
  accountBrowser: boolean,
  hasOtherNames: boolean,
): StorePlan {
  // Un proveedor que no vende en línea, o un mercado, medido hace menos de un
  // mes: no hay qué abrir.
  if (catalogNoteIsFresh(target, now)) {
    return {
      kind: "final",
      item: visibleStoreReading(
        target.supplierName,
        { method: "none", status: "no_public_catalog", offers: [] },
        target.catalogNoteAt as string,
        true,
      ),
    };
  }
  // Con cuenta del taller y una app que inicia su sesión, se lee por el
  // navegador aunque la tienda tenga una conexión pública: el servidor sólo
  // ve el precio público.
  const readsWithAccount = accountBrowser && target.hasAccount === true &&
    !browserIsResting(target, now);
  const recent = target.recentReading;
  if (recent !== null && typeof recent === "object" && !Array.isArray(recent)) {
    const reading = recent as JsonObject;
    const fromBrowser = reading.readBy === "erp_browser";
    if (
      typeof reading.method === "string" && typeof reading.status === "string" &&
      // Lo que el servidor leyó hace poco no reemplaza la lectura con la
      // cuenta, si esta app puede hacerla.
      (fromBrowser || !readsWithAccount)
    ) {
      return {
        kind: "final",
        item: {
          ...visibleStoreReading(
            target.supplierName,
            {
              method: reading.method,
              status: fromBrowser
                ? provenBrowserStatus(reading.status, reading.readerVersion, hasOtherNames)
                : reading.status,
              offers: reading.offers ?? [],
            },
            typeof reading.checkedAt === "string" ? reading.checkedAt : null,
            true,
          ),
          ...accountOfReading(target, {
            readBy: fromBrowser ? "erp_browser" : "server",
            browserMethod: reading.browserMethod,
            accountSession: reading.accountSession,
            status: reading.status,
          }, now),
        },
      };
    }
  }
  const origin = canonicalStoreOrigin(target.website);
  if (!origin) {
    // Sin sitio en la ficha no hay nada que abrir: es eso lo que se dice, no
    // que su tienda no tenga una conexión legible.
    const hasWebsite = typeof target.website === "string" && target.website.trim() !== "";
    return {
      kind: "final",
      item: visibleStoreReading(
        target.supplierName,
        { method: "none", status: hasWebsite ? "no_public_catalog" : "no_website", offers: [] },
        null,
        false,
      ),
    };
  }
  if (readsWithAccount) return { kind: "browser", target, origin };
  const knownMethod = typeof target.method === "string" ? target.method : null;
  const lastStatus = target.lastStatus;
  // Lo que se DETECTÓ de un portal —pide clave, está protegido, no tiene una
  // conexión que el servidor sepa leer, o lo leyó el navegador del ERP— vale
  // una semana sin volver a golpearlo desde el servidor. Una tienda que sólo
  // no contestó no es eso: el 2026-12-13 la tienda de un proveedor estaba en
  // mantención a las 00:06 y a las 00:26 el asistente dijo «no publica el
  // catálogo», y lo habría dicho una semana.
  const detectedAt = typeof target.detectedAt === "string" ? Date.parse(target.detectedAt) : NaN;
  const detectionIsFresh = Number.isFinite(detectedAt) &&
    now - detectedAt < SUPPLIER_STORE_DETECTION_TTL_MS;
  // El navegador, cuando lo hay; y si viene fallando, lo que dijo la última vez.
  const toBrowser = (): StorePlan =>
    browserIsResting(target, now)
      ? { kind: "final", item: restingBrowserReading(target) }
      : { kind: "browser", target, origin };
  if (knownMethod === "erp_browser" && detectionIsFresh) {
    if (browserAvailable) return toBrowser();
    if (
      lastStatus === "login_required" || lastStatus === "blocked" ||
      lastStatus === "no_public_catalog" || typeof target.browserMethod === "string"
    ) {
      return { kind: "final", item: browserOnlyReading(target, withoutBrowser) };
    }
  }
  const serverIsFailing = (lastStatus === "unreachable" || lastStatus === "unreadable") &&
    typeof target.consecutiveFailures === "number" && target.consecutiveFailures >= 1;
  // Una tienda que al servidor nunca le contestó (en mantención, o que sólo
  // contesta desde Chile) va derecho al navegador: esperar otra vez el corte
  // del servidor gasta el tiempo de la respuesta.
  if (browserAvailable && serverIsFailing && !isPublicStoreMethod(knownMethod)) {
    return toBrowser();
  }
  // Tres veces seguidas sin contestar: descansa unas horas en vez de esperar
  // el corte en cada pregunta. Se sigue diciendo que no contestó.
  const lastFailureAt = typeof target.lastFailureAt === "string"
    ? Date.parse(target.lastFailureAt)
    : NaN;
  if (
    serverIsFailing &&
    (target.consecutiveFailures as number) >= SUPPLIER_STORE_FAILURES_BEFORE_REST &&
    Number.isFinite(lastFailureAt) && now - lastFailureAt < SUPPLIER_STORE_FAILURE_REST_MS
  ) {
    if (browserAvailable && !browserIsResting(target, now)) {
      return { kind: "browser", target, origin };
    }
    return {
      kind: "final",
      item: visibleStoreReading(
        target.supplierName,
        { method: knownMethod ?? "none", status: lastStatus as string, offers: [] },
        target.lastFailureAt as string,
        true,
      ),
    };
  }
  return { kind: "server", target, origin, knownMethod };
}

/// La tienda leída por el servidor. `good` dice si contestó (con o sin
/// resultados); lo demás puede pasar al navegador del ERP.
async function readStoreFromServer(
  plan: ServerStorePlan,
  query: string,
  otherNames: readonly string[],
  client: AgentRpcClient,
  reader: SupplierStoreReader | undefined,
  signal: AbortSignal,
  context: AgentToolExecutionContext | undefined,
  now: number,
): Promise<{ item: JsonObject; good: boolean }> {
  const { target, origin, knownMethod } = plan;
  if (!reader) {
    return {
      item: visibleStoreReading(
        target.supplierName,
        { method: knownMethod ?? "none", status: "unreadable", offers: [] },
        null,
        false,
      ),
      good: false,
    };
  }
  let reading: SupplierStoreReading;
  try {
    reading = await reader.read(
      {
        origin,
        query,
        knownMethod: isPublicStoreMethod(knownMethod) ? knownMethod : null,
        ...(otherNames.length > 0 ? { otherNames } : {}),
      },
      AbortSignal.any([signal, AbortSignal.timeout(SUPPLIER_STORE_READ_TIMEOUT_MS)]),
    );
  } catch (_) {
    reading = {
      method: isPublicStoreMethod(knownMethod) ? knownMethod : "none",
      status: "unreachable",
      offers: [],
    };
  }
  const checkedAt = new Date().toISOString();
  // Anotar es para la próxima pregunta y para la salud del proveedor; si no
  // se pudo, la respuesta de ahora igual vale.
  try {
    await client.rpc(
      "assistant_record_supplier_store_reading_v1",
      {
        p_supplier_id: target.entityId as string,
        p_query: query,
        p_method: reading.method,
        p_status: reading.status,
        p_offers: reading.offers.map((offer) => ({ ...offer })) as unknown as JsonValue,
        p_origin: origin,
        p_run_id: context?.runId ?? null,
      },
      AbortSignal.any([signal, AbortSignal.timeout(4_000)]),
    );
  } catch (_) {
    // La lectura no quedó anotada; se contesta igual con lo leído.
  }
  return {
    item: {
      ...visibleStoreReading(target.supplierName, reading, checkedAt, false),
      ...accountOfReading(target, { readBy: "server", status: reading.status }, now),
    },
    good: reading.status === "ok" || reading.status === "no_matches",
  };
}

/// Los pedidos al navegador del ERP de una llamada, y la espera de lo que la
/// app va anotando. La app lee en un navegador sin ventana con la sesión del
/// taller; la clave del portal nunca pasa por aquí.
///
/// Un sitio que no abre desde ese equipo (Comercial Ciclo sólo contesta desde
/// Chile) se le pide a otro de la misma tienda con el ERP abierto: el pedido
/// queda en la base, lo toma el que sí lo alcanza y su lectura vuelve por la
/// misma puerta (`20261214070000`).
class SupplierBrowserReadings {
  private readonly pending = new Map<string, Set<string>>();
  private readonly everAsked = new Map<string, string>();
  private readonly found = new Map<string, JsonObject>();
  private readonly elsewhere = new Map<
    string,
    { requestId: string; askedAt: number; claimed: boolean; own: JsonObject }
  >();

  constructor(
    private readonly bridge: AgentClientToolBridge,
    private readonly client: AgentRpcClient,
    private readonly tenantId: string,
    private readonly query: string,
    private readonly signal: AbortSignal,
    private readonly endsAt: number,
    private readonly clock: AgentToolClock,
    private readonly runId: string | null,
    private readonly otherNames: readonly string[],
    private readonly canDelegate: boolean,
  ) {}

  asked(supplierId: string): boolean {
    return this.everAsked.has(supplierId);
  }

  request(plans: readonly StorePlan[]): void {
    const stores = plans.flatMap((plan) =>
      plan.kind === "browser"
        ? [{
          supplierId: plan.target.entityId as string,
          supplierName: plan.target.supplierName as string,
          origin: plan.origin,
          browserMethod: typeof plan.target.browserMethod === "string"
            ? plan.target.browserMethod
            : null,
          // Si el taller tiene cuenta ahí, y si vale la pena intentar el
          // ingreso (no falló hace poco con esta misma clave).
          hasAccount: plan.target.hasAccount === true,
          signIn: plan.target.hasAccount === true &&
            plan.target.accountSignInMayBeTried === true,
        }]
        : []
    );
    const remaining = this.endsAt - this.clock.now();
    if (stores.length === 0 || remaining < SUPPLIER_BROWSER_MIN_WAIT_MS) return;
    const sent: string[] = [];
    for (
      let start = 0;
      start < stores.length;
      start += SUPPLIER_BROWSER_MAX_STORES_PER_REQUEST
    ) {
      const part = stores.slice(start, start + SUPPLIER_BROWSER_MAX_STORES_PER_REQUEST);
      const id = this.bridge.request(SUPPLIER_STORE_BROWSER_TOOL, {
        query: this.query,
        // Una app anterior no los mira y pregunta como siempre.
        ...(this.otherNames.length > 0 ? { otherNames: this.otherNames } : {}),
        budgetMs: remaining - SUPPLIER_BROWSER_APP_MARGIN_MS,
        stores: part,
      });
      if (!id) continue;
      this.pending.set(id, new Set(part.map((store) => store.supplierId)));
      for (const store of part) {
        this.everAsked.set(store.supplierId, store.supplierName);
        sent.push(store.supplierName);
      }
    }
    if (sent.length === 0) return;
    this.bridge.status(`Revisando ${sent.join(", ")} en el navegador del ERP…`);
  }

  async collect(): Promise<Map<string, JsonObject>> {
    let wait = SUPPLIER_BROWSER_FIRST_POLL_MS;
    while (this.pending.size > 0 || this.elsewhere.size > 0) {
      const remaining = this.endsAt - this.clock.now();
      if (remaining <= 0) break;
      await this.clock.sleep(Math.min(wait, remaining), this.signal);
      wait = SUPPLIER_BROWSER_POLL_MS;
      for (const [requestId, waiting] of [...this.pending]) {
        for (const reading of (await this.read(requestId)).items) {
          const supplierId = reading.entityId as string;
          if (!waiting.delete(supplierId)) continue;
          if (
            reading.status === "unreachable" && await this.askElsewhere(supplierId, reading)
          ) continue;
          this.found.set(supplierId, reading);
        }
        if (waiting.size === 0) this.pending.delete(requestId);
      }
      await this.collectElsewhere();
    }
    // Se acabó el tiempo. Desde aquí el sitio no contestó, y eso ya se sabe:
    // se dice junto con que otro equipo lo sigue intentando (su lectura queda
    // para la pregunta siguiente) o que nadie lo tomó. El 2026-12-14 una tienda
    // caída, sin contestarle a ninguno de los dos, salió como «todavía se
    // estaba revisando».
    for (const [supplierId, ask] of this.elsewhere) {
      this.found.set(supplierId, { ...ask.own, otherDevice: ask.claimed ? "reading" : "none" });
    }
    return this.found;
  }

  /// Le pide a otro equipo de la tienda el sitio que el de quien pregunta no
  /// alcanzó. Falso si no queda tiempo o la base no lo aceptó: vale lo que
  /// dijo el equipo propio.
  private async askElsewhere(supplierId: string, own: JsonObject): Promise<boolean> {
    if (!this.canDelegate || this.endsAt - this.clock.now() < SUPPLIER_BROWSER_MIN_WAIT_MS) {
      return false;
    }
    try {
      const value = await this.client.rpc(
        "assistant_request_supplier_read_v1",
        { p_supplier_id: supplierId, p_query: this.query, p_run_id: this.runId },
        AbortSignal.any([this.signal, AbortSignal.timeout(4_000)]),
      ) as Record<string, unknown> | null;
      if (
        !value || typeof value !== "object" || value.authorityTenantId !== this.tenantId ||
        typeof value.requestId !== "string"
      ) return false;
      this.elsewhere.set(supplierId, {
        requestId: value.requestId,
        askedAt: this.clock.now(),
        claimed: false,
        own,
      });
    } catch (_) {
      if (this.signal.aborted) throw this.signal.reason;
      return false;
    }
    this.bridge.status(`Leyendo ${this.everAsked.get(supplierId)} desde otro equipo…`);
    return true;
  }

  private async collectElsewhere(): Promise<void> {
    for (const [supplierId, ask] of [...this.elsewhere]) {
      const answer = await this.read(ask.requestId);
      const reading = answer.items.find((item) => item.entityId === supplierId);
      ask.claimed ||= answer.claimed;
      if (reading) {
        this.elsewhere.delete(supplierId);
        this.found.set(supplierId, { ...reading, readFrom: "other_device" });
      } else if (
        !ask.claimed && this.clock.now() - ask.askedAt >= SUPPLIER_ELSEWHERE_CLAIM_WAIT_MS
      ) {
        this.elsewhere.delete(supplierId);
        this.found.set(supplierId, { ...ask.own, otherDevice: "none" });
      }
    }
  }

  /// Lo anotado hasta ahora para un pedido, y si otro equipo lo tomó. Una
  /// consulta que falla no corta la espera: se vuelve a preguntar en la vuelta
  /// siguiente.
  private async read(requestId: string): Promise<{ items: JsonObject[]; claimed: boolean }> {
    try {
      const value = await this.client.rpc(
        "assistant_supplier_browser_readings_v1",
        { p_request_id: requestId },
        AbortSignal.any([this.signal, AbortSignal.timeout(3_000)]),
      ) as Record<string, unknown> | null;
      if (
        !value || typeof value !== "object" || value.authorityTenantId !== this.tenantId ||
        !Array.isArray(value.items)
      ) {
        return { items: [], claimed: false };
      }
      const items = (value.items as unknown[]).filter((item): item is JsonObject =>
        item !== null && typeof item === "object" && !Array.isArray(item) &&
        typeof (item as JsonObject).entityId === "string" &&
        typeof (item as JsonObject).status === "string"
      );
      return { items, claimed: value.claimed === true };
    } catch (_) {
      if (this.signal.aborted) throw this.signal.reason;
      return { items: [], claimed: false };
    }
  }
}

function modelVisiblePublicResearchSources(
  sources: readonly JsonObject[],
  accounting: PublicResearchAccounting,
): readonly JsonObject[] {
  if (!Array.isArray(sources)) {
    throw new PublicResearchError("invalid_response", accounting);
  }
  return Object.freeze(sources.map((source) => {
    if (
      !isRecord(source) || typeof source.title !== "string" ||
      typeof source.url !== "string" || typeof source.snippet !== "string" ||
      (source.publishedAt !== undefined && typeof source.publishedAt !== "string")
    ) {
      throw new PublicResearchError("invalid_response", accounting);
    }
    return Object.freeze({
      title: source.title,
      url: source.url,
      snippet: source.snippet,
      ...(source.publishedAt === undefined ? {} : { publishedAt: source.publishedAt }),
    });
  }));
}

function modelVisiblePublicResearchTargets(
  completeness: PublicResearchEvidenceCompleteness,
): readonly JsonObject[] {
  return completeness.targets.map((target) => ({
    id: target.id,
    fact: target.fact,
    position: target.position,
    state: target.state,
    evidence: target.evidence.map((item) => ({
      sourceUrl: item.sourceUrl,
      quote: item.quote,
    })),
  }));
}

function throwIfAborted(signal: AbortSignal): void {
  if (signal.aborted) throw new DOMException("Request aborted", "AbortError");
}

const fitFactKeys: Record<FitFact, string> = {
  valvula: "valveType",
  transmision: "drivetrainConfig",
  freno: "brakeType",
  discoMm: "rotorSizeMm",
  anclajeDisco: "rotorMount",
  hoyos: "spokeHoles",
  nucleo: "freehubType",
  anchoCajaMm: "bbShellWidthMm",
  puntaEje: "spindleInterface",
  largoEjeMm: "spindleLengthMm",
  roscaPedal: "pedalThread",
  manubrioCentroMm: "handlebarClampMm",
  manubrioPunoMm: "controlsBarDiameterMm",
  tuboHorquilla: "steererFit",
  tijaMm: "seatpostDiameterMm",
  formaPastilla: "brakePadShape",
  tipoBici: "bikeType",
};

function fitParameters(args: JsonObject): JsonObject {
  const problem = fitArgumentError(args);
  if (problem) throw new InvalidToolArguments(problem);
  const told: JsonObject = {};
  for (const key of ["model", "wheel", "tire"]) {
    const value = normalizedOptionalQuery(args[key]);
    if (value) told[key] = value;
  }
  const facts: JsonObject = {};
  if (isRecord(args.facts)) {
    for (const [key, field] of Object.entries(fitFactKeys)) {
      const value = args.facts[key];
      if (value != null) facts[field] = fitCodes[key]?.[String(value)] ?? value;
    }
  }
  if (Object.keys(facts).length) told.facts = facts;
  return {
    p_bike_id: typeof args.bikeId === "string" ? args.bikeId.toLowerCase() : null,
    p_told: args.bikeId ? null : told,
    p_family: typeof args.part === "string" ? fitFamilies[args.part] : null,
    p_products: Array.isArray(args.productIds) && args.productIds.length
      ? args.productIds.map((id) => String(id).toLowerCase())
      : null,
  };
}

function fitCorrection(error: unknown): string | undefined {
  if (error instanceof InvalidToolArguments) return error.detail;
  const detail = error instanceof SupabaseUserDataError ? error.detail : undefined;
  if (detail === "bike_not_found") {
    return "Revisa bikeId en el ERP o describe la bici sin ese UUID.";
  }
  if (detail === "bike_not_described") {
    return "Indica bikeId, modelo, aro, neumático o algún dato de facts.";
  }
  if (detail?.startsWith("bike_fact_not_valid:")) {
    const keys = detail.slice(detail.indexOf(":") + 1).trim().split(/,\s*/);
    const fields = Object.entries(fitFactKeys).filter(([, field]) => keys.includes(field));
    const names = fields.map(([key]) => "facts." + key).join(", ");
    return `Revisa ${names || "facts"}. Usa sólo valores permitidos o deja el dato en null.`;
  }
  if (error instanceof SupabaseUserDataError && error.outcome === "idempotency_conflict") {
    return "Revisa los datos de la bici y usa sólo valores permitidos.";
  }
}

const fitVerdicts: Record<string, string> = {
  fits: "le va, confirmado",
  conditional: "requiere una condición",
  matches: "debería irle, sin confirmar",
  unknown: "falta información",
  differs: "no coincide con lo que se sabe",
  no: "no le va",
  conflict: "hay datos contradictorios",
};

const fitMarks: Record<string, string> = {
  missing: "falta el dato",
  clash: "datos contradictorios",
  maybe: "por confirmar",
  with: "con condición",
  no: "no coincide",
};

function fitRows(value: JsonValue): JsonObject[] {
  if (value == null) return [];
  if (!Array.isArray(value) || !value.every(isRecord)) throw new Error("invalid fit rows");
  return value;
}

function fitText(value: JsonValue): string {
  if (typeof value !== "string" || !value.trim() || utf8Bytes(value) > FIELD_BYTES) {
    throw new Error("invalid fit text");
  }
  return value;
}

function fitProduct(p: JsonObject, requested: JsonValue): JsonObject {
  if (
    !validUuidValue(p.product_id) ||
    (Array.isArray(requested) && !requested.includes(p.product_id)) ||
    typeof p.verdict !== "string" || !Object.hasOwn(fitVerdicts, p.verdict) ||
    (p.price != null && !finiteNumber(p.price)) || !Number.isSafeInteger(p.stock)
  ) {
    throw new Error("invalid fit product");
  }
  const marks = fitRows(p.marks).filter((m) => m.says !== "yes").map((m) => {
    if (
      !nullableEnum(m.who ?? null, ["part", "bike"]) ||
      typeof m.says !== "string" || !Object.hasOwn(fitMarks, m.says)
    ) {
      throw new Error("invalid fit mark");
    }
    return {
      label: fitText(m.label),
      says: fitMarks[m.says],
      ...(m.who ? { who: m.who === "bike" ? "bici" : "repuesto" } : {}),
      ...(m.has ? { has: fitText(m.has) } : {}),
      ...(m.solve ? { solve: fitText(m.solve) } : {}),
    };
  });
  return {
    name: fitText(p.name),
    price: p.price ?? null,
    stock: p.stock,
    verdict: fitVerdicts[p.verdict],
    ...(marks.length ? { marks } : {}),
  };
}

function fitBoard(raw: unknown, parameters: JsonObject, authority: AgentAuthority) {
  if (
    !isRecord(raw) || raw.bike_id !== parameters.p_bike_id || raw.family !== parameters.p_family ||
    !Array.isArray(raw.parts) || (raw.bike != null && !isRecord(raw.bike))
  ) {
    throw new Error("invalid fit board");
  }
  // La ficha del modelo y los productos traen UUID, fotos y otros datos que no hacen falta aquí.
  const bike: JsonObject = {};
  if (isRecord(raw.bike)) {
    for (const key of ["name", "versions", "ask"]) {
      if (raw.bike[key]) bike[key] = fitText(raw.bike[key]);
    }
    if (Array.isArray(raw.bike.wheels)) bike.wheels = raw.bike.wheels.map(fitText);
    if (raw.bike.could_be) bike.could_be = fitRows(raw.bike.could_be).map((m) => fitText(m.name));
  }
  const items: JsonObject[] = [];
  let hasMore = false;
  for (const row of fitRows(raw.parts)) {
    const part = Object.keys(fitFamilies).find((key) => fitFamilies[key] === row.family);
    if (
      !part || (raw.family && row.family !== raw.family) ||
      !nullableEnum(row.side ?? null, ["front", "rear"]) ||
      ![row.matches, row.confirmed, row.in_stock, row.undecided].every((n) =>
        boundedInteger(n, 0, Number.MAX_SAFE_INTEGER)
      )
    ) {
      throw new Error("invalid fit part");
    }
    const item: JsonObject = {
      part,
      matches: row.matches,
      confirmed: row.confirmed,
      in_stock: row.in_stock,
    };
    if (row.side) item.side = row.side === "front" ? "adelante" : "atrás";
    if (row.takes) item.takes = fitText(row.takes);
    if (raw.family || parameters.p_products) {
      if (row.not_worn === true) item.not_worn = true;
      if (row.ask) item.ask = fitText(row.ask);
      if (Array.isArray(row.missing)) item.missing = row.missing.map(fitText);
      if (row.knows) {
        item.knows = fitRows(row.knows).map((k) => ({
          label: fitText(k.label),
          // Cuando dos fuentes chocan, la lectura no elige una medida.
          ...(k.says != null ? { says: fitText(k.says) } : {}),
          from: fitText(k.from),
          sure: k.sure === true,
        }));
      }
      const products = fitRows(row.products).map((p) => fitProduct(p, parameters.p_products));
      if (products.length > 60) throw new Error("invalid fit product count");
      const stocked = products.filter((p) => Number(p.stock) > 0);
      item.products = [...stocked, ...products.filter((p) => Number(p.stock) <= 0).slice(0, 12)];
      // total también cuenta los que no van. El tope de 60 de la RPC ya pudo recortar opciones.
      const count = parameters.p_products
        ? products.length
        : Number(row.matches) + Number(row.undecided);
      item.omitted = Math.max(count, products.length) - item.products.length;
      hasMore ||= item.omitted > 0;
    } else if (!row.takes && !row.matches) continue;
    items.push(item);
  }
  const result = validateEnvelopeBase(
    {
      authorityTenantId: authority.tenantId,
      asOf: new Date().toISOString(),
      status: items.length ? "success" : "verifiedEmpty",
      items,
      resultCount: items.length,
      hasMore,
    },
    authority,
    MAX_FIT_ROWS,
  );
  return { result, bike: Object.keys(bike).length ? bike : undefined };
}

function boundedSearchParameters(args: JsonObject): JsonObject {
  return { p_query: args.query, p_limit: args.limit };
}

function inventorySchemaInspectionParameters(args: JsonObject): JsonObject {
  if (
    !hasExactKeys(args, ["query", "category"]) ||
    typeof args.query !== "string" || !args.query.trim() ||
    utf8Bytes(args.query.trim()) > 240 ||
    !(args.category === null ||
      (typeof args.category === "string" && args.category.trim() &&
        utf8Bytes(args.category.trim()) <= 160))
  ) throw new InvalidToolArguments();
  return {
    p_query: args.query.trim(),
    p_category: typeof args.category === "string" ? args.category.trim() : null,
  };
}

/// Lo que el modelo NO tiene que decidir para buscar un producto.
///
/// Pedirle nueve campos obligatorios —incluidos dos arreglos casi siempre
/// vacíos y un objeto `sort` con dos subcampos— hacía que una de cada dos
/// búsquedas se rechazara por argumentos inválidos. Cada rechazo gasta una de
/// las cinco rondas del turno, así que el asistente moría en
/// `agent_budget_exhausted` sin haber hecho nada malo salvo omitir
/// `operationalPredicates: []`. Estos valores no aflojan ninguna garantía: son
/// exactamente los que el propio esquema ya declaraba como neutros, y todo lo
/// demás se sigue validando igual.
const inventorySearchDefaults: Readonly<JsonObject> = {
  sort: { field: "relevance", direction: "desc" },
  limit: 10,
  selectionMode: "all_matches",
  technicalPredicates: [],
  operationalPredicates: [],
};

function inventorySearchParameters(
  rawArgs: JsonObject,
  context?: AgentToolExecutionContext,
): JsonObject {
  const args: JsonObject = { ...inventorySearchDefaults, ...rawArgs };
  if (
    !hasExactKeys(args, [
      "query",
      "category",
      "availability",
      "presentation",
      "sort",
      "limit",
      "selectionMode",
      "technicalPredicates",
      "operationalPredicates",
    ]) ||
    !(args.query === null ||
      (typeof args.query === "string" && args.query.trim() &&
        utf8Bytes(args.query.trim()) <= 240)) ||
    !(args.category === null ||
      (typeof args.category === "string" && args.category.trim() &&
        utf8Bytes(args.category.trim()) <= 160)) ||
    !["any", "in_stock", "low_stock", "out_of_stock"].includes(
      String(args.availability),
    ) ||
    !["answer", "open_list", "open_list_with_analysis"].includes(
      String(args.presentation),
    ) ||
    !isRecord(args.sort) ||
    !hasExactKeys(args.sort, ["field", "direction"]) ||
    !["relevance", "name", "stock", "minimum_stock", "price", "margin", "sold_recently"].includes(
      String(args.sort.field),
    ) ||
    !["asc", "desc"].includes(String(args.sort.direction)) ||
    !boundedInteger(args.limit, 1, 10) ||
    !["all_matches", "top_n"].includes(String(args.selectionMode))
  ) throw new InvalidToolArguments();
  // Ordenar por relevancia no tiene dirección: el ranking de identidad ya viene
  // de mayor a menor. El esquema permitía `relevance` + `asc` y el ejecutor lo
  // rechazaba, así que el modelo perdía una ronda del turno por una
  // combinación que el propio esquema le ofrecía y que además no significa
  // nada. Se normaliza en vez de rechazarse.
  const sortDirection = args.sort.field === "relevance" ? "desc" : args.sort.direction;
  const technicalPredicates = normalizedInventoryTechnicalPredicates(
    args.technicalPredicates,
  );
  const operationalPredicates = normalizedInventoryOperationalPredicates(
    args.operationalPredicates,
  );
  return {
    p_query: typeof args.query === "string" ? args.query.trim() : null,
    p_category: typeof args.category === "string" ? args.category.trim() : null,
    p_availability: args.availability,
    // La pregunta sólo viaja a la RPC interna de inventario. Permite recuperar
    // la medida o la válvula cuando el modelo abrevia la frase.
    ...(context?.currentUserMessage
      ? { p_request: Array.from(context.currentUserMessage).slice(0, 1024).join("") }
      : {}),
    p_technical_predicates: technicalPredicates,
    p_operational_predicates: operationalPredicates,
    p_sort_field: args.sort.field,
    p_sort_direction: sortDirection,
    p_limit: args.limit,
    p_selection_mode: args.selectionMode,
  };
}

function basketSupplierParameters(args: JsonObject): JsonObject {
  if (
    !hasExactKeys(args, ["queries", "limit"]) ||
    !Array.isArray(args.queries) ||
    args.queries.length < 2 || args.queries.length > 6 ||
    args.queries.some((line) =>
      typeof line !== "string" || !line.trim() || utf8Bytes(line.trim()) > 240
    ) ||
    !boundedInteger(args.limit, 1, 5)
  ) throw new InvalidToolArguments();
  return {
    p_queries: args.queries.map((line) => (line as string).trim()),
    p_limit: args.limit,
  };
}

function supplierRankingParameters(args: JsonObject): JsonObject {
  if (
    !hasExactKeys(args, ["query", "category", "brand", "limit"]) ||
    !optionalBoundedText(args.query, 240) ||
    !optionalBoundedText(args.category, 160) ||
    !optionalBoundedText(args.brand, 80) ||
    // Sin nada que acotar la pregunta sería «a quién le compramos todo», que
    // devuelve el ranking completo de proveedores disfrazado de análisis.
    (args.query === null && args.category === null && args.brand === null) ||
    !boundedInteger(args.limit, 1, 5)
  ) throw new InvalidToolArguments();
  return {
    p_query: typeof args.query === "string" ? args.query.trim() : null,
    p_category: typeof args.category === "string" ? args.category.trim() : null,
    p_brand: typeof args.brand === "string" ? args.brand.trim() : null,
    p_limit: args.limit,
  };
}

function optionalBoundedText(value: unknown, maxBytes: number): boolean {
  return value === null ||
    (typeof value === "string" && value.trim().length > 0 &&
      utf8Bytes(value.trim()) <= maxBytes);
}

function purchaseRankingParameters(args: JsonObject): JsonObject {
  if (
    !hasExactKeys(args, ["catalogItemId", "query", "profile", "limit"]) ||
    !(args.catalogItemId === null || validUuidValue(args.catalogItemId)) ||
    !(args.query === null ||
      (typeof args.query === "string" && args.query.trim() &&
        utf8Bytes(args.query.trim()) <= 240)) ||
    ((args.catalogItemId === null) === (args.query === null)) ||
    !["balanced", "profitability", "urgent_local"].includes(
      String(args.profile),
    ) ||
    !boundedInteger(args.limit, 1, 10)
  ) throw new InvalidToolArguments();
  return {
    p_query: typeof args.query === "string" ? args.query.trim() : null,
    p_product_id: args.catalogItemId,
    p_profile: args.profile,
    p_limit: args.limit,
  };
}

function purchaseScenarioParameters(args: JsonObject): JsonObject {
  if (
    !hasExactKeys(args, ["items", "profile", "maxSuppliers", "limit"]) ||
    !Array.isArray(args.items) || args.items.length < 2 || args.items.length > 8 ||
    !["balanced", "profitability", "urgent_local"].includes(
      String(args.profile),
    ) ||
    !boundedInteger(args.maxSuppliers, 1, 3) ||
    !boundedInteger(args.limit, 1, 3)
  ) throw new InvalidToolArguments();

  const lineReferences = new Set<string>();
  const items = args.items.map((item) => {
    if (
      !isRecord(item) ||
      !hasExactKeys(item, ["lineRef", "productId", "quantity", "sourcingMode"]) ||
      typeof item.lineRef !== "string" ||
      !/^line-[1-8]$/.test(item.lineRef) ||
      lineReferences.has(item.lineRef) ||
      !validUuidValue(item.productId) ||
      !finiteNumber(item.quantity) || (item.quantity as number) < 0.001 ||
      (item.quantity as number) > 999999 ||
      !["stock_first", "external_only"].includes(String(item.sourcingMode))
    ) throw new InvalidToolArguments();
    lineReferences.add(item.lineRef);
    return {
      lineRef: item.lineRef,
      productId: item.productId,
      quantity: item.quantity,
      sourcingMode: item.sourcingMode,
    };
  });

  return {
    p_items: items,
    p_profile: args.profile,
    p_max_suppliers: args.maxSuppliers,
    p_limit: args.limit,
  };
}

function supplyRequestParameters(args: JsonObject): JsonObject {
  if (
    !hasExactKeys(args, ["items", "profile"]) ||
    !Array.isArray(args.items) || args.items.length < 1 || args.items.length > 8 ||
    !["balanced", "profitability", "urgent_local"].includes(String(args.profile))
  ) throw new InvalidToolArguments();

  const items = args.items.map((item, index) => {
    // `categoryId` llega ya resuelto por el runtime desde una `categoryRef`
    // opaca; el modelo nunca escribe un UUID aquí.
    const baseFields = [
      "description",
      "productId",
      "categoryId",
      "commercialTarget",
      "quantity",
      "unit",
      "technicalPredicates",
      "preference",
      "clarification",
      "clarificationRequired",
    ] as const;
    if (
      !isRecord(item) ||
      (!hasExactKeys(item, baseFields) &&
        !hasExactKeys(item, [...baseFields, "clarificationPrompts"])) ||
      !(item.productId === null || validUuidValue(item.productId)) ||
      !(item.categoryId === null || validUuidValue(item.categoryId)) ||
      !validSupplyCommercialTarget(item.commercialTarget) ||
      typeof item.description !== "string" || !item.description.trim() ||
      utf8Bytes(item.description.trim()) > 2000 ||
      !finiteNumber(item.quantity) || (item.quantity as number) < 0.001 ||
      (item.quantity as number) > 999999 ||
      typeof item.unit !== "string" || !item.unit.trim() ||
      utf8Bytes(item.unit.trim()) > 32 ||
      !(item.preference === null ||
        (typeof item.preference === "string" && item.preference.trim() &&
          utf8Bytes(item.preference.trim()) <= 240)) ||
      !(item.clarification === null ||
        (typeof item.clarification === "string" && item.clarification.trim() &&
          utf8Bytes(item.clarification.trim()) <= 500)) ||
      typeof item.clarificationRequired !== "boolean" ||
      (item.clarificationRequired === true && item.clarification === null) ||
      (item.clarificationRequired === true && item.productId !== null) ||
      ("clarificationPrompts" in item &&
        !validSupplyClarificationPrompts(
          item.clarificationPrompts,
          item.clarificationRequired === true,
        ))
    ) throw new InvalidToolArguments();

    // Un objetivo con las tres claves en null NO es un objetivo: la RPC
    // delega en `normalize_commercial_target_internal_v1`, que devolvería `{}`
    // y hace fallar la llamada entera con «Empty commercial target». Ausente y
    // vacío no son lo mismo, y sólo uno de los dos es válido.
    const commercialTarget = normalizedSupplyCommercialTarget(
      item.commercialTarget,
    );
    return {
      lineRef: `line-${index + 1}`,
      description: item.description.trim(),
      productId: item.productId,
      categoryId: item.categoryId,
      ...(commercialTarget === null ? {} : { commercialTarget }),
      quantity: item.quantity,
      unit: item.unit.trim(),
      // Un filtro técnico sin categoría resuelta NO tumba la línea.
      //
      // La base exige «Technical predicates require a resolved category»: si el
      // modelo no logró arrastrar la referencia opaca de categoría, la petición
      // COMPLETA moría. Y esa es la petición típica del taller —«neumáticos 29
      // de gama media»—, donde el 29 ya viaja en la descripción. Se descarta el
      // filtro, no la necesidad: perder un filtro deja una búsqueda más amplia;
      // perder la línea deja al operador sin nada.
      // Con producto exacto resuelto los filtros SÍ valen: la base los acepta
      // contra su ficha. Se descartan sólo cuando la línea no tiene ni producto
      // ni categoría, que es justo cuando la base los rechaza.
      technicalPredicates: item.productId === null && item.categoryId === null
        ? []
        : normalizedInventoryTechnicalPredicates(item.technicalPredicates),
      preference: typeof item.preference === "string" ? item.preference.trim() : null,
      clarification: typeof item.clarification === "string" ? item.clarification.trim() : null,
      clarificationRequired: item.clarificationRequired,
    };
  });

  return { p_items: items, p_profile: args.profile };
}

/// Forma del objetivo comercial **sin marca**.
///
/// `preferredBrandId` queda fuera a propósito: ninguna herramienta acuña
/// referencias de marca hoy, así que declararla haría que el modelo emitiera
/// referencias que nunca resuelven. La base acepta la marca el día que exista
/// una fuente; el esquema no la ofrece hasta entonces.
const supplyCommercialTargetFields = [
  "gama",
  "maxLandedUnitCostNet",
  "minGrossMarginRatio",
] as const;

function validSupplyCommercialTarget(value: JsonValue | undefined): boolean {
  if (value === null) return true;
  if (!isRecord(value) || !hasExactKeys(value, supplyCommercialTargetFields)) {
    return false;
  }
  if (
    !(value.gama === null ||
      (typeof value.gama === "string" &&
        ["economica", "media", "alta"].includes(value.gama)))
  ) return false;
  for (const key of ["maxLandedUnitCostNet", "minGrossMarginRatio"] as const) {
    const candidate = value[key];
    if (candidate === null) continue;
    if (!finiteNumber(candidate)) return false;
  }
  const cost = value.maxLandedUnitCostNet;
  if (cost !== null && ((cost as number) <= 0 || (cost as number) > 999999999)) {
    return false;
  }
  const margin = value.minGrossMarginRatio;
  if (margin !== null && ((margin as number) < 0 || (margin as number) > 1)) {
    return false;
  }
  return true;
}

/// La gama como la dice el taller, no como la escribe la base.
///
/// El vocabulario aceptado es exactamente `alta`, `media` y `economica`.
/// «gama media» —con la palabra delante, que es como se habla— muere, y con
/// ella la petición COMPLETA. Peor: «gama media y alta» es una frase normal del
/// taller y no hay forma de expresarla, porque una línea tiene una sola gama.
///
/// Aquí se traduce lo que tiene una sola lectura posible. Lo que no se entiende
/// NO mata la petición: se descarta el objetivo y la línea sigue viva. El dueño
/// fue explícito (2026-08-23): la gama y el margen se CONSIDERAN, no se exigen;
/// tratarlos como requisito fue lo que llenó de trabas el asistente.
function normalizedSupplyGama(value: JsonValue): JsonValue | undefined {
  if (typeof value !== "string") return undefined;
  const plano = value
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/\bgamas?\b/g, "")
    .replace(/[^a-z]+/g, " ")
    .trim();
  // Con dos gamas en la misma frase no se elige una a dedo: se descarta el
  // objetivo y la línea sigue. Partirla en dos es decisión del modelo, no una
  // que este código pueda tomar sin inventar cantidades.
  const nombradas = ["alta", "media", "economica", "baja", "premium", "barata"]
    .filter((nombre) => new RegExp(`\\b${nombre}\\b`).test(plano));
  if (new Set(nombradas.map(canonicalGama)).size !== 1) return undefined;
  return canonicalGama(nombradas[0]);
}

function canonicalGama(nombre: string): string {
  if (nombre === "premium") return "alta";
  if (nombre === "baja" || nombre === "barata") return "economica";
  return nombre;
}

function normalizedSupplyCommercialTarget(
  value: JsonValue | undefined,
): JsonObject | null {
  if (!isRecord(value)) return null;
  const target: JsonObject = {};
  for (const key of supplyCommercialTargetFields) {
    const candidate = value[key];
    if (candidate === null || candidate === undefined) continue;
    if (key === "gama") {
      const gama = normalizedSupplyGama(candidate);
      if (gama !== undefined) target[key] = gama;
      continue;
    }
    // Los topes fuera de rango se DESCARTAN, no matan la petición. La base
    // exige costo en (0, 999999999] y margen en [0, 1]; un modelo que escribe
    // `maxLandedUnitCostNet: 0` queriendo decir «sin tope» tumbaba la línea
    // entera. Un tope que no se entiende es un tope que no hay.
    if (key === "maxLandedUnitCostNet") {
      if (
        typeof candidate === "number" && Number.isFinite(candidate) &&
        candidate > 0 && candidate <= 999999999
      ) target[key] = candidate;
      continue;
    }
    if (key === "minGrossMarginRatio") {
      if (
        typeof candidate === "number" && Number.isFinite(candidate) &&
        candidate >= 0 && candidate <= 1
      ) target[key] = candidate;
      continue;
    }
    target[key] = candidate;
  }
  return Object.keys(target).length === 0 ? null : target;
}

function validSupplyClarificationPrompts(
  value: JsonValue,
  required: boolean,
): boolean {
  if (!Array.isArray(value) || value.length > 3) return false;
  if (!required) return value.length === 0;
  if (value.length < 1) return false;
  const ids = new Set<string>();
  for (const prompt of value) {
    if (
      !isRecord(prompt) ||
      !hasExactKeys(prompt, [
        "id",
        "question",
        "inputKind",
        "options",
        "unit",
        "allowUnknown",
      ]) ||
      typeof prompt.id !== "string" ||
      !/^[a-z][a-z0-9_]{1,31}$/.test(prompt.id) || ids.has(prompt.id) ||
      typeof prompt.question !== "string" || !prompt.question.trim() ||
      utf8Bytes(prompt.question.trim()) > 320 ||
      !["single_choice", "text", "number"].includes(String(prompt.inputKind)) ||
      !Array.isArray(prompt.options) || prompt.options.length > 5 ||
      typeof prompt.allowUnknown !== "boolean" ||
      !(prompt.unit === null ||
        (typeof prompt.unit === "string" && prompt.unit.trim() &&
          utf8Bytes(prompt.unit.trim()) <= 32))
    ) return false;
    ids.add(prompt.id);
    if (prompt.inputKind === "single_choice") {
      if (prompt.options.length < 2 || prompt.unit !== null) return false;
      const values = new Set<string>();
      for (const option of prompt.options) {
        if (
          !isRecord(option) || !hasExactKeys(option, ["value", "label"]) ||
          typeof option.value !== "string" ||
          !/^[a-z0-9][a-z0-9_-]{0,63}$/.test(option.value) ||
          values.has(option.value) || typeof option.label !== "string" ||
          !option.label.trim() || utf8Bytes(option.label.trim()) > 160
        ) return false;
        values.add(option.value);
      }
    } else if (prompt.options.length !== 0) {
      return false;
    } else if (prompt.inputKind !== "number" && prompt.unit !== null) {
      return false;
    }
  }
  return true;
}

function normalizedSupplyClarificationPrompts(value: JsonValue): JsonObject[] {
  if (!Array.isArray(value)) throw new InvalidToolArguments();
  return value.map((prompt) => {
    if (!isRecord(prompt) || !Array.isArray(prompt.options)) {
      throw new InvalidToolArguments();
    }
    return {
      id: String(prompt.id),
      question: String(prompt.question).trim(),
      inputKind: String(prompt.inputKind),
      options: prompt.options.map((option) => {
        if (!isRecord(option)) throw new InvalidToolArguments();
        return {
          value: String(option.value),
          label: String(option.label).trim(),
        };
      }),
      unit: typeof prompt.unit === "string" ? prompt.unit.trim() : null,
      allowUnknown: prompt.allowUnknown as boolean,
    };
  });
}

function normalizedInventoryTechnicalPredicates(value: JsonValue): JsonValue[] {
  if (!Array.isArray(value) || value.length > 8) throw new InvalidToolArguments();
  const fields = new Set<string>();
  return value.map((predicate) => {
    if (
      !isRecord(predicate) ||
      !hasExactKeys(predicate, ["field", "operator", "values"]) ||
      typeof predicate.field !== "string" ||
      !/^[a-z][a-z0-9_]{1,63}$/.test(predicate.field) ||
      fields.has(predicate.field) ||
      typeof predicate.operator !== "string" ||
      !["eq", "neq", "lt", "lte", "gt", "gte", "between", "in", "contains"]
        .includes(predicate.operator) ||
      !Array.isArray(predicate.values) || predicate.values.length < 1 ||
      predicate.values.length > 10 ||
      (predicate.operator === "between" && predicate.values.length !== 2) ||
      (predicate.operator !== "between" && predicate.operator !== "in" &&
        predicate.values.length !== 1) ||
      predicate.values.some((item) =>
        !["string", "number", "boolean"].includes(typeof item) ||
        (typeof item === "string" &&
          (!item.trim() || utf8Bytes(item.trim()) > 120))
      )
    ) throw new InvalidToolArguments();
    fields.add(predicate.field);
    return {
      field: predicate.field,
      operator: predicate.operator,
      values: predicate.values.map((item) => typeof item === "string" ? item.trim() : item),
    };
  });
}

function normalizedInventoryOperationalPredicates(value: JsonValue): JsonValue[] {
  if (!Array.isArray(value) || value.length > 6) throw new InvalidToolArguments();
  const fields = new Set<string>();
  return value.map((predicate) => {
    if (
      !isRecord(predicate) ||
      !hasExactKeys(predicate, ["field", "operator", "values"]) ||
      typeof predicate.field !== "string" ||
      !["stock", "minimum_stock", "price", "sold_recently"].includes(predicate.field) ||
      fields.has(predicate.field) ||
      typeof predicate.operator !== "string" ||
      !["eq", "neq", "lt", "lte", "gt", "gte", "between", "in"]
        .includes(predicate.operator) ||
      !Array.isArray(predicate.values) || predicate.values.length < 1 ||
      predicate.values.length > 10 ||
      (predicate.operator === "between" && predicate.values.length !== 2) ||
      (predicate.operator !== "between" && predicate.operator !== "in" &&
        predicate.values.length !== 1) ||
      predicate.values.some((item) => typeof item !== "number" || !Number.isFinite(item))
    ) throw new InvalidToolArguments();
    fields.add(predicate.field);
    return {
      field: predicate.field,
      operator: predicate.operator,
      values: [...predicate.values],
    };
  });
}

function workshopQueryParameters(args: JsonObject): JsonObject {
  return {
    p_query: normalizedOptionalQuery(args.query),
    p_horizon: args.horizon,
    p_status: args.status,
    p_priority: args.priority,
    p_limit: args.limit,
  };
}

function normalizedOptionalQuery(value: JsonValue): string | null {
  return typeof value === "string" && value.trim() ? value.trim() : null;
}

function taskQueryParameters(args: JsonObject): JsonObject {
  return {
    ...workshopQueryParameters(args),
    p_assignee: args.assignee,
  };
}

/// Qué argumento estaba mal, no sólo que alguno lo estaba.
///
/// El recibo guardaba `invalid_tool_arguments` a secas, así que un modelo que
/// repite la misma llamada malformada quemaba la mitad de su presupuesto sin
/// dejar rastro de la causa. Medido el 2026-08-22: de cuatro búsquedas de
/// inventario en un turno, dos rechazadas y el turno muerto por
/// `agent_budget_exhausted`.
/// Rechazos del dominio que la base nombra explícitamente. Cada uno tiene una
/// causa que el operador puede entender y, casi siempre, algo que puede hacer;
/// ninguno se arregla reintentando.
const businessRefusals: readonly (readonly [string, string])[] = [
  ["Workshop invoice has financial history", "tool_refused_invoice_already_confirmed"],
  ["Workshop target is unavailable", "tool_refused_job_not_available"],
  ["Workshop bike is unavailable", "tool_refused_bike_not_available"],
  ["Catalog item is unavailable", "tool_refused_catalog_item_not_available"],
];

const businessRefusalMessages: Readonly<Record<string, string>> = {
  tool_refused_invoice_already_confirmed:
    "Ese trabajo ya tiene una factura confirmada, así que no se le pueden " +
    "agregar líneas. Dilo así y ofrece abrir el trabajo o la factura.",
  tool_refused_job_not_available:
    "Ese trabajo no está disponible para modificarse. Dilo así y no reintentes.",
  tool_refused_bike_not_available:
    "Esa bicicleta no está disponible en el trabajo indicado. Dilo así y no " +
    "reintentes.",
  tool_refused_catalog_item_not_available:
    "Ese producto o servicio no está disponible en el catálogo. Dilo así y " +
    "ofrece los nombres parecidos que ya viste.",
};

function businessRefusalCode(error: unknown): string | null {
  const message = error instanceof Error ? error.message : "";
  if (!message) return null;
  for (const [needle, code] of businessRefusals) {
    if (message.includes(needle)) return code;
  }
  return null;
}

class InvalidToolArguments extends Error {
  constructor(readonly detail: string = "") {
    super(detail ? `invalid tool arguments: ${detail}` : "invalid tool arguments");
  }
}

function validateRpcParameters(toolName: string, parameters: JsonObject): void {
  if (toolName === "what_fits") return; // fitParameters valida antes de traducir.
  if (toolName === "prepare_task") {
    if (
      typeof parameters.p_title !== "string" || !parameters.p_title.trim() ||
      utf8Bytes(parameters.p_title) > 160 ||
      !(parameters.p_description === null ||
        (typeof parameters.p_description === "string" &&
          parameters.p_description.trim() && utf8Bytes(parameters.p_description) <= 2000)) ||
      !["low", "normal", "high", "urgent"].includes(String(parameters.p_priority)) ||
      !(parameters.p_due_at === null ||
        (typeof parameters.p_due_at === "string" && isoInstant(parameters.p_due_at))) ||
      !["me", "unassigned", "name"].includes(String(parameters.p_assignee_mode)) ||
      ((parameters.p_assignee_mode === "name") !==
        (typeof parameters.p_assignee_name === "string" &&
          Boolean(parameters.p_assignee_name.trim()) &&
          utf8Bytes(parameters.p_assignee_name) <= 160)) ||
      typeof parameters.p_run_id !== "string" || !validUuid(parameters.p_run_id) ||
      !boundedInteger(parameters.p_provider_attempt_no, 1, 42) ||
      typeof parameters.p_provider_call_hash !== "string" ||
      !/^[0-9a-f]{64}$/.test(parameters.p_provider_call_hash) ||
      typeof parameters.p_arguments_hash !== "string" ||
      !/^[0-9a-f]{64}$/.test(parameters.p_arguments_hash)
    ) throw new InvalidToolArguments();
    return;
  }
  if (toolName === "prepare_stock_event") {
    if (!validPreparationBinding(parameters)) throw new InvalidToolArguments();
    return;
  }
  if (toolName === "prepare_problem_report") {
    // Bytes, no caracteres: los límites son los de la tarjeta y la tabla.
    const evidence = parameters.p_evidence;
    if (
      !["broken", "data_mismatch", "missing", "idea"].includes(String(parameters.p_kind)) ||
      typeof parameters.p_title !== "string" ||
      utf8Bytes(parameters.p_title.trim()) < 3 || utf8Bytes(parameters.p_title.trim()) > 160 ||
      typeof parameters.p_statement !== "string" ||
      utf8Bytes(parameters.p_statement.trim()) < 10 ||
      utf8Bytes(parameters.p_statement.trim()) > 500 ||
      !Array.isArray(evidence) || evidence.length > 4 ||
      !evidence.every((line) =>
        typeof line === "string" && utf8Bytes(line.trim()) >= 1 && utf8Bytes(line.trim()) <= 64
      ) ||
      !validPreparationBinding(parameters)
    ) {
      throw new InvalidToolArguments(
        "title ≤ 160 bytes, statement 10–500 bytes, up to 4 evidence lines ≤ 64 bytes each",
      );
    }
    return;
  }
  if (toolName === "prepare_diagnosis_update") {
    if (
      !validUuidValue(parameters.p_job_id) ||
      !validUuidValue(parameters.p_job_bike_id) ||
      typeof parameters.p_field !== "string" ||
      !/^[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*$/.test(parameters.p_field) ||
      ((typeof parameters.p_number_value === "number") ===
        (typeof parameters.p_text_value === "string")) ||
      !(parameters.p_number_value === null || finiteNumber(parameters.p_number_value)) ||
      !(parameters.p_text_value === null ||
        (typeof parameters.p_text_value === "string" && parameters.p_text_value.trim() &&
          utf8Bytes(parameters.p_text_value) <= 1000)) ||
      !["none", "display_fraction", "percent", "millimeter"].includes(
        String(parameters.p_unit),
      ) ||
      !(parameters.p_expected_updated_at === null ||
        (typeof parameters.p_expected_updated_at === "string" &&
          isoInstant(parameters.p_expected_updated_at))) ||
      !validPreparationBinding(parameters)
    ) throw new InvalidToolArguments();
    return;
  }
  if (toolName === "prepare_workshop_item") {
    if (
      !validUuidValue(parameters.p_job_id) ||
      !(parameters.p_job_bike_id === null || validUuidValue(parameters.p_job_bike_id)) ||
      !validUuidValue(parameters.p_catalog_item_id) ||
      !finiteNumber(parameters.p_quantity) ||
      (parameters.p_quantity as number) < 0.01 ||
      (parameters.p_quantity as number) > 999 ||
      !(parameters.p_notes === null ||
        (typeof parameters.p_notes === "string" && parameters.p_notes.trim() &&
          utf8Bytes(parameters.p_notes) <= 500)) ||
      typeof parameters.p_expected_job_updated_at !== "string" ||
      !isoInstant(parameters.p_expected_job_updated_at) ||
      !validPreparationBinding(parameters)
    ) throw new InvalidToolArguments();
    return;
  }
  if (toolName === "list_today") {
    if (!boundedInteger(parameters.p_limit, 1, 20)) throw new InvalidToolArguments();
    return;
  }
  if (toolName === "list_stock_needs") {
    if (
      !optionalBoundedText(parameters.p_query, 240) ||
      !["to_order", "running_out", "shelf", "surplus", "all"].includes(
        String(parameters.p_scope),
      ) ||
      !boundedInteger(parameters.p_limit, 1, 20)
    ) throw new InvalidToolArguments();
    return;
  }
  if (toolName === "list_incoming_orders") {
    if (!boundedInteger(parameters.p_limit, 1, 10)) throw new InvalidToolArguments();
    return;
  }
  if (toolName === "analyze_business_result") {
    if (!boundedInteger(parameters.p_months, 1, 6)) throw new InvalidToolArguments();
    return;
  }
  if (toolName === "check_available_funds") {
    if (parameters.p_spend !== null && !boundedInteger(parameters.p_spend, 1, 99_999_999)) {
      throw new InvalidToolArguments();
    }
    return;
  }
  if (toolName === CUT_BUSINESS_TOOL_NAME) {
    const filters = parameters.p_filters;
    if (
      !(cutMeasures as readonly string[]).includes(String(parameters.p_measure)) ||
      !(cutDimensions as readonly string[]).includes(String(parameters.p_by)) ||
      (parameters.p_split !== null &&
        !(cutDimensions as readonly string[]).includes(String(parameters.p_split))) ||
      !isoDate(String(parameters.p_start)) || !isoDate(String(parameters.p_end)) ||
      String(parameters.p_start) > String(parameters.p_end) ||
      !["none", "previous", "year"].includes(String(parameters.p_compare)) ||
      !boundedInteger(parameters.p_limit, 1, 24) || !Array.isArray(filters) ||
      filters.length > 3 ||
      !filters.every((one) =>
        isRecord(one) && hasExactKeys(one, ["by", "key"]) &&
        (cutDimensions as readonly string[]).includes(String(one.by)) &&
        typeof one.key === "string" && one.key.trim() !== "" && one.key.length <= 160
      )
    ) throw new InvalidToolArguments();
    return;
  }
  if (toolName === "get_business_snapshot") {
    if (!["today", "tomorrow", "next_7_days"].includes(String(parameters.p_horizon))) {
      throw new InvalidToolArguments();
    }
    return;
  }
  if (toolName === "analyze_cash_and_receivables") {
    if (
      !["today", "next_7_days", "next_30_days"].includes(String(parameters.p_horizon)) ||
      !boundedInteger(parameters.p_limit, 1, 8)
    ) throw new InvalidToolArguments();
    return;
  }
  if (toolName === "analyze_sales_period") {
    const relativePeriods = [
      "today",
      "yesterday",
      "this_week",
      "last_week",
      "last_7_days",
      "this_month",
      "last_month",
      "this_year",
      "last_year",
    ];
    if (
      !["issued", "collected"].includes(String(parameters.p_basis)) ||
      !["relative", "absolute"].includes(String(parameters.p_range_mode)) ||
      (parameters.p_range_mode === "relative" &&
        (!relativePeriods.includes(String(parameters.p_relative_period)) ||
          parameters.p_start_date !== null || parameters.p_end_date !== null)) ||
      (parameters.p_range_mode === "absolute" &&
        (parameters.p_relative_period !== null ||
          typeof parameters.p_start_date !== "string" ||
          typeof parameters.p_end_date !== "string" ||
          !isoDate(parameters.p_start_date) || !isoDate(parameters.p_end_date) ||
          parameters.p_start_date > parameters.p_end_date)) ||
      !["any", "open", "paid", "cancelled"].includes(
        String(parameters.p_invoice_status),
      )
    ) throw new InvalidToolArguments();
    return;
  }
  if (toolName === "get_workshop_job_context") {
    if (!validUuidValue(parameters.p_job_id)) throw new InvalidToolArguments();
    return;
  }
  if (toolName === "rank_basket_suppliers") {
    if (
      !Array.isArray(parameters.p_queries) ||
      parameters.p_queries.length < 2 || parameters.p_queries.length > 6 ||
      parameters.p_queries.some((line) =>
        typeof line !== "string" || !line.trim() || utf8Bytes(line) > 240
      ) ||
      !boundedInteger(parameters.p_limit, 1, 5)
    ) throw new InvalidToolArguments();
    return;
  }
  if (toolName === "rank_purchase_suppliers") {
    if (
      !optionalBoundedText(parameters.p_query, 240) ||
      !optionalBoundedText(parameters.p_category, 160) ||
      !optionalBoundedText(parameters.p_brand, 80) ||
      (parameters.p_query === null && parameters.p_category === null &&
        parameters.p_brand === null) ||
      !boundedInteger(parameters.p_limit, 1, 5)
    ) throw new InvalidToolArguments();
    return;
  }
  if (toolName === "rank_purchase_candidates") {
    if (
      !(parameters.p_query === null ||
        (typeof parameters.p_query === "string" && parameters.p_query.trim() &&
          utf8Bytes(parameters.p_query) <= 240)) ||
      !(parameters.p_product_id === null || validUuidValue(parameters.p_product_id)) ||
      ((parameters.p_query === null) === (parameters.p_product_id === null)) ||
      !["balanced", "profitability", "urgent_local"].includes(
        String(parameters.p_profile),
      ) ||
      !boundedInteger(parameters.p_limit, 1, 10)
    ) throw new InvalidToolArguments();
    return;
  }
  if (toolName === "build_purchase_scenarios") {
    if (
      !Array.isArray(parameters.p_items) ||
      parameters.p_items.length < 2 || parameters.p_items.length > 8 ||
      !["balanced", "profitability", "urgent_local"].includes(
        String(parameters.p_profile),
      ) ||
      !boundedInteger(parameters.p_max_suppliers, 1, 3) ||
      !boundedInteger(parameters.p_limit, 1, 3)
    ) throw new InvalidToolArguments();
    for (const item of parameters.p_items) {
      if (
        !isRecord(item) ||
        !hasExactKeys(item, ["lineRef", "productId", "quantity", "sourcingMode"]) ||
        typeof item.lineRef !== "string" || !/^line-[1-8]$/.test(item.lineRef) ||
        !validUuidValue(item.productId) || !finiteNumber(item.quantity) ||
        (item.quantity as number) < 0.001 || (item.quantity as number) > 999999 ||
        !["stock_first", "external_only"].includes(String(item.sourcingMode))
      ) throw new InvalidToolArguments();
    }
    return;
  }
  if (toolName === "prepare_supply_request") {
    if (
      !Array.isArray(parameters.p_items) ||
      parameters.p_items.length < 1 || parameters.p_items.length > 8 ||
      !["balanced", "profitability", "urgent_local"].includes(
        String(parameters.p_profile),
      )
    ) throw new InvalidToolArguments();
    return;
  }
  if (toolName === "inspect_diagnosis_schema") {
    if (
      ![
        "any",
        "suspension",
        "drivetrain",
        "front_brake",
        "rear_brake",
        "front_wheel",
        "rear_wheel",
        "bottom_bracket",
        "cockpit",
      ].includes(String(parameters.p_section))
    ) throw new InvalidToolArguments();
    return;
  }
  if (toolName === "read_chats") {
    const words = parameters.p_words;
    if (
      !(parameters.p_person === null ||
        (typeof parameters.p_person === "string" && utf8Bytes(parameters.p_person) <= 240)) ||
      !Array.isArray(words) || words.length > 8 ||
      !words.every((word) => typeof word === "string" && utf8Bytes(word) <= 80) ||
      !boundedInteger(parameters.p_days, 1, 400) || !boundedInteger(parameters.p_limit, 1, 5)
    ) throw new InvalidToolArguments();
    if (parameters.p_person === null && !words.some((word) => String(word).trim())) {
      throw new InvalidToolArguments("di de quién es el chat o qué palabras se dijeron");
    }
    return;
  }
  const query = parameters.p_query;
  if (
    query !== null &&
    (typeof query !== "string" || !query.trim() ||
      new TextEncoder().encode(query).byteLength > 240)
  ) throw new InvalidToolArguments();
  if (toolName === "inspect_inventory_schema") {
    if (
      typeof query !== "string" ||
      !(parameters.p_category === null ||
        (typeof parameters.p_category === "string" && parameters.p_category.trim()))
    ) throw new InvalidToolArguments();
    return;
  }
  if (
    toolName === "search_inventory" &&
    !["any", "in_stock", "low_stock", "out_of_stock"].includes(
      String(parameters.p_availability),
    )
  ) throw new InvalidToolArguments("p_availability");
  if (
    toolName === "search_inventory" &&
    !Array.isArray(parameters.p_technical_predicates)
  ) {
    throw new InvalidToolArguments("p_technical_predicates");
  }
  if (
    toolName === "search_inventory" &&
    !Array.isArray(parameters.p_operational_predicates)
  ) {
    throw new InvalidToolArguments("p_operational_predicates");
  }
  if (
    toolName === "search_inventory" &&
    (!["relevance", "name", "stock", "minimum_stock", "price", "margin", "sold_recently"].includes(
      String(parameters.p_sort_field),
    ) ||
      !["asc", "desc"].includes(String(parameters.p_sort_direction)) ||
      (parameters.p_sort_field === "relevance" &&
        parameters.p_sort_direction !== "desc") ||
      !boundedInteger(parameters.p_limit, 1, 10) ||
      !["all_matches", "top_n"].includes(String(parameters.p_selection_mode)))
  ) throw new InvalidToolArguments("p_sort/p_limit/p_selection_mode");
  if (toolName === "list_recent_expenses") {
    if (
      !boundedInteger(parameters.p_days, 1, 365) ||
      !["any", "draft", "posted", "void"].includes(String(parameters.p_posting_status)) ||
      !["any", "pending", "scheduled", "partial", "paid", "void"].includes(
        String(parameters.p_payment_status),
      ) ||
      !["any", "pending", "approved", "rejected"].includes(
        String(parameters.p_approval_status),
      )
    ) throw new InvalidToolArguments();
  }
  if (toolName === "search_conversations") {
    if (
      !["any", "internal", "website_portal", "whatsapp", "instagram", "facebook_messenger"]
        .includes(String(parameters.p_channel)) ||
      !["any", "pending", "active", "resolved", "rejected"].includes(
        String(parameters.p_status),
      ) ||
      ![
        "any",
        "job",
        "invoice",
        "order",
        "purchase_invoice",
        "supplier",
        "customer",
        "product",
        "bike",
      ]
        .includes(String(parameters.p_context_type)) ||
      typeof parameters.p_unread_only !== "boolean" ||
      typeof parameters.p_needs_reply_only !== "boolean" ||
      !boundedInteger(parameters.p_days, 1, 365)
    ) throw new InvalidToolArguments();
  }
  if (toolName === "search_workshop_jobs" || toolName === "search_tasks") {
    if (
      !["any", "today", "tomorrow", "week", "overdue"].includes(String(parameters.p_horizon)) ||
      !["any", "urgent", "high", "normal", "low"].includes(String(parameters.p_priority)) ||
      (toolName === "search_workshop_jobs" &&
        !["any", "active", "open", "completed", "delivered", "cancelled"].includes(
          String(parameters.p_status),
        )) ||
      (toolName === "search_tasks" &&
        !["any", "pending", "in_progress", "completed", "cancelled"].includes(
          String(parameters.p_status),
        )) ||
      (toolName === "search_tasks" &&
        !["any", "me", "unassigned"].includes(String(parameters.p_assignee)))
    ) throw new InvalidToolArguments();
  }
  if (toolName !== "search_inventory") {
    const limit = parameters.p_limit;
    if (!Number.isSafeInteger(limit) || (limit as number) < 1 || (limit as number) > 10) {
      throw new InvalidToolArguments();
    }
  }
}

function validPreparationBinding(parameters: JsonObject): boolean {
  return validUuidValue(parameters.p_run_id) &&
    boundedInteger(parameters.p_provider_attempt_no, 1, 42) &&
    typeof parameters.p_provider_call_hash === "string" &&
    /^[0-9a-f]{64}$/.test(parameters.p_provider_call_hash) &&
    typeof parameters.p_arguments_hash === "string" &&
    /^[0-9a-f]{64}$/.test(parameters.p_arguments_hash);
}

function validUuidValue(value: JsonValue): value is string {
  return typeof value === "string" && validUuid(value);
}

function isoDate(value: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const parsed = new Date(`${value}T00:00:00Z`);
  return Number.isFinite(parsed.getTime()) && parsed.toISOString().slice(0, 10) === value;
}

function boundedInteger(value: JsonValue, minimum: number, maximum: number): boolean {
  return Number.isSafeInteger(value) && (value as number) >= minimum &&
    (value as number) <= maximum;
}

/// Los campos que son una lista de textos, por herramienta: la evidencia de un
/// reporte, lo que trae cada pedido en camino, el texto del manual y los puntos
/// de un gráfico.
// El detalle de una necesidad junta el ritmo, lo que viene, la demora, la medida
// que manda y las fichas. El 2026-12-20 pasó de 512 bytes al sumar las medidas
// y toda pregunta por una pieza se quedó sin respuesta. El 2026-12-29 las fichas
// traen además su nota de calidad y su costo.
const longTextFields: Readonly<Record<string, Readonly<Record<string, number>>>> = {
  list_stock_needs: { detail: 2048 },
  // La base corta la ficha en 600.
  search_inventory: { technicalSpecs: 1024 },
};

/// Hasta dónde llega un texto que no pide más espacio.
const FIELD_BYTES = 512;

/// Hasta donde quepa en frases o datos completos («Aro: 622 · Hoyos: 32»). Media
/// medida confunde más que ninguna. Un texto de una pieza se corta donde alcance.
function wholePieces(text: string, maxBytes: number): string {
  const bytes = (value: string) => new TextEncoder().encode(value).byteLength;
  if (bytes(text) <= maxBytes) return text;
  let kept = "";
  for (const piece of text.split(/(?<=\.)\s+|\s+(?=· )/)) {
    const next = kept ? kept + " " + piece : piece;
    if (bytes(next) > maxBytes - 4) break;
    kept = next;
  }
  if (!kept) {
    for (const letter of text) {
      if (bytes(kept + letter) > maxBytes - 4) break;
      kept += letter;
    }
  }
  return (kept + " …").trim();
}

const stringListFields: Readonly<Record<string, Readonly<Record<string, number>>>> = {
  prepare_problem_report: { evidence: 8 },
  list_incoming_orders: { lines: 40 },
  search_shop_manual: { body: 8 },
  read_chats: { messages: 30 },
  analyze_sales_period: { chartPoints: 60 },
  check_available_funds: {
    season: 4,
    coming: 40,
    notOnStatement: 40,
    notSeenPaid: 40,
    purchasesByMonth: 13,
  },
};

function validateEnvelope(
  value: unknown,
  authority: AgentAuthority,
  allowedFields: readonly string[],
  maxItems: number,
  // Una fila puede carecer legítimamente de identidad —el inspector publica
  // campos operativos que no pertenecen a ninguna categoría del catálogo—. El
  // permiso se pide explícitamente y el invariante de cuándo puede faltar lo
  // hace cumplir el validador del propio resultado, no éste.
  optionalEntityId = false,
  /// Campos que son una lista corta de textos, con su tope de textos.
  /// Cualquier otro campo sigue siendo un valor simple.
  textListFields: Readonly<Record<string, number>> = {},
  /// Textos que se arman de varias partes, con su propio tope en bytes. Uno
  /// más largo se corta, no bota las demás filas.
  longTextFields: Readonly<Record<string, number>> = {},
): AgentToolResultEnvelope {
  // `totalMatches` es opcional a propósito: la base y la función se despliegan
  // por separado, así que el sobre tiene que ser válido con y sin la clave. Sin
  // esa tolerancia, el primer despliegue de los dos deja al asistente
  // rechazando TODAS las herramientas hasta que llegue el segundo.
  if (
    !isRecord(value) || !(
      hasExactKeys(value, envelopeBaseKeys) ||
      hasExactKeys(value, [...envelopeBaseKeys, "totalMatches"])
    )
  ) throw new Error("invalid tool envelope");
  // Cuántas hay en total, no cuántas caben en el tope. «Te muestro 10» sin
  // decir «de 1016» es exacto por fila y engañoso como respuesta.
  const totalMatches = value.totalMatches === undefined
    ? (value.resultCount as number)
    : value.totalMatches;
  if (
    !Number.isSafeInteger(totalMatches) ||
    (totalMatches as number) < (value.resultCount as number)
  ) throw new Error("invalid tool total");
  if (value.authorityTenantId !== authority.tenantId) throw new Error("tool tenant mismatch");
  if (typeof value.asOf !== "string" || !Date.parse(value.asOf)) {
    throw new Error("invalid tool timestamp");
  }
  if (value.status !== "success" && value.status !== "verifiedEmpty") {
    throw new Error("invalid tool status");
  }
  if (
    !Array.isArray(value.items) || value.items.length > maxItems ||
    !Number.isSafeInteger(value.resultCount) || value.resultCount !== value.items.length ||
    typeof value.hasMore !== "boolean"
  ) throw new Error("invalid tool result count");
  if (
    (value.status === "verifiedEmpty" &&
      (value.items.length !== 0 || value.resultCount !== 0 || value.hasMore)) ||
    (value.status === "success" && value.items.length === 0)
  ) {
    throw new Error("invalid verified empty result");
  }
  const allowed = new Set(allowedFields);
  const items = value.items.map((row) => {
    const item = isRecord(row) ? { ...row } : row;
    if (
      !isRecord(item) || !hasExactKeys(item, allowedFields) ||
      Object.keys(item).some((key) => !allowed.has(key))
    ) {
      throw new Error("invalid tool item");
    }
    for (const [key, field] of Object.entries(item)) {
      if (Object.hasOwn(textListFields, key)) {
        if (
          !Array.isArray(field) || field.length > textListFields[key] ||
          !field.every((line) => typeof line === "string")
        ) throw new Error("invalid tool field");
        item[key] = field.map((line) => wholePieces(line, FIELD_BYTES));
        continue;
      }
      if (field !== null && !["string", "number", "boolean"].includes(typeof field)) {
        throw new Error("invalid tool field");
      }
      // Un texto largo se corta: antes botaba la respuesta entera. El 2026-12-20
      // pasó con lo que falta pedir y el 2026-12-29 con toda búsqueda que trajera
      // una rueda con la ficha completa.
      if (typeof field === "string" && key !== "entityId") {
        item[key] = wholePieces(field, longTextFields[key] ?? FIELD_BYTES);
      }
      if (typeof field === "number" && !Number.isFinite(field)) throw new Error("invalid number");
      if (
        key === "entityId" &&
        !(optionalEntityId && field === null) &&
        (typeof field !== "string" || !validUuid(field))
      ) {
        throw new Error("invalid entity id");
      }
    }
    return Object.freeze({ ...item }) as JsonObject;
  });
  return Object.freeze({
    authorityTenantId: authority.tenantId,
    asOf: value.asOf,
    status: value.status,
    items,
    resultCount: value.resultCount as number,
    hasMore: value.hasMore,
    totalMatches: totalMatches as number,
  });
}

function validatePurchaseScenarioEnvelope(
  value: unknown,
  authority: AgentAuthority,
  args: JsonObject,
): AgentToolResultEnvelope {
  const requestedLimit = args.limit as number;
  const envelope = validateEnvelopeBase(value, authority, requestedLimit);
  if (!Array.isArray(args.items)) throw new Error("invalid purchase scenarios");
  const requestedByRef = new Map<string, JsonObject>();
  for (const item of args.items) {
    if (!isRecord(item) || typeof item.lineRef !== "string") {
      throw new Error("invalid purchase scenarios");
    }
    requestedByRef.set(item.lineRef, item);
  }

  const scenarioFields = [
    "scenarioKey",
    "kind",
    "label",
    "coverageLineCount",
    "externalCoverageLineCount",
    "totalLineCount",
    "externalLineCount",
    "complete",
    "supplierCount",
    "historicalSubtotals",
    "supplierAvailability",
    "freightAssumption",
    "lines",
    "explanationCodes",
  ] as const;
  const lineFields = new Set([
    "lineRef",
    "productName",
    "productSku",
    "requestedQuantity",
    "availableToPromise",
    "sourcing",
    "covered",
    "supplierName",
    "isConfirmedLocal",
    "supplierAvailability",
    "currency",
    "latestLandedUnitCostNet",
    "projectedGrossMarginRatio",
    "purchaseCount",
    "evidenceAgeDays",
    "evidenceQuality",
    "freightEvidence",
  ]);
  const projectedItems = envelope.items.map((scenario) => {
    if (
      !isRecord(scenario) || !hasExactKeys(scenario, scenarioFields) ||
      typeof scenario.scenarioKey !== "string" ||
      !scenario.scenarioKey.trim() || utf8Bytes(scenario.scenarioKey) > 128 ||
      !["internal_stock", "recommended", "consolidated", "lowest_historical_cost"]
        .includes(String(scenario.kind)) ||
      typeof scenario.label !== "string" || !scenario.label.trim() ||
      utf8Bytes(scenario.label) > 120 ||
      !Number.isSafeInteger(scenario.coverageLineCount) ||
      !Number.isSafeInteger(scenario.externalCoverageLineCount) ||
      !Number.isSafeInteger(scenario.totalLineCount) ||
      !Number.isSafeInteger(scenario.externalLineCount) ||
      typeof scenario.complete !== "boolean" ||
      !Number.isSafeInteger(scenario.supplierCount) ||
      (scenario.supplierCount as number) < 0 ||
      (scenario.supplierCount as number) > (args.maxSuppliers as number) ||
      !["not_applicable", "historical_only_unverified"].includes(
        String(scenario.supplierAvailability),
      ) ||
      ![
        "not_applicable",
        "sum_historical_landed_line_costs_no_consolidation_saving",
      ].includes(String(scenario.freightAssumption)) ||
      !Array.isArray(scenario.historicalSubtotals) ||
      scenario.historicalSubtotals.length > 8 ||
      !Array.isArray(scenario.lines) ||
      scenario.lines.length !== requestedByRef.size ||
      !Array.isArray(scenario.explanationCodes) ||
      scenario.explanationCodes.length < 1 ||
      scenario.explanationCodes.length > 5
    ) throw new Error("invalid purchase scenarios");

    for (const subtotal of scenario.historicalSubtotals) {
      if (
        !isRecord(subtotal) ||
        !hasExactKeys(subtotal, ["currency", "historicalLandedSubtotalNet"]) ||
        typeof subtotal.currency !== "string" || !subtotal.currency.trim() ||
        utf8Bytes(subtotal.currency) > 8 ||
        !finiteNumber(subtotal.historicalLandedSubtotalNet) ||
        (subtotal.historicalLandedSubtotalNet as number) < 0
      ) throw new Error("invalid purchase scenario subtotal");
    }

    const seenRefs = new Set<string>();
    let covered = 0;
    let external = 0;
    let coveredExternal = 0;
    for (const line of scenario.lines) {
      if (
        !isRecord(line) ||
        Object.keys(line).some((key) => !lineFields.has(key)) ||
        typeof line.lineRef !== "string" || seenRefs.has(line.lineRef) ||
        typeof line.productName !== "string" || !line.productName.trim() ||
        !finiteNumber(line.requestedQuantity) ||
        !Number.isSafeInteger(line.availableToPromise) ||
        (line.availableToPromise as number) < 0 ||
        !["internal", "external", "uncovered"].includes(String(line.sourcing)) ||
        typeof line.covered !== "boolean"
      ) throw new Error("invalid purchase scenario line");
      const requested = requestedByRef.get(line.lineRef);
      if (
        !requested || requested.quantity !== line.requestedQuantity ||
        (line.productSku !== undefined &&
          (typeof line.productSku !== "string" || !line.productSku.trim()))
      ) throw new Error("purchase scenario line mismatch");
      seenRefs.add(line.lineRef);

      if (line.covered) covered += 1;
      if (line.sourcing !== "internal") external += 1;
      if (line.sourcing === "external") coveredExternal += 1;
      if (
        (line.sourcing === "internal" &&
          (line.covered !== true || requested.sourcingMode === "external_only")) ||
        (line.sourcing === "uncovered" && line.covered !== false) ||
        (line.sourcing === "external" &&
          (line.covered !== true || typeof line.supplierName !== "string" ||
            !line.supplierName.trim() || line.supplierAvailability !== "unverified" ||
            typeof line.currency !== "string" || !line.currency.trim() ||
            !finiteNumber(line.latestLandedUnitCostNet)))
      ) throw new Error("invalid purchase scenario sourcing");
    }

    if (
      seenRefs.size !== requestedByRef.size ||
      scenario.coverageLineCount !== covered ||
      scenario.externalLineCount !== external ||
      scenario.externalCoverageLineCount !== coveredExternal ||
      scenario.totalLineCount !== requestedByRef.size ||
      scenario.complete !== (covered === requestedByRef.size) ||
      (scenario.kind === "internal_stock" &&
        (external !== 0 || scenario.supplierCount !== 0)) ||
      scenario.explanationCodes.some((code) =>
        typeof code !== "string" || ![
          "stock_first",
          "external_only",
          "complete_external_coverage",
          "partial_external_coverage",
          "supplier_consolidation",
          "historical_cost_comparison",
          "profile_ranked",
          "historical_availability_unverified",
          "no_consolidation_freight_saving_assumed",
        ].includes(code)
      )
    ) throw new Error("invalid purchase scenario coverage");
    return Object.freeze({ ...scenario }) as JsonObject;
  });

  return Object.freeze({
    ...envelope,
    items: Object.freeze(projectedItems),
  }) as AgentToolResultEnvelope;
}

function validateSupplyRequestEnvelope(
  value: unknown,
  authority: AgentAuthority,
  args: JsonObject,
  sourceArgs: JsonObject,
): AgentToolResultEnvelope {
  const requestedItems = args.items;
  const sourceItems = sourceArgs.items;
  if (
    !Array.isArray(requestedItems) || !Array.isArray(sourceItems) ||
    requestedItems.length !== sourceItems.length
  ) throw new Error("invalid supply request draft");
  const envelope = validateEnvelopeBase(value, authority, 8);
  const fields = [
    "entityId",
    "lineRef",
    "description",
    "productName",
    "productSku",
    "identityState",
    // Procedencia de categoría: `categoryId` viaja a la tarjeta cerrada y se
    // quita de la proyección visible; ruta y familia sí se muestran, porque
    // son texto legible y no una identidad reutilizable.
    "categoryId",
    "categoryPath",
    "technicalFamily",
    "quantity",
    "unit",
    "technicalPredicates",
    "preference",
    "clarification",
    "clarificationRequired",
    "profile",
  ] as const;
  // La línea puede traer objetivo comercial o no traerlo: la base lo separa y
  // sólo lo devuelve cuando existe. Exigir una sola forma rechazaba el borrador
  // ENTERO —con la petición ya interpretada y consultada— justo cuando el
  // operador había expresado una gama, que es el caso corriente del taller.
  const fieldsWithTarget = [...fields, "commercialTarget"] as const;
  if (
    envelope.status !== "success" || envelope.hasMore ||
    envelope.items.length !== requestedItems.length
  ) throw new Error("invalid supply request draft");

  const projected = envelope.items.map((item, index) => {
    const requested = requestedItems[index];
    const source = sourceItems[index];
    if (
      !isRecord(requested) || !isRecord(source) || !isRecord(item) ||
      !(hasExactKeys(item, fields) || hasExactKeys(item, fieldsWithTarget)) ||
      !(item.entityId === null ||
        (typeof item.entityId === "string" && validUuid(item.entityId))) ||
      item.entityId !== requested.productId ||
      !(item.categoryId === null ||
        (typeof item.categoryId === "string" && validUuid(item.categoryId))) ||
      !(item.categoryPath === null || typeof item.categoryPath === "string") ||
      !(item.technicalFamily === null ||
        typeof item.technicalFamily === "string") ||
      // El servidor puede DERIVAR la categoría de un producto exacto, así que
      // no se exige igualdad con lo pedido; lo que no puede es inventar una
      // categoría para una línea que no pidió ninguna y no trae producto.
      (item.categoryId !== null && requested.categoryId === null &&
        requested.productId === null) ||
      (item.categoryId === null &&
        (item.categoryPath !== null || item.technicalFamily !== null)) ||
      item.lineRef !== requested.lineRef ||
      item.description !== requested.description ||
      item.quantity !== requested.quantity || item.unit !== requested.unit ||
      item.preference !== requested.preference ||
      item.clarification !== requested.clarification ||
      item.clarificationRequired !== requested.clarificationRequired ||
      item.profile !== args.profile ||
      !sameTechnicalPredicates(
        item.technicalPredicates,
        requested.technicalPredicates,
      ) ||
      !["unresolved", "confirmed"].includes(String(item.identityState)) ||
      (item.entityId === null &&
        (item.identityState !== "unresolved" || item.productName !== null ||
          item.productSku !== null)) ||
      (item.entityId !== null &&
        (item.identityState !== "confirmed" ||
          typeof item.productName !== "string" || !item.productName.trim() ||
          !(item.productSku === null ||
            (typeof item.productSku === "string" && item.productSku.trim()))))
    ) throw new Error("invalid supply request draft");
    const prompts = normalizedSupplyClarificationPrompts(
      source.clarificationPrompts ?? [],
    );
    if (
      "clarificationPrompts" in source &&
      !validSupplyClarificationPrompts(
        prompts,
        requested.clarificationRequired === true,
      )
    ) throw new Error("invalid supply request draft");
    return Object.freeze({
      ...item,
      clarificationPrompts: prompts,
    }) as JsonObject;
  });

  return Object.freeze({
    ...envelope,
    items: Object.freeze(projected),
  }) as AgentToolResultEnvelope;
}

function sameTechnicalPredicates(actual: unknown, expected: unknown): boolean {
  if (!Array.isArray(actual) || !Array.isArray(expected) || actual.length !== expected.length) {
    return false;
  }
  return actual.every((predicate, index) => {
    const requested = expected[index];
    if (
      !isRecord(predicate) || !isRecord(requested) ||
      !hasExactKeys(predicate, ["field", "operator", "values"]) ||
      !hasExactKeys(requested, ["field", "operator", "values"]) ||
      predicate.field !== requested.field ||
      predicate.operator !== requested.operator
    ) return false;
    const actualValues = predicate.values;
    const requestedValues = requested.values;
    if (
      !Array.isArray(actualValues) || !Array.isArray(requestedValues) ||
      actualValues.length !== requestedValues.length
    ) return false;
    return actualValues.every((value, valueIndex) => value === requestedValues[valueIndex]);
  });
}

/// **El resumen del negocio: cada fuente con sus propias cifras.**
///
/// El taller cuenta como la tabla «Trabajos activos» del ERP y trae su misma
/// franja (assistant_get_business_snapshot_v3). Antes las tres fuentes traían
/// las mismas claves rellenas con null y el taller contaba con otra regla: el
/// 2026-12-06 el asistente le dijo al dueño 17 «abiertos» y 12 «esperando
/// aprobación» con 14 en su tabla («donde chucha hay 17 trabajos weon?»).
///
/// La plata del taller (total, pagado, por cobrar, presupuestado y cotizado)
/// llega sólo a quien puede ver ventas; para los demás viene en null.
const snapshotCountFields = {
  workshop_jobs: [
    "activeCount",
    "bicycleCount",
    "itemCount",
    "warrantyCount",
    "budgetCount",
    "quotationCount",
    "saleCount",
    "overdueCount",
    "dueInHorizonCount",
    "urgentCount",
  ],
  tasks: ["openCount", "overdueCount", "dueInHorizonCount", "urgentCount", "assignedToMeCount"],
  inventory: ["trackedItemCount", "lowStockCount", "outOfStockCount"],
} as const;

const snapshotWorkshopMoneyFields = [
  "totalAmount",
  "paidAmount",
  "outstandingAmount",
  "budgetAmount",
  "quotationAmount",
] as const;

function validateBusinessSnapshotEnvelope(
  value: unknown,
  authority: AgentAuthority,
  args: JsonObject,
): AgentToolResultEnvelope {
  const envelope = validateEnvelopeBase(value, authority, 3);
  const sources = Object.keys(snapshotCountFields) as Array<keyof typeof snapshotCountFields>;
  if (
    envelope.status !== "success" || envelope.items.length !== 3 || envelope.hasMore ||
    envelope.items.some((item, index) => !isRecord(item) || item.source !== sources[index])
  ) throw new Error("invalid business snapshot");
  const seesMoney = authority.capabilities.includes("ai.read.sales");
  for (const item of envelope.items) {
    const source = item.source as keyof typeof snapshotCountFields;
    const counts: readonly string[] = snapshotCountFields[source];
    const money: readonly string[] = source === "workshop_jobs" ? snapshotWorkshopMoneyFields : [];
    if (
      !hasExactKeys(item, ["source", "sourceStatus", "horizon", ...counts, ...money]) ||
      item.horizon !== args.horizon ||
      !["success", "verifiedEmpty", "unavailable"].includes(String(item.sourceStatus))
    ) throw new Error("invalid business snapshot");
    if (item.sourceStatus === "unavailable") {
      if ([...counts, ...money].some((field) => item[field] !== null)) {
        throw new Error("invalid unavailable snapshot");
      }
      continue;
    }
    for (const field of counts) {
      const count = item[field];
      if (!Number.isSafeInteger(count) || (count as number) < 0) {
        throw new Error("invalid business snapshot");
      }
    }
    for (const field of money) {
      const amount = item[field];
      if (
        seesMoney ? !Number.isSafeInteger(amount) || (amount as number) < 0 : amount !== null
      ) throw new Error("invalid snapshot money");
    }
    if (
      item.sourceStatus === "verifiedEmpty" &&
      [...counts, ...(seesMoney ? money : [])].some((field) => item[field] !== 0)
    ) throw new Error("invalid verified-empty snapshot");
    const primaryCount = item[counts[0]];
    if (item.sourceStatus === "success" && (primaryCount as number) < 1) {
      throw new Error("invalid successful snapshot");
    }
  }
  return envelope;
}

/// Cuando la búsqueda amplía los resultados descartando el filtro pedido
/// y ninguna fila lo evaluó, el recibo conserva cero filas utilizables. El
/// modelo ve el filtro que falta y puede volver a buscar. Una página mixta
/// sigue siendo una inconsistencia que debe rechazar el validador.
function inventorySearchWithoutDroppedFilter(
  result: AgentToolResultEnvelope,
  args: JsonObject,
): AgentToolResultEnvelope {
  const predicates = args.technicalPredicates;
  if (!Array.isArray(predicates) || predicates.length === 0) return result;
  if (result.items.length === 0) return result;
  if (!result.items.every((item) => item.technicalMatch === "not_applicable")) {
    return result;
  }
  validateInventorySearch(result, { ...args, technicalPredicates: [] });
  return {
    ...result,
    status: "verifiedEmpty",
    items: Object.freeze([]),
    resultCount: 0,
    hasMore: false,
    totalMatches: 0,
  };
}

function validateSpecializedResult(
  toolName: string,
  result: AgentToolResultEnvelope,
  args: JsonObject,
): void {
  if (toolName === "search_inventory") validateInventorySearch(result, args);
  if (toolName === "inspect_inventory_schema") {
    validateInventorySchemaInspection(result);
  }
  if (toolName === "list_stock_needs") validateStockNeeds(result);
  if (toolName === "analyze_business_result") validateBusinessResult(result);
  if (toolName === "check_available_funds") validateAvailableFunds(result, args);
  if (toolName === "list_incoming_orders") validateIncomingOrders(result);
  if (toolName === "list_recent_expenses") validateRecentExpenses(result, args);
  if (toolName === "search_conversations") validateConversations(result, args);
  if (toolName === "read_chats") validateReadChats(result);
  if (toolName === "prepare_task") validatePreparedTask(result, args);
  if (toolName === "get_workshop_job_context") validateWorkshopJobContext(result, args);
  if (toolName === "inspect_diagnosis_schema") validateDiagnosisSchema(result, args);
  if (toolName === "analyze_sales_period") validateSalesPeriod(result, args);
  if (toolName === "prepare_diagnosis_update") {
    validatePreparedDiagnosisUpdate(result, args);
  }
  if (toolName === "prepare_workshop_item") validatePreparedWorkshopItem(result, args);
  if (toolName === "prepare_stock_event") {
    const item = result.items[0];
    if (
      result.status !== "success" || result.resultCount !== 1 || result.hasMore ||
      typeof item.approvalId !== "string" || !validUuid(item.approvalId) ||
      item.action !== "create_stock_event" || item.state !== "pending" ||
      item.name !== String(args.name).trim() || item.source !== String(args.source).trim() ||
      item.day !== args.day || item.startsOn !== args.startsOn || item.endsOn !== args.endsOn ||
      item.annual !== args.annual || typeof item.expiresAt !== "string" ||
      !isoInstant(item.expiresAt) || Date.parse(item.expiresAt) <= Date.now()
    ) throw new Error("invalid prepared stock event");
  }
  if (toolName === "prepare_problem_report") validatePreparedProblemReport(result, args);
}

function validatePreparedProblemReport(
  result: AgentToolResultEnvelope,
  args: JsonObject,
): void {
  if (result.status !== "success" || result.resultCount !== 1 || result.hasMore) {
    throw new Error("invalid prepared problem report");
  }
  const item = result.items[0];
  const evidence = Array.isArray(args.evidence)
    ? args.evidence.map((line) => String(line).trim())
    : [];
  if (
    typeof item.approvalId !== "string" || !validUuid(item.approvalId) ||
    item.action !== "create_problem_report" || item.state !== "pending" ||
    item.kind !== args.kind ||
    item.title !== String(args.title).trim() ||
    item.statement !== String(args.statement).trim() ||
    JSON.stringify(item.evidence) !== JSON.stringify(evidence) ||
    typeof item.expiresAt !== "string" || !isoInstant(item.expiresAt) ||
    Date.parse(item.expiresAt) <= Date.now()
  ) throw new Error("invalid prepared problem report");
}

function validateInventorySearch(result: AgentToolResultEnvelope, args: JsonObject): void {
  if (
    result.resultCount > (args.limit as number) ||
    (result.status === "verifiedEmpty" && result.hasMore)
  ) throw new Error("invalid inventory search");
  let summaryFingerprint: string | null = null;
  for (const item of result.items) {
    const stock = item.stock;
    const minimumStock = item.minimumStock;
    const availability = item.availability;
    const tracksInventory = item.tracksInventory;
    if (
      typeof item.name !== "string" || !item.name.trim() ||
      !nullableString(item.sku) || !nullableString(item.brand) ||
      !nullableString(item.category) || !nullableString(item.location) ||
      !["not_applicable", "product_spec", "identity_fallback"].includes(
        String(item.technicalMatch),
      ) ||
      // Sin predicados del modelo, `technicalMatch` ya NO tiene que ser
      // `not_applicable`: desde el 2026-08-21 el buscador traduce la frase del
      // operador contra el registro de vocabulario y aplica los filtros que
      // deduce. Exigir lo contrario descartaba justamente los resultados
      // correctos —la RPC devolvía los tres motores y el ejecutor los
      // convertía en «fuente no disponible»—. La invariante que sí se conserva
      // es la otra: si el modelo pidió una condición técnica, ninguna fila
      // puede volver sin evaluarla.
      ((args.technicalPredicates as JsonValue[]).length > 0 &&
        item.technicalMatch === "not_applicable") ||
      !finiteNumber(item.price) || !Number.isSafeInteger(stock) ||
      !Number.isSafeInteger(minimumStock) || (minimumStock as number) < 0 ||
      typeof tracksInventory !== "boolean" ||
      !["not_tracked", "in_stock", "low_stock", "out_of_stock"].includes(
        String(availability),
      ) ||
      (tracksInventory === false && availability !== "not_tracked") ||
      (tracksInventory === true && availability === "not_tracked") ||
      (availability === "in_stock" && (stock as number) <= (minimumStock as number)) ||
      (availability === "low_stock" &&
        ((stock as number) <= 0 || (stock as number) > (minimumStock as number))) ||
      (availability === "out_of_stock" && (stock as number) > 0) ||
      (args.availability === "in_stock" && (stock as number) <= 0) ||
      (args.availability === "low_stock" && availability !== "low_stock") ||
      (args.availability === "out_of_stock" && availability !== "out_of_stock") ||
      !Number.isSafeInteger(item.matchedCount) || (item.matchedCount as number) < 1 ||
      !Number.isSafeInteger(item.trackedCount) || (item.trackedCount as number) < 0 ||
      (item.trackedCount as number) > (item.matchedCount as number) ||
      !Number.isSafeInteger(item.totalStock) ||
      !finiteNumber(item.inventoryRetailValue) ||
      !finiteNumber(item.averagePrice) ||
      !finiteNumber(item.minimumPrice) ||
      !finiteNumber(item.maximumPrice) ||
      (item.minimumPrice as number) > (item.averagePrice as number) ||
      (item.averagePrice as number) > (item.maximumPrice as number) ||
      (item.matchedCount as number) < result.resultCount ||
      !(args.operationalPredicates as JsonValue[]).every((predicate) =>
        inventoryOperationalPredicateMatches(item, predicate)
      )
    ) throw new Error("invalid inventory search");
    const fingerprint = JSON.stringify([
      item.matchedCount,
      item.trackedCount,
      item.totalStock,
      item.inventoryRetailValue,
      item.averagePrice,
      item.minimumPrice,
      item.maximumPrice,
    ]);
    if (summaryFingerprint !== null && summaryFingerprint !== fingerprint) {
      throw new Error("invalid inventory search");
    }
    summaryFingerprint = fingerprint;
  }
  if (result.items.length > 0) {
    const matchedCount = result.items[0].matchedCount as number;
    if (
      (args.selectionMode === "all_matches" &&
        result.hasMore !== (matchedCount > result.resultCount)) ||
      (args.selectionMode === "top_n" && result.hasMore)
    ) throw new Error("invalid inventory search");
    validateInventoryOrder(result.items, args.sort as JsonObject);
  }
}

function validateInventoryOrder(items: readonly JsonObject[], sort: JsonObject): void {
  const field = sort.field;
  if (!["stock", "minimum_stock", "price", "sold_recently"].includes(String(field))) return;
  const key = field === "minimum_stock"
    ? "minimumStock"
    : field === "sold_recently"
    ? "soldRecently"
    : field;
  for (let index = 1; index < items.length; index += 1) {
    const previous = items[index - 1][key as string];
    const current = items[index][key as string];
    if (
      typeof previous !== "number" || typeof current !== "number" ||
      (sort.direction === "asc" && previous > current) ||
      (sort.direction === "desc" && previous < current)
    ) throw new Error("invalid inventory sort");
  }
}

function inventoryOperationalPredicateMatches(item: JsonObject, value: JsonValue): boolean {
  if (!isRecord(value) || !Array.isArray(value.values)) return false;
  // La revalidación tiene que conocer TODOS los campos que el esquema ofrece:
  // si el modelo filtra por uno que aquí falta, `actual` queda indefinido y el
  // resultado entero se descarta con `tool_source_unavailable` — aunque la base
  // haya respondido bien. Es la misma inconsistencia entre compuertas de
  // siempre, ahora en la revisión posterior.
  const actual = value.field === "stock"
    ? item.stock
    : value.field === "minimum_stock"
    ? item.minimumStock
    : value.field === "price"
    ? item.price
    : value.field === "sold_recently"
    ? item.soldRecently
    : undefined;
  if (typeof actual !== "number" || !Number.isFinite(actual)) return false;
  if (
    (value.field === "stock" || value.field === "minimum_stock") &&
    item.tracksInventory !== true
  ) return false;
  const values = value.values;
  if (values.some((entry) => typeof entry !== "number" || !Number.isFinite(entry))) {
    return false;
  }
  const first = values[0] as number;
  switch (value.operator) {
    case "eq":
      return actual === first;
    case "neq":
      return actual !== first;
    case "lt":
      return actual < first;
    case "lte":
      return actual <= first;
    case "gt":
      return actual > first;
    case "gte":
      return actual >= first;
    case "between": {
      const second = values[1] as number;
      return actual >= Math.min(first, second) && actual <= Math.max(first, second);
    }
    case "in":
      return (values as number[]).includes(actual);
    default:
      return false;
  }
}

function validateInventorySchemaInspection(result: AgentToolResultEnvelope): void {
  for (const item of result.items) {
    if (
      !["category", "field", "operational_field"].includes(String(item.kind)) ||
      // Identidad de categoría: las filas del catálogo la tienen y las
      // operativas no pueden fingirla. «Inventario» no es una categoría, y una
      // referencia opaca sobre ella acabaría fijando la familia de una línea
      // con algo que no existe en el árbol del tenant.
      !(item.entityId === null ||
        (typeof item.entityId === "string" && validUuid(item.entityId))) ||
      (item.kind === "operational_field" && item.entityId !== null) ||
      (item.kind !== "operational_field" && item.entityId === null) ||
      typeof item.category !== "string" || !item.category.trim() ||
      typeof item.categoryPath !== "string" || !item.categoryPath.trim() ||
      !nullableString(item.technicalFamily) ||
      !nullableString(item.field) || !nullableString(item.label) ||
      !nullableString(item.dataType) || !nullableString(item.unit) ||
      !nullableString(item.operators) || !nullableString(item.allowedValues) ||
      !Number.isSafeInteger(item.productCount) || (item.productCount as number) < 0 ||
      !Number.isSafeInteger(item.populatedCount) || (item.populatedCount as number) < 0 ||
      (item.populatedCount as number) > (item.productCount as number) ||
      (item.kind === "category" &&
        [item.field, item.label, item.dataType, item.unit, item.operators, item.allowedValues]
          .some((value) => value !== null)) ||
      (item.kind === "field" &&
        (typeof item.field !== "string" ||
          !/^[a-z][a-z0-9_]{1,63}$/.test(item.field) ||
          typeof item.label !== "string" ||
          !["text", "number", "boolean", "single_select", "multi_select", "range"]
            .includes(String(item.dataType)) ||
          typeof item.operators !== "string" || !item.operators.trim())) ||
      (item.kind === "operational_field" &&
        (item.technicalFamily !== null ||
          !["stock", "minimum_stock", "price", "sold_recently"].includes(String(item.field)) ||
          item.dataType !== "number" || item.allowedValues !== null ||
          item.operators !== "eq,neq,lt,lte,gt,gte,between,in"))
    ) throw new Error("invalid inventory schema inspection");
  }
}

function validatePreparedTask(result: AgentToolResultEnvelope, args: JsonObject): void {
  if (result.status !== "success" || result.resultCount !== 1 || result.hasMore) {
    throw new Error("invalid prepared task");
  }
  const item = result.items[0];
  if (
    typeof item.approvalId !== "string" || !validUuid(item.approvalId) ||
    item.action !== "create_task" || item.state !== "pending" ||
    item.title !== args.title || item.description !== args.description ||
    item.priority !== args.priority || item.dueAt !== args.dueAt ||
    item.assigneeMode !== args.assigneeMode ||
    typeof item.assigneeName !== "string" || !item.assigneeName.trim() ||
    typeof item.expiresAt !== "string" || !isoInstant(item.expiresAt) ||
    Date.parse(item.expiresAt) <= Date.now()
  ) throw new Error("invalid prepared task");
}

function validateWorkshopJobContext(
  result: AgentToolResultEnvelope,
  args: JsonObject,
): void {
  if (result.hasMore || result.resultCount > 10) throw new Error("invalid workshop context");
  for (const item of result.items) {
    if (
      item.entityId !== args.jobId ||
      !nullableUuid(item.jobBikeId) ||
      typeof item.jobNumber !== "string" || !item.jobNumber.trim() ||
      typeof item.customerName !== "string" || !item.customerName.trim() ||
      !nullableString(item.bikeLabel) ||
      typeof item.jobType !== "string" || !item.jobType.trim() ||
      typeof item.jobStatus !== "string" || !item.jobStatus.trim() ||
      !nullableTimestamp(item.jobUpdatedAt) || item.jobUpdatedAt === null ||
      !nullableUuid(item.invoiceId) || !nullableString(item.invoiceNumber) ||
      !nullableString(item.invoiceStatus) ||
      !nullableTimestamp(item.diagnosisUpdatedAt) ||
      typeof item.canUpdateDiagnosis !== "boolean" ||
      typeof item.canAddWorkshopItem !== "boolean" ||
      (item.canUpdateDiagnosis && item.jobBikeId === null) ||
      ((item.invoiceId === null) !== (item.invoiceNumber === null))
    ) throw new Error("invalid workshop context");
  }
}

function validateDiagnosisSchema(
  result: AgentToolResultEnvelope,
  args: JsonObject,
): void {
  if (result.hasMore || result.resultCount > 40) throw new Error("invalid diagnosis schema");
  const fields = new Set<string>();
  for (const item of result.items) {
    if (
      typeof item.section !== "string" ||
      (args.section !== "any" && item.section !== args.section) ||
      typeof item.field !== "string" ||
      !/^[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*$/.test(item.field) ||
      !item.field.startsWith(`${item.section}.`) || fields.has(item.field) ||
      typeof item.label !== "string" || !item.label.trim() ||
      !["number", "text"].includes(String(item.valueType)) ||
      typeof item.storedUnit !== "string" ||
      typeof item.inputUnits !== "string" || !item.inputUnits.trim() ||
      !nullableString(item.allowedValues) ||
      !(item.minimumValue === null || finiteNumber(item.minimumValue)) ||
      !(item.maximumValue === null || finiteNumber(item.maximumValue)) ||
      ((item.minimumValue === null) !== (item.maximumValue === null)) ||
      (typeof item.minimumValue === "number" && typeof item.maximumValue === "number" &&
        item.minimumValue > item.maximumValue)
    ) throw new Error("invalid diagnosis schema");
    fields.add(item.field);
  }
}

function validateSalesPeriod(result: AgentToolResultEnvelope, args: JsonObject): void {
  if (result.status !== "success" || result.resultCount !== 1 || result.hasMore) {
    throw new Error("invalid sales period");
  }
  const item = result.items[0];
  if (
    item.basis !== args.basis || item.invoiceStatus !== args.invoiceStatus ||
    typeof item.startDate !== "string" || !dateString(item.startDate) ||
    typeof item.endDate !== "string" || !dateString(item.endDate) ||
    item.startDate > item.endDate ||
    (args.rangeMode === "absolute" &&
      (item.startDate !== args.startDate || item.endDate !== args.endDate)) ||
    !Number.isSafeInteger(item.invoiceCount) || (item.invoiceCount as number) < 0 ||
    !Number.isSafeInteger(item.eventCount) || (item.eventCount as number) < 0 ||
    !finiteNumber(item.totalAmount) || (item.totalAmount as number) < 0 ||
    !finiteNumber(item.averagePerInvoice) || (item.averagePerInvoice as number) < 0 ||
    !nullableUuid(item.highestInvoiceId) ||
    !nullableString(item.highestInvoiceNumber) ||
    !nullableString(item.highestInvoiceCustomerName) ||
    !(item.highestInvoiceTotal === null || finiteNumber(item.highestInvoiceTotal)) ||
    !(item.highestPeriodAmount === null || finiteNumber(item.highestPeriodAmount)) ||
    ((item.invoiceCount as number) === 0) !== (item.highestInvoiceId === null) ||
    ((item.highestInvoiceId === null) !== (item.highestInvoiceNumber === null)) ||
    !["issued", "collected"].includes(String(item.otherBasis)) ||
    item.otherBasis === item.basis ||
    !Number.isSafeInteger(item.otherBasisInvoiceCount) ||
    (item.otherBasisInvoiceCount as number) < 0 ||
    !Number.isSafeInteger(item.otherBasisEventCount) ||
    (item.otherBasisEventCount as number) < 0 ||
    !finiteNumber(item.otherBasisTotalAmount) ||
    (item.otherBasisTotalAmount as number) < 0 ||
    !nullableDate(item.previousStartDate) || !nullableDate(item.previousEndDate) ||
    !(item.previousTotalAmount === null || finiteNumber(item.previousTotalAmount)) ||
    !["day", "week", "month"].includes(String(item.chartUnit)) ||
    !/^(?:ventas|cobros)-\d{4}-\d{2}-\d{2}$/.test(String(item.chart)) ||
    !(item.chartPoints as readonly JsonValue[]).every((point) =>
      /^\d{4}-\d{2}-\d{2}\|-?\d+$/.test(String(point))
    )
  ) throw new Error("invalid sales period");
}

function validatePreparedDiagnosisUpdate(
  result: AgentToolResultEnvelope,
  args: JsonObject,
): void {
  if (result.status !== "success" || result.resultCount !== 1 || result.hasMore) {
    throw new Error("invalid prepared diagnosis update");
  }
  const item = result.items[0];
  if (
    typeof item.approvalId !== "string" || !validUuid(item.approvalId) ||
    item.action !== "update_diagnosis" || item.state !== "pending" ||
    item.jobId !== args.jobId || item.jobBikeId !== args.jobBikeId ||
    typeof item.jobNumber !== "string" || !item.jobNumber.trim() ||
    typeof item.bikeLabel !== "string" || !item.bikeLabel.trim() ||
    item.field !== args.field ||
    typeof item.fieldLabel !== "string" || !item.fieldLabel.trim() ||
    !nullableString(item.previousValue) ||
    typeof item.newValue !== "string" || !item.newValue.trim() ||
    typeof item.expiresAt !== "string" || !isoInstant(item.expiresAt) ||
    Date.parse(item.expiresAt) <= Date.now()
  ) throw new Error("invalid prepared diagnosis update");
}

function validatePreparedWorkshopItem(
  result: AgentToolResultEnvelope,
  args: JsonObject,
): void {
  if (result.status !== "success" || result.resultCount !== 1 || result.hasMore) {
    throw new Error("invalid prepared workshop item");
  }
  const item = result.items[0];
  if (
    typeof item.approvalId !== "string" || !validUuid(item.approvalId) ||
    item.action !== "add_workshop_item" || item.state !== "pending" ||
    item.jobId !== args.jobId || item.jobBikeId !== args.jobBikeId ||
    item.catalogItemId !== args.catalogItemId ||
    typeof item.jobNumber !== "string" || !item.jobNumber.trim() ||
    !nullableString(item.bikeLabel) ||
    typeof item.itemName !== "string" || !item.itemName.trim() ||
    !["product", "service"].includes(String(item.itemType)) ||
    item.quantity !== args.quantity || !finiteNumber(item.unitPrice) ||
    !finiteNumber(item.lineTotal) ||
    Math.abs(
        (item.lineTotal as number) -
          (item.quantity as number) * (item.unitPrice as number),
      ) > 0.011 ||
    !nullableString(item.invoiceNumber) ||
    typeof item.expiresAt !== "string" || !isoInstant(item.expiresAt) ||
    Date.parse(item.expiresAt) <= Date.now()
  ) throw new Error("invalid prepared workshop item");
}

function validateStockNeeds(result: AgentToolResultEnvelope): void {
  for (const [index, item] of result.items.entries()) {
    if (
      typeof item.need !== "string" || !item.need.trim() ||
      (item.worth != null && (!finiteNumber(item.worth) || (item.worth as number) < 0)) ||
      typeof item.group !== "string" || typeof item.detail !== "string" ||
      !boundedInteger(item.orderUnits, 0, 100_000) || !finiteNumber(item.orderNet) ||
      (item.orderNet as number) < 0 ||
      !nullableString(item.product) || !nullableString(item.supplierName) ||
      (item.mustOrderCount === null) !== (index > 0) ||
      (item.mustOrderNet === null) !== (index > 0)
    ) throw new Error("invalid stock need");
  }
}

function validateIncomingOrders(result: AgentToolResultEnvelope): void {
  for (const item of result.items) {
    if (
      !nullableString(item.supplierName) || !nullableString(item.orderNumber) ||
      !["ordered", "ready", "invoiced", "shipping", "arrived"].includes(String(item.state)) ||
      !nullableDate(item.orderedOn) || !nullableDate(item.shippedOn) ||
      !nullableDate(item.arrivedOn) || (item.state === "arrived" && item.arrivedOn === null) ||
      !nullableDate(item.expectedOn) || !nullableDate(item.expectedBy) ||
      !nullableString(item.carrier) || !nullableString(item.freightNumber) ||
      !(item.freightDue === null || finiteNumber(item.freightDue)) ||
      !(item.total === null || finiteNumber(item.total)) ||
      typeof item.purchaseRegistered !== "boolean" || typeof item.noNewsForAMonth !== "boolean" ||
      typeof item.linesComplete !== "boolean" || !Number.isSafeInteger(item.lineCount) ||
      (item.lineCount as number) < (item.lines as readonly JsonValue[]).length
    ) throw new Error("invalid incoming order");
  }
}

function validateRecentExpenses(result: AgentToolResultEnvelope, args: JsonObject): void {
  for (const item of result.items) {
    if (
      typeof item.expenseNumber !== "string" || !item.expenseNumber.trim() ||
      !nullableString(item.category) || !temporalString(item.issueDate) ||
      !nullableTemporal(item.dueDate) ||
      !["draft", "posted", "void"].includes(String(item.postingStatus)) ||
      !["pending", "scheduled", "partial", "paid", "void"].includes(
        String(item.paymentStatus),
      ) ||
      !["pending", "approved", "rejected"].includes(String(item.approvalStatus)) ||
      typeof item.currency !== "string" || !item.currency.trim() ||
      !finiteNumber(item.totalAmount) || !finiteNumber(item.amountPaid) ||
      !finiteNumber(item.balance) ||
      (args.postingStatus !== "any" && item.postingStatus !== args.postingStatus) ||
      (args.paymentStatus !== "any" && item.paymentStatus !== args.paymentStatus) ||
      (args.approvalStatus !== "any" && item.approvalStatus !== args.approvalStatus)
    ) throw new Error("invalid recent expense");
  }
}

/// Cada mes con su cuenta, y sólo el primero con el estado de los libros. El
/// resultado tiene que cuadrar con sus partes: es la cifra que se va a creer.
function validateBusinessResult(result: AgentToolResultEnvelope): void {
  const sources = ["booked", "estimated", "unknown"];
  result.items.forEach((item, index) => {
    const amounts = businessResultAmountFields.map((field) => item[field]);
    if (
      !/^\d{4}-(?:0[1-9]|1[0-2])$/.test(String(item.month)) || !dateString(item.through) ||
      typeof item.partial !== "boolean" || (item.partial && index > 0) ||
      !sources.includes(String(item.rentSource)) || !sources.includes(String(item.wagesSource)) ||
      !amounts.every(finiteNumber) ||
      // Cada parte viene redondeada por su lado.
      Math.abs(
          (item.netSales as number) - (item.goodsCost as number) - (item.rent as number) -
            (item.wages as number) - (item.otherExpenses as number) - (item.result as number),
        ) > 5
    ) throw new Error("invalid business result month");
    const books = businessResultBookFields.map((field) => item[field]);
    if (index > 0) {
      if (books.some((value) => value !== null)) throw new Error("invalid business result books");
      return;
    }
    if (
      !(item.bankStatementThrough === null || dateString(item.bankStatementThrough)) ||
      !(item.lastCardDepositOn === null || dateString(item.lastCardDepositOn)) ||
      !businessResultBookFields
        .filter((field) => field !== "bankStatementThrough" && field !== "lastCardDepositOn")
        .every((field) => finiteNumber(item[field]))
    ) throw new Error("invalid business result books");
  });
}

/// Lo que hay es la suma de sus partes, lo que queda es lo que falta del presupuesto, y una compra se
/// juzga con su monto y no con otro: una cifra cruzada aquí la lee quien decide si comprar.
function validateAvailableFunds(result: AgentToolResultEnvelope, args: JsonObject): void {
  const item = result.items[0];
  const day = (field: string) => item[field] === null || dateString(item[field]);
  const amount = (field: string) => item[field] as number;
  const budget = purchaseBudgetFields.map((field) => item[field]);
  const planned = budget.every(finiteNumber);
  const judged = args.spend !== null && planned;
  if (
    result.resultCount !== 1 || result.hasMore ||
    !availableFundsAmountFields.every((field) => finiteNumber(item[field])) ||
    amount("cash") + amount("bank") + amount("cardsToArrive") !== item.total ||
    amount("total") - amount("notOnStatementTotal") !== item.available ||
    !day("cashCountedOn") || !day("bankStatementThrough") ||
    !/^\d{4}-(?:0[1-9]|1[0-2])$/.test(String(item.month)) ||
    !(planned || budget.every((value) => value === null)) || item.spend !== args.spend ||
    (planned &&
      amount("monthBudget") - amount("monthBought") - amount("monthOrdered") !== item.monthLeft) ||
    (judged
      ? item.spendLeaves !== amount("monthLeft") - (args.spend as number) ||
        item.spendState !== (amount("spendLeaves") >= 0 ? "fits" : "over")
      : item.spendState !== null || item.spendLeaves !== null)
  ) throw new Error("invalid available funds");
}

function validateCashAndReceivablesEnvelope(
  value: unknown,
  authority: AgentAuthority,
  args: JsonObject,
): AgentToolResultEnvelope {
  const itemFields = [
    "kind",
    "asOfDate",
    "horizon",
    "cashSourceStatus",
    "bookLiquidFundsBalance",
    "fundsToReceiveBalance",
    "cashAccountCount",
    "receivablesSourceStatus",
    "sentInvoiceCount",
    "sentBalance",
    "invoiceListCount",
    "invoiceListBalance",
    "receivablesTotal",
    "overdueReceivables",
    "dueInHorizonReceivables",
    "noDueDateReceivables",
    "openInvoiceCount",
    "overdueInvoiceCount",
  ] as const;
  const receivableFields = [
    "kind",
    "entityId",
    "invoiceNumber",
    "balance",
    "dueDate",
    "daysOverdue",
    "timing",
  ] as const;
  const requestedLimit = args.limit as number;
  const envelope = validateEnvelopeBase(value, authority, requestedLimit + 1);
  if (envelope.status !== "success" || envelope.items.length < 1) {
    throw new Error("invalid cash analysis");
  }
  const items = envelope.items.map((item, index) => {
    const fields = index === 0 ? itemFields : receivableFields;
    if (!isRecord(item) || !hasExactKeys(item, fields)) throw new Error("invalid cash item");
    const projected = Object.freeze({ ...item }) as JsonObject;
    if (index === 0) validateCashSummary(projected, args);
    else validateReceivable(projected);
    return projected;
  });
  const summary = items[0];
  const receivables = items.slice(1);
  const sourceStatus = summary.receivablesSourceStatus;
  const openInvoiceCount = summary.openInvoiceCount;
  if (
    (sourceStatus === "success" &&
      (!Number.isSafeInteger(openInvoiceCount) || (openInvoiceCount as number) < 1)) ||
    ((sourceStatus === "verifiedEmpty" || sourceStatus === "unavailable") &&
      receivables.length !== 0) ||
    (sourceStatus === "verifiedEmpty" && openInvoiceCount !== 0) ||
    (sourceStatus === "unavailable" && openInvoiceCount !== null) ||
    (sourceStatus === "success" &&
      (receivables.length !== Math.min(openInvoiceCount as number, requestedLimit) ||
        envelope.hasMore !== ((openInvoiceCount as number) > requestedLimit))) ||
    (sourceStatus !== "success" && envelope.hasMore)
  ) throw new Error("inconsistent receivables projection");
  return Object.freeze({ ...envelope, items });
}

function validateCashSummary(item: JsonObject, args: JsonObject): void {
  if (
    item.kind !== "summary" || !dateString(item.asOfDate) || item.horizon !== args.horizon ||
    !sourceStatus(item.cashSourceStatus) || !sourceStatus(item.receivablesSourceStatus)
  ) throw new Error("invalid cash summary");
  validateSourceMetrics(
    item.cashSourceStatus,
    [item.bookLiquidFundsBalance, item.fundsToReceiveBalance],
    [item.cashAccountCount],
  );
  if (
    (item.cashSourceStatus === "success" && (item.cashAccountCount as number) < 1) ||
    (item.receivablesSourceStatus === "success" &&
      ((item.openInvoiceCount as number) < 1 || (item.receivablesTotal as number) <= 0)) ||
    (item.receivablesSourceStatus !== "unavailable" &&
      ([
        item.receivablesTotal,
        item.overdueReceivables,
        item.dueInHorizonReceivables,
        item.noDueDateReceivables,
      ] as JsonValue[]).some((value) => (value as number) < 0)) ||
    (item.receivablesSourceStatus !== "unavailable" &&
      ((item.overdueReceivables as number) > (item.receivablesTotal as number) ||
        (item.dueInHorizonReceivables as number) > (item.receivablesTotal as number) ||
        (item.noDueDateReceivables as number) > (item.receivablesTotal as number) ||
        (item.overdueInvoiceCount as number) > (item.openInvoiceCount as number)))
  ) throw new Error("invalid successful source metrics");
  // verifiedEmpty sólo describe la deuda contabilizada. Puede haber
  // enviadas y el saldo guardado de Facturas puede diferir del reconstruido.
  validateSourceMetrics(
    item.receivablesSourceStatus === "unavailable" ? "unavailable" : "success",
    [item.sentBalance, item.invoiceListBalance],
    [item.sentInvoiceCount, item.invoiceListCount],
  );
  if (
    item.receivablesSourceStatus !== "unavailable" && (
      (item.sentBalance as number) < 0 ||
      (item.sentInvoiceCount === 0) !== (item.sentBalance === 0) ||
      (item.invoiceListCount as number) < (item.sentInvoiceCount as number) ||
      (item.invoiceListBalance as number) < (item.sentBalance as number) ||
      (item.invoiceListCount === item.sentInvoiceCount) !==
        (item.invoiceListBalance === item.sentBalance)
    )
  ) throw new Error("inconsistent invoice balances");
  validateSourceMetrics(
    item.receivablesSourceStatus,
    [
      item.receivablesTotal,
      item.overdueReceivables,
      item.dueInHorizonReceivables,
      item.noDueDateReceivables,
    ],
    [item.openInvoiceCount, item.overdueInvoiceCount],
  );
}

function validateSourceMetrics(
  status: JsonValue,
  numbers: readonly JsonValue[],
  integers: readonly JsonValue[],
): void {
  const unavailable = status === "unavailable";
  if (
    numbers.some((value) => unavailable ? value !== null : !finiteNumber(value)) ||
    integers.some((value) =>
      unavailable ? value !== null : !Number.isSafeInteger(value) || (value as number) < 0
    )
  ) throw new Error("invalid source metrics");
  if (
    status === "verifiedEmpty" &&
    [...numbers, ...integers].some((value) => value !== 0)
  ) throw new Error("invalid verified-empty metrics");
}

function validateReceivable(item: JsonObject): void {
  if (
    item.kind !== "receivable" || typeof item.entityId !== "string" ||
    !validUuid(item.entityId) || typeof item.invoiceNumber !== "string" ||
    !item.invoiceNumber.trim() || utf8Bytes(item.invoiceNumber) > 100 ||
    !finiteNumber(item.balance) || (item.balance as number) <= 0 ||
    !nullableTemporal(item.dueDate) ||
    !["overdue", "due_today", "due_in_horizon", "later", "no_due_date"].includes(
      String(item.timing),
    ) ||
    (item.timing === "overdue"
      ? !Number.isSafeInteger(item.daysOverdue) || (item.daysOverdue as number) < 1
      : item.daysOverdue !== null)
  ) throw new Error("invalid receivable");
}

function validateReadChats(result: AgentToolResultEnvelope): void {
  for (const item of result.items) {
    if (
      !["internal", "website_portal", "whatsapp", "instagram", "facebook_messenger"].includes(
        String(item.channel),
      ) || !["internal", "customer", "supplier"].includes(String(item.counterpartyType)) ||
      !nullableString(item.contact) || !nullableString(item.supplierName) ||
      !nullableString(item.contextLabel) || !nullableTimestamp(item.lastMessageAt) ||
      !(item.contextEntityId === null ||
        (typeof item.contextEntityId === "string" && validUuid(item.contextEntityId))) ||
      !Array.isArray(item.messages) || item.messages.length === 0
    ) throw new Error("invalid chat");
  }
}

function validateConversations(result: AgentToolResultEnvelope, args: JsonObject): void {
  for (const item of result.items) {
    if (
      !["internal", "website_portal", "whatsapp", "instagram", "facebook_messenger"].includes(
        String(item.channel),
      ) || !nullableString(item.counterpartyType) ||
      !["pending", "active", "resolved", "rejected"].includes(String(item.status)) ||
      typeof item.isGroup !== "boolean" ||
      !nullableEnum(item.contextType, [
        "job",
        "invoice",
        "order",
        "purchase_invoice",
        "supplier",
        "customer",
        "product",
        "bike",
      ]) ||
      !(item.contextEntityId === null ||
        (typeof item.contextEntityId === "string" && validUuid(item.contextEntityId))) ||
      !nullableString(item.contextLabel) || !nullableTimestamp(item.lastMessageAt) ||
      !nullableEnum(item.lastMessageType, ["text", "image", "file", "system", "action_request"]) ||
      !nullableEnum(item.lastMessageDirection, ["inbound", "outbound", "system"]) ||
      !Number.isSafeInteger(item.unreadCount) || (item.unreadCount as number) < 0 ||
      typeof item.needsReply !== "boolean" ||
      (args.channel !== "any" && item.channel !== args.channel) ||
      (args.status !== "any" && item.status !== args.status) ||
      (args.contextType !== "any" && item.contextType !== args.contextType) ||
      (args.unreadOnly === true && (item.unreadCount as number) < 1) ||
      (args.needsReplyOnly === true && item.needsReply !== true)
    ) throw new Error("invalid conversation");
  }
}

const envelopeBaseKeys = [
  "authorityTenantId",
  "asOf",
  "status",
  "items",
  "resultCount",
  "hasMore",
];

function validateEnvelopeBase(
  value: unknown,
  authority: AgentAuthority,
  maxItems: number,
): AgentToolResultEnvelope {
  // Segundo validador de sobre. `totalMatches` es opcional acá por la MISMA
  // razón que en el primero, y olvidarlo costó una tarde: con la clave nueva
  // llegando desde la base, este camino rechazaba el sobre entero y las
  // herramientas que pasan por aquí —flujo de caja y cuentas por cobrar entre
  // ellas— respondían «la fuente autorizada no está disponible». Una lista
  // cerrada duplicada se actualiza en los dos lados o no se actualiza.
  if (
    !isRecord(value) || !(
      hasExactKeys(value, envelopeBaseKeys) ||
      hasExactKeys(value, [...envelopeBaseKeys, "totalMatches"])
    ) || value.authorityTenantId !== authority.tenantId ||
    typeof value.asOf !== "string" || !Date.parse(value.asOf) ||
    !["success", "verifiedEmpty"].includes(String(value.status)) ||
    !Array.isArray(value.items) || value.items.length > maxItems ||
    !Number.isSafeInteger(value.resultCount) || value.resultCount !== value.items.length ||
    typeof value.hasMore !== "boolean" ||
    (value.status === "verifiedEmpty" &&
      (value.items.length !== 0 || value.resultCount !== 0 || value.hasMore)) ||
    (value.status === "success" && value.items.length === 0)
  ) throw new Error("invalid tool envelope");
  return Object.freeze({
    authorityTenantId: authority.tenantId,
    asOf: value.asOf,
    status: value.status,
    items: value.items as JsonObject[],
    resultCount: value.resultCount as number,
    hasMore: value.hasMore,
    totalMatches: value.resultCount as number,
  }) as AgentToolResultEnvelope;
}

function nullableString(value: JsonValue): boolean {
  return value === null || typeof value === "string";
}

function nullableUuid(value: JsonValue): boolean {
  return value === null || (typeof value === "string" && validUuid(value));
}

function nullableEnum(value: JsonValue, values: readonly string[]): boolean {
  return value === null || (typeof value === "string" && values.includes(value));
}

function finiteNumber(value: JsonValue): boolean {
  return typeof value === "number" && Number.isFinite(value);
}

function dateString(value: JsonValue): boolean {
  return typeof value === "string" && /^\d{4}-\d{2}-\d{2}$/.test(value) &&
    Boolean(Date.parse(value));
}

function temporalString(value: JsonValue): boolean {
  return typeof value === "string" && utf8Bytes(value) <= 64 && Boolean(Date.parse(value));
}

function nullableDate(value: JsonValue): boolean {
  return value === null || dateString(value);
}

function nullableTemporal(value: JsonValue): boolean {
  return value === null || temporalString(value);
}

function nullableTimestamp(value: JsonValue): boolean {
  return value === null || (typeof value === "string" && Boolean(Date.parse(value)));
}

function sourceStatus(value: JsonValue): boolean {
  return ["success", "verifiedEmpty", "unavailable"].includes(String(value));
}

function utf8Bytes(value: string): number {
  return new TextEncoder().encode(value).byteLength;
}

function validUuid(value: string): boolean {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i
    .test(value);
}

function modelVisibleResult(
  toolName: string,
  result: AgentToolResultEnvelope,
): {
  value: JsonObject;
  entityReferences: readonly AgentToolEntityReference[];
} {
  const referenceKind = toolName === "search_workshop_jobs" ||
      toolName === "get_workshop_job_context"
    ? "workshop_job"
    : toolName === "search_inventory"
    ? "catalog_item"
    // La identidad de categoría nace **sólo** acá: es el único paso que la
    // resuelve desde la frase, y ocurre antes de que haya productos, que es
    // justo el caso que hay que rescatar.
    : toolName === "inspect_inventory_schema"
    ? "product_category"
    : null;
  const referenceField = referenceKind === "workshop_job"
    ? "jobRef"
    : referenceKind === "catalog_item"
    ? "catalogItemRef"
    : referenceKind === "product_category"
    ? "categoryRef"
    : null;
  const referencesByEntityId = new Map<string, AgentToolEntityReference>();
  const entityReferences: AgentToolEntityReference[] = [];
  // search_inventory devuelve el tamaño del conjunto en la fila incluso
  // en top_n, cuando hasMore es falso por diseño. Las demás RPC sin conteo
  // propio rellenan totalMatches con el largo de la página.
  const matched = toolName === "search_inventory" ? result.items[0]?.matchedCount : undefined;
  const knownMatches = typeof matched === "number" && matched > result.resultCount
    ? matched
    : result.totalMatches;
  const value: JsonObject = {
    asOf: result.asOf,
    status: result.status,
    items: result.items.map((item) => {
      const {
        entityId: _serverOwnedEntityId,
        // La categoría resuelta viaja a la tarjeta cerrada, nunca al modelo:
        // una identidad reutilizable fuera del turno es exactamente lo que
        // las referencias opacas existen para impedir.
        categoryId: _serverOwnedCategoryId,
        approvalId: _serverOwnedApprovalId,
        action: _serverOwnedApprovalAction,
        // Cuánto vale una propuesta lo cuenta su tarjeta. Con el dato a la
        // vista, el modelo lo narraba: «confírmala antes de las 10:54».
        expiresAt: _shownByTheCard,
        contextEntityId: _serverOwnedContextEntityId,
        contextLabel: _potentiallyIdentifyingContextLabel,
        counterpartyType: _potentiallyIdentifyingCounterpartyType,
        ...visible
      } = item;
      if (
        referenceKind !== null && referenceField !== null &&
        typeof _serverOwnedEntityId === "string" && validUuid(_serverOwnedEntityId)
      ) {
        let reference = referencesByEntityId.get(_serverOwnedEntityId);
        if (!reference) {
          reference = Object.freeze({
            ref: crypto.randomUUID(),
            kind: referenceKind,
            entityId: _serverOwnedEntityId,
          });
          referencesByEntityId.set(_serverOwnedEntityId, reference);
          entityReferences.push(reference);
        }
        visible[referenceField] = reference.ref;
      }
      return visible;
    }),
    resultCount: result.resultCount,
    hasMore: result.hasMore || knownMatches > result.resultCount,
    totalMatches: result.hasMore && knownMatches === result.resultCount ? null : knownMatches,
  };
  return { value, entityReferences: Object.freeze(entityReferences) };
}

function isoInstant(value: string): boolean {
  return /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?(?:Z|[+-]\d{2}:\d{2})$/.test(value) &&
    Number.isFinite(Date.parse(value));
}

function unavailableBecause(
  tenantId: string,
  detail: string,
): AgentToolExecution {
  const execution = unavailable(tenantId, "tool_source_unavailable");
  const outputText = JSON.stringify({
    status: "refused",
    retryable: false,
    message: `La fuente rechazó la solicitud: ${detail}. Corrígela o averígualo por otro camino ` +
      `con las herramientas que tienes; si no hay otro, dilo con palabras del taller.`,
  });
  return {
    ...execution,
    outputText,
    outputBytes: new TextEncoder().encode(outputText).byteLength,
  };
}

function unavailable(tenantId: string, failureCode: string): AgentToolExecution {
  const result: AgentToolResultEnvelope = {
    authorityTenantId: tenantId,
    asOf: new Date().toISOString(),
    status: "unavailable",
    items: [],
    resultCount: 0,
    hasMore: false,
    totalMatches: 0,
  };
  // El modelo redacta la respuesta final, así que necesita la causa, no un
  // código. «No estuvo disponible» ante una regla del negocio invita a
  // reintentar algo que nunca va a funcionar.
  const refusalMessage = businessRefusalMessages[failureCode];
  const outputText = JSON.stringify(
    refusalMessage
      ? {
        status: "refused",
        retryable: false,
        message: refusalMessage,
      }
      : {
        status: "unavailable",
        message: "La fuente autorizada no estuvo disponible. Prueba otro camino antes de decir " +
          "que no se puede.",
      },
  );
  return {
    result,
    outputText,
    outputBytes: new TextEncoder().encode(outputText).byteLength,
    succeeded: false,
    failureCode,
  };
}

function capabilityGapExecution(
  argumentsValue: JsonObject,
  tenantId: string,
): AgentToolExecution {
  const exactKeys = ["domain", "operation", "reason", "alternative", "field"];
  const domains = [
    "inventory",
    "workshop",
    "sales",
    "purchases",
    "accounting",
    "customers",
    "suppliers",
    "tasks",
    "communications",
    "files",
    "public_web",
    "other",
  ];
  const operations = [
    "read",
    "filter",
    "compare",
    "aggregate",
    "draft",
    "mutate",
    "navigate",
    "research",
    "other",
  ];
  const reasons = [
    "missing_tool",
    "unsupported_filter",
    "missing_structured_data",
    "permission_required",
    "ambiguous_request",
    "source_unavailable",
  ];
  const alternatives = [
    "none",
    "broader_search",
    "exact_match",
    "ask_clarification",
    "public_research",
  ];
  const field = argumentsValue.field;
  if (
    !hasExactKeys(argumentsValue, exactKeys) ||
    !domains.includes(String(argumentsValue.domain)) ||
    !operations.includes(String(argumentsValue.operation)) ||
    !reasons.includes(String(argumentsValue.reason)) ||
    !alternatives.includes(String(argumentsValue.alternative)) ||
    !(field === null ||
      (typeof field === "string" && /^[a-z][a-z0-9_]{1,63}$/.test(field))) ||
    (argumentsValue.reason === "missing_structured_data" ? field === null : field !== null)
  ) {
    return unavailable(tenantId, "tool_arguments_invalid");
  }
  const item = Object.freeze({ ...argumentsValue });
  const result: AgentToolResultEnvelope = Object.freeze({
    authorityTenantId: tenantId,
    asOf: new Date().toISOString(),
    status: "success",
    items: Object.freeze([item]),
    resultCount: 1,
    hasMore: false,
    totalMatches: 1,
  });
  const outputText = JSON.stringify({
    status: "accepted",
    message: "El servidor redactará una respuesta honesta sobre esta limitación.",
  });
  return {
    result,
    outputText,
    outputBytes: new TextEncoder().encode(outputText).byteLength,
    succeeded: true,
  };
}

function isRecord(value: unknown): value is Record<string, JsonValue> {
  return Boolean(value) && typeof value === "object" && !Array.isArray(value);
}

function hasExactKeys(value: Record<string, unknown>, expected: readonly string[]): boolean {
  const actual = Object.keys(value).sort();
  return JSON.stringify(actual) === JSON.stringify([...expected].sort());
}
