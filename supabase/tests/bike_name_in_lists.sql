-- 20261222220000. La marca y el modelo de una bici son los de las listas del taller.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
create function pg_temp.id(n integer) returns uuid language sql immutable as $$
  select ('b1c0a000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller uno', 'uno@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller dos', 'dos@example.invalid', 'America/Santiago', true);
insert into public.customers (id, tenant_id, name) values (pg_temp.id(11), pg_temp.id(1), 'Persona uno'), (pg_temp.id(12), pg_temp.id(2), 'Persona dos');
insert into public.bike_brands (id, tenant_id, name) values (pg_temp.id(21), pg_temp.id(1), 'S-Works'), (pg_temp.id(22), pg_temp.id(2), 'Montaraz');
insert into public.bike_models (id, tenant_id, brand_id, name) values (pg_temp.id(31), pg_temp.id(1), pg_temp.id(21), 'Época');
create function pg_temp.bike(p_n integer, p_shop integer, p_brand text, p_model text) returns text language sql as $$
  insert into public.bikes (id, tenant_id, customer_id, brand, model)
  values (pg_temp.id(p_n), pg_temp.id(p_shop), pg_temp.id(10 + p_shop), p_brand, p_model) returning null::text
$$;
create function pg_temp.names(p_n integer) returns text language sql as $$
  select concat_ws(' / ', b.brand, k.name, b.model, m.name, k.tenant_id = b.tenant_id and m.tenant_id = b.tenant_id and m.brand_id = k.id)
    from public.bikes b left join public.bike_brands k on k.id = b.brand_id left join public.bike_models m on m.id = b.model_id where b.id = pg_temp.id(p_n)
$$;

select pg_temp.bike(41, 1, ' s works', 'EPOCA ');
select is(pg_temp.names(41), ' s works / S-Works / EPOCA  / Época / t', 'reconoce el nombre escrito distinto y no lo cambia en la bici');
select is((select count(*)::integer from public.bike_brands where tenant_id = pg_temp.id(1)), 1, 'sin repetir la marca');

select pg_temp.bike(42, 1, 'Montaraz', 'Cumbre 5');
select is(pg_temp.names(42), 'Montaraz / Montaraz / Cumbre 5 / Cumbre 5 / t', 'lo que no estaba se agrega');
select isnt((select brand_id from public.bikes where id = pg_temp.id(42)), pg_temp.id(22), 'en su taller, no en el otro');
select pg_temp.bike(43, 1, 'MONTARAZ', 'cumbre-5');
select is((select count(*)::integer from public.bikes a join public.bikes b using (brand_id, model_id) where a.id = pg_temp.id(42) and b.id = pg_temp.id(43)), 1,
  'la segunda es la misma');

select pg_temp.bike(44, 1, '-', 'Sin marca');
select pg_temp.bike(45, 1, null, 'Suelta');
select is((select count(*)::integer from public.bikes where id in (pg_temp.id(44), pg_temp.id(45)) and brand_id is null and model_id is null), 2, 'sin marca no hay modelo que anotar');
select pg_temp.bike(46, 1, 'Montaraz', null);
select ok((select brand_id is not null and model_id is null from public.bikes where id = pg_temp.id(46)), 'con sólo la marca, sólo la marca');

-- Cambiar el nombre cambia el enlace; editar otra cosa no toca nada.
update public.bikes set brand = 'S-Works', model = 'Época', brand_id = null, model_id = null where id = pg_temp.id(43);
select is((select brand_id::text || model_id::text from public.bikes where id = pg_temp.id(43)), pg_temp.id(21)::text || pg_temp.id(31)::text, 'otro nombre, otro enlace');

-- Lo que alguien borra de la lista no vuelve solo.
delete from public.bike_models where tenant_id = pg_temp.id(1) and name = 'Cumbre 5';
select is((select count(*)::integer from public.bike_models where tenant_id = pg_temp.id(1) and name = 'Cumbre 5'), 0, 'el modelo borrado no vuelve');
delete from public.bike_brands where tenant_id = pg_temp.id(1) and name = 'Montaraz';
select is((select count(*)::integer from public.bike_brands where tenant_id = pg_temp.id(1) and name = 'Montaraz'), 0, 'la marca borrada tampoco');
select ok((select brand_id is null and brand = 'Montaraz' from public.bikes where id = pg_temp.id(42)), 'la bici sigue diciendo lo suyo');
update public.bikes set color = 'Rojo' where id = pg_temp.id(42);
select ok((select brand_id is null from public.bikes where id = pg_temp.id(42)), 'ni al editar otro dato');
-- Las que quedaron sin enlace desde antes se enlazan con pasarlas por aquí.
update public.bikes set brand_id = brand_id where id = pg_temp.id(42);
select ok((select brand_id is not null and model_id is not null from public.bikes where id = pg_temp.id(42)), 'y las viejas se enlazan una vez');

select is((select count(*)::integer from unnest(array['anon', 'authenticated', 'service_role']) r
            where has_function_privilege(r, 'public.bike_name_in_lists_internal()', 'execute')
               or has_function_privilege(r, 'public.bike_name_key_internal(text)', 'execute')), 0, 'nadie las llama por fuera');

-- Cuándo terminó la lectura.
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'bike_camera_mode', 'test')
  on conflict (tenant_id, key) do update set value = excluded.value;
insert into public.bike_photo_sets (id, tenant_id, created_by, files, portrait_status) values (pg_temp.id(51), pg_temp.id(1), pg_temp.id(99), '{full}', 'failed');
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select public.bike_photo_read_finish_v2(pg_temp.id(1), pg_temp.id(51), 'see', '{full}', null, 'corte', null);
select ok((select reading_at is null from public.bike_photo_sets where id = pg_temp.id(51)), 'una lectura que falló no cuenta');
select public.bike_photo_read_finish_v2(pg_temp.id(1), pg_temp.id(51), 'lookup', '{full}', '{"clear":true}', null, null);
select ok((select reading_at > now() - interval '1 minute' from public.bike_photo_sets where id = pg_temp.id(51)), 'la buena sí');
select * from finish();
rollback;
