/**
 * The phone alert when Claude stops for money (20261205060000).
 *
 * The credit of the owner's Claude plan ran out, or the ERP reached the
 * monthly cap of its Console workspace: the assistant, the chat reviews and
 * the ERP's AI tasks stop answering until the credit or the month comes back,
 * and nothing retrying fixes it. The database leaves one ERP notice a day per
 * reason for the shop owner (`private.claude_stop_notify`) and asks for this
 * push, so the person who can buy credits or raise the cap hears it even
 * while asleep — the shop works in another time zone.
 *
 * The words are the notice's, so the phone and the bell never tell two
 * stories; the tap opens «Claude en los chats», which shows the month's spend
 * against the cap. Pure rules, tested in `claude_stopped_push_test.ts`.
 */
import type {
  ProblemReportNoticeRow as NoticeRow,
  ProblemReportPush as NoticePush,
} from "./problem_report_push.ts";

export const CLAUDE_STOPPED_NOTICE_TYPE = "claude_stopped";

/** Older than this is not news: a restored backup or a late queued request. */
export const CLAUDE_STOPPED_ALERT_FRESH_MS = 30 * 60 * 1000;

const CLAUDE_ROUTE = "/taller/claude";

/** Whether [row] is a fresh «Claude stopped» notice for one person. */
export function claudeStoppedNoticeIsNews(row: NoticeRow, now: Date): boolean {
  if (row.type !== CLAUDE_STOPPED_NOTICE_TYPE) return false;
  if (!row.recipient_user_id) return false;
  const at = Date.parse(row.created_at ?? "");
  if (!Number.isFinite(at)) return false;
  const age = now.getTime() - at;
  return age < CLAUDE_STOPPED_ALERT_FRESH_MS && age > -5 * 60 * 1000;
}

function clean(value: unknown, max: number): string {
  if (typeof value !== "string") return "";
  return value.replaceAll(/[\r\n\t]+/g, " ").trim().slice(0, max);
}

/**
 * The alert of [row] with its own words; null without a title. A later alert
 * for the same reason replaces this one on the phone.
 */
export function buildClaudeStoppedPush(row: NoticeRow): NoticePush | null {
  const title = clean(row.title, 120);
  if (!title) return null;
  const body = clean(row.body, 240);
  const stop = row.data?.stop === "spend_limit_reached" ? "spend_limit_reached" : "credit_exhausted";
  return {
    title,
    body,
    route: CLAUDE_ROUTE,
    tag: `claude-stopped-${stop}`,
    data: {
      kind: CLAUDE_STOPPED_NOTICE_TYPE,
      notice_id: row.id,
      stop,
      route: CLAUDE_ROUTE,
      title,
      body,
    },
  };
}
