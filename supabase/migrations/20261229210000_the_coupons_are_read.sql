-- Los cupones de AliExpress se leen solos (2026-12-29).
--
-- Las campañas quedaron anotadas con las fechas del año anterior (20261229200000). Faltaba
-- saber cuándo una abrió de verdad y con qué códigos. La vía oficial no lo dice: la función
-- que los trae es de los afiliados y esta aplicación no tiene permiso. AliExpress los pone en
-- la portada de cada país, y codigodescuentos.com los transcribe con su fecha cada vez que
-- cambian; su robots.txt permite que una IA la lea.
--
-- Claude lee esa página y la base decide: un código tiene que parecer un código, bajar entre
-- 4 y 35 % de su mínimo y venir con otro en la misma campaña, que no puede haber terminado ni
-- durar más de cuarenta días. Lo que no pasa no se guarda y la campaña sigue como esperada.
--
-- Con los códigos, el descuento deja de ser un promedio: el precio de AliExpress es el
-- oficial, menos lo que descuenta cada tienda, menos el cupón de la campaña en que se compra.

begin;

set local lock_timeout = '5s';

-- 1. Cuándo se lee ---------------------------------------------------------------------------

create table public.aliexpress_coupon_reads (
  country text primary key check (country ~ '^[A-Z]{2}$'),
  asked_at timestamptz,
  ticket_hash text,
  ticket_until timestamptz,
  read_at timestamptz,
  -- La huella de lo leído: si la página no cambió, no se le vuelve a preguntar a Claude.
  digest text,
  error text
);
alter table public.aliexpress_coupon_reads enable row level security;
revoke all on table public.aliexpress_coupon_reads from public, anon, authenticated, service_role;
comment on table public.aliexpress_coupon_reads is
  'Cuándo se leyó por última vez la página de cupones de AliExpress de cada país (20261229210000).';

create function public.ask_aliexpress_coupons_internal(p_now timestamptz default clock_timestamp())
returns boolean language plpgsql security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_day date := (p_now at time zone 'America/Santiago')::date;
  v_ticket text := encode(extensions.gen_random_bytes(32), 'hex');
  v_tenant uuid;
  v_near boolean;
begin
  -- Le sirve a quien compra en AliExpress con su cuenta conectada.
  select connection.tenant_id into v_tenant
    from public.aliexpress_connections connection
    join public.tenants shop on shop.id = connection.tenant_id and shop.is_active
   where connection.access_until > p_now
   order by connection.tenant_id limit 1;
  if v_tenant is null then
    return false;
  end if;
  -- Desde el día antes de una campaña y hasta ver sus códigos, cada tres horas. Después, o
  -- sin una cerca, una vez al día.
  select sale.state = 'expected' and sale.starts_on <= v_day + 1 into v_near
    from public.aliexpress_sale_internal(v_day) sale;
  insert into public.aliexpress_coupon_reads as reading (country, asked_at, ticket_hash, ticket_until)
  values ('CL', p_now, encode(extensions.digest(v_ticket || v_tenant::text, 'sha256'), 'hex'), p_now + interval '5 minutes')
  on conflict (country) do update
     set asked_at = excluded.asked_at, ticket_hash = excluded.ticket_hash, ticket_until = excluded.ticket_until
   where coalesce(reading.asked_at, '-infinity') < p_now - case when coalesce(v_near, false) then interval '170 minutes' else interval '20 hours' end;
  if not found then
    return false;
  end if;
  perform net.http_post(
    url := 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/aliexpress-coupons',
    headers := '{"Content-Type":"application/json","x-region":"sa-east-1"}'::jsonb,
    body := jsonb_build_object('tenant_id', v_tenant, 'ticket', v_ticket),
    timeout_milliseconds := 90000);
  return true;
end
$function$;

create function public.redeem_aliexpress_coupons(p_tenant_id uuid, p_ticket text)
returns jsonb language plpgsql security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_digest text;
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  update public.aliexpress_coupon_reads reading
     set ticket_hash = null, ticket_until = null
   where reading.country = 'CL' and reading.ticket_until > clock_timestamp()
     and reading.ticket_hash = encode(extensions.digest(coalesce(p_ticket, '') || coalesce(p_tenant_id::text, ''), 'sha256'), 'hex')
  returning coalesce(reading.digest, '') into v_digest;
  if not found then
    return null;
  end if;
  return jsonb_build_object('today', (clock_timestamp() at time zone 'America/Santiago')::date, 'digest', v_digest);
end
$function$;

-- 2. Qué es un cupón y cuál alcanza ------------------------------------------------------------

