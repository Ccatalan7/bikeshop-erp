/**
 * Que quien confirma en el teléfono es la persona, con su huella o su cara.
 *
 * Dos teléfonos, una misma llave (ECDSA P-256): la passkey del navegador del
 * iPhone, según WebAuthn (https://www.w3.org/TR/webauthn-3/#sctn-verifying-assertion),
 * y la llave del almacén seguro de Android, que la app sólo puede usar con la
 * huella puesta. La huella no sale del teléfono: aquí llega una firma.
 *
 * Reglas puras, sin red ni base. Pruebas: `phone_proof_test.ts`.
 */

type Bytes = Uint8Array<ArrayBuffer>;

/** Una llave que esa persona ya activó, como la entrega la base. */
export interface PhoneKey {
  id: string;
  kind: "passkey" | "android";
  credential_id: string;
  /** SubjectPublicKeyInfo, en base64. */
  public_key: string;
  sign_count: number;
}

/** Lo que manda el teléfono. Todo en base64url, salvo `kind`. */
export type PhoneProof =
  | {
    kind: "passkey";
    credential_id: string;
    client_data: string;
    authenticator_data: string;
    signature: string;
  }
  | {
    kind: "passkey_new";
    credential_id: string;
    client_data: string;
    authenticator_data: string;
    public_key: string;
  }
  | {
    kind: "android";
    credential_id: string;
    signature: string;
    /** Sólo al activar ese teléfono. */
    public_key?: string;
  };

export interface ProofScope {
  id: string;
  number: number;
  /** base64url, como lo entrega la base. */
  challenge: string;
  /** Las páginas donde vive el ERP. */
  origins: readonly string[];
}

/** Con qué llave confirmó. `null`: la firma no sirve. */
export type ProofResult =
  | { key: PhoneKey; signCount: number }
  | {
    newKey: {
      kind: "passkey" | "android";
      credential_id: string;
      public_key: string;
      sign_count: number;
    };
  }
  /** La firma es de una llave que esa persona no tiene activada. */
  | "unknown_key"
  | null;

const utf8 = new TextEncoder();

export function fromBase64Url(value: string): Bytes {
  return Uint8Array.from(
    atob(value.replaceAll("-", "+").replaceAll("_", "/")),
    (char) => char.charCodeAt(0),
  );
}

export function toBase64(bytes: Uint8Array): string {
  return btoa(String.fromCharCode(...bytes));
}

export function toBase64Url(bytes: Uint8Array): string {
  return toBase64(bytes).replaceAll("+", "-").replaceAll("/", "_").replace(
    /=+$/,
    "",
  );
}

/** Lo que firma la app de Android. La misma línea está en Kotlin. */
export function androidMessage(scope: ProofScope): string {
  return `vinabike-erp/shop-sign-in/1\n${scope.id}\n${scope.challenge}\n${scope.number}`;
}

export async function checkPhoneProof(
  proof: PhoneProof,
  scope: ProofScope,
  keys: readonly PhoneKey[],
): Promise<ProofResult> {
  try {
    if (proof.kind === "android") {
      return await checkAndroid(proof, scope, keys);
    }
    const create = proof.kind === "passkey_new";
    const clientData = fromBase64Url(proof.client_data);
    const rpId = checkClientData(
      clientData,
      create ? "webauthn.create" : "webauthn.get",
      scope,
    );
    if (!rpId) return null;
    const authData = await readAuthenticatorData(
      fromBase64Url(proof.authenticator_data),
      rpId,
    );
    if (!authData) return null;
    if (create) {
      // Sin atestación: que la llave es de ese teléfono lo sostiene la sesión
      // con que se manda, el número de la pantalla y la huella de recién.
      if (authData.credentialId !== proof.credential_id) return null;
      const spki = fromBase64Url(proof.public_key);
      await importKey(spki);
      return {
        newKey: {
          kind: "passkey",
          credential_id: proof.credential_id,
          public_key: toBase64(spki),
          sign_count: authData.signCount,
        },
      };
    }
    const key = keys.find((k) => k.kind === "passkey" && k.credential_id === proof.credential_id);
    if (!key) return "unknown_key";
    const signed = join(
      authData.bytes,
      new Uint8Array(await crypto.subtle.digest("SHA-256", clientData)),
    );
    if (!await verify(key.public_key, signed, proof.signature)) return null;
    // Una llave copiada repite la cuenta. Las que se guardan en la nube del
    // teléfono no cuentan: siempre dicen cero.
    if (
      (authData.signCount > 0 || key.sign_count > 0) &&
      authData.signCount <= key.sign_count
    ) {
      return null;
    }
    return { key, signCount: authData.signCount };
  } catch {
    return null;
  }
}

