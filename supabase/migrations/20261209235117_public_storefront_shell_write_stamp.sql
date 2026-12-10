-- La tienda pregunta «¿cambió el armazón?» con una estampa que mueven las
-- escrituras de sus fuentes, sin armarlo (R-40, 2026-12-09).
--
-- Medido el 2026-12-09 con pg_stat_statements (5,96 días desde el reinicio
-- del 2026-12-04): get_public_storefront_shell_if_changed_v1 era el 4,74 %
-- del tiempo de la base, 12.463 llamadas (~2.090 al día) a 42,5 ms y 1.440
-- bloques cada una. Para responder «no cambió» armaba el armazón entero
-- (ajustes públicos, menús, páginas, categorías, tramos de despacho y las
-- marcas de los menús: ~212 kB) y le sacaba su md5: ahorraba el tráfico
-- (20261031010000), no el trabajo. Y como el armazón y sus funciones son SQL
-- con SET, Postgres 17 los planificaba de nuevo en cada llamada.
--
-- Ahora la estampa sale de las versiones de lo que el armazón lee:
--   * cada fila que pueden leer sus funciones, por su versión (xmin y ctid):
--     la fila del taller, y del taller sus ajustes, bloques, menús, páginas,
--     categorías, zonas, tramos y categorías de bicicleta del despacho,
--     además de las marcas que nombran sus menús. Toda escritura que
--     confirma deja otra versión (otro xmin), y un borrado saca la fila;
--   * la versión del código que lo arma (pg_proc) y de las políticas de
--     esas tablas (pg_policy): una migración que cambia el armazón también
--     mueve la estampa.
-- Se lee en la misma foto (snapshot) en que se arma el armazón, así que la
-- estampa nunca es más nueva que el armazón que acompaña. Los contadores de
-- pg_stat, que usa la estampa de las páginas, no sirven aquí: se mueven sin
-- foto, y una edición confirmada justo entre la foto y su lectura dejaría
-- guardado un armazón viejo bajo una estampa nueva.
--
-- Ninguna fuente cambia con una venta ni con el stock: desde el reinicio del
-- 2026-12-04, sólo la sincronización diaria de reseñas de Google (14 ajustes
-- de una vez) y una página. El armazón se arma sólo cuando la estampa
-- cambió. Las dos funciones nuevas son plpgsql, que guarda su plan entre
-- llamadas, y la estampa usa siempre el plan genérico: en modo auto,
-- Postgres la volvía a planificar en cada llamada.
--
-- La respuesta es la misma de antes: {stamp, shell}, y sólo {stamp} cuando
-- la estampa que trae quien pregunta sigue vigente. Para el servidor de la
-- tienda la estampa es texto opaco (services/storefront_html la compara y la
-- devuelve tal cual): con la fórmula nueva no calza con la que guardó, así
-- que cada instancia recibe el armazón una vez. Al aplicarse, esta
-- migración compara, como la llave pública y para cada taller, lo que
-- responde antes y después.
--
-- Una lectura nueva del armazón tiene que entrar en la estampa:
-- supabase/manual_checks/verify_public_storefront_shell_write_stamp.sql y
-- supabase/tests/public_storefront_shell_write_stamp.sql siguen los cuerpos
-- de sus funciones y fallan cuando el armazón lee una tabla o llama una
-- función que la estampa no nombra.
--
-- Volver atrás:
-- supabase/manual_checks/recovery/rollback_20261209235117_public_storefront_shell_write_stamp.sql.

begin;

set local lock_timeout = '5s';

-- 1. Lo que responde hoy, como la llave pública, para cada taller.
create temporary table shell_stamp_cases (
  tenant_id uuid primary key,
  before_answer jsonb,
  after_answer jsonb,
  after_current jsonb,
  after_previous jsonb
) on commit drop;

insert into shell_stamp_cases (tenant_id)
select tenant.id from public.tenants tenant;

grant select, update on shell_stamp_cases to anon;

set local role anon;
update shell_stamp_cases
   set before_answer =
         public.get_public_storefront_shell_if_changed_v1(tenant_id, null);
reset role;