create function public.aliexpress_coupons_clean_internal(p_coupons jsonb)
returns jsonb language sql immutable
set search_path to 'pg_catalog'
as $function$
  select coalesce(jsonb_agg(jsonb_build_object('code', c.code, 'over', c.over, 'off', c.off) order by c.over, c.code), '[]'::jsonb)
    from (select distinct on (upper(btrim(x.code))) upper(btrim(x.code)) as code, round(x.over) as over, round(x.off) as off
            from jsonb_to_recordset(case when jsonb_typeof(p_coupons) = 'array' then p_coupons else '[]'::jsonb end) as x(code text, over numeric, off numeric)
           where upper(btrim(x.code)) ~ '^[A-Z][A-Z0-9]{3,15}$' and x.over between 5000 and 5000000
             and x.off between x.over * 0.04 and x.over * 0.35
           order by upper(btrim(x.code)), x.off) c
$function$;

-- El que más baja de los que alcanzan con esa suma, sin IVA y ya descontadas las tiendas.
create function public.aliexpress_coupon_for_internal(p_coupons jsonb, p_before numeric)
returns jsonb language sql immutable
set search_path to 'pg_catalog'
as $function$
  select c.value from jsonb_array_elements(coalesce(p_coupons, '[]'::jsonb)) c
   where (c.value ->> 'over')::numeric <= p_before
   order by (c.value ->> 'off')::numeric desc, c.value ->> 'code' limit 1
$function$;

-- Lo que la página dice que rige hoy. Devuelve cuántas campañas se guardaron.
create function public.store_aliexpress_coupons(p_digest text, p_sales jsonb, p_error text default null)
returns integer language plpgsql security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_day date := (clock_timestamp() at time zone 'America/Santiago')::date;
  v_sale record;
  v_row public.aliexpress_sales%rowtype;
  v_coupons jsonb;
  v_off numeric;
  v_from date;
  v_kept integer := 0;
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  update public.aliexpress_coupon_reads reading
     set read_at = clock_timestamp(), error = left(p_error, 80),
         -- Con un tropiezo se vuelve a leer la próxima vez.
         digest = case when p_error is null then left(p_digest, 80) else reading.digest end
   where reading.country = 'CL';
  if p_error is not null or p_sales is null or jsonb_typeof(p_sales) <> 'array' then
    return 0;
  end if;
  for v_sale in
    select left(btrim(regexp_replace(s.name, '\s+', ' ', 'g')), 40) as name, s.starts_on, s.ends_on, s.coupons
      from jsonb_to_recordset(p_sales) as s(name text, starts_on date, ends_on date, coupons jsonb) limit 3
  loop
    v_coupons := public.aliexpress_coupons_clean_internal(v_sale.coupons);
    continue when jsonb_array_length(v_coupons) < 2 or v_sale.ends_on is null or v_sale.ends_on not between v_day and v_day + 40;
    -- Si sus códigos ya rigen, no puede empezar después de hoy.
    v_from := case when v_sale.starts_on between v_sale.ends_on - 40 and v_day then v_sale.starts_on else v_day end;
    -- Lo que baja un pedido de ciento treinta mil, que es uno mediano.
    v_off := round(coalesce((public.aliexpress_coupon_for_internal(v_coupons, 130000) ->> 'off')::numeric, 0) / 130000, 3);
    select s.* into v_row from public.aliexpress_sales s
     where s.country = 'CL' and s.starts_on <= v_sale.ends_on and s.ends_on >= v_from
     order by s.state = 'expected', abs(s.starts_on - v_from), s.starts_on limit 1;
    if found then
      update public.aliexpress_sales s
         set starts_on = least(s.starts_on, v_from), ends_on = v_sale.ends_on, state = 'seen', off = v_off, coupons = v_coupons,
             source = 'https://codigodescuentos.com/aliexpress/chile/', seen_at = clock_timestamp()
       where s.country = 'CL' and s.starts_on = v_row.starts_on;
      v_from := least(v_row.starts_on, v_from);
    else
      insert into public.aliexpress_sales (country, starts_on, ends_on, name, state, off, coupons, source, seen_at)
      values ('CL', v_from, v_sale.ends_on, coalesce(nullif(v_sale.name, ''), 'Campaña'), 'seen', v_off, v_coupons,
              'https://codigodescuentos.com/aliexpress/chile/', clock_timestamp());
    end if;
    -- Una esperada no se encima con la que ya se vio.
    delete from public.aliexpress_sales s
     where s.country = 'CL' and s.state = 'expected' and s.starts_on > v_from and s.ends_on <= v_sale.ends_on;
    update public.aliexpress_sales s set starts_on = v_sale.ends_on + 1
     where s.country = 'CL' and s.state = 'expected' and s.starts_on > v_from and s.starts_on <= v_sale.ends_on;
    v_kept := v_kept + 1;
  end loop;
  return v_kept;
