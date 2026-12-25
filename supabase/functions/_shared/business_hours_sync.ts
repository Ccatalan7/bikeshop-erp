// Una pasada del horario de atención: lee qué muestra Google Maps, Facebook,
// Instagram y WhatsApp y, si el ERP cambió, lo escribe donde se puede
// (20261225090000).
//
// - Google Maps: con la cuenta conectada lee y escribe la ficha; sin ella, lee
//   lo que ve cualquiera (Places).
// - Facebook: lee y escribe la página.
// - WhatsApp de los avisos: el horario va en la descripción del perfil, que se
//   lee y se escribe.
// - Página web: lee el horario del ERP, pero un texto puede tenerlo escrito a
//   mano; se leen las páginas publicadas, como las ve un cliente.
// - Instagram: el horario es un texto de la biografía y Meta no deja editarla
//   por programa; se lee y se deja el texto corregido para pegarlo.
// Si un lugar calza o no lo decide la base (business_hours_note_place).

import {
  facebookHours,
  hoursInWords,
  profileHours,
  profileSpecialHours,
  sameHours,
  type ShopDay,
  textWithHours,
  visibleLines,
  type Week,
  weekFromFacebook,
  weekFromPlaces,
  weekFromProfile,
  weekFromText,
} from "./business_hours.ts";
import {
  businessInformationApi,
  googleBusinessAccessToken,
  GoogleBusinessError,
  googleLocationName,
} from "./google_business_connection.ts";

type Json = Record<string, unknown>;
type Db = {
  rpc: (name: string, args?: Record<string, unknown>) => PromiseLike<
    { data: unknown; error: { message?: string } | null }
  >;
};
type Fetch = typeof fetch;

export type HoursTask = {
  tenant_id: string;
  publish: boolean;
  publish_due_at: string | null;
  publish_days: boolean;
  days_due_at: string | null;
  google_days: string[];
  week: Week;
  days: ShopDay[];
  today: string;
  site_url: string | null;
  google_place_id: string | null;
  google_places_api_key: string | null;
  google_location: string | null;
  whatsapp_number: string | null;
  channels: Record<string, { id: string; account: string }>;
};

type Seen = {
  outcome: "read" | "failed" | "unconnected";
  week?: Week | null;
  text?: string;
  suggested?: string | null;
  published?: boolean;
  error?: string;
  /** Las fechas que el ERP tiene escritas en Google Maps. */
  days?: string[];
};

class PlaceError extends Error {}

export async function runBusinessHoursSync(
  { db, tenantId, token, graphVersion, whatsappToken, request = fetch }: {
    db: Db;
    tenantId: string;
    token: string;
    graphVersion: string;
    whatsappToken: string;
    request?: Fetch;
  },
): Promise<{ status: number; body: Json }> {
  const { data, error } = await db.rpc("redeem_business_hours_sync", {
    p_tenant_id: tenantId,
    p_token: token,
  });
  if (error) return { status: 500, body: { ok: false, error: "redeem_failed" } };
  const task = data as HoursTask | null;
  if (!task?.week) return { status: 401, body: { ok: false, error: "ticket_not_valid" } };

  const places: Record<string, () => Promise<Seen>> = {
    // Recién publicado, el sitio todavía muestra el anterior: se mira en la
    // próxima pasada, una hora después.
    ...(task.publish ? {} : { website: () => website(task, request) }),
    google: () => googleMaps(db, task, request),
    facebook: () => facebook(db, task, graphVersion, request),
    instagram: () => instagram(db, task, graphVersion, request),
    whatsapp: () => whatsapp(task, whatsappToken, graphVersion, request),
  };
  const states: Json = {};
  const done: Json = { publish_due_at: task.publish_due_at, days_due_at: task.days_due_at };
  await Promise.all(
    Object.entries(places).map(async ([place, look]) => {
      let seen: Seen;
      try {
        seen = await look();
      } catch (failure) {
        seen = { outcome: "failed", error: failureCode(failure) };
      }
      const { days, ...note } = seen;
      if (days) done.google_days = days;
      const { data: state, error: noteError } = await db.rpc("business_hours_note_place", {
        p_tenant_id: task.tenant_id,
        p_place: place,
        p_seen: note,
      });
      states[place] = noteError ? "not_noted" : state;
      if (noteError || seen.outcome === "failed") {
        done.publish_due_at = null;
        if (place === "google") done.days_due_at = null;
      }
    }),
  );
  // Lo que no se pudo leer ni publicar sigue pendiente para la hora siguiente.
  await db.rpc("finish_business_hours_sync", {
    p_tenant_id: task.tenant_id,
    p_done: done,
  });
  return { status: 200, body: { ok: true, published: task.publish, places: states } };
}

