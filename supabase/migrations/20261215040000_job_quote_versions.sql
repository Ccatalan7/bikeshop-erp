-- El presupuesto guarda cada versión que sale (flujo del trabajo, bloque 2,
-- 2026-12-15).
--
-- Un trabajo tenía un solo aviso `quote_ready`, que cada reenvío pisaba: de los
-- envíos anteriores quedaba sólo el mensaje con su monto, y nada decía qué
-- líneas había visto el cliente. Medido el 2026-12-14: 31 trabajos con un
-- presupuesto enviado en 90 días y 34 envíos; 12 tienen hoy un total distinto
-- del que vio el cliente, y sólo 3 se reenviaron.
--
-- Desde aquí cada envío que sale guarda su versión: el número, el total y lo
-- que el cliente ve en el PDF (`job_quote_document_projection_internal`, del
-- que el PDF se vuelve a dibujar igual). Un reenvío sin cambios suma el envío
-- a la misma versión. El sí del cliente queda atado a la versión vigente.
--
-- Lo anota el aviso mismo cuando sale (también el que sale más tarde, por la
-- fila de envíos), y nunca frena el envío: si algo falla, sale igual y queda
-- una advertencia.
--
-- Los presupuestos ya enviados recuperan su historia desde sus mensajes: cada
-- envío con su monto y su hora, y los envíos seguidos del mismo monto en una
-- versión. Las líneas de entonces no se guardaron: esas versiones quedan con
-- `document` nulo y `source = 'historia'`.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '120s';

-- Lo que se reemplaza está como se leyó en producción el 2026-12-15.
do $guard$
declare
  v_changed text;
begin
  select string_agg(expected.signature, ', ') into v_changed
  from (values
    ('public.workshop_backup_scope_internal()', 'fccbb67ebfa7508f92869b78dc9c30ee'),
    ('public.workshop_restore_tables_internal()', '5d185c9be77730ab1219074aaab2baaf'),
    ('public.job_quote_document_projection_internal(uuid,uuid)', '6c5fe35fd37f47027498f199c6c33f15')
  ) as expected(signature, body)
  left join pg_proc p on p.oid = to_regprocedure(expected.signature)
  where md5(p.prosrc) is distinct from expected.body;
  if v_changed is not null then
    raise exception 'Cambió desde que se leyó: %', v_changed;
  end if;
end;
$guard$;

-- ---------------------------------------------------------------------------
-- 1. Las versiones
-- ---------------------------------------------------------------------------

create table if not exists public.mechanic_job_quote_versions (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  job_id uuid not null references public.mechanic_jobs(id) on delete cascade,
  version integer not null check (version >= 1),
  total numeric not null,
  -- Lo que vio el cliente: la proyección del PDF. Nula en la historia.
  document jsonb,
  -- La huella de las líneas, el descuento y el total. Nula en la historia.
  content_hash text,
  first_sent_at timestamptz not null,
  last_sent_at timestamptz not null,
  sends integer not null default 1 check (sends >= 1),
  notice_id uuid,
  first_message_id uuid,
  last_message_id uuid,
  sent_by uuid,
  source text not null default 'envio' check (source in ('envio', 'historia')),
  created_at timestamptz not null default clock_timestamp(),
  constraint mechanic_job_quote_versions_version_key
    unique (tenant_id, job_id, version),
  constraint mechanic_job_quote_versions_sent_check
    check (last_sent_at >= first_sent_at),
  constraint mechanic_job_quote_versions_document_check
    check ((document is null) = (content_hash is null))
);

comment on table public.mechanic_job_quote_versions is
  'Cada versión del presupuesto que le llegó al cliente: número, total, lo que vio en el PDF y sus envíos. Lo que vio no se edita.';

create index if not exists mechanic_job_quote_versions_job_idx
  on public.mechanic_job_quote_versions (tenant_id, job_id, version desc);

alter table public.mechanic_job_quote_versions enable row level security;

drop policy if exists mechanic_job_quote_versions_select on public.mechanic_job_quote_versions;
create policy mechanic_job_quote_versions_select
  on public.mechanic_job_quote_versions
  for select to authenticated
  using (tenant_id = (select public.user_tenant_id()));

revoke all on public.mechanic_job_quote_versions from anon;
revoke insert, update, delete, truncate on public.mechanic_job_quote_versions from authenticated;
grant select on public.mechanic_job_quote_versions to authenticated;

