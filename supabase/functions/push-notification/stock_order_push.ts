/**
 * Suena cuando a un proveedor le toca pedido y su carro ya está armado
 * (20261229170000). El dueño, 2026-12-28: «¿al final tú podrás generar los
 * carros y presentárselos a Vicente o a mí para la aprobación?».
 *
 * Las palabras son las del aviso, así el teléfono y la campana dicen lo mismo.
 * Le llega a quien puede abrir las compras; tocarlo abre ese carro. Uno de hace
 * rato no suena: sigue en «Hoy» y en la campana.
 */
import type { CashCountedNoticeRow } from "./cash_counted_push.ts";
import type { ProblemReportPush as NoticePush } from "./problem_report_push.ts";

export const STOCK_ORDER_NOTICE_TYPE = "stock_order_ready";

const freshMs = 30 * 60_000;
const cartRoute =
  /^\/purchases\/cart\/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

function clean(value: string | null | undefined, max: number): string {
  return (value ?? "").replaceAll(/[\r\n\t]+/g, " ").trim().slice(0, max);
}

export function buildStockOrderPush(
  notice: CashCountedNoticeRow,
  now: Date,
): NoticePush | null {
  const title = clean(notice.title, 120);
  const body = clean(notice.body, 240);
  const route = notice.route ?? "";
  const age = now.getTime() - Date.parse(notice.occurred_at ?? "");
  if (
    notice.type !== STOCK_ORDER_NOTICE_TYPE || !notice.tenant_id || !title ||
    !cartRoute.test(route) || !Number.isFinite(age) || age <= -5 * 60_000 ||
    age >= freshMs
  ) return null;
  return {
    title,
    body,
    route,
    // El del mismo proveedor reemplaza al anterior.
    tag: "stock-order-" + route.split("/").at(-1),
    data: {
      kind: STOCK_ORDER_NOTICE_TYPE,
      notice_id: notice.id,
      route,
      title,
      body,
    },
  };
}
