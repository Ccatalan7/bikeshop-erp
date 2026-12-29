-- Vuelta atrás de 20261231080000: «Hoy» deja de decir quién tiene cada cosa. Se pierde lo repartido.
-- Para apagarlo sin volver atrás basta company_settings.today_handoff_mode = 'off'.
-- Antes hay que volver atrás lo que se haya construido encima (20261231081000 en adelante).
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

select pg_temp.patch_function('public.agent_today_rows_internal(uuid, uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($b$  -- Qué cosa es, quién la tiene y de quién quedó (20261231080000).
  select public.agent_today_held_internal(p_tenant_id, p_now, coalesce(jsonb_agg(
           case when listed.item->>'kind' in$b$, $a$  select coalesce(jsonb_agg(
           case when listed.item->>'kind' in$a$),
  jsonb_build_array($b$             else listed.item end), '[]'::jsonb))$b$, $a$             else listed.item end), '[]'::jsonb)$a$)));

select pg_temp.patch_function('public.agent_today_v1()', jsonb_build_array(
  jsonb_build_array($b$  v_result jsonb;
  v_team jsonb;
begin$b$, $a$  v_result jsonb;
begin$a$),
  jsonb_build_array($b$             'said', n.data#>>'{said,step}', 'thing', n.data->'thing',$b$, $a$             'said', n.data#>>'{said,step}',$a$),
  jsonb_build_array($b$    -- Lo repartido que avanzó, o cuyo turno terminó (20261231080000).
    begin
      perform public.agent_today_settle_held_internal(v_tenant, v_now, v_rows);
    exception when others then
      raise warning 'agent_today_settle_held: % %', sqlstate, sqlerrm;
    end;
  end if;
  -- Quién está, hasta qué hora y a quién le toca lo que deje. Si falla, la lista sale igual.
  if public.today_handoff_mode_internal(v_tenant) = 'on' then
    begin
      v_team := public.agent_today_team_internal(v_tenant, v_actor, v_now);
    exception when others then
      raise warning 'agent_today_team: % %', sqlstate, sqlerrm;
    end;
  end if;$b$, $a$  end if;$a$),
  jsonb_build_array($b$         and (n.audience = 'shop' or v_owner = v_actor or ((v_owner is null or n.data#>>'{assignee,user_id}' = v_actor::text)
              and (select public.can_manage_tenant_accounting(v_tenant))))$b$,
    $a$         and (n.audience = 'shop' or v_owner = v_actor or (v_owner is null and (select public.can_manage_tenant_accounting(v_tenant))))$a$),
  jsonb_build_array($b$  return v_result || case when v_team is null then '{}'::jsonb else jsonb_build_object('team', v_team) end
      || public.online_transfer_schedule_internal(v_tenant,v_now)$b$, $a$  return v_result || public.online_transfer_schedule_internal(v_tenant,v_now)$a$)));

select pg_temp.patch_function('public.agent_today_weights_internal(uuid, uuid, timestamptz, jsonb)', jsonb_build_array(
  jsonb_build_array($b$       and (n.audience = 'shop' or v_owner = p_actor or ((v_owner is null or n.data#>>'{assignee,user_id}' = p_actor::text)
            and (select public.can_manage_tenant_accounting(p_tenant_id))))$b$,
    $a$       and (n.audience = 'shop' or v_owner = p_actor or (v_owner is null and (select public.can_manage_tenant_accounting(p_tenant_id))))$a$)));

drop function public.agent_today_unassign_v1(uuid, uuid[]);
drop function public.agent_today_assign_v1(uuid, uuid, date, jsonb, uuid, text, timestamptz);
drop function public.agent_today_team_internal(uuid, uuid, timestamptz);
drop function public.agent_today_kind_reaches_internal(text, jsonb, text);
drop function public.agent_today_settle_held_internal(uuid, timestamptz, jsonb);
drop function public.agent_today_held_internal(uuid, timestamptz, jsonb);
drop function public.agent_today_thing_internal(text, text, text, jsonb);
drop function public.today_handoff_mode_internal(uuid);
drop table public.agent_today_assignments;
drop table public.agent_today_handoffs;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
begin
  execute replace(source, ', ''agent_today_handoffs'', ''agent_today_assignments''', '');
end
$policy$;

commit;