-- 2. La estampa: las versiones de lo que el armazón lee, nunca sus valores.
-- Of each row, its version: xmin and ctid, in id order. Every committed
-- insert or update leaves on its row the id of a transaction no row had
-- before, and a delete takes a row away; the ctid also tells apart two
-- writes to one row inside one transaction, which share their xmin (and the
-- xmin, a slot reused after a vacuum). The plan is the generic one: in
-- plan_cache_mode auto Postgres kept planning this query again on every call
-- (~1 ms), and its plan does not depend on the shop.
create or replace function public.get_public_storefront_shell_stamp_v1(
  p_tenant_id uuid
)
returns text
language plpgsql
stable
security definer
set search_path = ''
set plan_cache_mode = force_generic_plan
as $$
begin
  return pg_catalog.md5(
    'shell-stamp-v1:' || coalesce(p_tenant_id::text, '')
    || '|tenant:' || coalesce((
         select tn.xmin::text || ':' || tn.ctid::text
           from public.tenants tn
          where tn.id = p_tenant_id), '')
    || '|settings:' || coalesce((
         select pg_catalog.string_agg(
                  ws.xmin::text || ':' || ws.ctid::text, ',' order by ws.id)
           from public.website_settings ws
          where ws.tenant_id = p_tenant_id), '')
    || '|blocks:' || coalesce((
         select pg_catalog.string_agg(
                  wb.xmin::text || ':' || wb.ctid::text, ',' order by wb.id)
           from public.website_blocks wb
          where wb.tenant_id = p_tenant_id), '')
    || '|navigation:' || coalesce((
         select pg_catalog.string_agg(
                  wn.xmin::text || ':' || wn.ctid::text, ',' order by wn.id)
           from public.website_navigation wn
          where wn.tenant_id = p_tenant_id), '')
    || '|pages:' || coalesce((
         select pg_catalog.string_agg(
                  wp.xmin::text || ':' || wp.ctid::text, ',' order by wp.id)
           from public.website_pages wp
          where wp.tenant_id = p_tenant_id), '')
    || '|categories:' || coalesce((
         select pg_catalog.string_agg(
                  pc.xmin::text || ':' || pc.ctid::text, ',' order by pc.id)
           from public.product_categories pc
          where pc.tenant_id = p_tenant_id), '')
    || '|zones:' || coalesce((
         select pg_catalog.string_agg(
                  sz.xmin::text || ':' || sz.ctid::text, ',' order by sz.id)
           from public.online_shipping_zones sz
          where sz.tenant_id = p_tenant_id), '')
    || '|tiers:' || coalesce((
         select pg_catalog.string_agg(
                  st.xmin::text || ':' || st.ctid::text, ',' order by st.id)
           from public.online_shipping_rate_tiers st
          where st.tenant_id = p_tenant_id), '')
    || '|bike_categories:' || coalesce((
         select pg_catalog.string_agg(
                  sb.xmin::text || ':' || sb.ctid::text, ',' order by sb.category_id)
           from public.online_shipping_bike_categories sb
          where sb.tenant_id = p_tenant_id), '')
    -- The brands its menus name. The shell matches a brand when its id, as
    -- text, is the item's value trimmed and in lower case; an id as text is
    -- always that canonical form, so the same brands are the ones whose id
    -- is that value when the value has the form, found by the primary key.
    -- A value that is not an id names none and is never cast. Hidden items
    -- and inactive or other shops' brands count too: an edit that shows
    -- them moves the stamp either way.
    || '|brands:' || coalesce((
         select pg_catalog.string_agg(
                  pb.xmin::text || ':' || pb.ctid::text, ',' order by pb.id)
           from public.product_brands pb
          where pb.id = any (array(
                  select pg_catalog.lower(pg_catalog.btrim(nav.link_value))::uuid
                    from public.website_navigation nav
                   where nav.tenant_id = p_tenant_id
                     and nav.link_type = 'brand'
                     and pg_catalog.lower(pg_catalog.btrim(nav.link_value))
                           ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                ))), '')
    -- The code that answers and builds the shell: a migration that replaces
    -- one of these functions moves the stamp.
    || '|code:' || coalesce((
         select pg_catalog.string_agg(
                  fn.xmin::text || ':' || fn.ctid::text, ',' order by fn.oid)
           from pg_catalog.pg_proc fn
          where fn.pronamespace = 'public'::pg_catalog.regnamespace
            and fn.proname = any (array[
                  'get_public_storefront_shell_if_changed_v1',
                  'get_public_storefront_shell_stamp_v1',
                  'get_public_storefront_shell_v1',
                  'get_public_store_data',
                  'get_public_online_shipping_tiers',
                  'online_shipping_bike_category_ids_internal',
                  'website_setting_is_sensitive'
                ]::name[])), '')
    -- Who may read which row of those tables: the shell reads part of them
    -- as the caller.
    || '|policies:' || coalesce((
         select pg_catalog.string_agg(
                  pol.xmin::text || ':' || pol.ctid::text, ',' order by pol.oid)
           from pg_catalog.pg_policy pol
           join pg_catalog.pg_class rel on rel.oid = pol.polrelid
          where rel.relnamespace = 'public'::pg_catalog.regnamespace
            and rel.relname = any (array[
                  'tenants',
                  'website_settings',
                  'website_blocks',
                  'website_navigation',
                  'website_pages',
                  'product_categories',
                  'online_shipping_zones',
                  'online_shipping_rate_tiers',
                  'online_shipping_bike_categories',
                  'product_brands'
                ]::name[])), '')
  );
