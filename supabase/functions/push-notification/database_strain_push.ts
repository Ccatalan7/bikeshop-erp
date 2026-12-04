/**
 * The phone alert for a database that is not keeping up (20261204020000).
 *
 * The owner, 2026-12-03, after a crawler choked the database for 96 minutes
 * and the first he heard of it was the provider's e-mail an hour and a half
 * in: «no podemos seguir con este tipo de problemas». The database watches
 * its own scheduled jobs (`database_strain_watch_v1`): when a third of them
 * start late or do not start for ten minutes, it leaves one notice per
 * administrator and asks for this push.
 *
 * The words are the notice's, so the phone and the bell never tell two
 * stories. Pure rules, tested in `database_strain_push_test.ts`; `index.ts`
 * reads the notice and sends it through the same delivery as a web order.
 */

export interface DatabaseStrainNoticeRow {
  id: string;
  tenant_id: string | null;
  type?: string | null;
  title?: string | null;
  body?: string | null;
  recipient_user_id?: string | null;
  created_at?: string | null;
}

export interface DatabaseStrainPush {
  title: string;
  body: string;
  route: string;
  tag: string;
  data: Record<string, string>;
}

export const DATABASE_STRAIN_NOTICE_TYPE = "database_strain";

/**
 * A notice older than this is not news: a restored backup reinserts old rows
 * with the triggers alive, and a request queued while the database was
 * choking may arrive long after it recovered.
 */
export const DATABASE_STRAIN_ALERT_FRESH_MS = 30 * 60 * 1000;

/** Who is told when nobody was named: whoever runs the business. */
export const DATABASE_STRAIN_ALERT_ROLES = ["admin"];

/** Whether [row] is a strain notice written just now. */
export function databaseStrainNoticeIsNews(
  row: DatabaseStrainNoticeRow,
  now: Date,
): boolean {
  if (row.type !== DATABASE_STRAIN_NOTICE_TYPE) return false;
  const at = Date.parse(row.created_at ?? "");
  if (!Number.isFinite(at)) return false;
  const age = now.getTime() - at;
  // A clock a little ahead of this one is still now.
  return age < DATABASE_STRAIN_ALERT_FRESH_MS && age > -5 * 60 * 1000;
}

function clean(value: unknown, max: number): string {
  if (typeof value !== "string") return "";
  return value.replaceAll(/[\r\n\t]+/g, " ").trim().slice(0, max);
}

/**
 * The alert of [row] with its own words; null without a title. It opens the
 * ERP where it was, and a later alert replaces this one on the phone: one
 * strained database is one alert, however long it lasts.
 */
export function buildDatabaseStrainPush(
  row: DatabaseStrainNoticeRow,
): DatabaseStrainPush | null {
  const title = clean(row.title, 120);
  if (!title) return null;
  const body = clean(row.body, 240);
  const route = "/";
  return {
    title,
    body,
    route,
    tag: "database-strain",
    data: {
      kind: "database_strain",
      notice_id: row.id,
      route,
      title,
      body,
    },
  };
}
