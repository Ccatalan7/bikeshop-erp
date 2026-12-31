/**
 * Llegó una transferencia: quién, cuánto y de qué venta, con «Confirmar» y
 * «Revisar» en el mismo aviso (dueño, 2026-12-30: «que tenga un botón rápido
 * para confirmarla o revisarla; si se confirma, ahí el asistente registra el
 * pago»). Nada queda anotado hasta que una persona lo confirma.
 *
 * Los botones los pone la app del teléfono (`BankTransferReceiver.kt`), así que
 * a ella le llegan sólo los datos. La que no los conoce recibe el aviso de
 * siempre, que abre la venta. Reglas puras, con su prueba en
 * `bank_transfer_push_test.ts`.
 */
import type { NoticeDevice } from "./notice_devices.ts";
import type { ProblemReportPush as NoticePush } from "./problem_report_push.ts";

/** Lo que contesta `bank_notice_push_v1` (20261231420000). */
export interface BankTransferRow {
  id: string;
  tenant_id: string;
  /** `done` y `gone`: ya tiene respuesta, y a los demás se les apaga. */
  show: "confirm" | "review" | "done" | "gone";
  amount: number;
  payer: string | null;
  bank: string | null;
  at: string;
  /** La hora del taller en que avisó el banco. */
  clock: string | null;
  today: boolean;
  /** Por qué no calza, o en qué quedó: «2 ventas por cobrar». */
  words: string | null;
  sale: {
    id: string;
    /** Su trabajo; si no tiene, su número. */
    label: string | null;
    customer: string | null;
    draft?: boolean;
  } | null;
  /** Suena la primera vez. Después el mismo aviso sólo cambia. */
  sound: boolean;
  people: { user_id: string }[];
}

/** Con el teléfono apagado, un día después todavía sirve. */
export const BANK_TRANSFER_TTL_SECONDS = 24 * 60 * 60;

/** La app que dice qué versión es ya trae los botones (20261231420000). */
export function hasButtons(
  device: Pick<NoticeDevice, "kind" | "device_type" | "app_build">,
): boolean {
  return device.kind === "app" && device.device_type === "android" &&
    device.app_build != null;
}

function clean(value: string | null | undefined, max: number): string {
  return (value ?? "").replaceAll(/\s+/g, " ").trim().slice(0, max);
}

/** Sin tildes ni mayúsculas: el banco escribe el nombre a su manera. */
function plain(name: string): string {
  return name.normalize("NFD").replaceAll(/\p{M}/gu, "").toLowerCase();
}

/** «Banco del Sur · 15:04»; si no fue hoy, con su día. */
function detail(row: BankTransferRow): string {
  const day = row.today ? "" : new Intl.DateTimeFormat("en-GB", {
    timeZone: "America/Santiago",
    day: "2-digit",
    month: "2-digit",
  }).format(new Date(row.at));
  return [
    clean(row.bank, 40),
    [day, clean(row.clock, 5)].filter(Boolean).join(" "),
  ].filter(Boolean).join(" · ");
}

/** «PG-09001», y de quién es si paga otra persona. */
function saleName(row: BankTransferRow, payer: string): string {
  const customer = clean(row.sale?.customer, 60);
  const paysForOther = payer !== "" && customer !== "" &&
    plain(payer) !== plain(customer);
  return [
    clean(row.sale?.label, 20) + (paysForOther ? " de " + customer : ""),
    row.sale?.draft ? "en borrador" : "",
  ].filter(Boolean).join(" · ");
}

export function buildBankTransferPush(
  row: BankTransferRow | null,
): NoticePush | null {
  if (!row || !(row.amount > 0) || (row.show === "confirm" && !row.sale)) {
    return null;
  }
  const title = "Transferencia de $" +
    Math.round(row.amount).toLocaleString("es-CL");
  const answered = row.show === "done" || row.show === "gone";
  const payer = clean(row.payer, 60);
  // Contestada y sin nada que decir, el teléfono la saca.
  const body = answered ? clean(row.words, 120) : [
    payer,
    row.show === "confirm"
      ? saleName(row, payer)
      : clean(row.words, 80) || "por revisar",
  ].filter(Boolean).join(" · ");
  const route = "/sales/transferencias/" + row.id;
  const tag = "bank-transfer-" + row.id;
  return {
    title,
    body,
    route,
    tag,
    data: {
      kind: "bank_transfer",
      step: answered ? "done" : row.show,
      sound: row.sound ? "1" : "",
      notice_id: row.id,
      route,
      tag,
      title,
      body,
      detail: detail(row),
    },
  };
}

/** Dónde abre en una app que no conoce «Revisar»: la venta. */
export function routeForOlderApps(row: BankTransferRow): string {
  return row.sale ? "/sales/invoices/" + row.sale.id : "/dashboard";
}

/** La clave de un botón: sirve una vez, y la base guarda sólo su huella. */
export async function newButtonKey(): Promise<{ key: string; hash: string }> {
  const key = Array.from(
    crypto.getRandomValues(new Uint8Array(32)),
    (byte) => byte.toString(16).padStart(2, "0"),
  ).join("");
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(key),
  );
  const hash = Array.from(
    new Uint8Array(digest),
    (byte) => byte.toString(16).padStart(2, "0"),
  ).join("");
  return { key, hash };
}
