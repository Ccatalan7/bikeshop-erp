import { assert, assertEquals } from "jsr:@std/assert@1";
import {
  androidMessage,
  checkPhoneProof,
  derToRaw,
  fromBase64Url,
  type PhoneKey,
  type PhoneProof,
  type ProofScope,
  toBase64,
  toBase64Url,
} from "./phone_proof.ts";

const utf8 = new TextEncoder();
const origin = "https://project-vinabike.web.app";
const scope: ProofScope = {
  id: "5e550000-0000-4000-8000-0000000000a1",
  number: 47,
  challenge: toBase64Url(new Uint8Array(32).fill(7)),
  origins: [origin],
};

async function newPair() {
  const pair = await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: "P-256" },
    true,
    ["sign", "verify"],
  );
  const spki = new Uint8Array(
    await crypto.subtle.exportKey("spki", pair.publicKey),
  );
  return { privateKey: pair.privateKey, spki };
}
type Pair = Awaited<ReturnType<typeof newPair>>;

/** Como firma un teléfono: r y s en DER. */
function toDer(raw: Uint8Array): Uint8Array {
  const part = (value: Uint8Array) => {
    let at = 0;
    while (at < value.length - 1 && value[at] === 0) at++;
    const short = value.slice(at);
    const body = short[0] & 0x80 ? new Uint8Array([0, ...short]) : short;
    return new Uint8Array([2, body.length, ...body]);
  };
  const body = new Uint8Array([
    ...part(raw.slice(0, 32)),
    ...part(raw.slice(32)),
  ]);
  return new Uint8Array([0x30, body.length, ...body]);
}

async function sign(pair: Pair, message: Uint8Array) {
  const raw = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    pair.privateKey,
    new Uint8Array(message),
  );
  return toBase64Url(toDer(new Uint8Array(raw)));
}

async function sha256(bytes: Uint8Array) {
  return new Uint8Array(
    await crypto.subtle.digest("SHA-256", new Uint8Array(bytes)),
  );
}

interface Phone {
  site?: string;
  origin?: string;
  type?: string;
  challenge?: string;
  crossOrigin?: boolean;
  flags?: number;
  count?: number;
  credential?: string;
}

const credential = toBase64Url(utf8.encode("credencial-de-prueba"));

async function clientData(phone: Phone, type: string) {
  return await Promise.resolve(utf8.encode(JSON.stringify({
    type: phone.type ?? type,
    challenge: phone.challenge ?? scope.challenge,
    origin: phone.origin ?? origin,
    ...(phone.crossOrigin == null ? {} : { crossOrigin: phone.crossOrigin }),
  })));
}

async function authData(phone: Phone, flags: number) {
  const count = phone.count ?? 0;
  const head = [
    ...await sha256(utf8.encode(phone.site ?? "project-vinabike.web.app")),
    phone.flags ?? flags,
    count >>> 24 & 255,
    count >>> 16 & 255,
    count >>> 8 & 255,
    count & 255,
  ];
  if (!((phone.flags ?? flags) & 0x40)) return new Uint8Array(head);
  const id = fromBase64Url(phone.credential ?? credential);
  return new Uint8Array([
    ...head,
    ...new Uint8Array(16),
    id.length >> 8,
    id.length & 255,
    ...id,
    0xa0,
  ]);
}

type Confirmation = Extract<PhoneProof, { kind: "passkey" }>;

/** Confirma con una passkey que ya existe. */
async function confirm(pair: Pair, phone: Phone = {}): Promise<Confirmation> {
  const client = await clientData(phone, "webauthn.get");
  const auth = await authData(phone, 0x05);
  const signed = new Uint8Array([...auth, ...await sha256(client)]);
  return {
    kind: "passkey",
    credential_id: phone.credential ?? credential,
    client_data: toBase64Url(client),
    authenticator_data: toBase64Url(auth),
    signature: await sign(pair, signed),
  };
}

