-- Un movimiento deshecho no pasó. Las métricas ya lo sabían. «Etapa», el
-- origen de una espera y las fechas del propio trabajo lo seguían contando:
-- tras deshacer «Diagnosticar» el plan ofrecía armar el presupuesto, y un
-- «Terminar» deshecho dejaba su hora como la del término.
begin;
set local lock_timeout = '5s';
-- Mismo orden que un cambio de estado: primero el trabajo, luego su registro.
lock table public.mechanic_jobs in share row exclusive mode;

-- Lo que hace falta para volver: las fechas que el trabajo tenía antes.
alter table public.mechanic_job_status_transitions add column job_dates_before jsonb;
comment on column public.mechanic_job_status_transitions.job_dates_before is
  'Fechas del trabajo antes de este cambio. Deshacer las devuelve. Vacío en los cambios anteriores a 20261222040000.';
create index mechanic_job_status_transitions_undone_idx
  on public.mechanic_job_status_transitions (undoes_transition_id)
  where undoes_transition_id is not null;

-- La regla, en un solo lugar: ni un movimiento deshecho ni su Deshacer. Quien
-- pregunta qué le pasó a un trabajo lee de aquí. El registro queda completo.
create view public.mechanic_job_standing_moves with (security_invoker = true) as
select t.*
  from public.mechanic_job_status_transitions t
 where t.undoes_transition_id is null
   and not exists (
     select 1 from public.mechanic_job_status_transitions undo
      where undo.tenant_id = t.tenant_id and undo.undoes_transition_id = t.id);
comment on view public.mechanic_job_standing_moves is
  'Los cambios de estado que siguen en pie: sin los deshechos ni la fila que los deshizo.';
revoke all on public.mechanic_job_standing_moves from public, anon, authenticated, service_role;

-- Se cambia sólo la fuente o el dato que falta, sobre la versión instalada.
do $patch$
declare
  c record;
  body text;
