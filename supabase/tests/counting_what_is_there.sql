-- Contar la bodega de a un grupo (20261218014700). Datos sintéticos, con rollback.
--   * Los grupos son lo que está junto: una necesidad con todas sus marcas, o la
--     categoría. Insumos, herramientas, servicios y juegos no entran.
--   * Primero lo de uso diario con algo que no puede ser cierto; después lo
--     dudoso por lo que vale.
--   * Guardar corrige la ficha con su asiento, anota también lo que no cambió y
--     devuelve a la tienda lo que estaba, si tiene foto y precio sobre su costo.
--   * Lo que se movió mientras contaban no se guarda.
--   * El mismo envío dos veces no cuenta dos veces.
--   * Dice qué piezas son de un trabajo abierto: puestas sin facturar, o
--     facturadas y todavía en el estante.
--   * «Hoy» ofrece un grupo por día, y se apaga con un ajuste.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('e0170000-0000-4000-8000-000000000001', 'Taller Cuenta', 'cuenta@example.invalid', 'America/Santiago', true),
  ('e0170000-0000-4000-8000-000000000002', 'Otro Taller', 'otro-cuenta@example.invalid', 'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('e0170000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'admin-cuenta@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('e0170000-0000-4000-8000-000000000092', 'authenticated', 'authenticated', 'mecanica-cuenta@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('e0170000-0000-4000-8000-000000000093', 'authenticated', 'authenticated', 'ajeno-cuenta@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id::text like 'e0170000-%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('e0170000-0000-4000-8000-000000000091', 'e0170000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('e0170000-0000-4000-8000-000000000092', 'e0170000-0000-4000-8000-000000000001', 'mechanic', '{}', true),
  ('e0170000-0000-4000-8000-000000000093', 'e0170000-0000-4000-8000-000000000002', 'admin', '{}', true);

create function pg_temp.as_user(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', p_user::text, true);
$$;
create function pg_temp.p(n text) returns uuid language sql immutable as $$ select ('e0170000-0000-4000-8000-0000000001' || n)::uuid $$;

insert into public.product_categories (id, tenant_id, name, full_path, level) values
  ('e0170000-0000-4000-8000-0000000000c1', 'e0170000-0000-4000-8000-000000000001', 'Cámaras', 'Componentes / Ruedas / Cámaras', 3),
  ('e0170000-0000-4000-8000-0000000000c2', 'e0170000-0000-4000-8000-000000000001', 'Horquillas', 'Componentes / Dirección / Horquillas', 3),
  ('e0170000-0000-4000-8000-0000000000c3', 'e0170000-0000-4000-8000-000000000001', 'Herramientas', 'Herramientas', 1),
  ('e0170000-0000-4000-8000-0000000000c4', 'e0170000-0000-4000-8000-000000000001', 'Tee', 'Componentes / Dirección / Tee', 3);

insert into public.products (id, tenant_id, category_id, name, sku, price, cost, tax_rate, product_type, purchase_treatment, is_service, track_stock,
  is_set, is_active, is_published, show_on_website, inventory_qty, stock_quantity) values
  (pg_temp.p('11'), 'e0170000-0000-4000-8000-000000000001', 'e0170000-0000-4000-8000-0000000000c1', 'Cámara A', 'CU-11', 5000, 2000, 19, 'product', 'inventory', false, true, false, true, true, true, 6, 6),
  (pg_temp.p('12'), 'e0170000-0000-4000-8000-000000000001', 'e0170000-0000-4000-8000-0000000000c1', 'Cámara B', 'CU-12', 5000, 2000, 19, 'product', 'inventory', false, true, false, true, true, true, -1, -1),
  (pg_temp.p('13'), 'e0170000-0000-4000-8000-000000000001', 'e0170000-0000-4000-8000-0000000000c1', 'Cámara C', 'CU-13', 5000, 2000, 19, 'product', 'inventory', false, true, false, true, false, false, 2, 2),
  (pg_temp.p('14'), 'e0170000-0000-4000-8000-000000000001', 'e0170000-0000-4000-8000-0000000000c1', 'Cámara agotada', 'CU-14', 5000, 2000, 19, 'product', 'inventory', false, true, false, true, true, true, 0, 0),
  (pg_temp.p('21'), 'e0170000-0000-4000-8000-000000000001', 'e0170000-0000-4000-8000-0000000000c1', 'Cadena A', 'CU-21', 9000, 3000, 19, 'product', 'inventory', false, true, false, true, true, true, 4, 4),
  (pg_temp.p('31'), 'e0170000-0000-4000-8000-000000000001', 'e0170000-0000-4000-8000-0000000000c2', 'Horquilla cara', 'CU-31', 400000, 170000, 19, 'product', 'inventory', false, true, false, true, false, false, 1, 1),
  (pg_temp.p('32'), 'e0170000-0000-4000-8000-000000000001', 'e0170000-0000-4000-8000-0000000000c4', 'Tee', 'CU-32', 9000, 4000, 19, 'product', 'inventory', false, true, false, true, false, false, 1, 1),
  (pg_temp.p('41'), 'e0170000-0000-4000-8000-000000000001', 'e0170000-0000-4000-8000-0000000000c3', 'Llave', 'CU-41', 9000, 4000, 19, 'product', 'inventory', false, true, false, true, false, false, 1, 1),
  (pg_temp.p('42'), 'e0170000-0000-4000-8000-000000000001', 'e0170000-0000-4000-8000-0000000000c4', 'Grasa', 'CU-42', 9000, 4000, 19, 'product', 'workshop_consumable', false, false, false, true, false, false, 0, 0),
  (pg_temp.p('43'), 'e0170000-0000-4000-8000-000000000001', 'e0170000-0000-4000-8000-0000000000c4', 'Insumo a ojo', 'CU-43', 9000, 4000, 19, 'product', 'inventory', false, true, false, true, true, true, 3, 3),
  (pg_temp.p('44'), 'e0170000-0000-4000-8000-000000000001', 'e0170000-0000-4000-8000-0000000000c4', 'Tee que no va a la web', 'CU-44', 9000, 4000, 19, 'product', 'inventory', false, true, false, true, false, false, 2, 2),
  (pg_temp.p('51'), 'e0170000-0000-4000-8000-000000000002', null, 'Producto ajeno', 'CU-51', 9000, 4000, 19, 'product', 'inventory', false, true, false, true, false, false, 5, 5);
insert into public.products (id, tenant_id, category_id, name, sku, price, cost, tax_rate, product_type, purchase_treatment, is_service, track_stock,
  is_set, is_active, is_published, show_on_website, inventory_qty, stock_quantity) values
  (pg_temp.p('45'), 'e0170000-0000-4000-8000-000000000001', 'e0170000-0000-4000-8000-0000000000c4', 'Tee bajo su costo', 'CU-45', 4500, 4000, 19, 'product', 'inventory', false, true, false, true, false, false, 1, 1),
  (pg_temp.p('22'), 'e0170000-0000-4000-8000-000000000001', 'e0170000-0000-4000-8000-0000000000c1', 'Cadena agotada', 'CU-22', 9000, 3000, 19, 'product', 'inventory', false, true, false, true, true, true, 0, 0),
  (pg_temp.p('46'), 'e0170000-0000-4000-8000-000000000001', 'e0170000-0000-4000-8000-0000000000c4', 'Tee sin foto', 'CU-46', 9000, 4000, 19, 'product', 'inventory', false, true, false, true, false, false, 1, 1);
update public.products set image_url = 'https://example.invalid/foto.jpg' where tenant_id = 'e0170000-0000-4000-8000-000000000001' and id <> pg_temp.p('46');
update public.products set web_hidden_reason = 'not_for_web' where id = pg_temp.p('44');

insert into public.stock_needs (tenant_id, need_key, label, family, by_eye, used_year, used_quarter, used_months, rhythm) values
  ('e0170000-0000-4000-8000-000000000001', 'camara:26', 'Cámara 26', 'Cámaras', false, 72, 24, 12, 'always'),
  ('e0170000-0000-4000-8000-000000000001', 'cadena:6-8', 'Cadena de 6 a 8 v', 'Cadenas', false, 120, 30, 12, 'always'),
  ('e0170000-0000-4000-8000-000000000001', 'grasa', 'Grasa', 'Insumos', true, 12, 3, 12, 'always');
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year) values
  ('e0170000-0000-4000-8000-000000000001', pg_temp.p('11'), 'camara:26', 30), ('e0170000-0000-4000-8000-000000000001', pg_temp.p('12'), 'camara:26', 30),
  ('e0170000-0000-4000-8000-000000000001', pg_temp.p('13'), 'camara:26', 10), ('e0170000-0000-4000-8000-000000000001', pg_temp.p('14'), 'camara:26', 2),
  ('e0170000-0000-4000-8000-000000000001', pg_temp.p('21'), 'cadena:6-8', 120), ('e0170000-0000-4000-8000-000000000001', pg_temp.p('22'), 'cadena:6-8', 4), ('e0170000-0000-4000-8000-000000000001', pg_temp.p('43'), 'grasa', 12);

-- ---------------------------------------------------------------------------
-- Qué se cuenta, y en qué orden
-- ---------------------------------------------------------------------------
select is(
  (select string_agg(i.name, ', ' order by i.name) from public.stock_count_items_internal('e0170000-0000-4000-8000-000000000001') i where i.group_key = 'need:camara:26' and not i.idle),
  'Cámara A, Cámara B, Cámara C', 'una necesidad junta todas sus marcas, también la que está bajo cero');
select is(
  (select count(*)::integer from public.stock_count_items_internal('e0170000-0000-4000-8000-000000000001') i where i.product_id in (pg_temp.p('41'), pg_temp.p('42'), pg_temp.p('43'))),
  0, 'herramientas, insumos del taller y lo que se mira a ojo no entran');
select is(
  (select count(*)::integer from public.stock_count_items_internal('e0170000-0000-4000-8000-000000000001') i where i.product_id = pg_temp.p('51')),
  0, 'ni lo de otro taller');
select is(
  (select string_agg(g.label || ' ' || g.doubtful, ' | ' order by g.place) from public.stock_count_groups_internal('e0170000-0000-4000-8000-000000000001', now()) g),
  'Cámara 26 2 | Horquillas 1 | Tee 3 | Cadena de 6 a 8 v 0',
  'primero lo de uso diario con algo raro, después lo dudoso por su valor, y al final lo de uso diario que nadie ha contado');

insert into public.stock_movements (tenant_id, product_id, quantity, type, movement_type, date, created_at, reference)
values ('e0170000-0000-4000-8000-000000000001', pg_temp.p('14'), -1, 'OUT', 'sale', now(), now() - interval '10 days', 'prueba');
select is(
  (select count(*)::integer from public.stock_count_items_internal('e0170000-0000-4000-8000-000000000001') i where i.product_id = pg_temp.p('14') and not i.idle),
  1, 'lo que figura en cero y se vendió hace poco también se cuenta');

-- ---------------------------------------------------------------------------
-- La hoja
-- ---------------------------------------------------------------------------
select throws_ok($$ select public.stock_count_v1() $$, '42501', null, 'sin sesión no se abre');
select pg_temp.as_user('e0170000-0000-4000-8000-000000000093');
select is((select string_agg(item->>'name', ', ') from jsonb_array_elements(public.stock_count_v1()->'items') item), 'Producto ajeno', 'otro taller ve sólo lo suyo');
select is(jsonb_array_length(public.stock_count_v1('need:camara:26')->'items'), 0, 'ni pidiéndolos por su nombre');
select is(
  (select (r->>'saved') || ' ' || jsonb_array_length(r->'changed') || ' ' || (r->'gone' = jsonb_build_array(pg_temp.p('11')))
     from public.stock_count_save_v1('need:camara:26', jsonb_build_array(jsonb_build_object('id', pg_temp.p('11'), 'seen', 6, 'count', 1)), 'envio-ajeno') r),
  '0 0 true', 'y no puede contarlos');
select is((select stock_quantity from public.products where id = pg_temp.p('11')), 6, 'su ficha no se toca');

select pg_temp.as_user('e0170000-0000-4000-8000-000000000092');
select is(public.stock_count_v1()#>>'{group,label}', 'Cámara 26', 'se abre en el grupo que toca');
select is(jsonb_array_length(public.stock_count_v1()->'items'), 4, 'con sus cuatro cámaras');
select is(public.stock_count_v1()#>>'{next,0,label}', 'Horquillas', 'y dice cuál sigue');
select is((select string_agg(item->>'name', ', ') from jsonb_array_elements(public.stock_count_v1('need:cadena:6-8')->'idle') item), 'Cadena agotada',
  'lo que el ERP da por agotado va aparte, por si aparece');
select is((select g.products from public.stock_count_groups_internal('e0170000-0000-4000-8000-000000000001', now()) g where g.group_key = 'need:cadena:6-8'), 1,
  'y no suma a lo que hay que contar');
select is(public.stock_count_v1('category:e0170000-0000-4000-8000-0000000000c4')#>>'{group,label}', 'Tee', 'un grupo se abre por su nombre');

-- ---------------------------------------------------------------------------
-- Lo que es de un trabajo abierto
-- ---------------------------------------------------------------------------
set local session_replication_role = replica;
insert into public.customers (id, tenant_id, name, is_active)
select ('e0170000-0000-4000-8000-00000000020' || v.n)::uuid, 'e0170000-0000-4000-8000-000000000001', v.name, true
  from (values (1, 'Ana Ejemplo'), (2, 'Beto Ejemplo'), (3, 'Cami Ejemplo'), (4, 'Dani Ejemplo'), (5, 'Eli Ejemplo')) v(n, name);
insert into public.sales_invoices (id, tenant_id, invoice_number, customer_name, status, source, subtotal, net_amount, iva_amount, total, paid_amount, balance, tax_treatment)
select ('e0170000-0000-4000-8000-00000000030' || n)::uuid, 'e0170000-0000-4000-8000-000000000001', 'FV-CUENTA-' || n, 'Ejemplo', 'confirmed', 'manual_sale', 9000, 9000, 0, 9000, 0, 9000, 'no_tax'
  from generate_series(2, 4) n;
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, job_type, quotation_status, workflow_kind, status, status_id, priority, total_cost, invoice_id)
select ('e0170000-0000-4000-8000-00000000040' || v.n)::uuid, 'e0170000-0000-4000-8000-000000000001', 'PG-C-' || v.n,
       ('e0170000-0000-4000-8000-00000000020' || v.n)::uuid, v.kind, case when v.kind = 'quotation' then 'pending' end, v.kind, v.code,
       (select id from public.job_statuses s where s.tenant_id = 'e0170000-0000-4000-8000-000000000001' and upper(s.code) = v.code limit 1), 'NORMAL', 9000,
       case when v.n between 2 and 4 then ('e0170000-0000-4000-8000-00000000030' || v.n)::uuid end
  from (values (1, 'service', 'EN_CURSO'), (2, 'service', 'EN_CURSO'), (3, 'service', 'FINALIZADO'), (4, 'service', 'ENTREGADO'), (5, 'quotation', 'PENDIENTE')) v(n, kind, code);
insert into public.mechanic_job_items (tenant_id, job_id, product_id, product_name, item_type, quantity, unit_price, total_price, location_key)
select 'e0170000-0000-4000-8000-000000000001', ('e0170000-0000-4000-8000-00000000040' || v.n)::uuid, pg_temp.p(v.p), 'Pieza', 'product', v.q, 5000, 5000, 'none'
  from (values (1, '11', 1), (2, '21', 2), (3, '11', 1), (4, '11', 1), (5, '11', 1)) v(n, p, q);
insert into public.stock_movements (tenant_id, product_id, quantity, type, movement_type, date, created_at, reference, source_document_type, source_document_id)
select 'e0170000-0000-4000-8000-000000000001', pg_temp.p(v.p), -v.q, 'OUT', 'sale', now(), now(), 'prueba', 'sales_invoice', ('e0170000-0000-4000-8000-00000000030' || v.n)::uuid
  from (values (2, '21', 2), (3, '11', 1), (4, '11', 1)) v(n, p, q);
set local session_replication_role = origin;
select is(
  (select string_agg(p.name || ': ' || (line->>'who') || ' ' || (line->>'number') || ' ' || (line->>'quantity') || ' ' || (line->>'booked'), ' | ' order by p.name, line->>'number')
     from public.stock_count_jobs_internal('e0170000-0000-4000-8000-000000000001') j join public.products p on p.id = j.product_id cross join lateral jsonb_array_elements(j.jobs) line),
  'Cadena A: Beto PG-C-2 2 true | Cámara A: Ana PG-C-1 1 false',
  'la puesta sin facturar y la facturada que sigue en el estante; no las terminadas y facturadas, ni lo entregado, ni un presupuesto sin respuesta');
select is((select item->'jobs' from jsonb_array_elements(public.stock_count_v1('need:camara:26')->'items') item where item->>'name' = 'Cámara A'),
  '[{"who": "Ana", "number": "PG-C-1", "quantity": 1, "booked": false}]'::jsonb, 'y la hoja lo trae con su producto');
select is((select count(*)::integer from public.stock_count_jobs_internal('e0170000-0000-4000-8000-000000000002')), 0, 'otro taller no ve los trabajos de éste');

-- ---------------------------------------------------------------------------
-- En «Hoy»
-- ---------------------------------------------------------------------------
select is(
  (select t.data#>>'{shelf,label}' || ' ' || (t.data->>'count') || ' ' || t.grp || ' ' || t.audience
     from public.agent_today_counts_internal('e0170000-0000-4000-8000-000000000001', null, now()) t),
  'Cámara 26 4 calm shop', '«Hoy» ofrece el primero, sin apuro y para el taller');
select ok(
  (select bool_or(item->>'kind' = 'stock_count') from jsonb_array_elements(public.agent_today_list_internal('e0170000-0000-4000-8000-000000000001', null, now())) item),
  'y entra en la lista');
-- Los datos de una fila se juntan con su parte del día: no pueden llamarse igual.
select is(
  (select (item->>'group') || ' ' || (item#>>'{shelf,key}') from jsonb_array_elements(public.agent_today_v1()->'items') item where item->>'kind' = 'stock_count'),
  'calm need:camara:26', 'y así le llega a la app');
select is(
  public.agent_today_line_internal('stock_count', '{"count": 4, "shelf": {"key": "need:camara:26", "label": "Cámara 26"}}'::jsonb, now(), 'America/Santiago'),
  'Contar en la bodega: cámara 26 (4 productos)', 'el asistente lo dice con sus palabras');
select is(public.agent_today_title_internal('stock_count', '{"shelf": {"label": "Cámara 26"}}'::jsonb), 'Contar cámara 26', 'y queda con su nombre cuando se marca');
-- «Con calma» muestra tres filas: más abajo nadie la encuentra (20261218014800).
select ok(
  (select t.rank from public.agent_today_counts_internal('e0170000-0000-4000-8000-000000000001', null, now()) t) < 10,
  'va entre las primeras, antes que las tareas sin apuro');
insert into public.company_settings (tenant_id, key, value) values ('e0170000-0000-4000-8000-000000000001', 'stock_count_daily', 'off');
select is((select count(*)::integer from public.agent_today_counts_internal('e0170000-0000-4000-8000-000000000001', null, now())), 0, 'apagado no se ofrece');
delete from public.company_settings where tenant_id = 'e0170000-0000-4000-8000-000000000001' and key = 'stock_count_daily';

-- ---------------------------------------------------------------------------
-- Guardar
-- ---------------------------------------------------------------------------
select throws_ok($$ select public.stock_count_save_v1('need:camara:26', '[]'::jsonb, 'envio-vacio') $$, '22023', null, 'sin números no hay nada que guardar');
select throws_ok(
  $$ select public.stock_count_save_v1('need:camara:26', jsonb_build_array(jsonb_build_object('id', pg_temp.p('11'), 'seen', 6, 'count', -1)), 'envio-malo') $$,
  '22023', null, 'un número bajo cero no es un conteo');
select throws_ok(
  $$ select public.stock_count_save_v1('need:camara:26', jsonb_build_array(jsonb_build_object('id', pg_temp.p('11'), 'seen', 6, 'count', 1)), ' ') $$,
  '22023', null, 'sin la llave de su envío tampoco');

-- La cámara C se vende mientras cuentan: su número no se guarda.
select set_config('app.skip_stock_adjustment_trigger', 'true', true);
update public.products set inventory_qty = 1, stock_quantity = 1 where id = pg_temp.p('13');
select set_config('app.skip_stock_adjustment_trigger', '', true);
create temporary table saved on commit drop as
select public.stock_count_save_v1('need:camara:26', jsonb_build_array(
  jsonb_build_object('id', pg_temp.p('11'), 'seen', 6, 'count', 4, 'apart', 1),
  jsonb_build_object('id', pg_temp.p('12'), 'seen', -1, 'count', 2),
  jsonb_build_object('id', pg_temp.p('13'), 'seen', 2, 'count', 2),
  jsonb_build_object('id', pg_temp.p('14'), 'seen', 0, 'count', 0)), 'envio-camaras') as r;
select is((select (r->>'saved') || ' ' || (r->>'before') || ' ' || (r->>'after') from saved), '3 5 6', 'se guardan tres: decía 5 y hay 6');
select is((select string_agg((c->>'name') || ' ' || (c->>'seen') || '→' || (c->>'count'), ', ' order by c->>'name') from saved, jsonb_array_elements(r->'changed') c),
  'Cámara A 6→4, Cámara B -1→2', 'dice cuáles cambiaron');
select is((select r#>>'{moved,0,name}' || ' ' || (r#>>'{moved,0,seen}') from saved), 'Cámara C 1', 'y cuál hay que contar de nuevo');
select is((select string_agg(p.name || ' ' || p.stock_quantity || '/' || p.inventory_qty, ', ' order by p.name) from public.products p where p.id in (pg_temp.p('11'), pg_temp.p('12'), pg_temp.p('13'))),
  'Cámara A 4/4, Cámara B 2/2, Cámara C 1/1', 'las fichas quedan en lo contado');
select is((select count(*)::integer from public.stock_counts where tenant_id = 'e0170000-0000-4000-8000-000000000001'), 3, 'cada conteo queda anotado, también el que no cambió');
select is((select count(*)::integer from public.stock_counts c where c.counted_by = 'e0170000-0000-4000-8000-000000000092' and (c.adjustment_id is null) = (c.seen = c.counted)), 3,
  'con quién contó, y con su ajuste sólo si cambió');
select is((select string_agg(c.apart::text, ' ' order by p.name) from public.stock_counts c join public.products p on p.id = c.product_id where c.tenant_id = 'e0170000-0000-4000-8000-000000000001'), '1 0 0',
  'y cuánto de eso no estaba en el estante');
select is(
  (select string_agg(l.account_code || ' ' || (l.debit_amount - l.credit_amount)::integer, ', ' order by l.account_code, l.debit_amount)
     from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
    where e.tenant_id = 'e0170000-0000-4000-8000-000000000001' and e.source_module = 'stock_adjustment'),
  '1105 -4000, 1105 6000, 4203 -6000, 6198 4000', 'la diferencia llega a la contabilidad');
select is((select r->>'shown' from saved), '0', 'quien no puede cambiar la tienda no publica nada');

-- La respuesta se perdió y se manda otra vez: es el mismo conteo.
create temporary table again on commit drop as
select public.stock_count_save_v1('need:camara:26', jsonb_build_array(
  jsonb_build_object('id', pg_temp.p('11'), 'seen', 6, 'count', 4),
  jsonb_build_object('id', pg_temp.p('12'), 'seen', -1, 'count', 2),
  jsonb_build_object('id', pg_temp.p('13'), 'seen', 2, 'count', 2),
  jsonb_build_object('id', pg_temp.p('14'), 'seen', 0, 'count', 0)), 'envio-camaras') as r;
select is((select r - 'next' from again), (select r - 'next' from saved), 'el mismo envío contesta lo mismo');
select is((select count(*)::integer || ' ' || (select count(*) from public.journal_entries e where e.tenant_id = 'e0170000-0000-4000-8000-000000000001' and e.source_module = 'stock_adjustment')
             from public.stock_counts where tenant_id = 'e0170000-0000-4000-8000-000000000001'), '3 2', 'y no cuenta ni contabiliza dos veces');
-- Antes de repetirlo se corrigió un número: cambia sólo ése.
create temporary table fixed on commit drop as
select public.stock_count_save_v1('need:camara:26', jsonb_build_array(
  jsonb_build_object('id', pg_temp.p('11'), 'seen', 6, 'count', 5),
  jsonb_build_object('id', pg_temp.p('12'), 'seen', -1, 'count', 2)), 'envio-camaras') as r;
select is((select string_agg((c->>'name') || ' ' || (c->>'seen') || '→' || (c->>'count'), ', ' order by c->>'name') from fixed, jsonb_array_elements(r->'changed') c),
  'Cámara A 6→5, Cámara B -1→2', 'corregido, dice lo que había al partir');
select is((select string_agg(p.stock_quantity::text, ' ' order by p.name) from public.products p where p.id in (pg_temp.p('11'), pg_temp.p('12'))), '5 2', 'y la ficha queda en lo último');
select is((select c.seen || ' ' || c.counted from public.stock_counts c where c.product_id = pg_temp.p('11')), '6 5', 'con un solo conteo anotado');
-- Se vendió una después de guardar: repetir el envío no la devuelve.
select set_config('app.skip_stock_adjustment_trigger', 'true', true);
update public.products set inventory_qty = 4, stock_quantity = 4 where id = pg_temp.p('11');
select set_config('app.skip_stock_adjustment_trigger', '', true);
select is(
  (select (r->>'saved') || ' ' || jsonb_array_length(r->'moved') from public.stock_count_save_v1('need:camara:26',
     jsonb_build_array(jsonb_build_object('id', pg_temp.p('11'), 'seen', 6, 'count', 5)), 'envio-camaras') r),
  '1 0', 'lo que ya se guardó sigue guardado');
select is((select stock_quantity from public.products where id = pg_temp.p('11')), 4, 'y la venta de después se respeta');
select is((select r#>>'{next,0,label}' from saved), 'Horquillas', 'el que sigue');

select is((select count(*)::integer from public.agent_today_counts_internal('e0170000-0000-4000-8000-000000000001', null, now())), 0, 'contado uno, «Hoy» no pide otro ese día');
select is((select t.data#>>'{shelf,label}' from public.agent_today_counts_internal('e0170000-0000-4000-8000-000000000001', null, now() + interval '1 day') t), 'Cámara 26',
  'al otro día vuelve la cámara que quedó sin contar');

-- Quien administra devuelve a la tienda lo que estaba, y no lo que se dejó afuera a propósito.
select pg_temp.as_user('e0170000-0000-4000-8000-000000000091');
create temporary table tees on commit drop as
select public.stock_count_save_v1('category:e0170000-0000-4000-8000-0000000000c4', jsonb_build_array(
  jsonb_build_object('id', pg_temp.p('32'), 'seen', 1, 'count', 1), jsonb_build_object('id', pg_temp.p('44'), 'seen', 2, 'count', 2),
  jsonb_build_object('id', pg_temp.p('45'), 'seen', 1, 'count', 1), jsonb_build_object('id', pg_temp.p('46'), 'seen', 1, 'count', 1)), 'envio-tees') as r;
select is((select r->>'shown' from tees), '1', 'lo que estaba y no se vendía en la web vuelve');
select is((select string_agg(p.name, ', ') from public.products p where p.id in (pg_temp.p('32'), pg_temp.p('44'), pg_temp.p('45'), pg_temp.p('46')) and p.is_published and p.show_on_website), 'Tee',
  'lo que no va a la web, no tiene foto o está bajo su costo sigue afuera');
select public.stock_count_save_v1('category:e0170000-0000-4000-8000-0000000000c2', jsonb_build_array(jsonb_build_object('id', pg_temp.p('31'), 'seen', 1, 'count', 0)), 'envio-horquilla') is not null as sin_horquilla;
select is((select p.stock_quantity::text || ' ' || p.is_published from public.products p where p.id = pg_temp.p('31')), '0 false', 'lo que no está queda en cero y fuera de la tienda');
select public.stock_count_save_v1('need:camara:26', jsonb_build_array(jsonb_build_object('id', pg_temp.p('13'), 'seen', 1, 'count', 1)), 'envio-camara-c') is not null as la_que_faltaba;
select is(
  (select string_agg(g.label, ' | ' order by g.place) from public.stock_count_groups_internal('e0170000-0000-4000-8000-000000000001', now()) g),
  'Cadena de 6 a 8 v', 'lo contado bien deja de salir; queda lo que nadie ha contado');
select is(
  (select string_agg(g.label, ' | ' order by g.place) from public.stock_count_groups_internal('e0170000-0000-4000-8000-000000000001', now() + interval '61 days') g),
  'Cadena de 6 a 8 v | Cámara 26', 'a los dos meses lo de uso diario vuelve a tocar');
-- Lo que se compró por paquete y entró como una unidad (20261220141000).
set local session_replication_role = replica;
insert into public.purchase_invoices (id, tenant_id, invoice_number, date, status) values
  ('e0170000-0000-4000-8000-0000000000f1', 'e0170000-0000-4000-8000-000000000001', 'PAQ-1', now(), 'paid'),
  ('e0170000-0000-4000-8000-0000000000f2', 'e0170000-0000-4000-8000-000000000001', 'PAQ-2', now(), 'draft');
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, product_id, description, quantity, unit_cost, net_amount, source_item, created_at) values
  ('e0170000-0000-4000-8000-000000000001', 'e0170000-0000-4000-8000-0000000000f1', 1, pg_temp.p('32'), 'Tee, 4 piezas', 1, 4000, 4000, '{"raw_pack_count":4,"catalog_units_per_purchase":1}', now() + interval '1 hour'),
  ('e0170000-0000-4000-8000-000000000001', 'e0170000-0000-4000-8000-0000000000f1', 2, pg_temp.p('46'), 'Tee, 2 piezas', 2, 4000, 8000, '{"raw_pack_count":2,"catalog_units_per_purchase":2}', now() + interval '1 hour'),
  ('e0170000-0000-4000-8000-000000000001', 'e0170000-0000-4000-8000-0000000000f2', 1, pg_temp.p('31'), 'Horquilla, 2 piezas', 1, 4000, 4000, '{"raw_pack_count":2,"catalog_units_per_purchase":1}', now() + interval '1 hour');
set local session_replication_role = origin;
select is(
  (select string_agg(g.label || ' ' || g.doubtful, ' | ' order by g.place) from public.stock_count_groups_internal('e0170000-0000-4000-8000-000000000001', now()) g),
  'Tee 1 | Cadena de 6 a 8 v 0', 'decía 4 y entró 1: se cuenta. Lo que entró entero y un borrador no son duda');
set local session_replication_role = replica;
update public.purchase_invoice_lines set created_at = now() - interval '1 hour' where purchase_invoice_id = 'e0170000-0000-4000-8000-0000000000f1';
set local session_replication_role = origin;
select is(
  (select string_agg(g.label, ' | ' order by g.place) from public.stock_count_groups_internal('e0170000-0000-4000-8000-000000000001', now()) g),
  'Cadena de 6 a 8 v', 'contado después de esa compra, ya no hay duda');

-- ---------------------------------------------------------------------------
-- Quién la puede leer
-- ---------------------------------------------------------------------------
select ok((select relrowsecurity from pg_class where oid = 'public.stock_counts'::regclass), 'los conteos tienen RLS');
select ok(not has_table_privilege('authenticated', 'public.stock_counts', 'insert, update, delete') and not has_table_privilege('anon', 'public.stock_counts', 'select'),
  'nadie los escribe a mano ni los lee de afuera');
select ok(not has_function_privilege('anon', 'public.stock_count_save_v1(text, jsonb, text)', 'execute') and not has_function_privilege('anon', 'public.stock_count_v1(text)', 'execute')
  and not has_function_privilege('authenticated', 'public.stock_count_items_internal(uuid)', 'execute'), 'ni las funciones');

select * from finish();
rollback;
