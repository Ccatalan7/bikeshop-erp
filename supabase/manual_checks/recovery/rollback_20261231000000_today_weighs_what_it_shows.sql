-- Vuelta atrás de 20261231000000: «Hoy» deja de pesar y se van sus fotos. La lista no cambia: estaba en sombra.
-- Para apagarlo sin volver atrás basta company_settings.agent_today_weight_mode = 'off'.
-- Antes hay que volver atrás lo que se haya construido encima (20261231002000 en adelante).
begin;

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function('public.agent_today_v1()', jsonb_build_array(
  jsonb_build_array($b$  v_rows jsonb;
  v_weights jsonb;
  v_weight_of jsonb := '{}'::jsonb;
  v_result jsonb;$b$, $a$  v_rows jsonb;
  v_result jsonb;$a$),
  jsonb_build_array($b$  -- Cuánto pesa cada cosa y por qué (20261231000000). Si algo falla aquí, la lista sale igual.
  if public.agent_today_weight_mode_internal(v_tenant) <> 'off' then
    begin
      v_weights := public.agent_today_weights_internal(v_tenant, v_actor, v_now, v_rows);
      select coalesce(jsonb_object_agg(r.value->>'key', r.value->'weight'), '{}'::jsonb) into v_weight_of
        from jsonb_array_elements(v_weights->'rows') r;
      perform public.agent_today_photo_internal(v_tenant, v_actor, v_now, v_weights);
    exception when others then
      raise warning 'agent_today_weights: % %', sqlstate, sqlerrm;
      v_weight_of := '{}'::jsonb;
    end;
  end if;

  select jsonb_build_object(
    'day', v_day,$b$, $a$  select jsonb_build_object(
    'day', v_day,$a$),
  jsonb_build_array($b$                       || n.data
                       || case when v_weight_of ? n.item_key then jsonb_build_object('weight', v_weight_of->n.item_key) else '{}'::jsonb end order by$b$, $a$                       || n.data order by$a$)));

drop function public.agent_today_exam_internal(uuid, date, date);
drop function public.agent_today_photo_internal(uuid, uuid, timestamptz, jsonb);
drop function public.agent_today_weights_internal(uuid, uuid, timestamptz, jsonb);
drop function public.agent_today_points_internal(text, text, text, numeric, jsonb, timestamptz, jsonb);
drop function public.agent_today_shown_internal(uuid, date, timestamptz);
drop function public.agent_today_streak_key_internal(text, text);
drop function public.agent_today_asks_internal(text);
drop function public.agent_today_weight_mode_internal(uuid);
drop table public.agent_today_photos;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
begin
  execute replace(source, ', ''agent_today_photos''', '');
end
$policy$;

commit;
