/**
 * Entrar en el computador del taller con el teléfono (20261231090000).
 *
 * - `answer`: el teléfono, con su propia sesión, contesta lo que le pidieron:
 *   el número que vio en la pantalla y una firma hecha con su huella. Aquí se
 *   comprueba la firma; la base decide lo demás.
 * - `claim`: el computador que lo pidió lo cobra, con el secreto de ese equipo
 *   y el de ese pedido. La base lo da por usado y recién entonces se crea un
 *   ingreso de un solo uso, que ese computador cambia por su sesión.
 *
 * Nada de lo que pasa por aquí se escribe en los registros. Contrato:
 * docs/architecture/quien-usa-el-computador.md.
 */
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import { checkPhoneProof, type PhoneKey, type PhoneProof } from "./phone_proof.ts";

/** Donde vive el ERP en un navegador. Una passkey vale sólo en su sitio. */
const DEFAULT_ORIGINS = ["https://project-vinabike.web.app"] as const;
const MAX_REQUEST_BYTES = 16 * 1024;
const FRESH_PASSWORD_MS = 10 * 60 * 1000;
const uuid = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

export interface ShiftSessionRuntime {
  /** De quién es la sesión del teléfono, comprobada con el servidor. */
  person(token: string): Promise<string | null>;
  /** Como la función del servidor. */
  rpc(name: string, args: Record<string, unknown>): Promise<unknown>;
  /** Un ingreso de un solo uso para esa cuenta. */
  oneUse(email: string): Promise<string | null>;
}

export interface ShiftSessionOptions {
  runtime?: ShiftSessionRuntime;
  origins?: readonly string[];
  now?: () => number;
}

export async function handler(
  req: Request,
  options: ShiftSessionOptions = {},
): Promise<Response> {
  const origins = options.origins ?? configuredOrigins();
  const origin = req.headers.get("origin");
  const answer = (status: number, body: unknown) =>
    new Response(status === 204 ? null : JSON.stringify(body), {
      status,
      headers: {
        "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
        "Access-Control-Allow-Methods": "POST, OPTIONS",
        "Access-Control-Max-Age": "86400",
        "Cache-Control": "no-store",
        "Content-Type": "application/json",
        Vary: "Origin",
        ...(origin && origins.includes(origin) ? { "Access-Control-Allow-Origin": origin } : {}),
      },
    });

  // La app no manda origen; una página que no es la del ERP no pasa.
  if (origin && !origins.includes(origin)) {
    return answer(403, { error: "origin" });
  }
  if (req.method === "OPTIONS") return answer(204, null);
  if (req.method !== "POST") return answer(405, { error: "method" });

  const body = await readBody(req);
  if (!body) return answer(400, { error: "invalid" });
  try {
    const runtime = options.runtime ?? productionRuntime();
    switch (body.action) {
      case "answer": {
        const token = bearer(req);
        const person = token ? await runtime.person(token) : null;
        if (!token || !person) return answer(401, { error: "session" });
        const result = await answerFromPhone(runtime, {
          body,
          person,
          origins,
          fresh: enteredWithPassword(token, (options.now ?? Date.now)()),
        });
        return result ? answer(200, { result }) : answer(400, { error: "invalid" });
      }
      case "claim": {
        const hash = await claimFromComputer(runtime, body);
        return hash ? answer(200, { token_hash: hash }) : answer(409, { error: "nothing" });
      }
      default:
        return answer(400, { error: "invalid" });
    }
  } catch {
    // Ni el motivo ni lo que venía: podría llevar una firma o un secreto.
    console.error("shift-session: no se pudo contestar", body.action);
    return answer(503, { error: "unavailable" });
  }
}

if (import.meta.main) {
  Deno.serve((req) => handler(req));
}

/** `approved`, `number`, `proof`, `expired` o `no_key`. Nulo: no se entiende. */
async function answerFromPhone(
  runtime: ShiftSessionRuntime,
  input: {
    body: Record<string, unknown>;
    person: string;
    origins: readonly string[];
    fresh: boolean;
  },
): Promise<string | null> {
  const { body, person } = input;
  const id = text(body.id, 36);
  const number = body.number;
  const proof = readProof(body.proof);
  if (
    !id || !uuid.test(id) || typeof number !== "number" ||
    !Number.isInteger(number) || !proof
  ) {
    return null;
  }
  const asked = await runtime.rpc("shop_sign_in_proof_v1", {
    p_id: id,
    p_user: person,
  }) as { challenge: string; live: boolean; keys: PhoneKey[] } | null;
  if (!asked?.live) return "expired";
  const checked = await checkPhoneProof(proof, {
    id,
    number,
    challenge: asked.challenge,
    origins: input.origins,
  }, asked.keys);
  if (checked === "unknown_key") return "no_key";
  // Sin llave, la base bota el pedido: hay que pedirlo de nuevo.
  const result = await runtime.rpc("shop_sign_in_answer_v1", {
    p_id: id,
    p_user: person,
    p_number: number,
    p_key: checked && "key" in checked ? checked.key.id : null,
    p_sign_count: checked && "key" in checked ? checked.signCount : null,
    p_new_key: checked && "newKey" in checked
      ? { ...checked.newKey, phone: text(body.phone, 60) }
      : null,
    p_fresh: input.fresh,
  });
  return typeof result === "string" ? result : "expired";
}

