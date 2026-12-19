-- 20261219064000. La misma tabla por cinco caminos, con tamaños de página
-- distintos. La persona de contabilidad no adquiere permisos por la RPC.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(n integer) returns uuid language sql immutable as $$
  select ('e6400000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
select pg_temp.id(n), 'Taller ' || n, 'taller-' || n || '@example.invalid', 'America/Santiago', true
from generate_series(1,2) as n;
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'equipo-tabla-' || n || '@example.invalid',
       '', now(), '{}', '{}', now(), now()
  from generate_series(3,5) as n;
delete from public.user_profiles where user_id in (pg_temp.id(3), pg_temp.id(4), pg_temp.id(5));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(3), pg_temp.id(1), 'admin', '{}', true),
  (pg_temp.id(4), pg_temp.id(1), 'mechanic', '{}', true),
  (pg_temp.id(5), pg_temp.id(2), 'mechanic', '{}', true);
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active)
values (pg_temp.id(6), pg_temp.id(1), 'tabla-telefono', 'Taller', true);
insert into public.job_statuses (tenant_id, name, code, phase, sort_order, is_system, is_active)
select pg_temp.id(1), v.code, v.code, v.phase, v.n, false, true
  from (values ('COMENZAR', 'in_progress', 9), ('ESPERANDO_APROBACION', 'in_progress', 10),
               ('RETIRO_SIN_SERVICIO', 'complete', 11)) v(code, phase, n)
on conflict (tenant_id, code) do nothing;

-- Distintos hechos de entrada. La primera bicicleta debe aparecer tanto al
-- preguntar qué falta diagnosticar como al preguntar qué falta presupuestar.
set local session_replication_role = replica;
insert into public.customers (id, tenant_id, name, phone, is_active)
select pg_temp.id(100+n), pg_temp.id(1), 'Persona ' || n, '+56 9 0000 000' || n, true
  from generate_series(1,7) n;
insert into public.bikes (id, tenant_id, customer_id, brand, model)
select pg_temp.id(200+n), pg_temp.id(1), pg_temp.id(100+n), 'Marca', 'Modelo ' || n
  from generate_series(1,7) n;
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, workflow_kind,
  intake_kind, quotation_status, quotation_valid_until, status, status_id, client_request, total_cost,
  status_updated_at, arrival_date)
select pg_temp.id(300+n), pg_temp.id(1), 'PG-TABLA-' || n, pg_temp.id(100+n), pg_temp.id(200+n),
       'quotation', 'quotation', 'bike', c.quote, now() + interval '2 days', c.status,
       (select id from public.job_statuses where tenant_id = pg_temp.id(1) and upper(code) = c.status limit 1),
       case when n = 7 then '[test] revisión' else 'Revisión' end, total, now(), now()
  from (values (1, 'PENDIENTE', 0, 'pending'), (2, 'DIAGNOSTICO', 0, 'pending'),
               (3, 'DIAGNOSTICO', 17, 'pending'), (4, 'DIAGNOSTICO', 17, 'pending'),
               (5, 'PENDIENTE', 11, 'approved'), (6, 'PENDIENTE', 11, 'pending'),
               (7, 'PENDIENTE', 0, 'pending')) c(n, status, total, quote);
insert into public.conversations (id, tenant_id, type, channel, counterparty_type)
values (pg_temp.id(7), pg_temp.id(1), 'support', 'whatsapp', 'customer');
insert into public.messages (id, tenant_id, conversation_id, content, metadata)
values (pg_temp.id(8), pg_temp.id(1), pg_temp.id(7), 'Presupuesto', '{"amount":11}');
insert into public.workshop_customer_notices (id, tenant_id, job_id, customer_id, kind, channel,
  source_id, source_at, state, available_at, expires_at, sent_at, message_id)
select pg_temp.id(400+n), pg_temp.id(1), pg_temp.id(300+n), pg_temp.id(100+n), 'quote_ready', 'whatsapp',
       pg_temp.id(400+n), sent, 'sent', sent, sent + interval '1 day', sent, pg_temp.id(8)
  from (values (4, now()), (5, now() - interval '6 days'), (6, now() - interval '6 days')) v(n, sent);
set local session_replication_role = origin;

select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(3))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(3)::text, true);
set local role authenticated;

create temp table answers as
select tool, result, result->'workshopBoard' as board from (values
  ('franja', public.assistant_get_business_snapshot_v3('tomorrow')),
  ('libros', public.assistant_business_result_v2(2)),
  ('búsqueda', public.assistant_query_workshop_jobs_v5(null, 'any', 'active', 'any', 1)),
  ('sin coincidencias', public.assistant_query_workshop_jobs_v5('inexistente', 'any', 'any', 'any', 1)),
  ('ficha', public.assistant_get_workshop_job_context_v2(pg_temp.id(302))),
  ('agenda', public.assistant_list_today_v2(1))
) a(tool,result);

