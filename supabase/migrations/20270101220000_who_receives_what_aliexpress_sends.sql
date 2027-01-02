-- Quién recibe lo que se pide en AliExpress (2027-01-01).
--
-- Un pedido hecho por la vía oficial lleva su dirección en cada llamada: no usa
-- la que la cuenta tiene guardada. Para Chile, además, exige el RUT de quien
-- recibe, porque lo pide la aduana. Nombre, RUT y teléfono los escribe una
-- persona una vez; quedan en Vault y sólo los lee el servidor al hacer un
-- pedido. Ninguna pantalla, registro ni respuesta los devuelve.

create or replace function public.chilean_tax_id_internal(p_value text)
returns text
language plpgsql
immutable
set search_path = pg_catalog, pg_temp
as $$
declare
  v_clean text := upper(regexp_replace(coalesce(p_value, ''), '[^0-9Kk]', '', 'g'));
  v_body text;
  v_sum integer := 0;
  v_step integer := 2;
  v_rest integer;
begin
  if v_clean !~ '^[0-9]{7,8}[0-9K]$' then
    return null;
  end if;
  v_body := left(v_clean, -1);
  for i in reverse length(v_body)..1 loop
    v_sum := v_sum + substr(v_body, i, 1)::integer * v_step;
    v_step := case when v_step = 7 then 2 else v_step + 1 end;
  end loop;
  v_rest := 11 - v_sum % 11;
  if right(v_clean, 1) <> (case v_rest when 11 then '0' when 10 then 'K' else v_rest::text end) then
    return null;
  end if;
  return v_body || '-' || right(v_clean, 1);
end;
$$;

-- La escribe una persona; quien llama es la base.
create or replace function public.save_aliexpress_receiver_internal(
  p_tenant_id uuid, p_name text, p_tax_id text, p_phone text)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public, vault, pg_temp
as $$
declare
  v_name text := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_tax_id text := public.chilean_tax_id_internal(p_tax_id);
  v_phone text := right(regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g'), 9);
  v_secret uuid;
  v_value text;
begin
  if not exists (select 1 from public.aliexpress_connections connection where connection.tenant_id = p_tenant_id) then
    raise exception 'aliexpress_not_connected' using errcode = '22023';
  end if;
  if v_name !~ '^\S+ \S' or length(v_name) > 60 then
    raise exception 'receiver_name_needs_two_words' using errcode = '22023';
  end if;
  if v_tax_id is null then
    raise exception 'receiver_tax_id_not_valid' using errcode = '22023';
  end if;
  if v_phone !~ '^9[0-9]{8}$' then
    raise exception 'receiver_phone_not_valid' using errcode = '22023';
  end if;
  v_value := jsonb_build_object('name', v_name, 'tax_id', v_tax_id, 'phone', v_phone)::text;
  select secret.id into v_secret from vault.secrets secret where secret.name = 'aliexpress_receiver:' || p_tenant_id::text;
  if v_secret is null then
    perform vault.create_secret(v_value, 'aliexpress_receiver:' || p_tenant_id::text, 'AliExpress: quién recibe');
  else
    perform vault.update_secret(v_secret, v_value, 'aliexpress_receiver:' || p_tenant_id::text, 'AliExpress: quién recibe');
  end if;
  return true;
end;
$$;

-- Sólo el servidor, al hacer un pedido. Nulo si nadie lo ha escrito.
create or replace function public.get_aliexpress_receiver(p_tenant_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, vault, pg_temp
as $$
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  return (
    select secret.decrypted_secret::jsonb
      from vault.decrypted_secrets secret
     where secret.name = 'aliexpress_receiver:' || p_tenant_id::text);
end;
$$;

revoke all on function public.chilean_tax_id_internal(text) from public, anon, authenticated, service_role;
revoke all on function public.save_aliexpress_receiver_internal(uuid, text, text, text) from public, anon, authenticated, service_role;
revoke all on function public.get_aliexpress_receiver(uuid) from public, anon, authenticated;
grant execute on function public.get_aliexpress_receiver(uuid) to service_role;
