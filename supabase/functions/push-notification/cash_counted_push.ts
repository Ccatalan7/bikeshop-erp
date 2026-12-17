/**
 * The phone alert when the shop counts its cash (20261218008000).
 *
 * The owner lives in another country and asked by chat, 32 times in eight
 * months, how much cash there was. When someone closes the day and counts, the
 * database leaves one ERP notice for that person (`record_cash_count_v1`) and
 * asks for this push. Counting again within two hours corrects the same
 * notice, so `occurred_at` (when it was counted) says whether it is news, not
 * when the row was born.
 *
 * The words are the notice's, so the phone and the bell never tell two
 * stories. Pure rules, tested in `cash_counted_push_test.ts`.
 */
import type {
  ProblemReportNoticeRow,
  ProblemReportPush as NoticePush,
} from "./problem_report_push.ts";

export type CashCountedNoticeRow = ProblemReportNoticeRow & {
  occurred_at?: string | null;
};

export const CASH_COUNTED_NOTICE_TYPE = "cash_counted";

/** Older than this is not news: a restored backup or a late queued request. */
export const CASH_COUNTED_ALERT_FRESH_MS = 30 * 60 * 1000;

const CASH_ROUTE = "/accounting/cash";

/** Whether [row] is a fresh count for one person. */
export function cashCountedNoticeIsNews(row: CashCountedNoticeRow, now: Date): boolean {
  if (row.type !== CASH_COUNTED_NOTICE_TYPE) return false;
  if (!row.recipient_user_id) return false;
  const at = Date.parse(row.occurred_at ?? row.created_at ?? "");
  if (!Number.isFinite(at)) return false;
  const age = now.getTime() - at;
  return age < CASH_COUNTED_ALERT_FRESH_MS && age > -5 * 60 * 1000;
}

function clean(value: unknown, max: number): string {
  if (typeof value !== "string") return "";
  return value.replaceAll(/[\r\n\t]+/g, " ").trim().slice(0, max);
}

/**
 * The alert of [row] with its own words; null without a title. The newest
 * count replaces the one before it on the phone: only how much there is now
 * matters.
 */
export function buildCashCountedPush(row: CashCountedNoticeRow): NoticePush | null {
  const title = clean(row.title, 120);
  if (!title) return null;
  const body = clean(row.body, 240);
  return {
    title,
    body,
    route: CASH_ROUTE,
    tag: "cash-counted",
    data: {
      kind: CASH_COUNTED_NOTICE_TYPE,
      notice_id: row.id,
      route: CASH_ROUTE,
      title,
      body,
    },
  };
}
