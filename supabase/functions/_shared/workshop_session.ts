/// Pide la sesión de una persona activa del taller. `user_tenant_id` sólo
/// devuelve un taller con la ficha activa: un cliente del portal no la tiene.
export async function isWorkshopSession(
  authorization: string | null,
  fetcher: typeof fetch = fetch,
): Promise<boolean> {
  const bearer = (authorization ?? "").match(/^Bearer\s+(\S+)$/i)?.[1];
  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!bearer || !url || !anonKey || bearer === anonKey) return false;

  const response = await fetcher(`${url}/rest/v1/rpc/user_tenant_id`, {
    method: "POST",
    headers: {
      apikey: anonKey,
      Authorization: `Bearer ${bearer}`,
      "Content-Type": "application/json",
    },
    body: "{}",
  });
  if (!response.ok) {
    await response.body?.cancel();
    return false;
  }
  const tenant = await response.json();
  return typeof tenant === "string" && tenant.length > 0;
}