-- Lo que vio el cliente no cambia: sólo se suman envíos a su versión.
create or replace function public.mechanic_job_quote_versions_guard()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
begin
  if new.tenant_id is distinct from old.tenant_id
     or new.job_id is distinct from old.job_id
     or new.version is distinct from old.version
     or new.total is distinct from old.total
     or new.document is distinct from old.document
     or new.content_hash is distinct from old.content_hash
     or new.first_sent_at is distinct from old.first_sent_at
     or new.first_message_id is distinct from old.first_message_id
     or new.source is distinct from old.source then
    raise exception 'Una versión del presupuesto no se edita: se envía otra'
      using errcode = '55000';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_mechanic_job_quote_versions_guard on public.mechanic_job_quote_versions;
create trigger trg_mechanic_job_quote_versions_guard
  before update on public.mechanic_job_quote_versions
  for each row execute function public.mechanic_job_quote_versions_guard();

-- La huella de lo que vio el cliente: cada línea con su nombre, cantidad,
-- precio y total, el descuento y el total. Un cambio de nombre o de precio es
-- otra versión aunque el total sea igual.
create or replace function public.mechanic_job_quote_content_hash_internal(p_document jsonb)
returns text
language sql
immutable
parallel safe
set search_path = pg_catalog
as $$
  select case when p_document is null then null else md5(jsonb_build_object(
    'lines', coalesce((
      select jsonb_agg(jsonb_build_object(
          'name', btrim(coalesce(line ->> 'name', '')),
          'quantity', round(coalesce(nullif(line ->> 'quantity', '')::numeric, 0), 3),
          'unit_price', round(coalesce(nullif(line ->> 'unit_price', '')::numeric, 0)),
          'total', round(coalesce(nullif(line ->> 'total', '')::numeric, 0)))
        order by position)
        from jsonb_array_elements(coalesce(p_document -> 'lines', '[]'::jsonb))
          with ordinality as lines(line, position)
    ), '[]'::jsonb),
    'discount', round(coalesce(nullif(p_document ->> 'discount', '')::numeric, 0)),
    'total', round(coalesce(nullif(p_document ->> 'total', '')::numeric, 0))
  )::text) end;
$$;

revoke all on function public.mechanic_job_quote_content_hash_internal(jsonb)
  from public, anon, authenticated, service_role;

-- Anota un envío que salió: la misma versión si el contenido no cambió, o la
-- siguiente.
create or replace function public.mechanic_job_record_quote_version_internal(
  p_tenant_id uuid,
  p_job_id uuid,
  p_notice_id uuid,
  p_message_id uuid,
  p_actor uuid,
  p_at timestamptz
)
returns public.mechanic_job_quote_versions
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_document jsonb := public.job_quote_document_projection_internal(p_job_id, p_tenant_id);
  v_hash text;
  v_total numeric;
  v_at timestamptz := coalesce(p_at, clock_timestamp());
  v_last public.mechanic_job_quote_versions%rowtype;
  v_row public.mechanic_job_quote_versions%rowtype;
begin
  if v_document is null then
    return null;
  end if;
  v_hash := public.mechanic_job_quote_content_hash_internal(v_document);
  v_total := round(coalesce(nullif(v_document ->> 'total', '')::numeric, 0));

  select * into v_last
    from public.mechanic_job_quote_versions version
   where version.tenant_id = p_tenant_id
     and version.job_id = p_job_id
   order by version.version desc
   limit 1
   for update;

  if found and v_last.content_hash = v_hash then
    -- El mismo mensaje no cuenta dos veces.
    if v_last.last_message_id is not distinct from p_message_id then
      return v_last;
    end if;
    update public.mechanic_job_quote_versions
       set sends = sends + 1,
           last_sent_at = greatest(last_sent_at, v_at),
           last_message_id = p_message_id,
           notice_id = coalesce(p_notice_id, notice_id)
     where id = v_last.id
    returning * into v_row;
    return v_row;
  end if;

  insert into public.mechanic_job_quote_versions (
    tenant_id, job_id, version, total, document, content_hash,
    first_sent_at, last_sent_at, sends, notice_id, first_message_id,
    last_message_id, sent_by, source
  ) values (
    p_tenant_id, p_job_id, coalesce(v_last.version, 0) + 1, v_total, v_document, v_hash,
    v_at, v_at, 1, p_notice_id, p_message_id, p_message_id, p_actor, 'envio'
  )
  returning * into v_row;
  return v_row;
end;
$$;

