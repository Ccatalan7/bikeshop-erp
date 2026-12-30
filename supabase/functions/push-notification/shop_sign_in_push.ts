/**
 * El computador del taller espera a una persona (20261231090000): suena en su
 * teléfono, a cualquier hora, porque lo pidió ella misma parada ahí. Tocarlo
 * abre la confirmación.
 *
 * El número que hay que elegir no viaja en el aviso: se mira en la pantalla.
 * Reglas puras, con su prueba en `shop_sign_in_push_test.ts`.
 */
import type { CashCountedNoticeRow } from "./cash_counted_push.ts";
import type { NoticeDevice } from "./notice_devices.ts";
import type { ProblemReportPush as NoticePush } from "./problem_report_push.ts";

/** Lo que contesta `shop_sign_in_push_v1`. */
export interface ShopSignInRow {
  id: string;
  tenant_id: string;
  user_id: string;
  kind: "enter" | "confirm";
  computer: string;
  /** Sigue esperando. */
  live: boolean;
  /** La hora del taller en que se pidió. */
  clock: string;
  devices: NoticeDevice[];
}

/** Si el teléfono no tenía señal en un minuto, ya no lo están esperando. */
export const SHOP_SIGN_IN_TTL_SECONDS = 60;

function clean(value: string | null | undefined, max: number): string {
  return (value ?? "").replaceAll(/\s+/g, " ").trim().slice(0, max);
}

export function buildShopSignInPush(
  row: ShopSignInRow | null,
): NoticePush | null {
  if (!row?.live) return null;
  const title = row.kind === "confirm" ? "Confirmar en el computador" : "Entrar en el computador";
  const body = [clean(row.computer, 60), clean(row.clock, 5)].filter(Boolean)
    .join(" · ");
  const route = `/settings/entrar/${row.id}`;
  return {
    title,
    body,
    route,
    // Uno por persona: el último reemplaza al que ya no espera.
    tag: "shop-sign-in-" + row.user_id,
    data: { kind: "shop_sign_in", sign_in_id: row.id, route, title, body },
  };
}

/** Lo que pasó con la cuenta de alguien, dicho a esa persona. */
export const SHOP_ACCOUNT_NOTICE_TYPES: readonly string[] = [
  "shop_computer_kept",
  "shop_phone_key_added",
];

const freshMs = 30 * 60_000;
const accountRoute = "/settings/profile";

export function buildShopAccountPush(
  notice: CashCountedNoticeRow,
  now: Date,
): NoticePush | null {
  const title = clean(notice.title, 120);
  const body = clean(notice.body, 240);
  const type = notice.type ?? "";
  const age = now.getTime() - Date.parse(notice.occurred_at ?? "");
  if (
    !SHOP_ACCOUNT_NOTICE_TYPES.includes(type) || !notice.tenant_id ||
    !notice.recipient_user_id || !title || notice.route !== accountRoute ||
    !Number.isFinite(age) || age <= -5 * 60_000 || age >= freshMs
  ) return null;
  return {
    title,
    body,
    route: accountRoute,
    tag: "shop-account-" + notice.id,
    data: {
      kind: type,
      notice_id: notice.id,
      route: accountRoute,
      title,
      body,
    },
  };
}
