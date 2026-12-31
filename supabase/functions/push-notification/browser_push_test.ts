import { assertEquals, assertMatch } from "jsr:@std/assert@1";
import {
  browserNoticeJson,
  encryptForBrowser,
  fromBase64Url,
  keptAuthorization,
  newPushIdentity,
  pushAuthorization,
  ringBrowser,
  toBase64Url,
} from "./browser_push.ts";

// El ejemplo de la RFC 8291 (Apéndice A), tal como está publicado: el punto del
// navegador y sus 16 bytes, el punto y el número del servidor, la sal, y el
// cuerpo cifrado.
const [theirPoint, theirBytes, myPoint, myNumber, salt, sealed] = `
BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4
BTBZMqHH6r4Tts7J_aSIgg
BP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A8
yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw
DGv6ra1nlYgDCS1FRnbzlw
DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPTpK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN
`.trim().split("\n");

const device = {
  address: "https://web.push.apple.com/abc",
  p256dh: theirPoint,
  auth: theirBytes,
};

Deno.test("cifra igual que el ejemplo de la RFC 8291", async () => {
  const body = await encryptForBrowser(
    device,
    new TextEncoder().encode("When I grow up, I want to be a watermelon"),
    { publicKey: myPoint, privateKey: myNumber },
    fromBase64Url(salt),
  );
  assertEquals(toBase64Url(body), sealed);
});

Deno.test("la firma se comprueba con la mitad pública y nombra el servicio", async () => {
  const identity = await newPushIdentity();
  assertMatch(identity.publicKey, /^B[A-Za-z0-9_-]{86}$/);
  const now = new Date("2026-12-26T18:00:00Z");
  const header = await pushAuthorization(identity, device.address, now);
  const [, token, key] = header.match(/^vapid t=([^,]+), k=(.+)$/)!;
  assertEquals(key, identity.publicKey);
  const [head, claims, signature] = token.split(".");
  const read = (part: string) =>
    JSON.parse(new TextDecoder().decode(fromBase64Url(part)));
  assertEquals(read(head), { typ: "JWT", alg: "ES256" });
  assertEquals(read(claims), {
    aud: "https://web.push.apple.com",
    exp: now.getTime() / 1000 + 43200,
    sub: "https://vinabike.cl",
  });
  assertEquals(
    await crypto.subtle.verify(
      { name: "ECDSA", hash: "SHA-256" },
      await crypto.subtle.importKey(
        "raw",
        fromBase64Url(key),
        { name: "ECDSA", namedCurve: "P-256" },
        false,
        ["verify"],
      ),
      fromBase64Url(signature),
      new TextEncoder().encode(`${head}.${claims}`),
    ),
    true,
  );
});

Deno.test("la firma se usa una hora, y cada servicio tiene la suya", async () => {
  const identity = await newPushIdentity();
  const at = (minutes: number, address = device.address) =>
    keptAuthorization(
      identity,
      address,
      new Date(Date.parse("2026-12-26T18:00:00Z") + minutes * 60_000),
    );
  const first = await at(0);
  assertEquals(await at(59, "https://web.push.apple.com/otro"), first);
  assertEquals(await at(5, "https://fcm.googleapis.com/x") === first, false);
  assertEquals(await at(61) === first, false);
});

Deno.test("el mensaje lo entiende un iPhone sin ayuda de la página", () => {
  assertEquals(
    JSON.parse(browserNoticeJson({
      title: "Persona",
      body: "Hola",
      navigate: "https://erp.example/chat?conversation=1",
      tag: "1",
    })),
    {
      web_push: 8030,
      mutable: true,
      notification: {
        title: "Persona",
        body: "Hola",
        navigate: "https://erp.example/chat?conversation=1",
        tag: "1",
        lang: "es-CL",
        dir: "ltr",
        silent: false,
      },
    },
  );
});

Deno.test("dice hasta cuándo vale y qué contestó el servicio", async () => {
  const sent: Request[] = [];
  const original = globalThis.fetch;
  globalThis.fetch = (input, init) => {
    sent.push(new Request(input as string, init));
    return Promise.resolve(new Response(null, { status: 201 }));
  };
  try {
    const status = await ringBrowser(
      await newPushIdentity(),
      device,
      {
        title: "Persona",
        body: "Hola",
        navigate: "https://erp.example/",
        tag: "x".repeat(60),
      },
      { ttlSeconds: 600, urgency: "high" },
    );
    assertEquals(status, 201);
    assertEquals(sent[0].headers.get("ttl"), "600");
    assertEquals(sent[0].headers.get("content-encoding"), "aes128gcm");
    assertMatch(sent[0].headers.get("topic")!, /^[A-Za-z0-9_-]{32}$/);
  } finally {
    globalThis.fetch = original;
  }
});
