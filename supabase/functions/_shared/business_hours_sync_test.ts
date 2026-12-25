import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { facebookHours, profileHours, type Week } from "./business_hours.ts";
import { type HoursTask, runBusinessHoursSync } from "./business_hours_sync.ts";
import { completeGoogleBusinessConnection } from "./google_business_connection.ts";

const day = (opens: string, closes: string): [string, string][] => [[opens, closes]];
const shop: Week = {
  "1": day("10:30", "19:00"),
  "2": day("10:30", "19:00"),
  "3": day("10:30", "19:00"),
  "4": day("10:30", "19:00"),
  "5": day("10:30", "19:00"),
  "6": day("10:30", "15:30"),
  "7": [],
};
const old: Week = { ...shop, "6": day("10:30", "14:00") };

function task(changes: Partial<HoursTask> = {}): HoursTask {
  return {
    tenant_id: "taller",
    publish: false,
    publish_due_at: "2026-12-25T10:00:00Z",
    publish_days: Boolean(changes.publish),
    days_due_at: null,
    google_days: [],
    week: shop,
    days: [],
    today: "2026-12-25",
    site_url: "https://tienda.example",
    google_place_id: "place",
    google_places_api_key: "clave",
    google_location: "accounts/1/locations/2",
    whatsapp_number: "77",
    channels: {
      facebook_messenger: { id: "canal-fb", account: "10" },
      instagram: { id: "canal-ig", account: "20" },
    },
    ...changes,
  };
}

/** Un taller de mentira: guarda lo que cada lugar muestra y lo que se le escribe. */
function shopFront(
  start: {
    google?: Week;
    facebook?: Week;
    biography?: string;
    description?: string;
    slide?: string;
  },
) {
  const shown = {
    google: start.google ?? shop,
    facebook: start.facebook ?? shop,
    biography: start.biography ?? "Taller en Viña",
    description: start.description ?? "Avisos del taller",
  };
  const wrote: string[] = [];
  const visited: string[] = [];
  const front = { shown, wrote, visited, asked: "" };
  const request = ((input: string | URL | Request, init: RequestInit = {}) => {
    const url = String(input);
    const method = init.method ?? "GET";
    if (method !== "GET" && !url.includes("oauth2")) wrote.push(new URL(url).host);
    const answer = (body: unknown, status = 200) =>
      Promise.resolve(new Response(JSON.stringify(body), { status }));
    if (url.includes("oauth2.googleapis.com")) return answer({ access_token: "a" });
    if (url.startsWith("https://tienda.example/")) {
      visited.push(new URL(url).pathname);
      const pages = ["/", "/contacto", "/productos", "/producto/cadena"];
      const body = url.endsWith("/sitemap.xml")
        ? pages.map((page) => `<url><loc>https://tienda.example${page}</loc></url>`).join("") +
          "<url><loc>https://otro.example/</loc></url>"
        : url.endsWith("/contacto")
        ? "<li><span>Lunes a Viernes</span><span>10:30 - 19:00</span></li>"
        : `<p>Álvarez 32</p><p>${start.slide ?? "Sábado de 10:30 a 15:30."}</p>`;
      return Promise.resolve(new Response(body));
    }
    if (url.includes("mybusinessbusinessinformation")) {
      if (method === "PATCH") {
        front.asked = new URL(url).searchParams.get("updateMask") ?? "";
        if (front.asked.includes("regularHours")) shown.google = shop;
      }
      return answer({ regularHours: profileHours(shown.google) });
    }
    if (url.includes("maps.googleapis.com")) {
      const periods = profileHours(shown.google).periods.map((period, index) => ({
        open: { day: index + 1, time: clock(period.openTime) },
        close: { day: index + 1, time: clock(period.closeTime) },
      }));
      return answer({ status: "OK", result: { opening_hours: { periods } } });
    }
    if (url.includes("whatsapp_business_profile")) {
      if (method === "POST") shown.description = JSON.parse(String(init.body)).description;
      return answer({ data: [{ description: shown.description }] });
    }
    // La página y la cuenta de Instagram piden la llave de su canal, sin envoltorio.
    if (new Headers(init.headers).get("Authorization") !== "Bearer llave-meta") {
      return answer({ error: { code: 190 } }, 400);
    }
    if (url.includes("/20?")) return answer({ biography: shown.biography });
    if (method === "POST") shown.facebook = shop;
    return answer({ hours: facebookHours(shown.facebook) });
  }) as typeof fetch;
  return Object.assign(front, { request });
}