end;
$$;

comment on function public.get_public_storefront_shell_stamp_v1(uuid) is
  'La estampa del armazón de la tienda (R-40, 20261209235117): un md5 de las versiones (xmin y ctid, en orden de id) de cada fila que leen las funciones de get_public_storefront_shell_v1 —el taller y, del taller, sus ajustes, bloques, menús, páginas, categorías, zonas, tramos y categorías de bicicleta del despacho, más las marcas que nombran sus menús— y de su código (pg_proc) y sus políticas (pg_policy). Toda escritura de una fuente la mueve; una venta o el stock, no. Dice que algo cambió, nunca qué.';

revoke all on function public.get_public_storefront_shell_stamp_v1(uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.get_public_storefront_shell_stamp_v1(uuid)
  to anon, authenticated, service_role;

-- 3. La pregunta del servidor: el armazón se arma sólo cuando la estampa que
-- trae dejó de ser la vigente. Corre como quien pregunta, igual que antes.
create or replace function public.get_public_storefront_shell_if_changed_v1(
  p_tenant_id uuid,
  p_known_stamp text default null
)
returns jsonb
language plpgsql
stable
set search_path = public, pg_temp
as $$
declare
  v_stamp constant text :=
    public.get_public_storefront_shell_stamp_v1(p_tenant_id);
begin
  if v_stamp = p_known_stamp then
    return jsonb_build_object('stamp', v_stamp);
  end if;
  return jsonb_build_object(
    'stamp', v_stamp,
    'shell', public.get_public_storefront_shell_v1(p_tenant_id)
  );
end;
$$;

comment on function public.get_public_storefront_shell_if_changed_v1(uuid, text) is
  'El armazón de cada página pública con su estampa (get_public_storefront_shell_stamp_v1, R-40). Cuando p_known_stamp sigue vigente responde sólo {stamp} sin armar nada: el armazón (~212 kB) se arma y viaja sólo cuando cambió. Security invoker sobre get_public_storefront_shell_v1.';

revoke all on function public.get_public_storefront_shell_if_changed_v1(uuid, text)
  from public, anon, authenticated, service_role;
grant execute on function public.get_public_storefront_shell_if_changed_v1(uuid, text)
  to anon, authenticated, service_role;

-- 4. Lo que responde ahora, como la llave pública: con la estampa en blanco,
-- con la vigente y con la que guardaba hasta hoy.
set local role anon;
update shell_stamp_cases
   set after_answer =
         public.get_public_storefront_shell_if_changed_v1(tenant_id, null);
update shell_stamp_cases
   set after_current = public.get_public_storefront_shell_if_changed_v1(
         tenant_id, after_answer ->> 'stamp'),
       after_previous = public.get_public_storefront_shell_if_changed_v1(
         tenant_id, before_answer ->> 'stamp');
reset role;

do $verify$
declare
  v_case record;
  v_cases integer := 0;
begin
  for v_case in select * from shell_stamp_cases order by tenant_id loop
    v_cases := v_cases + 1;

    if coalesce(v_case.after_answer ->> 'stamp', '') !~ '^[0-9a-f]{32}$'
       or v_case.after_answer ->> 'stamp'
            is distinct from public.get_public_storefront_shell_stamp_v1(
              v_case.tenant_id) then
      raise exception 'shell stamp: shop % has no stamp of its own',
        v_case.tenant_id;
    end if;

    -- The same shell, byte for byte.
    if not (v_case.before_answer ? 'shell')
       or not (v_case.after_answer ? 'shell')
       or (v_case.after_answer -> 'shell')::text
            is distinct from (v_case.before_answer -> 'shell')::text then
      raise exception 'shell stamp: shop % gets another shell than before',
        v_case.tenant_id;
    end if;

    -- With the stamp in force, only the stamp.
    if v_case.after_current is distinct from
         jsonb_build_object('stamp', v_case.after_answer ->> 'stamp') then
      raise exception 'shell stamp: shop % with its current stamp gets more than the stamp',
        v_case.tenant_id;
    end if;

    -- With the stamp a store server kept until today, the shell again.
    if v_case.after_previous ->> 'stamp'
         is distinct from v_case.after_answer ->> 'stamp'
       or (v_case.after_previous -> 'shell')::text
            is distinct from (v_case.before_answer -> 'shell')::text then
      raise exception 'shell stamp: shop % with the stamp it kept does not get the shell again',
        v_case.tenant_id;
    end if;
  end loop;

  -- A copy with production's structure but none of its rows (the pgTAP
  -- copy) has no shops and so nothing to compare.
  if v_cases = 0 and exists (select 1 from public.tenants) then
    raise exception 'shell stamp: no shop was compared';
  end if;
end
$verify$;

commit;
