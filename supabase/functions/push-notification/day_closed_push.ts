import type { ProblemReportPush } from "./problem_report_push.ts";
import type { CashCountedNoticeRow } from "./cash_counted_push.ts";

export const DAY_CLOSED_NOTICE_TYPE = "day_closed";

// The SQL worker owns the words and the recipient. A restored or stale notice
// remains in the bell. Never pass customer details from the snapshot to FCM.
export function buildDayClosedPush(
  notice: CashCountedNoticeRow,
  now: Date,
): ProblemReportPush | null {
  const day = notice.data?.day;
  const title = notice.title?.trim();
  const body = notice.body?.trim();
  const age = now.getTime() - Date.parse(notice.occurred_at ?? "");
  if (
    notice.type !== DAY_CLOSED_NOTICE_TYPE || !notice.tenant_id ||
    !notice.recipient_user_id || !title || !body ||
    typeof day !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(day) ||
    !Number.isFinite(age) || age <= -5 * 60_000 || age >= 30 * 60_000
  ) return null;

  const route = "/accounting/cash/day-close?day=" + day;
  if (notice.route !== route) return null;
  return {
    title,
    body,
    route,
    tag: "day-closed-" + notice.id,
    data: {
      kind: DAY_CLOSED_NOTICE_TYPE,
      notice_id: notice.id,
      scope: `${notice.recipient_user_id}:${notice.tenant_id}`,
      day,
      route,
      title,
      body,
    },
  };
}
