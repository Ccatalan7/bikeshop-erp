-- «Deshacer» vale diez minutos y la franja que lo ofrece dura diez segundos.
-- De cuatro entregas marcadas por error, dos se notaron después de la franja.
-- La lectura que dice qué sigue dice ahora también qué se puede deshacer, a qué
-- estado vuelve y qué se devuelve con él, para que el menú lo ofrezca mientras
-- valga y en cualquier equipo.
--
-- Una sola regla: el menú lo ofrece y el comando lo acepta con la misma
-- lectura, job_move_undo_offers_internal_v1.
begin;
set local lock_timeout = '5s';

-- La lectura de la tabla pregunta por todo el taller en cada carga. Con su
-- hora mira sólo los recibos recientes y no el historial completo.
alter table public.job_move_undo_internal
  add column if not exists created_at timestamptz not null default clock_timestamp();
create index if not exists job_move_undo_internal_recent_idx
  on public.job_move_undo_internal (tenant_id, created_at);

-- Deshacer una recepción borra el vínculo con la bici que ella creó. Si algo
-- posterior ya lo usa —una tarea, la revisión rápida— se borraría en cascada.
-- Lo pregunta el comando antes de borrar y el menú antes de ofrecerlo.
create or replace function public.job_move_link_in_use_internal_v1(
  p_link uuid, p_except regclass[] default '{}'
) returns boolean language plpgsql stable
set search_path = pg_catalog, public, pg_temp
as $$
declare
  dependency record;
  in_use boolean;
begin
  -- También las claves compuestas (taller, vínculo) de módulos posteriores.
  for dependency in
    select ns.nspname, rel.oid::regclass as relation, rel.relname, col.attname
      from pg_constraint fk
      join pg_class rel on rel.oid = fk.conrelid
      join pg_namespace ns on ns.oid = rel.relnamespace
      cross join lateral unnest(fk.conkey, fk.confkey) k(child_no, parent_no)
      join pg_attribute col on col.attrelid = fk.conrelid and col.attnum = k.child_no
      join pg_attribute parent on parent.attrelid = fk.confrelid and parent.attnum = k.parent_no
     where fk.contype = 'f' and fk.confrelid = 'public.mechanic_job_bikes'::regclass
       and parent.attname = 'id'
  loop
    if dependency.nspname <> 'public' then return true; end if;
    continue when dependency.relation = any(p_except);
    execute format('select exists (select from public.%I where %I = $1)',
                   dependency.relname, dependency.attname) into in_use using p_link;
    if in_use then return true; end if;
  end loop;
  return false;
end
$$;
revoke all on function public.job_move_link_in_use_internal_v1(uuid, regclass[])
  from public, anon, authenticated, service_role;

