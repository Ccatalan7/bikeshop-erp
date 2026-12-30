-- Deja el plan de los trabajos como estaba antes de 20261231219000.
begin;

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

select pg_temp.patch_function('public.job_move_plans_internal_v1(uuid, uuid[])', jsonb_build_array(
  jsonb_build_array(E'  accepted jsonb;\n', ''),
  jsonb_build_array(E'\n  -- Lo que aceptó y falta agregar (20261231219000).\n  accepted := public.job_accepted_extras_internal(p_tenant_id, p_job_ids);\n', ''),
  jsonb_build_array(E'\n      || case when accepted ? j.job_id::text then jsonb_build_object(\'accepted\', accepted -> j.job_id::text) else \'{}\'::jsonb end;\n    return next;', E';\n    return next;')));
drop function public.job_accepted_extras_internal(uuid, uuid[]);
delete from public.company_settings where key = 'job_accepted_mode';

commit;
