import { assert, assertEquals } from "jsr:@std/assert@1";
import { enteredWithPassword, handler, type ShiftSessionRuntime } from "./index.ts";
import { androidMessage, toBase64, toBase64Url } from "./phone_proof.ts";

const origin = "https://project-vinabike.web.app";
const id = "5e550000-0000-4000-8000-0000000000a1";
const key = "5e550000-0000-4000-8000-000000000401";
const challenge = toBase64Url(new Uint8Array(32).fill(7));
const utf8 = new TextEncoder();

type Call = { name: string; args: Record<string, unknown> };

/** El servidor de mentira: contesta lo que se le diga y anota lo que le piden. */
class FakeRuntime implements ShiftSessionRuntime {
  calls: Call[] = [];
  links: string[] = [];
  answers: Record<string, unknown> = {};
  fails = false;

  person(token: string) {
    return Promise.resolve(token.startsWith("buena") ? "persona" : null);
  }
  rpc(name: string, args: Record<string, unknown>) {
    if (this.fails) return Promise.reject(new Error("42501"));
    this.calls.push({ name, args });
    return Promise.resolve(this.answers[name] ?? null);
  }
  oneUse(email: string) {
    this.links.push(email);
    return Promise.resolve("un-solo-uso");
  }
}

function post(body: unknown, headers: Record<string, string> = {}) {
  return new Request("https://ejemplo.invalid/functions/v1/shift-session", {
    method: "POST",
    headers: { "content-type": "application/json", ...headers },
    body: typeof body === "string" ? body : JSON.stringify(body),
  });
}

async function phone() {
  const pair = await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: "P-256" },
    true,
    ["sign", "verify"],
  );
  const spki = new Uint8Array(
    await crypto.subtle.exportKey("spki", pair.publicKey),
  );
  const credential = toBase64Url(
    new Uint8Array(await crypto.subtle.digest("SHA-256", spki)),
  );
  const sign = async (number: number) => {
    const raw = new Uint8Array(
      await crypto.subtle.sign(
        { name: "ECDSA", hash: "SHA-256" },
        pair.privateKey,
        utf8.encode(
          androidMessage({ id, number, challenge, origins: [origin] }),
        ),
      ),
    );
    const part = (value: Uint8Array) => {
      let at = 0;
      while (at < 31 && value[at] === 0) at++;
      const short = value.slice(at);
      return short[0] & 0x80 ? [2, short.length + 1, 0, ...short] : [
        2,
        short.length,
        ...short,
      ];
    };
    const inner = [...part(raw.slice(0, 32)), ...part(raw.slice(32))];
    return toBase64Url(new Uint8Array([0x30, inner.length, ...inner]));
  };
  return { spki, credential, sign };
}

const session = { authorization: "Bearer buena.e30.firma", origin };

Deno.test("el teléfono confirma con su huella", async () => {
  const mine = await phone();
  const runtime = new FakeRuntime();
  runtime.answers = {
    shop_sign_in_proof_v1: {
      challenge,
      live: true,
      keys: [{
        id: "llave",
        kind: "android",
        credential_id: mine.credential,
        public_key: toBase64(mine.spki),
        sign_count: 0,
      }],
    },
    shop_sign_in_answer_v1: "approved",
  };
  const response = await handler(
    post({
      action: "answer",
      id,
      number: 47,
      phone: "Teléfono",
      proof: {
        kind: "android",
        credential_id: mine.credential,
        signature: await mine.sign(47),
      },
    }, session),
    { runtime },
  );
  assertEquals(response.status, 200);
  assertEquals(await response.json(), { result: "approved" });
  assertEquals(response.headers.get("cache-control"), "no-store");
  assertEquals(runtime.calls.map((call) => call.name), [
    "shop_sign_in_proof_v1",
    "shop_sign_in_answer_v1",
  ]);
  // La persona es la de la sesión, no una que diga el teléfono.
  assertEquals(runtime.calls[1].args, {
    p_id: id,
    p_user: "persona",
    p_number: 47,
    p_key: "llave",
    p_sign_count: 0,
    p_new_key: null,
    p_fresh: false,
  });
});

