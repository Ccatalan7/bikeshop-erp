-- R-269: un gasto que pagó un movimiento del banco se corrige, y al eliminarlo el movimiento vuelve como pregunta.
begin;
set local timezone = 'UTC';
select set_config('request.jwt.claims','{}',true);
select set_config('request.jwt.claim.sub','',true);
select no_plan();

create function pg_temp.k(n integer) returns uuid language sql immutable as $$
  select ('ba2c0000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid
$$;
-- 2: contabilidad. 3: compra sin contabilidad. 102: otro taller.
create function pg_temp.act_as(n integer) returns void language sql as $$
  select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.k(n),'role','authenticated','exp',4102444800)::text,true);
  select set_config('request.jwt.claim.sub',pg_temp.k(n)::text,true);
$$;

-- Sólo las condiciones iniciales. Conciliar, corregir y eliminar pasan por los comandos y disparadores reales.
set local session_replication_role = replica;
insert into public.tenants(id,shop_name,timezone)
values (pg_temp.k(1),'Taller de prueba','America/Santiago'),(pg_temp.k(101),'Otro taller','America/Santiago');
insert into auth.users(id,aud,role,email,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
select pg_temp.k(n),'authenticated','authenticated','gastos-'||n||'@example.invalid',
       '{"account_type":"erp_staff"}'::jsonb,'{}'::jsonb,now(),now() from (values (2),(3),(102)) ids(n);
insert into public.employees(id,tenant_id,employee_number,first_name,last_name,job_title) values
  (pg_temp.k(6),pg_temp.k(1),'E-6','Ana','Soto','Administración'),(pg_temp.k(7),pg_temp.k(1),'E-7','Beto','Rojas','Compras');
insert into public.user_profiles(id,user_id,tenant_id,employee_id,role,permissions,is_active) values
  (pg_temp.k(4),pg_temp.k(2),pg_temp.k(1),pg_temp.k(6),'accountant','{"access_accounting":true,"access_hr":true}',true),
  (pg_temp.k(5),pg_temp.k(3),pg_temp.k(1),pg_temp.k(7),'cashier','{"access_purchases":true}',true),
  (pg_temp.k(103),pg_temp.k(102),pg_temp.k(101),null,'accountant','{"access_accounting":true}',true);
insert into public.accounts(id,tenant_id,code,name,type,category,is_active) values
  (pg_temp.k(10),pg_temp.k(1),'1110','Banco','asset','currentAsset',true),
  (pg_temp.k(11),pg_temp.k(1),'2105','Cuentas por Pagar - Gastos','liability','currentLiability',true),
  (pg_temp.k(12),pg_temp.k(1),'6190','Gastos generales','expense','operatingExpense',true),
  (pg_temp.k(13),pg_temp.k(1),'6202','Luz','expense','operatingExpense',true),
  (pg_temp.k(14),pg_temp.k(1),'2150','IVA Débito Fiscal','liability','currentLiability',true),
  (pg_temp.k(15),pg_temp.k(1),'1101','Caja','asset','currentAsset',true),
  (pg_temp.k(16),pg_temp.k(1),'2120','IVA Crédito Fiscal','asset','currentAsset',true),
  (pg_temp.k(17),pg_temp.k(1),'2106','Sueldos por Pagar','liability','currentLiability',true),
  (pg_temp.k(18),pg_temp.k(1),'610101','Sueldo de prueba','expense','operatingExpense',true);
insert into public.payment_methods(id,tenant_id,code,name,account_id,is_active,default_tax_treatment) values
  (pg_temp.k(20),pg_temp.k(1),'transfer','Transferencia',pg_temp.k(10),true,'no_tax'),
  (pg_temp.k(21),pg_temp.k(1),'cash','Efectivo',pg_temp.k(15),true,'no_tax');
insert into public.expense_categories(id,tenant_id,name) values
  (pg_temp.k(22),pg_temp.k(1),'Generales'),(pg_temp.k(23),pg_temp.k(1),'Servicios básicos');
set local session_replication_role = origin;
insert into public.suppliers(id,tenant_id,name,rut) values
  (pg_temp.k(30),pg_temp.k(1),'Luz del Valle','76.111.111-1'),(pg_temp.k(31),pg_temp.k(1),'Otra empresa',null);
insert into public.purchase_invoices(id,tenant_id,invoice_number,supplier_id,supplier_name,status,date,total)
values (pg_temp.k(32),pg_temp.k(1),'8841',pg_temp.k(31),'Otra empresa','draft','2026-08-01',50000);
select pg_temp.act_as(2);

create function pg_temp.ledger() returns jsonb language sql stable as $$
  select coalesce(jsonb_object_agg(code,amount),'{}') from (
    select l.account_code as code, sum(l.debit_amount-l.credit_amount)::bigint as amount
      from public.journal_entries e join public.journal_lines l on l.entry_id=e.id and l.tenant_id=e.tenant_id
     where e.tenant_id=pg_temp.k(1) and e.status='posted'
     group by 1 having sum(l.debit_amount-l.credit_amount) <> 0) balances
$$;
-- Un gasto anotado a mano y pagado con el banco, como los de «Gastos»: su pago va dentro.
create function pg_temp.by_hand(n integer, p_total numeric, p_what text, p_method integer default 20, p_by integer default 2)
returns void language sql as $$
  insert into public.expenses(id,tenant_id,expense_number,category_id,supplier_name,document_type,issue_date,posting_status,
    payment_status,payment_method_id,payment_account_id,subtotal,tax_amount,total_amount,amount_paid,balance,notes,created_by)
  select pg_temp.k(n),pg_temp.k(1),'GTO-M-'||n,pg_temp.k(22),'Vecino','receipt','2026-08-10 15:00+00','posted','paid',m.id,m.account_id,
         p_total,0,p_total,p_total,0,p_what,pg_temp.k(p_by) from public.payment_methods m where m.id=pg_temp.k(p_method);
  insert into public.expense_lines(id,tenant_id,expense_id,line_index,account_id,account_code,account_name,description,quantity,
    unit_price,subtotal,tax_rate,tax_amount,total)
  values (pg_temp.k(n+1000),pg_temp.k(1),pg_temp.k(n),0,pg_temp.k(12),'6190','Gastos generales',p_what,1,p_total,p_total,0,0,p_total);
$$;
select pg_temp.by_hand(40,19980,'Dominio');
select pg_temp.by_hand(41,7000,'Huincha',21);
select pg_temp.by_hand(42,3000,'Pasaje',21,3);
select pg_temp.by_hand(43,4000,'Transferido',20,3);

create temp table statement on commit drop as
select public.save_bank_statement_import_v1('gastos:leer',repeat('c',64),repeat('d',64),pg_temp.k(10),
  '{"source_type":"pdf_text","parser_name":"banco_chile_statement","filename_extension":"pdf"}',
  jsonb_agg(jsonb_build_object('source_row_id',label,'ordinal',n,'booking_date',day,
    'direction','debit','amount',amount,'description',label,'normalized_description',lower(label),
    'source_page',1,'source_line_start',n,'source_line_end',n,'fingerprint',repeat(n::text,64)) order by n)) as receipt
  from (values (1,'Pago Luz Valle','2026-08-10',23800),(2,'Traspaso A: Familiar','2026-08-11',100000),
               (3,'Pago Dominio','2026-08-12',19980),(4,'Pago Servicio Uno','2026-08-13',11900),
               (5,'Traspaso A: Vecino','2026-08-14',4000),(6,'Pago Servicio Dos','2026-08-15',5950)) r(n,label,day,amount);
create function pg_temp.movement(n integer) returns uuid language sql stable as $$
  select (receipt->'rows'->(n-1)->>'row_id')::uuid from statement
$$;
create function pg_temp.new_expense(n integer, p_what text) returns jsonb language sql as $$
  select jsonb_build_object('row_id',pg_temp.movement(n),'action','create_expense','expense',jsonb_build_object(
    'account_id',pg_temp.k(12),'description',p_what,'supplier_name','Luz Valle Ltda','payment_method_id',pg_temp.k(20)))
$$;
create function pg_temp.association(n integer, p_expense integer, p_amount numeric) returns jsonb language sql as $$
  select jsonb_build_object('row_id',pg_temp.movement(n),'action','associate_existing','allocations',jsonb_build_array(
    jsonb_build_object('row_id',pg_temp.movement(n),'target_kind','expense','target_id',pg_temp.k(p_expense),
      'bank_amount',p_amount,'target_amount',p_amount,'match_kind','direct','confidence','high','provider','none','instrument','unknown')))
$$;
create temp table books on commit drop as select 'antes de conciliar'::text as moment, pg_temp.ledger() as ledger;
select lives_ok(format('select public.apply_bank_reconciliation_actions_v3(%L,%s,%L,%L)',
  (select receipt->>'import_id' from statement),(select receipt->>'revision' from statement),'gastos:aplicar',
  jsonb_build_array(
    pg_temp.new_expense(1,'Pago luz'),
    jsonb_build_object('row_id',pg_temp.movement(2),'action','split','split',jsonb_build_object('payment_method_id',pg_temp.k(20),
      'parts',jsonb_build_array(
        jsonb_build_object('account_id',pg_temp.k(12),'amount',40000,'description','Contador','supplier_name','Contador'),
        jsonb_build_object('account_id',pg_temp.k(13),'amount',25000,'description','Luz de julio'),
        jsonb_build_object('account_id',pg_temp.k(14),'amount',35000,'description','IVA de julio')))),
    pg_temp.association(3,40,19980),
    pg_temp.new_expense(4,'Servicio uno'),
    pg_temp.association(5,43,4000),
    pg_temp.new_expense(6,'Servicio dos'))),'se concilian los seis movimientos');
-- Se anotaron hace días: lo del primer minuto de un gasto es parte de anotarlo.
create function pg_temp.born(n integer, p_what text default null) returns uuid language sql stable as $$
  select e.id from public.bank_reconciliation_allocations a
    join public.expense_payments p on p.id=a.target_id join public.expenses e on e.id=p.expense_id
   where a.row_id=pg_temp.movement(n) and a.target_kind='expense_payment' and (p_what is null or e.notes=p_what)
$$;
set local session_replication_role = replica;
update public.expenses set created_at='2026-08-20 12:00+00' where tenant_id=pg_temp.k(1);
update public.expense_lines set created_at='2026-08-20 12:00+00' where tenant_id=pg_temp.k(1);
set local session_replication_role = origin;
insert into books select 'conciliado', pg_temp.ledger();

-- Lo que manda la app: el gasto como está, con lo que alguien cambió.
create function pg_temp.payload(p_expense uuid, p_changes jsonb default '{}') returns jsonb language sql stable as $$
  select jsonb_build_object('category_id',e.category_id,'supplier_id',e.supplier_id,'supplier_name',e.supplier_name,
    'supplier_rut',e.supplier_rut,'document_type',e.document_type,'document_number',e.document_number,
    'issue_date',e.issue_date,'payment_method_id',e.payment_method_id,'payment_account_id',e.payment_account_id,
    'notes',e.notes,'reference',e.reference,'account_id',l.account_id,'description',l.description,
    'total_amount',e.total_amount) || p_changes
    from public.expenses e join public.expense_lines l on l.expense_id=e.id where e.id=p_expense
$$;
create function pg_temp.save(p_key text, p_expense uuid, p_changes jsonb default '{}') returns jsonb language sql as $$
  select public.save_expense_aggregate(p_key,p_expense,(select updated_at from public.expenses where id=p_expense),
    pg_temp.payload(p_expense,p_changes))
$$;
create function pg_temp.entry(p_expense uuid, p_module text) returns public.journal_entries language sql stable as $$
  select j from public.journal_entries j where j.tenant_id=pg_temp.k(1) and j.source_module=p_module and j.reversal_of_id is null
     and j.source_document_id = case when p_module='expenses' then p_expense
           else (select p.id from public.expense_payments p where p.expense_id=p_expense) end
$$;
create function pg_temp.lines(p_entry uuid) returns text language sql stable as $$
  select string_agg(l.account_code||' '||(l.debit_amount-l.credit_amount)::bigint
           ||coalesce(' '||(select s.name from public.suppliers s where s.party_id=l.counterparty_party_id and s.tenant_id=l.tenant_id),''),
           ' | ' order by l.account_code) from public.journal_lines l where l.entry_id=p_entry
$$;
create function pg_temp.op(n integer) returns text language sql immutable as $$ select 'gasto:prueba:'||n $$;

-- ───────────── Permisos ─────────────
select ok(has_function_privilege('authenticated','public.remove_expense_v1(uuid,text)','execute')
      and has_function_privilege('authenticated','public.expense_bank_v1(uuid)','execute')
      and not has_function_privilege('anon','public.remove_expense_v1(uuid,text)','execute')
      and not has_function_privilege('anon','public.expense_bank_v1(uuid)','execute')
      and not has_function_privilege('authenticated','public.bank_undo_row_internal(uuid,uuid,uuid,text,text,boolean)','execute')
      and not has_function_privilege('authenticated','public.bank_reverse_expense_internal(uuid,uuid,uuid,numeric,uuid,text)','execute')
      and not has_function_privilege('service_role','public.remove_expense_v1(uuid,text)','execute'),
  'se expone eliminar y preguntar por el movimiento, nada más');

-- ───────────── De qué movimiento salió ─────────────
select is(public.expense_bank_v1(pg_temp.born(1)),jsonb_build_object('row_id',pg_temp.movement(1),'origin','born',
  'booked_on','2026-08-10','text','Pago Luz Valle','amount',23800.00,'can_correct',true,'can_remove',true),
  'la ficha sabe de qué movimiento salió');
select is(public.expense_bank_v1(pg_temp.born(2,'Contador'))->'others',
  '[{"what":"IVA de julio","amount":35000.00},{"what":"Luz de julio","amount":25000.00}]'::jsonb,
  'y qué más pagó ese movimiento');
select is(public.expense_bank_v1(pg_temp.k(40))->>'origin','linked','uno anotado a mano y calzado después');
select is(public.expense_bank_v1(pg_temp.k(41)),null,'uno en efectivo no tiene movimiento');
select pg_temp.act_as(3);
select is(public.expense_bank_v1(pg_temp.born(1)),null,'quien no lleva la contabilidad no pregunta por los de otro');
select is(public.expense_bank_v1(pg_temp.k(43))-'row_id','{"origin":"linked","booked_on":"2026-08-14","text":"Traspaso A: Vecino",
  "amount":4000.00,"can_correct":true,"can_remove":true}'::jsonb,'por el suyo, sí');
select pg_temp.act_as(102);
select is(public.expense_bank_v1(pg_temp.born(1)),null,'otro taller no ve nada');
select pg_temp.act_as(2);

-- ───────────── Corregir ─────────────
create temp table paid on commit drop as
select to_jsonb(pg_temp.entry(pg_temp.born(1),'expense_payments')) entry,
       (select jsonb_agg(to_jsonb(l)-'counterparty_party_id'-'counterparty_context'-'updated_at' order by l.id) from public.journal_lines l
         where l.entry_id=(pg_temp.entry(pg_temp.born(1),'expense_payments')).id) lines,
       (select to_jsonb(p) from public.expense_payments p where p.expense_id=pg_temp.born(1)) payment,
       (select jsonb_agg(to_jsonb(a) order by a.id) from public.bank_reconciliation_allocations a where a.tenant_id=pg_temp.k(1)) links,
       (select jsonb_agg(to_jsonb(d) order by d.id) from public.bank_reconciliation_row_decisions d where d.tenant_id=pg_temp.k(1)) decisions;
select is((pg_temp.save(pg_temp.op(1),pg_temp.born(1),jsonb_build_object('description','Luz de agosto','notes','Luz de agosto',
    'account_id',pg_temp.k(13),'category_id',pg_temp.k(23),'supplier_id',pg_temp.k(30),'supplier_name','Luz del Valle',
    'supplier_rut','76.111.111-1','document_type','invoice','document_number','4471','reference','4471'))->>'replayed')::boolean,
  false,'se corrige qué fue, proveedor, categoría y documento');
select results_eq($q$select e.notes,l.description,l.account_code,e.supplier_id,e.document_type,e.document_number,e.subtotal::integer,
    e.tax_amount::integer,e.total_amount::integer,e.amount_paid::integer,e.balance::integer,e.payment_status,e.posting_status,
    e.payment_method_id,e.issue_date from public.expenses e join public.expense_lines l on l.expense_id=e.id where e.id=pg_temp.born(1)$q$,
  $q$values ('Luz de agosto','Luz de agosto','6202',pg_temp.k(30),'invoice','4471',20000,3800,23800,23800,0,'paid','posted',
    pg_temp.k(20),'2026-08-10 12:00+00'::timestamptz)$q$,'queda como se pidió, con el monto, el medio y la fecha del banco');
select is(pg_temp.lines((pg_temp.entry(pg_temp.born(1),'expenses')).id),
  '2105 -23800 Luz del Valle | 2120 3800 Luz del Valle | 6202 20000 Luz del Valle','su asiento cuadra, con el IVA aparte');
select is((select to_jsonb(pg_temp.entry(pg_temp.born(1),'expense_payments'))-'updated_at' from paid),(select entry-'updated_at' from paid),
  'el asiento del pago es el mismo');
select is((select jsonb_agg(to_jsonb(l)-'counterparty_party_id'-'counterparty_context'-'updated_at' order by l.id) from public.journal_lines l
     where l.entry_id=(pg_temp.entry(pg_temp.born(1),'expense_payments')).id),(select lines from paid),'con las mismas cuentas y montos');
select is(pg_temp.lines((pg_temp.entry(pg_temp.born(1),'expense_payments')).id),'1110 -23800 Luz del Valle | 2105 23800 Luz del Valle',
  'y la misma contraparte: el proveedor no queda debiendo');
select is((select to_jsonb(p) from public.expense_payments p where p.expense_id=pg_temp.born(1)),(select payment from paid),'el pago no se toca');
select is((select jsonb_agg(to_jsonb(a) order by a.id) from public.bank_reconciliation_allocations a where a.tenant_id=pg_temp.k(1)),
  (select links from paid),'el movimiento sigue calzado con el mismo pago');
select is((select jsonb_agg(to_jsonb(d) order by d.id) from public.bank_reconciliation_row_decisions d where d.tenant_id=pg_temp.k(1)),
  (select decisions from paid),'y su decisión no cambia');
select is(pg_temp.ledger()-'6190'-'6202'-'2120',(select ledger-'6190'-'6202'-'2120' from books where moment='conciliado'),
  'ni el banco ni lo que se debe se mueven');
select is((select (ledger->>'6190')::integer-(pg_temp.ledger()->>'6190')::integer from books where moment='conciliado'),23800,
  'sale entero de la cuenta donde estaba');
select is((select count(*) from public.journal_supersession_evidence v where v.tenant_id=pg_temp.k(1)
    and v.source_reference=(select expense_number from public.expenses where id=pg_temp.born(1))),1::bigint,'el asiento anterior queda archivado');

create temp table fixed on commit drop as select pg_temp.payload(pg_temp.born(1)) as payload, pg_temp.ledger() as ledger;
select throws_ok(format('select pg_temp.save(%L,%L,%L)',pg_temp.op(2),pg_temp.born(1),'{"total_amount":23000}'),'23514',
  'El monto, el medio y la fecha son del movimiento del banco','el monto no cambia');
select throws_ok(format('select pg_temp.save(%L,%L,%L)',pg_temp.op(3),pg_temp.born(1),jsonb_build_object('payment_method_id',pg_temp.k(21))),'23514',
  'El monto, el medio y la fecha son del movimiento del banco','el medio no cambia');
select throws_ok(format('select pg_temp.save(%L,%L,%L)',pg_temp.op(4),pg_temp.born(1),'{"issue_date":"2026-08-11T15:00:00Z"}'),'23514',
  'El monto, el medio y la fecha son del movimiento del banco','el día no cambia');
select is(jsonb_build_object('payload',pg_temp.payload(pg_temp.born(1)),'ledger',pg_temp.ledger()),(select to_jsonb(f) from fixed f),
  'lo rechazado no deja nada a medias');
select lives_ok(format('select pg_temp.save(%L,%L,%L)',pg_temp.op(5),pg_temp.born(1),'{"issue_date":"2026-08-10T20:30:00Z"}'),
  'otra hora del mismo día se acepta');
select is((select issue_date from public.expenses where id=pg_temp.born(1)),'2026-08-10 12:00+00'::timestamptz,'y queda la del movimiento');
update public.payment_methods set is_active=false where id=pg_temp.k(20);
select lives_ok(format('select pg_temp.save(%L,%L,%L)',pg_temp.op(6),pg_temp.born(1),'{"supplier_id":null,"supplier_name":"Sin ficha"}'),
  'se corrige aunque su medio ya no se ofrezca');
update public.payment_methods set is_active=true where id=pg_temp.k(20);
select is(pg_temp.lines((pg_temp.entry(pg_temp.born(1),'expense_payments')).id)||' / '||pg_temp.lines((pg_temp.entry(pg_temp.born(1),'expenses')).id),
  '1110 -23800 | 2105 23800 / 2105 -23800 | 2120 3800 | 6202 20000','sin proveedor, tampoco lo nombra el asiento de su pago');
select lives_ok(format('select pg_temp.save(%L,%L,%L)',pg_temp.op(7),pg_temp.born(1),'{"document_type":"receipt"}'),'de factura a boleta');
select is((select subtotal||' '||tax_amount||' '||total_amount from public.expenses where id=pg_temp.born(1)),'23800.00 0.00 23800.00','sin IVA');
select is((pg_temp.save(pg_temp.op(8),pg_temp.born(2,'Contador'),jsonb_build_object('supplier_id',pg_temp.k(31),'supplier_name','Otra empresa'))
  ->'expense'->>'total_amount')::numeric::integer,40000,'una parte de un movimiento dividido también se corrige');

-- Lo anotado a mano y ya calzado: tampoco cambia de monto. Sin calzar, como siempre.
select throws_ok(format('select pg_temp.save(%L,%L,%L)',pg_temp.op(9),pg_temp.k(40),'{"total_amount":20000}'),'23514',
  'El monto, el medio y la fecha son del movimiento del banco','calzado con la cartola, su monto es el del banco');
select lives_ok(format('select pg_temp.save(%L,%L,%L)',pg_temp.op(10),pg_temp.k(40),'{"description":"Dominio .cl","notes":"Dominio .cl"}'),
  'lo demás se corrige');
select is(pg_temp.lines((pg_temp.entry(pg_temp.k(40),'expenses')).id),'1110 -19980 | 6190 19980','y su asiento sigue saliendo del banco');
select is((pg_temp.save(pg_temp.op(11),pg_temp.k(41),jsonb_build_object('total_amount',8000,'payment_method_id',pg_temp.k(20),
    'payment_account_id',pg_temp.k(10),'issue_date','2026-08-09T15:00:00Z'))->'expense'->>'total_amount')::numeric::integer,8000,
  'uno sin calzar cambia de monto, medio y fecha');
select is(pg_temp.lines((pg_temp.entry(pg_temp.k(41),'expenses')).id),'1110 -8000 | 6190 8000','con su asiento');
select is((select count(*) from public.journal_entries e where e.tenant_id=pg_temp.k(1) and
   (select sum(l.debit_amount)<>sum(l.credit_amount) or sum(l.debit_amount)<>e.total_debit from public.journal_lines l where l.entry_id=e.id)),
  0::bigint,'todos los asientos cuadran');

-- ───────────── Lo corregido es lo que se propone ─────────────
create temp table learned on commit drop as
select d from jsonb_array_elements(public.get_bank_reconciliation_candidates_v2(pg_temp.k(10),'2026-08-01','2026-08-31')->'decisions') d;
select is((select d->>'account_id'||' '||(d->>'supplier_name')||' '||(d->>'text') from learned where d->>'description'='Pago Luz Valle'),
  pg_temp.k(13)||' Sin ficha Luz de agosto','la cuenta, el nombre y qué fue son los corregidos');
select is((select d->>'account_id' from learned where d->>'description'='Pago Servicio Uno'),pg_temp.k(12)::text,'sin corregir, la de siempre');
select is((select d->>'account_id' from learned where d->>'description'='Traspaso A: Familiar'),null,'uno dividido no tiene una cuenta');
select is((select string_agg((p->>'description')||' '||(p->>'account_id')||' '||coalesce(p->>'supplier_name','-')||' '||(p->>'amount')::numeric::integer,' | ' order by p->>'description')
    from learned, jsonb_array_elements(d->'parts') p where d->>'action'='split'),
  'Contador '||pg_temp.k(12)||' Otra empresa 40000 | IVA de julio '||pg_temp.k(14)||' - 35000 | Luz de julio '||pg_temp.k(13)||' - 25000',
  'y sus partes, como quedaron');

-- ───────────── Quién y cuándo ─────────────
create temp table story on commit drop as
select c, n from jsonb_array_elements(public.change_history_v1('expense',pg_temp.born(1)::text)->'changes') with ordinality x(c,n);
select is((select string_agg((c->>'aspect')||': '||coalesce(c->>'before','∅')||' → '||coalesce(c->>'after','∅'),E'\n' order by c->>'aspect') from story where c->>'aspect'<>'created'),
$t$category: Gastos generales → Luz
description: Pago luz → Luz de agosto
document: other → receipt
document_number: ∅ → 4471
supplier: Luz Valle Ltda → Sin ficha$t$,'cada dato una vez, de lo que era a lo que quedó');
select is((select distinct c->'actor'->>'name' from story where c->>'aspect'<>'created'),'Ana Soto','firmado');
select is((select c->>'what' from story where c->>'aspect'='created'),'bank','y dice que salió del banco');
select is((public.change_marks_v1('expense',array[pg_temp.born(1)::text,pg_temp.k(41)::text],array['last'])->(pg_temp.k(41)::text)->'last'->'actor'->>'mine')::boolean,
  true,'la marca de uno que corrigió quien mira');
select pg_temp.act_as(3);
select is(jsonb_array_length(public.change_history_v1('expense',pg_temp.born(1)::text)->'changes'),0,'la historia de un gasto ajeno no se lee');
select is(jsonb_array_length(public.change_history_v1('expense',pg_temp.k(42)::text)->'changes'),1,'la del propio, sí');
select pg_temp.act_as(102);
select is(jsonb_array_length(public.change_history_v1('expense',pg_temp.born(1)::text)->'changes'),0,'otro taller no la lee');
select pg_temp.act_as(2);

-- ───────────── Eliminar ─────────────
-- Por fuera del comando no queda un movimiento calzado con nada.
select throws_ok(format('delete from public.expense_payments where expense_id=%L',pg_temp.born(4)),'23503',
  'Este gasto salió del banco: se elimina desde su ficha y su movimiento vuelve a quedar por aclarar','borrar su pago directo se rechaza');
select throws_ok(format('delete from public.expenses where id=%L',pg_temp.born(4)),'23503',
  'Este gasto salió del banco: se elimina desde su ficha y su movimiento vuelve a quedar por aclarar','borrar el gasto directo, también');

insert into public.expense_links(tenant_id,expense_id,purchase_invoice_id,link_kind) values (pg_temp.k(1),pg_temp.born(4),pg_temp.k(32),'delivery');
create temp table leaving on commit drop as select pg_temp.born(1) corrected, pg_temp.born(4) plain, pg_temp.born(2,'Contador') part, pg_temp.born(2,'Luz de julio') sibling,
  pg_temp.ledger() ledger;
select pg_temp.act_as(3);
select throws_like(format('select public.remove_expense_v1(%L,%L)',(select plain from leaving),pg_temp.op(20)),'%expense_of_another_person%',
  'quien no lleva la contabilidad no elimina el de otro');
select pg_temp.act_as(102);
select throws_like(format('select public.remove_expense_v1(%L,%L)',(select plain from leaving),pg_temp.op(21)),'%Este gasto ya no está%','otro taller no lo encuentra');
select pg_temp.act_as(2);
select is(public.remove_expense_v1((select plain from leaving),pg_temp.op(22)),
  jsonb_build_object('outcome','void','row_id',pg_temp.movement(4),'replayed',false),'el que nació del banco queda anulado');
select is(pg_temp.ledger(),(select ledger||jsonb_build_object('1110',(ledger->>'1110')::integer+11900,'6190',(ledger->>'6190')::integer-11900) from leaving),
  'el banco y su cuenta vuelven a como estaban antes de anotarlo');
select results_eq($q$select e.posting_status,e.payment_status,d.disposition,d.action_kind,
    (select count(*)::integer from public.bank_reconciliation_allocations a where a.row_id=d.row_id),
    (select count(*)::integer from public.expense_links l where l.expense_id=e.id),
    (select count(*)::integer from public.journal_entries j where j.reversal_of_id is not null and j.source_module='bank_reconciliation_undo')
    from public.expenses e, public.bank_reconciliation_row_decisions d where e.id=(select plain from leaving) and d.row_id=pg_temp.movement(4)$q$,
  $q$values ('void','void','pending','pending',0,0,2)$q$,'su movimiento queda por aclarar y la compra sin ese flete');
select is((select change_actor->>'name'||' '||reason from public.bank_reconciliation_undos where row_id=pg_temp.movement(4)),'Ana Soto Gasto eliminado',
  'con quién lo eliminó');
select ok((select public.bank_held_internal(pg_temp.k(1),pg_temp.k(10),r) from public.bank_statement_rows r where r.id=pg_temp.movement(4)),
  'el banco no lo vuelve a cerrar solo: lo pregunta');
select is(public.remove_expense_v1((select plain from leaving),pg_temp.op(22))->>'replayed','true','repetir no hace nada más');
select is(public.remove_expense_v1((select plain from leaving),pg_temp.op(23))->>'outcome','void','ni con otra llave');
select is((select count(*) from public.bank_reconciliation_undos where tenant_id=pg_temp.k(1)),1::bigint,'un solo deshacer');
select is((select c->>'aspect'||' '||(c->>'what')||' '||(c->'actor'->>'name') from jsonb_array_elements(
    public.change_history_v1('expense',(select plain from leaving)::text)->'changes') c limit 1),'status void Ana Soto','y su historia lo dice');

select is(public.remove_expense_v1((select corrected from leaving),pg_temp.op(24))->>'outcome','void','uno ya corregido también se elimina');
select is((pg_temp.ledger()->>'6202')::integer,25000,'y sale de la cuenta en que quedó');

update leaving set ledger=pg_temp.ledger();
select is(public.remove_expense_v1((select part from leaving),pg_temp.op(25))->>'outcome','void','una parte de un movimiento dividido');
select results_eq($q$select (select string_agg(posting_status,',') from public.expenses where id in (select part from leaving union select sibling from leaving)),
    (select disposition from public.bank_reconciliation_row_decisions where row_id=pg_temp.movement(2)),
    (select count(*)::integer from public.bank_reconciliation_allocations where row_id=pg_temp.movement(2)),
    (select cardinality(expense_ids) from public.bank_reconciliation_undos where row_id=pg_temp.movement(2)),
    (select jsonb_array_length(reversals) from public.bank_reconciliation_undos where row_id=pg_temp.movement(2))$q$,
  $q$values ('void,void','pending',0,2,5)$q$,'vuelven todas: el movimiento es uno solo');
select is(pg_temp.ledger(),(select jsonb_strip_nulls(ledger||jsonb_build_object('1110',(ledger->>'1110')::integer+100000,
    '6190',(ledger->>'6190')::integer-40000,'6202',null,'2150',null)) from leaving),'cada cuenta vuelve a como estaba');
select is((select count(*) from public.inventory_accounting_operations o where o.document_id in (select part from leaving union select sibling from leaving)
    and o.document_type='expense' and o.new_status='void' and o.outcome='completed'),2::bigint,'cada parte deja su propio rastro');

-- Calzado: se elimina, y el movimiento vuelve.
select is(public.remove_expense_v1(pg_temp.k(40),pg_temp.op(26)),jsonb_build_object('outcome','deleted','row_id',pg_temp.movement(3),'replayed',false),
  'uno anotado a mano y calzado se elimina');
select is((select disposition||' '||(select count(*) from public.bank_reconciliation_allocations a where a.row_id=d.row_id)
     from public.bank_reconciliation_row_decisions d where d.row_id=pg_temp.movement(3)),'pending 0','y suelta su movimiento');
select is(public.remove_expense_v1(pg_temp.k(40),pg_temp.op(26)),'{"outcome":"deleted","replayed":true}'::jsonb,'repetir no falla');
select is(public.remove_expense_v1(pg_temp.k(41),pg_temp.op(27))-'replayed','{"outcome":"deleted"}'::jsonb,'uno sin banco, como siempre');
select is((select count(*) from public.journal_entries where source_module='expenses' and source_document_id in (pg_temp.k(40),pg_temp.k(41))),0::bigint,
  'con sus asientos');
select pg_temp.act_as(3);
select is(public.remove_expense_v1(pg_temp.k(43),pg_temp.op(28))->>'outcome','deleted','quien compra elimina el suyo aunque esté calzado');
select is((select disposition from public.bank_reconciliation_row_decisions where row_id=pg_temp.movement(5)),'pending','y tampoco queda suelto');
select pg_temp.act_as(2);
select is((select count(*) from public.bank_reconciliation_allocations a where a.tenant_id=pg_temp.k(1)
   and not public.bank_target_live_internal(a.tenant_id,a.target_kind,a.target_id)),0::bigint,'ningún movimiento calzado con algo que ya no vale');
-- Nómina.
insert into public.employees(id,tenant_id,employee_number,first_name,last_name,job_title,salary_account_id)
values (pg_temp.k(50),pg_temp.k(1),'E-1','Dana','Vera','Mecánica',pg_temp.k(18));
set local session_replication_role = replica;
insert into public.payroll_vouchers(id,tenant_id,voucher_number,period_start,period_end,period_label,total_amount,employee_count,status)
values (pg_temp.k(51),pg_temp.k(1),'NOM-1','2026-08-10','2026-08-16','Semana 33',5950,1,'paid');
insert into public.payroll_voucher_lines(id,tenant_id,voucher_id,employee_id,employee_name,total_amount,is_included,expense_id)
values (pg_temp.k(52),pg_temp.k(1),pg_temp.k(51),pg_temp.k(50),'Dana Vera',5950,true,pg_temp.born(6));
update public.bank_reconciliation_row_decisions set action_kind='associate_existing',generated_target_kind=null,generated_target_id=null,
  action_snapshot='{"allocation_count":1}' where row_id=pg_temp.movement(6);
set local session_replication_role = origin;
create temp table salary on commit drop as select pg_temp.born(6) id;
select throws_ok(format('select pg_temp.save(%L,%L)',pg_temp.op(30),(select id from salary)),'23514','Un sueldo se corrige en su nómina','un sueldo no se corrige aquí');
select throws_ok(format('select public.remove_expense_v1(%L,%L)',(select id from salary),pg_temp.op(31)),'23514','Un sueldo se corrige en su nómina','ni se elimina');
select is(public.expense_bank_v1((select id from salary))->>'can_correct'||' '||(public.expense_bank_v1((select id from salary))->>'can_remove'),'false false',
  'y la ficha no lo ofrece');
select ok(public.revert_payroll_payment(pg_temp.k(51)),'una nómina antigua revierte su pago');
select is((select disposition||' '||(select count(*) from public.bank_reconciliation_allocations a where a.row_id=d.row_id)
     from public.bank_reconciliation_row_decisions d where d.row_id=pg_temp.movement(6)),'pending 0','y su movimiento vuelve como pregunta');

-- ───────────── Nada queda a medias, y se apaga ─────────────
select is((select count(*) from public.inventory_accounting_operations o where o.tenant_id=pg_temp.k(1) and o.document_type like 'expense%' and o.outcome<>'completed'),
  0::bigint,'todo rastro contable terminó');
select is((select count(*) from public.journal_entries e where e.tenant_id=pg_temp.k(1) and
   (select sum(l.debit_amount)<>sum(l.credit_amount) or sum(l.debit_amount)<>e.total_debit from public.journal_lines l where l.entry_id=e.id)),
  0::bigint,'y todos los asientos cuadran');

select is((public.apply_bank_reconciliation_actions_v3(i.id,i.revision,'gastos:otra-vez',jsonb_build_array(
    pg_temp.new_expense(1,'Luz otra vez'),pg_temp.new_expense(2,'Todo junto'),jsonb_build_object('row_id',pg_temp.movement(3),'action','pending'),
    jsonb_build_object('row_id',pg_temp.movement(4),'action','split','split',jsonb_build_object('payment_method_id',pg_temp.k(20),'parts',jsonb_build_array(
      jsonb_build_object('account_id',pg_temp.k(12),'amount',1900,'description','Una'),jsonb_build_object('account_id',pg_temp.k(13),'amount',10000,'description','Otra')))),
    jsonb_build_object('row_id',pg_temp.movement(5),'action','pending'),jsonb_build_object('row_id',pg_temp.movement(6),'action','pending')))
  ->>'created_expense_count')::integer,4,'una persona vuelve a decidir los movimientos')
  from public.bank_statement_imports i where i.id=(select (receipt->>'import_id')::uuid from statement where receipt is not null);
select is(jsonb_array_length(public.undo_bank_reconciliation_v1(pg_temp.movement(4),'Mal dividido',pg_temp.op(40))->'expense_ids'),2,
  'también se deshace uno dividido desde Conciliación, sin asiento aparte');
insert into public.company_settings(tenant_id,key,value) values (pg_temp.k(1),'expense_from_bank_mode','off');
select throws_like(format('select pg_temp.save(%L,%L)',pg_temp.op(41),pg_temp.born(1)),'%require the advanced payment workflow%','apagado: guardar responde como antes');
select is(public.expense_bank_v1(pg_temp.born(1)),jsonb_build_object('row_id',pg_temp.movement(1),'can_correct',false,'can_remove',false),
  'apagado: la ficha sólo lleva al banco');
select lives_ok(format('delete from public.expense_payments where expense_id=%L',pg_temp.born(1)),'apagado: el borrado directo pasa');

select * from finish();
rollback;