-- El último movimiento de cada trabajo, si todavía se puede deshacer: tiene su
-- recibo, menos de diez minutos y nada encima. Sin ids, los de todo el taller.
create or replace function public.job_move_undo_offers_internal_v1(
  p_tenant_id uuid, p_job_ids uuid[]
) returns table(job_id uuid, offer jsonb)
language sql stable
set search_path = pg_catalog, public, pg_temp
as $$
  with recent as (
    select u.job_id, u.after_stamp, u.bikes_before, u.decisions,
           coalesce(u.physical_id, u.event_id) as token,
           e.from_status_id, e.to_status_id,
           -- v2 cuenta los diez minutos desde la fila del cambio físico.
           least(e.occurred_at, t.occurred_at) as since,
           j.workflow_kind, j.quotation_status, j.warranty_outcome,
           t.step, t.step_approval_id, t.accounting_gate_result as moved_invoice,
           u.decisions #>> '{approval_invoice,result}' as approved_invoice
      from public.job_move_undo_internal u
      join public.mechanic_job_status_transition_events e
        on e.tenant_id = u.tenant_id and e.job_id = u.job_id and e.id = u.event_id
      join public.mechanic_jobs j
        on j.tenant_id = u.tenant_id and j.id = u.job_id and j.deleted_at is null
      left join public.mechanic_job_status_transitions t
        on t.tenant_id = u.tenant_id and t.id = u.physical_id
     where u.tenant_id = p_tenant_id
       and (p_job_ids is null or u.job_id = any(p_job_ids))
       and u.created_at > statement_timestamp() - interval '11 minutes'
       and least(e.occurred_at, t.occurred_at) > statement_timestamp() - interval '10 minutes'
       -- Los recibos anteriores a 20261222010000 no traen la foto.
       and u.decisions ->> 'undo_version' = '2'
       and j.status_id = e.to_status_id
       and not exists (
         select from public.mechanic_job_status_transition_events later
          where later.tenant_id = e.tenant_id and later.job_id = e.job_id
            and (later.occurred_at, later.id) > (e.occurred_at, e.id))
       -- Las líneas las devuelve el propio Deshacer.
       and (u.decisions #>> '{source_before,job,intake_kind}' in ('none', 'unspecified')
            and j.intake_kind = 'bike' and exists (
              select from public.mechanic_job_bikes b
               where b.tenant_id = u.tenant_id and b.job_id = u.job_id and b.bike_id = j.bike_id
                 and public.job_move_link_in_use_internal_v1(b.id, array['public.mechanic_job_items'::regclass]))
           ) is not true
  )
  select r.job_id, jsonb_build_object(
    'transition_id', r.token,
    'status_id', r.from_status_id,
    -- Segundos y no una hora: no depende del reloj de cada equipo.
    'expires_in', floor(extract(epoch from
      r.since + interval '10 minutes' - statement_timestamp()))::int,
    -- A qué estado vuelve cada bici que cambió.
    'bikes', coalesce((
      select jsonb_object_agg(b.id, coalesce(old.status_id, r.from_status_id))
        from jsonb_to_recordset(r.bikes_before) as old(id uuid, status_id uuid)
        join public.mechanic_job_bikes b
          on b.tenant_id = p_tenant_id and b.job_id = r.job_id and b.id = old.id
       where coalesce(old.status_id, r.from_status_id)
             is distinct from coalesce(b.status_id, r.to_status_id)), '{}'::jsonb),
    'returns', to_jsonb(array_remove(array[
      case
        -- El respaldo de una garantía cubierta es interno y en cero.
        when r.warranty_outcome = 'covered' then null
        when r.moved_invoice in ('facturada', 'confirmada')
          or r.approved_invoice in ('facturada', 'confirmada') then
          -- Terminar un presupuesto lo convierte en servicio. Al volver, su
          -- factura se anula. La de un servicio queda en borrador.
          case when r.workflow_kind = 'service'
                    and r.decisions #>> '{source_before,job,workflow_kind}' = 'quotation'
               then 'invoice_void' else 'invoice_draft' end
        when r.moved_invoice in ('reabierta', 'abono_reabierto', 'anulada', 'descartada')
          then 'invoice_back'
      end,
      case when r.decisions ? 'approval_id' or r.step_approval_id is not null then 'approval' end,
      case when r.quotation_status = 'rejected'
                and (r.decisions ->> 'declined' = 'true' or r.step = 'decline') then 'quote' end,
      case when r.decisions ? 'warranty_event_id' then 'warranty' end,
      case when r.decisions ? 'conversion_event_id' then 'intake' end,
      case when r.decisions #> '{parts,0}' is not null then 'part' end
    ], null)))
    from recent r
   where r.after_stamp = public.job_move_stamp_internal_v1(p_tenant_id, r.job_id)
$$;
revoke all on function public.job_move_undo_offers_internal_v1(uuid, uuid[])
  from public, anon, authenticated, service_role;
comment on function public.job_move_undo_offers_internal_v1(uuid, uuid[]) is
  'Lo que Deshacer devolvería ahora. El menú lo ofrece y el comando lo acepta con esta misma lectura.';

do $patch$
declare
  command regprocedure := 'public.transition_mechanic_job_status_v3(uuid,uuid,text,text,text,uuid,text,text,uuid,jsonb,numeric)'::regprocedure;
  inverse regprocedure := 'public.job_move_revert_internal_v1(uuid,uuid,uuid,uuid,uuid,text,text)'::regprocedure;
  restoring regprocedure := 'public.job_move_restore_source_internal_v1(uuid,uuid,jsonb)'::regprocedure;
  reading regprocedure := 'public.mechanic_job_next_steps_v1(uuid[])'::regprocedure;
  body text;
  procedure_body text;
  piece record;
