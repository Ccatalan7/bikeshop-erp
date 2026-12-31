-- Regla única. La matriz del espejo prueba las combinaciones de la interfaz.
-- Aquí se ejercitan los comandos reales con sus disparadores y sus documentos.
-- Datos sintéticos en una copia con la forma de producción.
begin;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(175);

create function pg_temp.id(n int) returns uuid language sql immutable strict as $$
  select ('ba200100-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
create function pg_temp.estado(codigo text, taller int default 1) returns uuid
language sql stable strict as $$
  select id from public.job_statuses
   where tenant_id = pg_temp.id(taller) and upper(code) = codigo and is_active
$$;
create function pg_temp.sesion(n int) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(n))::text, true);
  perform set_config('request.jwt.claim.sub', pg_temp.id(n)::text, true);
end
$$;
create function pg_temp.plan_de(n int) returns jsonb language sql stable as $$
  select public.mechanic_job_next_steps_v1(array[pg_temp.id(n)]) #> '{jobs,0}'
$$;
create function pg_temp.pasos(n int) returns jsonb language sql stable as $$
  select jsonb_path_query_array(pg_temp.plan_de(n), '$.steps[*].code')
$$;
create function pg_temp.faltas(n int) returns jsonb language sql stable as $$
  select jsonb_path_query_array(pg_temp.plan_de(n), '$.missing[*].code')
$$;
create function pg_temp.oferta(n int) returns jsonb language sql stable as $$
  select pg_temp.plan_de(n) -> 'undo'
$$;
-- El menú ofrece deshacer justo lo que el comando acepta (20261231570000). Lo
-- comprueba cada movimiento de esta prueba. Una secuencia, porque un rechazo
-- deshace lo que se anote en una tabla.
create temp sequence desacuerdos;
grant usage, select on sequence desacuerdos to public;
create function pg_temp.mover(
  n int, destino text, llave text, visto text, respuestas jsonb default '{}',
  paso text default null, total numeric default null, deshace uuid default null
) returns jsonb language plpgsql as $$
declare
  ofrecido text := case when deshace is not null then pg_temp.oferta(n) ->> 'transition_id' end;
  r jsonb;
begin
  begin
    r := public.transition_mechanic_job_status_v3(
      p_job_id => pg_temp.id(n), p_status_id => pg_temp.estado(destino), p_operation_key => llave,
      p_reason_code => respuestas->>'reason', p_undoes_transition_id => deshace, p_step => paso,
      p_seen_status_id => pg_temp.estado(visto), p_seen_total => total, p_answers => respuestas);
  exception when others then
    if sqlerrm = 'job_status_undo_expired' and ofrecido = deshace::text then
      perform nextval('desacuerdos');
      raise warning 'Se ofrecía y no se aceptó: % %', n, llave;
    end if;
    raise;
  end;
  if (r ->> 'replay')::boolean then return r; end if;
  if deshace is not null and ofrecido is distinct from deshace::text then
    perform nextval('desacuerdos');
    raise warning 'Se aceptó y no se ofrecía: % %', n, llave;
  end if;
  -- Deshacer no se deshace, y la respuesta trae la misma oferta que la lectura.
  if pg_temp.oferta(n) ->> 'transition_id' is distinct from r ->> 'transition_id'
     or (r #> '{next_steps,jobs,0,undo}') - 'expires_in' is distinct from pg_temp.oferta(n) - 'expires_in'
     or r #> '{next_steps,jobs,0,undo}' is distinct from r #> '{response_snapshot,next_steps,jobs,0,undo}' then
    perform nextval('desacuerdos');
    raise warning 'La oferta no calza: % % % %', n, llave, r ->> 'transition_id', pg_temp.oferta(n);
  end if;
  return r;
end
$$;
create temp table recibos (clave text primary key, r jsonb not null) on commit drop;
create function pg_temp.cambio(clave text) returns uuid language sql stable as $$
  select (r->>'transition_id')::uuid from recibos where recibos.clave = $1
$$;

insert into public.tenants (id, shop_name, owner_email, timezone) values
  (pg_temp.id(1), 'Taller A', 'taller-a@example.invalid', 'America/Santiago'),
  (pg_temp.id(2), 'Taller B', 'taller-b@example.invalid', 'America/Santiago');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'flujo-' || n || '@example.invalid',
       '', now(), '{}', '{}', now(), now() from generate_series(11, 12) n;
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true),
  (pg_temp.id(12), pg_temp.id(2), 'admin', '{}', true);

insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active)
values (pg_temp.id(21), pg_temp.id(1), 'canal-flujo', 'Canal de prueba', true);
insert into public.customers (id, tenant_id, name, phone, is_active) values
  (pg_temp.id(31), pg_temp.id(1), 'Con celular', '+56 9 1111 2222', true),
  (pg_temp.id(32), pg_temp.id(1), 'Sin celular', null, true),
  (pg_temp.id(33), pg_temp.id(2), 'Del otro taller', null, true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  (pg_temp.id(41), pg_temp.id(1), pg_temp.id(31), 'Serie', 'Uno'),
  (pg_temp.id(42), pg_temp.id(1), pg_temp.id(32), 'Serie', 'Dos'),
  (pg_temp.id(43), pg_temp.id(2), pg_temp.id(33), 'Serie', 'Tres'),
  (pg_temp.id(44), pg_temp.id(1), pg_temp.id(32), 'Serie', 'Cuatro');
insert into public.products (id, tenant_id, name, sku, price, cost, product_type, is_service,
  track_stock, inventory_qty, stock_quantity, min_stock_level, max_stock_level)
values (pg_temp.id(51), pg_temp.id(1), 'Cadena', 'FLUJO-CAD', 12000, 6000, 'product', false, true, 0, 0, 0, 100);
select set_config('app.skip_stock_adjustment_trigger', 'true', true);
update public.products set inventory_qty = 8, stock_quantity = 8 where id = pg_temp.id(51);
select set_config('app.skip_stock_adjustment_trigger', '', true);

-- Completar el catálogo de estados de un taller nuevo.
insert into public.job_statuses (tenant_id, name, code, phase, sort_order, is_system, is_active)
select pg_temp.id(1), v.nombre, v.codigo, v.fase, 100 + v.orden, false, true
  from (values
    (1, 'Desglosar', 'DESGLOSAR', 'todo'),
    (2, 'Garantía', 'GARANTA', 'todo'),
    (3, 'Presupuesto', 'PRESUPUESTO', 'todo'),
    (4, 'Contactar', 'CONTACTAR', 'in_progress'),
    (5, 'Comenzar', 'COMENZAR', 'in_progress'),
    (6, 'En pausa', 'EN_PAUSA', 'in_progress'),
    (7, 'Probado', 'PROBADO', 'in_progress'),
    (8, 'Retiro sin servicio', 'RETIRO_SIN_SERVICIO', 'complete')
  ) v(orden, nombre, codigo, fase)
 where pg_temp.estado(v.codigo) is null;

-- Cantidades no nulas se cargan como líneas, para que la base calcule el total.
create temp table casos on commit drop as
select * from (values
  -- id, taller, cliente, bici, tipo, estado, precio, primer paso esperado
  (201, 1, 32, 42, 'quotation', 'PENDIENTE',             0, 'diagnose'),
  (202, 1, 31, 41, 'quotation', 'PENDIENTE',         12000, 'send_quote'),
  (203, 1, 32, 42, 'quotation', 'PENDIENTE',         15000, 'to_workshop'),
  (204, 1, 32, 42, 'quotation', 'PENDIENTE',         15000, 'to_workshop'),
  (205, 1, 32, 42, 'quotation', 'EN_CURSO',              0, 'finish'),
  (206, 1, 31, 41, 'quotation', 'DIAGNOSTICO',       17000, 'send_quote'),
  (207, 1, 31, 41, 'quotation', 'EN_CURSO',          14000, 'finish'),
  (208, 1, 32, 42, 'service',   'EN_CURSO',           9000, 'finish'),
  (209, 1, 32, 42, 'quotation', 'EN_CURSO',          13000, 'finish'),
  (210, 1, 32, null,'quotation','PRESUPUESTO',        5000, 'approve'),
  (211, 1, 32, 42, 'service',   'PENDIENTE',             0, 'diagnose'),
  (212, 1, 32, 42, 'quotation', 'DIAGNOSTICO',        7000, 'to_workshop'),
  (213, 1, 32, 42, 'service',   'PENDIENTE',             0, 'diagnose'),
  (214, 1, 32, 42, 'warranty',  'GARANTA',            4000, 'evaluate'),
  (215, 1, 32, 42, 'warranty',  'GARANTA',            5000, 'evaluate'),
  (216, 1, 32, 42, 'quotation', 'DIAGNOSTICO',           0, 'prepare_quote'),
  (217, 1, 32, 42, 'service',   'EN_CURSO',          18000, 'finish'),
  (218, 1, 32, 42, 'quotation', 'PENDIENTE',          8000, 'to_workshop'),
  (219, 1, 31, 41, 'quotation', 'ESPERANDO_APROBACION', 16000, 'to_workshop'),
  (220, 1, 32, 42, 'service',   'CANCELADO',             0, null),
  (221, 1, 32, 42, 'service',   'PENDIENTE',             0, 'diagnose'),
  (222, 1, 32, 42, 'service',   'EN_CURSO',           6000, 'finish'),
  (223, 1, 32, 42, 'quotation', 'PENDIENTE',         10000, 'to_workshop'),
  (224, 1, 32, null,'quotation','PRESUPUESTO',       12000, 'approve'),
  (225, 1, 32, 42, 'service',   'ENTREGADO',             0, null),
  (299, 2, 33, 43, 'service',   'PENDIENTE',             0, 'diagnose')
) v(n, taller, cliente, bici, tipo, estado, precio, primero);

insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, job_type,
  quotation_status, quotation_valid_until, warranty_outcome, is_warranty_job, status, status_id,
  priority, client_request, created_by, arrival_date)
select pg_temp.id(n), pg_temp.id(taller), pg_temp.id(cliente), pg_temp.id(bici), 'FL-' || n, tipo,
       case when tipo = 'quotation' then 'pending' end,
       case when tipo = 'quotation' then now() + interval '10 days' end,
       case when tipo = 'warranty' then 'pending' end, tipo = 'warranty',
       estado, pg_temp.estado(estado, taller), 'NORMAL', 'Ajuste', pg_temp.id(10+taller), now() - interval '1 day'
  from casos;
insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id, order_index)
select pg_temp.id(n+100), pg_temp.id(taller), pg_temp.id(n), pg_temp.id(bici), 0 from casos where bici is not null;
insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id, order_index)
values (pg_temp.id(408), pg_temp.id(1), pg_temp.id(208), pg_temp.id(44), 1);
insert into public.mechanic_job_items (id, tenant_id, job_id, product_id, product_name, item_type,
  quantity, unit_price, total_price, location_key)
select pg_temp.id(500+n), pg_temp.id(taller), pg_temp.id(n), case when n in (202,222,224) then pg_temp.id(51) end,
       case when n in (202,222,224) then 'Cadena' else 'Ajuste' end, case when n in (202,222,224) then 'product' else 'service' end,
       1, precio, precio, 'none'
  from casos where precio > 0;
insert into public.mechanic_job_quote_versions (id, tenant_id, job_id, version, total, document,
  content_hash, first_sent_at, last_sent_at, sends, source)
select pg_temp.id(919), pg_temp.id(1), pg_temp.id(219), 1, 16000, d,
       public.mechanic_job_quote_content_hash_internal(d), now() - interval '2 hours',
       now() - interval '2 hours', 1, 'envio'
  from (select public.job_quote_compare_internal(pg_temp.id(1), pg_temp.id(219)) d) doc;

