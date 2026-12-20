-- El mismo libro y el mismo escritor para la pantalla y el reloj.
-- El motor recibe hechos, nunca acceso a una sesión ni a una cuenta bancaria.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '90s';

-- Configuración global propia. En una instalación sin URL no hay despachos.
create table public.bank_autopilot_runtime (
  singleton boolean primary key default true check(singleton),
  endpoint text, enabled boolean not null default true
);
insert into public.bank_autopilot_runtime(endpoint)
  values((select regexp_replace(endpoint,'/chat-review$','/bank-autopilot')
            from public.chat_review_runtime where singleton and endpoint ~ '/chat-review$'));

create table public.bank_autopilot_jobs (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants on delete cascade,
  account_id uuid,
  message_id uuid references public.mail_messages on delete cascade,
  import_id uuid,
  reason text not null,
  mode text not null check (mode in ('check','shadow','on')),
  state text not null default 'pending' check (state in ('pending','sent','running','done','failed','cancelled')),
  created_at timestamptz not null default clock_timestamp(),
  due_at timestamptz not null default clock_timestamp(),
  attempts integer not null default 0,
  token_hash text, lease_id uuid, lease_until timestamptz,
  error_code text, checked_equal boolean,
  -- Sólo durante el arriendo en sombra. No contiene el PDF ni su clave.
  staged jsonb, facts_hash text,
  check (message_id is not null or account_id is not null)
);
create unique index bank_mail_once on public.bank_autopilot_jobs(tenant_id,message_id,mode) where mode <> 'check' and state<>'cancelled';
create unique index bank_pending_look on public.bank_autopilot_jobs(tenant_id,account_id)
 where state='pending' and message_id is null;
