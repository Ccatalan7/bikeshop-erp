// La vía oficial de AliExpress (Open Platform, aplicación «Drop Shipping»).
//
// Firma: HMAC-SHA256 con la clave de la aplicación sobre los datos ordenados
// por nombre, pegados nombre y valor. Las de sistema (`/auth/token/…`) llevan
// además su ruta adelante; las de negocio van a `/sync` con el nombre en
// `method`. Está probada contra los dos ejemplos resueltos de su documentación
// (docs 1366 y 1367).
//
// Un error sale con su código y el número del pedido, que es lo que pide su
// soporte. Nunca con la llave ni con la dirección completa.

export const aliExpressGateway = "https://api-sg.aliexpress.com";

type Fetch = typeof fetch;
export type AliExpressApp = { key: string; secret: string };

export class AliExpressError extends Error {
  constructor(
    readonly code: string,
    readonly detail = "",
    readonly requestId = "",
  ) {
    super(code);
  }

  /** La autorización ya no sirve: hay que autorizar de nuevo. */
  get reconnect(): boolean {
    return /AccessToken|RefreshToken|InvalidSession|invalid-session|MissingAccessToken/i.test(
      this.code,
    );
  }

  /** La clave de la aplicación no es la que entregó AliExpress. */
  get wrongKey(): boolean {
    return /IncompleteSignature|InvalidApp/i.test(this.code);
  }

  /** Ese pedido no es de la cuenta conectada. */
  get notOurs(): boolean {
    return /insufficient-permission/i.test(this.code);
  }

  /** Demasiadas preguntas seguidas: corta un segundo o más. */
  get tooFast(): boolean {
    return /CallLimit/i.test(this.code);
  }

  /** Vale la pena repetir lo mismo dentro de un momento. Sólo para leer. */
  get temporary(): boolean {
    return /CallLimit|ServiceUnavailable|ServiceTimeout|InternalError|timeout|^http_5|^isp\./i
      .test(this.code);
  }
}

export function aliExpressApp(): AliExpressApp | null {
  // Se pegan a mano: un espacio o un salto de línea de más daría otra firma.
  const key = (Deno.env.get("ALIEXPRESS_APP_KEY") ?? "").trim();
  const secret = (Deno.env.get("ALIEXPRESS_APP_SECRET") ?? "").trim();
  return /^\d+$/.test(key) && secret ? { key, secret } : null;
}

export async function signAliExpress(
  params: Record<string, string>,
  secret: string,
  path = "",
): Promise<string> {
  const text = path +
    Object.keys(params).filter((name) => name !== "sign").sort()
      .map((name) => name + params[name]).join("");
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const digest = await crypto.subtle.sign("HMAC", key, encoder.encode(text));
  return [...new Uint8Array(digest)]
    .map((byte) => byte.toString(16).padStart(2, "0")).join("").toUpperCase();
}

async function send(
  url: string,
  params: Record<string, string>,
  request: Fetch,
  timeoutMs: number,
): Promise<Record<string, unknown>> {
  let response: Response;
  try {
    response = await request(url, {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded;charset=utf-8" },
      body: new URLSearchParams(params),
      signal: AbortSignal.timeout(timeoutMs),
    });
  } catch (error) {
    throw new AliExpressError(
      error instanceof Error && error.name === "TimeoutError" ? "timeout" : "network",
    );
  }
  const body = await response.json().catch(() => null);
  if (body === null || typeof body !== "object") {
    throw new AliExpressError(`http_${response.status}`);
  }
  return body as Record<string, unknown>;
}

const text = (value: unknown) =>
  typeof value === "string" || typeof value === "number" ? String(value) : "";

