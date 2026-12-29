-- Sólo lectura, después de 20261230220000.
select
  1 / (case when position('shop_person_at_internal' in pg_get_functiondef('public.phone_handoff_targets_v2(boolean)'::regprocedure)) > 0
    and position('shop_person_at_internal' in pg_get_functiondef('public.phone_link_json_internal(public.phone_links)'::regprocedure)) > 0
    then 1 else 0 end) as mira_quien_esta,
  1 / (case when has_function_privilege('authenticated', 'public.phone_handoff_targets_v2(boolean)', 'execute')
    and not has_function_privilege('anon', 'public.phone_handoff_targets_v2(boolean)', 'execute')
    and not has_function_privilege('authenticated', 'public.phone_link_json_internal(public.phone_links)', 'execute')
    and to_regprocedure('public.phone_handoff_targets_v2()') is null
    then 1 else 0 end) as permisos_iguales,
  -- Un celular vinculado y en uso sigue saliendo con lo mismo de antes, y ahora dice si quien lo usa ya se fue.
  1 / (case when not exists (select from public.phone_links l cross join lateral public.phone_link_json_internal(l) said
      where l.linked_at is not null and l.ended_at is null
        and (said ->> 'phoneName' is distinct from l.phone_name or said -> 'rings' is null or jsonb_typeof(said -> 'gone') <> 'boolean'))
    then 1 else 0 end) as vinculados_iguales;