async function claimFromComputer(
  runtime: ShiftSessionRuntime,
  body: Record<string, unknown>,
): Promise<string | null> {
  const key = text(body.key, 36);
  const id = text(body.id, 36);
  const secret = text(body.secret, 200);
  const claim = text(body.claim, 200);
  if (!key || !uuid.test(key) || !id || !uuid.test(id) || !secret || !claim) {
    return null;
  }
  const account = await runtime.rpc("shop_sign_in_claim_v1", {
    p_key: key,
    p_secret: secret,
    p_id: id,
    p_claim: claim,
  }) as { email?: string } | null;
  return account?.email ? await runtime.oneUse(account.email) : null;
}

function productionRuntime(): ShiftSessionRuntime {
  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !serviceKey) throw new Error("configuration");
  const client = createClient(url, serviceKey, {
    auth: {
      autoRefreshToken: false,
      detectSessionInUrl: false,
      persistSession: false,
    },
  });
  return {
    person: async (token) => {
      const { data, error } = await client.auth.getUser(token);
      return error ? null : data.user?.id ?? null;
    },
    rpc: async (name, args) => {
      const { data, error } = await client.rpc(name, args);
      if (error) throw new Error(error.code ?? "rpc");
      return data;
    },
    oneUse: async (email) => {
      const { data, error } = await client.auth.admin.generateLink({
        type: "magiclink",
        email,
      });
      if (error) throw new Error("link");
      return data.properties?.hashed_token ?? null;
    },
  };
}

function configuredOrigins(): readonly string[] {
  const configured = (Deno.env.get("SHIFT_SESSION_ORIGINS") ?? "").split(",")
    .map((value) => value.trim()).filter(Boolean);
  return configured.length > 0 ? configured : DEFAULT_ORIGINS;
}

function bearer(req: Request): string | null {
  return req.headers.get("authorization")?.match(/^Bearer (\S+)$/i)?.[1] ??
    null;
}

/** Entró con su clave hace poco. El token ya lo comprobó el servidor. */
export function enteredWithPassword(token: string, now: number): boolean {
  try {
    const claims = JSON.parse(
      atob(
        token.split(".")[1].replaceAll("-", "+").replaceAll("_", "/"),
      ),
    ) as { amr?: { method?: string; timestamp?: number }[] };
    return (claims.amr ?? []).some((used) =>
      used.method === "password" && typeof used.timestamp === "number" &&
      now - used.timestamp * 1000 < FRESH_PASSWORD_MS
    );
  } catch {
    return false;
  }
}

function readProof(value: unknown): PhoneProof | null {
  if (!value || typeof value !== "object") return null;
  const proof = value as Record<string, unknown>;
  const field = (name: string) => text(proof[name], 4096);
  const credential = field("credential_id");
  if (!credential) return null;
  switch (proof.kind) {
    case "passkey": {
      const client = field("client_data");
      const auth = field("authenticator_data");
      const signature = field("signature");
      return client && auth && signature
        ? {
          kind: "passkey",
          credential_id: credential,
          client_data: client,
          authenticator_data: auth,
          signature,
        }
        : null;
    }
    case "passkey_new": {
      const client = field("client_data");
      const auth = field("authenticator_data");
      const publicKey = field("public_key");
      return client && auth && publicKey
        ? {
          kind: "passkey_new",
          credential_id: credential,
          client_data: client,
          authenticator_data: auth,
          public_key: publicKey,
        }
        : null;
    }
    case "android": {
      const signature = field("signature");
      const publicKey = field("public_key");
      return signature
        ? {
          kind: "android",
          credential_id: credential,
          signature,
          ...(publicKey ? { public_key: publicKey } : {}),
        }
        : null;
    }
    default:
      return null;
  }
}

function text(value: unknown, max: number): string | null {
  return typeof value === "string" && value.length > 0 && value.length <= max ? value : null;
}

async function readBody(req: Request): Promise<Record<string, unknown> | null> {
  try {
    if (Number(req.headers.get("content-length")) > MAX_REQUEST_BYTES) {
      return null;
    }
    const raw = await req.text();
    if (new TextEncoder().encode(raw).byteLength > MAX_REQUEST_BYTES) {
      return null;
    }
    const body = JSON.parse(raw);
    return body && typeof body === "object" && !Array.isArray(body) ? body : null;
  } catch {
    return null;
  }
}
