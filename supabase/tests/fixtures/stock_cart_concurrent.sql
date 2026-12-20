-- Sólo se admite una copia desechable de test_production_shape.
begin;
do $$begin if current_database() !~ '^forma_prod_[0-9]+_[0-9]+$' then raise exception 'copia local requerida'; end if; end$$;
-- Con --clock actual, dblink sólo está en el servidor local aislado.
create function pg_temp.cid(n integer) returns uuid language sql immutable as $$
 select ('ca480000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid
$$;
create function pg_temp.who(n integer) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',pg_temp.cid(n))::text,true);
 perform set_config('request.jwt.claim.sub',pg_temp.cid(n)::text,true);
end
$$;
set local session_replication_role=replica;
insert into public.tenants(id,shop_name,owner_email,timezone,is_active)
select pg_temp.cid(n),'Taller ficticio '||n,'cart'||n||'@example.invalid','America/Santiago',true from generate_series(1,2) n;
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
select pg_temp.cid(n),'authenticated','authenticated','cart'||n||'@example.invalid','',now(),'{}','{}',now(),now()
from generate_series(11,13)n;
insert into public.user_profiles(user_id,tenant_id,role,permissions,is_active)
select pg_temp.cid(n),pg_temp.cid(case when n=13 then 2 else 1 end),'admin','{}',true from generate_series(11,13)n;
insert into public.suppliers(id,tenant_id,name,website) values
 (pg_temp.cid(21),pg_temp.cid(1),'Tienda de prueba','https://es.aliexpress.com'),
 (pg_temp.cid(22),pg_temp.cid(2),'Tienda de otro taller','https://aliexpress.com.example.invalid'),
 (pg_temp.cid(23),pg_temp.cid(1),'Otra tienda de prueba',null);
insert into public.products(id,tenant_id,name,sku,inventory_qty,stock_quantity,price,cost,is_active,is_service)
select pg_temp.cid(n),pg_temp.cid(case when n=32 then 2 else 1 end),'Ficha de prueba '||n,'CT-'||n,0,0,1200,500,true,false
from generate_series(31,34)n;
insert into public.stock_needs(tenant_id,need_key,label,family,by_eye,used_year,used_quarter,used_months,rhythm,
                                weekly_mean,weekly_variance,raw_weekly_mean)
values(pg_temp.cid(1),'camara:29:auto','Cámara 29 de prueba','Cámaras',false,52,13,12,'always',1,1,1);
insert into public.stock_need_products(tenant_id,product_id,need_key,sold_year,bought_on,bought_cost,supplier_id)
select pg_temp.cid(1),pg_temp.cid(n),'camara:29:auto',1,current_date,500,pg_temp.cid(21) from unnest(array[31,33])n;
insert into public.conversations(id,tenant_id,type,channel,counterparty_type)
values(pg_temp.cid(41),pg_temp.cid(1),'support','whatsapp','supplier');
set local session_replication_role=origin;

commit;
begin;
create temp table race (ok boolean);
select dblink_connect('segundo',format('hostaddr=127.0.0.1 port=%s dbname=%I user=%I password=%s',current_setting('port'),current_database(),current_user,coalesce(nullif(current_setting('app.pgtap_database_password',true),''),'postgres')));
select dblink_exec('segundo',$s$begin; set local statement_timeout='8s'; set local role authenticated;
set local "request.jwt.claims"='{"role":"authenticated","sub":"ca480000-0000-4000-8000-000000000012"}';
set local "request.jwt.claim.sub"='ca480000-0000-4000-8000-000000000012'$s$);
select pg_temp.who(11);
-- El primero retiene el cerrojo hasta el commit mientras el segundo intenta crearla desde el mismo cero.
insert into race select ( select public.stock_cart_save_v1(jsonb_build_object('kind','product',
  'supplier_id','ca480000-0000-4000-8000-000000000021','product_id','ca480000-0000-4000-8000-000000000031',
  'quantity',3),0) )->>'ok'='true';
select dblink_send_query('segundo',$s$select public.stock_cart_save_v1(jsonb_build_object('kind','product',
  'supplier_id','ca480000-0000-4000-8000-000000000021','product_id','ca480000-0000-4000-8000-000000000031',
  'quantity',7),0)$s$);
select pg_sleep(0.12);
insert into race select dblink_is_busy('segundo')=1;
commit;
begin;
select plan(2);
select ok((select count(*)=2 and bool_and(ok) from race),'primero se guarda mientras espera la otra conexión');
select is((select (r->>'ok')||'/'||(r#>>'{line,quantity}')||'/'||(r#>>'{line,actor_id}') from dblink_get_result('segundo') as x(r jsonb)),
  'false/3/ca480000-0000-4000-8000-000000000011','segunda persona espera y ve el total y quién lo dejó');
select dblink_disconnect('segundo');
select * from finish();
rollback;
