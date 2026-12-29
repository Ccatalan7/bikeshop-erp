-- Si alguien movió el trabajo o cambió sus líneas después del mensaje, manda esa persona.
--
-- «Ya está lista» emite la factura. Entre que se escribe y que Claude lo lee pasan unos diez minutos, y en ese rato
-- alguien puede estar agregando la cámara que faltaba o haberla devuelto a En curso: el mensaje ya no cuenta lo
-- último. Con eso, «ya está lista» y «la estoy reparando» quedan propuestas y dicen por qué (`cambio_despues`).
-- El sí del cliente, la fecha y «ya la retiré» ya miraban lo suyo: el presupuesto exacto, la fecha en pie y el saldo.
--
-- Y para volver a proponer se miran las últimas veinte veces, no diez: con diez, dos errores separados por diez
-- buenas no se juntaban nunca.
--
-- Contrato: docs/architecture/lo-que-claude-hace-solo.md. Prueba: supabase/tests/what_claude_does_alone.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231124000_if_someone_touched_it_later_claude_asks.sql

begin;

set local lock_timeout = '3s';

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

-- ¿Una persona lo movió después de esa hora? Y si importan las líneas, ¿alguna se agregó, cambió o sacó?
create function public.claude_act_touched_internal(p_tenant_id uuid, p_job_id uuid, p_since timestamptz, p_lines boolean)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select exists (select 1 from public.mechanic_job_standing_moves moved
                  where moved.tenant_id = p_tenant_id and moved.job_id = p_job_id
                    and moved.occurred_at > p_since and moved.actor_user_id is not null)
      or (p_lines and (
           exists (select 1 from public.mechanic_job_items line
                    where line.tenant_id = p_tenant_id and line.job_id = p_job_id
                      and greatest(line.created_at, line.updated_at) > p_since)
        or exists (select 1 from public.mechanic_job_declined_items gone
                    where gone.tenant_id = p_tenant_id and gone.job_id = p_job_id and gone.declined_at > p_since)));
$$;
revoke all on function public.claude_act_touched_internal(uuid, uuid, timestamptz, boolean) from public, anon, authenticated, service_role;

select pg_temp.patch_function('public.claude_act_hold_internal(public.chat_review_actions)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$      return 'no_lo_dijo_el_taller';
    elsif v_type = 'start' then
$old$,
$new$      return 'no_lo_dijo_el_taller';
    elsif public.claude_act_touched_internal(p_action.tenant_id, v_job.id, v_said.created_at, v_type = 'finish') then
      return 'cambio_despues';
    elsif v_type = 'start' then
$new$)));

select pg_temp.patch_function('public.claude_act_rest_internal(uuid,text)'::regprocedure, jsonb_build_array(jsonb_build_array(
  'order by log.done_at desc limit 10) recent', 'order by log.done_at desc limit 20) recent')));
select pg_temp.patch_function('public.claude_acts_json_internal(uuid)'::regprocedure, jsonb_build_array(jsonb_build_array(
  'order by log.done_at desc limit 10) last', 'order by log.done_at desc limit 20) last')));

commit;
