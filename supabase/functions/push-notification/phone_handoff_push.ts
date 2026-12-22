/**
 * «Seguir en el celular» (20261222130000): someone at the shop's computer
 * passed a task to a phone, usually their own. The person is walking to the
 * bike, so this rings at once, and only while it is still news.
 *
 * The row says what the task is; the customer's name tells two of them apart.
 * Pure rules, tested in `phone_handoff_push_test.ts`.
 */
import type { ProblemReportPush as NoticePush } from "./problem_report_push.ts";

export interface PhoneHandoffRow {
  id: string;
  tenant_id: string;
  to_user: string;
  kind: string;
  bike_id: string;
  job_bike_id: string | null;
  state: string;
  created_at: string;
  customer?: { name?: string | null } | null;
}

/** Later than this the person is no longer waiting for it. */
export const PHONE_HANDOFF_FRESH_MS = 5 * 60 * 1000;

export function buildPhoneHandoffPush(
  row: PhoneHandoffRow,
  now: Date,
): NoticePush | null {
  const age = now.getTime() - Date.parse(row.created_at);
  if (
    row.state !== "sent" ||
    !(age < PHONE_HANDOFF_FRESH_MS && age > -PHONE_HANDOFF_FRESH_MS)
  ) {
    return null;
  }
  const review = row.kind === "quick_review";
  const task = review ? "Diagnóstico rápido" : "Foto de la bici";
  const name = (row.customer?.name ?? "").replaceAll(/\s+/g, " ").trim().slice(
    0,
    60,
  );
  const title = name ? `${task} · ${name}` : task;
  const body = "Seguir en el celular";
  const route = `/taller/bicicletas/celular/${row.id}`;
  return {
    title,
    body,
    route,
    // By bike, not by send: sending it again replaces the one on the phone,
    // which would open a task that no longer waits.
    tag: `phone-handoff-${row.bike_id}`,
    data: { kind: "phone_handoff", handoff_id: row.id, route, title, body },
  };
}
