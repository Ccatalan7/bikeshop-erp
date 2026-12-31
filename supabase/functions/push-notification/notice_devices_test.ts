import { assertEquals } from "jsr:@std/assert@1";
import {
  expiresIn,
  isPhone,
  type NoticeDevice,
  noticePage,
  noticeSeconds,
  ringBrowsers,
} from "./notice_devices.ts";
import { newPushIdentity, toBase64Url } from "./browser_push.ts";

const now = new Date("2026-12-26T18:00:00Z");
const until = (minutes: number) =>
  new Date(now.getTime() + minutes * 60_000).toISOString();

Deno.test("un aviso no pasa del cierre para quien tiene horario", () => {
  assertEquals(noticeSeconds({ rings_until: null }, now), null);
  assertEquals(noticeSeconds({ rings_until: null }, now, 90), 90);
  assertEquals(noticeSeconds({ rings_until: until(30) }, now), 1800);
  assertEquals(noticeSeconds({ rings_until: until(30) }, now, 90), 90);
  assertEquals(noticeSeconds({ rings_until: until(1) }, now, 90), 60);
  assertEquals(noticeSeconds({ rings_until: until(-5) }, now), 0);
});

Deno.test("a Firebase se le dice sólo si hay un límite", () => {
  assertEquals(expiresIn(null, now), { android: {}, apns: {} });
  assertEquals(expiresIn(60, now), {
    android: { ttl: "60s" },
    apns: { "apns-expiration": String(now.getTime() / 1000 + 60) },
  });
});

Deno.test("la página que abre dice que la abrió un aviso, sin tocar lo demás", () => {
  const page = (route: string) => noticePage(route, "https://erp.example");
  assertEquals(
    page("/chat?conversation=7&counterparty=internal"),
    "https://erp.example/chat?conversation=7&counterparty=internal&aviso=1",
  );
  assertEquals(
    page("/mail?messageId=a%40b"),
    "https://erp.example/mail?messageId=a%40b&aviso=1",
  );
  assertEquals(page("/"), "https://erp.example/?aviso=1");
});

Deno.test("cada navegador se anota con su respuesta, y uno que falla no calla a otro", async () => {
  const identity = await newPushIdentity();
  // Los navegadores contestan a la vez: el orden en que se anotan no importa.
  const told: { p_endpoint: string; p_status: number }[] = [];
  let identities = 0;
  const supabase = {
    rpc: (name: string, args?: unknown) => {
      if (name === "web_push_identity_v1") identities++;
      if (name === "web_push_told_v1") told.push(args as typeof told[number]);
      return Promise.resolve({
        data: name === "web_push_identity_v1" ? identity : null,
        error: null,
      });
    },
  };
  const theirs = await newPushIdentity();
  const device = (n: number): NoticeDevice => ({
    user_id: `u${n}`,
    kind: "browser",
    address: `https://web.push.apple.com/${n}`,
    p256dh: theirs.publicKey,
    auth: toBase64Url(new Uint8Array(16)),
    origin: "https://erp.example",
    device_type: "web",
    device_name: null,
    device_key: null,
    updated_at: now.toISOString(),
    rings_until: null,
  });
  const heard = new Set<string>();
  const original = globalThis.fetch;
  globalThis.fetch = (input) => {
    const address = String(input);
    if (address.endsWith("/1")) return Promise.reject(new Error("sin red"));
    return Promise.resolve(
      new Response(null, { status: address.endsWith("/2") ? 410 : 201 }),
    );
  };
  try {
    assertEquals(
      await ringBrowsers(
        supabase,
        [device(1), device(2), device(3)],
        { title: "Persona", body: "Hola", route: "/chat", tag: "1" },
        { urgency: "high", heard },
      ),
      1,
    );
    assertEquals([...heard], ["u3"], "de quién es el que lo recibió");
    assertEquals(
      told.sort((a, b) => a.p_endpoint.localeCompare(b.p_endpoint)),
      [
        { p_endpoint: "https://web.push.apple.com/2", p_status: 410 },
        { p_endpoint: "https://web.push.apple.com/3", p_status: 201 },
      ],
    );
    // La firma es siempre la misma: el segundo aviso no la vuelve a leer.
    await ringBrowsers(
      supabase,
      [device(3)],
      { title: "Persona", body: "Otra vez", route: "/chat", tag: "1" },
      { urgency: "high" },
    );
    assertEquals([identities, told.length], [1, 3]);
  } finally {
    globalThis.fetch = original;
  }
});

Deno.test("un teléfono es el que dice cómo se llama, con la app o con la página", () => {
  const app = (device_type: string | null, device_name: string | null) =>
    isPhone({ kind: "app", device_type, device_name });
  assertEquals(app("android", "Galaxy S23 Ultra"), true);
  assertEquals(app("ios", "iPhone"), true);
  // La versión que todavía no dice su nombre no sabe abrir una tarea.
  assertEquals(app("android", null), false);
  assertEquals(app("macos", "Mac del mesón"), false);
  const page = (device_name: string | null) =>
    isPhone({ kind: "browser", device_type: "web", device_name });
  assertEquals([page("iPhone"), page(null)], [true, false]);
});
