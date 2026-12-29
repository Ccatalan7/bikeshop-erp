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
  /** The phone it goes to, when the computer is linked to one (20261222200000). */
  link?: {
    phone_key: string | null;
    opens: boolean;
    ended_at: string | null;
    /** Linked from the phone's browser, without the app (20261230200000). */
    in_browser?: boolean;
  } | null;
}

/** A push for one phone. */
export interface PhoneHandoffPush extends NoticePush {
  /**
   * Only that installation of the app. Null rings every phone of the person: an
   * iPhone keeps Safari, where a code opens, apart from the Home Screen page,
   * where notices arrive, so a browser link is of the person and not the device.
   */
  deviceKey: string | null;
  /**
   * That phone agreed to open it by itself: Android gets data only, and the app
   * shows the notification and opens the task (PhoneHandoffReceiver.kt).
   */
  opens: boolean;
}

/** Later than this the person is no longer waiting for it. */
export const PHONE_HANDOFF_FRESH_MS = 5 * 60 * 1000;

/**
 * Google drops it if the phone was off or without signal all this time. Without
 * it a message waits four weeks, and a linked phone would open an old task by
 * itself at any hour.
 */
export const PHONE_HANDOFF_TTL_SECONDS = 10 * 60;

export function buildPhoneHandoffPush(
  row: PhoneHandoffRow,
  now: Date,
): PhoneHandoffPush | null {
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
  // By bike, not by send: sending it again replaces the one on the phone,
  // which would open a task that no longer waits.
  const tag = `phone-handoff-${row.bike_id}`;
  const link = row.link?.ended_at ? null : row.link;
  const opens = link?.opens === true;
  return {
    title,
    body,
    route,
    tag,
    deviceKey: link?.in_browser ? null : link?.phone_key ?? null,
    opens,
    data: {
      kind: "phone_handoff",
      handoff_id: row.id,
      route,
      title,
      body,
      ...(opens ? { opens: "1", tag } : {}),
    },
  };
}