select pg_temp.sesion(11);
select is(public.job_next_step_set_mode_v1('on'), 'on', 'el recorrido actual está encendido');
select is(public.job_accounting_gates_set_mode_v1('on'), 'on', 'las puertas contables aplican los efectos reales');

select is((select disposition from public.workshop_backup_policy_internal()
            where table_name = 'job_move_undo_internal'), 'exclude',
          'la recuperación no revive un Deshacer transitorio');

-- El interruptor, los recibos que ya están en bandeja y los dos talleres.
select ok(not public.job_move_enabled_internal_v1(pg_temp.id(1)), 'la regla nueva parte apagada');
select is(public.mechanic_job_next_steps_v1()::text,
          public.mechanic_job_next_steps_legacy_internal_v1(null)::text,
          'sin ajuste, la respuesta completa es idéntica byte por byte');
insert into public.company_settings (tenant_id, key, value)
values (pg_temp.id(1), 'job_move_mode', 'off')
on conflict (tenant_id, key) do update set value = excluded.value;
select is(public.mechanic_job_next_steps_v1(array[pg_temp.id(201),pg_temp.id(220),pg_temp.id(299)])::text,
          public.mechanic_job_next_steps_legacy_internal_v1(array[pg_temp.id(201),pg_temp.id(220),pg_temp.id(299)])::text,
          'apagado, con lista de ids, incluye el cerrado propio y descarta el ajeno igual que antes');
select throws_ok($$select pg_temp.mover(201,'DIAGNOSTICO','flujo:apagado','PENDIENTE')$$,
  'P0001', 'job_move_disabled', 'v3 no escribe cuando el taller está apagado');
insert into recibos values ('anterior', public.transition_mechanic_job_status_v2(
  pg_temp.id(221), pg_temp.estado('DIAGNOSTICO'), 'flujo:antes'));
update public.company_settings set value = 'on' where tenant_id = pg_temp.id(1) and key = 'job_move_mode';
select is(public.transition_mechanic_job_status_v2(pg_temp.id(221), pg_temp.estado('DIAGNOSTICO'),
          'flujo:antes')->>'id', (select r->>'id' from recibos where clave = 'anterior'),
          'un reintento v2 anterior al encendido conserva el recibo');
select is(public.transition_mechanic_job_status_v2(pg_temp.id(221), pg_temp.estado('EN_CURSO'),
          'flujo:en-cola')->>'to_status_id', pg_temp.estado('EN_CURSO')::text,
          'un comando v2 en espera sigue entrando con el interruptor encendido');
update casos set primero = 'finish' where n = 221;

