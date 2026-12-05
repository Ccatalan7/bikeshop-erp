/**
 * The phone alert when a problem report closes (20261205003000).
 *
 * The owner, 2026-12-04: his coworker reports a problem to the ERP assistant,
 * a Claude Code session on the shop's Mac fixes it and answers in the ERP —
 * often while the owner sleeps. When the report closes (fixed, answered,
 * waiting for the owner, or failed) the database leaves one ERP notice for
 * the reporter and one for the owner and asks for this push.
 *
 * The words are the notice's, so the phone and the bell never tell two
 * stories, and the tap opens the report (`/reportes/<id>`). Pure rules,
 * tested in `problem_report_push_test.ts`.
 */

export interface ProblemReportNoticeRow {
  id: string;
  tenant_id: string | null;
  type?: string | null;
  title?: string | null;
  body?: string | null;
  route?: string | null;
  recipient_user_id?: string | null;
  data?: Record<string, unknown> | null;
  created_at?: string | null;
}

export interface ProblemReportPush {
  title: string;
  body: string;
  route: string;
  tag: string;
  data: Record<string, string>;
}

/** The notices this push may ring for: a report that closed. */
export const PROBLEM_REPORT_NOTICE_TYPES: readonly string[] = [
  "problem_report_resolved",
  "problem_report_answered",
  "problem_report_needs_owner",
  "problem_report_failed",
];

/**
 * A notice older than this is not news: a restored backup reinserts old rows
 * with the triggers alive, and a queued request may arrive late.
 */
export const PROBLEM_REPORT_ALERT_FRESH_MS = 30 * 60 * 1000;

/** Whether [row] is a report notice for one person, written just now. */
export function problemReportNoticeIsNews(
  row: ProblemReportNoticeRow,
  now: Date,
): boolean {
  if (!PROBLEM_REPORT_NOTICE_TYPES.includes(row.type ?? "")) return false;
  if (!row.recipient_user_id) return false;
  const at = Date.parse(row.created_at ?? "");
  if (!Number.isFinite(at)) return false;
  const age = now.getTime() - at;
  return age < PROBLEM_REPORT_ALERT_FRESH_MS && age > -5 * 60 * 1000;
}

function clean(value: unknown, max: number): string {
  if (typeof value !== "string") return "";
  return value.replaceAll(/[\r\n\t]+/g, " ").trim().slice(0, max);
}

const REPORT_ROUTE = /^\/reportes\/[0-9a-f-]{36}$/;

/**
 * The alert of [row] with its own words; null without a title or with a
 * route that is not a report. A later alert of the same report replaces this
 * one on the phone.
 */
export function buildProblemReportPush(
  row: ProblemReportNoticeRow,
): ProblemReportPush | null {
  const title = clean(row.title, 120);
  const route = clean(row.route, 80);
  if (!title || !REPORT_ROUTE.test(route)) return null;
  const body = clean(row.body, 240);
  const reportId = route.slice("/reportes/".length);
  return {
    title,
    body,
    route,
    tag: `problem-report-${reportId}`,
    data: {
      kind: row.type ?? "problem_report",
      notice_id: row.id,
      report_id: reportId,
      route,
      title,
      body,
    },
  };
}
