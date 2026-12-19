import type { AgentAuthority, JsonObject } from "./contracts.ts";

// Las cinco RPC de 20261219064000 conservan sus filas y agregan el mismo
// tablero. Una selección de trabajos o meses jamás acota el tablero.
const withBoard = new Set([
  "get_business_snapshot",
  "analyze_business_result",
  "search_workshop_jobs",
  "get_workshop_job_context",
  "list_today",
]);
const conditions = [
  "needsDiagnosis",
  "needsQuote",
  "quoteNotSent",
  "quoteChangedSinceSent",
  "waitingApproval",
  "waitingPart",
] as const;
const scope =
  "Trabajos activos de todo el taller ahora, sin los filtros de items. byStep agrupa por primer paso. " +
  "Un trabajo puede tener varios pendientes. " +
  "Los presupuestos pendientes del taller se separan en tres grupos según lo que falta. " +
  "needsQuote es por armar, quoteNotSent por enviar y quoteChangedSinceSent por reenviar. " +
  "waitingApproval ya está enviado y espera al cliente. count es completo aunque falten folios en jobNumbers.";

const encoder = new TextEncoder();
const internalId = /[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}/i;

function record(value: unknown): value is JsonObject {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function exact(value: JsonObject, keys: readonly string[]) {
  return Object.keys(value).length === keys.length && keys.every((k) => Object.hasOwn(value, k));
}

function text(value: unknown, maxBytes: number) {
  return typeof value === "string" && value.trim().length > 0 && !/\p{Cc}/u.test(value) &&
    !internalId.test(value) &&
    encoder.encode(value).length <= maxBytes;
}

function count(value: unknown): value is number {
  return typeof value === "number" && Number.isSafeInteger(value) && value >= 0;
}

type Group = JsonObject & { count: number; jobNumbers: string[] };

function group(value: unknown, active: number, step = false): value is Group {
  return record(value) &&
    exact(value, step ? ["count", "jobNumbers", "step"] : ["count", "jobNumbers"]) &&
    (!step || value.step === null || text(value.step, 120)) &&
    count(value.count) && value.count <= active &&
    Array.isArray(value.jobNumbers) && value.jobNumbers.length <= Math.min(value.count, 64) &&
    value.jobNumbers.every((n) => text(n, 80)) &&
    new Set(value.jobNumbers).size === value.jobNumbers.length;
}

function checkBoard(
  board: unknown,
): asserts board is JsonObject & Record<typeof conditions[number], Group> {
  if (
    !record(board) || !exact(board, ["activeCount", "byStep", ...conditions]) ||
    !count(board.activeCount) || !Array.isArray(board.byStep) ||
    encoder.encode(JSON.stringify(board)).length > 8192
  ) throw new Error("invalid workshop board");

  // Un solo paso principal por trabajo. En cambio, una misma bicicleta
  // puede necesitar diagnóstico y presupuesto al mismo tiempo.
  const steps = new Set<unknown>();
  const jobs = new Set<string>();
  let total = 0;
  for (const row of board.byStep) {
    if (!group(row, board.activeCount, true) || row.count === 0 || steps.has(row.step)) {
      throw new Error("invalid workshop step");
    }
    steps.add(row.step);
    total += row.count;
    for (const job of row.jobNumbers) {
      if (jobs.has(job)) throw new Error("duplicate workshop job");
      jobs.add(job);
    }
  }
  if (total !== board.activeCount) throw new Error("inconsistent workshop step count");
  // El mismo presupuesto sí tiene una sola situación de envío.
  const quoteJobs = new Set<string>();
  let proposals = 0;
  for (const key of conditions) {
    const row = board[key];
    if (!group(row, board.activeCount)) throw new Error("invalid workshop condition");
    for (const job of row.jobNumbers) jobs.add(job);
    if (key === "quoteNotSent" || key === "quoteChangedSinceSent" || key === "waitingApproval") {
      proposals += row.count;
      for (const job of row.jobNumbers) {
        if (quoteJobs.has(job)) throw new Error("conflicting quote states");
        quoteJobs.add(job);
      }
    }
  }
  if (jobs.size > total || proposals > total) throw new Error("inconsistent workshop jobs");
}

/// Los validadores de cada herramienta siguen comprobando el sobre original.
/// El bloque sólo contiene conteos, pasos y folios, nunca identificadores internos.
export function workshopBoardResult(
  toolName: string,
  value: unknown,
  authority: AgentAuthority,
): { envelope: unknown; workshopBoard?: JsonObject } {
  if (!withBoard.has(toolName)) return { envelope: value };
  if (
    !authority.capabilities.includes("ai.read.operational") || !record(value) ||
    value.authorityTenantId !== authority.tenantId || !Array.isArray(value.items)
  ) throw new Error("invalid workshop board envelope");
  const { workshopBoard, ...envelope } = value;
  checkBoard(workshopBoard);
  const first = value.items[0];
  if (
    toolName === "get_business_snapshot" &&
    (!record(first) ||
      (first.sourceStatus !== "unavailable" && first.activeCount !== workshopBoard.activeCount))
  ) throw new Error("inconsistent workshop snapshot");
  if (
    toolName === "analyze_business_result" &&
    (!record(first) || first.quotesAwaiting !== workshopBoard.waitingApproval.count)
  ) throw new Error("inconsistent workshop approvals");
  return { envelope, workshopBoard: { ...workshopBoard, scope } };
}