function keyOf(pair: Pair, more: Partial<PhoneKey> = {}): PhoneKey {
  return {
    id: "llave",
    kind: "passkey",
    credential_id: credential,
    public_key: toBase64(pair.spki),
    sign_count: 0,
    ...more,
  };
}

Deno.test("la huella de su teléfono, para ese pedido, sirve", async () => {
  const pair = await newPair();
  const key = keyOf(pair);
  assertEquals(
    await checkPhoneProof(await confirm(pair), scope, [key]),
    { key, signCount: 0 },
  );
});

Deno.test("lo que no sirve, por separado", async () => {
  const pair = await newPair();
  const other = await newPair();
  const key = keyOf(pair);
  const refused: [string, PhoneProof][] = [
    ["la firma de otra llave", await confirm(other)],
    [
      "la firma de otro pedido",
      await confirm(pair, {
        challenge: toBase64Url(new Uint8Array(32).fill(8)),
      }),
    ],
    [
      "una página que no es la del ERP",
      await confirm(pair, { origin: "https://project-vinabike.web.app.ejemplo.invalid" }),
    ],
    [
      "la misma página en otro sitio",
      await confirm(pair, { site: "ejemplo.invalid" }),
    ],
    ["un marco dentro de otra página", await confirm(pair, { crossOrigin: true })],
    ["sin huella: sólo lo tocó", await confirm(pair, { flags: 0x01 })],
    ["sin nadie presente", await confirm(pair, { flags: 0x04 })],
    [
      "una llave recién creada en vez de una firma",
      await confirm(pair, { type: "webauthn.create" }),
    ],
    ["datos cortados", { ...await confirm(pair), authenticator_data: "AAAA" }],
    ["una firma que no es una firma", {
      ...await confirm(pair),
      signature: toBase64Url(new Uint8Array(70)),
    }],
    ["texto cualquiera", { ...await confirm(pair), client_data: "no es base64 !" }],
  ];
  for (const [what, proof] of refused) {
    assertEquals(await checkPhoneProof(proof, scope, [key]), null, what);
  }
});

Deno.test("cambiar un solo dato de lo firmado la invalida", async () => {
  const pair = await newPair();
  const good = await confirm(pair);
  const auth = fromBase64Url(good.authenticator_data);
  auth[36] = 9;
  assertEquals(
    await checkPhoneProof(
      { ...good, authenticator_data: toBase64Url(auth) },
      scope,
      [keyOf(pair)],
    ),
    null,
  );
});

Deno.test("una llave que esa persona no tiene no confirma por ella", async () => {
  const pair = await newPair();
  assertEquals(
    await checkPhoneProof(await confirm(pair), scope, []),
    "unknown_key",
  );
  assertEquals(
    await checkPhoneProof(await confirm(pair), scope, [
      keyOf(pair, { credential_id: "otra-credencial-de-prueba" }),
    ]),
    "unknown_key",
  );
  // La de Android no se usa como si fuera la del navegador.
  assertEquals(
    await checkPhoneProof(await confirm(pair), scope, [
      keyOf(pair, { kind: "android" }),
    ]),
    "unknown_key",
  );
});

Deno.test("una llave copiada se nota en la cuenta", async () => {
  const pair = await newPair();
  const proof = await confirm(pair, { count: 5 });
  assertEquals(
    await checkPhoneProof(proof, scope, [keyOf(pair, { sign_count: 4 })]),
    { key: keyOf(pair, { sign_count: 4 }), signCount: 5 },
  );
  for (const count of [5, 6]) {
    assertEquals(
      await checkPhoneProof(proof, scope, [keyOf(pair, { sign_count: count })]),
      null,
    );
  }
});

async function activate(pair: Pair, phone: Phone = {}): Promise<PhoneProof> {
  return {
    kind: "passkey_new",
    credential_id: credential,
    client_data: toBase64Url(await clientData(phone, "webauthn.create")),
    authenticator_data: toBase64Url(await authData(phone, 0x45)),
    public_key: toBase64Url(pair.spki),
  };
}