function failureCode(failure: unknown): string {
  if (failure instanceof PlaceError || failure instanceof GoogleBusinessError) {
    return failure.message;
  }
  return (failure as Error)?.name === "TimeoutError" ? "timeout" : "unavailable";
}

// ── Página web ──────────────────────────────────────────────────────────────

async function website(task: HoursTask, request: Fetch): Promise<Seen> {
  if (!task.site_url || !URL.canParse(task.site_url)) return { outcome: "unconnected" };
  const site = new URL(task.site_url);
  const map = await readText(request, new URL("/sitemap.xml", site).toString());
  const pages = [...(map ?? "").matchAll(/<loc>\s*([^<\s]+)\s*<\/loc>/g)]
    .map(([, url]) => url)
    .filter((url) => URL.canParse(url) && new URL(url).host === site.host)
    // Los productos y sus categorías no hablan del horario.
    .filter((url) => !new URL(url).pathname.startsWith("/producto"))
    .slice(0, 40);
  if (pages.length === 0) throw new PlaceError("site_unavailable");

  const week: Week = {};
  let read = 0;
  for (let index = 0; index < pages.length; index += 6) {
    const batch = await Promise.all(
      pages.slice(index, index + 6).map(async (url) => ({
        url,
        html: await readText(request, url),
      })),
    );
    for (const { url, html } of batch) {
      if (html === null) continue;
      read += 1;
      for (const line of visibleLines(html)) {
        const said = weekFromText(line);
        if (!sameHours(said, task.week)) {
          return { outcome: "read", week: said, text: `${new URL(url).pathname} · ${line}` };
        }
        Object.assign(week, said);
      }
    }
  }
  if (read === 0) throw new PlaceError("site_unavailable");
  return { outcome: "read", week };
}

async function readText(request: Fetch, url: string): Promise<string | null> {
  try {
    const response = await request(url, { signal: AbortSignal.timeout(15_000) });
    const text = await response.text();
    return response.ok ? text : null;
  } catch (_) {
    return null;
  }
}

// ── Google Maps ─────────────────────────────────────────────────────────────

async function googleMaps(db: Db, task: HoursTask, request: Fetch): Promise<Seen> {
  const location = googleLocationName(task.google_location);
  let trouble: string | undefined;
  if (location) {
    try {
      const accessToken = await googleBusinessAccessToken(db, task.tenant_id, request);
      if (accessToken) return await googleListing(task, location, accessToken, request);
    } catch (failure) {
      // El permiso ya no sirve: se sigue leyendo lo público y la pantalla pide
      // conectar de nuevo. Otra falla se reintenta a la hora siguiente.
      if (!(failure instanceof GoogleBusinessError) || failure.message !== "google_reconnect") {
        throw failure;
      }
      trouble = failure.message;
    }
  }
  if (!task.google_place_id || !task.google_places_api_key) {
    return { outcome: "unconnected", error: trouble };
  }
  const query = new URLSearchParams({
    place_id: task.google_place_id,
    fields: "opening_hours",
    key: task.google_places_api_key,
  });
  const payload = await readJson(
    request,
    `https://maps.googleapis.com/maps/api/place/details/json?${query}`,
  );
  if (payload.status !== "OK") {
    throw new PlaceError(`places_${String(payload.status).toLowerCase()}`);
  }
  const hours = (payload.result as Json | undefined)?.opening_hours;
  const week = weekFromPlaces(hours);
  if (hours && !week) throw new PlaceError("places_unreadable");
  return { outcome: "read", week, error: trouble };
}

