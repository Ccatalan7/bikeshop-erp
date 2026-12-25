// La cuenta de Google que administra la ficha de Google Maps (Business
// Profile): el permiso, la vuelta desde Google y la llave de cada consulta.
//
// Google vuelve a `gmail-oauth`, la única dirección de regreso registrada en
// el cliente OAuth; un `state` que empieza con `gbp_` es de aquí. Ese state lo
// crea la base (start_google_business_connection_v1), dura quince minutos y
// sirve una vez: es lo que dice de qué taller es la cuenta. La llave se guarda
// en Vault y nunca vuelve a la app.

type Db = {
  rpc: (name: string, args?: Record<string, unknown>) => PromiseLike<
    { data: unknown; error: { message?: string } | null }
  >;
};
type Fetch = typeof fetch;

export const googleBusinessStatePrefix = "gbp_";
const businessScope = "https://www.googleapis.com/auth/business.manage";
const tokenUrl = "https://oauth2.googleapis.com/token";
export const businessInformationApi = "https://mybusinessbusinessinformation.googleapis.com/v1/";

export class GoogleBusinessError extends Error {}

export function googleBusinessReturnUrl(): string {
  return `${Deno.env.get("SUPABASE_URL") ?? ""}/functions/v1/gmail-oauth`;
}

export function googleBusinessAuthorizationUrl(state: string): string {
  const url = new URL("https://accounts.google.com/o/oauth2/v2/auth");
  url.searchParams.set("client_id", Deno.env.get("GMAIL_CLIENT_ID") ?? "");
  url.searchParams.set("redirect_uri", googleBusinessReturnUrl());
  url.searchParams.set("response_type", "code");
  url.searchParams.set("scope", `openid email ${businessScope}`);
  url.searchParams.set("access_type", "offline");
  url.searchParams.set("prompt", "select_account consent");
  url.searchParams.set("state", state);
  return url.toString();
}

/** `accounts/1/locations/2` o `locations/2` → `locations/2`. */
export function googleLocationName(raw: unknown): string | null {
  return /(?:^|\/)(locations\/\d+)$/.exec(String(raw ?? "").trim())?.[1] ?? null;
}

/** La vuelta desde Google. Devuelve lo que se lee en la ventana. */
export async function completeGoogleBusinessConnection(
  url: URL,
  db: Db,
  request: Fetch = fetch,
): Promise<{ status: number; text: string }> {
  const { data } = await db.rpc("redeem_google_business_state", {
    p_state: url.searchParams.get("state"),
  });
  const pending = data as { tenant_id?: string; actor?: string; google_location?: string } | null;
  if (!pending?.tenant_id) {
    return {
      status: 400,
      text:
        "El permiso venció. Conectar de nuevo desde el ERP: Configuración › Horario de atención.",
    };
  }
  const code = url.searchParams.get("code");
  if (!code) {
    return { status: 400, text: "Google Maps no quedó conectado: faltó aceptar el permiso." };
  }

  const tokens = await googleTokens({
    code,
    redirect_uri: googleBusinessReturnUrl(),
    grant_type: "authorization_code",
  }, request);
  const refreshToken = String(tokens.refresh_token ?? "");
  if (!String(tokens.scope ?? "").includes(businessScope) || !refreshToken) {
    return {
      status: 400,
      text:
        "Google Maps no quedó conectado: faltó marcar el permiso para administrar la ficha del negocio.",
    };
  }
  const authorization = { Authorization: `Bearer ${tokens.access_token}` };
  const location = googleLocationName(pending.google_location);
  const listing = location &&
    await request(`${businessInformationApi}${location}?readMask=name,title`, {
      headers: authorization,
      signal: AbortSignal.timeout(15_000),
    });
  if (!listing || !listing.ok) {
    if (listing) await listing.body?.cancel();
    return {
      status: 400,
      text: "Google Maps no quedó conectado: esa cuenta no administra la ficha del local.",
    };
  }
  await listing.body?.cancel();
  const person = await request("https://openidconnect.googleapis.com/v1/userinfo", {
    headers: authorization,
    signal: AbortSignal.timeout(15_000),
  }).then((response) => response.ok ? response.json() : {}).catch(() => ({}));

  const { error } = await db.rpc("store_google_business_connection", {
    p_tenant_id: pending.tenant_id,
    p_actor: pending.actor ?? null,
    p_refresh_token: refreshToken,
    p_account_email: String((person as { email?: string }).email ?? ""),
    p_location_name: location,
  });
  if (error) throw new GoogleBusinessError("google_store_failed");
  return {
    status: 200,
    text: "Google Maps quedó conectado con el ERP. Esta ventana se puede cerrar.",
  };
}

/** La llave de una consulta, o null si el taller no ha conectado la cuenta. */
export async function googleBusinessAccessToken(
  db: Db,
  tenantId: string,
  request: Fetch = fetch,
): Promise<string | null> {
  const { data, error } = await db.rpc("get_google_business_refresh_token", {
    p_tenant_id: tenantId,
  });
  if (error) throw new GoogleBusinessError("google_token_unavailable");
  if (!data) return null;
  const tokens = await googleTokens({
    refresh_token: String(data),
    grant_type: "refresh_token",
  }, request);
  return String(tokens.access_token ?? "") || null;
}

async function googleTokens(grant: Record<string, string>, request: Fetch) {
  const response = await request(tokenUrl, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      client_id: Deno.env.get("GMAIL_CLIENT_ID") ?? "",
      client_secret: Deno.env.get("GMAIL_CLIENT_SECRET") ?? "",
      ...grant,
    }),
    signal: AbortSignal.timeout(15_000),
  });
  const payload = await response.json().catch(() => ({})) as Record<string, unknown>;
  if (!response.ok || payload.error) {
    // `invalid_grant`: la persona quitó el permiso o Google lo venció.
    throw new GoogleBusinessError(
      payload.error === "invalid_grant" ? "google_reconnect" : `google_token_${response.status}`,
    );
  }
  return payload;
}
