-- El widget del teléfono se pone al día solo (dueño, 2026-12-23: «siempre tengo
-- que manualmente estar entrando a la aplicación… de esa forma no me sirve de
-- nada»).
--
-- Causa: las cifras las armaba la app y se las pasaba al widget. Con la app
-- cerrada nadie las armaba, y una venta hecha en el taller no le llegaba.
--
-- Ahora el widget las pide directo a la base, con una llave propia del teléfono
-- que sólo sirve para leer esto, y la base le avisa apenas entra o sale plata.
-- El aviso no lleva cifras: dice «mira de nuevo».

begin;

set local lock_timeout = '5s';

create table public.finance_widget_devices (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  -- La instalación de la app, la misma de `user_fcm_tokens.device_key`.
  device_key uuid not null,
  -- La llave no se guarda: sólo su huella.
  key_hash text not null unique check (key_hash ~ '^[0-9a-f]{64}$'),
  created_at timestamptz not null default now(),
  -- Cuándo miró por última vez. Sin un widget puesto nadie mira, y no se le avisa.
  seen_at timestamptz,
  ended_at timestamptz
);
create unique index finance_widget_devices_one_live on public.finance_widget_devices (device_key) where ended_at is null;
create index finance_widget_devices_tenant on public.finance_widget_devices (tenant_id) where ended_at is null;
create index finance_widget_devices_user on public.finance_widget_devices (user_id);
alter table public.finance_widget_devices enable row level security;
revoke all on table public.finance_widget_devices from public, anon, authenticated, service_role;
grant select on table public.finance_widget_devices to service_role;
comment on table public.finance_widget_devices is 'Teléfonos cuyo widget «Ingresos y gastos» lee sus cifras solo. La llave vive en el teléfono; acá, su huella.';

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := 'excluded(why, names) as (values';
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || $more$
    ('La llave de un widget es de un teléfono y se rehace al abrir la app.',
       array['finance_widget_devices']),$more$);
end
$policy$;

-- Pesos completos («$2.647.700») o cortos («$2,6 M», «$850 mil»), como los
-- escribía la app.
create or replace function public.finance_widget_clp_internal_v1(p_value numeric, p_short boolean)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'pg_temp'
as $function$
  select case when p_value < 0 then '−' else '' end || case
    when p_short and abs(p_value) >= 999500 then
      '$' || replace(regexp_replace(
        case when abs(p_value) >= 100000000 then round(abs(p_value) / 1000000)::text
             else round(abs(p_value) / 1000000, 1)::text end, '\.0$', ''), '.', ',') || ' M'
    when p_short and abs(p_value) >= 1000 then '$' || round(abs(p_value) / 1000)::text || ' mil'
    else '$' || replace(to_char(round(abs(p_value)), 'FM999,999,999,999,990'), ',', '.')
  end
$function$;

-- Una opción del pie: lo que entró, salió y quedó en ese período.
create or replace function public.finance_widget_period_internal_v1(p_key text, p_tab text, p_income numeric, p_expense numeric)
returns jsonb
language sql
immutable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select jsonb_build_object(
    'key', p_key, 'tab', p_tab,
    'in', public.finance_widget_clp_internal_v1(p_income, false),
    'in_short', public.finance_widget_clp_internal_v1(p_income, true),
    'out', public.finance_widget_clp_internal_v1(p_expense, false),
    'out_short', public.finance_widget_clp_internal_v1(p_expense, true),
    -- Sin signo cuando no quedó nada: «$0», no «+$0».
    'net', case when p_income > p_expense then '+' else '' end
      || public.finance_widget_clp_internal_v1(abs(p_income - p_expense), false),
    'net_short', case when p_income > p_expense then '+' else '' end
      || public.finance_widget_clp_internal_v1(abs(p_income - p_expense), true),
    'net_word', case when p_income >= p_expense then 'Quedó' else 'Faltó' end,
    'said', p_tab || ': entró ' || public.finance_widget_clp_internal_v1(p_income, false)
      || ', salió ' || public.finance_widget_clp_internal_v1(p_expense, false)
      || case when p_income >= p_expense then ' y quedó ' else ' y faltó ' end
      || public.finance_widget_clp_internal_v1(abs(p_income - p_expense), false) || '.')
$function$;

revoke all on function public.finance_widget_clp_internal_v1(numeric, boolean) from public, anon, authenticated;
revoke all on function public.finance_widget_period_internal_v1(text, text, numeric, numeric) from public, anon, authenticated;

