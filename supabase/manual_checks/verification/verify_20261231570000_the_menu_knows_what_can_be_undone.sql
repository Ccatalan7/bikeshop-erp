-- Sólo lectura. Debe fallar antes de la migración y pasar después.
-- El menú y el comando comparten la regla: el comando ya no tiene la suya.
select 1 / (case when count(*) = 1 then 1 else 0 end) as la_regla_esta
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'job_move_undo_offers_internal_v1'
   and p.provolatile = 's' and p.prosrc ~ 'job_move_stamp_internal_v1' and p.prosrc ~ 'job_move_link_in_use_internal_v1';
select 1 / (case when p.prosrc ~ 'job_move_undo_offers_internal_v1' and p.prosrc !~ '10 minutes' then 1 else 0 end) as el_comando_la_usa
  from pg_proc p where p.oid = 'public.job_move_revert_internal_v1(uuid,uuid,uuid,uuid,uuid,text,text)'::regprocedure;
select 1 / (case when p.prosrc ~ 'job_move_link_in_use_internal_v1' and p.prosrc !~ 'pg_constraint' then 1 else 0 end) as y_la_del_vinculo
  from pg_proc p where p.oid = 'public.job_move_restore_source_internal_v1(uuid,uuid,jsonb)'::regprocedure;

-- La lectura abierta y la de un trabajo la traen, y la respuesta del movimiento también.
select 1 / (case when p.prosrc ~ 'job_move_undo_offers_internal_v1' and p.prosrc ~ 'v_undo \? m\.id' and p.prosrc ~ 'v_undo \? x\.job_id' then 1 else 0 end) as la_lectura_la_trae
  from pg_proc p where p.oid = 'public.mechanic_job_next_steps_v1(uuid[])'::regprocedure;
select 1 / (case when p.prosrc ~ 'v_offer := \(select o.offer' and p.prosrc ~ '''response_snapshot'',v_response' then 1 else 0 end) as la_respuesta_tambien
  from pg_proc p where p.oid = 'public.transition_mechanic_job_status_v3(uuid,uuid,text,text,text,uuid,text,text,uuid,jsonb,numeric)'::regprocedure;

-- Ninguna función interna se llama desde la app.
select 1 / (case when count(*) = 2 and bool_and(
      not has_function_privilege('anon', p.oid, 'EXECUTE')
      and not has_function_privilege('authenticated', p.oid, 'EXECUTE')
      and not has_function_privilege('service_role', p.oid, 'EXECUTE')) then 1 else 0 end) as internas
  from pg_proc p where p.pronamespace = 'public'::regnamespace
   and p.proname in ('job_move_undo_offers_internal_v1', 'job_move_link_in_use_internal_v1');
select 1 / (case when count(*) = 1 then 1 else 0 end) as mira_solo_lo_reciente
  from pg_indexes where schemaname = 'public' and indexname = 'job_move_undo_internal_recent_idx';

-- Nada de más: cada oferta es del último cambio de su trabajo y le quedan
-- entre cero y diez minutos.
select 1 / (case when count(*) = 0 then 1 else 0 end) as ninguna_vencida
  from public.tenants t
 cross join lateral public.job_move_undo_offers_internal_v1(t.id, null) o
 where (o.offer ->> 'expires_in')::int not between 0 and 600
    or o.offer ->> 'transition_id' is null or o.offer ->> 'status_id' is null;
