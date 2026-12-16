-- Un trabajo, una tarjeta (20261217060000).
with taller as (select distinct s.tenant_id from public.company_settings s where s.key = 'chat_review_mode'),
hoy as (
  select taller.tenant_id, l.item, l.n,
         array_position(array['first', 'pickup', 'workshop', 'calm', 'coming'], l.item->>'grp') as part
    from taller cross join lateral jsonb_array_elements(public.agent_today_list_internal(taller.tenant_id, null, now())) with ordinality l(item, n)),
dentro as (
  select hoy.tenant_id, hoy.part, hoy.item->>'item_key' as trabajo, hoy.item#>>'{data,job,id}' as job_id, x.item->>'key' as key
    from hoy cross join lateral jsonb_array_elements(case when jsonb_typeof(hoy.item#>'{data,asks}') = 'array' then hoy.item#>'{data,asks}' else '[]'::jsonb end) x(item))
select 1 / case when
      (select bool_and(not has_function_privilege(r, p.oid, 'execute')) from unnest(array['anon', 'authenticated', 'service_role']) r
         cross join unnest(array['public.chat_review_evidence_internal(uuid,uuid[],text)', 'public.chat_review_lines_delta_internal(jsonb)',
           'public.agent_today_ask_internal(uuid,jsonb,text,timestamptz,jsonb)', 'public.agent_today_work_internal(uuid,uuid,timestamptz)',
           'public.agent_today_list_internal(uuid,uuid,timestamptz)']) f join pg_proc p on p.oid = f::regprocedure)
    and has_function_privilege('authenticated', 'public.agent_today_v1()', 'execute')
    and to_regprocedure('public.agent_today_ask_internal(uuid,jsonb,text,timestamptz)') is null
    -- Ninguna parte de la lista se cayó.
    and not exists (select 1 from hoy where hoy.item->>'kind' = 'source_down')
    and not exists (select 1 from hoy where hoy.item#>>'{data,job,id}' is not null
                     group by hoy.tenant_id, hoy.item#>>'{data,job,id}' having count(*) filter (where hoy.item->>'kind' not in ('ask', 'task')) > 1)
    -- Lo de adentro está también en la lista, es del mismo trabajo, va una sola vez y
    -- no esconde algo que apura más que su trabajo.
    and not exists (
      select 1 from dentro
       where not exists (select 1 from hoy where hoy.tenant_id = dentro.tenant_id and hoy.item->>'item_key' = dentro.key
                            and hoy.item->>'kind' = 'ask' and hoy.item#>>'{data,job,id}' = dentro.job_id and dentro.part <= hoy.part))
    and not exists (select 1 from dentro group by dentro.tenant_id, dentro.key having count(*) > 1)
    -- Y toda lectura suelta de un trabajo que está en la lista va dentro de él.
    and not exists (
      select 1 from hoy join hoy trabajo on trabajo.tenant_id = hoy.tenant_id and trabajo.item#>>'{data,job,id}' = hoy.item#>>'{data,job,id}'
                                        and trabajo.item#>'{data,job}' ? 'stage' and trabajo.n <> hoy.n and trabajo.part <= hoy.part
       where hoy.item->>'kind' = 'ask' and not hoy.item#>'{data,job}' ? 'stage'
         and not exists (select 1 from dentro where dentro.tenant_id = hoy.tenant_id and dentro.key = hoy.item->>'item_key'))
    -- Cada cita está en los mensajes que la acompañan, de a tres como mucho.
    and not exists (
      select 1 from hoy
       where hoy.item#>'{data,ask,messages}' is not null
         and (jsonb_array_length(hoy.item#>'{data,ask,messages}') > 3
              or not exists (
                select 1 from jsonb_array_elements(hoy.item#>'{data,ask,messages}') m
                 where left(btrim(regexp_replace(public.unaccent(lower(m->>'text')), '[^a-z0-9$]+', ' ', 'g')), 60)
                       like '%' || left(btrim(regexp_replace(public.unaccent(lower(hoy.item#>>'{data,ask,quote}')), '[^a-z0-9$]+', ' ', 'g')), 20) || '%'
                    or position(left(btrim(regexp_replace(public.unaccent(lower(hoy.item#>>'{data,ask,quote}')), '[^a-z0-9$]+', ' ', 'g')), 40)
                                in btrim(regexp_replace(public.unaccent(lower(m->>'text')), '[^a-z0-9$]+', ' ', 'g'))) > 0)))
    -- «Queda en» es el total de hoy más lo acordado.
    and not exists (
      select 1 from hoy
       where hoy.item#>'{data,ask,total_after}' is not null
         and abs((hoy.item#>>'{data,ask,total_after}')::numeric - coalesce((hoy.item#>>'{data,job,total}')::numeric, 0)
                 - public.chat_review_lines_delta_internal(jsonb_build_object('lineas', hoy.item#>'{data,ask,lines}', 'cambios', hoy.item#>'{data,ask,changes}'))) > 1)
  then 1 else 0 end as one_job_one_card;