create index bank_due on public.bank_autopilot_jobs(due_at) where state in ('pending','sent','running');
create index bank_finished on public.bank_autopilot_jobs(due_at) where state in ('done','failed','cancelled');
create table public.bank_autopilot_looks (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants on delete cascade,
  account_id uuid not null, job_id uuid, looked_at timestamptz not null default clock_timestamp(),
  mode text not null, reason text not null, facts_hash text not null, engine_version text not null,
  closed integer not null default 0, asked integer not null default 0, accepted boolean not null,
  result jsonb not null
);
create index bank_empty_look on public.bank_autopilot_looks(looked_at) where closed=0;
create index bank_looks_latest on public.bank_autopilot_looks(tenant_id,account_id,looked_at desc);
-- Durante los 15 días que se solapan retención y recuperación basta saber
-- que ya se leyó el correo en ese modo. Ni adjunto ni diagnóstico.
create table public.bank_mail_seen (
  message_id uuid not null references public.mail_messages on delete cascade,
  mode text not null, expires_at timestamptz not null, primary key(message_id,mode)
);
create table public.bank_questions (
  tenant_id uuid not null references public.tenants on delete cascade,
  row_id uuid primary key references public.bank_statement_rows on delete cascade,
  account_id uuid not null, version text not null, question jsonb not null,
  postponed_until timestamptz,
  check (jsonb_typeof(question->'options')='array' and jsonb_array_length(question->'options')<=4)
);
create index bank_questions_account on public.bank_questions(tenant_id,account_id);
create table public.bank_answers (
  tenant_id uuid not null references public.tenants on delete cascade,
  operation_key text not null, actor uuid not null, receipt jsonb not null,
  primary key(tenant_id,operation_key)
);
create table public.bank_watch (
  tenant_id uuid not null references public.tenants on delete cascade,
  account_id uuid not null, stamp text, slot timestamp, first_on_month date,
  primary key(tenant_id,account_id)
);
do $tables$
declare t text; a text;
begin
  foreach t in array array['bank_autopilot_runtime','bank_mail_seen','bank_autopilot_jobs','bank_autopilot_looks','bank_questions','bank_answers','bank_watch'] loop
    execute format('alter table public.%I enable row level security',t);
    execute format('revoke all on public.%I from public,anon,authenticated,service_role',t);
  end loop;
  foreach t in array array['bank_statement_imports','bank_reconciliation_sessions',
    'bank_reconciliation_allocations','bank_reconciliation_operations','bank_reconciliation_row_decisions'] loop
    a := case when t='bank_reconciliation_row_decisions' then 'decided_by' else 'created_by' end;
    execute format('alter table public.%I add automatic boolean not null default false,
      alter column %I drop not null, add check (automatic = (%I is null))',t,a,a);
  end loop;
end $tables$;
alter table public.bank_reconciliation_row_decisions
  add evidence text, add close_kind text, add rule_id uuid, add look_id uuid references public.bank_autopilot_looks;
-- Una regla se puede eliminar. La decisión conserva su id y la evidencia que regía entonces.
revoke execute on function public.apply_bank_reconciliation_v1(uuid,bigint,text,jsonb,jsonb)
  from public,anon,authenticated,service_role;

-- La fecha de arranque de cada cuenta sobrevive a la limpieza de miradas vacías.
create function public.bank_started_internal() returns trigger
language plpgsql security invoker set search_path=pg_catalog,public as $$
begin
  insert into public.bank_watch(tenant_id,account_id,first_on_month)
    values(new.tenant_id,new.account_id,date_trunc('month',public.tenant_business_date(new.tenant_id,new.looked_at)::timestamp)::date)
    on conflict(tenant_id,account_id) do update
      set first_on_month=least(bank_watch.first_on_month,excluded.first_on_month)
      where bank_watch.first_on_month is null or bank_watch.first_on_month>excluded.first_on_month;
  return null;
end $$;
create trigger bank_started after insert on public.bank_autopilot_looks
  for each row when (new.mode='on') execute function public.bank_started_internal();

create function public.bank_enabled_internal() returns boolean
language sql stable security invoker set search_path=pg_catalog,public as $$
  select exists(select from public.bank_autopilot_runtime where singleton and enabled)
$$;

create function public.bank_mode_internal(t uuid) returns text
language sql stable security invoker set search_path=pg_catalog,public as $$
  select coalesce((select lower(btrim(value)) from public.company_settings
    where public.bank_enabled_internal() and tenant_id=t and key='bank_autopilot_mode' and lower(btrim(value)) in ('on','shadow')), 'off')
$$;

create function public.bank_lock_internal(t uuid) returns void
language sql security invoker set search_path=pg_catalog,public as $$
  select pg_advisory_xact_lock(hashtextextended(t::text || ':bank-reconciliation',0))
$$;

create function public.bank_request_look_internal(t uuid,a uuid,why text) returns void
language plpgsql security invoker set search_path=pg_catalog,public as $$
declare m text := public.bank_mode_internal(t); job uuid;
begin
  if m='off' then return; end if;
  if exists (select from public.bank_statement_imports i
    join public.bank_statement_rows r on r.import_id=i.id
    left join public.bank_reconciliation_row_decisions d on d.row_id=r.id
    where i.tenant_id=t and i.erp_account_id=a and coalesce(d.disposition,'pending')='pending'
      and r.booking_date between public.tenant_business_date(t,now())-119 and public.tenant_business_date(t,now())
      and not (select is_settled from public.bank_statement_row_repeat_internal(t,r.id))) then
    insert into public.bank_autopilot_jobs(tenant_id,account_id,reason,mode)
    values(t,a,why,m) on conflict do nothing returning id into job;
    if job is not null and why in ('import','rule','answer') then
      perform public.bank_dispatch_internal(job);
    end if;
  end if;
end $$;

create function public.bank_busy_internal(t uuid,a uuid) returns boolean
language sql stable security invoker set search_path=pg_catalog,public as $$
  select exists (select from public.bank_reconciliation_sessions s
    where s.tenant_id=t and s.erp_account_id=a and s.updated_by is not null
      and (s.revision>1 or s.draft <> '{}'::jsonb)
      and s.updated_at>clock_timestamp()-interval '20 minutes')
$$;


-- Las políticas genéricas de ajustes sólo separan talleres. El permiso para
-- activar que se escriba en el libro es el mismo de la conciliación.
create function public.bank_setting_internal() returns trigger
language plpgsql security definer set search_path=pg_catalog,public as $$
declare t uuid; prev boolean:=tg_op<>'INSERT' and old.key='bank_autopilot_mode';
  following boolean:=tg_op<>'DELETE' and new.key='bank_autopilot_mode';
begin
  if prev or following then
    if auth.uid() is not null or current_setting('role',true) in ('anon','authenticated') then
      t:=public.bank_actor_internal();
      if (prev and old.tenant_id is distinct from t) or (following and new.tenant_id is distinct from t)
        then raise exception using errcode='42501',message='accounting_access_required'; end if;
    end if;
    if following and coalesce(lower(btrim(new.value)),'') not in ('off','shadow','on') then
      raise exception 'bank_mode_invalid'; end if;
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end $$;
create trigger bank_accounting_setting before insert or update of key,value,tenant_id or delete on public.company_settings
  for each row execute function public.bank_setting_internal();

-- Deshacer cambia la resolución activa. El libro y la evidencia se conservan.
create table if not exists public.bank_reconciliation_undos (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete restrict,
  account_id uuid not null,
  import_id uuid not null,
  row_id uuid not null,
  fingerprint text not null,
  decision_id uuid not null,
  decision jsonb not null check (jsonb_typeof(decision) = 'object'),
  allocations jsonb not null check (jsonb_typeof(allocations) = 'array'),
  expense_id uuid references public.expenses(id) on delete restrict,
  reversals jsonb not null check (jsonb_typeof(reversals) = 'array'),
  reason text not null check (length(btrim(reason)) between 1 and 500),
  operation_key text not null check (length(btrim(operation_key)) between 1 and 180),
  receipt jsonb not null check (jsonb_typeof(receipt) = 'object'),
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default clock_timestamp(),
  unique (tenant_id, operation_key),
  unique (tenant_id, decision_id),
  foreign key (tenant_id, import_id) references public.bank_statement_imports(tenant_id, id) on delete restrict,
  foreign key (tenant_id, row_id) references public.bank_statement_rows(tenant_id, id) on delete restrict,
  foreign key (tenant_id, account_id) references public.accounts(tenant_id, id) on delete restrict
);
create index if not exists bank_undos_row on public.bank_reconciliation_undos(tenant_id, row_id, created_at desc);
create index if not exists bank_undos_fingerprint on public.bank_reconciliation_undos(tenant_id, account_id, fingerprint);
create index if not exists bank_undos_import on public.bank_reconciliation_undos(tenant_id, import_id);
create unique index if not exists bank_undos_expense on public.bank_reconciliation_undos(tenant_id, expense_id)
  where expense_id is not null;
alter table public.bank_reconciliation_undos enable row level security;
revoke all on public.bank_reconciliation_undos from public, anon, authenticated, service_role;

create or replace function public.bank_undo_immutable_internal()
returns trigger language plpgsql security invoker set search_path = pg_catalog
as $$
begin
  raise exception using errcode = '55000', message = 'bank_undo_immutable';
end;
$$;
revoke all on function public.bank_undo_immutable_internal() from public, anon, authenticated, service_role;
drop trigger if exists bank_undo_immutable on public.bank_reconciliation_undos;
create trigger bank_undo_immutable before update or delete or truncate on public.bank_reconciliation_undos
  for each statement execute function public.bank_undo_immutable_internal();

create index if not exists bank_reversal_by_original
  on public.journal_entries(tenant_id,reversal_of_id) where reversal_of_id is not null;

-- También en la proyección de candidatos y en la validación al aplicar.
-- Un reverso deja vigente el original físicamente. Ninguno de los dos
-- representa dinero disponible para una nueva asociación.
create or replace function public.bank_target_live_internal(p_tenant_id uuid, p_kind text, p_id uuid)
returns boolean language sql stable security invoker set search_path = pg_catalog, public
as $$
  select case p_kind
    when 'journal_entry' then exists (
      select from public.journal_entries e
       where e.tenant_id = p_tenant_id and e.id = p_id and e.status = 'posted'
         and e.reversal_of_id is null
         and not exists (select from public.journal_entries r
                          where r.tenant_id = p_tenant_id and r.reversal_of_id = e.id))
    when 'expense_payment' then exists (
      select from public.expense_payments p
        join public.expenses e on e.tenant_id = p.tenant_id and e.id = p.expense_id
       where p.tenant_id = p_tenant_id and p.id = p_id and p.reversal_of_id is null
         and e.posting_status <> 'void' and e.payment_status <> 'void'
         and not exists (select from public.expense_payments r
                          where r.tenant_id = p_tenant_id and r.reversal_of_id = p.id))
    when 'expense' then exists (
      select from public.expenses e where e.tenant_id = p_tenant_id and e.id = p_id
        and e.posting_status <> 'void' and e.payment_status <> 'void')
    when 'sales_payment' then exists (
      select from public.sales_payments p join public.sales_invoices i on i.tenant_id=p.tenant_id and i.id=p.invoice_id
       where p.tenant_id=p_tenant_id and p.id=p_id and p.deleted_at is null
         and public.sales_invoice_is_sale_internal(i.status,i.voided_at))
    when 'purchase_payment' then exists (
      select from public.purchase_payments p join public.purchase_invoices i on i.tenant_id=p.tenant_id and i.id=p.invoice_id
       where p.tenant_id=p_tenant_id and p.id=p_id and p.deleted_at is null
         and lower(i.status) not in ('cancelled','cancelado','voided','void'))
    else false
  end
$$;
revoke all on function public.bank_target_live_internal(uuid,text,uuid) from public, anon, authenticated, service_role;

-- La función de Nómina reescribe pay_payroll como una asociación. Hay que leer
-- su marca y no soltar ese pago como si hubiera existido antes de conciliar.
create or replace function public.bank_reconciliation_can_undo_internal(p_decision public.bank_reconciliation_row_decisions)
returns boolean language sql stable security invoker set search_path = pg_catalog, public
as $$
  select coalesce(
    p_decision.disposition = 'reconciled'
    and p_decision.action_kind in ('associate_existing','post_journal','create_expense')
    and not (p_decision.action_snapshot ? 'payroll_payment')
    and (p_decision.action_kind <> 'create_expense' or (
      not exists (select from public.payroll_voucher_lines l
                   where l.tenant_id = p_decision.tenant_id and l.expense_id = p_decision.generated_target_id)
      and not exists (select from public.payroll_payment_workspace_legs l
                   where l.tenant_id = p_decision.tenant_id and l.result_expense_id = p_decision.generated_target_id)
    )), false)
$$;
revoke all on function public.bank_reconciliation_can_undo_internal(public.bank_reconciliation_row_decisions)
  from public, anon, authenticated, service_role;

-- Una liquidación antigua también tiene asiento propio. Conservarla permite
-- soltar las ventas sin alterar sus cobros. Sólo puede haber una vigente.
alter table public.payment_terminal_settlements add column if not exists reversed_at timestamptz;
do $bank_settlement_key$
declare
  old_key name;
begin
  select c.conname into old_key
    from pg_constraint c
   where c.conrelid = 'public.payment_terminal_settlements'::regclass and c.contype = 'u'
     and pg_get_constraintdef(c.oid) = 'UNIQUE (tenant_id, bank_statement_row_id)';
  if old_key is not null then
    execute format('alter table public.payment_terminal_settlements drop constraint %I', old_key);
  end if;
end
$bank_settlement_key$;
create unique index if not exists bank_active_terminal_settlement
  on public.payment_terminal_settlements (tenant_id,bank_statement_row_id) where reversed_at is null;

-- La bitácora sólo se inserta al tener todas las contrapartidas comprobadas.
-- La transición posted → void de ESE gasto conserva el asiento y su traza.
-- El resto de las ediciones sigue usando los disparadores de siempre.
do $bank_undo_guards$
declare
  item record;
  def text;
  old_hash text;
begin
  for item in select * from (values
    ('public.process_expense_change()','6a83bbaa8d439280ee17e222a11e83df','f8ab73a7653e2fd048b61183049c8d9d',
     $old$    -- Atar el proveedor no toca la contabilidad:$old$,
     $new$    if v_old_posted and new.posting_status = 'void' and new.payment_status = 'void'
       and exists (select from public.bank_reconciliation_undos u
                    where u.tenant_id = new.tenant_id and u.expense_id = new.id) then
      return new;
    end if;
    -- Atar el proveedor no toca la contabilidad:$new$),
    ('public.complete_expense_row_trace()','9e3169e728bd010839505590adf4bcf9','14aae4d1a8eb32c213969cfef306ff0d',
     $old$      v_expense_number := OLD.expense_number;$old$,
     $new$      v_expense_number := OLD.expense_number;
    elsif TG_OP = 'UPDATE' and OLD.posting_status = 'posted' and NEW.posting_status = 'void'
       and NEW.payment_status = 'void' and exists (
         select from public.bank_reconciliation_undos u
          where u.tenant_id = NEW.tenant_id and u.expense_id = NEW.id) then
      v_expected_accrual := 1;$new$),
    ('public.apply_bank_reconciliation_actions_v2(uuid,bigint,text,jsonb)','34a2d2400f891aad6a66f7fa20e38a42','c1393ea99a1026d5973ced32be5b955b',
     $old$       and settlement.bank_statement_row_id = v_row_id;$old$,
     $new$       and settlement.bank_statement_row_id = v_row_id
       and settlement.reversed_at is null;$new$)
  ) as guards(signature,before_md5,after_md5,was,becomes) loop
    select md5(p.prosrc), pg_get_functiondef(p.oid) into old_hash, def
      from pg_proc p where p.oid = to_regprocedure(item.signature);
    if old_hash = item.after_md5 then continue; end if;
    if old_hash is distinct from item.before_md5 then
      raise exception 'Cambió %, revisar antes de poder deshacer', item.signature;
    end if;
    def := replace(def,item.was,item.becomes);
    if item.signature like 'public.apply_bank_reconciliation_actions_v2(%' then
      -- El primer asiento mantiene su referencia. En una nueva conciliación
      -- de la misma fila se necesita una referencia distinta del original.
      def := replace(def,
        $old$'payment_terminal_settlements', v_row_id::text, 'posted',$old$,
        $new$'payment_terminal_settlements', case when exists (
          select from public.payment_terminal_settlements previous
           where previous.tenant_id = v_tenant_id and previous.bank_statement_row_id = v_row_id
             and previous.reversed_at is not null
        ) then v_row_id::text || ':' || v_journal_id::text else v_row_id::text end, 'posted',$new$);
    end if;
    execute def;
    if (select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure(item.signature))
       is distinct from item.after_md5 then
      raise exception 'No quedó actualizada %', item.signature;
    end if;
  end loop;
end
$bank_undo_guards$;

create or replace function public.bank_reverse_journal_internal(
  p_tenant_id uuid, p_entry_id uuid, p_source text, p_reason text
) returns jsonb language plpgsql security invoker set search_path = pg_catalog, public, pg_temp
as $$
declare
  original public.journal_entries%rowtype;
  reversal_id uuid := gen_random_uuid();
begin
  select * into original from public.journal_entries j
   where j.tenant_id = p_tenant_id and j.id = p_entry_id and j.source_module = p_source
     and j.status = 'posted' and j.reversal_of_id is null for update;
  if not found or exists (select from public.journal_entries r
                           where r.tenant_id = p_tenant_id and r.reversal_of_id = p_entry_id) then
    raise exception using errcode = '55000', message = 'bank_undo_journal_changed';
  end if;
  perform 1 from public.journal_lines l
   where l.tenant_id = p_tenant_id and l.entry_id = original.id order by l.id for update;
  insert into public.journal_entries (
    id, tenant_id, entry_number, entry_date, description, type, notes,
    source_module, source_reference, status, total_debit, total_credit, created_by, reversal_of_id
  ) values (
    reversal_id, p_tenant_id, public.get_next_document_number(p_tenant_id,'journal_entry'),
    -- Medianoche UTC expresa el día civil del original, en cualquier taller.
    public.accounting_day_internal(p_tenant_id, original.entry_date::timestamp at time zone 'UTC'),
    'Reverso de ' || coalesce(original.entry_number,'conciliación'),
    'adjustment', p_reason, 'bank_reconciliation_undo', original.id::text, 'posted',
    original.total_credit, original.total_debit, auth.uid(), original.id
  );
  insert into public.journal_lines (
    tenant_id, entry_id, account_id, account_code, account_name, description,
    debit_amount, credit_amount, counterparty_party_id, counterparty_context
  )
  select p_tenant_id, reversal_id, l.account_id, l.account_code, l.account_name, l.description,
         l.credit_amount, l.debit_amount, l.counterparty_party_id, l.counterparty_context
    from public.journal_lines l where l.tenant_id = p_tenant_id and l.entry_id = original.id
   order by l.created_at,l.id;
  if not exists (
    select from public.journal_lines l where l.tenant_id = p_tenant_id and l.entry_id = reversal_id
    having sum(l.debit_amount) = original.total_credit and sum(l.credit_amount) = original.total_debit
       and sum(l.debit_amount) = sum(l.credit_amount) and count(*) >= 2
  ) then
    raise exception using errcode = '23514', message = 'bank_undo_journal_not_balanced';
  end if;
  return jsonb_build_object('original_id', original.id, 'reversal_id', reversal_id);
end;
$$;
revoke all on function public.bank_reverse_journal_internal(uuid,uuid,text,text)
  from public, anon, authenticated, service_role;

create or replace function public.undo_bank_reconciliation_v1(
  p_row_id uuid, p_reason text, p_operation_key text
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp
as $$
declare
  tenant uuid := public.user_tenant_id();
  actor uuid := auth.uid();
  key_text text := nullif(btrim(p_operation_key),'');
  why text := nullif(btrim(p_reason),'');
  previous public.bank_reconciliation_undos%rowtype;
  movement public.bank_statement_rows%rowtype;
  imported public.bank_statement_imports%rowtype;
  decision public.bank_reconciliation_row_decisions%rowtype;
  expense public.expenses%rowtype;
  payment_id uuid;
  accrual_id uuid;
  payment_entry_id uuid;
  terminal_entry_id uuid;
  reversals_json jsonb := '[]';
  links jsonb;
  new_status text;
  result jsonb;
  undo_id uuid := gen_random_uuid();
begin
  if actor is null or tenant is null or not public.can_manage_tenant_accounting(tenant) then
    raise exception using errcode = '42501', message = 'accounting_access_required';
  end if;
  if p_row_id is null or key_text is null or length(key_text) > 180 or why is null or length(why) > 500 then
    raise exception using errcode = '22023', message = 'bank_undo_invalid';
  end if;
  perform public.bank_lock_internal(tenant);
  select * into previous from public.bank_reconciliation_undos u
   where u.tenant_id = tenant and u.operation_key = key_text;
  if found then
    if previous.row_id <> p_row_id or previous.reason <> why or previous.created_by <> actor then
      raise exception using errcode = 'P0001', message = 'bank_reconciliation_idempotency_conflict';
    end if;
    return previous.receipt || '{"replayed":true}'::jsonb;
  end if;

  select * into movement from public.bank_statement_rows r where r.tenant_id = tenant and r.id = p_row_id;
  if not found then
    raise exception using errcode = '42501', message = 'bank_undo_row_not_accessible';
  end if;
  select * into strict imported from public.bank_statement_imports i
   where i.tenant_id = tenant and i.id = movement.import_id for update;
  select * into decision from public.bank_reconciliation_row_decisions d
   where d.tenant_id = tenant and d.import_id = imported.id and d.row_id = movement.id for update;
  if not found or decision.disposition = 'pending' then
    select * into previous from public.bank_reconciliation_undos u
     where u.tenant_id = tenant and u.row_id = p_row_id order by u.created_at desc limit 1;
    if found then return previous.receipt || '{"replayed":true}'::jsonb; end if;
    raise exception using errcode = '55000', message = 'bank_undo_not_decided';
  end if;
  if not public.bank_reconciliation_can_undo_internal(decision) then
    if decision.action_kind = 'split' then
      raise exception using errcode = '55000', message = 'bank_undo_split';
    elsif decision.action_kind = 'dismiss' or decision.disposition = 'ignored' then
      raise exception using errcode = '55000', message = 'bank_undo_dismissed';
    elsif decision.action_snapshot ? 'payroll_payment' or decision.action_kind in ('pay_payroll','create_expense') then
      raise exception using errcode = '55000', message = 'bank_undo_payroll';
    end if;
    raise exception using errcode = '55000', message = 'bank_undo_not_supported';
  end if;

  select coalesce(jsonb_agg(to_jsonb(a) order by a.id),'[]'::jsonb) into links
    from public.bank_reconciliation_allocations a
   where a.tenant_id = tenant and a.import_id = imported.id and a.row_id = p_row_id;
  if decision.action_kind = 'create_expense' then
    -- Sólo lo que la propia conciliación creó. Si otro pago se agregó
    -- después, no anularlo de paso.
    select * into expense from public.expenses e
     where e.tenant_id = tenant and e.id = decision.generated_target_id
       and decision.generated_target_kind = 'expense' and e.posting_status = 'posted' for update;
    if not found then
      raise exception using errcode = '55000', message = 'bank_undo_expense_changed';
    end if;
    payment_id := (decision.action_snapshot->>'expense_payment_id')::uuid;
    perform 1 from public.expense_payments p
     where p.tenant_id = tenant and p.expense_id = expense.id order by p.id for update;
    if payment_id is null or not exists (
        select from public.expense_payments p
         where p.tenant_id = tenant and p.expense_id = expense.id and p.id = payment_id
           and p.amount = movement.amount and p.payment_account_id = imported.erp_account_id
      ) or exists (select from public.expense_payments p
                    where p.tenant_id = tenant and p.expense_id = expense.id and p.id <> payment_id)
      or not exists (select from public.bank_reconciliation_allocations a
                      where a.tenant_id = tenant and a.row_id = p_row_id
                        and a.target_kind = 'expense_payment' and a.target_id = payment_id) then
      raise exception using errcode = '55000', message = 'bank_undo_expense_changed';
    end if;
    select j.id into strict accrual_id from public.journal_entries j
     where j.tenant_id = tenant and j.source_module = 'expenses'
       and j.source_document_id = expense.id and j.reversal_of_id is null;
    select j.id into strict payment_entry_id from public.journal_entries j
     where j.tenant_id = tenant and j.source_module = 'expense_payments'
       and (j.source_document_id = payment_id or j.source_reference = payment_id::text)
       and j.reversal_of_id is null;
    reversals_json := jsonb_build_array(
      public.bank_reverse_journal_internal(tenant,payment_entry_id,'expense_payments',why),
      public.bank_reverse_journal_internal(tenant,accrual_id,'expenses',why));
  elsif decision.action_kind = 'post_journal' or decision.generated_target_kind = 'journal_entry' then
    -- Incluye el asiento por el resto de una asociación. Los pagos vinculados se conservan.
    if not exists (select from public.bank_reconciliation_allocations a
                    where a.tenant_id = tenant and a.row_id = p_row_id
                      and a.target_kind = 'journal_entry' and a.target_id = decision.generated_target_id) then
      raise exception using errcode = '55000', message = 'bank_undo_journal_changed';
    end if;
    reversals_json := jsonb_build_array(public.bank_reverse_journal_internal(
      tenant,decision.generated_target_id,'bank_reconciliation',why));
  end if;
  if decision.action_snapshot ? 'terminal_settlement_id' then
    update public.payment_terminal_settlements s set reversed_at = clock_timestamp()
     where s.tenant_id = tenant and s.bank_statement_row_id = movement.id
       and s.id = (decision.action_snapshot->>'terminal_settlement_id')::uuid
       and s.reversed_at is null
     returning s.journal_entry_id into terminal_entry_id;
    if not found then
      raise exception using errcode = '55000', message = 'bank_undo_terminal_changed';
    end if;
    reversals_json := reversals_json || jsonb_build_array(public.bank_reverse_journal_internal(
      tenant,terminal_entry_id,'payment_terminal_settlements',why));
  end if;

  new_status := case when exists (
    select from public.bank_reconciliation_row_decisions d
     where d.tenant_id = tenant and d.import_id = imported.id and d.row_id <> p_row_id
       and d.disposition <> 'pending'
  ) then 'partially_reconciled' else 'review' end;
  result := jsonb_build_object('undo_id',undo_id,'row_id',p_row_id,'import_id',imported.id,
    'revision',imported.revision + 1,'status',new_status,'reversals',reversals_json,
    'expense_id',expense.id,'replayed',false);
  insert into public.bank_reconciliation_undos (
    id,tenant_id,account_id,import_id,row_id,fingerprint,decision_id,decision,allocations,
    expense_id,reversals,reason,operation_key,receipt,created_by
  ) values (
    undo_id,tenant,imported.erp_account_id,imported.id,p_row_id,movement.fingerprint,decision.id,
    to_jsonb(decision),links,expense.id,reversals_json,why,key_text,result,actor
  );
  if expense.id is not null then
    update public.expenses e set posting_status = 'void', payment_status = 'void'
     where e.tenant_id = tenant and e.id = expense.id;
  end if;
  delete from public.bank_reconciliation_allocations a
   where a.tenant_id = tenant and a.import_id = imported.id and a.row_id = p_row_id;
  update public.bank_reconciliation_row_decisions d
     set disposition = 'pending', action_kind = 'pending', action_snapshot = '{}',
         generated_target_kind = null, generated_target_id = null, note = null,
         automatic = false, evidence = null, close_kind = null, rule_id = null, look_id = null,
         decided_by = actor, decided_at = now()
   where d.tenant_id = tenant and d.id = decision.id;
  update public.bank_statement_imports i
     set revision = imported.revision + 1, status = new_status, updated_at = now()
   where i.tenant_id = tenant and i.id = imported.id;
  -- Una decisión antigua del borrador no debe volver a marcarse al retomar.
  update public.bank_reconciliation_sessions s
     set draft = s.draft #- array['rows',imported.file_sha256 || ':' || movement.source_row_id],
         revision = s.revision + 1, updated_by = actor, updated_at = now()
   where s.tenant_id = tenant and s.id = imported.session_id
     and s.draft->'rows' ? (imported.file_sha256 || ':' || movement.source_row_id);
  delete from public.bank_questions q where q.tenant_id = tenant and q.row_id = p_row_id;
  perform public.bank_request_look_internal(tenant,imported.erp_account_id,'undo');
  return result;
end;
$$;
revoke all on function public.undo_bank_reconciliation_v1(uuid,text,text) from public, anon, authenticated, service_role;
grant execute on function public.undo_bank_reconciliation_v1(uuid,text,text) to authenticated;

-- Las transformaciones se detienen si cambió cualquiera de los cuerpos revisados.
do $guard$
declare r record;
begin
  for r in select * from (values
    ('public.bank_reconciliation_target_snapshot(uuid,uuid,text,uuid)','fd988385a3ae120e9e552975db6fd08f'),
    ('public.bank_statement_row_repeat_internal(uuid,uuid)','fc38943590c35ab3bcb5e04f5fabb2ea'),
    ('public.get_bank_reconciliation_candidates_without_legacy_expenses(uuid,date,date)','9494e5269ae82a2f0fc780e3b6fbe660'),
    ('public.get_bank_reconciliation_candidates_without_terminal_profiles(uuid,date,date)','2269a5dbd07247bc487a5b189bf62cc7'),
    ('public.get_bank_reconciliation_candidates_v1(uuid,date,date)','56d645e3dde54f6fc0bbbc17f2ccff17'),
    ('public.get_bank_reconciliation_candidates_v2(uuid,date,date)','cce42438c2575ee498bd0798c3251b10'),
    ('public.save_bank_statement_import_v1(text,text,text,uuid,jsonb,jsonb)','04d2f94f87c59adeab2deb4d060884d3'),
    ('public.open_bank_reconciliation_session_v1(uuid,uuid[])','071fe199380004d594058da629bb5771'),
    ('public.apply_bank_reconciliation_actions_without_terminal_settlements(uuid,bigint,text,jsonb)','5499ea17ab48403cbd7072ad8a545c4e'),
    ('public.save_bank_reconciliation_session_draft_v1(uuid,bigint,jsonb)','75a69058bd96284e07d9b51d1ecf14ad'),
    ('public.save_bank_reconciliation_rule_v1(text,text,text,uuid,text)','d2107f1478a9c3e0ed6a45a19eaf2a79'),
    ('public.delete_bank_reconciliation_rule_v1(uuid)','0f0a21330ac795883a97856ca94c3384')
  ) as signatures(signature,before_md5) loop
    if not exists (select from pg_proc where oid=to_regprocedure(r.signature) and md5(prosrc)=r.before_md5) then
      raise exception 'Cambió %. Revisar la conciliación.',r.signature;
    end if;
  end loop;
end $guard$;

-- Mover cada cuerpo una vez. Las fachadas conservan su firma y sus permisos.
do $move$
declare b text;
begin
  select prosrc into strict b from pg_proc where oid='public.bank_reconciliation_target_snapshot(uuid,uuid,text,uuid)'::regprocedure;
  b := replace(b,$was$  if p_target_kind = 'sales_payment' then$was$,$now$  if not public.bank_target_live_internal(p_tenant_id,p_target_kind,p_target_id) then return null; end if;
  if p_target_kind = 'sales_payment' then$now$);
  if md5(b)<>'e19ff8fc8d711f56a0b23bdad200c796' then raise exception 'Revisar bank_reconciliation_target_snapshot'; end if;
  execute $fn$CREATE OR REPLACE FUNCTION public.bank_reconciliation_target_snapshot(p_tenant_id uuid, p_erp_account_id uuid, p_target_kind text, p_target_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $fn$ || quote_literal(b);

  select prosrc into strict b from pg_proc where oid='public.bank_statement_row_repeat_internal(uuid,uuid)'::regprocedure;
  b := replace(b,$was$and other_decision.disposition <> 'pending'$was$,$now$and other_decision.disposition <> 'pending'
       and coalesce(other_decision.action_snapshot->>'settled_elsewhere','false') <> 'true'$now$);
  if md5(b)<>'8fe51caea24e0e91c28fbb3fd800b87c' then raise exception 'Revisar bank_statement_row_repeat_internal'; end if;
  execute $fn$CREATE OR REPLACE FUNCTION public.bank_statement_row_repeat_internal(p_tenant_id uuid, p_row_id uuid, OUT is_settled boolean, OUT is_repeat boolean)
 RETURNS record
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $fn$ || quote_literal(b);

  select prosrc into strict b from pg_proc where oid='public.get_bank_reconciliation_candidates_without_legacy_expenses(uuid,date,date)'::regprocedure;
  b := replace(b,$was$public.user_tenant_id()$was$,$now$p_shop$now$);
  b := replace(b,$was$  if auth.uid() is null or v_tenant_id is null
     or not public.can_manage_tenant_accounting(v_tenant_id) then
    raise exception using errcode = '42501', message = 'accounting_access_required';
  end if;
$was$,$now$$now$);
  if md5(b)<>'bea665dd16b2e3c2e570053cba981643' then raise exception 'Revisar get_bank_reconciliation_candidates_without_legacy_expenses'; end if;
  execute $fn$CREATE OR REPLACE FUNCTION public.bank_candidates_base_internal(p_shop uuid, p_author uuid, p_erp_account_id uuid, p_from_date date, p_to_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY INVOKER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $fn$ || quote_literal(b);
  execute $fn$CREATE OR REPLACE FUNCTION public.get_bank_reconciliation_candidates_without_legacy_expenses(p_erp_account_id uuid, p_from_date date, p_to_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
declare t uuid := public.user_tenant_id(); a uuid := auth.uid(); result jsonb;
begin
  if a is null or t is null or not public.can_manage_tenant_accounting(t) then
    raise exception using errcode='42501', message='accounting_access_required';
  end if;
  result := public.bank_candidates_base_internal(t,a,p_erp_account_id,p_from_date,p_to_date);
  return result;
end;
$$;$fn$;

  select prosrc into strict b from pg_proc where oid='public.get_bank_reconciliation_candidates_without_terminal_profiles(uuid,date,date)'::regprocedure;
  b := replace(b,$was$public.user_tenant_id()$was$,$now$p_shop$now$);
  b := replace(b,$was$public.get_bank_reconciliation_candidates_without_legacy_expenses($was$,$now$public.bank_candidates_base_internal(p_shop,p_author,$now$);
  if md5(b)<>'28adab5d19374ade5f9941a191a98e65' then raise exception 'Revisar get_bank_reconciliation_candidates_without_terminal_profiles'; end if;
  execute $fn$CREATE OR REPLACE FUNCTION public.bank_candidates_expenses_internal(p_shop uuid, p_author uuid, p_erp_account_id uuid, p_from_date date, p_to_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY INVOKER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $fn$ || quote_literal(b);
  execute $fn$CREATE OR REPLACE FUNCTION public.get_bank_reconciliation_candidates_without_terminal_profiles(p_erp_account_id uuid, p_from_date date, p_to_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
declare t uuid := public.user_tenant_id(); a uuid := auth.uid(); result jsonb;
begin
  if a is null or t is null or not public.can_manage_tenant_accounting(t) then
    raise exception using errcode='42501', message='accounting_access_required';
  end if;
  result := public.bank_candidates_expenses_internal(t,a,p_erp_account_id,p_from_date,p_to_date);
  return result;
end;
$$;$fn$;

  select prosrc into strict b from pg_proc where oid='public.get_bank_reconciliation_candidates_v1(uuid,date,date)'::regprocedure;
  b := replace(b,$was$public.user_tenant_id()$was$,$now$p_shop$now$);
  b := replace(b,$was$  if auth.uid() is null or v_tenant_id is null
     or not public.can_manage_tenant_accounting(v_tenant_id) then
    raise exception using errcode = '42501', message = 'accounting_access_required';
  end if;
$was$,$now$$now$);
  b := replace(b,$was$public.get_bank_reconciliation_candidates_without_terminal_profiles($was$,$now$public.bank_candidates_expenses_internal(p_shop,p_author,$now$);
  if md5(b)<>'d491347c4bf875d1123c6fae54a1220c' then raise exception 'Revisar get_bank_reconciliation_candidates_v1'; end if;
  execute $fn$CREATE OR REPLACE FUNCTION public.bank_candidates_terminal_internal(p_shop uuid, p_author uuid, p_erp_account_id uuid, p_from_date date, p_to_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY INVOKER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $fn$ || quote_literal(b);
  execute $fn$CREATE OR REPLACE FUNCTION public.get_bank_reconciliation_candidates_v1(p_erp_account_id uuid, p_from_date date, p_to_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
declare t uuid := public.user_tenant_id(); a uuid := auth.uid(); result jsonb;
begin
  if a is null or t is null or not public.can_manage_tenant_accounting(t) then
    raise exception using errcode='42501', message='accounting_access_required';
  end if;
  result := public.bank_candidates_terminal_internal(t,a,p_erp_account_id,p_from_date,p_to_date);
  return result;
end;
$$;$fn$;

  select prosrc into strict b from pg_proc where oid='public.get_bank_reconciliation_candidates_v2(uuid,date,date)'::regprocedure;
  b := replace(b,$was$public.user_tenant_id()$was$,$now$p_shop$now$);
  b := replace(b,$was$  if auth.uid() is null or v_tenant_id is null
     or not public.can_manage_tenant_accounting(v_tenant_id) then
    raise exception using errcode = '42501', message = 'accounting_access_required';
  end if;
$was$,$now$$now$);
  b := replace(b,$was$where expense.tenant_id = v_tenant_id$was$,$now$where expense.tenant_id = v_tenant_id and expense.posting_status <> 'void'$now$);
  b := replace(b,$was$jsonb_agg(parties.party)$was$,$now$jsonb_agg(parties.party order by parties.party::text)$now$);
  b := replace(b,$was$usage.last_used_at desc)$was$,$now$usage.last_used_at desc, usage.account_id, usage.payment_method_code)$now$);
  b := replace(b,$was$order by expense.issue_date desc$was$,$now$order by expense.issue_date desc, expense.id$now$);
  b := replace(b,$was$item->>'decided_at' desc)$was$,$now$item->>'decided_at' desc, item::text)$now$);
  b := replace(b,$was$decision.decided_at desc
       limit$was$,$now$decision.decided_at desc, decision.id
       limit$now$);
  b := replace(b,$was$owed.period_end, owed.employee_name)$was$,$now$owed.period_end, owed.employee_name, owed.line_id)$now$);
  b := replace(b,$was$invoice.date, invoice.invoice_number)$was$,$now$invoice.date, invoice.invoice_number, invoice.id)$now$);
  b := replace(b,$was$and decision.disposition <> 'pending'
     and statement_row.booking_date$was$,$now$and decision.disposition <> 'pending'
     and (coalesce(decision.action_snapshot->>'settled_elsewhere','false') <> 'true'
          or (select is_settled from public.bank_statement_row_repeat_internal(v_tenant_id,decision.row_id)))
     and statement_row.booking_date$now$);
  b := replace(b,$was$public.get_bank_reconciliation_candidates_v1($was$,$now$public.bank_candidates_terminal_internal(p_shop,p_author,$now$);
  if md5(b)<>'8a5f57018a64a683d19b81c3551b719e' then raise exception 'Revisar get_bank_reconciliation_candidates_v2'; end if;
  execute $fn$CREATE OR REPLACE FUNCTION public.bank_candidates_internal(p_shop uuid, p_author uuid, p_erp_account_id uuid, p_from_date date, p_to_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY INVOKER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $fn$ || quote_literal(b);
  execute $fn$CREATE OR REPLACE FUNCTION public.get_bank_reconciliation_candidates_v2(p_erp_account_id uuid, p_from_date date, p_to_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
declare t uuid := public.user_tenant_id(); a uuid := auth.uid(); result jsonb;
begin
  if a is null or t is null or not public.can_manage_tenant_accounting(t) then
    raise exception using errcode='42501', message='accounting_access_required';
  end if;
  result := public.bank_candidates_internal(t,a,p_erp_account_id,p_from_date,p_to_date);
  return result;
end;
$$;$fn$;

  select prosrc into strict b from pg_proc where oid='public.save_bank_statement_import_v1(text,text,text,uuid,jsonb,jsonb)'::regprocedure;
  b := replace(b,$was$public.user_tenant_id()$was$,$now$p_shop$now$);
  b := replace(b,$was$  if v_user_id is null or v_tenant_id is null
     or not public.can_manage_tenant_accounting(v_tenant_id) then
    raise exception using errcode = '42501', message = 'accounting_access_required';
  end if;
$was$,$now$$now$);
  b := replace(b,$was$auth.uid()$was$,$now$p_author$now$);
  b := replace(b,$was$     and exists (
       (select row.source_row_id$was$,$now$     and not exists (select from public.bank_reconciliation_undos u where u.tenant_id=v_tenant_id and u.import_id=v_import.id)
     and exists (
       (select row.source_row_id$now$);
  b := replace(b,$was$insert into public.bank_statement_imports (
    tenant_id,$was$,$now$insert into public.bank_statement_imports (
    automatic, tenant_id,$now$);
  b := replace(b,$was$source_metadata, created_by
  ) values (
    v_tenant_id,$was$,$now$source_metadata, created_by
  ) values (
    p_author is null, v_tenant_id,$now$);
  b := replace(b,$was$insert into public.bank_reconciliation_operations (
    tenant_id,$was$,$now$insert into public.bank_reconciliation_operations (
    automatic, tenant_id,$now$);
  b := replace(b,$was$tenant_id, import_id, operation_key, action, payload_hash, receipt, created_by
  ) values (
    v_tenant_id,$was$,$now$tenant_id, import_id, operation_key, action, payload_hash, receipt, created_by
  ) values (
    p_author is null, v_tenant_id,$now$);
  b := replace(b,$was$automatic, tenant_id, erp_account_id$was$,$now$id, automatic, tenant_id, erp_account_id$now$);
  b := replace(b,$was$p_author is null, v_tenant_id, p_erp_account_id,$was$,$now$case when p_author is null then md5(concat_ws(':',p_shop,p_erp_account_id,p_file_sha256))::uuid
         else gen_random_uuid() end, p_author is null, v_tenant_id, p_erp_account_id,$now$);
  b := replace(b,$was$tenant_id, import_id, source_row_id, ordinal, booking_date$was$,$now$id, tenant_id, import_id, source_row_id, ordinal, booking_date$now$);
  b := replace(b,$was$        v_tenant_id,
        v_import.id,
        v_row->>'source_row_id',$was$,$now$        case when p_author is null then md5(concat_ws(':',v_import.id,v_row->>'source_row_id'))::uuid
             else gen_random_uuid() end,
        v_tenant_id,
        v_import.id,
        v_row->>'source_row_id',$now$);
  if md5(b)<>'97b057dab991dcc2f23f623df37d3947' then raise exception 'Revisar save_bank_statement_import_v1'; end if;
  execute $fn$CREATE OR REPLACE FUNCTION public.bank_save_internal(p_shop uuid, p_author uuid, p_operation_key text, p_file_sha256 text, p_account_fingerprint text, p_erp_account_id uuid, p_source_metadata jsonb, p_rows jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY INVOKER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $fn$ || quote_literal(b);
  execute $fn$CREATE OR REPLACE FUNCTION public.save_bank_statement_import_v1(p_operation_key text, p_file_sha256 text, p_account_fingerprint text, p_erp_account_id uuid, p_source_metadata jsonb, p_rows jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
declare t uuid := public.user_tenant_id(); a uuid := auth.uid(); result jsonb;
begin
  if a is null or t is null or not public.can_manage_tenant_accounting(t) then
    raise exception using errcode='42501', message='accounting_access_required';
  end if;
  result := public.bank_save_internal(t,a,p_operation_key,p_file_sha256,p_account_fingerprint,p_erp_account_id,p_source_metadata,p_rows);
  perform public.bank_request_look_internal(t,p_erp_account_id,'import');
  return result;
end;
$$;$fn$;

  select prosrc into strict b from pg_proc where oid='public.open_bank_reconciliation_session_v1(uuid,uuid[])'::regprocedure;
  b := replace(b,$was$public.user_tenant_id()$was$,$now$p_shop$now$);
  b := replace(b,$was$  if v_user_id is null or v_tenant_id is null
     or not public.can_manage_tenant_accounting(v_tenant_id) then
    raise exception using errcode = '42501', message = 'accounting_access_required';
  end if;
$was$,$now$$now$);
  b := replace(b,$was$auth.uid()$was$,$now$p_author$now$);
  b := replace(b,$was$insert into public.bank_reconciliation_sessions (
      tenant_id,$was$,$now$insert into public.bank_reconciliation_sessions (
      automatic, tenant_id,$now$);
  b := replace(b,$was$tenant_id, erp_account_id, created_by, updated_by
    ) values (
      v_tenant_id,$was$,$now$tenant_id, erp_account_id, created_by, updated_by
    ) values (
      p_author is null, v_tenant_id,$now$);
  if md5(b)<>'d7dca0d135eab607b336d78d6c57de32' then raise exception 'Revisar open_bank_reconciliation_session_v1'; end if;
  execute $fn$CREATE OR REPLACE FUNCTION public.bank_open_internal(p_shop uuid, p_author uuid, p_erp_account_id uuid, p_import_ids uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY INVOKER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $fn$ || quote_literal(b);
  execute $fn$CREATE OR REPLACE FUNCTION public.open_bank_reconciliation_session_v1(p_erp_account_id uuid, p_import_ids uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
declare t uuid := public.user_tenant_id(); a uuid := auth.uid(); result jsonb;
begin
  if a is null or t is null or not public.can_manage_tenant_accounting(t) then
    raise exception using errcode='42501', message='accounting_access_required';
  end if;
  result := public.bank_open_internal(t,a,p_erp_account_id,p_import_ids);
  return result;
end;
$$;$fn$;

  select prosrc into strict b from pg_proc where oid='public.apply_bank_reconciliation_actions_without_terminal_settlements(uuid,bigint,text,jsonb)'::regprocedure;
  b := replace(b,$was$public.user_tenant_id()$was$,$now$p_shop$now$);
  b := replace(b,$was$  if v_user_id is null or v_tenant_id is null
     or not public.can_manage_tenant_accounting(v_tenant_id) then
    raise exception using errcode = '42501', message = 'accounting_access_required';
  end if;
$was$,$now$$now$);
  b := replace(b,$was$auth.uid()$was$,$now$p_author$now$);
  b := replace(b,$was$v_expense_id, v_tenant_id, '',$was$,$now$v_expense_id, v_tenant_id,
        -- nextval no se revierte en sombra. El numerador del taller sí.
        case when p_author is null then public.get_next_document_number(v_tenant_id,'expense') else '' end,$now$);
  b := replace(b,$was$when bool_and(decision.disposition = 'reconciled')$was$,$now$when bool_and(decision.disposition = 'reconciled') and count(*)=(select count(*) from public.bank_statement_rows r where r.import_id=v_import.id)$now$);
  b := replace(b,$was$and decision.disposition = 'pending';$was$,$now$and decision.disposition = 'pending' and p_author is not null;$now$);
  b := replace(b,$was$    v_action_code := v_action->>'action';$was$,$now$    v_action_code := v_action->>'action';
    if p_author is null then
      if v_action_code='pending' and v_action ? 'look_id' then
        raise exception 'bank_automatic_forbidden';
      end if;
      -- No sustituir la autoría de lo que quedó pendiente a mano.
      if v_action_code='pending' and (exists (select from public.bank_reconciliation_row_decisions d
          where d.row_id=v_row.id and d.disposition='pending')
          or exists (select from public.bank_statement_rows r where r.id=v_row.id
            and public.bank_held_internal(p_shop,v_import.erp_account_id,r))) then continue; end if;
      if v_action_code<>'pending' then
        perform public.bank_assert_action_internal(p_shop,v_import.erp_account_id,v_action);
        delete from public.bank_reconciliation_row_decisions d where d.row_id=v_row.id and d.disposition='pending';
      end if;
    end if;$now$);
  b := replace(b,$was$  end loop;

  if exists (
    select 1
      from public.bank_reconciliation_allocations allocation$was$,$now$    if p_author is null and v_action_code<>'pending' then
      update public.bank_reconciliation_row_decisions
         set look_id=(v_action->>'look_id')::uuid, rule_id=(v_action->>'rule_id')::uuid,
             close_kind=v_action->>'kind', evidence=v_action->>'evidence'
       where tenant_id=p_shop and row_id=v_row.id;
    end if;
  end loop;

  if exists (
    select 1
      from public.bank_reconciliation_allocations allocation$now$);
  b := replace(b,$was$insert into public.bank_reconciliation_row_decisions (
      tenant_id,$was$,$now$insert into public.bank_reconciliation_row_decisions (
      automatic, tenant_id,$now$);
  b := replace(b,$was$generated_target_kind, generated_target_id, action_snapshot, decided_by
    ) values (
      v_tenant_id,$was$,$now$generated_target_kind, generated_target_id, action_snapshot, decided_by
    ) values (
      p_author is null, v_tenant_id,$now$);
  b := replace(b,$was$insert into public.bank_reconciliation_operations (
    tenant_id,$was$,$now$insert into public.bank_reconciliation_operations (
    automatic, tenant_id,$now$);
  b := replace(b,$was$created_by
  ) values (
    v_tenant_id,$was$,$now$created_by
  ) values (
    p_author is null, v_tenant_id,$now$);
  b := replace(b,$was$insert into public.bank_reconciliation_allocations (
          tenant_id,$was$,$now$insert into public.bank_reconciliation_allocations (
          automatic, tenant_id,$now$);
  b := replace(b,$was$rationale, created_by
        ) values (
          v_tenant_id,$was$,$now$rationale, created_by
        ) values (
          p_author is null, v_tenant_id,$now$);
  b := replace(b,$was$insert into public.bank_reconciliation_allocations (
        tenant_id,$was$,$now$insert into public.bank_reconciliation_allocations (
        automatic, tenant_id,$now$);
  b := replace(b,$was$rationale, created_by
      ) values (
        v_tenant_id,$was$,$now$rationale, created_by
      ) values (
        p_author is null, v_tenant_id,$now$);
  if md5(b)<>'5334f47a9614ac91a03665f86842374c' then raise exception 'Revisar apply_bank_reconciliation_actions_without_terminal_settlements'; end if;
  execute $fn$CREATE OR REPLACE FUNCTION private.apply_bank_reconciliation_actions_without_terminal_settlements(p_shop uuid, p_author uuid, p_import_id uuid, p_expected_revision bigint, p_operation_key text, p_actions jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY INVOKER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $fn$ || quote_literal(b);
  execute $fn$CREATE OR REPLACE FUNCTION public.apply_bank_reconciliation_actions_without_terminal_settlements(p_import_id uuid, p_expected_revision bigint, p_operation_key text, p_actions jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
declare t uuid := public.user_tenant_id(); a uuid := auth.uid(); result jsonb;
begin
  if a is null or t is null or not public.can_manage_tenant_accounting(t) then
    raise exception using errcode='42501', message='accounting_access_required';
  end if;
  result := private.apply_bank_reconciliation_actions_without_terminal_settlements(t,a,p_import_id,p_expected_revision,p_operation_key,p_actions);
  return result;
end;
$$;$fn$;

  select prosrc into strict b from pg_proc where oid='public.save_bank_reconciliation_session_draft_v1(uuid,bigint,jsonb)'::regprocedure;
  b := replace(b,$was$  update public.bank_reconciliation_sessions session$was$,$now$  perform public.bank_lock_internal(v_tenant_id);
  update public.bank_reconciliation_sessions session$now$);
  if md5(b)<>'65a2587724a61a9bda053701e356e413' then raise exception 'Revisar save_bank_reconciliation_session_draft_v1'; end if;
  execute $fn$CREATE OR REPLACE FUNCTION public.save_bank_reconciliation_session_draft_v1(p_session_id uuid, p_expected_revision bigint, p_draft jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $fn$ || quote_literal(b);

  select prosrc into strict b from pg_proc where oid='public.save_bank_reconciliation_rule_v1(text,text,text,uuid,text)'::regprocedure;
  b := replace(b,$was$  insert into public.bank_reconciliation_rules$was$,$now$  perform public.bank_lock_internal(v_tenant_id);
  insert into public.bank_reconciliation_rules$now$);
  if md5(b)<>'4b71a94423ade49d5305ce28204904ba' then raise exception 'Revisar save_bank_reconciliation_rule_v1'; end if;
  execute $fn$CREATE OR REPLACE FUNCTION public.save_bank_reconciliation_rule_v1(p_pattern text, p_direction text, p_action text, p_account_id uuid, p_description text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $fn$ || quote_literal(b);

  select prosrc into strict b from pg_proc where oid='public.delete_bank_reconciliation_rule_v1(uuid)'::regprocedure;
  b := replace(b,$was$  delete from public.bank_reconciliation_rules$was$,$now$  perform public.bank_lock_internal(v_tenant_id);
  delete from public.bank_reconciliation_rules$now$);
  if md5(b)<>'72db01971ea2ffb2c9743fb0072d7ade' then raise exception 'Revisar delete_bank_reconciliation_rule_v1'; end if;
  execute $fn$CREATE OR REPLACE FUNCTION public.delete_bank_reconciliation_rule_v1(p_rule_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $fn$ || quote_literal(b);
end $move$;

-- Estas cinco las comparten otros módulos. Se exige una sola vez el texto que
-- se reemplaza, no el cuerpo entero, que puede cambiar antes del despliegue.
do $shared$
declare r record; was_def text; new_def text;
begin
  for r in select * from (values
    -- R-129. Cada tabla del taller lleva su decisión de respaldo.
    ('public.workshop_backup_policy_internal()',
     $was$    ('Conciliación y extractos bancarios independientes del trabajo.', array[$was$,
     $now$    ('Lo que el banco cerró solo, preguntó o deshizo sigue al libro vigente. No repetirlo.', array[
      'bank_answers', 'bank_autopilot_jobs', 'bank_autopilot_looks', 'bank_questions',
      'bank_reconciliation_undos', 'bank_watch']),
    ('Conciliación y extractos bancarios independientes del trabajo.', array[$now$),
    ('public.agent_today_v1()',$was$where n.grp <> 'coming'$was$,
     $now$where n.kind not in ('bank_closed','bank_question','bank_unread','bank_commission') and n.grp <> 'coming'$now$),
    ('public.agent_today_title_internal(text,jsonb)',$was$case p_kind$was$,$now$case p_kind
      when 'bank_closed' then p_data->>'title'
      when 'bank_question' then p_data->>'title'
      when 'bank_unread' then p_data->>'title'
      when 'bank_commission' then p_data->>'title'$now$),
    ('public.agent_today_line_internal(text,jsonb,timestamptz,text)',$was$case p_kind$was$,$now$case p_kind
      when 'bank_closed' then concat_ws(' · ',p_data->>'title',p_data->>'detail')
      when 'bank_question' then concat_ws(' · ',p_data->>'title',p_data->>'detail')
      when 'bank_unread' then concat_ws(' · ',p_data->>'title',p_data->>'detail')
      when 'bank_commission' then concat_ws(' · ',p_data->>'title',p_data->>'detail')$now$)
  ) as shared(fn,was,becomes) loop
    was_def:=pg_get_functiondef(r.fn::regprocedure);
    if length(was_def)-length(replace(was_def,r.was,''))<>length(r.was) then
      raise exception 'Revisar %',r.fn; end if;
    execute replace(was_def,r.was,r.becomes);
  end loop;
  -- El banco va al final de las fuentes, cualquiera sea la lista vigente.
  was_def:=pg_get_functiondef('public.agent_today_list_internal(uuid,uuid,timestamptz)'::regprocedure);
  new_def:=regexp_replace(was_def,$re$(foreach v_source in array array\[[^]]*)\]$re$,$re$\1, 'bank']$re$);
  if new_def=was_def or was_def ~ $re$'bank'$re$ then raise exception 'Revisar agent_today_list_internal'; end if;
  execute new_def;
end $shared$;
revoke all on function public.bank_candidates_base_internal(uuid,uuid,uuid,date,date) from public,anon,authenticated,service_role;
revoke all on function public.bank_candidates_expenses_internal(uuid,uuid,uuid,date,date) from public,anon,authenticated,service_role;
revoke all on function public.bank_candidates_terminal_internal(uuid,uuid,uuid,date,date) from public,anon,authenticated,service_role;
revoke all on function public.bank_candidates_internal(uuid,uuid,uuid,date,date) from public,anon,authenticated,service_role;
revoke all on function public.bank_save_internal(uuid,uuid,text,text,text,uuid,jsonb,jsonb) from public,anon,authenticated,service_role;
revoke all on function public.bank_open_internal(uuid,uuid,uuid,uuid[]) from public,anon,authenticated,service_role;
revoke all on function private.apply_bank_reconciliation_actions_without_terminal_settlements(uuid,uuid,uuid,bigint,text,jsonb) from public,anon,authenticated,service_role;
-- Una lectura ordenada para la app, el ensayo en sombra y la escritura.
create function public.bank_periods_internal(t uuid,a uuid)
returns table(id uuid,first_day date,last_day date,opening numeric,closing numeric)
language sql stable security invoker set search_path=pg_catalog,public as $$
  select i.id,coalesce((i.source_metadata->>'period_from')::date,min(r.booking_date)),
    coalesce((i.source_metadata->>'period_to')::date,max(r.booking_date)),
    coalesce((i.source_metadata->>'opening_balance')::numeric,
      (array_agg(r.balance+case r.direction when 'debit' then r.amount when 'credit' then -r.amount end
                 order by r.booking_date,r.ordinal))[1]),
    coalesce((i.source_metadata->>'closing_balance')::numeric,
      (array_agg(r.balance order by r.booking_date desc,r.ordinal desc))[1])
  from public.bank_statement_imports i left join public.bank_statement_rows r on r.import_id=i.id
  where i.tenant_id=t and i.erp_account_id=a group by i.id
$$;

create function public.bank_undone_internal(t uuid,a uuid,r public.bank_statement_rows)
returns boolean language sql stable security invoker set search_path=pg_catalog,public as $$
  select exists (select from public.bank_reconciliation_undos u
    where u.tenant_id=t and u.account_id=a and (u.row_id=r.id or u.fingerprint=r.fingerprint))
$$;

create function public.bank_drafted_internal(t uuid,r public.bank_statement_rows)
returns boolean language sql stable security invoker set search_path=pg_catalog,public as $$
  select exists (select from public.bank_statement_imports i join public.bank_reconciliation_sessions s
    on s.id=i.session_id and s.tenant_id=t where i.id=r.import_id and i.tenant_id=t
    and s.draft->'rows' ? (i.file_sha256||':'||r.source_row_id))
$$;

create function public.bank_held_internal(t uuid,a uuid,r public.bank_statement_rows)
returns boolean language sql stable security invoker set search_path=pg_catalog,public as $$
  select public.bank_drafted_internal(t,r) or public.bank_undone_internal(t,a,r)
$$;

-- Un asiento deshecho y su reverso no cuentan. Lo que sale se descuenta en
-- cualquier fecha, así que contarlos dejaría sin ventas a los abonos anteriores.
create function public.bank_clearing_internal(t uuid,a uuid)
returns table(account_id uuid,day date,debit numeric,credit numeric)
language sql stable security invoker set search_path=pg_catalog,public as $$
  select l.account_id,e.entry_date,sum(l.debit_amount),sum(l.credit_amount)
  from public.journal_lines l join public.journal_entries e on e.id=l.entry_id and e.tenant_id=t
  where l.tenant_id=t and e.status='posted' and e.reversal_of_id is null
    and not exists (select from public.journal_entries x where x.tenant_id=t and x.reversal_of_id=e.id and x.status='posted')
    and l.account_id in (
    select p.clearing_account_id from public.payment_terminal_profiles p
    where p.tenant_id=t and p.settlement_account_id=a and p.is_active)
  group by 1,2
$$;

create function public.bank_facts_internal(t uuid,a uuid) returns jsonb
language plpgsql stable security invoker set search_path=pg_catalog,public as $$
declare
  today date := public.tenant_business_date(t,now());
  v_start date := today-119;
  facts jsonb;
begin
  with opened as (
    select r.id,r.booking_date,r.ordinal,
      (to_jsonb(r)-'tenant_id'-'created_at') || jsonb_build_object('file_sha256',i.file_sha256,
        'revision',i.revision,'mailed',i.source_metadata->>'mail_message_id' is not null,
        'held_by_person',public.bank_held_internal(t,a,r),
        'undone',public.bank_undone_internal(t,a,r) and not public.bank_drafted_internal(t,r)) as item
    from public.bank_statement_imports i join public.bank_statement_rows r on r.import_id=i.id
    left join public.bank_reconciliation_row_decisions d on d.row_id=r.id
    where i.tenant_id=t and i.erp_account_id=a and r.tenant_id=t and r.booking_date between v_start and today
      and coalesce(d.disposition,'pending')='pending'
      and not (select x.is_settled from public.bank_statement_row_repeat_internal(t,r.id) x)
  ), clearing as materialized (select * from public.bank_clearing_internal(t,a)),
  periods as materialized (select * from public.bank_periods_internal(t,a)),
  gaps as (
    select prev.last_day as after,cur.first_day as before,prev.closing,cur.opening
    from periods cur cross join lateral (
      select p.last_day,p.closing from periods p
        where p.first_day<cur.first_day order by p.last_day desc,p.id limit 1) prev
    where cur.last_day>=v_start and prev.last_day<cur.first_day and prev.closing<>cur.opening
  )
  select jsonb_build_object(
    'erp_account_id',a,'as_of',today,'from_date',v_start,
    'held',coalesce((select jsonb_agg(distinct i.file_sha256||':'||r.source_row_id order by i.file_sha256||':'||r.source_row_id)
      from public.bank_reconciliation_undos u join public.bank_statement_rows r on r.id=u.row_id
      join public.bank_statement_imports i on i.id=r.import_id where u.tenant_id=t and u.account_id=a),'[]'),
    'catalog',public.bank_candidates_internal(t,null,a,v_start-45,today+10),
    'rows',coalesce((select jsonb_agg(item order by booking_date,ordinal,id) from opened),'[]'),
    'gaps',coalesce((select jsonb_agg(to_jsonb(g) order by g.after,g.before,g.opening) from gaps g),'[]'),
    'clearing',coalesce((select jsonb_agg(jsonb_build_object('account_id',account_id,'on',day,
      'debit',debit,'credit',credit) order by account_id,day) from clearing),'[]'),
    'terminals',coalesce((select jsonb_agg(jsonb_build_object('profile_id',p.id,'provider_code',p.provider_code,
        'provider_name',p.provider_name,'terminal_name',p.terminal_name,'descriptor_patterns',p.descriptor_patterns,
        'clearing_account_id',p.clearing_account_id,'payment_method_code',m.code,
        'clearing_since',(select min(day) from clearing c where c.account_id=p.clearing_account_id and debit>0))
          || (to_jsonb(term)-'source_url'-'source_note'-'created_by'-'tenant_id') order by p.id,term.id)
      from public.payment_terminal_profiles p join public.payment_terminal_terms term
        on term.tenant_id=t and term.terminal_profile_id=p.id
      join public.payment_methods m on m.id=term.payment_method_id and m.tenant_id=t
      where p.tenant_id=t and p.is_active and p.settlement_account_id=a and m.is_active
        and term.effective_from<=today+10 and coalesce(term.effective_to,'infinity')>=v_start-45),'[]'),
    'accounts',coalesce((select jsonb_agg(jsonb_build_object('id',id,'code',code,'name',name,'type',type,
      'category',category) order by code,id) from public.accounts where tenant_id=t and is_active),'[]'),
    'suppliers',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name) order by name,id)
      from public.suppliers where tenant_id=t and is_active),'[]'),
    'payment_methods',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name,'code',code,
      'account_id',account_id) order by name,id) from public.payment_methods where tenant_id=t and is_active
        and account_id=a and usage_scope in ('outbound','both')),'[]'),
    'rules',coalesce((select jsonb_agg((to_jsonb(rule)-'created_by'-'updated_by'-'tenant_id') order by rule.id)
      from public.bank_reconciliation_rules rule where rule.tenant_id=t),'[]')
  ) into facts;
  return facts;
end $$;

create function public.bank_actor_internal() returns uuid
language plpgsql stable security invoker set search_path=pg_catalog,public as $$
declare t uuid := public.user_tenant_id();
begin
  if auth.uid() is null or t is null or not public.can_manage_tenant_accounting(t) then
    raise exception using errcode='42501',message='accounting_access_required';
  end if;
  return t;
end $$;

create function public.get_bank_autopilot_facts_v1(p_erp_account_id uuid) returns jsonb
language sql stable security definer set search_path=pg_catalog,public as $$
  select public.bank_facts_internal(public.bank_actor_internal(),p_erp_account_id)
$$;

create function public.bank_digest_internal(j jsonb) returns text
language sql immutable security invoker set search_path=pg_catalog,public as $$
  select encode(extensions.digest(j::text,'sha256'),'hex')
$$;

-- La base comprueba el alcance de una regla concreta, sin clasificar ni elegir reglas.
create function public.bank_pattern_internal(pattern text,description text) returns boolean
language plpgsql immutable security invoker set search_path=pg_catalog,public as $$
declare
  words text[]:=regexp_split_to_array(translate(lower(description),'áéíóúüñ#;','aeiouunnn'),'[^a-z0-9]+');
  n integer:=1; part text;
begin
  foreach part in array string_to_array(pattern,' ') loop
    while n<=cardinality(words) and not starts_with(words[n],part) loop n:=n+1; end loop;
    if n>cardinality(words) then return false; end if;
    n:=n+1;
  end loop;
  return true;
end $$;

create function public.bank_descriptor_internal(s text) returns text
language sql immutable security invoker set search_path=pg_catalog,public as $$
  select btrim(regexp_replace(translate(lower(s),'áéíóúüñ','aeiouun'),'[^a-z0-9]+',' ','g'))
$$;

create function public.bank_assert_action_internal(t uuid,a uuid,x jsonb) returns void
language plpgsql security invoker set search_path=pg_catalog,public as $$
declare
  r public.bank_statement_rows; k text:=x->>'kind'; cmd text:=x->>'action';
  alloc jsonb:=x#>'{allocations,0}'; bridge uuid; available numeric;
begin
  select line.* into strict r from public.bank_statement_rows line
  join public.bank_statement_imports i on i.id=line.import_id and i.tenant_id=t and i.erp_account_id=a
  where line.id=(x->>'row_id')::uuid and line.tenant_id=t;
  if r.amount is null or r.amount<=0 or cardinality(r.warning_codes)>0 or public.bank_held_internal(t,a,r)
     or nullif(btrim(x->>'evidence'),'') is null or not exists (select from public.bank_autopilot_looks l
       where l.id=(x->>'look_id')::uuid and l.tenant_id=t and l.account_id=a)
     or x ?| array['remainder','payroll','parts','settlement'] then
    raise exception 'bank_automatic_forbidden';
  end if;
  if k='operation' and cmd='associate_existing' and jsonb_array_length(x->'allocations')=1
     and alloc->>'match_kind'='direct' and (alloc->>'target_amount')::numeric=r.amount
     and (alloc->>'bank_amount')::numeric=r.amount and not (alloc ? 'settlement') then
    -- Dirección, importe real, vigencia, disponibilidad y cuenta van por el núcleo común.
    return;
  elsif k='cardDeposit' and cmd='post_journal' and r.direction='credit' then
    bridge:=(x#>>'{journal,counterpart_account_id}')::uuid;
    select coalesce(sum(case when day<=r.booking_date then debit else 0 end-credit),0)
      into available from public.bank_clearing_internal(t,a) where account_id=bridge;
    if available>=r.amount and exists (select from public.payment_terminal_profiles p
        join public.payment_terminal_terms term on term.terminal_profile_id=p.id and term.tenant_id=t
        where p.tenant_id=t and p.is_active and p.clearing_account_id=bridge and p.settlement_account_id=a
          and term.effective_from<=r.booking_date and coalesce(term.effective_to,'infinity')>=r.booking_date
          and exists (select from unnest(p.descriptor_patterns) pat where length(public.bank_descriptor_internal(pat))>0
             and position(public.bank_descriptor_internal(pat) in public.bank_descriptor_internal(r.normalized_description))>0)) then return; end if;
  elsif k='rule' and cmd in ('post_journal','create_expense') and exists (
    select from public.bank_reconciliation_rules rule where rule.tenant_id=t
      and rule.id=(x->>'rule_id')::uuid and rule.direction=r.direction and rule.action=cmd
      and public.bank_pattern_internal(rule.pattern,r.description)
      and rule.account_id=case cmd when 'post_journal' then (x#>>'{journal,counterpart_account_id}')::uuid
                              else (x#>>'{expense,account_id}')::uuid end
  ) then return;
  end if;
  raise exception 'bank_automatic_forbidden';
end $$;


-- Una llamada sólo vale para el intento que canjeó el boleto.
create function public.bank_finish_internal(j public.bank_autopilot_jobs,code text default null,
  retry_after interval default null) returns jsonb
language plpgsql security invoker set search_path=pg_catalog,public as $$
begin
  update public.bank_autopilot_jobs set state=case when retry_after is not null then 'pending'
     when code is null then 'done' else 'failed' end, error_code=code,
     attempts=case when code in ('busy','previous_missing','facts_changed') and retry_after is not null
       then greatest(0,j.attempts-1) else j.attempts end,
     due_at=clock_timestamp()+coalesce(retry_after,interval '0'),
     lease_id=null,lease_until=null,token_hash=null,staged=null
    where id=j.id;
  return jsonb_build_object('done',true,'code',code,'retry',retry_after is not null);
exception when unique_violation then
  -- La siguiente mirada ya espera. No resucitar la anterior en la misma cola.
  if j.message_id is not null or retry_after is null then raise; end if;
  update public.bank_autopilot_jobs set state='cancelled',due_at=clock_timestamp(), token_hash=null,lease_id=null,
    lease_until=null,staged=null,error_code='superseded' where id=j.id;
  return '{"done":true,"retry":true}'::jsonb;
end $$;

create function public.bank_lease_internal(job uuid,lease uuid) returns public.bank_autopilot_jobs
language plpgsql security invoker set search_path=pg_catalog,public as $$
declare j public.bank_autopilot_jobs;
begin
  select * into j from public.bank_autopilot_jobs where id=job and lease_id=lease
    and state='running' and lease_until>clock_timestamp() for update;
  if not found or not public.bank_enabled_internal() or (j.mode<>'check' and public.bank_mode_internal(j.tenant_id)<>j.mode) then
    raise exception using errcode='42501',message='bank_lease_invalid';
  end if;
  return j;
end $$;

create function public.fail_bank_autopilot_v1(p_job_id uuid,p_lease_id uuid,p_code text) returns jsonb
language plpgsql security definer set search_path=pg_catalog,public as $$
declare j public.bank_autopilot_jobs:=public.bank_lease_internal(p_job_id,p_lease_id);
begin
  if p_code is null or p_code !~ '^(pdf_[a-z_]+|reader_[a-z_]+|attachment_unavailable|read_failed|apply_failed|engine_failed)$'
     or length(p_code)>50 then p_code:='read_failed'; end if;
  return public.bank_finish_internal(j,p_code,case when j.attempts<3 and p_code !~ '^(pdf|reader)_'
     then case when j.attempts=1 then interval '5 minutes' else interval '30 minutes' end end);
end $$;

create function public.bank_prepare_internal(j public.bank_autopilot_jobs) returns jsonb
language plpgsql security invoker set search_path=pg_catalog,public as $$
declare f jsonb; h text;
begin
  if public.bank_busy_internal(j.tenant_id,j.account_id) then
    return public.bank_finish_internal(j,'busy',interval '5 minutes');
  end if;
  f:=public.bank_facts_internal(j.tenant_id,j.account_id);
  if jsonb_array_length(f->'rows')=0 then return public.bank_finish_internal(j); end if;
  h:=public.bank_digest_internal(f);
  update public.bank_autopilot_jobs set facts_hash=h where id=j.id;
  return jsonb_build_object('lease_id',j.lease_id,'facts',f,'facts_hash',h);
end $$;

create function public.claim_bank_autopilot_v1(p_job_id uuid,p_token text) returns jsonb
language plpgsql security definer set search_path=pg_catalog,public as $$
declare j public.bank_autopilot_jobs; file_id text; files integer;
begin
  update public.bank_autopilot_jobs set token_hash=null,lease_id=gen_random_uuid(),state='running',
    lease_until=clock_timestamp()+interval '3 minutes',facts_hash=null
    where public.bank_enabled_internal() and id=p_job_id and state='sent' and lease_until>clock_timestamp()
      and token_hash=encode(extensions.digest(p_token,'sha256'),'hex')
      and (mode='check' or mode=public.bank_mode_internal(tenant_id))
    returning * into j;
  if not found then return null; end if;
  if j.message_id is null then return public.bank_prepare_internal(j); end if;
  select count(*),min(coalesce(nullif(x->>'attachment_id',''),x->>'part_id')) into files,file_id
    from public.mail_messages m cross join lateral jsonb_array_elements(m.attachments) x
   where m.id=j.message_id and m.tenant_id=j.tenant_id and m.direction='in' and m.kind='statement'
     and (lower(x->>'mime_type')='application/pdf' or x->>'filename' ~* '\.pdf$');
  if files<>1 or nullif(file_id,'') is null then return public.bank_finish_internal(j,'pdf_attachment'); end if;
  return jsonb_build_object('lease_id',j.lease_id,'mode',j.mode,'message_id',j.message_id,
    'tenant_id',j.tenant_id,'attachment_id',file_id,
    'company_rut',(select coalesce(nullif(btrim(c.tax_id),''),c.rut) from public.companies c
      where c.tenant_id=j.tenant_id order by c.is_default desc nulls last,c.id limit 1));
end $$;

-- Entrada de comprobación explícita. Sólo para un adjunto ya enlazado por la importación.
create function public.check_bank_statement_v1(p_import_id uuid) returns uuid
language plpgsql security definer set search_path=pg_catalog,public as $$
declare t uuid:=public.bank_actor_internal(); job uuid;
begin
  if not public.bank_enabled_internal() then raise exception 'bank_disabled'; end if;
  insert into public.bank_autopilot_jobs(tenant_id,account_id,import_id,message_id,mode,reason)
    select t,i.erp_account_id,i.id,m.id,'check','check' from public.bank_statement_imports i
      join public.mail_messages m on m.tenant_id=i.tenant_id and m.id::text=i.source_metadata->>'mail_message_id'
     where i.id=p_import_id and i.tenant_id=t and m.kind='statement' and m.direction='in'
    returning id into job;
  if not found then raise exception using errcode='42501',message='bank_mail_not_accessible'; end if;
  return job;
end $$;

create function public.bank_import_internal(j public.bank_autopilot_jobs,s jsonb) returns uuid
language plpgsql security invoker set search_path=pg_catalog,public as $$
declare receipt jsonb; imported uuid;
begin
  receipt:=public.bank_save_internal(j.tenant_id,null,'mail:'||j.id,s->>'file_sha256',
    s->>'account_fingerprint',j.account_id,(s->'source_metadata')||jsonb_build_object('mail_message_id',j.message_id),s->'rows');
  imported:=(receipt->>'import_id')::uuid;
  perform public.bank_open_internal(j.tenant_id,null,j.account_id,array[imported]);
  return imported;
end $$;

create function public.bank_statement_valid_internal(s jsonb) returns boolean
language plpgsql immutable security invoker set search_path=pg_catalog,public as $$
declare m jsonb:=s->'source_metadata'; r jsonb; bal numeric:=(m->>'opening_balance')::numeric;
  lo date:=(m->>'period_from')::date; hi date:=(m->>'period_to')::date;
  n integer:=0; amount numeric;
begin
  if bal is null or bal<>trunc(bal) or lo is null or hi is null or hi<lo or
     coalesce(jsonb_typeof(s->'rows'),'')<>'array' or coalesce(s->'warnings','[]')<>'[]'
     or coalesce(m->'warnings','[]')<>'[]' then return false; end if;
  for r in select value from jsonb_array_elements(s->'rows') order by (value->>'ordinal')::int loop
    n:=n+1;
    amount:=(r->>'amount')::numeric;
    if (r->>'ordinal')::int is distinct from n or coalesce(r->>'direction','') not in ('credit','debit')
      or amount is null or amount<=0 or trunc(amount)<>amount or r->>'booking_date' is null
      or (r->>'booking_date')::date not between lo and hi or coalesce(r->'warning_codes','[]')<>'[]'
      then return false; end if;
    bal:=bal+case r->>'direction' when 'credit' then amount else -amount end;
    if (r->>'balance')::numeric is distinct from bal then return false; end if;
  end loop;
  return bal is not distinct from (m->>'closing_balance')::numeric;
exception when data_exception then return false;
end $$;

create function public.read_bank_autopilot_v1(p_job_id uuid,p_lease_id uuid,p_statement jsonb) returns jsonb
language plpgsql security definer set search_path=pg_catalog,public as $$
declare
  j public.bank_autopilot_jobs:=public.bank_lease_internal(p_job_id,p_lease_id);
  t uuid:=j.tenant_id; s jsonb:=p_statement; m jsonb:=s->'source_metadata';
  candidates uuid[]; result jsonb; prior record; same boolean;
begin
  if j.message_id is null or j.facts_hash is not null then raise exception 'bank_wrong_phase'; end if;
  if j.mode='check' then
    select (select coalesce(jsonb_agg(r.fingerprint order by r.ordinal),'[]') from public.bank_statement_rows r
              where r.tenant_id=t and r.import_id=j.import_id)
      = (select coalesce(jsonb_agg(x->>'fingerprint' order by (x->>'ordinal')::int),'[]')
              from jsonb_array_elements(s->'rows') x)
      and public.bank_statement_valid_internal(s) into same;
    update public.bank_autopilot_jobs set checked_equal=same where id=j.id;
    return public.bank_finish_internal(j);
  end if;
  if not public.bank_statement_valid_internal(s) then return public.bank_finish_internal(j,'reader_balance'); end if;
  perform public.bank_lock_internal(t);
  if not exists(select from public.company_settings where tenant_id=t and key='bank_autopilot_mode'
      and lower(btrim(value))=j.mode for share) then raise exception 'bank_mode_changed'; end if;
  select array_agg(distinct i.erp_account_id) into candidates from public.bank_statement_imports i
    where i.tenant_id=t and i.source_metadata->>'account_ending'=nullif(m->>'account_ending','');
  if coalesce(cardinality(candidates),0)<>1 then return public.bank_finish_internal(j,'account_ambiguous'); end if;
  j.account_id:=candidates[1];
  if not exists (select from public.bank_statement_imports i
      join public.mail_messages prev on prev.tenant_id=t and prev.id::text=i.source_metadata->>'mail_message_id'
      join public.mail_messages cur on cur.tenant_id=t and cur.id=j.message_id and cur.kind='statement'
        and cur.direction='in' and lower(btrim(cur.from_address))=lower(btrim(prev.from_address))
      where i.tenant_id=t and i.erp_account_id=j.account_id and i.status='reconciled'
        and prev.id<>j.message_id and prev.direction='in' and prev.kind='statement' and btrim(prev.from_address)<>'')
    then return public.bank_finish_internal(j,'sender_unknown'); end if;
  if public.bank_busy_internal(t,j.account_id) then return public.bank_finish_internal(j,'busy',interval '5 minutes'); end if;
  select id into j.import_id from public.bank_statement_imports i where i.tenant_id=t
    and i.erp_account_id=j.account_id and i.file_sha256=s->>'file_sha256';
  if j.import_id is not null and not exists (select from public.bank_statement_imports i
        where i.id=j.import_id and i.source_metadata->>'mail_message_id'=j.message_id::text and i.automatic) then
    return public.bank_finish_internal(j);
  end if;
  if j.import_id is null then
    -- Un día con más de una cartola puede partir donde terminó la de la mañana.
    select p.* into prior from public.bank_periods_internal(t,j.account_id) p
      join public.bank_statement_imports old_i on old_i.id=p.id
      left join public.mail_messages old_m on old_m.tenant_id=t and old_m.id::text=old_i.source_metadata->>'mail_message_id'
      where p.last_day<(m->>'period_from')::date or (p.last_day=(m->>'period_from')::date
        and (p.first_day<p.last_day or old_m.received_at<(select received_at from public.mail_messages where id=j.message_id)))
      order by p.last_day desc,coalesce(old_m.received_at,old_i.created_at) desc,p.id limit 1;
    if not found or prior.closing is distinct from (m->>'opening_balance')::numeric then
      return public.bank_finish_internal(j,'previous_missing',
        case when j.created_at>clock_timestamp()-interval '2 days' then interval '30 minutes' end);
    end if;
  end if;
  begin
    j.import_id:=public.bank_import_internal(j,s);
    result:=public.bank_prepare_internal(j);
    if j.mode='shadow' then raise sqlstate 'ZB001'; end if;
  exception when sqlstate 'ZB001' then
    -- La función vive en otra transacción. Se repite la misma importación
    -- con ids estables dentro de la subtransacción final que sí prueba el libro.
    if result ? 'done' then return public.bank_finish_internal(j); end if;
  end;
  update public.bank_autopilot_jobs set account_id=j.account_id,import_id=j.import_id,
     facts_hash=result->>'facts_hash',staged=case when j.mode='shadow' then s end where id=j.id;
  return result;
end $$;

-- Cubrir sólo lo que sigue abierto en este archivo. Nunca completar el resto
-- con las sugerencias de otra pantalla.
create function public.bank_actions_internal(t uuid,i uuid,actions jsonb) returns jsonb
language sql stable security invoker set search_path=pg_catalog,public as $$
  select coalesce(jsonb_agg(coalesce(actions->r.id::text,
        jsonb_build_object('row_id',r.id,'action','pending')) order by r.booking_date,r.ordinal,r.id),'[]')
  from public.bank_statement_rows r left join public.bank_reconciliation_row_decisions d on d.row_id=r.id
  where r.tenant_id=t and r.import_id=i and coalesce(d.disposition,'pending')='pending'
$$;

create function public.bank_execute_internal(j public.bank_autopilot_jobs,look uuid,f jsonb,result jsonb)
returns jsonb language plpgsql security invoker set search_path=pg_catalog,public as $$
declare
  t uuid:=j.tenant_id; a uuid:=j.account_id; accepted integer:=0; problems jsonb:='[]';
  batch record; item record; q jsonb; rid uuid; v text; asked integer:=0;
  qs jsonb:=result->'questions'; next_revision bigint;
begin
  if jsonb_typeof(result->'decisions') is distinct from 'array'
    or jsonb_typeof(result->'questions') is distinct from 'array' or exists (
      select from jsonb_array_elements((result->'decisions')||(result->'questions')) x
      left join jsonb_array_elements(f->'rows') r on r->>'id'=x->>'row_id'
      group by x->>'row_id' having count(*)<>1 or count(r)<>1)
    then raise exception 'bank_result_invalid'; end if;
  for batch in
    select i.id,i.revision,min(r.booking_date),
      jsonb_object_agg(r.id,(x->'action') || jsonb_build_object('look_id',look,'kind',x->>'kind',
        'evidence',x->>'evidence','rule_id',x->>'rule_id','row_id',r.id)) as actions,count(*) as n
    from jsonb_array_elements(result->'decisions') x
    join public.bank_statement_rows r on r.id=(x->>'row_id')::uuid and r.tenant_id=t
    join public.bank_statement_imports i on i.id=r.import_id and i.tenant_id=t and i.erp_account_id=a
    group by i.id order by min(r.booking_date),i.id
  loop
    begin
      perform private.apply_bank_reconciliation_actions_without_terminal_settlements(t,null,batch.id,batch.revision,'auto:'||look||':'||batch.id,
          public.bank_actions_internal(t,batch.id,batch.actions));
      accepted:=accepted+batch.n;
    exception when others then
      -- La subtransacción deshizo el lote entero. Aislar el rechazo con
      -- el mismo escritor, en orden bancario y contra la revisión vigente.
      for item in select r.id,batch.actions->r.id::text as action
        from public.bank_statement_rows r where r.tenant_id=t and r.import_id=batch.id
          and batch.actions ? r.id::text order by r.booking_date,r.ordinal,r.id
      loop
        begin
          select revision into strict next_revision from public.bank_statement_imports
            where tenant_id=t and id=batch.id;
          perform private.apply_bank_reconciliation_actions_without_terminal_settlements(t,null,batch.id,next_revision,'auto:'||look||':'||item.id,
            public.bank_actions_internal(t,batch.id,jsonb_build_object(item.id::text,item.action)));
          accepted:=accepted+1;
        exception when others then
          problems:=problems||jsonb_build_array(jsonb_build_object('import_id',batch.id,'row_id',item.id,'code',sqlstate,
            'cause',case when sqlerrm ~ '^bank_[a-z_]+$' then sqlerrm else 'write_failed' end));
          qs:=qs||jsonb_build_array(jsonb_build_object('row_id',item.id,'reason','write_rejected',
              'title','No se pudo conciliar','detail','Revisar movimiento','options','[]'::jsonb));
        end;
      end loop;
    end;
  end loop;
  delete from public.bank_questions b where b.tenant_id=t and b.account_id=a
    and not exists(select from jsonb_array_elements(qs) candidate where candidate->>'row_id'=b.row_id::text);
  for q in select value from jsonb_array_elements(qs) loop
    rid:=(q->>'row_id')::uuid;
    if not exists (select from jsonb_array_elements(f->'rows') r where r->>'id'=rid::text
      and (not (r->>'held_by_person')::boolean or (r->>'undone')::boolean)) or
      (select is_settled from public.bank_statement_row_repeat_internal(t,rid)) then continue; end if;
    -- Cambiar la acción también cambia la versión. Una venta ajena no la invalida.
    v:=public.bank_digest_internal(jsonb_build_array(q->'title',q->'detail',q->'options'));
    insert into public.bank_questions(tenant_id,account_id,row_id,version,question)
      values(t,a,rid,v,q)
      on conflict(row_id) do update set question=q,version=v,
        postponed_until=case when bank_questions.postponed_until>now() then bank_questions.postponed_until end;
    if not exists(select from public.bank_questions where row_id=rid and postponed_until>now()) then
      asked:=asked+1;
    end if;
  end loop;
  return jsonb_build_object('closed',accepted,'asked',asked,'questions',qs,'rejections',problems);
end $$;

create function public.apply_bank_autopilot_v1(p_job_id uuid,p_lease_id uuid,p_facts_hash text,
    p_result jsonb,p_engine_version text) returns jsonb
language plpgsql security definer set search_path=pg_catalog,public as $$
declare
  j public.bank_autopilot_jobs:=public.bank_lease_internal(p_job_id,p_lease_id);
  t uuid:=j.tenant_id; a uuid:=j.account_id; look uuid:=gen_random_uuid(); f jsonb;
  report jsonb; stale boolean:=false; good boolean;
begin
  if j.mode='check' or j.facts_hash is null or p_facts_hash is distinct from j.facts_hash
    or coalesce(length(p_engine_version),0) not between 1 and 128 then raise exception 'bank_wrong_phase'; end if;
  perform public.bank_lock_internal(t);
  if not exists(select from public.company_settings where tenant_id=t and key='bank_autopilot_mode'
      and lower(btrim(value))=j.mode for share) then raise exception 'bank_mode_changed'; end if;
  if public.bank_busy_internal(t,a) then return public.bank_finish_internal(j,'busy',interval '5 minutes'); end if;
  insert into public.bank_autopilot_looks(id,tenant_id,account_id,job_id,reason,mode,facts_hash,engine_version,accepted,result)
    values(look,t,a,j.id,j.reason,j.mode,j.facts_hash,p_engine_version,false,p_result);
  begin
    if j.mode='shadow' and j.message_id is not null then perform public.bank_import_internal(j,j.staged); end if;
    f:=public.bank_facts_internal(t,a);
    stale:=public.bank_digest_internal(f)<>j.facts_hash;
    if not stale then report:=public.bank_execute_internal(j,look,f,p_result); end if;
    if j.mode='shadow' then raise sqlstate 'ZB001'; end if;
  exception when sqlstate 'ZB001' then null;
  end;
  if stale then
    update public.bank_autopilot_looks set result=result||'{"stale":true}' where id=look;
    if j.message_id is null then
      perform public.bank_finish_internal(j,'facts_changed');
      perform public.bank_request_look_internal(t,a,'facts_changed');
      return '{"done":true,"retry":true}'::jsonb;
    end if;
    return public.bank_finish_internal(j,'facts_changed',interval '0');
  end if;
  good:=jsonb_array_length(report->'rejections')=0;
  update public.bank_autopilot_looks set result=result||report,accepted=good,
    closed=(report->>'closed')::int,asked=(report->>'asked')::int where id=look;
  return public.bank_finish_internal(j)||(report-'questions');
end $$;

-- La fila se arrienda antes de mandar el HTTP. Una caída de la red o de la
-- función no puede dejar la casilla esperando para siempre.
create function public.bank_dispatch_internal(only_id uuid default null) returns integer
language plpgsql security definer set search_path=pg_catalog,public as $$
declare endpoint_url text; job record; ticket text; n integer:=0;
begin
  select endpoint into endpoint_url from public.bank_autopilot_runtime where singleton and enabled;
  if endpoint_url is null then return 0; end if;
  for job in select id from public.bank_autopilot_jobs
    where state='pending' and due_at<=clock_timestamp() and (only_id is null or id=only_id)
      and (mode='check' or mode=public.bank_mode_internal(tenant_id))
    order by due_at,id limit 10 for update skip locked
  loop
    begin
      ticket:=encode(extensions.gen_random_bytes(32),'hex');
      update public.bank_autopilot_jobs set state='sent',attempts=attempts+1,error_code=null,
        lease_until=clock_timestamp()+interval '3 minutes',token_hash=encode(extensions.digest(ticket,'sha256'),'hex')
        where id=job.id;
      perform net.http_post(url:=endpoint_url,headers:='{"Content-Type":"application/json"}'::jsonb,
        body:=jsonb_build_object('job_id',job.id,'token',ticket),timeout_milliseconds:=10000);
      n:=n+1;
    exception when others then
      -- El trabajador volverá a buscarla. El correo se conserva.
      update public.bank_autopilot_jobs set error_code='dispatch_failed',attempts=attempts+1,
        state=case when attempts>=2 then 'failed' else 'pending' end,
        due_at=clock_timestamp()+case when attempts=0 then interval '5 minutes' else interval '30 minutes' end
        where id=job.id;
    end;
  end loop;
  return n;
end $$;

create function public.bank_mail_internal() returns trigger
language plpgsql security definer set search_path=pg_catalog,public as $$
declare m text; job uuid;
begin
  m:=public.bank_mode_internal(new.tenant_id);
  if m in ('shadow','on') and new.kind='statement' and new.direction='in' and new.has_attachments
    and not exists(select from public.bank_mail_seen where message_id=new.id and mode=m) then
    insert into public.bank_autopilot_jobs(tenant_id,message_id,reason,mode)
      values(new.tenant_id,new.id,'mail',m) on conflict do nothing returning id into job;
    if job is not null then perform public.bank_dispatch_internal(job); end if;
  end if;
  return new;
exception when others then
  -- Guardar el correo es prioritario. El reloj vuelve a buscarlo.
  raise warning 'bank_mail %',sqlstate;
  return new;
end $$;
create trigger bank_mail after insert or update of kind,attachments,has_attachments on public.mail_messages
  for each row when (new.direction='in' and new.kind='statement' and new.has_attachments)
  execute function public.bank_mail_internal();

create function public.bank_rule_changed_internal() returns trigger
language plpgsql security definer set search_path=pg_catalog,public as $$
declare t uuid:=coalesce(new.tenant_id,old.tenant_id); a uuid;
begin
  if public.bank_mode_internal(t)<>'off' then
    for a in select distinct erp_account_id from public.bank_statement_imports where tenant_id=t loop
      perform public.bank_request_look_internal(t,a,'rule');
    end loop;
  end if;
  return null;
end $$;
create trigger bank_rule_changed after insert or update or delete on public.bank_reconciliation_rules
 for each row execute function public.bank_rule_changed_internal();

-- Es una señal de cambio, nunca un conciliador. No se recorre el catálogo
-- ni se instala ningún disparador de banco en las tablas de ventas o pagos.
-- Lo que la empresa registró por esos montos en esta cuenta. Lo usan el reloj,
-- para volver a mirar, y la respuesta de un toque, para no crear de nuevo algo
-- que otra persona acaba de registrar. Mismos asientos que los candidatos.
create function public.bank_same_amount_internal(t uuid,a uuid,amounts numeric[])
returns table(id uuid,direction text,recorded_at timestamptz)
language sql stable security invoker set search_path=pg_catalog,public as $$
  select p.id,'credit',p.created_at from public.sales_payments p
    where p.tenant_id=t and p.deleted_at is null and p.amount=any(amounts) and p.date>=now()-interval '166 days'
  union all select p.id,'debit',p.created_at from public.purchase_payments p
    where p.tenant_id=t and p.deleted_at is null and p.amount=any(amounts) and p.date>=now()-interval '166 days'
  union all select p.id,'debit',p.created_at from public.expense_payments p
    where p.tenant_id=t and p.amount=any(amounts) and p.payment_date>=now()-interval '166 days'
  union all select e.id,'debit',greatest(e.created_at,e.updated_at) from public.expenses e
    where e.tenant_id=t and e.posting_status='posted' and e.payment_status='paid' and e.total_amount=any(amounts)
      and coalesce(e.paid_at,e.issue_date)::date>=current_date-166
  union all select e.id,case when l.debit_amount>l.credit_amount then 'credit' else 'debit' end,e.created_at
    from public.journal_entries e
      join public.journal_lines l on l.tenant_id=t and l.entry_id=e.id and l.account_id=a
    where e.tenant_id=t and e.status='posted' and e.entry_date>=current_date-166
      and coalesce(e.source_module,'') not in ('sales','purchases','expenses','payroll')
      and abs(l.debit_amount-l.credit_amount)=any(amounts)
$$;

create function public.bank_watch_internal(t uuid,a uuid) returns text
language sql stable security invoker set search_path=pg_catalog,public as $$
  select md5(coalesce(string_agg(m.id::text,',' order by m.id),'')) from public.bank_same_amount_internal(t,a,array(
    select distinct r.amount from public.bank_statement_rows r
      join public.bank_statement_imports i on i.id=r.import_id and i.erp_account_id=a
      left join public.bank_reconciliation_row_decisions d on d.row_id=r.id
    where r.tenant_id=t and r.booking_date>=public.tenant_business_date(t,now())-119
      and coalesce(d.disposition,'pending')='pending')) m
$$;

create function public.bank_clock_internal() returns integer
language plpgsql security definer set search_path=pg_catalog,public as $$
declare
  j public.bank_autopilot_jobs; shop record; a uuid; last public.bank_watch;
  local_now timestamp; due timestamp; stamp_now text; why text;
begin
  if not public.bank_enabled_internal() or not pg_try_advisory_xact_lock(hashtextextended('bank_clock',0))
    then return 0; end if;
  delete from public.bank_autopilot_looks where closed=0 and looked_at<now()-interval '30 days';
  delete from public.bank_mail_seen where expires_at<now();
  with expired as (
    delete from public.bank_autopilot_jobs
      where state in ('done','failed','cancelled') and due_at<now()-interval '30 days'
      returning message_id,mode,state
  )
  insert into public.bank_mail_seen(message_id,mode,expires_at)
    select m.id,e.mode,m.received_at+interval '45 days' from expired e
      join public.mail_messages m on m.id=e.message_id
      where e.mode<>'check' and e.state<>'cancelled' and m.received_at>=now()-interval '45 days'
    on conflict do nothing;
  for j in select * from public.bank_autopilot_jobs where state in ('pending','running','sent') and
    (lease_until<clock_timestamp() or (mode<>'check' and mode<>public.bank_mode_internal(tenant_id)))
    for update skip locked
  loop
    if j.mode<>'check' and j.mode<>public.bank_mode_internal(j.tenant_id) then
      update public.bank_autopilot_jobs set state='cancelled',due_at=clock_timestamp(),token_hash=null,lease_id=null,lease_until=null,staged=null where id=j.id;
    else
      perform public.bank_finish_internal(j,'timeout',case when j.attempts<3
        then case when j.attempts=1 then interval '5 minutes' else interval '30 minutes' end end);
    end if;
  end loop;
  for shop in select t.id,lower(btrim(s.value)) as mode,coalesce(t.timezone,'America/Santiago') as zone
    from public.company_settings s join public.tenants t on t.id=s.tenant_id and t.is_active
    where s.key='bank_autopilot_mode' and lower(btrim(s.value)) in ('on','shadow')
  loop
    -- Igual que el aviso de correo, el último día debe estar dentro de
    -- la cartola manual. Una cartola posterior por sí sola no prueba nada.
    begin
      insert into public.bank_autopilot_jobs(tenant_id,message_id,reason,mode)
        select shop.id,m.id,'mail',shop.mode from public.mail_messages m
        where m.tenant_id=shop.id and m.direction='in' and m.kind='statement'
          and m.has_attachments and m.received_at>=now()-interval '45 days'
          and not exists (select from public.bank_autopilot_jobs j0 where j0.message_id=m.id
            and j0.tenant_id=shop.id and j0.mode=shop.mode and j0.state<>'cancelled')
          and not exists (select from public.bank_mail_seen s0 where s0.message_id=m.id and s0.mode=shop.mode)
          and not exists (
            select from public.bank_statement_imports i where i.tenant_id=shop.id
              and (i.source_metadata->>'mail_message_id'=m.id::text
                or (i.source_metadata->>'mail_message_id' is null
                  and exists (select from public.bank_statement_rows x where x.tenant_id=shop.id and x.import_id=i.id
                    and x.booking_date<=public.mail_statement_until_internal(m.subject,m.received_at))
                  and exists (select from public.bank_statement_rows x where x.tenant_id=shop.id and x.import_id=i.id
                    and x.booking_date>=public.mail_statement_until_internal(m.subject,m.received_at)))))
        order by m.received_at,m.id on conflict do nothing;
    exception when others then raise warning 'bank_mail_recovery %',sqlstate;
    end;
    local_now:=clock_timestamp() at time zone shop.zone;
    due:=local_now::date+case when local_now::time>=time '20:30' then time '20:30'
        when local_now::time>=time '08:30' then time '08:30' end;
    for a in select distinct i.erp_account_id from public.bank_statement_imports i
      join public.bank_statement_rows r on r.import_id=i.id
      left join public.bank_reconciliation_row_decisions d on d.row_id=r.id
      where i.tenant_id=shop.id and r.booking_date between local_now::date-119 and local_now::date
       and coalesce(d.disposition,'pending')='pending'
    loop
      begin
        select * into last from public.bank_watch where tenant_id=shop.id and account_id=a;
        stamp_now:=public.bank_watch_internal(shop.id,a);
        why:=case when due>coalesce(last.slot,'-infinity') then 'schedule'
          when stamp_now is distinct from last.stamp then 'amount'
          when exists(select from public.bank_questions q where q.tenant_id=shop.id and q.account_id=a
            and q.postponed_until<=now()) then 'wait_over' end;
        if why is not null then
          perform public.bank_request_look_internal(shop.id,a,why);
          insert into public.bank_watch(tenant_id,account_id,slot,stamp) values(shop.id,a,coalesce(due,last.slot),stamp_now)
            on conflict(tenant_id,account_id) do update set slot=excluded.slot,stamp=excluded.stamp;
        end if;
      exception when others then raise warning 'bank_watch %',sqlstate;
      end;
    end loop;
  end loop;
  return public.bank_dispatch_internal();
end $$;

-- La comisión es mensual. Sólo se propone con cartolas que cubren el mes
-- entero y se anota únicamente cuando la persona acepta esa versión.
create or replace function public.bank_commissions_internal(p_tenant uuid)
returns setof jsonb language sql stable security invoker set search_path = pg_catalog, public
as $$
  with terminals as materialized (
    select t.id, t.terminal_name, t.settlement_account_id as bank_id,
           t.clearing_account_id as bridge_id, t.commission_expense_account_id as cost_id,
           w.first_on_month
      from public.payment_terminal_profiles t
      join public.bank_watch w on w.tenant_id=t.tenant_id and w.account_id=t.settlement_account_id
                              and w.first_on_month is not null
      join public.accounts b on b.id=t.clearing_account_id and b.tenant_id=t.tenant_id and b.is_active
      join public.accounts c on c.id=t.commission_expense_account_id and c.tenant_id=t.tenant_id
                             and c.is_active and c.type='expense'
     where t.tenant_id=p_tenant and t.is_active
       -- Una cuenta puente compartida no demuestra de quién es el abono.
       and not exists (select from public.payment_terminal_profiles other
                        where other.tenant_id=t.tenant_id and other.is_active and other.id<>t.id
                          and other.clearing_account_id=t.clearing_account_id)
  ), coverage as (
    select b.bank_id,range_agg(daterange(p.first_day,p.last_day,'[]')) as covered
      from (select distinct bank_id from terminals) b
      cross join lateral public.bank_periods_internal(p_tenant,b.bank_id) p
     where p.last_day >= p.first_day
     group by b.bank_id
  ), entries as materialized (
    -- Una sola observación por asiento. También incluye liquidaciones de la
    -- conciliación anterior y ajustes ya anotados con el comando manual.
    select t.id, e.id as entry_id, e.entry_date as day, date_trunc('month',e.entry_date)::date as month,
           e.reversal_of_id is null and not exists (
             select from public.journal_entries r where r.tenant_id=p_tenant
               and r.reversal_of_id=e.id and r.status='posted') as live,
           sum(l.credit_amount-l.debit_amount) filter (where l.account_id=t.bridge_id) as from_bridge,
           sum(l.debit_amount-l.credit_amount) filter (where l.account_id=t.bank_id) as to_bank,
           sum(l.debit_amount-l.credit_amount) filter (where l.account_id=t.cost_id) as to_cost
      from terminals t
      join public.journal_lines l on l.tenant_id=p_tenant and l.account_id in (t.bridge_id,t.bank_id,t.cost_id)
      join public.journal_entries e on e.tenant_id=l.tenant_id and e.id=l.entry_id and e.status='posted'
     -- Los abonos anteriores sirven para medir la tasa del primer mes.
     where e.entry_date >= t.first_on_month-119
       and e.entry_date < date_trunc('month',public.tenant_business_date(p_tenant,now()))::date
     group by t.id,e.id
    having sum(l.credit_amount-l.debit_amount) filter (where l.account_id=t.bridge_id)>0
  ), deposits as materialized (
    select id, day, month, to_bank as net,
           -- 0,007 <= (bruto - neto) / bruto <= 0,023.
           -- Sólo se mide si los extremos dan el mismo múltiplo de $500.
           case when ceil(to_bank*1000/(993*500)) = floor(to_bank*1000/(977*500))
                then ceil(to_bank*1000/(993*500))*500 end as gross
      from entries where live and to_bank>0 and from_bridge=to_bank
  ), months as (
    select d.id,d.month,(d.month+interval '1 month')::date-1 as last_day,sum(d.net) as net_amount
      from deposits d join terminals t on t.id=d.id join coverage c on c.bank_id=t.bank_id
     -- Antes de la primera mirada en modo activo, la empresa podía llevar
     -- la comisión de otra forma. Nunca volver a cobrar esos meses.
     where d.month >= t.first_on_month
       and c.covered @> daterange(d.month,(d.month+interval '1 month')::date,'[)')
     group by d.id,d.month
  ), measured as (
    -- Los 120 días terminan en el mes conciliado. Los abonos de meses
    -- posteriores no cambian una pregunta antigua.
    select m.id,m.month,m.last_day,m.net_amount,count(d.gross) as sample_count,
           sum(d.gross-d.net) as fees, sum(d.gross) as gross
      from months m left join deposits d on d.id=m.id and d.day between m.last_day-119 and m.last_day
     group by m.id,m.month,m.last_day,m.net_amount
  ), weighted as (
    -- Ponderar por monto y por el contrato vigente en la fecha de cada venta.
    -- Si falta la tarifa de algún medio, no extrapolar desde los otros.
    select m.id,m.month,
           sum(p.amount*term.bps_with_vat) as fees, sum(p.amount)*100000000 as gross
      from measured m
      join public.payment_methods pm on pm.tenant_id=p_tenant and pm.terminal_profile_id=m.id
      join public.sales_payments p on p.tenant_id=p_tenant and p.payment_method_id=pm.id
         and p.deleted_at is null and p.amount>0
         and public.accounting_day_internal(p_tenant,p.date) between m.month and m.last_day
      join public.sales_invoices invoice on invoice.tenant_id=p_tenant and invoice.id=p.invoice_id
         and public.sales_invoice_is_sale_internal(invoice.status,invoice.voided_at)
      cross join lateral (
        select case when count(*)=1 then max(x.commission_rate_bps::numeric*(10000+x.commission_vat_bps)) end as bps_with_vat
          from public.payment_terminal_terms x
         where x.tenant_id=p_tenant and x.terminal_profile_id=m.id and x.payment_method_id=pm.id
           and public.accounting_day_internal(p_tenant,p.date) between x.effective_from and coalesce(x.effective_to,'infinity'::date)
      ) term
     where m.sample_count<8
     group by m.id,m.month
    having count(*)=count(term.bps_with_vat)
  ), recorded as (
    select id,month,coalesce(sum(least(to_cost,from_bridge)) filter (where live),0) as posted_amount,
           md5(string_agg(entry_id::text || live::text,',' order by entry_id)) as previous
      from entries where to_cost>0 group by id,month
  ), basis as (
    select m.*,t.bank_id,t.bridge_id,t.cost_id,t.terminal_name,
           coalesce(r.posted_amount,0) as posted_amount,r.previous,
           case when m.sample_count>=8 then 'measured' else 'configured' end as rate_source,
           case when m.sample_count>=8 then m.fees else w.fees end as numerator,
           case when m.sample_count>=8 then m.gross else w.gross end as denominator
      from measured m join terminals t on t.id=m.id
      left join weighted w on w.id=m.id and w.month=m.month
      left join recorded r on r.id=m.id and r.month=m.month
  ), calculated as (
    select b.*,numerator/denominator as rate,
           round(net_amount*numerator/(denominator-numerator)) as calculated_amount
      from basis b where denominator>numerator and numerator>0
  ), questions as (
    select c.month,c.id,c.previous,jsonb_build_object(
      'row_id',md5(concat_ws(':','bank-commission',p_tenant,c.id,to_char(c.month,'YYYY-MM')))::uuid,
      'terminal_profile_id',c.id,'terminal_name',c.terminal_name,'month',c.month,
      'booking_date',c.last_day,'account_id',c.bank_id,'clearing_account_id',c.bridge_id,
      'commission_expense_account_id',c.cost_id,'amount',(c.calculated_amount-c.posted_amount)::bigint,
      'net_amount',c.net_amount::bigint,'rate',c.rate,'rate_source',c.rate_source,'sample_count',c.sample_count,
      'calculated_amount',c.calculated_amount,'posted_amount',c.posted_amount::bigint,
      'title','Comisión de tarjetas · ' || (array['enero','febrero','marzo','abril','mayo','junio',
          'julio','agosto','septiembre','octubre','noviembre','diciembre'])[extract(month from c.month)::int],
      'detail',replace(to_char(c.rate*100,'FM990.00'),'.',',') || ' % de $'
                || replace(to_char(c.net_amount/(1-c.rate),'FM999,999,999,999,999,990'),',','.')
    ) as body
    from calculated c
    where c.calculated_amount>0 and (c.calculated_amount-c.posted_amount)*10>=c.calculated_amount
      and c.posted_amount=trunc(c.posted_amount)
  )
  select body || jsonb_build_object('version',md5(body::text || coalesce(previous,'')))
    from questions order by month,id
$$;
revoke all on function public.bank_commissions_internal(uuid) from public, anon, authenticated, service_role;

create or replace function public.bank_accept_commission_internal(
  p_tenant uuid, p_actor uuid, p_row uuid, p_version text
) returns jsonb language plpgsql security invoker set search_path = pg_catalog, public, pg_temp
as $$
declare
  q jsonb;
  receipt jsonb;
begin
  if p_actor is null or auth.uid() is distinct from p_actor or p_tenant is null
     or public.user_tenant_id() is distinct from p_tenant
     or not public.can_manage_tenant_accounting(p_tenant) then
    raise exception using errcode = '42501', message = 'accounting_access_required';
  end if;
  perform public.bank_lock_internal(p_tenant);
  if public.bank_mode_internal(p_tenant)<>'on' then return '{"stale":true}'::jsonb; end if;
  select x into q from public.bank_commissions_internal(p_tenant) x where (x->>'row_id')::uuid=p_row;
  if not found or q->>'version' is distinct from p_version then
    return jsonb_build_object('stale',true,'question',q);
  end if;
  receipt := public.post_manual_journal_v1(
    'bank-commission:' || p_row::text || ':' || p_version,(q->>'booking_date')::date,'adjustment',
    (q->>'title') || ' · ' || (q->>'terminal_name'),q->>'detail',
    jsonb_build_array(
      jsonb_build_object('account_id',q->'commission_expense_account_id','debit',q->'amount'),
      jsonb_build_object('account_id',q->'clearing_account_id','credit',q->'amount')));
  return receipt || jsonb_build_object('stale',false,'row_id',p_row,'amount',q->'amount',
                                       'account_id',q->'account_id','commission',true);
end;
$$;
revoke all on function public.bank_accept_commission_internal(uuid,uuid,uuid,text)
  from public, anon, authenticated, service_role;

-- Las opciones que ve la persona son índices. La acción nunca cruza esta frontera.
create function public.bank_public_question_internal(q public.bank_questions) returns jsonb
language sql immutable security invoker set search_path=pg_catalog,public as $$
  select jsonb_build_object('row_id',q.row_id,'version',q.version,'title',q.question->>'title',
    'detail',q.question->>'detail','reason',q.question->>'reason','options',
    coalesce((select jsonb_agg(jsonb_build_object('option',n-1,'label',x->>'label') order by n)
      from jsonb_array_elements(q.question->'options') with ordinality opt(x,n)),'[]'))
$$;

create function public.bank_questions_internal(t uuid) returns setof jsonb
language sql stable security invoker set search_path=pg_catalog,public as $$
  select public.bank_public_question_internal(q) from public.bank_questions q
  join public.bank_statement_rows r on r.id=q.row_id and r.tenant_id=t
  left join public.bank_reconciliation_row_decisions d on d.row_id=q.row_id
  where q.tenant_id=t and coalesce(d.disposition,'pending')='pending'
    and coalesce(q.postponed_until,'-infinity')<=now() and not public.bank_drafted_internal(t,r)
    and not (select is_settled from public.bank_statement_row_repeat_internal(t,r.id))
  union all
  -- Incluso con cero filas abiertas. Se consulta en vivo para que el aviso
  -- desaparezca sólo al corregir el origen o deshacer la asociación.
  select jsonb_build_object('row_id',r.id,'version',md5(d.id::text||coalesce(s.item::text,'')),
      'title',left(r.description,90),'detail',case when s.item is null then 'Operación anulada o de otra cuenta'
      when s.item->>'direction'<>r.direction then 'Cambió el sentido' else 'Cambió el monto' end,
      'reason','target_changed','options','[]'::jsonb)
    from public.bank_reconciliation_row_decisions d
    join public.bank_statement_imports i on i.id=d.import_id and i.tenant_id=t
    join public.bank_statement_rows r on r.id=d.row_id and r.tenant_id=t
      and r.booking_date between public.tenant_business_date(t,now())-119 and public.tenant_business_date(t,now())
    join public.bank_reconciliation_allocations l on l.row_id=d.row_id and l.tenant_id=t
    cross join lateral (select public.bank_reconciliation_target_snapshot(t,i.erp_account_id,
      l.target_kind,l.target_id) as item offset 0) s
    where d.tenant_id=t and d.automatic and d.disposition='reconciled'
      and (s.item is null or (s.item->>'amount')::numeric is distinct from r.amount
          or s.item->>'direction' is distinct from r.direction)
$$;

create function public.answer_bank_question_v1(p_row_id uuid,p_option integer,p_version text,p_operation_key text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare
  t uuid:=public.bank_actor_internal(); actor_id uuid:=auth.uid(); q public.bank_questions;
  opt jsonb; rule jsonb; i public.bank_statement_imports; r public.bank_statement_rows;
  receipt_json jsonb; act jsonb;
begin
  if coalesce(length(btrim(p_operation_key)),0) not between 1 and 180 or p_row_id is null then
    raise exception 'bank_answer_invalid'; end if;
  perform public.bank_lock_internal(t);
  select receipt into receipt_json from public.bank_answers where tenant_id=t and operation_key=p_operation_key;
  if found then return receipt_json; end if;
  if public.bank_mode_internal(t)<>'on' then raise exception 'bank_disabled'; end if;
  if p_option is null or p_option not between 0 and 3 then raise exception 'bank_option_invalid'; end if;
  select * into q from public.bank_questions where tenant_id=t and row_id=p_row_id for update;
  if not found then
    if p_option<>0 then return '{"stale":true}'::jsonb; end if;
    receipt_json:=public.bank_accept_commission_internal(t,actor_id,p_row_id,p_version);
    if receipt_json->>'stale'='true' then return receipt_json; end if;
  else
    select * into strict r from public.bank_statement_rows where tenant_id=t and id=p_row_id;
    select * into strict i from public.bank_statement_imports where tenant_id=t and id=r.import_id;
    if q.postponed_until>now() or public.bank_drafted_internal(t,r)
       or (select is_settled from public.bank_statement_row_repeat_internal(t,r.id)) or exists (
      select from public.bank_reconciliation_row_decisions d where d.row_id=r.id and d.disposition<>'pending'
    ) then return '{"stale":true,"question":null}'::jsonb; end if;
    if q.version is distinct from p_version then
      return jsonb_build_object('stale',true,'question',public.bank_public_question_internal(q)); end if;
    opt:=q.question->'options'->p_option;
    if opt is null then raise exception 'bank_option_invalid'; end if;
    if opt->>'wait_days'='7' then
      update public.bank_questions set postponed_until=clock_timestamp()+interval '7 days' where row_id=p_row_id
        returning jsonb_build_object('until',postponed_until,'row_id',row_id) into receipt_json;
    else
      rule:=opt->'rule'; act:=opt->'action';
      if act->>'row_id' is distinct from p_row_id::text or act->>'action' not in
          ('associate_existing','pay_payroll','create_expense','post_journal') then raise exception 'bank_option_invalid'; end if;
      -- El editor completo admite ajustes. La respuesta de un toque
      -- sólo permite una asociación que cubre el banco sin diferencias.
      if act->>'action'='associate_existing' and (act ? 'remainder'
         or exists(select from jsonb_array_elements(act->'allocations') part
              where (part->>'target_amount')::numeric is distinct from (part->>'bank_amount')::numeric
                or part ? 'settlement')
         or (select sum((part->>'bank_amount')::numeric) from jsonb_array_elements(act->'allocations') part)
                is distinct from r.amount) then raise exception 'bank_option_invalid'; end if;
      -- La pregunta se hizo con lo que había al mirar. Si ese monto apareció
      -- registrado después, crear otro lo duplicaría. Se mira de nuevo.
      if act->>'action' in ('create_expense','post_journal') and exists (
        select from public.bank_same_amount_internal(t,i.erp_account_id,array[r.amount]) m
         where m.direction=r.direction and m.recorded_at>(select max(l.looked_at) from public.bank_autopilot_looks l
           where l.tenant_id=t and l.account_id=i.erp_account_id and l.mode='on' and not l.result ? 'stale')
      ) then
        perform public.bank_request_look_internal(t,i.erp_account_id,'answer');
        return '{"stale":true,"question":null}'::jsonb;
      end if;
      if rule is not null then
        perform public.save_bank_reconciliation_rule_v1(rule->>'pattern',rule->>'direction',
          rule->>'action',(rule->>'account_id')::uuid,rule->>'description');
      end if;
      receipt_json:=public.apply_bank_reconciliation_actions_v3(i.id,i.revision,'answer:'||md5(p_operation_key),
        public.bank_actions_internal(t,i.id,jsonb_build_object(p_row_id::text,act)));
      delete from public.bank_questions where row_id=p_row_id;
    end if;
    perform public.bank_request_look_internal(t,i.erp_account_id,'answer');
  end if;
  insert into public.bank_answers values(t,p_operation_key,actor_id,receipt_json);
  return receipt_json;
end $$;

create function public.get_bank_autopilot_v1(p_import_ids uuid[]) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare t uuid:=public.bank_actor_internal(); m text:=public.bank_mode_internal(t);
begin
  if exists(select from unnest(p_import_ids) n where not exists (
    select from public.bank_statement_imports i where i.id=n and i.tenant_id=t)) then
    raise exception using errcode='42501',message='bank_statement_import_not_accessible';
  end if;
  return jsonb_build_object('mode',m,'rows',coalesce((
    with qs as materialized (select x from public.bank_questions_internal(t) x where m='on')
    select jsonb_agg(jsonb_build_object('row_id',r.id,'import_id',r.import_id,
        'automatic',coalesce(d.automatic and d.disposition='reconciled',false),
        'close_kind',d.close_kind,'rule_id',d.rule_id,'evidence',d.evidence,'look_id',d.look_id,
        'can_undo',coalesce(public.bank_reconciliation_can_undo_internal(d),false),
        'undone',public.bank_undone_internal(t,i.erp_account_id,r),
        'held_by_person',public.bank_held_internal(t,i.erp_account_id,r),
        'settled_elsewhere',(select is_settled from public.bank_statement_row_repeat_internal(t,r.id)),
        'question',q.x) order by r.import_id,r.ordinal)
      from public.bank_statement_rows r join public.bank_statement_imports i on i.id=r.import_id
      left join public.bank_reconciliation_row_decisions d on d.row_id=r.id
      left join qs q on q.x->>'row_id'=r.id::text
      where r.tenant_id=t and r.import_id=any(p_import_ids)),'[]'));
end $$;

create function public.get_bank_statement_check_v1(p_job_id uuid) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare t uuid:=public.bank_actor_internal();
begin
  return (select jsonb_build_object('state',state,'equal',checked_equal,'reason',error_code)
    from public.bank_autopilot_jobs where tenant_id=t and id=p_job_id and mode='check');
end $$;

-- El cierre del día llama sin actor. Ningún dato de cartola se mezcla
-- con sus tareas de taller ni con una sesión sin contabilidad.
create function public.agent_today_bank_internal(p_tenant_id uuid,p_actor uuid,p_now timestamptz)
returns table(item_key text,kind text,grp text,audience text,rank numeric,sort_at timestamptz,
              fresh_at timestamptz,data jsonb)
language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare t uuid:=p_tenant_id; today date;
begin
  if p_actor is null or auth.uid() is distinct from p_actor or public.user_tenant_id() is distinct from t
    or not public.can_manage_tenant_accounting(t) or public.bank_mode_internal(t)<>'on' then return; end if;
  today:=public.tenant_business_date(t,p_now);
  return query
    select 'bank_closed:'||i.id,'bank_closed','calm','owner',20::numeric,i.created_at,i.created_at,
      jsonb_build_object('title','Cartola leída','detail',concat_ws(' · ',n.moves||' movimientos',n.pending||' por aclarar'),
        'import_id',i.id,'from',i.source_metadata->>'period_from','to',i.source_metadata->>'period_to',
        'movements',n.moves,'pending',n.pending,'closed',jsonb_build_object('operation',n.operations,
          'cardDeposit',n.cards,'rule',n.rules,'person',n.people,'elsewhere',n.aliases))
    from public.bank_statement_imports i cross join lateral (
      select count(*) as moves,
        count(*) filter(where d.close_kind='operation') as operations,
        count(*) filter(where d.close_kind='cardDeposit') as cards,
        count(*) filter(where d.close_kind='rule') as rules,
        count(*) filter(where not d.automatic and d.disposition='reconciled') as people,
        count(*) filter(where coalesce(d.disposition,'pending')='pending' and not rep.is_settled) as pending,
        count(*) filter(where coalesce(d.disposition,'pending')='pending' and rep.is_settled) as aliases
      from public.bank_statement_rows r left join public.bank_reconciliation_row_decisions d on d.row_id=r.id
      cross join lateral public.bank_statement_row_repeat_internal(t,r.id) rep where r.import_id=i.id
    ) n where i.tenant_id=t and i.automatic and public.tenant_business_date(t,i.created_at) between today-1 and today
  union all
    select 'bank_question:'||r.id||':'||(q->>'version'),'bank_question','calm','owner',21::numeric,r.created_at,r.created_at,
      q||jsonb_build_object('amount',r.amount,'direction',r.direction,'booking_date',r.booking_date,'import_id',r.import_id)
      from public.bank_questions_internal(t) q join public.bank_statement_rows r
        on r.id=(q->>'row_id')::uuid and r.tenant_id=t
  union all
    select 'bank_unread:'||j.id,'bank_unread','calm','owner',22::numeric,j.created_at,j.created_at,
      jsonb_build_object('title','Cartola por revisar','message_id',j.message_id,'reason',j.error_code,
        'detail',case j.error_code when 'sender_unknown' then 'Remitente sin confirmar'
          when 'previous_missing' then 'Falta la cartola anterior' when 'account_ambiguous' then 'Cuenta sin identificar'
          when 'pdf_key_required' then 'PDF protegido' when 'pdf_attachment' then 'Adjunto por revisar'
          when 'reader_balance' then 'Saldos sin cuadrar' when 'reader_balance_mismatch' then 'Saldos sin cuadrar'
          else 'Lectura pendiente' end)
      from public.bank_autopilot_jobs j where j.tenant_id=t and j.mode='on' and j.state='failed'
        and j.message_id is not null and not exists(select from public.bank_statement_imports i
          where i.tenant_id=t and i.source_metadata->>'mail_message_id'=j.message_id::text)
  union all
    select 'bank_commission:'||(c->>'row_id')||':'||(c->>'version'),'bank_commission','calm','owner',23::numeric,
      (c->>'booking_date')::timestamptz,(c->>'booking_date')::timestamptz,
      c||'{"options":[{"option":0,"label":"Anotar comisión"}]}'::jsonb from public.bank_commissions_internal(t) c;
end $$;

revoke all on function public.bank_started_internal() from public,anon,authenticated,service_role;
revoke all on function public.bank_enabled_internal() from public,anon,authenticated,service_role;
revoke all on function public.bank_mode_internal(uuid) from public,anon,authenticated,service_role;
revoke all on function public.bank_lock_internal(uuid) from public,anon,authenticated,service_role;
revoke all on function public.bank_request_look_internal(uuid,uuid,text) from public,anon,authenticated,service_role;
revoke all on function public.bank_busy_internal(uuid,uuid) from public,anon,authenticated,service_role;
revoke all on function public.bank_setting_internal() from public,anon,authenticated,service_role;
revoke all on function public.bank_periods_internal(uuid,uuid) from public,anon,authenticated,service_role;
revoke all on function public.bank_undone_internal(uuid,uuid,public.bank_statement_rows) from public,anon,authenticated,service_role;
revoke all on function public.bank_drafted_internal(uuid,public.bank_statement_rows) from public,anon,authenticated,service_role;
revoke all on function public.bank_held_internal(uuid,uuid,public.bank_statement_rows) from public,anon,authenticated,service_role;
revoke all on function public.bank_clearing_internal(uuid,uuid) from public,anon,authenticated,service_role;
revoke all on function public.bank_facts_internal(uuid,uuid) from public,anon,authenticated,service_role;
revoke all on function public.bank_actor_internal() from public,anon,authenticated,service_role;
revoke all on function public.get_bank_autopilot_facts_v1(uuid) from public,anon,authenticated,service_role;
grant execute on function public.get_bank_autopilot_facts_v1(uuid) to authenticated;
revoke all on function public.bank_digest_internal(jsonb) from public,anon,authenticated,service_role;
revoke all on function public.bank_pattern_internal(text,text) from public,anon,authenticated,service_role;
revoke all on function public.bank_descriptor_internal(text) from public,anon,authenticated,service_role;
revoke all on function public.bank_assert_action_internal(uuid,uuid,jsonb) from public,anon,authenticated,service_role;
revoke all on function public.bank_finish_internal(public.bank_autopilot_jobs,text,interval) from public,anon,authenticated,service_role;
revoke all on function public.bank_lease_internal(uuid,uuid) from public,anon,authenticated,service_role;
revoke all on function public.fail_bank_autopilot_v1(uuid,uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.fail_bank_autopilot_v1(uuid,uuid,text) to service_role;
revoke all on function public.bank_prepare_internal(public.bank_autopilot_jobs) from public,anon,authenticated,service_role;
revoke all on function public.claim_bank_autopilot_v1(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.claim_bank_autopilot_v1(uuid,text) to service_role;
revoke all on function public.check_bank_statement_v1(uuid) from public,anon,authenticated,service_role;
grant execute on function public.check_bank_statement_v1(uuid) to authenticated;
revoke all on function public.bank_import_internal(public.bank_autopilot_jobs,jsonb) from public,anon,authenticated,service_role;
revoke all on function public.bank_statement_valid_internal(jsonb) from public,anon,authenticated,service_role;
revoke all on function public.read_bank_autopilot_v1(uuid,uuid,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.read_bank_autopilot_v1(uuid,uuid,jsonb) to service_role;
revoke all on function public.bank_actions_internal(uuid,uuid,jsonb) from public,anon,authenticated,service_role;
revoke all on function public.bank_execute_internal(public.bank_autopilot_jobs,uuid,jsonb,jsonb) from public,anon,authenticated,service_role;
revoke all on function public.apply_bank_autopilot_v1(uuid,uuid,text,jsonb,text) from public,anon,authenticated,service_role;
grant execute on function public.apply_bank_autopilot_v1(uuid,uuid,text,jsonb,text) to service_role;
revoke all on function public.bank_dispatch_internal(uuid) from public,anon,authenticated,service_role;
revoke all on function public.bank_mail_internal() from public,anon,authenticated,service_role;
revoke all on function public.bank_rule_changed_internal() from public,anon,authenticated,service_role;
revoke all on function public.bank_same_amount_internal(uuid,uuid,numeric[]) from public,anon,authenticated,service_role;
revoke all on function public.bank_watch_internal(uuid,uuid) from public,anon,authenticated,service_role;
revoke all on function public.bank_clock_internal() from public,anon,authenticated,service_role;
revoke all on function public.bank_public_question_internal(public.bank_questions) from public,anon,authenticated,service_role;
revoke all on function public.bank_questions_internal(uuid) from public,anon,authenticated,service_role;
revoke all on function public.answer_bank_question_v1(uuid,integer,text,text) from public,anon,authenticated,service_role;
grant execute on function public.answer_bank_question_v1(uuid,integer,text,text) to authenticated;
revoke all on function public.get_bank_autopilot_v1(uuid[]) from public,anon,authenticated,service_role;
grant execute on function public.get_bank_autopilot_v1(uuid[]) to authenticated;
revoke all on function public.get_bank_statement_check_v1(uuid) from public,anon,authenticated,service_role;
grant execute on function public.get_bank_statement_check_v1(uuid) to authenticated;
revoke all on function public.agent_today_bank_internal(uuid,uuid,timestamptz) from public,anon,authenticated,service_role;
do $schedule$
begin
  if to_regprocedure('cron.schedule(text,text,text)') is not null then
    perform cron.schedule('vinabike_bank_autopilot','*/5 * * * *','select public.bank_clock_internal()');
  end if;
end $schedule$;

commit;
