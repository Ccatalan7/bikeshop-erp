/**
 * Un aviso a un navegador con la página cerrada (20261226200000): el iPhone
 * que usa el ERP desde la pantalla de inicio, sin instalar la app.
 *
 * Es Web Push sin intermediarios: el cuerpo se cifra para ese navegador
 * (RFC 8291) y el servidor se identifica con su firma (RFC 8292). Va en el
 * formato de Declarative Web Push: un iPhone con iOS 18.4 o más lo muestra y
 * lo abre solo; los demás, con `web/notices-sw.js`.
 */

type Bytes = Uint8Array<ArrayBuffer>;

export interface BrowserAddress {
  address: string;
  p256dh: string;
  auth: string;
}

/** El par con que firma el servidor, en base64url: punto público y privado. */
export interface PushIdentity {
  publicKey: string;
  privateKey: string;
}

export interface BrowserNotice {
  title: string;
  body: string;
  /** La página que abre, completa. */
  navigate: string;
  /** Uno nuevo con la misma etiqueta saca al anterior (`notices-sw.js`). */
  tag: string;
}

const text = new TextEncoder();
const curve = { name: "ECDH", namedCurve: "P-256" } as const;

export function toBase64Url(bytes: Uint8Array): string {
  return btoa(String.fromCharCode(...bytes))
    .replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
}

export function fromBase64Url(value: string): Bytes {
  return Uint8Array.from(
    atob(value.replaceAll("-", "+").replaceAll("_", "/")),
    (char) => char.charCodeAt(0),
  );
}

function join(...parts: Uint8Array[]): Bytes {
  const whole = new Uint8Array(parts.reduce((size, p) => size + p.length, 0));
  let at = 0;
  for (const part of parts) {
    whole.set(part, at);
    at += part.length;
  }
  return whole;
}

function jwk(identity: PushIdentity): JsonWebKey {
  const point = fromBase64Url(identity.publicKey);
  return {
    kty: "EC",
    crv: "P-256",
    x: toBase64Url(point.slice(1, 33)),
    y: toBase64Url(point.slice(33, 65)),
    d: identity.privateKey,
  };
}

export async function newPushIdentity(): Promise<PushIdentity> {
  const pair = await crypto.subtle.generateKey(curve, true, ["deriveBits"]);
  const secret = await crypto.subtle.exportKey("jwk", pair.privateKey);
  return {
    publicKey: toBase64Url(
      new Uint8Array(await crypto.subtle.exportKey("raw", pair.publicKey)),
    ),
    privateKey: secret.d!,
  };
}

async function hkdf(salt: Bytes, secret: Bytes, info: Bytes, size: number) {
  const key = await crypto.subtle.importKey("raw", secret, "HKDF", false, [
    "deriveBits",
  ]);
  return new Uint8Array(
    await crypto.subtle.deriveBits(
      { name: "HKDF", hash: "SHA-256", salt, info },
      key,
      size * 8,
    ),
  );
}

/** [once] y [salt] nacen con cada aviso; la prueba usa los de la RFC. */
export async function encryptForBrowser(
  device: BrowserAddress,
  message: Uint8Array,
  once?: PushIdentity,
  salt: Bytes = crypto.getRandomValues(new Uint8Array(16)),
): Promise<Bytes> {
  const mine = once ?? await newPushIdentity();
  const theirPoint = fromBase64Url(device.p256dh);
  const myPoint = fromBase64Url(mine.publicKey);
  const shared = new Uint8Array(
    await crypto.subtle.deriveBits(
      {
        name: "ECDH",
        public: await crypto.subtle.importKey(
          "raw",
          theirPoint,
          curve,
          false,
          [],
        ),
      },
      await crypto.subtle.importKey("jwk", jwk(mine), curve, false, [
        "deriveBits",
      ]),
      256,
    ),
  );
  const seed = await hkdf(
    fromBase64Url(device.auth),
    shared,
    join(text.encode("WebPush: info\0"), theirPoint, myPoint),
    32,
  );
  const key = await hkdf(
    salt,
    seed,
    join(text.encode("Content-Encoding: aes128gcm\0")),
    16,
  );
  const nonce = await hkdf(
    salt,
    seed,
    join(text.encode("Content-Encoding: nonce\0")),
    12,
  );
  const sealed = await crypto.subtle.encrypt(
    { name: "AES-GCM", iv: nonce },
    await crypto.subtle.importKey("raw", key, "AES-GCM", false, ["encrypt"]),
    // El 2 dice que no viene otro trozo.
    join(message, new Uint8Array([2])),
  );
  // Sal, tamaño del trozo (4096) y el punto público de este aviso.
  return join(
    salt,
    new Uint8Array([0, 0, 16, 0, myPoint.length]),
    myPoint,
    new Uint8Array(sealed),
  );
}

