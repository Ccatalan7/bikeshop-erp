-- Los avisos del banco también descartan (R-349), y el que alguien confirmó va con su pago (R-353): lo que recibe el motor. La regla se
-- prueba en test/unit/bank_transfer_notices_test.dart.
begin;
set local timezone = 'UTC';
select set_config('request.jwt.claims','{}',true);
select set_config('request.jwt.claim.sub','',true);
select no_plan();
create function pg_temp.k(n integer) returns uuid language sql immutable as $$
  select ('bbb04900-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid
$$;
set local session_replication_role = replica;
insert into public.tenants(id,shop_name,timezone) values (pg_temp.k(1),'Avisos del banco','America/Santiago'),(pg_temp.k(101),'Otro taller','America/Santiago');
insert into auth.users(id,aud,role,email,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values (pg_temp.k(2),'authenticated','authenticated','avisos@example.invalid','{"account_type":"erp_staff"}'::jsonb,'{}'::jsonb,now(),now());
insert into public.user_profiles(id,user_id,tenant_id,role,permissions,is_active)
values (pg_temp.k(3),pg_temp.k(2),pg_temp.k(1),'accountant','{"access_accounting":true}'::jsonb,true);
insert into public.accounts(id,tenant_id,code,name,type,category,is_active) values (pg_temp.k(10),pg_temp.k(1),'1110','Banco','asset','currentAsset',true);
insert into public.payment_methods(id,tenant_id,code,name,account_id,is_active,settlement_provider,payment_instrument,usage_scope,default_tax_treatment)
values (pg_temp.k(21),pg_temp.k(1),'transfer','Transferencia',pg_temp.k(10),true,'none','unknown','both','no_tax');
insert into public.bank_statement_imports(id,tenant_id,erp_account_id,file_sha256,source_metadata,created_by,status)
values (pg_temp.k(20),pg_temp.k(1),pg_temp.k(10),repeat('d',64),'{}',pg_temp.k(2),'review');
insert into public.bank_statement_rows(id,tenant_id,import_id,source_row_id,ordinal,booking_date,direction,amount,
  description,normalized_description,source_page,source_line_start,source_line_end,fingerprint)
values (pg_temp.k(100),pg_temp.k(1),pg_temp.k(20),'abono',1,(now() at time zone 'America/Santiago')::date-12,'credit',9000,
  'Traspaso De: Persona Inventada','traspaso de persona inventada',1,1,1,repeat('1',64));
insert into public.sales_invoices(id,tenant_id,invoice_number,customer_name,status,source,subtotal,net_amount,iva_amount,total,paid_amount,balance,tax_treatment)
values (pg_temp.k(30),pg_temp.k(1),'FV-90030','Cliente Inventado','paid','pos',9000,9000,0,9000,9000,0,'no_tax');
-- Fechado dos días antes de anotarlo.
insert into public.sales_payments(id,tenant_id,invoice_id,payment_method_id,idempotency_key,amount,date,reference,created_at)
values (pg_temp.k(40),pg_temp.k(1),pg_temp.k(30),pg_temp.k(21),'pago-aviso',9000,now()-interval '3 days','Prueba',now()-interval '1 day');
insert into public.mail_mailboxes(id,tenant_id,provider,address,is_active) values
  (pg_temp.k(65),pg_temp.k(1),'gmail','taller@example.invalid',true),(pg_temp.k(66),pg_temp.k(101),'gmail','otro@example.invalid',true);
insert into public.mail_messages(id,tenant_id,mailbox_id,provider_message_id,direction,from_address,received_at,kind,facts)
select pg_temp.k(n),pg_temp.k(shop),pg_temp.k(box),'aviso-'||n,way,'avisos@banco.example.invalid',
       ((now() at time zone 'America/Santiago')::date-ago+hour) at time zone 'America/Santiago',kind,facts::jsonb
  from (values
    (70,1,65,'in',13,time '15:58','transfer','{"amount":"9000","payer":" Persona Inventada "}'),
    (71,1,65,'in',1,time '09:10','transfer','{"amount":9000,"payer":"Otra Inventada"}'),
    (72,1,65,'out',1,time '09:20','transfer','{"amount":9000,"payer":"El taller que paga"}'),
    (73,1,65,'in',1,time '09:30','transfer','{"payer":"Sin monto"}'),
    (74,1,65,'in',1,time '09:40','transfer','{"amount":9000,"payer":" "}'),
    (75,1,65,'in',1,time '09:50','statement','{"amount":9000,"payer":"No es un aviso"}'),
    (76,1,65,'in',300,time '09:00','transfer','{"amount":9000,"payer":"Muy antiguo"}'),
    (77,101,66,'in',1,time '09:00','transfer','{"amount":9000,"payer":"De otro taller"}'),
    (78,1,65,'in',150,time '09:00','transfer','{"amount":4000,"payer":"Todavía sirve"}')
  ) x(n,shop,box,way,ago,hour,kind,facts);
set local session_replication_role = origin;
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.k(2),'role','authenticated')::text,true);
select set_config('request.jwt.claim.sub',pg_temp.k(2)::text,true);

