-- El presupuesto en sombra: el instrumento (2026-12-18).
--
-- El presupuesto de un trabajo lo arma una persona, y mientras no está, la bici espera.
-- Antes de que el ERP lo proponga hay que saber qué podía saber y cuándo. Lo medido el
-- 18-dic con 32 presupuestos enviados: lo que piden la hoja y el cliente cubre el 39 % de
-- lo que se presupuestó. De lo que faltó, 59 de 69 no estaba anotado en ningún lado: la
-- transmisión sucia, la cadena gastada, la rueda desviada. El cuello de botella es la
-- revisión que no se anota, no el catálogo ni la costumbre (ningún servicio pasa del 57 %
-- por tipo de pedido).
--
-- Esto guarda, sin pantalla, lo que el ERP habría propuesto en tres momentos de cada bici
-- recibida desde hoy, con sus entradas congeladas:
--   - `reception`: al recibirla, con lo pedido (también sin pedido);
--   - `before_lines`: con su primera línea, con la hoja de ANTES de esa transacción (el
--     guardado escribe las bicis antes que las líneas), y si el diagnóstico fue
--     independiente, simultáneo a las líneas o no hubo;
--   - `first_send`: al enviarse el primer presupuesto, con la hoja de ese momento. Las
--     líneas reales quedan congeladas aparte, con lado, cantidad, precio y configuración.
-- La comparación se calcula al leer (`quote_shadow_week_internal`) con las mismas reglas de
-- vacíos que usa «Hoy». Da lo propuesto que las líneas resuelven, lo que sobró y lo
-- presupuestado que nadie anticipó, en líneas y en pesos, con frenos y neumáticos aparte.
-- Las tres fotos se comparan con el mismo primer presupuesto.
--   - La propuesta es la de las reglas que ya existen. Revisar no es cobrar: lo pedido como
--     revisión o diagnóstico completo queda como decisión, no como línea. De un servicio
--     del que sólo se sabe la parte, la acción queda indeterminada.
--   - Nunca impide guardar ni enviar: un error se cuenta en `job_quote_capture_failures`.
--   - Interruptor sin publicar la app: `company_settings` «quote_shadow» = «off».
--   - La recuperación de un trabajo no lo dispara (cláusula de R-31).
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261218200000_the_quote_in_shadow.sql

begin;

set local lock_timeout = '5s';

