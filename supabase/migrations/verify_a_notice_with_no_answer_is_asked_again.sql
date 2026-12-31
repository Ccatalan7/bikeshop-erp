-- Sólo lectura, después de 20261231840000. Cada fila divide por cero si no es así.
select 1 / (case when position('notice.created_at + interval ''2 minutes''' in p.prosrc) > 0
                  and position('where notice.waits and' in p.prosrc) = 0 then 1 else 0 end) as lo_que_no_contesto_se_pide
  from pg_proc p where p.oid = 'public.team_message_plan_internal(timestamptz)'::regprocedure;
select 1 / (case when position('''rearm''' in p.prosrc) > 0 then 1 else 0 end) as el_mensaje_deja_puesto_el_reloj
  from pg_proc p where p.oid = 'public.team_message_notices_from_message()'::regprocedure;
select 1 / (case when count(*) = 1 then 1 else 0 end) as su_indice
  from pg_indexes where schemaname = 'public' and indexname = 'team_message_notices_not_rung';
select 1 / (case when count(*) = 0 then 1 else 0 end) as siguen_siendo_de_adentro
  from unnest(array['anon', 'authenticated', 'service_role']) r
 where has_function_privilege(r, 'public.team_message_plan_internal(timestamptz)', 'execute')
    or has_function_privilege(r, 'public.team_message_notices_from_message()', 'execute');
-- Lo que ya sonó o ya se vio no vuelve.
select 1 / (case when count(*) = 0 then 1 else 0 end) as nada_de_antes_vuelve_a_sonar
  from public.team_message_plan_internal(clock_timestamp()) plan
  join public.team_message_notices notice on notice.message_id = any (plan.messages) and notice.user_id = plan.user_id
 where notice.rang_at is not null or notice.seen_at is not null;