revoke all on function public.mechanic_job_record_quote_version_internal(uuid, uuid, uuid, uuid, uuid, timestamptz)
  from public, anon, authenticated, service_role;

-- El aviso que sale anota su versión. Lo que falle aquí no frena el envío.
create or replace function public.workshop_notice_record_quote_version()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  begin
    perform public.mechanic_job_record_quote_version_internal(
      new.tenant_id, new.job_id, new.id, new.message_id,
      coalesce(new.requested_by, new.actor_id), coalesce(new.sent_at, clock_timestamp()));
  exception when others then
    raise warning 'quote version not recorded for notice %: %', new.id, sqlerrm;
  end;
  return null;
end;
$$;

revoke all on function public.workshop_notice_record_quote_version()
  from public, anon, authenticated, service_role;

drop trigger if exists trg_workshop_notices_quote_version on public.workshop_customer_notices;
create trigger trg_workshop_notices_quote_version
  after update of state, message_id on public.workshop_customer_notices
  for each row
  when (
    new.kind = 'quote_ready'
    and new.state = 'sent'
    and new.message_id is not null
    and new.message_id is distinct from old.message_id
  )
  execute function public.workshop_notice_record_quote_version();

-- ---------------------------------------------------------------------------
-- 2. El sí, atado a la versión que vio el cliente
-- ---------------------------------------------------------------------------

alter table public.mechanic_job_approvals
  add column if not exists quote_version_id uuid
    references public.mechanic_job_quote_versions(id)
    on delete set null
    deferrable initially deferred;

comment on column public.mechanic_job_approvals.quote_version_id is
  'La versión del presupuesto vigente cuando el cliente dijo que sí (la última que le llegó).';

create or replace function public.mechanic_job_approval_quote_version()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.scope = 'quote' and new.quote_version_id is null then
    select version.id into new.quote_version_id
      from public.mechanic_job_quote_versions version
     where version.tenant_id = new.tenant_id
       and version.job_id = new.job_id
       and version.first_sent_at <= coalesce(new.approved_at, clock_timestamp())
     order by version.version desc
     limit 1;
  end if;
  return new;
end;
$$;

revoke all on function public.mechanic_job_approval_quote_version()
  from public, anon, authenticated, service_role;

drop trigger if exists trg_mechanic_job_approvals_quote_version on public.mechanic_job_approvals;
create trigger trg_mechanic_job_approvals_quote_version
  before insert on public.mechanic_job_approvals
  for each row
  when (NOT public.workshop_restore_effect_suppressed(
    'public.mechanic_job_approvals'::regclass,
    'trg_mechanic_job_approvals_quote_version'::name))
  execute function public.mechanic_job_approval_quote_version();

-- ---------------------------------------------------------------------------
-- 3. Lo que muestran la ficha y el chat
-- ---------------------------------------------------------------------------

-- Qué cambió entre dos documentos, por nombre de línea: agregadas, quitadas y
-- cambiadas, con su monto.
create or replace function public.mechanic_job_quote_diff_internal(p_before jsonb, p_after jsonb)
returns jsonb
language sql
immutable
parallel safe
set search_path = pg_catalog
as $$
  with before_lines as (
    select btrim(coalesce(line ->> 'name', '')) as name,
           sum(coalesce(nullif(line ->> 'quantity', '')::numeric, 0)) as quantity,
           sum(round(coalesce(nullif(line ->> 'total', '')::numeric, 0))) as total
      from jsonb_array_elements(coalesce(p_before -> 'lines', '[]'::jsonb)) line
     group by 1
  ), after_lines as (
    select btrim(coalesce(line ->> 'name', '')) as name,
           sum(coalesce(nullif(line ->> 'quantity', '')::numeric, 0)) as quantity,
           sum(round(coalesce(nullif(line ->> 'total', '')::numeric, 0))) as total
      from jsonb_array_elements(coalesce(p_after -> 'lines', '[]'::jsonb)) line
     group by 1
  ), joined as (
    select coalesce(a.name, b.name) as name,
           b.quantity as before_quantity, a.quantity as after_quantity,
           coalesce(b.total, 0) as before_total, coalesce(a.total, 0) as after_total,
           case when b.name is null then 'added'
                when a.name is null then 'removed'
                else 'changed' end as kind
      from after_lines a
      full join before_lines b on b.name = a.name
     where b.name is null or a.name is null
        or b.quantity is distinct from a.quantity
        or b.total is distinct from a.total
  )
  select jsonb_build_object(
    'lines', coalesce((
      select jsonb_agg(jsonb_build_object(
          'kind', joined.kind,
          'name', joined.name,
          'before_quantity', joined.before_quantity,
          'after_quantity', joined.after_quantity,
          'amount', joined.after_total - joined.before_total)
        order by case joined.kind when 'added' then 0 when 'changed' then 1 else 2 end, joined.name)
        from joined
    ), '[]'::jsonb),
    'discount', round(coalesce(nullif(p_after ->> 'discount', '')::numeric, 0))
      - round(coalesce(nullif(p_before ->> 'discount', '')::numeric, 0)),
    'amount', round(coalesce(nullif(p_after ->> 'total', '')::numeric, 0))
      - round(coalesce(nullif(p_before ->> 'total', '')::numeric, 0))
  );
