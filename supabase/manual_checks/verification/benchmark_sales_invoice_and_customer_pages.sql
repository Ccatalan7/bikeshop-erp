-- Sólo en la copia sin conexión. Mediana y p95 de 20 ejecuciones después de
-- dos de calentamiento. Bytes en jsonb::text, sin transporte ni compresión.
begin;
select no_plan();
set local statement_timeout = '150s';
create function pg_temp.bid(n integer) returns uuid language sql immutable strict as $$
  select ('beec2000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid
$$;
set local session_replication_role=replica;
insert into public.tenants(id,shop_name,timezone,is_active)
values(pg_temp.bid(1),'Ensayo de listas','America/Santiago',true);
insert into auth.users(id,aud,role,email,created_at,updated_at,raw_app_meta_data,raw_user_meta_data)
values(pg_temp.bid(2),'authenticated','authenticated','pages@example.invalid',now(),now(),'{}','{}');
insert into public.user_profiles(user_id,tenant_id,role,permissions,is_active)
values(pg_temp.bid(2),pg_temp.bid(1),'admin','{}',true);
insert into public.customers(tenant_id,id,name,phone,email)
select pg_temp.bid(1),pg_temp.bid(10000+n),'Ficha número '||n,
  case when n%7<>0 then '000-000-'||lpad(n::text,5,'0') end,
  'ficha-'||n||'@example.invalid'
  from generate_series(1,10000) n;
insert into public.bikes(tenant_id,id,customer_id,brand,model,serial_number)
select pg_temp.bid(1),pg_temp.bid(20000+n),pg_temp.bid(10000+n),'Marca','Modelo '||n%31,'XR-'||n
  from generate_series(1,3000) n;
insert into public.mechanic_jobs(tenant_id,id,customer_id,bike_id,job_number,arrival_date,intake_kind,status)
select pg_temp.bid(1),pg_temp.bid(30000+n),pg_temp.bid(10000+n),pg_temp.bid(20000+n),
  'PG-'||(10000+n),date '2026-01-01'+n%300,'bike',case when n%10=1 then 'PENDIENTE' else 'ENTREGADO' end
  from generate_series(1,3000) n;
insert into public.mechanic_job_bikes(tenant_id,job_id,bike_id,order_index)
select pg_temp.bid(1),pg_temp.bid(30000+n),pg_temp.bid(20000+n),0 from generate_series(1,3000) n;
insert into public.sales_invoices(tenant_id,id,customer_id,customer_name,invoice_number,date,due_date,status,paid_amount,balance,total,items)
select pg_temp.bid(1),pg_temp.bid(40000+n),pg_temp.bid(10000+n),'Ficha número '||n,
  'FV-'||(20000+n),date '2026-01-01'+n%300,date '2026-02-01'+n%300,
  case n%10 when 0 then 'cancelled' when 1 then 'draft' when 2 then 'confirmed' when 3 then 'sent'
    when 4 then 'overdue' else 'paid' end,case when n%10>=5 then 75 else 0 end,
  case when n%10>=5 then 0 else 75 end,75,
  '[{"product_name":"Pieza","quantity":2,"unit_price":25},{"product_name":"Servicio","quantity":1,"unit_price":25}]'
  from generate_series(1,10000) n;
set local session_replication_role=origin;
analyze public.customers,public.sales_invoices,public.bikes,public.mechanic_jobs,public.mechanic_job_bikes;

create function pg_temp.measure(kind text,q jsonb)
returns table (n int,n_total int,n_page int,bytes int,p50 numeric,p95 numeric) language plpgsql as $$
declare
  started timestamptz;
  response jsonb;
  duration numeric[] := '{}';
begin
  for i in 1..22 loop
    started := clock_timestamp();
    response := case kind when 'Facturas' then public.sales_invoice_page_v1(q)
      else public.customer_directory_page_v1(q) end;
    if i>2 then
      duration:=array_append(duration,1000*extract(epoch from clock_timestamp()-started));
    end if;
  end loop;
  bytes:=octet_length(response::text);
  n:=jsonb_array_length(response->'rows');
  n_total:=(response->>'total')::int;
  n_page:=(response->>'page')::int;
  select round(percentile_disc(.50) within group(order by t),2),
         round(percentile_disc(.95) within group(order by t),2)
    into p50,p95 from unnest(duration) d(t);
  return next;
end
$$;
select set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',pg_temp.bid(2))::text,true),
       set_config('request.jwt.claim.sub',pg_temp.bid(2)::text,true);
set local role authenticated;

-- Para Clientes sólo su antigua proyección. Las otras cuatro descargas
-- que antes la acompañaban no se agregan a la comparación de bytes.
with old as (
  select 'Facturas' as kind,count(*) as n,octet_length(jsonb_agg(i)::text) as bytes
    from public.sales_invoices i where tenant_id=(select public.user_tenant_id())
  union all
  select 'Clientes',count(*),octet_length(jsonb_agg(c)::text)
    from (select id,tenant_id,auth_user_id,name,rut,email,phone,region,image_url,is_active,created_at,updated_at
          from public.customers where tenant_id=(select public.user_tenant_id())) c
)
select unnest(array[is(n,10000::bigint,kind||' antes'),
  diag(format('Listas %s antes · %s filas · %s bytes',kind,n,bytes))]) from old;

select unnest(array[
  ok(n=shown and n_total=expected and n_page=page_no,kind||' '||label),
  diag(format('Listas %s %s · página %s · %s de %s · %s bytes · p50 %s ms · p95 %s ms',
    kind,label,n_page,n,n_total,bytes,p50,p95))
]) from (values
  ('Facturas','fecha','{}'::jsonb,100,9000,1),
  ('Facturas','final','{"page":90}',100,9000,90),
  ('Facturas','búsqueda','{"patterns":["fv-21001"]}',1,1,1),
  ('Clientes','actividad','{}',50,10000,1),
  ('Clientes','final','{"page":200}',50,10000,200),
  ('Clientes','por cobrar','{"view":"owed"}',50,3000,1),
  ('Clientes','búsqueda','{"query":"9001","patterns":["9001"]}',1,1,1),
  ('Clientes','nombre','{"query":"ficha","patterns":["ficha"]}',50,10000,1),
  ('Clientes','modelo','{"query":"modleo","patterns":["modleo"]}',50,3000,1)
) cases(kind,label,q,shown,expected,page_no) cross join lateral pg_temp.measure(kind,q);
reset role;
select * from finish();
rollback;