select ok(not has_function_privilege('authenticated',
    'public.mechanic_job_next_steps_legacy_internal_v1(uuid[])', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.job_move_plans_internal_v1(uuid,uuid[])', 'EXECUTE')
  and not has_function_privilege('anon', 'public.mechanic_job_next_steps_v1(uuid[])', 'EXECUTE'),
  'la app no elige el taller ni usa el lector interno');
select ok(bool_and(has_function_privilege(rol::name, 'public.transition_mechanic_job_status_v3(uuid,uuid,text,text,text,uuid,text,text,uuid,jsonb,numeric)', 'EXECUTE')
                = has_function_privilege(rol::name, 'public.transition_mechanic_job_status_v2(uuid,uuid,text,text,text,uuid,text,text,uuid)', 'EXECUTE')),
          'v3 conserva los mismos permisos que v2')
  from unnest(array['anon','authenticated','service_role']) rol;
select is(public.mechanic_job_next_steps_v1(array[pg_temp.id(299)])->'jobs', '[]'::jsonb,
          'la sesión de A no lee los planes del taller B');
select throws_ok($$select pg_temp.mover(299,'DIAGNOSTICO','flujo:ajeno','PENDIENTE')$$,
  'P0002', 'job_missing', 'no hay movimiento de un trabajo ajeno');
select throws_ok($$select public.transition_mechanic_job_status_v3(
  p_job_id => pg_temp.id(201), p_status_id => pg_temp.estado('DIAGNOSTICO',2),
  p_operation_key => 'flujo:estado-ajeno', p_seen_status_id => pg_temp.estado('PENDIENTE'),
  p_answers => '{}')$$, 'P0001', 'job_status_invalid', 'no hay movimiento a un estado de otro taller');
select is((select count(*)::int from public.mechanic_jobs
            where id in (pg_temp.id(201),pg_temp.id(299)) and status = 'PENDIENTE'),
          2, 'ambos trabajos siguen iguales');
select pg_temp.sesion(12);
select is(public.job_next_step_set_mode_v1('on'), 'on', 'también usa Sigue el otro taller');
select ok(not (pg_temp.plan_de(299) ? 'missing') and pg_temp.plan_de(201) is null,
          'B no hereda el interruptor ni los trabajos de A');
select pg_temp.sesion(11);

-- 1, 2, 8 y 12. Casos límite, orden, planes por lote y plan individual.
create temp table lote on commit drop as
select (p->>'job_id')::uuid as id, p from jsonb_array_elements(public.mechanic_job_next_steps_v1(
  (select array_agg(pg_temp.id(n) order by n) from casos)) -> 'jobs') p;
select is((select count(*) from lote), (select count(*) from casos where taller = 1),
          'un plan por trabajo propio, incluso el que ya cerró');
select is((select array_agg(c.n order by c.n) from casos c left join lote l on l.id = pg_temp.id(c.n)
   where c.taller = 1 and (l.id is null or l.p#>>'{steps,0,code}' is distinct from c.primero
     or (c.primero is null and l.p->'steps' is distinct from '[]'::jsonb))),
   null::integer[], 'el primer paso es posible, corresponde a los hechos o se cierra sin paso');
select ok((select bool_and(l.p = pg_temp.plan_de(c.n) and l.p ?& array[
  'steps','missing','skipped','bike_statuses','documents','facts','balance','can_message','no_charge'])
  from casos c join lote l on l.id = pg_temp.id(c.n)),
  'la ficha y la consulta en lote devuelven el mismo plan completo');
select is(pg_temp.pasos(202), '["send_quote","approve","decline"]'::jsonb,
  'con celular ofrece enviar antes de empezar');
select is(pg_temp.pasos(203), '["to_workshop","approve","decline"]'::jsonb,
  'sin celular no ofrece mandar un mensaje');
select is(pg_temp.faltas(205), '["amount"]'::jsonb, 'sin monto aún no significa sin cargo');
select is(pg_temp.faltas(214), '["warranty"]'::jsonb, 'antes de evaluar la garantía no se pide aprobar ni cobrar');
select is(pg_temp.faltas(208), '[]'::jsonb, 'no se inventa una aprobación pendiente para un servicio antiguo');

-- Una bici hereda también cuando la siguiente orden viene de un equipo
-- que sólo conoce v2. Una asignación individual vieja se limpia al mover.
update public.mechanic_job_bikes set status_id = pg_temp.estado('DIAGNOSTICO')
 where tenant_id = pg_temp.id(1) and job_id = pg_temp.id(221);
insert into recibos values ('hereda', pg_temp.mover(221,'EN_PAUSA','flujo:hereda','EN_CURSO',paso=>'pause'));
select ok((select b.status_id is null and j.status_id = pg_temp.estado('EN_PAUSA')
              from public.mechanic_job_bikes b join public.mechanic_jobs j
                on j.tenant_id = b.tenant_id and j.id = b.job_id
             where b.tenant_id = pg_temp.id(1) and b.job_id = pg_temp.id(221))
          and pg_temp.plan_de(221)#>>array['bike_statuses',pg_temp.id(321)::text] = 'EN_PAUSA',
  'una bicicleta sola queda sin estado propio al pasar por v3');
insert into recibos values ('equipo-v2', public.transition_mechanic_job_status_v2(
  pg_temp.id(221),pg_temp.estado('EN_CURSO'),'flujo:hereda-v2'));
select ok((select b.status_id is null and coalesce(b.status_id,j.status_id) = pg_temp.estado('EN_CURSO')
              from public.mechanic_job_bikes b join public.mechanic_jobs j
                on j.tenant_id = b.tenant_id and j.id = b.job_id
             where b.tenant_id = pg_temp.id(1) and b.job_id = pg_temp.id(221))
          and pg_temp.plan_de(221)#>>array['bike_statuses',pg_temp.id(321)::text] = 'EN_CURSO',
  'la bici sigue al trabajo si otra persona usa v2 después');

-- 7, 9 y 11. Una respuesta vencida no autoriza el precio actual ni deja efectos.
select throws_ok($$select pg_temp.mover(202,'FINALIZADO','flujo:estado','EN_CURSO',
  '{"approval":"in_person"}','finish',12000)$$,
  'P0001', 'job_status_moved', 'otro equipo ya cambió el estado');
select throws_ok($$select pg_temp.mover(202,'FINALIZADO','flujo:precio','PENDIENTE',
  '{"approval":"in_person"}','finish',9000)$$,
  'P0001', 'job_total_changed', 'no se aprueba un monto distinto del visto');
select ok(not exists (select from public.mechanic_job_approvals where job_id = pg_temp.id(202))
  and (select status = 'PENDIENTE' and invoice_id is null from public.mechanic_jobs where id = pg_temp.id(202)),
  'el rechazo deja intactos el trabajo, la aprobación y la factura');

select throws_ok($$select pg_temp.mover(214,'FINALIZADO','flujo:paso-ajeno','GARANTA',
  '{"warranty":"later"}','evaluate')$$, 'P0001','job_move_answers_invalid',
  'evaluar la garantía no permite saltarse el recuadro de cierre con otro destino');
select throws_ok($$select pg_temp.mover(202,'FINALIZADO','flujo:sin-precio','PENDIENTE',
  '{"approval":"in_person"}','finish')$$, 'P0001','job_total_changed',
  'aprobar requiere el monto que vio la persona');
select throws_ok($$select pg_temp.mover(202,'FINALIZADO','flujo:no-puede','PENDIENTE',
  '{"tenant_id":"otro","approval":"none"}')$$, 'P0001','job_move_answers_invalid',
  'respuestas desconocidas no cambian el ámbito de la sesión');

create temp view facturas as
select c.n, j.status as estado, f.id, f.status, f.total, f.paid_amount
  from casos c join public.mechanic_jobs j on j.id = pg_temp.id(c.n) and j.tenant_id = pg_temp.id(c.taller)
  left join public.sales_invoices f on f.tenant_id = j.tenant_id and f.id = j.invoice_id;
insert into recibos values ('terminar',pg_temp.mover(202,'FINALIZADO','flujo:terminar','PENDIENTE',
  '{"approval":"in_person"}','finish',12000));

-- El recibo se compara como en matchesReceipt, incluido el mapa completo de respuestas.
select ok((select nullif(r->>'id','') is not null and pg_temp.cambio('terminar') is not null
   and r->>'job_id' = pg_temp.id(202)::text and r->>'operation_key' = 'flujo:terminar'
   and r->>'to_status_id' = pg_temp.estado('FINALIZADO')::text
   and r->'request_snapshot' = jsonb_build_object(
     'job_id', pg_temp.id(202), 'status_id', pg_temp.estado('FINALIZADO'),
     'seen_status_id', pg_temp.estado('PENDIENTE'), 'step', 'finish',
     'answers', '{"approval":"in_person"}'::jsonb, 'seen_total', 12000)
   and r#>>'{response_snapshot,job_id}' = r->>'job_id'
   and r#>>'{response_snapshot,status_id}' = r->>'to_status_id'
   and r#>'{response_snapshot,changed}' = 'true'::jsonb
   and r#>>'{response_snapshot,job,id}' = r->>'job_id'
   and r#>>'{response_snapshot,job,status_id}' = r->>'to_status_id'
   and r#>>'{response_snapshot,job,status}' = r#>>'{response_snapshot,status}'
   and r#>>'{response_snapshot,job,invoice_id}' = (select id::text from facturas where n = 202)
   from recibos where clave = 'terminar'), 'recibo v3 con la solicitud exacta y el resultado real');
select is((select r#>'{next_steps,jobs,0}' #- '{undo,expires_in}' from recibos where clave = 'terminar'),
          pg_temp.plan_de(202) #- '{undo,expires_in}',
          'la respuesta del movimiento trae el mismo plan que la ficha recién leída');
select ok((select estado = 'FINALIZADO' and status = 'confirmed' and total = 12000 and paid_amount = 0
           from facturas where n = 202)
  and (select inventory_qty = 7 and stock_quantity = 7 from public.products where id = pg_temp.id(51))
  and (select count(*) = 1 from public.mechanic_job_approvals where job_id = pg_temp.id(202)
        and channel = 'in_person' and undone_at is null),
  'el salto con aprobación confirma la factura y descuenta exactamente una unidad');
select is(pg_temp.faltas(202), '["balance"]'::jsonb, 'terminado y facturado, sólo queda cobrar');
create temp table avisos on commit drop as
select id from public.workshop_customer_notices where tenant_id = pg_temp.id(1) and job_id = pg_temp.id(202);
insert into recibos values ('reintento',pg_temp.mover(202,'FINALIZADO','flujo:terminar','PENDIENTE',
  '{"approval":"in_person"}','finish',12000));
select is((select r->>'id' from recibos where clave = 'reintento'),
          (select r->>'id' from recibos where clave = 'terminar'),
          'la llave manda antes de revisar el estado que vio el primer toque');
select throws_ok($$select pg_temp.mover(202,'FINALIZADO','flujo:terminar','PENDIENTE',
  '{"approval":"phone"}','finish',12000)$$,
  'P0001','job_status_operation_mismatch', 'la misma llave con otra respuesta no vale');
select ok((select count(*) = 1 from public.sales_invoices where tenant_id = pg_temp.id(1))
  and (select count(*) = 1 from public.mechanic_job_approvals where job_id = pg_temp.id(202))
  and (select count(*) = 1 from public.mechanic_job_status_transitions
        where job_id = pg_temp.id(202) and to_status_id = pg_temp.estado('FINALIZADO'))
  and (select inventory_qty = 7 and stock_quantity = 7 from public.products where id = pg_temp.id(51))
  and not exists (select from public.sales_payments where invoice_id = (select id from facturas where n = 202))
  and not exists (select id from public.workshop_customer_notices where job_id = pg_temp.id(202)
                   except select id from avisos),
  'no duplica aprobación, factura, movimiento de stock, pago ni aviso');
select is(pg_temp.oferta(202) - 'expires_in', jsonb_build_object(
    'transition_id', pg_temp.cambio('terminar'), 'status_id', pg_temp.estado('PENDIENTE'),
    'bikes', jsonb_build_object(pg_temp.id(302), pg_temp.estado('PENDIENTE')),
    'returns', '["invoice_void","approval"]'::jsonb),
  'la lectura ofrece deshacer: a qué estado vuelve, la factura que se anula y la aprobación que se quita');
select ok((pg_temp.oferta(202) ->> 'expires_in')::int between 540 and 600, 'y cuántos segundos quedan');
select ok(not (select e.response_snapshot #> '{next_steps,jobs,0}' ? 'undo'
    from public.mechanic_job_status_transition_events e where e.id = (select (r->>'id')::uuid from recibos where clave = 'terminar')),
  'el recibo guardado no la conserva: una repetición puede llegar cuando ya venció');
insert into recibos values ('deshacer', pg_temp.mover(202,'PENDIENTE','flujo:deshacer',null,
  deshace => pg_temp.cambio('terminar')));
select is(pg_temp.oferta(202), null, 'lo deshecho no se ofrece deshacer');
select ok((select estado = 'PENDIENTE' and id is null from facturas where n = 202)
  and (select inventory_qty = 8 and stock_quantity = 8 from public.products where id = pg_temp.id(51))
  and not exists (select from public.mechanic_job_approvals where job_id = pg_temp.id(202) and undone_at is null)
  and pg_temp.plan_de(202)->'skipped' = '[]'::jsonb,
  'Deshacer devuelve el estado, los saltos y el stock, revierte la aprobación y desvincula el documento');
select is(pg_temp.mover(202,'PENDIENTE','flujo:deshacer',null,deshace => pg_temp.cambio('terminar'))->>'id',
          (select r->>'id' from recibos where clave = 'deshacer'),
          'el propio Deshacer también admite un reintento');
select throws_ok($$select pg_temp.mover(202,'PENDIENTE','flujo:ya-deshice',null,
  deshace => pg_temp.cambio('terminar'))$$, 'P0001','job_status_undo_expired',
  'no se deshace un movimiento que ya no es el último');
insert into recibos values ('diagnostico',pg_temp.mover(201,'DIAGNOSTICO','flujo:diag','PENDIENTE',
  paso => 'diagnose'));
select is(pg_temp.pasos(201)->>0, 'prepare_quote', 'después del diagnóstico falta armar el presupuesto');
select is(pg_temp.oferta(201) -> 'returns', '[]'::jsonb, 'un paso sin documentos sólo devuelve el estado');
update public.mechanic_job_status_transitions set occurred_at = clock_timestamp() - interval '11 minutes'
 where id = pg_temp.cambio('diagnostico');
select is(pg_temp.oferta(201), null, 'pasados diez minutos tampoco se ofrece');
select throws_ok($$select pg_temp.mover(201,'PENDIENTE','flujo:tarde',null,
  deshace => pg_temp.cambio('diagnostico'))$$,
  'P0001','job_status_undo_expired','pasados diez minutos ya no se puede deshacer');

-- 3, 4 y 5. Dos trabajos iguales, uno paso a paso sin aprobar y otro de una vez.
-- Se lee Sigue entre cambios. Un salto nunca declara hecha una pregunta.
insert into recibos values ('cola', pg_temp.mover(203,'COMENZAR','flujo:cola','PENDIENTE',
  '{"approval":"none"}','to_workshop'));
select is(pg_temp.pasos(203)->>0, 'start', 'la falta de aprobación no detiene el trabajo');
insert into recibos values ('empezar', pg_temp.mover(203,'EN_CURSO','flujo:empezar','COMENZAR',
  paso => 'start'));
select is(pg_temp.pasos(203)->>0, 'finish', 'se puede terminar y la nota sigue avisando');
insert into recibos values ('terminar-sin', pg_temp.mover(203,'FINALIZADO','flujo:terminar-sin',
  'EN_CURSO','{"approval":"none"}','finish'));
select ok(pg_temp.pasos(203)->>0 = 'deliver' and pg_temp.faltas(203) = '["approval","balance"]'::jsonb
  and (select id is null from facturas where n = 203),
  'Terminado sin aprobar se reconoce por la nota y todavía no factura');
insert into recibos values ('entregar-sin', pg_temp.mover(203,'ENTREGADO','flujo:entregar-sin',
  'FINALIZADO','{"approval":"none"}','deliver'));
insert into recibos values ('directo', pg_temp.mover(204,'ENTREGADO','flujo:directo','PENDIENTE',
  '{"approval":"none"}'));
select ok(pg_temp.pasos(203) = '["collect"]'::jsonb and pg_temp.pasos(204) = pg_temp.pasos(203)
  and pg_temp.faltas(203) = '["approval","balance"]'::jsonb and pg_temp.faltas(204) = pg_temp.faltas(203)
  and (select count(*) = 2 from facturas where n in (203,204) and estado = 'ENTREGADO' and id is null)
  and not exists (select from public.mechanic_job_approvals where job_id in (pg_temp.id(203),pg_temp.id(204)))
  and not exists (select from public.mechanic_job_quote_versions where job_id in (pg_temp.id(203),pg_temp.id(204))),
  'llegar directo o por pasos deja la misma entrega por cobrar, sin factura, envío ni aprobación');
select ok(pg_temp.plan_de(204)->'skipped' @> '["diagnose","approve","start","finish"]'::jsonb,
  'los pasos intermedios del salto están marcados como saltados');
select ok(exists (select from jsonb_array_elements(public.mechanic_job_next_steps_v1()->'jobs') p
                   where p->>'job_id' = pg_temp.id(204)::text and p#>>'{steps,0,code}' = 'collect'),
  'la consulta de abiertos no pierde el entregado que todavía debe y no tiene factura');

-- El recorrido de cobro termina en el pago real. No hay pago implícito por pedir la pantalla.
insert into recibos values ('cobrar', pg_temp.mover(203,'ENTREGADO','flujo:cobrar','ENTREGADO',
  '{"approval":"phone","payment":"collect"}','collect',15000));
select ok((select status = 'confirmed' and total = 15000 and paid_amount = 0 from facturas where n = 203)
  and pg_temp.faltas(203) = '["balance"]'::jsonb,
  'aprobar después de entregar factura sin inventar el pago');
create function pg_temp.abonar(n int, monto numeric, llave text) returns void language sql as $$
  insert into public.sales_payments (tenant_id, invoice_id, payment_method_id, amount, idempotency_key, date)
  select pg_temp.id(1), f.id, (select id from public.payment_methods
      where tenant_id = pg_temp.id(1) and is_active order by sort_order, id limit 1), monto, llave, now()
    from facturas f where f.n = $1
$$;
insert into recibos values ('tardia', pg_temp.mover(204,'ENTREGADO','flujo:tardia','ENTREGADO',
  '{"approval":"in_person","payment":"collect"}','collect',15000));
select ok(pg_temp.cambio('tardia') is not null and (select estado = 'ENTREGADO' and status = 'confirmed'
          and paid_amount = 0 from facturas where n = 204),
  'una aprobación posterior que no mueve el trabajo también tiene Deshacer');
insert into recibos values ('undo-tardia',pg_temp.mover(204,'ENTREGADO','flujo:undo-tardia',null,
  deshace => pg_temp.cambio('tardia')));
select ok((select estado = 'ENTREGADO' and id is null from facturas where n = 204)
  and not exists (select from public.mechanic_job_approvals where job_id = pg_temp.id(204) and undone_at is null)
  and pg_temp.faltas(204) ? 'approval',
  'deshacer el sí tardío conserva la entrega, desvincula el documento y vuelve a faltar la autorización');
select pg_temp.abonar(203,6000,'flujo:abono');
select throws_ok($$select pg_temp.mover(203,'ENTREGADO','flujo:undo-cobro',null,
  deshace => pg_temp.cambio('cobrar'))$$, 'P0001','job_status_undo_expired',
  'un abono posterior impide revertir la aprobación y la factura');
select ok(pg_temp.pasos(203) = '["collect"]'::jsonb and (pg_temp.plan_de(203)->>'balance')::numeric = 9000,
  'un abono conserva Cobrar sólo por el saldo');
select pg_temp.abonar(203,9000,'flujo:saldo');
select ok(pg_temp.pasos(203) = '[]'::jsonb and pg_temp.faltas(203) = '[]'::jsonb
  and jsonb_array_length(pg_temp.plan_de(203)#>'{documents,payments}') = 2,
  'entregado y pagado no tiene Sigue y conserva ambos comprobantes');
select is(pg_temp.mover(203,'ENTREGADO','flujo:cobrar','ENTREGADO',
          '{"approval":"phone","payment":"collect"}','collect',15000)->>'id',
          (select r->>'id' from recibos where clave = 'cobrar'), 'el recibo original sirve aun después de pagar');
select is((select count(*) from public.sales_payments where invoice_id = (select id from facturas where n = 203)
            and deleted_at is null), 2::bigint, 'el reintento respeta los dos pagos existentes');

-- 2, 8 y 10. Presentar, enviar y aprobar son hechos distintos. El precio
-- por sí solo no detecta un reemplazo de línea.
insert into recibos values ('sabe', pg_temp.mover(206,'ESPERANDO_APROBACION','flujo:sabe',
  'DIAGNOSTICO','{"quote":"known"}','send_quote'));
select ok(pg_temp.plan_de(206)->>'presented_at' is not null and pg_temp.plan_de(206)->>'quote_sent_at' is null
  and pg_temp.pasos(206)->>0 = 'to_workshop' and pg_temp.faltas(206) = '["approval"]'::jsonb
  and not exists (select from public.mechanic_job_quote_versions where job_id = pg_temp.id(206)),
  'Ya lo sabe no finge un envío ni una aprobación');
select is(pg_temp.plan_de(219)#>>'{documents,quotes,0,id}', pg_temp.id(919)::text,
  'una versión efectivamente enviada se puede abrir');
select ok((select waiting_approval and not quote_not_sent from public.workshop_board_v1()
            where job_id = pg_temp.id(206)),
  'en la tabla presentar sin enviar también deja el presupuesto esperando respuesta');

-- El botón conserva la salida operativa. Se pregunta por la versión
-- vigente tanto si se mostró en el mesón como si se envió.
select is((select count(*) from public.workshop_board_v1()
            where job_id in (pg_temp.id(206),pg_temp.id(219))
              and next_step = 'que el cliente apruebe' and waiting_approval
              and not quote_not_sent and not quote_changed_since_sent
              and pg_temp.pasos(case when job_id = pg_temp.id(206) then 206 else 219 end)->>0 = 'to_workshop'),
          2::bigint, 'Sigue deja pasar al taller pero la tabla espera la respuesta en ambos canales');
select is((select next_step from public.workshop_board_v1() where job_id = pg_temp.id(212)),
          'pasar al taller', 'sin envío ni presentación no se atribuye una espera al cliente');

-- Sin tarjeta en Hoy, el cierre reconstruye los plazos desde el mismo plan.
update public.mechanic_jobs set deadline = now() where id in (pg_temp.id(206), pg_temp.id(219));
select is((select count(*) from public.day_close_agenda_internal(
              pg_temp.id(1), public.tenant_business_date(pg_temp.id(1),now()), now(), '[]', null) a
            where a.data#>>'{job,id}' in (pg_temp.id(206)::text, pg_temp.id(219)::text)
              and a.data#>>'{job,step}' = 'approve'),
          2::bigint, 'el cierre también espera el sí del presupuesto mostrado o enviado sin tarjeta');
update public.mechanic_jobs set deadline = null where id in (pg_temp.id(206), pg_temp.id(219));

-- Adelantar el reloj de la agenda, sin cambiar el orden de sus prioridades.
-- Sin cola propia de piezas, una espera larga también aparece en Hoy.
insert into public.company_settings (tenant_id,key,value) values (pg_temp.id(1),'job_parts_wait_mode','off')
  on conflict (tenant_id,key) do update set value = excluded.value;
insert into recibos values ('espera-sin-pieza',pg_temp.mover(221,'ESPERANDO_REPUESTOS',
  'flujo:espera-sin-pieza','EN_CURSO',paso => 'missing_part'));
create temp table pendientes_hoy on commit drop as
select a.data#>>'{job,id}' as id, a.data#>>'{job,step}' as paso, a.kind, a.item_key,
       public.agent_today_line_internal(a.kind,a.data,now()+interval '11 days','UTC') as texto
  from public.agent_today_work_internal(pg_temp.id(1),pg_temp.id(11),now()+interval '11 days') a;
select is((select count(*) from pendientes_hoy
            where id in (pg_temp.id(206)::text, pg_temp.id(219)::text) and paso = 'approve'),
          2::bigint, 'Hoy espera la misma respuesta para el presupuesto mostrado y el enviado');
select ok((select kind = 'job_workshop' and texto like 'Falta que el cliente apruebe%'
             from pendientes_hoy where id = pg_temp.id(206)::text),
          'la presentación sin envío tampoco vuelve a ser una cotización por cerrar en Hoy');
select ok(pg_temp.pasos(221)->>0 = 'part_arrived' and not (pg_temp.faltas(221) ? 'part')
          and (select waiting_part and next_step = 'que llegue el repuesto'
                 from public.workshop_board_v1() where job_id = pg_temp.id(221)),
          'espera repuestos sin pieza individual, sin inventar la pieza ni decir que está en pausa');
select ok((select paso = 'part_arrived' and texto like 'Falta que llegue el repuesto%'
             from pendientes_hoy where id = pg_temp.id(221)::text),
          'el texto de Hoy espera el repuesto aunque la tarjeta se haya originado por su antigüedad');
update public.company_settings set value = 'off' where tenant_id = pg_temp.id(1) and key = 'job_move_mode';
select ok((select a.kind = 'job_paused' and a.item_key = p.item_key
             from public.agent_today_work_internal(pg_temp.id(1),pg_temp.id(11),now()+interval '11 days') a
             join pendientes_hoy p on p.id = a.data#>>'{job,id}' where p.id = pg_temp.id(221)::text),
          'apagado conserva la tarjeta anterior y su llave de postergación');
update public.company_settings set value = 'on' where tenant_id = pg_temp.id(1) and key = 'job_move_mode';
insert into recibos values ('llego-sin-pieza',pg_temp.mover(221,'EN_CURSO',
  'flujo:llego-sin-pieza','ESPERANDO_REPUESTOS',paso => 'part_arrived'));
select ok(pg_temp.plan_de(221)->>'status_code' = 'EN_CURSO' and not exists (
            select from public.supply_needs where tenant_id = pg_temp.id(1) and mechanic_job_id = pg_temp.id(221)),
          'Llegó reanuda el trabajo sin crear una pieza ficticia');

update public.mechanic_job_items set product_name = 'Centrado' where job_id in (pg_temp.id(206),pg_temp.id(219));
select ok(pg_temp.pasos(206)->>0 = 'resend_quote' and pg_temp.pasos(219)->>0 = 'resend_quote'
  and (pg_temp.plan_de(206)#>>'{change,amount}')::numeric = 0
  and (pg_temp.plan_de(219)#>>'{change,amount}')::numeric = 0,
  'el mismo monto con otra línea exige reenviar, tanto si se presentó como si se envió');

select is((select count(*) from public.workshop_board_v1()
            where job_id in (pg_temp.id(206),pg_temp.id(219)) and quote_changed_since_sent
              and not waiting_approval and not quote_not_sent), 2::bigint,
  'los indicadores de la tabla distinguen los dos cambios del mismo monto');
select is((select next_step from public.workshop_board_v1() where job_id = pg_temp.id(219)),
  public.workshop_step_label_internal(pg_temp.pasos(219)->>0),
  'la tabla también pide reenviar tras un cambio sin diferencia de precio');
select is((select a.data#>>'{job,step}' from public.agent_today_work_internal(pg_temp.id(1),pg_temp.id(11),now()) a
            where a.data#>>'{job,id}' = pg_temp.id(219)::text),
  pg_temp.pasos(219)->>0, 'Hoy propone lo mismo que Sigue para esa versión');

insert into recibos values ('si', pg_temp.mover(207,'EN_CURSO','flujo:si','EN_CURSO',
  '{"approval":"phone"}','approve',14000));
select is(pg_temp.faltas(207), '[]'::jsonb, 'aprobar en el taller no mueve el trabajo');
update public.mechanic_job_items set unit_price = 13000, total_price = 13000 where job_id = pg_temp.id(207);
select is(pg_temp.faltas(207), '[]'::jsonb, 'bajar el precio de la línea mantiene la aprobación');
update public.mechanic_job_items set unit_price = 14000, total_price = 14000, product_name = 'Centrado'
 where job_id = pg_temp.id(207);
select ok(pg_temp.faltas(207) = '["change"]'::jsonb
  and (pg_temp.plan_de(207)#>>'{change,amount}')::numeric = 0 and pg_temp.pasos(207) ? 'approve_change',
  'sustituir una línea por otra al mismo precio requiere un nuevo sí');
update public.mechanic_job_items set unit_price = 16000, total_price = 16000 where job_id = pg_temp.id(207);
select ok(pg_temp.pasos(207)->>0 = 'ask_change'
  and (pg_temp.plan_de(207)#>>'{missing,0,amount}')::numeric = 2000,
  'una subida se pregunta sólo por la diferencia con lo aprobado');
insert into recibos values ('omitir',pg_temp.mover(207,'EN_CURSO','flujo:omitir','EN_CURSO',
  '{"change":"skip"}','ask_change'));
select ok(pg_temp.pasos(207)->>0 = 'finish' and pg_temp.faltas(207) = '["change"]'::jsonb
  and not exists (select from public.workshop_customer_notices n where n.tenant_id = pg_temp.id(1)
    and n.job_id = pg_temp.id(207) and n.kind in ('change_notice','change_approval')),
  'seguir sin aprobar deja el cambio pendiente, sin mensaje ni segunda pregunta');
insert into recibos values ('undo-omitir',pg_temp.mover(207,'EN_CURSO','flujo:vuelve-pregunta',null,
  deshace => pg_temp.cambio('omitir')));
select is(pg_temp.pasos(207)->>0, 'ask_change', 'se deshace también una decisión sin cambiar de estado');
insert into recibos values ('sin-extra', pg_temp.mover(207,'FINALIZADO','flujo:sin-extra','EN_CURSO',
  '{"approval":"none"}','finish'));
select ok((select id is null from facturas where n = 207)
  and pg_temp.faltas(207) = '["change","balance"]'::jsonb,
  'el sí anterior no permite facturar líneas nuevas sin autorizar');

insert into recibos values ('aprobado', pg_temp.mover(212,'COMENZAR','flujo:aprobado','DIAGNOSTICO',
  '{"approval":"in_person"}','approve',7000));
select is(pg_temp.pasos(212)->>0, 'start', 'el sí con objeto recibido lleva a Comenzar');
select throws_ok($$select pg_temp.mover(212,'ESPERANDO_APROBACION','flujo:no-retirar','COMENZAR',
  '{"reason":"error","quote":"known"}')$$, 'P0001', 'job_move_approval_changed',
  'pasar a Esperando aprobación exige decidir si se retira el sí vigente');
insert into recibos values ('retirar', pg_temp.mover(212,'ESPERANDO_APROBACION','flujo:retirar','COMENZAR',
  '{"reason":"error","quote":"known","withdraw_approval":true}'));
select ok(pg_temp.plan_de(212)->>'status_code' = 'ESPERANDO_APROBACION'
  and pg_temp.faltas(212) = '["approval"]'::jsonb
  and not exists (select from public.mechanic_job_approvals where job_id = pg_temp.id(212) and undone_at is null),
  'volver a esperar anula el sí sólo cuando la persona lo confirma');

-- 3 y 9. El camino afirmativo va de Sigue en Sigue hasta cerrar.
insert into recibos values ('aceptar', pg_temp.mover(218,'COMENZAR','flujo:aceptar','PENDIENTE',
  '{"approval":"in_person"}','to_workshop',8000));
select is(pg_temp.pasos(218)->>0,'start','con aprobación sigue Empezar');
insert into recibos values ('en-curso',pg_temp.mover(218,'EN_CURSO','flujo:en-curso','COMENZAR',
  paso => 'start'));
select is(pg_temp.pasos(218)->>0,'finish','en curso sigue Terminar');
insert into recibos values ('listo',pg_temp.mover(218,'FINALIZADO','flujo:listo','EN_CURSO',
  paso => 'finish'));
select ok(pg_temp.pasos(218)->>0 = 'deliver' and (select status = 'confirmed' from facturas where n = 218),
          'ahora sigue Entregar y la factura está confirmada');
insert into recibos values ('entregar',pg_temp.mover(218,'ENTREGADO','flujo:entregar','FINALIZADO',
  '{"payment":"collect"}','deliver',8000));
select is(pg_temp.pasos(218), '["collect"]'::jsonb, 'hasta que se registre el pago sigue Cobrar');
select pg_temp.abonar(218,8000,'flujo:pago');
select is(pg_temp.pasos(218),'[]'::jsonb,'el camino afirmativo termina sin repetir un paso');

insert into recibos values ('solo-cobrar', pg_temp.mover(217,'ENTREGADO','flujo:solo-cobrar','EN_CURSO',
  '{"payment":"only"}', total => 18000));
select ok((select r#>>'{request_snapshot,status_id}' = pg_temp.estado('ENTREGADO')::text
                  and r->>'to_status_id' = pg_temp.estado('FINALIZADO')::text
                  and r#>>'{response_snapshot,job,status_id}' = r->>'to_status_id'
             from recibos where clave = 'solo-cobrar')
  and (select estado = 'FINALIZADO' and paid_amount = 0 and status = 'confirmed' from facturas where n = 217),
  'Sólo cobrar conserva el destino pedido en el recibo pero deja Terminado, sin entregar ni pagar');
select pg_temp.abonar(217,3000,'flujo:anticipo');
select throws_ok($$select pg_temp.mover(217,'EN_CURSO','flujo:deshacer-con-pago',null,
  deshace => pg_temp.cambio('solo-cobrar'))$$, 'P0001', 'job_status_undo_expired',
  'Deshacer no pasa por encima de un pago posterior');
insert into recibos values ('cancelar', pg_temp.mover(217,'CANCELADO','flujo:cancelar','FINALIZADO',
  '{"reason":"pedido_cliente","pickup":"taken"}'));
select ok(pg_temp.pasos(217) = '[]'::jsonb and (pg_temp.plan_de(217)->>'balance')::numeric = 0
  and (select paid_amount = 3000 and status = 'confirmed' from facturas where n = 217),
  'cancelar no deja un cobro abierto ni borra el abono');
insert into recibos values ('queda', pg_temp.mover(216,'CANCELADO','flujo:queda','DIAGNOSTICO',
  '{"reason":"no_aprobo","pickup":"stays"}'));
select ok(pg_temp.plan_de(216)->>'status_code' = 'RETIRO_SIN_SERVICIO' and pg_temp.pasos(216)->>0 = 'picked_up',
  'la bici que queda en el taller pasa a Retiro sin servicio');
insert into recibos values ('retiro', pg_temp.mover(216,'CANCELADO','flujo:retiro','RETIRO_SIN_SERVICIO',
  '{"reason":"no_aprobo"}','picked_up'));
select ok(pg_temp.pasos(216) = '[]'::jsonb and (select id is null from facturas where n = 216),
  'el retiro sin servicio cierra sin factura');

-- 6 y 7. Un trabajo con dos bicis se factura al terminar la última.
select throws_ok($$select pg_temp.mover(208,'FINALIZADO','flujo:bici-ajena','EN_CURSO',
  jsonb_build_object('job_bike_id',pg_temp.id(399)))$$,'P0001','job_bike_missing',
  'la bici de otro taller no participa en el cambio');
insert into recibos values ('bici-1',pg_temp.mover(208,'FINALIZADO','flujo:bici-1','EN_CURSO',
  jsonb_build_object('job_bike_id',pg_temp.id(308))));
select ok(pg_temp.plan_de(208)->'bike_statuses' = jsonb_build_object(
           pg_temp.id(308)::text,'FINALIZADO',pg_temp.id(408)::text,'EN_CURSO')
  and (select estado = 'EN_CURSO' and id is null from facturas where n = 208),
  'terminar la primera no entrega ni factura el grupo');
insert into recibos values ('bici-2',pg_temp.mover(208,'FINALIZADO','flujo:bici-2','EN_CURSO',
  jsonb_build_object('job_bike_id',pg_temp.id(408))));
select ok((select estado = 'FINALIZADO' and status = 'confirmed' from facturas where n = 208),
  'la segunda bicicleta determina el cierre del grupo');
select is(pg_temp.oferta(208) - 'expires_in' - 'transition_id', jsonb_build_object(
    'status_id', pg_temp.estado('EN_CURSO'), 'returns', '["invoice_draft"]'::jsonb,
    'bikes', jsonb_build_object(pg_temp.id(408), pg_temp.estado('EN_CURSO'))),
  'con dos bicis dice cuál vuelve, y la factura de un servicio queda en borrador');
insert into recibos values ('undo-bici',pg_temp.mover(208,'EN_CURSO','flujo:undo-bici',null,
  deshace => pg_temp.cambio('bici-2')));
select ok(pg_temp.plan_de(208)->'bike_statuses' = jsonb_build_object(
           pg_temp.id(308)::text,'FINALIZADO',pg_temp.id(408)::text,'EN_CURSO')
  and (select estado = 'EN_CURSO' and status = 'draft' from facturas where n = 208),
  'Deshacer recupera las dos etapas por separado y reabre el documento');

-- 8. Los repuestos conservan la precedencia, la decisión y el origen de espera.
insert into public.company_settings (tenant_id,key,value) values (pg_temp.id(1),'job_parts_wait_mode','on')
on conflict (tenant_id,key) do update set value = excluded.value;
insert into public.supply_needs (id, tenant_id, origin_kind, mechanic_job_id, original_description,
  quantity, unit, identity_state, supply_state, usage_state)
values (pg_temp.id(801), pg_temp.id(1), 'mechanic_job', pg_temp.id(209), 'Pieza A',
        1, 'unit', 'unresolved', 'open', 'pending'),
       (pg_temp.id(802), pg_temp.id(1), 'mechanic_job', pg_temp.id(209), 'Pieza B',
        1, 'unit', 'unresolved', 'open', 'pending');
insert into recibos values ('espera',pg_temp.mover(209,'ESPERANDO_REPUESTOS','flujo:espera',
  'EN_CURSO',paso => 'missing_part'));
select ok(pg_temp.faltas(209) = '["approval","part","part"]'::jsonb
  and pg_temp.plan_de(209)#>>'{missing,1,count}' = '2'
  and pg_temp.plan_de(209)#>>'{steps,0,code}' = 'part_arrived'
  and pg_temp.plan_de(209)#>>'{steps,0,target_code}' = 'EN_CURSO',
  'primero aprobación y luego las dos piezas, con vuelta al trabajo que se pausó');
select throws_ok($$select pg_temp.mover(209,'EN_CURSO','flujo:sin-elegir','ESPERANDO_REPUESTOS',
  paso => 'part_arrived')$$, 'P0001', 'job_part_selection_required',
  'con dos repuestos no se da por llegado uno al azar');
do $$ begin perform public.job_part_decide_v1(pg_temp.id(801),'here'); end $$;
insert into recibos values ('llego',pg_temp.mover(209,'EN_CURSO','flujo:llego','ESPERANDO_REPUESTOS',
  paso => 'part_arrived'));
select is(pg_temp.faltas(209), '["approval"]'::jsonb, 'al llegar la última pieza sólo falta el sí');
select is(pg_temp.oferta(209) -> 'returns', '["part"]'::jsonb, 'deshacer la llegada deja el repuesto pendiente');
insert into public.supply_needs (id, tenant_id, origin_kind, mechanic_job_id, original_description,
  quantity, unit, identity_state, supply_state, usage_state)
values (pg_temp.id(803),pg_temp.id(1),'mechanic_job',pg_temp.id(209),'Pieza C',
        1,'unit','unresolved','open','pending');
insert into recibos values ('pendiente',pg_temp.mover(209,'FINALIZADO','flujo:pendiente','EN_CURSO',
  jsonb_build_object('approval','none','parts', jsonb_build_array(
    jsonb_build_object('id',pg_temp.id(803),'decision','open'))),'finish'));
do $$ begin perform public.job_parts_settle_internal(pg_temp.id(1)); end $$;
select ok(pg_temp.faltas(209) = '["approval","part","balance"]'::jsonb and
  (select usage_state = 'pending' and supply_state = 'open' from public.supply_needs where id = pg_temp.id(803)),
  'terminar con una pieza pendiente no la instala ni la descarta, incluso tras reconciliar el taller');

-- La pieza enlazada figura en la cuenta. Si no se instaló no debe salir del stock.
insert into public.supply_needs (id,tenant_id,origin_kind,mechanic_job_id,original_description,
  product_id,quantity,unit,identity_state,supply_state,usage_state)
values (pg_temp.id(804),pg_temp.id(1),'mechanic_job',pg_temp.id(222),'Cadena',
        pg_temp.id(51),1,'unit','confirmed','open','pending');
select is(pg_temp.plan_de(222)#>'{missing,0,linked}','true'::jsonb,
          'la pieza que falta se reconoce también en las líneas de cobro');
update public.mechanic_job_items set job_bike_id = pg_temp.id(322),
  service_configuration_data = '{"part_change":{"key":"rearRotorSizeMm","value":160}}'
 where tenant_id = pg_temp.id(1) and job_id = pg_temp.id(222) and id = pg_temp.id(722);
insert into recibos values ('sin-instalar',pg_temp.mover(222,'FINALIZADO','flujo:sin-instalar','EN_CURSO',
  jsonb_build_object('parts',jsonb_build_array(jsonb_build_object('id',pg_temp.id(804),'decision','open'))),
  'finish'));
do $$ begin perform public.job_parts_settle_internal(pg_temp.id(1)); end $$;
select ok((select r#>'{response_snapshot,installed_bike_facts,applied}' = '[]'::jsonb
              and r#>'{response_snapshot,installed_bike_facts,problems}' = '[]'::jsonb
              and coalesce(r#>'{response_snapshot,bike_facts_not_applied}','[]') = '[]'::jsonb
            from recibos where clave = 'sin-instalar'),
  'tampoco se intenta instalar en la ficha una pieza dejada pendiente');
select ok((select estado = 'FINALIZADO' and id is null from facturas where n = 222)
  and (select usage_state = 'pending' and supply_state = 'open' from public.supply_needs where id = pg_temp.id(804))
  and (select inventory_qty = 8 and stock_quantity = 8 from public.products where id = pg_temp.id(51)),
  'dejar pendiente una pieza facturable evita facturar y descontar stock por error');

-- 6, 9 y 10. Un importe cero requiere una decisión explícita.
select throws_ok($$select pg_temp.mover(205,'FINALIZADO','flujo:sin-monto','EN_CURSO',paso=>'finish')$$,
  'P0001','job_move_incomplete','Terminar no presume Sin cargo');
select ok((select estado = 'EN_CURSO' and id is null from facturas where n = 205)
  and pg_temp.plan_de(205)->'bike_statuses' = jsonb_build_object(pg_temp.id(305)::text, 'EN_CURSO'),
  'un comando incompleto tampoco adelanta la bicicleta ni crea documentos');
insert into recibos values ('cortesia',pg_temp.mover(205,'FINALIZADO','flujo:cortesia','EN_CURSO',
  '{"amount":"no_charge"}','finish'));
select ok(pg_temp.plan_de(205)->>'no_charge' = 'true' and pg_temp.faltas(205) = '[]'::jsonb
  and (select id is null from facturas where n = 205), 'una cortesía no factura ni deja deuda');
insert into recibos values ('undo-cortesia',pg_temp.mover(205,'EN_CURSO','flujo:undo-cortesia',null,
  deshace => pg_temp.cambio('cortesia')));
select is(pg_temp.faltas(205),'["amount"]'::jsonb,'Deshacer devuelve también la decisión Sin cargo');

-- La decisión se toma en el mismo recuadro. Sin celular, la vía de envío
-- real rehúsa el mensaje antes de encolar nada, incluso en la copia local.
select throws_ok($$select pg_temp.mover(223,'ESPERANDO_APROBACION','flujo:sin-celular',
  'PENDIENTE','{"quote":"send"}','send_quote')$$,'P0001','no_mobile',
  'el rechazo de WhatsApp llega al operador sin simular un envío');
select ok((select status = 'PENDIENTE' and job_move_facts is null from public.mechanic_jobs
           where tenant_id = pg_temp.id(1) and id = pg_temp.id(223))
  and not exists (select from public.mechanic_job_status_transition_events
                  where tenant_id = pg_temp.id(1) and operation_key = 'flujo:sin-celular')
  and not exists (select from public.mechanic_job_quote_versions
                  where tenant_id = pg_temp.id(1) and job_id = pg_temp.id(223))
  and (select status_id is null from public.mechanic_job_bikes
       where tenant_id = pg_temp.id(1) and id = pg_temp.id(323)),
  'el rechazo de una decisión revierte también lo hecho antes de intentar el envío');

insert into recibos values ('no-acepto',pg_temp.mover(223,'RETIRO_SIN_SERVICIO','flujo:no-acepto',
  'PENDIENTE','{"approval":"rejected"}','decline'));
select ok((select status = 'RETIRO_SIN_SERVICIO' and quotation_status = 'rejected' and invoice_id is null
           from public.mechanic_jobs where id = pg_temp.id(223))
  and pg_temp.pasos(223)->>0 = 'picked_up',
  'el rechazo con bicicleta pendiente de retiro no pide aprobación ni factura');

-- Reclamos respaldados por el trabajo original, con decisión en el mismo comando.
insert into recibos values ('original',pg_temp.mover(213,'ENTREGADO','flujo:original','PENDIENTE',
  '{"amount":"no_charge"}'));
do $$
begin
  perform public.register_mechanic_job_warranty_claim(pg_temp.id(214),pg_temp.id(213),'flujo:reclamo-a');
  perform public.register_mechanic_job_warranty_claim(pg_temp.id(215),pg_temp.id(213),'flujo:reclamo-b');
end
$$;
select is(pg_temp.plan_de(214)->>'warranty_eligibility','within_window',
  'el recuadro conoce el plazo que quedó al inscribir');
select throws_ok($$select pg_temp.mover(215,'GARANTA','flujo:motivo','GARANTA',
  '{"warranty":"not_covered","warranty_reason":"  "}','evaluate')$$,
  'P0001','job_warranty_reason_required','un rechazo no admite un motivo en blanco');
select throws_ok($$select public.job_move_check_internal_v1(
  pg_temp.plan_de(214) || '{"warranty_eligibility":"outside_window"}',
  'GARANTA','GARANTA','evaluate','{"warranty":"covered"}')$$,
  'P0001','job_warranty_reason_required','cubrir fuera de plazo requiere motivo incluso al evaluar sin mover');
select throws_ok($$select public.job_move_check_internal_v1(
  pg_temp.plan_de(214) || '{"warranty_eligibility":"unknown"}',
  'COMENZAR','COMENZAR',null,'{"warranty":"covered","reason":"error"}')$$,
  'P0001','job_warranty_reason_required','el motivo de un salto no justifica cubrir una garantía sin fecha');
insert into public.products (id, tenant_id, name, sku, price, cost, product_type, is_service, track_stock)
values (pg_temp.id(52), pg_temp.id(1), 'Centrado', 'FLUJO-CEN', 8000, 0, 'service', true, false);
create function pg_temp.lineas(n int) returns jsonb language sql stable as $$
  select jsonb_agg(to_jsonb(l) - 'updated_at' order by l.id)
  from public.mechanic_job_items l where l.job_id=pg_temp.id(n) and l.tenant_id=pg_temp.id(1)
$$;
update public.mechanic_job_items set product_id=pg_temp.id(52),service_product_id=pg_temp.id(52),
  notes='Centrado',job_bike_id=pg_temp.id(314) where job_id=pg_temp.id(214);
create temp table garantia_antes as select pg_temp.lineas(214) as items;
insert into recibos values ('cubierta',pg_temp.mover(214,'COMENZAR','flujo:cubierta','GARANTA',
  '{"warranty":"covered"}'));
select is(pg_temp.oferta(214) -> 'returns', '["warranty"]'::jsonb, 'deshacer la decisión de garantía quita la evaluación');
select ok(pg_temp.plan_de(214)#>>'{documents,warranty_source_job_id}' = pg_temp.id(213)::text
  and pg_temp.plan_de(214)->>'warranty' = 'covered' and pg_temp.faltas(214) = '[]'::jsonb
  and (select id is not null and total = 0 from facturas where n = 214),
  'una garantía cubierta conserva el origen y su respaldo de monto cero');
insert into recibos values ('rechazo',pg_temp.mover(215,'COMENZAR','flujo:rechazo','GARANTA',
  '{"warranty":"not_covered","warranty_reason":"Daño posterior","approval":"none"}'));
select ok(pg_temp.plan_de(215)->>'warranty' = 'not_covered' and pg_temp.faltas(215) ? 'approval'
  and pg_temp.plan_de(215)->>'no_charge' = 'false',
  'la parte sin cobertura requiere su propia aprobación');
select is((select reason from public.mechanic_job_warranty_claim_events
            where tenant_id = pg_temp.id(1) and warranty_job_id = pg_temp.id(215)
              and event_type = 'decision'), 'Daño posterior', 'el motivo se conserva en la decisión real');

insert into recibos values ('undo-cubierta',pg_temp.mover(214,'GARANTA','flujo:undo-cubierta',null,
  deshace=>pg_temp.cambio('cubierta')));
select ok((select workflow_kind='warranty' and warranty_outcome='pending' and status_id=pg_temp.estado('GARANTA')
    from public.mechanic_jobs where id=pg_temp.id(214)), 'Deshacer la cobertura vuelve a dejar la garantía pendiente');
select is(pg_temp.lineas(214),(select items from garantia_antes),
  'la garantía cubierta devuelve la línea original al deshacer la decisión');
insert into recibos values ('undo-rechazo',pg_temp.mover(215,'GARANTA','flujo:undo-rechazo',null,
  deshace=>pg_temp.cambio('rechazo')));
select ok((select workflow_kind='warranty' and warranty_outcome='pending' and status_id=pg_temp.estado('GARANTA')
    from public.mechanic_jobs where id=pg_temp.id(215)), 'Deshacer el rechazo recupera la garantía sin evaluar');

-- Cotizaciones sin objeto. El folio no cambia al recibir y la venta no inventa una bici.
select throws_ok($$select pg_temp.mover(210,'COMENZAR','flujo:sin-recibir','PRESUPUESTO',
  '{"approval":"none"}')$$,'P0001','job_move_intake_required',
  'sin recepción no se pone a trabajar una bici inexistente');
insert into recibos values ('cotizar',pg_temp.mover(210,'PRESUPUESTO','flujo:cotizar','PRESUPUESTO',
  '{"approval":"phone"}','approve',5000));
select is(pg_temp.pasos(210), '["receive"]'::jsonb,
  'la oferta aprobada sin objeto y sólo con servicios no propone una venta de productos');
-- La recepción convierte una oferta en servicio sin pasar por factura.
-- La aprobación que ya existía antes de recibir no es parte de la inversa.
create temp table oferta_antes as select intake_kind,bike_id,arrival_date,subject_notes,
  (select jsonb_agg(to_jsonb(l)-'updated_at' order by l.id) from public.mechanic_job_items l
    where l.job_id=j.id) items from public.mechanic_jobs j where id=pg_temp.id(210);
insert into recibos values ('recibir',pg_temp.mover(210,'PRESUPUESTO','flujo:recibir','PRESUPUESTO',
  jsonb_build_object('intake',jsonb_build_object('kind','bike','bike_id',pg_temp.id(42))),'receive'));
select is(pg_temp.oferta(210) -> 'returns', '["intake"]'::jsonb, 'deshacer la recepción la quita, sin tocar el sí anterior');
select ok((select status = 'COMENZAR' and bike_id = pg_temp.id(42) and job_number = 'FL-210'
                    and intake_kind = 'bike' and invoice_id is null
             from public.mechanic_jobs where id = pg_temp.id(210))
  and pg_temp.pasos(210)->>0 = 'start'
  and (select count(*) = 1 from public.mechanic_job_approvals where job_id = pg_temp.id(210) and undone_at is null),
  'recibir deja la bici en la cola y mantiene el folio y la aprobación');
insert into recibos values ('oferta',pg_temp.mover(224,'PRESUPUESTO','flujo:oferta','PRESUPUESTO',
  '{"approval":"in_person"}','approve',12000));
select is(pg_temp.pasos(224),'["receive","to_sale"]'::jsonb,
  'si sólo se cotizan productos se puede pasar a venta');
insert into recibos values ('venta',pg_temp.mover(224,'PRESUPUESTO','flujo:venta','PRESUPUESTO',
  '{"intake":{"kind":"sale"}}','to_sale'));
select ok((select workflow_kind = 'sale' and intake_kind = 'none' and bike_id is null and invoice_id is not null
             from public.mechanic_jobs where id = pg_temp.id(224))
  and pg_temp.pasos(224) = '["collect"]'::jsonb and pg_temp.faltas(224) = '["balance"]'::jsonb,
  'una venta no pide una entrega de taller, sólo cobrar');

-- La aprobación fuera de v3 usa la misma foto de líneas que el botón y el portal.
-- Un servicio antiguo puede traer el id del catálogo en ambos campos. La factura
-- lo concentra en uno y al sincronizar devuelve también la nota a description.
insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, job_type,
  quotation_status, quotation_valid_until, status, status_id, priority, client_request, created_by)
values (pg_temp.id(235), pg_temp.id(1), pg_temp.id(32), pg_temp.id(42), 'FL-235', 'quotation',
  'pending', now() + interval '10 days', 'EN_CURSO', pg_temp.estado('EN_CURSO'), 'NORMAL', 'Rueda', pg_temp.id(11));
insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id, order_index)
values (pg_temp.id(335), pg_temp.id(1), pg_temp.id(235), pg_temp.id(42), 0);
insert into public.mechanic_job_items (id, tenant_id, job_id, job_bike_id, product_id, service_product_id,
  product_name, item_type, quantity, unit_price, total_price, notes, description, location_key)
values (pg_temp.id(735), pg_temp.id(1), pg_temp.id(235), pg_temp.id(335), pg_temp.id(52), pg_temp.id(52),
  'Centrado', 'service', 1, 8000, 8000, 'Trasera', null, 'none');
insert into recibos values ('si-externo', public.register_mechanic_job_approval_v1(
  pg_temp.id(235), 'whatsapp_text', null, 'flujo:si-externo'));
select ok((select snapshot#>>'{items,0,product_id}' = pg_temp.id(52)::text
    and snapshot#>>'{items,0,description}' is null and snapshot#>>'{items,0,notes}' = 'Trasera'
    and not ((snapshot#>'{items,0}') ? 'job_bike_id')
  from public.mechanic_job_approvals where job_id = pg_temp.id(235) and undone_at is null),
  'la foto común de aprobación conserva la nota, sin copiar la atribución a la bici');
insert into recibos values ('conversion', public.convert_mechanic_job_to_billable(
  pg_temp.id(235),'service','Trabajo aprobado',true,null,null,pg_temp.id(935)));
select public.sync_invoice_items_to_job((select invoice_id from public.mechanic_jobs where id = pg_temp.id(235)));
select ok((select j.workflow_kind = 'service' and j.invoice_id is not null
    and i.product_id is null and i.service_product_id = pg_temp.id(52)
    and i.description = 'Trasera' and i.job_bike_id = pg_temp.id(335)
  from public.mechanic_job_items i join public.mechanic_jobs j on j.id = i.job_id
  where j.id = pg_temp.id(235) and i.id = pg_temp.id(735)),
  'la conversión con factura normaliza el servicio y la nota y conserva la bici recibida');
select ok(pg_temp.plan_de(235)->>'change' is null and pg_temp.plan_de(235)->>'needs_approval' = 'false'
  and not (pg_temp.faltas(235) ? 'change'),
  'la misma línea tras la conversión no pide volver a aprobar');
select ok(not public.job_move_changed_internal_v1(
    '[{"id":"a","product_id":null,"service_product_id":"s","description":"Nota"}]',
    '[{"id":"a","product_id":"s","service_product_id":null,"description":null}]', false)
  and public.job_move_changed_internal_v1(
    '[{"id":"a","service_product_id":"otro","product_name":"Centrado","unit_price":8000}]',
    '[{"id":"a","product_id":"s","product_name":"Centrado","unit_price":8000}]', true),
  'mover el id de columna no cambia la versión, sustituir el servicio al mismo precio sí');
-- La línea que nace en la factura no lleva id (20261231550000).
select is((select jsonb_agg(public.job_move_changed_internal_v1(c.now, c.paid, true) order by c.n) from (values
    (1, '[{"id":"a","product_id":"p","product_name":"Pastilla","quantity":1,"unit_price":8000,"job_bike_id":"b"}]'::jsonb,
        '[{"product_id":"p","product_name":"Pastilla","quantity":1,"unit_price":8000,"job_bike_id":"b"}]'::jsonb),
    (2, '[{"id":"a","product_id":"p","product_name":"Pastilla","quantity":1,"unit_price":9000}]', '[{"product_id":"p","product_name":"Pastilla","quantity":1,"unit_price":8000}]'),
    (3, '[{"id":"a","product_id":"q","product_name":"Otra","quantity":1,"unit_price":8000}]', '[{"product_id":"p","product_name":"Pastilla","quantity":1,"unit_price":8000}]'),
    (4, '[{"id":"a","product_id":"p","product_name":"Pastilla","quantity":1,"unit_price":8000},{"id":"c","product_id":"p","product_name":"Pastilla","quantity":1,"unit_price":8000}]',
        '[{"product_id":"p","product_name":"Pastilla","quantity":1,"unit_price":8000}]'),
    (5, '[{"id":"a","product_id":"p","product_name":"Pastilla","quantity":1,"unit_price":8000,"job_bike_id":"b"}]', '[{"product_id":"p","product_name":"Pastilla","quantity":1,"unit_price":8000,"job_bike_id":"z"}]')
  ) c(n, now, paid)), '[false, true, true, true, true]'::jsonb,
  'lo agregado desde la factura está pagado; más caro, otra pieza, dos por una o en otra bici, no');
select ok((select i.job_bike_id is not null
    and j.job_move_facts#>>'{approval_snapshot,0,job_bike_id}' = i.job_bike_id::text
  from public.mechanic_job_items i join public.mechanic_jobs j on j.id = i.job_id
  where j.id = pg_temp.id(210)) and pg_temp.plan_de(210)->>'change' is null
  and public.job_move_changed_internal_v1(
    '[{"id":"a","job_bike_id":"otra"}]', '[{"id":"a","job_bike_id":"bici"}]', true)
  and public.job_move_changed_internal_v1(
    '[{"id":"a","job_bike_id":"otra"}]', '[{"id":"a","job_bike_id":null}]', true),
  'la primera recepción ajusta la atribución, mover una línea ya asignada o general sí cuenta');

set local role authenticated;
select ok((select state = 'approved' and approved_product_id = pg_temp.id(52)
             from public.mechanic_job_line_approvals_v1(pg_temp.id(235))
            where item_id = pg_temp.id(735)), 'la línea de la ficha conserva el mismo sí al convertirse');
reset role;

-- Una tarea agregada desde otra pantalla no forma parte de la huella
-- del trabajo. No debe borrarse en cascada al deshacer la recepción.
create function pg_temp.probar_tarea() returns boolean language plpgsql as $$
begin
  insert into public.mechanic_job_tasks(tenant_id,job_id,job_bike_id,task_name,is_standalone)
    select tenant_id,job_id,id,'Revisar rueda',true from public.mechanic_job_bikes where job_id=pg_temp.id(210);
  perform pg_temp.mover(210,'PRESUPUESTO','flujo:con-tarea',null,deshace=>pg_temp.cambio('recibir'));
  raise exception 'Se retiró una bici con tarea';
exception when sqlstate 'P0001' then
  return sqlerrm='job_status_undo_expired';
end $$;
select ok(pg_temp.probar_tarea(), 'un vínculo usado por otra tarea impide Deshacer');
-- Las nuevas pantallas pueden guardar una referencia de dos columnas.
-- Probarlo sin exigir que la próxima migración del taller ya esté instalada.
create table public.job_move_test_revision (
  tenant_id uuid not null, vinculo uuid primary key,
  foreign key (tenant_id,vinculo) references public.mechanic_job_bikes(tenant_id,id) on delete cascade
);
create function pg_temp.probar_revision() returns boolean language plpgsql as $$
begin
  insert into public.job_move_test_revision
    select tenant_id,id from public.mechanic_job_bikes where job_id=pg_temp.id(210);
  perform pg_temp.mover(210,'PRESUPUESTO','flujo:con-revision',null,deshace=>pg_temp.cambio('recibir'));
  raise exception 'Se retiró una bici con revisión';
exception when sqlstate 'P0001' then
  return sqlerrm='job_status_undo_expired';
end $$;
select ok(pg_temp.probar_revision(), 'Deshacer conserva también las referencias compuestas de una pantalla nueva');

insert into recibos select 'volver-bici',pg_temp.mover(210,'PRESUPUESTO','flujo:volver-bici',null,
  deshace=>pg_temp.cambio('recibir')) where pg_temp.cambio('recibir') is not null;
select ok((select j.workflow_kind='quotation' and j.quotation_status='approved'
    and j.intake_kind=a.intake_kind and j.bike_id is not distinct from a.bike_id
    and j.arrival_date is not distinct from a.arrival_date
    and a.items=(select jsonb_agg(to_jsonb(l)-'updated_at' order by l.id)
      from public.mechanic_job_items l where l.job_id=j.id)
    from public.mechanic_jobs j cross join oferta_antes a where j.id=pg_temp.id(210))
  and not exists (select from public.mechanic_job_bikes where job_id=pg_temp.id(210))
  and pg_temp.pasos(210)='["receive"]'::jsonb,
  'Deshacer Recibir retira sólo el vínculo nuevo y conserva las líneas y el sí anterior');

insert into recibos select 'componente',pg_temp.mover(210,'PRESUPUESTO','flujo:recibir-componente','PRESUPUESTO',
  '{"intake":{"kind":"component","description":"Rueda delantera"}}','receive')
  where pg_temp.cambio('recibir') is not null;
insert into recibos select 'volver-componente',pg_temp.mover(210,'PRESUPUESTO','flujo:volver-componente',null,
  deshace=>pg_temp.cambio('componente')) where pg_temp.cambio('componente') is not null;
select ok(pg_temp.cambio('componente') is not null and exists (
  select from public.mechanic_jobs j cross join oferta_antes a where j.id=pg_temp.id(210)
   and j.workflow_kind='quotation' and j.quotation_status='approved' and j.intake_kind=a.intake_kind
   and j.arrival_date is not distinct from a.arrival_date and j.subject_notes is not distinct from a.subject_notes),
   'recibir y deshacer un componente también devuelve el presupuesto sin ingreso');

-- También se puede aprobar la oferta en v3 y recibirla desde la ficha antigua.
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, job_type, quotation_status,
  quotation_valid_until, status, status_id, priority, client_request, created_by)
values (pg_temp.id(236), pg_temp.id(1), pg_temp.id(32), 'FL-236', 'quotation', 'pending',
  now() + interval '10 days', 'PRESUPUESTO', pg_temp.estado('PRESUPUESTO'), 'NORMAL', 'Rueda', pg_temp.id(11));
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key)
values (pg_temp.id(736), pg_temp.id(1), pg_temp.id(236), 'Ajuste', 'service', 1, 5000, 5000, 'none');
insert into recibos values ('aprobar-oferta-directa',pg_temp.mover(236,'PRESUPUESTO',
  'flujo:aprobar-oferta-directa','PRESUPUESTO','{"approval":"phone"}','approve',5000));
insert into recibos values ('recibir-directo',public.convert_mechanic_job_to_billable(
  pg_temp.id(236),'service','Primera recepción',false,pg_temp.id(42),null,pg_temp.id(936)));
select ok((select i.job_bike_id is not null and j.intake_kind = 'bike'
    and not ((j.job_move_facts#>'{approval_snapshot,0}') ? 'job_bike_id')
  from public.mechanic_job_items i join public.mechanic_jobs j on j.id = i.job_id
  where j.id = pg_temp.id(236)) and pg_temp.plan_de(236)->>'change' is null
  and pg_temp.plan_de(236)->>'needs_approval' = 'false',
  'aprobar en v3 y recibir la primera bici desde la ficha tampoco inventa un cambio');

-- 6. Recorrer el menú de un servicio, con esperas, retornos, cierre y reapertura.
-- GARANTA se ejercitó en sus reclamos y Desglosar no aparece en el menú.
create temp table recorrido on commit drop as
select v.* from (values
  (1,  'PENDIENTE',             'DIAGNOSTICO',         '{}'::jsonb),
  (2,  'DIAGNOSTICO',           'CONTACTAR',           '{}'),
  (3,  'CONTACTAR',             'DIAGNOSTICO',         '{}'),
  (4,  'DIAGNOSTICO',           'PRESUPUESTO',         '{}'),
  (5,  'PRESUPUESTO',           'ESPERANDO_APROBACION','{}'),
  (6,  'ESPERANDO_APROBACION',  'COMENZAR',            '{}'),
  (7,  'COMENZAR',              'EN_CURSO',            '{}'),
  (8,  'EN_CURSO',              'EN_PAUSA',            '{}'),
  (9,  'EN_PAUSA',              'ESPERANDO_REPUESTOS', '{}'),
  (10, 'ESPERANDO_REPUESTOS',   'EN_CURSO',            '{}'),
  (11, 'EN_CURSO',              'PROBADO',             '{}'),
  (12, 'PROBADO',               'FINALIZADO',          '{"amount":"no_charge"}'),
  (13, 'FINALIZADO',            'ENTREGADO',           '{}'),
  (14, 'ENTREGADO',             'EN_CURSO',            '{"reason":"error"}'),
  (15, 'EN_CURSO',              'RETIRO_SIN_SERVICIO', '{}'),
  (16, 'RETIRO_SIN_SERVICIO',   'CANCELADO',           '{"reason":"pedido_cliente"}'),
  (17, 'CANCELADO',             'PENDIENTE',           '{"reason":"error"}')
) v(i, desde, hasta, respuestas);
do $$
declare
  x record;
begin
  for x in select * from recorrido order by i loop
    insert into recibos values ('menu-'||x.i,pg_temp.mover(211,x.hasta,'flujo:menu-'||x.i,x.desde,x.respuestas));
  end loop;
end
$$;
select is((select array_agg(i order by i) from recorrido x
  left join recibos r on r.clave = 'menu-'||x.i
  where r.r#>>'{response_snapshot,job,status_id}' is distinct from pg_temp.estado(x.hasta)::text),
  null::integer[], 'el menú responde con cada estado real hasta reabrir');
select is((select r#>>'{next_steps,jobs,0,steps,0,target_code}' from recibos where clave = 'menu-9'),
          'EN_CURSO', 'pasar de una espera a otra no pierde el origen');
select is(pg_temp.plan_de(211)->>'status_code','PENDIENTE', 'volver a abrir conserva el trabajo');

-- Cierres antiguos, sin una decisión de «Sin cargo» anotada por v3.
select ok(pg_temp.faltas(225) = '[]'::jsonb and pg_temp.pasos(225) = '[]'::jsonb
          and (pg_temp.plan_de(225)->>'balance')::numeric = 0
          and (pg_temp.plan_de(225)->>'no_charge')::boolean is false,
          'una entrega en cero no inventa ni una falta ni una decisión de no cobrar');
select ok(pg_temp.faltas(220) = '[]'::jsonb and pg_temp.pasos(220) = '[]'::jsonb,
          'cancelar tampoco deja pendiente armar el presupuesto');
select ok(not exists (select from public.workshop_board_v1()
                        where job_id in (pg_temp.id(225),pg_temp.id(220)) and needs_quote),
          'el asistente no cuenta trabajos cerrados sin saldo entre los presupuestos pendientes');

-- Una cotización entregada antes del cobro conserva la decisión y la línea
-- original, incluso si la factura normaliza el servicio y copia la nota.
select public.job_accounting_gates_set_mode_v1('off');
insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, job_type,
  quotation_status, quotation_valid_until, warranty_outcome, status, status_id, priority, client_request, created_by)
values (pg_temp.id(237), pg_temp.id(1), pg_temp.id(32), pg_temp.id(42), 'FL-237', 'quotation',
  'pending', now() + interval '10 days', 'pending','ENTREGADO', pg_temp.estado('ENTREGADO'), 'NORMAL', 'Rueda', pg_temp.id(11));
insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id, order_index)
values (pg_temp.id(337), pg_temp.id(1), pg_temp.id(237), pg_temp.id(42), 0);
insert into public.mechanic_job_items (id, tenant_id, job_id, job_bike_id, product_id, service_product_id,
  product_name, item_type, quantity, unit_price, total_price, notes, description, location_key)
values (pg_temp.id(737), pg_temp.id(1), pg_temp.id(237), pg_temp.id(337), pg_temp.id(52), pg_temp.id(52),
  'Centrado', 'service', 1, 8000, 8000, 'Trasera', null, 'none');
insert into recibos values ('autorizado',public.register_mechanic_job_approval_v1(
  pg_temp.id(237), 'in_person', null, 'flujo:autorizado'));
select public.job_accounting_gates_set_mode_v1('on');
create temp table original as
select j.id, pg_temp.lineas(237) lineas, j.approved_at, j.quotation_valid_until
from public.mechanic_jobs j where j.id=pg_temp.id(237);
select ok((select workflow_kind='quotation' and quotation_status='approved' and invoice_id is null
  and warranty_outcome='pending' from public.mechanic_jobs where id=pg_temp.id(237))
  and pg_temp.pasos(237)='["collect"]'::jsonb, 'presupuesto entregado y aprobado, sin cobrar');
grant select,insert on recibos to authenticated;
set local role authenticated;
insert into recibos values ('abrir-cobro',pg_temp.mover(237,'ENTREGADO','flujo:abrir-cobro','ENTREGADO',
  '{"payment":"collect"}','collect',8000));
reset role;
create temp table documento as select invoice_id from public.mechanic_jobs where id=pg_temp.id(237);
select ok((select workflow_kind='service' and invoice_id is not null
  from public.mechanic_jobs where id=pg_temp.id(237)) and pg_temp.cambio('abrir-cobro') is not null
  and pg_temp.lineas(237) is distinct from (select lineas from original),
  'abrir el cobro convierte el trabajo y normaliza la línea');
set local role authenticated;
insert into recibos values ('volver-cobro',pg_temp.mover(237,'ENTREGADO','flujo:volver-cobro',null,
  deshace=>pg_temp.cambio('abrir-cobro')));
reset role;
select ok((select workflow_kind='quotation' and quotation_status='approved' and warranty_outcome='pending'
  and j.approved_at is not distinct from a.approved_at and j.quotation_valid_until=a.quotation_valid_until
  and invoice_id is null and not is_paid and status_id=pg_temp.estado('ENTREGADO')
  from public.mechanic_jobs j join original a using(id)),
  'Deshacer Cobrar recupera el presupuesto aprobado y su garantía pendiente');
select is(pg_temp.lineas(237),(select lineas from original),
  'Deshacer Cobrar devuelve ambos identificadores, la bici, la nota y el resto de la línea');
select ok((select status='cancelled' and coalesce(paid_amount,0)=0 from public.sales_invoices
    where id=(select invoice_id from documento)) and not exists (
    select from public.journal_entries where source_document_id=(select invoice_id from documento)
      and lower(status)='posted') and pg_temp.pasos(237)='["collect"]'::jsonb,
  'no queda deuda ni borrador huérfano y se puede volver a cobrar');
insert into recibos values ('repetir-cobro',pg_temp.mover(237,'ENTREGADO','flujo:repetir-cobro','ENTREGADO',
  '{"payment":"collect"}','collect',8000));
select ok((select j.workflow_kind='service' and i.status='confirmed' and i.id<>d.invoice_id
    from public.mechanic_jobs j join public.sales_invoices i on i.id=j.invoice_id
    cross join documento d where j.id=pg_temp.id(237)),
  'volver a cobrar conserva el sí y emite una única factura vigente');

-- El regreso de la factura rellena el SKU incluso para un servicio
-- que no era presupuesto. Tampoco debe dejar ese cambio en la línea.
insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, job_type,
  status, status_id, priority, client_request, created_by)
values (pg_temp.id(238), pg_temp.id(1), pg_temp.id(32), pg_temp.id(42), 'FL-238', 'service',
  'EN_CURSO', pg_temp.estado('EN_CURSO'), 'NORMAL', 'Cadena', pg_temp.id(11));
insert into public.mechanic_job_items (id, tenant_id, job_id, product_id, product_name, item_type,
  quantity, unit_price, total_price, location_key)
values (pg_temp.id(738),pg_temp.id(1),pg_temp.id(238),pg_temp.id(51),'Cadena','product',1,6000,6000,'none');
create temp table antes_servicio as select pg_temp.lineas(238) items;
insert into recibos values ('cerrar-servicio',pg_temp.mover(238,'FINALIZADO','flujo:cerrar-servicio','EN_CURSO',
  '{}','finish'));
insert into recibos values ('volver-servicio',pg_temp.mover(238,'EN_CURSO','flujo:volver-servicio',null,
  deshace=>pg_temp.cambio('cerrar-servicio')));
select is(pg_temp.lineas(238),(select items from antes_servicio),'Deshacer no rellena el SKU desde la factura');

-- Un trabajo que se cierra sale de la bandeja, pero mientras se pueda deshacer
-- la lectura abierta lo sigue trayendo.
insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, job_type,
  status, status_id, priority, client_request, created_by)
values (pg_temp.id(239), pg_temp.id(1), pg_temp.id(32), pg_temp.id(42), 'FL-239', 'service',
  'EN_CURSO', pg_temp.estado('EN_CURSO'), 'NORMAL', 'Ajuste', pg_temp.id(11));
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, item_type, quantity, unit_price, total_price, location_key)
values (pg_temp.id(739), pg_temp.id(1), pg_temp.id(239), 'Ajuste', 'service', 1, 6000, 6000, 'none');
create function pg_temp.en_bandeja(n int) returns boolean language sql stable as $$
  select exists (select from jsonb_array_elements(public.mechanic_job_next_steps_v1() -> 'jobs') j
                  where j ->> 'job_id' = pg_temp.id(n)::text)
$$;
insert into recibos values ('terminar-239', pg_temp.mover(239,'FINALIZADO','flujo:terminar-239','EN_CURSO','{}','finish'));
insert into recibos values ('cancelar-239', pg_temp.mover(239,'CANCELADO','flujo:cancelar-239','FINALIZADO','{"reason":"error","pickup":"taken"}'));
select is(pg_temp.oferta(239) -> 'returns', '["invoice_back"]'::jsonb, 'deshacer una cancelación repone la factura');
select ok(pg_temp.en_bandeja(239), 'recién cerrado sigue en la lectura abierta');
select is((select count(*) from public.job_move_undo_offers_internal_v1(pg_temp.id(2), null)), 0::bigint,
  'el otro taller no ve nada que deshacer');
update public.mechanic_jobs set client_request = 'Otra cosa' where id = pg_temp.id(239);
select is(pg_temp.oferta(239), null, 'una edición de otro equipo lo retira del menú');
select throws_ok($$select pg_temp.mover(239,'FINALIZADO','flujo:undo-239',null,deshace => pg_temp.cambio('cancelar-239'))$$,
  'P0001','job_status_undo_expired', 'y el comando tampoco lo acepta');
select ok(not pg_temp.en_bandeja(239), 'y el trabajo cerrado deja la lectura abierta');
set local role authenticated;
select throws_ok($$select * from public.job_move_undo_offers_internal_v1(pg_temp.id(1), null)$$, '42501', null,
  'la función interna no se llama desde la app');
reset role;
select is((select case when is_called then last_value else 0 end from desacuerdos), 0::bigint,
  'en toda esta prueba, lo que se ofrece deshacer es justo lo que se acepta');

-- La regla también se aplica fuera de la ficha. Al apagarla se recupera la
-- lectura anterior, incluso cuando ya se guardaron decisiones de v3.
select is((select plan from public.mechanic_job_step_plans_internal(pg_temp.id(1),array[pg_temp.id(209)])),
          pg_temp.plan_de(209), 'el lector compartido de la tabla y la ficha entrega los mismos pendientes');
set local role authenticated;
select throws_ok($$update public.mechanic_jobs set job_move_facts = '{"no_charge":true}'
  where id = pg_temp.id(204)$$,'42501','job_move_facts_read_only',
  'el cliente de la app no puede inventar Sin cargo editando directamente el trabajo');
reset role;
update public.company_settings set value = 'off' where tenant_id = pg_temp.id(1) and key = 'job_move_mode';
select is(public.mechanic_job_next_steps_v1()::text,
          public.mechanic_job_next_steps_legacy_internal_v1(null)::text,
          'después de usar v3, apagarla devuelve exactamente la lectura de antes');
select is(public.mechanic_job_next_steps_v1(array[pg_temp.id(204), pg_temp.id(209)])::text,
          public.mechanic_job_next_steps_legacy_internal_v1(array[pg_temp.id(204), pg_temp.id(209)])::text,
          'también por id, con una entrega pendiente y con un repuesto pendiente');
select * from finish();
rollback;
