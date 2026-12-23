begin;
select no_plan();

-- Un trabajo con dos bicis, y la que sale (20261220081507): de quién es el pedido, qué queda
-- pendiente en cada una, y la fila de «Hoy» de la que no está en ningún trabajo. Necesita la
-- forma de producción: scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('b1c10000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Dos Bicis', 'dosbicis@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Vecino', 'vecino-dosbicis@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'equipo' || n || '-dosbicis@example.invalid', '', now(), '{}', '{}', now(), now()
  from unnest(array[11, 12]) n;
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true), (pg_temp.id(12), pg_temp.id(2), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values
  (pg_temp.id(21), pg_temp.id(1), 'Persona Dos', true), (pg_temp.id(22), pg_temp.id(1), 'Persona Otra', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model, wheel_size)
select pg_temp.id(n), pg_temp.id(1), pg_temp.id(21), case when n % 2 = 1 then 'Norte' else 'Surena' end, 'Bici ' || n, '29'
  from generate_series(31, 56) n;
insert into public.product_categories (id, tenant_id, name, full_path) values
  (pg_temp.id(101), pg_temp.id(1), 'Cámaras', 'Componentes / Ruedas / Cámaras'),
  (pg_temp.id(102), pg_temp.id(1), 'Frenos', 'Servicio / Frenos'),
  (pg_temp.id(103), pg_temp.id(1), 'Ruedas', 'Servicio / Ruedas');
update public.product_categories c set full_path = v.p
  from (values (101, 'Componentes / Ruedas / Cámaras'), (102, 'Servicio / Frenos'), (103, 'Servicio / Ruedas')) v(n, p)
 where c.id = pg_temp.id(v.n) and c.full_path is distinct from v.p;
insert into public.products (id, tenant_id, name, sku, price, cost, is_service, product_type, is_active, category_id, inventory_qty)
select pg_temp.id(v.n), pg_temp.id(1), v.name, 'DOS-' || v.n, v.price, 0, v.service, case when v.service then 'service' else 'product' end,
       true, pg_temp.id(v.cat), v.stock
  from (values (201, 'CAMARA 29 X 1.75/2.35 V/AMERICANA 48mm', 9000, false, 101, 4),
               (211, 'Mantención de freno', 7000, true, 102, null),
               (212, 'Mantención de maza', 11000, true, 103, null)) v(n, name, price, service, cat, stock);

-- Un trabajo con sus bicis. La primera es la del trabajo, como lo deja el formulario.
create function pg_temp.job(p_n integer, p_request text, p_bikes integer[], p_own text[] default '{}', p_customer integer default 21) returns void language plpgsql as $$
begin
  insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
    quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by)
  values (pg_temp.id(p_n), pg_temp.id(1), 'PG-DOS-' || p_n, pg_temp.id(p_customer), pg_temp.id(p_bikes[1]), 'quotation', 'pending', now() + interval '7 days',
    'DIAGNOSTICO', (select s.id from public.job_statuses s where s.tenant_id = pg_temp.id(1) and s.code = 'DIAGNOSTICO'), 'NORMAL',
    p_request, 0, pg_temp.id(11));
  for i in 1 .. cardinality(p_bikes) loop
    insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id, order_index, work_requested)
    values (pg_temp.id(p_n * 10 + i), pg_temp.id(1), pg_temp.id(p_n), pg_temp.id(p_bikes[i]), i - 1, p_own[i])
    on conflict (job_id, bike_id) do update set id = excluded.id, order_index = excluded.order_index, work_requested = excluded.work_requested;
  end loop;
end $$;
-- Una línea en la bici número p_tab de ese trabajo, anotada hace un día.
create function pg_temp.line(p_n integer, p_job integer, p_tab integer, p_product integer, p_side text default 'none') returns void language sql as $$
  insert into public.mechanic_job_items (id, tenant_id, job_id, job_bike_id, product_id, service_product_id, product_name, item_type, quantity, unit_price, total_price, location_key, created_at)
  select pg_temp.id(p_n), pg_temp.id(1), pg_temp.id(p_job), case when p_tab > 0 then pg_temp.id(p_job * 10 + p_tab) end, p.id, case when p.is_service then p.id end, p.name,
    case when p.is_service then 'service' else 'product' end, 1, p.price, p.price, p_side, now() - interval '1 day'
    from public.products p where p.id = pg_temp.id(p_product);
