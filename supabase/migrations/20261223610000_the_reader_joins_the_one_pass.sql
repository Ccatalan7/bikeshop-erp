-- La lectura de fichas entra a la pasada única de cada minuto (2026-12-23).
--
-- 20261223530000 le había puesto su propio reloj, y una tarea de cada minuto abre una conexión nueva para
-- preguntar si hay trabajo (AGENT_DATABASE_CONTRACT.md, «Las tareas de cada minuto»). Ahora la despierta la fila
-- que se anota, y dice cuándo le toca mirar otra vez. Lo que llega al tope del día espera una hora en vez de
-- quedar primero en la fila.

begin;

set local lock_timeout = '3s';
set local statement_timeout = '1min';

create or replace function public.product_sheets_next_due_internal(p_now timestamptz)
returns timestamptz
language sql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select least(
    (select min(r.next_at) from public.product_sheet_reads r
      where r.state = 'queued' and r.tenant_id in (select s.tenant_id from public.company_settings s where s.key = 'product_sheet_reader' and s.value = 'on')),
    (select min(r.lease_until) from public.product_sheet_reads r where r.state = 'reading'))
   where public.bike_portrait_host_internal() is not null
$function$;
revoke all on function public.product_sheets_next_due_internal(timestamptz) from public, anon, authenticated, service_role;

create or replace function public.dispatch_product_sheet_reads(p_read_id uuid default null)
returns integer
language plpgsql security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  host text := public.bike_portrait_host_internal();
  due record;
  ticket text;
  sent integer := 0;
begin
  if host is null then return 0; end if;
  -- Una que se colgó vuelve a la fila; a la tercera se deja.
  update public.product_sheet_reads r
     set state = case when r.attempts >= 3 then 'failed' else 'queued' end, error = 'timeout',
         token_hash = null, lease_until = null, next_at = clock_timestamp() + interval '10 minutes'
   where r.state = 'reading' and r.lease_until < clock_timestamp();

  for due in
    select r.id, r.tenant_id, r.asked_by from public.product_sheet_reads r
     where r.state = 'queued' and r.next_at <= clock_timestamp() and (p_read_id is null or r.id = p_read_id)
       and public.product_sheet_reader_mode_internal(r.tenant_id) = 'on'
     order by (r.asked_by = 'person') desc, (r.asked_by = 'batch'), r.created_at
     limit 12
     for update skip locked
  loop
    -- Tope del día para lo que entra solo: una carga masiva no se come el saldo.
    if due.asked_by in ('new', 'change') and (select count(*) from public.product_sheet_reads r
         where r.tenant_id = due.tenant_id and r.asked_by in ('new', 'change')
           and r.read_at > clock_timestamp() - interval '1 day') >= 150 then
      update public.product_sheet_reads r set next_at = clock_timestamp() + interval '1 hour' where r.id = due.id;
      continue;
    end if;
    ticket := encode(extensions.gen_random_bytes(32), 'hex');
    update public.product_sheet_reads r
       set state = 'reading', attempts = r.attempts + 1, error = null,
           lease_until = clock_timestamp() + interval '4 minutes',
           token_hash = encode(extensions.digest(ticket, 'sha256'), 'hex')
     where r.id = due.id;
    perform net.http_post(
      url := host || '/functions/v1/product-sheet-read',
      headers := '{"Content-Type":"application/json"}'::jsonb,
      body := jsonb_build_object('read_id', due.id, 'token', ticket),
      timeout_milliseconds := 10000);
    sent := sent + 1;
  end loop;
  return sent;
end
$function$;
revoke all on function public.dispatch_product_sheet_reads(uuid) from public, anon, authenticated;

do $patch$
declare
  source text;
  function_name text;
  before_text text;
  after_text text;
begin
  for function_name, before_text, after_text in values
    ('public.work_workers_internal()', '    ''storefront_publication'',', '    ''product_sheets'',
    ''storefront_publication'','),
    ('public.work_next_due_internal(text,timestamptz)', '    when ''storefront_publication'' then', '    when ''product_sheets'' then
      return public.product_sheets_next_due_internal(p_now);
    when ''storefront_publication'' then'),
    ('public.work_run_internal(text)', '    when ''storefront_publication'' then', '    when ''product_sheets'' then
      return jsonb_build_object(''dispatched'', public.dispatch_product_sheet_reads());
    when ''storefront_publication'' then')
  loop
    source := pg_get_functiondef(function_name::regprocedure);
    if position('product_sheets' in source) > 0 then continue; end if;
    if cardinality(string_to_array(source, before_text)) <> 2 then
      raise exception 'Revisar %', function_name;
    end if;
    execute replace(source, before_text, after_text);
  end loop;
end
$patch$;

-- Pasar a su ficha también es de la lectura: quien la tenía abierta guarda igual (20261223540000).
do $moved$
declare
  source text := pg_get_functiondef('public.product_sheet_read_finish_v1(uuid,text,jsonb,text)'::regprocedure);
  before_text constant text := '    return jsonb_build_object(''written'', v_written, ''doubts'', 0, ''moved'', true);';
begin
  if position('v_moved_from' in source) = 0 then
    if cardinality(string_to_array(source, before_text)) <> 2 then raise exception 'Revisar product_sheet_read_finish_v1'; end if;
    execute replace(source, before_text, '    -- v_moved_from: desde las versiones de antes sólo hubo lectura.
    update public.product_sheet_reads s
       set before_it = case when v_written > 0 then s.before_it || jsonb_build_array(s.after_it)
                            when s.after_it = v_from then s.before_it || jsonb_build_array(v_from) else jsonb_build_array(v_from) end,
           after_it = (select public.product_version_internal(p.spec_revision, p.updated_at) from public.products p where p.id = r.product_id)
     where s.id = r.id;
' || before_text);
  end if;
end
$moved$;

create or replace trigger work_wake_product_sheets after insert or update of state, next_at on public.product_sheet_reads
  for each row when (new.state = 'queued') execute function public.work_wake_from_row('product_sheets');

do $clock$
begin
  if to_regclass('cron.job') is not null and exists (select from cron.job where jobname = 'vinabike_product_sheet_reads') then
    perform cron.unschedule('vinabike_product_sheet_reads');
  end if;
end
$clock$;
insert into public.work_wakeups (worker, source) values ('product_sheets', 'install');

commit;