-- Lo que muestra el widget, armado entero. Son las mismas dos lecturas del
-- Inicio (12 meses y los días de la semana, en efectivo) y con el mismo permiso:
-- quien no ve la contabilidad recibe 42501.
create or replace function public.finance_widget_snapshot_internal_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_zone text;
  v_today date;
  v_monday date;
  v_names text[] := array['enero','febrero','marzo','abril','mayo','junio','julio','agosto','septiembre','octubre','noviembre','diciembre'];
  v_months jsonb;
  v_count integer;
  v_income numeric;
  v_expense numeric;
  v_all_in numeric;
  v_all_out numeric;
  v_month integer;
  v_week_in numeric;
  v_week_out numeric;
  v_day_in numeric;
  v_day_out numeric;
  v_label text;
begin
  select coalesce(nullif(btrim(t.timezone), ''), 'America/Santiago') into v_zone
    from public.tenants t where t.id = public.erp_member_tenant_id();
  v_zone := coalesce(v_zone, 'America/Santiago');
  v_today := (now() at time zone v_zone)::date;
  v_monday := v_today - (extract(isodow from v_today)::integer - 1);

  select jsonb_agg(jsonb_build_object(
           's', upper(left(v_names[extract(month from m.period_start)::integer], 1)),
           'i', round(m.income), 'e', round(m.expense)) order by m.period_start),
         count(*), sum(m.income), sum(m.expense),
         (array_agg(m.income order by m.period_start desc))[1],
         (array_agg(m.expense order by m.period_start desc))[1],
         extract(month from max(m.period_start))::integer
    into v_months, v_count, v_all_in, v_all_out, v_income, v_expense, v_month
    from public.get_income_expense_timeseries(12, true) m;

  select coalesce(sum(d.income), 0), coalesce(sum(d.expense), 0),
         coalesce(sum(d.income) filter (where d.period_start = v_today), 0),
         coalesce(sum(d.expense) filter (where d.period_start = v_today), 0)
    into v_week_in, v_week_out, v_day_in, v_day_out
    from public.get_income_expense_daily_timeseries(v_monday::timestamptz, v_today::timestamptz, true) d;

  v_label := 'Entró en ' || v_names[v_month];
  return jsonb_build_object(
    'v', 3,
    'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    -- El día es el del taller: «Hoy» cambia a su medianoche, esté donde esté
    -- el teléfono.
    'zone', v_zone,
    'day', to_char(v_today, 'YYYY-MM-DD'),
    'week', to_char(v_monday, 'YYYY-MM-DD'),
    'label', v_label,
    'hero', public.finance_widget_clp_internal_v1(v_income, false),
    'sub', 'Salió ' || public.finance_widget_clp_internal_v1(v_expense, false),
    'described', v_label || ' ' || public.finance_widget_clp_internal_v1(v_income, false)
      || ' y salió ' || public.finance_widget_clp_internal_v1(v_expense, false) || '.',
    'period', 'year',
    'periods', jsonb_build_array(
      public.finance_widget_period_internal_v1('today', 'Hoy', v_day_in, v_day_out),
      public.finance_widget_period_internal_v1('week', 'Semana', v_week_in, v_week_out),
      public.finance_widget_period_internal_v1('year', v_count || case when v_count = 1 then ' mes' else ' meses' end, v_all_in, v_all_out)),
    'words', jsonb_build_object(
      'in', 'Entró', 'out', 'Salió', 'yesterday', 'ayer', 'unknown', '—',
      'stale', 'sin conexión', 'chosen', 'elegido',
      'month_short', jsonb_build_array('ene','feb','mar','abr','may','jun','jul','ago','sep','oct','nov','dic')),
    'months', coalesce(v_months, '[]'::jsonb));
end
$function$;
revoke all on function public.finance_widget_snapshot_internal_v1() from public, anon, authenticated;

-- La app, con la sesión de la persona, deja el teléfono leyendo solo. Devuelve
-- la llave una sola vez.
create or replace function public.finance_widget_link_v1(p_device_key uuid)
returns text
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_tenant uuid := public.erp_member_tenant_id();
  v_key text := encode(extensions.gen_random_bytes(32), 'hex');
begin
  if v_tenant is null or p_device_key is null or not public.can_manage_tenant_payroll(v_tenant) then
    raise exception 'Accounting access denied' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('finance_widget:' || p_device_key::text, 0));
  -- Un teléfono, una llave: la anterior deja de servir, también la de otra persona.
  update public.finance_widget_devices set ended_at = now() where device_key = p_device_key and ended_at is null;
  insert into public.finance_widget_devices (tenant_id, user_id, device_key, key_hash)
  values (v_tenant, auth.uid(), p_device_key, encode(sha256(convert_to(v_key, 'UTF8')), 'hex'));
  return v_key;
