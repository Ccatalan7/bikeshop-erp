-- 20261223030000: falla si un día escrito se vuelve a leer como el anterior, si la
-- hora no es la del taller, si lo citado manda una fecha cruda, si la lista y el
-- turno dejan de compartir quién encuentra el número exacto, o si alguien alcanza
-- las piezas que reciben el taller como argumento.
--   scripts/db/query.sh production --file supabase/manual_checks/verification/verify_20261223030000_a_cited_date_is_the_shop_day.sql

select 1 / (count(*) = 1 and bool_and(
    public.assistant_moment_internal_v1(id, '2026-12-01 00:00+00') = '2026-12-01'
    and public.assistant_moment_internal_v1(id, '2026-12-22 17:40:23+00') = '2026-12-22 14:40'
  ))::integer as afirma_dia_escrito_y_hora_del_taller
  from public.tenants where subdomain = 'vinabike';

select 1 / (count(*) = 1)::integer as afirma_ninguna_fecha_cruda
  from pg_proc
 where oid = 'public.assistant_reference_facts_internal_v1(uuid,jsonb,text,uuid)'::regprocedure
   and prosrc !~ '''(date|dueDate|receivedAt|arrivedAt|deliveredAt|deadline|requestedAt|expiresAt|createdAt)'', (?!public\.assistant_moment_internal_v1)';

select 1 / (count(*) = 2)::integer as afirma_un_solo_dueno_del_numero
  from pg_proc
 where oid in (
     'public.assistant_reference_search_v1(text,jsonb,integer)'::regprocedure,
     'public.assistant_references_numbered_internal_v1(uuid,jsonb,text,text)'::regprocedure)
   and position('assistant_documents_numbered_internal_v1' in prosrc) > 0;

select 1 / (not exists (
  select 1 from unnest(array[
    'public.assistant_moment_internal_v1(uuid,timestamptz)',
    'public.assistant_documents_numbered_internal_v1(uuid,jsonb,text,text)']) piece
  cross join unnest(array['anon', 'authenticated', 'service_role']) role_name
  where has_function_privilege(role_name, piece, 'EXECUTE')
))::integer as afirma_piezas_cerradas;
