-- Sólo lectura, después de 20261231870000. Cada fila divide por cero si no es así.
select 1 / (case when position('urgent.now_at > p_at - interval ''10 minutes''' in p.prosrc) > 0 then 1 else 0 end) as lo_pedido_suena
  from pg_proc p where p.oid = 'public.notice_devices_internal(uuid,uuid[],text,timestamptz,boolean)'::regprocedure;
select 1 / (case when position('''ring_now''' in p.prosrc) > 0 then 1 else 0 end) as la_app_sabe_quien_puede
  from pg_proc p where p.oid = 'public.team_chat_v1(uuid)'::regprocedure;
select 1 / (case when has_function_privilege('authenticated', 'public.team_ring_now_v1(uuid)', 'execute')
                  and not has_function_privilege('anon', 'public.team_ring_now_v1(uuid)', 'execute') then 1 else 0 end) as lo_pide_el_equipo;
select 1 / (case when count(*) = 0 then 1 else 0 end) as lo_de_adentro
  from unnest(array['anon', 'authenticated', 'service_role']) r
 where has_function_privilege(r, 'public.team_may_ring_now_internal(uuid,uuid)', 'execute');
select 1 / (case when count(*) = 0 then 1 else 0 end) as nadie_lo_ha_pedido from public.team_message_notices where now_at is not null;