$$;

revoke all on function public.mechanic_job_quote_diff_internal(jsonb, jsonb)
  from public, anon, authenticated, service_role;

-- Las versiones de cada trabajo, lo que cambió entre ellas y lo que cambió
-- desde la última que le llegó al cliente. Lee sólo lo del taller de quien
-- pregunta.
create or replace function public.mechanic_job_quote_versions_v1(p_job_ids uuid[])
returns table (job_id uuid, versions jsonb, pending jsonb)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  with jobs as (
    select job.*
      from public.mechanic_jobs job
     where job.tenant_id = public.user_tenant_id()
       and job.id = any (coalesce(p_job_ids, '{}'::uuid[]))
       and job.deleted_at is null
  ), versions as (
    select version.*,
           lag(version.document) over (partition by version.job_id order by version.version) as before_document,
           lag(version.total) over (partition by version.job_id order by version.version) as before_total,
           row_number() over (partition by version.job_id order by version.version desc) as from_last
      from public.mechanic_job_quote_versions version
      join jobs job on job.id = version.job_id and job.tenant_id = version.tenant_id
  )
  select job.id,
         coalesce((
           select jsonb_agg(jsonb_build_object(
               'id', version.id,
               'version', version.version,
               'total', version.total,
               'first_sent_at', version.first_sent_at,
               'last_sent_at', version.last_sent_at,
               'sends', version.sends,
               'source', version.source,
               'has_lines', version.document is not null,
               'approved', exists (
                 select 1 from public.mechanic_job_approvals approval
                  where approval.tenant_id = job.tenant_id
                    and approval.job_id = job.id
                    and approval.quote_version_id = version.id
                    and approval.undone_at is null),
               'changes', case
                 when version.version = 1 then null
                 when version.document is not null and version.before_document is not null
                   then public.mechanic_job_quote_diff_internal(version.before_document, version.document)
                 else jsonb_build_object('lines', '[]'::jsonb, 'discount', 0,
                   'amount', version.total - coalesce(version.before_total, 0))
               end)
             order by version.version desc)
             from versions version
            where version.job_id = job.id
         ), '[]'::jsonb),
         (
           select case
             when current_doc.document is null then null
             when last_version.content_hash = public.mechanic_job_quote_content_hash_internal(current_doc.document) then null
             when last_version.document is null
               and round(coalesce(nullif(current_doc.document ->> 'total', '')::numeric, 0)) = last_version.total
               then null
             else jsonb_build_object(
               'total', round(coalesce(nullif(current_doc.document ->> 'total', '')::numeric, 0)),
               'changes', case
                 when last_version.document is not null
                   then public.mechanic_job_quote_diff_internal(last_version.document, current_doc.document)
                 else jsonb_build_object('lines', '[]'::jsonb, 'discount', 0,
                   'amount', round(coalesce(nullif(current_doc.document ->> 'total', '')::numeric, 0)) - last_version.total)
               end)
           end
             from versions last_version
             cross join lateral (
               select public.job_quote_document_projection_internal(job.id, job.tenant_id) as document
             ) current_doc
            where last_version.job_id = job.id
              and last_version.from_last = 1
         )
    from jobs job;
$$;

