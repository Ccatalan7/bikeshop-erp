begin;
set local timezone = 'UTC';
select set_config('request.jwt.claims','{}',true);
select set_config('request.jwt.claim.sub','',true);
select no_plan();

create function pg_temp.k(n integer) returns uuid language sql immutable as $$
  select ('bbb04100-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid
$$;
create function pg_temp.act_as(n integer) returns void language sql as $$
  select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.k(n),'role','authenticated')::text,true);
  select set_config('request.jwt.claim.sub',pg_temp.k(n)::text,true);
$$;

-- Sólo las condiciones iniciales. Importar, conciliar y corregir pasan por
-- los comandos y disparadores reales.
set local session_replication_role = replica;
insert into public.tenants(id,shop_name,timezone)
values (pg_temp.k(1),'Prueba de banco','America/Santiago'),(pg_temp.k(101),'Otro taller','America/Santiago');
insert into auth.users(id,aud,role,email,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
select pg_temp.k(n),'authenticated','authenticated','contabilidad-'||n||'@example.invalid',
       '{"account_type":"erp_staff"}'::jsonb,'{}'::jsonb,now(),now()
  from (values (2),(102)) ids(n);
insert into public.user_profiles(id,user_id,tenant_id,role,permissions,is_active)
select pg_temp.k(n+1),pg_temp.k(n),pg_temp.k(n-1),'accountant','{"access_accounting":true}'::jsonb,true
  from (values (2),(102)) ids(n);
insert into public.accounts(id,tenant_id,code,name,type,category,is_active) values
  (pg_temp.k(10),pg_temp.k(1),'1110','Banco','asset','currentAsset',true),
  (pg_temp.k(11),pg_temp.k(1),'2105','Gastos por pagar','liability','currentLiability',true),
  (pg_temp.k(12),pg_temp.k(1),'6190','Gastos generales','expense','operatingExpense',true),
  (pg_temp.k(13),pg_temp.k(1),'1140-POS','Puente','asset','currentAsset',true),
  (pg_temp.k(14),pg_temp.k(1),'6601-POS','Comisiones','expense','financialExpense',true);
insert into public.payment_terminal_profiles(id,tenant_id,provider_code,provider_name,terminal_name,
  clearing_account_id,commission_expense_account_id,settlement_account_id,descriptor_patterns)
values (pg_temp.k(20),pg_temp.k(1),'transbank','Operador','Local',pg_temp.k(13),pg_temp.k(14),
  pg_temp.k(10),array['terminal']);
insert into public.payment_methods(id,tenant_id,code,name,account_id,is_active,settlement_provider,
  payment_instrument,usage_scope,terminal_profile_id,default_tax_treatment) values
  (pg_temp.k(21),pg_temp.k(1),'transfer','Transferencia',pg_temp.k(10),true,'none','unknown','both',null,'no_tax'),
  (pg_temp.k(22),pg_temp.k(1),'card_debit','Débito',pg_temp.k(13),true,'transbank','debit','inbound',pg_temp.k(20),'no_tax'),
  (pg_temp.k(23),pg_temp.k(1),'card_credit','Crédito',pg_temp.k(13),true,'transbank','credit','inbound',pg_temp.k(20),'no_tax');
insert into public.sales_invoices(id,tenant_id,invoice_number,customer_name,status,source,subtotal,
  net_amount,iva_amount,total,paid_amount,balance,tax_treatment)
select pg_temp.k(n),pg_temp.k(1),'FV-'||n,'Cliente','paid','pos',amount,amount,0,amount,amount,0,'no_tax'
  from (values (30,6400),(31,10000),(32,30000)) invoices(n,amount);
insert into public.sales_payments(id,tenant_id,invoice_id,payment_method_id,idempotency_key,amount,date,reference)
select pg_temp.k(n+10),pg_temp.k(1),pg_temp.k(n),pg_temp.k(n-9),'pago-'||n,amount,now() - interval '1 day','Prueba'
  from (values (30,6400),(31,10000),(32,30000)) payments(n,amount);
insert into public.payment_terminal_terms(tenant_id,terminal_profile_id,payment_method_id,instrument,
    commission_rate_bps,commission_vat_bps,settlement_business_days,effective_from) values
  (pg_temp.k(1),pg_temp.k(20),pg_temp.k(22),'debit',100,1900,2,'2024-10-01'),
  (pg_temp.k(1),pg_temp.k(20),pg_temp.k(23),'credit',200,1900,3,'2024-10-01');
insert into public.mail_mailboxes(id,tenant_id,provider,address,is_active)
 values(pg_temp.k(65),pg_temp.k(1),'gmail','finanzas@example.invalid',true);
insert into public.mail_messages(id,tenant_id,mailbox_id,provider_message_id,direction,from_address,
  received_at,kind,has_attachments,attachments)
select pg_temp.k(n),pg_temp.k(1),pg_temp.k(65),'correo-'||n,'in',
 case when n=76 then 'otro@example.invalid' else 'banco@example.invalid' end,
 now()-interval '1 day','statement',n<78,
 '[{"attachment_id":"adjunto","filename":"cartola.pdf","mime_type":"application/pdf"}]'
 from generate_series(70,79) n;
create function pg_temp.day() returns date language sql stable as $$
 select public.tenant_business_date(pg_temp.k(1),now())-1
$$;
insert into public.bank_statement_imports(tenant_id,erp_account_id,file_sha256,source_metadata,created_by,status)
values(pg_temp.k(1),pg_temp.k(10),repeat('9',64),jsonb_build_object('opening_balance',12000,'closing_balance',12000,
 'account_ending','4321','period_from',pg_temp.day()-2,'period_to',pg_temp.day()-1,
 'mail_message_id',pg_temp.k(70)),pg_temp.k(2),'reconciled');
insert into public.bank_reconciliation_rules(id,tenant_id,pattern,direction,action,account_id,description,created_by)
values(pg_temp.k(50),pg_temp.k(1),'servicio','debit','create_expense',pg_temp.k(12),'Servicio',pg_temp.k(2)),
      (pg_temp.k(51),pg_temp.k(1),'mensual','credit','post_journal',pg_temp.k(11),'Abono mensual',pg_temp.k(2));
insert into public.journal_entries(id,tenant_id,entry_date,description,status,total_debit,total_credit,entry_number)
 values (pg_temp.k(91),pg_temp.k(1),pg_temp.day()-3,'Ventas con tarjeta','posted',24000,24000,'AC-00120');
insert into public.journal_lines(tenant_id,entry_id,account_id,debit_amount,credit_amount)
 values(pg_temp.k(1),pg_temp.k(91),pg_temp.k(13),24000,0),(pg_temp.k(1),pg_temp.k(91),pg_temp.k(11),0,24000);
set local session_replication_role = origin;

-- Sólo la cola local. Ningún envío HTTP. La fila la pone la migración y una
-- copia que trae sólo la estructura de producción no la tiene.
insert into public.bank_autopilot_runtime(endpoint,enabled) values(null,true)
 on conflict(singleton) do update set endpoint=null,enabled=true;
create function pg_temp.mode(m text) returns void language sql as $$
  insert into public.company_settings(tenant_id,key,value) values(pg_temp.k(1),'bank_autopilot_mode',m)
   on conflict(tenant_id,key) do update set value=excluded.value
$$;
create function pg_temp.pdf() returns jsonb language sql stable as $$
  select jsonb_build_object('file_sha256',repeat('b',64),'account_fingerprint',repeat('a',64),
    'source_metadata',jsonb_build_object('period_from',pg_temp.day(),'period_to',pg_temp.day(),
      'account_ending','4321','opening_balance',12000,'closing_balance',28700),
    'rows',jsonb_agg(jsonb_build_object('source_row_id','mov-'||n,'ordinal',n,'booking_date',pg_temp.day(),
       'description',case when n=4 then 'Abono' else label end,'normalized_description',lower(label),'direction',dir,'amount',amount,
       'balance',balance,'source_page',1,'source_line_start',n,'source_line_end',n,
       'warning_codes','[]'::jsonb,'fingerprint',repeat(n::text,64)) order by n))
  from (values (1,'Transferencia Cliente','credit',6400,18400),(2,'Servicio','debit',2300,16100),
       (3,'Abono mensual','credit',1700,17800),(4,'Abono terminal','credit',10000,27800),
       (5,'Otro movimiento','credit',900,28700)) x(n,label,dir,amount,balance)
$$;

create function pg_temp.ticket(n integer,m text) returns uuid language plpgsql as $$
declare job uuid;
begin
  insert into public.bank_autopilot_jobs(tenant_id,account_id,message_id,mode,reason)
    values(pg_temp.k(1),case when n is null then pg_temp.k(10) end,
           case when n is not null then pg_temp.k(n) end,m,'test') on conflict do nothing returning id into job;
  if job is null then select id into job from public.bank_autopilot_jobs where tenant_id=pg_temp.k(1)
    and message_id is not distinct from pg_temp.k(n) and mode=m and state='pending' limit 1; end if;
  update public.bank_autopilot_jobs set state='sent',attempts=1,lease_until=now()+interval '3 minutes',
    token_hash=encode(extensions.digest(repeat('1',64),'sha256'),'hex') where id=job;
  return job;
end $$;
create function pg_temp.claim(job uuid) returns jsonb language sql as $$
  select public.claim_bank_autopilot_v1(job,repeat('1',64))
$$;
create function pg_temp.readmail(n integer,m text,s jsonb) returns jsonb language plpgsql as $$
declare job uuid:=pg_temp.ticket(n,m); lease jsonb:=pg_temp.claim(job);
begin
  return public.read_bank_autopilot_v1(job,(lease->>'lease_id')::uuid,s)||
   jsonb_build_object('job',job,'lease',lease->>'lease_id');
end $$;
create function pg_temp.bankstate() returns jsonb language sql stable as $$
  select jsonb_build_array(
    (select count(*) from public.bank_statement_imports),(select count(*) from public.bank_statement_rows),
    (select sum(amount) from public.bank_statement_rows),(select count(*) from public.bank_reconciliation_sessions),
    (select count(*) from public.bank_reconciliation_allocations),(select sum(bank_amount) from public.bank_reconciliation_allocations),
    (select count(*) from public.bank_reconciliation_row_decisions),(select count(*) from public.bank_reconciliation_operations),
    (select count(*) from public.journal_entries),(select count(*) from public.journal_lines),
    (select sum(total_debit+total_credit) from public.journal_entries),
    (select count(*) from public.expenses),(select sum(total_amount) from public.expenses),
    (select count(*) from public.expense_payments),(select sum(amount) from public.expense_payments),
    (select count(*) from public.document_sequences),(select sum(last_number) from public.document_sequences),
    (select jsonb_agg(to_jsonb(n) order by n.id) from public.document_sequences n),
    (select jsonb_build_array(s.last_value,s.is_called) from public.expense_number_seq s),
    (select count(*) from public.bank_questions),(select count(*) from public.agent_today_items),
    (select count(*) from public.purchase_payments))
$$;
select is(public.bank_mode_internal(pg_temp.k(1)),'off','sin interruptor');
select is(public.bank_clock_internal(),0,'apagado no despacha');
select is((select count(*) from public.bank_autopilot_jobs),0::bigint,'sin trabajo');
select ok(not has_function_privilege('authenticated','public.claim_bank_autopilot_v1(uuid,text)','execute')
 and not has_function_privilege('anon','public.claim_bank_autopilot_v1(uuid,text)','execute')
 and not has_function_privilege('service_role','private.apply_bank_reconciliation_actions_without_terminal_settlements(uuid,uuid,uuid,bigint,text,jsonb)','execute'),
 'solo la función puede canjear, nadie recibe el núcleo');
select throws_ok($$select public.apply_bank_autopilot_v1(pg_temp.k(90),pg_temp.k(91),'','{}','test')$$,
 '42501','bank_lease_invalid','sin boleto');
select pg_temp.mode('shadow');
create temp table before_run as select pg_temp.bankstate() s;
create temp table shadow as select pg_temp.readmail(71,'shadow',pg_temp.pdf()) as j;
select is(jsonb_array_length(j#>'{facts,rows}'),5,'lectura y hechos en sombra') from shadow;
select is(pg_temp.bankstate(),s,'la lectura se revierte también') from before_run;
select is(pg_temp.claim((j->>'job')::uuid),null::jsonb,'boleto de un uso') from shadow;


-- La forma emitida por decide al pasar estos mismos hechos por el compilado.
create function pg_temp.decide(j jsonb) returns jsonb language sql as $$
 with r as (select (x->>'ordinal')::int n,x->>'id' id from jsonb_array_elements(j#>'{facts,rows}') x)
 select jsonb_build_object('decisions',jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
   'row_id',id,'evidence',case n when 1 then 'Venta FV-30 · única por ese monto, mismo día'
     when 2 then 'Regla «servicio»' when 3 then 'Regla «mensual»' else 'Sale de Tarjetas por recibir' end,
   'kind',case n when 1 then 'operation' when 4 then 'cardDeposit' else 'rule' end,
   'rule_id',case n when 2 then pg_temp.k(50) when 3 then pg_temp.k(51) end,
   'action',jsonb_build_object('row_id',id)||case n
   when 1 then jsonb_build_object('action','associate_existing','allocations',jsonb_build_array(
     jsonb_build_object('row_id',id,'target_kind','sales_payment','target_id',pg_temp.k(40),
       'bank_amount',6400,'target_amount',6400,'match_kind','direct','confidence','high','provider','none','instrument','unknown')))
   when 2 then jsonb_build_object('action','create_expense','expense',jsonb_build_object(
     'account_id',pg_temp.k(12),'description','Servicio','payment_method_id',pg_temp.k(21)))
   else jsonb_build_object('action','post_journal','journal',jsonb_build_object('counterpart_account_id',
     case n when 3 then pg_temp.k(11) else pg_temp.k(13) end,'description',case n when 3 then 'Abono mensual' else 'Abono de tarjetas' end))
   end)) order by n) filter(where n<5),
   'questions',jsonb_agg(jsonb_build_object('row_id',id,'reason','nothingRegistered','title','Otro movimiento',
     'detail','Sin venta por este monto','options','[]'::jsonb)) filter(where n=5)) from r
$$;
create function pg_temp.apply(j jsonb,result jsonb) returns jsonb language sql as $$
 select public.apply_bank_autopilot_v1((j->>'job')::uuid,(j->>'lease')::uuid,j->>'facts_hash',result,'test')
$$;
create temp table dry as select pg_temp.apply(j,pg_temp.decide(j)) receipt from shadow;
select diag(receipt::text) from dry;
select is((receipt->>'closed')::int,4,'sombra llega al libro, incluidas las dos reglas y tarjetas') from dry;
select ok((select accepted and closed=4 and asked=1 and result#>>'{decisions,1,evidence}'='Regla «servicio»'
 from public.bank_autopilot_looks where mode='shadow'),'queda lo que vio y aceptó la base');
select is(pg_temp.bankstate(),s,'sin cambios en libro, compras, números, preguntas, importación ni sesión') from before_run;
select is((select count(*) from public.agent_today_bank_internal(pg_temp.k(1),null,now())),0::bigint,'sin actor no hay banco');
select pg_temp.mode('on');
select is(pg_temp.readmail(72,'on',jsonb_set(pg_temp.pdf(),'{rows,2,balance}','17801'))->>'code','reader_balance','un peso no pasa');
select is(pg_temp.readmail(73,'on',jsonb_set(pg_temp.pdf(),'{source_metadata,account_ending}','"0000"'))->>'code',
 'account_ambiguous','cuenta sin historia');
select is(pg_temp.readmail(76,'on',pg_temp.pdf())->>'code','sender_unknown','otro remitente');
select is(pg_temp.readmail(74,'on',jsonb_set(jsonb_set(jsonb_set(pg_temp.pdf(),'{file_sha256}',to_jsonb(repeat('f',64))),'{rows}','[]'),
 '{source_metadata,opening_balance}','28700'))->>'code','previous_missing','espera la anterior');
select ok((select state='pending' and due_at>now() from public.bank_autopilot_jobs where message_id=pg_temp.k(74)),'espera sin agotar intentos');
create temp table live as select pg_temp.readmail(71,'on',pg_temp.pdf()) as j;
create temp table written as select pg_temp.apply(j,pg_temp.decide(j)) receipt from live;
select diag(receipt::text) from written;
select is((receipt->>'closed')::int,4,'on cierra lo mismo que sombra') from written;
select is((select count(*) from public.bank_reconciliation_row_decisions where automatic and disposition='reconciled'
 and decided_by is null and evidence<>'' and look_id is not null),4::bigint,'autor, dato y mirada');
select is((select count(*) from public.bank_reconciliation_allocations where automatic and created_by is null),4::bigint,'asignaciones automáticas');
select is((select count(*) from public.bank_reconciliation_row_decisions where rule_id is not null),2::bigint,'reglas identificables');
select ok(exists(select from public.bank_reconciliation_row_decisions d join public.bank_statement_rows r on r.id=d.row_id
  where d.close_kind='cardDeposit' and r.description='Abono' and r.normalized_description='abono terminal'),
 'el descriptor de la terminal se comprueba con el texto normalizado');
select is((select count(*) from public.bank_questions),1::bigint,'una duda guardada');

select is((select count(*) from public.bank_reconciliation_operations where automatic and created_by is null),
 2::bigint,'se guardan importación y aplicación con autor nulo y marca explícita');
select is((select count(*) from public.bank_statement_imports where automatic and created_by is null),
 1::bigint,'importación sin persona ficticia');
select pg_temp.act_as(2);
select is((select count(*) from public.agent_today_bank_internal(pg_temp.k(1),pg_temp.k(2),now())
 where kind='bank_closed' and data#>>'{closed,rule}'='2' and data->>'pending'='1'),1::bigint,'Hoy resume el cierre');
select is((select count(*) from public.agent_today_bank_internal(pg_temp.k(1),pg_temp.k(2),now())
 where kind='bank_question' and audience='owner'),1::bigint,'Hoy muestra la duda sin duplicar');
select ok(exists(select from jsonb_array_elements(public.agent_today_list_internal(pg_temp.k(1),pg_temp.k(2),now())) x
 where x->>'kind'='bank_question'),'Hoy integra la fuente de banco');
select is((select count(*) from public.agent_today_bank_internal(pg_temp.k(1),pg_temp.k(2),now())
 where kind='bank_unread'),3::bigint,'cartolas por revisar, sin incluir la que espera');
select is(public.agent_today_title_internal('bank_closed','{"title":"Cartola leída"}'),'Cartola leída','título');
select is(public.agent_today_line_internal('bank_question','{"title":"Taller","detail":"Sin compra"}',now(),'UTC'),
 'Taller · Sin compra','línea de duda');

create function pg_temp.imp() returns uuid language sql stable as $$
 select id from public.bank_statement_imports where automatic and file_sha256=repeat('b',64)
$$;
create function pg_temp.rid(n integer) returns uuid language sql stable as $$
 select id from public.bank_statement_rows where import_id=pg_temp.imp() and ordinal=n
$$;
select is(jsonb_array_length(public.get_bank_autopilot_v1(array[pg_temp.imp()])->'rows'),5,'información de pantalla por fila');
select is(public.get_bank_autopilot_v1(array[pg_temp.imp()])#>>'{rows,0,can_undo}','true','muestra deshacer');
select is(public.get_bank_autopilot_v1(array[pg_temp.imp()])#>>'{rows,4,question,reason}','nothingRegistered','muestra la pregunta');
select is(public.get_bank_autopilot_v1(array[pg_temp.imp()])->'automatic_imports',jsonb_build_array(pg_temp.imp()),
 'dice que la cartola la trajo el correo');
select is(public.get_bank_autopilot_v1(array[(select id from public.bank_statement_imports where file_sha256=repeat('9',64))])->'automatic_imports',
 '[]'::jsonb,'una cartola subida por una persona no es automática');
select is(public.get_bank_autopilot_v1(array[pg_temp.imp()])#>'{rows,0}'->>'undone_by_name',null,'nadie la ha deshecho');
create temp table alone as
 select count(*) filter (where d.automatic and d.disposition='reconciled') as n,count(*) as moves
  from public.bank_statement_rows r left join public.bank_reconciliation_row_decisions d on d.row_id=r.id
  where r.import_id=pg_temp.imp();
select cmp_ok((select n from alone),'>',0::bigint,'la cartola cerró algo sola');
select is((select (x->>'automatic_count')::bigint from jsonb_array_elements(
   public.list_bank_reconciliation_sessions_v1(pg_temp.k(10))) x
  where x->>'session_id'=(select session_id::text from public.bank_statement_imports where id=pg_temp.imp())),
 (select n from alone),'la lista dice cuántos cerró solo');
select is((select x->>'automatic' from jsonb_array_elements(
   public.list_bank_reconciliation_sessions_v1(pg_temp.k(10))) x
  where x->>'session_id'=(select session_id::text from public.bank_statement_imports where id=pg_temp.imp())),
 'true','y que nadie la subió');
create temp table comparison as select public.check_bank_statement_v1(pg_temp.imp()) as id;
update public.bank_autopilot_jobs set state='sent',attempts=1,token_hash=encode(extensions.digest(repeat('1',64),'sha256'),'hex'),
 lease_until=clock_timestamp()+interval '3 minutes' where id=(select id from comparison);
create temp table checked as select pg_temp.bankstate() as s;
select public.read_bank_autopilot_v1(id,(pg_temp.claim(id)->>'lease_id')::uuid,pg_temp.pdf()) from comparison;
select ok((select checked_equal from public.bank_autopilot_jobs where mode='check'),'comprobación por huellas');
select is(public.get_bank_statement_check_v1(id)->>'equal','true','la persona puede ver la comparación') from comparison;
create temp table unequal as select public.check_bank_statement_v1(pg_temp.imp()) as id;
update public.bank_autopilot_jobs set state='sent',attempts=1,token_hash=encode(extensions.digest(repeat('1',64),'sha256'),'hex'),
 lease_until=clock_timestamp()+interval '3 minutes' where id=(select id from unequal);
select public.read_bank_autopilot_v1(id,(pg_temp.claim(id)->>'lease_id')::uuid,
 jsonb_set(pg_temp.pdf(),'{rows,2,fingerprint}',to_jsonb(repeat('7',64)))) from unequal;
select is(public.get_bank_statement_check_v1(id)->>'equal','false','basta una huella distinta') from unequal;
select is(pg_temp.bankstate(),s,'comprobación no toca el libro') from checked;
select is(pg_temp.readmail(75,'on',pg_temp.pdf())->>'done','true','otro correo con el mismo PDF');
select is(pg_temp.bankstate(),s,'un solo efecto por archivo') from checked;
select is(public.bank_statement_valid_internal(jsonb_set(jsonb_set(pg_temp.pdf(),'{rows}','[]'),
 '{source_metadata,opening_balance}','28700')),true,'sin movimientos y saldos iguales');
select is(public.bank_statement_valid_internal(jsonb_set(pg_temp.pdf(),'{rows}','[]')),false,'sin movimientos y saldos distintos');
select ok(not public.bank_statement_valid_internal(jsonb_set(pg_temp.pdf(),'{rows,0,warning_codes}','["lector"]')),
 'un aviso impide importar');
select pg_temp.act_as(102);
insert into public.company_settings(tenant_id,key,value) values(pg_temp.k(101),'bank_autopilot_mode','on');
select throws_ok($$select public.get_bank_autopilot_v1(array[pg_temp.imp()])$$,
 '42501','bank_statement_import_not_accessible','otro taller no ve la cartola');
select ok(not exists(select from public.agent_today_bank_internal(pg_temp.k(1),pg_temp.k(102),now())),
 'otro taller no ve la fuente');
select is(public.answer_bank_question_v1(pg_temp.rid(5),0,'v','otra')->>'stale','true','otro taller no obtiene ni aplica la opción');
select pg_temp.act_as(2);
set local session_replication_role = replica;
update public.user_profiles set role='mechanic',permissions='{}' where user_id=pg_temp.k(2);
set local session_replication_role = origin;
select throws_ok($$select public.answer_bank_question_v1(pg_temp.rid(5),0,'v','ajena')$$,
 '42501','accounting_access_required','sin permiso no responde');
select throws_ok($$select pg_temp.mode('off')$$,'42501','accounting_access_required',
 'el permiso genérico para ajustes no da acceso al interruptor contable');
select ok(not exists(select from public.agent_today_bank_internal(pg_temp.k(1),pg_temp.k(2),now())),
 'sin permiso no ve nada');
set local session_replication_role = replica;
update public.user_profiles set role='accountant' where user_id=pg_temp.k(2);
set local session_replication_role = origin;

-- Dos lecturas llegan antes de que el humano guarde. El escritor debe volver
-- a mirar aunque sólo haya cambiado la versión de una regla.
create function pg_temp.look() returns jsonb language plpgsql as $$
declare job uuid:=pg_temp.ticket(null,'on'); lease jsonb:=pg_temp.claim(job);
begin
  return lease||jsonb_build_object('job',job,'lease',lease->>'lease_id');
end $$;
create temp table racing as select pg_temp.look() j from generate_series(1,2);
select public.save_bank_reconciliation_rule_v1('otro movimiento','credit','post_journal',pg_temp.k(11),'Ajuste');
select is(pg_temp.apply(j,'{"decisions":[],"questions":[]}')->>'retry','true','hechos nuevos requieren otra mirada') from racing;
select is((select count(*) from public.bank_autopilot_jobs where message_id is null and state='pending'),1::bigint,'revisión pendiente única');
select is(pg_temp.bankstate(),s,'ninguna escribe con hechos viejos') from checked;
create temp table asking as select pg_temp.look() j;
select is(pg_temp.apply(j,jsonb_build_object('decisions','[]'::jsonb,'questions',
  jsonb_build_array(jsonb_build_object('row_id',pg_temp.rid(5),'title','Otro movimiento','detail','Dos anteriores',
   'options',jsonb_build_array(jsonb_build_object('label','Siempre',
    'action',jsonb_build_object('action','post_journal','row_id',pg_temp.rid(5),
      'journal',jsonb_build_object('counterpart_account_id',pg_temp.k(11),'description','Ajuste')),
    'rule',jsonb_build_object('pattern','otro','direction','credit','action','post_journal',
      'account_id',pg_temp.k(11),'description','Ajuste')))))))->>'asked','1','actualiza la pregunta') from asking;
select is(public.answer_bank_question_v1(pg_temp.rid(5),0,'vieja','rechazada')#>>'{question,options,0,label}',
 'Siempre','versión vieja devuelve la pregunta nueva');
select ok(not exists(select from public.agent_today_bank_internal(pg_temp.k(1),pg_temp.k(2),now())
 where kind='bank_question' and (data#>'{options,0}') ?| array['action','rule']),'las acciones no se exponen');
-- El resto del taller sigue registrando cosas entre la mirada y el toque.
create temp table prior_q as select * from public.bank_questions where row_id=pg_temp.rid(5);
select public.save_bank_reconciliation_rule_v1('tercero','credit','post_journal',pg_temp.k(11),'Sin relación');
select pg_temp.apply(pg_temp.look(),jsonb_build_object('questions',jsonb_build_array(question||'{"reason":"test"}'),
  'decisions','[]'::jsonb)) from prior_q;
select is((select version from prior_q),(select version from public.bank_questions where row_id=pg_temp.rid(5)),
 'ni otra regla ni el código de diagnóstico cambian la versión');
select pg_temp.apply(pg_temp.look(),jsonb_build_object('questions',jsonb_build_array(
  jsonb_set(question,'{options,0,action,journal,description}','"Otra acción"')), 'decisions','[]'::jsonb)) from prior_q;
select isnt((select version from prior_q),(select version from public.bank_questions where row_id=pg_temp.rid(5)),
 'la misma etiqueta con otra acción sí cambia la versión');
select public.save_bank_reconciliation_rule_v1('cuarto','credit','post_journal',pg_temp.k(11),'Otro ajuste');
-- Entre la pregunta y el toque, otra persona registra ese mismo abono.
set local session_replication_role = replica;
insert into public.sales_payments(id,tenant_id,invoice_id,payment_method_id,idempotency_key,amount,date,reference,created_at)
 values(pg_temp.k(89),pg_temp.k(1),pg_temp.k(30),pg_temp.k(21),'pago-paralelo',900,now(),'Prueba',clock_timestamp());
set local session_replication_role = origin;
select is(public.answer_bank_question_v1(row_id,0,version,'respuesta'),'{"stale":true,"question":null}'::jsonb,
 'no se crea de nuevo lo que alguien acaba de registrar') from public.bank_questions where row_id=pg_temp.rid(5);
select ok(not exists(select from public.bank_reconciliation_rules where pattern='otro')
 and not exists(select from public.bank_reconciliation_row_decisions where row_id=pg_temp.rid(5) and disposition='reconciled')
 and exists(select from public.bank_autopilot_jobs where account_id=pg_temp.k(10) and message_id is null and state in ('pending','sent')),
 'tampoco queda la regla, y se vuelve a mirar');
set local session_replication_role = replica;
delete from public.sales_payments where id=pg_temp.k(89);
set local session_replication_role = origin;
create temp table answered as select public.answer_bank_question_v1(row_id,0,version,'respuesta') as receipt
 from public.bank_questions where row_id=pg_temp.rid(5);
select is(public.answer_bank_question_v1(pg_temp.rid(5),0,'vieja','respuesta'),receipt,'la llave devuelve el recibo') from answered;
select ok(exists(select from public.bank_reconciliation_rules where pattern='otro') and
 exists(select from public.bank_reconciliation_row_decisions where row_id=pg_temp.rid(5) and not automatic and disposition='reconciled'),
 'regla y respuesta humana aplicadas juntas');
set local session_replication_role = replica;
update public.sales_payments set amount=6500 where id=pg_temp.k(40);
set local session_replication_role = origin;
select ok(exists (select from public.agent_today_bank_internal(pg_temp.k(1),pg_temp.k(2),now())
 where kind='bank_question' and data->>'reason'='target_changed' and data->>'row_id'=pg_temp.rid(1)::text),
 'la operación cambió, aviso sin alterar la asociación');
set local session_replication_role = replica;
update public.bank_statement_rows set booking_date=pg_temp.day()-119 where id=pg_temp.rid(1);
set local session_replication_role = origin;
select ok(not exists(select from public.bank_questions_internal(pg_temp.k(1)) q where q->>'reason'='target_changed'),
 'Hoy omite cambios de una operación fuera de los 120 días');
set local session_replication_role = replica;
update public.bank_statement_rows set booking_date=pg_temp.day()-118 where id=pg_temp.rid(1);
set local session_replication_role = origin;
select ok(exists(select from public.bank_questions_internal(pg_temp.k(1)) q where q->>'reason'='target_changed'),
 'incluye el primer día de los 120');
set local session_replication_role = replica;
update public.bank_statement_rows set booking_date=pg_temp.day() where id=pg_temp.rid(1);
set local session_replication_role = origin;
select public.undo_bank_reconciliation_v1(pg_temp.rid(1),'Cambió el pago','deshacer-1');
select is(public.get_bank_autopilot_v1(array[pg_temp.imp()])#>>'{rows,0,undone}','true','se muestra la anulación del cierre automático');
select is(public.get_bank_autopilot_v1(array[pg_temp.imp()])#>>'{rows,0,undone_by_name}',
 public.erp_actor_display_name(pg_temp.k(2),pg_temp.k(1)),'con el nombre de quien la hizo');
select is((public.get_bank_autopilot_v1(array[pg_temp.imp()])#>>'{rows,0,undone_at}')::timestamptz,
 (select max(created_at) from public.bank_reconciliation_undos where tenant_id=pg_temp.k(1) and row_id=pg_temp.rid(1)),
 'y cuándo fue');
select is((select (x->>'automatic_count')::bigint from jsonb_array_elements(
   public.list_bank_reconciliation_sessions_v1(pg_temp.k(10))) x
  where x->>'session_id'=(select session_id::text from public.bank_statement_imports where id=pg_temp.imp())),
 (select count(*) from public.bank_statement_rows r join public.bank_reconciliation_row_decisions d on d.row_id=r.id
   where r.import_id=pg_temp.imp() and d.automatic and d.disposition='reconciled'),'lo deshecho deja de contarse');
select is(public.get_bank_autopilot_facts_v1(pg_temp.k(10))#>>'{rows,0,held_by_person}','true','el motor respeta lo deshecho');

-- El reloj no necesita ni simula una sesión.
select set_config('request.jwt.claims','{}',true);
select set_config('request.jwt.claim.sub','',true);
create temp table expired as select pg_temp.ticket(77,'on') job;
update public.bank_autopilot_jobs set lease_until=now()-interval '1 minute' where id=(select job from expired);
select is(pg_temp.claim(job),null::jsonb,'boleto vencido') from expired;
select public.bank_clock_internal();
select ok((select state='pending' and due_at>=now()+interval '5 min' and attempts=1 from public.bank_autopilot_jobs
  where id=(select job from expired)),'primer fallo espera cinco minutos');
update public.bank_autopilot_jobs set state='running',attempts=2,lease_id=pg_temp.k(97),lease_until=now()-interval '1 minute'
 where id=(select job from expired);
select public.bank_clock_internal();
select ok((select state='pending' and due_at>=now()+interval '30 min' and attempts=2 from public.bank_autopilot_jobs
  where id=(select job from expired)),'segundo fallo espera media hora');
update public.bank_autopilot_jobs set state='running',attempts=3,lease_id=pg_temp.k(97),lease_until=now()-interval '1 minute'
 where id=(select job from expired);
select public.bank_clock_internal();
select is((select state from public.bank_autopilot_jobs where id=(select job from expired)),'failed','tres intentos');
create temp table superseded as select pg_temp.ticket(null,'on') job;
update public.bank_autopilot_jobs set lease_until=now()-interval '1 minute' where id=(select job from superseded);
select public.bank_request_look_internal(pg_temp.k(1),pg_temp.k(10),'rule');
select public.bank_clock_internal();
select is((select state from public.bank_autopilot_jobs where id=(select job from superseded)),'cancelled',
  'un arriendo vencido no pisa otra mirada pendiente ni frena el reloj');
update public.mail_messages set has_attachments=true where id=pg_temp.k(78);
update public.mail_messages set has_attachments=true where id=pg_temp.k(78);
select is((select count(*) from public.bank_autopilot_jobs where message_id=pg_temp.k(78)),1::bigint,
 'el disparador agenda una sola vez cada correo');
update public.bank_reconciliation_sessions set revision=revision+1,updated_by=pg_temp.k(2),updated_at=now()
 where tenant_id=pg_temp.k(1);
select is(pg_temp.look()->>'code','busy','un cambio reciente en la conciliación frena la mirada');
update public.bank_reconciliation_sessions set updated_at=now()-interval '21 minutes';
update public.bank_autopilot_jobs set created_at=clock_timestamp()-interval '49 hours'
 where message_id=pg_temp.k(74);
select is(pg_temp.readmail(74,'on',jsonb_set(jsonb_set(jsonb_set(pg_temp.pdf(),'{file_sha256}',to_jsonb(repeat('f',64))),'{rows}','[]'),
  '{source_metadata,opening_balance}','28700'))->>'retry','false','la espera termina a las 48 horas');
select is((select state from public.bank_autopilot_jobs where message_id=pg_temp.k(74)),'failed','pasa a persona');
-- Otra cartola, esta vez de una sola fila con regla. Miradas intercaladas,
-- misma huella de partida, una sola contabilización.
create function pg_temp.later() returns jsonb language sql stable as $$
  select jsonb_build_object('file_sha256',repeat('c',64),'account_fingerprint',repeat('a',64),
    'source_metadata',jsonb_build_object('period_from',pg_temp.day()+1,'period_to',pg_temp.day()+1,
      'account_ending','4321','opening_balance',28700,'closing_balance',29900),
    'rows',jsonb_build_array(jsonb_build_object('source_row_id','nueva','ordinal',1,'booking_date',pg_temp.day()+1,
       'description','Mensual','normalized_description','mensual','direction','credit','amount',1200,
       'balance',29900,'source_page',1,'source_line_start',1,'source_line_end',1,
       'warning_codes','[]'::jsonb,'fingerprint',repeat('e',64))))
$$;
create temp table fresh as select pg_temp.readmail(78,'on',pg_temp.later()) j;
create temp table concurrent as select pg_temp.look() j;
select is((select j->>'facts_hash' from fresh),(select j->>'facts_hash' from concurrent),'dos miradas partieron de los mismos hechos');
create function pg_temp.one_rule() returns jsonb language sql stable as $$
 select jsonb_build_object('questions','[]'::jsonb,'decisions',jsonb_build_array(jsonb_build_object('row_id',id,'kind','rule',
   'evidence','Regla «mensual»','rule_id',pg_temp.k(51),'action',jsonb_build_object('row_id',id,'action','post_journal',
    'journal',jsonb_build_object('counterpart_account_id',pg_temp.k(11),'description','Abono mensual')))))
 from public.bank_statement_rows where source_row_id='nueva'
$$;
-- Un resultado alterado sólo se rechaza. No se cambia por otra propuesta.
create function pg_temp.unsafe(change jsonb) returns void language plpgsql as $$
declare x jsonb:=pg_temp.one_rule()#>'{decisions,0}'; l uuid;
begin
  select id into strict l from public.bank_autopilot_looks where mode='shadow';
  perform public.bank_assert_action_internal(pg_temp.k(1),pg_temp.k(10),
      (x->'action')||(x-'action')||jsonb_build_object('look_id',l)||change);
end $$;
select throws_ok(format('select pg_temp.unsafe(%L)',jsonb_build_object('action',cmd)),
 'P0001','bank_automatic_forbidden','el automático rechaza '||cmd)
 from unnest(array['dismiss','split','pay_payroll','create_expense']) cmd;
select throws_ok($$select pg_temp.unsafe('{"rule_id":null}')$$,'P0001','bank_automatic_forbidden','no inventa reglas');
select throws_ok($$select pg_temp.unsafe(jsonb_build_object('journal',jsonb_build_object(
  'counterpart_account_id',pg_temp.k(12))))$$,'P0001','bank_automatic_forbidden','la regla no paga otra cuenta');
select throws_ok($$select pg_temp.unsafe('{"kind":"operation","action":"associate_existing",
 "allocations":[{"target_amount":1199,"bank_amount":1200,"match_kind":"direct"}]}')$$,
 'P0001','bank_automatic_forbidden','no admite ni un peso de diferencia');
select throws_ok($$select pg_temp.unsafe('{"kind":"operation","action":"associate_existing",
 "allocations":[{},{}]}')$$,'P0001','bank_automatic_forbidden','no acepta dos asociaciones');
select throws_ok($$select pg_temp.unsafe('{"kind":"cardDeposit"}')$$,'P0001','bank_automatic_forbidden',
 'un abono sin el respaldo de una terminal no se contabiliza');
select is(pg_temp.apply(j,pg_temp.one_rule())->>'closed','1','la primera aplica') from fresh;
select is(pg_temp.apply(j,pg_temp.one_rule())->>'retry','true','la segunda debe volver a mirar') from concurrent;
select is((select count(*) from public.bank_reconciliation_allocations l join public.bank_statement_rows r on r.id=l.row_id
 where r.source_row_id='nueva'),1::bigint,'un solo asiento asociado');

-- También se deshacen los cierres hechos por un proceso sin sesión.
select pg_temp.act_as(2);
select public.undo_bank_reconciliation_v1(pg_temp.rid(2),'Clasificación','deshacer-2');
select public.undo_bank_reconciliation_v1(pg_temp.rid(3),'Clasificación','deshacer-3');
select public.undo_bank_reconciliation_v1(pg_temp.rid(4),'Clasificación','deshacer-4');
select is((select count(*) from public.bank_reconciliation_undos where decision->>'automatic'='true'),
 4::bigint,'las tres clases automáticas dejan su decisión original');
select ok(not exists(select from public.bank_statement_rows r where r.import_id=pg_temp.imp() and r.ordinal<=4
  and not public.bank_held_internal(pg_temp.k(1),pg_temp.k(10),r)),'ninguna de las deshechas vuelve al motor');
select is((select count(*) from public.expenses where posting_status='void' and payment_status='void'),1::bigint,
  'el gasto que nació sin autor se puede anular');
select is((select sum(debit_amount-credit_amount) from public.journal_lines where account_id=pg_temp.k(13)),
  24000::numeric,'el reverso del abono automático repone la cuenta puente');
select results_eq('select sum(debit),sum(credit) from public.bank_clearing_internal(pg_temp.k(1),pg_temp.k(10))',
  'values (24000::numeric,0::numeric)','un abono deshecho no les quita ventas a los abonos anteriores');
select is((select count(*) from public.bank_reconciliation_row_decisions where disposition='reconciled' and not automatic),
 1::bigint,'el cierre de persona sigue intacto');

-- Una decisión guardada en borrador sigue siendo de quien la tomó.
create temp table extra_import as select public.save_bank_statement_import_v1('borrador',repeat('8',64),
 repeat('a',64),pg_temp.k(10),'{}',jsonb_build_array(jsonb_build_object(
   'source_row_id','persona','ordinal',1,'amount',5500,'booking_date',pg_temp.day(),'direction','credit',
   'description','Mensual','normalized_description','mensual','fingerprint',repeat('8',64),
   'source_page',1,'source_line_start',1,'source_line_end',1))) receipt;
create temp table extra_session as select public.open_bank_reconciliation_session_v1(pg_temp.k(10),
  array[(receipt->>'import_id')::uuid]) s from extra_import;
select public.save_bank_reconciliation_session_draft_v1((s->>'session_id')::uuid,(s->>'revision')::bigint,
  jsonb_build_object('version',1,'rows',jsonb_build_object(repeat('8',64)||':persona',
    '{"resolution":{"action":"classifyAccount"}}'::jsonb))) from extra_session;
update public.bank_reconciliation_sessions set updated_at=now()-interval '25 minutes';
select ok(not public.bank_busy_internal(pg_temp.k(1),pg_temp.k(10)) and exists (
  select from jsonb_array_elements(public.get_bank_autopilot_facts_v1(pg_temp.k(10))->'rows') x
   where x->>'source_row_id'='persona' and x->>'held_by_person'='true'),'el borrador antiguo protege sólo su fila');
select ok(not exists(select from public.bank_autopilot_jobs where state in ('done','failed','cancelled')
 and (staged is not null or lease_id is not null or token_hash is not null)), 'sin boletos ni texto retenido al terminar');
select is((select count(*) from public.bank_questions q where row_id=pg_temp.rid(5)),0::bigint,'una respuesta cierra su pregunta');

-- En la copia offline pg_net es una tabla local. El boleto no lleva datos
-- del banco ni del taller. El que lo canjea sólo recibe su trabajo.
select set_config('request.jwt.claims','{}',true);
select set_config('request.jwt.claim.sub','',true);
update public.bank_autopilot_runtime set endpoint='https://example.invalid/functions/v1/bank-autopilot';
update public.mail_messages set has_attachments=true where id=pg_temp.k(79);
select is((select count(*) from net.http_request_queue n join public.bank_autopilot_jobs j
 on j.id::text=n.body->>'job_id' where j.message_id=pg_temp.k(79) and j.state='sent'
 and n.url='https://example.invalid/functions/v1/bank-autopilot' and n.body-'job_id'-'token'='{}'::jsonb
 and j.token_hash=encode(extensions.digest(n.body->>'token','sha256'),'hex')),1::bigint,
 'un correo despierta la función con sólo el boleto de un uso');
select ok(exists(select from cron.job where jobname='vinabike_bank_autopilot' and schedule='*/5 * * * *'),
 'cada cinco minutos');


-- Una decisión deshecha vuelve a Hoy. La misma consulta omite borradores.
update public.bank_autopilot_runtime set endpoint=null;
select pg_temp.act_as(2);
create function pg_temp.proposal(rid uuid) returns jsonb language sql stable as $$
 select jsonb_build_object('row_id',rid,'kind','rule','rule_id',pg_temp.k(51),'evidence','Regla «mensual»',
   'action',jsonb_build_object('row_id',rid,'action','post_journal','journal',
     jsonb_build_object('counterpart_account_id',pg_temp.k(11),'description','Abono mensual')))
$$;
create temp table retry_undo as select pg_temp.look() j;
select ok(exists(select from retry_undo,jsonb_array_elements(j#>'{facts,rows}') x where x->>'undone'='true'
  and x->>'held_by_person'='true' and x->>'id'=pg_temp.rid(3)::text),'deshecha se distingue del borrador');
select is(pg_temp.apply(j,jsonb_build_object('decisions','[]'::jsonb,'questions',(select jsonb_agg(
  jsonb_build_object('row_id',x->>'id','title','Abono','detail','Deshecho','options',jsonb_build_array(
    jsonb_build_object('label','Es eso','action',pg_temp.proposal((x->>'id')::uuid)->'action'))))
 from jsonb_array_elements(j#>'{facts,rows}') x where x->>'id'=pg_temp.rid(3)::text or x->>'source_row_id'='persona')))
 ->>'asked','1','se pregunta lo deshecho y se omite lo reservado en borrador') from retry_undo;
select ok(exists(select from public.agent_today_bank_internal(pg_temp.k(1),pg_temp.k(2),now())
  where kind='bank_question' and data->>'row_id'=pg_temp.rid(3)::text and data#>>'{options,0,label}'='Es eso'),
  'Hoy vuelve a ofrecer la decisión a la persona');
select public.answer_bank_question_v1(row_id,0,version,'deshecho-manual') from public.bank_questions where row_id=pg_temp.rid(3);
select ok(exists(select from public.bank_reconciliation_row_decisions where row_id=pg_temp.rid(3) and not automatic
 and disposition='reconciled'),'la respuesta manual posterior al deshacer cierra');

-- Un lote falla. Se rescatan dos decisiones válidas del mismo archivo.
create temp table batch_import as select public.save_bank_statement_import_v1('lote',repeat('7',64),
 repeat('a',64),pg_temp.k(10),'{}',jsonb_agg(jsonb_build_object(
   'source_row_id','lote-'||n,'ordinal',n,'amount',6000+n,'booking_date',pg_temp.day(),'direction','credit',
   'description','Mensual','normalized_description','mensual','fingerprint',lpad(n::text,64,'c'),
   'source_page',1,'source_line_start',n,'source_line_end',n) order by n)) receipt from generate_series(1,4) n;
create function pg_temp.batch_row(n integer) returns uuid language sql stable as $$
  select id from public.bank_statement_rows where source_row_id='lote-'||n
$$;
create function pg_temp.defer() returns jsonb language sql stable as $$
 select jsonb_build_object('row_id',pg_temp.batch_row(4),'title','Proveedor sin factura','detail','Esperar compra',
   'options',jsonb_build_array(jsonb_build_object('label','Esperar (7 días)','wait_days',7)))
$$;
create temp table isolated as select pg_temp.apply(pg_temp.look(),jsonb_build_object(
  'decisions',jsonb_build_array(pg_temp.proposal(pg_temp.batch_row(1)),
    pg_temp.proposal(pg_temp.batch_row(2))||'{"rule_id":null}',pg_temp.proposal(pg_temp.batch_row(3))),
  'questions',jsonb_build_array(pg_temp.defer()))) receipt;
select is(receipt->>'closed','2','la fila mala no impide las otras dos del lote') from isolated;
select is(receipt#>>'{rejections,0,row_id}',pg_temp.batch_row(2)::text,'queda la causa por fila') from isolated;
select is((select count(*) from public.bank_reconciliation_allocations where row_id in (
 pg_temp.batch_row(1),pg_temp.batch_row(2),pg_temp.batch_row(3))),2::bigint,'una asociación por fila aceptada');
select ok(exists(select from public.bank_questions where row_id=pg_temp.batch_row(2)
 and question->>'title'='No se pudo conciliar' and question->'options'='[]'),'se pregunta el rechazo sin opciones');
select public.answer_bank_question_v1(row_id,0,version,'esperar-compra') from public.bank_questions where row_id=pg_temp.batch_row(4);
select ok(not exists(select from public.bank_questions_internal(pg_temp.k(1)) q where q->>'row_id'=pg_temp.batch_row(4)::text)
 and exists(select from public.bank_questions where row_id=pg_temp.batch_row(4) and postponed_until>now()+interval '6 days'),
 'Esperar esconde la pregunta siete días');
select is(pg_temp.apply(pg_temp.look(),jsonb_build_object('decisions','[]'::jsonb,'questions',jsonb_build_array(pg_temp.defer())))
 ->>'asked','0','una nueva mirada durante la espera no repite la pregunta');
select ok(exists(select from jsonb_array_elements(public.get_bank_autopilot_facts_v1(pg_temp.k(10))->'rows') x
 where x->>'id'=pg_temp.batch_row(4)::text and x->>'held_by_person'='false'),'la espera no retiene el movimiento');
select is(pg_temp.apply(pg_temp.look(),jsonb_build_object('questions','[]'::jsonb,
 'decisions',jsonb_build_array(pg_temp.proposal(pg_temp.batch_row(4))))) ->>'closed','1','se cierra durante la espera');
select ok(not exists(select from public.bank_questions where row_id=pg_temp.batch_row(4)),
 'la pregunta no vuelve tras el cierre');



-- El interruptor global también frena boletos emitidos, incluidos los de comprobación.
create temp table suspended as select pg_temp.look() j,public.check_bank_statement_v1(pg_temp.imp()) check_id;
update public.bank_autopilot_jobs set state='sent',attempts=1,lease_until=now()+interval '3 minutes',
 token_hash=encode(extensions.digest(repeat('1',64),'sha256'),'hex') where id=(select check_id from suspended);
update public.bank_autopilot_runtime set endpoint='https://example.invalid/functions/v1/bank-autopilot',enabled=false;
select is(public.bank_mode_internal(pg_temp.k(1)),'off','el interruptor corta todos los talleres');
select is(public.bank_clock_internal(),0,'el interruptor corta el reloj');
select is(pg_temp.claim(check_id),null::jsonb,'el interruptor frena el canje') from suspended;
select throws_ok($$select pg_temp.apply(j,'{"decisions":[],"questions":[]}') from suspended$$,
  '42501','bank_lease_invalid','el interruptor impide escribir incluso con arriendo previo');
select throws_ok($$select public.check_bank_statement_v1(pg_temp.imp())$$,'P0001','bank_disabled','corta la comprobación');
select is((select count(*) from public.agent_today_bank_internal(pg_temp.k(1),pg_temp.k(2),now())),0::bigint,
 'también corta la fuente de Hoy');

-- Correos recibidos con el motor apagado, en sombra o con el disparador caído.
select pg_temp.mode('off');
update public.bank_autopilot_runtime set endpoint=null,enabled=true;
-- Datos de entrada ya clasificados, sin depender de un remitente real.
set local session_replication_role = replica;
insert into public.mail_messages(id,tenant_id,mailbox_id,provider_message_id,direction,from_address,
  received_at,subject,kind,has_attachments,attachments)
select pg_temp.k(n),pg_temp.k(1),pg_temp.k(65),'pendiente-'||n,'in','banco@example.invalid',
 now()-(case n when 82 then 46 when 84 then 39 else 10 end)*interval '1 day','Cartola diaria','statement',true,
 '[{"attachment_id":"adjunto","filename":"cartola.pdf","mime_type":"application/pdf"}]'
 from generate_series(80,84) n;
set local session_replication_role = origin;
select ok(not exists(select from public.bank_autopilot_jobs where message_id=pg_temp.k(80)),'sin disparo en off');
-- El archivo manual cubre el día del correo 84, aunque falten movimientos entre medio.
select public.save_bank_statement_import_v1('cobertura',repeat('6',64),repeat('a',64),pg_temp.k(10),'{}',
 jsonb_agg(jsonb_build_object('source_row_id','cobertura-'||n,'ordinal',n,'amount',7300+n,
 'booking_date',public.mail_statement_until_internal(m.subject,m.received_at)+2*n-3,'direction','credit',
 'description','Prueba','normalized_description','prueba','fingerprint',lpad(n::text,64,'d'),
 'source_page',1,'source_line_start',n,'source_line_end',n) order by n))
 from public.mail_messages m cross join generate_series(1,2) n where m.id=pg_temp.k(84);
select pg_temp.mode('shadow');
update public.mail_messages set has_attachments=true where id=pg_temp.k(81);
update public.bank_autopilot_jobs set state='done' where message_id=pg_temp.k(81) and mode='shadow';
select pg_temp.mode('on');
create function pg_temp.fail_job() returns trigger language plpgsql as $$
begin raise exception 'prueba'; end $$;
create trigger fail_job before insert on public.bank_autopilot_jobs for each row execute function pg_temp.fail_job();
update public.mail_messages set has_attachments=false where id=pg_temp.k(83);
update public.mail_messages set has_attachments=true where id=pg_temp.k(83);
drop trigger fail_job on public.bank_autopilot_jobs;
select ok(exists(select from public.mail_messages where id=pg_temp.k(83) and has_attachments)
 and not exists(select from public.bank_autopilot_jobs where message_id=pg_temp.k(83)),
 'ni un error del disparador impide guardar el correo');
select public.bank_clock_internal();
select public.bank_clock_internal();
select is((select count(*) from public.bank_autopilot_jobs where mode='on'
 and message_id in (pg_temp.k(80),pg_temp.k(81),pg_temp.k(83))),3::bigint,
 'recupera una sola vez apagado, sombra y fallo de correo');
select ok(not exists(select from public.bank_autopilot_jobs where mode='on' and message_id in (
 pg_temp.k(70),pg_temp.k(82),pg_temp.k(84))),'omite importado, más de 45 días y día cubierto');

update public.bank_autopilot_jobs set state='done',due_at=now()-interval '31 days' where message_id=pg_temp.k(80);
update public.bank_autopilot_jobs set state='failed',due_at=now()-interval '29 days' where message_id=pg_temp.k(83);
update public.bank_autopilot_looks set looked_at=now()-interval '31 days' where mode='on';
select public.bank_clock_internal();
select ok(not exists(select from public.bank_autopilot_jobs where message_id=pg_temp.k(80))
  and exists(select from public.bank_autopilot_jobs where message_id=pg_temp.k(83)),
 'limpia terminados a los 30 días sin volver a leerlos el día 31');
select ok(not exists(select from public.bank_autopilot_looks where mode='on' and closed=0)
  and exists(select from public.bank_autopilot_looks where mode='on' and closed>0),
 'limpia las miradas sin cierres y preserva la evidencia');



-- Un archivo sin movimientos y con saldos impresos iguales también se guarda.
-- El último día ya cubierto es hoy, con saldo final 29900.
insert into public.mail_messages(id,tenant_id,mailbox_id,provider_message_id,direction,from_address,
 received_at,kind,has_attachments,attachments)
 select pg_temp.k(85),tenant_id,mailbox_id,'sin-movimientos',direction,from_address,
 clock_timestamp(),'statement',true,attachments from public.mail_messages where id=pg_temp.k(71);
update public.mail_messages set kind='statement' where id=pg_temp.k(85);
create temp table no_moves as select pg_temp.readmail(85,'on',jsonb_build_object('file_sha256',repeat('d',64),
 'account_fingerprint',repeat('a',64),'rows','[]'::jsonb,'source_metadata',jsonb_build_object(
 'account_ending','4321','period_from',pg_temp.day()+2,'period_to',pg_temp.day()+2,
 'opening_balance',29900,'closing_balance',29900))) j;
select ok(exists(select from public.bank_statement_imports where file_sha256=repeat('d',64)
  and automatic and status='reconciled'),'cartola sin movimientos se cierra con saldo idéntico');

-- En ausencia de otro disparador, la operación de igual monto despierta al reloj.
update public.bank_autopilot_jobs set state='done' where message_id is null;
update public.bank_watch set stamp=public.bank_watch_internal(tenant_id,account_id),slot=localtimestamp+interval '1 day'
 where tenant_id=pg_temp.k(1) and account_id=pg_temp.k(10);
set local session_replication_role=replica;
insert into public.sales_payments(id,tenant_id,invoice_id,payment_method_id,idempotency_key,amount,date,reference)
 values(pg_temp.k(88),pg_temp.k(1),pg_temp.k(30),pg_temp.k(21),'pago-nuevo',6002,now(),'Prueba');
set local session_replication_role=origin;
select public.bank_clock_internal();
select ok(exists(select from public.bank_autopilot_jobs where tenant_id=pg_temp.k(1) and account_id=pg_temp.k(10)
  and state='pending' and reason='amount'),'el reloj detecta el pago del monto de una fila abierta');



-- El escritor de una respuesta usa la versión del contenido y valida la
-- operación al tocar. El ajuste manual de un peso sólo cabe en el editor.
create function pg_temp.offer(total numeric) returns jsonb language sql as $$
 select jsonb_build_object('decisions','[]'::jsonb,'questions',jsonb_build_array(jsonb_build_object(
   'row_id',pg_temp.batch_row(2),'title','Cliente','detail','Venta','options',jsonb_build_array(jsonb_build_object(
   'label','Es esa','action',jsonb_build_object('action','associate_existing','row_id',pg_temp.batch_row(2),
     'allocations',jsonb_build_array(jsonb_build_object('row_id',pg_temp.batch_row(2),'target_id',pg_temp.k(88),
      'target_kind','sales_payment','bank_amount',6002,'target_amount',total,'provider','none','instrument','unknown',
      'match_kind','manual','confidence','high'))))))))
$$;
select pg_temp.apply(pg_temp.look(),pg_temp.offer(6001));
select throws_ok($$select public.answer_bank_question_v1(row_id,0,version,'difiere') from public.bank_questions
 where row_id=pg_temp.batch_row(2)$$,'P0001','bank_option_invalid','el toque no acepta un peso de diferencia');
select pg_temp.apply(pg_temp.look(),pg_temp.offer(6002));
set local session_replication_role=replica;
update public.sales_payments set amount=6003 where id=pg_temp.k(88);
set local session_replication_role=origin;
select throws_ok($$select public.answer_bank_question_v1(row_id,0,version,'cambio') from public.bank_questions
 where row_id=pg_temp.batch_row(2)$$,'40001','bank_reconciliation_target_changed','el escritor rechaza el monto que cambió');
set local session_replication_role=replica;
update public.sales_payments set amount=6002 where id=pg_temp.k(88);
set local session_replication_role=origin;
select public.answer_bank_question_v1(row_id,0,version,'asociar') from public.bank_questions
 where row_id=pg_temp.batch_row(2);
select ok(exists(select from public.bank_reconciliation_allocations where row_id=pg_temp.batch_row(2)
 and target_id=pg_temp.k(88) and not automatic),'una respuesta exacta puede asociar el pago');



-- Las filas de relleno del lote sí son pendientes. Una que se declara
-- cerrada no puede usar esa acción para saltarse la validación del libro.
select is(pg_temp.apply(pg_temp.look(),jsonb_build_object('questions','[]'::jsonb,'decisions',
  jsonb_build_array(jsonb_set(pg_temp.proposal(pg_temp.rid(1)),'{action,action}','"pending"'))))
  #>>'{rejections,0,cause}','bank_automatic_forbidden','un pendiente no se cuenta como cierre');

select * from finish();
rollback;
