begin;
set local timezone = 'UTC';
select set_config('request.jwt.claims','{}',true);
select set_config('request.jwt.claim.sub','',true);
select no_plan();

create function pg_temp.k(n integer) returns uuid language sql immutable as $$
  select ('bbb04200-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid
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
  (pg_temp.k(15),pg_temp.k(1),'1111','Otro banco','asset','currentAsset',true),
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
select pg_temp.k(n+10),pg_temp.k(1),pg_temp.k(n),pg_temp.k(n-9),'pago-'||n,amount,'2025-02-07 12:00+00','Prueba'
  from (values (30,6400),(31,10000),(32,30000)) payments(n,amount);
set local session_replication_role = origin;
select pg_temp.act_as(2);

insert into public.company_settings(tenant_id,key,value) values (pg_temp.k(1),'bank_autopilot_mode','on');
-- La copia que trae sólo la estructura de producción no tiene esta fila.
insert into public.bank_autopilot_runtime(endpoint,enabled) values(null,true)
 on conflict(singleton) do update set endpoint=null,enabled=true;
insert into public.payment_terminal_terms(tenant_id,terminal_profile_id,payment_method_id,instrument,
    commission_rate_bps,commission_vat_bps,settlement_business_days,effective_from) values
  (pg_temp.k(1),pg_temp.k(20),pg_temp.k(22),'debit',100,1900,2,'2024-10-01'),
  (pg_temp.k(1),pg_temp.k(20),pg_temp.k(23),'credit',200,1900,3,'2024-10-01');
create function pg_temp.cover(n integer,first_day date,last_day date) returns void language sql as $$
  insert into public.bank_statement_imports(tenant_id,erp_account_id,file_sha256,source_metadata,created_by)
  values(pg_temp.k(1),pg_temp.k(10),lpad(n::text,64,'0'),
         jsonb_build_object('period_from',first_day,'period_to',last_day),pg_temp.k(2))
$$;
create function pg_temp.post(number integer,day date,dr integer,amount integer) returns uuid language sql as $$
  select (public.post_manual_journal_v1('prueba:' || number,day,'adjustment','Prueba de terminal','Prueba',
    jsonb_build_array(
      jsonb_build_object('account_id',pg_temp.k(dr),'debit',amount),
      jsonb_build_object('account_id',pg_temp.k(13),'credit',amount)))->>'entry_id')::uuid
$$;
create function pg_temp.ask(first_day date) returns jsonb language sql stable as $$
  select q from public.bank_commissions_internal(pg_temp.k(1)) q where (q->>'month')::date=first_day
$$;
select ok(not has_function_privilege('authenticated','public.bank_commissions_internal(uuid)','execute')
  and not has_function_privilege('authenticated','public.bank_accept_commission_internal(uuid,uuid,uuid,text)','execute')
  and not has_function_privilege('service_role','public.bank_accept_commission_internal(uuid,uuid,uuid,text)','execute'),
  'la lectura y escritura internas no son RPC de la app ni del trabajador');

-- Los abonos anteriores calibran aunque el mes anterior se haya leído parcialmente.
-- Las fechas del extremo quedan a 120 y 119 días del último día del mes.
select pg_temp.post(1,'2025-02-28'::date-120,10,9900);
select pg_temp.post(2,'2025-02-28'::date-119,10,9900);
select pg_temp.post(2+n,'2025-01-10'::date+n,10,9900) from generate_series(1,6) n;
select pg_temp.post(9,'2025-02-15',10,39167);
select pg_temp.post(10,'2025-03-01',10,9900);
-- Enero también tiene ocho muestras y cartolas completas, pero era manual.
select pg_temp.cover(5,'2025-01-01','2025-01-31');
insert into public.bank_autopilot_looks(id,tenant_id,account_id,looked_at,mode,reason,facts_hash,engine_version,accepted,result)
values
  (pg_temp.k(71),pg_temp.k(1),pg_temp.k(10),'2025-01-02 12:00+00','shadow','schedule',repeat('a',64),'test',true,'{}'),
  (pg_temp.k(72),pg_temp.k(1),pg_temp.k(15),'2025-01-03 12:00+00','on','schedule',repeat('b',64),'test',true,'{}');
select is(pg_temp.ask('2025-01-01'),null::jsonb,'ni la sombra ni otra cuenta habilitan comisiones');
-- En la fecha local del taller aún es febrero. La primera mirada no cerró filas.
insert into public.bank_autopilot_looks(id,tenant_id,account_id,looked_at,mode,reason,facts_hash,engine_version,accepted,result)
values
  (pg_temp.k(73),pg_temp.k(1),pg_temp.k(10),'2025-03-01 02:00+00','on','schedule',repeat('c',64),'test',true,'{}'),
  (pg_temp.k(74),pg_temp.k(1),pg_temp.k(10),'2025-03-02 12:00+00','on','schedule',repeat('d',64),'test',true,'{}');
select is(pg_temp.ask('2025-01-01'),null::jsonb,'el mes anterior a la primera mirada activa sigue excluido');
select pg_temp.cover(1,'2025-02-01','2025-02-10');
select pg_temp.cover(2,'2025-02-12','2025-02-28');
select is(pg_temp.ask('2025-02-01'),null::jsonb,'un día sin cartola impide proponer la comisión');
create function pg_temp.balances(n integer,opens integer,closes integer) returns void language sql as $$
  update public.bank_statement_imports
     set source_metadata=source_metadata||jsonb_build_object('opening_balance',opens,'closing_balance',closes)
   where tenant_id=pg_temp.k(1) and file_sha256=lpad(n::text,64,'0')
$$;
select pg_temp.balances(1,100,300);
select pg_temp.balances(2,250,400);
select is(pg_temp.ask('2025-02-01'),null::jsonb,'si los saldos no calzan, al día sin cartola le falta la suya');
select pg_temp.balances(2,300,400);
select isnt(pg_temp.ask('2025-02-01'),null::jsonb,'si calzan, ese día no se movió nada y el mes está completo');
select pg_temp.balances(2,250,400);
select pg_temp.cover(3,'2025-02-10','2025-02-12');
create temp table first_q on commit drop as select pg_temp.ask('2025-02-01') as q;
select is((select q->>'title' from first_q),'Comisión de tarjetas · febrero','la primera pregunta usa el mes local');
delete from public.bank_autopilot_looks where id=pg_temp.k(73);
select is(pg_temp.ask('2025-02-01'),(select q from first_q),
  'purgar la primera mirada sin cierres no desplaza el inicio de las comisiones');
select is((select (q->>'sample_count')::int from first_q),7,
  'el abono con dos brutos, el más antiguo y el del mes posterior se excluyen de la medición');
select is((select q->>'rate_source' from first_q),'configured','con siete muestras se usa el contrato');
-- Débito 10.000 al 1%, crédito 30.000 al 2%, más IVA sobre 700.
select is((select (q->>'rate')::numeric from first_q),0.020825::numeric,'la tasa se pondera por monto y agrega IVA');
select is((select (q->>'amount')::bigint from first_q),833::bigint,'sobre el abono neto se recupera la comisión');
select is((select q->>'detail' from first_q),'2,08 % de $40.000','la base mostrada es el bruto');
select is((select count(*) from public.bank_commissions_internal(pg_temp.k(101))),0::bigint,'otro taller no ve comisiones');

select pg_temp.post(11,'2025-02-18',14,41);
select is((select (public.bank_accept_commission_internal(pg_temp.k(1),pg_temp.k(2),(q->>'row_id')::uuid,
    q->>'version')->>'stale')::boolean from first_q),true,'una comisión anotada después invalida la pregunta');
select is((pg_temp.ask('2025-02-01')->>'amount')::bigint,792::bigint,'sólo se pregunta por lo que falta');
create temp table final_q on commit drop as select pg_temp.ask('2025-02-01') q;
select is((select q->>'row_id' from final_q),(select q->>'row_id' from first_q),'la pregunta conserva su identidad');
select isnt((select q->>'version' from final_q),(select q->>'version' from first_q),'cambian los hechos y la versión');
update public.company_settings set value='shadow' where tenant_id=pg_temp.k(1) and key='bank_autopilot_mode';
select is((select (public.bank_accept_commission_internal(pg_temp.k(1),pg_temp.k(2),(q->>'row_id')::uuid,
    q->>'version')->>'stale')::boolean from final_q),true,'en sombra no se anota la comisión');
update public.company_settings set value='on' where tenant_id=pg_temp.k(1) and key='bank_autopilot_mode';
create temp table accepted on commit drop as
select public.bank_accept_commission_internal(pg_temp.k(1),pg_temp.k(2),(q->>'row_id')::uuid,q->>'version') as receipt
from final_q;
select is((select entry.entry_date from accepted a join public.journal_entries entry on entry.id=(a.receipt->>'entry_id')::uuid),
  '2025-02-28'::date,'el asiento se fecha el último día del mes');
select is((select jsonb_object_agg(l.account_code,l.debit_amount-l.credit_amount)
  from accepted a join public.journal_lines l on l.entry_id=(a.receipt->>'entry_id')::uuid),
  '{"6601-POS":792,"1140-POS":-792}'::jsonb,'Debe comisión y Haber puente por el faltante exacto');
select is(pg_temp.ask('2025-02-01'),null::jsonb,'el asiento del mes ya está completo');
select is((select (public.bank_accept_commission_internal(pg_temp.k(1),pg_temp.k(2),(q->>'row_id')::uuid,
    q->>'version')->>'stale')::boolean from final_q),true,'no se vuelve a aplicar la misma propuesta');

-- Los ocho abonos muestran 2.000 sobre 120.000. Promediar sus tasas daría 1,5 %.
select pg_temp.cover(4,'2025-09-01','2025-09-30');
select pg_temp.post(20+n,'2025-09-01'::date+n,10,case when n<=4 then 9900 else 19600 end)
  from generate_series(1,8) n;
select is(pg_temp.ask('2025-09-01')->>'rate_source','measured','con ocho brutos únicos se usa la tasa medida');
select is((pg_temp.ask('2025-09-01')->>'amount')::bigint,2000::bigint,'se usa suma de comisiones sobre suma de brutos');
select pg_temp.post(29,'2025-09-20',14,1800);
select is((pg_temp.ask('2025-09-01')->>'amount')::bigint,200::bigint,'exactamente el 10 % aún se pregunta');
create temp table last_entry on commit drop as select pg_temp.post(30,'2025-09-21',14,1) as id;
select is(pg_temp.ask('2025-09-01'),null::jsonb,'menos de 10 % no se pregunta');
select public.reverse_manual_journal_v1('anular:30',id,'Corrección de comisión') from last_entry;
select is((pg_temp.ask('2025-09-01')->>'amount')::bigint,200::bigint,'una comisión revertida no se descuenta');
-- Recorrido de la opción «Anotar» desde Hoy.
create temp table september on commit drop as select pg_temp.ask('2025-09-01') q;
grant select on september to authenticated;
set local role authenticated;
select public.answer_bank_question_v1((q->>'row_id')::uuid,0,q->>'version','aceptar-comision') from september;
select public.answer_bank_question_v1((q->>'row_id')::uuid,0,q->>'version','aceptar-comision') from september;
reset role;
select is(pg_temp.ask('2025-09-01'),null::jsonb,'Anotar retira la pregunta de septiembre');
select is((select count(*) from public.journal_entries e join public.journal_lines l on l.entry_id=e.id
  where e.tenant_id=pg_temp.k(1) and e.entry_date='2025-09-30' and e.status='posted'
    and l.account_id=pg_temp.k(14) and l.debit_amount=200),1::bigint,'dos respuestas producen un asiento');
select * from finish();
rollback;