end
$function$;
revoke all on function public.finance_widget_link_v1(uuid) from public, anon;
grant execute on function public.finance_widget_link_v1(uuid) to authenticated;

-- Lo que lee el widget. La llave no da más permiso que el de su dueño: lee como
-- esa persona, y si dejó de tener acceso contesta nulo y el widget se vacía.
create or replace function public.finance_widget_read_v1(p_key text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_device record;
begin
  if coalesce(p_key, '') !~ '^[0-9a-f]{64}$' then
    return null;
  end if;
  select d.id, d.tenant_id, d.user_id, d.seen_at into v_device
    from public.finance_widget_devices d
   where d.key_hash = encode(sha256(convert_to(p_key, 'UTF8')), 'hex') and d.ended_at is null;
  if not found then
    return null;
  end if;
  perform set_config('request.jwt.claim.sub', v_device.user_id::text, true);
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', v_device.user_id, 'role', 'authenticated')::text, true);
  if public.erp_member_tenant_id() is distinct from v_device.tenant_id
     or not public.can_manage_tenant_payroll(v_device.tenant_id) then
    update public.finance_widget_devices set ended_at = now() where id = v_device.id;
    return null;
  end if;
  if v_device.seen_at is null or v_device.seen_at < now() - interval '1 hour' then
    update public.finance_widget_devices set seen_at = now() where id = v_device.id;
  end if;
  return public.finance_widget_snapshot_internal_v1();
end
$function$;
revoke all on function public.finance_widget_read_v1(text) from public;
grant execute on function public.finance_widget_read_v1(text) to anon, authenticated;

-- Al cerrar la sesión en ese teléfono.
create or replace function public.finance_widget_unlink_v1(p_key text)
returns void
language sql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  update public.finance_widget_devices set ended_at = now()
   where key_hash = encode(sha256(convert_to(coalesce(p_key, ''), 'UTF8')), 'hex') and ended_at is null
$function$;
revoke all on function public.finance_widget_unlink_v1(text) from public;
grant execute on function public.finance_widget_unlink_v1(text) to anon, authenticated;

-- Entró o salió plata: un aviso por transacción, y sólo si hay un widget
-- mirando. Sale después de que la venta quedó guardada y nunca la frena.
create or replace function public.finance_widget_money_moved_internal_v1()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_tenant uuid;
  v_secret text;
begin
  if tg_op = 'DELETE' then v_tenant := old.tenant_id; else v_tenant := new.tenant_id; end if;
  if v_tenant is null or current_setting('vinabike.finance_widget_told', true) = v_tenant::text then
    return null;
  end if;
  perform set_config('vinabike.finance_widget_told', v_tenant::text, true);
  if not exists (select 1 from public.finance_widget_devices d
                  where d.tenant_id = v_tenant and d.ended_at is null and d.seen_at > now() - interval '3 days') then
    return null;
  end if;
  begin
    select secret.decrypted_secret into v_secret
      from vault.decrypted_secrets secret
     where secret.name = 'push_notification_webhook_secret' and nullif(secret.decrypted_secret, '') is not null
     order by secret.created_at desc limit 1;
    if nullif(v_secret, '') is not null then
      perform net.http_post(
        url := 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/push-notification',
        headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-webhook-secret', v_secret),
        body := jsonb_build_object('type', 'FINANCE_WIDGET', 'table', 'finance_widget_devices', 'schema', 'public',
                  'record', jsonb_build_object('tenant_id', v_tenant)),
        timeout_milliseconds := 5000);
    end if;
  exception when others then
    raise warning 'The finance widget could not be told';
  end;
  return null;
end
$function$;
revoke all on function public.finance_widget_money_moved_internal_v1() from public, anon, authenticated;

-- Las tablas de donde salen esas cifras (`get_income_expense_timeseries_internal`).
create trigger finance_widget_money_moved after insert or update or delete on public.sales_payments
  for each row execute function public.finance_widget_money_moved_internal_v1();
create trigger finance_widget_money_moved after insert or update or delete on public.purchase_payments
  for each row execute function public.finance_widget_money_moved_internal_v1();
create trigger finance_widget_money_moved after insert or update or delete on public.expense_payments
  for each row execute function public.finance_widget_money_moved_internal_v1();
create trigger finance_widget_money_moved after insert or update or delete on public.expenses
  for each row execute function public.finance_widget_money_moved_internal_v1();
create trigger finance_widget_money_moved after insert or update or delete on public.employee_advances
  for each row execute function public.finance_widget_money_moved_internal_v1();

commit;