-- El interruptor.
create or replace function public.quote_shadow_on_internal(p_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select not exists (
    select 1 from public.company_settings setting
     where setting.tenant_id = p_tenant_id and setting.key = 'quote_shadow' and lower(btrim(setting.value)) = 'off')
$$;

-- La hoja de cada bici mientras no tiene líneas: una foto por transacción.
create table if not exists public.job_diagnosis_snapshots (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  job_id uuid not null references public.mechanic_jobs(id) on delete cascade,
  job_bike_id uuid not null references public.mechanic_job_bikes(id) on delete cascade,
  xact_id xid8 not null default pg_current_xact_id(),
  taken_at timestamptz not null default clock_timestamp(),
  request text,
  sheet jsonb not null default '{}'::jsonb,
  constraint job_diagnosis_snapshots_once_per_transaction unique (job_bike_id, xact_id)
);
create index if not exists job_diagnosis_snapshots_job on public.job_diagnosis_snapshots (job_id);

-- Lo que el ERP habría propuesto, una vez por bici y momento.
create table if not exists public.job_quote_proposals (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  job_id uuid not null references public.mechanic_jobs(id) on delete cascade,
  job_bike_id uuid not null references public.mechanic_job_bikes(id) on delete cascade,
  moment text not null check (moment in ('reception', 'before_lines', 'first_send')),
  taken_at timestamptz not null default clock_timestamp(),
  diagnosis text check (diagnosis in ('independent', 'simultaneous', 'none')),
  request text,
  sheet jsonb not null default '{}'::jsonb,
  proposal jsonb not null,
  constraint job_quote_proposals_one_per_moment unique (job_bike_id, moment),
  constraint job_quote_proposals_diagnosis_before_lines check ((moment = 'before_lines') = (diagnosis is not null))
);
create index if not exists job_quote_proposals_job on public.job_quote_proposals (job_id);

-- Las líneas reales del primer presupuesto enviado, tal como estaban.
create table if not exists public.job_quote_first_sends (
  job_id uuid primary key references public.mechanic_jobs(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  quote_version_id uuid not null,
  sent_at timestamptz not null,
  total numeric not null,
  discount jsonb,
  lines jsonb not null
);
create index if not exists job_quote_first_sends_sent on public.job_quote_first_sends (tenant_id, sent_at);

-- Lo que no se pudo guardar: se cuenta, no se pierde en un aviso.
create table if not exists public.job_quote_capture_failures (
  id bigint generated always as identity primary key,
  tenant_id uuid,
  moment text not null,
  job_id uuid,
  job_bike_id uuid,
  sqlstate text,
  message text,
  failed_at timestamptz not null default clock_timestamp()
);
create index if not exists job_quote_capture_failures_at on public.job_quote_capture_failures (tenant_id, failed_at);

alter table public.job_diagnosis_snapshots enable row level security;
alter table public.job_quote_proposals enable row level security;
alter table public.job_quote_first_sends enable row level security;
alter table public.job_quote_capture_failures enable row level security;
revoke all on table public.job_diagnosis_snapshots from public, anon, authenticated;
revoke all on table public.job_quote_proposals from public, anon, authenticated;
revoke all on table public.job_quote_first_sends from public, anon, authenticated;
revoke all on table public.job_quote_capture_failures from public, anon, authenticated;

comment on table public.job_diagnosis_snapshots is
  'La hoja y el pedido de cada bici mientras no tiene líneas, una foto por transacción (20261218200000).';
comment on table public.job_quote_proposals is
  'Lo que el ERP habría propuesto al recibir, antes de la primera línea y al primer envío, con sus entradas (20261218200000).';
comment on table public.job_quote_first_sends is
  'Las líneas del primer presupuesto enviado de cada trabajo, congeladas (20261218200000).';
comment on table public.job_quote_capture_failures is
  'Fotos del presupuesto en sombra que fallaron; nunca impidieron guardar ni enviar (20261218200000).';

create or replace function public.job_quote_shadow_fail_internal(
  p_tenant_id uuid, p_moment text, p_job_id uuid, p_job_bike_id uuid, p_sqlstate text, p_message text
)
returns void
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
begin
  insert into public.job_quote_capture_failures (tenant_id, moment, job_id, job_bike_id, sqlstate, message)
  values (p_tenant_id, p_moment, p_job_id, p_job_bike_id, p_sqlstate, left(p_message, 500));
exception when others then
  raise warning 'quote shadow % failed and could not be counted: %', p_moment, sqlerrm;
end;
$$;

-- Si la hoja dice algo de alguna pieza, aunque sea que está buena.
create or replace function public.job_quote_sheet_seen_internal(p_sheet jsonb)
returns boolean
language sql
immutable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select coalesce(bool_or(piece.seen), false) from public.job_sheet_asks_internal(coalesce(p_sheet, '{}'::jsonb), false) piece
$$;

-- Lo que el ERP propondría con lo pedido y la hoja: las reglas de vacíos con las líneas
-- vacías. Lo observado va entero, también lo que está bien.
create or replace function public.job_quote_proposal_internal(
  p_tenant_id uuid, p_bike_id uuid, p_request text, p_sheet jsonb
)
returns jsonb
language sql
stable
set search_path to 'public', 'pg_temp'
as $$
  with base as (
    select coalesce(p_sheet, '{}'::jsonb) as sheet, coalesce(p_request, '') as request,
           public.job_bike_has_rim_brakes_internal(p_tenant_id, p_bike_id, '[]'::jsonb, coalesce(p_sheet, '{}'::jsonb)) as rim
  ), asks as (
    select ask.* from base cross join lateral public.job_request_asks_internal(base.request) ask
  ), gaps as (
    select 'sheet' as source, gap.* from base cross join lateral public.job_sheet_gaps_internal(base.sheet, base.rim, '[]'::jsonb) gap
    union all
    select 'asked', gap.* from base cross join lateral public.job_request_gaps_internal(base.request, base.sheet, base.rim, '[]'::jsonb) gap
  ), observed as (
    select piece.* from base cross join lateral public.job_sheet_asks_internal(base.sheet, base.rim) piece
  )
  select jsonb_build_object(
    'rules', '20261218200000',
    'rim', (select base.rim from base),
    'asks', coalesce((select jsonb_agg(jsonb_build_object('key', ask.key, 'part', ask.part, 'side', ask.side, 'kind', ask.kind)
                        order by ask.ord) from asks ask), '[]'::jsonb),
    'items', coalesce((select jsonb_agg(jsonb_build_object(
                         'source', gap.source, 'key', gap.key, 'part', gap.part, 'side', coalesce(gap.side, 'none'),
                         'service', gap.service, 'quantity', gap.quantity, 'reason', gap.reason,
                         'decision', coalesce(asked.kind in ('review', 'full'), false),
                         'action', case
                           when asked.kind in ('review', 'full') then 'review'
                           when not gap.service then 'change'
                           when asked.kind = 'service' then 'service'
                           when gap.key like 'dirt:%' then 'clean'
                           when gap.key like 'wheel:%' then 'true'
                           else 'undetermined' end)
                         order by gap.source desc, gap.ord)
                       from gaps gap
                       left join lateral (
                         select ask.kind from asks ask where gap.source = 'asked' and ask.key = gap.key limit 1
                       ) asked on true), '[]'::jsonb),
    'observed', coalesce((select jsonb_agg(jsonb_build_object('key', piece.key, 'part', piece.part, 'side', piece.side,
                            'seen', piece.seen, 'reason', piece.reason) order by piece.ord)
                          from observed piece), '[]'::jsonb))
$$;

create or replace function public.job_quote_shadow_take_internal(
  p_tenant_id uuid, p_job_id uuid, p_job_bike_id uuid, p_bike_id uuid,
  p_moment text, p_diagnosis text, p_request text, p_sheet jsonb
)
returns void
language sql
set search_path to 'public', 'pg_temp'
as $$
  insert into public.job_quote_proposals (tenant_id, job_id, job_bike_id, moment, diagnosis, request, sheet, proposal)
  values (p_tenant_id, p_job_id, p_job_bike_id, p_moment, p_diagnosis, p_request, coalesce(p_sheet, '{}'::jsonb),
          public.job_quote_proposal_internal(p_tenant_id, p_bike_id, p_request, p_sheet))
  on conflict (job_bike_id, moment) do nothing
$$;

-- Al recibir la bici, y cada vez que cambian su hoja o su pedido antes de la primera línea.
create or replace function public.job_quote_shadow_bike()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_request text;
begin
  if tg_op = 'UPDATE'
     and old.diagnosis_sheet_data is not distinct from new.diagnosis_sheet_data
     and old.work_requested is not distinct from new.work_requested then
    return null;
  end if;
  if exists (select 1 from public.mechanic_job_items item
              where item.tenant_id = new.tenant_id and item.job_id = new.job_id
                and (item.job_bike_id = new.id or item.job_bike_id is null))
     or (tg_op = 'UPDATE' and not exists (
           select 1 from public.job_quote_proposals proposal
            where proposal.job_bike_id = new.id and proposal.moment = 'reception'))
     or not public.quote_shadow_on_internal(new.tenant_id) then
    return null;
  end if;
  begin
    select coalesce(nullif(btrim(new.work_requested), ''), job.client_request) into v_request
      from public.mechanic_jobs job where job.id = new.job_id and job.tenant_id = new.tenant_id;
    insert into public.job_diagnosis_snapshots (tenant_id, job_id, job_bike_id, request, sheet)
    values (new.tenant_id, new.job_id, new.id, v_request, coalesce(new.diagnosis_sheet_data, '{}'::jsonb))
    on conflict (job_bike_id, xact_id) do update
      set request = excluded.request, sheet = excluded.sheet, taken_at = excluded.taken_at;
    if tg_op = 'INSERT' then
      perform public.job_quote_shadow_take_internal(new.tenant_id, new.job_id, new.id, new.bike_id,
        'reception', null, v_request, new.diagnosis_sheet_data);
    end if;
  exception when others then
    perform public.job_quote_shadow_fail_internal(new.tenant_id,
      case when tg_op = 'INSERT' then 'reception' else 'sheet' end, new.job_id, new.id, sqlstate, sqlerrm);
  end;
  return null;
end;
$$;

-- Con la primera línea de la bici: la hoja de antes de esta transacción.
create or replace function public.job_quote_shadow_line()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_bike public.mechanic_job_bikes%rowtype;
  v_earlier public.job_diagnosis_snapshots%rowtype;
  v_now public.job_diagnosis_snapshots%rowtype;
  v_sheet jsonb;
  v_request text;
  v_state text;
begin
  -- Una línea sin bici es de la única bici del trabajo.
  select * into v_bike
    from public.mechanic_job_bikes job_bike
   where job_bike.tenant_id = new.tenant_id and job_bike.job_id = new.job_id
     and (job_bike.id = new.job_bike_id
          or new.job_bike_id is null
             and (select count(*) from public.mechanic_job_bikes other
                   where other.tenant_id = new.tenant_id and other.job_id = new.job_id) = 1);
  -- Sólo las bicis recibidas desde que esto existe, y una vez.
  if v_bike.id is null
     or not exists (select 1 from public.job_quote_proposals proposal
                     where proposal.job_bike_id = v_bike.id and proposal.moment = 'reception')
     or exists (select 1 from public.job_quote_proposals proposal
                 where proposal.job_bike_id = v_bike.id and proposal.moment = 'before_lines')
     or not public.quote_shadow_on_internal(new.tenant_id) then
    return null;
  end if;
  begin
    select * into v_earlier
      from public.job_diagnosis_snapshots snapshot
     where snapshot.job_bike_id = v_bike.id and snapshot.xact_id <> pg_current_xact_id()
     order by snapshot.xact_id desc, snapshot.taken_at desc
     limit 1;
    select * into v_now
      from public.job_diagnosis_snapshots snapshot
     where snapshot.job_bike_id = v_bike.id and snapshot.xact_id = pg_current_xact_id();
    -- Sin foto de esta transacción, la hoja de la bici no cambió aquí.
    v_sheet := case
      when v_earlier.id is not null then v_earlier.sheet
      when v_now.id is null then coalesce(v_bike.diagnosis_sheet_data, '{}'::jsonb)
      else '{}'::jsonb end;
    v_request := case
      when v_earlier.id is not null then v_earlier.request
      when v_now.id is not null then v_now.request
      else (select coalesce(nullif(btrim(v_bike.work_requested), ''), job.client_request)
              from public.mechanic_jobs job where job.id = v_bike.job_id and job.tenant_id = v_bike.tenant_id) end;
    v_state := case
      when public.job_quote_sheet_seen_internal(v_sheet) then 'independent'
      when v_now.id is not null and public.job_quote_sheet_seen_internal(v_now.sheet) then 'simultaneous'
      else 'none' end;
    perform public.job_quote_shadow_take_internal(new.tenant_id, new.job_id, v_bike.id, v_bike.bike_id,
      'before_lines', v_state, v_request, v_sheet);
  exception when others then
    perform public.job_quote_shadow_fail_internal(new.tenant_id, 'before_lines', new.job_id, v_bike.id, sqlstate, sqlerrm);
  end;
  return null;
end;
$$;

-- Con el primer presupuesto enviado: las líneas reales y la última foto.
create or replace function public.job_quote_shadow_send()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_bike record;
begin
  if new.version <> 1 or new.source is distinct from 'envio' or new.first_sent_at is null
     or not exists (select 1 from public.job_quote_proposals proposal
                     where proposal.job_id = new.job_id and proposal.moment = 'reception')
     or not public.quote_shadow_on_internal(new.tenant_id) then
    return null;
  end if;
  begin
    insert into public.job_quote_first_sends (job_id, tenant_id, quote_version_id, sent_at, total, discount, lines)
    select new.job_id, new.tenant_id, new.id, new.first_sent_at, new.total, new.document -> 'discount',
           coalesce((select jsonb_agg(jsonb_build_object(
                       'id', item.id, 'job_bike_id', item.job_bike_id,
                       'product_id', coalesce(item.service_product_id, item.product_id),
                       'item_type', item.item_type, 'system_key', item.system_key, 'side', item.location_key,
                       'name', item.product_name, 'quantity', item.quantity, 'unit_price', item.unit_price,
                       'total', item.total_price, 'intervention_type', item.intervention_type,
                       'configuration', item.service_configuration_data)
                       order by item.created_at, item.id)
                       from public.mechanic_job_items item
                      where item.tenant_id = new.tenant_id and item.job_id = new.job_id), '[]'::jsonb)
    on conflict (job_id) do nothing;
    for v_bike in
      select job_bike.id, job_bike.bike_id, job_bike.diagnosis_sheet_data as sheet,
             coalesce(nullif(btrim(job_bike.work_requested), ''), job.client_request) as request
        from public.mechanic_job_bikes job_bike
        join public.mechanic_jobs job on job.id = job_bike.job_id and job.tenant_id = job_bike.tenant_id
       where job_bike.tenant_id = new.tenant_id and job_bike.job_id = new.job_id
         and exists (select 1 from public.job_quote_proposals proposal
                      where proposal.job_bike_id = job_bike.id and proposal.moment = 'reception')
    loop
      perform public.job_quote_shadow_take_internal(new.tenant_id, new.job_id, v_bike.id, v_bike.bike_id,
        'first_send', null, v_bike.request, v_bike.sheet);
    end loop;
  exception when others then
    perform public.job_quote_shadow_fail_internal(new.tenant_id, 'first_send', new.job_id, null, sqlstate, sqlerrm);
  end;
  return null;
end;
$$;

-- Una foto contra las líneas reales de su bici. Lo resuelto lo dicen las reglas de vacíos
-- (las mismas de «Hoy»); lo anticipado, una propuesta de la misma parte y tipo en un lado
-- compatible. Una decisión («revisar») no anticipa una línea: se cuenta aparte.
create or replace function public.job_quote_shadow_score_internal(
  p_tenant_id uuid, p_job_bike_id uuid, p_request text, p_sheet jsonb, p_proposal jsonb, p_lines jsonb
)
returns jsonb
language sql
stable
set search_path to 'public', 'pg_temp'
as $$
  with lines as (
    select line.*, kind.part, kind.is_service, coalesce(nullif(line.side, ''), 'none') as at
      from jsonb_to_recordset(case when jsonb_typeof(p_lines) = 'array' then p_lines else '[]'::jsonb end)
             as line(id uuid, job_bike_id uuid, product_id uuid, item_type text, system_key text, side text,
                     name text, quantity numeric, total numeric)
      cross join lateral public.job_line_kind_internal(p_tenant_id, line.product_id, line.item_type, line.system_key, line.name) kind
     where line.job_bike_id is null or line.job_bike_id = p_job_bike_id
  ), list as (
    select public.job_gap_lines_internal(p_tenant_id,
             coalesce((select jsonb_agg(jsonb_build_object('product_id', product_id, 'item_type', item_type,
                         'system_key', system_key, 'name', name, 'side', side)) from lines), '[]'::jsonb),
             '[]'::jsonb) as list,
           (p_proposal ->> 'rim')::boolean as rim
  ), remaining as (
    select gap.key, coalesce(gap.side, 'none') as side
      from list cross join lateral public.job_sheet_gaps_internal(coalesce(p_sheet, '{}'::jsonb), list.rim, list.list) gap
    union
    select gap.key, coalesce(gap.side, 'none')
      from list cross join lateral public.job_request_gaps_internal(coalesce(p_request, ''), coalesce(p_sheet, '{}'::jsonb), list.rim, list.list) gap
  ), items as (
    select item ->> 'key' as key, coalesce(item ->> 'side', 'none') as side, item ->> 'part' as part,
           coalesce((item ->> 'service')::boolean, false) as service, coalesce((item ->> 'decision')::boolean, false) as decision
      from jsonb_array_elements(coalesce(p_proposal -> 'items', '[]'::jsonb)) item
  ), judged_items as (
    select items.*, not exists (select 1 from remaining where remaining.key = items.key and remaining.side = items.side) as resolved
      from items
  ), evidence as (
    select piece ->> 'part' as part from jsonb_array_elements(coalesce(p_proposal -> 'observed', '[]'::jsonb)) piece
     where (piece ->> 'seen')::boolean
    union
    select ask ->> 'part' from jsonb_array_elements(coalesce(p_proposal -> 'asks', '[]'::jsonb)) ask
  ), judged_lines as (
    select lines.*,
           exists (select 1 from items
                    where not items.decision and items.part = lines.part and items.service = lines.is_service
                      and (items.side = lines.at or items.side not in ('front', 'rear') or lines.at not in ('front', 'rear'))) as anticipated,
           exists (select 1 from items where items.decision and (items.part = lines.part or items.part = 'all')) as by_decision,
           exists (select 1 from evidence where evidence.part = lines.part or evidence.part = 'all') as evidenced
      from lines
  )
  select jsonb_build_object(
    'proposed', (select count(*) from judged_items where not decision),
    'decisions', (select count(*) from judged_items where decision),
    'resolved', (select count(*) from judged_items where not decision and resolved),
    'extra', (select count(*) from judged_items where not decision and not resolved),
    'lines', (select count(*) from judged_lines where part is not null),
    'anticipated', (select count(*) from judged_lines where part is not null and anticipated),
    'by_decision', (select count(*) from judged_lines where part is not null and not anticipated and by_decision),
    'missed', (select count(*) from judged_lines where part is not null and not anticipated),
    'missed_amount', (select coalesce(sum(total), 0) from judged_lines where part is not null and not anticipated),
    'quoted_amount', (select coalesce(sum(total), 0) from judged_lines),
    'unclassified', (select count(*) from judged_lines where part is null),
    'unclassified_amount', (select coalesce(sum(total), 0) from judged_lines where part is null),
    'safety_missed', (select count(*) from judged_lines where part in ('brakes', 'tires') and not anticipated),
    'evidenced', (select count(*) from judged_lines where part is not null and evidenced))
$$;

-- Lo de los primeros presupuestos enviados en un período, por momento.
create or replace function public.quote_shadow_week_internal(p_tenant_id uuid, p_from timestamptz, p_to timestamptz)
returns table (
  moment text, bikes integer, independent integer, simultaneous integer, without_diagnosis integer,
  proposed integer, decisions integer, resolved integer, extra integer,
  lines integer, anticipated integer, by_decision integer, missed integer,
  missed_amount numeric, quoted_amount numeric, unclassified integer, safety_missed integer,
  evidenced integer, failures integer
)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  with sends as (
    select send.* from public.job_quote_first_sends send
     where send.tenant_id = p_tenant_id and send.sent_at >= p_from and send.sent_at < p_to
  ), scored as (
    select proposal.moment, proposal.diagnosis,
           public.job_quote_shadow_score_internal(p_tenant_id, proposal.job_bike_id, proposal.request, proposal.sheet,
             proposal.proposal, sends.lines) as score
      from sends
      join public.job_quote_proposals proposal on proposal.job_id = sends.job_id and proposal.tenant_id = p_tenant_id
  )
  select moments.moment,
         count(scored.score)::integer,
         count(*) filter (where scored.diagnosis = 'independent')::integer,
         count(*) filter (where scored.diagnosis = 'simultaneous')::integer,
         count(*) filter (where scored.diagnosis = 'none')::integer,
         coalesce(sum((scored.score ->> 'proposed')::integer), 0)::integer,
         coalesce(sum((scored.score ->> 'decisions')::integer), 0)::integer,
         coalesce(sum((scored.score ->> 'resolved')::integer), 0)::integer,
         coalesce(sum((scored.score ->> 'extra')::integer), 0)::integer,
         coalesce(sum((scored.score ->> 'lines')::integer), 0)::integer,
         coalesce(sum((scored.score ->> 'anticipated')::integer), 0)::integer,
         coalesce(sum((scored.score ->> 'by_decision')::integer), 0)::integer,
         coalesce(sum((scored.score ->> 'missed')::integer), 0)::integer,
         coalesce(sum((scored.score ->> 'missed_amount')::numeric), 0),
         coalesce(sum((scored.score ->> 'quoted_amount')::numeric), 0),
         coalesce(sum((scored.score ->> 'unclassified')::integer), 0)::integer,
         coalesce(sum((scored.score ->> 'safety_missed')::integer), 0)::integer,
         coalesce(sum((scored.score ->> 'evidenced')::integer), 0)::integer,
         (select count(*) from public.job_quote_capture_failures failure
           where failure.tenant_id = p_tenant_id and failure.failed_at >= p_from and failure.failed_at < p_to)::integer
    from (values (1, 'reception'), (2, 'before_lines'), (3, 'first_send')) moments(ord, moment)
    left join scored on scored.moment = moments.moment
   group by moments.ord, moments.moment
   order by moments.ord
$$;

drop trigger if exists trg_mechanic_job_bikes_quote_shadow on public.mechanic_job_bikes;
create trigger trg_mechanic_job_bikes_quote_shadow
  after insert or update of diagnosis_sheet_data, work_requested on public.mechanic_job_bikes
  for each row
  when (NOT public.workshop_restore_effect_suppressed(
    'public.mechanic_job_bikes'::regclass,
    'trg_mechanic_job_bikes_quote_shadow'::name))
  execute function public.job_quote_shadow_bike();

drop trigger if exists trg_mechanic_job_items_quote_shadow on public.mechanic_job_items;
create trigger trg_mechanic_job_items_quote_shadow
  after insert on public.mechanic_job_items
  for each row
  when (NOT public.workshop_restore_effect_suppressed(
    'public.mechanic_job_items'::regclass,
    'trg_mechanic_job_items_quote_shadow'::name))
  execute function public.job_quote_shadow_line();

drop trigger if exists trg_mechanic_job_quote_versions_quote_shadow on public.mechanic_job_quote_versions;
create trigger trg_mechanic_job_quote_versions_quote_shadow
  after insert on public.mechanic_job_quote_versions
  for each row
  when (NOT public.workshop_restore_effect_suppressed(
    'public.mechanic_job_quote_versions'::regclass,
    'trg_mechanic_job_quote_versions_quote_shadow'::name))
  execute function public.job_quote_shadow_send();

revoke all on function public.quote_shadow_on_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.job_quote_shadow_fail_internal(uuid, text, uuid, uuid, text, text) from public, anon, authenticated, service_role;
revoke all on function public.job_quote_sheet_seen_internal(jsonb) from public, anon, authenticated, service_role;
revoke all on function public.job_quote_proposal_internal(uuid, uuid, text, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.job_quote_shadow_take_internal(uuid, uuid, uuid, uuid, text, text, text, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.job_quote_shadow_bike() from public, anon, authenticated, service_role;
revoke all on function public.job_quote_shadow_line() from public, anon, authenticated, service_role;
revoke all on function public.job_quote_shadow_send() from public, anon, authenticated, service_role;
revoke all on function public.job_quote_shadow_score_internal(uuid, uuid, text, jsonb, jsonb, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.quote_shadow_week_internal(uuid, timestamptz, timestamptz) from public, anon, authenticated, service_role;

comment on function public.quote_shadow_week_internal(uuid, timestamptz, timestamptz) is
  'El presupuesto en sombra de los primeros presupuestos enviados en un período, por momento: cuánto anticipó el ERP, cuánto sobró y cuánto tenía evidencia anotada antes de la primera línea (20261218200000).';

commit;
