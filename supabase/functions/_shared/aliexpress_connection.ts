// La cuenta con que el taller compra en AliExpress: el permiso, la vuelta y la
// renovación (20261228070000).
//
// El `state` lo crea la base, dura quince minutos y sirve una vez: es lo que
// dice de qué taller es la cuenta. Las llaves se guardan en Vault y nunca
// vuelven a la app. La contraseña la escribe la persona en AliExpress; el ERP
// no la ve.

import {
  type AliExpressApp,
  AliExpressError,
  aliExpressGateway,
  callAliExpressSystem,
} from "./aliexpress_client.ts";

type Db = {
  rpc: (name: string, args?: Record<string, unknown>) => PromiseLike<
    { data: unknown; error: { message?: string } | null }
  >;
};
type Fetch = typeof fetch;

export function aliExpressReturnUrl(): string {
  return `${Deno.env.get("SUPABASE_URL") ?? ""}/functions/v1/aliexpress-oauth`;
}

export function aliExpressAuthorizationUrl(state: string, app: AliExpressApp): string {
  const url = new URL(`${aliExpressGateway}/oauth/authorize`);
  url.searchParams.set("response_type", "code");
  url.searchParams.set("force_auth", "true");
  url.searchParams.set("client_id", app.key);
  url.searchParams.set("redirect_uri", aliExpressReturnUrl());
  url.searchParams.set("state", state);
  return url.toString();
}

/**
 * Prueba la clave antes de mandar a nadie a entrar en su cuenta: con un código
 * inventado, AliExpress revisa primero la firma. Sólo una firma mala dice que
 * no; sin red o con otro rechazo no se detiene a nadie.
 */
export async function aliExpressKeyWorks(
  app: AliExpressApp,
  request: Fetch = fetch,
  now: () => number = Date.now,
): Promise<boolean> {
  try {
    await callAliExpressSystem("/auth/token/create", { code: "0" }, app, request, now(), 5_000);
    return true;
  } catch (error) {
    return !(error instanceof AliExpressError && error.wrongKey);
  }
}

export type AliExpressTokens = {
  access: string;
  accessUntil: string;
  refresh: string;
  refreshUntil: string;
  account: string;
  buyerId: string;
};

/**
 * Las fechas salen de los segundos que faltan: `expire_time` depende del reloj
 * de ellos y `expires_in` no. Sin una llave que renueve no hay conexión.
 */
export function readAliExpressTokens(
  body: Record<string, unknown>,
  receivedAt: number,
): AliExpressTokens {
  const access = String(body.access_token ?? "");
  const refresh = String(body.refresh_token ?? "");
  const until = (seconds: unknown) => {
    const value = Number(seconds);
    return Number.isFinite(value) && value > 0 && value < 400 * 86_400
      ? new Date(receivedAt + value * 1000).toISOString()
      : null;
  };
  const accessUntil = until(body.expires_in);
  const refreshUntil = until(body.refresh_expires_in);
  if (!access || !refresh || !accessUntil || !refreshUntil) {
    throw new AliExpressError("tokens_incomplete");
  }
  return {
    access,
    accessUntil,
    refresh,
    refreshUntil,
    account: String(body.account ?? body.user_nick ?? "").slice(0, 200),
    buyerId: String(body.user_id ?? "").slice(0, 80),
  };
}

function storeArguments(tenantId: string, tokens: AliExpressTokens) {
  return {
    p_tenant_id: tenantId,
    p_access_token: tokens.access,
    p_access_until: tokens.accessUntil,
    p_refresh_token: tokens.refresh,
    p_refresh_until: tokens.refreshUntil,
    p_account: tokens.account,
    p_buyer_id: tokens.buyerId,
  };
}

/** La vuelta desde AliExpress. Devuelve lo que se lee en la ventana. */
export async function completeAliExpressConnection(
  url: URL,
  db: Db,
  app: AliExpressApp,
  request: Fetch = fetch,
  now: () => number = Date.now,
): Promise<{ status: number; text: string }> {
  const state = url.searchParams.get("state") ?? "";
  const { data, error } = await db.rpc("redeem_aliexpress_state", { p_state: state });
  if (error) throw new AliExpressError("state_unavailable");
  const pending = data as { tenant_id?: string; actor?: string } | null;
  if (!pending?.tenant_id) {
    return { status: 400, text: "El permiso venció. Conectar AliExpress de nuevo desde el ERP." };
  }
  const code = url.searchParams.get("code") ?? "";
  if (!code || code.length > 4_000) {
    return { status: 400, text: "AliExpress no quedó conectado: faltó aceptar el permiso." };
  }
  const tokens = readAliExpressTokens(
    await callAliExpressSystem("/auth/token/create", { code }, app, request, now()),
    now(),
  );
  const { data: stored, error: storeError } = await db.rpc("store_aliexpress_connection", {
    ...storeArguments(pending.tenant_id, tokens),
    p_actor: pending.actor ?? null,
    p_renewal_id: null,
  });
  if (storeError || stored !== true) throw new AliExpressError("store_failed");
  return {
    status: 200,
    text: "AliExpress quedó conectado con el ERP. Esta ventana se puede cerrar.",
  };
}

/** La renovación que pide la base con un boleto de un solo uso. */
export async function renewAliExpressConnection(
  tenantId: string,
  ticket: string,
  db: Db,
  app: AliExpressApp,
  request: Fetch = fetch,
  now: () => number = Date.now,
): Promise<{ status: number; body: Record<string, unknown> }> {
  const { data } = await db.rpc("redeem_aliexpress_renewal", {
    p_tenant_id: tenantId,
    p_ticket: ticket,
  });
  const pending = data as { renewal_id?: string; refresh_token?: string } | null;
  if (!pending?.renewal_id || !pending.refresh_token) {
    return { status: 401, body: { ok: false, error: "ticket_not_valid" } };
  }
  try {
    const tokens = readAliExpressTokens(
      await callAliExpressSystem(
        "/auth/token/refresh",
        { refresh_token: pending.refresh_token },
        app,
        request,
        now(),
      ),
      now(),
    );
    const { data: stored, error } = await db.rpc("store_aliexpress_connection", {
      ...storeArguments(tenantId, tokens),
      p_actor: null,
      p_renewal_id: pending.renewal_id,
    });
    if (error) throw new AliExpressError("store_failed");
    // Falso es que alguien autorizó de nuevo entre medio: su llave es la buena.
    return { status: 200, body: { ok: true, stored: stored === true } };
  } catch (error) {
    const failure = error instanceof AliExpressError ? error.code : "renewal_failed";
    await db.rpc("note_aliexpress_failure", {
      p_tenant_id: tenantId,
      p_renewal_id: pending.renewal_id,
      p_error: failure,
    });
    return { status: 502, body: { ok: false, error: failure } };
  }
}