function clock({ hours, minutes }: { hours: number; minutes: number }) {
  return `${String(hours).padStart(2, "0")}${String(minutes).padStart(2, "0")}`;
}

function database(given: HoursTask | null, googleKey: string | null = null) {
  const notes: Record<string, Record<string, unknown>> = {};
  let finished: unknown = "nunca";
  return {
    notes,
    finished: () => finished,
    rpc: (name: string, args: Record<string, unknown> = {}) => {
      let data: unknown = null;
      if (name === "redeem_business_hours_sync") data = given;
      if (name === "get_meta_channel_access_token") data = { access_token: "llave-meta" };
      if (name === "get_google_business_refresh_token") data = googleKey;
      if (name === "business_hours_note_place") {
        notes[String(args.p_place)] = args.p_seen as Record<string, unknown>;
      }
      if (name === "finish_business_hours_sync") finished = args.p_done;
      return Promise.resolve({ data, error: null });
    },
  };
}

const run = (db: ReturnType<typeof database>, request: typeof fetch) =>
  runBusinessHoursSync({
    db,
    tenantId: "taller",
    token: "boleto",
    graphVersion: "v25.0",
    whatsappToken: "llave",
    request,
  });

Deno.test("sin boleto no se mira nada", async () => {
  const front = shopFront({});
  assertEquals((await run(database(null), front.request)).status, 401);
  assertEquals(front.wrote, []);
});

Deno.test("una revisión lee todos los lugares y no escribe en ninguno", async () => {
  const front = shopFront({
    facebook: old,
    biography: "L a V 10 a 18",
    description: "Sábado 10:30 a 14:00",
  });
  const db = database(task());
  assertEquals((await run(db, front.request)).status, 200);
  assertEquals(front.wrote, []);
  assertEquals(db.notes.google.week, shop);
  assertEquals(db.notes.facebook.week, old);
  assertEquals(db.notes.instagram.suggested, "L a V 10:30 a 19");
  assertEquals(db.notes.whatsapp.week, { "6": [["10:30", "14:00"]] });
  assertEquals(db.finished(), { publish_due_at: "2026-12-25T10:00:00Z", days_due_at: null });
});

Deno.test("la página web: un texto escrito a mano con otra hora se encuentra", async () => {
  const front = shopFront({ slide: "Sábado de 10:30 a 14:00." });
  const db = database(task());
  await run(db, front.request);
  assertEquals(db.notes.website, {
    outcome: "read",
    week: { "6": [["10:30", "14:00"]] },
    text: "/ · Sábado de 10:30 a 14:00.",
  });
  assertEquals(front.visited.sort(), ["/", "/contacto", "/sitemap.xml"]);

  const right = database(task());
  await run(right, shopFront({}).request);
  assertEquals((right.notes.website.week as Week)["6"], [["10:30", "15:30"]]);
  assertEquals((right.notes.website.week as Week)["1"], [["10:30", "19:00"]]);
});

Deno.test("recién publicado, la página web se mira en la pasada siguiente", async () => {
  const front = shopFront({ slide: "Sábado de 10:30 a 14:00." });
  const db = database(task({ publish: true }));
  await run(db, front.request);
  assertEquals(db.notes.website, undefined);
  assertEquals(front.visited, []);
});

Deno.test("un día cerrado se publica sin tocar la semana que cambió otra persona", async () => {
  const front = shopFront({ google: old, facebook: old });
  const db = database(
    task({
      publish_days: true,
      days_due_at: "2026-12-25T11:00:00Z",
      days: [{ day: "2027-01-01", closed: true }],
    }),
    "llave-google",
  );
  await run(db, front.request);
  assertEquals(front.wrote, ["mybusinessbusinessinformation.googleapis.com"]);
  assertEquals(front.asked, "specialHours");
  assertEquals(db.finished(), {
    publish_due_at: "2026-12-25T10:00:00Z",
    days_due_at: "2026-12-25T11:00:00Z",
    google_days: ["2027-01-01"],
  });
});

