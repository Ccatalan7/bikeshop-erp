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
select pg_temp.k(n+10),pg_temp.k(1),pg_temp.k(n),pg_temp.k(n-9),'pago-'||n,amount,'2025-02-07 12:00+00','Prueba'
  from (values (30,6400),(31,10000),(32,30000)) payments(n,amount);
set local session_replication_role = origin;
select pg_temp.act_as(2);

select ok(has_function_privilege('authenticated','public.undo_bank_reconciliation_v1(uuid,text,text)','execute')
          and not has_function_privilege('anon','public.undo_bank_reconciliation_v1(uuid,text,text)','execute')
          and not has_function_privilege('authenticated','public.bank_reverse_journal_internal(uuid,uuid,text,text)','execute')
          and not has_table_privilege('authenticated','public.bank_reconciliation_undos','insert'),
          'sólo se expone el comando de Deshacer');

create temp table statement on commit drop as
select public.save_bank_statement_import_v1('banco:leer',repeat('c',64),repeat('d',64),pg_temp.k(10),
  '{"source_type":"pdf_text","parser_name":"banco_chile_statement","filename_extension":"pdf"}',
  jsonb_agg(jsonb_build_object('source_row_id',label,'ordinal',n,'booking_date','2025-02-10',
    'direction',direction,'amount',amount,'description',label,'normalized_description',label,
    'source_page',1,'source_line_start',n,'source_line_end',n,'fingerprint',repeat(n::text,64)) order by n)) as receipt
  from (values (1,'transferencia','credit',6400),(2,'ajuste','credit',1700),
               (3,'gasto','debit',2300),(4,'terminal','credit',9870)) r(n,label,direction,amount);
create temp table opened on commit drop as
select public.open_bank_reconciliation_session_v1(pg_temp.k(10),array[(receipt->>'import_id')::uuid]) as data
  from statement;
create function pg_temp.movement(n integer) returns uuid language sql stable as $$
  select (receipt->'rows'->(n-1)->>'row_id')::uuid from statement
$$;
create function pg_temp.apply_all(key_text text) returns jsonb language sql as $$
  select public.apply_bank_reconciliation_actions_v3(i.id,i.revision,key_text,
    jsonb_build_array(
      jsonb_build_object('row_id',pg_temp.movement(1),'action','associate_existing','allocations',
        jsonb_build_array(jsonb_build_object('row_id',pg_temp.movement(1),'target_kind','sales_payment',
          'target_id',pg_temp.k(40),'bank_amount',6400,'target_amount',6400,
          'match_kind','direct','confidence','high','provider','none','instrument','unknown'))),
      jsonb_build_object('row_id',pg_temp.movement(2),'action','post_journal','journal',
        jsonb_build_object('counterpart_account_id',pg_temp.k(11),'description','Reintegro')),
      jsonb_build_object('row_id',pg_temp.movement(3),'action','create_expense','expense',
        jsonb_build_object('account_id',pg_temp.k(12),'description','Servicio',
          'supplier_name','Prestador de servicio','payment_method_id',pg_temp.k(21))),
      jsonb_build_object('row_id',pg_temp.movement(4),'action','associate_existing','allocations',
        jsonb_build_array(jsonb_build_object('row_id',pg_temp.movement(4),'target_kind','sales_payment',
          'target_id',pg_temp.k(41),'bank_amount',9870,'target_amount',10000,
          'match_kind','processor_estimate','confidence','medium','provider','transbank','instrument','debit')))))
    from public.bank_statement_imports i join statement s on i.id = (s.receipt->>'import_id')::uuid
$$;
create function pg_temp.ledger() returns jsonb language sql stable as $$
  select coalesce(jsonb_object_agg(code,amount),'{}') from (
    select l.account_code as code, sum(l.debit_amount-l.credit_amount)::bigint as amount
      from public.journal_entries e join public.journal_lines l on l.entry_id=e.id and l.tenant_id=e.tenant_id
     where e.tenant_id=pg_temp.k(1) and e.status='posted'
     group by 1 having sum(l.debit_amount-l.credit_amount) <> 0
  ) balances
$$;
create temp table before_undo on commit drop as
select pg_temp.ledger() ledger, to_jsonb(p) payment from public.sales_payments p where p.id=pg_temp.k(40);
select is(pg_temp.apply_all('banco:aplicar')->>'status','reconciled','se aplican las cuatro decisiones');
select is(pg_temp.ledger(),'{"1110":9270,"2105":-1700,"6190":2300,"1140-POS":-9870}'::jsonb,
  'el banco recibe el asiento y el neto, el pago del gasto lo reduce una sola vez');
create temp table original_decisions on commit drop as
select d.row_id,to_jsonb(d) decision,
  (select jsonb_agg(to_jsonb(a) order by a.id) from public.bank_reconciliation_allocations a
    where a.tenant_id=d.tenant_id and a.row_id=d.row_id) links
  from public.bank_reconciliation_row_decisions d where d.tenant_id=pg_temp.k(1);
