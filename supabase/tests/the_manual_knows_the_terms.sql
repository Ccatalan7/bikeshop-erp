begin;
select no_plan();

-- El manual del taller lleva la garantía y las condiciones de recepción escritas desde los
-- ajustes (20261224040000): cambian al cambiar un plazo, una persona las puede corregir y
-- nunca le impiden a nadie guardar un ajuste. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.a() returns uuid language sql immutable as $$ select '5e7e0000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.sin_manual() returns uuid language sql immutable as $$ select '5e7e0000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.dice(p_key text) returns text language sql stable as $$
  select entry.body from public.shop_manual_entries entry where entry.tenant_id = pg_temp.a() and entry.fact_key = p_key $$;
create function pg_temp.pone(p_key text, p_value text) returns void language sql volatile as $$
  insert into public.company_settings (tenant_id, key, value) values (pg_temp.a(), p_key, p_value)
  on conflict (tenant_id, key) do update set value = excluded.value $$;

select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['shop_manual_terms_internal(uuid)', 'refresh_shop_manual_terms_internal(uuid)',
       'refresh_shop_manual_facts_all_internal()', 'shop_manual_follows_terms_internal()']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')), null, 'nadie las llama desde afuera');

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.a(), 'Taller con Plazos', 'plazos@example.invalid', 'America/Santiago', true),
  (pg_temp.sin_manual(), 'Taller sin Manual', 'sin-manual@example.invalid', 'America/Santiago', true);

-- Quien no lleva manual no recibe fichas, aunque cambie sus plazos.
insert into public.company_settings (tenant_id, key, value) values (pg_temp.sin_manual(), 'workshop_service_warranty_days', '30');
select is((select count(*)::integer from public.shop_manual_entries where tenant_id = pg_temp.sin_manual()), 0, 'sin manual no nace ninguna');

insert into public.shop_manual_entries (tenant_id, area, title, body, source_kind) values
  (pg_temp.a(), 'local', 'Abrir el local', 'Primero la cortina, después la alarma.', 'team');
select is(public.refresh_shop_manual_terms_internal(pg_temp.a()), 2, 'entran las dos');
select is(pg_temp.dice('garantia'),
  E'45 días por el trabajo y 6 meses por los repuestos nuevos que puso el taller, desde el día en que se entrega. Es sin perjuicio de la garantía legal.\n'
  || 'Cada entrega conserva la garantía con que salió: hasta cuándo dura lo dice su comprobante.', 'la garantía de partida');
select matches(pg_temp.dice('condiciones_recepcion'), 'todavía apagados.*ni se cobra bodegaje', 'con la recepción apagada, lo dice');
select matches(pg_temp.dice('condiciones_recepcion'), 'Si no las acepta, la bici se recibe igual', 'y qué se hace con quien no acepta (20261224050000)');
select matches(pg_temp.dice('condiciones_recepcion'), 'sin costo hasta 15 días después del aviso.*\$1\.000 por día, con tope de \$30\.000', 'y con qué plazos parte');
select is((select string_agg(distinct entry.source_kind || ' ' || entry.area, ', ' order by entry.source_kind || ' ' || entry.area)
     from public.shop_manual_entries entry where entry.tenant_id = pg_temp.a() and entry.fact_key is not null),
  'records clientes, records recepcion', 'con su origen y su lugar');

-- Repetirla sin cambios no toca nada.
update public.shop_manual_entries set refreshed_at = '2026-12-01 09:00-03' where tenant_id = pg_temp.a() and fact_key is not null;
select is(public.refresh_shop_manual_terms_internal(pg_temp.a()), 0, 'lo mismo no se vuelve a escribir');

-- Cambiar un plazo cambia el manual en el mismo guardado.
select pg_temp.pone('workshop_service_warranty_days', '60');
select pg_temp.pone('workshop_parts_warranty_months', '1');
select matches(pg_temp.dice('garantia'), '^60 días por el trabajo y 1 mes por los repuestos', 'la garantía nueva');
select pg_temp.pone('workshop_reception_mode', 'on');
select pg_temp.pone('workshop_pickup_free_days', '1');
select pg_temp.pone('workshop_storage_cap_amount', '0');
select matches(pg_temp.dice('condiciones_recepcion'), 'hasta 1 día después del aviso de que está lista; después, \$1\.000 por día\.', 'encendida, sin tope');
select matches(pg_temp.dice('condiciones_recepcion'), 'Si no quiere firmar, la bici se recibe igual', 'y qué se hace si no firma');
select pg_temp.pone('workshop_storage_daily_amount', '0');
select unalike(pg_temp.dice('condiciones_recepcion'), '%bodegaje no se cobra solo%', 'sin bodegaje no se habla de cobrarlo');
select pg_temp.pone('workshop_reception_mode', '+56 9 5555 0101');
select matches(pg_temp.dice('condiciones_recepcion'), 'todavía apagados', 'en prueba con un número, para el equipo sigue apagada');

-- Otro ajuste no la despierta.
update public.shop_manual_entries set refreshed_at = '2026-12-01 09:00-03' where tenant_id = pg_temp.a() and fact_key is not null;
select pg_temp.pone('workshop_notices_email_enabled', 'false');
select is((select count(*)::integer from public.shop_manual_entries where tenant_id = pg_temp.a() and refreshed_at > '2026-12-02'), 0, 'otro ajuste no las toca');

-- Sin garantía no inventa una.
select pg_temp.pone('workshop_service_warranty_days', '0');
select pg_temp.pone('workshop_parts_warranty_months', '0');
select is((select count(*)::integer from public.shop_manual_terms_internal(pg_temp.a()) where fact_key = 'garantia' and body is not null), 0, 'sin plazos no dice nada');

-- Un ajuste borrado vuelve a su valor de partida en la pasada de la semana.
delete from public.company_settings where tenant_id = pg_temp.a() and key in ('workshop_service_warranty_days', 'workshop_parts_warranty_months');
select ok(public.refresh_shop_manual_facts_all_internal() >= 1, 'la pasada de la semana las lleva');
select matches(pg_temp.dice('garantia'), '^45 días por el trabajo y 6 meses', 'y vuelve a lo de partida');

-- Lo que una persona retiró no vuelve.
update public.shop_manual_entries set retired_at = clock_timestamp() where tenant_id = pg_temp.a() and fact_key = 'garantia';
select pg_temp.pone('workshop_service_warranty_days', '90');
select matches(pg_temp.dice('garantia'), '^45 días', 'lo que dijo una persona manda');

-- Si el manual falla, el ajuste queda guardado.
alter table public.shop_manual_entries add constraint prueba_falla check (body not like '%77 días%') not valid;
update public.shop_manual_entries set retired_at = null where tenant_id = pg_temp.a() and fact_key = 'garantia';
select lives_ok($$select pg_temp.pone('workshop_service_warranty_days', '77')$$, 'guardar el plazo no falla');
select is((select value from public.company_settings where tenant_id = pg_temp.a() and key = 'workshop_service_warranty_days'), '77', 'y queda');

select * from finish();
rollback;
