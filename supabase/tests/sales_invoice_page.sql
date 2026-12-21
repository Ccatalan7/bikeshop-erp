-- Ejemplos independientes del filtro Dart. Ninguna cifra depende de la hora de la prueba.
begin;
select no_plan();

create function pg_temp.i(n int) returns uuid language sql immutable strict as $$
  select ('baed3000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid
$$;
create function pg_temp.bill(q jsonb default '{}') returns jsonb language sql stable as $$
  select public.sales_invoice_page_v1('{"now":"2026-01-02T00:00:00Z"}'::jsonb||q)
$$;
select ok(not has_function_privilege('anon','public.sales_invoice_page_v1(jsonb)','execute') and
  has_function_privilege('authenticated','public.sales_invoice_page_v1(jsonb)','execute'),
  'la sesión autenticada tiene el permiso');
select ok(not prosecdef and provolatile='s','lee con permisos de quien pregunta')
 from pg_proc where oid='public.sales_invoice_page_v1(jsonb)'::regprocedure;
set local role authenticated;
select throws_ok('select pg_temp.bill()', '42501', null::text, 'sin sesión no hay lista');
reset role;

set local session_replication_role=replica;
insert into public.tenants(id,shop_name,timezone,is_active)
  select pg_temp.i(i),'Ensayo '||i,'America/Santiago',true from generate_series(1,2) i;
insert into auth.users(id,aud,role,email,created_at,updated_at,raw_app_meta_data,raw_user_meta_data)
  values(pg_temp.i(3),'authenticated','authenticated','bills@example.invalid',now(),now(),'{}','{}');
insert into public.user_profiles(user_id,tenant_id,role,permissions,is_active)
  values(pg_temp.i(3),pg_temp.i(1),'admin','{}',true);
set local session_replication_role=origin;
select set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',pg_temp.i(3))::text,true),
       set_config('request.jwt.claim.sub',pg_temp.i(3)::text,true);
set local role authenticated;
select ok(pg_temp.bill() @> '{"page":1,"total":0,"rows":[],"receivable":0,"overdue":0,"due_in_30_days":0,"overdue_count":0}',
  'apertura sin facturas');
reset role;

set local session_replication_role=replica;
insert into public.sales_invoices(id,tenant_id,invoice_number,customer_name,customer_rut,date,due_date,
  status,total,balance,source,job_number,reference,updated_at)
select pg_temp.i(k),pg_temp.i(t),'FV-'||(10000+k),label,'00.000.000-K',
  '2026-01-01T00:00Z'::timestamptz+(k%3)*interval '1 hour',
  '2026-01-02T00:00Z'::timestamptz+hours*interval '1 hour',
  state,amount,amount,'mechanic_job','PG-'||(15000+k),'Enlace '||k,
  '2026-01-01T00:00Z'::timestamptz+k*interval '1 hour'
from (values
  (10,1,'Borrador','draft',700,-1),(11,1,'Prueba taller','sent',11,-1),
  (12,1,'Anulada','cancelled',900,-1),(13,1,'Fícha','confirmed',23,1),
  (14,1,null,'paid',5,0),(15,1,'Sin fecha','overdue',31,null),
  (16,1,'Fícha','sent',2,720),(17,2,'Ajenas','sent',99,18)
) x(k,t,label,state,amount,hours);
set local session_replication_role=origin;
set local role authenticated;
select ok(pg_temp.bill('{"page_size":1}') @> '{"total":6,"page":1,"rows":[{"invoice_number":"FV-10011","source":"mechanic_job"}],
  "receivable":59,"overdue":0,"overdue_count":0,"due_in_30_days":23}',
  'fecha descendente, activas, cabecera global y extremos estrictos; una enviada se lista y no se cobra (20261221031000)');
select is(jsonb_array_length(pg_temp.bill('{"page_size":1}')->'rows'),1,'una sola fila con total general');
select ok(not (pg_temp.bill()->'rows'->0 ?| array['items','notes','work_description']),
          'la lista nunca trae las líneas');
select ok(pg_temp.bill('{"page_size":2,"page":500}') @> '{"total":6,"page":3}', 'recupera la última página');
select ok(pg_temp.bill('{"patterns":["ficha","0000"]}') @> '{"total":0}', 'separadores no desaparecen en búsquedas literales');
select ok(pg_temp.bill('{"patterns":["ficha","0[.]*0[.]*0[.]*0"]}') @> '{"total":2,"receivable":23}', 'dos campos y tildes');
select ok(pg_temp.bill('{"status":"cancelled"}') @> '{"total":1,"receivable":0,"overdue_count":0}', 'anulada sólo al pedirla');
select ok(pg_temp.bill('{"status":"overdue"}') @> '{"total":1,"overdue_count":0,"receivable":31}', 'el estado no sustituye la fecha');
select ok(pg_temp.bill('{"scope":"task","page_size":1}') @> '{"total":7,"rows":[{"invoice_number":"FV-10016"}]}',
   'tareas ordena por última edición e incluye anuladas');
select ok(pg_temp.bill('{"scope":"link","patterns":["enlace","pg-15012","anulada"]}') @>
  '{"total":1,"rows":[{"invoice_number":"FV-10012","job_number":"PG-15012"}]}','vínculo por referencia, trabajo y estado');
select ok(pg_temp.bill('{"scope":"link","patterns":["ajenas"]}') @> '{"total":0}', 'sin cruces de taller');
select throws_ok($$select pg_temp.bill('{"sort":"otro"}')$$,'22023',null::text,'un orden desconocido no inventa una página');
reset role;
select * from finish();
rollback;
