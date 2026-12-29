-- Vuelta atrás de 20261231125000: la lista deja de decir desde cuándo. La app lo toma como un servidor de antes.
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
$new$           'rested', nullif(rested.at is not null, false), 'rested_at', rested.at,
$new$,
$old$           'rested', nullif(exists (
             select 1 from public.company_settings setting
               join public.erp_notifications bell on bell.tenant_id = setting.tenant_id and bell.type = 'claude_act_rests'
                and bell.data->>'type' = types.type and bell.created_at >= setting.updated_at - interval '1 minute'
              where setting.tenant_id = p_tenant_id and setting.key = 'claude_act_' || types.type
                and lower(btrim(setting.value)) <> 'on'), false),
$old$),
  jsonb_build_array(
$new$    left join lateral (
      select max(bell.created_at) as at
        from public.company_settings setting
        join public.erp_notifications bell on bell.tenant_id = setting.tenant_id and bell.type = 'claude_act_rests'
         and bell.data->>'type' = types.type and bell.created_at >= setting.updated_at - interval '1 minute'
       where setting.tenant_id = p_tenant_id and setting.key = 'claude_act_' || types.type
         and lower(btrim(setting.value)) <> 'on') rested on true
$new$, '')));
commit;