$$;
create function pg_temp.missing(p_job integer) returns text language sql as $$
  select string_agg(concat_ws(' · ', gap.name, gap.detail, gap.reason), ', ' order by gap.ord, gap.job_bike_id)
    from public.job_request_gaps_saved_internal(pg_temp.id(1), array[pg_temp.id(p_job)]) gap $$;
create function pg_temp.form(p_job integer, p_bike integer, p_lines jsonb default '[]', p_sheet jsonb default '{}') returns text language sql as $$
  select string_agg(concat_ws(' · ', gap.name, gap.detail, gap.reason), ', ')
    from public.job_diagnosis_gaps_v1(p_sheet, p_lines, pg_temp.id(p_job), pg_temp.id(p_bike)) gap $$;
create function pg_temp.as_shop(p_user integer) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{}' else json_build_object('role', 'authenticated', 'sub', pg_temp.id(p_user))::text end, true);
  select set_config('request.jwt.claim.sub', coalesce(pg_temp.id(p_user)::text, ''), true);
$$;
-- Sacar una bici como el formulario: sus líneas y ella, en el mismo guardado.
create function pg_temp.leaves(p_job integer, p_tabs integer[]) returns jsonb language plpgsql as $$
declare v_result jsonb;
begin
  perform pg_temp.as_shop(11);
  v_result := public.save_mechanic_job_lines_v1('sale-' || p_job || '-' || array_to_string(p_tabs, '-') || '-' || gen_random_uuid(), pg_temp.id(p_job),
    coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'updated_at', i.updated_at)) from public.mechanic_job_items i where i.job_id = pg_temp.id(p_job)), '[]'),
    coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'client_key', i.id::text, 'job_bike_id', i.job_bike_id, 'product_id', i.product_id,
                'service_product_id', i.service_product_id, 'product_name', i.product_name, 'quantity', i.quantity, 'unit_price', i.unit_price,
                'item_type', i.item_type, 'location_key', i.location_key))
                from public.mechanic_job_items i where i.job_id = pg_temp.id(p_job)
                 and (i.job_bike_id is null or not i.job_bike_id = any (array(select pg_temp.id(p_job * 10 + t) from unnest(p_tabs) t)))), '[]'),
    '[]'::jsonb,
    -- El encabezado queda con la primera que sigue.
    (select jsonb_build_object('bike_id', jsonb_build_object('expected', j.bike_id, 'value', (
              select jb.bike_id from public.mechanic_job_bikes jb
               where jb.job_id = j.id and not jb.id = any (array(select pg_temp.id(p_job * 10 + t) from unnest(p_tabs) t))
               order by jb.order_index limit 1)))
       from public.mechanic_jobs j where j.id = pg_temp.id(p_job)),
    (select jsonb_agg(jsonb_build_object('client_key', 'tab-' || jb.id, 'id', jb.id, 'bike_id', jb.bike_id, 'remove', true, 'expected', '{}'::jsonb))
       from public.mechanic_job_bikes jb where jb.job_id = pg_temp.id(p_job) and jb.id = any (array(select pg_temp.id(p_job * 10 + t) from unnest(p_tabs) t))));
  perform pg_temp.as_shop(null);
  return v_result;
end $$;
-- Guardar sin sacar nada: deja el recibo con las bicis como están.
create function pg_temp.saves(p_job integer) returns jsonb language plpgsql as $$
declare v_result jsonb;
begin
  perform pg_temp.as_shop(11);
  v_result := public.save_mechanic_job_lines_v1('igual-' || p_job || '-' || gen_random_uuid(), pg_temp.id(p_job), null, null, '[]'::jsonb, null,
    (select jsonb_agg(jsonb_build_object('client_key', 'tab-' || jb.id, 'id', jb.id, 'bike_id', jb.bike_id, 'expected', '{}'::jsonb))
       from public.mechanic_job_bikes jb where jb.job_id = pg_temp.id(p_job)));
  perform pg_temp.as_shop(null);
  return v_result;
