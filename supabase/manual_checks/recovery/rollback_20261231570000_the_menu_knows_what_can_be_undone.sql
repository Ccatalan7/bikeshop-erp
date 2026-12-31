-- Vuelta atrás de 20261231570000: el menú deja de ofrecer «Deshacer» y el comando vuelve a su propia
-- condición. La franja de diez segundos sigue igual. No toca datos: sólo se va la hora de los recibos.
--   bash scripts/db/query.sh production --write --file supabase/manual_checks/recovery/rollback_20261231570000_the_menu_knows_what_can_be_undone.sql
begin;
set local lock_timeout = '5s';

create function pg_temp.patch_function(p_function regprocedure, p_was text, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if cardinality(string_to_array(v_source, v_edit->>0)) <> 2 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
  if md5((select prosrc from pg_proc where oid = p_function)) is distinct from p_was then
    raise exception 'patch_function: % no quedó como antes', p_function;
  end if;
end;
$$;

select pg_temp.patch_function('public.mechanic_job_next_steps_v1(uuid[])'::regprocedure, 'b76d72753ff70d89de04c58fb2e0e009', jsonb_build_array(
  jsonb_build_array($now$  v_ids uuid[] := p_job_ids;
  v_undo jsonb := '{}';
begin
$now$, $was$  v_ids uuid[] := p_job_ids;
begin
$was$),
  jsonb_build_array($now$  if exists (select from public.job_move_undo_internal u
              where u.tenant_id = v_tenant and u.created_at > statement_timestamp() - interval '11 minutes') then
    select coalesce(jsonb_object_agg(o.job_id, o.offer), '{}') into v_undo
      from public.job_move_undo_offers_internal_v1(v_tenant, p_job_ids) o;
  end if;
  -- Sin ids, la bandeja activa, incluidos los entregados que quedaron
$now$, $was$  -- Sin ids, la bandeja activa, incluidos los entregados que quedaron
$was$),
  jsonb_build_array($now$       and (coalesce(s.stage, '') <> 'cerrado' or v_undo ? m.id::text
$now$, $was$       and (coalesce(s.stage, '') <> 'cerrado'
$was$),
  jsonb_build_array($now$      select jsonb_agg(x.plan || case when v_undo ? x.job_id::text
                                      then jsonb_build_object('undo', v_undo -> x.job_id::text)
                                      else '{}'::jsonb end order by x.job_id)
$now$, $was$      select jsonb_agg(x.plan order by x.job_id)
$was$)));

select pg_temp.patch_function('public.transition_mechanic_job_status_v3(uuid,uuid,text,text,text,uuid,text,text,uuid,jsonb,numeric)'::regprocedure, '1ca42f066d9f129222c923e23090b47b', jsonb_build_array(
  jsonb_build_array($now$  v_before_items jsonb;
  v_offer jsonb;
$now$, $was$  v_before_items jsonb;
$was$),
  jsonb_build_array($now$v_bikes_before,v_decisions,v_stamp_after);
    v_offer := (select o.offer from public.job_move_undo_offers_internal_v1(v_tenant,array[p_job_id]) o);
    if v_offer is not null and jsonb_typeof(v_response #> '{next_steps,jobs,0}') = 'object' then
      v_response := jsonb_set(v_response,'{next_steps,jobs,0,undo}',v_offer);
    end if;
  end if;
  return to_jsonb(v_receipt) || v_response
    || jsonb_build_object('response_snapshot',v_response,'replay',false);
$now$, $was$v_bikes_before,v_decisions,v_stamp_after);
  end if;
  return to_jsonb(v_receipt) || v_response || '{"replay":false}';
$was$)));

select pg_temp.patch_function('public.job_move_revert_internal_v1(uuid,uuid,uuid,uuid,uuid,text,text)'::regprocedure, '2e8502a77b1d9f5fcbf15c6db0d5e639', jsonb_build_array(
  jsonb_build_array($now$  if p_stamp is distinct from u.after_stamp or not exists (
       select from public.job_move_undo_offers_internal_v1(p_tenant_id, array[p_job_id]) o
        where o.offer ->> 'transition_id' = p_token::text
          and o.offer ->> 'status_id' = p_status_id::text) then
    raise exception 'job_status_undo_expired';
  end if;
$now$, $was$  select x.* into e from public.mechanic_job_status_transition_events x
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
$was$),
  jsonb_build_array($now$  u public.job_move_undo_internal%rowtype;
$now$, $was$  u public.job_move_undo_internal%rowtype;
  e public.mechanic_job_status_transition_events%rowtype;
$was$)));

select pg_temp.patch_function('public.job_move_restore_source_internal_v1(uuid,uuid,jsonb)'::regprocedure, '92e434cae0b8e239327c42c69e05a706', jsonb_build_array(
  jsonb_build_array($now$    -- El vínculo sigue bloqueado FOR UPDATE.
    if public.job_move_link_in_use_internal_v1(received_link) then
      raise exception 'job_status_undo_expired';
    end if;
$now$, $was$    -- El vínculo sigue bloqueado FOR UPDATE. Revisar también las claves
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
$was$),
  jsonb_build_array($now$  received_link uuid;
$now$, $was$  received_link uuid;
  dependency record;
  in_use boolean;
$was$)));

drop function public.job_move_undo_offers_internal_v1(uuid, uuid[]);
drop function public.job_move_link_in_use_internal_v1(uuid, regclass[]);
drop index public.job_move_undo_internal_recent_idx;
alter table public.job_move_undo_internal drop column created_at;

commit;
