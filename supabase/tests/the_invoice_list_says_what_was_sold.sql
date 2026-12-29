-- La lista de facturas dice qué se vendió, con qué se pagó y cuánto fue cada día (20261231014000). Sin pedirlo, contesta como antes.
begin;
select no_plan();

create function pg_temp.i(n int) returns uuid language sql immutable strict as $$
  select ('baed5000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid
$$;
create function pg_temp.bill(q jsonb default '{}') returns jsonb language sql stable as $$
  select public.sales_invoice_page_v1('{"now":"2026-01-05T00:00:00Z"}'::jsonb||q)
$$;
create function pg_temp.fila(q jsonb, folio text) returns jsonb language sql stable as $$
  select r from jsonb_array_elements(pg_temp.bill(q)->'rows') r where r->>'invoice_number'=folio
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
set local session_replication_role=origin;
select set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',pg_temp.i(3))::text,true),
       set_config('request.jwt.claim.sub',pg_temp.i(3)::text,true);
set local role authenticated;

-- Sin pedirlo, lo de siempre.
select ok(not (pg_temp.bill() ?| array['receivable_count','states','days']),'sin «detail» la respuesta no trae nada nuevo');
select ok(not (pg_temp.bill()->'rows'->0 ?| array['lines','what','job_id','job_number','bike','paid_with']),'ni las filas');
select is(pg_temp.bill('{"detail":true}')-'rows'-'receivable_count'-'states'-'days',pg_temp.bill()-'rows','y pedirlo no cambia ninguna cifra');
select is((select jsonb_agg(r-'lines'-'what'-'job_id'-'job_number'-'bike'-'paid_with' order by n) from jsonb_array_elements(pg_temp.bill('{"detail":true}')->'rows') with ordinality x(r,n)),
  pg_temp.bill()->'rows','ni el orden ni lo que ya decía cada fila');
select ok(not (pg_temp.bill('{"scope":"task","detail":true}') ?| array['states','days']) and not (pg_temp.bill('{"scope":"link","detail":true}')->'rows'->0 ? 'lines'),
  'es sólo de la lista: tareas y vínculos siguen igual');

-- De qué fue y con qué se pagó.
select ok(pg_temp.fila('{"detail":true}','FV-10020') @> jsonb_build_object('job_id',pg_temp.i(40),'job_number','PG-90040','bike','Oxford Orion 3',
  'what','Mantención completa','lines',2),'la de un trabajo dice cuál, su bici y lo primero que lleva');
select is(pg_temp.fila('{"detail":true}','FV-10020')->'paid_with','["Efectivo","Transferencia"]'::jsonb,'con dos abonos, los dos medios en el orden en que llegaron');
select ok(pg_temp.fila('{"detail":true}','FV-10021') @> '{"what":"Cadena 9v","lines":3,"paid_with":["Débito"]}'
  and not pg_temp.fila('{"detail":true}','FV-10021') ? 'job_number','una venta rápida, su primer producto; un trabajo borrado o un pago deshecho no cuentan');
select ok(pg_temp.fila('{"detail":true}','FV-10022') @> '{"lines":0}' and not pg_temp.fila('{"detail":true}','FV-10022') ?| array['what','job_number','bike','paid_with'],
  'sin líneas ni pagos no inventa nada, y un trabajo de otro taller no se cuela');
select ok(pg_temp.fila('{"detail":true}','FV-10023') @> '{"lines":0}','una factura con las líneas mal guardadas no bota la lista');
select ok(pg_temp.fila('{"detail":true,"status":"draft"}','FV-10024') @> '{"lines":1}' and not pg_temp.fila('{"detail":true,"status":"draft"}','FV-10024') ? 'what',
  'una línea sin nombre cuenta y no pone un título vacío');

-- Cada día, con la hora del taller.
select is(pg_temp.bill('{"detail":true}')->'days','{"2026-01-01":{"n":2,"total":31800},"2026-01-02":{"n":1,"total":5000}}'::jsonb,
  'el total del día es lo vendido, menos la nota de crédito; una enviada no suma');
select is(pg_temp.bill('{"detail":true,"page_size":1,"page":4}')->'days','{"2026-01-01":{"n":2,"total":31800}}'::jsonb,
  'el día va entero aunque la página muestre una sola de sus facturas');
select is(pg_temp.bill('{"detail":true,"sort":"total"}')->'days','null'::jsonb,'ordenada por otra cosa no hay días');

-- Las que deben y cuántas hay de cada una.
select ok(pg_temp.bill('{"detail":true}') @> '{"receivable":3000,"receivable_count":1}','cuántas deben, junto a cuánto');
select ok(pg_temp.bill('{"detail":true,"owing":true}') @> '{"total":1,"rows":[{"invoice_number":"FV-10022"}]}' and pg_temp.bill('{"owing":true}') @> '{"total":1}',
  'sólo las que deben: ni la enviada ni la pagada');
select is(pg_temp.bill('{"detail":true,"owing":true}')->'states','{"paid":2,"sent":1,"draft":1,"cancelled":1,"confirmed":1}'::jsonb,
  'cuántas hay de cada estado, sin que las cambie el filtro ni se sumen las de otro taller');
select ok(pg_temp.bill('{"detail":true,"patterns":["fv-10021"]}') @> '{"total":1,"days":{"2026-01-01":{"n":1,"total":8000}}}','al buscar, el día suma lo encontrado');
select ok(pg_temp.bill('{"detail":true,"patterns":["nadie"]}') @> '{"total":0,"rows":[]}','sin resultados, una lista vacía');
reset role;
select ok(not prosecdef and provolatile='s','sigue leyendo con los permisos de quien pregunta')
  from pg_proc where oid='public.sales_invoice_page_v1(jsonb)'::regprocedure;
select * from finish();
rollback;
