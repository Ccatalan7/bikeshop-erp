import type { JsonObject } from "./contracts.ts";

/// La misma tabla sintética en los dobles de las lecturas que la acompañan.
export function workshopBoardFixture(activeCount = 0, waitingApproval = 0) {
  const numbers = (count: number, start = 0) =>
    Array.from({ length: Math.min(count, 64) }, (_, i) => "DEMO-" + (start + i + 1));
  const rest = activeCount - waitingApproval;
  const empty = () => ({ count: 0, jobNumbers: [] as string[] });
  return {
    activeCount,
    byStep: [
      ...(rest > 0
        ? [{ step: "comenzar", count: rest, jobNumbers: numbers(rest, waitingApproval) }]
        : []),
      ...(waitingApproval > 0
        ? [{
          step: "que el cliente apruebe",
          count: waitingApproval,
          jobNumbers: numbers(waitingApproval),
        }]
        : []),
    ],
    needsDiagnosis: empty(),
    needsQuote: empty(),
    quoteNotSent: empty(),
    quoteChangedSinceSent: empty(),
    waitingApproval: { count: waitingApproval, jobNumbers: numbers(waitingApproval) },
    waitingPart: empty(),
  };
}

export const batch = (...jobNumbers: string[]) => ({ count: jobNumbers.length, jobNumbers });
export const board = {
  activeCount: 7,
  byStep: [
    { step: "diagnosticar", ...batch("DEMO-A") },
    { step: "enviar el presupuesto", ...batch("DEMO-B", "DEMO-C") },
    { step: "reenviar el presupuesto", ...batch("DEMO-D") },
    { step: "que el cliente apruebe", ...batch("DEMO-E", "DEMO-F") },
    { step: null, ...batch("DEMO-G") },
  ],
  needsDiagnosis: batch("DEMO-A"),
  needsQuote: batch("DEMO-A", "DEMO-G"),
  quoteNotSent: batch("DEMO-B", "DEMO-C"),
  quoteChangedSinceSent: batch("DEMO-D"),
  waitingApproval: batch("DEMO-E", "DEMO-F"),
  waitingPart: batch(),
};

const books: JsonObject = {
  invoicedSamePointLastMonth: 900000,
  collectedSamePointLastMonth: 1200000,
  unbookedCosts: 2400000,
  bankStatementThrough: "2026-07-31",
  lastCardDepositOn: "2026-07-20",
  cardDepositsPending: 3000000,
  owedByBikesInWorkshop: 150000,
  quotesAwaiting: 1,
  quotesAwaitingAmount: 80000,
  idleStockProducts: 40,
  idleStockCost: 500000,
};
const blank = Object.fromEntries(Object.keys(books).map((key) => [key, null])) as JsonObject;

export function month(overrides: JsonObject = {}, first = true): JsonObject {
  return {
    month: "2026-10",
    through: "2026-10-16",
    partial: true,
    invoiced: 1000000,
    collected: 900000,
    netSales: 900000,
    goodsCost: 300000,
    rent: 150000,
    rentSource: "estimated",
    wages: 400000,
    wagesSource: "estimated",
    otherExpenses: 70000,
    result: -20000,
    stockCorrections: -600000,
    ...(first ? books : blank),
    ...overrides,
  };
}

/// Las tres fuentes del resumen, vacías salvo lo que se pise.
export function businessSnapshotItems(
  horizon: string,
  workshop: JsonObject,
  { money = true }: { money?: boolean } = {},
): JsonObject[] {
  const amount = money ? 0 : null;
  return [
    {
      source: "workshop_jobs",
      sourceStatus: "verifiedEmpty",
      horizon,
      activeCount: 0,
      bicycleCount: 0,
      itemCount: 0,
      warrantyCount: 0,
      budgetCount: 0,
      quotationCount: 0,
      saleCount: 0,
      totalAmount: amount,
      paidAmount: amount,
      outstandingAmount: amount,
      budgetAmount: amount,
      quotationAmount: amount,
      overdueCount: 0,
      dueInHorizonCount: 0,
      urgentCount: 0,
      ...workshop,
    },
    {
      source: "tasks",
      sourceStatus: "verifiedEmpty",
      horizon,
      openCount: 0,
      overdueCount: 0,
      dueInHorizonCount: 0,
      urgentCount: 0,
      assignedToMeCount: 0,
    },
    {
      source: "inventory",
      sourceStatus: "verifiedEmpty",
      horizon,
      trackedItemCount: 0,
      lowStockCount: 0,
      outOfStockCount: 0,
    },
  ];
}
