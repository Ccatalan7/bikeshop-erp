-- Deja `today_claude_quote_add_v1` y a quién se le presupuesta como en 20261231218000. Con eso vuelve la falla: sólo sirve con `today_claude_mode` apagado.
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

select pg_temp.patch_function('public.today_claude_quote_add_v1(uuid, integer[])', jsonb_build_array(
  jsonb_build_array($old$'service' else 'product' end, coalesce(v_line.side, 'none'), (v_line.item->>'quantity')$old$,
                    $new$'service' else 'product' end, v_line.side, (v_line.item->>'quantity')$new$),
  jsonb_build_array($old$intervention_type, creates_lifecycle, created_at)$old$, $new$intervention_type, creates_lifecycle)$new$),
  jsonb_build_array($old$v_line.part is not null, clock_timestamp())
    returning id$old$, $new$v_line.part is not null)
    returning id$new$)));

select pg_temp.patch_function('public.today_claude_quote_refusal_internal(uuid, uuid, text)', jsonb_build_array(jsonb_build_array(
  $old$  if public.job_quote_state_refusal_internal(v_job, clock_timestamp()) is not null
     or exists (select 1 from public.job_statuses st
                 where st.id = v_job.status_id and upper(btrim(st.code)) in ('CANCELADO', 'FINALIZADO', 'ENTREGADO', 'RETIRO_SIN_SERVICIO')) then
    return 'ya no se presupuesta';
  end if;$old$,
  $new$  if public.job_quote_state_refusal_internal(v_job, clock_timestamp()) is not null then return 'ya no se presupuesta'; end if;$new$)));

commit;