/** Con qué se presenta el servidor ante el servicio de avisos. */
export async function pushAuthorization(
  identity: PushIdentity,
  address: string,
  now: Date,
): Promise<string> {
  const part = (value: unknown) =>
    toBase64Url(text.encode(JSON.stringify(value)));
  const claim = `${part({ typ: "JWT", alg: "ES256" })}.${
    part({
      aud: new URL(address).origin,
      exp: Math.floor(now.getTime() / 1000) + 12 * 60 * 60,
      sub: "https://vinabike.cl",
    })
  }`;
  const algorithm = { name: "ECDSA", namedCurve: "P-256" };
  const signature = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    await crypto.subtle.importKey("jwk", jwk(identity), algorithm, false, [
      "sign",
    ]),
    text.encode(claim),
  );
  return `vapid t=${claim}.${
    toBase64Url(new Uint8Array(signature))
  }, k=${identity.publicKey}`;
}

const signed = new Map<string, { until: number; header: Promise<string> }>();

/**
 * La misma firma durante una hora: Apple pide no renovarla más seguido
 * (developer.apple.com, «Sending web push notifications in web apps»).
 */
export function keptAuthorization(
  identity: PushIdentity,
  address: string,
  now: Date,
): Promise<string> {
  const key = `${identity.publicKey} ${new URL(address).origin}`;
  const kept = signed.get(key);
  if (kept && kept.until > now.getTime()) return kept.header;
  const header = pushAuthorization(identity, address, now);
  signed.set(key, { until: now.getTime() + 60 * 60 * 1000, header });
  // Una que no se pudo firmar no se guarda.
  header.catch(() => signed.delete(key));
  return header;
}

/**
 * `mutable` hace que la página se entere antes de que se muestre, para sacar el
 * anterior de ese chat. Si no contesta, el iPhone lo muestra igual.
 */
export function browserNoticeJson(notice: BrowserNotice): string {
  return JSON.stringify({
    web_push: 8030,
    mutable: true,
    notification: { ...notice, lang: "es-CL", dir: "ltr", silent: false },
  });
}

/** Lo manda y dice qué contestó el servicio: 201 es aceptado. */
export async function ringBrowser(
  identity: PushIdentity,
  device: BrowserAddress,
  notice: BrowserNotice,
  options: { ttlSeconds: number; urgency: "high" | "normal" },
): Promise<number> {
  const topic = new Uint8Array(
    await crypto.subtle.digest("SHA-256", text.encode(notice.tag)),
  );
  const response = await fetch(device.address, {
    method: "POST",
    headers: {
      "Authorization": await keptAuthorization(
        identity,
        device.address,
        new Date(),
      ),
      "Content-Encoding": "aes128gcm",
      "Content-Type": "application/octet-stream",
      "TTL": String(options.ttlSeconds),
      "Urgency": options.urgency,
      "Topic": toBase64Url(topic).slice(0, 32),
    },
    body: await encryptForBrowser(
      device,
      text.encode(browserNoticeJson(notice)),
    ),
    signal: AbortSignal.timeout(10_000),
  });
  if (!response.ok) {
    console.error("Browser push rejected", {
      service: new URL(device.address).host,
      status: response.status,
      reason: (await response.text()).slice(0, 200),
    });
  } else {
    await response.body?.cancel();
  }
  return response.status;
}
