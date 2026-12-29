-- Vuelta atrás de 20261231123000: «Acuerdos» vuelve a contar sólo cuántas y cuántas se deshicieron.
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

select pg_temp.patch_function('public.claude_acts_json_internal(uuid)'::regprocedure, jsonb_build_array(jsonb_build_array(
$new$           'done', done.n, 'undone', nullif(done.undone, 0), 'last_at', done.last_at,
           -- De la más antigua a la más nueva; 0 es una que alguien deshizo.
           'recent', (select string_agg(case when last.undone then '0' else '1' end, '' order by last.done_at)
                        from (select log.done_at, log.undone from public.claude_act_log_internal(p_tenant_id, types.type) log
                               order by log.done_at desc limit 10) last),
           -- Se apagó sola, y nadie la ha vuelto a prender ni a apagar.
           'rested', nullif(exists (
             select 1 from public.company_settings setting
               join public.erp_notifications bell on bell.tenant_id = setting.tenant_id and bell.type = 'claude_act_rests'
                and bell.data->>'type' = types.type and bell.created_at >= setting.updated_at - interval '1 minute'
              where setting.tenant_id = p_tenant_id and setting.key = 'claude_act_' || types.type
                and lower(btrim(setting.value)) <> 'on'), false),
$new$,
$old$           'done', done.n, 'undone', nullif(done.undone, 0), 'last_at', done.last_at,
$old$)));
select pg_temp.patch_function('public.claude_exam_queue_internal(uuid,timestamptz)'::regprocedure, jsonb_build_array(jsonb_build_array(
$new$    -- Dar por aprobado un presupuesto es plata, y un paso que se marca solo emite la factura.
    select exam.id::text, null, jsonb_build_object('case_id', exam.id),
           exam.expected::text ~ 'aprobacion_presupuesto|"paso": ?"(terminar|empezar|entregado)"'
$new$,
$old$    -- Dar por aprobado un presupuesto es plata.
    select exam.id::text, null, jsonb_build_object('case_id', exam.id), exam.expected::text ~ 'aprobacion_presupuesto'
$old$)));
commit;