create temp table facts as select public.get_bank_autopilot_facts_v1(pg_temp.k(10)) as j;
create temp table notices as select n from facts, jsonb_array_elements(j->'notices') n;
create temp table paid as select c from facts, jsonb_array_elements(j->'catalog'->'candidates') c where c->>'target_id'=pg_temp.k(40)::text;

select is((select string_agg(n->>'payer',', ' order by n->>'received_at') from notices),
  'Todavía sirve, Persona Inventada, Otra Inventada','van los avisos que entraron, con monto y con quién pagó, y nada de otro taller');
select is((select (n->>'amount')::numeric from notices where n->>'id'=pg_temp.k(70)::text),9000::numeric,'el monto es un número aunque el correo lo haya guardado como texto');
select is((select (n->>'bank_day')::date from notices where n->>'id'=pg_temp.k(70)::text),
  public.transfer_bank_day_internal((now() at time zone 'America/Santiago')::date-13+time '15:58'),'y el día con que lo muestra el banco, a la hora de Chile');
select ok((select (n->>'bank_day')::date from notices where n->>'id'=pg_temp.k(70)::text)>(now() at time zone 'America/Santiago')::date-13,
  'pasadas las 14:00 es otro día');
select is((select count(*) from paid),1::bigint,'el pago está entre las operaciones');
select is((select (c->>'noted_at')::timestamptz from paid),now()-interval '1 day','y dice cuándo se anotó');
select is((select (c->>'occurred_at')::timestamptz from paid),now()-interval '3 days','que no es la fecha que lleva');
select is((select public.bank_digest_internal(public.get_bank_autopilot_facts_v1(pg_temp.k(10)))),(select public.bank_digest_internal(j) from facts),
  'dos lecturas seguidas son la misma: lo decidido se puede aplicar');
select ok(not has_function_privilege('authenticated','public.bank_facts_internal(uuid,uuid)','execute')
  and not has_function_privilege('service_role','public.bank_facts_internal(uuid,uuid)','execute')
  and not has_function_privilege('authenticated','public.bank_reconciliation_candidate_identity(uuid,text,uuid)','execute'),
  'y nadie las llama por fuera');