Deno.test("una firma que no corresponde le dice a la base que bote el pedido", async () => {
  const mine = await phone();
  const runtime = new FakeRuntime();
  runtime.answers = {
    shop_sign_in_proof_v1: {
      challenge,
      live: true,
      keys: [{
        id: "llave",
        kind: "android",
        credential_id: mine.credential,
        public_key: toBase64(mine.spki),
        sign_count: 0,
      }],
    },
    shop_sign_in_answer_v1: "proof",
  };
  const response = await handler(
    post({
      action: "answer",
      id,
      number: 47,
      proof: {
        kind: "android",
        credential_id: mine.credential,
        signature: await mine.sign(48),
      },
    }, session),
    { runtime },
  );
  assertEquals(await response.json(), { result: "proof" });
  assertEquals(
    [runtime.calls[1].args.p_key, runtime.calls[1].args.p_new_key],
    [null, null],
  );
});

Deno.test("activar un teléfono manda su llave pública y cómo se llama", async () => {
  const mine = await phone();
  const runtime = new FakeRuntime();
  runtime.answers = {
    shop_sign_in_proof_v1: { challenge, live: true, keys: [] },
    shop_sign_in_answer_v1: "approved",
  };
  await handler(
    post({
      action: "answer",
      id,
      number: 47,
      phone: "Teléfono de prueba",
      proof: {
        kind: "android",
        credential_id: mine.credential,
        signature: await mine.sign(47),
        public_key: toBase64Url(mine.spki),
      },
    }, session),
    { runtime },
  );
  assertEquals(runtime.calls[1].args.p_new_key, {
    kind: "android",
    credential_id: mine.credential,
    public_key: toBase64(mine.spki),
    sign_count: 0,
    phone: "Teléfono de prueba",
  });
});

Deno.test("un teléfono que no es el activado no bota el pedido: puede contestar el otro", async () => {
  const mine = await phone();
  const runtime = new FakeRuntime();
  runtime.answers = {
    shop_sign_in_proof_v1: { challenge, live: true, keys: [] },
  };
  const response = await handler(
    post({
      action: "answer",
      id,
      number: 47,
      proof: {
        kind: "android",
        credential_id: mine.credential,
        signature: await mine.sign(47),
      },
    }, session),
    { runtime },
  );
  assertEquals(await response.json(), { result: "no_key" });
  assertEquals(runtime.calls.length, 1);
});

Deno.test("lo vencido, lo de otra persona y lo que no se entiende", async () => {
  const proof = { kind: "android", credential_id: "x", signature: "x" };
  const runtime = new FakeRuntime();
  runtime.answers = {
    shop_sign_in_proof_v1: { challenge, live: false, keys: [] },
  };
  const ask = async (body: unknown, headers = session) => {
    const response = await handler(post(body, headers), { runtime });
    return [response.status, await response.json()];
  };
  assertEquals(await ask({ action: "answer", id, number: 47, proof }), [
    200,
    { result: "expired" },
  ]);
  runtime.answers = {};
  assertEquals(await ask({ action: "answer", id, number: 47, proof }), [
    200,
    { result: "expired" },
  ]);
  runtime.calls = [];
  for (
    const body of [
      { action: "answer", id: "otra cosa", number: 47, proof },
      { action: "answer", id, number: "47", proof },
      { action: "answer", id, number: 4.7, proof },
      { action: "answer", id, number: 47 },
      { action: "answer", id, number: 47, proof: { kind: "clave" } },
      { action: "answer", id, number: 47, proof: { kind: "passkey", credential_id: "x" } },
      { action: "abrir" },
      "esto no es json",
      [],
    ]
  ) {
    assertEquals((await ask(body))[0], 400, JSON.stringify(body));
  }
  assertEquals(runtime.calls, [], "no llega a la base");
  // Sin sesión, o con una que el servidor no reconoce.
  assertEquals(
    (await ask({ action: "answer", id, number: 47, proof }, {
      authorization: "Bearer otra",
      origin,
    }))[0],
    401,
  );
  assertEquals(
    (await handler(post({ action: "answer", id, number: 47, proof }), {
      runtime,
    })).status,
    401,
  );
  assertEquals(runtime.calls, []);
});

