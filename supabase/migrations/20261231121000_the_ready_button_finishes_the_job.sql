-- Apretar «Lista para retiro» en el chat deja el trabajo en Terminado.
--
-- En 90 días se mandó 38 veces y las 38 la bici estaba lista. En seis el trabajo seguía abierto y alguien lo movió
-- después, hasta 47 minutos más tarde: mientras tanto la tabla y «Hoy» pedían terminar algo terminado.
--
-- El aviso no espera a la factura. La fila del mensaje sólo despierta a la pasada de cada minuto (`work_wakeups`) y
-- el trabajo se mueve ahí: si algo falla queda en `work_runs`, se reintenta al minuto siguiente y el mensaje ya
-- salió. Se mira una vez por aviso: si después alguien movió el trabajo, manda esa persona.
--
-- «Deshacer» dura lo mismo que para lo que mueve Claude, mientras nadie haya movido el trabajo después; el del
-- cliente que aprobó con su botón no se ofrece, porque devolver la tabla no devuelve su sí.
--
-- Interruptor: company_settings.claude_act_ready_button. Contrato: docs/architecture/lo-que-claude-hace-solo.md.
-- Prueba: supabase/tests/what_claude_does_alone.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231121000_the_ready_button_finishes_the_job.sql

begin;

set local lock_timeout = '3s';
set local statement_timeout = '1min';

create function pg_temp.patch_function(p_function regprocedure, p_changes jsonb) returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_change jsonb;
begin
  for v_change in select value from jsonb_array_elements(p_changes) loop
    if (length(v_source) - length(replace(v_source, v_change->>0, ''))) / length(v_change->>0) <> 1 then
      raise exception '%: no calza una vez: %', p_function, left(v_change->>0, 80);
    end if;
    v_source := replace(v_source, v_change->>0, v_change->>1);
  end loop;
  execute v_source;
end;
$$;

-- Un aviso que ya se atendió no se atiende de nuevo: la llave de su cambio dice que ya pasó, y sin mirarla lo que
-- alguien deshizo se contaba otra vez como movido. Si alguien movió el trabajo o cambió sus líneas después del
-- aviso, el aviso ya no manda; esa comprobación es la misma de «ya está lista» (20261231124000, que va antes).
select pg_temp.patch_function('public.job_ready_by_message_internal(uuid)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$    return 'ya_estaba';
$old$,
$new$    return 'ya_estaba';
  elsif exists (select 1 from public.mechanic_job_status_transition_events done
                 where done.tenant_id = v_job.tenant_id and done.operation_key = 'lista-para-retiro:' || v_message.id::text) then
    return 'ya_se_miro';
  elsif public.claude_act_touched_internal(v_job.tenant_id, v_job.id, v_message.created_at, true) then
    return 'cambio_despues';
$new$)));

create function public.ready_button_run_internal(p_now timestamptz default clock_timestamp())
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_message uuid;
  v_moved integer := 0;
begin
  for v_message in
    select message.id from public.messages message
     where message.created_at > p_now - interval '10 minutes'
       and message.message_direction = 'outbound' and message.sender_id is not null
       and message.metadata ? 'template_name'
     order by message.created_at
  loop
    v_moved := v_moved + (public.job_ready_by_message_internal(v_message) = 'terminado')::integer;
  end loop;
  return jsonb_build_object('moved', v_moved);
end;
$$;
revoke all on function public.ready_button_run_internal(timestamptz) from public, anon, authenticated, service_role;

-- Un trabajador más de la pasada única (AGENT_DATABASE_CONTRACT.md, «Las tareas de cada minuto»).
select pg_temp.patch_function('public.work_workers_internal()'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$    'storefront_publication',
$old$,
$new$    'ready_button',
    'storefront_publication',
$new$)));
select pg_temp.patch_function('public.work_run_internal(text)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$    when 'storefront_publication' then
$old$,
$new$    when 'ready_button' then
      return public.ready_button_run_internal(clock_timestamp());
    when 'storefront_publication' then
$new$)));
select pg_temp.patch_function('public.work_next_due_internal(text,timestamptz)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$    when 'storefront_publication' then
$old$,
$new$    when 'ready_button' then
      -- Nada depende de la hora: lo despierta el aviso.
      return null;
    when 'storefront_publication' then
$new$)));

select pg_temp.patch_function(
  'public.move_mechanic_job_internal(uuid,uuid,uuid,text,text,text,uuid,text,text,uuid,text)'::regprocedure,
  jsonb_build_array(jsonb_build_array(
$old$       -- Lo que movió Claude se devuelve mientras nadie haya movido el trabajo después.
       or (v_undo.occurred_at < clock_timestamp() - interval '10 minutes'
           and v_undo.step_source is distinct from 'claude') then
$old$,
$new$       -- Lo que movió Claude, o el aviso de «lista», se devuelve mientras nadie haya movido el trabajo después.
       or (v_undo.occurred_at < clock_timestamp() - interval '10 minutes'
           and v_undo.step_source is distinct from 'claude'
           and (v_undo.step_source is distinct from 'accion' or v_undo.step is distinct from 'finish')) then
$new$)));

select pg_temp.patch_function('public.claude_did_internal(uuid,timestamptz)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$           'job_id', job.id, 'undo_id', 'status:' || moved.id)), moved.occurred_at
$old$,
$new$           'job_id', job.id, 'undo_id', case moved.step when 'finish' then 'status:' || moved.id end)), moved.occurred_at
$new$)));

create trigger work_wake_ready_button
  after insert on public.messages
  for each row
  when (new.message_direction = 'outbound' and new.sender_id is not null and new.metadata ? 'template_name')
  execute function public.work_wake_from_row('ready_button');

commit;
