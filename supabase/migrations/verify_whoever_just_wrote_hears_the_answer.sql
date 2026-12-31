-- Sólo lectura, después de 20261231860000. Cada fila divide por cero si no es así.
select 1 / (case when position('p_direct and public.team_person_talking_internal' in p.prosrc) > 0 then 1 else 0 end) as a_quien_escribio_le_suena
  from pg_proc p where p.oid = 'public.notice_devices_internal(uuid,uuid[],text,timestamptz,boolean)'::regprocedure;
select 1 / (case when (length(p.prosrc) - length(replace(p.prosrc, 'person.talking', ''))) / length('person.talking') = 2 then 1 else 0 end) as y_quien_le_escribe_lo_lee
  from pg_proc p where p.oid = 'public.team_people_v1()'::regprocedure;
select 1 / (case when position('notice.user_id = new.sender_id and notice.waits' in p.prosrc) > 0 then 1 else 0 end) as al_escribir_se_mira_lo_que_espera
  from pg_proc p where p.oid = 'public.team_message_notices_from_message()'::regprocedure;
select 1 / (case when count(*) = 0 then 1 else 0 end) as es_de_adentro
  from unnest(array['anon', 'authenticated', 'service_role']) r
 where has_function_privilege(r, 'public.team_person_talking_internal(uuid,uuid,timestamptz)', 'execute');