Deno.test("cobra el computador que lo pidió, y recién ahí se crea el ingreso", async () => {
  const runtime = new FakeRuntime();
  runtime.answers = {
    shop_sign_in_claim_v1: { user_id: "persona", email: "p@example.invalid" },
  };
  const body = {
    action: "claim",
    key,
    secret: "secreto-del-equipo",
    id,
    claim: "secreto-del-pedido",
  };
  const response = await handler(post(body), { runtime });
  assertEquals(response.status, 200);
  assertEquals(await response.json(), { token_hash: "un-solo-uso" });
  assertEquals(runtime.links, ["p@example.invalid"]);
  assertEquals(runtime.calls[0].args, {
    p_key: key,
    p_secret: "secreto-del-equipo",
    p_id: id,
    p_claim: "secreto-del-pedido",
  });

  // La base no lo reconoce: vencido, usado, de otro equipo o sin confirmar.
  runtime.answers = {};
  runtime.links = [];
  const nothing = await handler(post(body), { runtime });
  assertEquals([nothing.status, await nothing.json()], [
    409,
    { error: "nothing" },
  ]);
  assertEquals(runtime.links, [], "sin cobro no hay ingreso");
  for (const missing of ["key", "secret", "id", "claim"]) {
    runtime.calls = [];
    const response = await handler(post({ ...body, [missing]: "" }), {
      runtime,
    });
    assertEquals(response.status, 409, missing);
    assertEquals(runtime.calls, []);
  }
});

Deno.test("una página que no es la del ERP no pasa", async () => {
  const runtime = new FakeRuntime();
  const other = await handler(
    post({ action: "claim" }, { origin: "https://ejemplo.invalid" }),
    { runtime },
  );
  assertEquals(other.status, 403);
  assertEquals(other.headers.get("access-control-allow-origin"), null);
  const allowed = await handler(
    new Request("https://ejemplo.invalid", {
      method: "OPTIONS",
      headers: { origin },
    }),
    { runtime },
  );
  assertEquals(
    [allowed.status, allowed.headers.get("access-control-allow-origin")],
    [204, origin],
  );
  assertEquals(
    (await handler(new Request("https://ejemplo.invalid"), { runtime })).status,
    405,
  );
});

Deno.test("cuando algo falla no se dice qué venía, ni en la respuesta ni en el registro", async () => {
  const runtime = new FakeRuntime();
  runtime.fails = true;
  const written: string[] = [];
  const real = console.error;
  console.error = (...args: unknown[]) => written.push(args.join(" "));
  try {
    const response = await handler(
      post({ action: "claim", key, secret: "secreto", id, claim: "cobro" }),
      { runtime },
    );
    assertEquals([response.status, await response.json()], [
      503,
      { error: "unavailable" },
    ]);
  } finally {
    console.error = real;
  }
  assertEquals(written.length, 1);
  assert(!/secreto|cobro/.test(written.join()));
});

Deno.test("una clave de hace poco deja activar un segundo teléfono; una sesión vieja no", () => {
  const now = Date.parse("2026-12-29T18:00:00Z");
  const token = (amr: unknown) => `x.${btoa(JSON.stringify({ amr }))}.x`.replaceAll("=", "");
  const at = (minutes: number) => now / 1000 - minutes * 60;
  assertEquals(
    enteredWithPassword(
      token([{ method: "password", timestamp: at(3) }]),
      now,
    ),
    true,
  );
  for (
    const [amr] of [
      [[{ method: "password", timestamp: at(11) }]],
      [[{ method: "otp", timestamp: at(1) }]],
      [[]],
      [undefined],
    ]
  ) {
    assertEquals(enteredWithPassword(token(amr), now), false);
  }
  assertEquals(enteredWithPassword("no es un token", now), false);
});