select pg_temp.act_as(102);
select throws_like($q$select public.undo_bank_reconciliation_v1(pg_temp.movement(1),'Motivo','ajeno')$q$,
  '%bank_undo_row_not_accessible%','otro taller no deshace');
select pg_temp.act_as(2);
select throws_like($q$select public.undo_bank_reconciliation_v1(pg_temp.movement(1),' ','sin-motivo')$q$,
  '%bank_undo_invalid%','el motivo es obligatorio');

select is(public.undo_bank_reconciliation_v1(pg_temp.movement(1),'Error','soltar')->'reversals','[]'::jsonb,
  'soltar una asociación no crea asientos');
select is((select to_jsonb(p) from public.sales_payments p where p.id=pg_temp.k(40)),
  (select payment from before_undo),'el pago asociado no cambia');
-- Deshacer sin borrador no debe detener otras miradas durante 20 minutos.
select ok((select s.revision=(o.data->>'revision')::bigint and s.draft='{}'::jsonb
                  and not public.bank_busy_internal(pg_temp.k(1),pg_temp.k(10))
             from public.bank_reconciliation_sessions s join opened o on s.id=(o.data->>'session_id')::uuid),
          'deshacer sin borrador deja libre la cuenta y conserva la revisión');
create temp table drafted on commit drop as
select public.save_bank_reconciliation_session_draft_v1((data->>'session_id')::uuid,(data->>'revision')::bigint,
  jsonb_build_object('rows',jsonb_build_object(repeat('c',64)||':ajuste','asiento',repeat('c',64)||':terminal','abono')))
  as data from opened;
select is((public.undo_bank_reconciliation_v1(pg_temp.movement(2),'Error','asiento')->>'replayed')::boolean,
  false,'se deshace el asiento');
select is(pg_temp.ledger(),'{"1110":7570,"6190":2300,"1140-POS":-9870}'::jsonb,
  'la contrapartida del asiento se salda en su cuenta');
select ok((select s.revision=(d.data->>'revision')::bigint+1 and
                  s.draft->'rows'=jsonb_build_object(repeat('c',64)||':terminal','abono')
             from public.bank_reconciliation_sessions s join drafted d on s.id=(d.data->>'session_id')::uuid),
          'deshacer quita sólo su fila del borrador y avanza la revisión');
select is(jsonb_array_length(public.undo_bank_reconciliation_v1(pg_temp.movement(3),'Error','gasto')->'reversals'),
  2,'el gasto genera dos reversos');
select is(pg_temp.ledger(),'{"1110":9870,"1140-POS":-9870}'::jsonb,
  'deshacer el gasto restaura banco, gasto y cuenta por pagar');
select is((select count(*) from public.expenses e join public.expense_payments p on p.expense_id=e.id
            where e.tenant_id=pg_temp.k(1) and e.posting_status='void' and e.payment_status='void'),
  1::bigint,'el gasto está anulado y el pago conserva su evidencia');
select ok((select s.revision=(d.data->>'revision')::bigint+1 and
                  s.draft->'rows'=jsonb_build_object(repeat('c',64)||':terminal','abono')
             from public.bank_reconciliation_sessions s join drafted d on s.id=(d.data->>'session_id')::uuid),
          'deshacer otra fila deja intacto el borrador ajeno y su revisión');
select is((public.undo_bank_reconciliation_v1(pg_temp.movement(4),'Error','abono')->>'status'),
  'review','al deshacer la última fila la cartola vuelve a revisión');
select is(pg_temp.ledger(),(select ledger from before_undo),'cada cuenta vuelve al saldo anterior a la conciliación');
select is((select count(*) from public.journal_entries r join public.journal_entries o on o.id=r.reversal_of_id
            where r.tenant_id=pg_temp.k(1) and r.entry_date=o.entry_date and o.status='posted' and r.status='posted'),
  4::bigint,'quedan cuatro originales con sus reversos de la misma fecha');
select is((select count(*) from public.bank_reconciliation_undos u join original_decisions d on d.row_id=u.row_id
            where u.decision=d.decision and u.allocations=d.links and u.created_by=pg_temp.k(2) and u.reason='Error'),
  4::bigint,'la bitácora conserva cada decisión, sus asignaciones y la persona que la deshizo');
select throws_like($q$update public.bank_reconciliation_undos set reason='Alterado' where tenant_id=pg_temp.k(1)$q$,
  '%bank_undo_immutable%','la bitácora rechaza ediciones');
select is((select count(*) from public.bank_reconciliation_row_decisions d
            where d.tenant_id=pg_temp.k(1) and d.disposition='pending' and d.action_kind='pending'),
  4::bigint,'las cuatro filas vuelven a pendiente');
select is((select count(*) from public.bank_reconciliation_allocations where tenant_id=pg_temp.k(1)),
  0::bigint,'se liberan los objetivos');