select is((result#>>'{items,0,activeCount}')::int, 6, 'la franja omite el trabajo de prueba')
  from answers where tool = 'franja';
select is(result->>'status', 'verifiedEmpty', 'el estado sigue describiendo el filtro original')
  from answers where tool = 'sin coincidencias';
select ok((result->>'resultCount')::int <= 1, 'se respeta la página de ' || tool)
  from answers where tool in ('agenda','búsqueda');
select is(result#>'{items,0,quotesAwaiting}', '1'::jsonb, 'los libros cuentan sólo el envío vigente')
  from answers where tool = 'libros';
select is(result#>'{items,0,quotesAwaitingAmount}', '11'::jsonb, 'sólo suma ese presupuesto')
  from answers where tool = 'libros';
select ok(result#>'{items,1,quotesAwaiting}' = 'null'::jsonb
          and result#>'{items,1,quotesAwaitingAmount}' = 'null'::jsonb,
          'las esperas actuales no se atribuyen a meses anteriores')
  from answers where tool = 'libros';
select is(result - 'workshopBoard' - 'asOf', public.assistant_get_business_snapshot_v2('tomorrow') - 'asOf',
          'el alcance, permisos y conteos de la franja no cambian')
  from answers where tool = 'franja';

select ok((board->>'activeCount')::int = 6 and board::text not like '%PG-TABLA-7%'
          and board->'needsDiagnosis' = '{"count":1,"jobNumbers":["PG-TABLA-1"]}'
          and board#>'{needsQuote,count}' = '2'
          and board#>'{needsQuote,jobNumbers}' @> '["PG-TABLA-1","PG-TABLA-2"]'
          and board->'quoteNotSent' = '{"count":1,"jobNumbers":["PG-TABLA-3"]}'
          and board->'quoteChangedSinceSent' = '{"count":1,"jobNumbers":["PG-TABLA-4"]}'
          and board->'waitingApproval' = '{"count":1,"jobNumbers":["PG-TABLA-6"]}'
          and board->'waitingPart' = '{"count":0,"jobNumbers":[]}',
          'los mismos trabajos por diagnosticar, presupuestar, enviar, reenviar y aprobar en ' || tool)
  from answers order by tool;

-- Cobertura en ambos sentidos, incluso para pasos sin folios o no previstos.
with canonical as (
  select next_step, count(*) as n, array_agg(job_number order by job_number) as folios
    from public.workshop_board_v1() group by next_step
)
select is((select jsonb_agg(to_jsonb(actual) order by next_step) from (
             select g->>'step' next_step, (g->>'count')::bigint as n,
                    array(select value from jsonb_array_elements_text(g->'jobNumbers') order by value) as folios
               from jsonb_array_elements(board->'byStep') g) actual),
          (select jsonb_agg(to_jsonb(c) order by next_step) from canonical c),
          'cada paso de la tabla, una vez por trabajo, también en ' || tool)
  from answers order by tool;

select throws_ok($$select public.assistant_get_business_snapshot_v3('month')$$,
  '22023', 'Invalid AI tool arguments', 'se conservan los argumentos del resumen');
reset role;

-- Un integrante sin permisos de ventas conserva los pasos sin ver montos.
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(4))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(4)::text, true);
set local role authenticated;
select ok(result#>'{items,0,totalAmount}' = 'null' and result#>'{items,0,budgetAmount}' = 'null'
          and result->'workshopBoard' = (select board from answers where tool = 'franja')
          and (result->'workshopBoard')::text !~ '(Persona|amount|Amount|total|Total|[a-f0-9]{8}-)',
          'el mecánico recibe los folios y el trabajo pendiente sin montos, nombres ni identificadores internos')
  from (select public.assistant_get_business_snapshot_v3('today') result) r;
select throws_ok($$select public.assistant_business_result_v2(1)$$, '42501', 'AI tool is not available',
  'la tabla del taller no concede acceso contable');
reset role;
select ok(not has_function_privilege('authenticated',
          'assistant_runtime.with_workshop_board_internal_v1(jsonb,boolean)', 'execute')
          and not has_function_privilege('anon','public.assistant_get_business_snapshot_v3(text)','execute'),
          'nadie puede enviar su propio sobre y los anónimos no pueden pedir la tabla');

select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(5))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(5)::text, true);
set local role authenticated;
select ok(result->>'status' = 'verifiedEmpty' and result#>'{workshopBoard,activeCount}' = '0'
          and result#>'{workshopBoard,byStep}' = '[]'
          and result#>'{workshopBoard,needsQuote}' = '{"count":0,"jobNumbers":[]}'
          and result::text not like '%PG-TABLA-%',
          'en el otro taller vacío no se ve ni la ficha ni un folio del primero')
  from (select public.assistant_get_workshop_job_context_v2(pg_temp.id(302)) result) r;
reset role;

-- El tope se ejerce con folios largos, no con una lista que ya cabe.
set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, workflow_kind,
  intake_kind, quotation_status, quotation_valid_until, status, status_id, client_request, total_cost,
  status_updated_at, arrival_date)
select pg_temp.id(500+n), tenant_id, 'PG-' || lpad(n::text, 70, '0'), customer_id, bike_id, job_type,
       workflow_kind, intake_kind, quotation_status, quotation_valid_until, status, status_id, client_request,
       total_cost, status_updated_at, now() - interval '1 day'
  from public.mechanic_jobs cross join generate_series(1,90) n where id = pg_temp.id(301);
set local session_replication_role = origin;
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(3))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(3)::text, true);
set local role authenticated;
select ok(octet_length(board::text) <= 8192 and (board->>'activeCount')::int = 96
          and (board#>>'{needsQuote,count}')::int = 92
          and jsonb_array_length(board#>'{needsQuote,jobNumbers}') between 1 and 63
          and board#>'{needsQuote,jobNumbers}' ? ('PG-' || lpad('90', 70, '0')),
          'al acortar los folios conserva la ficha pedida y todos los conteos en ocho KiB')
  from (select public.assistant_get_workshop_job_context_v2(pg_temp.id(590))->'workshopBoard' as board) b;
reset role;

select * from finish();
rollback;