end $$;
create function pg_temp.today() returns table (item jsonb) language sql as $$
  select to_jsonb(r) from public.agent_today_bikes_internal(pg_temp.id(1), null, clock_timestamp() + interval '1 second') r $$;
create function pg_temp.loose(p_bike integer) returns text language sql as $$
  select concat_ws(' | ', t.item#>>'{data,ask,title}', t.item#>>'{data,loose,asks}', t.item#>>'{data,loose,total}')
    from pg_temp.today() t where t.item#>>'{data,loose,bike_id}' = pg_temp.id(p_bike)::text $$;

-- 1. Un pedido escrito una vez para dos bicis.
select pg_temp.job(41, E'REVISIÓN DE MAZA TRASERA (NORTE)\nREVISIÓN DE FRENO DELANTERO (SURENA)', array[31, 32]);
select is(pg_temp.missing(41), 'Maza · Atrás · Revisión pedida, Freno · Adelante · Revisión pedida',
  'lo que nadie puso falta una vez, no una por bici');
select pg_temp.line(501, 41, 1, 212, 'rear');
select is(pg_temp.missing(41), 'Freno · Adelante · Revisión pedida', 'la maza está en una de las dos: no le falta a la otra');
select pg_temp.as_shop(11);
select is(pg_temp.form(41, 31, jsonb_build_array(jsonb_build_object('product_id', pg_temp.id(212), 'item_type', 'service', 'name', 'Mantención de maza', 'side', 'rear'))),
  'Freno · Adelante · Revisión pedida', 'en la pestaña de una, con su línea en la pantalla');
select is(pg_temp.form(41, 32), 'Freno · Adelante · Revisión pedida', 'y en la de la otra, con la línea guardada de la primera');
select is(pg_temp.form(41, 32, '[]', '{"front_brake": {"pad_wear_percent": 10}}'), null, 'la hoja de cualquiera de las dos también lo resuelve');
select lives_ok($$ select public.dismiss_job_diagnosis_gap_v1(pg_temp.id(412), 'brake:brakes', 'Freno', 'Revisión pedida') $$, '«No hace falta» en una pestaña');
select is(pg_temp.form(41, 31, jsonb_build_array(jsonb_build_object('product_id', pg_temp.id(212), 'item_type', 'service', 'name', 'Mantención de maza', 'side', 'rear'))),
  null, 'vale en la otra');
select is(pg_temp.missing(41), null, 'y en «Hoy»');
select pg_temp.as_shop(12);
select is(pg_temp.form(41, 31), null, 'el taller vecino no ve nada');
select pg_temp.as_shop(null);

-- Con el mismo texto copiado en la primera pestaña, que es como lo guarda el formulario.
select pg_temp.job(42, 'CAMBIO DE CAMARA TRASERA. REVISIÓN DE MAZA TRASERA', array[33, 34], array['Cambio de cámara trasera. Revisión de  maza trasera']);
select pg_temp.line(511, 42, 2, 201, 'rear');
select is(pg_temp.missing(42), 'Maza · Atrás · Revisión pedida', 'sigue siendo un solo pedido');
-- Cada una con el suyo.
select pg_temp.job(43, 'REVISIÓN DE MAZA TRASERA', array[35, 36], array['REVISIÓN DE MAZA TRASERA', 'CAMBIO DE CAMARA TRASERA']);
select pg_temp.line(521, 43, 2, 212, 'rear');
select pg_temp.line(522, 43, 1, 201, 'rear');
select is(pg_temp.missing(43), 'Maza · Atrás · Revisión pedida, Cámara · Atrás · Cambio pedido',
  'con un pedido cada una, la línea de la otra no cuenta');
-- Una sola bici, como siempre.
select pg_temp.job(44, 'REVISIÓN DE MAZA TRASERA', array[37]);
select is(pg_temp.missing(44), 'Maza · Atrás · Revisión pedida', 'una sola bici, igual que antes');
select pg_temp.line(531, 44, 0, 212, 'rear');
select is(pg_temp.missing(44), null, 'y una línea sin bici vale para la única');

-- 2. La que sale.
select pg_temp.job(45, E'REVISIÓN DE MAZA TRASERA (NORTE)\nREVISIÓN DE FRENO DELANTERO (SURENA)', array[39, 40]);
select pg_temp.line(541, 45, 1, 212, 'rear');
select pg_temp.line(542, 45, 2, 211, 'front');
select is(pg_temp.saves(45)->>'job_bikes_deleted', '0', 'guardado con las dos');
select is((select count(*)::integer from pg_temp.today()), 0, 'mientras están en el trabajo, nada que avisar');
insert into public.mechanic_job_quote_versions (tenant_id, job_id, version, total, first_sent_at, last_sent_at, sends, source)
values (pg_temp.id(1), pg_temp.id(45), 1, 18000, now() - interval '2 hours', now() - interval '2 hours', 1, 'envio');
select is(pg_temp.leaves(45, array[1])->>'job_bikes_deleted', '1', 'la primera sale del trabajo, como en el formulario');
select is(pg_temp.missing(45), null, 'su maza no le falta a la que se quedó');
select pg_temp.as_shop(11);
select is(pg_temp.form(45, 40, jsonb_build_array(jsonb_build_object('product_id', pg_temp.id(211), 'item_type', 'service', 'name', 'Mantención de freno', 'side', 'front'))),
  null, 'tampoco en el formulario');
select pg_temp.as_shop(null);
select is((select string_agg(w.short_name || ' ' || w.total::integer, ', ') from public.bike_pending_work_internal(pg_temp.id(1), array[pg_temp.id(39)]) w),
  'Mantención de maza 11000', 'lo que se le ofreció se fue con ella');
select is(public.job_paper_later_internal(pg_temp.id(1), pg_temp.id(45)), '[]'::jsonb, 'y no sale como «para después» en el papel de la otra');
select is(pg_temp.loose(39), 'Norte Bici 39 sin trabajo | ["Mantención de maza"] | 11000', '«Hoy» la muestra, con lo suyo');
select is((select concat_ws(' ', t.item->>'kind', t.item->>'grp', t.item->>'audience', t.item#>>'{data,job,number}', t.item#>>'{data,customer,name}') from pg_temp.today() t),
  'ask first shop PG-DOS-45 Persona Dos', 'en lo que no espera, con su cliente y el trabajo del que salió');
select is((select regexp_replace(public.agent_today_line_internal('ask', t.item->'data', clock_timestamp(), 'America/Santiago'), ' \d\d:\d\d', '') from pg_temp.today() t),
  'Norte Bici 39 sin trabajo · PG-DOS-45 · Persona · salió hoy · Mantención de maza · $11.000', 'y el asistente la lee');
select is((select count(*)::integer from public.agent_today_bikes_internal(pg_temp.id(2), null, clock_timestamp()) r), 0, 'el taller vecino no la ve');
select is((select count(*)::integer from public.agent_today_bikes_internal(pg_temp.id(1), null, clock_timestamp() + interval '31 days') r), 0, 'al mes deja de mostrarse');

-- «Ya está» la saca, y «Hoy» entero la trae por su fuente.
select is((select count(*)::integer from jsonb_array_elements(public.agent_today_rows_internal(pg_temp.id(1), null, clock_timestamp() + interval '1 second')) r
            where r.value->>'item_key' = 'bike:' || pg_temp.id(451) || ':loose'), 1, 'está en la lista de «Hoy»');
select pg_temp.as_shop(11);
select lives_ok($$ select public.agent_today_mark_v1('bike:' || pg_temp.id(451) || ':loose', 'ask', 'dismissed') $$, '«No corresponde»');
select pg_temp.as_shop(null);
select is((select count(*)::integer from jsonb_array_elements(public.agent_today_rows_internal(pg_temp.id(1), null, clock_timestamp() + interval '1 second')) r
            where r.value->>'item_key' = 'bike:' || pg_temp.id(451) || ':loose'), 0, 'y no vuelve');

-- Con un trabajo nuevo deja de estar suelta, y lo pendiente la acompaña.
select pg_temp.job(46, 'REVISIÓN DE MAZA TRASERA', array[39]);
select is(pg_temp.loose(39), null, 'con trabajo, ya no está suelta');
select is((select string_agg(w.job_number || ' ' || w.short_name, ', ') from public.bike_pending_work_internal(pg_temp.id(1), array[pg_temp.id(39)], pg_temp.id(46)) w),
  'PG-DOS-45 Mantención de maza', 'y el trabajo nuevo ofrece lo que quedó');

-- 3. Salió antes de tener líneas.
select pg_temp.job(47, 'REVISIÓN DE FRENO DELANTERO', array[42, 41], array[null, 'CAMBIO DE CAMARA TRASERA']);
select pg_temp.saves(47);
select pg_temp.leaves(47, array[2]);
select is(pg_temp.loose(41), 'Norte Bici 41 sin trabajo | ["Cámara"]', 'con su propio pedido: lo que pidió');
select pg_temp.job(48, E'REVISIÓN DE MAZA TRASERA (NORTE)\nREVISIÓN DE FRENO DELANTERO (SURENA)', array[44, 43]);
select pg_temp.saves(48);
select pg_temp.leaves(48, array[2]);
select is(pg_temp.loose(43), 'Norte Bici 43 sin trabajo | ["Maza"]', 'en el pedido de las dos, los renglones que la nombran');
select pg_temp.job(49, 'REVISIÓN DE FRENO DELANTERO', array[46, 45], array[null, 'REVISIÓN DE MAZA TRASERA']);
select pg_temp.line(551, 49, 1, 212, 'rear');
select pg_temp.saves(49);
select pg_temp.leaves(49, array[2]);
select is(pg_temp.loose(45), null, 'si el trabajo ya tiene lo suyo, se anotó en la otra: nada que avisar');
select pg_temp.job(50, 'REVISIÓN DE FRENO DELANTERO', array[48, 47], array[null, 'Es para regalo, verla con calma']);
select pg_temp.saves(50);
select pg_temp.leaves(50, array[2]);
select is(pg_temp.loose(47), 'Norte Bici 47 sin trabajo | ["Es para regalo, verla con calma"]', 'un pedido que no se sabe leer se muestra como está');

-- 4. Lo que no es una bici perdida.
select pg_temp.job(51, 'REVISIÓN DE FRENO DELANTERO', array[50, 49]);
select pg_temp.saves(51);
select pg_temp.leaves(51, array[2]);
select is(pg_temp.loose(49), null, 'una sin nada pedido ni anotado se había elegido por error');
select pg_temp.job(52, 'REVISIÓN DE FRENO DELANTERO', array[52, 51], array[null, 'CAMBIO DE CAMARA TRASERA']);
select pg_temp.saves(52);
select pg_temp.leaves(52, array[2]);
select is(pg_temp.loose(51), 'Norte Bici 51 sin trabajo | ["Cámara"]', 'suelta');
update public.bikes set customer_id = pg_temp.id(22) where id = pg_temp.id(51);
select is(pg_temp.loose(51), null, 'si es de otra persona, no era de este trabajo');
select pg_temp.job(53, 'CAMBIO DE CAMARA TRASERA', array[53]);
select pg_temp.line(561, 53, 1, 201, 'rear');
select pg_temp.saves(53);
select pg_temp.leaves(53, array[1]);
select is(pg_temp.loose(53), null, 'si el trabajo se queda sin bici, él la sigue siguiendo');
select pg_temp.job(54, 'REVISIÓN DE FRENO DELANTERO', array[56, 55], array[null, 'CAMBIO DE CAMARA TRASERA']);
select pg_temp.saves(54);
select pg_temp.leaves(54, array[2]);
select is(pg_temp.loose(55), 'Norte Bici 55 sin trabajo | ["Cámara"]', 'suelta');
insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id, order_index) values (pg_temp.id(549), pg_temp.id(1), pg_temp.id(54), pg_temp.id(55), 1);
select is(pg_temp.loose(55), null, 'y de vuelta en el mismo trabajo, ya no');

-- 5. Todo es de adentro.
select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['job_request_scope_internal(uuid,uuid[])', 'job_request_gaps_saved_internal(uuid,uuid[],boolean)', 'bikes_without_a_job_internal(uuid,timestamptz)',
       'agent_today_bikes_internal(uuid,uuid,timestamptz)',
       'job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid,text)']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid,text): authenticated', 'sólo el formulario se llama con sesión');

select * from finish();
rollback;
