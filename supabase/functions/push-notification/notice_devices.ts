import {
  type BrowserNotice,
  type PushIdentity,
  ringBrowser,
} from "./browser_push.ts";
import { keep, type Kept } from "./kept.ts";

/**
 * A quién le suena ahora lo dice la base (`notice_devices_v1`,
 * 20261226200000): quien no lleva la contabilidad recibe avisos sólo con el
 * taller abierto (dueño, 2026-12-26), y un aviso que lleva a una pantalla con
 * permiso, sólo quien puede abrirla.
 */
export interface NoticeDevice {
  user_id: string;
  /** `app`: un teléfono con la app, por Firebase. `browser`: Web Push. */
  kind: "app" | "browser";
  address: string;
  p256dh: string | null;
  auth: string | null;
  origin: string | null;
  device_type: string | null;
  device_name: string | null;
  device_key: string | null;
  updated_at: string;
  /** Cuándo cierra el taller, si la cuenta tiene horario. */
  rings_until: string | null;
  /** Qué versión tiene, si lo dice: desde la que trae botones en el aviso. */
  app_build?: number | null;
}

/**
 * Un teléfono que sabe abrir una tarea que le pasan: con la app desde que
 * escribe cómo se llama (20261222130000), o con la página del ERP, que dice su
 * nombre sólo si es de un teléfono (20261230200000).
 */
export function isPhone(
  device: Pick<NoticeDevice, "kind" | "device_type" | "device_name">,
): boolean {
  return device.device_name != null &&
    (device.kind === "browser" ||
      ["android", "ios"].includes(device.device_type ?? ""));
}

/** Lo que se usa del cliente de Supabase. */
interface Database {
  rpc(
    name: string,
    args?: Record<string, unknown>,
  ): PromiseLike<{ data: unknown; error: unknown }>;
}

/**
 * De qué es un aviso lo dice la pantalla que abre: con ella la base deja fuera
 * el teléfono donde alguien apagó los mensajes, o el correo (20261231510000).
 */
export const CHAT_ROUTE = "/chat";

export async function noticeDevices(
  supabase: Database,
  tenantId: string,
  userIds: string[],
  route: string | null = null,
): Promise<NoticeDevice[]> {
  const { data, error } = await supabase.rpc("notice_devices_v1", {
    p_tenant_id: tenantId,
    p_user_ids: userIds,
    p_route: route,
  });
  if (error) throw error;
  return (data ?? []) as NoticeDevice[];
}

/** Lo que espera un aviso a un navegador apagado. */
const browserSeconds = 4 * 60 * 60;

/**
 * La página que abre un aviso del navegador. Lleva `aviso=1`: Apple contesta
 * que lo aceptó, no que sonó, y tocarlo es la única prueba de que ahí suena. La
 * página se la saca al abrir (`takeNoticeMark`).
 */
export function noticePage(route: string, origin: string): string {
  const page = new URL(route, origin);
  page.search = `${page.search ? `${page.search}&` : "?"}aviso=1`;
  return page.href;
}

/**
 * Cuántos segundos vale un aviso: lo que pidió quien lo manda, y nunca más
 * allá del cierre para quien tiene horario. Un teléfono apagado que se prende
 * de noche ya no lo recibe. `null`: sin límite.
 */
export function noticeSeconds(
  device: Pick<NoticeDevice, "rings_until">,
  now: Date,
  wanted: number | null = null,
): number | null {
  if (device.rings_until == null) return wanted;
  const left = Math.max(
    0,
    Math.floor((Date.parse(device.rings_until) - now.getTime()) / 1000),
  );
  return wanted == null ? left : Math.min(left, wanted);
}

/** Lo que Firebase necesita para que un aviso venza a los [seconds]. */
export function expiresIn(seconds: number | null, now: Date) {
  return seconds == null ? { android: {}, apns: {} } : {
    android: { ttl: `${seconds}s` },
    apns: {
      "apns-expiration": String(Math.floor(now.getTime() / 1000) + seconds),
    },
  };
}

let ours: Kept<PushIdentity> | null = null;

/** El par con que firma el servidor. Nace una vez y no cambia: se lee una vez. */
export function pushIdentity(supabase: Database): Promise<PushIdentity> {
  ours ??= keep(async () => {
    const { data, error } = await supabase.rpc("web_push_identity_v1");
    if (error || !data) throw error ?? new Error("There is no identity yet");
    return { value: data as PushIdentity, until: Infinity };
  });
  return ours.get();
}

/**
 * Hace sonar los navegadores y cuenta los que lo recibieron. La base anota la
 * respuesta de cada uno y borra el que ya no existe. En [heard] queda de quién
 * es cada uno que lo recibió.
 */
export async function ringBrowsers(
  supabase: Database,
  devices: NoticeDevice[],
  notice: Omit<BrowserNotice, "navigate"> & {
    route: string;
    /** Lo que se le dice a cada persona, si no es lo mismo para todas. */
    toEach?: (userId: string) => Pick<BrowserNotice, "title" | "body">;
  },
  options: {
    urgency: "high" | "normal";
    ttlSeconds?: number | null;
    heard?: Set<string>;
  },
): Promise<number> {
  if (devices.length === 0) return 0;
  let identity: PushIdentity;
  try {
    identity = await pushIdentity(supabase);
  } catch (error) {
    console.error("Browser push identity missing", error);
    return 0;
  }
  const now = new Date();
  const rang = await Promise.all(devices.map(async (device) => {
    try {
      const { route, toEach, ...words } = notice;
      const status = await ringBrowser(
        identity,
        {
          address: device.address,
          p256dh: device.p256dh!,
          auth: device.auth!,
        },
        {
          ...words,
          ...toEach?.(device.user_id),
          navigate: noticePage(route, device.origin!),
        },
        {
          urgency: options.urgency,
          ttlSeconds: noticeSeconds(
            device,
            now,
            options.ttlSeconds ?? browserSeconds,
          )!,
        },
      );
      const { error: noteError } = await supabase.rpc("web_push_told_v1", {
        p_endpoint: device.address,
        p_status: status,
      });
      if (noteError) console.error("Browser push not noted", noteError);
      const accepted = status >= 200 && status < 300;
      if (accepted) options.heard?.add(device.user_id);
      return accepted;
    } catch (failure) {
      console.error("Browser push failed", failure);
      return false;
    }
  }));
  return rang.filter(Boolean).length;
}