Deno.test("un cambio del ERP se escribe donde se puede", async () => {
  const front = shopFront({
    google: old,
    facebook: old,
    biography: "Sábado 10:30 a 14:00",
    description: "Avisos",
  });
  const db = database(task({ publish: true }), "llave-google");
  await run(db, front.request);
  assertEquals(front.wrote.sort(), [
    "graph.facebook.com",
    "graph.facebook.com",
    "mybusinessbusinessinformation.googleapis.com",
  ]);
  assertEquals(db.notes.google, { outcome: "read", week: shop, published: true });
  assertEquals(db.notes.facebook, { outcome: "read", week: shop, published: true });
  assertEquals(
    front.shown.description,
    "Avisos\n\nHorario de atención: Lunes a viernes de 10:30 a 19:00, Sábado de 10:30 a 15:30",
  );
  assertEquals(db.notes.instagram.published, undefined);
  assertEquals(db.notes.instagram.suggested, "Sábado 10:30 a 15:30");
});

Deno.test("lo que ya calza no se vuelve a escribir", async () => {
  const front = shopFront({
    description: "Lunes a viernes de 10:30 a 19:00, Sábado de 10:30 a 15:30",
  });
  await run(database(task({ publish: true }), "llave-google"), front.request);
  assertEquals(front.wrote, []);
});

Deno.test("si un lugar falla, los demás siguen y lo pendiente queda", async () => {
  const front = shopFront({ facebook: old });
  const db = database(task({ publish: true }), "llave-google");
  const request =
    ((input: string | URL | Request, init?: RequestInit) =>
      String(input).includes("mybusiness")
        ? Promise.resolve(
          new Response('{"error":{"code":500,"message":"cuenta 1"}}', { status: 500 }),
        )
        : front.request(input, init)) as typeof fetch;
  await run(db, request);
  assertEquals(db.notes.google, { outcome: "failed", error: "http_500" });
  assertEquals(db.notes.facebook.published, true);
  assertEquals(db.finished(), { publish_due_at: null, days_due_at: null });
});

Deno.test("si Google quitó el permiso, se lee lo público y se pide conectar", async () => {
  const front = shopFront({ google: old });
  const db = database(task({ publish: true }), "llave-vencida");
  const request =
    ((input: string | URL | Request, init?: RequestInit) =>
      String(input).includes("oauth2")
        ? Promise.resolve(new Response('{"error":"invalid_grant"}', { status: 400 }))
        : front.request(input, init)) as typeof fetch;
  await run(db, request);
  assertEquals(db.notes.google, { outcome: "read", week: old, error: "google_reconnect" });
});

Deno.test("la vuelta de Google: permiso vencido, sin permiso, otra cuenta y conectada", async () => {
  const stored: unknown[] = [];
  const db = (pending: unknown) => ({
    rpc: (name: string, args: Record<string, unknown> = {}) => {
      if (name === "store_google_business_connection") stored.push(args);
      return Promise.resolve({
        data: name === "redeem_google_business_state" ? pending : null,
        error: null,
      });
    },
  });
  const pending = {
    tenant_id: "taller",
    actor: "persona",
    google_location: "accounts/1/locations/2",
  };
  const google = (scope: string, listing: number) =>
    ((input: string | URL | Request) => {
      const url = String(input);
      if (url.includes("oauth2")) {
        return Promise.resolve(
          new Response(JSON.stringify({ access_token: "a", refresh_token: "r", scope })),
        );
      }
      if (url.includes("userinfo")) {
        return Promise.resolve(
          new Response('{"email":"taller@example.invalid"}'),
        );
      }
      return Promise.resolve(new Response("{}", { status: listing }));
    }) as typeof fetch;
  const back = new URL("https://example.invalid/functions/v1/gmail-oauth?state=gbp_1&code=2");
  const manage = "openid https://www.googleapis.com/auth/business.manage";

  assertEquals(
    (await completeGoogleBusinessConnection(back, db(null), google(manage, 200))).status,
    400,
  );
  assertEquals(
    (await completeGoogleBusinessConnection(back, db(pending), google("openid", 200))).status,
    400,
  );
  assertEquals(
    (await completeGoogleBusinessConnection(back, db(pending), google(manage, 403))).status,
    400,
  );
  assertEquals(stored, []);
  assertEquals(
    (await completeGoogleBusinessConnection(back, db(pending), google(manage, 200))).status,
    200,
  );
  assertEquals(stored, [{
    p_tenant_id: "taller",
    p_actor: "persona",
    p_refresh_token: "r",
    p_account_email: "taller@example.invalid",
    p_location_name: "locations/2",
  }]);
});