/** Los tres modos en que contesta un rechazo: de la puerta, de negocio y suelto. */
function refusal(body: Record<string, unknown>): AliExpressError | null {
  const inner = body.error_response as Record<string, unknown> | undefined;
  const source = inner && typeof inner === "object" ? inner : body;
  const code = text(source.sub_code) || text(source.code);
  if (!inner && (code === "" || code === "0")) return null;
  return new AliExpressError(
    (code || "unknown").slice(0, 80),
    (text(source.sub_msg) || text(source.msg) || text(source.message)).slice(0, 240),
    text(source.request_id).slice(0, 80),
  );
}

/** Pedir y renovar las llaves. */
export async function callAliExpressSystem(
  path: "/auth/token/create" | "/auth/token/refresh",
  params: Record<string, string>,
  app: AliExpressApp,
  request: Fetch = fetch,
  now = Date.now(),
  timeoutMs = 20_000,
): Promise<Record<string, unknown>> {
  const all: Record<string, string> = {
    ...params,
    app_key: app.key,
    sign_method: "sha256",
    timestamp: String(now),
  };
  all.sign = await signAliExpress(all, app.secret, path);
  const body = await send(`${aliExpressGateway}/rest${path}`, all, request, timeoutMs);
  const refused = refusal(body);
  if (refused) throw refused;
  return body;
}

/** Una consulta de negocio. Devuelve lo que viene dentro de `…_response`. */
export async function callAliExpress(
  method: string,
  params: Record<string, string>,
  app: AliExpressApp,
  accessToken: string,
  request: Fetch = fetch,
  { timeoutMs = 20_000, now = Date.now() } = {},
): Promise<Record<string, unknown>> {
  const all: Record<string, string> = {
    ...params,
    method,
    app_key: app.key,
    access_token: accessToken,
    sign_method: "sha256",
    timestamp: String(now),
  };
  all.sign = await signAliExpress(all, app.secret);
  const body = await send(`${aliExpressGateway}/sync`, all, request, timeoutMs);
  const envelope = body[`${method.replaceAll(".", "_")}_response`];
  if (envelope && typeof envelope === "object") return envelope as Record<string, unknown>;
  throw refusal(body) ?? new AliExpressError("unexpected_answer");
}

/**
 * Las preguntas de una lectura, a cinco por segundo: con más, AliExpress corta
 * (AppApiCallLimit). Sólo se leen datos, así que un tropiezo se repite. Pasado el
 * plazo, o sin autorización (`stop`), no se pregunta más.
 */
export function aliExpressReader(
  app: AliExpressApp,
  accessToken: string,
  request: Fetch = fetch,
  {
    deadline = Date.now() + 110_000,
    pause = (ms: number): Promise<unknown> => new Promise((go) => setTimeout(go, ms)),
    gap = 200,
  } = {},
) {
  let free = 0;
  let stopped = false;
  return {
    stop: () => {
      stopped = true;
    },
    ask: async (
      method: string,
      params: Record<string, string>,
    ): Promise<Record<string, unknown>> => {
      for (let turn = 1;; turn += 1) {
        const now = Date.now();
        const start = Math.max(now, free);
        free = start + gap;
        if (start > now) await pause(start - now);
        if (stopped || Date.now() > deadline) throw new AliExpressError("out_of_time");
        try {
          return await callAliExpress(method, params, app, accessToken, request);
        } catch (error) {
          const again = error instanceof AliExpressError &&
            (error.tooFast ? turn < 4 : error.temporary && turn < 2);
          if (!again) throw error;
          await pause(1_500 * turn);
        }
      }
    },
  };
}

/**
 * Sus listas vienen envueltas en un objeto con el nombre del tipo
 * (`delivery_options.delivery_option_d_t_o`), y a veces peladas.
 */
export function aliExpressList(value: unknown): Record<string, unknown>[] {
  const rows = Array.isArray(value)
    ? value
    : value && typeof value === "object"
    ? Object.values(value).find(Array.isArray) ??
      Object.values(value).filter((entry) => entry && typeof entry === "object")
    : [];
  return (rows as unknown[]).filter((row): row is Record<string, unknown> =>
    row !== null && typeof row === "object" && !Array.isArray(row)
  );
}
