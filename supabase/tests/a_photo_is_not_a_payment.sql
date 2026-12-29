-- Una foto no da por pagado a un proveedor (20261231042000). Datos sintéticos, con rollback.
--   * Una foto con una pregunta o nuestra orden de compra no cambian nada: sigue por transferir.
--   * Otra imagen se pregunta: «Anotar lo transferido a …», y ya no «Transferir a …».
--   * «No es el comprobante» la descarta y vuelve a estar por transferir. Una que sale después se pregunta otra vez.
--   * Al anotarla queda enlazado el mensaje con que se mandó, y al deshacerla vuelve a preguntarse.
--   * Con el interruptor apagado, una imagen sólo saca la fila, como antes.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.t() returns uuid language sql immutable as $$ select 'b2042000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.i(n text) returns uuid language sql immutable as $$ select ('b2042000-0000-4000-8000-0000000' || lpad(n, 5, '0'))::uuid $$;
create function pg_temp.entra(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('sub', p_user, 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(p_user::text, ''), true);
$$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values (pg_temp.t(), 'Taller Comprobantes', 'comprobantes@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.i('91'), 'authenticated', 'authenticated', 'persona-comprobante@example.invalid', '', now(), '{}', '{}', now(), now();
delete from public.user_profiles where user_id = pg_temp.i('91');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values (pg_temp.i('91'), pg_temp.t(), 'admin', '{}', true);
insert into public.suppliers (id, tenant_id, name) values (pg_temp.i('31'), pg_temp.t(), 'Mayorista Uno'), (pg_temp.i('32'), pg_temp.t(), 'Comercial Dos');
insert into public.conversations (id, tenant_id, type, channel, title, context_type, context_id, status) values
  (pg_temp.i('e1'), pg_temp.t(), 'support', 'whatsapp', 'Mayorista Uno', 'supplier', pg_temp.i('31'), 'active'),
  (pg_temp.i('e2'), pg_temp.t(), 'support', 'whatsapp', 'Comercial Dos', 'supplier', pg_temp.i('32'), 'active');
insert into public.supplier_quotes (id, tenant_id, supplier_id, conversation_id, message_id, said_at, quote_ref, net_amount, total_amount, lines)
values (pg_temp.i('501'), pg_temp.t(), pg_temp.i('31'), pg_temp.i('e1'), gen_random_uuid(), now() - interval '5 hours', '9001', 100000, 119000,
        '[{"code": "C29", "description": "CAMARA 29", "quantity": 10, "unit": 10000}]');

create function pg_temp.sale(p_id text, p_chat text, p_type text, p_text text, p_ago interval, p_file text default null) returns void language sql as $$
  insert into public.messages (id, tenant_id, conversation_id, content, type, metadata, created_at, message_direction)
  values (pg_temp.i(p_id), pg_temp.t(), pg_temp.i(p_chat), p_text, p_type,
          jsonb_strip_nulls(jsonb_build_object('filename', p_file, 'storage_bucket', 'chat-attachments', 'storage_path', 'prueba/' || p_id || '.jpg', 'content_type', 'image/jpeg', 'graph_payload', 'no se muestra')),
          now() - p_ago, 'outbound') $$;
create function pg_temp.hoy() returns text language sql as $$
  select string_agg(kind || ' ' || replace(item_key, pg_temp.i('501')::text, '501'), ', ' order by item_key)
    from public.agent_today_orders_internal(pg_temp.t(), null, now()) where kind in ('order_pay', 'order_note') $$;
create function pg_temp.marca(p_decision text, p_note text default null, p_ago interval default '0') returns void language plpgsql as $$
begin
  perform pg_temp.entra(pg_temp.i('91'));
  perform public.agent_today_mark_v1('quote:' || pg_temp.i('501') || ':note', 'order_note', p_decision, null, p_note);
  update public.agent_today_marks mark set created_at = now() - p_ago
   where mark.id = (select last.id from public.agent_today_marks last where last.tenant_id = pg_temp.t() and last.created_at >= now() order by last.created_at desc limit 1);
end $$;

-- 1. Lo que no es un comprobante -------------------------------------------------------------------------
select is(pg_temp.hoy(), 'order_pay quote:501:pay', 'lo que pidió está por transferir');
select pg_temp.sale('601', 'e1', 'image', '¿tienes de éstas?', '4 hours');
select is(pg_temp.hoy(), 'order_pay quote:501:pay', 'la foto de algo por lo que se pregunta no la paga');
select pg_temp.sale('602', 'e1', 'file', 'Te enviamos el documento de compra N° 1.', '230 minutes', 'orden.pdf');
select pg_temp.sale('603', 'e1', 'file', 'Archivo enviado', '220 minutes', 'documento_compra_1.pdf');
select is(pg_temp.hoy(), 'order_pay quote:501:pay', 'nuestra orden de compra tampoco');
select pg_temp.sale('604', 'e2', 'image', 'Imagen enviada', '210 minutes');
select is(pg_temp.hoy(), 'order_pay quote:501:pay', 'ni lo que sale por el chat de otro');

-- 2. Una que podría serlo se pregunta --------------------------------------------------------------------
select pg_temp.sale('605', 'e1', 'image', 'Imagen enviada', '3 hours');
select is(pg_temp.hoy(), 'order_note quote:501:note', 'se pregunta si es el comprobante, y ya no se dice transferir');
create temp table nota as select * from public.agent_today_orders_internal(pg_temp.t(), null, now()) where kind = 'order_note';
select is((select concat_ws('|', grp, audience, data#>>'{order,supplier}', (data#>>'{order,total}')::numeric::integer, (data#>>'{proof,at}')::timestamptz = now() - interval '3 hours', fresh_at = now() - interval '3 hours') from nota),
          'first|owner|Mayorista Uno|119000|t|t', 'con de quién es, cuánto pidió y cuándo salió la imagen');
select is((select w#>>'{why,0,c}' from (select public.agent_today_points_internal(n.item_key, n.kind, n.grp, n.rank, n.data, now(), jsonb_build_object('zone', 'America/Santiago', 'day', current_date)) as w from nota n) x),
          'unrecorded', 'pesa porque la plata ya salió y nadie la anotó');
select is((select public.agent_today_line_internal(n.kind, n.data, now(), 'America/Santiago') from nota n),
          'Anotar lo transferido a Mayorista Uno (salió una imagen por su chat, ¿es el comprobante?) · $119.000', 'y así se lo lee Claude');
select is((select string_agg(coalesce(q.value->>'paid', 'f') || '|' || coalesce(q.value->>'noted', 'f'), ',') from jsonb_array_elements(public.supplier_quotes_rows_internal(pg_temp.t(), null)) q), null,
          'en su chat no queda nada que mirar, como antes');

update public.company_settings set value = 'off' where tenant_id = pg_temp.t() and key = 'supplier_transfers_mode';
insert into public.company_settings (tenant_id, key, value) values (pg_temp.t(), 'supplier_transfers_mode', 'off') on conflict do nothing;
select is(pg_temp.hoy(), null, 'apagado: la imagen sólo saca la fila');
update public.company_settings set value = 'on' where tenant_id = pg_temp.t() and key = 'supplier_transfers_mode';

-- 3. «No es el comprobante» ------------------------------------------------------------------------------
select pg_temp.marca('dismissed', 'No es el comprobante', '100 minutes');
select is(pg_temp.hoy(), 'order_pay quote:501:pay', 'no era: vuelve a estar por transferir');
select pg_temp.marca('back', null, '90 minutes');
select is(pg_temp.hoy(), 'order_note quote:501:note', 'deshacerlo la pregunta de nuevo');
select pg_temp.marca('dismissed', 'Ya está anotada', '80 minutes');
select is(pg_temp.hoy(), 'order_note quote:501:note', 'sacarla por otra razón no dice que falte transferir');
select pg_temp.marca('dismissed', 'No es el comprobante', '70 minutes');
select is(pg_temp.hoy(), 'order_pay quote:501:pay', 'la última palabra manda');
select pg_temp.sale('606', 'e1', 'image', 'Imagen enviada', '1 hour');
select is(pg_temp.hoy(), 'order_note quote:501:note', 'una imagen que sale después se pregunta otra vez');
select is((select data#>>'{proof,at}' is not null and fresh_at > now() - interval '70 minutes' from public.agent_today_orders_internal(pg_temp.t(), null, now()) where kind = 'order_note'), true,
          'y lo que se dijo de la anterior no la esconde');

-- 4. La ficha y anotarla ---------------------------------------------------------------------------------
select pg_temp.entra(pg_temp.i('91'));
create temp table ficha as select public.supplier_transfer_sheet_v1('quote:' || pg_temp.i('501') || ':note') as s;
select is((select s#>>'{proof,id}' from ficha), pg_temp.i('606')::text, 'la ficha trae la última');
select is((select string_agg(k, ',' order by k) from ficha, jsonb_object_keys(s#>'{proof,media}') k), 'content_type,storage_bucket,storage_path', 'con lo justo para mostrarla');
create temp table anotada as select public.supplier_transfer_note_v1('comprobante-prueba-1', 'quote:' || pg_temp.i('501') || ':note', 119000, (now() at time zone 'America/Santiago')::date, 'bank') as r;
select is((select r#>>'{sent,id}' from anotada), pg_temp.i('606')::text, 'al anotarla queda con qué mensaje se mandó');
select is(pg_temp.hoy(), null, 'y sale de Hoy');
select is((select s#>>'{proof,id}' from (select public.supplier_transfer_sheet_v1('quote:' || pg_temp.i('501') || ':note') as s) x), pg_temp.i('606')::text, 'la ficha de lo anotado muestra ése');
select pg_temp.sale('607', 'e1', 'image', 'Imagen enviada', '5 minutes');
select is(pg_temp.hoy(), null, 'una foto de después no la vuelve a preguntar');
select isnt(public.supplier_transfer_undo_v1((select (r->>'id')::uuid from anotada)), null, 'se deshace');
select is(pg_temp.hoy(), 'order_note quote:501:note', 'y vuelve a preguntarse');

-- Anotada desde «Transferir a …», sin imagen, no inventa un comprobante.
insert into public.supplier_quotes (id, tenant_id, supplier_id, conversation_id, message_id, said_at, quote_ref, net_amount, total_amount, lines)
values (pg_temp.i('502'), pg_temp.t(), pg_temp.i('32'), pg_temp.i('e2'), gen_random_uuid(), now() - interval '2 hours', '9002', 50000, 59500, '[]');
select is((public.supplier_transfer_note_v1('comprobante-prueba-2', 'quote:' || pg_temp.i('502') || ':pay', 59500, (now() at time zone 'America/Santiago')::date, 'bank') ? 'sent'), false,
          'sin imagen, queda sin comprobante');

select * from finish();
rollback;