end
$function$;

-- La campaña de hoy o la que viene, como la leen las pantallas.
create function public.aliexpress_sale_json_internal(p_day date)
returns jsonb language sql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select jsonb_strip_nulls(jsonb_build_object('name', s.name, 'starts_on', s.starts_on, 'ends_on', s.ends_on, 'open', s.starts_on <= p_day,
           'expected', nullif(s.state = 'expected', false), 'off', s.off, 'coupons', nullif(s.coupons, '[]'::jsonb)))
    from public.aliexpress_sale_internal(p_day) s
$function$;

-- 3. Cuánto se paga de verdad -------------------------------------------------------------------

-- Lo que descuentan las tiendas, medido en las compras del último año, y encima el cupón de la
-- campaña en que se compra. El cupón se reconoce porque AliExpress lo reparte parejo: es el
-- menor descuento de toda la compra. Sin compras leídas no se descuenta nada de las tiendas.
create or replace function public.aliexpress_discount_internal(p_tenant_id uuid)
returns numeric language sql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with bought as (
    select left(known.created_text, 16) as at, sum(line.sale) as sale, sum(line.sale - line.discount) as net,
           min(line.discount / line.sale) as coupon, count(distinct known.order_id) as orders
      from public.aliexpress_orders known
     cross join lateral jsonb_to_recordset(known.lines) as line(sale numeric, discount numeric, paid numeric)
     where known.tenant_id = p_tenant_id and left(known.created_text, 10) >= to_char(current_date - 365, 'YYYY-MM-DD')
       and line.sale > 0 and line.paid > 0 and line.discount >= 0 and line.discount < line.sale
     group by 1
  ), stores as (
    -- En campaña las tiendas también bajan más: si hay compras con cupón, valen ésas.
    select 1 - sum(b.net / (1 - b.coupon)) / sum(b.sale) as off
      from bought b
     where b.orders >= 3 and (b.coupon >= 0.02 or not exists (select from bought other where other.orders >= 3 and other.coupon >= 0.02))
  )
  select least(greatest(round(1 - (1 - coalesce((select stores.off from stores), 0))
                                * (1 - coalesce((select sale.off from public.aliexpress_sale_internal(shop.today) sale
                                                  where sale.starts_on <= shop.today + 21), 0)), 2), 0), 0.5)
    from (select (clock_timestamp() at time zone public.workshop_time_zone_internal(p_tenant_id))::date as today) shop
$function$;

-- 4. El cupón que le toca a ese carro --------------------------------------------------------------

create function public.patch_function_internal(p_function regprocedure, p_edits jsonb)
returns void language plpgsql set search_path to 'pg_catalog' as $patch$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits) loop
    if cardinality(string_to_array(v_source, v_edit ->> 0)) <> 2 then
      raise exception 'Revisar %: %', p_function, left(v_edit ->> 0, 90);
    end if;
    v_source := replace(v_source, v_edit ->> 0, v_edit ->> 1);
  end loop;
  execute v_source;
end
$patch$;

select public.patch_function_internal('public.stock_supplier_turns_internal(uuid, timestamptz, jsonb)', jsonb_build_array(
  jsonb_build_array($a$         case when sale.starts_on is not null then jsonb_strip_nulls(jsonb_build_object(
           'name', sale.name, 'starts_on', sale.starts_on, 'ends_on', sale.ends_on, 'open', offer.open,
           'expected', nullif(sale.state = 'expected', false), 'off', sale.off, 'coupons', nullif(sale.coupons, '[]'::jsonb),
           -- Cuánto más se pagaría por lo mismo sin el cupón.
           'saves', round(offer.saves))) end,$a$,
$b$         case when sale.starts_on is not null then jsonb_strip_nulls(public.aliexpress_sale_json_internal(shop.today) || jsonb_build_object(
           -- Cuánto más se pagaría por lo mismo sin el cupón, y cuál alcanza.
           'saves', round(offer.saves), 'coupon', coupon.best)) end,$b$),
  jsonb_build_array($a$      select coalesce(sale.starts_on <= shop.today, false) as open, sale.starts_on - shop.today as days,
             o.counted * sale.off / (1 - sale.off) as saves) coupon$a$,
$b$      select coalesce(sale.starts_on <= shop.today, false) as open, sale.starts_on - shop.today as days, reach.best,
             case when sale.coupons <> '[]'::jsonb then coalesce((reach.best ->> 'off')::numeric, 0) * 1.19
                  else o.counted * sale.off / (1 - sale.off) end as saves
        from (select public.aliexpress_coupon_for_internal(sale.coupons, o.counted / (1 - sale.off) / 1.19) as best) reach) coupon$b$)));