select is((select count(*) from public.bank_statement_rows r
            where r.tenant_id=pg_temp.k(1) and public.bank_held_internal(pg_temp.k(1),pg_temp.k(10),r)),
  4::bigint,'el motor respeta el deshacer de cada clase');
select ok((select bool_and(public.bank_held_internal(pg_temp.k(1),pg_temp.k(10),
                 jsonb_populate_record(r,jsonb_build_object('id',gen_random_uuid()))))
           from public.bank_statement_rows r where r.tenant_id=pg_temp.k(1)),
  'la huella conserva el resguardo aunque cambie la identidad de fila');
create temp table candidates on commit drop as
select public.get_bank_reconciliation_candidates_v2(pg_temp.k(10),'2025-02-01','2025-02-28') body;
select is((select count(*) from candidates c, jsonb_array_elements(c.body->'candidates') t
            where t->>'target_kind' in ('expense','expense_payment','journal_entry')),
  0::bigint,'ni los asientos con reverso, ni los reversos, ni el pago del gasto anulado se ofrecen');
select is((select jsonb_array_length(body->'decisions') from candidates),0,'lo deshecho no enseña al consejero');
select is((select count(*) from candidates c, jsonb_array_elements(c.body->'parties') p
            where p->>'display_name'='Prestador de servicio'),0::bigint,'el gasto anulado tampoco enseña por proveedor');

select is((public.undo_bank_reconciliation_v1(pg_temp.movement(3),'Error','gasto')->>'replayed')::boolean,
  true,'un reintento recupera el recibo');
select throws_like($q$select public.undo_bank_reconciliation_v1(pg_temp.movement(2),'Cambiado','asiento')$q$,
  '%bank_reconciliation_idempotency_conflict%','una llave no sirve para otro motivo');
-- El pago está libre otra vez y todos los datos coinciden. La decisión
-- deshecha sigue protegida, incluso si se envía otra mirada con llave nueva.
insert into public.bank_autopilot_looks(id,tenant_id,account_id,reason,mode,facts_hash,engine_version,accepted,result)
values (pg_temp.k(70),pg_temp.k(1),pg_temp.k(10),'undo','on',repeat('0',64),'test',true,'{}');
select throws_like($q$
  select private.apply_bank_reconciliation_actions_without_terminal_settlements(pg_temp.k(1),null,i.id,i.revision,'intento-automático',
    public.bank_actions_internal(pg_temp.k(1),i.id,jsonb_build_object(pg_temp.movement(1)::text,
      jsonb_build_object('row_id',pg_temp.movement(1),'kind','operation','look_id',pg_temp.k(70),
        'evidence','Único pago','action','associate_existing','allocations',
        jsonb_build_array(jsonb_build_object('row_id',pg_temp.movement(1),'target_kind','sales_payment',
          'target_id',pg_temp.k(40),'bank_amount',6400,'target_amount',6400,
          'match_kind','direct','confidence','high','provider','none','instrument','unknown'))))))
    from public.bank_statement_imports i join statement s on i.id=(s.receipt->>'import_id')::uuid
$q$,'%bank_automatic_forbidden%','el escritor automático no puede volver a asociarla');
select is(pg_temp.apply_all('banco:otra-vez')->>'status','reconciled','una persona puede volver a decidir las cuatro');
select is((select count(*) from public.payment_terminal_settlements
            where tenant_id=pg_temp.k(1) and reversed_at is null),1::bigint,'sólo hay una liquidación vigente');
select is((public.undo_bank_reconciliation_v1(pg_temp.movement(3),'Error','gasto')->>'replayed')::boolean,
  true,'un reintento tardío no deshace la nueva decisión');
select is((select count(*) from public.journal_entries where tenant_id=pg_temp.k(1) and reversal_of_id is not null),
  4::bigint,'los reintentos no crean otros reversos');

-- Estados que nunca se deshacen desde el banco.
update public.bank_reconciliation_row_decisions set action_snapshot='{"payroll_payment":{}}'
 where row_id=pg_temp.movement(1);
select throws_like($q$select public.undo_bank_reconciliation_v1(pg_temp.movement(1),'Error','nomina')$q$,
  '%bank_undo_payroll%','sueldo pagado desde Nómina');
update public.bank_reconciliation_row_decisions set action_kind='split' where row_id=pg_temp.movement(2);
select throws_like($q$select public.undo_bank_reconciliation_v1(pg_temp.movement(2),'Error','dividido')$q$,
  '%bank_undo_split%','división');
update public.bank_reconciliation_row_decisions set action_kind='dismiss',disposition='ignored' where row_id=pg_temp.movement(4);
select throws_like($q$select public.undo_bank_reconciliation_v1(pg_temp.movement(4),'Error','omitido')$q$,
  '%bank_undo_dismissed%','descartado');
select * from finish();
rollback;
