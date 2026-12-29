-- Desde cuándo un tipo volvió a proponer.
--
-- «Hace solo» parte cerrado en una línea (dueño, 2026-12-29: a la vista sólo lo que tiene que estar) y se abre solo
-- cuando algo volvió a proponer porque lo deshicieron. Eso es novedad unos días, no para siempre: sin la fecha, la
-- pantalla se abriría cada vez hasta que alguien lo prendiera de nuevo, aunque lo quiera dejar apagado.
--
-- Contrato: docs/architecture/lo-que-claude-hace-solo.md. Prueba: supabase/tests/what_claude_does_alone.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231125000_since_when_it_proposes_again.sql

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

select pg_temp.patch_function('public.claude_acts_json_internal(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$           'rested', nullif(exists (
             select 1 from public.company_settings setting
               join public.erp_notifications bell on bell.tenant_id = setting.tenant_id and bell.type = 'claude_act_rests'
                and bell.data->>'type' = types.type and bell.created_at >= setting.updated_at - interval '1 minute'
              where setting.tenant_id = p_tenant_id and setting.key = 'claude_act_' || types.type
                and lower(btrim(setting.value)) <> 'on'), false),
$old$,
$new$           'rested', nullif(rested.at is not null, false), 'rested_at', rested.at,
$new$),
  jsonb_build_array(
$old$    left join lateral (
      select count(*)::integer as n,
             count(*) filter (where (action.state = 'applied' and not action.applied_auto)
$old$,
$new$    left join lateral (
      select max(bell.created_at) as at
        from public.company_settings setting
        join public.erp_notifications bell on bell.tenant_id = setting.tenant_id and bell.type = 'claude_act_rests'
         and bell.data->>'type' = types.type and bell.created_at >= setting.updated_at - interval '1 minute'
       where setting.tenant_id = p_tenant_id and setting.key = 'claude_act_' || types.type
         and lower(btrim(setting.value)) <> 'on') rested on true
    left join lateral (
      select count(*)::integer as n,
             count(*) filter (where (action.state = 'applied' and not action.applied_auto)
$new$)));

commit;