begin
  for c in select * from (values
    ('public.mechanic_job_phase_facts_internal(uuid,uuid[])', '3d9a7d99356050643a6b5a861c05f4ca',
     'public.mechanic_job_status_transitions ', 'public.mechanic_job_standing_moves '),
    ('public.mechanic_job_wait_origin_internal(uuid,uuid,text)', 'c59e6c7aecc6507bb7f04a6117a1e6e6',
     'public.mechanic_job_status_transitions ', 'public.mechanic_job_standing_moves '),
    ('public.job_move_plans_internal_v1(uuid,uuid[])', 'a04edabe172b7990d0781f884502386c',
     'public.mechanic_job_status_transitions ', 'public.mechanic_job_standing_moves '),
    ('public.chat_review_job_started_internal(public.mechanic_jobs)', 'dd18495a56547b5e0b0ff51ef152c715',
     'public.mechanic_job_status_transitions ', 'public.mechanic_job_standing_moves '),
    ('public.chat_review_task_done_reason_internal(public.chat_review_actions)', '58a8a77b5dda37adc8dddfb1acf8728a',
     'public.mechanic_job_status_transitions ', 'public.mechanic_job_standing_moves '),
    ('public.shop_manual_facts_internal(uuid,timestamptz)', '3c0ff3ccd276ac82d355e80ae9c985d4',
     'public.mechanic_job_status_transitions ', 'public.mechanic_job_standing_moves '),
    ('public.capture_mechanic_job_status_transition()', '9ed7d7438eb27194887a7bd7a2c51230',
     $old$    actor_user_id
  )
  values (
    new.tenant_id,
    new.id,
    case when tg_op = 'UPDATE' then old.status end,
    case when tg_op = 'UPDATE' then old.status_id end,
    v_from_phase,
    new.status,
    new.status_id,
    v_to_phase,
    v_to_start,
    v_to_completion,
    v_to_delivery,
    auth.uid()
  );$old$,
     $new$    actor_user_id,
    job_dates_before
  )
  values (
    new.tenant_id,
    new.id,
    case when tg_op = 'UPDATE' then old.status end,
    case when tg_op = 'UPDATE' then old.status_id end,
    v_from_phase,
    new.status,
    new.status_id,
    v_to_phase,
    v_to_start,
    v_to_completion,
    v_to_delivery,
    auth.uid(),
    case when tg_op = 'UPDATE' then jsonb_build_object(
      'status_updated_at', old.status_updated_at,
      'started_at', old.started_at,
      'completed_at', old.completed_at,
      'delivered_at', old.delivered_at) end
  );$new$),
    -- Este disparador corre después de update_job_status_timestamp (orden por
    -- nombre), así que las fechas que devuelve son las que quedan.
    ('public.normalize_mechanic_job_lifecycle_timestamps()', '503ba451079ece48c47ac1166cd60bbb',
     $old$  return new;
end;$old$,
     $new$  -- Deshacer no es un inicio ni un término: el trabajo vuelve con las fechas
  -- que tenía. Un cambio anterior a guardarlas queda como hasta ahora.
  if tg_op = 'UPDATE'
     and nullif(current_setting('vinabike.job_status_undo_of', true), '') is not null then
    declare
      v_before jsonb;
    begin
      select undone.job_dates_before into v_before
        from public.mechanic_job_status_transitions undone
       where undone.id = current_setting('vinabike.job_status_undo_of', true)::uuid
         and undone.tenant_id = new.tenant_id
         and undone.job_id = new.id
         and undone.from_status_id is not distinct from new.status_id
         and undone.to_status_id is not distinct from old.status_id;
      if v_before is not null then
        new.status_updated_at := (v_before ->> 'status_updated_at')::timestamptz;
        new.started_at := (v_before ->> 'started_at')::timestamptz;
        new.completed_at := (v_before ->> 'completed_at')::timestamptz;
        new.delivered_at := (v_before ->> 'delivered_at')::timestamptz;
      end if;
    end;
  end if;

  return new;
end;$new$),
    -- La app manda el id del estado sólo si alcanzó a cargar la lista. La
    -- huella del reintento ya se calculó: sigue siendo la de lo que mandó.
    ('public.create_mechanic_job_v1(text,jsonb)', 'bc4dd3850538a11d22d0bd0ea0980458',
     $old$  select string_agg(quote_ident(key), ', ' order by key)
    into v_columns$old$,
     $new$  -- Un trabajo siempre nace con el id de su estado: «Deshacer» vuelve a él.
  if nullif(p_job ->> 'status_id', '') is null then
    p_job := (p_job - 'status_id') || coalesce((
      select jsonb_build_object('status_id', status.id)
        from public.job_statuses status
       where status.tenant_id = v_tenant_id
         and status.is_active
         and upper(btrim(status.code)) = upper(btrim(coalesce(p_job ->> 'status', 'PENDIENTE')))
       order by status.sort_order, status.id
       limit 1), '{}'::jsonb);
  end if;

  select string_agg(quote_ident(key), ', ' order by key)
    into v_columns$new$)
  ) v(firma, huella, antes, despues) loop
    select pg_get_functiondef(p.oid) into body from pg_proc p
     where p.oid = to_regprocedure(c.firma) and md5(p.prosrc) = c.huella;
    if body is null or length(body) - length(replace(body, c.antes, '')) <> length(c.antes) then
      raise exception 'Revisar la versión instalada de %', c.firma;
    end if;
    execute replace(body, c.antes, c.despues);
  end loop;
end
$patch$;

-- Un trabajo de abril guardó sólo el texto de su estado. Sin el id, «Sigue» lo
-- mueve pero no tiene a qué estado volver y no ofrece Deshacer. Era uno solo en
-- toda la base (FINALIZADO, con `status_id` vacío). Se completa el dato. No es
-- un movimiento: ni fechas nuevas ni fila en el registro.
alter table public.mechanic_jobs disable trigger trg_job_status_timestamp;
alter table public.mechanic_jobs disable trigger trg_mechanic_jobs_lifecycle_timestamp_guard;
alter table public.mechanic_jobs disable trigger trg_mechanic_jobs_status_transition_ledger;
update public.mechanic_jobs job
   set status_id = status.id
  from public.job_statuses status
 where job.status_id is null
   and status.tenant_id = job.tenant_id
   and status.is_active
   and upper(btrim(status.code)) = upper(btrim(job.status))
   and not exists (
     select 1 from public.job_statuses other
      where other.tenant_id = status.tenant_id and other.is_active
        and upper(btrim(other.code)) = upper(btrim(status.code)) and other.id <> status.id);
alter table public.mechanic_jobs enable trigger trg_job_status_timestamp;
alter table public.mechanic_jobs enable trigger trg_mechanic_jobs_lifecycle_timestamp_guard;
alter table public.mechanic_jobs enable trigger trg_mechanic_jobs_status_transition_ledger;
commit;