Deno.test("activar el teléfono guarda sólo su llave pública", async () => {
  const pair = await newPair();
  assertEquals(await checkPhoneProof(await activate(pair), scope, []), {
    newKey: {
      kind: "passkey",
      credential_id: credential,
      public_key: toBase64(pair.spki),
      sign_count: 0,
    },
  });
  const refused: [string, PhoneProof][] = [
    ["sin huella", await activate(pair, { flags: 0x41 })],
    ["sin llave adentro", await activate(pair, { flags: 0x05 })],
    [
      "con otro número de llave",
      await activate(pair, {
        credential: toBase64Url(utf8.encode("otra-credencial-de-prueba")),
      }),
    ],
    [
      "para otro pedido",
      await activate(pair, {
        challenge: toBase64Url(new Uint8Array(32).fill(8)),
      }),
    ],
    ["desde otra página", await activate(pair, { origin: "https://ejemplo.invalid" })],
    ["una firma en vez de una llave", await activate(pair, { type: "webauthn.get" })],
    ["con algo que no es una llave", {
      ...await activate(pair) as Extract<PhoneProof, { kind: "passkey_new" }>,
      public_key: toBase64Url(new Uint8Array(91)),
    }],
  ];
  for (const [what, proof] of refused) {
    assertEquals(await checkPhoneProof(proof, scope, []), null, what);
  }
});

Deno.test("la app de Android firma el pedido, el número y nada más", async () => {
  const pair = await newPair();
  const id = toBase64Url(await sha256(pair.spki));
  const message = utf8.encode(androidMessage(scope));
  const signature = await sign(pair, message);
  const newKey = {
    kind: "android" as const,
    credential_id: id,
    public_key: toBase64(pair.spki),
    sign_count: 0,
  };
  const activated: PhoneProof = {
    kind: "android",
    credential_id: id,
    signature,
    public_key: toBase64Url(pair.spki),
  };
  assertEquals(await checkPhoneProof(activated, scope, []), { newKey });
  // El número de la llave es su propia huella: no se puede elegir otro.
  assertEquals(
    await checkPhoneProof({ ...activated, credential_id: credential }, scope, []),
    null,
  );
  // Tiene que saber firmar con la llave que activa.
  assertEquals(
    await checkPhoneProof(
      { ...activated, signature: await sign(await newPair(), message) },
      scope,
      [],
    ),
    null,
  );

  const key = keyOf(pair, { kind: "android", credential_id: id });
  const use: PhoneProof = { kind: "android", credential_id: id, signature };
  assertEquals(await checkPhoneProof(use, scope, [key]), { key, signCount: 0 });
  assertEquals(await checkPhoneProof(use, scope, []), "unknown_key");
  // La misma firma no sirve con otro número ni para otro pedido.
  assertEquals(await checkPhoneProof(use, { ...scope, number: 48 }, [key]), null);
  assertEquals(
    await checkPhoneProof(use, {
      ...scope,
      id: "5e550000-0000-4000-8000-0000000000a2",
    }, [key]),
    null,
  );
  assertEquals(
    await checkPhoneProof(use, {
      ...scope,
      challenge: toBase64Url(new Uint8Array(32).fill(8)),
    }, [key]),
    null,
  );
});

Deno.test("la firma en DER se lee entera o no se lee", () => {
  const raw = new Uint8Array(64).map((_, at) => at + 1);
  assertEquals(derToRaw(new Uint8Array(toDer(raw))), raw);
  // Números cortos y con el primer bit prendido.
  const odd = new Uint8Array(64);
  odd[31] = 5;
  odd[32] = 0xff;
  assertEquals(derToRaw(new Uint8Array(toDer(odd))), odd);
  const good = toDer(raw);
  for (
    const bad of [
      good.slice(0, 40),
      new Uint8Array([...good, 0]),
      new Uint8Array([0x31, ...good.slice(1)]),
      new Uint8Array(70),
    ]
  ) {
    assertEquals(derToRaw(new Uint8Array(bad)), null);
  }
  assert(derToRaw(new Uint8Array([0x30, 6, 2, 0, 2, 2, 1, 1])) === null);
});
