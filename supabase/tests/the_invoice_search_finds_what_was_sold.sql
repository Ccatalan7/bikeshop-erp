-- La lista nueva de facturas también busca por lo que se vendió, su trabajo y su bici (20261231018000). La de siempre busca igual.
begin;
select no_plan();

create function pg_temp.i(n int) returns uuid language sql immutable strict as $$
  select ('baed5000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid
$$;
create function pg_temp.bill(q jsonb default '{}') returns jsonb language sql stable as $$
  select public.sales_invoice_page_v1('{"now":"2026-01-05T00:00:00Z"}'::jsonb||q)
$$;
-- Los folios que encuentra, con lo que calzó en cada uno.
create function pg_temp.halla(words text[], q jsonb default '{"detail":true}') returns text language sql stable as $$
  select coalesce(string_agg(concat_ws(':',r->>'invoice_number',r->>'found'),', ' order by r->>'invoice_number'),'nada')
    from jsonb_array_elements(pg_temp.bill(q||jsonb_build_object('patterns',to_jsonb(words)))->'rows') r
$$;

set local session_replication_role=replica;
insert into public.tenants(id,shop_name,timezone,is_active)
  select pg_temp.i(i),'Ensayo '||i,'America/Santiago',true from generate_series(1,2) i;
insert into auth.users(id,aud,role,email,created_at,updated_at,raw_app_meta_data,raw_user_meta_data)
  values(pg_temp.i(3),'authenticated','authenticated','lista@example.invalid',now(),now(),'{}','{}');
insert into public.user_profiles(user_id,tenant_id,role,permissions,is_active)
  values(pg_temp.i(3),pg_temp.i(1),'admin','{}',true);
insert into public.customers(id,tenant_id,name) values (pg_temp.i(4),pg_temp.i(1),'Persona de prueba'),(pg_temp.i(5),pg_temp.i(2),'Otra persona');
insert into public.bikes(id,tenant_id,customer_id,brand,model)
  values(pg_temp.i(6),pg_temp.i(1),pg_temp.i(4),'Oxford','Orion 3'),(pg_temp.i(7),pg_temp.i(2),pg_temp.i(5),'Ajena','Dos');
insert into public.payment_methods(id,tenant_id,code,name,account_id)
  values(pg_temp.i(8),pg_temp.i(1),'cash','Efectivo',pg_temp.i(90)),(pg_temp.i(9),pg_temp.i(1),'transfer','Transferencia',pg_temp.i(90)),
        (pg_temp.i(10),pg_temp.i(1),'debit','Débito',pg_temp.i(90));
insert into public.sales_invoices(id,tenant_id,invoice_number,customer_name,date,due_date,status,total,balance,credited_amount,source,items)
select pg_temp.i(k),pg_temp.i(t),'FV-'||(10000+k),'Persona de prueba',dia::timestamptz,'2026-02-01T00:00Z',estado,monto,debe,credito,origen,cosas::jsonb
from (values
  -- El 1 a las 22:00 en el taller ya es el 2 en UTC.
  (20,1,'2026-01-02T01:00Z','paid',23800,0,0,'mechanic_job','[{"product_name":"Mantención completa"},{"product_name":"Cámara 29"}]'),
  (21,1,'2026-01-01T15:00Z','paid',10000,0,2000,'quick_sale','[{"product_name":" Cadena 9v "},{"product_name":"Piola"},{"product_name":"Funda"}]'),
  (22,1,'2026-01-02T15:00Z','confirmed',5000,3000,0,'manual_sale','[]'),
  (23,1,'2026-01-02T16:00Z','sent',700,700,0,'manual_sale','{}'),
  (24,1,'2026-01-02T17:00Z','draft',800,800,0,'manual_sale','[{"product_name":""}]'),
  (25,1,'2026-01-02T18:00Z','cancelled',900,0,0,'manual_sale','[]'),
  (30,2,'2026-01-02T15:00Z','paid',99000,0,0,'manual_sale','[{"product_name":"Ajeno"}]')
) x(k,t,dia,estado,monto,debe,credito,origen,cosas);
insert into public.mechanic_jobs(id,tenant_id,customer_id,bike_id,job_number,invoice_id,created_at,deleted_at)
values(pg_temp.i(40),pg_temp.i(1),pg_temp.i(4),pg_temp.i(6),'PG-90040',pg_temp.i(20),'2026-01-01T10:00Z',null),
      (pg_temp.i(41),pg_temp.i(1),pg_temp.i(4),pg_temp.i(6),'PG-90041',pg_temp.i(21),'2026-01-01T10:00Z','2026-01-01T11:00Z'),
      (pg_temp.i(42),pg_temp.i(2),pg_temp.i(5),pg_temp.i(7),'PG-90042',pg_temp.i(22),'2026-01-01T10:00Z',null);
insert into public.sales_payments(id,tenant_id,invoice_id,payment_method_id,amount,date,deleted_at)
values(pg_temp.i(50),pg_temp.i(1),pg_temp.i(20),pg_temp.i(9),13800,'2026-01-03T15:00Z',null),
      (pg_temp.i(51),pg_temp.i(1),pg_temp.i(20),pg_temp.i(8),10000,'2026-01-01T15:00Z',null),
      (pg_temp.i(52),pg_temp.i(1),pg_temp.i(21),pg_temp.i(10),10000,'2026-01-01T15:00Z',null),
      (pg_temp.i(53),pg_temp.i(1),pg_temp.i(21),pg_temp.i(8),10000,'2026-01-01T14:00Z','2026-01-01T14:30Z');
update public.sales_invoices set reference='Pedido online #WEB-26-00031 (Envío)' where id=pg_temp.i(22);
set local session_replication_role=origin;
select set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',pg_temp.i(3))::text,true),
       set_config('request.jwt.claim.sub',pg_temp.i(3)::text,true);
set local role authenticated;

-- La de siempre no cambia: folio, cliente y RUT.
select is(pg_temp.halla(array['cadena'],'{}'),'nada','sin «detail», un producto no se busca');
select is(pg_temp.halla(array['10021'],'{}'),'FV-10021','y el folio, igual que antes');

select is(pg_temp.halla(array['cadena']),'FV-10021:Cadena 9v','se encuentra por lo que se vendió');
select is(pg_temp.halla(array['piola']),'FV-10021:Piola','y se muestra lo que calzó, no lo primero');
select is(pg_temp.halla(array['camara']),'FV-10020:Cámara 29','sin importar la tilde, también en la de un trabajo');
select is(pg_temp.halla(array['orion']),'FV-10020','por la bici, sin inventar un producto');
select is(pg_temp.halla(array['pg.*90040']),'FV-10020','por el número del trabajo');
select is(pg_temp.halla(array['web.*26.*00031']),'FV-10022','por el del pedido web');
select is(pg_temp.halla(array['persona','piola']),'FV-10021:Piola','el cliente y el producto juntos');
select is(pg_temp.halla(array['oxford','camara']),'FV-10020:Cámara 29','la bici y el producto juntos');
select is(pg_temp.halla(array['cadena','piola']),'FV-10021:Cadena 9v','dos cosas de la misma venta: la primera de las que más calzan');
select is(pg_temp.halla(array['cadena','camara']),'nada','y dos de ventas distintas, ninguna');
select is(pg_temp.halla(array['mantencion','cancelado']),'nada','lo que no está, no está');

select is(pg_temp.halla(array['pg.*90041']),'nada','un trabajo borrado no cuenta');
select is(pg_temp.halla(array['ajen']),'nada','ni el producto ni la bici de otro taller');
select is(pg_temp.halla(array['pg.*90042']),'nada','ni su trabajo, aunque apunte a una factura de éste');
select is(pg_temp.halla(array['persona']),'FV-10020, FV-10021, FV-10022, FV-10023, FV-10024','por el cliente salen todas, también las que no tienen líneas');
select ok(not exists(select 1 from jsonb_array_elements(pg_temp.bill('{"detail":true}')->'rows') r where r ? 'found'),'sin buscar, ninguna trae «found»');
select is((pg_temp.bill('{"detail":true,"patterns":["cadena"]}')->'days'->'2026-01-01'->>'total')::numeric,8000::numeric,'y el día suma sólo lo encontrado');

select * from finish();
rollback;