async function checkAndroid(
  proof: Extract<PhoneProof, { kind: "android" }>,
  scope: ProofScope,
  keys: readonly PhoneKey[],
): Promise<ProofResult> {
  const message = utf8.encode(androidMessage(scope));
  if (proof.public_key != null) {
    const spki = fromBase64Url(proof.public_key);
    // El número de la llave es la huella de la llave misma: no se elige.
    const id = toBase64Url(
      new Uint8Array(await crypto.subtle.digest("SHA-256", spki)),
    );
    if (id !== proof.credential_id) return null;
    if (!await verify(toBase64(spki), message, proof.signature)) return null;
    return {
      newKey: {
        kind: "android",
        credential_id: id,
        public_key: toBase64(spki),
        sign_count: 0,
      },
    };
  }
  const key = keys.find((k) => k.kind === "android" && k.credential_id === proof.credential_id);
  if (!key) return "unknown_key";
  return await verify(key.public_key, message, proof.signature) ? { key, signCount: 0 } : null;
}

/** El sitio donde se confirmó, o nada si no es lo que se pidió. */
function checkClientData(
  bytes: Bytes,
  type: "webauthn.create" | "webauthn.get",
  scope: ProofScope,
): string | null {
  const data = JSON.parse(new TextDecoder().decode(bytes)) as {
    type?: unknown;
    challenge?: unknown;
    origin?: unknown;
    crossOrigin?: unknown;
  };
  if (
    data.type !== type || data.challenge !== scope.challenge ||
    typeof data.origin !== "string" || data.crossOrigin === true ||
    !scope.origins.includes(data.origin)
  ) {
    return null;
  }
  return new URL(data.origin).hostname;
}

const USER_PRESENT = 0x01;
const USER_VERIFIED = 0x04;
const HAS_CREDENTIAL = 0x40;

async function readAuthenticatorData(bytes: Bytes, rpId: string) {
  if (bytes.length < 37) return null;
  const site = new Uint8Array(
    await crypto.subtle.digest("SHA-256", utf8.encode(rpId)),
  );
  if (!site.every((byte, at) => byte === bytes[at])) return null;
  const flags = bytes[32];
  // Estar presente no basta: tiene que haber puesto la huella, la cara o la
  // clave de su teléfono.
  if (!(flags & USER_PRESENT) || !(flags & USER_VERIFIED)) return null;
  const view = new DataView(bytes.buffer, bytes.byteOffset);
  let credentialId: string | null = null;
  if (flags & HAS_CREDENTIAL) {
    // 37: rpIdHash, flags y signCount; 16 de aaguid; 2 con el largo.
    if (bytes.length < 55) return null;
    const size = view.getUint16(53);
    if (bytes.length < 55 + size) return null;
    credentialId = toBase64Url(bytes.slice(55, 55 + size));
  }
  return { bytes, signCount: view.getUint32(33), credentialId };
}

const curve = { name: "ECDSA", namedCurve: "P-256" } as const;

/** Falla si no es una llave pública P-256. */
function importKey(spki: Bytes): Promise<CryptoKey> {
  return crypto.subtle.importKey("spki", spki, curve, false, ["verify"]);
}

async function verify(
  publicKey: string,
  message: Bytes,
  signature: string,
): Promise<boolean> {
  const key = await importKey(fromBase64Url(publicKey));
  const raw = derToRaw(fromBase64Url(signature));
  if (!raw) return false;
  return await crypto.subtle.verify(
    { name: "ECDSA", hash: "SHA-256" },
    key,
    raw,
    message,
  );
}

/** Los teléfonos firman en DER; WebCrypto espera r y s de 32 bytes juntos. */
export function derToRaw(der: Bytes): Bytes | null {
  if (der.length < 8 || der[0] !== 0x30 || der[1] !== der.length - 2) {
    return null;
  }
  const raw = new Uint8Array(64);
  let at = 2;
  for (const start of [0, 32]) {
    if (der[at] !== 0x02) return null;
    const size = der[at + 1];
    let value = der.slice(at + 2, at + 2 + size);
    if (value.length !== size || size === 0) return null;
    // Un cero adelante dice que el número es positivo.
    while (value.length > 32 && value[0] === 0) value = value.slice(1);
    if (value.length > 32) return null;
    raw.set(value, start + 32 - value.length);
    at += 2 + size;
  }
  return at === der.length ? raw : null;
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
