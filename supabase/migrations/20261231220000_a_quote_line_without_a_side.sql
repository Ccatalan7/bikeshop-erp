-- Aprobar el presupuesto que armó Claude fallaba si alguna cosa no iba adelante ni atrás.
--
-- `mechanic_job_items.location_key` no admite vacío: lo que no tiene lado se escribe `none`, como en el formulario. `today_claude_quote_add_v1`
-- (20261231218000) dejaba el vacío, y no se guardaba nada: ni un servicio, ni algo que va en las dos ruedas. Su prueba sólo aprobaba una cámara
-- trasera. Se vio al ensayar la vuelta completa en producción antes de encenderlo; nadie alcanzó a usarlo.
--
-- Un trabajo cancelado o ya terminado tampoco se presupuesta: si alguien lo cancelaba con la ficha abierta, aprobarla le habría puesto las líneas
-- y le habría mandado el presupuesto al cliente.
--
-- Prueba: supabase/tests/claude_takes_a_thing.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231220000_a_quote_line_without_a_side.sql.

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

-- De paso, cada línea lleva su propia hora: con la misma para todas, el presupuesto que ve el cliente las traía en cualquier orden.
select pg_temp.patch_function('public.today_claude_quote_add_v1(uuid, integer[])', jsonb_build_array(
  jsonb_build_array($old$'service' else 'product' end, v_line.side, (v_line.item->>'quantity')$old$,
                    $new$'service' else 'product' end, coalesce(v_line.side, 'none'), (v_line.item->>'quantity')$new$),
  jsonb_build_array($old$intervention_type, creates_lifecycle)$old$, $new$intervention_type, creates_lifecycle, created_at)$new$),
  jsonb_build_array($old$v_line.part is not null)
    returning id$old$, $new$v_line.part is not null, clock_timestamp())
    returning id$new$)));

select pg_temp.patch_function('public.today_claude_quote_refusal_internal(uuid, uuid, text)', jsonb_build_array(jsonb_build_array(
  $old$  if public.job_quote_state_refusal_internal(v_job, clock_timestamp()) is not null then return 'ya no se presupuesta'; end if;$old$,
  $new$  if public.job_quote_state_refusal_internal(v_job, clock_timestamp()) is not null
     or exists (select 1 from public.job_statuses st
                 where st.id = v_job.status_id and upper(btrim(st.code)) in ('CANCELADO', 'FINALIZADO', 'ENTREGADO', 'RETIRO_SIN_SERVICIO')) then
    return 'ya no se presupuesta';
  end if;$new$)));

commit;