-- Lo que ya se sabe de cada aviso (20261231450000).
select is((select count(*) from notices where n ? 'payment_id'),0::bigint,'sin confirmar ninguno, los avisos van como antes');
create temp view now_said as select n from jsonb_array_elements(public.get_bank_autopilot_facts_v1(pg_temp.k(10))->'notices') n;
create function pg_temp.who() returns text language sql volatile as $$ select string_agg(n->>'payer',', ' order by n->>'received_at') from now_said $$;
create function pg_temp.pays(n integer) returns uuid language sql volatile as $$ select (n->>'payment_id')::uuid from now_said where n->>'id'=pg_temp.k($1)::text $$;
set local session_replication_role = replica;
insert into public.bank_notice_payments(id,tenant_id,message_id,phone_ref,heard,received_at,state,reason,invoice_id,payment_id,told)
select pg_temp.k(id),pg_temp.k(shop),pg_temp.k(mail),ref,heard::jsonb,((now() at time zone 'America/Santiago')::date-ago+time '10:00') at time zone 'America/Santiago',state,reason,
       case when paid is not null then pg_temp.k(30) end,pg_temp.k(paid),
       case when state='asked' then '{"show":"review"}'::jsonb end
  from (values
    (80,1,70,null,null,13,'noted',null,40),
    (81,1,71,null,null,1,'left','already_noted',40),
    (82,1,74,'oido-82','{"amount":9000,"payer":"Dicho Por Teléfono","account":"ours"}',1,'waiting',null,null),
    (83,1,null,'oido-83','{"amount":7000,"payer":"Sólo Del Teléfono","account":"ours"}',5,'waiting',null,null),
    (84,1,null,'oido-84','{"amount":7000,"payer":"Plata De La Persona","account":null}',4,'asked',null,null),
    (85,1,null,'oido-85','{"amount":7000,"payer":"No Se Hizo","account":"ours","stop":"not_done"}',4,'left','not_done',null),
    (86,1,null,'oido-86','{"amount":7000,"payer":null,"account":"ours"}',4,'waiting',null,null),
    (87,1,null,'oido-87','{"amount":7000,"payer":"Muy Antiguo","account":"ours"}',300,'waiting',null,null),
    (88,101,null,'oido-88','{"amount":7000,"payer":"De Otro Taller","account":"ours"}',4,'waiting',null,null)
  ) x(id,shop,mail,ref,heard,ago,state,reason,paid);
set local session_replication_role = origin;
select is(pg_temp.who(),'Todavía sirve, Persona Inventada, Sólo Del Teléfono, Otra Inventada, Dicho Por Teléfono',
  'también va lo que oyó un teléfono en la cuenta del taller, y quién pagó si el correo no lo decía');
select is(pg_temp.pays(70),pg_temp.k(40),'el aviso confirmado dice qué pago es');
select is(pg_temp.pays(71),null,'el que el ERP creyó ya anotado no: eso lo decide el motor');
select is((select (n->>'bank_day')::date from now_said where n->>'id'=pg_temp.k(83)::text),
  public.transfer_bank_day_internal((now() at time zone 'America/Santiago')::date-5+time '10:00'),'lo del teléfono lleva el día del banco igual');
select isnt((select public.bank_digest_internal(public.get_bank_autopilot_facts_v1(pg_temp.k(10)))),(select public.bank_digest_internal(j) from facts),
  'confirmar cambia la lectura: lo decidido antes se vuelve a pensar');

set local session_replication_role = replica;
update public.bank_notice_payments set state='noted',invoice_id=pg_temp.k(30),payment_id=pg_temp.k(40),told=null where id=pg_temp.k(84);
update public.bank_notice_payments set reason='not_a_sale',payment_id=null where id=pg_temp.k(81);
set local session_replication_role = origin;
select is(pg_temp.who(),'Todavía sirve, Persona Inventada, Sólo Del Teléfono, Plata De La Persona, Dicho Por Teléfono',
  'la que se confirmó sí es del taller, y la que alguien dijo que no es una venta ya no va');
select is(pg_temp.pays(84),pg_temp.k(40),'con su pago');

set local session_replication_role = replica;
update public.sales_payments set deleted_at=now() where id=pg_temp.k(40);
set local session_replication_role = origin;
select is((select count(*) from now_said where n ? 'payment_id'),0::bigint,'el pago que alguien deshizo ya no es de ningún aviso');
select * from finish();
rollback;