async function googleListing(
  task: HoursTask,
  location: string,
  accessToken: string,
  request: Fetch,
): Promise<Seen> {
  const headers = { Authorization: `Bearer ${accessToken}`, "Content-Type": "application/json" };
  const listing = await readJson(
    request,
    `${businessInformationApi}${location}?readMask=regularHours,specialHours`,
    { headers },
  );
  const week = weekFromProfile(listing.regularHours);
  if (listing.regularHours && !week && !task.publish) throw new PlaceError("google_unreadable");

  const change: Json = {};
  if (task.publish && (!week || !sameHours(task.week, week))) {
    change.regularHours = profileHours(task.week);
  }
  const special = profileSpecialHours(listing.specialHours, task.week, task.days, task.today, {
    ours: task.google_days,
    fillOnly: !task.publish_days,
  });
  if (special.next) change.specialHours = special.next;
  if (Object.keys(change).length === 0) return { outcome: "read", week, days: special.ours };

  const saved = await readJson(
    request,
    `${businessInformationApi}${location}?updateMask=${Object.keys(change).join(",")}`,
    { method: "PATCH", headers, body: JSON.stringify(change) },
  );
  return {
    outcome: "read",
    week: change.regularHours ? weekFromProfile(saved.regularHours) ?? task.week : week,
    published: Boolean(change.regularHours),
    days: special.ours,
  };
}

// ── Meta ────────────────────────────────────────────────────────────────────

async function metaToken(db: Db, channelId: string): Promise<string> {
  const { data, error } = await db.rpc("get_meta_channel_access_token", {
    p_channel_id: channelId,
  });
  const token = (data as Json | null)?.access_token;
  if (error || typeof token !== "string" || !token) throw new PlaceError("meta_token_unavailable");
  return token;
}

async function facebook(db: Db, task: HoursTask, version: string, request: Fetch): Promise<Seen> {
  const channel = task.channels.facebook_messenger;
  if (!channel) return { outcome: "unconnected" };
  const headers = { Authorization: `Bearer ${await metaToken(db, channel.id)}` };
  const page = `https://graph.facebook.com/${version}/${encodeURIComponent(channel.account)}`;
  const read = async () =>
    weekFromFacebook((await readJson(request, `${page}?fields=hours`, { headers })).hours);

  const week = await read();
  if (!task.publish || (week && sameHours(task.week, week))) return { outcome: "read", week };
  await readJson(request, page, {
    method: "POST",
    headers: { ...headers, "Content-Type": "application/json" },
    body: JSON.stringify({ hours: facebookHours(task.week) }),
  });
  return { outcome: "read", week: await read(), published: true };
}

async function instagram(db: Db, task: HoursTask, version: string, request: Fetch): Promise<Seen> {
  const channel = task.channels.instagram;
  if (!channel) return { outcome: "unconnected" };
  const profile = await readJson(
    request,
    `https://graph.facebook.com/${version}/${encodeURIComponent(channel.account)}?fields=biography`,
    { headers: { Authorization: `Bearer ${await metaToken(db, channel.id)}` } },
  );
  const text = String(profile.biography ?? "");
  return {
    outcome: "read",
    week: weekFromText(text),
    text,
    suggested: textWithHours(text, task.week),
  };
}

async function whatsapp(
  task: HoursTask,
  token: string,
  version: string,
  request: Fetch,
): Promise<Seen> {
  if (!task.whatsapp_number || !token) return { outcome: "unconnected" };
  const headers = { Authorization: `Bearer ${token}`, "Content-Type": "application/json" };
  const profile = `https://graph.facebook.com/${version}/${
    encodeURIComponent(task.whatsapp_number)
  }/whatsapp_business_profile`;
  const read = async () => {
    const { data } = await readJson(request, `${profile}?fields=description`, { headers });
    return String((Array.isArray(data) ? data[0] as Json : {})?.description ?? "");
  };
  const seen = (text: string): Seen => ({
    outcome: "read",
    week: weekFromText(text),
    text,
    suggested: textWithHours(text, task.week),
  });

  const text = await read();
  const next = Object.keys(weekFromText(text)).length === 0
    ? `${text}\n\nHorario de atención: ${hoursInWords(task.week)}`.trim()
    : textWithHours(text, task.week);
  // WhatsApp acepta 512 letras: una descripción llena se deja como está.
  if (!task.publish || !next || next.length > 512) return seen(text);
  await readJson(request, profile, {
    method: "POST",
    headers,
    body: JSON.stringify({ messaging_product: "whatsapp", description: next }),
  });
  return { ...seen(await read()), published: true };
}

async function readJson(request: Fetch, url: string, init: RequestInit = {}): Promise<Json> {
  const response = await request(url, { ...init, signal: AbortSignal.timeout(15_000) });
  const payload = await response.json().catch(() => ({})) as Json;
  if (!response.ok) {
    // Sólo el código: el mensaje de Google o Meta puede traer identificadores.
    const code = (payload.error as Json | undefined)?.code ?? response.status;
    throw new PlaceError(`http_${String(code).slice(0, 20)}`);
  }
  return payload;
}