begin
  for piece in
    select * from (values
      -- El comando acepta lo que la lectura ofrece.
      (1, inverse, '2e8502a77b1d9f5fcbf15c6db0d5e639',
$old$  select x.* into e from public.mechanic_job_status_transition_events x
   where x.tenant_id = p_tenant_id and x.job_id = p_job_id
   order by x.occurred_at desc, x.id desc limit 1;
  if u.decisions->>'undo_version' is distinct from '2'
     or u.event_id is null or e.id is distinct from u.event_id
     or coalesce(u.physical_id,u.event_id) is distinct from p_token
     or e.from_status_id is distinct from p_status_id or e.to_status_id is distinct from p_current
     or e.occurred_at < clock_timestamp() - interval '10 minutes'
     or p_stamp is distinct from u.after_stamp then
    raise exception 'job_status_undo_expired';
  end if;
$old$,
$new$  if p_stamp is distinct from u.after_stamp or not exists (
       select from public.job_move_undo_offers_internal_v1(p_tenant_id, array[p_job_id]) o
        where o.offer ->> 'transition_id' = p_token::text
          and o.offer ->> 'status_id' = p_status_id::text) then
    raise exception 'job_status_undo_expired';
  end if;
$new$),
      (2, inverse, null,
$old$  e public.mechanic_job_status_transition_events%rowtype;
$old$, ''),
      -- La respuesta del movimiento ya trae la oferta. El recibo guardado, no:
      -- una repetición de la misma llave puede llegar cuando ya venció.
      (3, command, '1ca42f066d9f129222c923e23090b47b',
$old$  v_before_items jsonb;
$old$,
$new$  v_before_items jsonb;
  v_offer jsonb;
$new$),
      (4, command, null,
$old$v_bikes_before,v_decisions,v_stamp_after);
  end if;
  return to_jsonb(v_receipt) || v_response || '{"replay":false}';
$old$,
$new$v_bikes_before,v_decisions,v_stamp_after);
    v_offer := (select o.offer from public.job_move_undo_offers_internal_v1(v_tenant,array[p_job_id]) o);
    if v_offer is not null and jsonb_typeof(v_response #> '{next_steps,jobs,0}') = 'object' then
      v_response := jsonb_set(v_response,'{next_steps,jobs,0,undo}',v_offer);
    end if;
  end if;
  return to_jsonb(v_receipt) || v_response
    || jsonb_build_object('response_snapshot',v_response,'replay',false);
$new$),
      -- Una bici pagada sale de la bandeja al entregarla. Mientras se pueda
      -- deshacer, la lectura abierta la sigue trayendo. Casi siempre no hay
      -- nada reciente: ahí la tabla sólo paga mirar el índice.
      (5, reading, 'b76d72753ff70d89de04c58fb2e0e009',
$old$  v_ids uuid[] := p_job_ids;
begin
$old$,
$new$  v_ids uuid[] := p_job_ids;
  v_undo jsonb := '{}';
begin
$new$),
      (6, reading, null,
$old$  -- Sin ids, la bandeja activa, incluidos los entregados que quedaron
$old$,
$new$  if exists (select from public.job_move_undo_internal u
              where u.tenant_id = v_tenant and u.created_at > statement_timestamp() - interval '11 minutes') then
    select coalesce(jsonb_object_agg(o.job_id, o.offer), '{}') into v_undo
      from public.job_move_undo_offers_internal_v1(v_tenant, p_job_ids) o;
  end if;
  -- Sin ids, la bandeja activa, incluidos los entregados que quedaron
$new$),
      (7, reading, null,
$old$       and (coalesce(s.stage, '') <> 'cerrado'
$old$,
$new$       and (coalesce(s.stage, '') <> 'cerrado' or v_undo ? m.id::text
$new$),
      (8, reading, null,
$old$      select jsonb_agg(x.plan order by x.job_id)
$old$,
$new$      select jsonb_agg(x.plan || case when v_undo ? x.job_id::text
                                      then jsonb_build_object('undo', v_undo -> x.job_id::text)
                                      else '{}'::jsonb end order by x.job_id)
$new$),
      -- El comando pregunta por el vínculo recibido con la misma función.
      (9, restoring, '92e434cae0b8e239327c42c69e05a706',
$old$    -- El vínculo sigue bloqueado FOR UPDATE. Revisar también las claves
    -- compuestas (taller, vínculo) de módulos instalados con posterioridad.
    for dependency in
      select ns.nspname, rel.relname, col.attname
        from pg_constraint fk
        join pg_class rel on rel.oid=fk.conrelid
        join pg_namespace ns on ns.oid=rel.relnamespace
        cross join lateral unnest(fk.conkey,fk.confkey) k(child_no,parent_no)
        join pg_attribute col on col.attrelid=fk.conrelid and col.attnum=k.child_no
        join pg_attribute parent on parent.attrelid=fk.confrelid and parent.attnum=k.parent_no
       where fk.contype='f' and fk.confrelid='public.mechanic_job_bikes'::regclass
         and parent.attname='id'
    loop
      if dependency.nspname<>'public' then raise exception 'job_status_undo_expired'; end if;
      execute format('select exists (select from public.%I where %I = $1)',
                     dependency.relname,dependency.attname) into in_use using received_link;
      if in_use then raise exception 'job_status_undo_expired'; end if;
    end loop;
$old$,
$new$    -- El vínculo sigue bloqueado FOR UPDATE.
    if public.job_move_link_in_use_internal_v1(received_link) then
      raise exception 'job_status_undo_expired';
    end if;
$new$),
      (10, restoring, null,
$old$  dependency record;
  in_use boolean;
$old$, '')
    ) as v(n, routine, fingerprint, before, after)
    order by n
  loop
    select pg_get_functiondef(p.oid), p.prosrc into body, procedure_body
      from pg_proc p where p.oid = piece.routine;
    if piece.fingerprint is not null and md5(procedure_body) is distinct from piece.fingerprint then
      raise exception 'Revisar la versión de %', piece.routine;
    end if;
    if cardinality(string_to_array(body, piece.before)) <> 2 then
      raise exception 'Revisar el tramo % de %', piece.n, piece.routine;
    end if;
    execute replace(body, piece.before, piece.after);
  end loop;
end
$patch$;

commit;
