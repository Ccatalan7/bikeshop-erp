-- Página y cabecera de Clientes con las mismas fuentes que el filtro local.
begin;
select no_plan();

create function pg_temp.ck(n int) returns uuid language sql immutable as $$
  select ('dce00000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid
$$;
select ok(not has_function_privilege('anon','public.customer_directory_page_v1(jsonb)','execute')
  and has_function_privilege('authenticated','public.customer_directory_page_v1(jsonb)','execute'),
  'sólo la sesión puede pedir el directorio');
select ok((select not prosecdef and provolatile='s' from pg_proc
  where oid='public.customer_directory_page_v1(jsonb)'::regprocedure),'la consulta usa la RLS de la sesión');
select ok(not has_function_privilege('authenticated',
  'public.mechanic_job_is_test_fixture_internal(text,text,text,text,text,text,text,text,integer,text)','execute'),
  'el ayudante de trabajos sigue privado');
select throws_ok('select public.customer_directory_page_v1()', '42501',null,'sin taller no hay clientes');

set local session_replication_role=replica;
insert into public.tenants(id,shop_name,timezone,is_active)
select pg_temp.ck(n),'Directorio '||n,'America/Santiago',true from generate_series(1,2) n;
insert into auth.users(id,aud,role,email,created_at,updated_at,raw_app_meta_data,raw_user_meta_data)
values(pg_temp.ck(3),'authenticated','authenticated','directory@example.invalid',now(),now(),'{}','{}');
insert into public.user_profiles(user_id,tenant_id,role,permissions,is_active)
values(pg_temp.ck(3),pg_temp.ck(1),'admin','{}',true);
insert into public.customers(tenant_id,id,name,rut,phone)
values
  (pg_temp.ck(1),pg_temp.ck(11),'Fícha activa','00.000.011-K','+56 9 0000 0011'),
  (pg_temp.ck(1),pg_temp.ck(12),'Otra ficha',null,null),
  (pg_temp.ck(1),pg_temp.ck(13),'Test revisión',null,null),
  (pg_temp.ck(1),pg_temp.ck(14),'Cancelada',null,null),
  (pg_temp.ck(2),pg_temp.ck(15),'Fuera',null,null);

set local session_replication_role=origin;
select set_config('request.jwt.claim.sub',pg_temp.ck(3)::text,true);
select set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',pg_temp.ck(3))::text,true);
set local role authenticated;
select ok(public.customer_directory_page_v1() @> '{"rows":[],"all_count":4,"total":0,"owed_total":0,"owed_count":0,"page":1}',
  'primera apertura sin ventas ni trabajos, por omisión Con actividad');
select ok(public.customer_directory_page_v1('{"view":"all","page":9999,"page_size":3}') @> '{"page":2,"total":4}',
  'la página se ajusta al último tramo');
select is(jsonb_array_length(public.customer_directory_page_v1('{"view":"all","page_size":1}')->'rows'),1,
  'el tamaño limita las filas, no los contadores');
reset role;

set local session_replication_role=replica;
insert into public.bikes(tenant_id,id,customer_id,brand,model,serial_number)
values
  (pg_temp.ck(1),pg_temp.ck(31),pg_temp.ck(11),'Test','Otra','A-12345'),
  (pg_temp.ck(1),pg_temp.ck(32),pg_temp.ck(11),'Marca','Relámpago','B-67890');
insert into public.mechanic_jobs(tenant_id,id,customer_id,job_number,arrival_date,intake_kind,status)
values
  (pg_temp.ck(1),pg_temp.ck(41),pg_temp.ck(11),'PG-12345','2026-01-02','bike','PENDIENTE'),
  (pg_temp.ck(1),pg_temp.ck(42),pg_temp.ck(13),'PG-12346','2026-01-03','bike','PENDIENTE'),
  (pg_temp.ck(1),pg_temp.ck(43),pg_temp.ck(14),'PG-12347','2026-01-04','bike','CANCELADO');
insert into public.mechanic_job_bikes(tenant_id,job_id,bike_id,order_index)
values (pg_temp.ck(1),pg_temp.ck(41),pg_temp.ck(32),0),(pg_temp.ck(1),pg_temp.ck(41),pg_temp.ck(31),1);
insert into public.sales_invoices(tenant_id,customer_id,invoice_number,date,status,paid_amount,balance,total)
select pg_temp.ck(shop),pg_temp.ck(c),'FV-'||n,'2026-01-01'::date+(n-10000),status,paid,owed,paid+owed
from (values
  (1,11,10001,'confirmed',20,30),(1,11,10002,'paid',71,9),
  (1,11,10003,'cancelled',19,35),(1,11,10004,'draft',7,11),
  (1,11,10005,'sent',0,44),(1,null,10006,'overdue',0,16),
  (2,null,10007,'overdue',0,1000)
) x(shop,c,n,status,paid,owed);
set local session_replication_role=origin;
set local role authenticated;
select ok(public.customer_directory_page_v1('{"page_size":1}') @> '{
  "total":3,"active_count":3,"workshop_count":1,"owed_count":1,"owed_total":46,"owed_invoice_count":2,
  "rows":[{"paid":98,"workshop_job":{"job_number":"PG-12345"}}]}',
  'una bici real basta, prueba y cancelado no están en taller, se suma sólo lo que corresponde');
select ok(public.customer_directory_page_v1('{"query":"otra"}') @> '{"total":1,"elsewhere":1}',
  'una bici en Activas, un cliente más en Todos');
select ok(public.customer_directory_page_v1('{"view":"owed"}') @> '{
  "total":1,"unassigned_count":1,"unassigned_total":16,"unassigned_numbers":"FV-10006"}',
  'el monto incluye facturas sueltas que no suman clientes, sin mezclar talleres');
select is(public.customer_directory_page_v1('{"view":"workshop"}')#>>'{rows,0,main_bike_id}',pg_temp.ck(32)::text,
  'la bici principal sigue el orden del trabajo');
select is(public.customer_directory_page_v1('{"view":"all","query":"test revision"}')#>'{rows,0,last_visit_at}',
  'null'::jsonb,'el trabajo de prueba aporta actividad pero no visita');
select is(public.customer_directory_page_v1(jsonb_build_object('query',term))#>>'{rows,0,customer,id}',
  pg_temp.ck(11)::text,'busca entre todas las relaciones por '||term)
from unnest(array['ficha activa','fciha','relamapgo','relamapxo','A12345','B67890','PG12345','FV10001',
                  '00000011k','900000011','relampago 00000011k pg12345']) t(term);
select is(public.customer_directory_page_v1('{"query":"900000012"}')->>'total','0','un teléfono diferente no se corrige');
select is(public.customer_directory_page_v1('{"query":"FV10002"}')->>'total','0','una pagada con saldo no es un folio por cobrar');
-- 20261221031000: una enviada no tiene asiento; no es una deuda ni un folio por cobrar.
select is(public.customer_directory_page_v1('{"query":"FV10005"}')->>'total','0','una enviada no es un folio por cobrar');
select * from finish();
rollback;
