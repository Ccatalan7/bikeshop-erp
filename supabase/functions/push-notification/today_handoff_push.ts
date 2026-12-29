/**
 * Suena una vez por traspaso, cuando la persona empieza (20261231082000): al
 * marcar la entrada, o a los dos minutos si ya estaba en el taller.
 *
 * Las palabras son las del aviso, así el teléfono y la campana dicen lo mismo.
 * Le llega sólo a quien recibe y tocarlo abre «Hoy», donde lo suyo va primero.
 * Uno de hace rato no suena: sigue en la campana y en «Para ti».
 */
import type { CashCountedNoticeRow } from "./cash_counted_push.ts";
import type { ProblemReportPush as NoticePush } from "./problem_report_push.ts";

export const TODAY_HANDOFF_NOTICE_TYPE = "today_handoff";

/** La misma de la app (`todayRoute` en notification_deep_link.dart). */
export const TODAY_ROUTE = "/dashboard?abrir=hoy";

const freshMs = 30 * 60_000;

function clean(value: string | null | undefined, max: number): string {
  return (value ?? "").replaceAll(/[\r\n\t]+/g, " ").trim().slice(0, max);
}

export function buildTodayHandoffPush(
  notice: CashCountedNoticeRow,
  now: Date,
): NoticePush | null {
  const title = clean(notice.title, 120);
  const body = clean(notice.body, 240);
  const age = now.getTime() - Date.parse(notice.occurred_at ?? "");
  if (
    notice.type !== TODAY_HANDOFF_NOTICE_TYPE || !notice.tenant_id ||
    !notice.recipient_user_id || !title || notice.route !== TODAY_ROUTE ||
    !Number.isFinite(age) || age <= -5 * 60_000 || age >= freshMs
  ) return null;
  return {
    title,
    body,
    route: TODAY_ROUTE,
    // Un traspaso no reemplaza al anterior: son cosas distintas.
    tag: "today-handoff-" + notice.id,
    data: {
      kind: TODAY_HANDOFF_NOTICE_TYPE,
      notice_id: notice.id,
      route: TODAY_ROUTE,
      title,
      body,
    },
  };
}
