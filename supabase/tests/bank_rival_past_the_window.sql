-- Lo que la mirada recibe en el borde de sus 120 días.
begin;
set local timezone = 'UTC';
select set_config('request.jwt.claims','{}',true);
select set_config('request.jwt.claim.sub','',true);
select no_plan();
create function pg_temp.k(n integer) returns uuid language sql immutable as $$
  select ('bbb04200-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid
$$;
set local session_replication_role = replica;
insert into public.tenants(id,shop_name,timezone) values (pg_temp.k(1),'Borde del banco','America/Santiago');
insert into auth.users(id,aud,role,email,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values (pg_temp.k(2),'authenticated','authenticated','borde@example.invalid',
  '{"account_type":"erp_staff"}'::jsonb,'{}'::jsonb,now(),now());
insert into public.user_profiles(id,user_id,tenant_id,role,permissions,is_active)
values (pg_temp.k(3),pg_temp.k(2),pg_temp.k(1),'accountant','{"access_accounting":true}'::jsonb,true);
insert into public.accounts(id,tenant_id,code,name,type,category,is_active)
values (pg_temp.k(10),pg_temp.k(1),'1110','Banco','asset','currentAsset',true);
insert into public.bank_statement_imports(id,tenant_id,erp_account_id,file_sha256,source_metadata,created_by,status)
values (pg_temp.k(20),pg_temp.k(1),pg_temp.k(10),repeat('c',64),'{}',pg_temp.k(2),'review');
create function pg_temp.first_day() returns date language sql stable as $$
  select public.tenant_business_date(pg_temp.k(1),now())-119
$$;
insert into public.bank_statement_rows(id,tenant_id,import_id,source_row_id,ordinal,booking_date,direction,amount,
  description,normalized_description,source_page,source_line_start,source_line_end,fingerprint)
select pg_temp.k(100+n),pg_temp.k(1),pg_temp.k(20),name,n,pg_temp.first_day()+shift,'credit',9000,
  'Transferencia','transferencia',1,n,n,repeat(n::text,64)
  from (values (1,'olvidado',-58),(2,'rival lejano',-57),(3,'deshecho',-5),(4,'rival',-1),(5,'borde',0),(6,'hoy',119))
    x(n,name,shift);
insert into public.bank_reconciliation_undos(tenant_id,account_id,import_id,row_id,fingerprint,decision_id,decision,
  allocations,reversals,reason,operation_key,receipt,created_by)
values (pg_temp.k(1),pg_temp.k(10),pg_temp.k(20),pg_temp.k(103),repeat('3',64),pg_temp.k(30),'{}','[]','[]',
  'Corrección','deshacer-borde','{}',pg_temp.k(2));
set local session_replication_role = origin;
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.k(2),'role','authenticated')::text,true);
select set_config('request.jwt.claim.sub',pg_temp.k(2)::text,true);

create temp table seen as
  select x->>'source_row_id' as name,(x->>'held_by_person')::boolean as held,(x->>'undone')::boolean as undone
    from jsonb_array_elements(public.get_bank_autopilot_facts_v1(pg_temp.k(10))->'rows') x;
select is((select string_agg(name,', ' order by name) from seen),'borde, deshecho, hoy, rival, rival lejano',
  'llegan los de la ventana y sus rivales de los 57 días anteriores');
select is((select string_agg(name,', ' order by name) from seen where held),'deshecho, rival, rival lejano',
  'los anteriores a la ventana sólo compiten: ninguno se cierra');
select is((select count(*) from seen where undone),0::bigint,
  'ni vuelve a preguntarse lo deshecho fuera de la ventana');
select ok(not exists(select from seen where name='borde' and held),'el primer día de la ventana todavía se decide');
select * from finish();
rollback;