revoke all on function public.mechanic_job_quote_versions_v1(uuid[]) from public, anon;
grant execute on function public.mechanic_job_quote_versions_v1(uuid[]) to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Respaldo y restauración: las versiones vuelven con su trabajo
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.workshop_backup_scope_internal()
 RETURNS TABLE(ord integer, table_name text, predicate text)
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select * from public.workshop_backup_scope_without_private_copies_internal()
  union all select 200, 'workshop_legacy_asset_copies', 'tenant_id = p_tenant_id'
  -- R-32 (2026-12-07): the customer's yes and what they did not accept.
  union all select 201, 'mechanic_job_approvals', 'tenant_id = p_tenant_id'
  union all select 202, 'mechanic_job_declined_items', 'tenant_id = p_tenant_id'
  union all select 203, 'mechanic_job_delivery_documents', 'tenant_id = p_tenant_id'
  -- Flujo, bloque 2 (2026-12-15): what the customer saw of each quote.
  union all select 204, 'mechanic_job_quote_versions', 'tenant_id = p_tenant_id'
$function$;

CREATE OR REPLACE FUNCTION public.workshop_restore_tables_internal()
 RETURNS TABLE(ord integer, table_name text, policy text, root_table text, root_column text)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select * from public.workshop_restore_tables_without_private_copies_internal()
  -- Flujo, bloque 2 (2026-12-15): member of the job, before the approval that
  -- points to it.
  union all select 37, 'mechanic_job_quote_versions', 'member', 'mechanic_jobs', 'job_id'
  union all select 41, 'workshop_legacy_asset_copies', 'member', 'mechanic_jobs', 'job_id'
  -- R-32 (2026-12-07): members of the job; the approval before the line
  -- that points to it.
  union all select 42, 'mechanic_job_approvals', 'member', 'mechanic_jobs', 'job_id'
  union all select 43, 'mechanic_job_declined_items', 'member', 'mechanic_jobs', 'job_id'
  -- After its delivery event (24), which it points to.
  union all select 44, 'mechanic_job_delivery_documents', 'member', 'mechanic_jobs', 'job_id'
$function$;

-- ---------------------------------------------------------------------------
-- 5. La historia de los presupuestos ya enviados
-- ---------------------------------------------------------------------------

-- Cada mensaje del presupuesto que no devolvió WhatsApp, en orden; los
-- seguidos del mismo monto son una versión.
with sends as (
  select message.tenant_id,
         job.id as job_id,
         message.id as message_id,
         message.created_at as sent_at,
         case when message.metadata ->> 'amount' ~ '^[0-9]+([.][0-9]+)?$'
           then round((message.metadata ->> 'amount')::numeric) end as amount
    from public.messages message
    join public.mechanic_jobs job
      on job.tenant_id = message.tenant_id
     and job.id::text = coalesce(message.metadata ->> 'job_id', message.metadata ->> 'jobId')
   where message.metadata ->> 'template_name' like 'taller\_presupuesto%'
     and coalesce(message.external_status, '') <> 'failed'
     and not exists (
       select 1 from public.mechanic_job_quote_versions existing
        where existing.tenant_id = job.tenant_id
          and existing.job_id = job.id)
), marked as (
  select sends.*,
         case when amount is not distinct from lag(amount) over (
           partition by tenant_id, job_id order by sent_at, message_id)
           then 0 else 1 end as starts
    from sends
   where amount is not null
), grouped as (
  select marked.*,
         sum(starts) over (partition by tenant_id, job_id order by sent_at, message_id) as version
    from marked
)
insert into public.mechanic_job_quote_versions (
  tenant_id, job_id, version, total, document, content_hash, first_sent_at,
  last_sent_at, sends, notice_id, first_message_id, last_message_id, sent_by, source
)
select grouped.tenant_id,
       grouped.job_id,
       grouped.version,
       min(grouped.amount),
       null,
       null,
       min(grouped.sent_at),
       max(grouped.sent_at),
       count(*),
       null,
       (array_agg(grouped.message_id order by grouped.sent_at, grouped.message_id))[1],
       (array_agg(grouped.message_id order by grouped.sent_at desc, grouped.message_id desc))[1],
       null,
       'historia'
  from grouped
 group by grouped.tenant_id, grouped.job_id, grouped.version;

-- El sí de antes, atado a la versión que el cliente tenía cuando dijo que sí.
-- Uno deshecho no se toca: su guarda no deja editarlo.
update public.mechanic_job_approvals approval
   set quote_version_id = (
     select version.id
       from public.mechanic_job_quote_versions version
      where version.tenant_id = approval.tenant_id
        and version.job_id = approval.job_id
        and version.first_sent_at <= approval.approved_at
      order by version.version desc
      limit 1)
 where approval.scope = 'quote'
   and approval.undone_at is null
   and approval.quote_version_id is null;

commit;