drop function public.patch_function_internal(regprocedure, jsonb);

-- El aviso dice el código, si ya se sabe.
create or replace function public.stock_order_notice_internal(p_supplier text, p_things integer, p_payable numeric, p_needs jsonb, p_days integer, p_sale jsonb default null)
returns table(title text, body text)
language sql immutable
set search_path to 'pg_catalog', 'public'
as $function$
  select concat_ws(' · ', 'Toca pedir a ' || p_supplier, public.agent_money_internal(p_payable)),
         p_things || case when p_things = 1 then ' cosa' else ' cosas' end || ' en el carro: '
           || (select string_agg((n.value ->> 'label') || ' ×' || (n.value ->> 'suggest'), ', ' order by n.ord)
                 from jsonb_array_elements(p_needs) with ordinality n(value, ord) where n.ord <= 3)
           || case when p_things > 3 then ' y ' || (p_things - 3) || ' más' else '' end || '.'
           || coalesce(' Última compra hace ' || p_days || case when p_days = 1 then ' día.' else ' días.' end, '')
           || case when (p_sale ->> 'open')::boolean
                   then case when p_sale #>> '{coupon,code}' is not null
                                  then ' Cupón ' || (p_sale #>> '{coupon,code}') || ', −' || public.agent_money_internal((p_sale #>> '{coupon,off}')::numeric) || ', '
                             when (p_sale ->> 'expected')::boolean then ' Campaña esperada ' else ' Con cupón ' end
                          || public.aliexpress_sale_words_internal(p_sale) || '.' else '' end
$function$;

-- 5. El carro sabe en qué campaña se compra ------------------------------------------------------------

create or replace function public.aliexpress_connection_v1()
returns jsonb language plpgsql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_tenant_id uuid := public.stock_team_tenant_internal();
  v_connection public.aliexpress_connections%rowtype;
begin
  select connection.* into v_connection
    from public.aliexpress_connections connection
   where connection.tenant_id = v_tenant_id;
  return jsonb_strip_nulls(jsonb_build_object(
    'state', case
      when v_connection.access_secret_id is null then 'none'
      when v_connection.access_until > clock_timestamp() then 'active'
      else 'ended' end,
    'account', v_connection.account,
    'connected_at', v_connection.connected_at,
    'until', v_connection.refresh_until,
    'error', v_connection.last_error,
    'can_connect', public.can_edit_tenant_settings(v_tenant_id),
    'prices', nullif(public.aliexpress_prices_on_internal(v_tenant_id), false),
    'sale', public.aliexpress_sale_json_internal((clock_timestamp() at time zone public.workshop_time_zone_internal(v_tenant_id))::date),
    'read_at', (select max(quote.read_at) from public.aliexpress_quotes quote where quote.tenant_id = v_tenant_id),
    'reading', (select true from public.aliexpress_reads reading
                 where reading.tenant_id = v_tenant_id and reading.asked_at > clock_timestamp() - interval '3 minutes'
                   and (reading.finished_at is null or reading.finished_at < reading.asked_at))));
end
$function$;

revoke all on function public.ask_aliexpress_coupons_internal(timestamptz), public.aliexpress_coupons_clean_internal(jsonb),
  public.aliexpress_coupon_for_internal(jsonb, numeric), public.aliexpress_sale_json_internal(date)
  from public, anon, authenticated, service_role;
revoke all on function public.redeem_aliexpress_coupons(uuid, text), public.store_aliexpress_coupons(text, jsonb, text) from public, anon, authenticated;
grant execute on function public.redeem_aliexpress_coupons(uuid, text), public.store_aliexpress_coupons(text, jsonb, text) to service_role;

do $cron$
begin
  if to_regprocedure('cron.schedule(text,text,text)') is not null then
    perform cron.unschedule(jobid) from cron.job where jobname = 'vinabike_aliexpress_coupons';
    -- De 8 a 20 en Chile; la función decide si toca leer.
    perform cron.schedule('vinabike_aliexpress_coupons', '12 11-23 * * *', 'select public.ask_aliexpress_coupons_internal();');
  end if;
end
$cron$;

commit;
